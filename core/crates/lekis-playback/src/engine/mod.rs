//! 播放引擎：命令进、状态出。
//!
//! 引擎运行在自己的控制任务里，外部通过 [`EngineCommand`] 控制，通过 `watch` 通道读取 [`PlaybackSnapshot`]。
//! lekis-core 订阅快照并转成 `CoreEvent::PlaybackChanged` / `PositionTick` 推给 UI。
//!
//! 一条输出流由 [`crate::Session`] 负责（解码线程 + 无锁环形缓冲 + cpal 输出），可以连续播多首。
//! 引擎自己只做四件事：解析曲目、管会话生命周期、回写进度快照、播完自动切下一首。
//! 进度来自「设备真正取走的样本数」，所以是准确的播放位置，而不是解码位置。
//!
//! 无提示音（gapless，PLY-01）：引擎提前把下一首**解析**好（resolver 是异步的、可能要访问网络），
//! 再交给会话**预装**（打开解码器、准备好格式转换）。当前曲目 EOF 时，解码线程把下一首的
//! 样本直接写进同一条环形缓冲，输出流和会话都不重建。只有自然播完才无缝；手动
//! Next / Previous / Seek 仍然立即切除。不同采样率 / 声道数的曲目会在解码线程里转换到
//! **当前输出流**的设备格式，所以也能接上。
//!
//! 队列游标在「可听边界」到达时才推进（解码线程领先输出约 300 ms），UI 不会提前跳歌，
//! 重复 / 随机 / 列表循环的语义完全复用 [`crate::Queue::advance`]。

use crate::crossfade::CrossfadeControl;
use crate::dsp::DspFxControl;
use crate::eq::EqControl;
use crate::meter::{AudioLevelMeter, AudioLevels, AudioSpectrum, SpectrumTap};
use crate::output::{AudioOutput, CpalOutput, OutputDevice, OutputMode};
use crate::queue::ShuffleHint;
use crate::session::{CpalOutputFactory, OutputFactory};
use crate::signal_path::{build_signal_path, SessionSignalInfo, SignalPathInfo};
use crate::spatial::AudioTap;
use crate::tempo::TempoControl;
use crate::vfs_provider::{NoopVfsProvider, VfsProvider};
use crate::MediaSource;

mod commands;
mod loader;
mod state;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests;
#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests_auto_skip;
#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests_issue32;
#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests_regression;
#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests_regression_evict;

use lekis_types::{ErrorCode, LekisError, PlaybackState, RepeatMode, Result, ShuffleMode, TrackId};
use state::run;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use tokio::sync::{broadcast, mpsc, oneshot, watch};

/// 进度回写的周期（毫秒）。UI 的进度条按这个节奏更新。
pub(super) const TICK_MS: u64 = 200;

/// 预先解析好的下一首最多缓存几份（防止快速切歌时无限堆积）。
pub(super) const PREFETCH_QUEUE_LIMIT: usize = 4;

/// 单次加载失败时连续自动跳过的最大曲目数上限（避免离线 / 音源故障时死循环）。
pub(super) const MAX_CONSECUTIVE_SKIPS: usize = 10;

#[derive(Debug, Clone, Copy, Default)]
pub(super) struct LoadOptions {
    pub(super) start_paused: bool,
    pub(super) initial_position_ms: Option<u64>,
    pub(super) preserve_ab_loop: bool,
}

/// 自动跳过通知广播通道容量。
const SKIPPED_CHANNEL_CAP: usize = 64;

/// 引擎自动跳过无法播放的曲目时发出的通知。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SkippedTrackNotice {
    /// 被跳过的曲目 ID。
    pub track_id: TrackId,
    /// 失败原因（解析或解码 / 打开输出流失败说明）。
    pub reason: String,
}

/// 引擎加载曲目失败时记录的结构化错误（区分瞬态源/网络错误与单曲损坏）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LoadErrorNotice {
    /// 失败曲目 ID。
    pub track_id: TrackId,
    /// 稳定错误码。
    pub code: ErrorCode,
    /// 错误详情说明。
    pub reason: String,
    /// 是否属于瞬态音源/网络/超时类错误（不会触发连环自动跳过）。
    pub transient: bool,
}

/// 队列 / 播放结束的原因，用于明确区分自然播完队列与用户主动清空或失败停止。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlaybackEndReason {
    /// 队列在 `RepeatMode::Off` 下自然播完最后一首（唯一允许触发 Auto-Continue 漫游续播的原因）。
    Natural,
    /// 用户或上层主动清空队列（如 `SetQueue { tracks: vec![] }` 或删光队列）。
    Cleared,
    /// 手动切到队尾之外或不可恢复的停止。
    Stopped,
}

/// 结束态元信息，与 [`PlaybackSnapshot`] 同步发布，供 Auto-Continue 等监听方精确判定结束原因与队列代次。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PlaybackEndInfo {
    /// 结束原因。
    pub reason: PlaybackEndReason,
    /// 结束时刻对应的队列版本号（`PlaybackSnapshot::queue_version`）。
    pub queue_version: u64,
    /// 结束时刻关联的曲目 ID（自然播完时为刚结束的那一首）。
    pub last_track_id: Option<TrackId>,
    /// 单调递增的结束序号，用于区分不同次结束事件。
    pub seq: u64,
}

/// 播放引擎在解码本地缓存 / 离线文件失败时，通知上层作废该损坏缓存项的请求。
pub type CacheInvalidationRequest = (TrackId, String, oneshot::Sender<()>);

/// 列出系统里的音频输出设备（PLY-05）。
///
/// 没有音频主机（headless / CI / 服务里没有音频会话）时返回**空列表**而不是错误：
/// 「一个设备都没有」是正常状态，调用方照常显示"未找到设备"。
/// 只有枚举过程本身出问题时才返回 `Err`。
pub fn list_output_devices() -> Result<Vec<OutputDevice>> {
    let output = CpalOutput::new();
    output.devices()
}

/// 引擎命令。
#[derive(Debug)]
pub enum EngineCommand {
    /// Audition a resolved stream without replacing the queue or its playback session.
    PreviewSource {
        /// Identifies this audition across asynchronous UI calls.
        id: u32,
        /// The track ID remains the original queue entry.
        media: MediaSource,
        /// Acknowledged only after the candidate decoder/output opens.
        reply: oneshot::Sender<Result<()>>,
    },
    /// Finish the matching audition and optionally promote its session.
    FinishSourcePreview {
        /// Audition to finish.
        id: u32,
        /// Keep this stream for the current session.
        keep: bool,
        /// Reports whether this audition was still active.
        reply: oneshot::Sender<Result<()>>,
    },
    /// Discard cached sources and reload the specified track if currently open.
    ReloadSource(TrackId),
    /// 同步释放指定曲目的所有文件句柄与缓存（并可选从队列中彻底移除），用于删除本地文件前解除 Windows 文件锁。
    EvictTrack {
        /// 待驱逐的曲目 ID。
        track_id: TrackId,
        /// `true` 表示从播放队列中彻底移除所有出现项；`false` 表示保留队列（存在其他可用源），仅释放当前句柄。
        remove_from_queue: bool,
        /// 仅在所有解码/预装文件句柄同步关闭完成后发送是否发生过驱逐的结果。
        reply: oneshot::Sender<bool>,
    },
    /// 按已保存的播放顺序原样恢复队列与精确游标（不重新洗牌），用于启动状态恢复或队列 Undo。
    RestoreQueue {
        /// 已按播放顺序排列的曲目列表。
        tracks: Vec<TrackId>,
        /// 精确起始下标。
        start: usize,
        /// 恢复的随机模式标志；`None` 表示保持引擎当前的随机模式。
        shuffle: Option<ShuffleMode>,
        /// 恢复的循环模式标志；`None` 表示保持引擎当前的循环模式。
        repeat: Option<RepeatMode>,
        /// `true` 时以暂停态打开会话（零漏声，用于启动恢复 `auto_play=false`）。
        start_paused: bool,
        /// 可选初始定位位置（毫秒）；在输出流启动前预先定位。
        initial_position_ms: Option<u64>,
        /// `true` 时若新游标指向的曲目与当前正在播/暂停的活跃会话为同一首，则不中断当前播放（用于队列 Undo）。
        preserve_current_if_same: bool,
        /// 可选的预分配队列会话 ID（由 [`PlaybackEngine::alloc_queue_session_id`] 生成）。
        /// 传入 `Some(id)` 时，引擎应用本次恢复时直接绑定该唯一会话 ID，消除并发 `SetQueue` 抢号。
        queue_session_id: Option<u64>,
    },
    /// 在保留既有播放顺序（含随机顺序与历史）的前提下跳转到队列中的第 N 首。
    JumpToQueueIndex(usize),
    /// 原子清空当前曲目之后的全部待播曲目（单次 `queue_version` 递增）。
    ClearUpcoming,
    /// 原子随机打乱当前曲目之后的待播曲目（单次 `queue_version` 递增）。
    ShuffleUpcoming,
    /// 按播放顺序下标集合原子批量删除队列条目（单次 `queue_version` 递增）。
    RemoveQueueIndices(Vec<usize>),
    /// 按 FIFO 命令顺序查询当前 `queue_version`（供异步智能随机提示绑定精确版本号）。
    QueryQueueVersion(oneshot::Sender<u64>),
    /// 用一组曲目替换队列并开始播放。
    SetQueue {
        /// 曲目。
        tracks: Vec<TrackId>,
        /// 从哪一首开始。
        start: usize,
    },
    /// Auto-Continue 异步选歌完成后的条件入队：仅当引擎仍处于同一次自然结束且队列版本未变时生效，
    /// 避免异步查询期间用户清空队列或切歌被旧漫游结果覆盖。
    AutoContinueQueue {
        /// 触发漫游时的队列版本号。
        expected_queue_version: u64,
        /// 触发漫游时的自然结束序号。
        expected_end_seq: u64,
        /// 漫游选出的新队列曲目。
        tracks: Vec<TrackId>,
    },
    /// Autoplay 异步选歌完成后的条件追加：仅当引擎队列非空、队列版本与触发时一致、
    /// 处于 `RepeatMode::Off` 且未处于 `Ended` / `Idle` 态时才追加到队尾，
    /// 避免异步查询或命令排队期间用户清空/替换队列后复活播放或污染新队列。
    AutoplayAppend {
        /// 触发 Autoplay 时的队列版本号。
        expected_queue_version: u64,
        /// 待追加到队尾的推荐曲目。
        tracks: Vec<TrackId>,
    },
    /// 播放 / 继续。
    Play,
    /// 暂停。
    Pause,
    /// 下一首。
    Next,
    /// 上一首（播放超过 3 秒时回到本曲开头）。
    Previous,
    /// 跳转（毫秒）。
    Seek(u64),
    /// 循环模式。
    SetRepeat(RepeatMode),
    /// 随机模式。
    SetShuffle(ShuffleMode),
    /// 音量（0..=1）。
    SetVolume(f32),
    /// 临时压低音量（0..=1，1 = 不压低），用于系统音频焦点"闪避"（导航播报、通知音）。
    /// 和 [`EngineCommand::SetVolume`] 相乘，但不改快照里的音量：遥控端、进度保存
    /// 看到的仍是用户设的音量，闪避期间用户调音量也不会在恢复时被覆盖。
    SetDuck(f32),
    /// 选择输出设备（PLY-05）：`None` 表示跟随系统默认设备。
    ///
    /// 换设备会重建输出流；正在播放时会从当前位置接着放（不会回到开头）。
    /// 明确请求了一个**枚举得到但不存在**的设备 ID 时会被忽略（记一条 warn，继续用当前设备）；
    /// 枚举不到任何设备（headless / 没有音频会话）时无法校验，交给后端在打开流时兜底。
    SetOutputDevice(Option<String>),
    /// 输出模式（PLY-12 发烧友模式）：共享 / 独占（比特完美）。
    ///
    /// 换模式同样重建输出流并从当前位置接着放。
    SetOutputMode(OutputMode),
    /// 追加到队尾（队列为空时等同于 `SetQueue { start: 0 }`）。
    AddToQueue(Vec<TrackId>),
    /// 插到当前曲目之后（"下一首播放"）；队列为空时等同于 `SetQueue { start: 0 }`。
    PlayNext(Vec<TrackId>),
    /// 删除播放顺序里的第 N 首。删的是正在播的曲目时切到下一首（暂停中则只换曲不出声）。
    RemoveFromQueue(usize),
    /// 在播放顺序里移动一首。
    MoveInQueue {
        /// 原位置（播放顺序下标）。
        from: usize,
        /// 新位置（播放顺序下标）。
        to: usize,
    },
    /// 是否开启样本级无缝播放（`playback.gapless` 设置，PLY-01）。
    ///
    /// 开启时提前解析并预装下一首，自然播完直接在同一输出流里接上；
    /// 关掉后这一首播完、缓冲放空，再重建会话播下一首（正常的换曲间隔）。
    /// 交叉淡入淡出开着时仍会预装下一首用来混音，但 EOF 不再样本级拼接。
    SetGapless(bool),
    /// 设置交叉淡入淡出时长和智能静音检测（PLY-02）。
    SetCrossfade {
        /// 交叉淡入淡出时长（毫秒，0 = 关闭）。
        duration_ms: u32,
        /// 是否启用 EBU R128 尾段静音检测提前过渡。
        smart_silence: bool,
    },
    /// 设置变速不变调倍速（0.5..=3.0）与跳过静音（播客 / 练歌）。
    SetTempo {
        /// 目标倍速。
        speed: f32,
        /// 是否自动加速跳过静音段。
        skip_silence: bool,
    },
    /// 设置变调半音数（`-12.0..=+12.0`，与 WSOLA 倍速独立联动）。
    SetPitch(f32),
    /// 配置 BS2B 耳机立体声交叉馈送（实时生效，比特完美模式自动旁路）。
    SetCrossfeed {
        /// 是否开启交叉馈送。
        enabled: bool,
        /// 截止频率（Hz，300..=2000，默认 700）。
        cutoff_hz: f32,
        /// 交叉衰减量（dB，1..=15，默认 4.5）。
        feed_db: f32,
    },
    /// 设置立体声声道平衡（`-1.0` 纯左、`0.0` 居中、`+1.0` 纯右）。
    SetBalance(f32),
    /// 设置实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式；比特完美模式自动旁路）。
    SetVocalReduction(f32),
    /// 开关独占比特完美模式下的 DSD DoP（DSD over PCM，0x05/0xFA 标记）输出。
    SetDopEnabled(bool),
    /// 设置或清除 A-B 复读区间（毫秒；任一为 `None` 表示关闭或仅打点 A）。
    SetAbLoop {
        /// 起点 A（毫秒）。
        a_ms: Option<u64>,
        /// 终点 B（毫秒）。
        b_ms: Option<u64>,
    },
    /// 注入智能随机（PLY-09）的曲目艺人 / 偏好提示。
    SetShuffleHints {
        /// 曲目艺人 / 偏好提示表。
        hints: HashMap<TrackId, ShuffleHint>,
        /// 是否在当前为 `ShuffleMode::Smart` 时立即重排队列；恢复已保存队列时传 `false`。
        rebuild: bool,
        /// 可选的期望队列版本；若异步收集期间队列版本已变化则忽略此次注入。
        expected_queue_version: Option<u64>,
    },
    /// 开关无法播放曲目时自动跳过到下一首（`playback.auto_skip_unplayable`，默认开启）。
    SetAutoSkipUnplayable(bool),
    /// 声场编组开关切换时，按需重建输出流（例如独占比特完美切到共享模式以激活 PCM 分流）。
    RefreshOutputMode,
    /// 停止并退出引擎任务。
    Shutdown,
}

/// 引擎状态快照。
#[derive(Debug, Clone, PartialEq)]
pub struct PlaybackSnapshot {
    /// 状态。
    pub state: PlaybackState,
    /// 当前曲目。
    pub track_id: Option<TrackId>,
    /// 当前位置（毫秒）。
    pub position_ms: u64,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// 队列长度。
    pub queue_len: u32,
    /// 当前下标。
    pub queue_index: Option<u32>,
    /// 音量。
    pub volume: f32,
    /// 当前输出设备的 ID（PLY-05）；`None` 表示跟随系统默认设备。
    pub output_device: Option<String>,
    /// 当前输出模式（PLY-12）。这是**实际**使用的模式：请求独占但打开失败时会退回共享。
    pub output_mode: OutputMode,
    /// 循环模式。
    pub repeat: RepeatMode,
    /// 随机模式。
    pub shuffle: ShuffleMode,
    /// 是否开启样本级无缝播放（`playback.gapless`）。
    pub gapless: bool,
    /// 按播放顺序排列的整个队列（`queue_index` 是它的下标）。共享指针，克隆快照很便宜。
    pub queue: std::sync::Arc<[TrackId]>,
    /// 队列内容每变一次加一（增删、移动、替换），UI 据此决定要不要重新拉队列。
    pub queue_version: u64,
    /// 当前队列会话的唯一单调 ID（整队替换、清空、从空起播或恢复暂存时分配新值；
    /// 同一活跃队列内增删/重排曲目且仍非空时保持不变）。
    pub queue_session_id: u64,
    /// 当前倍速（`0.5..=3.0`，默认 `1.0`）。
    pub playback_speed: f32,
    /// 是否开启跳过静音。
    pub skip_silence: bool,
    /// A-B 复读起点（毫秒）。
    pub ab_loop_a_ms: Option<u64>,
    /// A-B 复读终点（毫秒）。
    pub ab_loop_b_ms: Option<u64>,
}

impl Default for PlaybackSnapshot {
    fn default() -> Self {
        Self {
            state: PlaybackState::Idle,
            track_id: None,
            position_ms: 0,
            duration_ms: 0,
            queue_len: 0,
            queue_index: None,
            volume: 1.0,
            output_device: None,
            output_mode: OutputMode::Shared,
            repeat: RepeatMode::Off,
            shuffle: ShuffleMode::Off,
            gapless: true,
            queue: std::sync::Arc::from(Vec::<TrackId>::new()),
            queue_version: 0,
            queue_session_id: 0,
            playback_speed: 1.0,
            skip_silence: false,
            ab_loop_a_ms: None,
            ab_loop_b_ms: None,
        }
    }
}

/// 把曲目解析成可播放的媒体（由 lekis-core 实现：选源、离线优先、网络感知）。
pub type ResolveRequest = (TrackId, oneshot::Sender<Result<MediaSource>>);

/// 同步跟踪已入队、尚未被引擎控制任务消费的输出设备与输出模式目标，
/// 消除 `set_output_device` / `set_output_mode` 返回后立即读取 `snapshot()` 时的瞬态回退。
#[derive(Debug, Default)]
pub(super) struct PendingOutputTarget {
    state: std::sync::Mutex<PendingOutputState>,
}

#[derive(Debug, Default)]
struct PendingOutputState {
    device_gen: u64,
    device: Option<Option<String>>,
    mode_gen: u64,
    mode: Option<OutputMode>,
}

impl PendingOutputTarget {
    pub(super) fn set_device(&self, device_id: Option<String>) {
        if let Ok(mut guard) = self.state.lock() {
            guard.device_gen = guard.device_gen.wrapping_add(1);
            guard.device = Some(device_id);
        }
    }

    pub(super) fn set_mode(&self, mode: OutputMode) {
        if let Ok(mut guard) = self.state.lock() {
            guard.mode_gen = guard.mode_gen.wrapping_add(1);
            guard.mode = Some(mode);
        }
    }

    pub(super) fn device_gen(&self) -> u64 {
        self.state.lock().map(|g| g.device_gen).unwrap_or(0)
    }

    pub(super) fn mode_gen(&self) -> u64 {
        self.state.lock().map(|g| g.mode_gen).unwrap_or(0)
    }

    pub(super) fn clear_device_if_gen(&self, expected_gen: u64) {
        if let Ok(mut guard) = self.state.lock() {
            if guard.device_gen == expected_gen {
                guard.device = None;
            }
        }
    }

    pub(super) fn clear_mode_if_gen(&self, expected_gen: u64) {
        if let Ok(mut guard) = self.state.lock() {
            if guard.mode_gen == expected_gen {
                guard.mode = None;
            }
        }
    }

    pub(super) fn overlay(&self, snap: &mut PlaybackSnapshot) {
        if let Ok(guard) = self.state.lock() {
            if let Some(ref device) = guard.device {
                snap.output_device = device.clone();
            }
            if let Some(mode) = guard.mode {
                snap.output_mode = mode;
            }
        }
    }
}

/// 引擎句柄。
#[derive(Clone)]
pub struct PlaybackEngine {
    commands: mpsc::UnboundedSender<EngineCommand>,
    snapshot: watch::Receiver<PlaybackSnapshot>,
    pending_output: Arc<PendingOutputTarget>,
    next_queue_session_id: Arc<AtomicU64>,
    session_signal: watch::Receiver<SessionSignalInfo>,
    end_info: watch::Receiver<Option<PlaybackEndInfo>>,
    skipped_tx: broadcast::Sender<SkippedTrackNotice>,
    load_error: watch::Receiver<Option<LoadErrorNotice>>,
    load_error_tx: broadcast::Sender<LoadErrorNotice>,
    meter: Arc<AudioLevelMeter>,
    spectrum: Arc<SpectrumTap>,
    eq: Arc<EqControl>,
    fx: Arc<DspFxControl>,
    tempo: Arc<TempoControl>,
}

impl PlaybackEngine {
    /// 启动引擎控制任务。必须在 tokio 运行时内调用。
    ///
    /// `resolver`：引擎需要播放某首歌时，把请求发到这个通道，由 core 回复 [`MediaSource`]。
    pub fn spawn(resolver: mpsc::Sender<ResolveRequest>) -> Self {
        Self::spawn_with_output(
            resolver,
            Arc::new(EqControl::default()),
            Arc::new(CrossfadeControl::default()),
            None,
            None,
            Arc::new(CpalOutputFactory),
        )
    }

    /// 和 [`Self::spawn`] 一样，但把共享的均衡器控制句柄接进每条新会话。
    ///
    /// lekis-core 保存设置后直接改 [`EqControl`]，正在播放的音频在下一个解码块生效。
    pub fn spawn_with_eq(resolver: mpsc::Sender<ResolveRequest>, eq: Arc<EqControl>) -> Self {
        Self::spawn_with_output(
            resolver,
            eq,
            Arc::new(CrossfadeControl::default()),
            None,
            None,
            Arc::new(CpalOutputFactory),
        )
    }

    /// 同时接入共享均衡器与交叉淡入淡出控制句柄。
    pub fn spawn_with_controls(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
    ) -> Self {
        Self::spawn_with_output(
            resolver,
            eq,
            crossfade,
            None,
            None,
            Arc::new(CpalOutputFactory),
        )
    }

    /// 同时接入均衡器、交叉淡入淡出与可选多设备声场 PCM 分流钩子。
    pub fn spawn_with_controls_and_tap(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tap: Option<Arc<dyn AudioTap>>,
    ) -> Self {
        Self::spawn_with_output(
            resolver,
            eq,
            crossfade,
            tap,
            None,
            Arc::new(CpalOutputFactory),
        )
    }

    /// 同时接入均衡器、交叉淡入淡出、多设备声场分流钩子以及损坏缓存作废通道。
    pub fn spawn_with_controls_tap_and_cache_invalidator(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tap: Option<Arc<dyn AudioTap>>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
    ) -> Self {
        Self::spawn_with_controls_tap_cache_and_vfs(
            resolver,
            eq,
            crossfade,
            tap,
            cache_invalidator,
            Arc::new(NoopVfsProvider),
        )
    }

    /// 生产完整装配入口：注入实例级 [`VfsProvider`]、EQ、交叉淡变、声场分流钩子及缓存作废通道。
    pub fn spawn_with_controls_tap_cache_and_vfs(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tap: Option<Arc<dyn AudioTap>>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        vfs_provider: Arc<dyn VfsProvider>,
    ) -> Self {
        Self::spawn_with_output_and_vfs(
            resolver,
            eq,
            crossfade,
            tap,
            cache_invalidator,
            Arc::new(CpalOutputFactory),
            vfs_provider,
        )
    }

    /// 使用指定的输出后端工厂启动引擎（便于在无声卡环境下进行集成验证）。
    pub fn spawn_with_output_factory(
        resolver: mpsc::Sender<ResolveRequest>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Self {
        Self::spawn_with_output_factory_and_vfs(
            resolver,
            cache_invalidator,
            output_factory,
            Arc::new(NoopVfsProvider),
        )
    }

    /// 使用指定的输出后端工厂与实例注入的 [`VfsProvider`] 启动引擎。
    pub fn spawn_with_output_factory_and_vfs(
        resolver: mpsc::Sender<ResolveRequest>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        output_factory: Arc<dyn OutputFactory>,
        vfs_provider: Arc<dyn VfsProvider>,
    ) -> Self {
        Self::spawn_with_output_and_vfs(
            resolver,
            Arc::new(EqControl::default()),
            Arc::new(CrossfadeControl::default()),
            None,
            cache_invalidator,
            output_factory,
            vfs_provider,
        )
    }

    /// 和 [`Self::spawn`] 一样，但使用指定的输出后端工厂（默认 [`NoopVfsProvider`]）。
    fn spawn_with_output(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tap: Option<Arc<dyn AudioTap>>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Self {
        Self::spawn_with_output_and_vfs(
            resolver,
            eq,
            crossfade,
            tap,
            cache_invalidator,
            output_factory,
            Arc::new(NoopVfsProvider),
        )
    }

    /// 底层启动入口：所有构造器最终汇聚于此。
    fn spawn_with_output_and_vfs(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tap: Option<Arc<dyn AudioTap>>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        output_factory: Arc<dyn OutputFactory>,
        vfs_provider: Arc<dyn VfsProvider>,
    ) -> Self {
        let (cmd_tx, cmd_rx) = mpsc::unbounded_channel();
        let (snap_tx, snap_rx) = watch::channel(PlaybackSnapshot::default());
        let (sig_tx, sig_rx) = watch::channel(SessionSignalInfo::idle(
            output_factory.default_backend_name(),
            OutputMode::Shared,
        ));
        let (end_tx, end_rx) = watch::channel(None);
        let (skipped_tx, _) = broadcast::channel(SKIPPED_CHANNEL_CAP);
        let (load_error_watch_tx, load_error_watch_rx) = watch::channel(None);
        let (load_error_tx, _) = broadcast::channel(SKIPPED_CHANNEL_CAP);
        let meter = Arc::new(AudioLevelMeter::new());
        let spectrum = Arc::new(SpectrumTap::new());
        let fx = Arc::new(DspFxControl::default());
        let tempo = Arc::new(TempoControl::default());
        let pending_output = Arc::new(PendingOutputTarget::default());
        let next_queue_session_id = Arc::new(AtomicU64::new(1));
        tokio::spawn(run(
            cmd_rx,
            snap_tx,
            pending_output.clone(),
            next_queue_session_id.clone(),
            sig_tx,
            end_tx,
            skipped_tx.clone(),
            load_error_watch_tx,
            load_error_tx.clone(),
            resolver,
            cache_invalidator,
            eq.clone(),
            crossfade,
            tempo.clone(),
            fx.clone(),
            meter.clone(),
            spectrum.clone(),
            tap,
            output_factory,
            vfs_provider,
        ));
        Self {
            commands: cmd_tx,
            snapshot: snap_rx,
            pending_output,
            next_queue_session_id,
            session_signal: sig_rx,
            end_info: end_rx,
            skipped_tx,
            load_error: load_error_watch_rx,
            load_error_tx,
            meter,
            spectrum,
            eq,
            fx,
            tempo,
        }
    }

    /// 测试用：注入空输出后端。生产代码走 [`Self::spawn`]。
    #[cfg(test)]
    pub(crate) fn spawn_with_test_output(
        resolver: mpsc::Sender<ResolveRequest>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Self {
        Self::spawn_with_output(
            resolver,
            Arc::new(EqControl::default()),
            Arc::new(CrossfadeControl::default()),
            None,
            None,
            output_factory,
        )
    }

    /// 测试用：同时注入空输出后端与自定义 [`VfsProvider`]。
    #[cfg(test)]
    pub(crate) fn spawn_with_test_output_and_vfs(
        resolver: mpsc::Sender<ResolveRequest>,
        output_factory: Arc<dyn OutputFactory>,
        vfs_provider: Arc<dyn VfsProvider>,
    ) -> Self {
        Self::spawn_with_output_and_vfs(
            resolver,
            Arc::new(EqControl::default()),
            Arc::new(CrossfadeControl::default()),
            None,
            None,
            output_factory,
            vfs_provider,
        )
    }

    /// 分配一个全局唯一且非零的队列会话 ID，用于将 `RestoreQueue` 精确锚定到暂存绑定。
    pub fn alloc_queue_session_id(&self) -> u64 {
        loop {
            let id = self.next_queue_session_id.fetch_add(1, Ordering::Relaxed);
            if id != 0 {
                return id;
            }
        }
    }

    /// 当前结束态元信息（处于播放/加载/暂停或尚未结束时为 `None`）。
    pub fn end_info(&self) -> Option<PlaybackEndInfo> {
        *self.end_info.borrow()
    }

    /// 订阅结束态元信息变化。
    pub fn subscribe_end_info(&self) -> watch::Receiver<Option<PlaybackEndInfo>> {
        self.end_info.clone()
    }

    /// 发送命令。
    pub fn send(&self, cmd: EngineCommand) -> Result<()> {
        match &cmd {
            EngineCommand::SetOutputDevice(device_id) => {
                self.pending_output.set_device(device_id.clone());
            }
            EngineCommand::SetOutputMode(mode) => {
                self.pending_output.set_mode(*mode);
            }
            _ => {}
        }
        self.commands
            .send(cmd)
            .map_err(|_| LekisError::internal("playback engine has stopped"))
    }

    /// 当前快照。
    pub fn snapshot(&self) -> PlaybackSnapshot {
        let mut snap = self.snapshot.borrow().clone();
        self.pending_output.overlay(&mut snap);
        snap
    }

    /// 订阅快照变化。
    pub fn subscribe(&self) -> watch::Receiver<PlaybackSnapshot> {
        self.snapshot.clone()
    }

    /// 订阅引擎自动跳过无法播放曲目的通知。
    pub fn subscribe_skips(&self) -> broadcast::Receiver<SkippedTrackNotice> {
        self.skipped_tx.subscribe()
    }

    /// 最近一次加载失败的结构化错误（成功起播后自动清空）。
    pub fn last_load_error(&self) -> Option<LoadErrorNotice> {
        self.load_error.borrow().clone()
    }

    /// 订阅引擎加载失败通知（包含瞬态源/网络超时错误，不会误报为单曲损坏跳过）。
    pub fn subscribe_load_errors(&self) -> broadcast::Receiver<LoadErrorNotice> {
        self.load_error_tx.subscribe()
    }

    /// 读取当前实时左右声道电平（归一化 RMS，`0.0..=1.0`）。
    ///
    /// 非播放状态自动返回 `(0.0, 0.0)`，避免指针停在旧读数上。
    pub fn audio_levels(&self) -> AudioLevels {
        if self.snapshot.borrow().state != PlaybackState::Playing {
            return AudioLevels::default();
        }
        self.meter.read()
    }

    /// 读取当前无锁 FFT 实时对数频谱（64 段归一化能量，`0.0..=1.0`）。
    ///
    /// 非播放状态返回全零频谱，未调用时实时回调不做任何 FFT 计算。
    pub fn audio_spectrum(&self) -> AudioSpectrum {
        if self.snapshot.borrow().state != PlaybackState::Playing {
            return AudioSpectrum::default();
        }
        self.spectrum.read_spectrum()
    }

    /// 获取发烧友 DSP 效果控制句柄（Crossfeed / Balance / DoP / Vocal 实时状态回读）。
    pub fn dsp_fx(&self) -> &Arc<DspFxControl> {
        &self.fx
    }

    /// 获取当前实时人声消减量（`0.0..=1.0`）。
    pub fn vocal_reduction(&self) -> f32 {
        self.fx.vocal_reduction()
    }

    /// 获取当前变调半音数（`-12.0..=+12.0`）。
    pub fn pitch_semitones(&self) -> f32 {
        self.tempo.pitch_semitones()
    }

    /// 读取当前实时音频信号路径遥测快照（音源属性、重采样、比特完美 / DoP 与全量 DSP 状态）。
    pub fn signal_path(&self) -> SignalPathInfo {
        let session = self.session_signal.borrow().clone();
        let output_device = self.snapshot().output_device;
        build_signal_path(&session, output_device, &self.eq, &self.fx, &self.tempo)
    }
}
