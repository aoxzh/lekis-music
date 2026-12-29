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

/// 一次活跃扫描的取消句柄：原子标记 + 即时异步唤醒通知。
#[derive(Debug, Default)]
pub(crate) struct ScanCancelHandle {
    pub(crate) flag: Arc<std::sync::atomic::AtomicBool>,
    pub(crate) notify: Arc<tokio::sync::Notify>,
}

impl ScanCancelHandle {
    pub(crate) fn new() -> Arc<Self> {
        Arc::new(Self {
            flag: Arc::new(std::sync::atomic::AtomicBool::new(false)),
            notify: Arc::new(tokio::sync::Notify::new()),
        })
    }

    /// 置取消位并立即唤醒所有挂起在 VFS / 网络 IO 上的等待者。
    pub(crate) fn cancel(&self) {
        self.flag.store(true, std::sync::atomic::Ordering::Release);
        self.notify.notify_waiters();
    }

    pub(crate) fn is_cancelled(&self) -> bool {
        self.flag.load(std::sync::atomic::Ordering::Acquire)
    }
}

pub(crate) type ScanCancelMap =
    Arc<std::sync::Mutex<std::collections::HashMap<SourceId, Arc<ScanCancelHandle>>>>;

/// 活跃扫描的 RAII 守卫：
/// - 任何退出路径（正常完成、用户取消、IO 失败、任务 panic/abort）都会在 Drop 时清理 `scan_cancels`；
/// - 保证终态事件（`ScanFinished` / `ScanFailed`）严格在扫后封面与侧车回填完成后至多发出一次；
/// - 若已被同 `source_id` 的新扫描接管，旧扫描静默退出，绝不误发终态事件覆盖新扫描进度。
pub(crate) struct ScanGuard {
    cancels: ScanCancelMap,
    events: EventBus,
    source_id: SourceId,
    handle: Arc<ScanCancelHandle>,
    terminal_emitted: bool,
}

impl ScanGuard {
    /// 登记一次新的主动扫描；若同 `source_id` 已有活跃扫描则先取消旧句柄再接管槽位。
    pub(crate) fn register_replacing(
        cancels: ScanCancelMap,
        events: EventBus,
        source_id: SourceId,
    ) -> Self {
        let handle = ScanCancelHandle::new();
        if let Ok(mut map) = cancels.lock() {
            if let Some(prev) = map.insert(source_id, handle.clone()) {
                prev.cancel();
            }
        }
        Self {
            cancels,
            events,
            source_id,
            handle,
            terminal_emitted: false,
        }
    }

    /// 尝试为后台监听扫描认领槽位；若该音源已有活跃扫描进行中返回 `None`。
    pub(crate) fn try_claim_if_idle(
        cancels: ScanCancelMap,
        events: EventBus,
        source_id: SourceId,
    ) -> Option<Self> {
        let handle = try_claim_watcher_scan(&cancels, source_id)?;
        Some(Self {
            cancels,
            events,
            source_id,
            handle,
            terminal_emitted: false,
        })
    }

    pub(crate) fn handle(&self) -> &Arc<ScanCancelHandle> {
        &self.handle
    }

    pub(crate) fn cancel_flag(&self) -> Arc<std::sync::atomic::AtomicBool> {
        self.handle.flag.clone()
    }

    pub(crate) fn cancel_notify(&self) -> Arc<tokio::sync::Notify> {
        self.handle.notify.clone()
    }

    pub(crate) fn is_cancelled(&self) -> bool {
        self.handle.is_cancelled()
    }

    fn release_if_owner(&self) -> bool {
        release_watcher_scan(&self.cancels, self.source_id, &self.handle)
    }

    /// 释放槽位并发送终态 `ScanFinished`（仅当本任务仍是该音源的当前扫描所有者）。
    pub(crate) fn finish(&mut self, added: u64, updated: u64, removed: u64) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            self.events.emit(CoreEvent::ScanFinished {
                source_id: self.source_id,
                added,
                updated,
                removed,
            });
        }
    }

    /// 释放槽位并发送终态 `ScanFailed(Cancelled)`（若已被新扫描接管则静默跳过）。
    pub(crate) fn cancel_finished(&mut self, detail: String, emit_catalog_changed: bool) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            self.events.emit(CoreEvent::ScanFailed {
                source_id: self.source_id,
                code: ErrorCode::Cancelled,
                detail,
            });
            if emit_catalog_changed {
                self.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
            }
        }
    }

    /// 释放槽位、持久化错误并发送终态 `ScanFailed`。
    pub(crate) async fn fail(&mut self, services: &Services, error: &LekisError) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            services.scan_failed(self.source_id, error).await;
        }
    }

    /// 释放槽位并仅推送 `ScanFailed` 事件（用于不覆写持久化错误字段的后台监听扫描）。
    pub(crate) fn fail_event_only(&mut self, code: ErrorCode, detail: String) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            self.events.emit(CoreEvent::ScanFailed {
                source_id: self.source_id,
                code,
                detail,
            });
        }
    }
}

impl Drop for ScanGuard {
    fn drop(&mut self) {
        let was_owner = self.release_if_owner();
        if was_owner && !self.terminal_emitted {
            let (code, detail) = if self.handle.is_cancelled() {
                (ErrorCode::Cancelled, "scan cancelled".to_string())
            } else {
                (
                    ErrorCode::Internal,
                    "scan task aborted unexpectedly".to_string(),
                )
            };
            self.events.emit(CoreEvent::ScanFailed {
                source_id: self.source_id,
                code,
                detail,
            });
        }
    }
}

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
    /// 正在进行的音源扫描（音源 → 取消句柄）。
    pub(crate) scan_cancels: ScanCancelMap,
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
    /// 已下发的播放倍速（`f32::to_bits`），避免 `apply_setting` 读到异步 `engine.snapshot()` 的旧值。
    pub(crate) playback_speed_bits: std::sync::atomic::AtomicU32,
    /// 已下发的跳过静音开关，与 `playback_speed_bits` 配套避免互相覆盖。
    pub(crate) skip_silence: std::sync::atomic::AtomicBool,
    /// 已下发的 BS2B 耳机交叉馈送开关与预设名。
    pub(crate) crossfeed_enabled: std::sync::atomic::AtomicBool,
    pub(crate) crossfeed_preset: std::sync::Mutex<String>,
    /// Autoplay / 无限电台（`∞`）开关（`playback.autoplay_enabled`，默认关）。
    pub(crate) autoplay_enabled: std::sync::atomic::AtomicBool,
    /// Autoplay 开关打开时立即唤醒后台监听任务检查当前队尾。
    pub(crate) autoplay_notify: Arc<tokio::sync::Notify>,
    /// 外部调用方已显式更新过 EQ（避免后台启动恢复任务晚到时覆盖刚设置的设备 EQ）。
    pub(crate) eq_overridden: std::sync::atomic::AtomicBool,
    /// 本地离线 `HY-MT 1.8B` `llama-server` 进程管理器（阶段 C1）。
    pub(crate) hymt_server: Arc<lekis_enrich::HyMtServerManager>,
    /// 正在进行的 `HY-MT` 模型下载进度表。
    pub(crate) hymt_downloads: Arc<
        tokio::sync::Mutex<
            std::collections::BTreeMap<String, crate::lyrics_translation::HyMtDownloadProgress>,
        >,
    >,
    /// 指向自身的弱引用，便于本地目录监听等 `&self` 路径在需要时升级为 `Arc<Services>` 调用侧车回填。
    pub(crate) self_weak: std::sync::OnceLock<std::sync::Weak<Services>>,
    /// 单调递增的智能随机提示请求代数，用于淘汰过期的异步 SQLite 查询。
    pub(crate) smart_shuffle_gen: std::sync::atomic::AtomicU64,
    /// 启动期核心播放设置（ReplayGain / DoP / Gapless / Crossfade / 倍速 / EQ）就绪信号。
    pub(crate) playback_settings_ready: tokio::sync::watch::Receiver<bool>,
}

impl Services {
    /// 等待启动期核心播放设置加载并应用完成（若已就绪则零等待直接返回）。
    pub(crate) async fn wait_playback_settings_ready(&self) {
        let mut rx = self.playback_settings_ready.clone();
        if *rx.borrow() {
            return;
        }
        let _ = rx.wait_for(|&ready| ready).await;
    }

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
        let cancelled_active = if let Ok(mut map) = self.scan_cancels.lock() {
            if let Some(handle) = map.remove(&source_id) {
                handle.cancel();
                true
            } else {
                false
            }
        } else {
            false
        };
        if cancelled_active {
            self.events.emit(CoreEvent::ScanFailed {
                source_id,
                code: ErrorCode::Cancelled,
                detail: "source updated or removed".to_string(),
            });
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
                if source.kind == SourceKind::Local
                    && crate::source_browse::scan_mode(source)
                        != crate::source_browse::SourceScanMode::Manual
                {
                    self.start_local_watcher(id, source, vfs);
                }
            }
            Err(e) => {
                tracing::debug!(target: "core", %id, code = %e.code.as_str(), "cannot pre-open source")
            }
        }
    }

    /// LIB-04：启动本地文件夹防抖监听，音频文件增删改后自动执行增量扫描。
    ///
    /// - **尾部防抖重置**：每收到新的文件系统事件即重置 1.5s 计时器，避免大专辑拷贝中途触发多次扫描；
    /// - **扫描去重与取消联动**：与 `scan_cancels` 协调，若同 `source_id` 已有活跃扫描则延迟等待，
    ///   不并发启动重复扫描，同时注册自己的取消句柄以响应 `cancel_scan` / `forget_source`；
    /// - **目录 mtime 剪枝**：缓存已知目录的 mtime 并仅剔除受本次事件影响的脏目录链，
    ///   把完整 `prev.dirs` 传给 `scan_with_options`，未变更的子目录整棵子树直接跳过。
    fn start_local_watcher(
        &self,
        source_id: SourceId,
        source: &SourceConfig,
        vfs: Arc<dyn lekis_vfs::Vfs>,
    ) {
        let volume_id = source.options.get("volume_id").map(String::as_str);
        let stored_mount = source
            .options
            .get("volume_mount_point")
            .map(std::path::Path::new);
        let Some(configured_root) = source.effective_local_root() else {
            return;
        };
        let Ok(local) =
            lekis_vfs::LocalVfs::open_or_relink(configured_root, volume_id, stored_mount)
        else {
            return;
        };
        let root_path = local.root().to_path_buf();
        let Ok((guard, mut rx)) = local.watch() else {
            return;
        };
        let events = self.events.clone();
        let library = self.library.clone();
        let scan_cancels = self.scan_cancels.clone();
        let services_weak = self.self_weak.get().cloned();
        let scanner = Scanner::new(library.clone(), Arc::new(LoftyTagReader));
        let handle = match Handle::try_current() {
            Ok(h) => h,
            Err(_) => return,
        };
        let task = handle.spawn(async move {
            let debounce = std::time::Duration::from_millis(1_500);
            // 预先收集一次目录 mtime 快照（仅针对已入库文件的父目录及根目录）。
            let mut cached_dirs: std::collections::HashMap<String, i64> =
                seed_cached_dir_mtimes(&library, source_id, vfs.as_ref()).await;

            while let Some(first_paths) = rx.recv().await {
                let mut dirty_dirs = std::collections::HashSet::new();
                record_dirty_dirs(&root_path, &first_paths, &mut dirty_dirs);

                // 尾部防抖：每次有新文件事件到来都把截止时间重置为 now + 1.5s，
                // 避免批量拷入专辑的中途触发多次增量扫描。
                let mut deadline = tokio::time::Instant::now() + debounce;
                loop {
                    let remain = deadline.saturating_duration_since(tokio::time::Instant::now());
                    if remain.is_zero() {
                        break;
                    }
                    match tokio::time::timeout(remain, rx.recv()).await {
                        Ok(Some(more_paths)) => {
                            record_dirty_dirs(&root_path, &more_paths, &mut dirty_dirs);
                            deadline = tokio::time::Instant::now() + debounce;
                        }
                        Ok(None) => return,
                        Err(_) => break,
                    }
                }

                // 重新读取最新源配置，遵循启用状态、Manual/Selected 扫描范围与 fast_scan 设置。
                let Ok(current_cfg) = library.get_source(source_id).await else {
                    return;
                };
                if !current_cfg.enabled
                    || crate::source_browse::scan_mode(&current_cfg)
                        == crate::source_browse::SourceScanMode::Manual
                {
                    continue;
                }
                let scope = crate::source_browse::parse_scan_scope(&current_cfg);
                let fast_mode = crate::source_browse::is_fast_scan(&current_cfg);

                // 与 `scan_cancels` 协调去重：如果同 `source_id` 已有活跃扫描，
                // 等待其结束（期间持续合并新到来的脏目录），避免双扫描争抢 DB 与磁盘。
                let mut scan_guard = loop {
                    if let Some(guard) = ScanGuard::try_claim_if_idle(
                        scan_cancels.clone(),
                        events.clone(),
                        source_id,
                    ) {
                        break guard;
                    }
                    match tokio::time::timeout(std::time::Duration::from_millis(500), rx.recv())
                        .await
                    {
                        Ok(Some(more_paths)) => {
                            record_dirty_dirs(&root_path, &more_paths, &mut dirty_dirs);
                        }
                        Ok(None) => return,
                        Err(_) => {}
                    }
                };

                let previous = match library.source_file_index(source_id).await {
                    Ok(rows) if !rows.is_empty() => {
                        let mut prev = lekis_scanner::PreviousScan::new();
                        for (path, size, mtime_ms) in rows {
                            prev.insert_file(path, size, mtime_ms);
                        }
                        for (dir, mtime_ms) in &cached_dirs {
                            if !dirty_dirs.contains(dir) {
                                prev.insert_dir(dir.clone(), *mtime_ms);
                            }
                        }
                        Some(prev)
                    }
                    _ => None,
                };
                let emit_ev = events.clone();
                let options = lekis_scanner::ScanOptions {
                    scope,
                    fast_mode,
                    cancel: Some(scan_guard.cancel_flag()),
                    cancel_notify: Some(scan_guard.cancel_notify()),
                    defer_finished_event: true,
                    ..Default::default()
                };
                let scan_outcome = scanner
                    .scan_with_options(
                        source_id,
                        vfs.clone(),
                        Arc::new(move |ev| emit_ev.emit(ev)),
                        previous.as_ref(),
                        options,
                    )
                    .await;

                match scan_outcome {
                    Ok(result) => {
                        // 刷新本次列举过的目录与根目录的 mtime 缓存，供下一次增量剪枝复用。
                        refresh_cached_dir_mtimes(
                            &mut cached_dirs,
                            result.dir_files.keys().map(String::as_str),
                            vfs.as_ref(),
                        )
                        .await;
                        let stats = result.report;
                        let mut cancelled_in_post = false;
                        if stats.added > 0 || stats.updated > 0 || stats.removed > 0 {
                            let _ = library.mark_scanned(source_id).await;
                            events.emit(CoreEvent::LibraryChanged {
                                scope: LibraryScope::Catalog,
                            });
                            // 复用本次遍历的目录侧车文件列表，自动补齐新增专辑的 cover.jpg / .lrc / .lekis-meta.json。
                            // 终态 `ScanFinished` 必须推迟到封面与侧车回填彻底结束后再发送（Issue #28）。
                            if let Some(s) =
                                services_weak.as_ref().and_then(std::sync::Weak::upgrade)
                            {
                                match crate::sidecars::hydrate_source_after_scan(
                                    s,
                                    source_id,
                                    SourceKind::Local,
                                    vfs.clone(),
                                    true,
                                    fast_mode,
                                    false,
                                    result.dir_files,
                                    result.incomplete,
                                    Some(scan_guard.handle().clone()),
                                )
                                .await
                                {
                                    Ok(()) => {}
                                    Err(e) if e.code == ErrorCode::Cancelled => {
                                        cancelled_in_post = true;
                                        scan_guard.cancel_finished(e.message, false);
                                    }
                                    Err(e) => {
                                        tracing::warn!(
                                            target: "core::watch",
                                            %source_id,
                                            error = %e,
                                            "local watcher post-scan sidecar hydration failed"
                                        );
                                    }
                                }
                            }
                            tracing::info!(
                                target: "core::watch",
                                %source_id,
                                added = stats.added,
                                updated = stats.updated,
                                removed = stats.removed,
                                "local watcher incremental scan completed"
                            );
                        }
                        if !cancelled_in_post {
                            if scan_guard.is_cancelled() {
                                scan_guard.cancel_finished("scan cancelled".to_string(), false);
                            } else {
                                scan_guard.finish(stats.added, stats.updated, stats.removed);
                            }
                        }
                    }
                    Err(e) if e.code == ErrorCode::Cancelled => {
                        tracing::debug!(
                            target: "core::watch",
                            %source_id,
                            "local watcher incremental scan cancelled"
                        );
                        scan_guard.cancel_finished(e.message, false);
                    }
                    Err(e) => {
                        tracing::debug!(
                            target: "core::watch",
                            %source_id,
                            error = %e,
                            "local watcher incremental scan failed"
                        );
                        scan_guard.fail_event_only(e.code, e.message);
                    }
                }
                drop(scan_guard);
            }
        });
        if let Ok(mut map) = self.watchers.lock() {
            if let Some((_old_guard, old_task)) = map.insert(source_id, (guard, task)) {
                old_task.abort();
            }
        }
    }

    pub(crate) fn set_tracked_speed(&self, speed: f32) -> (f32, bool) {
        let clamped = if speed.is_finite() {
            speed.clamp(0.5, 3.0)
        } else {
            1.0
        };
        self.playback_speed_bits
            .store(clamped.to_bits(), std::sync::atomic::Ordering::Release);
        let skip = self.skip_silence.load(std::sync::atomic::Ordering::Acquire);
        (clamped, skip)
    }

    pub(crate) fn set_tracked_skip_silence(&self, enabled: bool) -> (f32, bool) {
        self.skip_silence
            .store(enabled, std::sync::atomic::Ordering::Release);
        let speed = f32::from_bits(
            self.playback_speed_bits
                .load(std::sync::atomic::Ordering::Acquire),
        );
        (speed, enabled)
    }

    fn apply_tracked_crossfeed(&self) {
        let enabled = self
            .crossfeed_enabled
            .load(std::sync::atomic::Ordering::Acquire);
        let preset = self
            .crossfeed_preset
            .lock()
            .map(|p| p.clone())
            .unwrap_or_else(|_| "default".into());
        let (cutoff_hz, feed_db) = crossfeed_preset_params(&preset);
        let _ = self.engine.send(EngineCommand::SetCrossfeed {
            enabled,
            cutoff_hz,
            feed_db,
        });
    }

    /// 让一个设置项立即生效（启动时和每次 `set_setting` 后调用）。
    pub(crate) fn apply_setting(&self, key: &str, value: Option<&str>) {
        match key {
            settings::GAPLESS => {
                let enabled = value.map(|v| v.trim() != "false").unwrap_or(true);
                let _ = self.engine.send(EngineCommand::SetGapless(enabled));
            }
            settings::AUTO_SKIP_UNPLAYABLE => {
                let enabled = value
                    .map(|v| v.trim() != "false" && v.trim() != "0")
                    .unwrap_or(true);
                let _ = self
                    .engine
                    .send(EngineCommand::SetAutoSkipUnplayable(enabled));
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
            crate::equalizer::SETTING_PEQ => {
                let peq = crate::equalizer::peq_from_json(value);
                self.eq.set_peq(&peq.to_playback());
            }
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
                let (speed, skip_silence) = self.set_tracked_speed(speed);
                let _ = self.engine.send(EngineCommand::SetTempo {
                    speed,
                    skip_silence,
                });
            }
            settings::SKIP_SILENCE => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                let (speed, skip_silence) = self.set_tracked_skip_silence(enabled);
                let _ = self.engine.send(EngineCommand::SetTempo {
                    speed,
                    skip_silence,
                });
            }
            settings::PITCH_SEMITONES => {
                let semitones = value
                    .and_then(|v| v.trim().parse::<f32>().ok())
                    .filter(|v| v.is_finite())
                    .map(|v| v.clamp(-12.0, 12.0))
                    .unwrap_or(0.0);
                let _ = self.engine.send(EngineCommand::SetPitch(semitones));
            }
            settings::CROSSFEED_ENABLED => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                self.crossfeed_enabled
                    .store(enabled, std::sync::atomic::Ordering::Release);
                self.apply_tracked_crossfeed();
            }
            settings::CROSSFEED_PRESET => {
                let preset = value
                    .map(str::trim)
                    .filter(|v| !v.is_empty())
                    .unwrap_or("default")
                    .to_string();
                if let Ok(mut guard) = self.crossfeed_preset.lock() {
                    *guard = preset;
                }
                self.apply_tracked_crossfeed();
            }
            settings::BALANCE => {
                let balance = value
                    .and_then(|v| v.trim().parse::<f32>().ok())
                    .filter(|v| v.is_finite())
                    .map(|v| v.clamp(-1.0, 1.0))
                    .unwrap_or(0.0);
                let _ = self.engine.send(EngineCommand::SetBalance(balance));
            }
            settings::DOP_ENABLED => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                let _ = self.engine.send(EngineCommand::SetDopEnabled(enabled));
            }
            settings::AUTOPLAY_ENABLED => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                self.autoplay_enabled
                    .store(enabled, std::sync::atomic::Ordering::Release);
                if enabled {
                    self.autoplay_notify.notify_one();
                }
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
    // 本地标签写回备份统一存放到应用缓存目录，不污染用户音乐目录。
    lekis_library::Library::set_tag_backup_dir(config.cache_dir.join("tag-backups"));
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

    // 记录调用方是否已处于 tokio 运行时内（必须在 `handle.enter()` 之前检测）。
    let caller_in_tokio = tokio::runtime::Handle::try_current().is_ok();
    let (settings_ready_tx, settings_ready_rx) = tokio::sync::watch::channel(false);

    // 播放引擎和后台任务都要在运行时上下文里创建。
    let _guard = handle.enter();
    let (resolve_tx, resolve_rx) = tokio::sync::mpsc::channel(16);
    let (invalidate_tx, invalidate_rx) = tokio::sync::mpsc::channel(16);
    let eq = Arc::new(EqControl::default());
    let crossfade = Arc::new(CrossfadeControl::default());
    let connect = connect::ConnectHub::new(&config.data_dir, platform.credentials.clone());
    let engine = PlaybackEngine::spawn_with_controls_tap_and_cache_invalidator(
        resolve_tx,
        eq.clone(),
        crossfade.clone(),
        Some(connect.spatial_tap()),
        Some(invalidate_tx),
    );
    plugins::PluginManager::recover_interrupted_installs(&config.data_dir)?;
    let plugins = Arc::new(
        plugins::PluginManager::new(&config.data_dir, library.clone())
            .with_credentials(platform.credentials.clone())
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
        .with_stream_cache(stream_cache.clone())
        .with_events(events.clone()),
    );
    // 门控 resolver：确保首次解析曲目之前 ReplayGain / 流缓存 / 播放速度等核心播放设置已加载完毕。
    handle.spawn({
        let resolver = resolver.clone();
        let mut ready = settings_ready_rx.clone();
        async move {
            let _ = ready.wait_for(|&ok| ok).await;
            resolver.run(resolve_rx).await;
        }
    });
    handle.spawn(resolver.clone().run_cache_invalidator(invalidate_rx));
    handle.spawn(events::forward_playback(engine.subscribe(), events.clone()));
    handle.spawn(events::forward_skipped_tracks(
        engine.subscribe_skips(),
        library.clone(),
        events.clone(),
    ));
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
        scan_cancels: Arc::new(std::sync::Mutex::new(std::collections::HashMap::new())),
        stream_cache,
        plugins,
        eq,
        crossfade,
        connect,
        cast,
        watchers: std::sync::Mutex::new(std::collections::HashMap::new()),
        network_env: std::sync::RwLock::new(crate::platform::NetworkEnvironment::default()),
        pause_on_metered: std::sync::atomic::AtomicBool::new(true),
        playback_speed_bits: std::sync::atomic::AtomicU32::new(1.0f32.to_bits()),
        skip_silence: std::sync::atomic::AtomicBool::new(false),
        crossfeed_enabled: std::sync::atomic::AtomicBool::new(false),
        crossfeed_preset: std::sync::Mutex::new("default".into()),
        autoplay_enabled: std::sync::atomic::AtomicBool::new(false),
        autoplay_notify: Arc::new(tokio::sync::Notify::new()),
        eq_overridden: std::sync::atomic::AtomicBool::new(false),
        hymt_server: Arc::new(lekis_enrich::HyMtServerManager::new()),
        hymt_downloads: Arc::default(),
        self_weak: std::sync::OnceLock::new(),
        smart_shuffle_gen: std::sync::atomic::AtomicU64::new(0),
        playback_settings_ready: settings_ready_rx,
    });
    let _ = services.self_weak.set(Arc::downgrade(&services));

    // 启动期核心播放设置加载：若调用方不在 tokio 上下文中（如生产 `LekisCore::new`）则同步加载完毕
    // 再返回；若在异步运行时内（如测试 / FRB 异步初始化）则立即派发并通过 `playback_settings_ready`
    // 严格门控首次曲目解析与 `restore_playback_state`，消除设置竞态。
    let load_core_settings = {
        let s = services.clone();
        async move {
            for key in [
                settings::GAPLESS,
                settings::AUTO_SKIP_UNPLAYABLE,
                settings::REPLAYGAIN,
                settings::EQ_BANDS,
                settings::EQ_PREAMP,
                settings::EQ_ENABLED,
                crate::equalizer::SETTING_PEQ,
                settings::CROSSFADE_SMART_SILENCE,
                settings::CROSSFADE_MS,
                settings::STREAM_CACHE_LIMIT_MB,
                settings::PLAYBACK_SPEED,
                settings::SKIP_SILENCE,
                settings::PITCH_SEMITONES,
                settings::CROSSFEED_PRESET,
                settings::CROSSFEED_ENABLED,
                settings::BALANCE,
                settings::DOP_ENABLED,
                settings::AUTOPLAY_ENABLED,
                settings::HOME_SSIDS,
                settings::MOBILE_STREAM_QUALITY,
                settings::PAUSE_ON_METERED,
            ] {
                if matches!(
                    key,
                    settings::EQ_BANDS
                        | settings::EQ_PREAMP
                        | settings::EQ_ENABLED
                        | crate::equalizer::SETTING_PEQ
                ) && s.eq_overridden.load(std::sync::atomic::Ordering::Acquire)
                {
                    continue;
                }
                if let Some(value) = s.library.get_setting(key).await.ok().flatten() {
                    s.apply_setting(key, Some(value.as_str()));
                }
            }
            // 若用户为系统默认输出保存了专属 EQ 配置，且启动期间外部尚未改写 EQ，则直接应用。
            if !s.eq_overridden.load(std::sync::atomic::Ordering::Acquire) {
                let _ = crate::services::playback::apply_eq_for_device_inner(&s, None).await;
            }
            let _ = settings_ready_tx.send(true);
        }
    };
    drop(_guard);
    if !caller_in_tokio {
        handle.block_on(load_core_settings);
    } else {
        handle.spawn(load_core_settings);
    }

    // 其余低优先级启动维护任务仍在后台运行，不阻塞首帧。
    {
        let s = services.clone();
        handle.spawn(async move {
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
    // Autoplay / 无限电台（`playback.autoplay_enabled = true` 时在队列临近末尾自动追加推荐曲目）。
    handle.spawn(autoplay_watcher(services.clone()));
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

/// BS2B 交叉馈送预设参数（与 UI `equalizer_page.dart` 中 `_CrossfeedPreset` 保持一致）。
fn crossfeed_preset_params(preset: &str) -> (f32, f32) {
    match preset {
        "cmoy" => (700.0, 6.0),
        "jmeier" => (650.0, 9.5),
        _ => (700.0, 4.5),
    }
}

/// 每次 Autoplay 追加的推荐曲目上限。
const AUTOPLAY_BATCH_SIZE: usize = 10;

/// Autoplay 队尾去重守卫：防止同一个队列尾部在进度刷新 / 状态微变时被反复触发。
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub(crate) struct AutoplayGuard {
    last_triggered: Option<(u64, usize, Option<TrackId>)>,
}

impl AutoplayGuard {
    /// 判断当前快照是否应触发 Autoplay 补曲；若应触发，记录当前队尾签名并返回种子曲目 ID。
    pub(crate) fn check_and_arm(
        &mut self,
        snap: &lekis_playback::PlaybackSnapshot,
        enabled: bool,
    ) -> Option<TrackId> {
        if !enabled {
            self.last_triggered = None;
            return None;
        }
        if snap.repeat != RepeatMode::Off || snap.queue.is_empty() {
            return None;
        }
        if !matches!(
            snap.state,
            PlaybackState::Playing
                | PlaybackState::Loading
                | PlaybackState::Buffering
                | PlaybackState::Paused
        ) {
            return None;
        }
        let idx = snap.queue_index? as usize;
        let remaining_after_current = snap.queue.len().saturating_sub(idx + 1);
        if remaining_after_current > 1 {
            return None;
        }
        let seed = snap.track_id.or_else(|| snap.queue.last().copied())?;
        if seed.0 <= 0
            || PodcastEpisodeId::from_track_id(seed).is_some()
            || RadioStationId::from_track_id(seed).is_some()
        {
            return None;
        }
        let tail_key = (
            snap.queue_version,
            snap.queue.len(),
            snap.queue.last().copied(),
        );
        if self.last_triggered == Some(tail_key) {
            return None;
        }
        self.last_triggered = Some(tail_key);
        Some(seed)
    }
}

/// 判定异步拉取完 Autoplay 候选后，当前引擎快照是否仍与触发时一致且允许追加曲目。
///
/// 防止用户在异步查询期间清空队列、切歌、关闭 Autoplay 或开启循环后，旧推荐结果把已清空的队列重新拉起播放。
pub(crate) fn should_apply_autoplay(
    armed_snap: &lekis_playback::PlaybackSnapshot,
    latest: &lekis_playback::PlaybackSnapshot,
    enabled: bool,
) -> bool {
    enabled
        && latest.repeat == RepeatMode::Off
        && latest.queue_version == armed_snap.queue_version
        && !latest.queue.is_empty()
        && latest.state != PlaybackState::Ended
        && latest.state != PlaybackState::Idle
}

/// Autoplay / 无限电台（`∞`）后台监听任务：
/// 当 `playback.autoplay_enabled == true`、`RepeatMode::Off` 且队列剩余待播曲目 `<= 1` 时，
/// 离线拉取最多 10 首风格/艺人/作曲者/年代相近的曲目通过 `EngineCommand::AddToQueue` 追加。
async fn autoplay_watcher(services: Arc<Services>) {
    let engine = services.engine.clone();
    let library = services.library.clone();
    let notify = services.autoplay_notify.clone();
    run_autoplay_watcher(engine, library, notify, move || {
        services
            .autoplay_enabled
            .load(std::sync::atomic::Ordering::Acquire)
    })
    .await;
}

/// 可独立注入引擎与资料库的 Autoplay 监听核心（便于无声卡环境下直接做集成测试）。
pub(crate) async fn run_autoplay_watcher<F>(
    engine: PlaybackEngine,
    library: Library,
    autoplay_notify: Arc<tokio::sync::Notify>,
    is_enabled: F,
) where
    F: Fn() -> bool,
{
    let mut rx = engine.subscribe();
    let mut guard = AutoplayGuard::default();

    loop {
        tokio::select! {
            res = rx.changed() => {
                if res.is_err() {
                    break;
                }
            }
            _ = autoplay_notify.notified() => {}
        }

        let enabled = is_enabled();
        let snap = rx.borrow().clone();
        let Some(seed) = guard.check_and_arm(&snap, enabled) else {
            continue;
        };

        let exclude: Vec<TrackId> = snap.queue.iter().copied().collect();
        let jitter_seed = (now_ms() as u64) ^ (snap.queue_version.wrapping_mul(0x9E37_79B9));
        let candidates = match library
            .autoplay_candidates_seeded(seed, &exclude, AUTOPLAY_BATCH_SIZE, jitter_seed)
            .await
        {
            Ok(list) => list,
            Err(e) => {
                tracing::warn!(target: "core::autoplay", error = %e, "autoplay candidate query failed");
                continue;
            }
        };
        if candidates.is_empty() {
            continue;
        }

        // 查询期间若用户关闭了 Autoplay、开启了循环、清空了队列或切换了队列版本，放弃本次追加。
        let still_enabled = is_enabled();
        let latest = engine.snapshot();
        if !should_apply_autoplay(&snap, &latest, still_enabled) {
            continue;
        }
        let current_set: std::collections::HashSet<TrackId> =
            latest.queue.iter().copied().collect();
        let to_append: Vec<TrackId> = candidates
            .into_iter()
            .filter(|id| !current_set.contains(id))
            .collect();
        if to_append.is_empty() {
            continue;
        }
        let count = to_append.len();
        if engine.send(EngineCommand::AddToQueue(to_append)).is_ok() {
            tracing::info!(
                target: "core::autoplay",
                seed = %seed,
                appended = count,
                "appended autoplay radio tracks"
            );
        }
    }
}

/// 判定给定结束元信息与快照是否允许执行 Auto-Continue 漫游续播。
///
/// 仅在 `PlaybackEndReason::Natural`、非空队列、`RepeatMode::Off` 且队列版本号与结束元信息一致时返回 `true`。
pub(crate) fn should_trigger_auto_continue(
    info: lekis_playback::engine::PlaybackEndInfo,
    snap: &lekis_playback::PlaybackSnapshot,
) -> bool {
    info.reason == lekis_playback::engine::PlaybackEndReason::Natural
        && snap.state == PlaybackState::Ended
        && snap.repeat == RepeatMode::Off
        && snap.queue_version == info.queue_version
        && !snap.queue.is_empty()
}

/// 当队列在 `RepeatMode::Off` 下自然播完，且用户开启了 `playback.auto_continue` 时，
/// 从本地/NAS 曲库自动挑选最多 12 首相关或未听过的曲目接续播放。
async fn auto_continue_watcher(services: Arc<Services>) {
    run_auto_continue_watcher(services.engine.clone(), services.library.clone()).await;
}

/// 可独立注入引擎与资料库的 Auto-Continue 监听核心（便于无声卡环境下直接做集成测试）。
pub(crate) async fn run_auto_continue_watcher(engine: PlaybackEngine, library: Library) {
    let mut end_rx = engine.subscribe_end_info();
    let mut last_handled_seq = 0u64;

    while end_rx.changed().await.is_ok() {
        let Some(info) = *end_rx.borrow_and_update() else {
            continue;
        };
        if info.seq == last_handled_seq {
            continue;
        }
        last_handled_seq = info.seq;

        let snap = engine.snapshot();
        if !should_trigger_auto_continue(info, &snap) {
            continue;
        }

        let enabled = library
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
        if let Some(tid) = info.last_track_id {
            if PodcastEpisodeId::from_track_id(tid).is_some()
                || RadioStationId::from_track_id(tid).is_some()
            {
                continue;
            }
        }
        let existing: std::collections::HashSet<TrackId> = snap.queue.iter().copied().collect();
        let candidates = library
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
        // 异步选歌完成后再次校验结束序号与队列版本，确保不会覆盖期间的用户清空或切歌操作。
        let latest_end = engine.end_info();
        let latest_snap = engine.snapshot();
        if latest_end != Some(info) || !should_trigger_auto_continue(info, &latest_snap) {
            tracing::debug!(
                target: "core::auto_continue",
                expected_version = info.queue_version,
                current_version = latest_snap.queue_version,
                "discarded stale auto-continue selection after user action"
            );
            continue;
        }
        // 简单打散避免每次漫游都完全相同
        let seed = (now_ms() as usize) % next_tracks.len();
        next_tracks.rotate_left(seed);
        if engine
            .send(EngineCommand::AutoContinueQueue {
                expected_queue_version: info.queue_version,
                expected_end_seq: info.seq,
                tracks: next_tracks,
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

/// 尝试为本地监听扫描认领 `source_id` 槽位；若该音源已有活跃扫描进行中返回 `None`。
fn try_claim_watcher_scan(
    scan_cancels: &std::sync::Mutex<std::collections::HashMap<SourceId, Arc<ScanCancelHandle>>>,
    source_id: SourceId,
) -> Option<Arc<ScanCancelHandle>> {
    let mut map = scan_cancels.lock().ok()?;
    if let Some(existing) = map.get(&source_id) {
        if !existing.is_cancelled() {
            return None;
        }
    }
    let handle = ScanCancelHandle::new();
    map.insert(source_id, handle.clone());
    Some(handle)
}

/// 释放由扫描认领的 `scan_cancels` 槽位（仅在仍是同一把 `Arc` 时移除，返回是否仍是所有者）。
fn release_watcher_scan(
    scan_cancels: &std::sync::Mutex<std::collections::HashMap<SourceId, Arc<ScanCancelHandle>>>,
    source_id: SourceId,
    handle: &Arc<ScanCancelHandle>,
) -> bool {
    if let Ok(mut map) = scan_cancels.lock() {
        if map
            .get(&source_id)
            .is_some_and(|current| Arc::ptr_eq(current, handle))
        {
            map.remove(&source_id);
            return true;
        }
    }
    false
}

/// 将 `notify` 上报的绝对路径转为相对 `root` 的脏目录链（含所有祖先目录与根目录 `""`），
/// 保证目录 mtime 剪枝只跳过未受影响的兄弟子树，而受影响子树一定会被重新列举。
fn record_dirty_dirs(
    root: &std::path::Path,
    paths: &[std::path::PathBuf],
    dirty: &mut std::collections::HashSet<String>,
) {
    for raw in paths {
        let Ok(rel) = raw.strip_prefix(root) else {
            // 拿不到相对路径（例如符号链接解析差异）时保守标脏根目录。
            dirty.insert(String::new());
            continue;
        };
        dirty.insert(String::new());
        let mut cur = rel.parent();
        // 如果事件路径本身就是目录，也标脏它自己。
        if raw.is_dir() {
            if let Some(vfs) = relative_to_vfs_str(rel) {
                dirty.insert(vfs);
            }
        }
        while let Some(dir) = cur {
            if dir.as_os_str().is_empty() {
                break;
            }
            if let Some(vfs) = relative_to_vfs_str(dir) {
                dirty.insert(vfs);
            }
            cur = dir.parent();
        }
    }
}

fn relative_to_vfs_str(rel: &std::path::Path) -> Option<String> {
    let mut parts = Vec::new();
    for comp in rel.components() {
        if let std::path::Component::Normal(seg) = comp {
            parts.push(seg.to_str()?);
        }
    }
    Some(parts.join("/"))
}

/// 启动本地监听时初始化已知目录 mtime 快照（优先共享索引，再补齐本地库已入库文件所在的目录）。
async fn seed_cached_dir_mtimes(
    library: &Library,
    source_id: SourceId,
    vfs: &dyn lekis_vfs::Vfs,
) -> std::collections::HashMap<String, i64> {
    let mut dirs = std::collections::HashMap::new();
    if let Ok(Some(prev)) = lekis_scanner::shared_index::load_previous_scan(vfs).await {
        dirs.extend(prev.dirs);
    }
    if let Ok(rows) = library.source_file_index(source_id).await {
        if !rows.is_empty() {
            let mut unique_dirs: std::collections::HashSet<String> =
                std::collections::HashSet::new();
            unique_dirs.insert(String::new());
            for (path, _, _) in rows {
                let mut cur = path.as_str();
                while let Some((parent, _)) = cur.rsplit_once('/') {
                    if !unique_dirs.insert(parent.to_string()) {
                        break;
                    }
                    cur = parent;
                }
            }
            for dir in unique_dirs {
                if dirs.contains_key(&dir) {
                    continue;
                }
                if let Some(vp) = lekis_vfs::VfsPath::parse(&dir) {
                    if let Ok(meta) = vfs.stat(&vp).await {
                        dirs.insert(dir, meta.mtime_ms);
                    }
                }
            }
        }
    }
    dirs
}

/// 扫描完成后刷新本次遍历过的目录（及根目录）的 mtime 缓存，供后续增量扫描剪枝。
async fn refresh_cached_dir_mtimes<'a>(
    cached_dirs: &mut std::collections::HashMap<String, i64>,
    scanned_dirs: impl Iterator<Item = &'a str>,
    vfs: &dyn lekis_vfs::Vfs,
) {
    let mut to_stat: std::collections::HashSet<String> = scanned_dirs.map(str::to_string).collect();
    to_stat.insert(String::new());
    for dir in to_stat {
        if let Some(vp) = lekis_vfs::VfsPath::parse(&dir) {
            match vfs.stat(&vp).await {
                Ok(meta) => {
                    cached_dirs.insert(dir, meta.mtime_ms);
                }
                Err(_) => {
                    cached_dirs.remove(&dir);
                }
            }
        }
    }
}

#[cfg(test)]
mod watcher_tests {
    use super::*;
    use std::path::PathBuf;
    use std::sync::atomic::Ordering;

    #[test]
    fn dirty_dirs_marks_parent_chain_only() {
        let root = PathBuf::from("/music");
        let mut dirty = std::collections::HashSet::new();
        record_dirty_dirs(
            &root,
            &[PathBuf::from("/music/ArtistA/Album1/01.flac")],
            &mut dirty,
        );
        assert!(dirty.contains(""));
        assert!(dirty.contains("ArtistA"));
        assert!(dirty.contains("ArtistA/Album1"));
        assert!(!dirty.contains("ArtistB"));
        assert!(!dirty.contains("ArtistA/Album2"));
    }

    #[test]
    fn watcher_scan_claim_deduplicates_active_scans() {
        let cancels = std::sync::Mutex::new(std::collections::HashMap::new());
        let src = SourceId(7);

        let first = try_claim_watcher_scan(&cancels, src);
        assert!(first.is_some());
        // 活跃扫描进行中时，监听扫描必须跳过/等待而不是并发双扫。
        assert!(try_claim_watcher_scan(&cancels, src).is_none());

        // 若外部已取消旧扫描，允许新的扫描接管。
        if let Some(handle) = &first {
            handle.cancel();
        }
        let second = try_claim_watcher_scan(&cancels, src);
        assert!(second.is_some());

        // 释放旧 handle 不应误删新 handle。
        if let Some(handle) = &first {
            assert!(!release_watcher_scan(&cancels, src, handle));
        }
        assert!(try_claim_watcher_scan(&cancels, src).is_none());

        if let Some(handle) = &second {
            assert!(release_watcher_scan(&cancels, src, handle));
        }
        assert!(try_claim_watcher_scan(&cancels, src).is_some());
    }

    #[test]
    fn autoplay_guard_triggers_once_per_tail_and_respects_repeat_and_remaining() {
        let mut guard = AutoplayGuard::default();
        let mut snap = lekis_playback::PlaybackSnapshot {
            state: PlaybackState::Playing,
            track_id: Some(TrackId(1)),
            queue: Arc::from(vec![TrackId(1), TrackId(2), TrackId(3)]),
            queue_len: 3,
            queue_index: Some(0),
            queue_version: 1,
            repeat: RepeatMode::Off,
            ..Default::default()
        };

        // Remaining = 2 (> 1): must not trigger.
        assert_eq!(guard.check_and_arm(&snap, true), None);

        // Advance to index 1 -> remaining = 1 (<= 1): triggers with seed TrackId(2).
        snap.queue_index = Some(1);
        snap.track_id = Some(TrackId(2));
        // Disabled -> no trigger.
        assert_eq!(guard.check_and_arm(&snap, false), None);
        // Repeat On -> no trigger.
        snap.repeat = RepeatMode::All;
        assert_eq!(guard.check_and_arm(&snap, true), None);
        snap.repeat = RepeatMode::Off;

        // First trigger fires.
        assert_eq!(guard.check_and_arm(&snap, true), Some(TrackId(2)));
        // Duplicate rapid tick on the exact same queue tail must be suppressed.
        snap.position_ms = 5_000;
        assert_eq!(guard.check_and_arm(&snap, true), None);

        // Synthetic podcast / radio IDs must never seed autoplay.
        let mut pod_snap = snap.clone();
        pod_snap.queue_version = 2;
        pod_snap.track_id = Some(PodcastEpisodeId(5).track_id());
        assert_eq!(guard.check_and_arm(&pod_snap, true), None);

        // Once queue advances to a new tail (new version/len), guard arms again.
        snap.queue = Arc::from(vec![TrackId(1), TrackId(2), TrackId(3), TrackId(4)]);
        snap.queue_len = 4;
        snap.queue_version = 3;
        snap.queue_index = Some(3);
        snap.track_id = Some(TrackId(4));
        assert_eq!(guard.check_and_arm(&snap, true), Some(TrackId(4)));
        assert_eq!(guard.check_and_arm(&snap, true), None);

        // Toggling off resets the guard so re-enabling can trigger again.
        assert_eq!(guard.check_and_arm(&snap, false), None);
        assert_eq!(guard.check_and_arm(&snap, true), Some(TrackId(4)));
    }

    #[tokio::test]
    async fn auto_continue_watcher_headless_respects_clear_pause_natural_and_override() {
        use lekis_library::{ScannedFile, ScannedTags};
        use lekis_playback::decode::PcmFormat;
        use lekis_playback::output::{AudioOutput, OutputDevice, OutputMode, SampleSource};
        use lekis_playback::session::OutputFactory;
        use lekis_playback::{MediaLocation, MediaSource};
        use std::sync::atomic::AtomicBool;
        use std::time::{Duration, Instant};

        struct HeadlessOutput {
            fmt: PcmFormat,
            stop: Arc<AtomicBool>,
            paused: Arc<AtomicBool>,
            worker: Option<std::thread::JoinHandle<()>>,
        }
        impl AudioOutput for HeadlessOutput {
            fn devices(&self) -> Result<Vec<OutputDevice>> {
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
                let paused = self.paused.clone();
                let fmt = self.fmt;
                self.worker = Some(std::thread::spawn(move || {
                    std::thread::sleep(Duration::from_millis(30));
                    let mut buf = vec![0.0f32; 400];
                    while !stop.load(Ordering::Acquire) {
                        if paused.load(Ordering::Acquire) {
                            std::thread::sleep(Duration::from_millis(10));
                            continue;
                        }
                        source.fill(&mut buf);
                        std::thread::sleep(Duration::from_millis(20));
                    }
                }));
                Ok(fmt)
            }
            fn pause(&mut self) -> Result<()> {
                self.paused.store(true, Ordering::Release);
                Ok(())
            }
            fn resume(&mut self) -> Result<()> {
                self.paused.store(false, Ordering::Release);
                Ok(())
            }
            fn stop(&mut self) -> Result<()> {
                self.stop.store(true, Ordering::Release);
                if let Some(h) = self.worker.take() {
                    let _ = h.join();
                }
                Ok(())
            }
        }
        impl Drop for HeadlessOutput {
            fn drop(&mut self) {
                let _ = self.stop();
            }
        }
        struct HeadlessFactory(PcmFormat);
        impl OutputFactory for HeadlessFactory {
            fn plan_format(
                &self,
                _device_id: Option<&str>,
                _requested: PcmFormat,
            ) -> Result<PcmFormat> {
                Ok(self.0)
            }
            fn create(&self) -> Box<dyn AudioOutput> {
                Box::new(HeadlessOutput {
                    fmt: self.0,
                    stop: Arc::new(AtomicBool::new(false)),
                    paused: Arc::new(AtomicBool::new(false)),
                    worker: None,
                })
            }
            fn default_backend_name(&self) -> &'static str {
                "Headless"
            }
        }

        fn write_pcm_wav(path: &std::path::Path, frames: usize) {
            let sample_rate = 8_000u32;
            let channels = 1u16;
            let bits = 16u16;
            let block_align = channels * bits / 8;
            let data_len = (frames as u32) * u32::from(block_align);
            let mut buf = Vec::with_capacity(44 + data_len as usize);
            buf.extend_from_slice(b"RIFF");
            buf.extend_from_slice(&(36 + data_len).to_le_bytes());
            buf.extend_from_slice(b"WAVEfmt ");
            buf.extend_from_slice(&16u32.to_le_bytes());
            buf.extend_from_slice(&1u16.to_le_bytes());
            buf.extend_from_slice(&channels.to_le_bytes());
            buf.extend_from_slice(&sample_rate.to_le_bytes());
            buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes());
            buf.extend_from_slice(&block_align.to_le_bytes());
            buf.extend_from_slice(&bits.to_le_bytes());
            buf.extend_from_slice(b"data");
            buf.extend_from_slice(&data_len.to_le_bytes());
            buf.resize(44 + data_len as usize, 0);
            std::fs::write(path, buf).unwrap();
        }

        let dir = std::env::temp_dir().join(format!(
            "lekis-auto-continue-headless-{}-{}",
            std::process::id(),
            now_ms()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let wav_long = dir.join("long.wav");
        let wav_short = dir.join("short.wav");
        write_pcm_wav(&wav_long, 32_000); // ~4 s
        write_pcm_wav(&wav_short, 2_400); // ~0.3 s

        let library = Library::open(&dir.join("lib.sqlite")).unwrap();
        let src = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Local".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();
        library
            .upsert_scanned(vec![
                ScannedFile {
                    source_id: src,
                    path: "long.wav".into(),
                    size: 64_044,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Long".into(),
                        duration_ms: 4_000,
                        ..Default::default()
                    },
                },
                ScannedFile {
                    source_id: src,
                    path: "short.wav".into(),
                    size: 4_844,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Short".into(),
                        duration_ms: 300,
                        ..Default::default()
                    },
                },
            ])
            .await
            .unwrap();
        library
            .set_setting(settings::AUTO_CONTINUE, "true")
            .await
            .unwrap();
        let rows = library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        let long_id = rows.iter().find(|r| r.title == "Long").unwrap().id;
        let short_id = rows.iter().find(|r| r.title == "Short").unwrap().id;

        let (res_tx, mut res_rx) =
            tokio::sync::mpsc::channel::<lekis_playback::engine::ResolveRequest>(16);
        let p_long = wav_long.to_string_lossy().into_owned();
        let p_short = wav_short.to_string_lossy().into_owned();
        tokio::spawn(async move {
            while let Some((tid, reply)) = res_rx.recv().await {
                let path = if tid == long_id {
                    p_long.clone()
                } else {
                    p_short.clone()
                };
                let _ = reply.send(Ok(MediaSource {
                    track_id: tid,
                    location: MediaLocation::CachedFile { path },
                    duration_hint_ms: if tid == long_id { 4_000 } else { 300 },
                    gain_db: None,
                    range_ms: None,
                }));
            }
        });

        let factory = Arc::new(HeadlessFactory(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_output_factory(res_tx, None, factory);
        let watcher = tokio::spawn(run_auto_continue_watcher(engine.clone(), library.clone()));

        // 1) Clearing while Playing must stay stopped (queue_len == 0).
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![long_id],
                start: 0,
            })
            .unwrap();
        let deadline = Instant::now() + Duration::from_secs(3);
        while engine.snapshot().state != PlaybackState::Playing && Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(15)).await;
        }
        assert_eq!(engine.snapshot().state, PlaybackState::Playing);
        engine
            .send(EngineCommand::SetQueue {
                tracks: Vec::new(),
                start: 0,
            })
            .unwrap();
        tokio::time::sleep(Duration::from_millis(300)).await;
        assert_eq!(engine.snapshot().queue_len, 0);

        // 2) Clearing while Paused must also stay stopped (queue_len == 0).
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![long_id],
                start: 0,
            })
            .unwrap();
        let deadline = Instant::now() + Duration::from_secs(3);
        while engine.snapshot().state != PlaybackState::Playing && Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(15)).await;
        }
        engine.send(EngineCommand::Pause).unwrap();
        let deadline = Instant::now() + Duration::from_secs(2);
        while engine.snapshot().state != PlaybackState::Paused && Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(15)).await;
        }
        engine
            .send(EngineCommand::SetQueue {
                tracks: Vec::new(),
                start: 0,
            })
            .unwrap();
        tokio::time::sleep(Duration::from_millis(300)).await;
        assert_eq!(engine.snapshot().queue_len, 0);

        // 3) Natural end DOES trigger auto-continue and loads the other library track (long_id).
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![short_id],
                start: 0,
            })
            .unwrap();
        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            let s = engine.snapshot();
            if s.track_id == Some(long_id) && s.state == PlaybackState::Playing {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        let roaming = engine.snapshot();
        assert_eq!(roaming.track_id, Some(long_id));
        assert_eq!(roaming.state, PlaybackState::Playing);

        // 4) Clearing and immediately playing a chosen track is never overwritten.
        engine
            .send(EngineCommand::SetQueue {
                tracks: Vec::new(),
                start: 0,
            })
            .unwrap();
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![long_id],
                start: 0,
            })
            .unwrap();
        tokio::time::sleep(Duration::from_millis(300)).await;
        let overridden = engine.snapshot();
        assert_eq!(overridden.track_id, Some(long_id));
        assert_eq!(overridden.state, PlaybackState::Playing);

        watcher.abort();
        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(60)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn should_apply_autoplay_rejects_cleared_ended_or_replaced_queue() {
        let armed = lekis_playback::PlaybackSnapshot {
            state: PlaybackState::Playing,
            repeat: RepeatMode::Off,
            queue_version: 7,
            queue: Arc::from([TrackId(1)]),
            queue_len: 1,
            queue_index: Some(0),
            track_id: Some(TrackId(1)),
            ..Default::default()
        };

        // 正常同版本播放中：允许。
        assert!(should_apply_autoplay(&armed, &armed, true));
        // 关闭开关：拒绝。
        assert!(!should_apply_autoplay(&armed, &armed, false));

        // 用户清空了队列（queue_version 变化且队列为空 + Ended）：必须拒绝，绝不能复活播放。
        let mut cleared = armed.clone();
        cleared.queue_version = 8;
        cleared.queue = Arc::from([]);
        cleared.queue_len = 0;
        cleared.queue_index = None;
        cleared.track_id = None;
        cleared.state = PlaybackState::Ended;
        assert!(!should_apply_autoplay(&armed, &cleared, true));

        // 即使 queue_version 相同，只要已进入 Ended / Idle 或队列已空，也必须拒绝。
        let mut ended_same_ver = armed.clone();
        ended_same_ver.state = PlaybackState::Ended;
        assert!(!should_apply_autoplay(&armed, &ended_same_ver, true));

        let mut idle_same_ver = armed.clone();
        idle_same_ver.state = PlaybackState::Idle;
        assert!(!should_apply_autoplay(&armed, &idle_same_ver, true));

        // 用户换了新队列（queue_version 递增）：必须拒绝，避免旧推荐污染新队列。
        let mut replaced = armed.clone();
        replaced.queue_version = 9;
        replaced.queue = Arc::from([TrackId(99)]);
        replaced.track_id = Some(TrackId(99));
        assert!(!should_apply_autoplay(&armed, &replaced, true));
    }

    #[tokio::test]
    async fn autoplay_watcher_does_not_resurrect_cleared_queue() {
        use lekis_library::{ScannedFile, ScannedTags};
        use lekis_playback::decode::PcmFormat;
        use lekis_playback::output::{AudioOutput, OutputDevice, OutputMode, SampleSource};
        use lekis_playback::session::OutputFactory;
        use lekis_playback::{MediaLocation, MediaSource};
        use std::sync::atomic::AtomicBool;
        use std::time::{Duration, Instant};

        struct HeadlessOutput {
            fmt: PcmFormat,
            stop: Arc<AtomicBool>,
            paused: Arc<AtomicBool>,
            worker: Option<std::thread::JoinHandle<()>>,
        }
        impl AudioOutput for HeadlessOutput {
            fn devices(&self) -> Result<Vec<OutputDevice>> {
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
                let paused = self.paused.clone();
                let fmt = self.fmt;
                self.worker = Some(std::thread::spawn(move || {
                    std::thread::sleep(Duration::from_millis(30));
                    let mut buf = vec![0.0f32; 400];
                    while !stop.load(Ordering::Acquire) {
                        if paused.load(Ordering::Acquire) {
                            std::thread::sleep(Duration::from_millis(10));
                            continue;
                        }
                        source.fill(&mut buf);
                        std::thread::sleep(Duration::from_millis(20));
                    }
                }));
                Ok(fmt)
            }
            fn pause(&mut self) -> Result<()> {
                self.paused.store(true, Ordering::Release);
                Ok(())
            }
            fn resume(&mut self) -> Result<()> {
                self.paused.store(false, Ordering::Release);
                Ok(())
            }
            fn stop(&mut self) -> Result<()> {
                self.stop.store(true, Ordering::Release);
                if let Some(h) = self.worker.take() {
                    let _ = h.join();
                }
                Ok(())
            }
        }
        impl Drop for HeadlessOutput {
            fn drop(&mut self) {
                let _ = self.stop();
            }
        }
        struct HeadlessFactory(PcmFormat);
        impl OutputFactory for HeadlessFactory {
            fn plan_format(
                &self,
                _device_id: Option<&str>,
                _requested: PcmFormat,
            ) -> Result<PcmFormat> {
                Ok(self.0)
            }
            fn create(&self) -> Box<dyn AudioOutput> {
                Box::new(HeadlessOutput {
                    fmt: self.0,
                    stop: Arc::new(AtomicBool::new(false)),
                    paused: Arc::new(AtomicBool::new(false)),
                    worker: None,
                })
            }
            fn default_backend_name(&self) -> &'static str {
                "Headless"
            }
        }

        fn write_pcm_wav(path: &std::path::Path, frames: u32) {
            let sample_rate = 8_000u32;
            let channels = 1u16;
            let bits = 16u16;
            let block_align = channels * (bits / 8);
            let data_len = frames * u32::from(block_align);
            let mut buf = Vec::with_capacity(44 + data_len as usize);
            buf.extend_from_slice(b"RIFF");
            buf.extend_from_slice(&(36 + data_len).to_le_bytes());
            buf.extend_from_slice(b"WAVEfmt ");
            buf.extend_from_slice(&16u32.to_le_bytes());
            buf.extend_from_slice(&1u16.to_le_bytes());
            buf.extend_from_slice(&channels.to_le_bytes());
            buf.extend_from_slice(&sample_rate.to_le_bytes());
            buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes());
            buf.extend_from_slice(&block_align.to_le_bytes());
            buf.extend_from_slice(&bits.to_le_bytes());
            buf.extend_from_slice(b"data");
            buf.extend_from_slice(&data_len.to_le_bytes());
            buf.resize(44 + data_len as usize, 0);
            std::fs::write(path, buf).unwrap();
        }

        let dir = std::env::temp_dir().join(format!(
            "lekis-autoplay-clear-headless-{}-{}",
            std::process::id(),
            now_ms()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let wav_a = dir.join("a.wav");
        let wav_b = dir.join("b.wav");
        write_pcm_wav(&wav_a, 32_000);
        write_pcm_wav(&wav_b, 32_000);

        let library = Library::open(&dir.join("lib.sqlite")).unwrap();
        let src = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Local".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();
        library
            .upsert_scanned(vec![
                ScannedFile {
                    source_id: src,
                    path: "a.wav".into(),
                    size: 64_044,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Alpha".into(),
                        artists: vec!["Same Artist".into()],
                        genres: vec!["Jazz".into()],
                        duration_ms: 4_000,
                        ..Default::default()
                    },
                },
                ScannedFile {
                    source_id: src,
                    path: "b.wav".into(),
                    size: 64_044,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Beta".into(),
                        artists: vec!["Same Artist".into()],
                        genres: vec!["Jazz".into()],
                        duration_ms: 4_000,
                        ..Default::default()
                    },
                },
            ])
            .await
            .unwrap();
        let rows = library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        let a_id = rows.iter().find(|r| r.title == "Alpha").unwrap().id;
        let b_id = rows.iter().find(|r| r.title == "Beta").unwrap().id;

        let (res_tx, mut res_rx) =
            tokio::sync::mpsc::channel::<lekis_playback::engine::ResolveRequest>(16);
        let p_a = wav_a.to_string_lossy().into_owned();
        let p_b = wav_b.to_string_lossy().into_owned();
        tokio::spawn(async move {
            while let Some((tid, reply)) = res_rx.recv().await {
                let path = if tid == a_id {
                    p_a.clone()
                } else {
                    p_b.clone()
                };
                let _ = reply.send(Ok(MediaSource {
                    track_id: tid,
                    location: MediaLocation::CachedFile { path },
                    duration_hint_ms: 4_000,
                    gain_db: None,
                    range_ms: None,
                }));
            }
        });

        let factory = Arc::new(HeadlessFactory(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        }));
        let engine = PlaybackEngine::spawn_with_output_factory(res_tx, None, factory);
        let autoplay_enabled = Arc::new(AtomicBool::new(true));
        let autoplay_notify = Arc::new(tokio::sync::Notify::new());
        let flag = autoplay_enabled.clone();
        let watcher = tokio::spawn(run_autoplay_watcher(
            engine.clone(),
            library.clone(),
            autoplay_notify.clone(),
            move || flag.load(std::sync::atomic::Ordering::Acquire),
        ));

        // 入队 1 首曲目触发 Autoplay 后立刻清空队列：队列必须保持为空，绝不能被异步推荐复活。
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![a_id],
                start: 0,
            })
            .unwrap();
        autoplay_notify.notify_one();
        engine
            .send(EngineCommand::SetQueue {
                tracks: Vec::new(),
                start: 0,
            })
            .unwrap();
        tokio::time::sleep(Duration::from_millis(250)).await;
        assert_eq!(engine.snapshot().queue_len, 0);
        assert_ne!(engine.snapshot().state, PlaybackState::Playing);

        // 正常在队列播放到末尾且未清空时，Autoplay 仍然按预期追加候选曲目 b_id。
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![a_id],
                start: 0,
            })
            .unwrap();
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            if engine.snapshot().queue.contains(&b_id) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert!(engine.snapshot().queue.contains(&b_id));

        watcher.abort();
        let _ = engine.send(EngineCommand::Shutdown);
        tokio::time::sleep(Duration::from_millis(60)).await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Issue #23：本地音源仅在 `addresses[0]` 配置目录而 `root_path == ""` 时，
    /// `start_local_watcher` 必须通过 `effective_local_root()` 成功启动实时目录监听。
    #[tokio::test]
    async fn start_local_watcher_resolves_root_from_addresses_when_root_path_is_empty() {
        let dir =
            std::env::temp_dir().join(format!("lekis-watcher-empty-root-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let music = dir.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let core = crate::LekisCore::new(
            crate::CoreConfig::for_tests(&dir),
            crate::PlatformServices::in_memory(),
        )
        .expect("create core");

        let sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "UI Local".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .expect("add local source");
        assert!(
            core.services.watchers.lock().unwrap().contains_key(&sid),
            "watcher should start when add_source gets empty root_path"
        );

        // 也直接用 root_path == "" 的 SourceConfig 调 register_vfs（覆盖旧库启动恢复路径）。
        // 使用未落库的独立 SourceId，避免与 build_services 后台 list_sources 启动恢复任务竞态。
        let legacy_sid = SourceId(sid.0 + 10_000);
        assert!(!core
            .services
            .watchers
            .lock()
            .unwrap()
            .contains_key(&legacy_sid));
        let legacy_cfg = SourceConfig {
            id: Some(legacy_sid),
            kind: SourceKind::Local,
            name: "UI Local".into(),
            addresses: vec![music.to_string_lossy().into_owned()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        };
        let services = core.services.clone();
        core.run(async move {
            services.register_vfs(&legacy_cfg);
            Ok(())
        })
        .await
        .expect("register_vfs");
        assert!(
            core.services
                .watchers
                .lock()
                .unwrap()
                .contains_key(&legacy_sid),
            "watcher must also start for legacy SourceConfig with empty root_path"
        );
        core.services.forget_source(legacy_sid);
        assert!(!core
            .services
            .watchers
            .lock()
            .unwrap()
            .contains_key(&legacy_sid));

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn build_services_wires_platform_credentials_into_plugin_manager() {
        let dir =
            std::env::temp_dir().join(format!("lekis-runtime-plugin-creds-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let pkg = dir.join("pkg");
        std::fs::create_dir_all(&pkg).unwrap();
        std::fs::write(
            pkg.join("index.js"),
            "export function lyrics() { return null; }\n",
        )
        .unwrap();
        std::fs::write(
            pkg.join("plugin.json"),
            serde_json::json!({
                "id": "dev.lekis.runtime.credtest",
                "name": "Runtime Cred Test",
                "version": "1.0.0",
                "apiVersion": "1.0",
                "minAppVersion": "0.1.0",
                "runtime": "js",
                "entry": "index.js",
                "kinds": ["lyrics"],
                "permissions": {},
                "settings": [
                    { "key": "apiKey", "label": "API Key", "type": "password" }
                ]
            })
            .to_string(),
        )
        .unwrap();

        let platform = crate::PlatformServices::in_memory();
        let creds = platform.credentials.clone();
        let core = crate::LekisCore::new(crate::CoreConfig::for_tests(&dir), platform)
            .expect("create core");
        let plugins = core.services.plugins.clone();
        let library = core.services.library.clone();
        core.run(async move {
            plugins.install(&pkg).await?;
            plugins
                .set_setting("dev.lekis.runtime.credtest", "apiKey", "top-secret")
                .await?;
            Ok(())
        })
        .await
        .expect("install and set plugin password");

        let kv_key = "plugin.setting.dev.lekis.runtime.credtest.apiKey";
        assert_eq!(
            crate::CredentialStore::get(creds.as_ref(), kv_key).as_deref(),
            Some("\"top-secret\"")
        );
        assert_eq!(library.get_setting(kv_key).await.unwrap(), None);

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Issue #28 回归测试：`ScanGuard` 在意外提前 drop（如任务 panic/abort）时必须自动释放
    /// `scan_cancels` 并补发终态 `ScanFailed(Internal)`；若已被新扫描取代则静默退出，绝不误伤新扫描。
    #[test]
    fn scan_guard_raii_cleans_up_on_unexpected_drop_and_ignores_superseded_scan() {
        use crate::events::EventListener;
        use std::sync::Mutex;

        struct Rec(Mutex<Vec<CoreEvent>>);
        impl EventListener for Rec {
            fn on_event(&self, event: CoreEvent) {
                self.0.lock().unwrap().push(event);
            }
        }

        let cancels: ScanCancelMap = Arc::new(Mutex::new(std::collections::HashMap::new()));
        let bus = EventBus::default();
        let rec = Arc::new(Rec(Mutex::new(Vec::new())));
        bus.add(rec.clone());
        let sid = SourceId(42);

        // 1) 未显式调用 finish() 即 drop -> 必须释放槽位并补发 ScanFailed(Internal)
        {
            let _guard = ScanGuard::register_replacing(cancels.clone(), bus.clone(), sid);
            assert!(cancels.lock().unwrap().contains_key(&sid));
        }
        assert!(!cancels.lock().unwrap().contains_key(&sid));
        {
            let evs = rec.0.lock().unwrap();
            assert_eq!(evs.len(), 1);
            assert!(matches!(
                evs[0],
                CoreEvent::ScanFailed {
                    source_id,
                    code: ErrorCode::Internal,
                    ..
                } if source_id == sid
            ));
        }
        rec.0.lock().unwrap().clear();

        // 2) 新扫描取代旧扫描：旧句柄立刻被置取消；旧 guard drop/cancel_finished 不得清除新槽位或发出终态事件。
        let mut old_guard = ScanGuard::register_replacing(cancels.clone(), bus.clone(), sid);
        let mut new_guard = ScanGuard::register_replacing(cancels.clone(), bus.clone(), sid);
        assert!(old_guard.is_cancelled());
        assert!(!new_guard.is_cancelled());

        old_guard.cancel_finished("superseded".into(), true);
        drop(old_guard);
        assert!(
            cancels.lock().unwrap().contains_key(&sid),
            "dropping superseded guard must not remove newer scan registration"
        );
        assert!(
            rec.0.lock().unwrap().is_empty(),
            "superseded scan must not emit terminal events that clobber the active scan"
        );

        new_guard.finish(3, 1, 0);
        drop(new_guard);
        assert!(!cancels.lock().unwrap().contains_key(&sid));
        let evs = rec.0.lock().unwrap();
        assert_eq!(evs.len(), 1);
        assert!(matches!(
            evs[0],
            CoreEvent::ScanFinished {
                source_id,
                added: 3,
                updated: 1,
                removed: 0,
            } if source_id == sid
        ));
    }
}
