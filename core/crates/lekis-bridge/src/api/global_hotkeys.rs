//! 桌面端全局快捷键事件流。

use crate::frb_generated::StreamSink;

/// 订阅系统全局快捷键事件（`"play_pause"` / `"next"` / `"previous"` / `"toggle_loved"` / `"toggle_lyrics"` / `"toggle_lyrics_lock"`）。
pub fn subscribe_global_hotkeys(sink: StreamSink<String>) {
    crate::global_hotkeys::subscribe(sink);
}
