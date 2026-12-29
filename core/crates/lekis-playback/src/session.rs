//! 播放会话：把「解码线程 + 无锁环形缓冲 + 输出后端」拼成一条连续播放链路。
//!
//! 一条会话可以播多首（PLY-01 无缝播放）：下一首在当前曲目 EOF 之前预装好，
//! EOF 时直接在同一个环形缓冲里接着写，输出流不重建、不插入静音。
//!
//! ```text
//! 共享模式                                          实时回调（cpal）
//! Decoder ──► 增益/限幅 ──► 格式转换 ──► RingSourceWriter<f32> ──► RingSource<f32> ──► 设备
//!             （ReplayGain × 音量，只乘一次）              （20 ms 淡入淡出包络）
//!
//! 比特完美（PLY-05，Windows WASAPI 独占）           WASAPI 音频线程
//! Decoder ──► decode_next_native ──► RingSourceWriter<i32> ──► RingSource<i32> ──► 设备
//!             （左对齐 i32，无增益/无重采样）                    （只做字节打包，无淡入淡出）
//! ```
//!
//! 淡入淡出只在共享链路的输出回调里做：播放 / 恢复时从静音淡入，暂停 / seek /
//! 手动切歌前淡出。自然无缝拼接**不插入**淡入淡出，拼接点的样本保持逐样本精确。
//! 比特完美独占链路完全跳过这一步，否则样本位模式就不再是"位完美"了。
//!
//! 独占 / 比特完美链路支持**同格式样本级无缝拼接**（PLY-01 / PLY-05）：下一首的采样率、
//! 位深与声道布局与当前独占流完全一致时，解码线程直接在同一条 `i32` 环形缓冲中无缝接续；
//! 格式变化（例如 44.1 kHz / 16-bit → 96 kHz / 24-bit）时自然结束并由引擎重建独占流。
//! 当开启 DoP（DSD over PCM，0x05/0xFA 标记）且独占比特完美协商成功时，DSD 曲目按容器速率
//! 直出 24-bit DoP 帧；任何回退到共享模式的情况都保证使用安全 PCM 抽取，绝不泄漏 DoP 噪声。
//!
//! 线程模型：
//! - 解码在专用 `std::thread` 上跑（`open_decoder` 需要 `Handle::block_on`，不能待在 tokio worker 上）；
//! - 实时回调只从环形缓冲里 `pop_slice`，不分配、不加锁、不做 IO、不打日志；
//! - 引擎（tokio 任务）只读 [`RingProgress`] 里的原子量来算播放位置。
//!
//! 采样率转换（PLY-07）在**解码线程**上做（[`crate::resample::FormatConverter`]），
//! 所以环形缓冲里的样本已经是设备格式。这也是为什么会话要同时记住两个格式：
//! **内容格式**决定时间轴（时长、seek 目标都是内容时间），**设备格式**决定
//! 每毫秒多少样本（进度条按它换算）。
//!
//! 播放位置由「已播放样本数 ÷ 每毫秒样本数」算出，再加上 seek 后的基准位置 —— 所以进度条
//! 跟的是真正从缓冲里被设备取走的样本，而不是解码线程解到哪儿了（解码总是领先几百毫秒）。

use crate::crossfade::{CrossfadeControl, CrossfadeMixer, LoudnessDetector};
use crate::decode::{open_decoder, Decoder, NativeSampleFormat, PcmFormat};
use crate::dsp::{
    apply_balance, db_to_linear, CrossfeedProcessor, DspFxControl, DspNode, FadeControl,
    LookAheadLimiter, VocalAttenuator, DEFAULT_FADE_MS,
};
use crate::eq::{EqControl, ParametricEq};
use crate::gapless::{AudibleTrack, TrackSignalMeta, TrackTimeline};
use crate::meter::{AudioLevelMeter, NativeMeterMode, SpectrumTap};
use crate::output::bitperfect::{choose_decode_path, DecodePath, NativePlan};
use crate::output::ring_source::{
    ring_buffer_faded, ring_buffer_of, RingProgress, RingSourceWriter,
};
use crate::output::{AudioOutput, CpalOutput, OutputMode};
use crate::resample::FormatConverter;
use crate::signal_path::SessionSignalInfo;
use crate::spatial::AudioTap;
use crate::tempo::{TempoControl, TempoProcessor};
use crate::MediaSource;
use lekis_types::{AudioProps, LekisError, Result, TrackId};
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, Sender, TryRecvError};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::runtime::Handle;
use tokio::sync::oneshot;

/// 会话输出后端的创建方式。
///
/// 生产路径总是 cpal；测试注入一个「空输出」把样本按真实速度拉走并记录下来，
/// 这样不用声卡也能验证无缝拼接的样本序列（PLY-01）。
pub trait OutputFactory: Send + Sync + 'static {
    /// 事先协商设备格式（建环形缓冲之前就要知道）。
    fn plan_format(&self, device_id: Option<&str>, requested: PcmFormat) -> Result<PcmFormat>;

    /// 协商独占 / 比特完美格式。`Ok(None)` 表示本平台或后端没有独占路径。
    ///
    /// 默认实现不支持：测试注入的空输出仍然只走共享链路。
    fn plan_native(
        &self,
        _device_id: Option<&str>,
        _requested: PcmFormat,
        _native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        Ok(None)
    }

    /// 创建输出后端实例。
    fn create(&self) -> Box<dyn AudioOutput>;

    /// 默认后端名称（空闲时用于信号路径展示）。
    fn default_backend_name(&self) -> &'static str {
        "Audio Output"
    }
}

/// 默认输出工厂：cpal（Windows 上是 WASAPI 共享模式，独占请求走 WASAPI 独占）。
#[derive(Debug, Default, Clone, Copy)]
pub struct CpalOutputFactory;

impl OutputFactory for CpalOutputFactory {
    fn plan_format(&self, device_id: Option<&str>, requested: PcmFormat) -> Result<PcmFormat> {
        CpalOutput::new().plan_format(device_id, requested)
    }

    fn plan_native(
        &self,
        device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        CpalOutput::new().plan_native(device_id, requested, native)
    }

    fn create(&self) -> Box<dyn AudioOutput> {
        Box::new(CpalOutput::new())
    }

    fn default_backend_name(&self) -> &'static str {
        CpalOutput::default_backend_name()
    }
}

/// 会话启动选项：支持打开输出流前定位与以暂停态启动，彻底消除恢复播放 / 切设备时的漏声。
#[derive(Debug, Clone, Copy, Default)]
pub struct SessionStartOptions {
    /// `true` 时在解码线程推入任何样本前暂停输出流，确保零漏声。
    pub start_paused: bool,
    /// 若为 `Some(ms)` 且大于 0，则在打开音频输出前先对解码器执行一次定位，从该位置起播。
    pub initial_position_ms: Option<u64>,
}

/// 环形缓冲目标时长（毫秒）。解码线程领先输出这么多，够抵消调度抖动。
const BUFFER_MS: u64 = 300;
/// 开启多设备空间声场时扩大主机环形缓冲（毫秒），给局域网 Wi-Fi 与 Android 音频缓冲留足余量。
const SPATIAL_BUFFER_MS: u64 = 450;
/// 空间声场起播 / seek 首块前在主机侧预填的引导静音（毫秒），避免首包送达从机时已经过期。
const SPATIAL_LEAD_SILENCE_MS: u64 = 240;

/// 解码线程等待缓冲腾地方时的轮询间隔。
const PUMP_INTERVAL: Duration = Duration::from_millis(3);

/// 同步驱逐某曲目预装句柄时解码线程的反馈。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum EvictWorkerOutcome {
    /// 曲目正处于活跃解码或交叉淡变中，需要引擎关闭/重建会话以释放句柄。
    HeldByActive,
    /// 曲目未占用活跃解码器，所有预装及后台预装线程均已同步释放。
    Cleared { evicted: bool },
}

/// [`Session::evict_track_sync`] 的结果。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum EvictSessionOutcome {
    /// 该曲目未在当前会话中打开。
    NotHeld,
    /// 该曲目仅作为预装下一首打开，已同步释放且未打断当前播放。
    ClearedNext,
    /// 该曲目处于活跃/交叉淡变状态（或解码线程繁忙超时），调用方需关闭/重建会话。
    HeldByActive,
}

/// 发给解码线程的命令。
enum WorkerCmd {
    /// 跳转到指定毫秒并清空缓冲里的旧样本。
    Seek(u64),
    /// 预装下一首：解码线程在当前曲目结束前打开解码器，EOF 时直接接着写同一条缓冲。
    ///
    /// `token` 是引擎侧生成的序号；解码线程在真正拼接前会再核对一次，
    /// 避免队列被用户改过之后还播旧歌。
    QueueNext {
        /// 下一首媒体。
        media: Box<MediaSource>,
        /// 预装序号。
        token: u64,
    },
    /// 取消预装（队列被编辑、关闭无缝播放、手动切歌）。
    ClearNext,
    /// 同步检查并释放指定曲目的预装解码器及后台预装线程（Windows 删文件前避免句柄锁定）。
    EvictNext {
        track_id: TrackId,
        ack: Sender<EvictWorkerOutcome>,
    },
    /// 立即结束解码线程。
    Stop,
}

/// 共享追踪集合：记录所有已投递给会话（尚未释放）的预装 / 交叉淡变曲目 ID，
/// 使 `evict_track_sync` 对与当前会话完全无关的曲目零等待返回 `NotHeld`；
/// 同时保存空间声场预填引导静音的样本区间，供 `position_ms()` 扣除避免进度虚快。
#[derive(Default)]
struct TrackedNextTracks {
    pending_cmds: Vec<(u64, TrackId)>,
    worker_held: Vec<TrackId>,
    spatial_silence_spans: VecDeque<(u64, u64)>,
}

impl TrackedNextTracks {
    fn record_spatial_silence(&mut self, start: u64, end: u64) {
        if end > start {
            self.spatial_silence_spans.push_back((start, end));
        }
    }

    fn clear_spatial_silence(&mut self) {
        self.spatial_silence_spans.clear();
    }

    fn consume_spatial_silence_overlap(&mut self, from: u64, to: u64) -> u64 {
        if to <= from || self.spatial_silence_spans.is_empty() {
            return 0;
        }
        while self
            .spatial_silence_spans
            .front()
            .is_some_and(|&(_, end)| end <= from)
        {
            self.spatial_silence_spans.pop_front();
        }
        let mut overlap = 0u64;
        for &(start, end) in &self.spatial_silence_spans {
            if start >= to {
                break;
            }
            let lo = from.max(start);
            let hi = to.min(end);
            if hi > lo {
                overlap = overlap.saturating_add(hi - lo);
            }
        }
        while self
            .spatial_silence_spans
            .front()
            .is_some_and(|&(_, end)| end <= to)
        {
            self.spatial_silence_spans.pop_front();
        }
        overlap
    }

    fn prune_spatial_silence_before(&mut self, sample: u64) {
        while self
            .spatial_silence_spans
            .front()
            .is_some_and(|&(_, end)| end <= sample)
        {
            self.spatial_silence_spans.pop_front();
        }
    }

    fn register_queued(&mut self, token: u64, track_id: TrackId) {
        self.pending_cmds.push((token, track_id));
    }

    fn cancel_queued(&mut self, token: u64) {
        self.pending_cmds.retain(|(t, _)| *t != token);
    }

    fn sync_worker(
        &mut self,
        consumed_token: Option<u64>,
        prepared_id: Option<TrackId>,
        preparing_ids: &[TrackId],
        xfade_next_id: Option<TrackId>,
        xfade_outgoing_id: Option<TrackId>,
    ) {
        if let Some(tok) = consumed_token {
            self.pending_cmds.retain(|(t, _)| *t != tok);
        }
        self.worker_held.clear();
        if let Some(id) = prepared_id {
            self.worker_held.push(id);
        }
        if let Some(id) = xfade_next_id {
            if !self.worker_held.contains(&id) {
                self.worker_held.push(id);
            }
        }
        if let Some(id) = xfade_outgoing_id {
            if !self.worker_held.contains(&id) {
                self.worker_held.push(id);
            }
        }
        for &id in preparing_ids {
            if !self.worker_held.contains(&id) {
                self.worker_held.push(id);
            }
        }
    }

    fn contains(&self, track_id: TrackId) -> bool {
        self.pending_cmds.iter().any(|(_, id)| *id == track_id)
            || self.worker_held.contains(&track_id)
    }
}

/// 解码线程持有的共享句柄。
struct WorkerCtx<T = f32> {
    writer: RingSourceWriter<T>,
    progress: RingProgress,
    stop: Arc<AtomicBool>,
    /// 音量（f32 的位模式，实时线程/解码线程只读）。
    volume: Arc<AtomicU32>,
    /// 解码器已到达流结尾。
    eof: Arc<AtomicBool>,
    /// 曲目边界时间轴（PLY-01）。
    timeline: TrackTimeline,
    /// 已完成的自然拼接次数。
    splices: Arc<AtomicU64>,
    /// 引擎侧的预装序号。
    next_token: Arc<AtomicU64>,
    /// 每次投递 `WorkerCmd::Seek` 时递增，用于打断暂停态下的满缓冲 `push_blocking`。
    seek_epoch: Arc<AtomicU64>,
    /// 解码线程最近处理过的 `seek_epoch`。
    seen_seek_epoch: u64,
    /// 每次投递 `WorkerCmd::EvictNext` 时递增，用于在不丢弃样本的前提下唤醒暂停态满缓冲写入。
    evict_epoch: Arc<AtomicU64>,
    /// 解码线程最近处理过的 `evict_epoch`。
    seen_evict_epoch: u64,
    /// 停机时需要同步 join 对应预装线程的曲目 ID（仅在磁盘删除驱逐时设置）。
    releasing_track: Arc<Mutex<Option<TrackId>>>,
    /// 共享追踪的预装 / 交叉淡变曲目集合。
    tracked_next: Arc<Mutex<TrackedNextTracks>>,
    /// 被 `EvictNext` 唤醒提前中止写入时暂存的未推送尾部样本（恢复后无损补推）。
    pending_pcm: Vec<T>,
    /// `pending_pcm` 中已推送的偏移量。
    pending_pcm_offset: usize,
}

impl<T: Copy> WorkerCtx<T> {
    /// 把样本推入环形缓冲；若暂停态下被 `EvictNext` 唤醒提前返回，把剩余尾部无损暂存到 `pending_pcm`。
    fn push_samples(&mut self, samples: &[T]) {
        if samples.is_empty() {
            return;
        }
        if self.pending_pcm_offset < self.pending_pcm.len() {
            if !self.stop.load(Ordering::Relaxed)
                && self.seek_epoch.load(Ordering::Acquire) == self.seen_seek_epoch
            {
                self.pending_pcm.extend_from_slice(samples);
            }
            return;
        }
        let seek_epoch = self.seek_epoch.clone();
        let seen_seek_epoch = self.seen_seek_epoch;
        let evict_epoch = self.evict_epoch.clone();
        let seen_evict_epoch = self.seen_evict_epoch;
        let written = self.writer.push_blocking_until(samples, &self.stop, || {
            seek_epoch.load(Ordering::Acquire) != seen_seek_epoch
                || evict_epoch.load(Ordering::Acquire) != seen_evict_epoch
        });
        self.progress.add_pushed(written as u64);
        if written < samples.len()
            && !self.stop.load(Ordering::Relaxed)
            && self.seek_epoch.load(Ordering::Acquire) == self.seen_seek_epoch
        {
            self.pending_pcm.extend_from_slice(&samples[written..]);
        }
    }

    /// 尝试排空 `pending_pcm`；返回 `true` 表示已全部推完，返回 `false` 表示缓冲仍满（继续轮询命令）。
    fn drain_pending_pcm(&mut self) -> bool {
        if self.pending_pcm_offset >= self.pending_pcm.len() {
            return true;
        }
        if self.writer.vacant_len() == 0 {
            return false;
        }
        let seek_epoch = self.seek_epoch.clone();
        let seen_seek_epoch = self.seen_seek_epoch;
        let evict_epoch = self.evict_epoch.clone();
        let seen_evict_epoch = self.seen_evict_epoch;
        let remaining = &self.pending_pcm[self.pending_pcm_offset..];
        let written = self.writer.push_blocking_until(remaining, &self.stop, || {
            seek_epoch.load(Ordering::Acquire) != seen_seek_epoch
                || evict_epoch.load(Ordering::Acquire) != seen_evict_epoch
        });
        self.progress.add_pushed(written as u64);
        self.pending_pcm_offset += written;
        if self.pending_pcm_offset >= self.pending_pcm.len() {
            self.pending_pcm.clear();
            self.pending_pcm_offset = 0;
            true
        } else {
            false
        }
    }

    /// 暂存尾部中尚未推送进环形缓冲的样本数。
    fn pending_pcm_len(&self) -> usize {
        self.pending_pcm
            .len()
            .saturating_sub(self.pending_pcm_offset)
    }

    /// 是否存在待排空的暂存尾部样本。
    fn has_pending_pcm(&self) -> bool {
        self.pending_pcm_offset < self.pending_pcm.len()
    }

    /// Seek 清空旧样本时同步丢弃尚未推送的旧尾音。
    fn clear_pending_pcm(&mut self) {
        self.pending_pcm.clear();
        self.pending_pcm_offset = 0;
    }

    fn sync_tracked_next(
        &self,
        consumed_token: Option<u64>,
        prepared_id: Option<TrackId>,
        preparing_ids: &[TrackId],
        xfade_next_id: Option<TrackId>,
        xfade_outgoing_id: Option<TrackId>,
    ) {
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.sync_worker(
                consumed_token,
                prepared_id,
                preparing_ids,
                xfade_next_id,
                xfade_outgoing_id,
            );
        }
    }

    fn clear_spatial_silence_spans(&self) {
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.clear_spatial_silence();
        }
    }

    fn record_spatial_silence_span(&self, start: u64, end: u64) {
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.record_spatial_silence(start, end);
        }
    }
}

/// 引擎侧交给解码线程的链路配置。
///
/// 共享链路是 f32（可选重采样，支持样本级无缝拼接）；比特完美链路是左对齐 i32
/// （设备格式与内容一致，不做 DSP；下一首格式完全一致时同样支持样本级无缝拼接）。
enum WorkerWire {
    Shared {
        writer: RingSourceWriter<f32>,
        progress: RingProgress,
        device_format: PcmFormat,
        timeline: TrackTimeline,
    },
    Native {
        writer: RingSourceWriter<i32>,
        progress: RingProgress,
        timeline: TrackTimeline,
        active_track_id: TrackId,
        active_format: PcmFormat,
        active_native: NativeSampleFormat,
        active_duration_ms: Option<u64>,
        use_dop: bool,
    },
}

/// 一条输出流的播放会话（可以跨多首连续播放）。
///
/// 生命周期：`Session::start()`（打开解码器 → 协商设备格式 → 建模环形缓冲 → 起输出流
/// → 起解码线程） → `queue_next` 预装下一首 → `pause` / `resume` / `seek` / `set_volume`
/// → `stop`（或 `Drop`）干净收尾。
pub struct Session {
    output: Box<dyn AudioOutput>,
    progress: RingProgress,
    stop: Arc<AtomicBool>,
    volume: Arc<AtomicU32>,
    eof: Arc<AtomicBool>,
    commands: Sender<WorkerCmd>,
    thread: Option<std::thread::JoinHandle<()>>,
    /// 解码器输出格式（内容时间轴按它算）。
    format: PcmFormat,
    /// 环形缓冲与输出设备实际使用的格式（进度换算按它算）。
    device_format: PcmFormat,
    duration_ms: Option<u64>,
    /// 每毫秒的设备样本数（设备采样率 × 设备声道数 / 1000）。
    samples_per_ms: f64,
    /// 曲目边界时间轴：引擎按「已播放样本数」取当前可听曲目。
    timeline: TrackTimeline,
    /// 自然拼接次数（诊断 / 引擎判断是否需要推进队列）。
    splices: Arc<AtomicU64>,
    /// 预装下一首的序号（取消 / 替换时递增）。
    next_token: Arc<AtomicU64>,
    /// 投递 seek 时递增，打断暂停态下的满缓冲写入等待。
    seek_epoch: Arc<AtomicU64>,
    /// 投递 `EvictNext` 时递增，唤醒暂停态满缓冲写入而不丢样本。
    evict_epoch: Arc<AtomicU64>,
    /// 停机时需要同步 join 对应预装线程的曲目 ID。
    releasing_track: Arc<Mutex<Option<TrackId>>>,
    /// 共享追踪的预装 / 交叉淡变曲目集合（供 `evict_track_sync` 快速短路无关曲目）。
    tracked_next: Arc<Mutex<TrackedNextTracks>>,
    /// 是否真的走了 WASAPI 独占比特完美链路（而不是降级后的共享链路）。
    native_bit_perfect: bool,
    /// 当前独占流是否启用了 DoP（DSD over PCM）。
    is_dop: bool,
    /// 输出流**实际**使用的模式：独占打开失败时是 [`OutputMode::Shared`]。
    output_mode: OutputMode,
    /// 会话首曲的音源属性与 ReplayGain（时间轴元数据缺失时的回退值）。
    source_props: AudioProps,
    replaygain_db: Option<f32>,
    /// 共享链路的淡入淡出控制；比特完美链路为 `None`（样本必须逐位不变）。
    fade: Option<FadeControl>,
    /// 输出流当前是否被暂停（暂停时不再做淡出等待）。
    paused: bool,
    /// 输出流已经关掉（`stop()` 幂等）。
    output_stopped: bool,
    /// 可选的实时立体声电平表（暂停/停止时复位为静音）。
    meter: Option<Arc<AudioLevelMeter>>,
    /// 可选的无锁 FFT 频谱采集器（暂停/停止时复位为静音）。
    spectrum: Option<Arc<SpectrumTap>>,
    /// 可选的多设备声场实时 PCM 分流钩子。
    tap: Option<Arc<dyn AudioTap>>,
    /// 倍速不变调 / 跳过静音控制句柄。
    tempo: Arc<TempoControl>,
    /// 供变速播放平滑累计内容位置的单调锚点（微秒）。
    pos_last_played: AtomicU64,
    pos_accum_us: AtomicU64,
    pos_last_gen: AtomicU64,
}

impl Session {
    /// 开始播放一份媒体。
    ///
    /// `volume`、`device_id`、`mode` 直接透给输出后端；`handle` 用于解码线程里的 VFS 阻塞读。
    /// 失败时保证已经建起来的线程/流都被清掉，不会留下悬挂资源。
    ///
    /// 设备格式由后端协商，可能和内容格式不同（共享模式下 WASAPI 常常固定 48 kHz）：
    /// 这时解码线程会插一级 [`FormatConverter`] 做声道映射 + 重采样。
    pub async fn start(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
    ) -> Result<Self> {
        Self::start_with_factory(
            media,
            device_id,
            mode,
            volume,
            handle,
            Arc::new(CpalOutputFactory),
        )
        .await
    }

    /// 和 [`Self::start`] 一样，但输出后端由调用方提供（测试注入空输出）。
    ///
    /// 均衡器默认旁路；需要实时 EQ 时用 [`Self::start_with_factory_and_eq`]。
    pub async fn start_with_factory(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_factory_and_eq(
            media,
            device_id,
            mode,
            volume,
            handle,
            Arc::new(EqControl::default()),
            output_factory,
        )
        .await
    }

    /// 和 [`Self::start_with_factory`] 一样，但把共享的均衡器参数接进解码线程。
    ///
    /// 参数通过 [`EqControl`] 无锁传递，运行中改设置会在下一个解码块生效。
    /// 比特完美独占链路不经过 DSP，EQ 会被跳过并记录一条 warn。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_factory_and_eq(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_controls(
            media,
            device_id,
            mode,
            volume,
            handle,
            eq,
            Arc::new(CrossfadeControl::default()),
            output_factory,
        )
        .await
    }

    /// 完整装配入口：接进共享的均衡器（`eq`）和交叉淡入淡出（`crossfade`）控制句柄。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_controls(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_controls_and_meter(
            media,
            device_id,
            mode,
            volume,
            handle,
            eq,
            crossfade,
            None,
            output_factory,
        )
        .await
    }

    /// 完整装配入口（含实时立体声 VU 电平表句柄）。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_controls_and_meter(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        meter: Option<Arc<AudioLevelMeter>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_all_controls(
            media,
            device_id,
            mode,
            volume,
            handle,
            eq,
            crossfade,
            Arc::new(TempoControl::default()),
            meter,
            output_factory,
        )
        .await
    }

    /// 完整装配入口（含均衡器、交叉淡入淡出、倍速/跳过静音与实时 VU 表）。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_all_controls(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        meter: Option<Arc<AudioLevelMeter>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_all_controls_and_tap(
            media,
            device_id,
            mode,
            volume,
            handle,
            eq,
            crossfade,
            tempo,
            meter,
            None,
            output_factory,
        )
        .await
    }

    /// 完整装配入口（额外接入可选的实时 PCM 分流钩子 [`AudioTap`]）。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_all_controls_and_tap(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        meter: Option<Arc<AudioLevelMeter>>,
        tap: Option<Arc<dyn AudioTap>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_full_controls(
            media,
            device_id,
            mode,
            volume,
            handle,
            eq,
            crossfade,
            tempo,
            Arc::new(DspFxControl::default()),
            meter,
            None,
            tap,
            output_factory,
        )
        .await
    }

    /// 完整发烧友装配入口（含 GEQ/PEQ、交叉淡变、倍速/变调、交叉馈送/平衡/DoP、VU 表、FFT 频谱与声场分流）。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_full_controls(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        fx: Arc<DspFxControl>,
        meter: Option<Arc<AudioLevelMeter>>,
        spectrum: Option<Arc<SpectrumTap>>,
        tap: Option<Arc<dyn AudioTap>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Result<Self> {
        Self::start_with_options(
            media,
            device_id,
            mode,
            volume,
            handle,
            eq,
            crossfade,
            tempo,
            fx,
            meter,
            spectrum,
            tap,
            output_factory,
            SessionStartOptions::default(),
        )
        .await
    }

    /// 带启动选项（静音预定位 / 暂停态启动）的完整装配入口。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_options(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        fx: Arc<DspFxControl>,
        meter: Option<Arc<AudioLevelMeter>>,
        spectrum: Option<Arc<SpectrumTap>>,
        tap: Option<Arc<dyn AudioTap>>,
        output_factory: Arc<dyn OutputFactory>,
        options: SessionStartOptions,
    ) -> Result<Self> {
        let stop = Arc::new(AtomicBool::new(false));
        let volume_atom = Arc::new(AtomicU32::new(volume.clamp(0.0, 1.0).to_bits()));
        let eof = Arc::new(AtomicBool::new(false));
        let splices = Arc::new(AtomicU64::new(0));
        let next_token = Arc::new(AtomicU64::new(0));
        let seek_epoch = Arc::new(AtomicU64::new(0));
        let evict_epoch = Arc::new(AtomicU64::new(0));
        let releasing_track = Arc::new(Mutex::new(None));
        let tracked_next = Arc::new(Mutex::new(TrackedNextTracks::default()));
        let gain_linear = media.gain_db.map(db_to_linear).unwrap_or(1.0);

        // 解码线程先把「打开解码器 + 可选初始 seek」做完再回报格式，这样引擎能按真实格式建缓冲和输出流，
        // 且从非零位置恢复 / 重建流时绝不会从 0:00 漏出哪怕一毫秒音频。
        let (ready_tx, ready_rx) = oneshot::channel::<
            Result<(
                PcmFormat,
                Option<NativeSampleFormat>,
                Option<PcmFormat>,
                Option<u64>,
                AudioProps,
                u64,
            )>,
        >();
        let (wire_tx, wire_rx) = mpsc::channel::<WorkerWire>();
        let (cmd_tx, cmd_rx) = mpsc::channel::<WorkerCmd>();
        let (prepare_tx, prepare_rx) = mpsc::channel::<PreparedResult>();

        let thread_media = media.clone();
        let t_stop = stop.clone();
        let t_volume = volume_atom.clone();
        let t_eof = eof.clone();
        let t_splices = splices.clone();
        let t_next_token = next_token.clone();
        let t_seek_epoch = seek_epoch.clone();
        let t_evict_epoch = evict_epoch.clone();
        let t_releasing_track = releasing_track.clone();
        let t_tracked_next = tracked_next.clone();
        let t_eq = eq.clone();
        let t_crossfade = crossfade.clone();
        let t_tempo = tempo.clone();
        let t_fx = fx.clone();
        let t_tap = tap.clone();
        let initial_seek_ms = options.initial_position_ms.filter(|&ms| ms > 0);
        let join = std::thread::Builder::new()
            .name("lekis-decode".to_string())
            .spawn(move || {
                let mut decoder = match open_decoder(&thread_media, &handle) {
                    Ok(decoder) => decoder,
                    Err(e) => {
                        let _ = ready_tx.send(Err(e));
                        return;
                    }
                };
                let format = decoder.format();
                let native = decoder.native_format();
                let dop_format = decoder.dop_format();
                let duration = decoder.duration_ms();
                let props = decoder.props().clone();
                let actual_start_ms = match initial_seek_ms {
                    Some(req_ms) => match decoder.seek(req_ms) {
                        Ok(actual) => actual,
                        Err(e) => {
                            tracing::warn!(
                                target: "playback",
                                position_ms = req_ms,
                                error = %e,
                                "initial pre-start seek failed; starting from 0ms"
                            );
                            0
                        }
                    },
                    None => 0,
                };
                if ready_tx
                    .send(Ok((
                        format,
                        native,
                        dop_format,
                        duration,
                        props,
                        actual_start_ms,
                    )))
                    .is_err()
                {
                    return;
                }
                let Ok(wire) = wire_rx.recv() else {
                    return;
                };
                match wire {
                    WorkerWire::Shared {
                        writer,
                        progress,
                        device_format,
                        timeline,
                    } => {
                        let mut ctx = WorkerCtx {
                            writer,
                            progress,
                            stop: t_stop,
                            volume: t_volume,
                            eof: t_eof,
                            timeline,
                            splices: t_splices,
                            next_token: t_next_token,
                            seek_epoch: t_seek_epoch,
                            seen_seek_epoch: 0,
                            evict_epoch: t_evict_epoch,
                            seen_evict_epoch: 0,
                            releasing_track: t_releasing_track,
                            tracked_next: t_tracked_next,
                            pending_pcm: Vec::new(),
                            pending_pcm_offset: 0,
                        };
                        let converter = match FormatConverter::new(format, device_format) {
                            Ok(converter) => converter,
                            Err(e) => {
                                tracing::warn!(
                                    target: "playback",
                                    error = %e,
                                    "cannot build format converter, playing without conversion"
                                );
                                None
                            }
                        };
                        let active = ActiveTrack {
                            track_id: thread_media.track_id,
                            props: decoder.props().clone(),
                            decoder,
                            converter,
                            format,
                            duration_ms: duration
                                .or(Some(thread_media.duration_hint_ms).filter(|hint| *hint > 0)),
                            gain_db: thread_media.gain_db,
                            gain_linear,
                        };
                        let mut equalizer = ParametricEq::new(
                            t_eq.clone(),
                            device_format.sample_rate,
                            device_format.channels,
                        );
                        decode_loop(
                            active,
                            actual_start_ms,
                            &mut ctx,
                            cmd_rx,
                            device_format,
                            handle,
                            prepare_tx,
                            prepare_rx,
                            &mut equalizer,
                            &t_crossfade,
                            &t_tempo,
                            &t_fx,
                            t_tap.as_ref(),
                        );
                    }
                    WorkerWire::Native {
                        writer,
                        progress,
                        timeline,
                        active_track_id,
                        active_format,
                        active_native,
                        active_duration_ms,
                        use_dop,
                    } => {
                        if use_dop {
                            let _ = decoder.enable_dop();
                        }
                        if t_eq.any_enabled() {
                            tracing::warn!(
                                target: "playback::eq",
                                "equalizer is bypassed on bit-perfect exclusive output; switch to shared mode to use EQ"
                            );
                        }
                        let mut ctx = WorkerCtx::<i32> {
                            writer,
                            progress,
                            stop: t_stop,
                            volume: t_volume,
                            eof: t_eof,
                            timeline,
                            splices: t_splices,
                            next_token: t_next_token,
                            seek_epoch: t_seek_epoch,
                            seen_seek_epoch: 0,
                            evict_epoch: t_evict_epoch,
                            seen_evict_epoch: 0,
                            releasing_track: t_releasing_track,
                            tracked_next: t_tracked_next,
                            pending_pcm: Vec::new(),
                            pending_pcm_offset: 0,
                        };
                        decode_loop_native(
                            NativeActiveTrack {
                                track_id: active_track_id,
                                decoder,
                                format: active_format,
                                native: active_native,
                                duration_ms: active_duration_ms,
                                use_dop,
                            },
                            &mut ctx,
                            cmd_rx,
                            handle,
                            &t_crossfade,
                            &t_fx,
                        );
                    }
                }
            })
            .map_err(|e| LekisError::internal(format!("cannot spawn decode thread: {e}")))?;

        let ready = match ready_rx.await {
            Ok(result) => result,
            Err(_) => {
                let _ = join.join();
                return Err(LekisError::internal("decode thread exited during startup"));
            }
        };
        let (format, native_format, dop_format, duration_ms, props, actual_start_ms) = match ready {
            Ok(v) => v,
            Err(e) => {
                let _ = join.join();
                return Err(e);
            }
        };
        if format.sample_rate == 0 || format.channels == 0 {
            drop(wire_tx);
            let _ = join.join();
            return Err(LekisError::invalid("decoder reported an empty pcm format"));
        }

        let effective_duration =
            duration_ms.or(Some(media.duration_hint_ms).filter(|hint| *hint > 0));
        let timeline = TrackTimeline::new_with_meta(
            media.track_id,
            effective_duration,
            format,
            TrackSignalMeta {
                props: props.clone(),
                replaygain_db: media.gain_db,
            },
        );
        if actual_start_ms > 0 {
            timeline.rebase(media.track_id, effective_duration, format, actual_start_ms);
        }
        let mut output = output_factory.create();

        // PLY-05：独占请求先协商原生格式。
        // 若开启 DoP 且当前曲目为 DSD，优先协商 DoP 24-bit 容器格式（DSD64 → 176.4 kHz）；
        // 失败则自动回落常规 24-bit PCM 抽取，绝不把 DoP 帧送进共享模式。
        let mut native_candidate: Option<(NativeSampleFormat, NativePlan, PcmFormat, bool)> = None;
        if mode == OutputMode::Exclusive {
            if fx.dop_enabled() {
                if let Some(dop_fmt) = dop_format {
                    let dop_native = NativeSampleFormat::Int { bits: 24 };
                    match output_factory.plan_native(device_id, dop_fmt, dop_native) {
                        Ok(Some(plan)) => {
                            tracing::info!(
                                target: "playback::output",
                                dop_rate = dop_fmt.sample_rate,
                                channels = dop_fmt.channels,
                                "negotiated DoP (DSD over PCM) bit-perfect exclusive output"
                            );
                            native_candidate = Some((dop_native, plan, dop_fmt, true));
                        }
                        Ok(None) | Err(_) => {
                            tracing::warn!(
                                target: "playback::output",
                                dop_rate = dop_fmt.sample_rate,
                                "DoP exclusive rate rejected by device, falling back to DSD→PCM"
                            );
                        }
                    }
                }
            }
            if native_candidate.is_none() {
                match native_format {
                    Some(native) => match output_factory.plan_native(device_id, format, native) {
                        Ok(Some(plan)) => native_candidate = Some((native, plan, format, false)),
                        Ok(None) => tracing::warn!(
                            target: "playback::output",
                            "no native exclusive backend on this platform, falling back to shared mode"
                        ),
                        Err(e) => tracing::warn!(
                            target: "playback::output",
                            error = %e,
                            "device rejected the source format in exclusive mode, falling back to shared mode"
                        ),
                    },
                    None => tracing::warn!(
                        target: "playback::output",
                        "decoder has no native sample format, falling back to shared mode"
                    ),
                }
            }
        }
        let decode_path = choose_decode_path(mode, native_format, native_candidate.is_some());
        let native_setup = match decode_path {
            DecodePath::BitPerfect => native_candidate,
            DecodePath::Shared => None,
        };

        let mut active_content_format = format;
        let mut active_is_dop = false;
        let (actual, progress, wire, native_bit_perfect, fade) = match native_setup {
            Some((native, plan, req_fmt, use_dop)) => {
                if use_dop {
                    timeline.rebase(media.track_id, effective_duration, req_fmt, actual_start_ms);
                }
                match setup_native_output(
                    &mut *output,
                    device_id,
                    req_fmt,
                    native,
                    plan,
                    timeline.clone(),
                    meter.clone(),
                    spectrum.clone(),
                    media.track_id,
                    effective_duration,
                    use_dop,
                ) {
                    Ok((actual, progress, wire)) => {
                        active_content_format = req_fmt;
                        active_is_dop = use_dop;
                        if actual != plan.format {
                            tracing::warn!(
                                target: "playback::output",
                                planned_rate = plan.format.sample_rate,
                                planned_channels = plan.format.channels,
                                actual_rate = actual.sample_rate,
                                actual_channels = actual.channels,
                                "exclusive device format changed between negotiation and stream start"
                            );
                        }
                        if (volume - 1.0).abs() > f32::EPSILON || media.gain_db.is_some() {
                            tracing::warn!(
                                target: "playback::output",
                                volume,
                                replay_gain = ?media.gain_db,
                                "bit-perfect exclusive output ignores volume and ReplayGain"
                            );
                        }
                        if eq.any_enabled() {
                            tracing::warn!(
                                target: "playback::eq",
                                "equalizer is bypassed on bit-perfect exclusive output; switch to shared mode to use EQ"
                            );
                        }
                        (actual, progress, wire, true, None)
                    }
                    Err(e) => {
                        if use_dop {
                            // 恢复时间轴到常规 PCM 格式，防止 DoP 失败退回共享时速率错位。
                            timeline.rebase(
                                media.track_id,
                                effective_duration,
                                format,
                                actual_start_ms,
                            );
                        }
                        tracing::warn!(
                            target: "playback::output",
                            error = %e,
                            "exclusive open failed (device busy or unsupported), falling back to shared mode"
                        );
                        let _ = output.stop();
                        match setup_shared_output(
                            output_factory.as_ref(),
                            &mut *output,
                            device_id,
                            format,
                            timeline.clone(),
                            meter.clone(),
                            spectrum.clone(),
                            if tap.as_ref().is_some_and(|t| t.is_active()) {
                                SPATIAL_BUFFER_MS
                            } else {
                                BUFFER_MS
                            },
                        ) {
                            Ok((actual, progress, wire, fade)) => {
                                (actual, progress, wire, false, Some(fade))
                            }
                            Err(e) => {
                                drop(wire_tx);
                                let _ = join.join();
                                let _ = output.stop();
                                return Err(e);
                            }
                        }
                    }
                }
            }
            None => match setup_shared_output(
                output_factory.as_ref(),
                &mut *output,
                device_id,
                format,
                timeline.clone(),
                meter.clone(),
                spectrum.clone(),
                if tap.as_ref().is_some_and(|t| t.is_active()) {
                    SPATIAL_BUFFER_MS
                } else {
                    BUFFER_MS
                },
            ) {
                Ok((actual, progress, wire, fade)) => (actual, progress, wire, false, Some(fade)),
                Err(e) => {
                    drop(wire_tx);
                    let _ = join.join();
                    let _ = output.stop();
                    return Err(e);
                }
            },
        };

        let actual_mode = output.output_mode();
        if mode == OutputMode::Exclusive && actual_mode != OutputMode::Exclusive {
            tracing::warn!(
                target: "playback::output",
                "playback snapshot will reflect shared mode because exclusive output is unavailable"
            );
        }
        if actual != active_content_format {
            tracing::debug!(
                target: "playback",
                content_rate = active_content_format.sample_rate,
                content_channels = active_content_format.channels,
                device_rate = actual.sample_rate,
                device_channels = actual.channels,
                "converting content format to the device format (PLY-07)"
            );
        }

        // 若请求以暂停态启动（如恢复会话 auto_play=false 或暂停态切设备），
        // 在解码线程推入任何样本前先暂停输出流，确保绝无一毫秒漏声。
        let mut started_paused = false;
        if options.start_paused {
            match output.pause() {
                Ok(()) => {
                    started_paused = true;
                }
                Err(e) => {
                    tracing::warn!(
                        target: "playback",
                        error = %e,
                        "cannot pre-pause output before decode starts"
                    );
                }
            }
        }

        if wire_tx.send(wire).is_err() {
            let _ = join.join();
            let _ = output.stop();
            return Err(LekisError::internal(
                "decode thread died before playback started",
            ));
        }
        drop(wire_tx);

        tracing::debug!(
            target: "playback",
            track = %media.track_id,
            codec = ?props.codec,
            sample_rate = props.sample_rate,
            channels = props.channels,
            bit_depth = ?props.bit_depth,
            bit_perfect = native_bit_perfect,
            mode = ?actual_mode,
            start_paused = started_paused,
            initial_position_ms = actual_start_ms,
            "playback session started"
        );

        let initial_gen = timeline.active().map(|t| t.generation).unwrap_or(0);
        let samples_per_ms = samples_per_ms(actual);
        Ok(Self {
            output,
            progress,
            stop,
            volume: volume_atom,
            eof,
            commands: cmd_tx,
            thread: Some(join),
            format: active_content_format,
            device_format: actual,
            duration_ms,
            samples_per_ms,
            timeline,
            splices,
            next_token,
            seek_epoch,
            evict_epoch,
            releasing_track,
            tracked_next,
            native_bit_perfect,
            is_dop: active_is_dop,
            output_mode: actual_mode,
            source_props: props,
            replaygain_db: media.gain_db,
            fade,
            paused: started_paused,
            output_stopped: false,
            meter,
            spectrum,
            tap,
            tempo,
            pos_last_played: AtomicU64::new(0),
            pos_accum_us: AtomicU64::new(actual_start_ms.saturating_mul(1_000)),
            pos_last_gen: AtomicU64::new(initial_gen),
        })
    }

    /// 当前输出流是否处于暂停态。
    pub fn is_paused(&self) -> bool {
        self.paused
    }

    /// 解码器输出格式（内容格式）。
    pub fn format(&self) -> PcmFormat {
        self.format
    }

    /// 输出设备实际使用的格式。
    ///
    /// 和 [`Self::format`] 不同意味着解码线程正在做声道映射 / 重采样。
    pub fn device_format(&self) -> PcmFormat {
        self.device_format
    }

    /// 输出流**实际**使用的模式（独占打开失败时是共享）。
    pub fn output_mode(&self) -> OutputMode {
        self.output_mode
    }

    /// 是否真的走了比特完美链路（独占 + 原生格式 + 无 DSP）。
    pub fn native_bit_perfect(&self) -> bool {
        self.native_bit_perfect
    }

    /// 当前独占比特完美会话是否正在以 DoP（DSD over PCM）方式输出 DSD。
    pub fn is_dop(&self) -> bool {
        self.is_dop
    }

    /// 当前输出后端名称（如 `"WASAPI"` / `"WASAPI Exclusive"` / `"ALSA Direct"`）。
    pub fn output_backend(&self) -> &'static str {
        self.output.backend_name()
    }

    /// 提取当前会话侧的信号路径遥测信息（随无缝 / 交叉淡变可听边界自动更新）。
    pub(crate) fn signal_info(&self) -> SessionSignalInfo {
        let played = self.progress.played_samples();
        let (content_format, source_props, replaygain_db) = match self
            .timeline
            .audible_with_meta(played)
        {
            Some((track, Some(meta))) => (track.format, meta.props, meta.replaygain_db),
            Some((track, None)) => (track.format, self.source_props.clone(), self.replaygain_db),
            None => (self.format, self.source_props.clone(), self.replaygain_db),
        };
        SessionSignalInfo {
            active: true,
            source_props: Some(source_props),
            content_format: Some(content_format),
            device_format: Some(self.device_format),
            is_dop: self.is_dop,
            is_bit_perfect: self.native_bit_perfect,
            output_backend: self.output.backend_name().to_string(),
            output_mode: self.output_mode,
            replaygain_db,
        }
    }

    /// 当前曲目的时长（毫秒）。无缝切换后是下一首的时长。
    pub fn duration_ms(&self) -> Option<u64> {
        self.audible_track()
            .and_then(|track| track.duration_ms)
            .or(self.duration_ms)
    }

    /// 当前播放位置（毫秒）：已经真正被设备取走的样本对应的内容时间。
    ///
    /// 无缝拼接后位置从下一首的第一个样本重新计时（边界之前解码线程提前推送的
    /// 上一首尾巴不算下一首的时间）。
    pub fn position_ms(&self) -> u64 {
        let track = self.audible_track();
        let base = track.as_ref().map(|t| t.base_ms).unwrap_or(0);
        if self.samples_per_ms <= 0.0 {
            return base;
        }
        let played = self.progress.played_samples();
        let start = track.as_ref().map(|t| t.start_sample).unwrap_or(0);
        let gen = track.as_ref().map(|t| t.generation).unwrap_or(0);
        let prev_gen = self.pos_last_gen.load(Ordering::Acquire);
        if gen != prev_gen {
            self.pos_last_gen.store(gen, Ordering::Release);
            self.pos_last_played.store(start, Ordering::Release);
            self.pos_accum_us
                .store(base.saturating_mul(1_000), Ordering::Release);
            if self.tap.is_some() {
                if let Ok(mut guard) = self.tracked_next.lock() {
                    guard.prune_spatial_silence_before(start);
                }
            }
        }
        let last_played = self.pos_last_played.load(Ordering::Acquire);
        if played < last_played {
            // seek 刷新了播放计数，重置锚点到 base_ms
            self.pos_last_played.store(played, Ordering::Release);
            self.pos_accum_us
                .store(base.saturating_mul(1_000), Ordering::Release);
            if self.tap.is_some() {
                if let Ok(mut guard) = self.tracked_next.lock() {
                    guard.prune_spatial_silence_before(played);
                }
            }
        } else if played > last_played {
            let silence_overlap = if self.tap.is_some() {
                self.tracked_next
                    .lock()
                    .map(|mut guard| guard.consume_spatial_silence_overlap(last_played, played))
                    .unwrap_or(0)
            } else {
                0
            };
            let effective_delta = (played - last_played).saturating_sub(silence_overlap);
            let delta = effective_delta as f64;
            let rate = if self.native_bit_perfect {
                1.0
            } else {
                f64::from(self.tempo.effective_speed())
            };
            let delta_us = (delta / self.samples_per_ms * rate * 1_000.0).max(0.0) as u64;
            self.pos_last_played.store(played, Ordering::Release);
            self.pos_accum_us.fetch_add(delta_us, Ordering::AcqRel);
        }
        let pos = self.pos_accum_us.load(Ordering::Acquire) / 1_000;
        match track.and_then(|t| t.duration_ms.or(self.duration_ms)) {
            Some(duration) if duration > 0 => pos.min(duration),
            _ => pos,
        }
    }

    /// 当前**听得见**的曲目边界（不是解码线程提前切到的那首）。
    pub fn audible_track(&self) -> Option<AudibleTrack> {
        self.timeline.audible(self.progress.played_samples())
    }

    /// 解码线程正在解的曲目（可能领先可听位置约 300 ms）。
    pub fn active_track_id(&self) -> Option<TrackId> {
        self.timeline.active().map(|track| track.track_id)
    }

    /// 已完成的自然拼接次数（PLY-01 诊断 / 引擎推进队列用）。
    pub fn splice_count(&self) -> u64 {
        self.splices.load(Ordering::Acquire)
    }

    /// 预装下一首：解码线程会在当前曲目结束前打开它，EOF 时直接接着写同一条缓冲。
    ///
    /// 只是「预备」；队列语义仍由引擎控制。再次调用会替换上一首预装。
    /// 比特完美独占会话下，仅当下一首的采样率、位深、声道布局与当前流完全一致时拼接；
    /// 格式不一致则保留到 EOF 由引擎重建独占流以切换硬件时钟。
    pub fn queue_next(&mut self, media: MediaSource) {
        let token = self.next_token.fetch_add(1, Ordering::AcqRel) + 1;
        let track_id = media.track_id;
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.register_queued(token, track_id);
        }
        if self
            .commands
            .send(WorkerCmd::QueueNext {
                media: Box::new(media),
                token,
            })
            .is_err()
        {
            if let Ok(mut guard) = self.tracked_next.lock() {
                guard.cancel_queued(token);
            }
            tracing::debug!(target: "playback::gapless", "decode thread has stopped, cannot queue next");
        }
    }

    /// 取消预装（队列被编辑 / 关闭无缝播放）。已经拼进缓冲的样本无法撤回，
    /// 但解码线程会在真正切换前核对序号，不会把过期的下一首接上去。
    pub fn clear_next(&mut self) {
        self.next_token.fetch_add(1, Ordering::AcqRel);
        let _ = self.commands.send(WorkerCmd::ClearNext);
    }

    /// 同步驱逐指定曲目的预装解码器与后台预装线程（用于磁盘删除前释放 OS 文件句柄）。
    pub(crate) fn evict_track_sync(&mut self, track_id: TrackId) -> EvictSessionOutcome {
        if self.audible_track().map(|t| t.track_id) == Some(track_id)
            || self.active_track_id() == Some(track_id)
        {
            return EvictSessionOutcome::HeldByActive;
        }
        // 快速短路：若该曲目既不是当前活跃/可听曲目，也不在任何预装/交叉淡变追踪集合中，
        // 无需唤醒（甚至打断）可能处于暂停满缓冲状态的解码线程，直接返回 NotHeld。
        let maybe_held = self
            .tracked_next
            .lock()
            .map(|guard| guard.contains(track_id))
            .unwrap_or(true);
        if !maybe_held {
            return EvictSessionOutcome::NotHeld;
        }
        let (ack_tx, ack_rx) = mpsc::channel();
        self.evict_epoch.fetch_add(1, Ordering::AcqRel);
        if self
            .commands
            .send(WorkerCmd::EvictNext {
                track_id,
                ack: ack_tx,
            })
            .is_err()
        {
            return EvictSessionOutcome::NotHeld;
        }
        match ack_rx.recv_timeout(Duration::from_millis(500)) {
            Ok(EvictWorkerOutcome::HeldByActive) => EvictSessionOutcome::HeldByActive,
            Ok(EvictWorkerOutcome::Cleared { evicted: true }) => EvictSessionOutcome::ClearedNext,
            Ok(EvictWorkerOutcome::Cleared { evicted: false }) => EvictSessionOutcome::NotHeld,
            Err(mpsc::RecvTimeoutError::Timeout) => EvictSessionOutcome::HeldByActive,
            Err(mpsc::RecvTimeoutError::Disconnected) => EvictSessionOutcome::NotHeld,
        }
    }

    /// 停机并额外确保所有正在打开 `track_id` 的后台预装线程都被 join 回收后再返回。
    pub(crate) fn stop_releasing(&mut self, track_id: TrackId) {
        if let Ok(mut guard) = self.releasing_track.lock() {
            *guard = Some(track_id);
        }
        self.stop();
    }

    /// 跳转到指定位置。真正的解码器 seek 在解码线程上做，这里只投递命令。
    ///
    /// 共享模式先让输出回调把 20 ms 淡出走完，再投递 seek；flush 会把包络重置到
    /// 静音，等新位置的第一块样本到达后再淡入。比特完美链路不淡入淡出。
    pub fn seek(&mut self, position_ms: u64) -> Result<()> {
        if self.native_bit_perfect {
            tracing::debug!(
                target: "playback",
                position_ms,
                "bit-perfect exclusive output: skipping fade around seek to keep samples bit-exact"
            );
        } else if !self.paused {
            self.fade_out_and_wait();
        }
        self.seek_epoch.fetch_add(1, Ordering::AcqRel);
        let result = self
            .commands
            .send(WorkerCmd::Seek(position_ms))
            .map_err(|_| LekisError::internal("decode thread has stopped"));
        if result.is_ok() {
            if let Some(tap) = self.tap.as_ref() {
                if tap.is_active() {
                    tap.on_seek();
                }
            }
        }
        if !self.native_bit_perfect {
            // flush 在回调里还会再 reset 一次；这里保证暂停中 seek 之后恢复能淡入。
            self.fade_in();
        }
        result
    }

    /// 调音量（实时生效，无需重建流）。
    ///
    /// 比特完美独占链路不做任何增益运算，音量/ReplayGain 会被忽略（保持源码位模式）。
    pub fn set_volume(&mut self, volume: f32) {
        if self.native_bit_perfect {
            if (volume.clamp(0.0, 1.0) - 1.0).abs() > f32::EPSILON {
                tracing::warn!(
                    target: "playback",
                    volume,
                    "bit-perfect exclusive output ignores volume changes"
                );
            }
            return;
        }
        self.volume
            .store(volume.clamp(0.0, 1.0).to_bits(), Ordering::Release);
    }

    /// 暂停输出流（保留缓冲内容）。
    ///
    /// 共享模式：先请求淡出并等回调把 20 ms 斜坡走完，再真正暂停，避免波形被
    /// 硬切成静音产生"咔哒"。比特完美链路直接暂停（淡入淡出会改样本位模式）。
    pub fn pause(&mut self) -> Result<()> {
        if self.paused {
            return Ok(());
        }
        if self.native_bit_perfect {
            tracing::debug!(
                target: "playback",
                "bit-perfect exclusive output: pausing without a fade to keep samples bit-exact"
            );
        } else {
            self.fade_out_and_wait();
        }
        match self.output.pause() {
            Ok(()) => {
                self.paused = true;
                if let Some(meter) = self.meter.as_ref() {
                    meter.reset();
                }
                if let Some(spectrum) = self.spectrum.as_ref() {
                    spectrum.reset();
                }
                if let Some(tap) = self.tap.as_ref() {
                    if tap.is_active() {
                        tap.on_pause(true);
                    }
                }
                Ok(())
            }
            Err(e) => {
                // 没暂停成功：把音量斜坡恢复到 1，别让音乐继续响着却越来越轻。
                if !self.native_bit_perfect {
                    self.fade_in();
                }
                Err(e)
            }
        }
    }

    /// 继续播放。
    ///
    /// 共享模式从静音淡入；比特完美链路保持原始样本。
    pub fn resume(&mut self) -> Result<()> {
        if !self.native_bit_perfect {
            self.fade_in();
        } else {
            tracing::debug!(
                target: "playback",
                "bit-perfect exclusive output: resuming without a fade to keep samples bit-exact"
            );
        }
        match self.output.resume() {
            Ok(()) => {
                self.paused = false;
                if let Some(tap) = self.tap.as_ref() {
                    if tap.is_active() {
                        tap.on_pause(false);
                    }
                }
                Ok(())
            }
            Err(e) => {
                if !self.native_bit_perfect {
                    self.fade_out();
                }
                Err(e)
            }
        }
    }

    /// 请求淡出并等实时回调真正消费完斜坡（只用于共享模式）。
    ///
    /// 不看墙钟而是看 [`RingProgress`]：设备块大小不固定，只要已播放样本数
    /// 增加了「20 ms 对应的设备帧数」，就说明回调已经把整条斜坡渲染出去了。
    /// 缓冲已经播空时直接返回，避免在曲目结束后白等。
    fn fade_out_and_wait(&self) {
        let Some(fade) = self.fade.as_ref() else {
            return;
        };
        if self.progress.drained() {
            return;
        }
        fade.fade_out();
        let channels = u64::from(self.device_format.channels.max(1));
        let frames =
            crate::dsp::fade_frames(self.device_format.sample_rate, DEFAULT_FADE_MS) as u64;
        let needed = frames.saturating_mul(channels);
        let start = self.progress.played_samples();
        let deadline = Instant::now() + Duration::from_millis(60);
        while self.progress.played_samples() < start.saturating_add(needed)
            && Instant::now() < deadline
        {
            std::thread::sleep(Duration::from_millis(1));
        }
    }

    /// 请求淡入（只用于共享模式）。
    fn fade_in(&self) {
        if let Some(fade) = self.fade.as_ref() {
            fade.fade_in();
        }
    }

    /// 请求淡出但不等待（恢复失败时回滚用）。
    fn fade_out(&self) {
        if let Some(fade) = self.fade.as_ref() {
            fade.fade_out();
        }
    }

    /// 这首是否已经播完（解码器到达结尾**且**缓冲被播放空）。
    pub fn finished(&self) -> bool {
        self.eof.load(Ordering::Acquire) && self.progress.drained()
    }

    /// 解码线程是否已经退出。
    pub fn worker_finished(&self) -> bool {
        self.thread
            .as_ref()
            .map(|t| t.is_finished())
            .unwrap_or(true)
    }

    /// 欠载次数（诊断用）。
    pub fn underruns(&self) -> u64 {
        self.progress.underruns()
    }

    /// 干净收尾：停下解码线程、关掉输出流。
    ///
    /// 解码线程每 3 ms 检查一次停止标志，`push_blocking` 也会被同一个标志打断，
    /// 所以这里的 `join` 最多阻塞几毫秒（VFS 上一次 Range 读可能更久）。
    pub fn stop(&mut self) {
        if self.output_stopped {
            return;
        }
        self.output_stopped = true;
        if self.native_bit_perfect {
            tracing::debug!(
                target: "playback",
                "bit-perfect exclusive output: stopping without a fade to keep samples bit-exact"
            );
        } else if !self.paused {
            // 手动切歌 / 关设备：先淡出，避免旧波形被硬切。自然无缝拼接不经过
            // 这里（解码线程直接把下一首接进同一条缓冲），所以拼接点仍然逐样本精确。
            self.fade_out_and_wait();
        }
        self.stop.store(true, Ordering::Release);
        let _ = self.commands.send(WorkerCmd::Stop);
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
        let _ = self.output.stop();
        if let Some(meter) = self.meter.as_ref() {
            meter.reset();
        }
        if let Some(spectrum) = self.spectrum.as_ref() {
            spectrum.reset();
        }
        if let Some(tap) = self.tap.as_ref() {
            if tap.is_active() {
                tap.on_stop();
            }
        }
    }
}

/// 环形缓冲按指定毫秒容量建（设备格式）。
fn buffer_capacity(format: PcmFormat, buffer_ms: u64) -> usize {
    let samples = u64::from(format.sample_rate) * u64::from(format.channels) / 1_000 * buffer_ms;
    usize::try_from(samples.max(4_096)).unwrap_or(4_096)
}

/// 共享模式链路：f32 环形缓冲 + cpal 流（支持样本级无缝拼接）。
#[allow(clippy::too_many_arguments)]
fn setup_shared_output(
    factory: &dyn OutputFactory,
    output: &mut dyn AudioOutput,
    device_id: Option<&str>,
    content_format: PcmFormat,
    timeline: TrackTimeline,
    meter: Option<Arc<AudioLevelMeter>>,
    spectrum: Option<Arc<SpectrumTap>>,
    buffer_ms: u64,
) -> Result<(PcmFormat, RingProgress, WorkerWire, FadeControl)> {
    let planned = factory.plan_format(device_id, content_format)?;
    if planned.sample_rate == 0 || planned.channels == 0 {
        return Err(LekisError::invalid("output reported an empty pcm format"));
    }
    // 20 ms 淡入淡出在输出回调里执行；ReplayGain / 音量仍然只在解码线程算一次。
    let (writer, mut source, progress, fade) = ring_buffer_faded(
        buffer_capacity(planned, buffer_ms),
        planned.channels,
        planned.sample_rate,
    );
    if let Some(meter) = meter {
        source = source.with_meter(meter);
    }
    if let Some(spectrum) = spectrum {
        source = source.with_spectrum(spectrum);
    }
    let actual = output.start(
        device_id,
        content_format,
        OutputMode::Shared,
        Box::new(source),
    )?;
    let wire = WorkerWire::Shared {
        writer,
        progress: progress.clone(),
        device_format: actual,
        timeline,
    };
    Ok((actual, progress, wire, fade))
}

/// 比特完美链路：左对齐 i32 环形缓冲 + 独占流（WASAPI / AAudio / ALSA `hw:`）。
#[allow(clippy::too_many_arguments)]
fn setup_native_output(
    output: &mut dyn AudioOutput,
    device_id: Option<&str>,
    content_format: PcmFormat,
    native: NativeSampleFormat,
    plan: NativePlan,
    timeline: TrackTimeline,
    meter: Option<Arc<AudioLevelMeter>>,
    spectrum: Option<Arc<SpectrumTap>>,
    active_track_id: TrackId,
    active_duration_ms: Option<u64>,
    use_dop: bool,
) -> Result<(PcmFormat, RingProgress, WorkerWire)> {
    if plan.format.sample_rate == 0 || plan.format.channels == 0 {
        return Err(LekisError::invalid(
            "exclusive output reported an empty pcm format",
        ));
    }
    let (writer, mut source, progress) = ring_buffer_of::<i32>(
        buffer_capacity(plan.format, BUFFER_MS),
        plan.format.channels,
    );
    let meter_mode = if use_dop {
        NativeMeterMode::SkipDop
    } else if native == NativeSampleFormat::Float32 {
        NativeMeterMode::Float32Bits
    } else {
        NativeMeterMode::Int32
    };
    source = source
        .with_sample_rate(plan.format.sample_rate)
        .with_native_meter_mode(meter_mode);
    if let Some(meter) = meter {
        source = source.with_meter(meter);
    }
    if let Some(spectrum) = spectrum {
        source = source.with_spectrum(spectrum);
    }
    let actual = output.start_native(device_id, content_format, native, Box::new(source))?;
    let wire = WorkerWire::Native {
        writer,
        progress: progress.clone(),
        timeline,
        active_track_id,
        active_format: actual,
        active_native: native,
        active_duration_ms,
        use_dop,
    };
    Ok((actual, progress, wire))
}

impl Drop for Session {
    fn drop(&mut self) {
        self.stop();
    }
}

/// 解码线程当前正在解的一首。
struct ActiveTrack {
    track_id: TrackId,
    props: AudioProps,
    decoder: Box<dyn Decoder>,
    converter: Option<FormatConverter>,
    format: PcmFormat,
    duration_ms: Option<u64>,
    gain_db: Option<f32>,
    gain_linear: f32,
}

/// 已经预装好、等当前曲目 EOF 就接上的下一首。
struct PreparedTrack {
    /// 引擎侧序号：拼接前再核对一次，防止队列被改过还播旧歌。
    token: u64,
    track_id: TrackId,
    props: AudioProps,
    decoder: Box<dyn Decoder>,
    converter: PreparedConverter,
    format: PcmFormat,
    duration_ms: Option<u64>,
    gain_db: Option<f32>,
    gain_linear: f32,
}

/// 预装线程的返回结果。
struct PreparedResult {
    token: u64,
    result: Result<PreparedTrack>,
}

/// 下一首使用哪个转换级。
enum PreparedConverter {
    /// 内容格式和当前曲目相同：沿用当前转换级（连重采样器的 overlap 一起复用，
    /// 边界处完全连续，不丢一个样本）。
    Reuse,
    /// 内容格式不同，但新曲目格式就是设备格式：直通。
    Direct,
    /// 内容格式不同：新建转换级。
    Convert(Box<FormatConverter>),
}

/// 解码线程主循环。
///
/// 当前曲目 EOF 时，如果下一首已经预装好，就在**同一条环形缓冲**里直接接着写，
/// 输出流和会话都不重建（PLY-01）。只有拿不到预装（关闭无缝、解析失败、坏文件、
/// 队列被改）时才把 EOF 报给引擎，退回「重建会话」的有缝路径。
// 这里是内部装配函数，参数多但都是解码线程必须的上下文；拆结构体反而更吵。
/// 正在进行中的交叉淡入淡出状态（解码线程独占，无锁）。
struct ActiveCrossfade {
    next: ActiveTrack,
    mixer: CrossfadeMixer,
    /// 预留给下一首的设备格式样本暂存区。
    incoming_buf: Vec<f32>,
    incoming_converted: Vec<f32>,
    incoming_queue: Vec<f32>,
    outgoing_eof: bool,
    incoming_eof: bool,
    /// 已经向 `TrackTimeline` 推送了下一首的可听边界。
    boundary_pushed: bool,
    /// 下一首已被混音器消耗的设备帧数（用于边界的起始内容时间）。
    incoming_frames: u64,
}

/// 设备帧数换算为毫秒（下一首在交叉淡变中已播放的内容时间）。
fn frames_to_ms(frames: u64, sample_rate: u32) -> u64 {
    frames.saturating_mul(1_000) / u64::from(sample_rate.max(1))
}

/// 把一块设备格式 PCM 送过倍速 / 变调 / 跳过静音处理器。
///
/// 旁路（1.0×、0 半音、关闭跳过静音且内部无残留）时零拷贝原样返回 `input`；
/// 返回 `None` 表示处理器仍在积攒窗口，本块暂无输出。
fn run_tempo<'a>(
    input: &'a mut [f32],
    stretched: &'a mut Vec<f32>,
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
) -> Option<&'a mut [f32]> {
    if tempo.is_bypass() && !tempo_proc.has_buffered() {
        return Some(input);
    }
    tempo_proc.process(input, stretched, tempo);
    if stretched.is_empty() {
        None
    } else {
        Some(stretched.as_mut_slice())
    }
}

/// 追踪后台预装线程与结果通道：在 `EvictNext` 或 `stop_releasing` 退出时同步 join 指定曲目的预装线程，
/// 确保 Windows 上删除文件前不会残留后台线程持有的文件句柄。
struct PreparingTracker<R> {
    threads: Vec<(TrackId, std::thread::JoinHandle<()>)>,
    rx: Receiver<R>,
    releasing_track: Arc<Mutex<Option<TrackId>>>,
}

impl<R> PreparingTracker<R> {
    fn new(rx: Receiver<R>, releasing_track: Arc<Mutex<Option<TrackId>>>) -> Self {
        Self {
            threads: Vec::new(),
            rx,
            releasing_track,
        }
    }

    fn reap_finished(&mut self) -> bool {
        let mut reaped = false;
        let mut i = 0;
        while i < self.threads.len() {
            if self.threads[i].1.is_finished() {
                let (_, handle) = self.threads.swap_remove(i);
                let _ = handle.join();
                reaped = true;
            } else {
                i += 1;
            }
        }
        reaped
    }

    fn push(&mut self, track_id: TrackId, handle: std::thread::JoinHandle<()>) {
        // 不在此处提前 reap 已结束线程：必须在 Step 0 中先 reap 再同轮排空 `prepare_rx`，
        // 避免刚完成预装、结果仍留在 `prepare_rx` 中的曲目提前从 `tracked_next` 消失导致漏驱逐。
        self.threads.push((track_id, handle));
    }

    fn try_recv(&self) -> std::result::Result<R, TryRecvError> {
        self.rx.try_recv()
    }

    fn recv_timeout(&self, timeout: Duration) -> std::result::Result<R, mpsc::RecvTimeoutError> {
        self.rx.recv_timeout(timeout)
    }

    fn track_ids(&self) -> Vec<TrackId> {
        self.threads.iter().map(|(id, _)| *id).collect()
    }

    fn join_track(&mut self, track_id: TrackId) -> bool {
        let mut joined = false;
        let mut i = 0;
        while i < self.threads.len() {
            if self.threads[i].0 == track_id {
                let (_, handle) = self.threads.swap_remove(i);
                let _ = handle.join();
                joined = true;
            } else {
                i += 1;
            }
        }
        joined
    }
}

impl<R> Drop for PreparingTracker<R> {
    fn drop(&mut self) {
        let target = self.releasing_track.lock().ok().and_then(|g| *g);
        if let Some(track_id) = target {
            self.join_track(track_id);
        }
        while self.rx.try_recv().is_ok() {}
    }
}

#[allow(clippy::too_many_arguments)]
fn decode_loop(
    mut active: ActiveTrack,
    initial_position_ms: u64,
    ctx: &mut WorkerCtx,
    commands: Receiver<WorkerCmd>,
    device_format: PcmFormat,
    handle: Handle,
    prepare_tx: Sender<PreparedResult>,
    prepare_rx: Receiver<PreparedResult>,
    equalizer: &mut ParametricEq,
    crossfade: &CrossfadeControl,
    tempo: &TempoControl,
    fx: &DspFxControl,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let device_channels = usize::from(device_format.channels.max(1));
    let mut buffer: Vec<f32> = Vec::with_capacity(device_channels * 4_096);
    let mut converted: Vec<f32> = Vec::with_capacity(device_channels * 8_192);
    let mut stretched: Vec<f32> = Vec::with_capacity(device_channels * 8_192);
    let mut mixed: Vec<f32> = Vec::with_capacity(device_channels * 8_192);
    let mut vocal = VocalAttenuator::new(device_format.sample_rate);
    let mut crossfeed = CrossfeedProcessor::new(device_format.sample_rate);
    let mut limiter = LookAheadLimiter::new(device_format.sample_rate, device_format.channels);
    let mut tempo_proc = TempoProcessor::new(device_format.sample_rate, device_format.channels);
    let mut loudness = LoudnessDetector::new(device_format.sample_rate, device_format.channels);
    let pump_threshold = device_channels * 1_024;

    let mut prepare_tracker = PreparingTracker::new(prepare_rx, ctx.releasing_track.clone());
    // 已经预装好、等当前曲目进入尾段或 EOF 的下一首。
    let mut prepared: Option<PreparedTrack> = None;
    let mut preparing_token: Option<u64> = None;
    // 当前正在进行的交叉淡入淡出混音（PLY-02）。
    let mut xfade: Option<ActiveCrossfade> = None;
    // 当前曲目已输出的设备帧数（用于估算距结尾的剩余时长，初始对齐 pre-start seek 位置，seek 时同步重置）。
    let mut active_device_frames: u64 =
        initial_position_ms.saturating_mul(u64::from(device_format.sample_rate)) / 1_000;
    // 暂停态 seek 后等待音频回调确认 flush 的握手序号：确认前暂停解码推样，避免新样本被清掉或 pushed 虚高。
    let mut pending_flush_seq: Option<u64> = None;
    // 曲目已解码至 EOF 并完成尾音排空，仅剩 `pending_pcm` 待恢复后推入环形缓冲。
    let mut eof_flushed = false;

    loop {
        if ctx.stop.load(Ordering::Relaxed) {
            return;
        }
        // 0) 先回收已结束的预装线程（join happens-after results.send），再同轮排空通道，
        // 保证不会有任何携带文件句柄的 `PreparedResult` 脱离 `tracked_next` 追踪。
        let mut prepare_changed = prepare_tracker.reap_finished();
        while let Ok(message) = prepare_tracker.try_recv() {
            prepare_changed = true;
            if preparing_token == Some(message.token) {
                preparing_token = None;
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            if message.token != token_now {
                // 队列已经改过 / 被取消：丢掉过期的预装结果。
                continue;
            }
            match message.result {
                Ok(track) => {
                    tracing::debug!(
                        target: "playback::gapless",
                        from = %active.track_id,
                        to = %track.track_id,
                        content_rate = track.format.sample_rate,
                        content_channels = track.format.channels,
                        device_rate = device_format.sample_rate,
                        device_channels = device_format.channels,
                        "next track pre-opened for gapless/crossfade"
                    );
                    prepared = Some(track);
                }
                Err(e) => {
                    tracing::warn!(
                        target: "playback::gapless",
                        error = %e,
                        "cannot pre-open next track; track boundary will fall back to a session restart"
                    );
                }
            }
        }
        if prepare_changed {
            let prep_ids = prepare_tracker.track_ids();
            ctx.sync_tracked_next(
                None,
                prepared.as_ref().map(|p| p.track_id),
                &prep_ids,
                xfade.as_ref().map(|cf| cf.next.track_id),
                xfade.as_ref().map(|_| active.track_id),
            );
        }

        // 1) 处理控制命令（seek / 预装 / 取消预装 / 同步驱逐 / stop）。
        loop {
            match commands.try_recv() {
                Ok(WorkerCmd::Seek(ms)) => {
                    ctx.seen_seek_epoch = ctx.seek_epoch.load(Ordering::Acquire);
                    ctx.clear_pending_pcm();
                    eof_flushed = false;
                    // 交叉淡变后半段（boundary_pushed == true）UI 和时间轴已切到下一首：
                    // 先把 active 晋升为 cf.next，确保 seek 作用于听得见的那一首而非已淡出的旧歌。
                    if let Some(cf) = xfade.take() {
                        if cf.boundary_pushed {
                            active = cf.next;
                        }
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        None,
                        None,
                    );
                    if let Some(outcome) = apply_seek(
                        &mut *active.decoder,
                        ctx,
                        ms,
                        active.track_id,
                        active.duration_ms,
                        active.format,
                    ) {
                        pending_flush_seq = outcome.pending_flush;
                        active_device_frames = outcome
                            .actual_ms
                            .saturating_mul(u64::from(device_format.sample_rate))
                            / 1_000;
                        // seek 后重采样器里的 overlap 和残留样本都是上一段的，必须清掉；
                        // 若曲目先前已在 EOF 尾音阶段排空并消费了转换器，且内容格式与设备格式不同，须重新建回。
                        if let Some(converter) = active.converter.as_mut() {
                            converter.reset();
                        } else if active.format != device_format {
                            active.converter = FormatConverter::new(active.format, device_format)
                                .ok()
                                .flatten();
                        }
                        // 滤波器与限幅器前瞻历史同样属于上一段音频，清掉避免 seek 后的爆音。
                        equalizer.reset();
                        vocal.reset();
                        crossfeed.reset();
                        limiter.reset();
                        tempo_proc.reset();
                        loudness.reset();
                    }
                }
                Ok(WorkerCmd::QueueNext { media, token }) => {
                    prepared = None;
                    preparing_token = Some(token);
                    let media = *media;
                    let target_track_id = media.track_id;
                    // 若正在交叉淡变（A -> B），新预装的 C 紧跟 B 而非 A，需按 B 的格式决定是否复用转换器。
                    let content_format = xfade
                        .as_ref()
                        .map(|cf| cf.next.format)
                        .unwrap_or(active.format);
                    let handle = handle.clone();
                    let results = prepare_tx.clone();
                    let spawned = std::thread::Builder::new()
                        .name("lekis-prepare".to_string())
                        .spawn(move || {
                            let result =
                                prepare_next(&media, token, content_format, device_format, &handle);
                            let _ = results.send(PreparedResult { token, result });
                        });
                    match spawned {
                        Ok(join) => {
                            prepare_tracker.push(target_track_id, join);
                            tracing::debug!(
                                target: "playback::gapless",
                                token,
                                "next track queued for gapless playback"
                            );
                        }
                        Err(e) => {
                            tracing::warn!(
                                target: "playback::gapless",
                                error = %e,
                                "cannot spawn pre-open thread; track boundary will fall back to a session restart"
                            );
                        }
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        Some(token),
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        xfade.as_ref().map(|cf| cf.next.track_id),
                        xfade.as_ref().map(|_| active.track_id),
                    );
                }
                Ok(WorkerCmd::ClearNext) => {
                    prepared = None;
                    preparing_token = None;
                    // 交叉淡变后半段（boundary_pushed == true）下一首已可听：保留 xfade 收尾，
                    // 仅取消后续预装，避免杀掉正在听的下一首并倒回旧歌。
                    if xfade.as_ref().is_some_and(|cf| !cf.boundary_pushed) {
                        xfade = None;
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        None,
                        &prep_ids,
                        xfade.as_ref().map(|cf| cf.next.track_id),
                        xfade.as_ref().map(|_| active.track_id),
                    );
                    tracing::debug!(target: "playback::gapless", "gapless next track cleared");
                }
                Ok(WorkerCmd::EvictNext { track_id, ack }) => {
                    ctx.seen_evict_epoch = ctx.evict_epoch.load(Ordering::Acquire);
                    let mut evicted = false;
                    if prepared.as_ref().is_some_and(|p| p.track_id == track_id) {
                        prepared = None;
                        preparing_token = None;
                        evicted = true;
                    }
                    if prepare_tracker.join_track(track_id) {
                        evicted = true;
                    }
                    // 无条件扫描并清理 `prepare_rx` 中可能已由先前结束的预装线程送入的结果句柄。
                    let mut kept = Vec::new();
                    while let Ok(msg) = prepare_tracker.try_recv() {
                        if msg
                            .result
                            .as_ref()
                            .is_ok_and(|track| track.track_id == track_id)
                        {
                            evicted = true;
                            if preparing_token == Some(msg.token) {
                                preparing_token = None;
                            }
                        } else {
                            kept.push(msg);
                        }
                    }
                    for msg in kept {
                        let _ = prepare_tx.send(msg);
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        xfade.as_ref().map(|cf| cf.next.track_id),
                        xfade.as_ref().map(|_| active.track_id),
                    );
                    let held_active = active.track_id == track_id
                        || xfade
                            .as_ref()
                            .is_some_and(|cf| cf.next.track_id == track_id);
                    let outcome = if held_active {
                        EvictWorkerOutcome::HeldByActive
                    } else {
                        EvictWorkerOutcome::Cleared { evicted }
                    };
                    let _ = ack.send(outcome);
                }
                Ok(WorkerCmd::Stop) | Err(TryRecvError::Disconnected) => return,
                Err(TryRecvError::Empty) => break,
            }
        }

        // 1.5) 暂停态 seek 尚未被回调确认清空：暂缓继续解码写缓冲，防止新样本被延迟清空误删。
        if let Some(seq) = pending_flush_seq {
            if ctx.progress.is_flush_acked(seq) {
                ctx.progress.reset_samples();
                ctx.clear_spatial_silence_spans();
                pending_flush_seq = None;
            } else {
                std::thread::sleep(PUMP_INTERVAL);
                continue;
            }
        }

        // 1.75) 若上次因 `EvictNext` 唤醒暂存了未写完的样本尾部，优先无损排空。
        if !ctx.drain_pending_pcm() {
            std::thread::sleep(PUMP_INTERVAL);
            continue;
        }
        if eof_flushed {
            if ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                std::thread::sleep(PUMP_INTERVAL);
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        // 2) 缓冲快满了就等消费者腾地方。
        if ctx.writer.vacant_len() < pump_threshold {
            std::thread::sleep(PUMP_INTERVAL);
            continue;
        }

        // 2.5) PLY-02：如果正在交叉淡入淡出，同时解码当前曲目与下一首并按等功率曲线混音。
        if let Some(mut cf) = xfade.take() {
            let vol_bits = ctx.volume.load(Ordering::Acquire);
            // 解出一块 outgoing（如果还没 EOF）。
            let outgoing_slice: &[f32] = if !cf.outgoing_eof {
                buffer.clear();
                match active.decoder.decode_next(&mut buffer) {
                    Ok(true) if !buffer.is_empty() => {
                        sync_active_format(&mut active, device_format);
                        apply_gain(
                            &mut buffer,
                            active.gain_linear,
                            vol_bits,
                            active.format.channels.max(1),
                        );
                        match active.converter.as_mut() {
                            Some(conv) => {
                                converted.clear();
                                conv.process(&buffer, &mut converted);
                                &converted
                            }
                            None => &buffer,
                        }
                    }
                    Ok(true) => &[],
                    Ok(false) | Err(_) => {
                        cf.outgoing_eof = true;
                        &[]
                    }
                }
            } else {
                &[]
            };

            let target_samples = if !outgoing_slice.is_empty() {
                outgoing_slice.len()
            } else {
                (cf.mixer.remaining_frames().min(2_048)) * device_channels
            };

            // 补足 incoming_queue 到至少 target_samples（除非下一首也 EOF）。
            while !cf.incoming_eof && cf.incoming_queue.len() < target_samples {
                cf.incoming_buf.clear();
                match cf.next.decoder.decode_next(&mut cf.incoming_buf) {
                    Ok(true) if !cf.incoming_buf.is_empty() => {
                        sync_active_format(&mut cf.next, device_format);
                        apply_gain(
                            &mut cf.incoming_buf,
                            cf.next.gain_linear,
                            vol_bits,
                            cf.next.format.channels.max(1),
                        );
                        match cf.next.converter.as_mut() {
                            Some(conv) => {
                                cf.incoming_converted.clear();
                                conv.process(&cf.incoming_buf, &mut cf.incoming_converted);
                                cf.incoming_queue.extend_from_slice(&cf.incoming_converted);
                            }
                            None => cf.incoming_queue.extend_from_slice(&cf.incoming_buf),
                        }
                    }
                    Ok(true) => {}
                    Ok(false) | Err(_) => {
                        cf.incoming_eof = true;
                        break;
                    }
                }
            }

            let in_take = cf.incoming_queue.len().min(target_samples);
            mixed.clear();
            let consumed_frames =
                cf.mixer
                    .mix_chunk(outgoing_slice, &cf.incoming_queue[..in_take], &mut mixed);
            let consumed_samples = consumed_frames * device_channels;
            let drain_in = consumed_samples.min(cf.incoming_queue.len());
            cf.incoming_queue.drain(..drain_in);
            // 本块之前下一首已经混进缓冲的帧数 = 边界处下一首的起始内容位置。
            let incoming_before = cf.incoming_frames;
            cf.incoming_frames = cf
                .incoming_frames
                .saturating_add((drain_in / device_channels) as u64);

            if !mixed.is_empty() {
                // 在交叉淡入淡出到达中点（50%）时登记下一首的可听边界，UI 同步切到下一首。
                // 此时下一首已经播了约一半过渡时长，边界的起始位置必须计入这段，
                // 否则进度条会落后实际声音 `crossfade_ms / 2`。
                if !cf.boundary_pushed && cf.mixer.progress() >= 0.5 {
                    let start_pushed = ctx
                        .progress
                        .pushed_samples()
                        .saturating_add(ctx.pending_pcm_len() as u64);
                    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
                    let base_ms = frames_to_ms(incoming_before, device_format.sample_rate);
                    ctx.timeline.push_boundary_with_meta(
                        start_pushed,
                        cf.next.track_id,
                        cf.next.duration_ms,
                        cf.next.format,
                        splice_count,
                        base_ms,
                        TrackSignalMeta {
                            props: cf.next.props.clone(),
                            replaygain_db: cf.next.gain_db,
                        },
                    );
                    ctx.eof.store(false, Ordering::Release);
                    cf.boundary_pushed = true;
                }
                // 交叉淡变期间同样走倍速 / 变调，避免过渡时突然掉回 1.0×。
                if let Some(out) = run_tempo(&mut mixed, &mut stretched, &mut tempo_proc, tempo) {
                    emit_pcm_chunk(
                        out,
                        device_format,
                        equalizer,
                        &mut vocal,
                        &mut crossfeed,
                        fx,
                        &mut limiter,
                        ctx,
                        tap,
                    );
                }
                if ctx.stop.load(Ordering::Relaxed) {
                    return;
                }
            }

            if cf.mixer.is_finished() || (cf.outgoing_eof && cf.incoming_eof) {
                // 过渡结束：确保边界已经推入，再无缝把 active 切到 next。
                if !cf.boundary_pushed {
                    let start_pushed = ctx
                        .progress
                        .pushed_samples()
                        .saturating_add(ctx.pending_pcm_len() as u64);
                    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
                    let base_ms = frames_to_ms(cf.incoming_frames, device_format.sample_rate);
                    ctx.timeline.push_boundary_with_meta(
                        start_pushed,
                        cf.next.track_id,
                        cf.next.duration_ms,
                        cf.next.format,
                        splice_count,
                        base_ms,
                        TrackSignalMeta {
                            props: cf.next.props.clone(),
                            replaygain_db: cf.next.gain_db,
                        },
                    );
                    ctx.eof.store(false, Ordering::Release);
                }
                // 把 incoming_queue 里已经多解出来的部分原样推出去，保证下一首逐样本连续。
                if !cf.incoming_queue.is_empty() {
                    let mut rem = std::mem::take(&mut cf.incoming_queue);
                    cf.incoming_frames = cf
                        .incoming_frames
                        .saturating_add((rem.len() / device_channels) as u64);
                    if let Some(out) = run_tempo(&mut rem, &mut stretched, &mut tempo_proc, tempo) {
                        emit_pcm_chunk(
                            out,
                            device_format,
                            equalizer,
                            &mut vocal,
                            &mut crossfeed,
                            fx,
                            &mut limiter,
                            ctx,
                            tap,
                        );
                    }
                    if ctx.stop.load(Ordering::Relaxed) {
                        return;
                    }
                }
                let incoming_frames = cf.incoming_frames;
                active = cf.next;
                // 下一首已播帧数 = 交叉淡变期间及收尾时已推出的全部下一首帧。
                active_device_frames = incoming_frames;
                loudness.reset();
                let prep_ids = prepare_tracker.track_ids();
                ctx.sync_tracked_next(
                    None,
                    prepared.as_ref().map(|p| p.track_id),
                    &prep_ids,
                    None,
                    None,
                );
                tracing::info!(
                    target: "playback::crossfade",
                    track = %active.track_id,
                    "crossfade completed"
                );
            } else {
                xfade = Some(cf);
            }
            continue;
        }

        // 3) 解一块，套上增益/限幅，转成设备格式，写进环形缓冲。
        buffer.clear();
        let at_end = match active.decoder.decode_next(&mut buffer) {
            Ok(true) => false,
            Ok(false) => true,
            Err(e) => {
                // 坏包/坏文件不阻塞播放：记录后当作本曲结束，能接下一首就接。
                tracing::warn!(target: "playback", error = %e, "decode failed, ending track");
                true
            }
        };

        if at_end {
            // 若下一首预装线程仍在后台打开且无缝开启，短暂等待其完成，避免短曲目在高负载下错失拼接。
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let gapless = crossfade.gapless();
            if prepared.is_none() && preparing_token == Some(token_now) && gapless {
                if let Ok(message) = prepare_tracker.recv_timeout(Duration::from_millis(120)) {
                    if preparing_token == Some(message.token) {
                        preparing_token = None;
                    }
                    if message.token == ctx.next_token.load(Ordering::Acquire) {
                        if let Ok(track) = message.result {
                            prepared = Some(track);
                        }
                    }
                }
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let fresh = prepared
                .as_ref()
                .is_some_and(|track| track.token == token_now);
            // 关闭无缝播放（`playback.gapless = false`）：预装只是给交叉淡入淡出用的，
            // EOF 时不做样本级拼接。丢掉预装，让这一首自然播完、缓冲放空，
            // 引擎看到 `finished()` 后重新开流播下一首（正常的换曲间隔）。
            if fresh && !gapless {
                tracing::debug!(
                    target: "playback::gapless",
                    track = %active.track_id,
                    "gapless playback disabled; not splicing the pre-opened next track at EOF"
                );
                prepared = None;
            }
            if fresh && gapless {
                if let Some(next) = prepared.take() {
                    if splice_next(
                        &mut active,
                        next,
                        ctx,
                        device_format,
                        &mut converted,
                        &mut stretched,
                        &mut tempo_proc,
                        tempo,
                        equalizer,
                        &mut vocal,
                        &mut crossfeed,
                        fx,
                        &mut limiter,
                        tap,
                    ) {
                        active_device_frames = 0;
                        loudness.reset();
                        let prep_ids = prepare_tracker.track_ids();
                        ctx.sync_tracked_next(None, None, &prep_ids, None, None);
                        continue;
                    }
                    // 停止标志在拼接过程中被置位：直接收尾。
                    return;
                }
            }
            // 没有可用的下一首：依次排空转换器尾巴、变速/变调处理器残留与前瞻限幅器尾音，再报 EOF。
            flush_converter_tail(
                &mut active,
                ctx,
                device_format,
                &mut stretched,
                &mut tempo_proc,
                tempo,
                equalizer,
                &mut vocal,
                &mut crossfeed,
                fx,
                &mut limiter,
                tap,
            );
            flush_tempo_tail(
                &mut tempo_proc,
                tempo,
                &mut stretched,
                device_format,
                equalizer,
                &mut vocal,
                &mut crossfeed,
                fx,
                &mut limiter,
                ctx,
                tap,
            );
            flush_limiter_tail(&mut limiter, device_format, ctx, tap);
            if ctx.has_pending_pcm()
                || ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                // 暂停态下被 `EvictNext` / `Seek` 唤醒导致部分 EOF 尾音暂存在 `pending_pcm`，
                // 或尚有控制命令待处理：回到主循环立刻响应命令，等恢复后由 Step 1.75 无损排空再标记 EOF。
                eof_flushed = true;
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        if buffer.is_empty() {
            continue;
        }
        // 解码器可能在首帧或流中途修正真实采样率 / 声道数（例如容器头缺失或切换单双声道），
        // 在增益与重采样之前同步重建转换级，避免按错误格式播放导致倍速变调。
        if active.decoder.format() != active.format {
            flush_converter_tail(
                &mut active,
                ctx,
                device_format,
                &mut stretched,
                &mut tempo_proc,
                tempo,
                equalizer,
                &mut vocal,
                &mut crossfeed,
                fx,
                &mut limiter,
                tap,
            );
            sync_active_format(&mut active, device_format);
        }
        let content_channels = active.format.channels.max(1);
        apply_gain(
            &mut buffer,
            active.gain_linear,
            ctx.volume.load(Ordering::Acquire),
            content_channels,
        );
        // 重采样在解码线程上做，实时回调只拿已经转好的设备格式样本。
        let to_push: &mut [f32] = match active.converter.as_mut() {
            Some(converter) => {
                converted.clear();
                converter.process(&buffer, &mut converted);
                &mut converted
            }
            None => &mut buffer,
        };
        if to_push.is_empty() {
            continue;
        }
        let pushed_frames = (to_push.len() / device_channels) as u64;
        active_device_frames = active_device_frames.saturating_add(pushed_frames);

        // PLY-02：检查是否到达交叉淡入淡出触发点。
        let cf_ms = crossfade.duration_ms();
        let smart_silence = crossfade.smart_silence();
        if cf_ms > 0 {
            if smart_silence {
                loudness.feed(to_push);
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let has_fresh_next = prepared
                .as_ref()
                .is_some_and(|track| track.token == token_now);
            if has_fresh_next {
                if let Some(dur_ms) = active.duration_ms {
                    // 短于 2 倍过渡时长的曲目不做交叉淡变，避免整首歌被吞掉。
                    if dur_ms > u64::from(cf_ms).saturating_mul(2) {
                        let elapsed_ms = active_device_frames.saturating_mul(1_000)
                            / u64::from(device_format.sample_rate.max(1));
                        let remaining_ms = dur_ms.saturating_sub(elapsed_ms);
                        let trigger_by_time = remaining_ms <= u64::from(cf_ms);
                        let trigger_by_silence = smart_silence
                            && remaining_ms <= u64::from(cf_ms).saturating_add(3_000)
                            && loudness.is_trailing_silence(150);
                        if trigger_by_time || trigger_by_silence {
                            if let Some(next_prep) = prepared.take() {
                                let next_conv = match next_prep.converter {
                                    PreparedConverter::Reuse => {
                                        FormatConverter::new(next_prep.format, device_format)
                                            .ok()
                                            .flatten()
                                    }
                                    PreparedConverter::Direct => None,
                                    PreparedConverter::Convert(c) => Some(*c),
                                };
                                let next_active = ActiveTrack {
                                    track_id: next_prep.track_id,
                                    props: next_prep.props,
                                    decoder: next_prep.decoder,
                                    converter: next_conv,
                                    format: next_prep.format,
                                    duration_ms: next_prep.duration_ms,
                                    gain_db: next_prep.gain_db,
                                    gain_linear: next_prep.gain_linear,
                                };
                                let eff_ms = (remaining_ms as u32).min(cf_ms).max(100);
                                tracing::info!(
                                    target: "playback::crossfade",
                                    from = %active.track_id,
                                    to = %next_active.track_id,
                                    duration_ms = eff_ms,
                                    trigger_by_silence,
                                    "starting equal-power crossfade"
                                );
                                let next_track_id = next_active.track_id;
                                xfade = Some(ActiveCrossfade {
                                    next: next_active,
                                    mixer: CrossfadeMixer::new(
                                        device_format.sample_rate,
                                        device_format.channels,
                                        eff_ms,
                                    ),
                                    incoming_buf: Vec::with_capacity(device_channels * 4_096),
                                    incoming_converted: Vec::with_capacity(device_channels * 8_192),
                                    incoming_queue: Vec::with_capacity(device_channels * 8_192),
                                    outgoing_eof: false,
                                    incoming_eof: false,
                                    boundary_pushed: false,
                                    incoming_frames: 0,
                                });
                                // 同步登记淡出曲目与淡入曲目，确保交叉淡变后半段（timeline 已切至下一首）
                                // 驱逐淡出曲目时不会因快速短路漏关其仍被 active.decoder 占用的文件句柄。
                                let prep_ids = prepare_tracker.track_ids();
                                ctx.sync_tracked_next(
                                    None,
                                    None,
                                    &prep_ids,
                                    Some(next_track_id),
                                    Some(active.track_id),
                                );
                            }
                        }
                    }
                }
            }
        }

        // EQ 必须按设备采样率运行，所以放在重采样 / 声道映射之后；
        // 倍速不变调 / 跳过静音在 EQ 前运行（1.0× 且关闭跳过静音时完全旁路零开销）；
        // 限幅也放在 EQ 之后，才能拦住均衡器带来的正增益削波。
        let Some(final_push) = run_tempo(to_push, &mut stretched, &mut tempo_proc, tempo) else {
            continue;
        };
        emit_pcm_chunk(
            final_push,
            device_format,
            equalizer,
            &mut vocal,
            &mut crossfeed,
            fx,
            &mut limiter,
            ctx,
            tap,
        );
    }
}

/// 比特完美解码线程当前曲目状态。
struct NativeActiveTrack {
    track_id: TrackId,
    decoder: Box<dyn Decoder>,
    format: PcmFormat,
    native: NativeSampleFormat,
    duration_ms: Option<u64>,
    use_dop: bool,
}

/// 已验证与当前比特完美流完全同格式的下一首（可样本级无缝拼接）。
struct PreparedNativeTrack {
    token: u64,
    track_id: TrackId,
    props: AudioProps,
    decoder: Box<dyn Decoder>,
    format: PcmFormat,
    duration_ms: Option<u64>,
}

struct PreparedNativeResult {
    token: u64,
    result: Result<Option<PreparedNativeTrack>>,
}

/// 比特完美解码循环（PLY-05 + 同格式样本级无缝拼接）。
///
/// - **不**套 ReplayGain、音量、EQ、交叉馈送、平衡或限幅器，也**不**重采样；
/// - 预装的下一首若采样率、位深（`NativeSampleFormat`）、声道数及 DoP 状态与当前流完全一致，
///   EOF 时直接在同一条 `i32` 环形缓冲无缝拼接，不重启独占设备；
/// - 若下一首格式不同，安全放弃预装并在 EOF 通知引擎重启会话重新协商硬件格式。
fn decode_loop_native(
    mut active: NativeActiveTrack,
    ctx: &mut WorkerCtx<i32>,
    commands: Receiver<WorkerCmd>,
    handle: Handle,
    crossfade: &CrossfadeControl,
    fx: &DspFxControl,
) {
    let channels = active.format.channels.max(1);
    let mut buffer: Vec<i32> = Vec::with_capacity(usize::from(channels) * 4_096);
    let pump_threshold = usize::from(channels) * 1_024;
    let (prepare_tx, prepare_rx) = mpsc::channel::<PreparedNativeResult>();
    let mut prepare_tracker = PreparingTracker::new(prepare_rx, ctx.releasing_track.clone());
    let mut prepared: Option<PreparedNativeTrack> = None;
    let mut preparing_token: Option<u64> = None;
    let mut pending_flush_seq: Option<u64> = None;
    let mut eof_flushed = false;

    loop {
        if ctx.stop.load(Ordering::Relaxed) {
            return;
        }
        // 0) 先回收已结束的比特完美预装线程，再同轮排空结果通道，避免句柄脱离 `tracked_next`。
        let mut prepare_changed = prepare_tracker.reap_finished();
        while let Ok(msg) = prepare_tracker.try_recv() {
            prepare_changed = true;
            if preparing_token == Some(msg.token) {
                preparing_token = None;
            }
            if msg.token != ctx.next_token.load(Ordering::Acquire) {
                continue;
            }
            match msg.result {
                Ok(Some(track)) => {
                    tracing::debug!(
                        target: "playback::gapless",
                        from = %active.track_id,
                        to = %track.track_id,
                        rate = track.format.sample_rate,
                        channels = track.format.channels,
                        native = ?active.native,
                        dop = active.use_dop,
                        "bit-perfect next track matches exact format; armed for gapless splice"
                    );
                    prepared = Some(track);
                }
                Ok(None) => {
                    prepared = None;
                }
                Err(e) => {
                    tracing::warn!(
                        target: "playback::gapless",
                        error = %e,
                        "bit-perfect pre-open failed; will restart stream at EOF"
                    );
                }
            }
        }
        if prepare_changed {
            let prep_ids = prepare_tracker.track_ids();
            ctx.sync_tracked_next(
                None,
                prepared.as_ref().map(|p| p.track_id),
                &prep_ids,
                None,
                None,
            );
        }

        // 1) 控制命令。
        loop {
            match commands.try_recv() {
                Ok(WorkerCmd::Seek(ms)) => {
                    ctx.seen_seek_epoch = ctx.seek_epoch.load(Ordering::Acquire);
                    ctx.clear_pending_pcm();
                    eof_flushed = false;
                    if let Some(outcome) = apply_seek_native(&mut *active.decoder, ctx, ms) {
                        pending_flush_seq = outcome.pending_flush;
                    }
                }
                Ok(WorkerCmd::QueueNext { media, token }) => {
                    prepared = None;
                    preparing_token = Some(token);
                    let media = *media;
                    let target_track_id = media.track_id;
                    let expected_fmt = active.format;
                    let expected_native = active.native;
                    let expected_dop = active.use_dop;
                    let dop_enabled = fx.dop_enabled();
                    let h = handle.clone();
                    let tx = prepare_tx.clone();
                    if let Ok(join) = std::thread::Builder::new()
                        .name("lekis-prepare-native".to_string())
                        .spawn(move || {
                            let res = prepare_next_native(
                                &media,
                                token,
                                expected_fmt,
                                expected_native,
                                expected_dop,
                                dop_enabled,
                                &h,
                            );
                            let _ = tx.send(PreparedNativeResult { token, result: res });
                        })
                    {
                        prepare_tracker.push(target_track_id, join);
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        Some(token),
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        None,
                        None,
                    );
                }
                Ok(WorkerCmd::ClearNext) => {
                    prepared = None;
                    preparing_token = None;
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(None, None, &prep_ids, None, None);
                }
                Ok(WorkerCmd::EvictNext { track_id, ack }) => {
                    ctx.seen_evict_epoch = ctx.evict_epoch.load(Ordering::Acquire);
                    let mut evicted = false;
                    if prepared.as_ref().is_some_and(|p| p.track_id == track_id) {
                        prepared = None;
                        preparing_token = None;
                        evicted = true;
                    }
                    if prepare_tracker.join_track(track_id) {
                        evicted = true;
                    }
                    let mut kept = Vec::new();
                    while let Ok(msg) = prepare_tracker.try_recv() {
                        if msg
                            .result
                            .as_ref()
                            .ok()
                            .and_then(|o| o.as_ref())
                            .is_some_and(|track| track.track_id == track_id)
                        {
                            evicted = true;
                            if preparing_token == Some(msg.token) {
                                preparing_token = None;
                            }
                        } else {
                            kept.push(msg);
                        }
                    }
                    for msg in kept {
                        let _ = prepare_tx.send(msg);
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        None,
                        None,
                    );
                    let outcome = if active.track_id == track_id {
                        EvictWorkerOutcome::HeldByActive
                    } else {
                        EvictWorkerOutcome::Cleared { evicted }
                    };
                    let _ = ack.send(outcome);
                }
                Ok(WorkerCmd::Stop) | Err(TryRecvError::Disconnected) => return,
                Err(TryRecvError::Empty) => break,
            }
        }

        // 1.5) 暂停态 seek 等待回调确认清空后再继续解码写缓冲。
        if let Some(seq) = pending_flush_seq {
            if ctx.progress.is_flush_acked(seq) {
                ctx.progress.reset_samples();
                pending_flush_seq = None;
            } else {
                std::thread::sleep(PUMP_INTERVAL);
                continue;
            }
        }

        // 1.75) 若上次因 `EvictNext` 唤醒暂存了未写完的样本尾部，优先无损排空。
        if !ctx.drain_pending_pcm() {
            std::thread::sleep(PUMP_INTERVAL);
            continue;
        }
        if eof_flushed {
            if ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                std::thread::sleep(PUMP_INTERVAL);
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        // 2) 缓冲快满了就等消费者腾地方。
        if ctx.writer.vacant_len() < pump_threshold {
            std::thread::sleep(PUMP_INTERVAL);
            continue;
        }

        // 3) 解一块原生样本，原样写进 i32 环形缓冲。
        buffer.clear();
        let at_end = match active.decoder.decode_next_native(&mut buffer) {
            Ok(true) => false,
            Ok(false) => true,
            Err(e) => {
                tracing::warn!(target: "playback", error = %e, "native decode failed, ending track");
                true
            }
        };

        if at_end {
            // 若下一首预装线程正在后台打开且尚未超时，短暂等待避免短曲目错失同格式拼接。
            let token_now = ctx.next_token.load(Ordering::Acquire);
            if prepared.is_none() && preparing_token == Some(token_now) && crossfade.gapless() {
                if let Ok(msg) = prepare_tracker.recv_timeout(Duration::from_millis(120)) {
                    if preparing_token == Some(msg.token) {
                        preparing_token = None;
                    }
                    if msg.token == ctx.next_token.load(Ordering::Acquire) {
                        if let Ok(Some(track)) = msg.result {
                            prepared = Some(track);
                        }
                    }
                }
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let fresh = prepared.as_ref().is_some_and(|t| t.token == token_now);
            if fresh && crossfade.gapless() {
                if let Some(next) = prepared.take() {
                    let start_pushed = ctx
                        .progress
                        .pushed_samples()
                        .saturating_add(ctx.pending_pcm_len() as u64);
                    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
                    let generation = ctx.timeline.push_boundary_with_meta(
                        start_pushed,
                        next.track_id,
                        next.duration_ms,
                        next.format,
                        splice_count,
                        0,
                        TrackSignalMeta {
                            props: next.props,
                            replaygain_db: None,
                        },
                    );
                    ctx.eof.store(false, Ordering::Release);
                    tracing::info!(
                        target: "playback::gapless",
                        from = %active.track_id,
                        to = %next.track_id,
                        splice_sample = start_pushed,
                        generation,
                        splice_count,
                        bit_perfect = true,
                        "bit-perfect gapless splice: exact format match in same exclusive stream"
                    );
                    active.track_id = next.track_id;
                    active.decoder = next.decoder;
                    active.format = next.format;
                    active.duration_ms = next.duration_ms;
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(None, None, &prep_ids, None, None);
                    continue;
                }
            }
            if ctx.has_pending_pcm()
                || ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                eof_flushed = true;
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        if buffer.is_empty() {
            continue;
        }
        ctx.push_samples(&buffer);
    }
}

/// 预装比特完美下一首：仅当采样率、位深、声道数与 DoP 模式精确匹配时才返回 `Ok(Some(...))`。
fn prepare_next_native(
    media: &MediaSource,
    token: u64,
    expected_format: PcmFormat,
    expected_native: NativeSampleFormat,
    expected_dop: bool,
    dop_enabled: bool,
    handle: &Handle,
) -> Result<Option<PreparedNativeTrack>> {
    let mut decoder = open_decoder(media, handle)?;
    let native = decoder.native_format();
    let matches = if expected_dop {
        if decoder.dop_format() == Some(expected_format) && native == Some(expected_native) {
            decoder.enable_dop()
        } else {
            false
        }
    } else if dop_enabled && decoder.dop_format().is_some() {
        // 当前流不是 DoP，而用户已开启 DoP 且下一首是 DSD：退出无缝拼接，让独占流重启以协商 DoP。
        false
    } else {
        decoder.format() == expected_format && native == Some(expected_native)
    };
    if !matches {
        tracing::debug!(
            target: "playback::gapless",
            track = %media.track_id,
            next_rate = decoder.format().sample_rate,
            next_channels = decoder.format().channels,
            next_native = ?native,
            expected_rate = expected_format.sample_rate,
            expected_channels = expected_format.channels,
            expected_native = ?expected_native,
            expected_dop,
            "bit-perfect next track differs in format; exclusive stream will restart at EOF"
        );
        return Ok(None);
    }
    let duration_ms = decoder
        .duration_ms()
        .or(Some(media.duration_hint_ms).filter(|hint| *hint > 0));
    let props = decoder.props().clone();
    Ok(Some(PreparedNativeTrack {
        token,
        track_id: media.track_id,
        props,
        decoder,
        format: expected_format,
        duration_ms,
    }))
}

/// 打开下一首并准备好它的转换级（在解码线程上调用，可以分配 / 做 IO）。
fn prepare_next(
    media: &MediaSource,
    token: u64,
    active_format: PcmFormat,
    device_format: PcmFormat,
    handle: &Handle,
) -> Result<PreparedTrack> {
    let decoder = open_decoder(media, handle)?;
    let format = decoder.format();
    if format.sample_rate == 0 || format.channels == 0 {
        return Err(LekisError::invalid(
            "next track reported an empty pcm format",
        ));
    }
    let duration_ms = decoder
        .duration_ms()
        .or(Some(media.duration_hint_ms).filter(|hint| *hint > 0));
    let converter = if format == active_format {
        PreparedConverter::Reuse
    } else {
        match FormatConverter::new(format, device_format)? {
            Some(converter) => PreparedConverter::Convert(Box::new(converter)),
            None => PreparedConverter::Direct,
        }
    };
    let props = decoder.props().clone();
    Ok(PreparedTrack {
        token,
        track_id: media.track_id,
        props,
        decoder,
        converter,
        format,
        duration_ms,
        gain_db: media.gain_db,
        gain_linear: media.gain_db.map(db_to_linear).unwrap_or(1.0),
    })
}

/// 把预装好的下一首接进同一条环形缓冲。返回 `false` 表示播放正在停止。
#[allow(clippy::too_many_arguments)]
fn splice_next(
    active: &mut ActiveTrack,
    next: PreparedTrack,
    ctx: &mut WorkerCtx,
    device_format: PcmFormat,
    converted: &mut Vec<f32>,
    stretched: &mut Vec<f32>,
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    tap: Option<&Arc<dyn AudioTap>>,
) -> bool {
    let format_changed = next.format != active.format;
    let (converter, mut flushed) = match next.converter {
        PreparedConverter::Reuse if !format_changed => (active.converter.take(), None),
        PreparedConverter::Reuse => {
            // 防御性校验：即使预装阶段误判 Reuse（例如交叉淡变或中途格式变更），也绝不复用不匹配的重采样器。
            let mut tail = Vec::new();
            if let Some(mut old) = active.converter.take() {
                old.finish(&mut tail);
            }
            let rebuilt = match FormatConverter::new(next.format, device_format) {
                Ok(converter) => converter,
                Err(e) => {
                    tracing::warn!(
                        target: "playback::resample",
                        error = %e,
                        "cannot rebuild format converter during gapless splice; playing without conversion"
                    );
                    None
                }
            };
            (rebuilt, Some(tail))
        }
        PreparedConverter::Direct => {
            let mut tail = Vec::new();
            if let Some(mut old) = active.converter.take() {
                old.finish(&mut tail);
            }
            (None, Some(tail))
        }
        PreparedConverter::Convert(converter) => {
            let mut tail = Vec::new();
            if let Some(mut old) = active.converter.take() {
                old.finish(&mut tail);
            }
            (Some(*converter), Some(tail))
        }
    };
    if let Some(tail) = flushed.as_mut() {
        if !tail.is_empty() {
            if let Some(out) = run_tempo(tail, stretched, tempo_proc, tempo) {
                emit_pcm_chunk(
                    out,
                    device_format,
                    equalizer,
                    vocal,
                    crossfeed,
                    fx,
                    limiter,
                    ctx,
                    tap,
                );
            }
            if ctx.stop.load(Ordering::Relaxed) {
                return false;
            }
        }
    }
    converted.clear();

    // 边界点加上限幅器前瞻延迟线及尚未排空的 `pending_pcm` 中的上一首尾音样本数。
    let latency_samples = limiter.buffered_samples() as u64;
    let start_pushed = ctx
        .progress
        .pushed_samples()
        .saturating_add(ctx.pending_pcm_len() as u64)
        .saturating_add(latency_samples);
    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
    let generation = ctx.timeline.push_boundary_with_meta(
        start_pushed,
        next.track_id,
        next.duration_ms,
        next.format,
        splice_count,
        0,
        TrackSignalMeta {
            props: next.props.clone(),
            replaygain_db: next.gain_db,
        },
    );
    ctx.eof.store(false, Ordering::Release);

    let buffered_samples = ctx.writer.occupied_len();
    let device_spm = samples_per_ms(device_format);
    let buffered_ms = if device_spm > 0.0 {
        buffered_samples as f64 / device_spm
    } else {
        0.0
    };
    tracing::info!(
        target: "playback::gapless",
        from = %active.track_id,
        to = %next.track_id,
        splice_sample = start_pushed,
        generation,
        splice_count,
        buffered_samples,
        buffered_ms,
        gap_ms = 0.0,
        format_changed,
        "gapless splice: next track continues in the same output stream"
    );

    *active = ActiveTrack {
        track_id: next.track_id,
        props: next.props,
        decoder: next.decoder,
        converter,
        format: next.format,
        duration_ms: next.duration_ms,
        gain_db: next.gain_db,
        gain_linear: next.gain_linear,
    };
    true
}

/// 曲目结束且没有下一首可接时，把转换器里不足一块的尾巴吐出来（经由变速/变调处理器保持顺序）。
#[allow(clippy::too_many_arguments)]
fn flush_converter_tail(
    active: &mut ActiveTrack,
    ctx: &mut WorkerCtx,
    device_format: PcmFormat,
    stretched: &mut Vec<f32>,
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let Some(mut converter) = active.converter.take() else {
        return;
    };
    let mut tail = Vec::new();
    converter.finish(&mut tail);
    if !tail.is_empty() {
        if let Some(out) = run_tempo(&mut tail, stretched, tempo_proc, tempo) {
            emit_pcm_chunk(
                out,
                device_format,
                equalizer,
                vocal,
                crossfeed,
                fx,
                limiter,
                ctx,
                tap,
            );
        }
    }
}

/// 曲目自然结束时排空变速/变调处理器内部尚未凑满窗口的尾段样本，避免末尾 68–120 ms 被截断。
#[allow(clippy::too_many_arguments)]
fn flush_tempo_tail(
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
    stretched: &mut Vec<f32>,
    device_format: PcmFormat,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    if !tempo_proc.has_buffered() {
        return;
    }
    tempo_proc.flush(stretched, tempo);
    if !stretched.is_empty() {
        emit_pcm_chunk(
            stretched,
            device_format,
            equalizer,
            vocal,
            crossfeed,
            fx,
            limiter,
            ctx,
            tap,
        );
    }
}

/// 曲目自然结束时排空前瞻限幅器延迟线中的最后 ~5 ms 尾音，避免截断。
fn flush_limiter_tail(
    limiter: &mut LookAheadLimiter,
    device_format: PcmFormat,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let mut tail = Vec::new();
    limiter.flush(&mut tail);
    if !tail.is_empty() {
        push_pcm_to_ring(&mut tail, device_format, ctx, tap);
    }
}

/// 当解码器在首帧或流中途更新了真实 [`PcmFormat`] 时，同步更新 `active.format`
/// 并按新格式重建 [`FormatConverter`]，防止因容器头与实际解码格式不一致导致倍速失真。
fn sync_active_format(active: &mut ActiveTrack, device_format: PcmFormat) {
    let actual = active.decoder.format();
    if actual == active.format || actual.sample_rate == 0 || actual.channels == 0 {
        return;
    }
    tracing::info!(
        target: "playback::resample",
        track = %active.track_id,
        old_rate = active.format.sample_rate,
        old_channels = active.format.channels,
        new_rate = actual.sample_rate,
        new_channels = actual.channels,
        device_rate = device_format.sample_rate,
        device_channels = device_format.channels,
        "decoder reported updated pcm format; rebuilding format converter"
    );
    active.format = actual;
    active.converter = match FormatConverter::new(actual, device_format) {
        Ok(converter) => converter,
        Err(e) => {
            tracing::warn!(
                target: "playback::resample",
                error = %e,
                "cannot rebuild format converter after format change; playing without conversion"
            );
            None
        }
    };
}

/// 共享链路统一出口：人声消减 → EQ → 交叉馈送 → 声道平衡 → 前瞻限幅 → 可选声场分流 → 推入本机环形缓冲。
#[allow(clippy::too_many_arguments)]
fn emit_pcm_chunk(
    samples: &mut [f32],
    device_format: PcmFormat,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let valid = process_output(
        samples,
        device_format.channels,
        equalizer,
        vocal,
        crossfeed,
        fx,
        limiter,
    );
    if valid > 0 {
        push_pcm_to_ring(&mut samples[..valid], device_format, ctx, tap);
    }
}

fn push_pcm_to_ring(
    samples: &mut [f32],
    device_format: PcmFormat,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    if let Some(tap) = tap {
        if tap.is_active() {
            let ch = usize::from(device_format.channels.max(1));
            let channels = ch as u64;
            let sr = u64::from(device_format.sample_rate.max(8_000));
            if ctx.writer.occupied_len() == 0 {
                let lead_samples =
                    ((sr.saturating_mul(SPATIAL_LEAD_SILENCE_MS) / 1_000) * channels) as usize;
                let max_lead = ctx.writer.vacant_len() * 2 / 3;
                let mut pad_samples = lead_samples.min(max_lead);
                // 向下对齐到声道数整数倍，防止奇数个样本造成左右声道错位互换。
                pad_samples -= pad_samples % ch;
                if pad_samples > 0 {
                    let pad_start = ctx.progress.pushed_samples();
                    let zeros = vec![0.0f32; pad_samples];
                    let pushed = ctx.writer.push_blocking(&zeros, &ctx.stop) as u64;
                    if pushed > 0 {
                        ctx.progress.add_pushed(pushed);
                        ctx.record_spatial_silence_span(
                            pad_start,
                            pad_start.saturating_add(pushed),
                        );
                    }
                }
            }
            let queued_frames = match ctx.progress.playout_origin_us() {
                Some(origin_us) => {
                    let pushed_frames = ctx.progress.pushed_samples() / channels;
                    let pushed_us = (pushed_frames.saturating_mul(1_000_000) / sr) as i64;
                    let play_us = origin_us.saturating_add(pushed_us);
                    let lead_us = play_us
                        .saturating_sub(crate::sync_sink::monotonic_us())
                        .max(0);
                    (lead_us as u64).saturating_mul(sr) / 1_000_000
                }
                None => (ctx.writer.occupied_len() as u64) / channels,
            };
            tap.on_pcm(
                samples,
                device_format.sample_rate,
                device_format.channels,
                queued_frames,
            );
        }
    }
    ctx.push_samples(samples);
}

/// 每毫秒的样本数（采样率 × 声道数 / 1000），用于把「已播放样本数」换算成毫秒。
///
/// **必须传设备格式**：环形缓冲里存的是转换后的设备格式样本。传错格式的话
/// 进度条会按采样率比例偏快或偏慢（44.1 kHz 内容错用设备采样率时差 8.8%）。
fn samples_per_ms(format: PcmFormat) -> f64 {
    f64::from(format.sample_rate) * f64::from(format.channels) / 1_000.0
}

/// 对一块样本套上 ReplayGain + 用户音量（PLY-03）。
///
/// 这是共享链路里**唯一**乘 ReplayGain 的地方：`media.gain_db` 由 lekis-core 的
/// resolver 按 `playback.replaygain`（track / album / off）选好，这里和用户音量合成
/// 一个线性系数后只遍历一次。输出回调里的 20 ms 淡入淡出是另一层包络，不会再次
/// 乘 ReplayGain，所以不会出现"双倍增益"。
///
/// 限幅不在这里做：EQ 在格式转换之后运行，必须排在 EQ 之后才能拦住均衡器增益。
fn apply_gain(samples: &mut [f32], gain_linear: f32, volume_bits: u32, _channels: u16) {
    let volume = f32::from_bits(volume_bits).clamp(0.0, 1.0);
    let gain = gain_linear * volume;
    if (gain - 1.0).abs() > f32::EPSILON {
        for sample in samples.iter_mut() {
            *sample *= gain;
        }
    }
}

/// 设备格式样本的最后一级：人声消减 → EQ → 耳机交叉馈送 → 声道平衡 → 流式前瞻峰值限幅。
///
/// 人声消减必须在交叉馈送与声道平衡之前运行，保证 Mid-Side 居中分离准确。
/// 返回通过限幅前瞻后可立即写入环形缓冲的有效样本数。
fn process_output(
    samples: &mut [f32],
    channels: u16,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
) -> usize {
    vocal.process_with_control(samples, channels, fx);
    equalizer.process(samples, channels);
    crossfeed.process_with_control(samples, channels, fx);
    apply_balance(samples, channels, fx.balance());
    limiter.process_streaming(samples, channels)
}

/// 解码器 seek 的执行结果。
struct SeekOutcome {
    actual_ms: u64,
    /// 若清空握手超时（如处于暂停态），记录待音频回调恢复后确认的 flush 序号。
    pending_flush: Option<u64>,
}

/// 在解码线程上执行一次 seek：先跳解码器，再清空缓冲里还没播的旧样本。
///
/// `track_id` / `duration` / `format` 是解码线程**正在解**的那一首。它可能已经拼接了
/// 下一首（缓冲里还有上一首的尾巴），所以 seek 后时间轴要直接落到这一首上，
/// 把还没播到的旧边界清掉。
fn apply_seek(
    decoder: &mut dyn Decoder,
    ctx: &mut WorkerCtx,
    position_ms: u64,
    track_id: TrackId,
    duration_ms: Option<u64>,
    format: PcmFormat,
) -> Option<SeekOutcome> {
    let outcome = seek_decoder(decoder, &ctx.progress, &ctx.stop, position_ms)?;
    ctx.clear_spatial_silence_spans();
    let splice_count = ctx.splices.load(Ordering::Acquire);
    ctx.timeline.rebase_at(
        track_id,
        duration_ms,
        format,
        splice_count,
        outcome.actual_ms,
    );
    Some(outcome)
}

/// 比特完美链路的 seek：重置缓冲、位置基准与时间轴。
fn apply_seek_native(
    decoder: &mut dyn Decoder,
    ctx: &mut WorkerCtx<i32>,
    position_ms: u64,
) -> Option<SeekOutcome> {
    let outcome = seek_decoder(decoder, &ctx.progress, &ctx.stop, position_ms)?;
    if let Some(active) = ctx.timeline.active() {
        let splice_count = ctx.splices.load(Ordering::Acquire);
        ctx.timeline.rebase_at(
            active.track_id,
            active.duration_ms,
            active.format,
            splice_count,
            outcome.actual_ms,
        );
    }
    Some(outcome)
}

/// 公共 seek 实现，返回解码器实际落到的位置与可选挂起 flush 序号（失败时 `None`）。
fn seek_decoder(
    decoder: &mut dyn Decoder,
    progress: &RingProgress,
    stop: &AtomicBool,
    position_ms: u64,
) -> Option<SeekOutcome> {
    match decoder.seek(position_ms) {
        Ok(actual) => {
            // 让实时回调丢掉旧数据（暂停态回调未运行时握手会超时，由调用方暂缓推样直至回调确认）。
            let seq = progress.request_flush();
            let acked = progress.wait_flush_ack(seq, stop, Duration::from_millis(250));
            progress.reset_samples();
            if !acked {
                tracing::debug!(
                    target: "playback",
                    position_ms = actual,
                    flush_seq = seq,
                    "flush was not acknowledged by the audio callback in time; deferring post-seek decode until resumed"
                );
            }
            Some(SeekOutcome {
                actual_ms: actual,
                pending_flush: (!acked).then_some(seq),
            })
        }
        Err(e) => {
            tracing::warn!(target: "playback", position_ms, error = %e, "seek failed");
            None
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests;
