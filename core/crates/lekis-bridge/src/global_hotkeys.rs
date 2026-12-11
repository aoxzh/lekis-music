//! 桌面端全局快捷键监听（即使窗口在后台或最小化到托盘也可生效）。
//!
//! Windows 实现基于原生 Win32 `RegisterHotKey` + 独立消息循环线程：
//! - `Ctrl+Alt+P`：播放 / 暂停 (`play_pause`)
//! - `Ctrl+Alt+Right`：下一首 (`next`)
//! - `Ctrl+Alt+Left`：上一首 (`previous`)
//! - `Ctrl+Alt+L`：收藏 / 取消喜欢当前曲目 (`toggle_loved`)
//! - `Ctrl+Alt+D`：显示 / 隐藏桌面歌词 (`toggle_lyrics`)
//! - `Ctrl+Alt+K`：锁定 / 解锁桌面歌词穿透 (`toggle_lyrics_lock`)

use crate::frb_generated::StreamSink;

#[cfg(target_os = "windows")]
pub fn subscribe(sink: StreamSink<String>) {
    use std::sync::atomic::{AtomicBool, Ordering};
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        RegisterHotKey, UnregisterHotKey, HOT_KEY_MODIFIERS, MOD_ALT, MOD_CONTROL, MOD_NOREPEAT,
        VK_D, VK_K, VK_L, VK_LEFT, VK_P, VK_RIGHT,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GetMessageW, MSG, WM_HOTKEY};

    static STARTED: AtomicBool = AtomicBool::new(false);
    if STARTED.swap(true, Ordering::AcqRel) {
        return;
    }

    let _ = std::thread::Builder::new()
        .name("lekis-global-hotkeys".to_string())
        .spawn(move || {
            let mods: HOT_KEY_MODIFIERS = MOD_CONTROL | MOD_ALT | MOD_NOREPEAT;
            let specs: &[(i32, u32, &str)] = &[
                (1, u32::from(VK_P.0), "play_pause"),
                (2, u32::from(VK_RIGHT.0), "next"),
                (3, u32::from(VK_LEFT.0), "previous"),
                (4, u32::from(VK_L.0), "toggle_loved"),
                (5, u32::from(VK_D.0), "toggle_lyrics"),
                (6, u32::from(VK_K.0), "toggle_lyrics_lock"),
            ];
            let mut registered = Vec::new();
            for &(id, vk, _) in specs {
                // SAFETY: `RegisterHotKey` with NULL HWND binds to this dedicated thread's queue.
                if unsafe { RegisterHotKey(Some(HWND::default()), id, mods, vk) }.is_ok() {
                    registered.push(id);
                }
            }
            let mut msg = MSG::default();
            // SAFETY: blocking Win32 message loop for this thread's registered hotkeys.
            while unsafe { GetMessageW(&mut msg, None, 0, 0) }.as_bool() {
                if msg.message == WM_HOTKEY {
                    let id = msg.wParam.0 as i32;
                    if let Some(&(_, _, action)) = specs.iter().find(|s| s.0 == id) {
                        if sink.add(action.to_string()).is_err() {
                            break;
                        }
                    }
                }
            }
            for id in registered {
                // SAFETY: matching cleanup for IDs registered on this thread.
                let _ = unsafe { UnregisterHotKey(Some(HWND::default()), id) };
            }
            STARTED.store(false, Ordering::Release);
        });
}

#[cfg(target_os = "macos")]
pub fn subscribe(sink: StreamSink<String>) {
    // macOS Carbon 全局快捷键（Beta，Cmd+Option+P/Right/Left/L/D/K，UIX-09）。
    use core::ffi::c_void;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::OnceLock;

    static STARTED: AtomicBool = AtomicBool::new(false);
    static SINK: OnceLock<StreamSink<String>> = OnceLock::new();
    if STARTED.swap(true, Ordering::AcqRel) {
        return;
    }
    let _ = SINK.set(sink);

    #[repr(C)]
    #[derive(Clone, Copy)]
    #[allow(dead_code)]
    struct EventTypeSpec {
        event_class: u32,
        event_kind: u32,
    }
    #[repr(C)]
    #[derive(Clone, Copy)]
    struct EventHotKeyID {
        signature: u32,
        id: u32,
    }
    const K_EVENT_CLASS_KEYBOARD: u32 = u32::from_be_bytes(*b"keyb");
    const K_EVENT_HOT_KEY_PRESSED: u32 = 5;
    const K_EVENT_PARAM_DIRECT_OBJECT: u32 = u32::from_be_bytes(*b"----");
    const TYPE_EVENT_HOT_KEY_ID: u32 = u32::from_be_bytes(*b"hkid");
    const CMD_KEY: u32 = 1 << 8;
    const OPTION_KEY: u32 = 1 << 11;
    const SIG_LEKS: u32 = u32::from_be_bytes(*b"LEKS");

    #[link(name = "Carbon", kind = "framework")]
    extern "C" {
        fn GetApplicationEventTarget() -> *mut c_void;
        fn InstallEventHandler(
            in_target: *mut c_void,
            in_handler: unsafe extern "C" fn(*mut c_void, *mut c_void, *mut c_void) -> i32,
            in_num_types: u32,
            in_list: *const EventTypeSpec,
            in_user_data: *mut c_void,
            out_ref: *mut *mut c_void,
        ) -> i32;
        fn GetEventParameter(
            in_event: *mut c_void,
            in_name: u32,
            in_desired_type: u32,
            out_actual_type: *mut u32,
            in_buffer_size: u32,
            out_actual_size: *mut u32,
            out_data: *mut c_void,
        ) -> i32;
        fn RegisterEventHotKey(
            in_hot_key_code: u32,
            in_hot_key_modifiers: u32,
            in_hot_key_id: EventHotKeyID,
            in_target: *mut c_void,
            in_options: u32,
            out_ref: *mut *mut c_void,
        ) -> i32;
    }

    unsafe extern "C" fn handler(
        _next: *mut c_void,
        event: *mut c_void,
        _user_data: *mut c_void,
    ) -> i32 {
        let mut hk_id = EventHotKeyID {
            signature: 0,
            id: 0,
        };
        let status = GetEventParameter(
            event,
            K_EVENT_PARAM_DIRECT_OBJECT,
            TYPE_EVENT_HOT_KEY_ID,
            std::ptr::null_mut(),
            std::mem::size_of::<EventHotKeyID>() as u32,
            std::ptr::null_mut(),
            (&mut hk_id as *mut EventHotKeyID).cast::<c_void>(),
        );
        if status == 0 && hk_id.signature == SIG_LEKS {
            let action = match hk_id.id {
                1 => Some("play_pause"),
                2 => Some("next"),
                3 => Some("previous"),
                4 => Some("toggle_loved"),
                5 => Some("toggle_lyrics"),
                6 => Some("toggle_lyrics_lock"),
                _ => None,
            };
            if let (Some(act), Some(s)) = (action, SINK.get()) {
                let _ = s.add(act.to_string());
            }
        }
        0
    }

    unsafe {
        let target = GetApplicationEventTarget();
        if target.is_null() {
            return;
        }
        let spec = EventTypeSpec {
            event_class: K_EVENT_CLASS_KEYBOARD,
            event_kind: K_EVENT_HOT_KEY_PRESSED,
        };
        let mut handler_ref: *mut c_void = std::ptr::null_mut();
        if InstallEventHandler(
            target,
            handler,
            1,
            &spec,
            std::ptr::null_mut(),
            &mut handler_ref,
        ) != 0
        {
            return;
        }
        let mods = CMD_KEY | OPTION_KEY;
        // macOS virtual keycodes: P=35, Right=124, Left=123, L=37, D=2, K=40.
        for &(id, keycode) in &[(1, 35u32), (2, 124), (3, 123), (4, 37), (5, 2), (6, 40)] {
            let mut hk_ref: *mut c_void = std::ptr::null_mut();
            let _ = RegisterEventHotKey(
                keycode,
                mods,
                EventHotKeyID {
                    signature: SIG_LEKS,
                    id,
                },
                target,
                0,
                &mut hk_ref,
            );
        }
    }
}

#[cfg(target_os = "linux")]
pub fn subscribe(sink: StreamSink<String>) {
    // Linux X11 全局快捷键（通过 dlopen("libX11.so.6") 动态加载，零额外编译依赖，PTF-02）。
    use std::ffi::{c_char, c_int, c_long, c_uint, c_ulong, c_void, CString};
    use std::sync::atomic::{AtomicBool, Ordering};

    static STARTED: AtomicBool = AtomicBool::new(false);
    if STARTED.swap(true, Ordering::AcqRel) {
        return;
    }

    const RTLD_LAZY: c_int = 1;
    const CONTROL_MASK: c_uint = 1 << 2;
    const MOD1_MASK: c_uint = 1 << 3;
    const GRAB_MODE_ASYNC: c_int = 1;
    const KEY_PRESS: c_int = 2;

    extern "C" {
        fn dlopen(filename: *const c_char, flag: c_int) -> *mut c_void;
        fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    }

    type FnOpenDisplay = unsafe extern "C" fn(*const c_char) -> *mut c_void;
    type FnDefaultRootWindow = unsafe extern "C" fn(*mut c_void) -> c_ulong;
    type FnKeysymToKeycode = unsafe extern "C" fn(*mut c_void, c_ulong) -> u8;
    type FnGrabKey =
        unsafe extern "C" fn(*mut c_void, c_int, c_uint, c_ulong, c_int, c_int, c_int) -> c_int;
    type FnNextEvent = unsafe extern "C" fn(*mut c_void, *mut c_void) -> c_int;

    #[repr(C)]
    #[allow(dead_code)]
    struct XKeyEvent {
        kind: c_int,
        serial: c_ulong,
        send_event: c_int,
        display: *mut c_void,
        window: c_ulong,
        root: c_ulong,
        subwindow: c_ulong,
        time: c_ulong,
        x: c_int,
        y: c_int,
        x_root: c_int,
        y_root: c_int,
        state: c_uint,
        keycode: c_uint,
        same_screen: c_int,
        _pad: [c_long; 16],
    }

    let _ = std::thread::Builder::new()
        .name("lekis-x11-hotkeys".to_string())
        .spawn(move || {
            let Ok(lib_name) = CString::new("libX11.so.6") else {
                return;
            };
            let handle = unsafe { dlopen(lib_name.as_ptr(), RTLD_LAZY) };
            if handle.is_null() {
                return;
            }
            macro_rules! sym {
                ($name:expr, $ty:ty) => {{
                    let Ok(c) = CString::new($name) else { return };
                    let p = unsafe { dlsym(handle, c.as_ptr()) };
                    if p.is_null() {
                        return;
                    }
                    unsafe { std::mem::transmute::<*mut c_void, $ty>(p) }
                }};
            }
            let open_display = sym!("XOpenDisplay", FnOpenDisplay);
            let default_root = sym!("XDefaultRootWindow", FnDefaultRootWindow);
            let keysym_to_keycode = sym!("XKeysymToKeycode", FnKeysymToKeycode);
            let grab_key = sym!("XGrabKey", FnGrabKey);
            let next_event = sym!("XNextEvent", FnNextEvent);

            let display = unsafe { open_display(std::ptr::null()) };
            if display.is_null() {
                return;
            }
            let root = unsafe { default_root(display) };
            let specs: &[(c_ulong, &str)] = &[
                (0x0070, "play_pause"),         // XK_p
                (0xff53, "next"),               // XK_Right
                (0xff51, "previous"),           // XK_Left
                (0x006c, "toggle_loved"),       // XK_l
                (0x0064, "toggle_lyrics"),      // XK_d
                (0x006b, "toggle_lyrics_lock"), // XK_k
            ];
            let mut bound: Vec<(c_uint, &str)> = Vec::new();
            let base_mods = CONTROL_MASK | MOD1_MASK;
            for &(keysym, action) in specs {
                let code = unsafe { keysym_to_keycode(display, keysym) };
                if code == 0 {
                    continue;
                }
                for extra in [0u32, 0x0002, 0x0010, 0x0012] {
                    unsafe {
                        grab_key(
                            display,
                            c_int::from(code),
                            base_mods | extra,
                            root,
                            0,
                            GRAB_MODE_ASYNC,
                            GRAB_MODE_ASYNC,
                        );
                    }
                }
                bound.push((c_uint::from(code), action));
            }
            let mut ev: XKeyEvent = unsafe { std::mem::zeroed() };
            loop {
                unsafe { next_event(display, (&mut ev as *mut XKeyEvent).cast::<c_void>()) };
                if ev.kind == KEY_PRESS {
                    if let Some(&(_, action)) = bound.iter().find(|(c, _)| *c == ev.keycode) {
                        if sink.add(action.to_string()).is_err() {
                            break;
                        }
                    }
                }
            }
            STARTED.store(false, Ordering::Release);
        });
}

#[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
pub fn subscribe(_sink: StreamSink<String>) {
    // 移动端平台不使用桌面全局热键。
}
