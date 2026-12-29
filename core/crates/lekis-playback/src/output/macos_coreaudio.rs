//! macOS CoreAudio 独占模式（Hog Mode）与指定输出设备自动采样率切换（PLY-05）。
//!
//! 能力：
//! - 按 `device_id`（cpal 的 `coreaudio:<UID>` 格式）精确定位目标 CoreAudio 输出设备，
//!   不再仅操作默认设备；找不到或未指定时平滑回落到系统默认输出设备；
//! - 获取 CoreAudio Hog Mode（`kAudioDevicePropertyHogMode` / `'oink'`）独占访问 DAC，
//!   避免系统提示音与混音器干扰；退出或切回共享模式时在 [`SampleRateGuard::drop`] 自动释放
//!   Hog Mode 并恢复设备原有标称采样率。

#![cfg(target_os = "macos")]
#![allow(unsafe_code)]

use core::ffi::{c_char, c_void};
use lekis_types::{ErrorCode, LekisError, Result};

type AudioObjectId = u32;
type OSStatus = i32;
type CFTypeRef = *const c_void;
type CFStringRef = *const c_void;
type CFStringEncoding = u32;

const K_AUDIO_OBJECT_SYSTEM_OBJECT: AudioObjectId = 1;
const K_AUDIO_HARDWARE_PROPERTY_DEVICES: u32 = u32::from_be_bytes(*b"dev#");
const K_AUDIO_HARDWARE_PROPERTY_DEFAULT_OUTPUT_DEVICE: u32 = u32::from_be_bytes(*b"dOut");
const K_AUDIO_DEVICE_PROPERTY_DEVICE_UID: u32 = u32::from_be_bytes(*b"uid ");
const K_AUDIO_DEVICE_PROPERTY_NOMINAL_SAMPLE_RATE: u32 = u32::from_be_bytes(*b"nsrt");
const K_AUDIO_DEVICE_PROPERTY_AVAILABLE_NOMINAL_SAMPLE_RATES: u32 = u32::from_be_bytes(*b"nsr#");
const K_AUDIO_DEVICE_PROPERTY_HOG_MODE: u32 = u32::from_be_bytes(*b"oink");
const K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL: u32 = u32::from_be_bytes(*b"glob");
const K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT: u32 = u32::from_be_bytes(*b"outp");
const K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN: u32 = 0;
const K_CF_STRING_ENCODING_UTF8: CFStringEncoding = 0x0800_0100;

#[repr(C)]
struct AudioObjectPropertyAddress {
    selector: u32,
    scope: u32,
    element: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct AudioValueRange {
    min: f64,
    max: f64,
}

#[link(name = "CoreAudio", kind = "framework")]
extern "C" {
    fn AudioObjectGetPropertyDataSize(
        in_object_id: AudioObjectId,
        in_address: *const AudioObjectPropertyAddress,
        in_qualifier_data_size: u32,
        in_qualifier_data: *const c_void,
        out_data_size: *mut u32,
    ) -> OSStatus;

    fn AudioObjectGetPropertyData(
        in_object_id: AudioObjectId,
        in_address: *const AudioObjectPropertyAddress,
        in_qualifier_data_size: u32,
        in_qualifier_data: *const c_void,
        io_data_size: *mut u32,
        out_data: *mut c_void,
    ) -> OSStatus;

    fn AudioObjectSetPropertyData(
        in_object_id: AudioObjectId,
        in_address: *const AudioObjectPropertyAddress,
        in_qualifier_data_size: u32,
        in_qualifier_data: *const c_void,
        in_data_size: u32,
        in_data: *const c_void,
    ) -> OSStatus;
}

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" {
    fn CFStringGetCString(
        the_string: CFStringRef,
        buffer: *mut c_char,
        buffer_size: isize,
        encoding: CFStringEncoding,
    ) -> u8;

    fn CFRelease(cf: CFTypeRef);
}

/// CoreAudio 独占与采样率守卫：销毁时自动恢复原有标称采样率并释放 Hog Mode。
pub struct SampleRateGuard {
    device_id: AudioObjectId,
    previous_rate: Option<f64>,
    hog_acquired: bool,
    rate_matched: bool,
}

impl SampleRateGuard {
    /// 是否成功获取了 CoreAudio Hog Mode 独占锁。
    pub fn hog_mode_active(&self) -> bool {
        self.hog_acquired
    }

    /// 硬件标称采样率是否已匹配请求的采样率。
    pub fn rate_matched(&self) -> bool {
        self.rate_matched
    }

    /// 本次守卫是否实际取得了独占控制（获取 Hog Mode 或完成了硬件采样率锁定）且采样率匹配。
    pub fn is_exclusive(&self) -> bool {
        self.rate_matched && (self.hog_acquired || self.previous_rate.is_some())
    }
}

impl Drop for SampleRateGuard {
    fn drop(&mut self) {
        if let Some(prev) = self.previous_rate {
            let _ = set_nominal_sample_rate(self.device_id, prev);
        }
        if self.hog_acquired {
            let _ = release_hog_mode(self.device_id);
        }
    }
}

/// 从 cpal 的设备 ID（如 `coreaudio:BuiltInSpeakerDevice`）剥离宿主前缀，提取 CoreAudio UID。
fn raw_coreaudio_uid(id: &str) -> &str {
    id.strip_prefix("coreaudio:").unwrap_or(id)
}

fn default_output_device_id() -> Result<AudioObjectId> {
    let addr = AudioObjectPropertyAddress {
        selector: K_AUDIO_HARDWARE_PROPERTY_DEFAULT_OUTPUT_DEVICE,
        scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
        element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
    };
    let mut dev: AudioObjectId = 0;
    let mut size = std::mem::size_of::<AudioObjectId>() as u32;
    let status = unsafe {
        AudioObjectGetPropertyData(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            (&mut dev as *mut AudioObjectId).cast::<c_void>(),
        )
    };
    if status != 0 || dev == 0 {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            format!("CoreAudio default output unavailable (OSStatus {status})"),
        ));
    }
    Ok(dev)
}

fn list_device_ids() -> Vec<AudioObjectId> {
    let addr = AudioObjectPropertyAddress {
        selector: K_AUDIO_HARDWARE_PROPERTY_DEVICES,
        scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
        element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
    };
    let mut size = 0u32;
    let st = unsafe {
        AudioObjectGetPropertyDataSize(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
        )
    };
    if st != 0 || size == 0 {
        return Vec::new();
    }
    let count = (size as usize) / std::mem::size_of::<AudioObjectId>();
    let mut devs = vec![0u32; count];
    let st = unsafe {
        AudioObjectGetPropertyData(
            K_AUDIO_OBJECT_SYSTEM_OBJECT,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            devs.as_mut_ptr().cast::<c_void>(),
        )
    };
    if st != 0 {
        return Vec::new();
    }
    devs
}

fn device_uid(device_id: AudioObjectId) -> Option<String> {
    let addr = AudioObjectPropertyAddress {
        selector: K_AUDIO_DEVICE_PROPERTY_DEVICE_UID,
        scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
        element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
    };
    let mut uid_ref: CFStringRef = std::ptr::null();
    let mut size = std::mem::size_of::<CFStringRef>() as u32;
    let status = unsafe {
        AudioObjectGetPropertyData(
            device_id,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            (&mut uid_ref as *mut CFStringRef).cast::<c_void>(),
        )
    };
    if status != 0 || uid_ref.is_null() {
        return None;
    }
    let mut buf: [c_char; 512] = [0; 512];
    let ok = unsafe {
        CFStringGetCString(
            uid_ref,
            buf.as_mut_ptr(),
            buf.len() as isize,
            K_CF_STRING_ENCODING_UTF8,
        )
    };
    unsafe {
        CFRelease(uid_ref);
    }
    if ok == 0 {
        return None;
    }
    let cstr = unsafe { std::ffi::CStr::from_ptr(buf.as_ptr()) };
    cstr.to_str().ok().map(str::to_owned)
}

/// 按可选 `device_id` 解析 CoreAudio `AudioObjectId`；未指定或找不到时回落默认输出设备。
fn resolve_output_device_id(device_id: Option<&str>) -> Result<AudioObjectId> {
    if let Some(requested) = device_id {
        let target_uid = raw_coreaudio_uid(requested);
        for dev in list_device_ids() {
            if device_uid(dev).as_deref() == Some(target_uid) {
                return Ok(dev);
            }
        }
        tracing::warn!(
            target: "playback::coreaudio",
            requested_uid = %target_uid,
            "requested CoreAudio device UID not found, falling back to default output"
        );
    }
    default_output_device_id()
}

fn nominal_sample_rate(device_id: AudioObjectId) -> Result<f64> {
    let addr = AudioObjectPropertyAddress {
        selector: K_AUDIO_DEVICE_PROPERTY_NOMINAL_SAMPLE_RATE,
        scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT,
        element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
    };
    let mut rate = 0.0f64;
    let mut size = std::mem::size_of::<f64>() as u32;
    let status = unsafe {
        AudioObjectGetPropertyData(
            device_id,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            (&mut rate as *mut f64).cast::<c_void>(),
        )
    };
    if status != 0 {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            format!("CoreAudio get nominal rate failed (OSStatus {status})"),
        ));
    }
    Ok(rate)
}

fn device_supports_rate(device_id: AudioObjectId, target: f64) -> bool {
    let addr = AudioObjectPropertyAddress {
        selector: K_AUDIO_DEVICE_PROPERTY_AVAILABLE_NOMINAL_SAMPLE_RATES,
        scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT,
        element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
    };
    let mut size = 0u32;
    let st =
        unsafe { AudioObjectGetPropertyDataSize(device_id, &addr, 0, std::ptr::null(), &mut size) };
    if st != 0 || size == 0 {
        return false;
    }
    let count = (size as usize) / std::mem::size_of::<AudioValueRange>();
    let mut ranges = vec![AudioValueRange { min: 0.0, max: 0.0 }; count];
    let st = unsafe {
        AudioObjectGetPropertyData(
            device_id,
            &addr,
            0,
            std::ptr::null(),
            &mut size,
            ranges.as_mut_ptr().cast::<c_void>(),
        )
    };
    if st != 0 {
        return false;
    }
    ranges
        .iter()
        .any(|r| (r.min - 1.0..=r.max + 1.0).contains(&target))
}

fn set_nominal_sample_rate(device_id: AudioObjectId, rate: f64) -> Result<()> {
    let addr = AudioObjectPropertyAddress {
        selector: K_AUDIO_DEVICE_PROPERTY_NOMINAL_SAMPLE_RATE,
        scope: K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT,
        element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
    };
    let status = unsafe {
        AudioObjectSetPropertyData(
            device_id,
            &addr,
            0,
            std::ptr::null(),
            std::mem::size_of::<f64>() as u32,
            (&rate as *const f64).cast::<c_void>(),
        )
    };
    if status != 0 {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            format!("CoreAudio set nominal rate {rate} failed (OSStatus {status})"),
        ));
    }
    Ok(())
}

/// 尝试获取 CoreAudio Hog Mode（将 `kAudioDevicePropertyHogMode` 设为本进程 PID）。
///
/// 虚拟设备 / 蓝牙耳机等不支持 Hog Mode 的设备会返回 `false` 而不是报错，
/// 允许调用方继续以自动采样率切换方式播放。
fn acquire_hog_mode(device_id: AudioObjectId) -> bool {
    let my_pid = std::process::id() as i32;
    for scope in [
        K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT,
        K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
    ] {
        let addr = AudioObjectPropertyAddress {
            selector: K_AUDIO_DEVICE_PROPERTY_HOG_MODE,
            scope,
            element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
        };
        let mut owner: i32 = -1;
        let mut size = std::mem::size_of::<i32>() as u32;
        let get_st = unsafe {
            AudioObjectGetPropertyData(
                device_id,
                &addr,
                0,
                std::ptr::null(),
                &mut size,
                (&mut owner as *mut i32).cast::<c_void>(),
            )
        };
        if get_st != 0 {
            continue;
        }
        if owner == my_pid {
            return true;
        }
        if owner != -1 {
            tracing::warn!(
                target: "playback::coreaudio",
                owner_pid = owner,
                "CoreAudio device is already hogged by another process"
            );
            return false;
        }
        let set_st = unsafe {
            AudioObjectSetPropertyData(
                device_id,
                &addr,
                0,
                std::ptr::null(),
                std::mem::size_of::<i32>() as u32,
                (&my_pid as *const i32).cast::<c_void>(),
            )
        };
        if set_st == 0 {
            tracing::debug!(
                target: "playback::coreaudio",
                device_id,
                pid = my_pid,
                "acquired CoreAudio Hog Mode"
            );
            return true;
        }
    }
    false
}

fn release_hog_mode(device_id: AudioObjectId) -> Result<()> {
    let free_pid: i32 = -1;
    for scope in [
        K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT,
        K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL,
    ] {
        let addr = AudioObjectPropertyAddress {
            selector: K_AUDIO_DEVICE_PROPERTY_HOG_MODE,
            scope,
            element: K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN,
        };
        let st = unsafe {
            AudioObjectSetPropertyData(
                device_id,
                &addr,
                0,
                std::ptr::null(),
                std::mem::size_of::<i32>() as u32,
                (&free_pid as *const i32).cast::<c_void>(),
            )
        };
        if st == 0 {
            tracing::debug!(
                target: "playback::coreaudio",
                device_id,
                "released CoreAudio Hog Mode"
            );
            return Ok(());
        }
    }
    Err(LekisError::new(
        ErrorCode::Unsupported,
        "CoreAudio release Hog Mode failed",
    ))
}

/// 查询目标 CoreAudio 输出设备是否支持指定采样率（供 `plan_native` 协商使用）。
pub fn supports_sample_rate(device_id: Option<&str>, requested_hz: u32) -> Result<bool> {
    let target = f64::from(requested_hz);
    let dev = resolve_output_device_id(device_id)?;
    if device_supports_rate(dev, target) {
        return Ok(true);
    }
    Ok(nominal_sample_rate(dev)
        .map(|cur| (cur - target).abs() < 1.0)
        .unwrap_or(false))
}

/// 针对选定的 CoreAudio 输出设备获取 Hog Mode 并将采样率切换到与音源一致。
///
/// 在调用 `nominal_sample_rate()?` 之前即用 RAII [`SampleRateGuard`] 接管 `hog_acquired`，
/// 确保任意后续步骤失败都会自动释放 Hog Mode 与恢复原采样率，绝不泄漏独占锁。
pub fn acquire_exclusive(
    device_id: Option<&str>,
    requested_hz: u32,
) -> Result<Option<SampleRateGuard>> {
    let target = f64::from(requested_hz);
    let dev = resolve_output_device_id(device_id)?;
    let hog_acquired = acquire_hog_mode(dev);

    // 立即装入 RAII 守卫：后续 `nominal_sample_rate()?` / `set_nominal_sample_rate()?`
    // 任意一步提前返回都会触发 `Drop`，自动归还 Hog Mode。
    let mut guard = SampleRateGuard {
        device_id: dev,
        previous_rate: None,
        hog_acquired,
        rate_matched: false,
    };

    let prev = nominal_sample_rate(dev)?;
    if (prev - target).abs() < 1.0 {
        guard.rate_matched = true;
    } else if device_supports_rate(dev, target) {
        set_nominal_sample_rate(dev, target)?;
        guard.previous_rate = Some(prev);
        guard.rate_matched = true;
        // 给 CoreAudio HAL 极短时间让硬件时钟切换稳定。
        std::thread::sleep(std::time::Duration::from_millis(25));
        tracing::info!(
            target: "playback::coreaudio",
            device_id = dev,
            from_hz = prev,
            to_hz = target,
            hog_mode = hog_acquired,
            "switched CoreAudio output nominal sample rate"
        );
    }

    if !guard.is_exclusive() {
        // 未能取得 Hog Mode 也未完成硬件率匹配（或率不匹配）：丢弃 guard（释放已获取的 Hog Mode）并返回 None。
        drop(guard);
        return Ok(None);
    }
    Ok(Some(guard))
}

/// 兼容入口：对默认 CoreAudio 输出设备获取 Hog Mode 并切换采样率。
pub fn switch_sample_rate(requested_hz: u32) -> Result<Option<SampleRateGuard>> {
    acquire_exclusive(None, requested_hz)
}
