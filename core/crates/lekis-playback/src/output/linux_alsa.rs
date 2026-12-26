//! Linux ALSA `hw:` 原生整数采样格式直出后端（PLY-05 / PTF-02）。
//!
//! 特点：
//! - 识别并剥离 cpal 的 `alsa:` 前缀（如 `alsa:hw:0,0` → `hw:0,0`），识别 `hw:` / `plughw:` /
//!   `front:` / `iec958:` 等硬件直通设备；
//! - 直接使用工作区已有的安全封装 `alsa` crate（零 `unsafe` 代码）关闭软件重采样
//!   （`set_rate_resample(false)`）并按精确硬件采样率、声道数与原生整数容器
//!   （`S16_LE`、`S24_3LE`、`S24_LE`、`S32_LE`、`FLOAT_LE`）打开设备，实现真正的
//!   Linux 比特完美输出。

#![cfg(target_os = "linux")]

use super::bitperfect::{pack_into, packing_candidates, NativePacking, NativePlan};
use super::write_fault::{
    FaultAction, RecoveryResult, WriteFaultTracker, RECOVERED_FAILURE_BACKOFF,
};
use super::NativeSampleSource;
use crate::decode::{NativeSampleFormat, PcmFormat};
use alsa::pcm::{Access, Format as AlsaFormat, HwParams, PCM};
use alsa::{Direction, ValueOr};
use lekis_types::{ErrorCode, LekisError, Result};
use std::sync::mpsc::{self, Receiver, Sender, SyncSender, TryRecvError};
use std::thread::JoinHandle;
use std::time::Duration;

/// 剥离 cpal 设备 ID 中的 `alsa:` 前缀，取出底层 ALSA PCM 设备名。
pub fn raw_alsa_device_id(id: &str) -> &str {
    id.strip_prefix("alsa:").unwrap_or(id)
}

/// 判断某个 cpal ALSA 设备 ID / 名称是否为硬件直出设备。
pub fn is_hw_direct_device(id: &str, name: &str) -> bool {
    let check = |s: &str| {
        let stripped = raw_alsa_device_id(s);
        let low = stripped.to_ascii_lowercase();
        low.starts_with("hw:")
            || low.starts_with("plughw:")
            || low.starts_with("front:")
            || low.starts_with("iec958:")
            || low.contains("card=")
            || low.contains(",dev=")
    };
    check(id) || check(name)
}

/// ALSA 硬件采样格式候选条目：记录对应的原生容器与 ALSA `SND_PCM_FORMAT_*`。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct AlsaFormatCandidate {
    packing: NativePacking,
    alsa_fmt: AlsaFormat,
    /// `SND_PCM_FORMAT_S24_LE` 要求 24-bit 样本右对齐在 32-bit 低 24 位（`sample >> 8`），
    /// 而 `SND_PCM_FORMAT_S32_LE` 与我们的左对齐 `i32`（高 24 位）逐位一致。
    low24_in_32: bool,
}

fn alsa_candidates_for(native: NativeSampleFormat) -> Vec<AlsaFormatCandidate> {
    let mut out = Vec::new();
    for &packing in packing_candidates(native) {
        match packing {
            NativePacking::Int16 => out.push(AlsaFormatCandidate {
                packing,
                alsa_fmt: AlsaFormat::S16LE,
                low24_in_32: false,
            }),
            NativePacking::Int24Packed => out.push(AlsaFormatCandidate {
                packing,
                alsa_fmt: AlsaFormat::S243LE,
                low24_in_32: false,
            }),
            NativePacking::Int24In32 => {
                // 优先 S32_LE（高 24 位左对齐，常见 USB Audio Class 2 DAC 原生格式），
                // 其次 S24_LE（低 24 位右对齐 32-bit 容器）。
                out.push(AlsaFormatCandidate {
                    packing,
                    alsa_fmt: AlsaFormat::S32LE,
                    low24_in_32: false,
                });
                out.push(AlsaFormatCandidate {
                    packing,
                    alsa_fmt: AlsaFormat::S24LE,
                    low24_in_32: true,
                });
            }
            NativePacking::Int32 => out.push(AlsaFormatCandidate {
                packing,
                alsa_fmt: AlsaFormat::S32LE,
                low24_in_32: false,
            }),
            NativePacking::Float32 => out.push(AlsaFormatCandidate {
                packing,
                alsa_fmt: AlsaFormat::FloatLE,
                low24_in_32: false,
            }),
        }
    }
    out
}

/// 协商 Linux ALSA 硬件直出比特完美计划；非直出设备返回 `Ok(None)` 退回共享模式。
pub fn plan(
    device_id: Option<&str>,
    requested: PcmFormat,
    native: NativeSampleFormat,
) -> Result<Option<NativePlan>> {
    let Some(raw_id) = device_id else {
        return Ok(None);
    };
    if !is_hw_direct_device(raw_id, raw_id) {
        return Ok(None);
    }
    let pcm_name = raw_alsa_device_id(raw_id);
    let pcm = PCM::new(pcm_name, Direction::Playback, true).map_err(|e| {
        LekisError::new(
            ErrorCode::Unsupported,
            format!("ALSA open {pcm_name} failed: {e}"),
        )
    })?;
    let chosen = negotiate_hw(&pcm, requested, native)?;
    Ok(Some(NativePlan {
        format: requested,
        packing: chosen.packing,
    }))
}

fn negotiate_hw(
    pcm: &PCM,
    requested: PcmFormat,
    native: NativeSampleFormat,
) -> Result<AlsaFormatCandidate> {
    let candidates = alsa_candidates_for(native);
    if candidates.is_empty() {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            format!("ALSA direct output has no lossless container for {native:?}"),
        ));
    }
    for cand in candidates {
        let Ok(hwp) = HwParams::any(pcm) else {
            continue;
        };
        let _ = hwp.set_rate_resample(false);
        if hwp.set_access(Access::RWInterleaved).is_err() {
            continue;
        }
        if hwp.set_format(cand.alsa_fmt).is_err() {
            continue;
        }
        if hwp.set_channels(u32::from(requested.channels)).is_err() {
            continue;
        }
        if hwp
            .set_rate(requested.sample_rate, ValueOr::Nearest)
            .is_err()
        {
            continue;
        }
        if hwp.get_rate().ok() != Some(requested.sample_rate) {
            continue;
        }
        return Ok(cand);
    }
    Err(LekisError::new(
        ErrorCode::Unsupported,
        format!(
            "ALSA hardware device rejected {} Hz / {} ch / {native:?}",
            requested.sample_rate, requested.channels
        ),
    ))
}

enum Control {
    Pause,
    Resume,
    Stop,
}

struct StreamInfo {
    format: PcmFormat,
    packing: NativePacking,
}

/// Linux ALSA 硬件直出独占流句柄。
pub struct AlsaDirectStream {
    control: Sender<Control>,
    thread: Option<JoinHandle<()>>,
    format: PcmFormat,
    packing: NativePacking,
}

impl AlsaDirectStream {
    /// 打开并启动 ALSA `hw:` 原生整数直出流。
    pub fn start(
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
        source: Box<dyn NativeSampleSource>,
    ) -> Result<Self> {
        let Some(raw_id) = device_id.filter(|id| is_hw_direct_device(id, id)) else {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "ALSA direct output requires a hardware device (hw:/plughw:/front:/iec958:)",
            ));
        };
        if requested.sample_rate == 0 || requested.channels == 0 {
            return Err(LekisError::invalid("invalid requested pcm format"));
        }
        let pcm_name = raw_alsa_device_id(raw_id).to_owned();
        let (ready_tx, ready_rx) = mpsc::sync_channel::<Result<StreamInfo>>(1);
        let (control_tx, control_rx) = mpsc::channel::<Control>();

        let join = std::thread::Builder::new()
            .name("lekis-alsa-hw".to_string())
            .spawn(move || {
                audio_thread(&pcm_name, requested, native, source, &ready_tx, &control_rx)
            })
            .map_err(|e| LekisError::internal(format!("cannot spawn ALSA thread: {e}")))?;

        let opened = match ready_rx.recv_timeout(Duration::from_secs(5)) {
            Ok(res) => res,
            Err(e) => Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("ALSA direct stream did not start: {e}"),
            )),
        };
        let info = match opened {
            Ok(info) => info,
            Err(e) => {
                let _ = control_tx.send(Control::Stop);
                let _ = join.join();
                return Err(e);
            }
        };

        tracing::info!(
            target: "playback::alsa",
            rate = info.format.sample_rate,
            channels = info.format.channels,
            packing = ?info.packing,
            "ALSA hardware direct stream started"
        );
        Ok(Self {
            control: control_tx,
            thread: Some(join),
            format: info.format,
            packing: info.packing,
        })
    }

    /// 设备实际使用的格式。
    pub fn format(&self) -> PcmFormat {
        self.format
    }

    /// 设备实际使用的样本容器。
    pub fn packing(&self) -> NativePacking {
        self.packing
    }

    /// 暂停输出。
    pub fn pause(&self) {
        let _ = self.control.send(Control::Pause);
    }

    /// 恢复输出。
    pub fn resume(&self) {
        let _ = self.control.send(Control::Resume);
    }

    /// 停止并回收音频线程。
    pub fn stop(&mut self) {
        let _ = self.control.send(Control::Stop);
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
    }
}

impl Drop for AlsaDirectStream {
    fn drop(&mut self) {
        self.stop();
    }
}

fn audio_thread(
    pcm_name: &str,
    requested: PcmFormat,
    native: NativeSampleFormat,
    mut source: Box<dyn NativeSampleSource>,
    ready_tx: &SyncSender<Result<StreamInfo>>,
    control_rx: &Receiver<Control>,
) {
    let pcm = match PCM::new(pcm_name, Direction::Playback, false) {
        Ok(p) => p,
        Err(e) => {
            let _ = ready_tx.send(Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("ALSA open {pcm_name} failed: {e}"),
            )));
            return;
        }
    };

    let chosen = match negotiate_hw(&pcm, requested, native) {
        Ok(c) => c,
        Err(e) => {
            let _ = ready_tx.send(Err(e));
            return;
        }
    };

    let configured_period_frames = {
        let hwp = match HwParams::any(&pcm) {
            Ok(h) => h,
            Err(e) => {
                let _ = ready_tx.send(Err(LekisError::new(
                    ErrorCode::Unsupported,
                    format!("ALSA hw_params any: {e}"),
                )));
                return;
            }
        };
        let _ = hwp.set_rate_resample(false);
        if let Err(e) = hwp
            .set_access(Access::RWInterleaved)
            .and_then(|()| hwp.set_format(chosen.alsa_fmt))
            .and_then(|()| hwp.set_channels(u32::from(requested.channels)))
            .and_then(|()| hwp.set_rate(requested.sample_rate, ValueOr::Nearest))
        {
            let _ = ready_tx.send(Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("ALSA hw_params setup failed: {e}"),
            )));
            return;
        }
        // 目标周期约 20 ms、缓冲 4 个周期（~80 ms），兼顾稳健性与起停响应。
        let _ = hwp.set_buffer_time_near(80_000, ValueOr::Nearest);
        let _ = hwp.set_period_time_near(20_000, ValueOr::Nearest);
        if let Err(e) = pcm.hw_params(&hwp) {
            let _ = ready_tx.send(Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("ALSA apply hw_params failed: {e}"),
            )));
            return;
        }
        hwp.get_period_size()
            .ok()
            .and_then(|f| usize::try_from(f).ok())
            .filter(|&f| f > 0)
            .unwrap_or(1_024)
            .clamp(128, 4_096)
    };

    if let Err(e) = pcm.prepare() {
        let _ = ready_tx.send(Err(LekisError::new(
            ErrorCode::Io,
            format!("ALSA prepare failed: {e}"),
        )));
        return;
    }

    let _ = ready_tx.send(Ok(StreamInfo {
        format: requested,
        packing: chosen.packing,
    }));

    let channels = usize::from(requested.channels);
    let sample_width = chosen.packing.container_bytes();
    let mut raw_i32 = vec![0i32; configured_period_frames * channels];
    let mut packed = vec![0u8; configured_period_frames * channels * sample_width];
    let io = pcm.io_bytes();
    let mut paused = false;
    let mut faults = WriteFaultTracker::new();

    loop {
        loop {
            match control_rx.try_recv() {
                Ok(Control::Stop) | Err(TryRecvError::Disconnected) => {
                    let _ = pcm.drop();
                    return;
                }
                Ok(Control::Pause) => {
                    paused = true;
                    if pcm.pause(true).is_err() {
                        let _ = pcm.drop();
                    }
                }
                Ok(Control::Resume) => {
                    if paused {
                        paused = false;
                        if pcm.pause(false).is_err() {
                            let _ = pcm.prepare();
                        }
                    }
                }
                Err(TryRecvError::Empty) => break,
            }
        }

        if paused {
            std::thread::sleep(Duration::from_millis(5));
            continue;
        }

        let filled = source.fill(&mut raw_i32);
        if filled < raw_i32.len() {
            raw_i32[filled..].fill(0);
        }

        let bytes = if chosen.low24_in_32 {
            // SND_PCM_FORMAT_S24_LE：左对齐 i32 算术右移 8 位，24-bit 补码落在低 3 字节。
            for (sample, slot) in raw_i32.iter().zip(packed.chunks_exact_mut(4)) {
                slot.copy_from_slice(&(sample >> 8).to_le_bytes());
            }
            raw_i32.len() * 4
        } else {
            pack_into(&raw_i32, chosen.packing, &mut packed)
        };

        let mut byte_off = 0usize;
        let frame_bytes = channels * sample_width;
        let mut backoff = false;
        while byte_off < bytes {
            match io.writei(&packed[byte_off..bytes]) {
                Ok(written_frames) => {
                    if written_frames == 0 {
                        break;
                    }
                    faults.on_success();
                    byte_off += written_frames * frame_bytes;
                }
                Err(err) => {
                    let recovery = if pcm.try_recover(err, true).is_ok() {
                        RecoveryResult::Recovered
                    } else if pcm.prepare().is_ok() {
                        RecoveryResult::Reprepared
                    } else {
                        RecoveryResult::Unrecoverable
                    };
                    match faults.on_failure(recovery) {
                        FaultAction::Retry => std::thread::sleep(RECOVERED_FAILURE_BACKOFF),
                        FaultAction::SkipChunk => {
                            backoff = true;
                            break;
                        }
                        FaultAction::Faulted => break,
                    }
                }
            }
        }

        if faults.is_faulted() {
            // 设备已永久丢失（如 USB DAC 拔出 ENODEV）：停止消费样本，不再空转耗尽缓冲，
            // 释放 PCM 后阻塞等待 Stop（0% CPU）。
            tracing::warn!(
                target: "playback::alsa",
                device = pcm_name,
                failures = faults.consecutive_failures(),
                "ALSA hardware device faulted (disconnected?); output halted until stop"
            );
            let _ = pcm.drop();
            wait_for_stop(control_rx);
            return;
        }
        if backoff {
            std::thread::sleep(RECOVERED_FAILURE_BACKOFF);
        }
    }
}

/// 设备故障后阻塞等待 `Stop`（或控制端断开），忽略暂停 / 恢复。
fn wait_for_stop(control_rx: &Receiver<Control>) {
    loop {
        match control_rx.recv() {
            Ok(Control::Stop) | Err(_) => return,
            Ok(Control::Pause | Control::Resume) => {}
        }
    }
}
