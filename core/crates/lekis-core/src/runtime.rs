//! 核心运行时上下文与内部服务装配（共享基础设施 + 领域状态容器）。
//!
//! [`Services`] 持有所有子系统的共享句柄；对外能力按领域拆在 [`crate::services`] 中。

use crate::{
    alternate_source, cast, config, connect, enrich, events, events::EventBus, logs, lyrics_lookup,
    offline, platform::PlatformServices, plugins, podcast, radio, resolver, scrobble,
    selection::SourceHealth, settings, sidecars, stream_cache, CoreConfig,
};
use lekis_library::Library;
use lekis_playback::{CrossfadeControl, EngineCommand, EqControl, PlaybackEngine};
use lekis_scanner::{tags::LoftyTagReader, Scanner};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

pub(crate) struct Services {
    pub(crate) config: CoreConfig,
    pub(crate) device_id: DeviceId,
    pub(crate) library: Library,
    pub(crate) scanner: Scanner,
    pub(crate) engine: PlaybackEngine,
    pub(crate) alternate_preview: tokio::sync::Mutex<alternate_source::PreviewState>,
    pub(crate) events: EventBus,
    pub(crate) platform: PlatformServices,
    /// 音源可达性与网络环境（SRC-14）。
    pub(crate) health: Arc<SourceHealth>,
    /// 已经构造好的服务器客户端缓存（SRC-04~06）。
    pub(crate) servers: std::sync::Mutex<
        std::collections::HashMap<SourceId, Arc<dyn lekis_providers::MediaServer>>,
    >,
    /// HLC 时钟（SYN-01）。
    pub(crate) clock: std::sync::Mutex<lekis_sync::HlcClock>,
    /// 元数据补全流水线（ENR-01/03/06）。
    pub(crate) enrich: Arc<enrich::EnrichPipeline>,
    pub(crate) lyrics_lookup: lyrics_lookup::LyricsLookup,
    /// 已经打开的 VFS（播放引擎按 `source_id` 取回来分块读音频）。
    pub(crate) vfs: std::sync::Mutex<std::collections::HashMap<SourceId, Arc<dyn lekis_vfs::Vfs>>>,
    /// 选源器（持有服务器客户端缓存和 ReplayGain 模式）。
    pub(crate) resolver: Arc<resolver::Resolver>,
    /// 第三方听歌记录上报（DIS-07）。
    pub(crate) scrobble: Arc<scrobble::Scrobbler>,
    /// 网络电台（SRC-11）：Radio Browser 客户端和筛选缓存。
    pub(crate) radio: radio::RadioBrowser,
    /// 播客（SRC-12）：Apple 目录 + RSS 抓取。
    pub(crate) podcast: podcast::PodcastClient,
    /// 正在进行的离线下载（曲目 → 取消标记）。
    pub(crate) downloads:
        std::sync::Mutex<std::collections::HashMap<TrackId, Arc<std::sync::atomic::AtomicBool>>>,
    /// NAS / 远端流媒体自动播放缓存（OFF-03）。
    pub(crate) stream_cache: Arc<stream_cache::StreamCacheManager>,
    /// 本地插件管理（PLG-01~07）。
    pub(crate) plugins: Arc<plugins::PluginManager>,
    /// 10 段均衡器参数（PLY-04）；和播放引擎共享，设置后立即生效。
    pub(crate) eq: Arc<EqControl>,
    /// 交叉淡入淡出控制（PLY-02）；和播放引擎共享，设置后下一首切歌立即生效。
    pub(crate) crossfade: Arc<CrossfadeControl>,
    /// 「在其他设备上播放」/ 遥控（CST-01~06）。
    pub(crate) connect: connect::ConnectHub,
    /// 媒体投放：Chromecast 与 DLNA 音箱/功放。
    pub(crate) cast: cast::CastHub,
}

impl Services {
    pub(crate) fn vfs_get(&self, source_id: SourceId) -> Option<Arc<dyn lekis_vfs::Vfs>> {
        self.vfs.lock().ok()?.get(&source_id).cloned()
    }

    pub(crate) fn vfs_put(&self, source_id: SourceId, vfs: Arc<dyn lekis_vfs::Vfs>) {
        if let Ok(mut map) = self.vfs.lock() {
            map.insert(source_id, vfs);
        }
    }

    /// 按源配置打开 VFS；密码按 `credential_ref` 从平台钥匙串读（没有引用时退回地址里的密码）。
    pub(crate) fn open_vfs(&self, source: &SourceConfig) -> Result<Arc<dyn lekis_vfs::Vfs>> {
        let password = source
            .credential_ref
            .as_deref()
            .filter(|r| !r.is_empty())
            .and_then(|r| self.platform.credentials.get(r));
        lekis_vfs::open(source, password)
    }

    /// 源配置或凭据变了：丢掉所有按旧配置构造的客户端，下次用到时重建。
    pub(crate) fn forget_source(&self, source_id: SourceId) {
        if let Ok(mut map) = self.vfs.lock() {
            map.remove(&source_id);
        }
        if let Ok(mut map) = self.servers.lock() {
            map.remove(&source_id);
        }
        self.resolver.forget(source_id);
    }

    /// 文件系统源：预先登记 VFS（不发网络请求），这样重启后不扫描也能直接播放。
    pub(crate) fn register_vfs(&self, source: &SourceConfig) {
        let Some(id) = source.id else { return };
        if !source.kind.is_filesystem() || !source.enabled {
            return;
        }
        match self.open_vfs(source) {
            Ok(vfs) => self.vfs_put(id, vfs),
            Err(e) => {
                tracing::debug!(target: "core", %id, code = %e.code.as_str(), "cannot pre-open source")
            }
        }
    }

    /// 让一个设置项立即生效（启动时和每次 `set_setting` 后调用）。
    pub(crate) fn apply_setting(&self, key: &str, value: Option<&str>) {
        match key {
            settings::GAPLESS => {
                let enabled = value.map(|v| v.trim() != "false").unwrap_or(true);
                let _ = self.engine.send(EngineCommand::SetGapless(enabled));
            }
            settings::REPLAYGAIN => self
                .resolver
                .set_replaygain_mode(resolver::ReplayGainMode::from_setting(value)),
            settings::EQ_ENABLED => {
                let mut current = self.eq.settings();
                current.enabled = value
                    .map(|value| value.trim() != "false" && value.trim() != "0")
                    .unwrap_or(false);
                self.eq.set(current);
            }
            settings::EQ_PREAMP => {
                let mut current = self.eq.settings();
                current.preamp_db = value
                    .and_then(|value| value.trim().parse::<f32>().ok())
                    .unwrap_or(0.0);
                self.eq.set(current);
            }
            settings::EQ_BANDS => {
                let mut current = self.eq.settings();
                if let Some(bands) = value.and_then(|value| {
                    serde_json::from_str::<Vec<f32>>(value)
                        .ok()
                        .map(|bands| lekis_playback::EqSettings::new(true, 0.0, &bands))
                }) {
                    current.bands_db = bands.bands_db;
                }
                self.eq.set(current);
            }
            settings::EQ_PRESET => {}
            settings::CROSSFADE_MS => {
                let ms = value
                    .and_then(|v| v.trim().parse::<u32>().ok())
                    .unwrap_or(0)
                    .min(lekis_playback::MAX_CROSSFADE_MS);
                self.crossfade.set_duration_ms(ms);
                let _ = self.engine.send(EngineCommand::SetCrossfade {
                    duration_ms: ms,
                    smart_silence: self.crossfade.smart_silence(),
                });
            }
            settings::CROSSFADE_SMART_SILENCE => {
                let enabled = value
                    .map(|v| v.trim() != "false" && v.trim() != "0")
                    .unwrap_or(true);
                self.crossfade.set_smart_silence(enabled);
                let _ = self.engine.send(EngineCommand::SetCrossfade {
                    duration_ms: self.crossfade.duration_ms(),
                    smart_silence: enabled,
                });
            }
            settings::STREAM_CACHE_LIMIT_MB => {
                let mb = value
                    .and_then(|v| v.trim().parse::<u64>().ok())
                    .unwrap_or(stream_cache::DEFAULT_STREAM_CACHE_LIMIT_MB);
                self.stream_cache.set_limit_mb(mb);
            }
            _ => {}
        }
    }

    /// 记录一次后台扫描失败：持久化到音源上，并推 `ScanFailed` 事件。
    pub(crate) async fn scan_failed(&self, source_id: SourceId, error: &LekisError) {
        tracing::warn!(target: "core", %source_id, error = %error, "scan failed");
        if let Err(e) = self.library.mark_scan_failed(source_id, error).await {
            tracing::warn!(target: "core", %source_id, error = %e, "cannot persist scan failure");
        }
        self.events.emit(CoreEvent::ScanFailed {
            source_id,
            code: error.code,
            detail: error.message.clone(),
        });
        self.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Sources,
        });
    }
}

impl Services {
    pub(crate) fn emit_library_changed(&self) {
        self.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
    }
}

/// 在核心 tokio 运行时上执行异步任务并等待结果。
pub(crate) async fn run_on<F, T>(handle: &Handle, fut: F) -> Result<T>
where
    F: Future<Output = Result<T>> + Send + 'static,
    T: Send + 'static,
{
    handle
        .spawn(fut)
        .await
        .map_err(|e| LekisError::internal(format!("core task failed: {e}")))?
}

/// 把一条 `SyncOp` 序列化成写进 outbox 的 JSON 文本。
pub(crate) fn op_json(op: &lekis_sync::SyncOp) -> Result<String> {
    serde_json::to_string(op).map_err(|e| LekisError::internal(format!("serialize sync op: {e}")))
}

pub(crate) fn build_services(
    config: CoreConfig,
    platform: PlatformServices,
    handle: &Handle,
) -> Result<Arc<Services>> {
    logs::init();
    std::fs::create_dir_all(&config.data_dir)?;
    std::fs::create_dir_all(&config.cache_dir)?;
    // SFTP 首次连接学到的主机密钥记在这里（TOFU），之后必须一致。
    lekis_vfs::sftp::set_known_hosts_path(config.data_dir.join("ssh_known_hosts"));
    let device_id = config::load_or_create_device_id(&config.data_dir)?;
    tracing::info!(target: "core", %device_id, platform = ?config.platform, "starting lekis core");

    let library = Library::open(&config.data_dir.join("library.sqlite"))?;
    let scanner = Scanner::new(library.clone(), Arc::new(LoftyTagReader));
    let events = EventBus::default();
    let health = Arc::new(SourceHealth::new());
    let clock = std::sync::Mutex::new(lekis_sync::HlcClock::new(device_id.0.clone()));
    let enrich = Arc::new(enrich::EnrichPipeline::new(&config));

    // 播放引擎和后台任务都要在运行时上下文里创建。
    let _guard = handle.enter();
    let (resolve_tx, resolve_rx) = tokio::sync::mpsc::channel(16);
    let eq = Arc::new(EqControl::default());
    let crossfade = Arc::new(CrossfadeControl::default());
    let engine = PlaybackEngine::spawn_with_controls(resolve_tx, eq.clone(), crossfade.clone());
    plugins::PluginManager::recover_interrupted_installs(&config.data_dir)?;
    let plugins = Arc::new(
        plugins::PluginManager::new(&config.data_dir, library.clone())
            .with_artwork_cache(&config.cache_dir)
            .with_artwork_events(events.clone()),
    );
    let stream_cache = Arc::new(stream_cache::StreamCacheManager::new(
        library.clone(),
        &config.cache_dir,
    ));
    let resolver = Arc::new(
        resolver::Resolver::new(
            library.clone(),
            health.clone(),
            platform.credentials.clone(),
        )
        .with_plugins(plugins.clone())
        .with_stream_cache(stream_cache.clone()),
    );
    handle.spawn(resolver.clone().run(resolve_rx));
    handle.spawn(events::forward_playback(engine.subscribe(), events.clone()));
    let scrobbler = Arc::new(scrobble::Scrobbler::new(
        library.clone(),
        platform.credentials.clone(),
        &config.data_dir,
    ));
    let radio = radio::RadioBrowser::new()?;
    let podcast = podcast::PodcastClient::new()?;
    let connect = connect::ConnectHub::new(&config.data_dir, platform.credentials.clone());
    let cast = cast::CastHub::new();

    let services = Arc::new(Services {
        config,
        device_id,
        library,
        scanner,
        engine,
        alternate_preview: Default::default(),
        events,
        platform,
        health,
        servers: std::sync::Mutex::new(std::collections::HashMap::new()),
        clock,
        enrich,
        lyrics_lookup: lyrics_lookup::LyricsLookup::default(),
        vfs: std::sync::Mutex::new(std::collections::HashMap::new()),
        resolver,
        scrobble: scrobbler,
        radio,
        podcast,
        downloads: std::sync::Mutex::new(std::collections::HashMap::new()),
        stream_cache,
        plugins,
        eq,
        crossfade,
        connect,
        cast,
    });

    // 启动时：让播放相关设置生效，并给文件系统源预先登记 VFS（不发网络请求）。
    {
        let s = services.clone();
        handle.spawn(async move {
            for key in [
                settings::GAPLESS,
                settings::REPLAYGAIN,
                settings::EQ_BANDS,
                settings::EQ_PREAMP,
                settings::EQ_ENABLED,
                settings::CROSSFADE_SMART_SILENCE,
                settings::CROSSFADE_MS,
                settings::STREAM_CACHE_LIMIT_MB,
            ] {
                let value = s.library.get_setting(key).await.ok().flatten();
                s.apply_setting(key, value.as_deref());
            }
            // 上报设置 / 凭据 / 待补报队列在后台读入，不阻塞启动。
            s.scrobble.load().await;
            match s.library.list_sources().await {
                Ok(sources) => sources.iter().for_each(|src| s.register_vfs(src)),
                Err(e) => {
                    tracing::warn!(target: "core", error = %e, "cannot list sources at startup")
                }
            }
            // OFF-04：上次进程中断留下的 downloading 行改回 queued；不自动继续。
            offline::recover(s.clone()).await;
            // 旧版本只把封面 / 歌词放在缓存里；新版本第一次启动时后台写回源目录。
            if let Err(error) = sidecars::backfill_if_needed(&s).await {
                tracing::debug!(
                    target: "core::sidecars",
                    code = %error.code.as_str(),
                    "sidecar backfill skipped"
                );
            }
        });
    }

    // DIS-07：播放监听 + 后台补报。都只读快照 / 队列，不阻塞播放。
    handle.spawn(services.scrobble.clone().run_worker());
    handle.spawn(scrobble::track_playback(
        services.engine.subscribe(),
        services.scrobble.clone(),
        services.library.clone(),
    ));

    // 播放引擎要按 Range 读音频文件，但「哪个 source_id 对应哪个 Vfs」只有 core 知道。
    // 用弱引用注册一个回调，避免 Services ↔ 注册表之间形成引用环（drop 时不泄漏）。
    let weak = Arc::downgrade(&services);
    lekis_playback::vfs_access::install_resolver(Box::new(move |source_id| {
        weak.upgrade()?.vfs_get(source_id)
    }));

    Ok(services)
}
