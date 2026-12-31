//! Lekis 核心装配层。
//!
//! 架构分层：
//! - **共享基础设施层**：[`config`]、[`platform`]、[`events`]、[`selection`]、[`discovery`]、
//!   [`source_browse`]、[`storage`]、`stream_cache`、`sync_engine`、[`connect`]、[`cast`]、
//!   [`plugins`]、[`logs`]；
//! - **音乐领域模块**：[`equalizer`]、[`music_export`]、[`scrobble`]、[`unified`]、
//!   [`alternate_source`]、[`radio`] 以及内部扫描/补全/歌词/离线子模块；
//! - **播客 / 有声领域模块**：[`podcast`]；
//! - **按领域隔离的服务层**：[`services`]（[`SourceService`]、[`LibraryService`]、
//!   [`PlaybackService`]、[`SyncService`]、[`CastService`]、[`PluginService`]、[`PodcastService`]）。
//!
//! [`LekisCore`] 只负责运行时装配、生命周期管理和暴露各领域服务；所有具体业务逻辑
//! 均下沉到对应领域的 Service 中。

#![cfg_attr(
    test,
    allow(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::items_after_test_module
    )
)]

// ---------------------------------------------------------------------------
// 共享基础设施层（与具体媒体形态无关）
// ---------------------------------------------------------------------------
pub mod cast;
pub mod config;
pub mod connect;
pub mod discovery;
pub mod events;
/// In-memory diagnostic log ring for the Settings screen (SET-03).
pub mod logs;
pub mod platform;
pub mod plugins;
mod runtime;
pub mod selection;
pub mod source_browse;
pub mod storage;
mod stream_cache;
mod sync_engine;

// ---------------------------------------------------------------------------
// 音乐领域模块
// ---------------------------------------------------------------------------
pub mod alternate_source;
mod artwork_local;
mod enrich;
mod enrich_apply;
mod enrich_providers;
mod ephemeral_media;
pub mod equalizer;
mod folders;
mod health;
pub mod loudness;
mod lyrics_local;
mod lyrics_lookup;
pub mod lyrics_translation;
pub mod music_export;
mod offline;
pub mod radio;
mod remote_scan;
mod resolver;
pub mod scrobble;
mod sidecars;
pub mod unified;

// ---------------------------------------------------------------------------
// 播客 / 有声领域模块
// ---------------------------------------------------------------------------
pub mod podcast;

// ---------------------------------------------------------------------------
// 领域服务门面层
// ---------------------------------------------------------------------------
pub mod services;

pub use cast::{CastDevice, CastKind, CastPlaybackState, DlnaReceiverStatus};
pub use config::{CoreConfig, PlatformKind};
pub use enrich::{ArtworkSearchResult, EnrichReport};
pub use enrich_providers::{EnrichProviderInfo, EnrichProviderTestResult};
pub use equalizer::EqualizerSettings;
pub use events::EventListener;
pub use folders::{FolderEntry, FolderListing, FolderRoot};
pub use health::HealthScanReport;
pub use lekis_enrich::custom_api::{
    CustomApiAuthMode, CustomApiKind, CustomApiResponseMode, CustomEnrichApiConfig,
};
pub use lekis_enrich::AcoustIdMatch;
pub use lekis_library::{
    BackupRestoreReport, BatchTagWriteItem, ComposerCount, DecadeCount, DuplicateGroup,
    DuplicateTrack, EnrichCandidateRow, ExternalPlaylistFormat, ExternalPlaylistImportReport,
    HealthIssueKind, LetterOffset, Library, LibraryHealthEntry, LibraryHealthSummary,
    ListeningSummary, LyricsRow, OfflineDownload, OfflineStats, PlaybackStateRow, PlaylistEntry,
    PlaylistFolder, QueueStashData, QueueStashSummary, QueueStashWriteInput, SourceInfo,
    TagWriteResult, TrackContext, TrackUserState,
};
pub use lekis_playback::{
    AudioLevels, CrossfadeControl, EngineCommand, EqControl, EqPresetCategory, MechSoundKind,
    OutputDevice, OutputMode, PlaybackEngine, PlaybackSnapshot, SignalPathInfo,
};
pub use lekis_plugin_host::{
    register_native_plugin_executor, AndroidNativeSpec, NativePluginExecutor, NativePluginRequest,
    PluginUpdateInfo,
};
pub use lekis_providers::plex::{PlexPin, PlexPinStatus, PlexServerResource};
pub use lekis_vfs::ShareInfo;
pub use loudness::LoudnessScanReport;
pub use lyrics_translation::{
    HyMtModelStatus, LyricsTranslationStatus, TrackLyricsTranslation, TRANSLATOR_API_KEY_REF,
};
pub use platform::{
    evaluate_network_away, CredentialStore, MemoryCredentialStore, NetworkEnvironment,
    PlatformServices,
};
pub use plugins::{
    PluginBrowsePage, PluginFolder, PluginInfo, PluginPermissions, PluginSearchTestResult,
    PluginSettingView, PluginStreamTestResult, PluginTestTrack, RuleImportPreview, VideoTarget,
};
pub use podcast::{
    DirectoryPodcast, OpmlImportReport, PodcastChapter, PodcastRefreshReport, PODCAST_DIRECTORY_MAX,
};
pub use radio::{
    RadioFilterOption, RadioFilterOptions, RadioPage, RadioQuery, RadioSort, RADIO_PAGE_MAX,
};
pub use scrobble::{ScrobbleSettings, ScrobbleSettingsInput, ScrobbleStatus};
pub use selection::{NetworkContext, Reachability, SourceHealth};
pub use services::{
    ArtworkChange, CastService, DeleteLocalTrackResult, LibraryService, LocalTrackFileInfo,
    PlaybackService, PluginService, PodcastService, QueueStashItem, SourceService,
    SwitchQueueStashResult, SyncService, TrackSourceInfo, TrackStreamMeta,
};
pub use source_browse::{SourceFileEntry, SourceListing, SourceScanMode};
pub use storage::{StorageCategory, StorageUsage};
pub use stream_cache::DEFAULT_STREAM_CACHE_LIMIT_MB;
pub use sync_engine::SyncReport;
pub use unified::UnifiedMergeReport;

pub(crate) use runtime::{run_on, Services};

use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::{Handle, Runtime};

/// 核心自己会读的设置项。
pub mod settings {
    /// 是否提前解析下一首（`"true"` / `"false"`，默认开）。
    pub const GAPLESS: &str = "playback.gapless";
    /// 遇到无法播放的曲目时是否自动跳到下一首（`"true"` / `"false"`，默认开）。
    pub const AUTO_SKIP_UNPLAYABLE: &str = "playback.auto_skip_unplayable";
    /// ReplayGain：`track`（默认）/ `album` / `off`。
    pub const REPLAYGAIN: &str = "playback.replaygain";
    /// 均衡器开关：`true` / `false`（默认关，PLY-04）。
    pub const EQ_ENABLED: &str = "playback.eq.enabled";
    /// 均衡器 preamp（dB，-12..=+12）。
    pub const EQ_PREAMP: &str = "playback.eq.preamp";
    /// 均衡器 10 段增益（dB）的 JSON 数组。
    pub const EQ_BANDS: &str = "playback.eq.bands";
    /// 均衡器当前预设 ID（可选）。
    pub const EQ_PRESET: &str = "playback.eq.preset";
    /// 交叉淡入淡出时长（毫秒，0 = 关闭，最大 12000，PLY-02）。
    pub const CROSSFADE_MS: &str = "playback.crossfade_ms";
    /// 交叉淡入淡出智能尾段静音检测（`"true"` / `"false"`，默认开，PLY-02）。
    pub const CROSSFADE_SMART_SILENCE: &str = "playback.crossfade_smart_silence";
    /// 流媒体播放缓存上限（MB，0 = 关闭缓存，默认 2048 MB，OFF-03）。
    pub const STREAM_CACHE_LIMIT_MB: &str = "cache.stream_limit_mb";
    /// 自动统一资料库合并开关（`"true"` / `"false"`，默认开，SRC-13）。
    pub const UNIFIED_AUTO_MERGE: &str = "library.unified_auto_merge";
    /// 播放倍速（`"0.5"`..`"3.0"`，默认 `"1.0"`）。
    pub const PLAYBACK_SPEED: &str = "playback.speed";
    /// 跳过静音开关（`"true"` / `"false"`，默认关）。
    pub const SKIP_SILENCE: &str = "playback.skip_silence";
    /// 变调半音偏移（`"-12.0"`..`"+12.0"`，默认 `"0.0"`）。
    pub const PITCH_SEMITONES: &str = "playback.pitch_semitones";
    /// BS2B 耳机立体声交叉馈送开关（`"true"` / `"false"`，默认关）。
    pub const CROSSFEED_ENABLED: &str = "playback.crossfeed.enabled";
    /// BS2B 耳机立体声交叉馈送预设（`"default"` / `"cmoy"` / `"jmeier"`）。
    pub const CROSSFEED_PRESET: &str = "playback.crossfeed.preset";
    /// 立体声声道平衡（`"-1.0"`..`"+1.0"`，默认 `"0.0"`）。
    pub const BALANCE: &str = "playback.balance";
    /// 独占比特完美模式下的 DSD DoP 开关（`"true"` / `"false"`，默认关）。
    pub const DOP_ENABLED: &str = "playback.dop_enabled";
    /// 输出设备 ID（空串或未设置表示跟随系统默认，PLY-05）。
    pub const OUTPUT_DEVICE: &str = "playback.output_device";
    /// 上次保存的输出设备显示名（用于 Linux ALSA 数字卡号漂移时安全匹配）。
    pub const OUTPUT_DEVICE_NAME: &str = "playback.output_device_name";
    /// 输出模式：`shared`（默认）/ `exclusive`（PLY-05）。
    pub const OUTPUT_MODE: &str = "playback.output_mode";
    /// 无限电台 / Autoplay（`∞`）开关（`"true"` / `"false"`，默认关）。
    pub const AUTOPLAY_ENABLED: &str = "playback.autoplay_enabled";
    /// 队列播完自动漫游续播（`"true"` / `"false"`，默认关）。
    pub const AUTO_CONTINUE: &str = "playback.auto_continue";
    /// 启动恢复上次播放队列后自动开始播放（`"true"` / `"false"`，默认关）。
    pub const AUTO_PLAY_ON_STARTUP: &str = "playback.auto_play_on_startup";
    /// 播客听完自动清理离线单集文件（`"true"` / `"false"`，默认开）。
    pub const PODCAST_AUTO_DELETE_PLAYED: &str = "podcast.auto_delete_played";
    /// 家庭 Wi-Fi SSID 列表（逗号或换行分隔；留空时所有 Wi-Fi 均视作在家）。
    pub const HOME_SSIDS: &str = "network.home_ssids";
    /// 移动网络 / 外出时媒体服务器流媒体音质：`original` / `320`（默认）/ `192` / `128`。
    pub const MOBILE_STREAM_QUALITY: &str = "network.mobile_stream_quality";
    /// 计费网络 / 低电量下暂停后台扫描与离线下载（`"true"` / `"false"`，默认开）。
    pub const PAUSE_ON_METERED: &str = "network.pause_on_metered";
    /// 离线下载音质档位（OFF-01）：`original`（默认）/ `opus_128` / `opus_192` / `aac_256`。
    pub const OFFLINE_QUALITY: &str = "offline.quality";
}

/// Search Spotify without persisting a short-lived user-provided token.
pub async fn search_spotify_albums_with_token(
    token: String,
    album: String,
    artist: String,
    market: String,
) -> Result<Vec<lekis_enrich::spotify::SpotifyAlbum>> {
    lekis_enrich::spotify::SpotifyCatalog::new()?
        .search_albums(&token, &album, &artist, &market)
        .await
}

/// Search Apple Music with an ephemeral developer token.
pub async fn search_apple_albums_with_token(
    token: String,
    album: String,
    artist: String,
    market: String,
) -> Result<Vec<lekis_enrich::apple_music::AppleAlbum>> {
    lekis_enrich::apple_music::AppleMusicCatalog::new()?
        .search_albums(&token, &album, &artist, &market)
        .await
}

/// 核心实例。一个进程里只应该有一个。
///
/// 职责仅限于拥有 tokio 运行时、装配内部依赖、管理关闭生命周期，
/// 并通过 [`Self::sources`]、[`Self::library`]、[`Self::playback`]、[`Self::sync`]、
/// [`Self::cast`]、[`Self::plugin_service`]、[`Self::podcasts`] 暴露各领域服务。
pub struct LekisCore {
    /// 自己创建的运行时（借用宿主运行时时为 `None`）。
    runtime: Option<Runtime>,
    pub(crate) handle: Handle,
    pub(crate) services: Arc<Services>,
}

impl LekisCore {
    /// 创建核心，并创建它自己的 tokio 运行时（客户端 App 用这个）。
    pub fn new(config: CoreConfig, platform: PlatformServices) -> Result<Self> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(config.worker_threads.unwrap_or(4))
            .thread_name("lekis-core")
            .enable_all()
            .build()?;
        let handle = runtime.handle().clone();
        let services = runtime::build_services(config, platform, &handle)?;
        Ok(Self {
            runtime: Some(runtime),
            handle,
            services,
        })
    }

    /// 创建核心，使用宿主已有的 tokio 运行时（lekis-node 用这个）。
    pub fn with_runtime(
        config: CoreConfig,
        platform: PlatformServices,
        handle: Handle,
    ) -> Result<Self> {
        let services = runtime::build_services(config, platform, &handle)?;
        Ok(Self {
            runtime: None,
            handle,
            services,
        })
    }

    /// 在核心运行时上执行一个 future，并等待结果。
    pub(crate) async fn run<F, T>(&self, fut: F) -> Result<T>
    where
        F: Future<Output = Result<T>> + Send + 'static,
        T: Send + 'static,
    {
        run_on(&self.handle, fut).await
    }

    // -----------------------------------------------------------------------
    // 基本信息与事件
    // -----------------------------------------------------------------------

    /// 本机设备 ID。
    pub fn device_id(&self) -> DeviceId {
        self.services.device_id.clone()
    }

    /// 配置。
    pub fn config(&self) -> &CoreConfig {
        &self.services.config
    }

    /// 注册事件监听者（UI 启动时调用一次）。
    pub fn add_listener(&self, listener: Arc<dyn EventListener>) {
        self.services.events.add(listener);
    }

    // -----------------------------------------------------------------------
    // 领域服务访问入口
    // -----------------------------------------------------------------------

    /// 音源、凭据、VFS 浏览、扫描与统一曲源服务（共享基础设施层）。
    pub fn sources(&self) -> SourceService {
        SourceService::new(self.handle.clone(), self.services.clone())
    }

    /// 音乐资料库服务（目录、搜索、歌单、补全、标签、离线缓存与统计）。
    pub fn library(&self) -> LibraryService {
        LibraryService::new(self.handle.clone(), self.services.clone())
    }

    /// 共享底层的资料库句柄（复用核心唯一的 SQLite 写线程，供嵌入式集成测试直接写入夹具）。
    #[doc(hidden)]
    pub fn library_handle(&self) -> Library {
        self.services.library.clone()
    }

    /// 播放引擎、队列、均衡器、电台与听歌上报服务。
    pub fn playback(&self) -> PlaybackService {
        PlaybackService::new(self.handle.clone(), self.services.clone())
    }

    /// 多端状态同步服务（共享基础设施层）。
    pub fn sync(&self) -> SyncService {
        SyncService::new(self.handle.clone(), self.services.clone())
    }

    /// 媒体投放（Chromecast / DLNA）与局域网遥控（Connect）服务（共享基础设施层）。
    pub fn cast(&self) -> CastService<'_> {
        CastService::new(self)
    }

    /// 插件管理、权限与插件能力服务（共享基础设施层）。
    pub fn plugin_service(&self) -> PluginService {
        PluginService::new(self.handle.clone(), self.services.clone())
    }

    /// 播客 / 有声内容领域服务。
    pub fn podcasts(&self) -> PodcastService<'_> {
        PodcastService::new(self)
    }
}

impl Drop for LekisCore {
    fn drop(&mut self) {
        self.services.hymt_server.stop_best_effort();
        let _ = self.services.engine.send(EngineCommand::Shutdown);
        // shutdown_background 在任何上下文里都可以安全调用（包括 async 上下文）。
        if let Some(rt) = self.runtime.take() {
            rt.shutdown_background();
        }
    }
}

#[cfg(test)]
mod core_tests;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::panic)]
mod regression_audit;
