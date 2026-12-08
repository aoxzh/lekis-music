//! Android 纯 Rust `usbfs`（`usbdevfs`）UAC1 / UAC2 独占直出流。
//!
//! 设计参考并结合：
//! - `unom-io/usbfs-iso`（Apache-2.0 / MIT）：零 `libusb` 纯 `ioctl` 传输、ARM MTE 安全索引环、
//!   无法回收时宁可泄漏 slab 也绝不 UAF；
//! - `Ma145/decent-player`（MIT）：UAC2 `alt 0 -> SET_CUR -> CLOCK_VALID -> alt N` 无爆音切频、
//!   连续显式异步反馈跟踪、释放时 `USBDEVFS_CONNECT` 归还 `snd-usb-audio`；
//! - `moss-apps/Flick`（MIT）：Clock Selector 拓扑与显式反馈端点筛选。
//!
//! 安全性说明：
//! - 本模块是 `usb_uac` 唯一包含 `unsafe` 的文件，仅用于 Linux `ioctl(2)` / `poll(2)` /
//!   对齐 URB slab 的零分配读写。
//! - `fd` 由 Kotlin 侧 `UsbDeviceConnection` 拥有；Rust 仅借用，绝不 `close(fd)`。
//! - 绝不把硬件音量强行拉到 0 dB：仅在 `GET_CUR MUTE == 1` 时解除静音，保护 IEM 听力。
#![allow(unsafe_code)]

use std::alloc::{alloc_zeroed, dealloc, Layout};
use std::collections::HashMap;
use std::ffi::c_void;
use std::mem::{align_of, size_of};
use std::os::fd::RawFd;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use super::descriptor::{
    match_uac_native, match_uac_shared, packet_interval_us, parse_output_streams,
    parse_uac2_rate_range, BusSpeed, FeedbackEndpoint, UacFormat, UacOutputStream, UacRates,
    UacVersion,
};
use super::pacing::{pack_f32_uac, pack_native_uac, RatePacer};
use super::sys::{self, IsoPacketDesc, Urb};
use crate::decode::{NativeSampleFormat, PcmFormat};
use crate::output::aaudio_direct::RateLockError;
use crate::output::bitperfect::NativePacking;
use crate::output::{NativeSampleSource, SampleSource};
use lekis_types::{ErrorCode, LekisError, Result};

const RT_OUT_CLASS_INTERFACE: u8 = 0x21;
const RT_IN_CLASS_INTERFACE: u8 = 0xA1;
const RT_OUT_CLASS_ENDPOINT: u8 = 0x22;

const REQ_SET_CUR: u8 = 0x01;
const REQ_UAC2_CUR: u8 = 0x01;
const REQ_UAC2_RANGE: u8 = 0x02;
const REQ_UAC1_GET_CUR: u8 = 0x81;

const CS_SAM_FREQ_CONTROL: u16 = 0x01;
const CS_CLOCK_VALID_CONTROL: u16 = 0x02;
const CX_CLOCK_SELECTOR_CONTROL: u16 = 0x01;
const FU_MUTE_CONTROL: u16 = 0x01;

const CONTROL_TIMEOUT_MS: u32 = 1_000;
const CLOCK_VALID_ATTEMPTS: usize = 20;
const CLOCK_VALID_POLL_DELAY: Duration = Duration::from_millis(10);
const TARGET_IN_FLIGHT_US: u64 = 48_000;
const FEEDBACK_URBS: usize = 2;
const REAP_POLL_TIMEOUT_MS: i32 = 40;
const MAX_CONSECUTIVE_ERRORS: usize = 32;

/// 一次 ioctl 调用包装。Android Bionic 上 `ioctl` 的 `request` 为 `c_int`。
unsafe fn usb_ioctl(fd: RawFd, request: u32, arg: *mut c_void) -> std::result::Result<i32, i32> {
    // SAFETY: 调用方保证 `fd` 在本次调用期间有效且 `arg` 符合 `request` 对应的内核结构体布局。
    let ret = unsafe { libc::ioctl(fd, request as libc::c_int, arg) };
    if ret < 0 {
        // SAFETY: `__errno` 返回当前线程的 errno 指针。
        let err = unsafe { *libc::__errno() };
        Err(err)
    } else {
        Ok(ret)
    }
}

fn is_disconnect_errno(err: i32) -> bool {
    matches!(
        err,
        libc::ENODEV | libc::ESHUTDOWN | libc::ENOENT | libc::EBADF
    )
}

fn errno_err(context: &str, err: i32) -> LekisError {
    let os = std::io::Error::from_raw_os_error(err);
    LekisError::new(
        ErrorCode::Io,
        format!("usbfs {context}: {os} (errno={err})"),
    )
}

fn control_transfer(
    fd: RawFd,
    request_type: u8,
    request: u8,
    value: u16,
    index: u16,
    data: &mut [u8],
    timeout_ms: u32,
) -> std::result::Result<usize, i32> {
    let mut ctrl = sys::CtrlTransfer {
        request_type,
        request,
        value,
        index,
        length: data.len() as u16,
        timeout: timeout_ms,
        data: if data.is_empty() {
            std::ptr::null_mut()
        } else {
            data.as_mut_ptr().cast::<c_void>()
        },
    };
    // SAFETY: `ctrl` 及其指向的 `data` 切片在同步 ioctl 返回前有效。
    let n = unsafe {
        usb_ioctl(
            fd,
            sys::CONTROL,
            (&mut ctrl as *mut sys::CtrlTransfer).cast(),
        )
    }?;
    Ok(n.max(0) as usize)
}

fn get_driver_name(fd: RawFd, interface: u8) -> Option<String> {
    let mut drv = sys::GetDriver {
        interface: u32::from(interface),
        driver: [0; sys::MAXDRIVERNAME + 1],
    };
    // SAFETY: `drv` 已零初始化并按 `struct usbdevfs_getdriver` 对齐。
    unsafe { usb_ioctl(fd, sys::GETDRIVER, (&mut drv as *mut sys::GetDriver).cast()) }.ok()?;
    #[allow(clippy::unnecessary_cast)]
    let bytes: Vec<u8> = drv
        .driver
        .iter()
        .take_while(|&&c| c != 0)
        .map(|&c| c as u8)
        .collect();
    if bytes.is_empty() {
        None
    } else {
        Some(String::from_utf8_lossy(&bytes).into_owned())
    }
}

fn set_interface_alt(fd: RawFd, interface: u8, alt_setting: u8) -> std::result::Result<(), i32> {
    let mut si = sys::SetInterface {
        interface: u32::from(interface),
        altsetting: u32::from(alt_setting),
    };
    // SAFETY: `si` 匹配 `struct usbdevfs_setinterface`。
    unsafe {
        usb_ioctl(
            fd,
            sys::SETINTERFACE,
            (&mut si as *mut sys::SetInterface).cast(),
        )
    }?;
    Ok(())
}

/// 单个 UAC2 时钟源 `(source_id, selector_pin_1based, supported_rates)`。
type ClockSourceEntry = (u8, Option<u8>, UacRates);
/// 一条已完成采样率解析的输出流。
type ResolvedStream = (UacOutputStream, UacRates, Vec<ClockSourceEntry>);

/// 已打开且可跨曲目复用的 USB Audio Host 会话（借用 Kotlin `UsbDeviceConnection` 的 `fd`）。
pub struct UsbUacSession {
    usb_device_id: i32,
    name: String,
    fd: RawFd,
    speed: BusSpeed,
    reap_after_disconnect: bool,
    streams: Vec<ResolvedStream>,
    /// 已占用的接口：`iface -> (was_displaced_from_kernel, is_streaming)`。
    claimed: Vec<(u8, bool, bool)>,
}

impl UsbUacSession {
    /// 打开并解析 USB DAC 描述符与 UAC2 时钟采样率表（此时**不**抢占 `snd-usb-audio` 接口，
    /// 直到真正开始播放或 `GET_RANGE` 返回 `EBUSY` 才剥离）。
    pub fn inspect(
        usb_device_id: i32,
        name: String,
        fd: RawFd,
        raw_descriptors: &[u8],
    ) -> Result<Self> {
        let parsed = parse_output_streams(raw_descriptors);
        if parsed.is_empty() {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("USB device {name} exposes no Type I PCM audio output stream"),
            ));
        }
        let has_uac2 = parsed.iter().any(|s| s.version == UacVersion::Uac2);
        // SAFETY: `USBDEVFS_GET_SPEED` 不读取指针参数。
        let speed = match unsafe { usb_ioctl(fd, sys::GET_SPEED, std::ptr::null_mut()) } {
            Ok(raw) => BusSpeed::from_linux_speed(raw).unwrap_or(if has_uac2 {
                BusSpeed::High
            } else {
                BusSpeed::Full
            }),
            Err(_) => {
                if has_uac2 {
                    BusSpeed::High
                } else {
                    BusSpeed::Full
                }
            }
        };
        if speed == BusSpeed::Low {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("USB device {name} is Low-Speed and cannot carry isochronous audio"),
            ));
        }
        let mut caps: u32 = 0;
        // SAFETY: `caps` 是有效的 `u32` 输出缓冲区。
        let reap_after_disconnect =
            unsafe { usb_ioctl(fd, sys::GET_CAPABILITIES, (&mut caps as *mut u32).cast()) }
                .map(|_| (caps & sys::CAP_REAP_AFTER_DISCONNECT) != 0)
                .unwrap_or(false);

        let mut session = Self {
            usb_device_id,
            name,
            fd,
            speed,
            reap_after_disconnect,
            streams: Vec::new(),
            claimed: Vec::new(),
        };

        let mut rate_cache: HashMap<(u8, u8), UacRates> = HashMap::new();
        for stream in parsed {
            let (resolved, per_source) = match &stream.rates {
                UacRates::Clock(clk) => {
                    let mut source_entries = Vec::new();
                    let mut merged_discrete = Vec::new();
                    let mut merged_cont: Option<(u32, u32)> = None;
                    for (idx, &src_id) in clk.source_ids.iter().enumerate() {
                        let pin = clk.selector_id.map(|_| (idx + 1) as u8);
                        let key = (stream.control_interface, src_id);
                        let queried = if let Some(cached) = rate_cache.get(&key) {
                            Some(cached.clone())
                        } else {
                            let res = session.query_uac2_rates(stream.control_interface, src_id);
                            if let Some(ref r) = res {
                                rate_cache.insert(key, r.clone());
                            }
                            res
                        };
                        if let Some(r) = queried {
                            match &r {
                                UacRates::Discrete(list) => {
                                    for &hz in list {
                                        if !merged_discrete.contains(&hz) {
                                            merged_discrete.push(hz);
                                        }
                                    }
                                }
                                UacRates::Continuous { min, max } => {
                                    let (lo, hi) = merged_cont.unwrap_or((*min, *max));
                                    merged_cont = Some((lo.min(*min), hi.max(*max)));
                                }
                                UacRates::Clock(_) => {}
                            }
                            source_entries.push((src_id, pin, r));
                        }
                    }
                    let combined = if let Some((min, max)) = merged_cont {
                        UacRates::Continuous { min, max }
                    } else if !merged_discrete.is_empty() {
                        merged_discrete.sort_unstable();
                        UacRates::Discrete(merged_discrete)
                    } else {
                        // 极少数 UAC2 固件对 GET_RANGE STALL；回退读取 GET_CUR 单一采样率。
                        match session.read_uac2_rate(stream.control_interface, clk.primary_source())
                        {
                            Some(cur) if cur > 0 => {
                                let single = UacRates::Discrete(vec![cur]);
                                source_entries.push((clk.primary_source(), None, single.clone()));
                                single
                            }
                            _ => continue,
                        }
                    };
                    (combined, source_entries)
                }
                other => (other.clone(), Vec::new()),
            };
            session.streams.push((stream, resolved, per_source));
        }

        if session.streams.is_empty() {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!(
                    "USB device {} reported no usable sample rates",
                    session.name
                ),
            ));
        }

        tracing::info!(
            target: "playback::usb",
            usb_device_id = session.usb_device_id,
            name = %session.name,
            speed = ?session.speed,
            reap_after_disconnect = session.reap_after_disconnect,
            streams = session.streams.len(),
            rates = ?session.all_rates(),
            "usbfs UAC device inspected"
        );
        Ok(session)
    }

    /// 对应的 Android `UsbDevice.getDeviceId()`。
    pub fn usb_device_id(&self) -> i32 {
        self.usb_device_id
    }

    /// 设备名。
    pub fn name(&self) -> &str {
        &self.name
    }

    /// 底层借用 fd。
    pub fn fd(&self) -> RawFd {
        self.fd
    }

    /// 汇总所有输出流声明的离散采样率（用于诊断日志）。
    pub fn all_rates(&self) -> Vec<u32> {
        let mut out: Vec<u32> = self
            .streams
            .iter()
            .flat_map(|(_, r, _)| r.candidate_rates())
            .collect();
        out.sort_unstable();
        out.dedup();
        out
    }

    /// 是否能以原生无损比特完美播放指定曲目；返回 `(stream_idx, NativePacking)`。
    pub fn match_native(
        &self,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Option<(usize, NativePacking)> {
        let pairs: Vec<(UacOutputStream, UacRates)> = self
            .streams
            .iter()
            .map(|(s, r, _)| (s.clone(), r.clone()))
            .collect();
        let idx = match_uac_native(&pairs, self.speed, requested, native)?;
        Some((idx, self.streams[idx].0.format.native_packing()))
    }

    /// 为共享重采样（f32）挑出 `(stream_idx, target_rate, NativePacking)`。
    pub fn match_shared(&self, requested: PcmFormat) -> Option<(usize, u32, NativePacking)> {
        let pairs: Vec<(UacOutputStream, UacRates)> = self
            .streams
            .iter()
            .map(|(s, r, _)| (s.clone(), r.clone()))
            .collect();
        let (idx, rate) = match_uac_shared(&pairs, self.speed, requested)?;
        Some((idx, rate, self.streams[idx].0.format.native_packing()))
    }

    /// 占用接口、切换采样率、确认时钟锁定并启动原生无损 `usbfs` 直出流。
    pub fn start_native(
        &mut self,
        stream_idx: usize,
        rate: u32,
        source: Box<dyn NativeSampleSource>,
        lease: Arc<dyn Send + Sync>,
    ) -> Result<UsbUacStream> {
        let stream = self.configure_hardware(stream_idx, rate)?;
        UsbUacStream::spawn(
            self.fd,
            self.speed,
            self.reap_after_disconnect,
            stream,
            rate,
            StreamSource::Native(source),
            lease,
        )
    }

    /// 启动 f32 共享锁频 `usbfs` 流（当曲目采样率不在 DAC 列表里但已接管 USB 设备时使用）。
    ///
    /// 配置或首批 URB 启动失败时会把 `source` 交还调用方以便无损回退到 AAudio / cpal。
    pub fn start_f32(
        &mut self,
        stream_idx: usize,
        rate: u32,
        source: Box<dyn SampleSource>,
        lease: Arc<dyn Send + Sync>,
    ) -> std::result::Result<UsbUacStream, RateLockError> {
        let stream = match self.configure_hardware(stream_idx, rate) {
            Ok(s) => s,
            Err(error) => {
                return Err(RateLockError {
                    error,
                    source: Some(source),
                });
            }
        };
        let recovered: Arc<std::sync::Mutex<Option<Box<dyn SampleSource>>>> =
            Arc::new(std::sync::Mutex::new(None));
        match UsbUacStream::spawn(
            self.fd,
            self.speed,
            self.reap_after_disconnect,
            stream,
            rate,
            StreamSource::Shared {
                source: Some(source),
                recovered: Arc::clone(&recovered),
            },
            lease,
        ) {
            Ok(stream) => Ok(stream),
            Err(error) => {
                let src = recovered.lock().unwrap_or_else(|p| p.into_inner()).take();
                Err(RateLockError { error, source: src })
            }
        }
    }

    /// 归还全部已占用接口并通知内核重新绑定 `snd-usb-audio`（让系统和其他 App 恢复声音）。
    pub fn release_interfaces(&mut self) {
        for (iface, displaced, is_streaming) in self.claimed.drain(..).rev() {
            if is_streaming {
                let _ = set_interface_alt(self.fd, iface, 0);
            }
            let mut n = u32::from(iface);
            // SAFETY: `n` 匹配 `USBDEVFS_RELEASEINTERFACE` 的 `unsigned int` 参数。
            let _ =
                unsafe { usb_ioctl(self.fd, sys::RELEASEINTERFACE, (&mut n as *mut u32).cast()) };
            if displaced {
                let mut ioctl_arg = sys::UsbFsIoctl {
                    ifno: i32::from(iface),
                    ioctl_code: sys::IOCTL_CONNECT,
                    data: std::ptr::null_mut(),
                };
                // SAFETY: `ioctl_arg` 匹配 `struct usbdevfs_ioctl`，归还接口给内核驱动。
                let res = unsafe {
                    usb_ioctl(
                        self.fd,
                        sys::IOCTL,
                        (&mut ioctl_arg as *mut sys::UsbFsIoctl).cast(),
                    )
                };
                tracing::debug!(target: "playback::usb", iface, ?res, "re-attached kernel driver");
            }
        }
    }

    fn claim_interface(&mut self, interface: u8, is_streaming: bool) -> Result<()> {
        if let Some(existing) = self.claimed.iter_mut().find(|(i, _, _)| *i == interface) {
            existing.2 |= is_streaming;
            return Ok(());
        }
        let prior = get_driver_name(self.fd, interface);
        let displaced = prior.as_deref().is_some_and(|d| d != "usbfs");
        let mut dc = sys::DisconnectClaim {
            interface: u32::from(interface),
            flags: 0,
            driver: [0; sys::MAXDRIVERNAME + 1],
        };
        // SAFETY: `dc` 匹配 `struct usbdevfs_disconnect_claim`。
        let res = unsafe {
            usb_ioctl(
                self.fd,
                sys::DISCONNECT_CLAIM,
                (&mut dc as *mut sys::DisconnectClaim).cast(),
            )
        };
        if let Err(err) = res {
            // 极旧内核兜底：分步 DISCONNECT + CLAIMINTERFACE。
            let mut disc = sys::UsbFsIoctl {
                ifno: i32::from(interface),
                ioctl_code: sys::IOCTL_DISCONNECT,
                data: std::ptr::null_mut(),
            };
            // SAFETY: `disc` 匹配 `struct usbdevfs_ioctl`。
            let _ = unsafe {
                usb_ioctl(
                    self.fd,
                    sys::IOCTL,
                    (&mut disc as *mut sys::UsbFsIoctl).cast(),
                )
            };
            let mut n = u32::from(interface);
            // SAFETY: `n` 是 `unsigned int`。
            unsafe { usb_ioctl(self.fd, sys::CLAIMINTERFACE, (&mut n as *mut u32).cast()) }
                .map_err(|e| errno_err(&format!("claim iface {interface} (prior={err})"), e))?;
        }
        tracing::info!(
            target: "playback::usb",
            iface = interface,
            displaced_driver = ?prior,
            "claimed USB audio interface"
        );
        self.claimed.push((interface, displaced, is_streaming));
        Ok(())
    }

    fn query_uac2_rates(&mut self, ac_iface: u8, clock_id: u8) -> Option<UacRates> {
        let mut buf = [0u8; 2 + 12 * 32];
        let w_index = (u16::from(clock_id) << 8) | u16::from(ac_iface);
        let res = control_transfer(
            self.fd,
            RT_IN_CLASS_INTERFACE,
            REQ_UAC2_RANGE,
            CS_SAM_FREQ_CONTROL << 8,
            w_index,
            &mut buf,
            CONTROL_TIMEOUT_MS,
        );
        let n = match res {
            Ok(n) => n,
            Err(libc::EBUSY | libc::EACCES) => {
                // 部分内核要求先 claim AC 接口再发类控制请求。
                if self.claim_interface(ac_iface, false).is_err() {
                    return None;
                }
                control_transfer(
                    self.fd,
                    RT_IN_CLASS_INTERFACE,
                    REQ_UAC2_RANGE,
                    CS_SAM_FREQ_CONTROL << 8,
                    w_index,
                    &mut buf,
                    CONTROL_TIMEOUT_MS,
                )
                .ok()?
            }
            Err(_) => return None,
        };
        parse_uac2_rate_range(&buf[..n])
    }

    fn read_uac2_rate(&self, ac_iface: u8, clock_id: u8) -> Option<u32> {
        let mut buf = [0u8; 4];
        let w_index = (u16::from(clock_id) << 8) | u16::from(ac_iface);
        let n = control_transfer(
            self.fd,
            RT_IN_CLASS_INTERFACE,
            REQ_UAC2_CUR,
            CS_SAM_FREQ_CONTROL << 8,
            w_index,
            &mut buf,
            CONTROL_TIMEOUT_MS,
        )
        .ok()?;
        (n >= 4).then(|| u32::from_le_bytes(buf))
    }

    fn configure_hardware(&mut self, stream_idx: usize, rate: u32) -> Result<UacOutputStream> {
        let (stream, resolved, per_source) = self
            .streams
            .get(stream_idx)
            .cloned()
            .ok_or_else(|| LekisError::invalid("invalid USB stream index"))?;

        // 先占 AC（若存在独立控制接口）再占 AS 接口，避免 snd-usb-audio 干扰时钟控制。
        if stream.control_interface != stream.interface {
            // 某些复合设备上 AC 可能被其他接口共用，best-effort 占用，不成功仍尝试控制传输。
            let _ = self.claim_interface(stream.control_interface, false);
        }
        self.claim_interface(stream.interface, true)?;

        match stream.version {
            UacVersion::Uac2 => {
                let (clock_id, pin) = per_source
                    .iter()
                    .find(|(_, _, r)| r.contains(rate))
                    .map(|(id, pin, _)| (*id, *pin))
                    .or_else(|| stream.clock_ref().map(|c| (c.primary_source(), None)))
                    .ok_or_else(|| {
                        LekisError::new(ErrorCode::Unsupported, "UAC2 stream missing clock source")
                    })?;

                // 若通过 Clock Selector 且需要切引脚，先切引脚。
                if let (Some(clk), Some(target_pin)) = (stream.clock_ref(), pin) {
                    if let Some(sel_id) = clk.selector_id {
                        let w_index =
                            (u16::from(sel_id) << 8) | u16::from(stream.control_interface);
                        let mut cur = [0u8; 1];
                        let need_switch = control_transfer(
                            self.fd,
                            RT_IN_CLASS_INTERFACE,
                            REQ_UAC2_CUR,
                            CX_CLOCK_SELECTOR_CONTROL << 8,
                            w_index,
                            &mut cur,
                            CONTROL_TIMEOUT_MS,
                        )
                        .map(|n| n == 0 || cur[0] != target_pin)
                        .unwrap_or(false);
                        if need_switch {
                            let mut p = [target_pin];
                            let _ = control_transfer(
                                self.fd,
                                RT_OUT_CLASS_INTERFACE,
                                REQ_SET_CUR,
                                CX_CLOCK_SELECTOR_CONTROL << 8,
                                w_index,
                                &mut p,
                                CONTROL_TIMEOUT_MS,
                            );
                        }
                    }
                }

                // 无爆音切频序列：alt 0 -> SET_CUR(rate) -> 轮询 CLOCK_VALID -> alt N。
                let _ = set_interface_alt(self.fd, stream.interface, 0);
                let w_index = (u16::from(clock_id) << 8) | u16::from(stream.control_interface);
                let mut payload = rate.to_le_bytes();
                let set_res = control_transfer(
                    self.fd,
                    RT_OUT_CLASS_INTERFACE,
                    REQ_SET_CUR,
                    CS_SAM_FREQ_CONTROL << 8,
                    w_index,
                    &mut payload,
                    CONTROL_TIMEOUT_MS,
                );
                let mut alt_already_set = false;
                if let Err(err) = set_res {
                    if err == libc::EPIPE && resolved.single_rate() == Some(rate) {
                        tracing::debug!(target: "playback::usb", rate, "single-rate UAC2 DAC stalled SET_CUR; continuing");
                    } else if err == libc::EPIPE {
                        // 极少数固件要求先切到非零 alt 再设采样率。
                        set_interface_alt(self.fd, stream.interface, stream.alt_setting)
                            .map_err(|e| errno_err("set_interface", e))?;
                        alt_already_set = true;
                        let mut retry = rate.to_le_bytes();
                        control_transfer(
                            self.fd,
                            RT_OUT_CLASS_INTERFACE,
                            REQ_SET_CUR,
                            CS_SAM_FREQ_CONTROL << 8,
                            w_index,
                            &mut retry,
                            CONTROL_TIMEOUT_MS,
                        )
                        .map_err(|e| errno_err(&format!("UAC2 SET_CUR rate={rate}"), e))?;
                    } else {
                        return Err(errno_err(&format!("UAC2 SET_CUR rate={rate}"), err));
                    }
                }

                // 轮询 CLOCK_VALID（STALL 视为固件未实现该可选控制）。
                let mut clock_valid = None;
                for _ in 0..CLOCK_VALID_ATTEMPTS {
                    let mut v = [0u8; 1];
                    match control_transfer(
                        self.fd,
                        RT_IN_CLASS_INTERFACE,
                        REQ_UAC2_CUR,
                        CS_CLOCK_VALID_CONTROL << 8,
                        w_index,
                        &mut v,
                        CONTROL_TIMEOUT_MS,
                    ) {
                        Ok(n) if n >= 1 && (v[0] & 0x01) == 1 => {
                            clock_valid = Some(true);
                            break;
                        }
                        Ok(_) => {
                            clock_valid = Some(false);
                            thread::sleep(CLOCK_VALID_POLL_DELAY);
                        }
                        Err(_) => break,
                    }
                }
                let readback = self.read_uac2_rate(stream.control_interface, clock_id);
                if !alt_already_set {
                    set_interface_alt(self.fd, stream.interface, stream.alt_setting)
                        .map_err(|e| errno_err("set_interface", e))?;
                }
                tracing::info!(
                    target: "playback::usb",
                    name = %self.name,
                    iface = stream.interface,
                    alt = stream.alt_setting,
                    format = ?stream.format,
                    requested_rate = rate,
                    readback_rate = ?readback,
                    clock_id,
                    clock_valid = ?clock_valid,
                    feedback_ep = ?stream.feedback_endpoint.map(|f| f.address),
                    "UAC2 hardware clock configured"
                );
            }
            UacVersion::Uac1 => {
                set_interface_alt(self.fd, stream.interface, stream.alt_setting)
                    .map_err(|e| errno_err("set_interface", e))?;
                if stream.sampling_freq_control {
                    let mut payload = [
                        (rate & 0xFF) as u8,
                        ((rate >> 8) & 0xFF) as u8,
                        ((rate >> 16) & 0xFF) as u8,
                    ];
                    if let Err(err) = control_transfer(
                        self.fd,
                        RT_OUT_CLASS_ENDPOINT,
                        REQ_SET_CUR,
                        CS_SAM_FREQ_CONTROL << 8,
                        u16::from(stream.data_endpoint.address),
                        &mut payload,
                        CONTROL_TIMEOUT_MS,
                    ) {
                        if !(err == libc::EPIPE && resolved.single_rate() == Some(rate)) {
                            return Err(errno_err(&format!("UAC1 SET_CUR rate={rate}"), err));
                        }
                    }
                }
                tracing::info!(
                    target: "playback::usb",
                    name = %self.name,
                    iface = stream.interface,
                    alt = stream.alt_setting,
                    format = ?stream.format,
                    rate,
                    feedback_ep = ?stream.feedback_endpoint.map(|f| f.address),
                    "UAC1 hardware endpoint configured"
                );
            }
        }

        self.ensure_unmuted(&stream);
        Ok(stream)
    }

    /// 仅在播放通路 Feature Unit 明确处于静音（`mute == 1`）时解除静音；绝不改写音量寄存器。
    fn ensure_unmuted(&self, stream: &UacOutputStream) {
        let Some(fu_id) = stream.feature_unit else {
            return;
        };
        let get_req = match stream.version {
            UacVersion::Uac1 => REQ_UAC1_GET_CUR,
            UacVersion::Uac2 => REQ_UAC2_CUR,
        };
        let w_index = (u16::from(fu_id) << 8) | u16::from(stream.control_interface);
        let mut mute = [0u8; 1];
        if let Ok(n) = control_transfer(
            self.fd,
            RT_IN_CLASS_INTERFACE,
            get_req,
            FU_MUTE_CONTROL << 8,
            w_index,
            &mut mute,
            CONTROL_TIMEOUT_MS,
        ) {
            if n >= 1 && mute[0] != 0 {
                let mut zero = [0u8; 1];
                let _ = control_transfer(
                    self.fd,
                    RT_OUT_CLASS_INTERFACE,
                    REQ_SET_CUR,
                    FU_MUTE_CONTROL << 8,
                    w_index,
                    &mut zero,
                    CONTROL_TIMEOUT_MS,
                );
                tracing::info!(target: "playback::usb", fu_id, "cleared USB DAC mute (hardware volume preserved)");
            }
        }
    }
}

impl Drop for UsbUacSession {
    fn drop(&mut self) {
        self.release_interfaces();
    }
}

enum StreamSource {
    Native(Box<dyn NativeSampleSource>),
    Shared {
        source: Option<Box<dyn SampleSource>>,
        recovered: Arc<std::sync::Mutex<Option<Box<dyn SampleSource>>>>,
    },
}

impl StreamSource {
    fn return_on_startup_failure(&mut self) {
        if let Self::Shared { source, recovered } = self {
            if let Some(src) = source.take() {
                *recovered.lock().unwrap_or_else(|p| p.into_inner()) = Some(src);
            }
        }
    }
}

/// 连续对齐 URB slab（零运行期分配、ARM MTE 安全索引反查）。
struct UrbSlab {
    ptr: *mut u8,
    layout: Layout,
    slot_stride: usize,
    out_slots: usize,
    fb_slots: usize,
    out_buf: Vec<u8>,
    out_buf_stride: usize,
    fb_buf: Vec<u8>,
    fb_buf_stride: usize,
    in_flight: Vec<bool>,
    in_flight_count: usize,
}

impl UrbSlab {
    fn new(
        out_slots: usize,
        packets_per_urb: usize,
        out_buf_stride: usize,
        fb_slots: usize,
        fb_buf_stride: usize,
    ) -> Result<Self> {
        let total = out_slots + fb_slots;
        let max_pkts = packets_per_urb.max(1);
        let slot_stride = sys::urb_slot_stride(max_pkts);
        let size = slot_stride
            .checked_mul(total)
            .ok_or_else(|| LekisError::internal("URB slab size overflow"))?;
        let layout = Layout::from_size_align(size, align_of::<Urb>())
            .map_err(|e| LekisError::internal(format!("URB slab layout: {e}")))?;
        // SAFETY: `size > 0` 且对齐为 `align_of::<Urb>()`。
        let ptr = unsafe { alloc_zeroed(layout) };
        if ptr.is_null() {
            return Err(LekisError::internal("failed to allocate USB URB slab"));
        }
        Ok(Self {
            ptr,
            layout,
            slot_stride,
            out_slots,
            fb_slots,
            out_buf: vec![0u8; out_slots * out_buf_stride],
            out_buf_stride,
            fb_buf: vec![0u8; fb_slots * fb_buf_stride.max(1)],
            fb_buf_stride: fb_buf_stride.max(1),
            in_flight: vec![false; total],
            in_flight_count: 0,
        })
    }

    fn total_slots(&self) -> usize {
        self.out_slots + self.fb_slots
    }

    unsafe fn urb_ptr(&self, idx: usize) -> *mut Urb {
        // SAFETY: 调用方保证 `idx < total_slots()`；从自有带 MTE 标签的 `self.ptr` 派生。
        unsafe { self.ptr.add(idx * self.slot_stride).cast::<Urb>() }
    }

    unsafe fn pkt_desc_ptr(&self, idx: usize, pkt: usize) -> *mut IsoPacketDesc {
        // SAFETY: 紧跟在 `Urb` 头部之后，已由 `sys.rs` 单测保证对齐。
        unsafe {
            self.ptr
                .add(
                    idx * self.slot_stride
                        + sys::ISO_FRAME_DESC_OFFSET
                        + pkt * size_of::<IsoPacketDesc>(),
                )
                .cast::<IsoPacketDesc>()
        }
    }

    fn out_slice_mut(&mut self, idx: usize) -> &mut [u8] {
        let start = idx * self.out_buf_stride;
        &mut self.out_buf[start..start + self.out_buf_stride]
    }

    fn fb_slice(&self, fb_idx: usize) -> &[u8] {
        let start = fb_idx * self.fb_buf_stride;
        &self.fb_buf[start..start + self.fb_buf_stride]
    }

    fn fb_slice_mut(&mut self, fb_idx: usize) -> &mut [u8] {
        let start = fb_idx * self.fb_buf_stride;
        &mut self.fb_buf[start..start + self.fb_buf_stride]
    }

    fn identify_reaped(&self, reaped: *mut c_void) -> Option<usize> {
        let idx = sys::slot_index_from_reaped(
            self.ptr as usize,
            reaped as usize,
            self.slot_stride,
            self.total_slots(),
        )?;
        // SAFETY: `idx` 在界内，使用自有 `self.ptr` 派生（不解引用内核返回的 `reaped`）。
        let cookie = unsafe { (*self.urb_ptr(idx)).usercontext as usize };
        if cookie == idx + 1 {
            Some(idx)
        } else {
            None
        }
    }

    fn submit_out(
        &mut self,
        fd: RawFd,
        idx: usize,
        endpoint: u8,
        pkt_frames: &[usize],
        frame_bytes: usize,
    ) -> std::result::Result<(), i32> {
        let total_bytes: usize = pkt_frames.iter().sum::<usize>() * frame_bytes;
        let buf_ptr = self.out_buf[idx * self.out_buf_stride..]
            .as_mut_ptr()
            .cast::<c_void>();
        // SAFETY: `idx < self.out_slots`，槽位当前不在飞行中，`buf_ptr` 指向固定长度堆缓冲。
        unsafe {
            let u = self.urb_ptr(idx);
            *u = Urb {
                typ: sys::URB_TYPE_ISO,
                endpoint,
                status: 0,
                flags: sys::URB_ISO_ASAP,
                buffer: buf_ptr,
                buffer_length: total_bytes as i32,
                actual_length: 0,
                start_frame: 0,
                number_of_packets: pkt_frames.len() as i32,
                error_count: 0,
                signr: 0,
                usercontext: (idx + 1) as *mut c_void,
            };
            for (p, &frames) in pkt_frames.iter().enumerate() {
                *self.pkt_desc_ptr(idx, p) = IsoPacketDesc {
                    length: (frames * frame_bytes) as u32,
                    actual_length: 0,
                    status: 0,
                };
            }
            usb_ioctl(fd, sys::SUBMITURB, u.cast())?;
        }
        self.in_flight[idx] = true;
        self.in_flight_count += 1;
        Ok(())
    }

    fn submit_feedback(
        &mut self,
        fd: RawFd,
        fb_idx: usize,
        fb: FeedbackEndpoint,
    ) -> std::result::Result<(), i32> {
        let slot = self.out_slots + fb_idx;
        let len = (fb.max_packet_size as usize).min(self.fb_buf_stride).max(4);
        self.fb_slice_mut(fb_idx)[..len].fill(0);
        let buf_ptr = self.fb_buf[fb_idx * self.fb_buf_stride..]
            .as_mut_ptr()
            .cast::<c_void>();
        // SAFETY: `slot` 为反馈专用槽位且当前不在飞行中。
        unsafe {
            let u = self.urb_ptr(slot);
            if fb.is_interrupt {
                *u = Urb {
                    typ: sys::URB_TYPE_INTERRUPT,
                    endpoint: fb.address,
                    status: 0,
                    flags: 0,
                    buffer: buf_ptr,
                    buffer_length: len as i32,
                    actual_length: 0,
                    start_frame: 0,
                    number_of_packets: 0,
                    error_count: 0,
                    signr: 0,
                    usercontext: (slot + 1) as *mut c_void,
                };
            } else {
                *u = Urb {
                    typ: sys::URB_TYPE_ISO,
                    endpoint: fb.address,
                    status: 0,
                    flags: sys::URB_ISO_ASAP,
                    buffer: buf_ptr,
                    buffer_length: len as i32,
                    actual_length: 0,
                    start_frame: 0,
                    number_of_packets: 1,
                    error_count: 0,
                    signr: 0,
                    usercontext: (slot + 1) as *mut c_void,
                };
                *self.pkt_desc_ptr(slot, 0) = IsoPacketDesc {
                    length: len as u32,
                    actual_length: 0,
                    status: 0,
                };
            }
            usb_ioctl(fd, sys::SUBMITURB, u.cast())?;
        }
        self.in_flight[slot] = true;
        self.in_flight_count += 1;
        Ok(())
    }

    fn discard_all(&self, fd: RawFd) {
        for (idx, &active) in self.in_flight.iter().enumerate() {
            if active {
                // SAFETY: `USBDEVFS_DISCARDURB` 直接接受提交过的 URB 指针。
                unsafe {
                    let _ = usb_ioctl(fd, sys::DISCARDURB, self.urb_ptr(idx).cast());
                }
            }
        }
    }

    fn reap_nonblock(&mut self, fd: RawFd) -> std::result::Result<Option<usize>, i32> {
        let mut reaped: *mut c_void = std::ptr::null_mut();
        // SAFETY: `reaped` 是有效的指针输出槽。
        match unsafe {
            usb_ioctl(
                fd,
                sys::REAPURBNDELAY,
                (&mut reaped as *mut *mut c_void).cast(),
            )
        } {
            Ok(_) => {
                if let Some(idx) = self.identify_reaped(reaped) {
                    if self.in_flight[idx] {
                        self.in_flight[idx] = false;
                        self.in_flight_count = self.in_flight_count.saturating_sub(1);
                    }
                    Ok(Some(idx))
                } else {
                    Ok(None)
                }
            }
            Err(libc::EAGAIN) => Ok(None),
            Err(e) => Err(e),
        }
    }

    /// 安全收尾：丢弃并回收所有在途 URB；若内核未能全部归还，故意泄漏内存避免 UAF。
    fn teardown(mut self, fd: RawFd, disconnected: bool, reap_after_disconnect: bool) {
        self.discard_all(fd);
        let budget = if disconnected && !reap_after_disconnect {
            Duration::from_millis(80)
        } else {
            Duration::from_millis(300)
        };
        let deadline = Instant::now() + budget;
        while self.in_flight_count > 0 && Instant::now() < deadline {
            match self.reap_nonblock(fd) {
                Ok(Some(_)) => continue,
                Ok(None) => {
                    let mut pfd = libc::pollfd {
                        fd,
                        events: libc::POLLOUT | libc::POLLERR | libc::POLLHUP,
                        revents: 0,
                    };
                    // SAFETY: `pfd` 指向单个有效 `pollfd`。
                    let _ = unsafe { libc::poll(&mut pfd, 1, 15) };
                }
                Err(e) if is_disconnect_errno(e) && !reap_after_disconnect => break,
                Err(_) => thread::sleep(Duration::from_millis(2)),
            }
        }
        if self.in_flight_count > 0 {
            tracing::warn!(
                target: "playback::usb",
                remaining = self.in_flight_count,
                "leaking usbfs URB slab to prevent UAF on un-reaped URBs"
            );
            std::mem::forget(self);
        }
    }
}

impl Drop for UrbSlab {
    fn drop(&mut self) {
        // SAFETY: `self.ptr` 来自 `alloc_zeroed(self.layout)`，且仅在所有 URB 已回收时走到这里。
        unsafe { dealloc(self.ptr, self.layout) };
    }
}

/// 一条正在运行的纯 Rust `usbfs` 直出流。
pub struct UsbUacStream {
    format: PcmFormat,
    packing: NativePacking,
    paused: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
    disconnected: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
    /// 保持宿主 `UsbUacSession` 与 Kotlin `UsbDeviceConnection` 存活直到流线程 `join()` 完成。
    _lease: Arc<dyn Send + Sync>,
}

impl UsbUacStream {
    fn spawn(
        fd: RawFd,
        speed: BusSpeed,
        reap_after_disconnect: bool,
        stream: UacOutputStream,
        rate: u32,
        source: StreamSource,
        lease: Arc<dyn Send + Sync>,
    ) -> Result<Self> {
        let interval_us = packet_interval_us(speed, stream.data_endpoint.interval)
            .ok_or_else(|| LekisError::new(ErrorCode::Unsupported, "invalid USB bInterval"))?;
        let frame_bytes = stream.frame_bytes();
        let ep_bytes = stream.data_endpoint.bytes_per_interval(speed);
        let max_frames_per_pkt = (ep_bytes / frame_bytes).max(1);
        let needed_frames = (u64::from(rate) * u64::from(interval_us)).div_ceil(1_000_000) as usize;
        if needed_frames > max_frames_per_pkt {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("USB endpoint max packet ({ep_bytes} B) too small for {rate} Hz"),
            ));
        }

        // 每个 URB 约 1–2 ms，总在途约 48 ms（兼容熄屏调度抖动）。
        let packets_per_urb = if interval_us < 1_000 {
            (1_000 / interval_us as usize).clamp(1, 8)
        } else {
            (2_000 / interval_us as usize).clamp(1, 4)
        }
        .min(sys::MAX_ISO_PACKETS_PER_URB);
        let urb_us = u64::from(interval_us) * packets_per_urb as u64;
        let out_slots = (TARGET_IN_FLIGHT_US.div_ceil(urb_us.max(1)) as usize).clamp(12, 48);
        let out_buf_stride = packets_per_urb * max_frames_per_pkt * frame_bytes;

        let fb_ep = stream.feedback_endpoint;
        let fb_slots = if fb_ep.is_some() { FEEDBACK_URBS } else { 0 };
        let fb_buf_stride = fb_ep
            .map(|f| (f.max_packet_size as usize).clamp(4, 16))
            .unwrap_or(0);

        let paused = Arc::new(AtomicBool::new(false));
        let stop = Arc::new(AtomicBool::new(false));
        let disconnected = Arc::new(AtomicBool::new(false));
        let t_paused = Arc::clone(&paused);
        let t_stop = Arc::clone(&stop);
        let t_disc = Arc::clone(&disconnected);

        let pcm_format = PcmFormat {
            sample_rate: rate,
            channels: u16::from(stream.channels),
        };
        let packing = stream.format.native_packing();

        // 在流线程内分配 UrbSlab（无需跨线程 Send），等待首批 URB 预提交完成后再返回 Ok。
        let (tx, rx) = std::sync::mpsc::sync_channel::<Result<()>>(1);
        let handle = thread::Builder::new()
            .name("lekis-usbfs-out".into())
            .spawn(move || {
                // 非 root 下尽可能提高音频线程调度优先级（忽略 EPERM）。
                // SAFETY: `setpriority(PRIO_PROCESS, 0, -19)` 仅影响当前线程 nice 值。
                unsafe {
                    let _ = libc::setpriority(libc::PRIO_PROCESS, 0, -19);
                }
                let slab = match UrbSlab::new(
                    out_slots,
                    packets_per_urb,
                    out_buf_stride,
                    fb_slots,
                    fb_buf_stride,
                ) {
                    Ok(s) => s,
                    Err(e) => {
                        let mut source = source;
                        source.return_on_startup_failure();
                        let _ = tx.send(Err(e));
                        return;
                    }
                };
                run_iso_loop(
                    fd,
                    speed,
                    reap_after_disconnect,
                    stream,
                    rate,
                    interval_us,
                    max_frames_per_pkt,
                    packets_per_urb,
                    slab,
                    source,
                    t_paused,
                    t_stop,
                    t_disc,
                    tx,
                );
            })
            .map_err(|e| LekisError::internal(format!("spawn usbfs thread: {e}")))?;

        match rx.recv() {
            Ok(Ok(())) => {
                tracing::info!(
                    target: "playback::usb",
                    rate,
                    channels = pcm_format.channels,
                    ?packing,
                    out_slots,
                    packets_per_urb,
                    interval_us,
                    feedback = fb_ep.is_some(),
                    "usbfs direct USB DAC stream started"
                );
                Ok(Self {
                    format: pcm_format,
                    packing,
                    paused,
                    stop,
                    disconnected,
                    handle: Some(handle),
                    _lease: lease,
                })
            }
            Ok(Err(err)) => {
                stop.store(true, Ordering::Release);
                let _ = handle.join();
                Err(err)
            }
            Err(_) => {
                let _ = handle.join();
                Err(LekisError::new(
                    ErrorCode::Io,
                    "usbfs stream thread aborted during startup",
                ))
            }
        }
    }

    /// 流格式。
    pub fn format(&self) -> PcmFormat {
        self.format
    }

    /// 线缆样本容器。
    pub fn packing(&self) -> NativePacking {
        self.packing
    }

    /// 是否已断开。
    pub fn is_disconnected(&self) -> bool {
        self.disconnected.load(Ordering::Acquire)
    }

    /// 暂停（发送静音包以保持 DAC 时钟锁定，恢复零爆音）。
    pub fn pause(&self) {
        self.paused.store(true, Ordering::Release);
    }

    /// 恢复。
    pub fn resume(&self) {
        self.paused.store(false, Ordering::Release);
    }

    /// 停止并等待流线程安全回收全部 URB。
    pub fn stop(&mut self) {
        self.stop.store(true, Ordering::Release);
        if let Some(h) = self.handle.take() {
            let _ = h.join();
        }
    }
}

impl Drop for UsbUacStream {
    fn drop(&mut self) {
        self.stop();
    }
}

#[allow(clippy::too_many_arguments)]
fn run_iso_loop(
    fd: RawFd,
    speed: BusSpeed,
    reap_after_disconnect: bool,
    stream: UacOutputStream,
    rate: u32,
    interval_us: u32,
    max_frames_per_pkt: usize,
    packets_per_urb: usize,
    mut slab: UrbSlab,
    mut source: StreamSource,
    paused: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
    disconnected: Arc<AtomicBool>,
    startup_tx: std::sync::mpsc::SyncSender<Result<()>>,
) {
    let channels = usize::from(stream.channels);
    let uac_format: UacFormat = stream.format;
    let frame_bytes = stream.frame_bytes();
    let max_samples_per_urb = packets_per_urb * max_frames_per_pkt * channels;
    let mut scratch_i32 = vec![0i32; max_samples_per_urb];
    let mut scratch_f32 = match source {
        StreamSource::Shared { .. } => vec![0f32; max_samples_per_urb],
        StreamSource::Native(_) => Vec::new(),
    };
    let mut pkt_frames = vec![0usize; packets_per_urb];
    let mut pacer = RatePacer::new(rate, interval_us, speed, max_frames_per_pkt);
    let data_ep = stream.data_endpoint.address;
    let mut fb_ep = stream.feedback_endpoint;

    let mut fill_and_submit = |slab: &mut UrbSlab,
                               slot: usize,
                               silence: bool,
                               pacer: &mut RatePacer|
     -> std::result::Result<(), i32> {
        let total_frames = pacer.fill_urb_plan(&mut pkt_frames);
        let total_samples = total_frames * channels;
        let total_bytes = total_frames * frame_bytes;
        let out = &mut slab.out_slice_mut(slot)[..total_bytes];
        if silence || paused.load(Ordering::Acquire) {
            out.fill(0);
        } else {
            match &mut source {
                StreamSource::Native(src) => {
                    let s = &mut scratch_i32[..total_samples];
                    let n = src.fill(s);
                    if n < total_samples {
                        s[n..].fill(0);
                    }
                    pack_native_uac(s, uac_format, out);
                }
                StreamSource::Shared {
                    source: Some(src), ..
                } => {
                    let s = &mut scratch_f32[..total_samples];
                    let n = src.fill(s);
                    if n < total_samples {
                        s[n..].fill(0.0);
                    }
                    pack_f32_uac(s, uac_format, &mut scratch_i32[..total_samples], out);
                }
                StreamSource::Shared { source: None, .. } => {
                    out.fill(0);
                }
            }
        }
        slab.submit_out(fd, slot, data_ep, &pkt_frames, frame_bytes)
    };

    // 1. 预提交全部 OUT 槽位（前 2 个发静音让 DAC PLL 稳定、消除起播爆音）。
    for slot in 0..slab.out_slots {
        if let Err(err) = fill_and_submit(&mut slab, slot, slot < 2, &mut pacer) {
            let disc = is_disconnect_errno(err);
            disconnected.store(disc, Ordering::Release);
            slab.teardown(fd, disc, reap_after_disconnect);
            drop(fill_and_submit);
            source.return_on_startup_failure();
            let _ = startup_tx.send(Err(errno_err("initial ISO SUBMITURB", err)));
            return;
        }
    }

    // 2. 启动显式异步反馈 IN URB（失败仅记日志并降级为精确有理数节拍，不阻断播放）。
    if let Some(fb) = fb_ep {
        for fb_idx in 0..slab.fb_slots {
            if let Err(err) = slab.submit_feedback(fd, fb_idx, fb) {
                tracing::warn!(
                    target: "playback::usb",
                    ep = fb.address,
                    errno = err,
                    "explicit feedback endpoint submit failed; using nominal fractional pacing"
                );
                fb_ep = None;
                break;
            }
        }
    }

    let _ = startup_tx.send(Ok(()));

    // 3. 稳态事件循环（零堆分配）。
    let mut consecutive_errors = 0usize;
    let mut is_disc = false;
    while !stop.load(Ordering::Acquire) {
        let mut progressed = false;
        loop {
            match slab.reap_nonblock(fd) {
                Ok(Some(slot)) => {
                    progressed = true;
                    consecutive_errors = 0;
                    if slot < slab.out_slots {
                        if stop.load(Ordering::Acquire) {
                            break;
                        }
                        if let Err(err) = fill_and_submit(&mut slab, slot, false, &mut pacer) {
                            if is_disconnect_errno(err) {
                                is_disc = true;
                                break;
                            }
                            consecutive_errors += 1;
                            if consecutive_errors >= MAX_CONSECUTIVE_ERRORS {
                                tracing::warn!(target: "playback::usb", errno = err, "too many ISO submit errors");
                                is_disc = true;
                                break;
                            }
                        }
                    } else if let Some(fb) = fb_ep {
                        let fb_idx = slot - slab.out_slots;
                        // SAFETY: `slot` 已回收，使用自有基址读取实际收包长度。
                        let actual_len = unsafe {
                            let u = slab.urb_ptr(slot);
                            if fb.is_interrupt {
                                if (*u).status == 0 {
                                    (*u).actual_length.max(0) as usize
                                } else {
                                    0
                                }
                            } else {
                                let d = *slab.pkt_desc_ptr(slot, 0);
                                if d.status == 0 {
                                    d.actual_length as usize
                                } else {
                                    0
                                }
                            }
                        };
                        if actual_len >= 3 {
                            let slice =
                                &slab.fb_slice(fb_idx)[..actual_len.min(slab.fb_buf_stride)];
                            let _ = pacer.on_feedback(slice);
                        }
                        if !stop.load(Ordering::Acquire) {
                            if let Err(err) = slab.submit_feedback(fd, fb_idx, fb) {
                                if is_disconnect_errno(err) {
                                    is_disc = true;
                                    break;
                                }
                            }
                        }
                    }
                }
                Ok(None) => break,
                Err(err) => {
                    if is_disconnect_errno(err) {
                        is_disc = true;
                    } else {
                        consecutive_errors += 1;
                        if consecutive_errors >= MAX_CONSECUTIVE_ERRORS {
                            tracing::warn!(target: "playback::usb", errno = err, "too many ISO reap errors");
                            is_disc = true;
                        }
                    }
                    break;
                }
            }
        }
        if is_disc || stop.load(Ordering::Acquire) {
            break;
        }
        if !progressed {
            let mut pfd = libc::pollfd {
                fd,
                events: libc::POLLOUT | libc::POLLERR | libc::POLLHUP,
                revents: 0,
            };
            // SAFETY: `pfd` 指向单个有效 `pollfd`。
            let pret = unsafe { libc::poll(&mut pfd, 1, REAP_POLL_TIMEOUT_MS) };
            if pret > 0 && (pfd.revents & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL)) != 0 {
                // 设备拔出时再做一次 nonblock reap 确认，避免误判。
                if let Err(e) = slab.reap_nonblock(fd) {
                    if is_disconnect_errno(e) {
                        is_disc = true;
                        break;
                    }
                }
            }
        }
    }

    if is_disc {
        disconnected.store(true, Ordering::Release);
    }
    tracing::debug!(
        target: "playback::usb",
        rate,
        feedback_updates = pacer.feedback_updates(),
        disconnected = is_disc,
        "stopping usbfs direct stream"
    );
    slab.teardown(fd, is_disc, reap_after_disconnect);
    if !is_disc {
        let _ = set_interface_alt(fd, stream.interface, 0);
    }
}
