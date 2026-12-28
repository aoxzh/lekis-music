//! 多设备空间声场的从设备同步音频输出端（SyncAudioSink）。
//!
//! 负责把主控端推送过来的带时间戳 PCM 帧精准对齐到本机声卡时钟：
//! - **起播 / 跳转 / 断流恢复**（`Acquiring` 状态）：首次锁相时按主机目标播放时刻精准补静音
//!   或跳过过期旧包，搭配 20 ms [`crate::dsp::FadeRamp`] 消除爆音；
//! - **稳态运行**（`Locked` 状态）：结合 [`RingProgress::playout_origin_us`] 消除声卡大块回调
//!   （尤其是 Android AAudio deep-buffer 40–80 ms 突发拉取）造成的锯齿抖动，用温和的 PI
//!   控制器微调播放速率（`±0.5%` 以内，人耳不可察觉音高变化）做线性插值重采样；
//! - **硬重同步保护**：只有在持续多帧（`>= 160 ms`）偏离超过 `120 ms` 时才淡出清空并重新锁相，
//!   普通局域网 Wi-Fi 抖动全部由大环形缓冲和平滑微速吸收，彻底杜绝"一卡一卡"的断续感。

use crate::decode::PcmFormat;
use crate::dsp::FadeControl;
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

/// 稳态下触发硬重同步的偏差阈值（微秒）：120 ms，远大于单次声卡回调块或 Wi-Fi 抖动。
const HARD_SYNC_THRESHOLD_US: i64 = 120_000;
/// 连续超过硬同步阈值多少帧（约 160 ms @ 20ms/帧）后才执行淡出重锁。
const HARD_SYNC_STREAK_REQUIRED: u32 = 8;
/// 稳态微调速率上限（`±0.005` = ±5000 ppm，远低于人耳音高辨识阈）。
const MAX_RATE_ADJUST: f64 = 0.005;
/// 稳态 PI 死区（微秒）：偏差在 ±1.5 ms 内只维持积分项，不做比例抖动。
const PI_DEADBAND_US: f64 = 1_500.0;
/// 本机环形缓冲时长（毫秒，需充裕覆盖主机预读缓冲 + Wi-Fi 突发抖动）。
const SINK_BUFFER_MS: u64 = 1_200;
/// 帧通道最大容量（约 2.56 秒 @ 20ms/包，防止短时 Wi-Fi 突发丢包）。
const FRAME_QUEUE_CAP: usize = 128;
/// 周期诊断日志间隔。
const TELEMETRY_INTERVAL: Duration = Duration::from_secs(5);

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
    /// 触发硬追赶/丢旧帧或重锁次数。
    pub catchups: u64,
    /// 声卡欠载次数。
    pub underruns: u64,
    /// 累计收到的 PCM 帧数。
    pub rx_frames: u64,
    /// 因输入队列满被丢弃的帧数。
    pub dropped_frames: u64,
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
    rx_frames: Arc<AtomicU64>,
    dropped_frames: Arc<AtomicU64>,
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
            * usize::try_from(SINK_BUFFER_MS).unwrap_or(1_200)
            / 1_000)
            .max(usize::from(planned.channels.max(1)) * 1_024);

        let (writer, source, progress, fade) =
            ring_buffer_faded(cap, planned.channels, planned.sample_rate);

        let mut output = factory.create();
        let actual = output.start(None, planned, OutputMode::Shared, Box::new(source))?;

        let stop = Arc::new(AtomicBool::new(false));
        let clock_offset_us = Arc::new(AtomicI64::new(initial_clock_offset_us));
        let calibration_us = Arc::new(AtomicI64::new(i64::from(calibration_ms) * 1_000));
        let gain_bits = Arc::new(AtomicU32::new(sanitize_gain(gain).to_bits()));
        let muted_atom = Arc::new(AtomicBool::new(muted));
        let drift_us = Arc::new(AtomicI64::new(0));
        let rate_ppm = Arc::new(AtomicI32::new(0));
        let catchups = Arc::new(AtomicU64::new(0));
        let rx_frames = Arc::new(AtomicU64::new(0));
        let dropped_frames = Arc::new(AtomicU64::new(0));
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
        let t_rx_frames = rx_frames.clone();
        let t_dropped = dropped_frames.clone();
        let t_progress = progress.clone();

        tracing::info!(
            target: "playback::sync",
            requested_rate = requested.sample_rate,
            device_rate = actual.sample_rate,
            device_channels = actual.channels,
            buffer_ms = SINK_BUFFER_MS,
            initial_clock_offset_us,
            calibration_ms,
            "sync audio sink started"
        );

        let join = std::thread::Builder::new()
            .name("lekis-spatial-sink".to_string())
            .spawn(move || {
                feeder_loop(
                    rx,
                    writer,
                    t_progress,
                    actual,
                    t_stop,
                    t_fade,
                    t_clock,
                    t_cal,
                    t_gain,
                    t_muted,
                    t_drift,
                    t_ppm,
                    t_catchups,
                    t_rx_frames,
                    t_dropped,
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
            rx_frames,
            dropped_frames,
            progress,
            join: Some(join),
        })
    }

    /// 推入一帧带主控时间戳的 PCM。通道满时非阻塞丢弃并计数，避免卡住网络读循环。
    pub fn push_frame(&self, frame: SyncPcmFrame) {
        self.rx_frames.fetch_add(1, Ordering::Relaxed);
        if self.tx.try_send(SinkCmd::Frame(frame)).is_err() {
            self.dropped_frames.fetch_add(1, Ordering::Relaxed);
        }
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
            .store(sanitize_gain(gain).to_bits(), Ordering::Release);
        self.muted.store(muted, Ordering::Release);
    }

    /// 读取当前同步统计。
    pub fn stats(&self) -> SyncSinkStats {
        SyncSinkStats {
            drift_us: self.drift_us.load(Ordering::Relaxed),
            rate_ppm: self.rate_ppm.load(Ordering::Relaxed),
            catchups: self.catchups.load(Ordering::Relaxed),
            underruns: self.progress.underruns(),
            rx_frames: self.rx_frames.load(Ordering::Relaxed),
            dropped_frames: self.dropped_frames.load(Ordering::Relaxed),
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

struct SyncState {
    /// 是否已完成首次时间轴锁相；未锁相时首帧会精准补静音对齐，锁相后仅靠 PI 平滑微调。
    locked: bool,
    /// 平滑后的「第 0 号样本播放时刻」（微秒），消除声卡大块回调的锯齿。
    origin_ema_us: Option<f64>,
    /// 线性插值相位与上一个边界样本，保证跨帧重采样平滑无毛刺。
    frac_pos: f64,
    prev_l: f32,
    prev_r: f32,
    /// PI 漂移控制器状态。
    smoothed_err_us: f64,
    integral_err: f64,
    /// 连续超过硬重同步阈值的帧计数。
    hard_err_streak: u32,
    /// 最近观测到的声卡欠载计数（用于识别真正耗空缓冲的断流事件）。
    last_underruns: u64,
}

impl SyncState {
    fn new(underruns: u64) -> Self {
        Self {
            locked: false,
            origin_ema_us: None,
            frac_pos: 0.0,
            prev_l: 0.0,
            prev_r: 0.0,
            smoothed_err_us: 0.0,
            integral_err: 0.0,
            hard_err_streak: 0,
            last_underruns: underruns,
        }
    }

    fn reset_sync(&mut self, underruns: u64) {
        self.locked = false;
        self.origin_ema_us = None;
        self.frac_pos = 0.0;
        self.prev_l = 0.0;
        self.prev_r = 0.0;
        self.smoothed_err_us = 0.0;
        self.integral_err = 0.0;
        self.hard_err_streak = 0;
        self.last_underruns = underruns;
    }
}

/// 刷新环形缓冲并同步重置样本计数器，避免 `pushed - played` 残留幽灵偏移。
fn flush_sink(
    pending_frames: &mut VecDeque<SyncPcmFrame>,
    progress: &RingProgress,
    stop: &AtomicBool,
    state: &mut SyncState,
) {
    pending_frames.clear();
    let seq = progress.request_flush();
    progress.wait_flush_ack(seq, stop, Duration::from_millis(250));
    progress.reset_samples();
    state.reset_sync(progress.underruns());
}

#[allow(clippy::too_many_arguments)]
fn play_tone_cmd(
    samples: &[f32],
    sample_rate: u32,
    channels: u16,
    play_at_master_us: Option<i64>,
    dev_rate: u32,
    dev_ch: usize,
    clock_offset_us: &AtomicI64,
    calibration_us: &AtomicI64,
    fade: &FadeControl,
    out_buf: &mut Vec<f32>,
    silence_buf: &mut [f32],
    writer: &mut RingSourceWriter<f32>,
    progress: &RingProgress,
    stop: &AtomicBool,
) {
    if let Some(target_master) = play_at_master_us {
        let offset = clock_offset_us.load(Ordering::Acquire);
        let cal = calibration_us.load(Ordering::Acquire);
        let target_local = target_master.saturating_add(offset).saturating_add(cal);
        let scheduled_local = estimate_scheduled_local_us(
            monotonic_us(),
            writer.occupied_len(),
            progress,
            dev_rate,
            dev_ch,
            None,
        );
        let wait_us = target_local - scheduled_local;
        if wait_us > 2_000 && wait_us < 1_500_000 {
            push_silence_us(
                writer,
                progress,
                stop,
                silence_buf,
                dev_rate,
                dev_ch,
                wait_us as u64,
            );
        }
    }
    fade.fade_in();
    resample_and_push_block(
        samples,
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
        out_buf,
        writer,
        progress,
        stop,
    );
}

/// 估算下一批即将写入环形缓冲的样本将在本机何时离开缓冲进入声卡（单调微秒）。
fn estimate_scheduled_local_us(
    now_us: i64,
    occupied_samples: usize,
    progress: &RingProgress,
    dev_rate: u32,
    dev_ch: usize,
    origin_ema_us: Option<f64>,
) -> i64 {
    if let Some(origin) = origin_ema_us {
        let pushed_frames = progress.pushed_samples() / (dev_ch as u64);
        let pushed_us = (pushed_frames.saturating_mul(1_000_000) / u64::from(dev_rate)) as i64;
        return (origin.round() as i64).saturating_add(pushed_us);
    }
    let queued_frames = (occupied_samples / dev_ch) as u64;
    let queued_us = (queued_frames.saturating_mul(1_000_000) / u64::from(dev_rate)) as i64;
    now_us.saturating_add(queued_us)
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
    rx_frames_in: Arc<AtomicU64>,
    dropped_in: Arc<AtomicU64>,
) {
    let dev_rate = device_format.sample_rate.max(8_000);
    let dev_ch = usize::from(device_format.channels.max(1));
    let mut out_buf: Vec<f32> = Vec::with_capacity(dev_ch * 4_096);
    let mut silence_buf: Vec<f32> = vec![0.0; dev_ch * 512];
    let mut pending_frames: VecDeque<SyncPcmFrame> = VecDeque::with_capacity(64);
    let mut state = SyncState::new(progress.underruns());
    let mut last_log = Instant::now();

    while !stop.load(Ordering::Relaxed) {
        // 先排空通道中所有到达的命令，统一处理 flush，避免停滞后漏掉 flush 标志。
        loop {
            match rx.try_recv() {
                Ok(SinkCmd::Stop) => return,
                Ok(SinkCmd::Frame(frame)) => {
                    if frame.flush {
                        flush_sink(&mut pending_frames, &progress, &stop, &mut state);
                    }
                    pending_frames.push_back(frame);
                }
                Ok(SinkCmd::Tone {
                    samples,
                    sample_rate,
                    channels,
                    play_at_master_us,
                }) => {
                    play_tone_cmd(
                        &samples,
                        sample_rate,
                        channels,
                        play_at_master_us,
                        dev_rate,
                        dev_ch,
                        &clock_offset_us,
                        &calibration_us,
                        &fade,
                        &mut out_buf,
                        &mut silence_buf,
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
            // 等待下一帧，同时避免忙等；收到带 flush 的帧同样立即清缓冲。
            match rx.recv_timeout(Duration::from_millis(10)) {
                Ok(SinkCmd::Stop) | Err(mpsc::RecvTimeoutError::Disconnected) => return,
                Ok(SinkCmd::Frame(f)) => {
                    if f.flush {
                        flush_sink(&mut pending_frames, &progress, &stop, &mut state);
                    }
                    pending_frames.push_back(f);
                }
                Ok(SinkCmd::Tone {
                    samples,
                    sample_rate,
                    channels,
                    play_at_master_us,
                }) => {
                    play_tone_cmd(
                        &samples,
                        sample_rate,
                        channels,
                        play_at_master_us,
                        dev_rate,
                        dev_ch,
                        &clock_offset_us,
                        &calibration_us,
                        &fade,
                        &mut out_buf,
                        &mut silence_buf,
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
            state.reset_sync(progress.underruns());
            continue;
        }
        if frame.samples.is_empty() {
            continue;
        }

        // 若稳态期间真的发生了声卡欠载且缓冲已空，说明网络出现长断流，回退到重新锁相。
        let cur_underruns = progress.underruns();
        if state.locked && cur_underruns != state.last_underruns {
            state.last_underruns = cur_underruns;
            if writer.occupied_len() == 0 {
                tracing::warn!(
                    target: "playback::sync",
                    underruns = cur_underruns,
                    "sink buffer drained (underrun), re-acquiring sync"
                );
                progress.reset_samples();
                state.reset_sync(cur_underruns);
            }
        }

        // 用无锯齿的声卡满帧回调原点更新平滑 `origin_ema_us`。
        if let Some(raw_origin) = progress.playout_origin_us() {
            let raw_f = raw_origin as f64;
            state.origin_ema_us = Some(match state.origin_ema_us {
                Some(prev) if (raw_f - prev).abs() < 80_000.0 => prev * 0.92 + raw_f * 0.08,
                _ => raw_f,
            });
        }

        let offset = clock_offset_us.load(Ordering::Acquire);
        let cal = calibration_us.load(Ordering::Acquire);
        let target_local_us = frame
            .play_at_master_us
            .saturating_add(offset)
            .saturating_add(cal);

        let now_us = monotonic_us();
        let occupied = writer.occupied_len();
        let scheduled_local_us = estimate_scheduled_local_us(
            now_us,
            occupied,
            &progress,
            dev_rate,
            dev_ch,
            state.origin_ema_us,
        );
        let error_us = target_local_us - scheduled_local_us;
        drift_out.store(error_us, Ordering::Relaxed);

        let rate_ratio = if !state.locked {
            // 首次锁相（起播 / seek / 恢复 / 欠载恢复）：
            // 1) 已经过期的陈旧帧直接丢掉，等追上主机时间轴的新鲜帧；
            if error_us < -40_000 {
                catchups_out.fetch_add(1, Ordering::Relaxed);
                continue;
            }
            // 2) 首帧比播放时刻提前到达：补精准时长的静音后再起播；
            if error_us > 10_000 {
                let pad_us = (error_us as u64).min(800_000);
                push_silence_us(
                    &mut writer,
                    &progress,
                    &stop,
                    &mut silence_buf,
                    dev_rate,
                    dev_ch,
                    pad_us,
                );
            }
            state.locked = true;
            state.smoothed_err_us = 0.0;
            state.integral_err = 0.0;
            state.hard_err_streak = 0;
            state.last_underruns = progress.underruns();
            fade.fade_in();
            ppm_out.store(0, Ordering::Relaxed);
            tracing::info!(
                target: "playback::sync",
                seq = frame.seq,
                initial_error_ms = error_us / 1_000,
                queued_ms = ((writer.occupied_len() / dev_ch) as u64 * 1_000) / u64::from(dev_rate),
                "spatial sink locked to master timeline"
            );
            1.0
        } else {
            // 稳态：只有持续多帧偏离超过 120 ms 才做平滑淡出重锁；普通 Wi-Fi 抖动全部平滑吸收。
            if error_us.abs() > HARD_SYNC_THRESHOLD_US {
                state.hard_err_streak = state.hard_err_streak.saturating_add(1);
                if state.hard_err_streak >= HARD_SYNC_STREAK_REQUIRED {
                    tracing::warn!(
                        target: "playback::sync",
                        error_ms = error_us / 1_000,
                        streak = state.hard_err_streak,
                        "sustained drift exceeded threshold, performing clean resync"
                    );
                    catchups_out.fetch_add(1, Ordering::Relaxed);
                    fade.fade_out();
                    flush_sink(&mut pending_frames, &progress, &stop, &mut state);
                    // 若是严重提前，把当前帧放回让它在 Acquiring 分支精准补静音；若严重落后直接跳过。
                    if error_us > 0 {
                        pending_frames.push_front(frame);
                    }
                    continue;
                }
            } else {
                state.hard_err_streak = 0;
            }

            // 温和 PI 控制器：
            // error_us > 0 表示本地偏快（放得早了），需稍微放慢（ratio < 1.0，输出更多样本）；
            // error_us < 0 表示本地偏慢，需稍微加快（ratio > 1.0，输出更少样本）。
            state.smoothed_err_us = state.smoothed_err_us * 0.92 + (error_us as f64) * 0.08;
            let eff_err = if state.smoothed_err_us.abs() <= PI_DEADBAND_US {
                0.0
            } else {
                state.smoothed_err_us - state.smoothed_err_us.signum() * PI_DEADBAND_US
            };
            // kp = 1.2e-7 => 20 ms 误差对应 2400 ppm，40 ms 误差对应 ~4800 ppm；
            // ki = 3e-10/帧 => 平滑补偿两台设备 ±2000 ppm 以内的硬件晶振差。
            state.integral_err =
                (state.integral_err + state.smoothed_err_us * 3.0e-10).clamp(-0.002, 0.002);
            let adjust =
                (-(eff_err * 1.2e-7) - state.integral_err).clamp(-MAX_RATE_ADJUST, MAX_RATE_ADJUST);
            ppm_out.store((adjust * 1_000_000.0).round() as i32, Ordering::Relaxed);
            fade.fade_in();
            1.0 + adjust
        };

        let gain = sanitize_gain(f32::from_bits(gain_bits.load(Ordering::Acquire)));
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
            &mut state.frac_pos,
            &mut state.prev_l,
            &mut state.prev_r,
            &mut out_buf,
            &mut writer,
            &progress,
            &stop,
        );

        if last_log.elapsed() >= TELEMETRY_INTERVAL {
            last_log = Instant::now();
            let queued_ms = ((writer.occupied_len() / dev_ch) as u64 * 1_000) / u64::from(dev_rate);
            tracing::info!(
                target: "playback::sync",
                drift_ms = error_us / 1_000,
                smooth_ms = (state.smoothed_err_us / 1_000.0).round() as i64,
                rate_ppm = ppm_out.load(Ordering::Relaxed),
                queued_ms,
                pending_pkts = pending_frames.len(),
                catchups = catchups_out.load(Ordering::Relaxed),
                underruns = progress.underruns(),
                rx_frames = rx_frames_in.load(Ordering::Relaxed),
                dropped = dropped_in.load(Ordering::Relaxed),
                "spatial sink telemetry"
            );
        }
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

#[inline]
fn sanitize_gain(gain: f32) -> f32 {
    if gain.is_finite() {
        gain.clamp(0.0, 2.0)
    } else {
        0.0
    }
}

#[inline]
fn finite_or_zero(sample: f32) -> f32 {
    if sample.is_finite() {
        sample
    } else {
        0.0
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

    let effective_gain = if muted { 0.0 } else { sanitize_gain(gain) };
    let safe_prev_l = finite_or_zero(*prev_l);
    let safe_prev_r = finite_or_zero(*prev_r);

    let read_lr = |idx: isize| -> (f32, f32) {
        if idx < 0 {
            return (safe_prev_l, safe_prev_r);
        }
        let u = (idx as usize).min(in_frames - 1);
        let base = u * in_ch;
        let l = finite_or_zero(samples[base]);
        let r = if in_ch >= 2 {
            finite_or_zero(samples[base + 1])
        } else {
            l
        };
        (l, r)
    };

    let mut pos = *frac_pos;
    let limit = in_frames as f64;
    while pos < limit {
        let idx0 = pos.floor() as isize;
        let frac = (pos - (idx0 as f64)) as f32;
        let (l0, r0) = read_lr(idx0 - 1);
        let (l1, r1) = read_lr(idx0);
        let l = finite_or_zero((l0 + (l1 - l0) * frac) * effective_gain);
        let r = finite_or_zero((r0 + (r1 - r0) * frac) * effective_gain);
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
    use crate::output::SampleSource;
    use crate::test_support::NullOutputFactory;

    /// 模拟 Android AAudio deep-buffer：每次回调大块拉取 80 ms（3840 帧），验证同步器不触发硬追赶或卡顿。
    struct BurstyOutputFactory {
        format: PcmFormat,
        burst_ms: u64,
    }

    struct BurstyOutput {
        format: PcmFormat,
        burst_ms: u64,
        stop: Arc<AtomicBool>,
        join: Option<JoinHandle<()>>,
    }

    impl OutputFactory for BurstyOutputFactory {
        fn plan_format(
            &self,
            _device_id: Option<&str>,
            _requested: PcmFormat,
        ) -> Result<PcmFormat> {
            Ok(self.format)
        }

        fn create(&self) -> Box<dyn AudioOutput> {
            Box::new(BurstyOutput {
                format: self.format,
                burst_ms: self.burst_ms,
                stop: Arc::new(AtomicBool::new(false)),
                join: None,
            })
        }
    }

    impl AudioOutput for BurstyOutput {
        fn devices(&self) -> Result<Vec<crate::output::OutputDevice>> {
            Ok(Vec::new())
        }

        fn start(
            &mut self,
            _device_id: Option<&str>,
            _format: PcmFormat,
            _mode: OutputMode,
            mut source: Box<dyn SampleSource>,
        ) -> Result<PcmFormat> {
            let stop = self.stop.clone();
            let period = Duration::from_millis(self.burst_ms);
            let samples_per_burst = (self.format.sample_rate as usize)
                * usize::from(self.format.channels)
                * (self.burst_ms as usize)
                / 1_000;
            self.join = Some(std::thread::spawn(move || {
                let mut buf = vec![0.0f32; samples_per_burst];
                let mut next_tick = std::time::Instant::now();
                while !stop.load(Ordering::Relaxed) {
                    source.fill(&mut buf);
                    next_tick += period;
                    let now = std::time::Instant::now();
                    if let Some(remaining) = next_tick.checked_duration_since(now) {
                        std::thread::sleep(remaining);
                    } else {
                        next_tick = now;
                    }
                }
            }));
            Ok(self.format)
        }

        fn pause(&mut self) -> Result<()> {
            Ok(())
        }
        fn resume(&mut self) -> Result<()> {
            Ok(())
        }

        fn stop(&mut self) -> Result<()> {
            self.stop.store(true, Ordering::Release);
            if let Some(j) = self.join.take() {
                let _ = j.join();
            }
            Ok(())
        }
    }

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
                play_at_master_us: now + 260_000 + i64::from(i) * 20_000,
                sample_rate: 48_000,
                channels: 1,
                flush: i == 0,
                paused: false,
                samples: vec![0.25; 960],
            });
        }
        std::thread::sleep(Duration::from_millis(80));
        let stats = sink.stats();
        assert!(stats.rate_ppm.abs() <= 5_000);
        assert_eq!(stats.catchups, 0);
        assert_eq!(stats.dropped_frames, 0);
        sink.stop();
    }

    #[test]
    fn sync_sink_does_not_stutter_with_80ms_bursty_callbacks_and_flush() {
        let factory = Arc::new(BurstyOutputFactory {
            format: PcmFormat {
                sample_rate: 48_000,
                channels: 2,
            },
            burst_ms: 80,
        });
        let mut sink =
            SyncAudioSink::start_with_factory(48_000, 0, 0, 1.0, false, factory).unwrap();

        // 模拟 360 ms 连续 20 ms 帧流，中途触发一次 flush（模拟暂停恢复 / seek）。
        // 使用充足提前量（550 ms，低于 800 ms 静音补齐上限）与非阻塞快推，确保高负载 CI 虚拟机上 sleep 抖动不会把测试自身喂过期。
        let mut base = monotonic_us() + 550_000;
        for i in 0..12u32 {
            sink.push_frame(SyncPcmFrame {
                seq: i,
                play_at_master_us: base + i64::from(i) * 20_000,
                sample_rate: 48_000,
                channels: 1,
                flush: i == 0,
                paused: false,
                samples: vec![0.2; 960],
            });
            std::thread::sleep(Duration::from_millis(8));
        }
        // 让 80 ms 大块回调至少触发 2 轮，验证稳态不会误触发硬重同步。
        std::thread::sleep(Duration::from_millis(180));
        // 中途 seek flush：旧进度必须被干净清零，后续帧不得被误判迟到而丢弃。
        base = monotonic_us() + 550_000;
        for i in 0..10u32 {
            sink.push_frame(SyncPcmFrame {
                seq: 100 + i,
                play_at_master_us: base + i64::from(i) * 20_000,
                sample_rate: 48_000,
                channels: 1,
                flush: i == 0,
                paused: false,
                samples: vec![0.3; 960],
            });
            std::thread::sleep(Duration::from_millis(8));
        }
        std::thread::sleep(Duration::from_millis(180));

        let stats = sink.stats();
        assert_eq!(
            stats.catchups, 0,
            "80ms bursty callbacks + flush should not trigger catchups: {stats:?}"
        );
        assert_eq!(stats.dropped_frames, 0);
        assert!(
            stats.rate_ppm.abs() <= 5_000,
            "PI rate should stay bounded within ±5000 ppm, got {} ppm",
            stats.rate_ppm
        );
        sink.stop();
    }

    #[test]
    fn non_finite_gain_and_samples_are_sanitized() {
        assert_eq!(sanitize_gain(f32::NAN), 0.0);
        assert_eq!(sanitize_gain(f32::INFINITY), 0.0);
        assert_eq!(sanitize_gain(3.0), 2.0);

        let (mut writer, mut source, progress) = crate::output::ring_source::ring_buffer(1024, 2);
        let stop = AtomicBool::new(false);
        let mut frac = 0.0;
        let mut prev_l = f32::NAN;
        let mut prev_r = f32::INFINITY;
        let mut out_buf = Vec::new();
        resample_and_push_block(
            &[f32::NAN, 0.5, f32::INFINITY, -0.5],
            2,
            48_000,
            48_000,
            2,
            1.0,
            f32::NAN,
            false,
            &mut frac,
            &mut prev_l,
            &mut prev_r,
            &mut out_buf,
            &mut writer,
            &progress,
            &stop,
        );
        assert!(out_buf.iter().all(|s| s.is_finite()));
        assert!(prev_l.is_finite() && prev_r.is_finite());
        let mut drained = vec![0.0f32; out_buf.len()];
        source.fill(&mut drained);
        assert!(drained.iter().all(|s| s.is_finite()));
    }
}
