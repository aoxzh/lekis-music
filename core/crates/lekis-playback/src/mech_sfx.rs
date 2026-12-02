//! 随身听卡座机械按键音效合成与轻量播放。
//!
//! 采用纯过程式合成（高通白噪声瞬态 + 低频机构撞击 + 金属弹簧余振），无需打包音频素材文件。
//! 合成参数致敬并移植自 Foldman（Apache-2.0，Copyright 2026 Devesh Rai）。
//!
//! 播放策略：
//! - 惰性后台线程 + 共享模式 `cpal` 短流，空闲数秒后自动释放流，不占电也不长期锁设备；
//! - 调用端 [`MechSoundPlayer::play`] 完全非阻塞，安全用于 UI 线程；
//! - 在无声卡 / 无头 CI 环境下静默降级为 no-op，不会报错或 panic。

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, Sample, SampleFormat, SizedSample, SupportedStreamConfig};
use std::f64::consts::TAU;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{mpsc, Arc, OnceLock};
use std::time::Duration;

/// 预合成波形基准采样率（Hz）。
pub const MECH_SAMPLE_RATE: u32 = 44_100;

/// 无点击超过该时间后自动释放共享输出流。
const IDLE_CLOSE_TIMEOUT: Duration = Duration::from_secs(4);

/// 随身听机械音效种类。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MechSoundKind {
    /// 琴键按下锁止（清脆撞击 + 塑料瞬态）。
    KeyDown,
    /// 琴键回弹 / 小按钮轻触（较轻高频回弹）。
    KeyUp,
    /// 自动停止 / 磁带仓弹起 / 入仓落锁（厚重低频机芯声）。
    AutoStop,
}

impl MechSoundKind {
    fn index(self) -> usize {
        match self {
            Self::KeyDown => 0,
            Self::KeyUp => 1,
            Self::AutoStop => 2,
        }
    }
}

/// 按给定种类合成一段单声道 `f32` PCM 机械音效（44.1 kHz，范围 `-1.0..=1.0`）。
pub fn synthesize_mech_sound(kind: MechSoundKind) -> Vec<f32> {
    match kind {
        MechSoundKind::KeyDown => synth_clip(0.055, 95.0, 2300.0, 0.9, 0.55),
        MechSoundKind::KeyUp => synth_clip(0.030, 180.0, 3400.0, 0.5, 0.30),
        MechSoundKind::AutoStop => synth_clip(0.090, 70.0, 1500.0, 0.6, 0.70),
    }
}

/// 过程式合成一段机械声音（高通白噪声瞬态 + 低频撞击正弦 + 高频金属谐振）。
fn synth_clip(seconds: f64, thump_hz: f64, ring_hz: f64, click: f64, gain: f64) -> Vec<f32> {
    let len = (f64::from(MECH_SAMPLE_RATE) * seconds) as usize;
    let mut out = Vec::with_capacity(len);
    let mut rng: u64 = 0x9E37_79B9_7F4A_7C15 ^ 3;
    let mut prev_noise = 0.0f64;

    for i in 0..len {
        let t = i as f64 / f64::from(MECH_SAMPLE_RATE);
        // xorshift64 确定性伪随机，输出 [-1.0, 1.0]。
        rng ^= rng << 13;
        rng ^= rng >> 7;
        rng ^= rng << 17;
        let white = ((rng >> 11) as f64 * (1.0 / ((1u64 << 53) as f64))) * 2.0 - 1.0;
        // 一阶差分充当简易高通滤波，模拟塑料键帽碰撞瞬态。
        let noise = (white - prev_noise) * 0.5;
        prev_noise = white;

        let sample = click * noise * (-t / 0.0022).exp()
            + 0.9 * (TAU * thump_hz * t).sin() * (-t / 0.014).exp()
            + 0.25 * (TAU * ring_hz * t).sin() * (-t / 0.005).exp();
        let scaled = (sample * gain * 0.6).clamp(-1.0, 1.0) as f32;
        out.push(scaled);
    }
    out
}

/// 打包在单个 `AtomicU64` 里的播放状态：高 32 位为 clip 索引，低 32 位为位置（或 `INACTIVE`）。
const POS_INACTIVE: u32 = u32::MAX;

struct SharedSynthState {
    clips: [Vec<f32>; 3],
    /// `(clip_index << 32) | sample_pos_at_device_rate`；`POS_INACTIVE` 表示当前静音。
    cursor: AtomicU64,
}

impl SharedSynthState {
    fn new() -> Self {
        Self {
            clips: [
                synthesize_mech_sound(MechSoundKind::KeyDown),
                synthesize_mech_sound(MechSoundKind::KeyUp),
                synthesize_mech_sound(MechSoundKind::AutoStop),
            ],
            cursor: AtomicU64::new(u64::from(POS_INACTIVE)),
        }
    }

    fn trigger(&self, kind: MechSoundKind) {
        let packed = (kind.index() as u64) << 32;
        self.cursor.store(packed, Ordering::Release);
    }

    /// 在实时回调里将当前触发的音效重采样并写入输出缓冲（零分配、无锁）。
    fn render<T>(&self, out: &mut [T], channels: usize, device_rate: u32)
    where
        T: Sample + FromSample<f32>,
    {
        let ch = channels.max(1);
        let frames = out.len() / ch;
        let packed = self.cursor.load(Ordering::Acquire);
        let pos = packed as u32;
        if pos == POS_INACTIVE {
            for s in out.iter_mut() {
                *s = T::from_sample(0.0f32);
            }
            return;
        }
        let clip_idx = ((packed >> 32) as usize).min(self.clips.len() - 1);
        let clip = &self.clips[clip_idx];
        let ratio = f64::from(MECH_SAMPLE_RATE) / f64::from(device_rate.max(8_000));

        let mut cur = pos;
        let mut finished = false;
        for frame_idx in 0..frames {
            let src_pos = f64::from(cur) * ratio;
            let idx = src_pos as usize;
            let val = if idx < clip.len() {
                let frac = (src_pos - idx as f64) as f32;
                let a = clip[idx];
                let b = clip.get(idx + 1).copied().unwrap_or(0.0);
                a + (b - a) * frac
            } else {
                finished = true;
                0.0
            };
            let sample = T::from_sample(val);
            let base = frame_idx * ch;
            for c in 0..ch {
                out[base + c] = sample;
            }
            cur = cur.saturating_add(1);
        }

        let next_packed = if finished {
            u64::from(POS_INACTIVE)
        } else {
            ((clip_idx as u64) << 32) | u64::from(cur)
        };
        // 若渲染期间 UI 又触发了新一次按键，保留新触发（CAS 失败则不覆盖）。
        let _ =
            self.cursor
                .compare_exchange(packed, next_packed, Ordering::AcqRel, Ordering::Relaxed);
    }
}

/// 轻量机械按键音效播放器（全局单例惰性启动）。
#[derive(Clone)]
pub struct MechSoundPlayer {
    tx: mpsc::SyncSender<MechSoundKind>,
}

impl MechSoundPlayer {
    /// 获取全局共享播放器实例（首次调用时启动轻量后台线程）。
    pub fn global() -> &'static Self {
        static PLAYER: OnceLock<MechSoundPlayer> = OnceLock::new();
        PLAYER.get_or_init(Self::spawn)
    }

    fn spawn() -> Self {
        let (tx, rx) = mpsc::sync_channel::<MechSoundKind>(32);
        let _ = std::thread::Builder::new()
            .name("lekis-mech-sfx".to_string())
            .spawn(move || run_worker(rx));
        Self { tx }
    }

    /// 触发一次机械音效（非阻塞；队列满或无声卡时静默忽略）。
    pub fn play(&self, kind: MechSoundKind) {
        let _ = self.tx.try_send(kind);
    }
}

fn run_worker(rx: mpsc::Receiver<MechSoundKind>) {
    let state = Arc::new(SharedSynthState::new());
    let mut active_stream: Option<cpal::Stream> = None;

    loop {
        let recv = if active_stream.is_some() {
            rx.recv_timeout(IDLE_CLOSE_TIMEOUT)
        } else {
            rx.recv().map_err(|_| mpsc::RecvTimeoutError::Disconnected)
        };

        match recv {
            Ok(kind) => {
                if active_stream.is_none() {
                    active_stream = open_shared_stream(state.clone());
                }
                if active_stream.is_some() {
                    state.trigger(kind);
                }
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {
                // 空闲超时：释放音频流，节省电量与系统句柄。
                active_stream = None;
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        }
    }
}

fn open_shared_stream(state: Arc<SharedSynthState>) -> Option<cpal::Stream> {
    let host = cpal::default_host();
    let device = host.default_output_device()?;
    let supported = device.default_output_config().ok()?;
    let stream = build_typed_stream(&device, &supported, state)?;
    if stream.play().is_err() {
        return None;
    }
    Some(stream)
}

fn build_typed_stream(
    device: &cpal::Device,
    supported: &SupportedStreamConfig,
    state: Arc<SharedSynthState>,
) -> Option<cpal::Stream> {
    let channels = usize::from(supported.channels().max(1));
    let rate = supported.sample_rate();
    let config: cpal::StreamConfig = (*supported).into();
    match supported.sample_format() {
        SampleFormat::F32 => build_stream::<f32>(device, config, state, channels, rate),
        SampleFormat::I16 => build_stream::<i16>(device, config, state, channels, rate),
        SampleFormat::U16 => build_stream::<u16>(device, config, state, channels, rate),
        SampleFormat::I32 => build_stream::<i32>(device, config, state, channels, rate),
        SampleFormat::F64 => build_stream::<f64>(device, config, state, channels, rate),
        _ => None,
    }
}

fn build_stream<T>(
    device: &cpal::Device,
    config: cpal::StreamConfig,
    state: Arc<SharedSynthState>,
    channels: usize,
    rate: u32,
) -> Option<cpal::Stream>
where
    T: SizedSample + FromSample<f32>,
{
    device
        .build_output_stream(
            config,
            move |data: &mut [T], _| state.render(data, channels, rate),
            |err| {
                tracing::debug!(target: "playback::mech_sfx", error = %err, "mech sfx stream error");
            },
            None,
        )
        .ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn synthesized_clips_have_expected_length_and_energy() {
        for kind in [
            MechSoundKind::KeyDown,
            MechSoundKind::KeyUp,
            MechSoundKind::AutoStop,
        ] {
            let pcm = synthesize_mech_sound(kind);
            assert!(pcm.len() > 1000, "{kind:?} clip too short");
            let peak = pcm.iter().map(|s| s.abs()).fold(0.0f32, f32::max);
            assert!(
                peak > 0.05 && peak <= 1.0,
                "{kind:?} peak out of range: {peak}"
            );
            assert!(pcm.iter().all(|s| s.is_finite()));
        }
    }

    #[test]
    fn shared_synth_renders_and_returns_to_silence() {
        let state = SharedSynthState::new();
        let mut buf = vec![0.0f32; 512];
        // 未触发时应全为静音。
        state.render(&mut buf, 2, 48_000);
        assert!(buf.iter().all(|&s| s == 0.0));

        // 触发 KeyUp（30 ms ≈ 1440 帧 @ 48 kHz）后应有输出，并最终回到静音。
        state.trigger(MechSoundKind::KeyUp);
        let mut saw_signal = false;
        for _ in 0..20 {
            state.render(&mut buf, 2, 48_000);
            if buf.iter().any(|&s| s.abs() > 1e-4) {
                saw_signal = true;
            }
        }
        assert!(saw_signal);

        state.render(&mut buf, 2, 48_000);
        assert!(buf.iter().all(|&s| s == 0.0));
    }
}
