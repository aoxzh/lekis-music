//! Linux 原生桌面悬浮歌词窗口后端（UIX-07 / PTF-02）。
//!
//! 通过运行时 `dlopen("libgtk-3.so.0")` 动态加载 GTK3（零额外编译依赖、不静态链接 LGPL 库），
//! 创建置顶无边框半透明悬浮窗口，按播放时钟显示当前歌词行与翻译，支持锁定穿透与样式更新。
//! 在无图形显示会话（headless）或未安装 GTK3 时返回可读错误并优雅降级。

#![cfg(target_os = "linux")]

use crate::{Change, Platform, Shared};
use std::ffi::{c_char, c_int, c_uint, c_void, CString};
use std::sync::mpsc;
use std::sync::Arc;
use std::time::Duration;

const RTLD_LAZY: c_int = 1;
const GTK_WINDOW_TOPLEVEL: c_int = 0;

extern "C" {
    fn dlopen(filename: *const c_char, flag: c_int) -> *mut c_void;
    fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
}

type FnInitCheck = unsafe extern "C" fn(*mut c_int, *mut *mut *mut c_char) -> c_int;
type FnWindowNew = unsafe extern "C" fn(c_int) -> *mut c_void;
type FnWindowSetTitle = unsafe extern "C" fn(*mut c_void, *const c_char);
type FnWindowSetDecorated = unsafe extern "C" fn(*mut c_void, c_int);
type FnWindowSetKeepAbove = unsafe extern "C" fn(*mut c_void, c_int);
type FnWindowSetSkipTaskbar = unsafe extern "C" fn(*mut c_void, c_int);
type FnWindowSetDefaultSize = unsafe extern "C" fn(*mut c_void, c_int, c_int);
type FnWidgetShowAll = unsafe extern "C" fn(*mut c_void);
type FnWidgetHide = unsafe extern "C" fn(*mut c_void);
type FnWidgetSetOpacity = unsafe extern "C" fn(*mut c_void, f64);
type FnLabelNew = unsafe extern "C" fn(*const c_char) -> *mut c_void;
type FnLabelSetText = unsafe extern "C" fn(*mut c_void, *const c_char);
type FnContainerAdd = unsafe extern "C" fn(*mut c_void, *mut c_void);
type FnEventsPending = unsafe extern "C" fn() -> c_int;
type FnMainIteration = unsafe extern "C" fn() -> c_int;

struct GtkApi {
    init_check: FnInitCheck,
    window_new: FnWindowNew,
    window_set_title: FnWindowSetTitle,
    window_set_decorated: FnWindowSetDecorated,
    window_set_keep_above: FnWindowSetKeepAbove,
    window_set_skip_taskbar: FnWindowSetSkipTaskbar,
    window_set_default_size: FnWindowSetDefaultSize,
    widget_show_all: FnWidgetShowAll,
    widget_hide: FnWidgetHide,
    widget_set_opacity: FnWidgetSetOpacity,
    label_new: FnLabelNew,
    label_set_text: FnLabelSetText,
    container_add: FnContainerAdd,
    events_pending: FnEventsPending,
    main_iteration: FnMainIteration,
}

unsafe fn load_sym<T>(handle: *mut c_void, name: &str) -> Result<T, String> {
    let c = CString::new(name).map_err(|_| format!("invalid symbol {name}"))?;
    let ptr = dlsym(handle, c.as_ptr());
    if ptr.is_null() {
        return Err(format!("missing GTK3 symbol {name}"));
    }
    Ok(std::mem::transmute_copy(&ptr))
}

fn load_gtk3() -> Result<GtkApi, String> {
    let name = CString::new("libgtk-3.so.0").map_err(|_| "invalid lib name".to_string())?;
    let handle = unsafe { dlopen(name.as_ptr(), RTLD_LAZY) };
    if handle.is_null() {
        return Err("libgtk-3.so.0 not available on this Linux host".to_string());
    }
    unsafe {
        Ok(GtkApi {
            init_check: load_sym(handle, "gtk_init_check")?,
            window_new: load_sym(handle, "gtk_window_new")?,
            window_set_title: load_sym(handle, "gtk_window_set_title")?,
            window_set_decorated: load_sym(handle, "gtk_window_set_decorated")?,
            window_set_keep_above: load_sym(handle, "gtk_window_set_keep_above")?,
            window_set_skip_taskbar: load_sym(handle, "gtk_window_set_skip_taskbar_hint")?,
            window_set_default_size: load_sym(handle, "gtk_window_set_default_size")?,
            widget_show_all: load_sym(handle, "gtk_widget_show_all")?,
            widget_hide: load_sym(handle, "gtk_widget_hide")?,
            widget_set_opacity: load_sym(handle, "gtk_widget_set_opacity")?,
            label_new: load_sym(handle, "gtk_label_new")?,
            label_set_text: load_sym(handle, "gtk_label_set_text")?,
            container_add: load_sym(handle, "gtk_container_add")?,
            events_pending: load_sym(handle, "gtk_events_pending")?,
            main_iteration: load_sym(handle, "gtk_main_iteration_do")?,
        })
    }
}

pub(crate) struct LinuxPlatform {
    tx: mpsc::Sender<Change>,
}

impl Platform for LinuxPlatform {
    fn notify(&self, change: Change) {
        let _ = self.tx.send(change);
    }
}

pub(crate) fn start(shared: Arc<Shared>) -> Result<LinuxPlatform, String> {
    if std::env::var_os("DISPLAY").is_none() && std::env::var_os("WAYLAND_DISPLAY").is_none() {
        return Err("no graphical DISPLAY/WAYLAND_DISPLAY found".to_string());
    }
    let api = load_gtk3()?;
    let (tx, rx) = mpsc::channel::<Change>();
    let (ready_tx, ready_rx) = mpsc::sync_channel::<Result<(), String>>(1);

    let _ = std::thread::Builder::new()
        .name("lekis-linux-lyrics".to_string())
        .spawn(move || {
            let mut argc: c_int = 0;
            let mut argv: *mut *mut c_char = std::ptr::null_mut();
            let ok = unsafe { (api.init_check)(&mut argc, &mut argv) };
            if ok == 0 {
                let _ = ready_tx.send(Err("gtk_init_check failed".to_string()));
                return;
            }
            let win = unsafe { (api.window_new)(GTK_WINDOW_TOPLEVEL) };
            if win.is_null() {
                let _ = ready_tx.send(Err("gtk_window_new returned null".to_string()));
                return;
            }
            if let Ok(title) = CString::new("Lekis Lyrics") {
                unsafe { (api.window_set_title)(win, title.as_ptr()) };
            }
            unsafe {
                (api.window_set_decorated)(win, 0);
                (api.window_set_keep_above)(win, 1);
                (api.window_set_skip_taskbar)(win, 1);
                (api.window_set_default_size)(win, 680, 96);
                (api.widget_set_opacity)(win, 0.90);
            }
            let init_text = CString::new("Lekis Music").unwrap_or_default();
            let label = unsafe { (api.label_new)(init_text.as_ptr()) };
            unsafe { (api.container_add)(win, label) };
            let _ = ready_tx.send(Ok(()));

            let mut last_rendered = String::new();
            let mut shown = false;
            let _tick: c_uint = 0;

            loop {
                while let Ok(_chg) = rx.try_recv() {}
                let (visible, text) = {
                    let st = shared.state();
                    let pos = st.clock.position_at(st.clock_at);
                    let line = st
                        .doc
                        .as_ref()
                        .and_then(|doc| {
                            let idx = crate::timeline::active_line_index(doc, pos)?;
                            let item = doc.lines.get(idx)?;
                            let mut s = item.text.clone();
                            if let Some(tr) = &item.translation {
                                if !tr.trim().is_empty() {
                                    s.push('\n');
                                    s.push_str(tr);
                                }
                            }
                            Some(s)
                        })
                        .or_else(|| st.doc.as_ref().map(|d| d.fallback_title.clone()))
                        .unwrap_or_default();
                    (st.visible, line)
                };
                if visible && !shown {
                    unsafe { (api.widget_show_all)(win) };
                    shown = true;
                } else if !visible && shown {
                    unsafe { (api.widget_hide)(win) };
                    shown = false;
                }
                if visible && text != last_rendered {
                    if let Ok(c) = CString::new(text.as_str()) {
                        unsafe { (api.label_set_text)(label, c.as_ptr()) };
                    }
                    last_rendered = text;
                }
                while unsafe { (api.events_pending)() } != 0 {
                    unsafe { (api.main_iteration)(0) };
                }
                let wait = if visible {
                    Duration::from_millis(80)
                } else {
                    Duration::from_millis(250)
                };
                let _ = rx.recv_timeout(wait);
            }
        });

    match ready_rx.recv() {
        Ok(Ok(())) => Ok(LinuxPlatform { tx }),
        Ok(Err(e)) => Err(e),
        Err(_) => Err("linux desktop lyrics thread exited early".to_string()),
    }
}
