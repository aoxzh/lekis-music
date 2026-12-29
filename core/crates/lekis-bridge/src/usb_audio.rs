//! Android USB DAC 直出的平台层（PLY-05）。
//!
//! `AudioManager` 的混音器属性 API 只有 Java 接口，这里通过 JNI 调 `UsbAudioBridge.kt`：
//! 所有方法都收发字符串（`call(String): String`），Rust 侧只需要一个 JNI 签名。
//!
//! | 命令 | 返回 |
//! |---|---|
//! | `probe` | JSON：`{"sdk":36,"devices":[{"id":..,"name":..,"mixers":[{"encoding":..,"rate":..,"mask":..,"behavior":..}]}]}` |
//! | `set <id> <encoding> <rate> <mask>` | `ok` 或 `error: ...` |
//! | `clear <id>` | `ok` 或 `error: ...` |

use lekis_playback::output::usb_direct;
use lekis_playback::OutputMode;

use crate::api::error::CoreError;
use crate::internal::{core, CORE};

/// 设置项：USB 直出开关（`true` / `false`）。本机设置，不同步。
pub(crate) const USB_BIT_PERFECT_SETTING: &str = "playback.usb_bit_perfect";

/// 打开 / 关闭 USB 直出：同步引擎的输出模式，返回引擎实际使用的模式。
/// 非 Android 上什么也不做（返回 `None`，模式不变）。
pub(crate) fn apply(enabled: bool) -> Result<Option<OutputMode>, CoreError> {
    if !cfg!(target_os = "android") {
        return Ok(None);
    }
    usb_direct::set_usb_direct_enabled(enabled);
    let mode = effective_output_mode(OutputMode::Shared);
    core().set_output_mode(mode)?;
    Ok(Some(mode))
}

/// 引擎实际应使用的输出模式。
///
/// Android 没有别的独占后端：引擎的独占模式就等于「USB 直出」。所以在 Android 上模式完全由
/// USB 直出开关决定（开 = 独占，关 = 共享），任何其他来源（输出模式设置、换设备后的降级）
/// 都不能把两者改得互相矛盾。其他平台原样返回请求的模式。
pub(crate) fn effective_output_mode(requested: OutputMode) -> OutputMode {
    resolve_output_mode(
        requested,
        cfg!(target_os = "android"),
        usb_direct::usb_direct_enabled(),
    )
}

fn resolve_output_mode(requested: OutputMode, android: bool, usb_enabled: bool) -> OutputMode {
    match (android, usb_enabled) {
        (false, _) => requested,
        (true, true) => OutputMode::Exclusive,
        (true, false) => OutputMode::Shared,
    }
}

/// USB 设备插拔 / 权限授权后：开关打开且设备状态确实变化时，让引擎重建输出流。
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) fn on_devices_changed() {
    let should_rebuild = usb_direct::usb_devices_changed();
    if !should_rebuild || !usb_direct::usb_direct_enabled() || CORE.get().is_none() {
        return;
    }
    // 引擎只在模式变化时重建流：先切共享再切回独占（命令按顺序排队，不阻塞调用线程）。
    let _ = core().set_output_mode(OutputMode::Shared);
    let _ = core().set_output_mode(OutputMode::Exclusive);
}

/// 核心初始化后：登记平台能力，并恢复上次保存的开关（在后台线程里读设置，不拖慢启动）。
#[cfg(target_os = "android")]
pub(crate) fn init_after_core() {
    usb_direct::register_usb_platform(std::sync::Arc::new(jni_platform::JniUsbPlatform));
    let _ = std::thread::Builder::new()
        .name("lekis-usb-restore".into())
        .spawn(|| {
            let saved = block_on(core().get_setting(USB_BIT_PERFECT_SETTING.to_string()));
            if matches!(saved, Ok(Some(ref v)) if v == "true") {
                tracing::info!(target: "bridge::usb", "restoring USB bit-perfect output");
                let _ = apply(true);
            }
        });
}

/// 极简 block_on：核心的异步函数只是在核心运行时上 spawn 再等 JoinHandle，
/// 在普通线程上停车等待就够了，不需要再起一个运行时。
#[cfg(target_os = "android")]
fn block_on<F: std::future::Future>(fut: F) -> F::Output {
    use std::sync::Arc;
    use std::task::{Context, Poll, Wake, Waker};

    struct Unpark(std::thread::Thread);
    impl Wake for Unpark {
        fn wake(self: Arc<Self>) {
            self.0.unpark();
        }
    }
    let waker = Waker::from(Arc::new(Unpark(std::thread::current())));
    let mut cx = Context::from_waker(&waker);
    let mut fut = std::pin::pin!(fut);
    loop {
        if let Poll::Ready(v) = fut.as_mut().poll(&mut cx) {
            return v;
        }
        std::thread::park();
    }
}

/// Kotlin: `UsbAudioBridge.nativeUsbDevicesChanged()`（AudioDeviceCallback 里 USB 设备增删时调用）。
///
/// # Safety
/// 只能由 JVM 通过 JNI 调用。
#[cfg(target_os = "android")]
#[no_mangle]
pub unsafe extern "system" fn Java_dev_lekis_lekis_UsbAudioBridge_nativeUsbDevicesChanged(
    _env: *mut jni_sys::JNIEnv,
    _class: jni_sys::jclass,
) {
    // 不在 Java 主线程上做探测和引擎命令：JNI 回调里要尽快返回。
    let _ = std::thread::Builder::new()
        .name("lekis-usb-hotplug".into())
        .spawn(on_devices_changed);
}

/// Kotlin: `UsbAudioBridge.nativeRelease()`（Activity 结束时仅在无活跃后台播放流时释放 USB 资源）。
///
/// # Safety
/// 只能由 JVM 通过 JNI 调用。
#[cfg(target_os = "android")]
#[no_mangle]
pub unsafe extern "system" fn Java_dev_lekis_lekis_UsbAudioBridge_nativeRelease(
    _env: *mut jni_sys::JNIEnv,
    _class: jni_sys::jclass,
) {
    // MainActivity.onDestroy() 触发时 AudioService 可能仍在后台使用 USB DAC 播放：
    // 若有活跃 USB 流则绝不清除首选混音器属性或关闭 usbfs fd，交由流停止并 join 后
    // 通过 OwnedUsbHostSession::drop 统一归还接口并调用 usb_close。
    if !usb_direct::usb_direct_release_if_idle() {
        tracing::info!(
            target: "bridge::usb",
            "preserving active USB direct session across MainActivity destroy for background playback"
        );
    }
}

#[cfg(target_os = "android")]
mod jni_platform {
    use std::ffi::{c_void, CStr, CString};
    use std::ptr;
    use std::sync::{Mutex, OnceLock};

    use base64::Engine as _;
    use jni_sys::{
        jclass, jobject, jstring, jvalue, JNIEnv, JavaVM, JNI_EDETACHED, JNI_OK, JNI_VERSION_1_6,
    };
    use lekis_playback::output::usb_direct::{
        MixerFormat, OpenedUsbHost, UsbAudioDevice, UsbAudioPlatform, UsbHostDevice, UsbProbe,
    };
    use lekis_types::{ErrorCode, LekisError, Result};

    const METHOD: &[u8] = b"call\0";
    const SIGNATURE: &[u8] = b"(Ljava/lang/String;)Ljava/lang/String;\0";

    /// 避免设置页轮询/刷新把完全相同的数 KB `USB audio probe` JSON 重复刷满诊断日志。
    fn log_probe_if_changed(raw: &str) {
        static LAST: OnceLock<Mutex<String>> = OnceLock::new();
        let slot = LAST.get_or_init(|| Mutex::new(String::new()));
        let mut prev = slot.lock().unwrap_or_else(|p| p.into_inner());
        if *prev != raw {
            *prev = raw.to_string();
            tracing::info!(target: "bridge::usb", probe = %raw, "USB audio probe");
        }
    }

    pub(super) struct JniUsbPlatform;

    #[derive(serde::Deserialize)]
    struct ProbeJson {
        sdk: i32,
        #[serde(default, rename = "modifyAudioSettings")]
        modify_audio_settings: bool,
        #[serde(default)]
        devices: Vec<DeviceJson>,
        #[serde(default, rename = "usbHost")]
        usb_host: Vec<HostDeviceJson>,
    }

    #[derive(serde::Deserialize)]
    struct DeviceJson {
        id: i32,
        name: String,
        #[serde(default)]
        mixers: Vec<MixerJson>,
    }

    #[derive(serde::Deserialize)]
    struct MixerJson {
        encoding: i32,
        rate: u32,
        mask: i32,
        behavior: i32,
    }

    #[derive(serde::Deserialize)]
    struct HostDeviceJson {
        #[serde(rename = "deviceId")]
        device_id: i32,
        name: String,
        #[serde(default)]
        vid: u16,
        #[serde(default)]
        pid: u16,
        #[serde(default, rename = "hasPermission")]
        has_permission: bool,
        #[serde(default, rename = "permissionPending")]
        permission_pending: bool,
        #[serde(default, rename = "permissionDenied")]
        permission_denied: bool,
        #[serde(default)]
        opened: bool,
    }

    #[derive(serde::Deserialize)]
    struct OpenedHostJson {
        #[serde(rename = "deviceId")]
        device_id: i32,
        fd: i32,
        name: String,
        #[serde(default, rename = "rawDescriptors")]
        raw_descriptors: String,
    }

    impl UsbAudioPlatform for JniUsbPlatform {
        fn probe(&self) -> Result<UsbProbe> {
            let raw = call("probe")?;
            log_probe_if_changed(&raw);
            let parsed: ProbeJson = serde_json::from_str(&raw)
                .map_err(|e| LekisError::internal(format!("bad USB probe JSON: {e}")))?;
            Ok(UsbProbe {
                sdk_int: parsed.sdk,
                modify_audio_settings: parsed.modify_audio_settings,
                devices: parsed
                    .devices
                    .into_iter()
                    .map(|d| UsbAudioDevice {
                        id: d.id,
                        name: d.name,
                        mixer_formats: d
                            .mixers
                            .into_iter()
                            .map(|m| MixerFormat {
                                encoding: m.encoding,
                                sample_rate: m.rate,
                                channel_mask: m.mask,
                                behavior: m.behavior,
                            })
                            .collect(),
                    })
                    .collect(),
                host_devices: parsed
                    .usb_host
                    .into_iter()
                    .map(|h| UsbHostDevice {
                        device_id: h.device_id,
                        name: h.name,
                        vendor_id: h.vid,
                        product_id: h.pid,
                        has_permission: h.has_permission,
                        permission_pending: h.permission_pending,
                        permission_denied: h.permission_denied,
                        opened: h.opened,
                    })
                    .collect(),
            })
        }

        fn set_preferred(&self, device_id: i32, format: &MixerFormat) -> Result<()> {
            let reply = call(&format!(
                "set {device_id} {} {} {}",
                format.encoding, format.sample_rate, format.channel_mask
            ))?;
            tracing::info!(target: "bridge::usb", device_id, ?format, %reply, "setPreferredMixerAttributes");
            check(reply)
        }

        fn clear_preferred(&self, device_id: i32) -> Result<()> {
            let reply = call(&format!("clear {device_id}"))?;
            tracing::info!(target: "bridge::usb", device_id, %reply, "clearPreferredMixerAttributes");
            check(reply)
        }

        fn request_usb_permission(&self, usb_device_id: i32, force: bool) -> Result<String> {
            let cmd = if force {
                format!("usb_request {usb_device_id} force")
            } else {
                format!("usb_request {usb_device_id}")
            };
            let reply = call(&cmd)?;
            tracing::info!(target: "bridge::usb", usb_device_id, force, %reply, "requestUsbPermission");
            if reply.starts_with("error:") {
                Err(LekisError::new(ErrorCode::Unsupported, reply))
            } else {
                Ok(reply)
            }
        }

        fn open_usb_host(&self, usb_device_id: i32) -> Result<OpenedUsbHost> {
            let reply = call(&format!("usb_open {usb_device_id}"))?;
            if reply.starts_with("error:") {
                tracing::warn!(target: "bridge::usb", usb_device_id, %reply, "openUsbHost failed");
                return Err(LekisError::new(ErrorCode::Unsupported, reply));
            }
            let parsed: OpenedHostJson = serde_json::from_str(&reply)
                .map_err(|e| LekisError::internal(format!("bad usb_open JSON: {e}")))?;
            let raw_descriptors = base64::engine::general_purpose::STANDARD
                .decode(parsed.raw_descriptors.as_bytes())
                .map_err(|e| LekisError::internal(format!("bad USB rawDescriptors base64: {e}")))?;
            tracing::info!(
                target: "bridge::usb",
                usb_device_id = parsed.device_id,
                fd = parsed.fd,
                name = %parsed.name,
                desc_bytes = raw_descriptors.len(),
                "opened Android USB host device"
            );
            Ok(OpenedUsbHost {
                device_id: parsed.device_id,
                fd: parsed.fd,
                name: parsed.name,
                raw_descriptors,
            })
        }

        fn close_usb_host(&self, usb_device_id: Option<i32>) -> Result<()> {
            let cmd = match usb_device_id {
                Some(id) => format!("usb_close {id}"),
                None => "usb_close".to_string(),
            };
            let reply = call(&cmd)?;
            tracing::info!(target: "bridge::usb", ?usb_device_id, %reply, "closeUsbHost");
            check(reply)
        }

        fn reset_usb_permission_denied(&self) -> Result<()> {
            check(call("usb_reset_denied")?)
        }
    }

    fn check(reply: String) -> Result<()> {
        if reply == "ok" {
            Ok(())
        } else {
            Err(LekisError::new(ErrorCode::Unsupported, reply))
        }
    }

    fn internal(message: &str) -> LekisError {
        LekisError::internal(format!("android USB audio bridge: {message}"))
    }

    /// 调 `UsbAudioBridge.call(cmd)`。任意线程可用（必要时临时附加到 JVM）。
    fn call(cmd: &str) -> Result<String> {
        let ctx = ndk_context::android_context();
        let vm = ctx.vm().cast::<JavaVM>();
        if vm.is_null() {
            return Err(internal("JavaVM is not initialized"));
        }
        let class = crate::android_context::usb_audio_bridge_class()
            .ok_or_else(|| internal("UsbAudioBridge class is not available"))?;
        let cmd = CString::new(cmd).map_err(|_| internal("command contains NUL"))?;

        // SAFETY: vm 来自 MainActivity 登记的 ndk-context，存活到进程结束。
        unsafe {
            let fns = &**vm;
            let get_env = fns.GetEnv.ok_or_else(|| internal("GetEnv unavailable"))?;
            let attach = fns
                .AttachCurrentThread
                .ok_or_else(|| internal("AttachCurrentThread unavailable"))?;
            let mut env: *mut JNIEnv = ptr::null_mut();
            let mut attached = false;
            let mut status = get_env(
                vm,
                (&mut env as *mut *mut JNIEnv).cast::<*mut c_void>(),
                JNI_VERSION_1_6,
            );
            if status == JNI_EDETACHED {
                status = attach(
                    vm,
                    (&mut env as *mut *mut JNIEnv).cast::<*mut c_void>(),
                    ptr::null_mut(),
                );
                if status != JNI_OK {
                    return Err(internal("cannot attach thread to the JVM"));
                }
                attached = true;
            } else if status != JNI_OK {
                return Err(internal("cannot get the JNI environment"));
            }
            let result = call_with_env(env, class, &cmd);
            // 无论上面哪一步出错，DetachCurrentThread 前都不能留挂起的 Java 异常，否则 ART 会直接 abort。
            if !env.is_null() && !(*env).is_null() {
                let efns = &**env;
                if let (Some(check), Some(clear)) = (efns.ExceptionCheck, efns.ExceptionClear) {
                    if check(env) != 0 {
                        clear(env);
                    }
                }
            }
            if attached {
                if let Some(detach) = fns.DetachCurrentThread {
                    detach(vm);
                }
            }
            result
        }
    }

    /// # Safety
    /// `env` 必须是当前线程的合法 JNIEnv，`class` 是全局类引用。
    unsafe fn call_with_env(env: *mut JNIEnv, class: jclass, cmd: &CStr) -> Result<String> {
        // SAFETY: env 由调用方保证有效。
        let fns = unsafe { &**env };
        let (
            Some(new_string),
            Some(get_static_method),
            Some(call_static),
            Some(get_chars),
            Some(release_chars),
            Some(delete_local_ref),
            Some(exception_check),
            Some(exception_clear),
        ) = (
            fns.NewStringUTF,
            fns.GetStaticMethodID,
            fns.CallStaticObjectMethodA,
            fns.GetStringUTFChars,
            fns.ReleaseStringUTFChars,
            fns.DeleteLocalRef,
            fns.ExceptionCheck,
            fns.ExceptionClear,
        )
        else {
            return Err(internal("required JNI functions are unavailable"));
        };
        let clear = |env: *mut JNIEnv| -> bool {
            // SAFETY: 同一个 env。
            unsafe {
                if exception_check(env) != 0 {
                    exception_clear(env);
                    true
                } else {
                    false
                }
            }
        };

        // SAFETY: 每个 JNI 调用只使用本函数内创建的局部引用。
        unsafe {
            let method = get_static_method(
                env,
                class,
                METHOD.as_ptr().cast(),
                SIGNATURE.as_ptr().cast(),
            );
            // 先清异常再判空：用 `method.is_null() || clear(env)` 会因短路漏清 NoSuchMethodError，
            // 导致随后 DetachCurrentThread 触发 ART SIGABRT。
            let method_threw = clear(env);
            if method_threw || method.is_null() {
                return Err(internal("UsbAudioBridge.call is missing"));
            }
            let arg = new_string(env, cmd.as_ptr());
            let arg_threw = clear(env);
            if arg_threw || arg.is_null() {
                if !arg.is_null() {
                    delete_local_ref(env, arg as jobject);
                }
                return Err(internal("cannot create the JNI string"));
            }
            let args = [jvalue { l: arg as jobject }];
            let reply: jobject = call_static(env, class, method, args.as_ptr());
            delete_local_ref(env, arg as jobject);
            if clear(env) {
                if !reply.is_null() {
                    delete_local_ref(env, reply);
                }
                return Err(internal("UsbAudioBridge.call threw"));
            }
            if reply.is_null() {
                return Err(internal("UsbAudioBridge.call returned null"));
            }
            let chars = get_chars(env, reply as jstring, ptr::null_mut());
            if chars.is_null() {
                delete_local_ref(env, reply);
                clear(env);
                return Err(internal("cannot read the reply string"));
            }
            let out = CStr::from_ptr(chars).to_string_lossy().into_owned();
            release_chars(env, reply as jstring, chars);
            delete_local_ref(env, reply);
            Ok(out)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn desktop_keeps_the_requested_mode() {
        for usb in [false, true] {
            assert_eq!(
                resolve_output_mode(OutputMode::Exclusive, false, usb),
                OutputMode::Exclusive
            );
            assert_eq!(
                resolve_output_mode(OutputMode::Shared, false, usb),
                OutputMode::Shared
            );
        }
    }

    #[test]
    fn android_mode_follows_the_usb_switch() {
        for requested in [OutputMode::Shared, OutputMode::Exclusive] {
            // 开着 USB 直出时，换设备后的「退回共享」不能把引擎切走。
            assert_eq!(
                resolve_output_mode(requested, true, true),
                OutputMode::Exclusive
            );
            // 关着时独占没有后端，不能让引擎报告一个实际不存在的独占模式。
            assert_eq!(
                resolve_output_mode(requested, true, false),
                OutputMode::Shared
            );
        }
    }
}
