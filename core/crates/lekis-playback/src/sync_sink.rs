//! 多设备空间声场的从设备同步音频输出端（SyncAudioSink）。
//!
//! 负责把主控端推送过来的带时间戳 PCM 帧精准对齐到本机声卡时钟：
//! - **起播 / 跳转 / Wi-Fi 卡顿恢复**（偏差 > 35 ms）：硬对齐（补静音等待或丢弃过期旧帧，
//!   搭配输出侧 20 ms [`crate::dsp::FadeRamp`] 消除爆音）；
//! - **稳态运行**（偏差 <= 35 ms）：PI 控制器微调播放速率（`±0.4%` 以内，人耳不可察觉
//!   音高变化）做线性插值重采样，把两台不同硬件晶振的长期漂移锁定在 ~1–2 ms 内。

use crate::decode::PcmFormat;
use crate::dsp::{FadeControl, DEFAULT_FADE_MS};
use crate::output::ring_source::{ring_buffer_faded, RingProgress, RingSourceWriter};
use crate::output::{AudioOutput, OutputMode};
use crate::session::{CpalOutputFactory, OutputFactory};
use lekis_types::Result;
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicI64, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, SyncSender, TryRecvError};
use std::sync::{Arc, OnceLock};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

/// 触发硬对齐（补静音或跳读追赶）的偏差阈值（微秒）。
const HARD_SYNC_THRESHOLD_US: i64 = 35_000;
/// 稳态微调速率上限（`±0.004` = ±4000 ppm，远低于人耳音高辨识阈）。
const MAX_RATE_ADJUST: f64 = 0.004;
/// 本机环形缓冲时长（毫秒，需大于主机约 250–300 ms 预读缓冲，确保首帧补静音不阻塞）。
const SINK_BUFFER_MS: u64 = 500;
/// 帧通道最大容量（约 600 ms 缓冲余量）。
const FRAME_QUEUE_CAP: usize = 64;

/// 进程级单调时钟原点（跨主机/从机时钟同步用，不受系统 NTP 跳变影响）。
static MONO_EPOCH: OnceLock<Instant> = OnceLock::new();

/// 返回自进程时钟原点起的单调微秒数。
pub fn monotonic_us() -> i64 {
    let origin = MONO_EPOCH.get_or_init(Instant::now);
    origin.elapsed().as_micros().min(i64::MAX as u128) as i64
}

/// 一帧带主控时间戳的实时 PCM 数据包。
#[derive(Debug, Clone)]
pub struct SyncPcmFrame {
    /// 递增序号。
    pub seq: u32,
    /// 该帧首样本在主控单调时钟下的目标播放时刻（微秒）。
    pub play_at_master_us: i64,
    /// 输入采样率。
    pub sample_rate: u32,
    /// 输入声道数（`1` 或 `2`）。
    pub channels: u16,
    /// 是否要求立刻清空旧缓冲（seek / 切歌 / 重同步）。
    pub flush: bool,
    /// 是否处于暂停静音状态。
    pub paused: bool,
    /// 交错 `f32` PCM 样本。
    pub samples: Vec<f32>,
}

/// 同步输出端运行指标快照（给 UI / 日志观测同步健康度）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SyncSinkStats {
    /// 最近一次测到的时间轴偏差（微秒，正值代表略超前、负值代表略落后）。
    pub drift_us: i64,
    /// 当前微速重采样修正值（ppm）。
    pub rate_ppm: i32,
    /// 触发硬追赶/丢旧帧次数。
    pub catchups: u64,
    /// 声卡欠载次数。
    pub underruns: u64,
}

enum SinkCmd {
    Frame(SyncPcmFrame),
    /// 本地直接播一段提示音（定位音或同步校准点击音）。
    Tone {
        samples: Vec<f32>,
        sample_rate: u32,
        channels: u16,
        play_at_master_us: Option<i64>,
    },
    Stop,
}

/// 从设备的同步音频输出会话。
pub struct SyncAudioSink {
    output: Box<dyn AudioOutput>,
    tx: SyncSender<SinkCmd>,
    stop: Arc<AtomicBool>,
    fade: FadeControl,
    clock_offset_us: Arc<AtomicI64>,
    calibration_us: Arc<AtomicI64>,
    gain_bits: Arc<AtomicU32>,
    muted: Arc<AtomicBool>,
    drift_us: Arc<AtomicI64>,
    rate_ppm: Arc<AtomicI32>,
    catchups: Arc<AtomicU64>,
    progress: RingProgress,
    join: Option<JoinHandle<()>>,
}

impl SyncAudioSink {
    /// 使用默认 `cpal` 共享模式打开同步输出端。
    pub fn start(
        requested_rate: u32,
        initial_clock_offset_us: i64,
        calibration_ms: i32,
        gain: f32,
        muted: bool,
    ) -> Result<Self> {
        Self::start_with_factory(
            requested_rate,
            initial_clock_offset_us,
            calibration_ms,
            gain,
            muted,
            Arc::new(CpalOutputFactory),
        )
    }

    /// 指定 [`OutputFactory`] 打开（单测可注入虚拟输出后端）。
    pub fn start_with_factory(
        requested_rate: u32,
        initial_clock_offset_us: i64,
        calibration_ms: i32,
        gain: f32,
        muted: bool,
        factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        let requested = PcmFormat {
            sample_rate: requested_rate.clamp(8_000, 192_000),
            channels: 2,
        };
        let planned = factory.plan_format(None, requested)?;
        let cap = (usize::try_from(planned.sample_rate).unwrap_or(48_000)
            * usize::from(planned.channels.max(1))
            * usize::try_from(SINK_BUFFER_MS).unwrap_or(240)
            / 1_000)
            .max(usize::from(planned.channels.max(1)) * 1_024);

        let (writer, source, progress, fade) =
            ring_buffer_faded(cap, planned.channels, planned.sample_rate);

        let mut output = factory.create();
        let actual = output.start(None, planned, OutputMode::Shared, Box::new(source))?;

        let stop = Arc::new(AtomicBool::new(false));
        let clock_offset_us = Arc::new(AtomicI64::new(initial_clock_offset_us));
        let calibration_us = Arc::new(AtomicI64::new(i64::from(calibration_ms) * 1_000));
        let gain_bits = Arc::new(AtomicU32::new(gain.clamp(0.0, 2.0).to_bits()));
        let muted_atom = Arc::new(AtomicBool::new(muted));
        let drift_us = Arc::new(AtomicI64::new(0));
        let rate_ppm = Arc::new(AtomicI32::new(0));
        let catchups = Arc::new(AtomicU64::new(0));
        let (tx, rx) = mpsc::sync_channel::<SinkCmd>(FRAME_QUEUE_CAP);

        let t_stop = stop.clone();
        let t_fade = fade.clone();
        let t_clock = clock_offset_us.clone();
        let t_cal = calibration_us.clone();
        let t_gain = gain_bits.clone();
        let t_muted = muted_atom.clone();
        let t_drift = drift_us.clone();
        let t_ppm = rate_ppm.clone();
        let t_catchups = catchups.clone();
        let t_progress = progress.clone();

        let join = std::thread::Builder::new()
            .name("lekis-spatial-sink".to_string())
            .spawn(move || {
                feeder_loop(
                    rx, writer, t_progress, actual, t_stop, t_fade, t_clock, t_cal, t_gain,
                    t_muted, t_drift, t_ppm, t_catchups,
                );
            })
            .map_err(|e| lekis_types::LekisError::internal(format!("spawn spatial sink: {e}")))?;

        Ok(Self {
            output,
            tx,
            stop,
            fade,
            clock_offset_us,
            calibration_us,
            gain_bits,
            muted: muted_atom,
            drift_us,
            rate_ppm,
            catchups,
            progress,
            join: Some(join),
        })
    }

    /// 推入一帧带主控时间戳的 PCM。通道满时非阻塞丢弃最旧等待，避免卡住网络读循环。
    pub fn push_frame(&self, frame: SyncPcmFrame) {
        let _ = self.tx.try_send(SinkCmd::Frame(frame));
    }

    /// 播放一段定位音或带主控时间戳的同步校准点击音。
    pub fn play_tone(
        &self,
        samples: Vec<f32>,
        sample_rate: u32,
        channels: u16,
        play_at_master_us: Option<i64>,
    ) {
        let _ = self.tx.try_send(SinkCmd::Tone {
            samples,
            sample_rate,
            channels,
            play_at_master_us,
        });
    }

    /// 热更新主从时钟偏移（`local_us - master_us`）。
    pub fn set_clock_offset_us(&self, offset_us: i64) {
        self.clock_offset_us.store(offset_us, Ordering::Release);
    }

    /// 热更新用户微调延迟（毫秒，正值延后发声、负值提前发声）。
    pub fn set_calibration_ms(&self, delay_ms: i32) {
        self.calibration_us.store(
            i64::from(delay_ms.clamp(-500, 500)) * 1_000,
            Ordering::Release,
        );
    }

    /// 热更新设备音量增益与静音状态。
    pub fn set_gain_and_mute(&self, gain: f32, muted: bool) {
        self.gain_bits
            .store(gain.clamp(0.0, 2.0).to_bits(), Ordering::Release);
        self.muted.store(muted, Ordering::Release);
    }

    /// 读取当前同步统计。
    pub fn stats(&self) -> SyncSinkStats {
        SyncSinkStats {
            drift_us: self.drift_us.load(Ordering::Relaxed),
            rate_ppm: self.rate_ppm.load(Ordering::Relaxed),
            catchups: self.catchups.load(Ordering::Relaxed),
            underruns: self.progress.underruns(),
        }
    }

    /// 优雅停止输出端。
    pub fn stop(&mut self) {
        if self.stop.swap(true, Ordering::AcqRel) {
            return;
        }
        self.fade.fade_out();
        let _ = self.tx.try_send(SinkCmd::Stop);
        if let Some(join) = self.join.take() {
            let _ = join.join();
        }
        let _ = self.output.stop();
    }
}

impl Drop for SyncAudioSink {
    fn drop(&mut self) {
        self.stop();
    }
}

#[allow(clippy::too_many_arguments)]
fn feeder_loop(
    rx: Receiver<SinkCmd>,
    mut writer: RingSourceWriter<f32>,
    progress: RingProgress,
    device_format: PcmFormat,
    stop: Arc<AtomicBool>,
    fade: FadeControl,
    clock_offset_us: Arc<AtomicI64>,
    calibration_us: Arc<AtomicI64>,
    gain_bits: Arc<AtomicU32>,
    muted: Arc<AtomicBool>,
    drift_out: Arc<AtomicI64>,
    ppm_out: Arc<AtomicI32>,
    catchups_out: Arc<AtomicU64>,
) {
    let dev_rate = device_format.sample_rate.max(8_000);
    let dev_ch = usize::from(device_format.channels.max(1));
    let mut out_buf: Vec<f32> = Vec::with_capacity(dev_ch * 2_048);
    let mut silence_buf: Vec<f32> = vec![0.0; dev_ch * 512];
    let mut pending_frames: VecDeque<SyncPcmFrame> = VecDeque::with_capacity(32);

    // 线性插值相位与上一个边界样本，保证跨帧重采样平滑无毛刺。
    let mut frac_pos: f64 = 0.0;
    let mut prev_l: f32 = 0.0;
    let mut prev_r: f32 = 0.0;
    // PI 漂移控制器状态。
    let mut smoothed_err_us: f64 = 0.0;
    let mut integral_err: f64 = 0.0;

    while !stop.load(Ordering::Relaxed) {
        // 先排空通道中所有到达的命令，便于丢弃过时包。
        loop {
            match rx.try_recv() {
                Ok(SinkCmd::Stop) => return,
                Ok(SinkCmd::Frame(frame)) => {
                    if frame.flush {
                        pending_frames.clear();
                        let seq = progress.request_flush();
                        progress.wait_flush_ack(
                            seq,
                            &stop,
                            Duration::from_millis(DEFAULT_FADE_MS as u64 + 15),
                        );
                        frac_pos = 0.0;
                        smoothed_err_us = 0.0;
                        integral_err = 0.0;
                    }
                    pending_frames.push_back(frame);
                }
                Ok(SinkCmd::Tone {
                    samples,
                    sample_rate,
                    channels,
                    play_at_master_us,
                }) => {
                    if let Some(target_master) = play_at_master_us {
                        let offset = clock_offset_us.load(Ordering::Acquire);
                        let cal = calibration_us.load(Ordering::Acquire);
                        let target_local = target_master.saturating_add(offset).saturating_add(cal);
                        let now = monotonic_us();
                        let queued_frames = progress
                            .pushed_samples()
                            .saturating_sub(progress.played_samples())
                            / (dev_ch as u64);
                        let queued_us =
                            queued_frames.saturating_mul(1_000_000) / u64::from(dev_rate);
                        let wait_us = target_local - (now + queued_us as i64);
                        if wait_us > 2_000 && wait_us < 1_500_000 {
                            push_silence_us(
                                &mut writer,
                                &progress,
                                &stop,
                                &mut silence_buf,
                                dev_rate,
                                dev_ch,
                                wait_us as u64,
                            );
                        }
                    }
                    fade.fade_in();
                    resample_and_push_block(
                        &samples,
                        channels,
                        sample_rate,
                        dev_rate,
                        dev_ch,
                        1.0,
                        1.0,
                        false,
                        &mut 0.0,
                        &mut 0.0,
                        &mut 0.0,
                        &mut out_buf,
                        &mut writer,
                        &progress,
                        &stop,
                    );
                }
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => return,
            }
        }

        let Some(frame) = pending_frames.pop_front() else {
            // 等待下一帧，同时避免忙等。
            match rx.recv_timeout(Duration::from_millis(10)) {
                Ok(SinkCmd::Stop) | Err(mpsc::RecvTimeoutError::Disconnected) => return,
                Ok(SinkCmd::Frame(f)) => pending_frames.push_back(f),
                Ok(SinkCmd::Tone {
                    samples,
                    sample_rate,
                    channels,
                    play_at_master_us,
                }) => {
                    if let Some(target_master) = play_at_master_us {
                        let offset = clock_offset_us.load(Ordering::Acquire);
                        let cal = calibration_us.load(Ordering::Acquire);
                        let target_local = target_master.saturating_add(offset).saturating_add(cal);
                        let now = monotonic_us();
                        let queued_frames = progress
                            .pushed_samples()
                            .saturating_sub(progress.played_samples())
                            / (dev_ch as u64);
                        let queued_us =
                            queued_frames.saturating_mul(1_000_000) / u64::from(dev_rate);
                        let wait_us = target_local - (now + queued_us as i64);
                        if wait_us > 2_000 && wait_us < 1_500_000 {
                            push_silence_us(
                                &mut writer,
                                &progress,
                                &stop,
                                &mut silence_buf,
                                dev_rate,
                                dev_ch,
                                wait_us as u64,
                            );
                        }
                    }
                    fade.fade_in();
                    resample_and_push_block(
                        &samples,
                        channels,
                        sample_rate,
                        dev_rate,
                        dev_ch,
                        1.0,
                        1.0,
                        false,
                        &mut 0.0,
                        &mut 0.0,
                        &mut 0.0,
                        &mut out_buf,
                        &mut writer,
                        &progress,
                        &stop,
                    );
                }
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
            }
            continue;
        };

        if frame.paused {
            fade.fade_out();
            continue;
        }
        fade.fade_in();

        let offset = clock_offset_us.load(Ordering::Acquire);
        let cal = calibration_us.load(Ordering::Acquire);
        let target_local_us = frame
            .play_at_master_us
            .saturating_add(offset)
            .saturating_add(cal);

        let now_us = monotonic_us();
        let queued_frames = progress
            .pushed_samples()
            .saturating_sub(progress.played_samples())
            / (dev_ch as u64);
        let queued_us = (queued_frames.saturating_mul(1_000_000) / u64::from(dev_rate)) as i64;
        let scheduled_local_us = now_us.saturating_add(queued_us);
        let error_us = target_local_us - scheduled_local_us;

        drift_out.store(error_us, Ordering::Relaxed);

        // 严重迟到（Wi-Fi 抖动积压 / 卡顿恢复）：直接跳过过期帧追上时间轴。
        if error_us < -HARD_SYNC_THRESHOLD_US {
            catchups_out.fetch_add(1, Ordering::Relaxed);
            smoothed_err_us = 0.0;
            integral_err = 0.0;
            continue;
        }

        // 明显提前（刚起播或刚 seek 完）：补准确时长的静音再起播。
        if error_us > HARD_SYNC_THRESHOLD_US {
            let pad_us = (error_us as u64).min(600_000);
            push_silence_us(
                &mut writer,
                &progress,
                &stop,
                &mut silence_buf,
                dev_rate,
                dev_ch,
                pad_us,
            );
            smoothed_err_us = 0.0;
            integral_err = 0.0;
        }

        // 稳态 PI 控制器：error_us > 0 表示本地偏快（放得早了），需稍微放慢（ratio < 1.0）；
        // error_us < 0 表示本地偏慢，需稍微加快（ratio > 1.0）。
        smoothed_err_us = smoothed_err_us * 0.85 + (error_us as f64) * 0.15;
        integral_err = (integral_err + smoothed_err_us * 0.000_002).clamp(-0.002, 0.002);
        let adjust =
            (-(smoothed_err_us * 0.000_06) - integral_err).clamp(-MAX_RATE_ADJUST, MAX_RATE_ADJUST);
        let rate_ratio = 1.0 + adjust;
        ppm_out.store((adjust * 1_000_000.0).round() as i32, Ordering::Relaxed);

        let gain = f32::from_bits(gain_bits.load(Ordering::Acquire)).clamp(0.0, 2.0);
        let is_muted = muted.load(Ordering::Acquire);

        resample_and_push_block(
            &frame.samples,
            frame.channels,
            frame.sample_rate,
            dev_rate,
            dev_ch,
            rate_ratio,
            gain,
            is_muted,
            &mut frac_pos,
            &mut prev_l,
            &mut prev_r,
            &mut out_buf,
            &mut writer,
            &progress,
            &stop,
        );
    }
}

fn push_silence_us(
    writer: &mut RingSourceWriter<f32>,
    progress: &RingProgress,
    stop: &AtomicBool,
    silence_buf: &mut [f32],
    dev_rate: u32,
    dev_ch: usize,
    duration_us: u64,
) {
    let mut remaining_samples =
        ((duration_us.saturating_mul(u64::from(dev_rate)) / 1_000_000) as usize) * dev_ch;
    while remaining_samples > 0 && !stop.load(Ordering::Relaxed) {
        let take = remaining_samples.min(silence_buf.len());
        let written = writer.push_blocking(&silence_buf[..take], stop);
        progress.add_pushed(written as u64);
        remaining_samples = remaining_samples.saturating_sub(take);
    }
}

/// 带分数倍速线性插值的轻量重采样器（同时把单声道扩展成双声道镜像输出）。
#[allow(clippy::too_many_arguments)]
fn resample_and_push_block(
    samples: &[f32],
    in_channels: u16,
    in_rate: u32,
    out_rate: u32,
    out_channels: usize,
    rate_ratio: f64,
    gain: f32,
    muted: bool,
    frac_pos: &mut f64,
    prev_l: &mut f32,
    prev_r: &mut f32,
    out_buf: &mut Vec<f32>,
    writer: &mut RingSourceWriter<f32>,
    progress: &RingProgress,
    stop: &AtomicBool,
) {
    let in_ch = usize::from(in_channels.max(1));
    let in_frames = samples.len() / in_ch;
    if in_frames == 0 {
        return;
    }

    let step = (f64::from(in_rate.max(8_000)) / f64::from(out_rate.max(8_000))) * rate_ratio;
    out_buf.clear();
    let est_frames = ((in_frames as f64) / step).ceil() as usize + 4;
    out_buf.reserve(est_frames * out_channels);

    let effective_gain = if muted { 0.0 } else { gain };

    let read_lr = |idx: isize| -> (f32, f32) {
        if idx < 0 {
            return (*prev_l, *prev_r);
        }
        let u = (idx as usize).min(in_frames - 1);
        let base = u * in_ch;
        let l = samples[base];
        let r = if in_ch >= 2 { samples[base + 1] } else { l };
        (l, r)
    };

    let mut pos = *frac_pos;
    let limit = in_frames as f64;
    while pos < limit {
        let idx0 = pos.floor() as isize;
        let frac = (pos - (idx0 as f64)) as f32;
        let (l0, r0) = read_lr(idx0 - 1);
        let (l1, r1) = read_lr(idx0);
        let l = (l0 + (l1 - l0) * frac) * effective_gain;
        let r = (r0 + (r1 - r0) * frac) * effective_gain;
        if out_channels >= 2 {
            out_buf.push(l);
            out_buf.push(r);
            for _ in 2..out_channels {
                out_buf.push((l + r) * 0.5);
            }
        } else {
            out_buf.push((l + r) * 0.5);
        }
        pos += step;
    }

    let (last_l, last_r) = read_lr((in_frames as isize) - 1);
    *prev_l = last_l;
    *prev_r = last_r;
    *frac_pos = pos - limit;

    if !out_buf.is_empty() {
        let written = writer.push_blocking(out_buf, stop);
        progress.add_pushed(written as u64);
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use crate::test_support::NullOutputFactory;

    #[test]
    fn sync_sink_starts_pushes_and_stops_cleanly() {
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 48_000,
            channels: 2,
        }));
        let mut sink =
            SyncAudioSink::start_with_factory(48_000, 0, 0, 1.0, false, factory).unwrap();
        let now = monotonic_us();
        for i in 0..5u32 {
            sink.push_frame(SyncPcmFrame {
                seq: i,
                play_at_master_us: now + 60_000 + i64::from(i) * 10_000,
                sample_rate: 48_000,
                channels: 1,
                flush: false,
                paused: false,
                samples: vec![0.25; 480],
            });
        }
        std::thread::sleep(Duration::from_millis(60));
        let stats = sink.stats();
        assert!(stats.rate_ppm.abs() <= 4_000);
        sink.stop();
    }
}
