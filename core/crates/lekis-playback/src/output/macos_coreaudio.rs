//! macOS CoreAudio 自动采样率切换（Beta，PLY-05）。
//!
//! > **Beta 说明**：当前在无 macOS 实机环境下按 Apple CoreAudio HAL 官方规范实现，
//! > 仅调整输出设备的 `kAudioDevicePropertyNominalSampleRate` 以匹配音源采样率，
//! > 退出或切回共享模式时由 [`SampleRateGuard`] 自动恢复原有采样率。

#![cfg(target_os = "macos")]
#![allow(unsafe_code)]

use core::ffi::c_void;
use lekis_types::{ErrorCode, LekisError, Result};

type AudioObjectId = u32;
type OSStatus = i32;

const K_AUDIO_OBJECT_SYSTEM_OBJECT: AudioObjectId = 1;
const K_AUDIO_HARDWARE_PROPERTY_DEFAULT_OUTPUT_DEVICE: u32 = u32::from_be_bytes(*b"dOut");
const K_AUDIO_DEVICE_PROPERTY_NOMINAL_SAMPLE_RATE: u32 = u32::from_be_bytes(*b"nsrt");
const K_AUDIO_DEVICE_PROPERTY_AVAILABLE_NOMINAL_SAMPLE_RATES: u32 = u32::from_be_bytes(*b"nsr#");
const K_AUDIO_OBJECT_PROPERTY_SCOPE_GLOBAL: u32 = u32::from_be_bytes(*b"glob");
const K_AUDIO_OBJECT_PROPERTY_SCOPE_OUTPUT: u32 = u32::from_be_bytes(*b"outp");
const K_AUDIO_OBJECT_PROPERTY_ELEMENT_MAIN: u32 = 0;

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

/// CoreAudio 采样率守卫（Beta）：销毁时自动把输出设备恢复回原采样率。
pub struct SampleRateGuard {
    device_id: AudioObjectId,
    previous_rate: f64,
}

impl Drop for SampleRateGuard {
    fn drop(&mut self) {
        let _ = set_nominal_sample_rate(self.device_id, self.previous_rate);
    }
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
        .any(|r| target >= r.min - 1.0 && target <= r.max + 1.0)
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

/// 尝试将默认 CoreAudio 输出设备切到与音源一致的采样率（Beta）。
pub fn switch_sample_rate(requested_hz: u32) -> Result<Option<SampleRateGuard>> {
    let target = f64::from(requested_hz);
    let dev = default_output_device_id()?;
    let prev = nominal_sample_rate(dev)?;
    if (prev - target).abs() < 1.0 {
        return Ok(None);
    }
    if !device_supports_rate(dev, target) {
        return Ok(None);
    }
    set_nominal_sample_rate(dev, target)?;
    tracing::info!(
        target: "playback::coreaudio",
        previous_hz = prev,
        target_hz = target,
        "CoreAudio (Beta) switched nominal sample rate"
    );
    Ok(Some(SampleRateGuard {
        device_id: dev,
        previous_rate: prev,
    }))
}
