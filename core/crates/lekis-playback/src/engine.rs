//! 播放引擎：命令进、状态出。
//!
//! 引擎运行在自己的控制任务里，外部通过 [`EngineCommand`] 控制，通过 `watch` 通道读取 [`PlaybackSnapshot`]。
//! lekis-core 订阅快照并转成 `CoreEvent::PlaybackChanged` / `PositionTick` 推给 UI。
//!
//! 一条输出流由 [`Session`] 负责（解码线程 + 无锁环形缓冲 + cpal 输出），可以连续播多首。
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
//! 重复 / 随机 / 列表循环的语义完全复用 [`Queue::advance`]。

use crate::crossfade::CrossfadeControl;
use crate::dsp::DspFxControl;
use crate::eq::EqControl;
use crate::gapless::AudibleTrack;
use crate::meter::{AudioLevelMeter, AudioLevels, AudioSpectrum, SpectrumTap};
use crate::output::{AudioOutput, CpalOutput, OutputDevice, OutputMode};
use crate::queue::{Queue, ShuffleHint};
use crate::session::{
    CpalOutputFactory, EvictSessionOutcome, OutputFactory, Session, SessionStartOptions,
};
use crate::signal_path::{build_signal_path, SessionSignalInfo, SignalPathInfo};
use crate::spatial::AudioTap;
use crate::tempo::TempoControl;
use crate::{MediaLocation, MediaSource};
use lekis_types::{ErrorCode, LekisError, PlaybackState, RepeatMode, Result, ShuffleMode, TrackId};
use std::collections::{HashMap, VecDeque};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::runtime::Handle;
use tokio::sync::{broadcast, mpsc, oneshot, watch};

/// 进度回写的周期（毫秒）。UI 的进度条按这个节奏更新。
const TICK_MS: u64 = 200;

/// 预先解析好的下一首最多缓存几份（防止快速切歌时无限堆积）。
const PREFETCH_QUEUE_LIMIT: usize = 4;

/// 单次加载失败时连续自动跳过的最大曲目数上限（避免离线 / 音源故障时死循环）。
const MAX_CONSECUTIVE_SKIPS: usize = 10;

#[derive(Debug, Clone, Copy, Default)]
struct LoadOptions {
    start_paused: bool,
    initial_position_ms: Option<u64>,
    preserve_ab_loop: bool,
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
            playback_speed: 1.0,
            skip_silence: false,
            ab_loop_a_ms: None,
            ab_loop_b_ms: None,
        }
    }
}

/// 把曲目解析成可播放的媒体（由 lekis-core 实现：选源、离线优先、网络感知）。
pub type ResolveRequest = (TrackId, oneshot::Sender<Result<MediaSource>>);

/// 引擎句柄。
#[derive(Clone)]
pub struct PlaybackEngine {
    commands: mpsc::UnboundedSender<EngineCommand>,
    snapshot: watch::Receiver<PlaybackSnapshot>,
    session_signal: watch::Receiver<SessionSignalInfo>,
    end_info: watch::Receiver<Option<PlaybackEndInfo>>,
    skipped_tx: broadcast::Sender<SkippedTrackNotice>,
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
        Self::spawn_with_output(
            resolver,
            eq,
            crossfade,
            tap,
            cache_invalidator,
            Arc::new(CpalOutputFactory),
        )
    }

    /// 使用指定的输出后端工厂启动引擎（便于在无声卡环境下进行集成验证）。
    pub fn spawn_with_output_factory(
        resolver: mpsc::Sender<ResolveRequest>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Self {
        Self::spawn_with_output(
            resolver,
            Arc::new(EqControl::default()),
            Arc::new(CrossfadeControl::default()),
            None,
            cache_invalidator,
            output_factory,
        )
    }

    /// 和 [`Self::spawn`] 一样，但使用指定的输出后端工厂（测试注入空输出）。
    fn spawn_with_output(
        resolver: mpsc::Sender<ResolveRequest>,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tap: Option<Arc<dyn AudioTap>>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        output_factory: Arc<dyn OutputFactory>,
    ) -> Self {
        let (cmd_tx, cmd_rx) = mpsc::unbounded_channel();
        let (snap_tx, snap_rx) = watch::channel(PlaybackSnapshot::default());
        let (sig_tx, sig_rx) = watch::channel(SessionSignalInfo::idle(
            output_factory.default_backend_name(),
            OutputMode::Shared,
        ));
        let (end_tx, end_rx) = watch::channel(None);
        let (skipped_tx, _) = broadcast::channel(SKIPPED_CHANNEL_CAP);
        let meter = Arc::new(AudioLevelMeter::new());
        let spectrum = Arc::new(SpectrumTap::new());
        let fx = Arc::new(DspFxControl::default());
        let tempo = Arc::new(TempoControl::default());
        tokio::spawn(run(
            cmd_rx,
            snap_tx,
            sig_tx,
            end_tx,
            skipped_tx.clone(),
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
        ));
        Self {
            commands: cmd_tx,
            snapshot: snap_rx,
            session_signal: sig_rx,
            end_info: end_rx,
            skipped_tx,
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
        self.commands
            .send(cmd)
            .map_err(|_| LekisError::internal("playback engine has stopped"))
    }

    /// 当前快照。
    pub fn snapshot(&self) -> PlaybackSnapshot {
        self.snapshot.borrow().clone()
    }

    /// 订阅快照变化。
    pub fn subscribe(&self) -> watch::Receiver<PlaybackSnapshot> {
        self.snapshot.clone()
    }

    /// 订阅引擎自动跳过无法播放曲目的通知。
    pub fn subscribe_skips(&self) -> broadcast::Receiver<SkippedTrackNotice> {
        self.skipped_tx.subscribe()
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
        let output_device = self.snapshot.borrow().output_device.clone();
        build_signal_path(&session, output_device, &self.eq, &self.fx, &self.tempo)
    }
}

/// 自动跳过无法播放曲目时的步进方向。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum AutoSkipDirection {
    /// 不自动跳过（如切换输出设备重建会话或手动 Seek 重启会话）。
    None,
    /// 向后一首自动跳过。
    Forward,
    /// 向前一首自动跳过（用户点击“上一首”落到坏曲目时）。
    Backward,
}

/// 引擎内部状态。会把 `snap` 回写到 watch 通道。
struct State {
    queue: Queue,
    snap: PlaybackSnapshot,
    resolver: mpsc::Sender<ResolveRequest>,
    /// 缓存 / 离线文件解码失败时通知上层作废该缓存项的通道。
    cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
    /// 解码线程里做 VFS 阻塞读要用。
    handle: Handle,
    /// 当前曲目的播放会话（没在播时为 `None`）。
    session: Option<Session>,
    preview: Option<SourcePreview>,
    /// 已解析好、等着播的曲目（无缝换曲用）。
    prefetched: VecDeque<(TrackId, MediaSource)>,
    prefetch_rx: mpsc::UnboundedReceiver<(TrackId, Result<MediaSource>)>,
    prefetch_tx: mpsc::UnboundedSender<(TrackId, Result<MediaSource>)>,
    /// 当前曲目的媒体（repeat-one 时再预装一份用）。
    current_media: Option<MediaSource>,
    /// 已经交给会话预装、还没真正接上的下一首。
    queued_media: Option<(TrackId, MediaSource)>,
    /// 会话里已经预装的是哪一首（避免重复投递）。
    queued_next: Option<TrackId>,
    /// 上一次看到的可听边界 generation（区分自然切换 / seek 重建）。
    last_track_generation: u64,
    /// 上一次可听的拼接次数（引擎按增量推进队列）。
    last_audible_splice_count: u64,
    /// 上一次观察到的解码侧拼接次数（通常比可听边界领先一个缓冲区）。
    ///
    /// 很短的单曲（或单曲循环）会在可听边界到达之前就再次 EOF，所以预装不能等
    /// 队列推进：解码侧一拼上下一首，就立刻预装「下下首」。
    last_decoded_splice_count: u64,
    /// 会话输出后端工厂（生产 = cpal，测试可注入空输出）。
    output_factory: Arc<dyn OutputFactory>,
    /// 10 段均衡器参数（所有会话共享，运行中修改立即生效）。
    eq: Arc<EqControl>,
    /// 交叉淡入淡出参数（所有会话共享，运行中修改对下一首切歌立即生效）。
    crossfade: Arc<CrossfadeControl>,
    /// 倍速不变调 / 变调 / 跳过静音参数（所有会话共享，运行中立即生效）。
    tempo: Arc<TempoControl>,
    /// 发烧友 DSP 效果参数（交叉馈送 / 声道平衡 / DoP 开关，所有会话共享）。
    fx: Arc<DspFxControl>,
    /// A-B 复读区间（换曲自动清空）。
    ab_loop_a_ms: Option<u64>,
    ab_loop_b_ms: Option<u64>,
    /// 实时立体声电平表（挂接到每条输出会话的环形缓冲回调中）。
    meter: Arc<AudioLevelMeter>,
    /// 无锁实时 FFT 频谱采集器（挂接到每条输出会话的环形缓冲回调中）。
    spectrum: Arc<SpectrumTap>,
    /// 可选的多设备声场实时 PCM 分流钩子。
    tap: Option<Arc<dyn AudioTap>>,
    /// 用户选定的输出设备（PLY-05），`None` = 跟随系统默认。
    device_id: Option<String>,
    /// 输出模式（PLY-12）。
    mode: OutputMode,
    /// 是否开启样本级无缝播放（`playback.gapless`）。
    gapless: bool,
    /// 遇到无法解析或打开的曲目时是否自动跳到下一首（`playback.auto_skip_unplayable`）。
    auto_skip_unplayable: bool,
    /// 自动跳过曲目通知通道。
    skipped_tx: broadcast::Sender<SkippedTrackNotice>,
    /// 队列内容变了、快照里的 `queue` 需要重建。
    queue_dirty: bool,
    /// 刚才因为队列编辑取消了预装：如果解码器已经拼上旧歌但还没播到，
    /// 需要重建会话，让编辑立刻生效（否则会听到与队列不一致的下一首）。
    gapless_next_invalidated: bool,
    /// 命令通道。放在状态里，是为了打开曲目（网络源可能要等十几秒）的时候
    /// 也能继续收命令，不让整个播放器卡住。
    inbox: mpsc::UnboundedReceiver<EngineCommand>,
    /// 音频焦点闪避系数（1 = 不压低），见 [`EngineCommand::SetDuck`]。
    duck: f32,
    /// 加载期间收到、要等加载结束（或马上，排在最前）处理的命令。
    pending: VecDeque<EngineCommand>,
    /// 快照通道（加载期间也要把音量 / 暂停之类的变化推出去）。
    snapshot_tx: watch::Sender<PlaybackSnapshot>,
    /// 会话侧信号路径遥测通道。
    session_signal_tx: watch::Sender<SessionSignalInfo>,
    /// 结束态元信息及其发布通道。
    end_info: Option<PlaybackEndInfo>,
    end_seq: u64,
    end_info_tx: watch::Sender<Option<PlaybackEndInfo>>,
}

struct SourcePreview {
    id: u32,
    session: Session,
    media: MediaSource,
    original_state: PlaybackState,
}

impl State {
    #[allow(clippy::too_many_arguments)]
    fn new(
        resolver: mpsc::Sender<ResolveRequest>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        handle: Handle,
        snap: PlaybackSnapshot,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        fx: Arc<DspFxControl>,
        meter: Arc<AudioLevelMeter>,
        spectrum: Arc<SpectrumTap>,
        tap: Option<Arc<dyn AudioTap>>,
        output_factory: Arc<dyn OutputFactory>,
        inbox: mpsc::UnboundedReceiver<EngineCommand>,
        snapshot_tx: watch::Sender<PlaybackSnapshot>,
        session_signal_tx: watch::Sender<SessionSignalInfo>,
        end_info_tx: watch::Sender<Option<PlaybackEndInfo>>,
        skipped_tx: broadcast::Sender<SkippedTrackNotice>,
    ) -> Self {
        let (tx, rx) = mpsc::unbounded_channel();
        Self {
            queue: Queue::default(),
            snap,
            resolver,
            cache_invalidator,
            handle,
            session: None,
            preview: None,
            prefetched: VecDeque::new(),
            prefetch_rx: rx,
            prefetch_tx: tx,
            current_media: None,
            queued_media: None,
            queued_next: None,
            last_track_generation: 0,
            last_audible_splice_count: 0,
            last_decoded_splice_count: 0,
            output_factory,
            eq,
            crossfade,
            tempo,
            fx,
            ab_loop_a_ms: None,
            ab_loop_b_ms: None,
            meter,
            spectrum,
            tap,
            device_id: None,
            mode: OutputMode::Shared,
            gapless: true,
            auto_skip_unplayable: true,
            skipped_tx,
            queue_dirty: false,
            gapless_next_invalidated: false,
            inbox,
            duck: 1.0,
            pending: VecDeque::new(),
            snapshot_tx,
            session_signal_tx,
            end_info: None,
            end_seq: 0,
            end_info_tx,
        }
    }

    /// 记录一次明确的播放结束原因（调用前需先完成 `refresh_queue_fields` 以确保版本号一致）。
    fn record_end(&mut self, reason: PlaybackEndReason) {
        self.end_seq = self.end_seq.wrapping_add(1);
        self.end_info = Some(PlaybackEndInfo {
            reason,
            queue_version: self.snap.queue_version,
            last_track_id: self.snap.track_id,
            seq: self.end_seq,
        });
    }

    /// 清除结束态标记（恢复播放、重新加载或进入暂停态时调用）。
    fn clear_end(&mut self) {
        self.end_info = None;
    }

    /// 实际给输出的音量：用户音量 × 闪避系数。
    fn effective_volume(&self) -> f32 {
        self.snap.volume * self.duck
    }

    /// 把当前快照与会话信号路径遥测推给订阅者。
    fn publish(&self) {
        self.end_info_tx.send_if_modified(|current| {
            if *current != self.end_info {
                *current = self.end_info;
                true
            } else {
                false
            }
        });
        self.snapshot_tx.send_replace(self.snap.clone());
        let signal = match self.session.as_ref() {
            Some(session) => session.signal_info(),
            None => SessionSignalInfo::idle(
                self.output_factory.default_backend_name(),
                self.snap.output_mode,
            ),
        };
        self.session_signal_tx.send_replace(signal);
    }

    fn ab_loop_active(&self) -> bool {
        matches!(
            (self.ab_loop_a_ms, self.ab_loop_b_ms),
            (Some(a), Some(b)) if b > a.saturating_add(200)
        )
    }

    fn clear_active_track_state(&mut self, clear_ab_loop: bool) {
        if clear_ab_loop {
            self.ab_loop_a_ms = None;
            self.ab_loop_b_ms = None;
            self.snap.ab_loop_a_ms = None;
            self.snap.ab_loop_b_ms = None;
        }
        self.current_media = None;
        self.queued_media = None;
        self.queued_next = None;
        self.gapless_next_invalidated = false;
        self.last_track_generation = 0;
        self.last_audible_splice_count = 0;
        self.last_decoded_splice_count = 0;
    }

    /// 关掉当前会话（幂等）。会停掉 cpal 流并 join 解码线程。
    fn close_session(&mut self) {
        if let Some(mut session) = self.session.take() {
            session.stop();
        }
        self.meter.reset();
        self.spectrum.reset();
    }

    /// 关掉当前会话并额外等待所有打开 `track_id` 的后台预装线程回收（用于删盘前彻底释放 OS 文件句柄）。
    fn close_session_releasing(&mut self, track_id: TrackId) {
        if let Some(mut session) = self.session.take() {
            session.stop_releasing(track_id);
        }
        self.meter.reset();
        self.spectrum.reset();
    }

    /// 处理一条命令（不含 Shutdown）。
    async fn handle(&mut self, cmd: EngineCommand) {
        if self.preview.is_some()
            && !matches!(
                &cmd,
                EngineCommand::FinishSourcePreview { .. }
                    | EngineCommand::SetVolume(_)
                    | EngineCommand::SetDuck(_)
            )
        {
            let _ = self.finish_preview(false);
        }
        match cmd {
            EngineCommand::PreviewSource { id, media, reply } => {
                let result = self.start_preview(id, media).await;
                if reply.send(result).is_err() && self.preview.is_some() {
                    let _ = self.finish_preview(false);
                }
                return;
            }
            EngineCommand::FinishSourcePreview { id, keep, reply } => {
                let result = if self.preview.as_ref().is_some_and(|active| active.id == id) {
                    self.finish_preview(keep)
                } else {
                    Err(LekisError::invalid("试听已结束"))
                };
                let _ = reply.send(result);
            }
            EngineCommand::ReloadSource(track) => {
                self.invalidate_prefetch();
                self.queued_media = None;
                if self.snap.track_id == Some(track) {
                    self.reopen_session().await;
                }
            }
            EngineCommand::EvictTrack {
                track_id,
                remove_from_queue,
                reply,
            } => {
                self.drain_prefetch();
                let mut evicted = self.prefetched.iter().any(|(id, _)| *id == track_id);
                self.invalidate_prefetch();
                if self
                    .queued_media
                    .as_ref()
                    .is_some_and(|(id, _)| *id == track_id)
                {
                    self.queued_media = None;
                    evicted = true;
                }
                if self.queued_next == Some(track_id) {
                    self.queued_next = None;
                    evicted = true;
                }

                if remove_from_queue {
                    let outcome = self.queue.remove_track(track_id);
                    if outcome.removed_count > 0 {
                        self.queue_dirty = true;
                        evicted = true;
                    }
                    let audible_is_target = self
                        .session
                        .as_ref()
                        .is_some_and(|s| s.audible_track().map(|t| t.track_id) == Some(track_id));
                    if outcome.was_current
                        || audible_is_target
                        || self.snap.track_id == Some(track_id)
                    {
                        let was_playing = self.snap.state == PlaybackState::Playing;
                        self.close_session_releasing(track_id);
                        self.ab_loop_a_ms = None;
                        self.ab_loop_b_ms = None;
                        self.snap.ab_loop_a_ms = None;
                        self.snap.ab_loop_b_ms = None;
                        self.current_media = None;
                        self.queued_media = None;
                        self.queued_next = None;
                        self.gapless_next_invalidated = false;
                        self.last_track_generation = 0;
                        self.last_audible_splice_count = 0;
                        self.last_decoded_splice_count = 0;
                        self.snap.position_ms = 0;
                        evicted = true;
                        if self.queue.is_empty() {
                            self.snap.track_id = None;
                            self.snap.duration_ms = 0;
                            self.snap.state = PlaybackState::Idle;
                            self.refresh_queue_fields();
                            self.record_end(PlaybackEndReason::Cleared);
                        } else if was_playing {
                            self.load_current().await;
                        } else {
                            self.snap.track_id = self.queue.current();
                            self.snap.duration_ms = 0;
                            if self.snap.state != PlaybackState::Idle {
                                self.snap.state = PlaybackState::Paused;
                            }
                            self.refresh_queue_fields();
                        }
                    } else {
                        let mut needs_reopen = self
                            .current_media
                            .as_ref()
                            .is_some_and(|m| m.track_id == track_id);
                        if let Some(session) = self.session.as_mut() {
                            match session.evict_track_sync(track_id) {
                                EvictSessionOutcome::NotHeld => {}
                                EvictSessionOutcome::ClearedNext => {
                                    evicted = true;
                                }
                                EvictSessionOutcome::HeldByActive => {
                                    evicted = true;
                                    needs_reopen = true;
                                }
                            }
                        }
                        if needs_reopen {
                            let resume_at = self
                                .session
                                .as_ref()
                                .map(|s| s.position_ms())
                                .unwrap_or(self.snap.position_ms);
                            let was_playing = self.snap.state == PlaybackState::Playing;
                            self.close_session_releasing(track_id);
                            self.reopen_after_close(resume_at, was_playing).await;
                        }
                    }
                    self.refresh_queue_fields();
                    self.sync_gapless_next();
                    self.spawn_prefetch();
                    self.pump_gapless();
                } else {
                    let is_current_audible = self.snap.track_id == Some(track_id)
                        || self
                            .current_media
                            .as_ref()
                            .is_some_and(|m| m.track_id == track_id)
                        || self.session.as_ref().is_some_and(|s| {
                            s.audible_track().map(|t| t.track_id) == Some(track_id)
                        });
                    if is_current_audible {
                        let pos = self
                            .session
                            .as_ref()
                            .map(|s| s.position_ms())
                            .unwrap_or(self.snap.position_ms);
                        let had_session = self.session.is_some();
                        self.close_session_releasing(track_id);
                        self.current_media = None;
                        self.queued_media = None;
                        self.queued_next = None;
                        self.gapless_next_invalidated = false;
                        self.last_track_generation = 0;
                        self.last_audible_splice_count = 0;
                        self.last_decoded_splice_count = 0;
                        self.snap.position_ms = pos;
                        if self.snap.state == PlaybackState::Playing {
                            self.snap.state = PlaybackState::Paused;
                        }
                        if had_session {
                            evicted = true;
                        }
                    } else if let Some(session) = self.session.as_mut() {
                        match session.evict_track_sync(track_id) {
                            EvictSessionOutcome::NotHeld => {}
                            EvictSessionOutcome::ClearedNext => {
                                evicted = true;
                            }
                            EvictSessionOutcome::HeldByActive => {
                                evicted = true;
                                let pos = session.position_ms();
                                let was_playing = self.snap.state == PlaybackState::Playing;
                                self.close_session_releasing(track_id);
                                self.reopen_after_close(pos, was_playing).await;
                            }
                        }
                    }
                    self.refresh_queue_fields();
                }
                let _ = reply.send(evicted);
                return;
            }
            EngineCommand::RestoreQueue {
                tracks,
                start,
                shuffle,
                repeat,
                start_paused,
                initial_position_ms,
                preserve_current_if_same,
            } => {
                let prev_track = self.snap.track_id;
                let has_live_session = self.session.is_some();
                let target_shuffle = shuffle.unwrap_or_else(|| self.queue.shuffle());
                let target_repeat = repeat.unwrap_or_else(|| self.queue.repeat());
                self.queue_dirty = true;
                self.queue
                    .restore_ordered(tracks, start, target_shuffle, target_repeat);
                self.invalidate_prefetch();
                if self.queue.is_empty() {
                    self.close_session();
                    self.clear_active_track_state(true);
                    self.snap.position_ms = 0;
                    self.snap.duration_ms = 0;
                    self.snap.state = PlaybackState::Ended;
                    self.refresh_queue_fields();
                    self.record_end(PlaybackEndReason::Cleared);
                } else if preserve_current_if_same
                    && has_live_session
                    && prev_track == self.queue.current()
                {
                    // 队列 Undo 等场景：当前正在播放/暂停的曲目未变，保持会话与播放进度不断流。
                } else {
                    self.snap.position_ms = initial_position_ms.unwrap_or(0);
                    self.load_current_with_options(
                        AutoSkipDirection::Forward,
                        LoadOptions {
                            start_paused,
                            initial_position_ms,
                            preserve_ab_loop: false,
                        },
                    )
                    .await;
                }
            }
            EngineCommand::JumpToQueueIndex(pos) => {
                if self.queue.jump_to(pos).is_none() {
                    return;
                }
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::ClearUpcoming => {
                if self.queue.clear_upcoming() > 0 {
                    self.queue_dirty = true;
                    self.invalidate_gapless_next();
                    self.spawn_prefetch();
                }
            }
            EngineCommand::ShuffleUpcoming => {
                if self.queue.shuffle_upcoming(lekis_types::now_ms() as u64) > 0 {
                    self.queue_dirty = true;
                    self.invalidate_gapless_next();
                    self.spawn_prefetch();
                }
            }
            EngineCommand::RemoveQueueIndices(indices) => {
                let outcome = self.queue.remove_indices(&indices);
                if outcome.removed_count == 0 {
                    return;
                }
                self.queue_dirty = true;
                if outcome.removed_current {
                    self.snap.position_ms = 0;
                    if self.queue.is_empty() {
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = None;
                        self.snap.duration_ms = 0;
                        self.snap.state = PlaybackState::Idle;
                        self.refresh_queue_fields();
                        self.record_end(PlaybackEndReason::Cleared);
                    } else if self.snap.state == PlaybackState::Playing {
                        self.load_current().await;
                    } else {
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = self.queue.current();
                        self.snap.duration_ms = 0;
                        if self.snap.state != PlaybackState::Idle {
                            self.snap.state = PlaybackState::Paused;
                        }
                    }
                } else {
                    self.invalidate_gapless_next();
                }
                self.spawn_prefetch();
            }
            EngineCommand::QueryQueueVersion(reply) => {
                self.refresh_queue_fields();
                let _ = reply.send(self.snap.queue_version);
                return;
            }
            EngineCommand::SetQueue { tracks, start } => {
                self.queue_dirty = true;
                self.queue.set(tracks, start);
                self.prefetched.clear();
                self.snap.position_ms = 0;
                if self.queue.is_empty() {
                    self.close_session();
                    self.ab_loop_a_ms = None;
                    self.ab_loop_b_ms = None;
                    self.snap.ab_loop_a_ms = None;
                    self.snap.ab_loop_b_ms = None;
                    self.current_media = None;
                    self.queued_media = None;
                    self.queued_next = None;
                    self.gapless_next_invalidated = false;
                    self.last_track_generation = 0;
                    self.last_audible_splice_count = 0;
                    self.last_decoded_splice_count = 0;
                    self.snap.duration_ms = 0;
                    self.snap.state = PlaybackState::Ended;
                    self.refresh_queue_fields();
                    self.record_end(PlaybackEndReason::Cleared);
                } else {
                    self.load_current().await;
                }
            }
            EngineCommand::AutoContinueQueue {
                expected_queue_version,
                expected_end_seq,
                tracks,
            } => {
                if tracks.is_empty() {
                    return;
                }
                let still_same_natural_end = self.snap.state == PlaybackState::Ended
                    && self.snap.queue_version == expected_queue_version
                    && self.snap.repeat == RepeatMode::Off
                    && !self.queue.is_empty()
                    && self.end_info.is_some_and(|info| {
                        info.reason == PlaybackEndReason::Natural && info.seq == expected_end_seq
                    });
                if !still_same_natural_end {
                    tracing::debug!(
                        target: "playback",
                        expected_queue_version,
                        current_queue_version = self.snap.queue_version,
                        expected_end_seq,
                        "ignoring stale auto-continue queue after state or queue changed"
                    );
                    return;
                }
                self.queue_dirty = true;
                self.queue.set(tracks, 0);
                self.prefetched.clear();
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::Play => {
                if self.session.is_some() {
                    if let Err(e) = self.session.as_mut().map(|s| s.resume()).unwrap_or(Ok(())) {
                        tracing::warn!(target: "playback", error = %e, "cannot resume output");
                    } else {
                        self.snap.state = PlaybackState::Playing;
                        self.clear_end();
                    }
                } else if self.queue.current().is_some() {
                    // 上次解析失败、驱逐释放句柄后暂停、或结束后用户已显式拖动进度条：
                    // 保留当前暂停/已 seek 的 `position_ms` 从该处恢复，仅当位置为 0 时从头开播。
                    let resume_pos = if matches!(
                        self.snap.state,
                        PlaybackState::Paused | PlaybackState::Ended
                    ) && self.snap.position_ms > 0
                    {
                        Some(self.snap.position_ms)
                    } else {
                        None
                    };
                    self.snap.position_ms = resume_pos.unwrap_or(0);
                    self.load_current_with_options(
                        AutoSkipDirection::Forward,
                        LoadOptions {
                            start_paused: false,
                            initial_position_ms: resume_pos,
                            preserve_ab_loop: resume_pos.is_some(),
                        },
                    )
                    .await;
                }
            }
            EngineCommand::Pause => {
                if self.snap.state == PlaybackState::Playing {
                    if let Some(session) = self.session.as_mut() {
                        if let Err(e) = session.pause() {
                            tracing::warn!(target: "playback", error = %e, "cannot pause output");
                        }
                    }
                    self.snap.state = PlaybackState::Paused;
                    self.clear_end();
                }
            }
            EngineCommand::Next => {
                if self.queue.advance(true).is_none() {
                    self.close_session();
                    self.snap.position_ms = 0;
                    self.snap.state = PlaybackState::Ended;
                    self.refresh_queue_fields();
                    self.record_end(PlaybackEndReason::Stopped);
                    return;
                }
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::Previous => {
                let moved_back =
                    if self.snap.state == PlaybackState::Ended || self.snap.position_ms <= 3_000 {
                        let prev_pos = self.queue.position();
                        self.queue.previous();
                        self.queue.position() != prev_pos
                    } else {
                        false
                    };
                self.snap.position_ms = 0;
                let dir = if moved_back {
                    AutoSkipDirection::Backward
                } else {
                    AutoSkipDirection::None
                };
                self.load_current_with_skip(dir).await;
            }
            EngineCommand::Seek(ms) => {
                let target = match self.snap.duration_ms {
                    0 => ms,
                    duration => ms.min(duration),
                };
                self.snap.position_ms = target;
                let audible = self
                    .session
                    .as_ref()
                    .and_then(|session| session.audible_track());
                let active = self
                    .session
                    .as_ref()
                    .and_then(|session| session.active_track_id());
                // 解码器已经拼到下一首、但耳朵还在上一首的最后 300 ms：用户点的
                // 是「上一首」的进度条，不能把 seek 应用到还没播到的下一首。
                // 手动 seek 允许有缝：在这一首上重建会话再跳。
                let mut restarted_paused = false;
                if let (Some(audible), Some(active)) = (audible, active) {
                    if audible.track_id != active {
                        tracing::debug!(
                            target: "playback::gapless",
                            audible = %audible.track_id,
                            decoding = %active,
                            target_ms = target,
                            "seek targets the audible track; restarting before the splice"
                        );
                        let was_playing = self.snap.state == PlaybackState::Playing;
                        self.load_current_with_skip(AutoSkipDirection::None).await;
                        self.snap.position_ms = target;
                        restarted_paused = !was_playing;
                    }
                }
                if let Some(session) = self.session.as_mut() {
                    if let Err(e) = session.seek(target) {
                        tracing::warn!(target: "playback", position_ms = target, error = %e, "seek failed");
                    } else if restarted_paused {
                        let _ = session.pause();
                        self.snap.state = PlaybackState::Paused;
                    }
                }
            }
            EngineCommand::SetRepeat(mode) => {
                self.queue.set_repeat(mode);
                // 重复 / 循环模式变了，「下一首」可能就不一样了：丢掉已预装的下一首。
                self.invalidate_gapless_next();
                self.spawn_prefetch();
            }
            EngineCommand::SetShuffle(mode) => {
                if mode != self.queue.shuffle() {
                    self.queue_dirty = true;
                    self.queue.set_shuffle(mode, lekis_types::now_ms() as u64);
                    self.invalidate_gapless_next();
                    self.spawn_prefetch();
                }
            }
            EngineCommand::AddToQueue(tracks) | EngineCommand::PlayNext(tracks)
                if self.queue.is_empty() =>
            {
                if tracks.is_empty() {
                    return;
                }
                self.queue_dirty = true;
                self.queue.set(tracks, 0);
                self.prefetched.clear();
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::AddToQueue(tracks) => {
                self.queue_dirty = true;
                self.queue.append(tracks);
                self.spawn_prefetch();
            }
            EngineCommand::PlayNext(tracks) => {
                self.queue_dirty = true;
                self.queue.insert_after_current(tracks);
                self.invalidate_gapless_next();
                self.spawn_prefetch();
            }
            EngineCommand::RemoveFromQueue(pos) => {
                let was_current = self.queue.position() == Some(pos);
                if self.queue.remove_at(pos).is_none() {
                    return;
                }
                self.queue_dirty = true;
                if was_current {
                    self.snap.position_ms = 0;
                    if self.queue.is_empty() {
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = None;
                        self.snap.duration_ms = 0;
                        self.snap.state = PlaybackState::Idle;
                        self.refresh_queue_fields();
                        self.record_end(PlaybackEndReason::Cleared);
                    } else if self.snap.state == PlaybackState::Playing {
                        self.load_current().await;
                    } else {
                        // 暂停中：换成新的当前曲目，但不出声；清掉旧曲 A-B 复读与媒体缓存，用户点播放时再加载。
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = self.queue.current();
                        self.snap.duration_ms = 0;
                        if self.snap.state != PlaybackState::Idle {
                            self.snap.state = PlaybackState::Paused;
                        }
                    }
                }
                self.spawn_prefetch();
            }
            EngineCommand::MoveInQueue { from, to } => {
                if self.queue.move_item(from, to) && from != to {
                    self.queue_dirty = true;
                    self.spawn_prefetch();
                }
            }
            EngineCommand::SetGapless(enabled) => {
                self.gapless = enabled;
                self.snap.gapless = enabled;
                // 解码线程在 EOF 时读这个开关：关掉后即使为交叉淡入淡出预装了下一首，
                // 也不会在 EOF 做样本级拼接（正在播的会话立即生效，不用重开）。
                self.crossfade.set_gapless(enabled);
                if self.needs_preopen() {
                    self.spawn_prefetch();
                } else {
                    self.prefetched.clear();
                    self.invalidate_gapless_next();
                }
            }
            EngineCommand::SetCrossfade {
                duration_ms,
                smart_silence,
            } => {
                self.crossfade.set_duration_ms(duration_ms);
                self.crossfade.set_smart_silence(smart_silence);
                if self.needs_preopen() {
                    self.spawn_prefetch();
                    self.pump_gapless();
                } else {
                    self.prefetched.clear();
                    self.invalidate_gapless_next();
                }
            }
            EngineCommand::SetTempo {
                speed,
                skip_silence,
            } => {
                self.tempo.set_speed(speed);
                self.tempo.set_skip_silence(skip_silence);
                self.snap.playback_speed = self.tempo.speed();
                self.snap.skip_silence = self.tempo.skip_silence();
            }
            EngineCommand::SetPitch(semitones) => {
                self.tempo.set_pitch_semitones(semitones);
            }
            EngineCommand::SetCrossfeed {
                enabled,
                cutoff_hz,
                feed_db,
            } => {
                self.fx.set_crossfeed(enabled, cutoff_hz, feed_db);
            }
            EngineCommand::SetBalance(balance) => {
                self.fx.set_balance(balance);
            }
            EngineCommand::SetVocalReduction(amount) => {
                self.fx.set_vocal_reduction(amount);
            }
            EngineCommand::SetDopEnabled(enabled) => {
                let prev = self.fx.dop_enabled();
                self.fx.set_dop_enabled(enabled);
                if prev != enabled && self.mode == OutputMode::Exclusive && self.session.is_some() {
                    self.reopen_session().await;
                }
            }
            EngineCommand::SetAbLoop { a_ms, b_ms } => {
                let (a, b) = match (a_ms, b_ms) {
                    (Some(a), Some(b)) if b <= a => (Some(b), Some(a)),
                    pair => pair,
                };
                self.ab_loop_a_ms = a;
                self.ab_loop_b_ms = b;
                self.snap.ab_loop_a_ms = a;
                self.snap.ab_loop_b_ms = b;
                if self.ab_loop_active() {
                    // A-B 复读生效期间抑制无缝拼接与交叉淡变，防止 B 点接近曲尾时提前切入下一首。
                    self.invalidate_gapless_next();
                }
            }
            EngineCommand::SetShuffleHints {
                hints,
                rebuild,
                expected_queue_version,
            } => {
                if let Some(expected) = expected_queue_version {
                    if self.snap.queue_version != expected {
                        return;
                    }
                }
                if rebuild {
                    let before = self.queue.ordered();
                    self.queue.set_smart_hints(hints);
                    if self.queue.ordered() != before {
                        self.queue_dirty = true;
                        self.invalidate_gapless_next();
                        self.spawn_prefetch();
                    }
                } else {
                    self.queue.seed_smart_hints(hints);
                }
            }
            EngineCommand::SetVolume(v) => {
                let v = v.clamp(0.0, 1.0);
                self.snap.volume = v;
                let effective = self.effective_volume();
                if let Some(preview) = &mut self.preview {
                    preview.session.set_volume(effective);
                }
                if let Some(session) = self.session.as_mut() {
                    session.set_volume(effective);
                }
            }
            EngineCommand::SetDuck(d) => {
                self.duck = d.clamp(0.0, 1.0);
                let effective = self.effective_volume();
                if let Some(preview) = &mut self.preview {
                    preview.session.set_volume(effective);
                }
                if let Some(session) = self.session.as_mut() {
                    session.set_volume(effective);
                }
            }
            EngineCommand::SetOutputDevice(device_id) => {
                if let Some(requested) = device_id.as_deref() {
                    if !self.device_exists(requested) {
                        tracing::warn!(
                            target: "playback",
                            device = %requested,
                            "requested output device is not present, keeping the current one"
                        );
                        return;
                    }
                }
                if device_id == self.device_id {
                    // 同一个设备：不重建流（重建会有一声咔嗒）。
                    return;
                }
                self.device_id = device_id.clone();
                self.snap.output_device = device_id;
                self.reopen_session().await;
            }
            EngineCommand::SetOutputMode(mode) => {
                if mode == self.mode {
                    return;
                }
                self.mode = mode;
                self.snap.output_mode = mode;
                self.reopen_session().await;
            }
            EngineCommand::SetAutoSkipUnplayable(enabled) => {
                self.auto_skip_unplayable = enabled;
            }
            EngineCommand::RefreshOutputMode => {
                let tap_active = self.tap.as_ref().is_some_and(|t| t.is_active());
                let want_shared = tap_active || self.mode == OutputMode::Shared;
                let is_native = self
                    .session
                    .as_ref()
                    .is_some_and(|s| s.native_bit_perfect());
                if (want_shared && is_native) || (!want_shared && !is_native) {
                    self.reopen_session().await;
                }
            }
            EngineCommand::Shutdown => {}
        }
        self.refresh_queue_fields();
        // 队列可能刚被编辑过：如果「下一首」变了，通知会话丢掉旧的预装，再补一次预解析。
        self.sync_gapless_next();
        self.spawn_prefetch();
        // 编辑发生时解码器可能已经把旧歌拼进缓冲（还没播到）。样本收不回来，
        // 只能重建会话回到可听曲目，让队列编辑立刻生效（手动操作允许有缝）。
        if self.gapless_next_invalidated {
            self.gapless_next_invalidated = false;
            let pending_splice = self
                .session
                .as_ref()
                .map(|session| session.splice_count() > self.last_audible_splice_count)
                .unwrap_or(false);
            if pending_splice
                && matches!(
                    self.snap.state,
                    PlaybackState::Playing | PlaybackState::Paused
                )
            {
                tracing::info!(
                    target: "playback::gapless",
                    "queue edited after a splice was decoded; restarting to honor the edit"
                );
                self.reopen_session().await;
            }
        }
        self.pump_gapless();
    }

    /// 这个设备 ID 是否真的在系统里（枚举失败时不做判断，交给后端兜底）。
    fn device_exists(&self, device_id: &str) -> bool {
        match list_output_devices() {
            Ok(devices) if devices.is_empty() => true,
            Ok(devices) => devices.iter().any(|device| device.id == device_id),
            Err(e) => {
                tracing::debug!(target: "playback", error = %e, "cannot enumerate devices");
                true
            }
        }
    }

    /// 换设备 / 换模式后重建会话，并从当前播放位置接着放。
    async fn reopen_session(&mut self) {
        if self.session.is_none() {
            // 没在播（或上次启动失败）：只记下选择，下次 load_current 生效。
            return;
        }
        let resume_at = self.session.as_ref().map(|s| s.position_ms()).unwrap_or(0);
        let was_playing = self.snap.state == PlaybackState::Playing;
        self.reopen_after_close(resume_at, was_playing).await;
    }

    async fn reopen_after_close(&mut self, resume_at: u64, was_playing: bool) {
        self.load_current_with_options(
            AutoSkipDirection::None,
            LoadOptions {
                start_paused: !was_playing,
                initial_position_ms: (resume_at > 0).then_some(resume_at),
                preserve_ab_loop: true,
            },
        )
        .await;
    }

    /// 定时推进：回写播放位置、处理"这首放完了"。
    async fn on_tick(&mut self) {
        if self.preview.is_some() {
            return;
        }
        let Some(session) = self.session.as_ref() else {
            return;
        };
        let position = session.position_ms();
        let finished = session.finished();
        let worker_dead = session.worker_finished();
        let underruns = session.underruns();
        let audible = session.audible_track();
        let active_id = session.active_track_id();
        let decoded_splices = session.splice_count();
        self.snap.position_ms = position;

        // A-B 复读：播到 B 点（或 B 距 EOF 极近已触发流结束）后跳回 A 点。
        if self.snap.state == PlaybackState::Playing {
            if let (Some(a), Some(b)) = (self.ab_loop_a_ms, self.ab_loop_b_ms) {
                if b > a.saturating_add(200)
                    && (position >= b || finished || (worker_dead && underruns > 0))
                {
                    let audible_matches =
                        audible.as_ref().map(|t| t.track_id) == self.snap.track_id;
                    let active_matches = active_id == self.snap.track_id;
                    if !worker_dead && audible_matches && active_matches {
                        if let Some(session) = self.session.as_mut() {
                            if session.seek(a).is_ok() {
                                self.snap.position_ms = a;
                                return;
                            }
                        }
                    }
                    // 解码线程已在 EOF 提前退出，或存在已排队的拼接/交叉淡变：
                    // 在当前曲目 A 点原地重建会话并保留 A-B 区间，绝不误切下一首或停止。
                    self.reopen_after_close(a, true).await;
                    return;
                }
            }
        }

        // 0) 解码侧已经接上的下一首（可能还领先可听位置 300 ms）：先把内部媒体状态
        //    前移，才能马上预装「下下首」，避免短曲在队列推进前又 EOF。
        self.observe_decoded_splices();

        // 1) 解码线程已经拼接的下一首，只有播放位置追上拼接点后才算「可听」。
        //    这时才推进队列，UI 不会提前 300 ms 跳到下一首。
        if let Some(track) = audible.as_ref() {
            if track.generation != self.last_track_generation {
                self.last_track_generation = track.generation;
                self.handle_audible_boundary(track, decoded_splices);
            }
        }

        if finished || (worker_dead && underruns > 0) {
            // 没有可接的下一首（关闭无缝、预装失败、队列结束）：退回重建会话。
            tracing::debug!(
                target: "playback",
                track = ?self.snap.track_id,
                position_ms = position,
                decoded_splices,
                "track finished without a gapless splice, advancing"
            );
            let began = Instant::now();
            let next = self.queue.advance(false);
            self.snap.position_ms = 0;
            if next.is_none() {
                self.close_session();
                self.snap.state = PlaybackState::Ended;
                self.refresh_queue_fields();
                self.record_end(PlaybackEndReason::Natural);
                return;
            }
            self.load_current().await;
            if self.snap.state == PlaybackState::Playing {
                let gap_ms = began.elapsed().as_millis() as u64;
                if self.gapless {
                    tracing::warn!(
                        target: "playback::gapless",
                        track = ?self.snap.track_id,
                        gap_ms,
                        "no prepared next track; restarted the output (audible gap)"
                    );
                } else {
                    tracing::debug!(
                        target: "playback::gapless",
                        track = ?self.snap.track_id,
                        gap_ms,
                        "gapless playback disabled, session restarted"
                    );
                }
            }
        } else {
            self.refresh_queue_fields();
            // 若解码侧刚完成无缝拼接前移，立即发起下一首预解析并收割已就绪的预装。
            self.spawn_prefetch();
            self.drain_prefetch();
            self.pump_gapless();
        }
    }

    async fn start_preview(&mut self, id: u32, media: MediaSource) -> Result<()> {
        if self.snap.track_id != Some(media.track_id) {
            return Err(LekisError::invalid("当前曲目已变化"));
        }
        let was_playing = self.snap.state == PlaybackState::Playing;
        if let Some(session) = self.session.as_mut() {
            if was_playing {
                session.pause()?;
            }
            self.snap.position_ms = session.position_ms();
        }
        let original_state = self.snap.state;
        let effective_mode = if self.tap.as_ref().is_some_and(|t| t.is_active()) {
            OutputMode::Shared
        } else {
            self.mode
        };
        let opening = Session::start_with_full_controls(
            &media,
            self.device_id.as_deref(),
            effective_mode,
            self.effective_volume(),
            self.handle.clone(),
            self.eq.clone(),
            self.crossfade.clone(),
            self.tempo.clone(),
            self.fx.clone(),
            Some(self.meter.clone()),
            Some(self.spectrum.clone()),
            self.tap.clone(),
            self.output_factory.clone(),
        );
        let candidate = tokio::select! {
            result = opening => result,
            command = self.inbox.recv() => {
                self.pending.push_back(command.unwrap_or(EngineCommand::Shutdown));
                Err(LekisError::invalid("播放操作已中断试听"))
            }
        };
        match candidate {
            Ok(session) => {
                self.snap.state = PlaybackState::Paused;
                self.preview = Some(SourcePreview {
                    id,
                    media,
                    session,
                    original_state,
                });
                Ok(())
            }
            Err(error) => {
                if was_playing {
                    if let Some(original) = &mut self.session {
                        original.resume()?;
                    }
                }
                Err(error)
            }
        }
    }

    fn finish_preview(&mut self, keep: bool) -> Result<()> {
        let Some(mut preview) = self.preview.take() else {
            return Ok(());
        };
        let was_playing = preview.original_state == PlaybackState::Playing;
        let prepared = if keep {
            let pause = if was_playing {
                Ok(())
            } else {
                preview.session.pause()
            };
            pause.and_then(|()| preview.session.seek(self.snap.position_ms))
        } else {
            Ok(())
        };
        if keep && prepared.is_ok() {
            self.close_session();
            self.snap.duration_ms = preview
                .session
                .duration_ms()
                .unwrap_or(preview.media.duration_hint_ms);
            self.snap.output_mode = preview.session.output_mode();
            self.snap.state = if was_playing {
                PlaybackState::Playing
            } else {
                PlaybackState::Paused
            };
            self.current_media = Some(preview.media);
            self.last_track_generation = preview
                .session
                .audible_track()
                .map_or(0, |track| track.generation);
            self.last_audible_splice_count = 0;
            self.last_decoded_splice_count = 0;
            self.queued_media = None;
            self.queued_next = None;
            self.invalidate_prefetch();
            self.session = Some(preview.session);
        } else {
            drop(preview.session);
            if was_playing {
                if let Some(original) = &mut self.session {
                    original.resume()?;
                }
            }
            self.snap.state = preview.original_state;
        }
        prepared
    }

    fn invalidate_prefetch(&mut self) {
        self.prefetched.clear();
        (self.prefetch_tx, self.prefetch_rx) = mpsc::unbounded_channel();
    }

    /// 可听曲目变了：只有**自然拼接**才推进队列；seek 重建只同步曲目信息。
    fn handle_audible_boundary(&mut self, track: &AudibleTrack, decoded_splices: u64) {
        let natural = track
            .splice_count
            .saturating_sub(self.last_audible_splice_count);
        // 仅当真正切到另一首（自然拼接或换曲）时才清除 A-B 复读；同曲 seek（含 A-B 回跳）保留区间。
        if natural > 0 || self.snap.track_id != Some(track.track_id) {
            self.ab_loop_a_ms = None;
            self.ab_loop_b_ms = None;
            self.snap.ab_loop_a_ms = None;
            self.snap.ab_loop_b_ms = None;
        }
        if natural > 0 {
            for _ in 0..natural {
                self.queue.advance(false);
            }
            self.last_audible_splice_count = track.splice_count;

            // 注意：`queued_next` / `queued_media` 已经由 `observe_decoded_splices`
            // 前移到「下下首」，这里不能清掉——那是还没播到的预装。
            tracing::info!(
                target: "playback::gapless",
                track = %track.track_id,
                splice_count = track.splice_count,
                decoded_splices,
                position_ms = self.snap.position_ms,
                "audible gapless boundary: queue advanced"
            );
            self.spawn_prefetch();
        }

        if self.snap.track_id != Some(track.track_id) {
            // seek 落进已经拼接的下一首时，队列可能还停在上一首；按 splice_count
            // 的增量在上面已经补过了，这里兜底同步一下显示。
            tracing::debug!(
                target: "playback::gapless",
                from = ?self.snap.track_id,
                to = %track.track_id,
                "sync snapshot to the audible track"
            );
            self.snap.track_id = Some(track.track_id);
        }
        if let Some(duration) = track.duration_ms {
            self.snap.duration_ms = duration;
        }
        if let Some(session) = self.session.as_ref() {
            self.snap.position_ms = session.position_ms();
        }
    }

    /// 解析当前曲目并开始播放（若开启自动跳过，则遇到无法播放的曲目时在有界上限内跳至下一首）。
    async fn load_current(&mut self) {
        self.load_current_with_skip(AutoSkipDirection::Forward)
            .await;
    }

    /// 解析当前曲目并开始播放；`skip_dir` 控制遇到不可播放曲目时是否及向哪一方向自动跳过。
    async fn load_current_with_skip(&mut self, skip_dir: AutoSkipDirection) {
        self.load_current_with_options(skip_dir, LoadOptions::default())
            .await;
    }

    async fn load_current_with_options(
        &mut self,
        skip_dir: AutoSkipDirection,
        options: LoadOptions,
    ) {
        let initial_pos = self.queue.position();
        let allow_auto_skip = skip_dir != AutoSkipDirection::None;
        let max_skips = if allow_auto_skip && self.auto_skip_unplayable {
            self.queue
                .len()
                .saturating_sub(1)
                .min(MAX_CONSECUTIVE_SKIPS)
        } else {
            0
        };
        let mut consecutive_skips = 0usize;
        let mut retried_corrupt_cache = false;
        let mut requested_initial_pos = options.initial_position_ms.filter(|&ms| ms > 0);
        let mut start_paused = options.start_paused;

        loop {
            self.close_session();
            self.clear_active_track_state(!options.preserve_ab_loop);
            self.snap.track_id = self.queue.current();
            self.refresh_queue_fields();
            let Some(track_id) = self.snap.track_id else {
                self.snap.state = PlaybackState::Ended;
                self.snap.position_ms = 0;
                self.snap.duration_ms = 0;
                self.record_end(PlaybackEndReason::Stopped);
                return;
            };

            self.clear_end();
            self.snap.state = if start_paused {
                PlaybackState::Paused
            } else {
                PlaybackState::Loading
            };
            self.snap.position_ms = requested_initial_pos.unwrap_or(0);
            // 让界面马上看到"正在加载"（解析 / 打开网络源可能要好几秒）。
            self.publish();
            // 上一首预装过的媒体也许正好就是这一首（手动 Next / 回退），`resolve` 会复用它。
            let resolved = self.resolve(track_id).await;
            self.queued_media = None;
            // 先按用户的请求显示；会话真正开流后如果降级，会用实际模式覆盖。
            self.snap.output_mode = self.mode;

            let failure_reason = match resolved {
                Ok(media) => {
                    // 时长先按解析结果填，解码器打开后会用真实值覆盖。
                    self.snap.duration_ms = media.duration_hint_ms;
                    // 打开会话可能很慢（网络源连不上时要等到连接超时）。这期间继续收命令：
                    // 换歌 / 换队列 / 退出 / 驱逐当前曲目直接放弃这次加载；驱逐无关曲目就地立刻响应；
                    // 暂停、播放、音量、跳转先记下来，会话开好后先暂停/定位再还原音量，绝不漏声。
                    let device_id = self.device_id.clone();
                    let start_media = media.clone();
                    let effective_mode = if self.tap.as_ref().is_some_and(|t| t.is_active()) {
                        OutputMode::Shared
                    } else {
                        self.mode
                    };
                    let start = Session::start_with_options(
                        &start_media,
                        device_id.as_deref(),
                        effective_mode,
                        self.effective_volume(),
                        self.handle.clone(),
                        self.eq.clone(),
                        self.crossfade.clone(),
                        self.tempo.clone(),
                        self.fx.clone(),
                        Some(self.meter.clone()),
                        Some(self.spectrum.clone()),
                        self.tap.clone(),
                        self.output_factory.clone(),
                        SessionStartOptions {
                            start_paused,
                            initial_position_ms: requested_initial_pos,
                        },
                    );
                    tokio::pin!(start);
                    let mut pause_after = start_paused;
                    let mut seek_after: Option<u64> = None;
                    let started = loop {
                        tokio::select! {
                            result = &mut start => break Some(result),
                            command = self.inbox.recv() => {
                                match command {
                                    None | Some(EngineCommand::Shutdown) => {
                                        self.pending.push_front(EngineCommand::Shutdown);
                                        break None;
                                    }
                                    Some(
                                        cmd @ (EngineCommand::SetQueue { .. }
                                        | EngineCommand::RestoreQueue { .. }
                                        | EngineCommand::JumpToQueueIndex(_)
                                        | EngineCommand::Next
                                        | EngineCommand::Previous),
                                    ) => {
                                        self.pending.push_front(cmd);
                                        break None;
                                    }
                                    Some(
                                        EngineCommand::EvictTrack {
                                            track_id: evict_id,
                                            remove_from_queue,
                                            reply,
                                        },
                                    ) => {
                                        if evict_id == track_id {
                                            self.pending.push_front(EngineCommand::EvictTrack {
                                                track_id: evict_id,
                                                remove_from_queue,
                                                reply,
                                            });
                                            break None;
                                        }
                                        // 正在加载的不是待删曲目：立刻释放预解析缓存/队列条目并答复，
                                        // 不阻塞磁盘删除，也不中断慢网络加载。
                                        self.drain_prefetch();
                                        let mut evicted = self
                                            .prefetched
                                            .iter()
                                            .any(|(id, _)| *id == evict_id);
                                        self.prefetched.retain(|(id, _)| *id != evict_id);
                                        if self
                                            .queued_media
                                            .as_ref()
                                            .is_some_and(|(id, _)| *id == evict_id)
                                        {
                                            self.queued_media = None;
                                            evicted = true;
                                        }
                                        if self.queued_next == Some(evict_id) {
                                            self.queued_next = None;
                                            evicted = true;
                                        }
                                        if remove_from_queue {
                                            let outcome = self.queue.remove_track(evict_id);
                                            if outcome.removed_count > 0 {
                                                self.queue_dirty = true;
                                                evicted = true;
                                                self.refresh_queue_fields();
                                            }
                                        }
                                        let _ = reply.send(evicted);
                                    }
                                    Some(EngineCommand::QueryQueueVersion(reply)) => {
                                        self.refresh_queue_fields();
                                        let _ = reply.send(self.snap.queue_version);
                                    }
                                    Some(EngineCommand::Pause) => {
                                        pause_after = true;
                                        self.snap.state = PlaybackState::Paused;
                                    }
                                    Some(EngineCommand::Play) => {
                                        pause_after = false;
                                        self.snap.state = PlaybackState::Loading;
                                    }
                                    Some(EngineCommand::SetVolume(v)) => {
                                        self.snap.volume = v.clamp(0.0, 1.0);
                                    }
                                    Some(EngineCommand::SetDuck(d)) => {
                                        self.duck = d.clamp(0.0, 1.0);
                                    }
                                    Some(EngineCommand::Seek(ms)) => {
                                        seek_after = Some(ms);
                                        self.snap.position_ms = ms;
                                    }
                                    Some(EngineCommand::SetAutoSkipUnplayable(enabled)) => {
                                        self.auto_skip_unplayable = enabled;
                                    }
                                    Some(other) => self.pending.push_back(other),
                                }
                                self.publish();
                            }
                        }
                    };
                    let Some(started) = started else {
                        tracing::debug!(target: "playback", %track_id, "load abandoned for a newer command");
                        return;
                    };
                    match started {
                        Ok(mut session) => {
                            // 严格顺序：若需暂停或加载期间收到新 Seek，必须先暂停并完成定位，
                            // 最后才应用目标音量，绝不在 0:00 处以满音量漏声。
                            if pause_after && !session.is_paused() {
                                session.set_volume(0.0);
                                if let Err(e) = session.pause() {
                                    tracing::warn!(target: "playback", error = %e, "cannot pause output");
                                }
                            }
                            if let Some(ms) = seek_after {
                                if !pause_after {
                                    session.set_volume(0.0);
                                }
                                match session.seek(ms) {
                                    Ok(()) => self.snap.position_ms = ms,
                                    Err(e) => {
                                        tracing::warn!(target: "playback", position_ms = ms, error = %e, "seek after load failed")
                                    }
                                }
                            } else {
                                self.snap.position_ms = session.position_ms();
                            }
                            session.set_volume(self.effective_volume());
                            if !pause_after && session.is_paused() {
                                if let Err(e) = session.resume() {
                                    tracing::warn!(target: "playback", error = %e, "cannot resume pre-paused output");
                                }
                            }
                            if let Some(duration) = session.duration_ms() {
                                self.snap.duration_ms = duration;
                            }
                            self.last_track_generation = session
                                .audible_track()
                                .map(|track| track.generation)
                                .unwrap_or(0);
                            self.last_audible_splice_count = session.splice_count();
                            self.last_decoded_splice_count = session.splice_count();
                            // 请求独占但设备忙 / 格式不支持时会话已退回共享：快照必须反映实际模式。
                            self.snap.output_mode = session.output_mode();
                            tracing::debug!(
                                target: "playback",
                                %track_id,
                                rate = session.format().sample_rate,
                                channels = session.format().channels,
                                device_rate = session.device_format().sample_rate,
                                device_channels = session.device_format().channels,
                                bit_perfect = session.native_bit_perfect(),
                                actual_mode = ?session.output_mode(),
                                "playing"
                            );
                            if pause_after {
                                self.snap.state = PlaybackState::Paused;
                            } else {
                                self.snap.state = PlaybackState::Playing;
                            }
                            self.session = Some(session);
                            self.current_media = Some(media);
                            // 先把下一首解析好，再尽量立刻预装进当前会话（无缝换曲）。
                            self.spawn_prefetch();
                            self.drain_prefetch();
                            self.pump_gapless();
                            return;
                        }
                        Err(e) => {
                            // 没有音频设备、格式不支持、文件坏了……都不 panic。
                            tracing::warn!(target: "playback", %track_id, error = %e, "cannot start playback session");
                            // 本地缓存 / 离线文件解码或探测失败：作废损坏缓存条目并向原源执行一次有界重试。
                            if !retried_corrupt_cache
                                && matches!(
                                    e.code,
                                    ErrorCode::Decode | ErrorCode::Unsupported | ErrorCode::Io
                                )
                            {
                                if let MediaLocation::CachedFile { path } = &start_media.location {
                                    tracing::warn!(
                                        target: "playback",
                                        %track_id,
                                        path = %path,
                                        error = %e,
                                        "cached audio failed to decode; invalidating cache and retrying original source"
                                    );
                                    self.invalidate_cached_media(track_id, path.clone()).await;
                                    self.prefetched.retain(|(id, _)| *id != track_id);
                                    if self
                                        .queued_media
                                        .as_ref()
                                        .is_some_and(|(id, _)| *id == track_id)
                                    {
                                        self.queued_media = None;
                                    }
                                    retried_corrupt_cache = true;
                                    if pause_after {
                                        self.snap.state = PlaybackState::Paused;
                                        return;
                                    }
                                    continue;
                                }
                            }
                            if pause_after {
                                self.snap.state = PlaybackState::Paused;
                                return;
                            }
                            e.to_string()
                        }
                    }
                }
                Err(e) => {
                    tracing::warn!(target: "playback", %track_id, error = %e, "cannot resolve track");
                    if start_paused {
                        self.snap.state = PlaybackState::Paused;
                        return;
                    }
                    e.to_string()
                }
            };

            // 检查自动跳过前是否已收到抢占命令（换歌 / 暂停 / 驱逐 / 退出）。
            let mut preempted = false;
            let mut paused_by_user = false;
            while let Ok(cmd) = self.inbox.try_recv() {
                match cmd {
                    EngineCommand::Shutdown
                    | EngineCommand::SetQueue { .. }
                    | EngineCommand::RestoreQueue { .. }
                    | EngineCommand::JumpToQueueIndex(_)
                    | EngineCommand::Next
                    | EngineCommand::Previous
                    | EngineCommand::EvictTrack { .. } => {
                        self.pending.push_front(cmd);
                        preempted = true;
                        break;
                    }
                    EngineCommand::QueryQueueVersion(reply) => {
                        self.refresh_queue_fields();
                        let _ = reply.send(self.snap.queue_version);
                    }
                    EngineCommand::Pause => {
                        paused_by_user = true;
                        self.snap.state = PlaybackState::Paused;
                    }
                    EngineCommand::SetAutoSkipUnplayable(enabled) => {
                        self.auto_skip_unplayable = enabled;
                    }
                    other => self.pending.push_back(other),
                }
            }
            if preempted {
                return;
            }
            if paused_by_user {
                self.snap.state = PlaybackState::Paused;
                return;
            }

            if allow_auto_skip && self.auto_skip_unplayable && consecutive_skips < max_skips {
                let prev_pos = self.queue.position();
                let advanced = match skip_dir {
                    AutoSkipDirection::Forward => {
                        // 失败自动跳过按用户方向寻找「不同」的候选曲目：即使处于 RepeatMode::One，
                        // 也必须越过当前坏曲目继续前进，并防止绕回起点死循环。
                        self.queue.advance(true).is_some()
                            && self.queue.position() != prev_pos
                            && self.queue.position() != initial_pos
                    }
                    AutoSkipDirection::Backward => {
                        self.queue.previous().is_some()
                            && self.queue.position() != prev_pos
                            && self.queue.position() != initial_pos
                    }
                    AutoSkipDirection::None => false,
                };
                if advanced {
                    consecutive_skips += 1;
                    retried_corrupt_cache = false;
                    // 自动跳过到下一首后不再沿用前一首的起始定位或预暂停状态。
                    requested_initial_pos = None;
                    start_paused = false;
                    tracing::info!(
                        target: "playback",
                        skipped_track = %track_id,
                        consecutive_skips,
                        direction = ?skip_dir,
                        reason = %failure_reason,
                        "auto-skipping unplayable track"
                    );
                    let _ = self.skipped_tx.send(SkippedTrackNotice {
                        track_id,
                        reason: failure_reason,
                    });
                    self.refresh_queue_fields();
                    self.publish();
                    continue;
                }
                if self.queue.position() != prev_pos {
                    self.queue.set_position(prev_pos);
                }
            }

            // 整批尝试均失败、无下一首或到达跳过上限：保持 / 回滚到起始曲目并暂停，避免队列游标丢失或停在任意失败项上。
            if self.queue.position() != initial_pos {
                self.queue.set_position(initial_pos);
                self.snap.track_id = self.queue.current();
                self.refresh_queue_fields();
            }
            self.snap.state = PlaybackState::Paused;
            return;
        }
    }

    /// 通知上层作废损坏的本地缓存 / 离线条目并等待其完成，确保后续重试直接回源。
    async fn invalidate_cached_media(&mut self, track_id: TrackId, path: String) {
        let Some(tx) = self.cache_invalidator.clone() else {
            return;
        };
        let (ack_tx, ack_rx) = oneshot::channel();
        if tx.send((track_id, path, ack_tx)).await.is_ok() {
            let _ = ack_rx.await;
        }
    }

    /// 优先用预解析结果，否则现场向 resolver 要。
    async fn resolve(&mut self, track_id: TrackId) -> Result<MediaSource> {
        self.drain_prefetch();
        if let Some(pos) = self.prefetched.iter().position(|(id, _)| *id == track_id) {
            if let Some((_, media)) = self.prefetched.remove(pos) {
                return Ok(media);
            }
        }
        // 手动切到已经预装的那一首：媒体已经解析过，不用再走一遍网络 / 源选择。
        if let Some((id, _)) = self.queued_media.as_ref() {
            if *id == track_id {
                if let Some((_, media)) = self.queued_media.take() {
                    return Ok(media);
                }
            }
        }
        let (tx, rx) = oneshot::channel();
        self.resolver
            .send((track_id, tx))
            .await
            .map_err(|_| LekisError::internal("resolver channel closed"))?;
        match rx.await {
            Ok(result) => result,
            Err(_) => Err(LekisError::internal("resolver dropped the request")),
        }
    }

    /// 把一条预解析结果写入缓存（去重并受 [`PREFETCH_QUEUE_LIMIT`] 上限约束）。
    fn store_prefetch(&mut self, id: TrackId, result: Result<MediaSource>) {
        match result {
            Ok(media) => {
                if self.prefetched.iter().any(|(existing, _)| *existing == id) {
                    return;
                }
                self.prefetched.push_back((id, media));
                while self.prefetched.len() > PREFETCH_QUEUE_LIMIT {
                    self.prefetched.pop_front();
                }
            }
            Err(e) => {
                tracing::debug!(target: "playback", %id, error = %e, "prefetch failed");
            }
        }
    }

    /// 收集后台预解析任务的结果。
    fn drain_prefetch(&mut self) {
        while let Ok((id, result)) = self.prefetch_rx.try_recv() {
            self.store_prefetch(id, result);
        }
    }

    /// 是否需要预装下一首（开启无缝播放或交叉淡入淡出时都需要；A-B 复读激活时抑制预装与交叉淡变）。
    fn needs_preopen(&self) -> bool {
        !self.ab_loop_active() && (self.gapless || self.crossfade.duration_ms() > 0)
    }

    /// 后台解析下一首，结果进 `prefetch_rx`。
    fn spawn_prefetch(&mut self) {
        if !self.needs_preopen() {
            return;
        }
        let Some(next) = self.gapless_lookahead() else {
            return;
        };
        if self.queued_next == Some(next)
            || self.current_media.as_ref().map(|m| m.track_id) == Some(next)
            || self.prefetched.iter().any(|(id, _)| *id == next)
        {
            return;
        }
        let resolver = self.resolver.clone();
        let results = self.prefetch_tx.clone();
        // 后台任务独立跑：不阻塞引擎命令循环，解析失败也只是丢掉这条缓存。
        tokio::spawn(async move {
            let (tx, rx) = oneshot::channel();
            if resolver.send((next, tx)).await.is_err() {
                return;
            }
            if let Ok(result) = rx.await {
                let _ = results.send((next, result));
            }
        });
    }

    /// 把已经解析好的下一首交给会话预装（同一条输出流里拼接）。
    ///
    /// 只预装一首，样本不会整首缓存；解码线程解多少写多少，环形缓冲仍然只有 300 ms。
    fn pump_gapless(&mut self) {
        if !self.needs_preopen() || self.session.is_none() {
            return;
        }
        // 独占请求但退回到共享采样率锁定的会话（如 Android USB 共享锁）不做样本级拼接，
        // 避免把下一首不同采样率的曲目锁死在旧共享流上；真正的原生比特完美独占流允许预装，
        // 会话解码线程仅在采样率、位深、声道数完全一致时执行比特完美无缝拼接。
        let is_native = self
            .session
            .as_ref()
            .is_some_and(Session::native_bit_perfect);
        if self.mode == OutputMode::Exclusive && !is_native {
            return;
        }
        if is_native && !self.gapless {
            return;
        }
        // 解码线程可能已经拼上了下一首（还没播到）：先推进内部媒体状态，
        // 这样下面算出来的是「下下首」。
        self.observe_decoded_splices();
        let Some(next) = self.gapless_lookahead() else {
            return;
        };
        if self.queued_next == Some(next) {
            return;
        }
        // repeat-one 或相同曲目紧邻：仅当 current_media 本身就是 next 时才直接复用，
        // 避免双曲 RepeatMode::All / [A, B, A] 在 B 提前拼接后误将 media_B 复用为 A。
        let media = if self
            .current_media
            .as_ref()
            .is_some_and(|m| m.track_id == next)
        {
            self.current_media.clone()
        } else {
            self.take_prefetched(next)
        };
        let Some(media) = media else {
            return;
        };
        let Some(session) = self.session.as_mut() else {
            return;
        };
        session.queue_next(media.clone());
        self.queued_next = Some(next);
        self.queued_media = Some((next, media));
    }

    /// 解码侧拼接次数增加：被预装的那首已经接上解码器，内部媒体状态前移。
    ///
    /// 这时**不**推进队列游标（UI 还应该显示上一首，直到可听边界到达）。
    fn observe_decoded_splices(&mut self) {
        let Some(session) = self.session.as_ref() else {
            return;
        };
        let decoded = session.splice_count();
        if decoded <= self.last_decoded_splice_count {
            return;
        }
        let steps = decoded - self.last_decoded_splice_count;
        self.last_decoded_splice_count = decoded;
        for _ in 0..steps {
            if let Some((_id, media)) = self.queued_media.take() {
                self.current_media = Some(media);
            }
            self.queued_next = None;
        }
        tracing::debug!(
            target: "playback::gapless",
            decoded_splices = decoded,
            "decoder spliced the next track; queue cursor still waits for the audible boundary"
        );
    }

    /// 无缝播放当前应该预装的曲目（考虑已经拼接、但还没可听的那一首）。
    fn gapless_lookahead(&self) -> Option<TrackId> {
        if !self.needs_preopen() || self.session.is_none() {
            return None;
        }
        let decoded_ahead = self
            .session
            .as_ref()?
            .splice_count()
            .saturating_sub(self.last_audible_splice_count);
        let steps = usize::try_from(decoded_ahead)
            .unwrap_or(usize::MAX)
            .saturating_add(1);
        self.queue.peek_next_steps(steps)
    }

    /// 队列编辑后，「下一首」可能变了：让会话丢掉已经预装的那一首。
    fn invalidate_gapless_next(&mut self) {
        self.queued_next = None;
        self.queued_media = None;
        self.gapless_next_invalidated = true;
        if let Some(session) = self.session.as_mut() {
            session.clear_next();
        }
    }

    /// 队列游标或顺序变化后核对一次：预装或已提前拼接的下一首还是不是当前队列的下一首。
    fn sync_gapless_next(&mut self) {
        // 先把解码侧已经拼接的曲目前移，避免把「已经接上的那一首」当成过期预装清掉。
        self.observe_decoded_splices();
        if let Some(session) = self.session.as_ref() {
            let decoded_ahead = session
                .splice_count()
                .saturating_sub(self.last_audible_splice_count);
            if decoded_ahead > 0 {
                let expected = usize::try_from(decoded_ahead)
                    .ok()
                    .and_then(|steps| self.queue.peek_next_steps(steps));
                if session.active_track_id() != expected {
                    self.invalidate_gapless_next();
                    return;
                }
            }
        }
        let Some(queued) = self.queued_next else {
            return;
        };
        if self.gapless_lookahead() != Some(queued) {
            self.invalidate_gapless_next();
        }
    }

    /// 从预解析缓存里取出一首（如果有）。
    fn take_prefetched(&mut self, track_id: TrackId) -> Option<MediaSource> {
        let pos = self.prefetched.iter().position(|(id, _)| *id == track_id)?;
        self.prefetched.remove(pos).map(|(_, media)| media)
    }

    /// 回写队列相关的快照字段。
    fn refresh_queue_fields(&mut self) {
        self.snap.queue_len = self.queue.len() as u32;
        self.snap.queue_index = self.queue.position().map(|i| i as u32);
        self.snap.track_id = self.queue.current();
        self.snap.repeat = self.queue.repeat();
        self.snap.shuffle = self.queue.shuffle();
        if self.queue_dirty {
            self.queue_dirty = false;
            self.snap.queue = std::sync::Arc::from(self.queue.ordered());
            self.snap.queue_version = self.snap.queue_version.wrapping_add(1);
        }
    }
}

#[allow(clippy::too_many_arguments)]
async fn run(
    commands: mpsc::UnboundedReceiver<EngineCommand>,
    snapshot: watch::Sender<PlaybackSnapshot>,
    session_signal: watch::Sender<SessionSignalInfo>,
    end_info: watch::Sender<Option<PlaybackEndInfo>>,
    skipped_tx: broadcast::Sender<SkippedTrackNotice>,
    resolver: mpsc::Sender<ResolveRequest>,
    cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
    eq: Arc<EqControl>,
    crossfade: Arc<CrossfadeControl>,
    tempo: Arc<TempoControl>,
    fx: Arc<DspFxControl>,
    meter: Arc<AudioLevelMeter>,
    spectrum: Arc<SpectrumTap>,
    tap: Option<Arc<dyn AudioTap>>,
    output_factory: Arc<dyn OutputFactory>,
) {
    let mut state = State::new(
        resolver,
        cache_invalidator,
        Handle::current(),
        PlaybackSnapshot::default(),
        eq,
        crossfade,
        tempo,
        fx,
        meter,
        spectrum,
        tap,
        output_factory,
        commands,
        snapshot,
        session_signal,
        end_info,
        skipped_tx,
    );
    let mut ticker = tokio::time::interval(Duration::from_millis(TICK_MS));
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    // 第一条 tick 会立刻触发；先消费掉，别让首帧快照多跳一次。
    ticker.tick().await;

    loop {
        // 加载期间攒下的命令先处理（打断加载的那条排在最前）。
        if let Some(cmd) = state.pending.pop_front() {
            if matches!(cmd, EngineCommand::Shutdown) {
                break;
            }
            state.handle(cmd).await;
            state.publish();
            continue;
        }
        tokio::select! {
            command = state.inbox.recv() => {
                match command {
                    Some(EngineCommand::Shutdown) | None => break,
                    Some(cmd) => state.handle(cmd).await,
                }
            }
            Some((id, result)) = state.prefetch_rx.recv() => {
                state.store_prefetch(id, result);
                state.drain_prefetch();
                state.pump_gapless();
            }
            _ = ticker.tick() => state.on_tick().await,
        }
        state.publish();
    }

    // Shutdown：停流 + join 解码线程（幂等，重复调用安全）。
    state.close_session();
    state.publish();
    tracing::debug!(target: "playback", "engine task exiting");
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::decode::PcmFormat;
    use crate::test_support::{nonzero_span, temp_dir, write_wav, NullOutputFactory};
    use crate::MediaLocation;
    use std::path::Path;

    /// 搭一个引擎 + 一个"永远解析失败"的 resolver，验证命令不会 panic、状态会退化。
    #[tokio::test]
    async fn engine_degrades_without_playable_media() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((_track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Err(LekisError::not_found("no such file")));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 0,
            })
            .expect("send");
        // 等引擎跑完一轮命令循环。
        tokio::time::sleep(Duration::from_millis(120)).await;
        let snap = engine.snapshot();
        assert_eq!(snap.queue_len, 2);
        assert_eq!(snap.track_id, Some(TrackId(1)));
        assert_eq!(
            snap.state,
            PlaybackState::Paused,
            "解析失败必须退化成暂停而不是 panic"
        );

        engine.send(EngineCommand::SetVolume(0.5)).expect("send");
        engine.send(EngineCommand::Next).expect("send");
        engine.send(EngineCommand::Shutdown).expect("send");
        tokio::time::sleep(Duration::from_millis(120)).await;
        assert_eq!(engine.snapshot().volume, 0.5);
        // 引擎退出后命令通道关闭。
        assert!(engine.send(EngineCommand::Play).is_err());
    }

    /// 网络源连不上时打开会话要等到超时：这期间音量 / 暂停 / 跳转要立刻反映到快照，
    /// 换歌要直接放弃这次加载，而不是把命令全堵在后面（Connect 遥控时尤其明显）。
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn commands_are_not_stuck_behind_a_slow_load() {
        // 只接受连接、从不回复的"串流服务器"。
        let listener = std::net::TcpListener::bind("127.0.0.1:0").expect("bind");
        let addr = listener.local_addr().expect("addr");
        std::thread::spawn(move || {
            let mut held = Vec::new();
            for stream in listener.incoming().flatten() {
                held.push(stream);
            }
        });
        let url = format!("http://{addr}/stream/track.flac");
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Ok(MediaSource {
                    track_id: track,
                    location: MediaLocation::Url {
                        url: url.clone(),
                        headers: Vec::new(),
                    },
                    duration_hint_ms: 200_000,
                    gain_db: None,
                    range_ms: None,
                }));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
                start: 0,
            })
            .expect("send");
        tokio::time::sleep(Duration::from_millis(200)).await;
        assert_eq!(engine.snapshot().state, PlaybackState::Loading);

        engine.send(EngineCommand::SetVolume(0.4)).expect("send");
        engine.send(EngineCommand::Pause).expect("send");
        engine.send(EngineCommand::Seek(30_000)).expect("send");
        tokio::time::sleep(Duration::from_millis(200)).await;
        let snap = engine.snapshot();
        assert_eq!(snap.volume, 0.4);
        assert_eq!(snap.state, PlaybackState::Paused);
        assert_eq!(snap.position_ms, 30_000);

        engine.send(EngineCommand::Next).expect("send");
        tokio::time::sleep(Duration::from_millis(200)).await;
        let snap = engine.snapshot();
        assert_eq!(snap.track_id, Some(TrackId(2)), "换歌不能等前一首超时");
        assert_eq!(snap.volume, 0.4);

        engine.send(EngineCommand::Shutdown).expect("send");
        tokio::time::sleep(Duration::from_millis(200)).await;
        assert!(
            engine.send(EngineCommand::Play).is_err(),
            "退出也不能等加载超时"
        );
    }

    /// 闪避只压实际输出，不改快照里的用户音量；闪避期间改音量，恢复后保留新值。
    #[tokio::test]
    async fn duck_does_not_touch_the_user_volume() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((_track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Err(LekisError::not_found("none")));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);
        engine.send(EngineCommand::SetVolume(0.8)).expect("send");
        engine.send(EngineCommand::SetDuck(0.3)).expect("send");
        tokio::time::sleep(Duration::from_millis(80)).await;
        assert_eq!(engine.snapshot().volume, 0.8);
        engine.send(EngineCommand::SetVolume(0.6)).expect("send");
        engine.send(EngineCommand::SetDuck(1.0)).expect("send");
        tokio::time::sleep(Duration::from_millis(80)).await;
        assert_eq!(engine.snapshot().volume, 0.6);
        let _ = engine.send(EngineCommand::Shutdown);
    }

    /// 空队列：状态直接是 Ended，不 panic。
    #[tokio::test]
    async fn empty_queue_is_ended() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((_track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Err(LekisError::not_found("nothing")));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);
        engine
            .send(EngineCommand::SetQueue {
                tracks: Vec::new(),
                start: 0,
            })
            .expect("send");
        tokio::time::sleep(Duration::from_millis(80)).await;
        let snap = engine.snapshot();
        assert_eq!(snap.state, PlaybackState::Ended);
        assert_eq!(snap.track_id, None);
        let _ = engine.send(EngineCommand::Shutdown);
    }

    /// 指向不存在的缓存文件：Session 启动失败，但引擎照常继续（不 panic）。
    #[tokio::test]
    async fn missing_cached_file_does_not_panic() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Ok(MediaSource {
                    track_id: track,
                    location: MediaLocation::CachedFile {
                        path: "C:/definitely/not/here.flac".to_string(),
                    },
                    duration_hint_ms: 1_000,
                    gain_db: None,
                    range_ms: None,
                }));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(7)],
                start: 0,
            })
            .expect("send");
        let deadline = Instant::now() + Duration::from_secs(3);
        let snap = loop {
            let s = engine.snapshot();
            if (s.track_id == Some(TrackId(7)) && s.state == PlaybackState::Paused)
                || Instant::now() >= deadline
            {
                break s;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        };
        assert_eq!(snap.track_id, Some(TrackId(7)));
        assert_eq!(snap.state, PlaybackState::Paused);
        let _ = engine.send(EngineCommand::Shutdown);
    }

    /// 默认快照：跟随系统默认设备、共享模式。
    #[test]
    fn default_snapshot_follows_system_default_device() {
        let snap = PlaybackSnapshot::default();
        assert_eq!(snap.output_device, None);
        assert_eq!(snap.output_mode, OutputMode::Shared);
    }

    /// 枚举设备的公开入口在没有音频设备时必须优雅返回（空列表或错误，不能 panic）。
    #[test]
    fn list_output_devices_never_panics() {
        match list_output_devices() {
            Ok(devices) => {
                // 真机上应该至少有一个设备；headless 下为空也合法。
                for device in &devices {
                    assert!(!device.id.is_empty(), "设备 ID 不能为空");
                }
            }
            Err(e) => {
                // 枚举失败也是允许的（没有音频主机），只要不是 panic。
                assert!(!e.to_string().is_empty());
            }
        }
    }

    /// 选输出设备 / 换模式都要写进快照，并且在没有会话时也不能 panic。
    #[tokio::test]
    async fn output_selection_is_reflected_in_snapshot() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((_track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Err(LekisError::not_found("nothing to play")));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);

        // 没在播任何东西时换设备：只是记下选择。
        engine
            .send(EngineCommand::SetOutputDevice(Some(
                "default-device-id".to_string(),
            )))
            .expect("send");
        engine
            .send(EngineCommand::SetOutputMode(OutputMode::Exclusive))
            .expect("send");
        tokio::time::sleep(Duration::from_millis(120)).await;

        let snap = engine.snapshot();
        // 本机若真的没有这个 ID 的设备，引擎会保留原选择（None），两种都可以接受。
        assert!(
            snap.output_device.is_none()
                || snap.output_device.as_deref() == Some("default-device-id")
        );
        assert_eq!(
            snap.output_mode,
            OutputMode::Exclusive,
            "模式切换必须写回快照"
        );

        // 换回系统默认设备 + 共享模式。
        engine
            .send(EngineCommand::SetOutputDevice(None))
            .expect("send");
        engine
            .send(EngineCommand::SetOutputMode(OutputMode::Shared))
            .expect("send");
        tokio::time::sleep(Duration::from_millis(120)).await;
        let snap = engine.snapshot();
        assert_eq!(snap.output_device, None);
        assert_eq!(snap.output_mode, OutputMode::Shared);
        let _ = engine.send(EngineCommand::Shutdown);
    }

    /// 播放中换模式不能中断播放：状态仍是 Playing，曲目不变。
    #[tokio::test]
    async fn switching_mode_keeps_the_track() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                let _ = reply.send(Ok(MediaSource {
                    track_id: track,
                    location: MediaLocation::CachedFile {
                        path: "C:/definitely/not/here.flac".to_string(),
                    },
                    duration_hint_ms: 1_000,
                    gain_db: None,
                    range_ms: None,
                }));
            }
        });
        let engine = PlaybackEngine::spawn(resolve_tx);
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(3)],
                start: 0,
            })
            .expect("send");
        tokio::time::sleep(Duration::from_millis(200)).await;

        engine
            .send(EngineCommand::SetOutputMode(OutputMode::Exclusive))
            .expect("send");
        let deadline = Instant::now() + Duration::from_secs(3);
        let snap = loop {
            let s = engine.snapshot();
            if (s.track_id == Some(TrackId(3)) && s.output_mode == OutputMode::Exclusive)
                || Instant::now() >= deadline
            {
                break s;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        };
        assert_eq!(snap.track_id, Some(TrackId(3)), "换模式不该丢掉当前曲目");
        assert_eq!(snap.output_mode, OutputMode::Exclusive);
        let _ = engine.send(EngineCommand::Shutdown);
    }

    fn media_for(track: TrackId, path: &Path, duration_hint_ms: u64) -> MediaSource {
        MediaSource {
            track_id: track,
            location: MediaLocation::CachedFile {
                path: path.to_string_lossy().into_owned(),
            },
            duration_hint_ms,
            gain_db: None,
            range_ms: None,
        }
    }

    fn longest_zero_run(samples: &[f32]) -> usize {
        let mut run = 0usize;
        let mut longest = 0usize;
        for sample in samples {
            if *sample == 0.0 {
                run += 1;
                longest = longest.max(run);
            } else {
                run = 0;
            }
        }
        longest
    }

    /// 搭一个按 TrackId 返回本地 WAV 的 resolver。
    fn wav_resolver(
        path_a: std::path::PathBuf,
        path_b: std::path::PathBuf,
    ) -> mpsc::Sender<ResolveRequest> {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                let media = if track == TrackId(1) {
                    media_for(track, &path_a, 1_000)
                } else {
                    media_for(track, &path_b, 1_000)
                };
                let _ = reply.send(Ok(media));
            }
        });
        resolve_tx
    }

    #[tokio::test]
    async fn alternate_source_preview_restores_transport_and_keeps_queue_identity() {
        let root = temp_dir("alternate-source-preview");
        let original = write_wav(&root, "original.wav", 8000, 1, 40000, 8000);
        let alternate = write_wav(&root, "alternate.wav", 8000, 1, 40000, -8000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8000,
            channels: 1,
        }));
        let (_commands, inbox) = mpsc::unbounded_channel();
        let (snapshots, _) = watch::channel(PlaybackSnapshot::default());
        let (signals, _) = watch::channel(SessionSignalInfo::idle("Null", OutputMode::Shared));
        let (end_info_tx, _) = watch::channel(None);
        let (skipped_tx, _) = broadcast::channel(SKIPPED_CHANNEL_CAP);
        let mut state = State::new(
            wav_resolver(original.clone(), original),
            None,
            Handle::current(),
            PlaybackSnapshot::default(),
            Arc::default(),
            Arc::default(),
            Arc::default(),
            Arc::default(),
            Arc::default(),
            Arc::default(),
            None,
            factory.clone(),
            inbox,
            snapshots,
            signals,
            end_info_tx,
            skipped_tx,
        );
        let track = TrackId(1);
        state
            .handle(EngineCommand::SetQueue {
                tracks: vec![track, track, TrackId(2)],
                start: 1,
            })
            .await;
        let queue = state.snap.queue.clone();
        async fn samples(factory: &NullOutputFactory, from: usize, sign: f32) {
            tokio::time::timeout(Duration::from_secs(3), async {
                while !factory.captured()[from..]
                    .iter()
                    .any(|sample| sample * sign > 0.01)
                {
                    tokio::time::sleep(Duration::from_millis(10)).await;
                }
            })
            .await
            .unwrap();
        }
        samples(&factory, 0, 1.0).await;
        let media = media_for(track, &alternate, 5000);
        assert!(state
            .start_preview(1, media_for(track, &root.join("missing.wav"), 0))
            .await
            .is_err());
        samples(&factory, factory.captured().len(), 1.0).await;
        state.start_preview(2, media.clone()).await.unwrap();
        samples(&factory, 0, -1.0).await;
        let position = state.snap.position_ms;
        state.finish_preview(false).unwrap();
        assert_eq!(state.snap.state, PlaybackState::Playing);
        assert_eq!(state.snap.position_ms, position);
        samples(&factory, factory.captured().len(), 1.0).await;

        state.handle(EngineCommand::Pause).await;
        state.start_preview(3, media.clone()).await.unwrap();
        let position = state.snap.position_ms;
        state.finish_preview(false).unwrap();
        assert_eq!(state.snap.state, PlaybackState::Paused);
        assert_eq!(state.snap.position_ms, position);
        state.start_preview(4, media.clone()).await.unwrap();
        state.finish_preview(true).unwrap();
        assert_eq!(state.snap.state, PlaybackState::Paused);
        assert_eq!(state.snap.position_ms, position);
        assert_eq!(state.snap.queue, queue);
        assert_eq!(state.snap.queue_index, Some(1));
        state.handle(EngineCommand::Play).await;
        samples(&factory, factory.captured().len(), -1.0).await;

        state.start_preview(5, media).await.unwrap();
        state.handle(EngineCommand::Next).await;
        let (reply, result) = oneshot::channel();
        state
            .handle(EngineCommand::FinishSourcePreview {
                id: 5,
                keep: true,
                reply,
            })
            .await;
        assert!(result.await.unwrap().is_err());
        assert_eq!(state.snap.track_id, Some(TrackId(2)));
        assert_eq!(state.snap.queue, queue);
        drop(state);
        std::fs::remove_dir_all(root).unwrap();
    }

    /// 引擎级 PLY-01：两首 500 ms 的 WAV 顺序播放，队列自动推进且样本零断点。
    #[tokio::test]
    async fn engine_splices_album_tracks_without_a_gap() {
        let dir = temp_dir("engine-gapless");
        let frames = 4_000usize; // 500 ms @ 8 kHz 单声道
        let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
        let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine =
            PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 0,
            })
            .expect("send");

        let deadline = Instant::now() + Duration::from_secs(10);
        let mut snap = engine.snapshot();
        while Instant::now() < deadline
            && !(snap.track_id == Some(TrackId(2)) && snap.position_ms >= 80)
        {
            tokio::time::sleep(Duration::from_millis(20)).await;
            snap = engine.snapshot();
        }
        assert_eq!(
            snap.track_id,
            Some(TrackId(2)),
            "自然播完必须自动切到第二首"
        );
        assert_eq!(snap.queue_index, Some(1), "队列游标要跟着推进");
        assert_eq!(snap.state, PlaybackState::Playing);
        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(150)).await;

        let captured = factory.captured();
        let span = nonzero_span(&captured);
        assert!(
            span.len() > frames + 400,
            "第二首至少播放了一段，实际 {} 帧",
            span.len()
        );
        assert!(span.len() <= frames * 2, "不能多出静音填充");
        assert_eq!(longest_zero_run(span), 0, "曲目边界不能有任何静音样本");
        assert!(
            span[..frames].iter().all(|s| *s > 0.0),
            "前 500 ms 必须是第一首"
        );
        assert!(
            span[frames..].iter().all(|s| *s < 0.0),
            "接缝之后必须立刻是第二首"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 等第一首播到 `ms`，返回当时的快照。
    async fn wait_for_position(engine: &PlaybackEngine, track: TrackId, ms: u64) {
        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.track_id == Some(track) && snap.position_ms >= ms {
                return;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        panic!("track {track} never reached {ms} ms");
    }

    /// 等第二首真正出声一段，然后关掉引擎，返回录到的样本。
    async fn play_until_second_track(
        engine: &PlaybackEngine,
        factory: &NullOutputFactory,
    ) -> Vec<f32> {
        let deadline = Instant::now() + Duration::from_secs(10);
        let mut snap = engine.snapshot();
        while Instant::now() < deadline
            && !(snap.track_id == Some(TrackId(2)) && snap.position_ms >= 80)
        {
            tokio::time::sleep(Duration::from_millis(20)).await;
            snap = engine.snapshot();
        }
        assert_eq!(snap.track_id, Some(TrackId(2)), "自然播完必须切到第二首");
        assert_eq!(snap.queue_index, Some(1));
        assert_eq!(snap.state, PlaybackState::Playing);
        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(150)).await;
        factory.captured()
    }

    /// 关闭无缝播放（播放中切换、立即生效）：第一首播完、缓冲放空，
    /// 重新开一条输出流播第二首，中间是一段正常的换曲间隔。
    #[tokio::test]
    async fn engine_gapless_off_restarts_the_output_between_tracks() {
        let dir = temp_dir("engine-gapless-off");
        // 2 s at 8 kHz: long enough that the test can toggle gapless while the
        // first track is still playing even on a loaded CI machine.  A 0.5 s
        // track made the command race the natural EOF.
        let frames = 16_000usize;
        let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
        let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine =
            PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 0,
            })
            .expect("send");
        // 先按默认（开）播起来、下一首已经预装，再在播放中关掉。
        wait_for_position(&engine, TrackId(1), 100).await;
        engine.send(EngineCommand::SetGapless(false)).expect("send");
        tokio::time::sleep(Duration::from_millis(30)).await;
        assert!(!engine.snapshot().gapless);

        let captured = play_until_second_track(&engine, &factory).await;
        assert_eq!(factory.created_count(), 2, "关闭无缝后换曲要重新开流");
        let span = nonzero_span(&captured);
        let first_negative = span.iter().position(|s| *s < 0.0).expect("第二首出声");
        assert!(
            span[..first_negative].iter().all(|s| *s >= 0.0),
            "第二首之前只能是第一首和静音"
        );
        assert_eq!(
            span[..first_negative].iter().filter(|s| **s > 0.0).count(),
            frames,
            "第一首必须完整播完（不截断、不重叠）"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 关闭无缝 + 开着交叉淡入淡出：为混音预装了下一首，但曲目太短不触发淡变时，
    /// EOF 也不能偷偷样本级拼接，要走正常换曲。
    #[tokio::test]
    async fn engine_gapless_off_with_crossfade_does_not_splice_at_eof() {
        let dir = temp_dir("engine-gapless-off-xfade");
        // 1.5 s at 8 kHz: longer than the 100 ms check but still shorter than
        // 2 × 1 s, so the crossfade trigger never fires.
        let frames = 12_000usize;
        let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
        let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine =
            PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
        engine
            .send(EngineCommand::SetCrossfade {
                duration_ms: 1_000,
                smart_silence: false,
            })
            .expect("send");
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 0,
            })
            .expect("send");
        wait_for_position(&engine, TrackId(1), 100).await;
        engine.send(EngineCommand::SetGapless(false)).expect("send");

        let captured = play_until_second_track(&engine, &factory).await;
        assert_eq!(factory.created_count(), 2, "EOF 不能拼接，必须重新开流");
        let span = nonzero_span(&captured);
        let first_negative = span.iter().position(|s| *s < 0.0).expect("第二首出声");
        assert_eq!(
            span[..first_negative].iter().filter(|s| **s > 0.0).count(),
            frames
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 对照：开着交叉淡入淡出但曲目太短时，默认（无缝开）仍在同一条流里零间隔拼接。
    #[tokio::test]
    async fn engine_gapless_on_with_crossfade_still_splices_short_tracks() {
        let dir = temp_dir("engine-gapless-on-xfade");
        let frames = 3_900usize;
        let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
        let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine =
            PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
        engine
            .send(EngineCommand::SetCrossfade {
                duration_ms: 1_000,
                smart_silence: false,
            })
            .expect("send");
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 0,
            })
            .expect("send");

        let captured = play_until_second_track(&engine, &factory).await;
        assert_eq!(factory.created_count(), 1, "无缝开启时不重建输出流");
        let span = nonzero_span(&captured);
        assert_eq!(longest_zero_run(span), 0, "曲目边界不能有静音");
        assert!(span[..frames].iter().all(|s| *s > 0.0));
        assert!(span[frames..].iter().all(|s| *s < 0.0));
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 单曲循环也必须无缝：重复的是同一首，中间不能重建会话。
    #[tokio::test]
    async fn engine_repeat_one_splices_the_same_track_without_a_gap() {
        let dir = temp_dir("engine-repeat-one");
        let frames = 3_200usize; // 400 ms @ 8 kHz
        let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_test_output(
            wav_resolver(path_a.clone(), path_a),
            factory.clone(),
        );
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1)],
                start: 0,
            })
            .expect("send");
        engine
            .send(EngineCommand::SetRepeat(RepeatMode::One))
            .expect("send");

        let deadline = Instant::now() + Duration::from_secs(10);
        let mut played = 0usize;
        while Instant::now() < deadline && played < frames * 2 + 400 {
            tokio::time::sleep(Duration::from_millis(20)).await;
            played = factory
                .captured()
                .iter()
                .filter(|sample| **sample != 0.0)
                .count();
        }
        assert!(
            played >= frames * 2,
            "单曲循环至少应该播完两遍，实际 {played} 帧"
        );
        let snap = engine.snapshot();
        assert_eq!(snap.track_id, Some(TrackId(1)));
        assert_eq!(snap.repeat, RepeatMode::One);
        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(150)).await;

        let captured = factory.captured();
        let span = nonzero_span(&captured);
        assert_eq!(longest_zero_run(span), 0, "循环边界不能有静音");
        assert!(span.iter().all(|s| *s > 0.0));
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 手动「下一首」仍然立即切歌，不能等当前曲目自然播完。
    #[tokio::test]
    async fn engine_manual_next_cuts_immediately() {
        let dir = temp_dir("engine-manual-next");
        let path_a = write_wav(&dir, "a.wav", 8_000, 1, 8_000, 8_000); // 1 秒
        let path_b = write_wav(&dir, "b.wav", 8_000, 1, 4_000, -8_000);
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine =
            PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 0,
            })
            .expect("send");

        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.track_id == Some(TrackId(1)) && snap.position_ms >= 200 {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let began = Instant::now();
        engine.send(EngineCommand::Next).expect("send");
        let deadline = Instant::now() + Duration::from_secs(3);
        let mut snap = engine.snapshot();
        while Instant::now() < deadline && snap.track_id != Some(TrackId(2)) {
            tokio::time::sleep(Duration::from_millis(20)).await;
            snap = engine.snapshot();
        }
        assert_eq!(snap.track_id, Some(TrackId(2)), "手动下一首要立即生效");
        assert!(
            began.elapsed() < Duration::from_millis(700),
            "不能等到第一首自然结束：耗时 {:?}",
            began.elapsed()
        );
        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(150)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 信号路径遥测快照：空闲态、活跃共享播放（含重采样 / ReplayGain / GEQ / PEQ / 人声消减 / 交叉馈送 / 倍速变调）实时一致。
    #[tokio::test]
    async fn engine_signal_path_reflects_live_session_and_dsp_state() {
        use crate::eq::{EqSettings, PeqFilter, PeqFilterKind, PeqSettings};

        let dir = temp_dir("engine-signal-path");
        let path_a = write_wav(&dir, "a.wav", 8_000, 2, 16_000, 6_000); // 2 s @ 8 kHz 立体声
        let (tx, mut rx) = mpsc::channel::<ResolveRequest>(8);
        let path_clone = path_a.clone();
        tokio::spawn(async move {
            while let Some((track_id, reply)) = rx.recv().await {
                let _ = reply.send(Ok(MediaSource {
                    track_id,
                    location: MediaLocation::CachedFile {
                        path: path_clone.to_string_lossy().into_owned(),
                    },
                    duration_hint_ms: 2_000,
                    gain_db: Some(-4.5),
                    range_ms: None,
                }));
            }
        });

        let eq = Arc::new(EqControl::default());
        // 设备 16 kHz、音源 8 kHz → 触发重采样。
        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 16_000,
            channels: 2,
        }));
        let engine = PlaybackEngine::spawn_with_output(
            tx,
            eq.clone(),
            Arc::new(CrossfadeControl::default()),
            None,
            None,
            factory,
        );

        // 1) 空闲态遥测。
        let idle = engine.signal_path();
        assert_eq!(idle.source_codec, None);
        assert_eq!(idle.output_sample_rate, None);
        assert_eq!(idle.output_backend, "Null");
        assert_eq!(idle.output_mode, "shared");
        assert!(!idle.is_bit_perfect);
        assert!(!idle.is_dop);
        assert!(!idle.resampler_active);
        assert!(!idle.limiter_active);
        assert_eq!(idle.replaygain_db, None);

        // 2) 开启各类 DSP 并开始播放。
        eq.set(EqSettings {
            enabled: true,
            preamp_db: -1.5,
            bands_db: [0.0; 10],
        });
        eq.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![
                PeqFilter {
                    enabled: true,
                    kind: PeqFilterKind::Peaking,
                    frequency_hz: 500.0,
                    gain_db: 2.0,
                    q: 1.0,
                },
                PeqFilter {
                    enabled: true,
                    kind: PeqFilterKind::HighShelf,
                    frequency_hz: 4_000.0,
                    gain_db: -1.0,
                    q: 0.7,
                },
            ],
        });
        engine
            .send(EngineCommand::SetVocalReduction(0.65))
            .expect("send vocal");
        engine
            .send(EngineCommand::SetCrossfeed {
                enabled: true,
                cutoff_hz: 700.0,
                feed_db: 4.5,
            })
            .expect("send crossfeed");
        engine
            .send(EngineCommand::SetBalance(0.2))
            .expect("send balance");
        engine
            .send(EngineCommand::SetTempo {
                speed: 1.5,
                skip_silence: true,
            })
            .expect("send tempo");
        engine
            .send(EngineCommand::SetPitch(-2.0))
            .expect("send pitch");
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1)],
                start: 0,
            })
            .expect("send queue");

        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            if engine.snapshot().state == PlaybackState::Playing {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert_eq!(engine.snapshot().state, PlaybackState::Playing);
        assert!((engine.vocal_reduction() - 0.65).abs() < 1e-6);

        let path = engine.signal_path();
        assert_eq!(path.source_codec.as_deref(), Some("WAV"));
        assert_eq!(path.source_sample_rate, Some(8_000));
        assert_eq!(path.source_bits_per_sample, Some(16));
        assert_eq!(path.source_channels, Some(2));
        assert!(!path.is_dop);
        assert!(!path.is_bit_perfect);
        assert!(path.resampler_active);
        assert_eq!(path.output_sample_rate, Some(16_000));
        assert_eq!(path.output_backend, "Null");
        assert_eq!(path.output_mode, "shared");
        assert_eq!(path.replaygain_db, Some(-4.5));
        assert!(path.geq_active);
        assert!(path.peq_active);
        assert_eq!(path.peq_band_count, 2);
        assert!(path.crossfeed_active);
        assert!((path.vocal_reduction - 0.65).abs() < 1e-6);
        assert!((path.balance - 0.2).abs() < 1e-6);
        assert!((path.tempo_speed - 1.5).abs() < 1e-6);
        assert!((path.pitch_semitones - (-2.0)).abs() < 1e-6);
        assert!(path.skip_silence);
        assert!(path.limiter_active);

        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(150)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn auto_skip_advances_past_unplayable_tracks_and_emits_notices() {
        let dir = temp_dir("auto-skip-ok");
        let good_wav = write_wav(&dir, "good.wav", 8_000, 1, 1_600, 8_000);

        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(16);
        let good_path = good_wav.to_string_lossy().into_owned();
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                match track.0 {
                    1 => {
                        let _ = reply.send(Err(LekisError::not_found("missing file")));
                    }
                    2 => {
                        let _ = reply.send(Ok(MediaSource {
                            track_id: track,
                            location: MediaLocation::CachedFile {
                                path: "C:/definitely/broken-track-2.flac".into(),
                            },
                            duration_hint_ms: 1_000,
                            gain_db: None,
                            range_ms: None,
                        }));
                    }
                    3 => {
                        let _ = reply.send(Ok(MediaSource {
                            track_id: track,
                            location: MediaLocation::CachedFile {
                                path: good_path.clone(),
                            },
                            duration_hint_ms: 200,
                            gain_db: None,
                            range_ms: None,
                        }));
                    }
                    _ => {
                        let _ = reply.send(Err(LekisError::not_found("unexpected")));
                    }
                }
            }
        });

        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);
        let mut skips = engine.subscribe_skips();

        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
                start: 0,
            })
            .expect("send queue");

        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.track_id == Some(TrackId(3)) && snap.state == PlaybackState::Playing {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let snap = engine.snapshot();
        assert_eq!(snap.track_id, Some(TrackId(3)));
        assert_eq!(snap.state, PlaybackState::Playing);

        let first = skips.try_recv().expect("skip notice for track 1");
        assert_eq!(first.track_id, TrackId(1));
        assert!(first.reason.contains("missing file"));
        let second = skips.try_recv().expect("skip notice for track 2");
        assert_eq!(second.track_id, TrackId(2));
        assert!(!second.reason.is_empty());

        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(80)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn auto_skip_respects_disabled_setting_and_consecutive_cap() {
        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(32);
        let attempts = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let attempts_bg = attempts.clone();
        tokio::spawn(async move {
            while let Some((_track, reply)) = resolve_rx.recv().await {
                attempts_bg.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
                let _ = reply.send(Err(LekisError::not_found("offline")));
            }
        });

        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);
        let mut skips = engine.subscribe_skips();

        // 15 bad tracks -> capped at MAX_CONSECUTIVE_SKIPS (10 skips = 11 attempts), pauses cleanly.
        let tracks: Vec<TrackId> = (1..=15).map(TrackId).collect();
        engine
            .send(EngineCommand::SetQueue { tracks, start: 0 })
            .expect("send queue");

        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            if engine.snapshot().state == PlaybackState::Paused
                && attempts.load(std::sync::atomic::Ordering::SeqCst) > MAX_CONSECUTIVE_SKIPS
            {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert_eq!(engine.snapshot().state, PlaybackState::Paused);
        assert_eq!(
            attempts.load(std::sync::atomic::Ordering::SeqCst),
            MAX_CONSECUTIVE_SKIPS + 1
        );
        let mut notice_count = 0;
        while skips.try_recv().is_ok() {
            notice_count += 1;
        }
        assert_eq!(notice_count, MAX_CONSECUTIVE_SKIPS);

        // Disabling auto-skip pauses on the very first failed track without advancing.
        attempts.store(0, std::sync::atomic::Ordering::SeqCst);
        engine
            .send(EngineCommand::SetAutoSkipUnplayable(false))
            .expect("disable auto-skip");
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(101), TrackId(102)],
                start: 0,
            })
            .expect("send queue");
        tokio::time::sleep(Duration::from_millis(120)).await;
        assert_eq!(engine.snapshot().track_id, Some(TrackId(101)));
        assert_eq!(engine.snapshot().state, PlaybackState::Paused);
        assert_eq!(attempts.load(std::sync::atomic::Ordering::SeqCst), 1);
        assert!(skips.try_recv().is_err());

        let _ = engine.send(EngineCommand::Shutdown);
    }

    #[tokio::test]
    async fn last_track_failure_preserves_queue_cursor() {
        let dir = temp_dir("last-track-cursor");
        let good_wav = write_wav(&dir, "good.wav", 8_000, 1, 1_600, 8_000);
        let good_path = good_wav.to_string_lossy().into_owned();

        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(16);
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                match track.0 {
                    1 => {
                        let _ = reply.send(Ok(MediaSource {
                            track_id: track,
                            location: MediaLocation::CachedFile {
                                path: good_path.clone(),
                            },
                            duration_hint_ms: 200,
                            gain_db: None,
                            range_ms: None,
                        }));
                    }
                    _ => {
                        let _ = reply.send(Err(LekisError::not_found("missing last track")));
                    }
                }
            }
        });

        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);

        // Start directly on the last track (index 1), which fails in RepeatMode::Off.
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2)],
                start: 1,
            })
            .expect("send queue");

        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.state == PlaybackState::Paused && snap.track_id == Some(TrackId(2)) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let snap = engine.snapshot();
        assert_eq!(snap.state, PlaybackState::Paused);
        assert_eq!(snap.track_id, Some(TrackId(2)));
        assert_eq!(
            snap.queue_index,
            Some(1),
            "failing on the last track must not wipe queue cursor to None"
        );

        // Previous must move cleanly to Track 1 and play rather than ending the queue.
        engine.send(EngineCommand::Previous).expect("send previous");
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.track_id == Some(TrackId(1)) && snap.state == PlaybackState::Playing {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let snap = engine.snapshot();
        assert_eq!(snap.track_id, Some(TrackId(1)));
        assert_eq!(snap.queue_index, Some(0));
        assert_eq!(snap.state, PlaybackState::Playing);

        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(80)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn previous_auto_skips_backward_past_unplayable_track() {
        let dir = temp_dir("prev-auto-skip-back");
        let wav1 = write_wav(&dir, "t1.wav", 8_000, 1, 24_000, 8_000);
        let wav3 = write_wav(&dir, "t3.wav", 8_000, 1, 24_000, -8_000);
        let p1 = wav1.to_string_lossy().into_owned();
        let p3 = wav3.to_string_lossy().into_owned();

        let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(16);
        tokio::spawn(async move {
            while let Some((track, reply)) = resolve_rx.recv().await {
                match track.0 {
                    1 => {
                        let _ = reply.send(Ok(MediaSource {
                            track_id: track,
                            location: MediaLocation::CachedFile { path: p1.clone() },
                            duration_hint_ms: 3_000,
                            gain_db: None,
                            range_ms: None,
                        }));
                    }
                    3 => {
                        let _ = reply.send(Ok(MediaSource {
                            track_id: track,
                            location: MediaLocation::CachedFile { path: p3.clone() },
                            duration_hint_ms: 3_000,
                            gain_db: None,
                            range_ms: None,
                        }));
                    }
                    _ => {
                        let _ = reply.send(Err(LekisError::not_found("broken middle track")));
                    }
                }
            }
        });

        let factory = Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);
        let mut skips = engine.subscribe_skips();

        // Start on Track 3 (index 2), then press Previous: Track 2 fails and skips backward to Track 1.
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
                start: 2,
            })
            .expect("send queue");
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.track_id == Some(TrackId(3)) && snap.state == PlaybackState::Playing {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert_eq!(engine.snapshot().track_id, Some(TrackId(3)));

        engine.send(EngineCommand::Previous).expect("send previous");
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            let snap = engine.snapshot();
            if snap.track_id == Some(TrackId(1)) && snap.state == PlaybackState::Playing {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let snap = engine.snapshot();
        assert_eq!(snap.track_id, Some(TrackId(1)));
        assert_eq!(snap.queue_index, Some(0));
        assert_eq!(snap.state, PlaybackState::Playing);

        let notice = skips.try_recv().expect("skip notice for middle track");
        assert_eq!(notice.track_id, TrackId(2));

        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(80)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    mod regression_audit {
        use super::*;
        use std::sync::atomic::{AtomicUsize, Ordering};

        async fn start_at_end(
            tag: &str,
            action: EngineCommand,
        ) -> (PlaybackSnapshot, PlaybackSnapshot) {
            let dir = temp_dir(tag);
            let a = write_wav(&dir, "a.wav", 8000, 1, 8000, 0);
            let b = write_wav(&dir, "b.wav", 8000, 1, 8000, 0);
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2)],
                    start: 1,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(2), 100).await;
            let end = Instant::now() + Duration::from_secs(4);
            while engine.snapshot().state != PlaybackState::Ended && Instant::now() < end {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            let before = engine.snapshot();
            assert_eq!(before.state, PlaybackState::Ended);
            assert_eq!(before.queue_len, 2);
            assert_eq!(before.track_id, Some(TrackId(2)));
            assert_eq!(before.queue_index, Some(1));
            assert_eq!(
                engine.end_info().map(|i| i.reason),
                Some(PlaybackEndReason::Natural)
            );
            engine.send(action).unwrap();
            let end = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().state != PlaybackState::Playing && Instant::now() < end {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let after = engine.snapshot();
            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
            assert_eq!(
                after.state,
                PlaybackState::Playing,
                "track = {:?}, index = {:?}, length = {}",
                after.track_id,
                after.queue_index,
                after.queue_len
            );
            (before, after)
        }

        #[tokio::test]
        async fn play_after_natural_end() {
            let (_before, after) = start_at_end("after-end-play", EngineCommand::Play).await;
            assert_eq!(after.track_id, Some(TrackId(2)));
            assert_eq!(after.queue_index, Some(1));
        }

        #[tokio::test]
        async fn previous_after_natural_end() {
            let (_before, after) = start_at_end("after-end-prev", EngineCommand::Previous).await;
            assert_eq!(after.track_id, Some(TrackId(1)));
            assert_eq!(after.queue_index, Some(0));
        }

        #[tokio::test]
        async fn single_track_play_and_previous_after_natural_end() {
            let dir = temp_dir("single-after-end");
            let a = write_wav(&dir, "a.wav", 8000, 1, 4000, 0);
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a.clone(), a), output);
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 50).await;
            let deadline = Instant::now() + Duration::from_secs(4);
            while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            let ended = engine.snapshot();
            assert_eq!(ended.state, PlaybackState::Ended);
            assert_eq!(ended.track_id, Some(TrackId(1)));
            assert_eq!(ended.queue_index, Some(0));

            // Play restarts the single track.
            engine.send(EngineCommand::Play).unwrap();
            wait_for_position(&engine, TrackId(1), 50).await;
            let deadline = Instant::now() + Duration::from_secs(4);
            while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            assert_eq!(engine.snapshot().state, PlaybackState::Ended);

            // Previous also restarts the single track cleanly.
            engine.send(EngineCommand::Previous).unwrap();
            let deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().state != PlaybackState::Playing && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let restarted = engine.snapshot();
            assert_eq!(restarted.state, PlaybackState::Playing);
            assert_eq!(restarted.track_id, Some(TrackId(1)));
            assert_eq!(restarted.queue_index, Some(0));

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn shuffle_play_and_previous_after_natural_end() {
            let dir = temp_dir("shuffle-after-end");
            let a = write_wav(&dir, "a.wav", 8000, 1, 4000, 0);
            let b = write_wav(&dir, "b.wav", 8000, 1, 4000, 0);
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);
            engine
                .send(EngineCommand::SetShuffle(ShuffleMode::Random))
                .unwrap();
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
                    start: 0,
                })
                .unwrap();
            // Advance manually to the last item in shuffled play order and let it finish naturally.
            wait_for_position(&engine, TrackId(1), 50).await;
            let ordered: Vec<TrackId> = engine.snapshot().queue.to_vec();
            assert_eq!(ordered.len(), 3);
            engine.send(EngineCommand::Next).unwrap();
            tokio::time::sleep(Duration::from_millis(60)).await;
            engine.send(EngineCommand::Next).unwrap();

            let deadline = Instant::now() + Duration::from_secs(5);
            while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            let ended = engine.snapshot();
            assert_eq!(ended.state, PlaybackState::Ended);
            assert_eq!(ended.queue_index, Some(2));
            assert_eq!(ended.track_id, Some(ordered[2]));

            // Previous steps back to ordered[1].
            engine.send(EngineCommand::Previous).unwrap();
            let deadline = Instant::now() + Duration::from_secs(2);
            while Instant::now() < deadline {
                let s = engine.snapshot();
                if s.state == PlaybackState::Playing && s.track_id == Some(ordered[1]) {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let prev = engine.snapshot();
            assert_eq!(prev.state, PlaybackState::Playing);
            assert_eq!(prev.track_id, Some(ordered[1]));
            assert_eq!(prev.queue_index, Some(1));

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn next_skips_missing_file_in_repeat_one() {
            let dir = temp_dir("repeat-one-next");
            let good = write_wav(&dir, "ok.wav", 8000, 1, 16000, 0);
            let (tx, mut rx) = mpsc::channel::<ResolveRequest>(8);
            tokio::spawn(async move {
                while let Some((id, reply)) = rx.recv().await {
                    let media = if id == TrackId(2) {
                        Err(LekisError::not_found("missing second file"))
                    } else {
                        Ok(media_for(id, &good, 2000))
                    };
                    let _ = reply.send(media);
                }
            });
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(tx, output);
            let mut skips = engine.subscribe_skips();
            engine
                .send(EngineCommand::SetRepeat(RepeatMode::One))
                .unwrap();
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 100).await;
            engine.send(EngineCommand::Next).unwrap();
            let end = Instant::now() + Duration::from_secs(2);
            while Instant::now() < end {
                let snap = engine.snapshot();
                if snap.state == PlaybackState::Paused
                    || snap.track_id == Some(TrackId(3)) && snap.state == PlaybackState::Playing
                {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let snap = engine.snapshot();
            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
            assert_eq!(
                (snap.track_id, snap.state, snap.repeat),
                (Some(TrackId(3)), PlaybackState::Playing, RepeatMode::One)
            );
            let notice = skips.try_recv().expect("expected single skip notice");
            assert_eq!(notice.track_id, TrackId(2));
            assert!(
                skips.try_recv().is_err(),
                "expected exactly one skip notice"
            );
        }

        #[tokio::test]
        async fn repeat_one_all_unplayable_is_bounded() {
            let attempts = Arc::new(AtomicUsize::new(0));
            let attempts_bg = attempts.clone();
            let (tx, mut rx) = mpsc::channel::<ResolveRequest>(16);
            tokio::spawn(async move {
                while let Some((_id, reply)) = rx.recv().await {
                    attempts_bg.fetch_add(1, Ordering::SeqCst);
                    let _ = reply.send(Err(LekisError::not_found("all broken")));
                }
            });
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(tx, output);
            engine
                .send(EngineCommand::SetRepeat(RepeatMode::One))
                .unwrap();
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
                    start: 0,
                })
                .unwrap();
            let deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().state != PlaybackState::Paused && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let snap = engine.snapshot();
            let _ = engine.send(EngineCommand::Shutdown);
            assert_eq!(snap.state, PlaybackState::Paused);
            assert_eq!(snap.repeat, RepeatMode::One);
            assert_eq!(snap.track_id, Some(TrackId(1)));
            // 3 tracks -> tries each once (3 attempts total), never loops back onto Track 1.
            assert_eq!(attempts.load(Ordering::SeqCst), 3);
        }

        #[tokio::test]
        async fn corrupt_cached_file_invalidates_and_retries_original_source_once() {
            let dir = temp_dir("corrupt-cache-retry");
            std::fs::create_dir_all(&dir).unwrap();
            let corrupt = dir.join("poisoned.flac");
            std::fs::write(
                &corrupt,
                b"not-valid-audio-bytes-corrupt-binary\x00\x01\x02",
            )
            .unwrap();
            let good = write_wav(&dir, "real.wav", 8000, 1, 16000, 4000);

            let invalidated = Arc::new(AtomicUsize::new(0));
            let invalidated_bg = invalidated.clone();
            let (inv_tx, mut inv_rx) = mpsc::channel::<CacheInvalidationRequest>(4);
            let corrupt_for_inv = corrupt.clone();
            tokio::spawn(async move {
                while let Some((track_id, path, ack)) = inv_rx.recv().await {
                    assert_eq!(track_id, TrackId(1));
                    assert_eq!(path, corrupt_for_inv.to_string_lossy());
                    invalidated_bg.fetch_add(1, Ordering::SeqCst);
                    let _ = std::fs::remove_file(&path);
                    let _ = ack.send(());
                }
            });

            let resolve_calls = Arc::new(AtomicUsize::new(0));
            let resolve_calls_bg = resolve_calls.clone();
            let (res_tx, mut res_rx) = mpsc::channel::<ResolveRequest>(8);
            let corrupt_for_res = corrupt.clone();
            let good_for_res = good.clone();
            tokio::spawn(async move {
                while let Some((id, reply)) = res_rx.recv().await {
                    let call = resolve_calls_bg.fetch_add(1, Ordering::SeqCst);
                    let media = if call == 0 && corrupt_for_res.exists() {
                        media_for(id, &corrupt_for_res, 2000)
                    } else {
                        media_for(id, &good_for_res, 2000)
                    };
                    let _ = reply.send(Ok(media));
                }
            });

            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_output_factory(res_tx, Some(inv_tx), output);
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1)],
                    start: 0,
                })
                .unwrap();

            wait_for_position(&engine, TrackId(1), 50).await;
            let snap = engine.snapshot();
            assert_eq!(snap.state, PlaybackState::Playing);
            assert_eq!(snap.track_id, Some(TrackId(1)));
            assert_eq!(invalidated.load(Ordering::SeqCst), 1);
            assert_eq!(resolve_calls.load(Ordering::SeqCst), 2);
            assert!(!corrupt.exists());

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn end_reason_distinguishes_cleared_from_natural_and_rejects_stale_auto_continue() {
            let dir = temp_dir("end-reason");
            let a = write_wav(&dir, "a.wav", 8000, 1, 16000, 0);
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a.clone(), a), output);
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 50).await;

            // Clearing queue records Cleared (never Natural).
            engine
                .send(EngineCommand::SetQueue {
                    tracks: Vec::new(),
                    start: 0,
                })
                .unwrap();
            let deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().queue_len != 0 && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let snap = engine.snapshot();
            let info = engine.end_info().expect("cleared end info");
            assert_eq!(snap.queue_len, 0);
            assert_eq!(snap.track_id, None);
            assert_eq!(snap.queue_index, None);
            assert_eq!(info.reason, PlaybackEndReason::Cleared);

            // Stale AutoContinueQueue against a cleared queue is ignored.
            engine
                .send(EngineCommand::AutoContinueQueue {
                    expected_queue_version: snap.queue_version,
                    expected_end_seq: info.seq,
                    tracks: vec![TrackId(2)],
                })
                .unwrap();
            tokio::time::sleep(Duration::from_millis(80)).await;
            assert_eq!(engine.snapshot().queue_len, 0);

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn evict_track_synchronously_releases_handles_and_updates_queue_states() {
            let dir = temp_dir("evict-track");
            let file_a = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 10_000);
            let file_b = write_wav(&dir, "b.wav", 8_000, 1, 24_000, 8_000);
            let file_c = write_wav(&dir, "c.wav", 8_000, 1, 24_000, 6_000);
            let file_d = write_wav(&dir, "d.wav", 8_000, 1, 24_000, 4_000);

            let paths = Arc::new(HashMap::from([
                (TrackId(1), file_a.clone()),
                (TrackId(2), file_b.clone()),
                (TrackId(3), file_c.clone()),
                (TrackId(4), file_d.clone()),
            ]));
            let paths_bg = paths.clone();
            let (res_tx, mut res_rx) = mpsc::channel::<ResolveRequest>(32);
            tokio::spawn(async move {
                while let Some((id, reply)) = res_rx.recv().await {
                    let res = paths_bg
                        .get(&id)
                        .map(|p| media_for(id, p, 3_000))
                        .ok_or_else(|| LekisError::not_found("missing"));
                    let _ = reply.send(res);
                }
            });

            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(res_tx, output);

            // 1) Playing [1, 2, 1]: evicting Track 1 removes all occurrences, releases handle, and advances to 2.
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2), TrackId(1)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 60).await;

            let (tx, rx) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(1),
                    remove_from_queue: true,
                    reply: tx,
                })
                .unwrap();
            assert!(rx.await.unwrap(), "Track 1 should report evicted");
            // Windows 文件锁验证：reply 回来后立刻删盘必须成功。
            std::fs::remove_file(&file_a).expect("delete file_a immediately after EvictTrack");
            wait_for_position(&engine, TrackId(2), 40).await;
            let snap = engine.snapshot();
            assert_eq!(snap.queue.as_ref(), &[TrackId(2)]);
            assert_eq!(snap.track_id, Some(TrackId(2)));
            assert_eq!(snap.state, PlaybackState::Playing);

            // 2) Gapless preloaded next track: add [3, 4], let Track 3 preload, evict Track 3 without stopping Track 2.
            engine
                .send(EngineCommand::AddToQueue(vec![TrackId(3), TrackId(4)]))
                .unwrap();
            tokio::time::sleep(Duration::from_millis(80)).await;
            let (tx, rx) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(3),
                    remove_from_queue: true,
                    reply: tx,
                })
                .unwrap();
            assert!(rx.await.unwrap(), "preloaded Track 3 should report evicted");
            std::fs::remove_file(&file_c).expect("delete preloaded file_c immediately");
            let snap = engine.snapshot();
            assert_eq!(snap.track_id, Some(TrackId(2)));
            assert_eq!(snap.state, PlaybackState::Playing);
            assert_eq!(snap.queue.as_ref(), &[TrackId(2), TrackId(4)]);

            // 3) Paused current track: pause Track 2, evict Track 2 -> advances snap.track_id to 4 without auto-playing.
            engine.send(EngineCommand::Pause).unwrap();
            let deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().state != PlaybackState::Paused && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let (tx, rx) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(2),
                    remove_from_queue: true,
                    reply: tx,
                })
                .unwrap();
            assert!(rx.await.unwrap());
            std::fs::remove_file(&file_b).expect("delete paused file_b immediately");
            let snap = engine.snapshot();
            assert_eq!(snap.track_id, Some(TrackId(4)));
            assert_eq!(snap.state, PlaybackState::Paused);

            // 4) Resume Track 4, then EvictTrack with remove_from_queue = false (other sources remain).
            engine.send(EngineCommand::Play).unwrap();
            wait_for_position(&engine, TrackId(4), 40).await;
            let (tx, rx) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(4),
                    remove_from_queue: false,
                    reply: tx,
                })
                .unwrap();
            assert!(rx.await.unwrap());
            let snap = engine.snapshot();
            assert_eq!(snap.queue.as_ref(), &[TrackId(4)]);
            assert_eq!(snap.track_id, Some(TrackId(4)));
            // 5) Evict last remaining track with remove_from_queue = true -> Idle + Cleared (no Auto-Continue hijack).
            let (tx, rx) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(4),
                    remove_from_queue: true,
                    reply: tx,
                })
                .unwrap();
            assert!(rx.await.unwrap());
            std::fs::remove_file(&file_d).expect("delete file_d immediately");
            let snap = engine.snapshot();
            let end = engine.end_info().expect("end info recorded");
            assert_eq!(snap.state, PlaybackState::Idle);
            assert_eq!(snap.queue_len, 0);
            assert_eq!(snap.track_id, None);
            assert_eq!(end.reason, PlaybackEndReason::Cleared);

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        #[tokio::test]
        async fn restore_queue_preserves_shuffled_order_and_exact_index() {
            let dir = temp_dir("restore-queue");
            let wav = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 8_000);
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine =
                PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

            let saved = vec![TrackId(4), TrackId(2), TrackId(5), TrackId(1), TrackId(3)];
            engine
                .send(EngineCommand::RestoreQueue {
                    tracks: saved.clone(),
                    start: 2,
                    shuffle: Some(ShuffleMode::Random),
                    repeat: Some(RepeatMode::All),
                    start_paused: false,
                    initial_position_ms: None,
                    preserve_current_if_same: false,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(5), 40).await;

            let snap = engine.snapshot();
            assert_eq!(snap.queue.as_ref(), saved.as_slice());
            assert_eq!(snap.queue_index, Some(2));
            assert_eq!(snap.track_id, Some(TrackId(5)));
            assert_eq!(snap.shuffle, ShuffleMode::Random);
            assert_eq!(snap.repeat, RepeatMode::All);

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        /// Bug #8：A-B 复读到达 B 点跳回 A 后不得在下一个 tick 被 `handle_audible_boundary` 清空，
        /// 且手动同曲 Seek 也应保留 A-B 复读区间。
        #[tokio::test]
        async fn ab_loop_repeats_multiple_times_and_survives_same_track_seek() {
            let dir = temp_dir("ab-loop-repeat");
            let wav = write_wav(&dir, "long.wav", 8_000, 1, 32_000, 8_000); // 4.0 s
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine =
                PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 60).await;

            engine
                .send(EngineCommand::SetAbLoop {
                    a_ms: Some(150),
                    b_ms: Some(550),
                })
                .unwrap();

            let set_deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().ab_loop_b_ms != Some(550) && Instant::now() < set_deadline {
                tokio::time::sleep(Duration::from_millis(5)).await;
            }
            assert_eq!(engine.snapshot().ab_loop_a_ms, Some(150));
            assert_eq!(engine.snapshot().ab_loop_b_ms, Some(550));

            // 持续观察直到完成 >= 2 次 A->B 回跳：A-B 区间不得消失，且位置不得越界跑远。
            let mut loop_backs = 0usize;
            let mut prev_pos = 0u64;
            let end = Instant::now() + Duration::from_secs(4);
            while Instant::now() < end && loop_backs < 2 {
                let snap = engine.snapshot();
                assert_eq!(snap.ab_loop_a_ms, Some(150), "A-B loop A must survive");
                assert_eq!(snap.ab_loop_b_ms, Some(550), "A-B loop B must survive");
                assert!(
                    snap.position_ms < 1_000,
                    "A-B loop must not escape past B (550 ms), got {} ms",
                    snap.position_ms
                );
                if prev_pos >= 250 && snap.position_ms + 80 < prev_pos {
                    loop_backs += 1;
                }
                prev_pos = snap.position_ms;
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            assert!(
                loop_backs >= 2,
                "expected at least 2 A-B loop wrap-arounds, observed {loop_backs}"
            );

            // 同曲手动 Seek 也必须保留 A-B 复读区间。
            engine.send(EngineCommand::Seek(250)).unwrap();
            tokio::time::sleep(Duration::from_millis(300)).await;
            let snap = engine.snapshot();
            assert_eq!(snap.ab_loop_a_ms, Some(150));
            assert_eq!(snap.ab_loop_b_ms, Some(550));

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        /// Bug #9：2 首曲目的 `RepeatMode::All` 队列无缝拼接必须按 `A -> B -> A -> B` 交替播放真实媒体，
        /// 不得在 B 提前拼接后把 `media_B` 误当 `A` 无限循环。
        #[tokio::test]
        async fn two_track_repeat_all_gapless_alternates_media_a_b_a_b() {
            let dir = temp_dir("two-track-repeat-all");
            // A 幅值显著高于 B，便于从捕获波形验证第 3 段真的播回了 A 而非重复 B。
            let a = write_wav(&dir, "a.wav", 8_000, 1, 4_000, 20_000); // 0.5 s, amp ~0.61
            let b = write_wav(&dir, "b.wav", 8_000, 1, 4_000, 4_000); // 0.5 s, amp ~0.12
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output.clone());

            engine
                .send(EngineCommand::SetRepeat(RepeatMode::All))
                .unwrap();
            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2)],
                    start: 0,
                })
                .unwrap();

            let mut sequence: Vec<TrackId> = Vec::new();
            let deadline = Instant::now() + Duration::from_secs(6);
            while Instant::now() < deadline && sequence.len() < 4 {
                if let Some(id) = engine.snapshot().track_id {
                    if sequence.last() != Some(&id) {
                        sequence.push(id);
                    }
                }
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            // 再播 150 ms 确保第 4 段已进输出捕获。
            tokio::time::sleep(Duration::from_millis(150)).await;
            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let captured = output.captured();
            let _ = std::fs::remove_dir_all(&dir);

            assert_eq!(
                sequence,
                vec![TrackId(1), TrackId(2), TrackId(1), TrackId(2)],
                "expected A -> B -> A -> B sequence"
            );
            // 抽样检查第 1 段（A）、第 2 段（B）、第 3 段（A）中段幅值：第 3 段必须回到高幅值 A！
            let avg_abs = |start: usize, len: usize| -> f32 {
                let slice = &captured[start.min(captured.len())..(start + len).min(captured.len())];
                if slice.is_empty() {
                    return 0.0;
                }
                slice.iter().map(|s| s.abs()).sum::<f32>() / slice.len() as f32
            };
            let span_start = captured.iter().position(|&s| s.abs() > 0.05).unwrap_or(0);
            let seg1 = avg_abs(span_start + 1_500, 1_000);
            let seg2 = avg_abs(span_start + 5_500, 1_000);
            let seg3 = avg_abs(span_start + 9_500, 1_000);
            assert!(
                seg1 > 0.4 && seg2 < 0.25 && seg3 > 0.4,
                "3rd segment must play media A (~0.6), not repeat B (~0.12): seg1={seg1:.3}, seg2={seg2:.3}, seg3={seg3:.3}"
            );
        }

        /// Bug #17：在 2 曲 `RepeatMode::Off` 队列中，当 B 已经提前拼接进 300 ms 缓冲且
        /// `queued_next == None` 时执行 `RemoveFromQueue(1)`，引擎必须重建会话使删除立刻生效，
        /// 不得继续播完已被删除的 B。
        #[tokio::test]
        async fn remove_already_spliced_next_track_when_queued_next_is_none_honors_edit() {
            let dir = temp_dir("remove-spliced-next");
            let a = write_wav(&dir, "a.wav", 8_000, 1, 5_600, 16_000); // 0.7 s
            let b = write_wav(&dir, "b.wav", 8_000, 1, 8_000, 4_000); // 1.0 s
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);

            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2)],
                    start: 0,
                })
                .unwrap();
            // 等到 Track 1 播到约 450 ms（距结尾 ~250 ms < 300 ms 缓冲，解码器此时已提前拼接 B，
            // 且 RepeatMode::Off 下 B 之后无曲目，queued_next == None）。
            wait_for_position(&engine, TrackId(1), 430).await;

            engine.send(EngineCommand::RemoveFromQueue(1)).unwrap();

            let mut saw_track_2 = false;
            let deadline = Instant::now() + Duration::from_secs(4);
            while Instant::now() < deadline {
                let snap = engine.snapshot();
                if snap.track_id == Some(TrackId(2)) {
                    saw_track_2 = true;
                }
                if snap.state == PlaybackState::Ended {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(15)).await;
            }
            let final_snap = engine.snapshot();
            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);

            assert!(
                !saw_track_2,
                "deleted Track 2 must never become audible after RemoveFromQueue"
            );
            assert_eq!(final_snap.state, PlaybackState::Ended);
            assert_eq!(final_snap.queue.as_ref(), &[TrackId(1)]);
        }

        /// 暂停状态下驱逐无关曲目（含 `remove_from_queue = false` 与 `true`）绝不能因满缓冲超时
        /// 拆毁当前暂停曲目的会话或将进度重置为 0。
        #[tokio::test]
        async fn evict_unrelated_track_while_paused_preserves_paused_track_and_position() {
            let dir = temp_dir("evict-paused-unrelated");
            let a = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 12_000); // 3.0 s
            let b = write_wav(&dir, "b.wav", 8_000, 1, 8_000, 6_000); // 1.0 s
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);

            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 350).await;

            engine.send(EngineCommand::Pause).unwrap();
            let pause_deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().state != PlaybackState::Paused
                && Instant::now() < pause_deadline
            {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            assert_eq!(engine.snapshot().state, PlaybackState::Paused);
            // 等解码线程填满暂停中的环形缓冲。
            tokio::time::sleep(Duration::from_millis(180)).await;
            let paused_pos = engine.snapshot().position_ms;
            assert!(
                paused_pos >= 300,
                "expected paused position >= 300ms, got {paused_pos}"
            );

            // 1) 驱逐队列外无关曲目（remove_from_queue = false）。
            let (tx1, rx1) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(99),
                    remove_from_queue: false,
                    reply: tx1,
                })
                .unwrap();
            let evicted_unrelated = rx1.await.unwrap();
            assert!(!evicted_unrelated);

            // 2) 驱逐已预装的下一首（remove_from_queue = false，如存在其他音源副本）。
            let (tx2, rx2) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(2),
                    remove_from_queue: false,
                    reply: tx2,
                })
                .unwrap();
            let _ = rx2.await.unwrap();

            let snap_after = engine.snapshot();
            assert_eq!(snap_after.state, PlaybackState::Paused);
            assert_eq!(snap_after.track_id, Some(TrackId(1)));
            assert!(
                snap_after.position_ms + 100 >= paused_pos,
                "paused position must not reset to 0: before={paused_pos}, after={}",
                snap_after.position_ms
            );

            // 3) 恢复播放必须从暂停位置继续前进，而非重头从 0 开始。
            engine.send(EngineCommand::Play).unwrap();
            tokio::time::sleep(Duration::from_millis(250)).await;
            let resumed = engine.snapshot();
            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);

            assert_eq!(resumed.state, PlaybackState::Playing);
            assert_eq!(resumed.track_id, Some(TrackId(1)));
            assert!(
                resumed.position_ms >= paused_pos,
                "resumed position {} must continue from paused position {}",
                resumed.position_ms,
                paused_pos
            );
        }

        /// #19 A1 + #25: `RestoreQueue` 支持 `start_paused` + `initial_position_ms`（零漏声预定位）
        /// 与 `preserve_current_if_same`（队列 Undo 不打断当前播放），`JumpToQueueIndex` 保留随机顺序。
        #[tokio::test]
        async fn restore_queue_start_paused_jump_and_atomic_batch_ops() {
            let dir = temp_dir("v1103-queue-restore-a1");
            let wav = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 8_000); // 3.0 s
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine =
                PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

            // 1. RestoreQueue with start_paused + initial_position_ms starts paused right at 1200ms.
            let saved = vec![TrackId(10), TrackId(20), TrackId(30), TrackId(40)];
            engine
                .send(EngineCommand::RestoreQueue {
                    tracks: saved.clone(),
                    start: 1,
                    shuffle: Some(ShuffleMode::Random),
                    repeat: Some(RepeatMode::All),
                    start_paused: true,
                    initial_position_ms: Some(1_200),
                    preserve_current_if_same: false,
                })
                .unwrap();
            let deadline = Instant::now() + Duration::from_secs(3);
            while (engine.snapshot().queue_len != 4
                || engine.snapshot().state != PlaybackState::Paused
                || engine.snapshot().position_ms < 1_000)
                && Instant::now() < deadline
            {
                tokio::time::sleep(Duration::from_millis(15)).await;
            }
            let snap = engine.snapshot();
            assert_eq!(snap.state, PlaybackState::Paused);
            assert_eq!(snap.track_id, Some(TrackId(20)));
            assert_eq!(snap.queue_index, Some(1));
            assert!(
                snap.position_ms >= 1_000 && snap.position_ms <= 1_400,
                "expected pre-seeked paused position ~1200ms, got {}",
                snap.position_ms
            );

            // 2. JumpToQueueIndex preserves shuffled order & history.
            engine.send(EngineCommand::JumpToQueueIndex(3)).unwrap();
            wait_for_position(&engine, TrackId(40), 40).await;
            let jumped = engine.snapshot();
            assert_eq!(jumped.queue.as_ref(), saved.as_slice());
            assert_eq!(jumped.queue_index, Some(3));
            assert_eq!(jumped.shuffle, ShuffleMode::Random);

            // 3. Atomic ClearUpcoming / RemoveQueueIndices bump queue_version once.
            engine.send(EngineCommand::JumpToQueueIndex(1)).unwrap();
            wait_for_position(&engine, TrackId(20), 40).await;
            let ver_before = engine.snapshot().queue_version;
            engine.send(EngineCommand::ClearUpcoming).unwrap();
            let d2 = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().queue_len != 2 && Instant::now() < d2 {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let after_clear = engine.snapshot();
            assert_eq!(after_clear.queue.as_ref(), &[TrackId(10), TrackId(20)]);
            assert_eq!(after_clear.queue_version, ver_before + 1);

            // 4. RestoreQueue with preserve_current_if_same keeps current track playing smoothly.
            let pos_before_undo = after_clear.position_ms;
            engine
                .send(EngineCommand::RestoreQueue {
                    tracks: saved.clone(),
                    start: 1,
                    shuffle: None,
                    repeat: None,
                    start_paused: false,
                    initial_position_ms: None,
                    preserve_current_if_same: true,
                })
                .unwrap();
            let d3 = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().queue_len != 4 && Instant::now() < d3 {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let after_undo = engine.snapshot();
            assert_eq!(after_undo.queue.as_ref(), saved.as_slice());
            assert_eq!(after_undo.state, PlaybackState::Playing);
            assert!(
                after_undo.position_ms >= pos_before_undo,
                "Undo must not restart active track to 0: before={pos_before_undo}, after={}",
                after_undo.position_ms
            );

            // 5. RemoveFromQueue of current track while paused clears A-B loop (#19 A6).
            engine
                .send(EngineCommand::SetAbLoop {
                    a_ms: Some(200),
                    b_ms: Some(1_500),
                })
                .unwrap();
            engine.send(EngineCommand::Pause).unwrap();
            let d4 = Instant::now() + Duration::from_secs(2);
            while (engine.snapshot().state != PlaybackState::Paused
                || engine.snapshot().ab_loop_a_ms != Some(200))
                && Instant::now() < d4
            {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            engine.send(EngineCommand::RemoveFromQueue(1)).unwrap();
            let d5 = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().queue_len != 3 && Instant::now() < d5 {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
            let after_rm = engine.snapshot();
            assert_eq!(after_rm.ab_loop_a_ms, None);
            assert_eq!(after_rm.ab_loop_b_ms, None);

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        /// #19 A3: `EngineCommand::Play` when `self.session.is_none()` preserves `snap.position_ms`
        /// after `EvictTrack { remove_from_queue: false }`.
        #[tokio::test]
        async fn play_after_evict_current_preserves_paused_position() {
            let dir = temp_dir("v1103-a3-play-pos");
            let wav = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 8_000); // 3.0 s
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine =
                PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 600).await;

            let (tx, rx) = oneshot::channel();
            engine
                .send(EngineCommand::EvictTrack {
                    track_id: TrackId(1),
                    remove_from_queue: false,
                    reply: tx,
                })
                .unwrap();
            assert!(rx.await.unwrap());
            let evicted_pos = engine.snapshot().position_ms;
            assert!(evicted_pos >= 500, "got {evicted_pos}");
            assert_eq!(engine.snapshot().state, PlaybackState::Paused);

            engine.send(EngineCommand::Play).unwrap();
            let d = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().state != PlaybackState::Playing && Instant::now() < d {
                tokio::time::sleep(Duration::from_millis(15)).await;
            }
            tokio::time::sleep(Duration::from_millis(150)).await;
            let resumed = engine.snapshot();
            assert_eq!(resumed.state, PlaybackState::Playing);
            assert!(
                resumed.position_ms + 100 >= evicted_pos,
                "Play with session=None reset position: before={evicted_pos}, after={}",
                resumed.position_ms
            );

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }

        /// #19 A2: A-B loop with B within 300ms of EOF stays on the same track and loops back to A.
        #[tokio::test]
        async fn ab_loop_near_eof_does_not_skip_to_next_track() {
            let dir = temp_dir("v1103-a2-ab-eof");
            let wav1 = write_wav(&dir, "a.wav", 8_000, 1, 12_000, 8_000); // 1.5 s
            let wav2 = write_wav(&dir, "b.wav", 8_000, 1, 12_000, 8_000); // 1.5 s
            let output = Arc::new(NullOutputFactory::new(PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            }));
            let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(wav1, wav2), output);

            engine
                .send(EngineCommand::SetQueue {
                    tracks: vec![TrackId(1), TrackId(2)],
                    start: 0,
                })
                .unwrap();
            wait_for_position(&engine, TrackId(1), 200).await;
            engine
                .send(EngineCommand::SetAbLoop {
                    a_ms: Some(300),
                    b_ms: Some(1_380), // within 120ms of 1500ms EOF (< 300ms BUFFER_MS!)
                })
                .unwrap();

            // Let playback run past 2.2s (> 1.5s track length): must stay on TrackId(1)!
            tokio::time::sleep(Duration::from_millis(2_200)).await;
            let snap = engine.snapshot();
            assert_eq!(snap.track_id, Some(TrackId(1)));
            assert_eq!(snap.state, PlaybackState::Playing);
            assert_eq!(snap.ab_loop_a_ms, Some(300));
            assert_eq!(snap.ab_loop_b_ms, Some(1_380));

            let _ = engine.send(EngineCommand::Shutdown);
            tokio::time::sleep(Duration::from_millis(40)).await;
            let _ = std::fs::remove_dir_all(&dir);
        }
    }
}
