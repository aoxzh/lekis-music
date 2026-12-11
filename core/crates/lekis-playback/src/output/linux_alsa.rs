//! Linux ALSA `hw:` 直出辅助（PLY-05 / PTF-02）。
//!
//! 在 Linux 环境下识别 ALSA 硬件直通设备（`hw:`、`plughw:`、`front:`、`iec958:` 等），
//! 允许发烧友用户绕过 PulseAudio / PipeWire 系统重采样器直出 DAC。

#![cfg(target_os = "linux")]

/// 判断某个 cpal ALSA 设备 ID / 名称是否为硬件直出设备。
pub fn is_hw_direct_device(id: &str, name: &str) -> bool {
    let check = |s: &str| {
        let low = s.to_ascii_lowercase();
        low.starts_with("hw:")
            || low.starts_with("plughw:")
            || low.starts_with("front:")
            || low.starts_with("iec958:")
            || low.contains("card=")
            || low.contains(",dev=")
    };
    check(id) || check(name)
}
