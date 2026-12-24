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
    /// 批量元数据补全取消标记。
    pub(crate) enrich_cancel: Arc<std::sync::atomic::AtomicBool>,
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
    /// 正在进行的音源扫描（音源 → 取消标记）。
    pub(crate) scan_cancels:
        std::sync::Mutex<std::collections::HashMap<SourceId, Arc<std::sync::atomic::AtomicBool>>>,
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
    /// 本地文件夹实时监听句柄（LIB-04）：音源更新 / 删除时自动停止。
    pub(crate) watchers: std::sync::Mutex<
        std::collections::HashMap<
            SourceId,
            (lekis_vfs::LocalFolderWatcher, tokio::task::JoinHandle<()>),
        >,
    >,
    /// 精细网络与电量环境状态（SRC-14）。
    pub(crate) network_env: std::sync::RwLock<crate::platform::NetworkEnvironment>,
    /// 计费网络 / 低电量下是否暂停后台缓存与重型任务（`network.pause_on_metered`，默认开）。
    pub(crate) pause_on_metered: std::sync::atomic::AtomicBool,
    /// 本地离线 `HY-MT 1.8B` `llama-server` 进程管理器（阶段 C1）。
    pub(crate) hymt_server: Arc<lekis_enrich::HyMtServerManager>,
    /// 正在进行的 `HY-MT` 模型下载进度表。
    pub(crate) hymt_downloads: Arc<
        tokio::sync::Mutex<
            std::collections::BTreeMap<String, crate::lyrics_translation::HyMtDownloadProgress>,
        >,
    >,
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

    /// 源配置或凭据变了：丢掉所有按旧配置构造的客户端与文件监听，下次用到时重建。
    pub(crate) fn forget_source(&self, source_id: SourceId) {
        if let Ok(mut map) = self.scan_cancels.lock() {
            if let Some(flag) = map.remove(&source_id) {
                flag.store(true, std::sync::atomic::Ordering::Relaxed);
            }
        }
        if let Ok(mut map) = self.watchers.lock() {
            if let Some((_guard, task)) = map.remove(&source_id) {
                task.abort();
            }
        }
        if let Ok(mut map) = self.vfs.lock() {
            map.remove(&source_id);
        }
        // 同步清除静态注册的 VFS 句柄，防止更新凭据或删除源后播放侧继续读到旧连接。
        lekis_playback::vfs_access::uninstall(source_id);
        if let Ok(mut map) = self.servers.lock() {
            map.remove(&source_id);
        }
        self.resolver.forget(source_id);
    }

    /// 按最新网络环境与 `pause_on_metered` 偏好同步后台缓存节流状态。
    pub(crate) fn refresh_background_throttle(&self) {
        let pause_on_metered = self
            .pause_on_metered
            .load(std::sync::atomic::Ordering::Acquire);
        let throttled = self
            .network_env
            .read()
            .map(|env| env.should_throttle_background(pause_on_metered))
            .unwrap_or(false);
        self.resolver.set_background_throttled(throttled);
    }

    /// 文件系统源：预先登记 VFS（不发网络请求），并为本地源启动实时文件监听（LIB-04）。
    pub(crate) fn register_vfs(&self, source: &SourceConfig) {
        let Some(id) = source.id else { return };
        if !source.kind.is_filesystem() || !source.enabled {
            return;
        }
        match self.open_vfs(source) {
            Ok(vfs) => {
                self.vfs_put(id, vfs.clone());
                if source.kind == SourceKind::Local {
                    self.start_local_watcher(id, source, vfs);
                }
            }
            Err(e) => {
                tracing::debug!(target: "core", %id, code = %e.code.as_str(), "cannot pre-open source")
            }
        }
    }

    /// LIB-04：启动本地文件夹防抖监听，音频文件增删改后自动执行增量扫描。
    fn start_local_watcher(
        &self,
        source_id: SourceId,
        source: &SourceConfig,
        vfs: Arc<dyn lekis_vfs::Vfs>,
    ) {
        let Ok(local) = lekis_vfs::LocalVfs::new(&source.root_path) else {
            return;
        };
        let Ok((guard, mut rx)) = local.watch() else {
            return;
        };
        let events = self.events.clone();
        let library = self.library.clone();
        let scanner = Scanner::new(library.clone(), Arc::new(LoftyTagReader));
        let handle = match Handle::try_current() {
            Ok(h) => h,
            Err(_) => return,
        };
        let task = handle.spawn(async move {
            let debounce = std::time::Duration::from_millis(1_500);
            while let Some(_first) = rx.recv().await {
                // 防抖：把批量拷入专辑产生的连续事件合并成一次增量扫描。
                let deadline = tokio::time::Instant::now() + debounce;
                loop {
                    let remain = deadline.saturating_duration_since(tokio::time::Instant::now());
                    if remain.is_zero() {
                        break;
                    }
                    match tokio::time::timeout(remain, rx.recv()).await {
                        Ok(Some(_)) => continue,
                        Ok(None) => return,
                        Err(_) => break,
                    }
                }
                let previous = match library.source_file_index(source_id).await {
                    Ok(rows) if !rows.is_empty() => {
                        let mut prev = lekis_scanner::PreviousScan::new();
                        for (path, size, mtime_ms) in rows {
                            prev.insert_file(path, size, mtime_ms);
                        }
                        Some(prev)
                    }
                    _ => None,
                };
                let emit_ev = events.clone();
                match scanner
                    .scan_incremental(
                        source_id,
                        vfs.clone(),
                        Arc::new(move |ev| emit_ev.emit(ev)),
                        previous.as_ref(),
                    )
                    .await
                {
                    Ok(stats) if stats.added > 0 || stats.updated > 0 || stats.removed > 0 => {
                        let _ = library.mark_scanned(source_id).await;
                        events.emit(CoreEvent::ScanFinished {
                            source_id,
                            added: stats.added,
                            updated: stats.updated,
                            removed: stats.removed,
                        });
                        events.emit(CoreEvent::LibraryChanged {
                            scope: LibraryScope::Catalog,
                        });
                        tracing::info!(
                            target: "core::watch",
                            %source_id,
                            added = stats.added,
                            updated = stats.updated,
                            removed = stats.removed,
                            "local watcher incremental scan completed"
                        );
                    }
                    Ok(_) => {}
                    Err(e) => {
                        tracing::debug!(
                            target: "core::watch",
                            %source_id,
                            error = %e,
                            "local watcher incremental scan failed"
                        );
                    }
                }
            }
        });
        if let Ok(mut map) = self.watchers.lock() {
            if let Some((_old_guard, old_task)) = map.insert(source_id, (guard, task)) {
                old_task.abort();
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
            settings::PLAYBACK_SPEED => {
                let speed = value
                    .and_then(|v| v.trim().parse::<f32>().ok())
                    .unwrap_or(1.0);
                let skip = self.engine.snapshot().skip_silence;
                let _ = self.engine.send(EngineCommand::SetTempo {
                    speed,
                    skip_silence: skip,
                });
            }
            settings::SKIP_SILENCE => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                let speed = self.engine.snapshot().playback_speed;
                let _ = self.engine.send(EngineCommand::SetTempo {
                    speed,
                    skip_silence: enabled,
                });
            }
            settings::HOME_SSIDS => {
                if let Ok(env) = self.network_env.read() {
                    let away = crate::platform::evaluate_network_away(&env, value);
                    self.health.set_network(if away {
                        crate::selection::NetworkContext::Away
                    } else {
                        crate::selection::NetworkContext::Home
                    });
                }
            }
            settings::MOBILE_STREAM_QUALITY => self.resolver.set_mobile_stream_quality(
                crate::selection::MobileStreamQuality::from_setting(value),
            ),
            settings::PAUSE_ON_METERED => {
                let enabled = value
                    .map(|v| v.trim() != "false" && v.trim() != "0")
                    .unwrap_or(true);
                self.pause_on_metered
                    .store(enabled, std::sync::atomic::Ordering::Release);
                self.refresh_background_throttle();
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
    let enrich = Arc::new(enrich::EnrichPipeline::new_with_credentials(
        &config,
        platform.credentials.clone(),
    ));

    // 播放引擎和后台任务都要在运行时上下文里创建。
    let _guard = handle.enter();
    let (resolve_tx, resolve_rx) = tokio::sync::mpsc::channel(16);
    let eq = Arc::new(EqControl::default());
    let crossfade = Arc::new(CrossfadeControl::default());
    let connect = connect::ConnectHub::new(&config.data_dir, platform.credentials.clone());
    let engine = PlaybackEngine::spawn_with_controls_and_tap(
        resolve_tx,
        eq.clone(),
        crossfade.clone(),
        Some(connect.spatial_tap()),
    );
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
        enrich_cancel: Arc::new(std::sync::atomic::AtomicBool::new(false)),
        lyrics_lookup: lyrics_lookup::LyricsLookup::default(),
        vfs: std::sync::Mutex::new(std::collections::HashMap::new()),
        resolver,
        scrobble: scrobbler,
        radio,
        podcast,
        downloads: std::sync::Mutex::new(std::collections::HashMap::new()),
        scan_cancels: std::sync::Mutex::new(std::collections::HashMap::new()),
        stream_cache,
        plugins,
        eq,
        crossfade,
        connect,
        cast,
        watchers: std::sync::Mutex::new(std::collections::HashMap::new()),
        network_env: std::sync::RwLock::new(crate::platform::NetworkEnvironment::default()),
        pause_on_metered: std::sync::atomic::AtomicBool::new(true),
        hymt_server: Arc::new(lekis_enrich::HyMtServerManager::new()),
        hymt_downloads: Arc::default(),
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
                settings::PLAYBACK_SPEED,
                settings::SKIP_SILENCE,
                settings::HOME_SSIDS,
                settings::MOBILE_STREAM_QUALITY,
                settings::PAUSE_ON_METERED,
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
    // 队列播完自动漫游续播（`playback.auto_continue = true` 时生效）。
    handle.spawn(auto_continue_watcher(services.clone()));
    // 快速入库曲目（时长为 0 的文件名兜底行）在首次起播时后台按需补读真实标签。
    handle.spawn(lazy_tag_hydrator(services.clone()));

    // 播放引擎要按 Range 读音频文件，但「哪个 source_id 对应哪个 Vfs」只有 core 知道。
    // 用弱引用注册一个回调，避免 Services ↔ 注册表之间形成引用环（drop 时不泄漏）。
    let weak = Arc::downgrade(&services);
    lekis_playback::vfs_access::install_resolver(Box::new(move |source_id| {
        weak.upgrade()?.vfs_get(source_id)
    }));

    Ok(services)
}

/// 当队列在 `RepeatMode::Off` 下自然播完，且用户开启了 `playback.auto_continue` 时，
/// 从本地/NAS 曲库自动挑选最多 12 首相关或未听过的曲目接续播放。
async fn auto_continue_watcher(services: Arc<Services>) {
    let mut rx = services.engine.subscribe();
    let mut last_state = rx.borrow().state;
    let mut last_track: Option<TrackId> = rx.borrow().track_id;

    while rx.changed().await.is_ok() {
        let snap = rx.borrow().clone();
        let transitioned_to_ended =
            last_state == PlaybackState::Playing && snap.state == PlaybackState::Ended;
        let prev_track = last_track;
        last_state = snap.state;
        if snap.track_id.is_some() {
            last_track = snap.track_id;
        }

        if !transitioned_to_ended || snap.repeat != RepeatMode::Off {
            continue;
        }
        let enabled = services
            .library
            .get_setting(settings::AUTO_CONTINUE)
            .await
            .ok()
            .flatten()
            .map(|v| v.trim() == "true" || v.trim() == "1")
            .unwrap_or(false);
        if !enabled {
            continue;
        }
        // 只对音乐曲库漫游，跳过播客单集/电台
        if let Some(tid) = prev_track {
            if PodcastEpisodeId::from_track_id(tid).is_some()
                || RadioStationId::from_track_id(tid).is_some()
            {
                continue;
            }
        }
        let existing: std::collections::HashSet<TrackId> = snap.queue.iter().copied().collect();
        let candidates = services
            .library
            .list_track_rows(TrackQuery {
                sort: TrackSort::RecentlyAdded,
                offset: 0,
                limit: 120,
            })
            .await
            .unwrap_or_default();
        let mut next_tracks: Vec<TrackId> = candidates
            .into_iter()
            .map(|t| t.id)
            .filter(|id| !existing.contains(id))
            .take(12)
            .collect();
        if next_tracks.is_empty() {
            continue;
        }
        // 简单打散避免每次漫游都完全相同
        let seed = (now_ms() as usize) % next_tracks.len();
        next_tracks.rotate_left(seed);
        if services
            .engine
            .send(EngineCommand::SetQueue {
                tracks: next_tracks,
                start: 0,
            })
            .is_ok()
        {
            tracing::info!(target: "core::auto_continue", "appended roaming radio tracks");
        }
    }
}

/// 当用户播放一首通过「快速入库」模式入库的远端曲目（`duration_ms == 0`）时，
/// 在后台只为这一首歌发一次头尾 Range 读取补全真实标签与音质徽章，不阻塞起播。
async fn lazy_tag_hydrator(services: Arc<Services>) {
    let mut rx = services.engine.subscribe();
    let mut attempted: std::collections::HashSet<TrackId> = std::collections::HashSet::new();
    let mut last_track: Option<TrackId> = None;

    while rx.changed().await.is_ok() {
        let track_id = rx.borrow().track_id;
        let Some(track_id) = track_id else {
            continue;
        };
        if last_track == Some(track_id) {
            continue;
        }
        last_track = Some(track_id);
        if RadioStationId::from_track_id(track_id).is_some()
            || PodcastEpisodeId::from_track_id(track_id).is_some()
            || ConnectMediaId::from_track_id(track_id).is_some()
        {
            continue;
        }
        if attempted.len() > 4096 {
            attempted.clear();
        }
        if !attempted.insert(track_id) {
            continue;
        }
        let s = services.clone();
        tokio::spawn(async move {
            let Ok(track) = s.library.get_track(track_id).await else {
                return;
            };
            if track.duration_ms > 0 {
                return;
            }
            let Ok(files) = s.library.track_files(track_id).await else {
                return;
            };
            let Some(file) = files
                .into_iter()
                .find(|f| f.source_kind.is_filesystem() && !f.path.is_empty())
            else {
                return;
            };
            let Some(vfs_path) = lekis_vfs::VfsPath::parse(&file.path) else {
                return;
            };
            let vfs = match s.vfs_get(file.source_id) {
                Some(v) => v,
                None => match s.library.get_source(file.source_id).await {
                    Ok(src) => match s.open_vfs(&src) {
                        Ok(v) => {
                            s.vfs_put(file.source_id, v.clone());
                            v
                        }
                        Err(_) => return,
                    },
                    Err(_) => return,
                },
            };
            let size = match vfs.stat(&vfs_path).await {
                Ok(meta) if meta.size > 0 => meta.size,
                _ => return,
            };
            match s
                .scanner
                .read_file_tags(vfs.as_ref(), &vfs_path, size)
                .await
            {
                Ok(tags) if tags.duration_ms > 0 => {
                    if s.library
                        .hydrate_track_tags_in_place(track_id, file.source_id, file.path, tags)
                        .await
                        .unwrap_or(false)
                    {
                        s.emit_library_changed();
                    }
                }
                _ => {}
            }
        });
    }
}
