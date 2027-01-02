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

mod control;
mod decode_native;
mod decode_shared;
mod splice;
mod start;
mod worker;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests;
#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests_controls;
#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests_gapless;

use crate::crossfade::CrossfadeControl;
use crate::decode::{NativeSampleFormat, PcmFormat};
use crate::dsp::{DspFxControl, FadeControl};
use crate::eq::EqControl;
use crate::gapless::TrackTimeline;
use crate::meter::{AudioLevelMeter, SpectrumTap};
use crate::output::bitperfect::NativePlan;
use crate::output::ring_source::RingProgress;
use crate::output::{AudioOutput, CpalOutput, OutputMode};
use crate::spatial::AudioTap;
use crate::tempo::TempoControl;
use crate::vfs_provider::{NoopVfsProvider, VfsProvider};
use crate::MediaSource;
use lekis_types::{AudioProps, LekisError, Result, TrackId};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::runtime::Handle;
use worker::{TrackedNextTracks, WorkerCmd};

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

/// 会话启动选项：支持打开输出流前定位、以暂停态启动以及实例注入的 [`VfsProvider`]。
#[derive(Clone)]
pub struct SessionStartOptions {
    /// `true` 时在解码线程推入任何样本前暂停输出流，确保零漏声。
    pub start_paused: bool,
    /// 若为 `Some(ms)` 且大于 0，则在打开音频输出前先对解码器执行一次定位，从该位置起播。
    pub initial_position_ms: Option<u64>,
    /// 实例注入的 VFS 提供器，供解码线程按 `SourceId` 读取或懒打开远端/本地文件系统源。
    pub vfs_provider: Arc<dyn VfsProvider>,
}

impl Default for SessionStartOptions {
    fn default() -> Self {
        Self {
            start_paused: false,
            initial_position_ms: None,
            vfs_provider: Arc::new(NoopVfsProvider),
        }
    }
}

impl std::fmt::Debug for SessionStartOptions {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SessionStartOptions")
            .field("start_paused", &self.start_paused)
            .field("initial_position_ms", &self.initial_position_ms)
            .finish()
    }
}

/// 环形缓冲目标时长（毫秒）。解码线程领先输出这么多，够抵消调度抖动。
pub(super) const BUFFER_MS: u64 = 300;
/// 开启多设备空间声场时扩大主机环形缓冲（毫秒），给局域网 Wi-Fi 与 Android 音频缓冲留足余量。
pub(super) const SPATIAL_BUFFER_MS: u64 = 450;
/// 空间声场起播 / seek 首块前在主机侧预填的引导静音（毫秒），避免首包送达从机时已经过期。
pub(super) const SPATIAL_LEAD_SILENCE_MS: u64 = 240;

/// 解码线程等待缓冲腾地方时的轮询间隔。
pub(super) const PUMP_INTERVAL: Duration = Duration::from_millis(3);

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

/// 一条输出流的播放会话（可以跨多首连续播放）。
///
/// 生命周期：`Session::start()`（打开解码器 → 协商设备格式 → 建模环形缓冲 → 起输出流
/// → 起解码线程） → `queue_next` 预装下一首 → `pause` / `resume` / `seek` / `set_volume`
/// → `stop`（或 `Drop`）干净收尾。
pub struct Session {
    pub(super) output: Box<dyn AudioOutput>,
    pub(super) progress: RingProgress,
    pub(super) stop: Arc<AtomicBool>,
    pub(super) volume: Arc<AtomicU32>,
    pub(super) eof: Arc<AtomicBool>,
    /// 播放中途解码线程记录的持续错误及所属曲目（如长期断网），供引擎区分自然结束与瞬态断链。
    pub(super) decode_error: Arc<Mutex<Option<(TrackId, LekisError)>>>,
    pub(in crate::session) commands: Sender<WorkerCmd>,
    pub(super) thread: Option<std::thread::JoinHandle<()>>,
    /// 解码器输出格式（内容时间轴按它算）。
    pub(super) format: PcmFormat,
    /// 环形缓冲与输出设备实际使用的格式（进度换算按它算）。
    pub(super) device_format: PcmFormat,
    pub(super) duration_ms: Option<u64>,
    /// 每毫秒的设备样本数（设备采样率 × 设备声道数 / 1000）。
    pub(super) samples_per_ms: f64,
    /// 曲目边界时间轴：引擎按「已播放样本数」取当前可听曲目。
    pub(super) timeline: TrackTimeline,
    /// 自然拼接次数（诊断 / 引擎判断是否需要推进队列）。
    pub(super) splices: Arc<AtomicU64>,
    /// 预装下一首的序号（取消 / 替换时递增）。
    pub(super) next_token: Arc<AtomicU64>,
    /// 投递 seek 时递增，打断暂停态下的满缓冲写入等待。
    pub(super) seek_epoch: Arc<AtomicU64>,
    /// 投递 `EvictNext` 时递增，唤醒暂停态满缓冲写入而不丢样本。
    pub(super) evict_epoch: Arc<AtomicU64>,
    /// 停机时需要同步 join 对应预装线程的曲目 ID。
    pub(super) releasing_track: Arc<Mutex<Option<TrackId>>>,
    /// 共享追踪的预装 / 交叉淡变曲目集合（供 `evict_track_sync` 快速短路无关曲目）。
    pub(in crate::session) tracked_next: Arc<Mutex<TrackedNextTracks>>,
    /// 是否真的走了 WASAPI 独占比特完美链路（而不是降级后的共享链路）。
    pub(super) native_bit_perfect: bool,
    /// 当前独占流是否启用了 DoP（DSD over PCM）。
    pub(super) is_dop: bool,
    /// 输出流**实际**使用的模式：独占打开失败时是 [`OutputMode::Shared`]。
    pub(super) output_mode: OutputMode,
    /// 会话首曲的音源属性与 ReplayGain（时间轴元数据缺失时的回退值）。
    pub(super) source_props: AudioProps,
    pub(super) replaygain_db: Option<f32>,
    /// 共享链路的淡入淡出控制；比特完美链路为 `None`（样本必须逐位不变）。
    pub(super) fade: Option<FadeControl>,
    /// 输出流当前是否被暂停（暂停时不再做淡出等待）。
    pub(super) paused: bool,
    /// 输出流已经关掉（`stop()` 幂等）。
    pub(super) output_stopped: bool,
    /// 可选的实时立体声电平表（暂停/停止时复位为静音）。
    pub(super) meter: Option<Arc<AudioLevelMeter>>,
    /// 可选的无锁 FFT 频谱采集器（暂停/停止时复位为静音）。
    pub(super) spectrum: Option<Arc<SpectrumTap>>,
    /// 可选的多设备声场实时 PCM 分流钩子。
    pub(super) tap: Option<Arc<dyn AudioTap>>,
    /// 倍速不变调 / 跳过静音控制句柄。
    pub(super) tempo: Arc<TempoControl>,
    /// 供变速播放平滑累计内容位置的单调锚点（微秒）。
    pub(super) pos_last_played: AtomicU64,
    pub(super) pos_accum_us: AtomicU64,
    pub(super) pos_last_gen: AtomicU64,
}

impl Session {
    /// 开始播放一份媒体。
    ///
    /// `volume`、`device_id`、`mode` 直接透给输出后端；`handle` 用于解码线程里的 VFS 阻塞读。
    /// 失败时保证已经建起来的线程/流都被清掉，不会留下悬挂资源。
    ///
    /// 设备格式由后端协商，可能和内容格式不同（共享模式下 WASAPI 常常固定 48 kHz）：
    /// 这时解码线程会插一级 [`crate::FormatConverter`] 做声道映射 + 重采样。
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
}
