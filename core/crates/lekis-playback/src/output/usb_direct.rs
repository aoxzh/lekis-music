//! Android USB DAC 直出（PLY-05）：格式匹配、回退决策和全局状态。
//!
//! Android 14（API 34）起，`AudioManager.getSupportedMixerAttributes(device)` 能列出 USB 设备支持的
//! 混音器属性；其中 `MIXER_BEHAVIOR_BIT_PERFECT` 的条目表示「混音器按这个格式原样透传」。
//! 播放每一首前：
//!
//! 1. 通过 [`UsbAudioPlatform`]（桥接层用 JNI 实现）列出 USB 输出设备和它们的混音器格式；
//! 2. 按当前曲目的采样率 / 声道 / 位深挑一个格式（[`match_mixer`] 优先比特完美；
//!    HAL 只报 `MIXER_BEHAVIOR_DEFAULT` 时仍锁定到列表里的同一采样率）；
//! 3. `setPreferredMixerAttributes(USAGE_MEDIA + CONTENT_TYPE_MUSIC, device, attrs)`，
//!    再按**完全相同**的格式打开 AAudio 流（`aaudio_direct`，只在 Android 上编译）。
//!
//! 曲目采样率不在列表里时，不让 HAL 自己跳到设备最高采样率（常见是 384 kHz）。
//! 共享输出改锁到最小的整数倍（44.1 kHz → 88.2 kHz），重采样发生在解码线程。
//! 这种锁定不会被标成比特完美。
//!
//! 没 USB 设备、系统 < 14、或设备一个混音器格式都不报时，返回原因，会话层退回普通共享输出。
//!
//! 这一层不依赖 Android：平台能力抽象成 trait，单元测试用假的设备。

use std::sync::{Arc, Mutex, OnceLock};

use super::bitperfect::{NativePacking, NativePlan};
use crate::decode::{NativeSampleFormat, PcmFormat};
use lekis_types::{ErrorCode, LekisError, Result};

/// `android.media.AudioFormat` 的编码常量（只列出比特完美会用到的 PCM 编码）。
pub mod encoding {
    /// `ENCODING_PCM_16BIT`
    pub const PCM_16BIT: i32 = 2;
    /// `ENCODING_PCM_8BIT`
    pub const PCM_8BIT: i32 = 3;
    /// `ENCODING_PCM_FLOAT`
    pub const PCM_FLOAT: i32 = 4;
    /// `ENCODING_PCM_24BIT_PACKED`
    pub const PCM_24BIT_PACKED: i32 = 21;
    /// `ENCODING_PCM_32BIT`
    pub const PCM_32BIT: i32 = 22;
}

/// `AudioFormat.CHANNEL_OUT_MONO`
pub const CHANNEL_OUT_MONO: i32 = 0x4;
/// `AudioFormat.CHANNEL_OUT_STEREO`
pub const CHANNEL_OUT_STEREO: i32 = 0xC;
/// `AudioMixerAttributes.MIXER_BEHAVIOR_DEFAULT`
pub const MIXER_BEHAVIOR_DEFAULT: i32 = 0;
/// `AudioMixerAttributes.MIXER_BEHAVIOR_BIT_PERFECT`
pub const MIXER_BEHAVIOR_BIT_PERFECT: i32 = 1;
/// `getSupportedMixerAttributes` 从 Android 14 开始才有。
pub const MIN_SDK_BIT_PERFECT: i32 = 34;

/// UI 状态码（放在 [`UsbDirectStatus::message`] 里）。Dart 按同样的字符串换成翻译，不要直接显示。
/// 原生直出锁在文件采样率上，但 HAL 这条属性不是比特完美。
pub const STATUS_MIXER_DEFAULT: &str = "mixer-default";
/// 共享输出锁在列表里的另一个采样率上，解码线程重采样。
pub const STATUS_RESAMPLED: &str = "resampled";
/// 共享输出锁在文件采样率上，样本仍经过 f32 混音。
pub const STATUS_RATE_LOCKED: &str = "rate-locked";
/// 已检测到 USB DAC，等待用户在系统弹窗中授予 USB Host 访问权限以启用底层 usbfs 比特完美直出。
pub const STATUS_USB_PERMISSION: &str = "usb-permission";

/// 一条 `AudioMixerAttributes`（设备支持的混音器格式）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MixerFormat {
    /// `AudioFormat.ENCODING_*`
    pub encoding: i32,
    /// 采样率（Hz）。
    pub sample_rate: u32,
    /// `AudioFormat.CHANNEL_OUT_*` 声道掩码。
    pub channel_mask: i32,
    /// `AudioMixerAttributes.MIXER_BEHAVIOR_*`
    pub behavior: i32,
}

impl MixerFormat {
    /// 是否是比特完美混音器行为。
    pub fn is_bit_perfect(&self) -> bool {
        self.behavior == MIXER_BEHAVIOR_BIT_PERFECT
    }
}

/// 一个 USB 音频输出设备（`AudioDeviceInfo` 的 TYPE_USB_DEVICE / TYPE_USB_HEADSET）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsbAudioDevice {
    /// `AudioDeviceInfo.getId()`，也是 AAudio 的 device id。
    pub id: i32,
    /// 产品名。
    pub name: String,
    /// `getSupportedMixerAttributes` 的结果（API < 34 时为空）。
    pub mixer_formats: Vec<MixerFormat>,
}

impl UsbAudioDevice {
    /// 是否至少有一种比特完美格式。
    pub fn supports_bit_perfect(&self) -> bool {
        self.mixer_formats.iter().any(MixerFormat::is_bit_perfect)
    }
}

/// Android `UsbManager` 发现的一个 USB Audio Class（UAC1 / UAC2）播放设备。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsbHostDevice {
    /// `UsbDevice.getDeviceId()`。
    pub device_id: i32,
    /// 产品 / 厂商显示名。
    pub name: String,
    /// USB Vendor ID。
    pub vendor_id: u16,
    /// USB Product ID。
    pub product_id: u16,
    /// 是否已拿到 `UsbManager.requestPermission` 授权。
    pub has_permission: bool,
    /// 授权弹窗是否正在等待用户确认。
    pub permission_pending: bool,
    /// 本次插拔周期用户是否拒绝了授权。
    pub permission_denied: bool,
    /// Kotlin 侧是否已持有打开的 `UsbDeviceConnection`。
    pub opened: bool,
}

/// Kotlin `UsbManager.openDevice` 返回的借用文件描述符与原始 USB 描述符字节。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpenedUsbHost {
    /// `UsbDevice.getDeviceId()`。
    pub device_id: i32,
    /// 由 Kotlin `UsbDeviceConnection` 拥有的 `usbfs` 文件描述符（Rust 绝不 `close`）。
    pub fd: i32,
    /// 显示名。
    pub name: String,
    /// 原始 USB 描述符（设备 + 配置描述符）。
    pub raw_descriptors: Vec<u8>,
}

/// 一次设备探测的结果。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct UsbProbe {
    /// `Build.VERSION.SDK_INT`
    pub sdk_int: i32,
    /// 是否已授予 `android.permission.MODIFY_AUDIO_SETTINGS`（`setPreferredMixerAttributes` 必需）。
    pub modify_audio_settings: bool,
    /// 当前连接的 USB 音频输出设备（`AudioManager` 视角）。
    pub devices: Vec<UsbAudioDevice>,
    /// 当前连接的 USB Audio Class 播放设备（`UsbManager` Host 视角，用于底层 `usbfs` 直出）。
    pub host_devices: Vec<UsbHostDevice>,
}

/// 平台能力（Android 上由桥接层通过 JNI 调 `AudioManager` / `UsbManager` 实现；测试里用假的）。
pub trait UsbAudioPlatform: Send + Sync {
    /// 列出 USB 输出设备及其支持的混音器属性与 USB Host 设备。
    fn probe(&self) -> Result<UsbProbe>;
    /// `setPreferredMixerAttributes(USAGE_MEDIA, device, format)`。
    fn set_preferred(&self, device_id: i32, format: &MixerFormat) -> Result<()>;
    /// `clearPreferredMixerAttributes(USAGE_MEDIA, device)`。
    fn clear_preferred(&self, device_id: i32) -> Result<()>;
    /// 触发系统 USB Host 权限弹窗。返回 `"granted" | "requested" | "pending" | "denied" | ...`。
    fn request_usb_permission(&self, _usb_device_id: i32, _force: bool) -> Result<String> {
        Ok("unsupported".to_string())
    }
    /// 打开（或复用）`UsbDeviceConnection`，返回借用 `fd` 与原始描述符字节。
    fn open_usb_host(&self, _usb_device_id: i32) -> Result<OpenedUsbHost> {
        Err(LekisError::new(
            ErrorCode::Unsupported,
            "USB host direct output is unavailable on this platform",
        ))
    }
    /// 关闭 Kotlin 侧 `UsbDeviceConnection`（仅在 Rust 流线程已退出且接口已归还后调用）。
    fn close_usb_host(&self, _usb_device_id: Option<i32>) -> Result<()> {
        Ok(())
    }
    /// 清除「本周期已拒绝 USB 权限」标记，允许重新弹窗。
    fn reset_usb_permission_denied(&self) -> Result<()> {
        Ok(())
    }
}

/// USB 直出当前状态（给 UI 的状态行）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UsbDirectState {
    /// 用户没开。
    Disabled,
    /// 平台没有登记（非 Android / 还没初始化）。
    Unavailable,
    /// 开了，但没有连接 USB 音频设备。
    NoDevice,
    /// 系统版本低于 Android 14，或设备没有报告任何混音器属性。
    Unsupported,
    /// 设备支持比特完美，但不支持当前曲目的格式，本曲已回退普通输出。
    FormatFallback,
    /// 设备支持比特完美，等待下一次播放。
    Ready,
    /// 正在把 USB 设备锁在选定的采样率上。
    Active,
    /// 设置混音器属性或打开流失败，本曲已回退普通输出。
    Failed,
}

/// 比特完美输出正在使用的格式。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ActiveFormat {
    /// 采样率。
    pub sample_rate: u32,
    /// 声道数。
    pub channels: u16,
    /// 源位深（浮点为 32）。
    pub source_bits: u8,
    /// 源是否是浮点。
    pub source_float: bool,
    /// 设备容器。
    pub packing: NativePacking,
}

/// 完整状态快照。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsbDirectStatus {
    /// 用户是否打开了 USB 直出。
    pub enabled: bool,
    /// 状态。
    pub state: UsbDirectState,
    /// 当前 USB 设备名。
    pub device_name: Option<String>,
    /// 设备是否支持比特完美（有任何 BIT_PERFECT 条目）。
    pub device_supports_bit_perfect: bool,
    /// 系统 SDK 版本（0 = 未知）。
    pub sdk_int: i32,
    /// 正在使用 / 最近一次尝试的格式。
    pub format: Option<ActiveFormat>,
    /// 回退或失败原因（给日志和 UI）。
    pub message: Option<String>,
}

impl Default for UsbDirectStatus {
    fn default() -> Self {
        Self {
            enabled: false,
            state: UsbDirectState::Disabled,
            device_name: None,
            device_supports_bit_perfect: false,
            sdk_int: 0,
            format: None,
            message: None,
        }
    }
}

/// 直出计划采用的底层传输路径。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UsbTransport {
    /// Android 14+ 官方 `AudioManager.setPreferredMixerAttributes` + `AAudio`。
    AudioMixer,
    /// 纯 Rust `usbfs`（`UsbManager` 授权 + Linux `usbdevfs` UAC1 / UAC2 等时直出）。
    UsbHost {
        /// `UsbDevice.getDeviceId()`。
        usb_device_id: i32,
        /// `UsbUacSession` 中的输出流索引。
        stream_index: usize,
    },
}

/// 一次匹配成功的直出计划。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct UsbPlan {
    /// 传输路径（官方混音器 API 或底层 `usbfs`）。
    pub transport: UsbTransport,
    /// USB 设备 id（`AudioMixer` 为 AAudio device id，`UsbHost` 为 `UsbDevice.getDeviceId()`）。
    pub device_id: i32,
    /// 要设成首选的混音器格式（`UsbHost` 路径下为占位值，不调 `AudioManager`）。
    pub mixer: MixerFormat,
    /// 设备容器。
    pub packing: NativePacking,
    /// 流的采样率 / 声道。
    pub format: PcmFormat,
}

impl UsbPlan {
    /// 转成会话层用的 [`NativePlan`]。
    pub fn native_plan(&self) -> NativePlan {
        NativePlan {
            format: self.format,
            packing: self.packing,
        }
    }
}

/// 声道数 → `CHANNEL_OUT_*` 掩码（只支持单声道 / 立体声；多声道不做比特完美）。
pub fn channel_mask_for(channels: u16) -> Option<i32> {
    match channels {
        1 => Some(CHANNEL_OUT_MONO),
        2 => Some(CHANNEL_OUT_STEREO),
        _ => None,
    }
}

/// 设备容器 → Android 编码。
pub fn encoding_for(packing: NativePacking) -> i32 {
    match packing {
        NativePacking::Int16 => encoding::PCM_16BIT,
        NativePacking::Int24Packed => encoding::PCM_24BIT_PACKED,
        // 24-in-32 在 Android 上没有单独的公开编码：左对齐 i32 就是 PCM_32BIT 的高 24 位。
        NativePacking::Int24In32 | NativePacking::Int32 => encoding::PCM_32BIT,
        NativePacking::Float32 => encoding::PCM_FLOAT,
    }
}

/// Android 上某个源格式可用的容器，按优先级排列。
///
/// 和 WASAPI 一样只接受无损容器；另外允许「整数源放进更宽的整数容器」：
/// 左对齐 i32 的低位本来就是零，按高位取字节只是补零，样本值不经过任何运算
/// （很多 USB DAC 只报 24 / 32 bit 格式，这样 16 bit 源也能比特完美）。
pub fn android_packing_candidates(native: NativeSampleFormat) -> &'static [NativePacking] {
    match native {
        NativeSampleFormat::Int { bits: 16 } => &[
            NativePacking::Int16,
            NativePacking::Int24Packed,
            NativePacking::Int32,
        ],
        NativeSampleFormat::Int { bits: 24 } => {
            &[NativePacking::Int24Packed, NativePacking::Int24In32]
        }
        NativeSampleFormat::Int { bits: 32 } => &[NativePacking::Int32],
        NativeSampleFormat::Float32 => &[NativePacking::Float32],
        NativeSampleFormat::Int { .. } => &[],
    }
}

/// 在设备支持的混音器格式里找一个与源完全一致的比特完美格式。
///
/// 要求：`MIXER_BEHAVIOR_BIT_PERFECT`、采样率相同、声道掩码相同、编码是无损容器之一。
/// 多个候选时按 [`android_packing_candidates`] 的顺序取第一个（最窄的无损容器优先）。
pub fn match_mixer(
    requested: PcmFormat,
    native: NativeSampleFormat,
    formats: &[MixerFormat],
) -> Option<(MixerFormat, NativePacking)> {
    let mask = channel_mask_for(requested.channels)?;
    android_packing_candidates(native)
        .iter()
        .find_map(|&packing| {
            let enc = encoding_for(packing);
            formats
                .iter()
                .find(|f| {
                    f.is_bit_perfect()
                        && f.sample_rate == requested.sample_rate
                        && f.channel_mask == mask
                        && f.encoding == enc
                })
                .map(|f| (*f, packing))
        })
}

/// 采样率、声道和无损容器都对得上的混音器条目。
///
/// 比特完美优先；没有时接受 `MIXER_BEHAVIOR_DEFAULT`。声道掩码优先精确匹配，
/// 掩码 0（HAL 没写声道）也可以。不接受把 24 bit 塞进 16 bit 这类有损容器。
pub fn match_listed(
    requested: PcmFormat,
    native: NativeSampleFormat,
    formats: &[MixerFormat],
) -> Option<(MixerFormat, NativePacking)> {
    let mask = channel_mask_for(requested.channels)?;
    let mut best: Option<(u8, u8, usize, MixerFormat, NativePacking)> = None;
    for (pack_rank, &packing) in android_packing_candidates(native).iter().enumerate() {
        let enc = encoding_for(packing);
        for format in formats {
            if format.sample_rate != requested.sample_rate || format.encoding != enc {
                continue;
            }
            let behavior_rank = if format.is_bit_perfect() {
                0u8
            } else if format.behavior == MIXER_BEHAVIOR_DEFAULT {
                1
            } else {
                continue;
            };
            let mask_rank = if format.channel_mask == mask {
                0u8
            } else if format.channel_mask == 0 {
                1
            } else {
                continue;
            };
            let rank = (behavior_rank, mask_rank, pack_rank);
            if best
                .as_ref()
                .map(|item| rank < (item.0, item.1, item.2))
                .unwrap_or(true)
            {
                best = Some((behavior_rank, mask_rank, pack_rank, *format, packing));
            }
        }
    }
    best.map(|(_, _, _, format, packing)| (format, packing))
}

/// 共享输出（f32）要锁到 `rate` 时，按优先级列出所有能装下转换结果的容器。
///
/// 越宽越好：32 bit、24 bit、16 bit，最后才是 float。同一宽度里比特完美优先，
/// 声道掩码优先精确匹配。当 AAudio 拒绝某个容器（例如部分 ROM 拒绝 `PCM_I32` 或
/// `PCM_I24_PACKED`）时，调用方可以在**同一锁定采样率**上顺次重试下一个容器，
/// 避免直接退回系统默认混音率（常见 384 kHz）。
fn match_shared_containers(
    rate: u32,
    channels: u16,
    formats: &[MixerFormat],
) -> Vec<(MixerFormat, NativePacking)> {
    let Some(mask) = channel_mask_for(channels) else {
        return Vec::new();
    };
    const ORDER: [(i32, NativePacking); 4] = [
        (encoding::PCM_32BIT, NativePacking::Int32),
        (encoding::PCM_24BIT_PACKED, NativePacking::Int24Packed),
        (encoding::PCM_16BIT, NativePacking::Int16),
        (encoding::PCM_FLOAT, NativePacking::Float32),
    ];
    let mut ranked: Vec<(usize, u8, u8, MixerFormat, NativePacking)> = Vec::new();
    for (enc_rank, &(encoding, packing)) in ORDER.iter().enumerate() {
        let mut best_for_enc: Option<(u8, u8, MixerFormat)> = None;
        for format in formats {
            if format.sample_rate != rate || format.encoding != encoding {
                continue;
            }
            let behavior_rank = if format.is_bit_perfect() {
                0u8
            } else if format.behavior == MIXER_BEHAVIOR_DEFAULT {
                1
            } else {
                continue;
            };
            let mask_rank = if format.channel_mask == mask {
                0u8
            } else if format.channel_mask == 0 {
                1
            } else {
                continue;
            };
            if best_for_enc
                .as_ref()
                .map(|item| (behavior_rank, mask_rank) < (item.0, item.1))
                .unwrap_or(true)
            {
                best_for_enc = Some((behavior_rank, mask_rank, *format));
            }
        }
        if let Some((behavior_rank, mask_rank, format)) = best_for_enc {
            ranked.push((enc_rank, behavior_rank, mask_rank, format, packing));
        }
    }
    ranked.sort_by_key(|item| (item.0, item.1, item.2));
    ranked
        .into_iter()
        .map(|(_, _, _, format, packing)| (format, packing))
        .collect()
}

fn match_shared_container(
    rate: u32,
    channels: u16,
    formats: &[MixerFormat],
) -> Option<(MixerFormat, NativePacking)> {
    match_shared_containers(rate, channels, formats)
        .into_iter()
        .next()
}

fn source_bits(native: NativeSampleFormat) -> (u8, bool) {
    match native {
        NativeSampleFormat::Int { bits } => (bits, false),
        NativeSampleFormat::Float32 => (32, true),
    }
}

/// 多个 USB 输出端点共存时（如部分手机 / DAC 同时报 `TYPE_USB_HEADSET` 与 `TYPE_USB_DEVICE`），
/// 优先选声明支持比特完美的端点，其次选报出混音器属性的端点，最后退回第一个。
fn preferred_device(devices: &[UsbAudioDevice]) -> Option<&UsbAudioDevice> {
    devices
        .iter()
        .find(|d| d.supports_bit_perfect())
        .or_else(|| devices.iter().find(|d| !d.mixer_formats.is_empty()))
        .or_else(|| devices.first())
}

fn preferred_host_device(devices: &[UsbHostDevice]) -> Option<&UsbHostDevice> {
    devices
        .iter()
        .find(|d| d.opened)
        .or_else(|| devices.iter().find(|d| d.has_permission))
        .or_else(|| devices.first())
}

/// 持有 `UsbUacSession` 与 `UsbAudioPlatform` 的 RAII 租约：
/// 只有当控制器与所有借用该 `fd` 的 `UsbUacStream`（流线程已 `join`）全部释放后，
/// 才会归还接口给 `snd-usb-audio` 并关闭 Kotlin `UsbDeviceConnection`，彻底杜绝 fd 复用竞态。
#[cfg(target_os = "android")]
pub(crate) struct OwnedUsbHostSession {
    pub(crate) usb_device_id: i32,
    pub(crate) session: Mutex<super::usb_uac::stream::UsbUacSession>,
    platform: Arc<dyn UsbAudioPlatform>,
}

#[cfg(target_os = "android")]
impl Drop for OwnedUsbHostSession {
    fn drop(&mut self) {
        let mut guard = self.session.lock().unwrap_or_else(|p| p.into_inner());
        guard.release_interfaces();
        drop(guard);
        let _ = self.platform.close_usb_host(Some(self.usb_device_id));
    }
}

/// USB 直出控制器：记住开关、已经设置的首选混音器属性、可复用的 `usbfs` 会话和 UI 状态。
///
/// 所有平台调用都经过 [`UsbAudioPlatform`]，所以回退逻辑可以用假设备测试。
pub struct UsbDirectController {
    platform: Option<Arc<dyn UsbAudioPlatform>>,
    enabled: bool,
    /// 已经调过 `setPreferredMixerAttributes` 的 (设备, 格式)。
    applied: Option<(i32, MixerFormat)>,
    /// 跨曲目复用的 Android `usbfs` 会话（`Arc` 同时借给活动中的 `UsbUacStream`）。
    #[cfg(target_os = "android")]
    uac_session: Option<Arc<OwnedUsbHostSession>>,
    /// 本次设备连接里 `usbfs` 探测失败的 `usb_device_id`，避免每首歌重复 open/fail。
    uac_failed_ids: Vec<i32>,
    /// 设备探测缓存（热插拔时失效）。
    probe: Option<UsbProbe>,
    status: UsbDirectStatus,
}

impl Default for UsbDirectController {
    fn default() -> Self {
        Self::new(None)
    }
}

impl UsbDirectController {
    /// 用给定平台创建（`None` = 没有平台能力）。
    pub fn new(platform: Option<Arc<dyn UsbAudioPlatform>>) -> Self {
        Self {
            platform,
            enabled: false,
            applied: None,
            #[cfg(target_os = "android")]
            uac_session: None,
            uac_failed_ids: Vec::new(),
            probe: None,
            status: UsbDirectStatus::default(),
        }
    }

    /// 登记平台能力（桥接层在 Android 启动时调用）。
    pub fn set_platform(&mut self, platform: Arc<dyn UsbAudioPlatform>) {
        self.platform = Some(platform);
        self.probe = None;
        self.uac_failed_ids.clear();
        self.refresh_idle_status_inner(false);
    }

    /// 是否打开了 USB 直出。
    pub fn enabled(&self) -> bool {
        self.enabled
    }

    /// 当前状态。
    pub fn status(&self) -> UsbDirectStatus {
        self.status.clone()
    }

    /// 打开 / 关闭。关闭时立刻清掉首选混音器属性并释放 `usbfs` 会话租约，让系统恢复普通混音。
    /// 重新打开时清除「已拒绝 USB 权限」标记，允许用户在需要时重新授权。
    pub fn set_enabled(&mut self, enabled: bool) {
        self.enabled = enabled;
        self.uac_failed_ids.clear();
        if !enabled {
            self.release();
        } else {
            if let Some(platform) = &self.platform {
                let _ = platform.reset_usb_permission_denied();
            }
            self.probe = None;
        }
        self.refresh_idle_status_inner(enabled);
    }

    /// 设备列表变了（USB 插拔 / 权限授权结果）：丢掉缓存并同步会话。
    ///
    /// 返回 `true` 表示引擎应重建输出流；若当前正通过 `usbfs` 独占同一台仍在场的 DAC，
    /// 返回 `false` 以避免因剥离 `snd-usb-audio` 导致的 `AudioManager` 抖动打断播放。
    pub fn devices_changed(&mut self) -> bool {
        self.probe = None;
        let current_probe = self.probe_cached();
        if let Some(ref p) = current_probe {
            self.uac_failed_ids
                .retain(|id| p.host_devices.iter().any(|h| h.device_id == *id));
        } else {
            self.uac_failed_ids.clear();
        }
        #[cfg(target_os = "android")]
        if let Some(ref lease) = self.uac_session {
            let still_attached = current_probe.as_ref().is_some_and(|p| {
                p.host_devices
                    .iter()
                    .any(|h| h.device_id == lease.usb_device_id && h.has_permission)
            });
            if still_attached && self.status.state == UsbDirectState::Active {
                return false;
            }
            if !still_attached {
                self.uac_session = None;
            }
        }
        if let Some((device_id, _)) = self.applied {
            let still_there = current_probe
                .as_ref()
                .is_some_and(|p| p.devices.iter().any(|d| d.id == device_id));
            if !still_there {
                // 设备拔掉后系统会自己丢掉首选属性；这里再清一次，失败也无所谓。
                self.release_mixer_only();
            }
        }
        if self.status.state != UsbDirectState::Active || !self.has_active_binding() {
            self.refresh_idle_status_inner(false);
        }
        true
    }

    /// 手动刷新（设置页进入或点击刷新按钮）。若未授权且未被拒绝则触发一次 USB 权限弹窗。
    pub fn manual_refresh(&mut self) {
        self.probe = None;
        self.uac_failed_ids.clear();
        if self.status.state != UsbDirectState::Active || !self.has_active_binding() {
            self.refresh_idle_status_inner(true);
        }
    }

    fn has_active_binding(&self) -> bool {
        #[cfg(target_os = "android")]
        if self.uac_session.is_some() {
            return true;
        }
        self.applied.is_some()
    }

    /// 打开或复用 `UsbUacSession`（仅 Android 有效）。
    #[cfg(target_os = "android")]
    pub(crate) fn ensure_uac_session(
        &mut self,
        usb_device_id: i32,
    ) -> Result<Arc<OwnedUsbHostSession>> {
        if let Some(ref existing) = self.uac_session {
            if existing.usb_device_id == usb_device_id {
                return Ok(Arc::clone(existing));
            }
            if Arc::strong_count(existing) > 1 {
                return Err(LekisError::new(
                    ErrorCode::Io,
                    "another usbfs stream is still active on a different USB device",
                ));
            }
        }
        if self.uac_failed_ids.contains(&usb_device_id) {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "usbfs inspection previously failed for this USB device",
            ));
        }
        let platform = self
            .platform
            .clone()
            .ok_or_else(|| LekisError::new(ErrorCode::Unsupported, "no USB platform registered"))?;
        // 切换设备前先释放旧租约。
        self.uac_session = None;
        let opened = platform.open_usb_host(usb_device_id)?;
        match super::usb_uac::stream::UsbUacSession::inspect(
            opened.device_id,
            opened.name,
            opened.fd,
            &opened.raw_descriptors,
        ) {
            Ok(session) => {
                let arc = Arc::new(OwnedUsbHostSession {
                    usb_device_id: opened.device_id,
                    session: Mutex::new(session),
                    platform,
                });
                self.uac_session = Some(Arc::clone(&arc));
                Ok(arc)
            }
            Err(err) => {
                let _ = platform.close_usb_host(Some(opened.device_id));
                self.uac_failed_ids.push(usb_device_id);
                tracing::warn!(
                    target: "playback::usb",
                    usb_device_id,
                    error = %err,
                    "usbfs UAC inspect failed; falling back to AudioManager mixer path"
                );
                Err(err)
            }
        }
    }

    #[cfg(target_os = "android")]
    pub(crate) fn current_uac_session(&self) -> Option<Arc<OwnedUsbHostSession>> {
        self.uac_session.clone()
    }

    #[cfg(target_os = "android")]
    pub(crate) fn drop_uac_session_and_mark_failed(&mut self, usb_device_id: i32) {
        if self
            .uac_session
            .as_ref()
            .is_some_and(|s| s.usb_device_id == usb_device_id)
        {
            self.uac_session = None;
        }
        if !self.uac_failed_ids.contains(&usb_device_id) {
            self.uac_failed_ids.push(usb_device_id);
        }
    }

    /// 为当前曲目协商直出计划。
    ///
    /// - `Ok(None)`：没开 / 没平台 / 没 USB 设备 —— 静默走普通输出；
    /// - `Err`：有 USB 设备但不能比特完美（系统太旧、HAL 不支持、格式不匹配）—— 回退并写原因；
    /// - `Ok(Some(plan))`：可以直出。
    pub fn plan(
        &mut self,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<UsbPlan>> {
        if !self.enabled {
            self.status = UsbDirectStatus::default();
            return Ok(None);
        }
        let (bits, float) = source_bits(native);
        let wanted = ActiveFormat {
            sample_rate: requested.sample_rate,
            channels: requested.channels,
            source_bits: bits,
            source_float: float,
            packing: NativePacking::Int16,
        };
        let probe = match self.probe_cached() {
            Some(p) => p,
            None => {
                self.set_status(UsbDirectState::Unavailable, None, None, None);
                return Ok(None);
            }
        };
        let sdk = probe.sdk_int;
        let audio_device = preferred_device(&probe.devices).cloned();
        let host_device = preferred_host_device(&probe.host_devices).cloned();

        // 判断 Android 14+ 官方 AudioManager 是否为本曲目原生声明了真正的 MIXER_BEHAVIOR_BIT_PERFECT。
        let hal_has_exact_bp = probe.modify_audio_settings
            && audio_device.as_ref().is_some_and(|d| {
                (sdk == 0 || sdk >= MIN_SDK_BIT_PERFECT)
                    && match_mixer(requested, native, &d.mixer_formats).is_some()
            });
        #[cfg(target_os = "android")]
        let uac_already_open = self.uac_session.is_some();
        #[cfg(not(target_os = "android"))]
        let uac_already_open = false;

        // 优先策略：
        // 1. 若 Android 14+ HAL 原生支持 MIXER_BEHAVIOR_BIT_PERFECT 且尚未接管 usbfs，优先走官方路径（免弹窗）；
        // 2. 否则（ColorOS 等 OEM HAL 缺少 BIT_PERFECT 或隐藏 44.1/48 kHz，或 Android < 14），
        //    若存在 USB Audio Host 设备：已授权则走纯 Rust usbfs UAC1/UAC2 真比特完美直出；
        //    未授权且未拒绝则弹一次系统授权窗，等待期间先回退到 AudioManager 锁频继续出声。
        if let Some(ref host) = host_device {
            if uac_already_open || !hal_has_exact_bp {
                if host.has_permission && !self.uac_failed_ids.contains(&host.device_id) {
                    #[cfg(target_os = "android")]
                    if let Ok(lease) = self.ensure_uac_session(host.device_id) {
                        let matched = lease
                            .session
                            .lock()
                            .unwrap_or_else(|p| p.into_inner())
                            .match_native(requested, native);
                        if let Some((stream_index, packing)) = matched {
                            self.release_mixer_only();
                            let mixer = MixerFormat {
                                encoding: encoding_for(packing),
                                sample_rate: requested.sample_rate,
                                channel_mask: channel_mask_for(requested.channels).unwrap_or(0),
                                behavior: MIXER_BEHAVIOR_BIT_PERFECT,
                            };
                            self.status = UsbDirectStatus {
                                enabled: true,
                                state: UsbDirectState::Ready,
                                device_name: Some(host.name.clone()),
                                device_supports_bit_perfect: true,
                                sdk_int: sdk,
                                format: Some(ActiveFormat { packing, ..wanted }),
                                message: None,
                            };
                            return Ok(Some(UsbPlan {
                                transport: UsbTransport::UsbHost {
                                    usb_device_id: host.device_id,
                                    stream_index,
                                },
                                device_id: host.device_id,
                                mixer,
                                packing,
                                format: requested,
                            }));
                        }
                        // 曲目采样率/格式不在 DAC 硬件支持列表里（如 32 kHz 或 Float32）：
                        // 保留 usbfs 会话，交给 shared_lock_candidates 在同一会话上重采样锁频输出。
                        let msg = format!(
                            "{} has no native USB audio stream for {} Hz / {} ch / {}{}",
                            host.name,
                            requested.sample_rate,
                            requested.channels,
                            bits,
                            if float { "-bit float" } else { "-bit" }
                        );
                        tracing::warn!(target: "playback::usb", state = ?UsbDirectState::FormatFallback, "{msg}");
                        self.status = UsbDirectStatus {
                            enabled: true,
                            state: UsbDirectState::FormatFallback,
                            device_name: Some(host.name.clone()),
                            device_supports_bit_perfect: true,
                            sdk_int: sdk,
                            format: Some(wanted),
                            message: Some(msg.clone()),
                        };
                        return Err(LekisError::new(ErrorCode::Unsupported, msg));
                    }
                } else if !host.has_permission
                    && !host.permission_denied
                    && !host.permission_pending
                {
                    if let Some(ref platform) = self.platform {
                        let reply = platform.request_usb_permission(host.device_id, false);
                        tracing::info!(
                            target: "playback::usb",
                            usb_device_id = host.device_id,
                            name = %host.name,
                            ?reply,
                            "requested USB host permission for direct bit-perfect playback"
                        );
                        self.probe = None;
                    }
                }
            }
        }

        let Some(device) = audio_device else {
            if let Some(host) = host_device {
                let msg = if !host.has_permission {
                    STATUS_USB_PERMISSION.to_string()
                } else {
                    format!("USB device {} could not be opened directly", host.name)
                };
                self.status = UsbDirectStatus {
                    enabled: true,
                    state: if !host.has_permission {
                        UsbDirectState::Ready
                    } else {
                        UsbDirectState::Unsupported
                    },
                    device_name: Some(host.name),
                    device_supports_bit_perfect: false,
                    sdk_int: sdk,
                    format: Some(wanted),
                    message: Some(msg.clone()),
                };
                return Err(LekisError::new(ErrorCode::Unsupported, msg));
            }
            self.status = UsbDirectStatus {
                enabled: true,
                state: UsbDirectState::NoDevice,
                sdk_int: sdk,
                ..UsbDirectStatus::default()
            };
            return Ok(None);
        };
        let name = Some(device.name.clone());
        if sdk != 0 && sdk < MIN_SDK_BIT_PERFECT {
            if let Some(ref host) = host_device {
                if !host.has_permission {
                    self.status = UsbDirectStatus {
                        enabled: true,
                        state: UsbDirectState::Ready,
                        device_name: Some(host.name.clone()),
                        device_supports_bit_perfect: false,
                        sdk_int: sdk,
                        format: Some(wanted),
                        message: Some(STATUS_USB_PERMISSION.to_string()),
                    };
                    return Err(LekisError::new(
                        ErrorCode::Unsupported,
                        STATUS_USB_PERMISSION,
                    ));
                }
            }
            let msg = format!("Android SDK {sdk} < 34: no bit-perfect mixer API");
            self.set_device_status(UsbDirectState::Unsupported, &device, sdk, None, &msg);
            return Err(LekisError::new(ErrorCode::Unsupported, msg));
        }
        if device.mixer_formats.is_empty() {
            let msg = format!("USB device {} reports no mixer attributes", device.name);
            self.set_device_status(UsbDirectState::Unsupported, &device, sdk, None, &msg);
            return Err(LekisError::new(ErrorCode::Unsupported, msg));
        }
        // 比特完美优先。HAL 只给了默认行为时，只要采样率和容器对得上，仍然锁定，
        // 否则共享模式会让 DAC 停在它自己的最高采样率（例如 384 kHz）。
        let matched = match_mixer(requested, native, &device.mixer_formats)
            .or_else(|| match_listed(requested, native, &device.mixer_formats));
        match matched {
            Some((mixer, packing)) => {
                let advertised = mixer.is_bit_perfect();
                self.status = UsbDirectStatus {
                    enabled: true,
                    state: UsbDirectState::Ready,
                    device_name: name,
                    device_supports_bit_perfect: advertised,
                    sdk_int: sdk,
                    format: Some(ActiveFormat { packing, ..wanted }),
                    message: if advertised {
                        None
                    } else {
                        Some(STATUS_MIXER_DEFAULT.to_string())
                    },
                };
                Ok(Some(UsbPlan {
                    transport: UsbTransport::AudioMixer,
                    device_id: device.id,
                    mixer,
                    packing,
                    format: requested,
                }))
            }
            None => {
                // 这首歌的格式不能直出：清掉上一首设的首选属性，让普通输出不被锁在旧格式上。
                self.release_mixer_only();
                let kind = if device.supports_bit_perfect() {
                    "bit-perfect mixer"
                } else {
                    "matching USB mixer"
                };
                let msg = format!(
                    "{} has no {kind} for {} Hz / {} ch / {}{}",
                    device.name,
                    requested.sample_rate,
                    requested.channels,
                    bits,
                    if float { "-bit float" } else { "-bit" }
                );
                self.set_device_status(
                    UsbDirectState::FormatFallback,
                    &device,
                    sdk,
                    Some(wanted),
                    &msg,
                );
                Err(LekisError::new(ErrorCode::Unsupported, msg))
            }
        }
    }

    /// 把计划的格式设成首选混音器属性（同一设备同一格式不重复设置，避免路由抖动）。
    /// `UsbHost` 计划由 `UsbUacSession` 自己切换硬件时钟，不调 `AudioManager`。
    pub fn activate(&mut self, plan: &UsbPlan) -> Result<()> {
        if matches!(plan.transport, UsbTransport::UsbHost { .. }) {
            self.release_mixer_only();
            return Ok(());
        }
        let Some(platform) = self.platform.clone() else {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "USB direct output platform is not registered",
            ));
        };
        if self.applied != Some((plan.device_id, plan.mixer)) {
            if let Some((old, _)) = self.applied.take() {
                if old != plan.device_id {
                    let _ = platform.clear_preferred(old);
                }
            }
            if let Err(e) = platform.set_preferred(plan.device_id, &plan.mixer) {
                self.mark_failed(&e.message);
                return Err(e);
            }
            self.applied = Some((plan.device_id, plan.mixer));
        }
        Ok(())
    }

    /// AAudio 流已经按计划打开。`plan` / `prepare_shared_lock` 写好的说明保留给 UI。
    pub fn mark_active(&mut self) {
        self.status.state = UsbDirectState::Active;
    }

    /// 设置属性或开流失败：清掉首选属性，状态写失败原因（会话随后退回普通输出）。
    pub fn mark_failed(&mut self, reason: &str) {
        self.release();
        self.status.state = UsbDirectState::Failed;
        self.status.message = Some(reason.to_string());
    }

    /// 普通输出要开流了：不能让系统停在比特完美混音器或 `usbfs` 独占上（否则其他声音会被静音）。
    pub fn on_shared_output(&mut self) {
        if self.has_active_binding() {
            self.release();
        }
        if self.status.state == UsbDirectState::Active {
            self.refresh_idle_status_inner(false);
        }
    }

    fn release_mixer_only(&mut self) {
        if let Some((device_id, _)) = self.applied.take() {
            if let Some(platform) = &self.platform {
                if let Err(e) = platform.clear_preferred(device_id) {
                    tracing::debug!(
                        target: "playback::usb",
                        error = %e,
                        "clearPreferredMixerAttributes failed"
                    );
                }
            }
        }
    }

    /// 清掉已设置的首选混音器属性并释放 `usbfs` 会话租约（关闭开关、拔出设备、退出时）。
    pub fn release(&mut self) {
        self.release_mixer_only();
        #[cfg(target_os = "android")]
        {
            // 若仍有 UsbUacStream 线程在运行，其持有的 Arc 租约会推迟到 join() 后再归还接口并关闭 fd。
            self.uac_session = None;
        }
    }

    /// 仅当当前没有任何活跃 USB 播放流时才释放首选混音器属性与 `usbfs` 会话租约。
    ///
    /// 用于 `MainActivity.onDestroy()`：Android 后台播放由 `AudioService` 维持，
    /// 用户按返回键关闭 UI 时绝不能从 Activity 生命周期强行撕毁仍在播放的 USB DAC 会话。
    /// 返回 `true` 表示已执行释放，`false` 表示存在活跃流而跳过释放。
    pub fn release_if_idle(&mut self) -> bool {
        if self.has_active_stream() {
            return false;
        }
        self.release();
        true
    }

    fn has_active_stream(&self) -> bool {
        let active = ACTIVE_USB_STREAMS.load(std::sync::atomic::Ordering::Acquire) > 0;
        #[cfg(target_os = "android")]
        {
            active
                || self
                    .uac_session
                    .as_ref()
                    .is_some_and(|lease| Arc::strong_count(lease) > 1)
        }
        #[cfg(not(target_os = "android"))]
        {
            active
        }
    }

    /// 当前已经设置为首选的 (设备, 格式)。
    pub fn applied(&self) -> Option<(i32, MixerFormat)> {
        self.applied
    }

    /// 原生直出接不住这首歌时，共享输出该锁到的设备格式。
    ///
    /// 文件采样率在混音器列表里就用它；否则用最小的整数倍（44.1 kHz → 88.2 kHz），
    /// 再没有整数倍就用最接近的列出采样率。返回 `None` 表示不该改普通输出的采样率。
    pub fn shared_lock_plan(&mut self, content: PcmFormat) -> Option<UsbPlan> {
        if !self.enabled || content.sample_rate == 0 || channel_mask_for(content.channels).is_none()
        {
            return None;
        }
        let probe = self.probe_cached()?;
        // 若已通过 usbfs 打开（或已授权且没有 HAL BIT_PERFECT），优先在 usbfs 上做共享锁频，
        // 避免播放单个非标准采样率曲目（如 32 kHz）时反复剥离/重绑 snd-usb-audio。
        #[cfg(target_os = "android")]
        if let Some(host) = preferred_host_device(&probe.host_devices).cloned() {
            let hal_bp = preferred_device(&probe.devices).is_some_and(|d| {
                (probe.sdk_int == 0 || probe.sdk_int >= MIN_SDK_BIT_PERFECT)
                    && d.supports_bit_perfect()
            });
            if (self.uac_session.is_some() || !hal_bp)
                && host.has_permission
                && !self.uac_failed_ids.contains(&host.device_id)
            {
                if let Ok(lease) = self.ensure_uac_session(host.device_id) {
                    let matched = lease
                        .session
                        .lock()
                        .unwrap_or_else(|p| p.into_inner())
                        .match_shared(content);
                    if let Some((stream_index, rate, packing)) = matched {
                        return Some(UsbPlan {
                            transport: UsbTransport::UsbHost {
                                usb_device_id: host.device_id,
                                stream_index,
                            },
                            device_id: host.device_id,
                            mixer: MixerFormat {
                                encoding: encoding_for(packing),
                                sample_rate: rate,
                                channel_mask: channel_mask_for(content.channels).unwrap_or(0),
                                behavior: MIXER_BEHAVIOR_DEFAULT,
                            },
                            packing,
                            format: PcmFormat {
                                sample_rate: rate,
                                channels: content.channels,
                            },
                        });
                    }
                }
            }
        }
        if probe.sdk_int != 0 && probe.sdk_int < MIN_SDK_BIT_PERFECT {
            return None;
        }
        let device = preferred_device(&probe.devices)?;
        if device.mixer_formats.is_empty() {
            return None;
        }
        let formats = &device.mixer_formats;
        if let Some((mixer, packing)) =
            match_shared_container(content.sample_rate, content.channels, formats)
        {
            return Some(UsbPlan {
                transport: UsbTransport::AudioMixer,
                device_id: device.id,
                mixer,
                packing,
                format: content,
            });
        }
        let mut rates: Vec<u32> = formats
            .iter()
            .map(|format| format.sample_rate)
            .filter(|rate| *rate > 0)
            .collect();
        rates.sort_unstable();
        rates.dedup();
        let multiples = rates.iter().copied().filter(|rate| {
            *rate > content.sample_rate
                && content.sample_rate != 0
                && rate % content.sample_rate == 0
        });
        for rate in multiples {
            if let Some((mixer, packing)) = match_shared_container(rate, content.channels, formats)
            {
                return Some(UsbPlan {
                    transport: UsbTransport::AudioMixer,
                    device_id: device.id,
                    mixer,
                    packing,
                    format: PcmFormat {
                        sample_rate: rate,
                        channels: content.channels,
                    },
                });
            }
        }
        rates.sort_by_key(|rate| {
            (
                rate.abs_diff(content.sample_rate),
                if *rate >= content.sample_rate { 0 } else { 1 },
            )
        });
        for rate in rates {
            if let Some((mixer, packing)) = match_shared_container(rate, content.channels, formats)
            {
                return Some(UsbPlan {
                    transport: UsbTransport::AudioMixer,
                    device_id: device.id,
                    mixer,
                    packing,
                    format: PcmFormat {
                        sample_rate: rate,
                        channels: content.channels,
                    },
                });
            }
        }
        None
    }

    /// 与 [`Self::shared_lock_plan`] 选出的**同一个目标采样率**对应的所有候选容器（按位宽降序）。
    ///
    /// 调用方可以在 AAudio 拒绝首选容器时顺次重试下一个容器，保持已规划好的采样率不变。
    pub fn shared_lock_candidates(&mut self, content: PcmFormat) -> Vec<UsbPlan> {
        let Some(primary) = self.shared_lock_plan(content) else {
            return Vec::new();
        };
        if matches!(primary.transport, UsbTransport::UsbHost { .. }) {
            return vec![primary];
        }
        let Some(probe) = self.probe_cached() else {
            return vec![primary];
        };
        let Some(device) = probe.devices.iter().find(|d| d.id == primary.device_id) else {
            return vec![primary];
        };
        let list = match_shared_containers(
            primary.format.sample_rate,
            primary.format.channels,
            &device.mixer_formats,
        );
        if list.is_empty() {
            return vec![primary];
        }
        list.into_iter()
            .map(|(mixer, packing)| UsbPlan {
                transport: UsbTransport::AudioMixer,
                device_id: primary.device_id,
                mixer,
                packing,
                format: primary.format,
            })
            .collect()
    }

    /// 激活一个共享速率锁定候选方案，并更新 UI 状态。
    pub fn activate_shared_lock(&mut self, content: PcmFormat, plan: &UsbPlan) -> Result<()> {
        self.activate(plan)?;
        let (bits, float) = match plan.packing {
            NativePacking::Float32 => (32, true),
            other => (other.valid_bits(), false),
        };
        let code = if plan.format.sample_rate == content.sample_rate {
            STATUS_RATE_LOCKED
        } else {
            STATUS_RESAMPLED
        };
        self.status.format = Some(ActiveFormat {
            sample_rate: plan.format.sample_rate,
            channels: plan.format.channels,
            source_bits: bits,
            source_float: float,
            packing: plan.packing,
        });
        self.status.message = Some(code.to_string());
        self.status.device_supports_bit_perfect = false;
        self.status.state = UsbDirectState::Ready;
        Ok(())
    }

    /// 把共享输出的采样率锁到 [`Self::shared_lock_plan`] 选出的格式上。
    ///
    /// 设置失败时返回 `None`（状态已写成失败）。调用方再退回设备默认采样率。
    pub fn prepare_shared_lock(&mut self, content: PcmFormat) -> Option<UsbPlan> {
        let plan = self.shared_lock_plan(content)?;
        self.activate_shared_lock(content, &plan).ok()?;
        Some(plan)
    }

    fn probe_cached(&mut self) -> Option<UsbProbe> {
        if self.probe.is_none() {
            let platform = self.platform.as_ref()?;
            match platform.probe() {
                Ok(p) => self.probe = Some(p),
                Err(e) => {
                    tracing::warn!(target: "playback::usb", error = %e, "USB audio probe failed");
                    return None;
                }
            }
        }
        self.probe.clone()
    }

    /// 不在播放时的状态：根据开关和设备情况给出「就绪 / 等待授权 / 无设备 / 不支持」。
    fn refresh_idle_status_inner(&mut self, prompt_permission: bool) {
        if !self.enabled {
            self.status = UsbDirectStatus::default();
            return;
        }
        let Some(probe) = self.probe_cached() else {
            self.set_status(UsbDirectState::Unavailable, None, None, None);
            return;
        };
        let sdk = probe.sdk_int;
        let audio_device = preferred_device(&probe.devices).cloned();
        let host_device = preferred_host_device(&probe.host_devices).cloned();

        // Android 14+ HAL 已原生声明 BIT_PERFECT 且具备 MODIFY_AUDIO_SETTINGS 权限时直接就绪（免弹窗）。
        if probe.modify_audio_settings {
            if let Some(ref device) = audio_device {
                if (sdk == 0 || sdk >= MIN_SDK_BIT_PERFECT) && device.supports_bit_perfect() {
                    self.status = UsbDirectStatus {
                        enabled: true,
                        state: UsbDirectState::Ready,
                        device_name: Some(device.name.clone()),
                        device_supports_bit_perfect: true,
                        sdk_int: sdk,
                        format: None,
                        message: None,
                    };
                    return;
                }
            }
        }

        // 否则检查 USB Host UAC1/UAC2 设备（支持 Android 8.0+ 与缺少 BIT_PERFECT 的 OEM ROM）。
        if let Some(host) = host_device {
            if !self.uac_failed_ids.contains(&host.device_id) {
                if host.has_permission {
                    self.status = UsbDirectStatus {
                        enabled: true,
                        state: UsbDirectState::Ready,
                        device_name: Some(host.name),
                        device_supports_bit_perfect: true,
                        sdk_int: sdk,
                        format: None,
                        message: None,
                    };
                    return;
                }
                if prompt_permission && !host.permission_denied && !host.permission_pending {
                    if let Some(ref platform) = self.platform {
                        let _ = platform.request_usb_permission(host.device_id, false);
                        self.probe = None;
                    }
                }
                self.status = UsbDirectStatus {
                    enabled: true,
                    state: UsbDirectState::Ready,
                    device_name: Some(host.name),
                    device_supports_bit_perfect: false,
                    sdk_int: sdk,
                    format: None,
                    message: Some(STATUS_USB_PERMISSION.to_string()),
                };
                return;
            }
        }

        match audio_device {
            None => {
                self.status = UsbDirectStatus {
                    enabled: true,
                    state: UsbDirectState::NoDevice,
                    sdk_int: sdk,
                    ..UsbDirectStatus::default()
                };
            }
            Some(device) => {
                // 有混音器列表就能锁定采样率。比特完美只决定 UI 怎么称呼这次直出。
                let can_lock =
                    (sdk == 0 || sdk >= MIN_SDK_BIT_PERFECT) && !device.mixer_formats.is_empty();
                let state = if can_lock {
                    UsbDirectState::Ready
                } else {
                    UsbDirectState::Unsupported
                };
                let supports_bp = device.supports_bit_perfect();
                self.status = UsbDirectStatus {
                    enabled: true,
                    state,
                    device_name: Some(device.name),
                    device_supports_bit_perfect: supports_bp,
                    sdk_int: sdk,
                    format: None,
                    message: None,
                };
            }
        }
    }

    fn set_status(
        &mut self,
        state: UsbDirectState,
        device_name: Option<String>,
        format: Option<ActiveFormat>,
        message: Option<String>,
    ) {
        self.status = UsbDirectStatus {
            enabled: self.enabled,
            state,
            device_name,
            device_supports_bit_perfect: false,
            sdk_int: self.probe.as_ref().map(|p| p.sdk_int).unwrap_or(0),
            format,
            message,
        };
    }

    fn set_device_status(
        &mut self,
        state: UsbDirectState,
        device: &UsbAudioDevice,
        sdk: i32,
        format: Option<ActiveFormat>,
        message: &str,
    ) {
        tracing::warn!(target: "playback::usb", state = ?state, "{message}");
        self.status = UsbDirectStatus {
            enabled: true,
            state,
            device_name: Some(device.name.clone()),
            device_supports_bit_perfect: device.supports_bit_perfect(),
            sdk_int: sdk,
            format,
            message: Some(message.to_string()),
        };
    }
}

// ---------------------------------------------------------------------------
// 进程级单例（输出后端和桥接层共用）
// ---------------------------------------------------------------------------

/// 当前存活的 Android USB 直出流计数（`usbfs` 与 `AAudio` 共用）。
static ACTIVE_USB_STREAMS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// 活跃 USB 流的 RAII 计数守卫：在流启动后创建，流线程 `stop()` / `join()` 完成后才递减。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) struct ActiveUsbStreamGuard;

#[cfg_attr(not(target_os = "android"), allow(dead_code))]
impl ActiveUsbStreamGuard {
    pub(crate) fn acquire() -> Self {
        ACTIVE_USB_STREAMS.fetch_add(1, std::sync::atomic::Ordering::AcqRel);
        Self
    }
}

impl Drop for ActiveUsbStreamGuard {
    fn drop(&mut self) {
        ACTIVE_USB_STREAMS.fetch_sub(1, std::sync::atomic::Ordering::AcqRel);
    }
}

fn global() -> &'static Mutex<UsbDirectController> {
    static CONTROLLER: OnceLock<Mutex<UsbDirectController>> = OnceLock::new();
    CONTROLLER.get_or_init(|| Mutex::new(UsbDirectController::default()))
}

fn with_global<T>(f: impl FnOnce(&mut UsbDirectController) -> T) -> T {
    let mut guard = match global().lock() {
        Ok(g) => g,
        Err(poisoned) => poisoned.into_inner(),
    };
    f(&mut guard)
}

/// 登记平台能力（Android 桥接层启动时调用一次）。
pub fn register_usb_platform(platform: Arc<dyn UsbAudioPlatform>) {
    with_global(|c| c.set_platform(platform));
}

/// 打开 / 关闭 USB 直出。真正生效要配合引擎切到 [`super::OutputMode::Exclusive`]。
pub fn set_usb_direct_enabled(enabled: bool) {
    with_global(|c| c.set_enabled(enabled));
}

/// 是否打开了 USB 直出。
pub fn usb_direct_enabled() -> bool {
    with_global(|c| c.enabled())
}

/// 当前状态快照。
pub fn usb_direct_status() -> UsbDirectStatus {
    with_global(|c| c.status())
}

/// USB 设备插拔 / 权限变更通知。返回 `true` 表示引擎应重建输出流。
pub fn usb_devices_changed() -> bool {
    with_global(UsbDirectController::devices_changed)
}

/// 手动刷新 USB 设备状态（若存在未授权 USB Host DAC 且未拒绝，触发一次系统权限弹窗）。
pub fn refresh_usb_direct() {
    with_global(UsbDirectController::manual_refresh);
}

#[cfg(target_os = "android")]
pub(crate) fn current_uac_session_global() -> Option<Arc<OwnedUsbHostSession>> {
    with_global(|c| c.current_uac_session())
}

#[cfg(target_os = "android")]
pub(crate) fn ensure_uac_session_global(usb_device_id: i32) -> Result<Arc<OwnedUsbHostSession>> {
    with_global(|c| c.ensure_uac_session(usb_device_id))
}

#[cfg(target_os = "android")]
pub(crate) fn mark_uac_failed_global(usb_device_id: i32, reason: &str) {
    with_global(|c| {
        c.drop_uac_session_and_mark_failed(usb_device_id);
        c.mark_failed(reason);
    });
}

/// 清掉首选混音器属性（强制释放，如关闭开关或断开设备时）。
pub fn usb_direct_release() {
    with_global(UsbDirectController::release);
}

/// 仅当没有活跃 USB 播放流时才释放首选混音器属性与 `usbfs` 会话租约（供 `MainActivity.onDestroy` 调用）。
///
/// 返回 `true` 表示当前空闲并已释放；返回 `false` 表示后台仍有活跃 USB 播放流（例如 `AudioService`
/// 仍在后台通过 USB DAC 播放），保留会话不打断音频且不触发 fd use-after-close。
pub fn usb_direct_release_if_idle() -> bool {
    with_global(UsbDirectController::release_if_idle)
}

/// 当前是否存在正在运行的 USB DAC 直出流。
pub fn usb_direct_has_active_stream() -> bool {
    with_global(|c| c.has_active_stream())
}

/// 当前设备探测结果（诊断用；会刷新缓存）。
pub fn usb_direct_probe() -> Option<UsbProbe> {
    with_global(|c| {
        c.probe = None;
        c.probe_cached()
    })
}

/// 输出后端用：协商计划。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn plan_global(
    requested: PcmFormat,
    native: NativeSampleFormat,
) -> Result<Option<UsbPlan>> {
    with_global(|c| c.plan(requested, native))
}

/// 输出后端用：协商并设置首选混音器属性。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn prepare_global(requested: PcmFormat, native: NativeSampleFormat) -> Result<UsbPlan> {
    with_global(|c| {
        let plan = c.plan(requested, native)?.ok_or_else(|| {
            LekisError::new(
                ErrorCode::Unsupported,
                "no USB audio device for direct output",
            )
        })?;
        c.activate(&plan)?;
        Ok(plan)
    })
}

/// 输出后端用：流已打开 / 打开失败 / 改走普通输出。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn mark_active_global() {
    with_global(UsbDirectController::mark_active);
}

/// 见 [`UsbDirectController::mark_failed`]。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn mark_failed_global(reason: &str) {
    with_global(|c| c.mark_failed(reason));
}

/// 见 [`UsbDirectController::on_shared_output`]。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn on_shared_output_global() {
    with_global(UsbDirectController::on_shared_output);
}

/// 共享输出开流前要锁定的设备格式。没有可锁的 USB 混音器时返回 `None`。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn shared_lock_format(content: PcmFormat) -> Option<PcmFormat> {
    with_global(|controller| controller.shared_lock_plan(content).map(|plan| plan.format))
}

/// 见 [`UsbDirectController::shared_lock_candidates`]。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn shared_lock_candidates_global(content: PcmFormat) -> Vec<UsbPlan> {
    with_global(|controller| controller.shared_lock_candidates(content))
}

/// 见 [`UsbDirectController::activate_shared_lock`]。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn activate_shared_lock_global(content: PcmFormat, plan: &UsbPlan) -> Result<()> {
    with_global(|controller| controller.activate_shared_lock(content, plan))
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    const STEREO: i32 = CHANNEL_OUT_STEREO;

    fn bp(encoding: i32, rate: u32) -> MixerFormat {
        MixerFormat {
            encoding,
            sample_rate: rate,
            channel_mask: STEREO,
            behavior: MIXER_BEHAVIOR_BIT_PERFECT,
        }
    }

    fn fmt(rate: u32, channels: u16) -> PcmFormat {
        PcmFormat {
            sample_rate: rate,
            channels,
        }
    }

    /// 假平台：记录 set / clear 调用。
    #[derive(Default)]
    struct FakePlatform {
        probe: Mutex<UsbProbe>,
        fail_set: bool,
        calls: Mutex<Vec<String>>,
    }

    impl FakePlatform {
        fn with(sdk: i32, devices: Vec<UsbAudioDevice>) -> Arc<Self> {
            Arc::new(Self {
                probe: Mutex::new(UsbProbe {
                    sdk_int: sdk,
                    modify_audio_settings: true,
                    devices,
                    host_devices: Vec::new(),
                }),
                ..Self::default()
            })
        }
        fn calls(&self) -> Vec<String> {
            self.calls.lock().unwrap().clone()
        }
    }

    impl UsbAudioPlatform for FakePlatform {
        fn probe(&self) -> Result<UsbProbe> {
            Ok(self.probe.lock().unwrap().clone())
        }
        fn set_preferred(&self, device_id: i32, format: &MixerFormat) -> Result<()> {
            self.calls.lock().unwrap().push(format!(
                "set {device_id} {} {}",
                format.encoding, format.sample_rate
            ));
            if self.fail_set {
                Err(LekisError::new(ErrorCode::Io, "HAL refused"))
            } else {
                Ok(())
            }
        }
        fn clear_preferred(&self, device_id: i32) -> Result<()> {
            self.calls
                .lock()
                .unwrap()
                .push(format!("clear {device_id}"));
            Ok(())
        }
        fn request_usb_permission(&self, usb_device_id: i32, force: bool) -> Result<String> {
            self.calls
                .lock()
                .unwrap()
                .push(format!("usb_request {usb_device_id} {force}"));
            Ok("requested".to_string())
        }
        fn reset_usb_permission_denied(&self) -> Result<()> {
            self.calls
                .lock()
                .unwrap()
                .push("usb_reset_denied".to_string());
            Ok(())
        }
    }

    fn dac(formats: Vec<MixerFormat>) -> UsbAudioDevice {
        UsbAudioDevice {
            id: 42,
            name: "Test DAC".into(),
            mixer_formats: formats,
        }
    }

    fn controller(platform: Arc<FakePlatform>) -> UsbDirectController {
        let mut c = UsbDirectController::new(Some(platform));
        c.set_enabled(true);
        c
    }

    #[test]
    fn matches_exact_rate_channels_and_encoding() {
        let formats = [
            bp(encoding::PCM_16BIT, 44_100),
            bp(encoding::PCM_24BIT_PACKED, 96_000),
            bp(encoding::PCM_32BIT, 96_000),
        ];
        let (m, p) = match_mixer(
            fmt(96_000, 2),
            NativeSampleFormat::Int { bits: 24 },
            &formats,
        )
        .unwrap();
        assert_eq!(m.encoding, encoding::PCM_24BIT_PACKED);
        assert_eq!(p, NativePacking::Int24Packed);

        // 采样率不同就不匹配（不允许系统重采样）。
        assert!(match_mixer(
            fmt(48_000, 2),
            NativeSampleFormat::Int { bits: 24 },
            &formats
        )
        .is_none());
    }

    #[test]
    fn prefers_narrowest_lossless_container() {
        // 24 bit 源：只有 32 bit 容器时用 24-in-32。
        let formats = [bp(encoding::PCM_32BIT, 48_000)];
        let (_, p) = match_mixer(
            fmt(48_000, 2),
            NativeSampleFormat::Int { bits: 24 },
            &formats,
        )
        .unwrap();
        assert_eq!(p, NativePacking::Int24In32);

        // 16 bit 源：16 > 24 packed > 32。
        let formats = [
            bp(encoding::PCM_32BIT, 44_100),
            bp(encoding::PCM_24BIT_PACKED, 44_100),
        ];
        let (_, p) = match_mixer(
            fmt(44_100, 2),
            NativeSampleFormat::Int { bits: 16 },
            &formats,
        )
        .unwrap();
        assert_eq!(p, NativePacking::Int24Packed);
    }

    #[test]
    fn rejects_lossy_or_non_bit_perfect_entries() {
        // 24 bit 源不能放进 16 bit 容器。
        let formats = [bp(encoding::PCM_16BIT, 48_000)];
        assert!(match_mixer(
            fmt(48_000, 2),
            NativeSampleFormat::Int { bits: 24 },
            &formats
        )
        .is_none());
        // MIXER_BEHAVIOR_DEFAULT 的条目不算。
        let mut default_behavior = bp(encoding::PCM_16BIT, 48_000);
        default_behavior.behavior = 0;
        assert!(match_mixer(
            fmt(48_000, 2),
            NativeSampleFormat::Int { bits: 16 },
            &[default_behavior]
        )
        .is_none());
        // 浮点源只接受 float 容器。
        assert!(match_mixer(
            fmt(48_000, 2),
            NativeSampleFormat::Float32,
            &[bp(encoding::PCM_32BIT, 48_000)]
        )
        .is_none());
        // 多声道不做比特完美。
        assert!(match_mixer(
            fmt(48_000, 6),
            NativeSampleFormat::Int { bits: 16 },
            &[bp(encoding::PCM_16BIT, 48_000)]
        )
        .is_none());
    }

    #[test]
    fn mono_needs_mono_mask() {
        let mut mono = bp(encoding::PCM_16BIT, 48_000);
        mono.channel_mask = CHANNEL_OUT_MONO;
        assert!(match_mixer(
            fmt(48_000, 1),
            NativeSampleFormat::Int { bits: 16 },
            &[mono]
        )
        .is_some());
        assert!(match_mixer(
            fmt(48_000, 1),
            NativeSampleFormat::Int { bits: 16 },
            &[bp(encoding::PCM_16BIT, 48_000)]
        )
        .is_none());
    }

    #[test]
    fn disabled_or_no_device_is_silent_fallback() {
        let platform = FakePlatform::with(36, vec![]);
        let mut c = UsbDirectController::new(Some(platform.clone()));
        let native = NativeSampleFormat::Int { bits: 16 };
        assert_eq!(c.plan(fmt(44_100, 2), native).unwrap(), None);
        assert_eq!(c.status().state, UsbDirectState::Disabled);

        c.set_enabled(true);
        assert_eq!(c.status().state, UsbDirectState::NoDevice);
        assert_eq!(c.plan(fmt(44_100, 2), native).unwrap(), None);
        assert_eq!(c.status().state, UsbDirectState::NoDevice);
        assert_eq!(platform.calls(), vec!["usb_reset_denied"]);
    }

    #[test]
    fn no_platform_is_unavailable() {
        let mut c = UsbDirectController::new(None);
        c.set_enabled(true);
        assert_eq!(c.status().state, UsbDirectState::Unavailable);
        let r = c.plan(fmt(44_100, 2), NativeSampleFormat::Int { bits: 16 });
        assert_eq!(r.unwrap(), None);
    }

    #[test]
    fn old_android_or_unsupported_hal_falls_back_with_reason() {
        let native = NativeSampleFormat::Int { bits: 16 };
        let old = FakePlatform::with(33, vec![dac(vec![bp(encoding::PCM_16BIT, 44_100)])]);
        let mut c = controller(old);
        assert_eq!(c.status().state, UsbDirectState::Unsupported);
        assert!(c.plan(fmt(44_100, 2), native).is_err());
        assert_eq!(c.status().state, UsbDirectState::Unsupported);
        assert_eq!(c.status().device_name.as_deref(), Some("Test DAC"));

        let no_hal = FakePlatform::with(36, vec![dac(vec![])]);
        let mut c = controller(no_hal);
        assert!(c.plan(fmt(44_100, 2), native).is_err());
        let s = c.status();
        assert_eq!(s.state, UsbDirectState::Unsupported);
        assert!(!s.device_supports_bit_perfect);
        assert!(s.message.is_some());
    }

    #[test]
    fn activate_sets_once_and_switches_per_format() {
        let platform = FakePlatform::with(
            36,
            vec![dac(vec![
                bp(encoding::PCM_16BIT, 44_100),
                bp(encoding::PCM_24BIT_PACKED, 96_000),
            ])],
        );
        let mut c = controller(platform.clone());
        let cd = NativeSampleFormat::Int { bits: 16 };
        let hires = NativeSampleFormat::Int { bits: 24 };

        let plan = c.plan(fmt(44_100, 2), cd).unwrap().unwrap();
        assert_eq!(plan.device_id, 42);
        c.activate(&plan).unwrap();
        c.mark_active();
        assert_eq!(c.status().state, UsbDirectState::Active);
        // 同一格式的下一首：不重复设置（避免路由切换的爆音）。
        let plan2 = c.plan(fmt(44_100, 2), cd).unwrap().unwrap();
        c.activate(&plan2).unwrap();
        assert_eq!(platform.calls(), vec!["usb_reset_denied", "set 42 2 44100"]);

        // 格式变了：重新设置。
        let plan3 = c.plan(fmt(96_000, 2), hires).unwrap().unwrap();
        c.activate(&plan3).unwrap();
        assert_eq!(platform.calls().last().unwrap(), "set 42 21 96000");
        let f = c.status().format.unwrap();
        assert_eq!((f.sample_rate, f.source_bits), (96_000, 24));

        // 不支持的格式：清掉首选属性，状态是格式回退。
        assert!(c.plan(fmt(192_000, 2), hires).is_err());
        assert_eq!(platform.calls().last().unwrap(), "clear 42");
        assert_eq!(c.status().state, UsbDirectState::FormatFallback);
        assert_eq!(c.applied(), None);
    }

    #[test]
    fn set_failure_clears_and_reports() {
        let platform = Arc::new(FakePlatform {
            probe: Mutex::new(UsbProbe {
                sdk_int: 36,
                modify_audio_settings: true,
                devices: vec![dac(vec![bp(encoding::PCM_16BIT, 44_100)])],
                host_devices: Vec::new(),
            }),
            fail_set: true,
            calls: Mutex::new(vec![]),
        });
        let mut c = controller(platform);
        let plan = c
            .plan(fmt(44_100, 2), NativeSampleFormat::Int { bits: 16 })
            .unwrap()
            .unwrap();
        assert!(c.activate(&plan).is_err());
        assert_eq!(c.status().state, UsbDirectState::Failed);
        assert_eq!(c.applied(), None);
    }

    #[test]
    fn disable_unplug_and_shared_output_release_preferred() {
        let platform = FakePlatform::with(36, vec![dac(vec![bp(encoding::PCM_16BIT, 44_100)])]);
        let native = NativeSampleFormat::Int { bits: 16 };
        let mut c = controller(platform.clone());
        let plan = c.plan(fmt(44_100, 2), native).unwrap().unwrap();
        c.activate(&plan).unwrap();

        // 普通输出开流时清掉。
        c.on_shared_output();
        assert_eq!(platform.calls().last().unwrap(), "clear 42");

        // 拔掉设备时清掉，状态变为无设备。
        c.activate(&plan).unwrap();
        platform.probe.lock().unwrap().devices.clear();
        c.devices_changed();
        assert_eq!(platform.calls().last().unwrap(), "clear 42");
        assert_eq!(c.status().state, UsbDirectState::NoDevice);

        // 重新插上 + 关闭开关时清掉。
        platform.probe.lock().unwrap().devices = vec![dac(vec![bp(encoding::PCM_16BIT, 44_100)])];
        c.devices_changed();
        assert_eq!(c.status().state, UsbDirectState::Ready);
        let plan = c.plan(fmt(44_100, 2), native).unwrap().unwrap();
        c.activate(&plan).unwrap();
        c.set_enabled(false);
        assert_eq!(platform.calls().last().unwrap(), "clear 42");
        assert_eq!(c.status().state, UsbDirectState::Disabled);
    }

    #[test]
    fn prefers_bit_perfect_device_when_multiple_usb_endpoints_exist() {
        let headset_without_bp = UsbAudioDevice {
            id: 10,
            name: "USB Headset".into(),
            mixer_formats: vec![MixerFormat {
                encoding: encoding::PCM_32BIT,
                sample_rate: 384_000,
                channel_mask: STEREO,
                behavior: 0,
            }],
        };
        let dac_with_bp = UsbAudioDevice {
            id: 42,
            name: "USB DAC".into(),
            mixer_formats: vec![bp(encoding::PCM_24BIT_PACKED, 96_000)],
        };
        let platform = FakePlatform::with(36, vec![headset_without_bp, dac_with_bp]);
        let mut c = controller(platform);
        assert_eq!(c.status().state, UsbDirectState::Ready);
        assert_eq!(c.status().device_name.as_deref(), Some("USB DAC"));
        let plan = c
            .plan(fmt(96_000, 2), NativeSampleFormat::Int { bits: 24 })
            .unwrap()
            .unwrap();
        assert_eq!(plan.device_id, 42);
    }

    fn onix_formats() -> Vec<MixerFormat> {
        // ColorOS 上 ONIX XI1 的形状：每个采样率都有，但 behavior 全是 DEFAULT，没有 44.1 / 48。
        let rates = [64_000, 88_200, 96_000, 176_400, 192_000, 352_800, 384_000];
        let encodings = [
            encoding::PCM_16BIT,
            encoding::PCM_24BIT_PACKED,
            encoding::PCM_32BIT,
        ];
        rates
            .into_iter()
            .flat_map(|rate| {
                encodings.into_iter().map(move |encoding| MixerFormat {
                    encoding,
                    sample_rate: rate,
                    channel_mask: STEREO,
                    behavior: MIXER_BEHAVIOR_DEFAULT,
                })
            })
            .collect()
    }

    #[test]
    fn default_mixer_behavior_locks_exact_rate_and_does_not_claim_bit_perfect() {
        let platform = FakePlatform::with(36, vec![dac(onix_formats())]);
        let mut c = controller(platform.clone());
        assert_eq!(c.status().state, UsbDirectState::Ready);
        assert!(!c.status().device_supports_bit_perfect);

        let plan = c
            .plan(fmt(96_000, 2), NativeSampleFormat::Int { bits: 24 })
            .unwrap()
            .unwrap();
        assert_eq!(plan.mixer.sample_rate, 96_000);
        assert_eq!(plan.mixer.behavior, MIXER_BEHAVIOR_DEFAULT);
        assert_eq!(plan.packing, NativePacking::Int24Packed);
        assert!(!c.status().device_supports_bit_perfect);
        assert_eq!(c.status().message.as_deref(), Some(STATUS_MIXER_DEFAULT));
        c.activate(&plan).unwrap();
        c.mark_active();
        assert_eq!(c.status().state, UsbDirectState::Active);
        assert_eq!(c.status().message.as_deref(), Some(STATUS_MIXER_DEFAULT));
        assert_eq!(
            platform.calls(),
            vec!["usb_reset_denied", "set 42 21 96000"]
        );

        // 44.1 / 48 不在列表里，原生直出拒绝，共享输出锁到最小整数倍，而不是 384 kHz。
        assert!(c
            .plan(fmt(44_100, 2), NativeSampleFormat::Int { bits: 16 })
            .is_err());
        let locked = c.prepare_shared_lock(fmt(44_100, 2)).unwrap();
        assert_eq!(locked.format.sample_rate, 88_200);
        assert_eq!(locked.packing, NativePacking::Int32);
        assert_eq!(c.status().message.as_deref(), Some(STATUS_RESAMPLED));
        assert!(!c.status().device_supports_bit_perfect);
        assert_eq!(platform.calls().last().unwrap(), "set 42 22 88200");

        let locked = c.shared_lock_plan(fmt(48_000, 2)).unwrap();
        assert_eq!(locked.format.sample_rate, 96_000);
    }

    #[test]
    fn bit_perfect_entry_wins_and_unspecified_mask_can_lock() {
        let formats = vec![
            MixerFormat {
                encoding: encoding::PCM_24BIT_PACKED,
                sample_rate: 96_000,
                channel_mask: STEREO,
                behavior: MIXER_BEHAVIOR_DEFAULT,
            },
            bp(encoding::PCM_24BIT_PACKED, 96_000),
        ];
        let mut c = controller(FakePlatform::with(36, vec![dac(formats)]));
        let plan = c
            .plan(fmt(96_000, 2), NativeSampleFormat::Int { bits: 24 })
            .unwrap()
            .unwrap();
        assert!(plan.mixer.is_bit_perfect());
        assert!(c.status().device_supports_bit_perfect);
        assert!(c.status().message.is_none());

        let mask_unset = vec![MixerFormat {
            encoding: encoding::PCM_16BIT,
            sample_rate: 48_000,
            channel_mask: 0,
            behavior: MIXER_BEHAVIOR_DEFAULT,
        }];
        let mut c = controller(FakePlatform::with(36, vec![dac(mask_unset)]));
        let plan = c
            .plan(fmt(48_000, 2), NativeSampleFormat::Int { bits: 16 })
            .unwrap()
            .unwrap();
        assert_eq!(plan.mixer.channel_mask, 0);
        assert_eq!(c.status().message.as_deref(), Some(STATUS_MIXER_DEFAULT));
    }

    #[test]
    fn shared_lock_candidates_order_all_containers_at_locked_rate_and_prefer_exact_mask() {
        // ONIX XI1 在 ColorOS 17 上每个采样率/编码同时报 mask=0 与 mask=12（behavior=0）。
        let mut formats = Vec::new();
        for encoding in [
            encoding::PCM_16BIT,
            encoding::PCM_24BIT_PACKED,
            encoding::PCM_32BIT,
        ] {
            // 故意把 mask=0 放在前面，确认仍优先选精确的 STEREO (12)。
            formats.push(MixerFormat {
                encoding,
                sample_rate: 88_200,
                channel_mask: 0,
                behavior: MIXER_BEHAVIOR_DEFAULT,
            });
            formats.push(MixerFormat {
                encoding,
                sample_rate: 88_200,
                channel_mask: STEREO,
                behavior: MIXER_BEHAVIOR_DEFAULT,
            });
        }
        let mut c = controller(FakePlatform::with(37, vec![dac(formats)]));
        let candidates = c.shared_lock_candidates(fmt(44_100, 2));
        let packings: Vec<NativePacking> = candidates.iter().map(|p| p.packing).collect();
        assert_eq!(
            packings,
            vec![
                NativePacking::Int32,
                NativePacking::Int24Packed,
                NativePacking::Int16,
            ]
        );
        assert!(candidates.iter().all(|p| p.format.sample_rate == 88_200));
        assert!(candidates.iter().all(|p| p.mixer.channel_mask == STEREO));

        // 若首个容器被 AAudio 拒绝，可激活次选容器并保持 STATUS_RESAMPLED。
        c.activate_shared_lock(fmt(44_100, 2), &candidates[1])
            .unwrap();
        assert_eq!(c.status().message.as_deref(), Some(STATUS_RESAMPLED));
        assert_eq!(
            c.status().format.unwrap().packing,
            NativePacking::Int24Packed
        );
    }

    #[test]
    fn prompts_usb_host_permission_when_oem_hal_lacks_bit_perfect_and_falls_back() {
        let host = UsbHostDevice {
            device_id: 1002,
            name: "iBasso DC04U".into(),
            vendor_id: 0x1234,
            product_id: 0x5678,
            has_permission: false,
            permission_pending: false,
            permission_denied: false,
            opened: false,
        };
        let platform = Arc::new(FakePlatform {
            probe: Mutex::new(UsbProbe {
                sdk_int: 37,
                modify_audio_settings: true,
                devices: vec![dac(onix_formats())],
                host_devices: vec![host],
            }),
            fail_set: false,
            calls: Mutex::new(vec![]),
        });
        let mut c = controller(platform.clone());
        assert_eq!(c.status().state, UsbDirectState::Ready);
        assert_eq!(c.status().message.as_deref(), Some(STATUS_USB_PERMISSION));
        assert!(platform
            .calls()
            .iter()
            .any(|call| call == "usb_request 1002 false"));

        // 授权前仍可退回到 AudioManager 默认混音器锁频（不静音）。
        let plan = c
            .plan(fmt(96_000, 2), NativeSampleFormat::Int { bits: 24 })
            .unwrap()
            .unwrap();
        assert_eq!(plan.transport, UsbTransport::AudioMixer);
        assert_eq!(plan.mixer.sample_rate, 96_000);

        // 授权后状态立即显示真正支持比特完美（即使 Android < 14 也可用）。
        {
            let mut p = platform.probe.lock().unwrap();
            p.sdk_int = 31;
            p.host_devices[0].has_permission = true;
        }
        c.devices_changed();
        assert_eq!(c.status().state, UsbDirectState::Ready);
        assert!(c.status().device_supports_bit_perfect);
        assert!(c.status().message.is_none());
    }

    #[test]
    fn release_if_idle_keeps_active_stream_alive_and_releases_once_stopped() {
        let platform =
            FakePlatform::with(34, vec![dac(vec![bp(encoding::PCM_24BIT_PACKED, 96_000)])]);
        let mut c = controller(platform.clone());
        let plan = c
            .plan(fmt(96_000, 2), NativeSampleFormat::Int { bits: 24 })
            .unwrap()
            .unwrap();
        c.activate(&plan).unwrap();
        c.mark_active();
        assert!(c.applied().is_some());

        // While a USB stream is active (e.g. background AudioService playback),
        // Activity.onDestroy -> release_if_idle() must NOT clear mixer attributes or drop the session.
        let guard = ActiveUsbStreamGuard::acquire();
        assert!(!c.release_if_idle());
        assert!(c.applied().is_some());
        assert!(
            !platform
                .calls()
                .iter()
                .any(|call| call.starts_with("clear ")),
            "must not clear preferred mixer while stream is active"
        );

        // Once the stream stops and joins, release_if_idle() releases cleanly.
        drop(guard);
        assert!(c.release_if_idle());
        assert!(c.applied().is_none());
        assert!(
            platform.calls().iter().any(|call| call == "clear 42"),
            "idle release should clear preferred mixer"
        );
    }
}
