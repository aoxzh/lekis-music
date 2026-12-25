//! Linux 原生桌面悬浮歌词窗口后端（UIX-07 / PTF-02）。
//!
//! 通过运行时 `dlopen` 动态加载 GTK3 + GDK3 + Cairo + Pango + PangoCairo（零额外编译依赖、
//! 不静态链接 LGPL 库），创建 RGBA 透明无边框置顶悬浮窗：
//! - 严格遵循 [`Style`]（字号、字体族、粗体、已唱/未唱色、描边+阴影、不透明度、单/双行模式）；
//! - 支持卡拉 OK 逐字裁剪填充；
//! - 支持锁定穿透（`gdk_window_input_shape_combine_region` 空输入区域，鼠标事件完全透传）；
//! - 支持解锁状态下鼠标拖动（`gtk_window_begin_move_drag`，兼容 X11 与 Wayland）并按显示器
//!   记录/恢复位置（通过 [`Event::PlacementChanged`] 上报宿主持久化）；
//! - 所有 GTK/Cairo 操作均通过 `g_idle_add` / `g_timeout_add` 投递到 GTK 主线程执行，
//!   避免与 Flutter 主循环并发访问 GDK，析构时干净销毁定时器与窗口资源。

use crate::model::Style;
use crate::timeline::{Fill, View};

/// 第二行相对主行的字号比例（与 Windows/macOS 保持一致）。
const SECONDARY_RATIO: f32 = 0.62;
/// 顶部留白（DIP）。
const TOP_PADDING_DIP: f32 = 12.0;
/// 底部留白（DIP）。
const BOTTOM_PADDING_DIP: f32 = 12.0;
/// 双行模式两行之间的间距（DIP）。
const LINE_GAP_DIP: f32 = 4.0;

/// 把 `0xAARRGGBB` 拆成 Cairo 使用的归一化 `(r, g, b, a)`，并乘以全局不透明度。
#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
pub(crate) fn argb_to_rgba(argb: u32, opacity: f32) -> (f64, f64, f64, f64) {
    let a = f64::from((argb >> 24) & 0xFF) / 255.0;
    let r = f64::from((argb >> 16) & 0xFF) / 255.0;
    let g = f64::from((argb >> 8) & 0xFF) / 255.0;
    let b = f64::from(argb & 0xFF) / 255.0;
    let alpha = (a * f64::from(opacity.clamp(0.0, 1.0))).clamp(0.0, 1.0);
    (r, g, b, alpha)
}

/// 根据当前 [`Style`] 计算悬浮歌词窗口逻辑高度（像素 / GTK 逻辑坐标）。
#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
pub(crate) fn overlay_height_dip(style: &Style) -> i32 {
    let font = style
        .font_size
        .clamp(crate::model::MIN_FONT_SIZE, crate::model::MAX_FONT_SIZE);
    let line1 = (font * 1.48).ceil();
    let total = if style.two_line {
        let line2 = (font * SECONDARY_RATIO * 1.52).ceil();
        TOP_PADDING_DIP + line1 + LINE_GAP_DIP + line2 + BOTTOM_PADDING_DIP
    } else {
        TOP_PADDING_DIP + line1 + BOTTOM_PADDING_DIP
    };
    (total.ceil() as i32).max(56)
}

/// 根据字号计算描边宽度（DIP）。
#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
pub(crate) fn stroke_width_dip(font_size: f32) -> f64 {
    f64::from((font_size * 0.085).clamp(2.0, 4.6))
}

/// 有效字体族：未指定时退回 Linux 通用无衬线族 `"Sans"`。
#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
pub(crate) fn effective_font_family(style: &Style) -> &str {
    let trimmed = style.font_family.trim();
    if trimmed.is_empty() {
        "Sans"
    } else {
        trimmed
    }
}

/// 计算逐字卡拉 OK 填充在整行字符数里的归一化比例（`0.0..=1.0`）。
#[cfg_attr(not(any(target_os = "linux", test)), allow(dead_code))]
pub(crate) fn karaoke_fill_ratio(view: &View<'_>) -> f64 {
    match view.fill {
        Fill::Nothing => 0.0,
        Fill::All => 1.0,
        Fill::Partial { word, fraction } => {
            if view.words.is_empty() {
                return 1.0;
            }
            let total_chars: usize = view
                .words
                .iter()
                .map(|w| w.text.chars().count().max(1))
                .sum();
            if total_chars == 0 {
                return 0.0;
            }
            let completed_chars: usize = view
                .words
                .iter()
                .take(word)
                .map(|w| w.text.chars().count().max(1))
                .sum();
            let current_chars = view
                .words
                .get(word)
                .map_or(0, |w| w.text.chars().count().max(1));
            let progress =
                completed_chars as f64 + current_chars as f64 * f64::from(fraction.clamp(0.0, 1.0));
            (progress / total_chars as f64).clamp(0.0, 1.0)
        }
    }
}

#[cfg(target_os = "linux")]
mod gtk_backend {
    use super::*;
    use crate::model::Event;
    use crate::placement::{Monitor, Rect};
    use crate::timeline::Interpolator;
    use crate::{Change, Platform, Shared};
    use std::ffi::{c_char, c_int, c_uint, c_ulong, c_void, CStr, CString};
    use std::sync::atomic::{AtomicBool, AtomicU32, AtomicUsize, Ordering};
    use std::sync::{mpsc, Arc};
    use std::time::Duration;

    const RTLD_LAZY: c_int = 1;
    const GTK_WINDOW_TOPLEVEL: c_int = 0;
    const GDK_WINDOW_TYPE_HINT_UTILITY: c_int = 5;
    const GDK_POINTER_MOTION_MASK: c_int = 1 << 2;
    const GDK_BUTTON_PRESS_MASK: c_int = 1 << 8;
    const GDK_BUTTON_RELEASE_MASK: c_int = 1 << 9;
    const GDK_ENTER_NOTIFY_MASK: c_int = 1 << 12;
    const GDK_LEAVE_NOTIFY_MASK: c_int = 1 << 13;

    const CAIRO_OPERATOR_SOURCE: c_int = 1;
    const CAIRO_OPERATOR_OVER: c_int = 2;
    const CAIRO_LINE_JOIN_ROUND: c_int = 1;

    const PANGO_SCALE: c_int = 1024;
    const PANGO_WEIGHT_NORMAL: c_int = 400;
    const PANGO_WEIGHT_BOLD: c_int = 700;
    const PANGO_ALIGN_CENTER: c_int = 1;
    const PANGO_ELLIPSIZE_END: c_int = 3;

    extern "C" {
        fn dlopen(filename: *const c_char, flag: c_int) -> *mut c_void;
        fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    }

    #[repr(C)]
    #[derive(Debug, Clone, Copy, Default)]
    struct GdkRectangle {
        x: c_int,
        y: c_int,
        width: c_int,
        height: c_int,
    }

    #[repr(C)]
    #[allow(dead_code)]
    struct GdkEventButton {
        event_type: c_int,
        window: *mut c_void,
        send_event: i8,
        time: u32,
        x: f64,
        y: f64,
        axes: *mut f64,
        state: c_uint,
        button: c_uint,
        device: *mut c_void,
        x_root: f64,
        y_root: f64,
    }

    type GSourceFunc = unsafe extern "C" fn(*mut c_void) -> c_int;
    type FnIdleAdd = unsafe extern "C" fn(GSourceFunc, *mut c_void) -> c_uint;
    type FnTimeoutAdd = unsafe extern "C" fn(c_uint, GSourceFunc, *mut c_void) -> c_uint;
    type FnSourceRemove = unsafe extern "C" fn(c_uint) -> c_int;
    type FnSignalConnectData = unsafe extern "C" fn(
        *mut c_void,
        *const c_char,
        *const c_void,
        *mut c_void,
        *mut c_void,
        c_int,
    ) -> c_ulong;
    type FnObjectUnref = unsafe extern "C" fn(*mut c_void);

    type FnWindowNew = unsafe extern "C" fn(c_int) -> *mut c_void;
    type FnWindowSetTitle = unsafe extern "C" fn(*mut c_void, *const c_char);
    type FnWindowSetDecorated = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWindowSetKeepAbove = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWindowSetSkipTaskbar = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWindowSetSkipPager = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWindowSetAcceptFocus = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWindowSetTypeHint = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWindowSetDefaultSize = unsafe extern "C" fn(*mut c_void, c_int, c_int);
    type FnWindowResize = unsafe extern "C" fn(*mut c_void, c_int, c_int);
    type FnWindowMove = unsafe extern "C" fn(*mut c_void, c_int, c_int);
    type FnWindowGetPosition = unsafe extern "C" fn(*mut c_void, *mut c_int, *mut c_int);
    type FnWindowGetSize = unsafe extern "C" fn(*mut c_void, *mut c_int, *mut c_int);
    type FnWindowBeginMoveDrag = unsafe extern "C" fn(*mut c_void, c_int, c_int, c_int, u32);
    type FnDrawingAreaNew = unsafe extern "C" fn() -> *mut c_void;
    type FnContainerAdd = unsafe extern "C" fn(*mut c_void, *mut c_void);
    type FnWidgetSetAppPaintable = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWidgetGetScreen = unsafe extern "C" fn(*mut c_void) -> *mut c_void;
    type FnWidgetSetVisual = unsafe extern "C" fn(*mut c_void, *mut c_void);
    type FnWidgetAddEvents = unsafe extern "C" fn(*mut c_void, c_int);
    type FnWidgetShowAll = unsafe extern "C" fn(*mut c_void);
    type FnWidgetHide = unsafe extern "C" fn(*mut c_void);
    type FnWidgetDestroy = unsafe extern "C" fn(*mut c_void);
    type FnWidgetQueueDraw = unsafe extern "C" fn(*mut c_void);
    type FnWidgetGetWindow = unsafe extern "C" fn(*mut c_void) -> *mut c_void;
    type FnWidgetGetAllocatedWidth = unsafe extern "C" fn(*mut c_void) -> c_int;
    type FnWidgetGetAllocatedHeight = unsafe extern "C" fn(*mut c_void) -> c_int;

    type FnScreenGetRgbaVisual = unsafe extern "C" fn(*mut c_void) -> *mut c_void;
    type FnScreenIsComposited = unsafe extern "C" fn(*mut c_void) -> c_int;
    type FnDisplayGetDefault = unsafe extern "C" fn() -> *mut c_void;
    type FnDisplayGetNMonitors = unsafe extern "C" fn(*mut c_void) -> c_int;
    type FnDisplayGetMonitor = unsafe extern "C" fn(*mut c_void, c_int) -> *mut c_void;
    type FnMonitorGetWorkarea = unsafe extern "C" fn(*mut c_void, *mut GdkRectangle);
    type FnMonitorGetScaleFactor = unsafe extern "C" fn(*mut c_void) -> c_int;
    type FnMonitorIsPrimary = unsafe extern "C" fn(*mut c_void) -> c_int;
    type FnMonitorGetModel = unsafe extern "C" fn(*mut c_void) -> *const c_char;
    type FnGdkWindowInputShapeCombineRegion =
        unsafe extern "C" fn(*mut c_void, *const c_void, c_int, c_int);

    type FnCairoRegionCreate = unsafe extern "C" fn() -> *mut c_void;
    type FnCairoRegionDestroy = unsafe extern "C" fn(*mut c_void);
    type FnCairoSave = unsafe extern "C" fn(*mut c_void);
    type FnCairoRestore = unsafe extern "C" fn(*mut c_void);
    type FnCairoSetOperator = unsafe extern "C" fn(*mut c_void, c_int);
    type FnCairoSetSourceRgba = unsafe extern "C" fn(*mut c_void, f64, f64, f64, f64);
    type FnCairoPaint = unsafe extern "C" fn(*mut c_void);
    type FnCairoMoveTo = unsafe extern "C" fn(*mut c_void, f64, f64);
    type FnCairoNewPath = unsafe extern "C" fn(*mut c_void);
    type FnCairoRectangle = unsafe extern "C" fn(*mut c_void, f64, f64, f64, f64);
    type FnCairoClip = unsafe extern "C" fn(*mut c_void);
    type FnCairoSetLineWidth = unsafe extern "C" fn(*mut c_void, f64);
    type FnCairoSetLineJoin = unsafe extern "C" fn(*mut c_void, c_int);
    type FnCairoStrokePreserve = unsafe extern "C" fn(*mut c_void);
    type FnCairoFill = unsafe extern "C" fn(*mut c_void);
    type FnCairoArc = unsafe extern "C" fn(*mut c_void, f64, f64, f64, f64, f64);
    type FnCairoClosePath = unsafe extern "C" fn(*mut c_void);

    type FnPangoCairoCreateLayout = unsafe extern "C" fn(*mut c_void) -> *mut c_void;
    type FnPangoCairoLayoutPath = unsafe extern "C" fn(*mut c_void, *mut c_void);
    type FnPangoFontDescNew = unsafe extern "C" fn() -> *mut c_void;
    type FnPangoFontDescFree = unsafe extern "C" fn(*mut c_void);
    type FnPangoFontDescSetFamily = unsafe extern "C" fn(*mut c_void, *const c_char);
    type FnPangoFontDescSetWeight = unsafe extern "C" fn(*mut c_void, c_int);
    type FnPangoFontDescSetAbsoluteSize = unsafe extern "C" fn(*mut c_void, f64);
    type FnPangoLayoutSetFontDesc = unsafe extern "C" fn(*mut c_void, *const c_void);
    type FnPangoLayoutSetText = unsafe extern "C" fn(*mut c_void, *const c_char, c_int);
    type FnPangoLayoutSetWidth = unsafe extern "C" fn(*mut c_void, c_int);
    type FnPangoLayoutSetAlignment = unsafe extern "C" fn(*mut c_void, c_int);
    type FnPangoLayoutSetEllipsize = unsafe extern "C" fn(*mut c_void, c_int);
    type FnPangoLayoutSetSingleParagraphMode = unsafe extern "C" fn(*mut c_void, c_int);
    type FnPangoLayoutGetPixelSize = unsafe extern "C" fn(*mut c_void, *mut c_int, *mut c_int);

    struct GtkCairoApi {
        idle_add: FnIdleAdd,
        timeout_add: FnTimeoutAdd,
        source_remove: FnSourceRemove,
        signal_connect_data: FnSignalConnectData,
        object_unref: FnObjectUnref,

        window_new: FnWindowNew,
        window_set_title: FnWindowSetTitle,
        window_set_decorated: FnWindowSetDecorated,
        window_set_keep_above: FnWindowSetKeepAbove,
        window_set_skip_taskbar: FnWindowSetSkipTaskbar,
        window_set_skip_pager: FnWindowSetSkipPager,
        window_set_accept_focus: FnWindowSetAcceptFocus,
        window_set_type_hint: FnWindowSetTypeHint,
        window_set_default_size: FnWindowSetDefaultSize,
        window_resize: FnWindowResize,
        window_move: FnWindowMove,
        window_get_position: FnWindowGetPosition,
        window_get_size: FnWindowGetSize,
        window_begin_move_drag: FnWindowBeginMoveDrag,
        drawing_area_new: FnDrawingAreaNew,
        container_add: FnContainerAdd,
        widget_set_app_paintable: FnWidgetSetAppPaintable,
        widget_get_screen: FnWidgetGetScreen,
        widget_set_visual: FnWidgetSetVisual,
        widget_add_events: FnWidgetAddEvents,
        widget_show_all: FnWidgetShowAll,
        widget_hide: FnWidgetHide,
        widget_destroy: FnWidgetDestroy,
        widget_queue_draw: FnWidgetQueueDraw,
        widget_get_window: FnWidgetGetWindow,
        widget_get_allocated_width: FnWidgetGetAllocatedWidth,
        widget_get_allocated_height: FnWidgetGetAllocatedHeight,

        screen_get_rgba_visual: FnScreenGetRgbaVisual,
        screen_is_composited: FnScreenIsComposited,
        display_get_default: FnDisplayGetDefault,
        display_get_n_monitors: FnDisplayGetNMonitors,
        display_get_monitor: FnDisplayGetMonitor,
        monitor_get_workarea: FnMonitorGetWorkarea,
        monitor_get_scale_factor: FnMonitorGetScaleFactor,
        monitor_is_primary: FnMonitorIsPrimary,
        monitor_get_model: FnMonitorGetModel,
        gdk_window_input_shape_combine_region: FnGdkWindowInputShapeCombineRegion,

        cairo_region_create: FnCairoRegionCreate,
        cairo_region_destroy: FnCairoRegionDestroy,
        cairo_save: FnCairoSave,
        cairo_restore: FnCairoRestore,
        cairo_set_operator: FnCairoSetOperator,
        cairo_set_source_rgba: FnCairoSetSourceRgba,
        cairo_paint: FnCairoPaint,
        cairo_move_to: FnCairoMoveTo,
        cairo_new_path: FnCairoNewPath,
        cairo_rectangle: FnCairoRectangle,
        cairo_clip: FnCairoClip,
        cairo_set_line_width: FnCairoSetLineWidth,
        cairo_set_line_join: FnCairoSetLineJoin,
        cairo_stroke_preserve: FnCairoStrokePreserve,
        cairo_fill: FnCairoFill,
        cairo_arc: FnCairoArc,
        cairo_close_path: FnCairoClosePath,

        pango_cairo_create_layout: FnPangoCairoCreateLayout,
        pango_cairo_layout_path: FnPangoCairoLayoutPath,
        pango_font_desc_new: FnPangoFontDescNew,
        pango_font_desc_free: FnPangoFontDescFree,
        pango_font_desc_set_family: FnPangoFontDescSetFamily,
        pango_font_desc_set_weight: FnPangoFontDescSetWeight,
        pango_font_desc_set_absolute_size: FnPangoFontDescSetAbsoluteSize,
        pango_layout_set_font_desc: FnPangoLayoutSetFontDesc,
        pango_layout_set_text: FnPangoLayoutSetText,
        pango_layout_set_width: FnPangoLayoutSetWidth,
        pango_layout_set_alignment: FnPangoLayoutSetAlignment,
        pango_layout_set_ellipsize: FnPangoLayoutSetEllipsize,
        pango_layout_set_single_paragraph_mode: FnPangoLayoutSetSingleParagraphMode,
        pango_layout_get_pixel_size: FnPangoLayoutGetPixelSize,
    }

    // SAFETY: All fields are immutable C function pointers loaded once from process-lifetime shared libraries.
    unsafe impl Send for GtkCairoApi {}
    unsafe impl Sync for GtkCairoApi {}

    unsafe fn dlopen_opt(lib: &str) -> *mut c_void {
        CString::new(lib)
            .ok()
            .map_or(std::ptr::null_mut(), |c| dlopen(c.as_ptr(), RTLD_LAZY))
    }

    unsafe fn load_sym<T>(
        primary: *mut c_void,
        fallback: *mut c_void,
        name: &str,
    ) -> Result<T, String> {
        let c = CString::new(name).map_err(|_| format!("invalid symbol {name}"))?;
        let mut ptr = if !primary.is_null() {
            dlsym(primary, c.as_ptr())
        } else {
            std::ptr::null_mut()
        };
        if ptr.is_null() && !fallback.is_null() {
            ptr = dlsym(fallback, c.as_ptr());
        }
        if ptr.is_null() {
            return Err(format!("missing GTK3/Cairo/Pango symbol {name}"));
        }
        Ok(std::mem::transmute_copy(&ptr))
    }

    fn load_api() -> Result<Arc<GtkCairoApi>, String> {
        unsafe {
            let gtk = dlopen_opt("libgtk-3.so.0");
            if gtk.is_null() {
                return Err("libgtk-3.so.0 not available on this Linux host".to_string());
            }
            let gdk = dlopen_opt("libgdk-3.so.0");
            let cairo = dlopen_opt("libcairo.so.2");
            let pango = dlopen_opt("libpango-1.0.so.0");
            let pangocairo = dlopen_opt("libpangocairo-1.0.so.0");
            let glib = dlopen_opt("libglib-2.0.so.0");
            let gobj = dlopen_opt("libgobject-2.0.so.0");

            Ok(Arc::new(GtkCairoApi {
                idle_add: load_sym(glib, gtk, "g_idle_add")?,
                timeout_add: load_sym(glib, gtk, "g_timeout_add")?,
                source_remove: load_sym(glib, gtk, "g_source_remove")?,
                signal_connect_data: load_sym(gobj, gtk, "g_signal_connect_data")?,
                object_unref: load_sym(gobj, gtk, "g_object_unref")?,

                window_new: load_sym(gtk, std::ptr::null_mut(), "gtk_window_new")?,
                window_set_title: load_sym(gtk, std::ptr::null_mut(), "gtk_window_set_title")?,
                window_set_decorated: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_decorated",
                )?,
                window_set_keep_above: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_keep_above",
                )?,
                window_set_skip_taskbar: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_skip_taskbar_hint",
                )?,
                window_set_skip_pager: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_skip_pager_hint",
                )?,
                window_set_accept_focus: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_accept_focus",
                )?,
                window_set_type_hint: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_type_hint",
                )?,
                window_set_default_size: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_set_default_size",
                )?,
                window_resize: load_sym(gtk, std::ptr::null_mut(), "gtk_window_resize")?,
                window_move: load_sym(gtk, std::ptr::null_mut(), "gtk_window_move")?,
                window_get_position: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_get_position",
                )?,
                window_get_size: load_sym(gtk, std::ptr::null_mut(), "gtk_window_get_size")?,
                window_begin_move_drag: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_window_begin_move_drag",
                )?,
                drawing_area_new: load_sym(gtk, std::ptr::null_mut(), "gtk_drawing_area_new")?,
                container_add: load_sym(gtk, std::ptr::null_mut(), "gtk_container_add")?,
                widget_set_app_paintable: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_widget_set_app_paintable",
                )?,
                widget_get_screen: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_get_screen")?,
                widget_set_visual: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_set_visual")?,
                widget_add_events: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_add_events")?,
                widget_show_all: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_show_all")?,
                widget_hide: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_hide")?,
                widget_destroy: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_destroy")?,
                widget_queue_draw: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_queue_draw")?,
                widget_get_window: load_sym(gtk, std::ptr::null_mut(), "gtk_widget_get_window")?,
                widget_get_allocated_width: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_widget_get_allocated_width",
                )?,
                widget_get_allocated_height: load_sym(
                    gtk,
                    std::ptr::null_mut(),
                    "gtk_widget_get_allocated_height",
                )?,

                screen_get_rgba_visual: load_sym(gdk, gtk, "gdk_screen_get_rgba_visual")?,
                screen_is_composited: load_sym(gdk, gtk, "gdk_screen_is_composited")?,
                display_get_default: load_sym(gdk, gtk, "gdk_display_get_default")?,
                display_get_n_monitors: load_sym(gdk, gtk, "gdk_display_get_n_monitors")?,
                display_get_monitor: load_sym(gdk, gtk, "gdk_display_get_monitor")?,
                monitor_get_workarea: load_sym(gdk, gtk, "gdk_monitor_get_workarea")?,
                monitor_get_scale_factor: load_sym(gdk, gtk, "gdk_monitor_get_scale_factor")?,
                monitor_is_primary: load_sym(gdk, gtk, "gdk_monitor_is_primary")?,
                monitor_get_model: load_sym(gdk, gtk, "gdk_monitor_get_model")?,
                gdk_window_input_shape_combine_region: load_sym(
                    gdk,
                    gtk,
                    "gdk_window_input_shape_combine_region",
                )?,

                cairo_region_create: load_sym(cairo, gtk, "cairo_region_create")?,
                cairo_region_destroy: load_sym(cairo, gtk, "cairo_region_destroy")?,
                cairo_save: load_sym(cairo, gtk, "cairo_save")?,
                cairo_restore: load_sym(cairo, gtk, "cairo_restore")?,
                cairo_set_operator: load_sym(cairo, gtk, "cairo_set_operator")?,
                cairo_set_source_rgba: load_sym(cairo, gtk, "cairo_set_source_rgba")?,
                cairo_paint: load_sym(cairo, gtk, "cairo_paint")?,
                cairo_move_to: load_sym(cairo, gtk, "cairo_move_to")?,
                cairo_new_path: load_sym(cairo, gtk, "cairo_new_path")?,
                cairo_rectangle: load_sym(cairo, gtk, "cairo_rectangle")?,
                cairo_clip: load_sym(cairo, gtk, "cairo_clip")?,
                cairo_set_line_width: load_sym(cairo, gtk, "cairo_set_line_width")?,
                cairo_set_line_join: load_sym(cairo, gtk, "cairo_set_line_join")?,
                cairo_stroke_preserve: load_sym(cairo, gtk, "cairo_stroke_preserve")?,
                cairo_fill: load_sym(cairo, gtk, "cairo_fill")?,
                cairo_arc: load_sym(cairo, gtk, "cairo_arc")?,
                cairo_close_path: load_sym(cairo, gtk, "cairo_close_path")?,

                pango_cairo_create_layout: load_sym(pangocairo, gtk, "pango_cairo_create_layout")?,
                pango_cairo_layout_path: load_sym(pangocairo, gtk, "pango_cairo_layout_path")?,
                pango_font_desc_new: load_sym(pango, gtk, "pango_font_description_new")?,
                pango_font_desc_free: load_sym(pango, gtk, "pango_font_description_free")?,
                pango_font_desc_set_family: load_sym(
                    pango,
                    gtk,
                    "pango_font_description_set_family",
                )?,
                pango_font_desc_set_weight: load_sym(
                    pango,
                    gtk,
                    "pango_font_description_set_weight",
                )?,
                pango_font_desc_set_absolute_size: load_sym(
                    pango,
                    gtk,
                    "pango_font_description_set_absolute_size",
                )?,
                pango_layout_set_font_desc: load_sym(
                    pango,
                    gtk,
                    "pango_layout_set_font_description",
                )?,
                pango_layout_set_text: load_sym(pango, gtk, "pango_layout_set_text")?,
                pango_layout_set_width: load_sym(pango, gtk, "pango_layout_set_width")?,
                pango_layout_set_alignment: load_sym(pango, gtk, "pango_layout_set_alignment")?,
                pango_layout_set_ellipsize: load_sym(pango, gtk, "pango_layout_set_ellipsize")?,
                pango_layout_set_single_paragraph_mode: load_sym(
                    pango,
                    gtk,
                    "pango_layout_set_single_paragraph_mode",
                )?,
                pango_layout_get_pixel_size: load_sym(pango, gtk, "pango_layout_get_pixel_size")?,
            }))
        }
    }

    /// 跨线程同步给 GTK 主线程的脏位掩码。
    struct SyncBus {
        api: Arc<GtkCairoApi>,
        shared: Arc<Shared>,
        ui_ptr: AtomicUsize,
        dirty_mask: AtomicU32,
        idle_queued: AtomicBool,
        shutdown: AtomicBool,
    }

    const MASK_VISIBILITY: u32 = 1 << 0;
    const MASK_LOCK: u32 = 1 << 1;
    const MASK_STYLE: u32 = 1 << 2;
    const MASK_LYRICS: u32 = 1 << 3;
    const MASK_CLOCK: u32 = 1 << 4;

    /// 仅在 GTK 主线程上访问的悬浮窗口状态。
    struct LinuxUi {
        bus: Arc<SyncBus>,
        window: *mut c_void,
        area: *mut c_void,
        interp: Interpolator,
        visible: bool,
        locked: bool,
        hovered: bool,
        positioned: bool,
        applying_placement: bool,
        last_height: i32,
        last_rect: Rect,
        tick_source_id: c_uint,
        placement_timer_id: c_uint,
    }

    impl LinuxUi {
        fn api(&self) -> &GtkCairoApi {
            &self.bus.api
        }

        fn query_monitors(&self) -> Vec<Monitor> {
            let api = self.api();
            let display = unsafe { (api.display_get_default)() };
            if display.is_null() {
                return Vec::new();
            }
            let count = unsafe { (api.display_get_n_monitors)(display) };
            let mut out = Vec::new();
            for i in 0..count.max(0) {
                let mon = unsafe { (api.display_get_monitor)(display, i) };
                if mon.is_null() {
                    continue;
                }
                let mut wa = GdkRectangle::default();
                unsafe { (api.monitor_get_workarea)(mon, &mut wa) };
                let scale = unsafe { (api.monitor_get_scale_factor)(mon) }.max(1);
                let primary = unsafe { (api.monitor_is_primary)(mon) } != 0;
                let model_ptr = unsafe { (api.monitor_get_model)(mon) };
                let model = if model_ptr.is_null() {
                    format!("monitor-{i}")
                } else {
                    unsafe { CStr::from_ptr(model_ptr) }
                        .to_string_lossy()
                        .into_owned()
                };
                out.push(Monitor {
                    key: format!("{model}:{}x{}@{scale}x", wa.width, wa.height),
                    work: Rect {
                        left: wa.x,
                        top: wa.y,
                        right: wa.x + wa.width,
                        bottom: wa.y + wa.height,
                    },
                    // GTK3 coordinates are already in logical pixels (DIPs).
                    scale: 1.0,
                    primary,
                });
            }
            out
        }

        fn apply_initial_placement(&mut self, height: i32) {
            let monitors = self.query_monitors();
            let resolved = {
                let st = self.bus.shared.state();
                st.placements.resolve(&monitors, |_| height)
            };
            let api = self.api();
            self.applying_placement = true;
            if let Some((_, rect)) = resolved {
                unsafe {
                    (api.window_resize)(self.window, rect.width().max(320), rect.height().max(56));
                    (api.window_move)(self.window, rect.left, rect.top);
                }
                self.last_rect = rect;
            } else {
                unsafe {
                    (api.window_resize)(self.window, 760, height.max(56));
                }
            }
            self.applying_placement = false;
            self.positioned = true;
            self.last_height = height;
        }

        fn apply_lock_input_shape(&self) {
            let api = self.api();
            let gdk_win = unsafe { (api.widget_get_window)(self.window) };
            if gdk_win.is_null() {
                return;
            }
            if self.locked {
                let empty_region = unsafe { (api.cairo_region_create)() };
                if !empty_region.is_null() {
                    unsafe {
                        (api.gdk_window_input_shape_combine_region)(gdk_win, empty_region, 0, 0);
                        (api.cairo_region_destroy)(empty_region);
                    }
                }
            } else {
                unsafe {
                    (api.gdk_window_input_shape_combine_region)(gdk_win, std::ptr::null(), 0, 0);
                }
            }
        }

        fn cancel_tick_timer(&mut self) {
            if self.tick_source_id != 0 {
                unsafe { (self.api().source_remove)(self.tick_source_id) };
                self.tick_source_id = 0;
            }
        }

        fn cancel_placement_timer(&mut self) {
            if self.placement_timer_id != 0 {
                unsafe { (self.api().source_remove)(self.placement_timer_id) };
                self.placement_timer_id = 0;
            }
        }

        fn schedule_next_tick(&mut self) {
            self.cancel_tick_timer();
            if !self.visible || self.bus.shutdown.load(Ordering::Acquire) {
                return;
            }
            let delay_ms: Option<u32> = {
                let st = self.bus.shared.state();
                if !st.clock.playing {
                    None
                } else {
                    let elapsed =
                        u64::try_from(st.clock_at.elapsed().as_millis()).unwrap_or(u64::MAX);
                    let pos = self.interp.position(st.clock, elapsed);
                    let view = crate::timeline::view(
                        st.doc.as_deref(),
                        st.clock.track_id,
                        pos,
                        st.style.two_line,
                    );
                    if view.animating {
                        Some(16)
                    } else {
                        view.next_change_in_ms.map(|ms| {
                            u32::try_from(ms.saturating_add(4))
                                .unwrap_or(10_000)
                                .clamp(16, 10_000)
                        })
                    }
                }
            };
            if let Some(ms) = delay_ms {
                let ptr = (self as *mut LinuxUi).cast::<c_void>();
                self.tick_source_id = unsafe { (self.api().timeout_add)(ms, on_tick_timer, ptr) };
            }
        }

        fn schedule_placement_commit(&mut self) {
            if self.applying_placement || !self.positioned || !self.visible {
                return;
            }
            self.cancel_placement_timer();
            let ptr = (self as *mut LinuxUi).cast::<c_void>();
            self.placement_timer_id =
                unsafe { (self.api().timeout_add)(220, on_placement_timer, ptr) };
        }

        fn commit_placement(&mut self) {
            self.placement_timer_id = 0;
            if self.applying_placement || !self.visible {
                return;
            }
            let api = self.api();
            let mut x: c_int = 0;
            let mut y: c_int = 0;
            let mut w: c_int = 0;
            let mut h: c_int = 0;
            unsafe {
                (api.window_get_position)(self.window, &mut x, &mut y);
                (api.window_get_size)(self.window, &mut w, &mut h);
            }
            let rect = Rect {
                left: x,
                top: y,
                right: x + w.max(320),
                bottom: y + h.max(56),
            };
            if rect == self.last_rect {
                return;
            }
            self.last_rect = rect;
            let monitors = self.query_monitors();
            if monitors.is_empty() {
                return;
            }
            let (cx, cy) = rect.center();
            let monitor = monitors
                .iter()
                .find(|m| m.work.contains(cx, cy))
                .or_else(|| monitors.iter().find(|m| m.primary))
                .unwrap_or(&monitors[0]);
            let json = {
                let mut st = self.bus.shared.state();
                st.placements.record(monitor, rect);
                st.placements.to_json()
            };
            self.bus.shared.emit(Event::PlacementChanged(json));
        }

        fn on_change(&mut self, mask: u32) {
            if self.bus.shutdown.load(Ordering::Acquire) {
                return;
            }
            let (want_visible, want_locked, desired_height) = {
                let st = self.bus.shared.state();
                (st.visible, st.locked, overlay_height_dip(&st.style))
            };

            let api = self.api();

            if (mask & MASK_STYLE) != 0 && self.positioned && desired_height != self.last_height {
                let mut w: c_int = 0;
                let mut h: c_int = 0;
                unsafe { (api.window_get_size)(self.window, &mut w, &mut h) };
                self.applying_placement = true;
                unsafe { (api.window_resize)(self.window, w.max(320), desired_height) };
                self.applying_placement = false;
                self.last_height = desired_height;
            }

            if (mask & MASK_VISIBILITY) != 0 || want_visible != self.visible {
                self.visible = want_visible;
                if want_visible {
                    if !self.positioned {
                        self.apply_initial_placement(desired_height);
                    }
                    unsafe { (api.widget_show_all)(self.window) };
                    self.locked = want_locked;
                    self.apply_lock_input_shape();
                } else {
                    self.cancel_tick_timer();
                    self.cancel_placement_timer();
                    unsafe { (api.widget_hide)(self.window) };
                }
            }

            if (mask & MASK_LOCK) != 0 || want_locked != self.locked {
                self.locked = want_locked;
                if self.locked {
                    self.hovered = false;
                }
                self.apply_lock_input_shape();
            }

            if self.visible {
                unsafe { (api.widget_queue_draw)(self.area) };
                self.schedule_next_tick();
            }
        }

        fn draw(&mut self, cr: *mut c_void) {
            let api = self.api();
            let width = unsafe { (api.widget_get_allocated_width)(self.area) }.max(1) as f64;
            let height = unsafe { (api.widget_get_allocated_height)(self.area) }.max(1) as f64;

            // 1. 清空为完全透明（RGBA alpha = 0）。
            unsafe {
                (api.cairo_save)(cr);
                (api.cairo_set_operator)(cr, CAIRO_OPERATOR_SOURCE);
                (api.cairo_set_source_rgba)(cr, 0.0, 0.0, 0.0, 0.0);
                (api.cairo_paint)(cr);
                (api.cairo_set_operator)(cr, CAIRO_OPERATOR_OVER);
            }

            // 2. 解锁悬停时绘制柔和圆角暗底，提示可拖动区域。
            if !self.locked && self.hovered {
                draw_rounded_rect(
                    api,
                    cr,
                    4.0,
                    4.0,
                    (width - 8.0).max(8.0),
                    (height - 8.0).max(8.0),
                    14.0,
                );
                unsafe {
                    (api.cairo_set_source_rgba)(cr, 0.07, 0.08, 0.11, 0.36);
                    (api.cairo_fill)(cr);
                }
            }

            // 3. 读取共享状态与当前插值歌词视图。
            let (style, primary_text, secondary_text, fill_ratio) = {
                let st = self.bus.shared.state();
                let elapsed = u64::try_from(st.clock_at.elapsed().as_millis()).unwrap_or(u64::MAX);
                let pos = self.interp.position(st.clock, elapsed);
                let view = crate::timeline::view(
                    st.doc.as_deref(),
                    st.clock.track_id,
                    pos,
                    st.style.two_line,
                );
                let ratio = karaoke_fill_ratio(&view);
                (
                    st.style.clone(),
                    view.primary.to_string(),
                    view.secondary.map(str::to_string),
                    ratio,
                )
            };

            let pad_x = 18.0;
            let avail_w = (width - pad_x * 2.0).max(60.0);
            let family = effective_font_family(&style);
            let stroke_w = stroke_width_dip(style.font_size);

            let primary_h = draw_lyric_line(
                api,
                cr,
                &primary_text,
                family,
                f64::from(style.font_size),
                style.bold,
                pad_x,
                f64::from(TOP_PADDING_DIP),
                avail_w,
                argb_to_rgba(style.sung_color, style.opacity),
                argb_to_rgba(style.unsung_color, style.opacity),
                argb_to_rgba(style.outline_color, style.opacity),
                stroke_w,
                fill_ratio,
            );

            if style.two_line {
                if let Some(sec) = secondary_text.as_deref() {
                    if !sec.trim().is_empty() {
                        let sec_size = f64::from(style.font_size * SECONDARY_RATIO);
                        let sec_top =
                            f64::from(TOP_PADDING_DIP) + primary_h + f64::from(LINE_GAP_DIP);
                        let sec_color = argb_to_rgba(style.unsung_color, style.opacity * 0.86);
                        let sec_outline = argb_to_rgba(style.outline_color, style.opacity * 0.90);
                        let _ = draw_lyric_line(
                            api,
                            cr,
                            sec,
                            family,
                            sec_size,
                            false,
                            pad_x,
                            sec_top,
                            avail_w,
                            sec_color,
                            sec_color,
                            sec_outline,
                            (stroke_w * 0.72).max(1.5),
                            0.0,
                        );
                    }
                }
            }

            unsafe { (api.cairo_restore)(cr) };
        }
    }

    fn draw_rounded_rect(
        api: &GtkCairoApi,
        cr: *mut c_void,
        x: f64,
        y: f64,
        w: f64,
        h: f64,
        r: f64,
    ) {
        let radius = r.min(w / 2.0).min(h / 2.0).max(0.0);
        let pi = std::f64::consts::PI;
        unsafe {
            (api.cairo_new_path)(cr);
            (api.cairo_arc)(cr, x + w - radius, y + radius, radius, -pi / 2.0, 0.0);
            (api.cairo_arc)(cr, x + w - radius, y + h - radius, radius, 0.0, pi / 2.0);
            (api.cairo_arc)(cr, x + radius, y + h - radius, radius, pi / 2.0, pi);
            (api.cairo_arc)(cr, x + radius, y + radius, radius, pi, 1.5 * pi);
            (api.cairo_close_path)(cr);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn draw_lyric_line(
        api: &GtkCairoApi,
        cr: *mut c_void,
        text: &str,
        family: &str,
        font_px: f64,
        bold: bool,
        x: f64,
        y: f64,
        avail_w: f64,
        sung_rgba: (f64, f64, f64, f64),
        unsung_rgba: (f64, f64, f64, f64),
        outline_rgba: (f64, f64, f64, f64),
        stroke_w: f64,
        fill_ratio: f64,
    ) -> f64 {
        let layout = unsafe { (api.pango_cairo_create_layout)(cr) };
        if layout.is_null() {
            return font_px * 1.4;
        }
        let desc = unsafe { (api.pango_font_desc_new)() };
        if !desc.is_null() {
            if let Ok(c_fam) = CString::new(family) {
                unsafe { (api.pango_font_desc_set_family)(desc, c_fam.as_ptr()) };
            }
            unsafe {
                (api.pango_font_desc_set_weight)(
                    desc,
                    if bold {
                        PANGO_WEIGHT_BOLD
                    } else {
                        PANGO_WEIGHT_NORMAL
                    },
                );
                (api.pango_font_desc_set_absolute_size)(desc, font_px * f64::from(PANGO_SCALE));
                (api.pango_layout_set_font_desc)(layout, desc);
                (api.pango_font_desc_free)(desc);
            }
        }

        unsafe {
            (api.pango_layout_set_single_paragraph_mode)(layout, 1);
            (api.pango_layout_set_alignment)(layout, PANGO_ALIGN_CENTER);
            (api.pango_layout_set_ellipsize)(layout, PANGO_ELLIPSIZE_END);
            (api.pango_layout_set_width)(
                layout,
                (avail_w * f64::from(PANGO_SCALE)).round() as c_int,
            );
            (api.pango_layout_set_text)(
                layout,
                text.as_ptr().cast::<c_char>(),
                text.len() as c_int,
            );
        }

        let mut text_w: c_int = 0;
        let mut text_h: c_int = 0;
        unsafe { (api.pango_layout_get_pixel_size)(layout, &mut text_w, &mut text_h) };
        let line_h = f64::from(text_h).max(font_px * 1.25);

        // 1. 柔和投影（垂直下移 2 DIP）。
        unsafe {
            (api.cairo_save)(cr);
            (api.cairo_new_path)(cr);
            (api.cairo_move_to)(cr, x, y + 2.0);
            (api.pango_cairo_layout_path)(cr, layout);
            (api.cairo_set_source_rgba)(
                cr,
                outline_rgba.0,
                outline_rgba.1,
                outline_rgba.2,
                (outline_rgba.3 * 0.55).clamp(0.0, 1.0),
            );
            (api.cairo_fill)(cr);
            (api.cairo_restore)(cr);
        }

        // 2. 描边 + 底色填充（未唱色或整行色）。
        let base_color = if fill_ratio >= 0.999 {
            sung_rgba
        } else {
            unsung_rgba
        };
        unsafe {
            (api.cairo_save)(cr);
            (api.cairo_new_path)(cr);
            (api.cairo_move_to)(cr, x, y);
            (api.pango_cairo_layout_path)(cr, layout);
            (api.cairo_set_line_width)(cr, stroke_w);
            (api.cairo_set_line_join)(cr, CAIRO_LINE_JOIN_ROUND);
            (api.cairo_set_source_rgba)(
                cr,
                outline_rgba.0,
                outline_rgba.1,
                outline_rgba.2,
                outline_rgba.3,
            );
            (api.cairo_stroke_preserve)(cr);
            (api.cairo_set_source_rgba)(cr, base_color.0, base_color.1, base_color.2, base_color.3);
            (api.cairo_fill)(cr);
            (api.cairo_restore)(cr);
        }

        // 3. 卡拉 OK 逐字进度裁剪填充（仅部分高亮时绘制）。
        if fill_ratio > 0.001 && fill_ratio < 0.999 && text_w > 0 {
            let rendered_w = f64::from(text_w).min(avail_w);
            let text_left = x + (avail_w - rendered_w) * 0.5;
            let clip_w = rendered_w * fill_ratio;
            unsafe {
                (api.cairo_save)(cr);
                (api.cairo_rectangle)(cr, text_left, y - 4.0, clip_w, line_h + 12.0);
                (api.cairo_clip)(cr);
                (api.cairo_new_path)(cr);
                (api.cairo_move_to)(cr, x, y);
                (api.pango_cairo_layout_path)(cr, layout);
                (api.cairo_set_source_rgba)(cr, sung_rgba.0, sung_rgba.1, sung_rgba.2, sung_rgba.3);
                (api.cairo_fill)(cr);
                (api.cairo_restore)(cr);
            }
        }

        unsafe { (api.object_unref)(layout) };
        line_h
    }

    unsafe extern "C" fn on_draw(
        _widget: *mut c_void,
        cr: *mut c_void,
        user_data: *mut c_void,
    ) -> c_int {
        if cr.is_null() || user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return 0;
        }
        ui.draw(cr);
        0
    }

    unsafe extern "C" fn on_realize(_widget: *mut c_void, user_data: *mut c_void) {
        if user_data.is_null() {
            return;
        }
        let ui = unsafe { &*user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return;
        }
        ui.apply_lock_input_shape();
    }

    unsafe extern "C" fn on_button_press(
        _widget: *mut c_void,
        event: *mut GdkEventButton,
        user_data: *mut c_void,
    ) -> c_int {
        if event.is_null() || user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return 0;
        }
        let ev = unsafe { &*event };
        if !ui.locked && ev.button == 1 {
            unsafe {
                (ui.api().window_begin_move_drag)(
                    ui.window,
                    ev.button as c_int,
                    ev.x_root.round() as c_int,
                    ev.y_root.round() as c_int,
                    ev.time,
                );
            }
            return 1;
        }
        0
    }

    unsafe extern "C" fn on_configure_event(
        _widget: *mut c_void,
        _event: *mut c_void,
        user_data: *mut c_void,
    ) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return 0;
        }
        ui.schedule_placement_commit();
        0
    }

    unsafe extern "C" fn on_enter_notify(
        _widget: *mut c_void,
        _event: *mut c_void,
        user_data: *mut c_void,
    ) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return 0;
        }
        if !ui.locked && !ui.hovered {
            ui.hovered = true;
            unsafe { (ui.api().widget_queue_draw)(ui.area) };
        }
        0
    }

    unsafe extern "C" fn on_leave_notify(
        _widget: *mut c_void,
        _event: *mut c_void,
        user_data: *mut c_void,
    ) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return 0;
        }
        if ui.hovered {
            ui.hovered = false;
            unsafe { (ui.api().widget_queue_draw)(ui.area) };
        }
        0
    }

    unsafe extern "C" fn on_delete_event(
        _widget: *mut c_void,
        _event: *mut c_void,
        user_data: *mut c_void,
    ) -> c_int {
        if user_data.is_null() {
            return 1;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        if ui.bus.shutdown.load(Ordering::Acquire) {
            return 1;
        }
        ui.visible = false;
        ui.cancel_tick_timer();
        ui.cancel_placement_timer();
        ui.bus.shared.state().visible = false;
        unsafe { (ui.api().widget_hide)(ui.window) };
        ui.bus.shared.emit(Event::Closed);
        // 返回 TRUE 阻止销毁窗口，便于下次再次 show。
        1
    }

    unsafe extern "C" fn on_tick_timer(user_data: *mut c_void) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        ui.tick_source_id = 0;
        if ui.visible && !ui.bus.shutdown.load(Ordering::Acquire) {
            unsafe { (ui.api().widget_queue_draw)(ui.area) };
            ui.schedule_next_tick();
        }
        0
    }

    unsafe extern "C" fn on_placement_timer(user_data: *mut c_void) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let ui = unsafe { &mut *user_data.cast::<LinuxUi>() };
        ui.commit_placement();
        0
    }

    unsafe extern "C" fn on_idle_apply(user_data: *mut c_void) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let bus = unsafe { Arc::from_raw(user_data.cast::<SyncBus>()) };
        bus.idle_queued.store(false, Ordering::Release);
        if bus.shutdown.load(Ordering::Acquire) {
            return 0;
        }
        let mask = bus.dirty_mask.swap(0, Ordering::AcqRel);
        let ptr = bus.ui_ptr.load(Ordering::Acquire) as *mut LinuxUi;
        if !ptr.is_null() && mask != 0 {
            let ui = unsafe { &mut *ptr };
            ui.on_change(mask);
        }
        0
    }

    unsafe extern "C" fn on_idle_teardown(user_data: *mut c_void) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let bus = unsafe { Arc::from_raw(user_data.cast::<SyncBus>()) };
        let raw = bus.ui_ptr.swap(0, Ordering::AcqRel);
        if raw != 0 {
            let mut ui = unsafe { Box::from_raw(raw as *mut LinuxUi) };
            ui.cancel_tick_timer();
            ui.cancel_placement_timer();
            if !ui.window.is_null() {
                unsafe { (ui.api().widget_destroy)(ui.window) };
                ui.window = std::ptr::null_mut();
                ui.area = std::ptr::null_mut();
            }
        }
        0
    }

    struct InitRequest {
        bus: Arc<SyncBus>,
        ready_tx: mpsc::SyncSender<Result<(), String>>,
    }

    unsafe fn connect_signal(
        api: &GtkCairoApi,
        instance: *mut c_void,
        name: &str,
        cb: *const c_void,
        data: *mut c_void,
    ) {
        if let Ok(c_name) = CString::new(name) {
            (api.signal_connect_data)(instance, c_name.as_ptr(), cb, data, std::ptr::null_mut(), 0);
        }
    }

    unsafe extern "C" fn on_idle_init(user_data: *mut c_void) -> c_int {
        if user_data.is_null() {
            return 0;
        }
        let req = unsafe { Box::from_raw(user_data.cast::<InitRequest>()) };
        let bus = req.bus;
        let api = &bus.api;

        let win = unsafe { (api.window_new)(GTK_WINDOW_TOPLEVEL) };
        if win.is_null() {
            let _ = req
                .ready_tx
                .send(Err("gtk_window_new returned null".to_string()));
            return 0;
        }

        if let Ok(title) = CString::new("Lekis Lyrics") {
            unsafe { (api.window_set_title)(win, title.as_ptr()) };
        }
        unsafe {
            (api.widget_set_app_paintable)(win, 1);
            let screen = (api.widget_get_screen)(win);
            if !screen.is_null() && (api.screen_is_composited)(screen) != 0 {
                let visual = (api.screen_get_rgba_visual)(screen);
                if !visual.is_null() {
                    (api.widget_set_visual)(win, visual);
                }
            }
            (api.window_set_decorated)(win, 0);
            (api.window_set_keep_above)(win, 1);
            (api.window_set_skip_taskbar)(win, 1);
            (api.window_set_skip_pager)(win, 1);
            (api.window_set_accept_focus)(win, 0);
            (api.window_set_type_hint)(win, GDK_WINDOW_TYPE_HINT_UTILITY);
            (api.window_set_default_size)(win, 760, 108);
            (api.widget_add_events)(
                win,
                GDK_BUTTON_PRESS_MASK
                    | GDK_BUTTON_RELEASE_MASK
                    | GDK_POINTER_MOTION_MASK
                    | GDK_ENTER_NOTIFY_MASK
                    | GDK_LEAVE_NOTIFY_MASK,
            );
        }

        let area = unsafe { (api.drawing_area_new)() };
        if area.is_null() {
            unsafe { (api.widget_destroy)(win) };
            let _ = req
                .ready_tx
                .send(Err("gtk_drawing_area_new returned null".to_string()));
            return 0;
        }
        unsafe {
            (api.widget_set_app_paintable)(area, 1);
            (api.container_add)(win, area);
        }

        let ui = Box::new(LinuxUi {
            bus: bus.clone(),
            window: win,
            area,
            interp: Interpolator::default(),
            visible: false,
            locked: false,
            hovered: false,
            positioned: false,
            applying_placement: false,
            last_height: 108,
            last_rect: Rect::default(),
            tick_source_id: 0,
            placement_timer_id: 0,
        });
        let ui_raw = Box::into_raw(ui);
        let ui_void = ui_raw.cast::<c_void>();

        unsafe {
            connect_signal(api, area, "draw", on_draw as *const c_void, ui_void);
            connect_signal(api, win, "realize", on_realize as *const c_void, ui_void);
            connect_signal(
                api,
                win,
                "button-press-event",
                on_button_press as *const c_void,
                ui_void,
            );
            connect_signal(
                api,
                win,
                "configure-event",
                on_configure_event as *const c_void,
                ui_void,
            );
            connect_signal(
                api,
                win,
                "enter-notify-event",
                on_enter_notify as *const c_void,
                ui_void,
            );
            connect_signal(
                api,
                win,
                "leave-notify-event",
                on_leave_notify as *const c_void,
                ui_void,
            );
            connect_signal(
                api,
                win,
                "delete-event",
                on_delete_event as *const c_void,
                ui_void,
            );
        }

        bus.ui_ptr.store(ui_raw as usize, Ordering::Release);
        let _ = req.ready_tx.send(Ok(()));

        // 处理创建前已经到达的初始状态（可见性 / 锁定 / 样式）。
        let initial_mask =
            bus.dirty_mask.swap(0, Ordering::AcqRel) | MASK_VISIBILITY | MASK_LOCK | MASK_STYLE;
        unsafe { (*ui_raw).on_change(initial_mask) };
        0
    }

    pub(crate) struct LinuxPlatform {
        bus: Arc<SyncBus>,
    }

    impl Platform for LinuxPlatform {
        fn notify(&self, change: Change) {
            if self.bus.shutdown.load(Ordering::Acquire) {
                return;
            }
            let bit = match change {
                Change::Visibility => MASK_VISIBILITY,
                Change::Lock => MASK_LOCK,
                Change::Style => MASK_STYLE,
                Change::Lyrics => MASK_LYRICS,
                Change::Clock => MASK_CLOCK,
            };
            self.bus.dirty_mask.fetch_or(bit, Ordering::AcqRel);
            if !self.bus.idle_queued.swap(true, Ordering::AcqRel) {
                let raw = Arc::into_raw(self.bus.clone()).cast_mut().cast::<c_void>();
                unsafe { (self.bus.api.idle_add)(on_idle_apply, raw) };
            }
        }
    }

    impl Drop for LinuxPlatform {
        fn drop(&mut self) {
            self.bus.shutdown.store(true, Ordering::Release);
            let raw = Arc::into_raw(self.bus.clone()).cast_mut().cast::<c_void>();
            unsafe { (self.bus.api.idle_add)(on_idle_teardown, raw) };
        }
    }

    pub(crate) fn start(shared: Arc<Shared>) -> Result<LinuxPlatform, String> {
        if std::env::var_os("DISPLAY").is_none() && std::env::var_os("WAYLAND_DISPLAY").is_none() {
            return Err("no graphical DISPLAY/WAYLAND_DISPLAY found".to_string());
        }
        let api = load_api()?;
        let bus = Arc::new(SyncBus {
            api,
            shared,
            ui_ptr: AtomicUsize::new(0),
            dirty_mask: AtomicU32::new(0),
            idle_queued: AtomicBool::new(false),
            shutdown: AtomicBool::new(false),
        });

        let (ready_tx, ready_rx) = mpsc::sync_channel::<Result<(), String>>(1);
        let req = Box::new(InitRequest {
            bus: bus.clone(),
            ready_tx,
        });
        unsafe {
            (bus.api.idle_add)(on_idle_init, Box::into_raw(req).cast::<c_void>());
        }

        match ready_rx.recv_timeout(Duration::from_secs(3)) {
            Ok(Ok(())) => Ok(LinuxPlatform { bus }),
            Ok(Err(e)) => Err(e),
            Err(_) => {
                bus.shutdown.store(true, Ordering::Release);
                Err("GTK3 main loop did not respond within timeout".to_string())
            }
        }
    }
}

#[cfg(target_os = "linux")]
pub(crate) use gtk_backend::start;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{Line, LyricsDoc, Word};
    use crate::timeline;

    #[test]
    fn argb_unpacking_applies_opacity_cleanly() {
        let (r, g, b, a) = argb_to_rgba(0x80FF_8000, 0.5);
        assert!((r - 1.0).abs() < 1e-6);
        assert!((g - (128.0 / 255.0)).abs() < 1e-6);
        assert!(b.abs() < 1e-6);
        assert!((a - (128.0 / 255.0) * 0.5).abs() < 1e-6);
    }

    #[test]
    fn overlay_height_scales_with_font_and_two_line_mode() {
        let single = Style {
            font_size: 36.0,
            two_line: false,
            ..Style::default()
        };
        let dual = Style {
            two_line: true,
            ..single.clone()
        };
        assert!(overlay_height_dip(&dual) > overlay_height_dip(&single));
        assert!(overlay_height_dip(&single) >= 56);
        assert!((stroke_width_dip(16.0) - 2.0).abs() < 1e-6);
        assert!((stroke_width_dip(72.0) - 4.6).abs() < 1e-6);
    }

    #[test]
    fn effective_font_family_falls_back_to_sans() {
        let default_style = Style::default();
        assert_eq!(effective_font_family(&default_style), "Sans");
        let custom = Style {
            font_family: "  Noto Sans CJK SC ".to_string(),
            ..Style::default()
        };
        assert_eq!(effective_font_family(&custom), "Noto Sans CJK SC");
    }

    #[test]
    fn karaoke_fill_ratio_tracks_partial_word_progress() {
        let doc = LyricsDoc {
            track_id: Some(1),
            title: "Song".into(),
            artist: "Artist".into(),
            synced: true,
            lines: vec![Line {
                start_ms: 0,
                text: "ABCD".into(),
                translation: None,
                words: vec![
                    Word {
                        start_ms: 0,
                        end_ms: 1000,
                        text: "AB".into(),
                    },
                    Word {
                        start_ms: 1000,
                        end_ms: 2000,
                        text: "CD".into(),
                    },
                ],
            }],
        };
        let v = timeline::view(Some(&doc), Some(1), 1500, false);
        assert!((karaoke_fill_ratio(&v) - 0.75).abs() < 1e-3);
    }
}
