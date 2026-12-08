//! Android USB Audio Class（UAC1 / UAC2）纯 Rust `usbfs` 直出驱动。
//!
//! 当 Android 版本低于 14 或厂商 Audio HAL（例如 OnePlus/ColorOS、部分国产 ROM）未声明
//! `MIXER_BEHAVIOR_BIT_PERFECT` 或隐藏了 44.1 / 48 kHz 采样率时，经由 Android `UsbManager`
//! 授权借用的 `usbfs` 文件描述符直接向 DAC 发送等时 URB，完全绕过 AudioFlinger 与系统混音器。
//!
//! 许可与致谢：
//! - `usbdevfs` ABI 常量与 ARM MTE 安全索引环改编自 `unom-io/usbfs-iso`（Apache-2.0 / MIT）；
//! - UAC2 无爆音切频序列与连续显式异步反馈设计参考 `Ma145/decent-player`（MIT）；
//! - Clock Selector 拓扑遍历与显式/隐式反馈端点区分参考 `moss-apps/Flick`（MIT）。

pub mod descriptor;
pub mod pacing;
#[cfg(target_os = "android")]
pub mod stream;
pub mod sys;
