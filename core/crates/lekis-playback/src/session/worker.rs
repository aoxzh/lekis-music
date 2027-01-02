//! 解码工作线程共享数据结构、预装逻辑与 DSP / Seek 辅助函数。

use crate::crossfade::CrossfadeMixer;
use crate::decode::{open_decoder, Decoder, NativeSampleFormat, PcmFormat};
use crate::dsp::{
    apply_balance, db_to_linear, CrossfeedProcessor, DspFxControl, LookAheadLimiter,
    VocalAttenuator,
};
use crate::eq::ParametricEq;
use crate::gapless::TrackTimeline;
use crate::output::ring_source::{RingProgress, RingSourceWriter};
use crate::resample::FormatConverter;
use crate::tempo::{TempoControl, TempoProcessor};
use crate::vfs_provider::VfsProvider;
use crate::MediaSource;
use lekis_types::{AudioProps, ErrorCode, LekisError, Result, TrackId};
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, Sender, TryRecvError};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::runtime::Handle;

/// 播放中途解码遇到瞬态网络/I/O 错误时的解码线程内重试次数（兜底 Android Wi-Fi 切换 / 瞬态丢包）。
pub(super) const MAX_TRANSIENT_DECODE_RETRIES: usize = 2;

/// 播放中途瞬态解码错误重试的等待退避（按 20 ms 切片检查 `stop` / `seek_epoch` 以保持控制响应）。
pub(super) fn transient_decode_retry_delay(attempt: usize) -> Duration {
    match attempt {
        0 => Duration::from_millis(400),
        _ => Duration::from_millis(900),
    }
}

/// 判断播放中途解码器返回的错误是否属于瞬态网络/限流/远端 I/O 错误（绝不能静默当作本曲自然结束并跳歌）。
pub(super) fn is_transient_decode_error(err: &LekisError) -> bool {
    matches!(
        err.code,
        ErrorCode::Network | ErrorCode::RateLimited | ErrorCode::Io
    )
}

/// 在解码线程内等待瞬态恢复退避；若期间收到停机或 Seek 命令则立刻返回 `false` 以便主循环响应。
pub(super) fn wait_transient_retry(
    delay: Duration,
    stop: &AtomicBool,
    seek_epoch: &AtomicU64,
    seen_seek_epoch: u64,
) -> bool {
    let deadline = Instant::now() + delay;
    while Instant::now() < deadline {
        if stop.load(Ordering::Relaxed) || seek_epoch.load(Ordering::Acquire) != seen_seek_epoch {
            return false;
        }
        let step = deadline
            .saturating_duration_since(Instant::now())
            .min(Duration::from_millis(20));
        if !step.is_zero() {
            std::thread::sleep(step);
        }
    }
    !stop.load(Ordering::Relaxed) && seek_epoch.load(Ordering::Acquire) == seen_seek_epoch
}

/// 同步驱逐某曲目预装句柄时解码线程的反馈。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum EvictWorkerOutcome {
    /// 曲目正处于活跃解码或交叉淡变中，需要引擎关闭/重建会话以释放句柄。
    HeldByActive,
    /// 曲目未占用活跃解码器，所有预装及后台预装线程均已同步释放。
    Cleared { evicted: bool },
}

/// 发给解码线程的命令。
pub(super) enum WorkerCmd {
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
pub(super) struct TrackedNextTracks {
    pending_cmds: Vec<(u64, TrackId)>,
    worker_held: Vec<TrackId>,
    spatial_silence_spans: VecDeque<(u64, u64)>,
}

impl TrackedNextTracks {
    pub(super) fn record_spatial_silence(&mut self, start: u64, end: u64) {
        if end > start {
            self.spatial_silence_spans.push_back((start, end));
        }
    }

    pub(super) fn clear_spatial_silence(&mut self) {
        self.spatial_silence_spans.clear();
    }

    pub(super) fn consume_spatial_silence_overlap(&mut self, from: u64, to: u64) -> u64 {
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

    pub(super) fn prune_spatial_silence_before(&mut self, sample: u64) {
        while self
            .spatial_silence_spans
            .front()
            .is_some_and(|&(_, end)| end <= sample)
        {
            self.spatial_silence_spans.pop_front();
        }
    }

    pub(super) fn register_queued(&mut self, token: u64, track_id: TrackId) {
        self.pending_cmds.push((token, track_id));
    }

    pub(super) fn cancel_queued(&mut self, token: u64) {
        self.pending_cmds.retain(|(t, _)| *t != token);
    }

    pub(super) fn sync_worker(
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

    pub(super) fn contains(&self, track_id: TrackId) -> bool {
        self.pending_cmds.iter().any(|(_, id)| *id == track_id)
            || self.worker_held.contains(&track_id)
    }
}

/// 解码线程持有的共享句柄。
pub(super) struct WorkerCtx<T = f32> {
    pub(super) writer: RingSourceWriter<T>,
    pub(super) progress: RingProgress,
    pub(super) stop: Arc<AtomicBool>,
    /// 音量（f32 的位模式，实时线程/解码线程只读）。
    pub(super) volume: Arc<AtomicU32>,
    /// 解码器已到达流结尾。
    pub(super) eof: Arc<AtomicBool>,
    /// 曲目边界时间轴（PLY-01）。
    pub(super) timeline: TrackTimeline,
    /// 播放中途遇到持续瞬态网络/I/O 错误时上报给引擎，由引擎原地重连恢复而非静默跳歌（Issue #40）。
    pub(super) decode_error: Arc<Mutex<Option<(TrackId, LekisError)>>>,
    /// 已完成的自然拼接次数。
    pub(super) splices: Arc<AtomicU64>,
    /// 引擎侧的预装序号。
    pub(super) next_token: Arc<AtomicU64>,
    /// 每次投递 `WorkerCmd::Seek` 时递增，用于打断暂停态下的满缓冲 `push_blocking`。
    pub(super) seek_epoch: Arc<AtomicU64>,
    /// 解码线程最近处理过的 `seek_epoch`。
    pub(super) seen_seek_epoch: u64,
    /// 每次投递 `WorkerCmd::EvictNext` 时递增，用于在不丢弃样本的前提下唤醒暂停态满缓冲写入。
    pub(super) evict_epoch: Arc<AtomicU64>,
    /// 解码线程最近处理过的 `evict_epoch`。
    pub(super) seen_evict_epoch: u64,
    /// 停机时需要同步 join 对应预装线程的曲目 ID（仅在磁盘删除驱逐时设置）。
    pub(super) releasing_track: Arc<Mutex<Option<TrackId>>>,
    /// 共享追踪的预装 / 交叉淡变曲目集合。
    pub(super) tracked_next: Arc<Mutex<TrackedNextTracks>>,
    /// 被 `EvictNext` 唤醒提前中止写入时暂存的未推送尾部样本（恢复后无损补推）。
    pub(super) pending_pcm: Vec<T>,
    /// `pending_pcm` 中已推送的偏移量。
    pub(super) pending_pcm_offset: usize,
}

impl<T: Copy> WorkerCtx<T> {
    /// 把样本推入环形缓冲；若暂停态下被 `EvictNext` 唤醒提前返回，把剩余尾部无损暂存到 `pending_pcm`。
    pub(super) fn push_samples(&mut self, samples: &[T]) {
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
    pub(super) fn drain_pending_pcm(&mut self) -> bool {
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
    pub(super) fn pending_pcm_len(&self) -> usize {
        self.pending_pcm
            .len()
            .saturating_sub(self.pending_pcm_offset)
    }

    /// 是否存在待排空的暂存尾部样本。
    pub(super) fn has_pending_pcm(&self) -> bool {
        self.pending_pcm_offset < self.pending_pcm.len()
    }

    /// Seek 清空旧样本时同步丢弃尚未推送的旧尾音。
    pub(super) fn clear_pending_pcm(&mut self) {
        self.pending_pcm.clear();
        self.pending_pcm_offset = 0;
    }

    pub(super) fn sync_tracked_next(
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

    pub(super) fn clear_spatial_silence_spans(&self) {
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.clear_spatial_silence();
        }
    }

    pub(super) fn record_spatial_silence_span(&self, start: u64, end: u64) {
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.record_spatial_silence(start, end);
        }
    }

    /// 记录导致本会话提前终止的持续解码/网络错误及其所属曲目，供引擎判定原地恢复而非静默跳轨。
    pub(super) fn record_decode_error(&self, track_id: TrackId, err: LekisError) {
        if let Ok(mut guard) = self.decode_error.lock() {
            *guard = Some((track_id, err));
        }
    }
}

/// 引擎侧交给解码线程的链路配置。
///
/// 共享链路是 f32（可选重采样，支持样本级无缝拼接）；比特完美链路是左对齐 i32
/// （设备格式与内容一致，不做 DSP；下一首格式完全一致时同样支持样本级无缝拼接）。
pub(super) enum WorkerWire {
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

/// 解码线程当前正在解的一首。
pub(super) struct ActiveTrack {
    pub(super) track_id: TrackId,
    pub(super) props: AudioProps,
    pub(super) decoder: Box<dyn Decoder>,
    pub(super) converter: Option<FormatConverter>,
    pub(super) format: PcmFormat,
    pub(super) duration_ms: Option<u64>,
    pub(super) gain_db: Option<f32>,
    pub(super) gain_linear: f32,
}

/// 已经预装好、等当前曲目 EOF 就接上的下一首。
pub(super) struct PreparedTrack {
    /// 引擎侧序号：拼接前再核对一次，防止队列被改过还播旧歌。
    pub(super) token: u64,
    pub(super) track_id: TrackId,
    pub(super) props: AudioProps,
    pub(super) decoder: Box<dyn Decoder>,
    pub(super) converter: PreparedConverter,
    pub(super) format: PcmFormat,
    pub(super) duration_ms: Option<u64>,
    pub(super) gain_db: Option<f32>,
    pub(super) gain_linear: f32,
}

/// 预装线程的返回结果。
pub(super) struct PreparedResult {
    pub(super) token: u64,
    pub(super) result: Result<PreparedTrack>,
}

/// 下一首使用哪个转换级。
pub(super) enum PreparedConverter {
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
pub(super) struct ActiveCrossfade {
    pub(super) next: ActiveTrack,
    pub(super) mixer: CrossfadeMixer,
    /// 预留给下一首的设备格式样本暂存区。
    pub(super) incoming_buf: Vec<f32>,
    pub(super) incoming_converted: Vec<f32>,
    pub(super) incoming_queue: Vec<f32>,
    pub(super) outgoing_eof: bool,
    pub(super) incoming_eof: bool,
    /// 已经向 `TrackTimeline` 推送了下一首的可听边界。
    pub(super) boundary_pushed: bool,
    /// 下一首已被混音器消耗的设备帧数（用于边界的起始内容时间）。
    pub(super) incoming_frames: u64,
}

/// 比特完美解码线程当前曲目状态。
pub(super) struct NativeActiveTrack {
    pub(super) track_id: TrackId,
    pub(super) decoder: Box<dyn Decoder>,
    pub(super) format: PcmFormat,
    pub(super) native: NativeSampleFormat,
    pub(super) duration_ms: Option<u64>,
    pub(super) use_dop: bool,
}

/// 已验证与当前比特完美流完全同格式的下一首（可样本级无缝拼接）。
pub(super) struct PreparedNativeTrack {
    pub(super) token: u64,
    pub(super) track_id: TrackId,
    pub(super) props: AudioProps,
    pub(super) decoder: Box<dyn Decoder>,
    pub(super) format: PcmFormat,
    pub(super) duration_ms: Option<u64>,
}

pub(super) struct PreparedNativeResult {
    pub(super) token: u64,
    pub(super) result: Result<Option<PreparedNativeTrack>>,
}

/// 设备帧数换算为毫秒（下一首在交叉淡变中已播放的内容时间）。
pub(super) fn frames_to_ms(frames: u64, sample_rate: u32) -> u64 {
    frames.saturating_mul(1_000) / u64::from(sample_rate.max(1))
}

/// 把一块设备格式 PCM 送过倍速 / 变调 / 跳过静音处理器。
///
/// 旁路（1.0×、0 半音、关闭跳过静音且内部无残留）时零拷贝原样返回 `input`；
/// 返回 `None` 表示处理器仍在积攒窗口，本块暂无输出。
pub(super) fn run_tempo<'a>(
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
pub(super) struct PreparingTracker<R> {
    pub(super) threads: Vec<(TrackId, std::thread::JoinHandle<()>)>,
    rx: Receiver<R>,
    pub(super) releasing_track: Arc<Mutex<Option<TrackId>>>,
}

impl<R> PreparingTracker<R> {
    pub(super) fn new(rx: Receiver<R>, releasing_track: Arc<Mutex<Option<TrackId>>>) -> Self {
        Self {
            threads: Vec::new(),
            rx,
            releasing_track,
        }
    }

    pub(super) fn reap_finished(&mut self) -> bool {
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

    pub(super) fn push(&mut self, track_id: TrackId, handle: std::thread::JoinHandle<()>) {
        // 不在此处提前 reap 已结束线程：必须在 Step 0 中先 reap 再同轮排空 `prepare_rx`，
        // 避免刚完成预装、结果仍留在 `prepare_rx` 中的曲目提前从 `tracked_next` 消失导致漏驱逐。
        self.threads.push((track_id, handle));
    }

    pub(super) fn try_recv(&self) -> std::result::Result<R, TryRecvError> {
        self.rx.try_recv()
    }

    pub(super) fn recv_timeout(
        &self,
        timeout: Duration,
    ) -> std::result::Result<R, mpsc::RecvTimeoutError> {
        self.rx.recv_timeout(timeout)
    }

    pub(super) fn track_ids(&self) -> Vec<TrackId> {
        self.threads.iter().map(|(id, _)| *id).collect()
    }

    pub(super) fn join_track(&mut self, track_id: TrackId) -> bool {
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

/// 预装比特完美下一首：仅当采样率、位深、声道数与 DoP 模式精确匹配时才返回 `Ok(Some(...))`。
#[allow(clippy::too_many_arguments)]
pub(super) fn prepare_next_native(
    media: &MediaSource,
    token: u64,
    expected_format: PcmFormat,
    expected_native: NativeSampleFormat,
    expected_dop: bool,
    dop_enabled: bool,
    handle: &Handle,
    vfs_provider: Arc<dyn VfsProvider>,
) -> Result<Option<PreparedNativeTrack>> {
    let mut decoder = open_decoder(media, handle, vfs_provider)?;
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
pub(super) fn prepare_next(
    media: &MediaSource,
    token: u64,
    active_format: PcmFormat,
    device_format: PcmFormat,
    handle: &Handle,
    vfs_provider: Arc<dyn VfsProvider>,
) -> Result<PreparedTrack> {
    let decoder = open_decoder(media, handle, vfs_provider)?;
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

/// 每毫秒的样本数（采样率 × 声道数 / 1000），用于把「已播放样本数」换算成毫秒。
///
/// **必须传设备格式**：环形缓冲里存的是转换后的设备格式样本。传错格式的话
/// 进度条会按采样率比例偏快或偏慢（44.1 kHz 内容错用设备采样率时差 8.8%）。
pub(super) fn samples_per_ms(format: PcmFormat) -> f64 {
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
pub(super) fn apply_gain(samples: &mut [f32], gain_linear: f32, volume_bits: u32, _channels: u16) {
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
pub(super) fn process_output(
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
pub(super) struct SeekOutcome {
    pub(super) actual_ms: u64,
    /// 若清空握手超时（如处于暂停态），记录待音频回调恢复后确认的 flush 序号。
    pub(super) pending_flush: Option<u64>,
}

/// 在解码线程上执行一次 seek：先跳解码器，再清空缓冲里还没播的旧样本。
///
/// `track_id` / `duration` / `format` 是解码线程**正在解**的那一首。它可能已经拼接了
/// 下一首（缓冲里还有上一首的尾巴），所以 seek 后时间轴要直接落到这一首上，
/// 把还没播到的旧边界清掉。
pub(super) fn apply_seek(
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
pub(super) fn apply_seek_native(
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
pub(super) fn seek_decoder(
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
