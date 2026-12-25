//! 桌面端全局快捷键事件流与自定义配置接口。

use flutter_rust_bridge::frb;

use crate::api::error::CoreError;
use crate::frb_generated::StreamSink;

/// 单条系统全局快捷键绑定（如 `("play_pause", "Ctrl+Alt+P")`）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GlobalHotkeyBindingDto {
    /// 动作标识（如 `"play_pause"` / `"next"` / `"previous"` / `"toggle_loved"` /
    /// `"toggle_lyrics"` / `"toggle_lyrics_lock"` / `"toggle_window"`）。
    pub action: String,
    /// 跨平台快捷键规格字符串（如 `"Ctrl+Alt+P"`、`"Cmd+Option+Right"`）。
    pub spec: String,
}

/// 订阅系统全局快捷键事件（`"play_pause"` / `"next"` / `"previous"` / `"toggle_loved"` /
/// `"toggle_lyrics"` / `"toggle_lyrics_lock"` / `"toggle_window"`）。
pub fn subscribe_global_hotkeys(sink: StreamSink<String>) {
    crate::global_hotkeys::subscribe(sink);
}

/// 读取当前生效的系统全局快捷键列表。
#[frb(sync)]
pub fn get_global_hotkeys() -> Vec<GlobalHotkeyBindingDto> {
    crate::global_hotkeys::current_bindings()
        .into_iter()
        .map(|(action, spec)| GlobalHotkeyBindingDto { action, spec })
        .collect()
}

/// 更新系统全局快捷键并在已订阅时立即热重载。
///
/// 任一绑定语法不合法或存在重复键位冲突时返回 `InvalidArgument` 错误且不修改当前配置。
#[frb(sync)]
pub fn set_global_hotkeys(bindings: Vec<GlobalHotkeyBindingDto>) -> Result<(), CoreError> {
    let pairs: Vec<(String, String)> = bindings.into_iter().map(|b| (b.action, b.spec)).collect();
    crate::global_hotkeys::set_bindings(&pairs)
        .map_err(|msg| lekis_types::LekisError::invalid(msg).into())
}

/// 恢复当前平台的默认系统全局快捷键并立即热重载，返回重置后的绑定列表。
#[frb(sync)]
pub fn reset_global_hotkeys() -> Vec<GlobalHotkeyBindingDto> {
    crate::global_hotkeys::reset_bindings();
    get_global_hotkeys()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::error::ErrorKind;
    use std::sync::Mutex;

    static TEST_LOCK: Mutex<()> = Mutex::new(());

    #[test]
    fn get_set_validate_and_reset_global_hotkeys() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let defaults = reset_global_hotkeys();
        assert!(defaults.iter().any(|b| b.action == "play_pause"));

        let custom = vec![
            GlobalHotkeyBindingDto {
                action: "play_pause".into(),
                spec: "Ctrl+Shift+P".into(),
            },
            GlobalHotkeyBindingDto {
                action: "toggle_window".into(),
                spec: "Ctrl+Shift+M".into(),
            },
        ];
        set_global_hotkeys(custom.clone()).expect("valid hotkeys");
        assert_eq!(get_global_hotkeys(), custom);

        // Reject invalid syntax without clobbering active bindings.
        let bad_spec = set_global_hotkeys(vec![GlobalHotkeyBindingDto {
            action: "play_pause".into(),
            spec: "NotAKey".into(),
        }])
        .unwrap_err();
        assert_eq!(bad_spec.kind, ErrorKind::InvalidArgument);
        assert_eq!(get_global_hotkeys(), custom);

        // Reject empty action name.
        let empty_action = set_global_hotkeys(vec![GlobalHotkeyBindingDto {
            action: "  ".into(),
            spec: "Ctrl+Alt+P".into(),
        }])
        .unwrap_err();
        assert_eq!(empty_action.kind, ErrorKind::InvalidArgument);

        // Reject duplicate shortcut collision.
        let dup = set_global_hotkeys(vec![
            GlobalHotkeyBindingDto {
                action: "play_pause".into(),
                spec: "Ctrl+Alt+P".into(),
            },
            GlobalHotkeyBindingDto {
                action: "next".into(),
                spec: "Alt+Ctrl+p".into(),
            },
        ])
        .unwrap_err();
        assert_eq!(dup.kind, ErrorKind::InvalidArgument);
        assert_eq!(get_global_hotkeys(), custom);

        let restored = reset_global_hotkeys();
        assert_eq!(restored, defaults);
    }
}
