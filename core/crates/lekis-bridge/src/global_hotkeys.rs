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

#[cfg(not(target_os = "windows"))]
pub fn subscribe(_sink: StreamSink<String>) {
    // 非 Windows 平台暂不注册系统级全局热键。
}
