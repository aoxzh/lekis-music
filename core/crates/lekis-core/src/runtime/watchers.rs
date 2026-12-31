//! 本地文件夹实时监听、Autoplay / Auto-Continue 后台监听与按需标签水合。

use super::{ScanCancelHandle, ScanGuard, Services};
use crate::settings;
use lekis_library::Library;
use lekis_playback::{EngineCommand, PlaybackEngine, VfsProvider};
use lekis_scanner::{tags::LoftyTagReader, Scanner};
use lekis_types::*;
use std::sync::Arc;
use tokio::runtime::Handle;

impl Services {
    /// LIB-04：启动本地文件夹防抖监听，音频文件增删改后自动执行增量扫描。
    ///
    /// - **尾部防抖重置**：每收到新的文件系统事件即重置 1.5s 计时器，避免大专辑拷贝中途触发多次扫描；
    /// - **扫描去重与取消联动**：与 `scan_cancels` 协调，若同 `source_id` 已有活跃扫描则延迟等待，
    ///   不并发启动重复扫描，同时注册自己的取消句柄以响应 `cancel_scan` / `forget_source`；
    /// - **目录 mtime 剪枝**：缓存已知目录的 mtime 并仅剔除受本次事件影响的脏目录链，
    ///   把完整 `prev.dirs` 传给 `scan_with_options`，未变更的子目录整棵子树直接跳过。
    pub(super) fn start_local_watcher(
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
/// 离线拉取最多 10 首风格/艺人/作曲者/年代相近的曲目通过条件命令 `EngineCommand::AutoplayAppend` 追加。
pub(super) async fn autoplay_watcher(services: Arc<Services>) {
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
        if engine
            .send(EngineCommand::AutoplayAppend {
                expected_queue_version: snap.queue_version,
                tracks: to_append,
            })
            .is_ok()
        {
            tracing::info!(
                target: "core::autoplay",
                seed = %seed,
                appended = count,
                expected_queue_version = snap.queue_version,
                "requested autoplay radio tracks append"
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
pub(super) async fn auto_continue_watcher(services: Arc<Services>) {
    let s = services.clone();
    run_auto_continue_watcher_with_hook(
        services.engine.clone(),
        services.library.clone(),
        move |snap| {
            s.flush_matching_active_stash(snap);
        },
    )
    .await;
}

/// 可独立注入引擎与资料库的 Auto-Continue 监听核心（便于无声卡环境下直接做集成测试）。
#[cfg_attr(not(test), allow(dead_code))]
pub(crate) async fn run_auto_continue_watcher(engine: PlaybackEngine, library: Library) {
    run_auto_continue_watcher_with_hook(engine, library, |_| {}).await;
}

pub(super) async fn run_auto_continue_watcher_with_hook(
    engine: PlaybackEngine,
    library: Library,
    on_before_replace: impl Fn(&lekis_playback::PlaybackSnapshot),
) {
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
        on_before_replace(&latest_snap);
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
pub(super) async fn lazy_tag_hydrator(services: Arc<Services>) {
    let mut rx = services.engine.subscribe();
    let mut attempted: std::collections::HashSet<TrackId> = std::collections::HashSet::new();
    let mut last_track: Option<TrackId> = None;

    while rx.changed().await.is_ok() {
        let (state, track_id) = {
            let snap = rx.borrow();
            (snap.state, snap.track_id)
        };
        // Issue #32：等待曲目真正进入 Playing 状态后再在后台按需补读标签，
        // 避免在初始起播 / WebDAV 加载阶段与 Resolver / open_decoder 争抢同一远端连接。
        if state != PlaybackState::Playing {
            continue;
        }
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
            let mut changed = false;
            if track.duration_ms == 0 {
                if let Ok(files) = s.library.track_files(track_id).await {
                    if let Some(file) = files
                        .into_iter()
                        .find(|f| f.source_kind.is_filesystem() && !f.path.is_empty())
                    {
                        if let (Some(vfs_path), Ok(vfs)) = (
                            lekis_vfs::VfsPath::parse(&file.path),
                            s.vfs_provider.get_vfs(file.source_id).await,
                        ) {
                            if let Ok(meta) = vfs.stat(&vfs_path).await {
                                if meta.size > 0 {
                                    if let Ok(tags) = s
                                        .scanner
                                        .read_file_tags(vfs.as_ref(), &vfs_path, meta.size)
                                        .await
                                    {
                                        if tags.duration_ms > 0
                                            && s.library
                                                .hydrate_track_tags_in_place(
                                                    track_id,
                                                    file.source_id,
                                                    file.path,
                                                    tags,
                                                )
                                                .await
                                                .unwrap_or(false)
                                        {
                                            changed = true;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // WebDAV / 快速入库 / 跳过扫后内嵌封面的 NAS 曲目在首次起播时按需补齐单曲侧车或内嵌封面。
            if s.library
                .effective_artwork_id(track_id)
                .await
                .ok()
                .flatten()
                .is_none()
                && crate::artwork_local::find_and_store_on_playback(&s, track_id)
                    .await
                    .unwrap_or(false)
            {
                changed = true;
            }
            if changed {
                s.emit_library_changed();
            }
        });
    }
}

/// 尝试为本地监听扫描认领 `source_id` 槽位；若该音源已有活跃扫描进行中返回 `None`。
pub(super) fn try_claim_watcher_scan(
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
pub(super) fn release_watcher_scan(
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
pub(super) fn record_dirty_dirs(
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

pub(super) fn relative_to_vfs_str(rel: &std::path::Path) -> Option<String> {
    let mut parts = Vec::new();
    for comp in rel.components() {
        if let std::path::Component::Normal(seg) = comp {
            parts.push(seg.to_str()?);
        }
    }
    Some(parts.join("/"))
}

/// 启动本地监听时初始化已知目录 mtime 快照（优先共享索引，再补齐本地库已入库文件所在的目录）。
pub(super) async fn seed_cached_dir_mtimes(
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
pub(super) async fn refresh_cached_dir_mtimes<'a>(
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
