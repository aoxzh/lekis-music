//! 本地 / NAS 侧车封面与内嵌封面补填（ENR-01）。
//!
//! 扫描只读头尾、不碰封面，所以扫描结束后单独跑一遍：
//! - 同一目录只 `list_dir` 一次并缓存，避免对 NAS 发出大量逐文件 `stat` 请求；
//! - 优先匹配 `<歌曲名>.{jpg,jpeg,png,webp}`，再匹配同目录及上一级目录的
//!   `cover.*` / `folder.*` / `front.*` / `album.*` / `albumart.*` / `artwork.*`（不区分大小写）；
//! - 仅在本地磁盘（[`IngestMode::SidecarAndEmbedded`]）回退读取音频文件内嵌封面；
//!   网络共享（[`IngestMode::SidecarOnly`]）只读轻量侧车图，避免对 NAS 发起成百上千次大块读取。

use crate::enrich::{self, ArtworkTarget};
use crate::lyrics_local::vfs_for;
use crate::runtime::ScanCancelHandle;
use crate::Services;
use futures_util::stream::{self, StreamExt};
use lekis_library::ArtworkCandidateCursor;
use lekis_scanner::{run_cancellable_io, SCAN_IO_TIMEOUT};
use lekis_types::{
    ArtworkId, CoreEvent, ErrorCode, LekisError, LibraryScope, Result, ScanPhase, SourceId,
    SourceKind, TrackId,
};
use lekis_vfs::{partial, EntryKind, Vfs, VfsPath};
use std::collections::HashMap;
use std::sync::Arc;

/// 封面扫描单页批大小：既保持有界内存，又支持全库任意规模专辑分页扫描（Issue #29）。
const ARTWORK_BATCH_SIZE: usize = 256;

/// 一张侧车封面允许的最大字节数（和补全的下载上限一致）。
const MAX_SIDECAR_BYTES: u64 = 16 * 1024 * 1024;

/// 内嵌封面读取的初始 / 回退窗口。FLAC / ID3v2 的封面通常在文件头部；
/// MP4 的 `moov` 可能在尾部，所以尾部也要留足。
const HEAD_WINDOW: u64 = 4 * 1024 * 1024;
const TAIL_WINDOW: u64 = 4 * 1024 * 1024;
const HEAD_WINDOW_RETRY: u64 = 12 * 1024 * 1024;
const TAIL_WINDOW_RETRY: u64 = 12 * 1024 * 1024;
/// NAS 源每张专辑只对首曲做一次轻量头尾试读（避免读整张专辑所有文件，也能省去联网补全）。
const HEAD_WINDOW_NAS: u64 = 2 * 1024 * 1024;
const TAIL_WINDOW_NAS: u64 = 512 * 1024;

/// 常见侧车封面文件名（小写规范名，匹配时统一忽略 ASCII 大小写）。
pub(crate) const SIDECAR_NAMES_LOWER: &[&str] = &[
    "cover.jpg",
    "cover.jpeg",
    "cover.png",
    "cover.webp",
    "folder.jpg",
    "folder.jpeg",
    "folder.png",
    "folder.webp",
    "front.jpg",
    "front.jpeg",
    "front.png",
    "front.webp",
    "album.jpg",
    "album.jpeg",
    "album.png",
    "album.webp",
    "albumart.jpg",
    "albumart.jpeg",
    "albumart.png",
    "artwork.jpg",
    "artwork.jpeg",
    "artwork.png",
    "artwork.webp",
];

/// 单曲专用封面扩展名（小写规范名，匹配时忽略 ASCII 大小写）。
pub(crate) const TRACK_COVER_EXTS_LOWER: &[&str] = &["jpg", "jpeg", "png", "webp"];

/// 扫描后封面回填模式。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum IngestMode {
    /// 本地磁盘：侧车封面优先，找不到时再读音频内嵌封面。
    SidecarAndEmbedded,
    /// NAS 网络共享：仅读取轻量侧车封面，不做音频大块头尾读取。
    SidecarOnly,
}

/// 目录中的一个普通文件摘要（供封面、歌词、`.lekis-meta.json` 共用）。
#[derive(Debug, Clone)]
pub(crate) struct DirFile {
    /// 原始文件名（保留大小写，用于区分大小写的文件系统 / WebDAV）。
    pub(crate) name: String,
    /// 小写文件名（用于跨平台不区分大小写匹配）。
    pub(crate) lower: String,
    /// 文件大小（字节）。
    pub(crate) size: u64,
}

/// 按目录缓存的 `list_dir` 结果，单次扫描 / 回填内每个目录最多列一次。
#[derive(Debug, Default)]
pub(crate) struct DirListingCache {
    entries: HashMap<String, Option<Vec<DirFile>>>,
}

impl DirListingCache {
    pub(crate) fn new() -> Self {
        Self::default()
    }

    /// 用扫描遍历阶段顺带采集的目录非音频文件预填缓存，避免扫后回填再发一轮 `list_dir` / `PROPFIND`。
    pub(crate) fn seed(&mut self, dir_files: HashMap<String, Vec<lekis_scanner::SidecarEntry>>) {
        for (dir, files) in dir_files {
            let mapped = files
                .into_iter()
                .map(|entry| {
                    let lower = entry.name.to_ascii_lowercase();
                    DirFile {
                        name: entry.name,
                        lower,
                        size: entry.size,
                    }
                })
                .collect();
            self.entries.insert(dir, Some(mapped));
        }
    }

    /// 把遍历阶段失败的目录提前记为 `None`，避免扫后回填重复请求不可达目录。
    pub(crate) fn seed_failed(&mut self, dirs: &[VfsPath]) {
        for dir in dirs {
            self.entries.entry(dir.as_str().to_string()).or_insert(None);
        }
    }

    /// 某目录是否已在缓存中（命中过 `seed` 或之前已列举过）。
    pub(crate) fn contains_dir(&self, dir: &str) -> bool {
        self.entries.contains_key(dir)
    }

    pub(crate) async fn get(&mut self, vfs: &dyn Vfs, dir: &VfsPath) -> Option<&[DirFile]> {
        self.get_cancellable(vfs, dir, None).await.ok().flatten()
    }

    pub(crate) async fn get_cancellable(
        &mut self,
        vfs: &dyn Vfs,
        dir: &VfsPath,
        cancel: Option<&ScanCancelHandle>,
    ) -> Result<Option<&[DirFile]>> {
        let key = dir.as_str().to_string();
        if !self.entries.contains_key(&key) {
            let cancel_flag = cancel.map(|c| c.flag.as_ref());
            let cancel_notify = cancel.map(|c| c.notify.as_ref());
            let listed = match run_cancellable_io(
                vfs.list_dir(dir),
                cancel_flag,
                cancel_notify,
                SCAN_IO_TIMEOUT,
            )
            .await
            {
                Ok(items) => {
                    let files = items
                        .into_iter()
                        .filter(|entry| matches!(entry.meta.kind, EntryKind::File))
                        .filter_map(|entry| {
                            let name = entry.path.file_name()?.to_string();
                            let lower = name.to_ascii_lowercase();
                            Some(DirFile {
                                name,
                                lower,
                                size: entry.meta.size,
                            })
                        })
                        .collect();
                    Some(files)
                }
                Err(error) if error.code == ErrorCode::Cancelled => return Err(error),
                Err(error) => {
                    tracing::debug!(
                        target: "core",
                        dir = %dir,
                        error = %error,
                        "listing directory for sidecars failed"
                    );
                    None
                }
            };
            self.entries.insert(key.clone(), listed);
        }
        Ok(self.entries.get(&key).and_then(|v| v.as_deref()))
    }
}

pub(crate) fn find_file_ci<'a>(files: &'a [DirFile], target_lower: &str) -> Option<&'a DirFile> {
    files.iter().find(|f| f.lower == target_lower)
}

#[derive(Debug, Clone)]
struct MatchedCover {
    path: VfsPath,
    size: u64,
    is_track_specific: bool,
}

async fn resolve_sidecar_cover(
    vfs: &dyn Vfs,
    audio: &VfsPath,
    cache: &mut DirListingCache,
) -> Option<MatchedCover> {
    resolve_sidecar_cover_cancellable(vfs, audio, cache, false, None)
        .await
        .ok()
        .flatten()
}

async fn resolve_sidecar_cover_cancellable(
    vfs: &dyn Vfs,
    audio: &VfsPath,
    cache: &mut DirListingCache,
    only_cached_dirs: bool,
    cancel: Option<&ScanCancelHandle>,
) -> Result<Option<MatchedCover>> {
    let dir = audio.parent().unwrap_or_else(VfsPath::root);
    if only_cached_dirs && !cache.contains_dir(dir.as_str()) {
        return Ok(None);
    }
    if let Some(files) = cache.get_cancellable(vfs, &dir, cancel).await? {
        if let Some(file_name) = audio.file_name() {
            if let Some((stem, _)) = file_name.rsplit_once('.') {
                let stem_lower = stem.to_ascii_lowercase();
                for ext in TRACK_COVER_EXTS_LOWER {
                    let candidate = format!("{stem_lower}.{ext}");
                    if let Some(found) = find_file_ci(files, &candidate) {
                        if (1..=MAX_SIDECAR_BYTES).contains(&found.size) {
                            return Ok(Some(MatchedCover {
                                path: dir.join(&found.name),
                                size: found.size,
                                is_track_specific: true,
                            }));
                        }
                    }
                }
            }
        }
        for name in SIDECAR_NAMES_LOWER {
            if let Some(found) = find_file_ci(files, name) {
                if (1..=MAX_SIDECAR_BYTES).contains(&found.size) {
                    return Ok(Some(MatchedCover {
                        path: dir.join(&found.name),
                        size: found.size,
                        is_track_specific: false,
                    }));
                }
            }
        }
    }
    // 多碟专辑的封面经常放在上一级目录（如 `album/disc1/track.flac` → `album/cover.jpg`）。
    // 开启 `only_cached_dirs`（选择性/增量扫描）时仅检查已缓存的父目录，绝不向范围外发起新的 `list_dir`。
    if !dir.is_root() {
        if let Some(parent) = dir.parent() {
            if !only_cached_dirs || cache.contains_dir(parent.as_str()) {
                if let Some(files) = cache.get_cancellable(vfs, &parent, cancel).await? {
                    for name in SIDECAR_NAMES_LOWER {
                        if let Some(found) = find_file_ci(files, name) {
                            if (1..=MAX_SIDECAR_BYTES).contains(&found.size) {
                                return Ok(Some(MatchedCover {
                                    path: parent.join(&found.name),
                                    size: found.size,
                                    is_track_specific: false,
                                }));
                            }
                        }
                    }
                }
            }
        }
    }
    Ok(None)
}

async fn read_cover_bytes(vfs: &dyn Vfs, matched: &MatchedCover) -> Option<Vec<u8>> {
    read_cover_bytes_cancellable(vfs, matched, None)
        .await
        .ok()
        .flatten()
}

async fn read_cover_bytes_cancellable(
    vfs: &dyn Vfs,
    matched: &MatchedCover,
    cancel: Option<&ScanCancelHandle>,
) -> Result<Option<Vec<u8>>> {
    let cancel_flag = cancel.map(|c| c.flag.as_ref());
    let cancel_notify = cancel.map(|c| c.notify.as_ref());
    match run_cancellable_io(
        vfs.read_range(&matched.path, 0..matched.size),
        cancel_flag,
        cancel_notify,
        SCAN_IO_TIMEOUT,
    )
    .await
    {
        Ok(bytes) if !bytes.is_empty() => Ok(Some(bytes.to_vec())),
        Ok(_) => Ok(None),
        Err(e) if e.code == ErrorCode::Cancelled => Err(e),
        Err(e) => {
            tracing::debug!(
                target: "core",
                path = %matched.path,
                error = %e,
                "sidecar cover read failed"
            );
            Ok(None)
        }
    }
}

enum ArtworkJob {
    /// 多个候选共享同一张侧车封面：只下载并编码一次，再把 `ArtworkId` 复用到同组其余候选。
    SidecarGroup {
        key: String,
        matched: MatchedCover,
        items: Vec<(VfsPath, ArtworkTarget)>,
    },
    /// 无侧车封面时从音频文件提取内嵌封面。
    Embedded {
        path: VfsPath,
        target: ArtworkTarget,
    },
}

async fn attach_existing_artwork(
    library: &lekis_library::Library,
    target: ArtworkTarget,
    art_id: ArtworkId,
) -> bool {
    let mut attached = false;
    if let Some(track_id) = target.track_id {
        if library
            .set_track_artwork(track_id, Some(art_id))
            .await
            .is_ok()
        {
            attached = true;
        }
    }
    if let Some(album_id) = target.album_id {
        if library
            .get_album(album_id)
            .await
            .ok()
            .is_some_and(|a| a.artwork_id.is_none())
            && library
                .set_album_artwork(album_id, Some(art_id))
                .await
                .is_ok()
        {
            attached = true;
        }
    }
    attached
}

/// 给一个源补全全部缺失的封面（键集分页、复用 `cache` 减少 `list_dir` 次数、页内有界并发下载编码，无 2000 数量上限）。
///
/// 当 `only_cached_dirs` 为真（增量追加或选择性扫描）时，仅处理本次遍历已缓存目录内的候选，
/// 避免对扫描范围外目录发起额外的 `list_dir` / `PROPFIND`。
/// 返回成功补上的数量；若扫描在途中被取消，会先完成已入库封面的过期待确认清理，再返回 `Err(Cancelled)`。
#[allow(clippy::too_many_arguments)]
pub(crate) async fn ingest_missing_with_cache(
    services: Arc<Services>,
    source_id: SourceId,
    source_kind: SourceKind,
    vfs: Arc<dyn Vfs>,
    mode: IngestMode,
    fast_mode: bool,
    only_cached_dirs: bool,
    cancel: Option<&ScanCancelHandle>,
    cache: &mut DirListingCache,
) -> Result<usize> {
    if cancel.is_some_and(ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }
    let mut total = services.library.count_artwork_candidates(source_id).await?;
    if total == 0 {
        return Ok(0);
    }
    tracing::info!(
        target: "core",
        %source_id,
        ?mode,
        candidates = total,
        only_cached_dirs,
        "looking for source artwork"
    );
    services.events.emit(CoreEvent::ScanProgress {
        source_id,
        phase: ScanPhase::Artwork,
        done: 0,
        total: Some(total),
    });

    // WebDAV（常见为 Alist / 远程网盘）扫后默认只收轻量侧车封面，避免批量拉取 2.5MB/专辑 内嵌封面造成限流和长时间卡顿；
    // 仅当用户显式把 `scan.nas_embedded_artwork` 设为 `"true"` 且非快速入库模式时才在扫后批量提取内嵌封面。
    // 局域网 SMB / NFS / SFTP 维持既有默认策略（非 `"false"` 且非快速入库模式时提取）。
    let raw_nas_embedded = services
        .library
        .get_setting(crate::enrich_providers::SETTING_NAS_EMBEDDED_ARTWORK)
        .await
        .ok()
        .flatten();
    let nas_embedded_enabled = if fast_mode {
        false
    } else if source_kind == SourceKind::WebDav {
        raw_nas_embedded.as_deref() == Some("true")
    } else {
        raw_nas_embedded.as_deref() != Some("false")
    };

    let suggested = vfs.capabilities().suggested_concurrency;
    let concurrency = if suggested == 0 {
        4
    } else {
        suggested.clamp(1, 8)
    };

    let mut ingested = 0usize;
    let mut seen = 0u64;
    let mut next_progress = 4u64;
    let mut next_catalog_notify = 8usize;
    let mut cancelled = false;
    let mut cursor: Option<ArtworkCandidateCursor> = None;
    // 同一张 `cover.jpg` 被多个候选（如多碟/单曲目录）命中时，跨页也只下载并解码一次。
    let mut path_artwork: HashMap<String, ArtworkId> = HashMap::new();

    'pages: loop {
        if cancel.is_some_and(ScanCancelHandle::is_cancelled) {
            cancelled = true;
            break;
        }
        let candidates = services
            .library
            .artwork_candidates_page(source_id, cursor, ARTWORK_BATCH_SIZE)
            .await?;
        if candidates.is_empty() {
            break;
        }
        // 严格推进键集游标：即使本批内有专辑无封面或解码失败，下一批绝不会再次命中它们。
        cursor = candidates
            .last()
            .map(ArtworkCandidateCursor::from_candidate);

        let mut sidecar_order: Vec<String> = Vec::new();
        let mut sidecar_groups: HashMap<String, (MatchedCover, Vec<(VfsPath, ArtworkTarget)>)> =
            HashMap::new();
        let mut embedded_jobs: Vec<ArtworkJob> = Vec::new();

        for candidate in candidates {
            if cancel.is_some_and(ScanCancelHandle::is_cancelled) {
                cancelled = true;
                break 'pages;
            }
            let Some(path) = VfsPath::parse(&candidate.path) else {
                seen += 1;
                continue;
            };
            if only_cached_dirs {
                let dir = path.parent().unwrap_or_else(VfsPath::root);
                if !cache.contains_dir(dir.as_str()) {
                    seen += 1;
                    continue;
                }
            }

            let matched = match resolve_sidecar_cover_cancellable(
                vfs.as_ref(),
                &path,
                cache,
                only_cached_dirs,
                cancel,
            )
            .await
            {
                Ok(m) => m,
                Err(e) if e.code == ErrorCode::Cancelled => {
                    cancelled = true;
                    break 'pages;
                }
                Err(_) => None,
            };

            if let Some(matched) = matched {
                let is_track_specific_sidecar = matched.is_track_specific;
                let target = ArtworkTarget {
                    track_id: (is_track_specific_sidecar || candidate.album_id.is_none())
                        .then_some(candidate.track_id),
                    album_id: (!is_track_specific_sidecar)
                        .then_some(candidate.album_id)
                        .flatten(),
                    replace_album: false,
                };
                let key = matched.path.as_str().to_string();
                if let Some(&art_id) = path_artwork.get(&key) {
                    if attach_existing_artwork(&services.library, target, art_id).await {
                        ingested += 1;
                        if ingested >= next_catalog_notify {
                            services.events.emit(CoreEvent::LibraryChanged {
                                scope: LibraryScope::Catalog,
                            });
                            next_catalog_notify = ingested + 8;
                        }
                    }
                    seen += 1;
                    continue;
                }
                match sidecar_groups.get_mut(&key) {
                    Some((_, items)) => items.push((path, target)),
                    None => {
                        sidecar_order.push(key.clone());
                        sidecar_groups.insert(key, (matched, vec![(path, target)]));
                    }
                }
                continue;
            }

            if mode == IngestMode::SidecarAndEmbedded
                || (nas_embedded_enabled && candidate.album_id.is_some())
            {
                let target = ArtworkTarget {
                    track_id: candidate.album_id.is_none().then_some(candidate.track_id),
                    album_id: candidate.album_id,
                    replace_album: false,
                };
                embedded_jobs.push(ArtworkJob::Embedded { path, target });
            } else {
                seen += 1;
            }
        }

        if seen > total {
            total = seen;
        }
        if seen >= next_progress {
            services.events.emit(CoreEvent::ScanProgress {
                source_id,
                phase: ScanPhase::Artwork,
                done: seen,
                total: Some(total),
            });
            next_progress = seen + 4;
        }

        let mut jobs: Vec<ArtworkJob> =
            Vec::with_capacity(sidecar_order.len() + embedded_jobs.len());
        for key in sidecar_order {
            if let Some((matched, items)) = sidecar_groups.remove(&key) {
                jobs.push(ArtworkJob::SidecarGroup {
                    key,
                    matched,
                    items,
                });
            }
        }
        jobs.extend(embedded_jobs);

        if jobs.is_empty() {
            continue;
        }

        // 页内按协议建议并发度（1..=8）并发拉取与 WebP 编码，同时响应取消信号立即中断挂起请求。
        let mut work = stream::iter(jobs)
            .map(|job| {
                let services = services.clone();
                let vfs = vfs.clone();
                async move {
                    if cancel.is_some_and(ScanCancelHandle::is_cancelled) {
                        return (0u64, 0usize, None, true);
                    }
                    match job {
                        ArtworkJob::SidecarGroup {
                            key,
                            matched,
                            items,
                        } => {
                            let count = items.len() as u64;
                            let bytes =
                                match read_cover_bytes_cancellable(vfs.as_ref(), &matched, cancel)
                                    .await
                                {
                                    Ok(Some(bytes)) => bytes,
                                    Ok(None) => return (count, 0, None, false),
                                    Err(e) if e.code == ErrorCode::Cancelled => {
                                        return (0, 0, None, true);
                                    }
                                    Err(_) => return (count, 0, None, false),
                                };
                            if cancel.is_some_and(ScanCancelHandle::is_cancelled) {
                                return (0, 0, None, true);
                            }
                            let Some((first_path, first_target)) = items.first() else {
                                return (count, 0, None, false);
                            };
                            match enrich::store_artwork_bytes_batch_item(
                                &services.config.cache_dir,
                                &services.library,
                                *first_target,
                                bytes,
                                "sidecar",
                            )
                            .await
                            {
                                Ok(art_id) => {
                                    let mut added = 1usize;
                                    for (_, extra_target) in items.iter().skip(1) {
                                        if attach_existing_artwork(
                                            &services.library,
                                            *extra_target,
                                            art_id,
                                        )
                                        .await
                                        {
                                            added += 1;
                                        }
                                    }
                                    (count, added, Some((key, art_id)), false)
                                }
                                Err(e) => {
                                    tracing::warn!(
                                        target: "core",
                                        path = %first_path.as_str(),
                                        error = %e,
                                        "local artwork ingest failed"
                                    );
                                    (count, 0, None, false)
                                }
                            }
                        }
                        ArtworkJob::Embedded { path, target } => {
                            let bytes = if mode == IngestMode::SidecarAndEmbedded {
                                match read_embedded_cancellable(vfs.as_ref(), &path, cancel).await {
                                    Ok(Some(bytes)) => bytes,
                                    Ok(None) => return (1, 0, None, false),
                                    Err(e) if e.code == ErrorCode::Cancelled => {
                                        return (0, 0, None, true);
                                    }
                                    Err(_) => return (1, 0, None, false),
                                }
                            } else {
                                match read_embedded_once_cancellable(
                                    vfs.as_ref(),
                                    &path,
                                    HEAD_WINDOW_NAS,
                                    TAIL_WINDOW_NAS,
                                    cancel,
                                )
                                .await
                                {
                                    Ok(Some(bytes)) => bytes,
                                    Ok(None) => return (1, 0, None, false),
                                    Err(e) if e.code == ErrorCode::Cancelled => {
                                        return (0, 0, None, true);
                                    }
                                    Err(_) => return (1, 0, None, false),
                                }
                            };
                            if cancel.is_some_and(ScanCancelHandle::is_cancelled) {
                                return (0, 0, None, true);
                            }
                            match enrich::store_artwork_bytes_batch_item(
                                &services.config.cache_dir,
                                &services.library,
                                target,
                                bytes,
                                "embedded",
                            )
                            .await
                            {
                                Ok(_) => (1, 1, None, false),
                                Err(e) => {
                                    tracing::warn!(
                                        target: "core",
                                        path = %path.as_str(),
                                        error = %e,
                                        "local artwork ingest failed"
                                    );
                                    (1, 0, None, false)
                                }
                            }
                        }
                    }
                }
            })
            .buffer_unordered(concurrency);

        while let Some((processed, added, stored_sidecar, job_cancelled)) = work.next().await {
            if let Some((key, art_id)) = stored_sidecar {
                path_artwork.insert(key, art_id);
            }
            seen += processed;
            if seen > total {
                total = seen;
            }
            ingested += added;
            if seen >= next_progress || seen == total {
                services.events.emit(CoreEvent::ScanProgress {
                    source_id,
                    phase: ScanPhase::Artwork,
                    done: seen,
                    total: Some(total),
                });
                next_progress = seen + 4;
            }
            if ingested >= next_catalog_notify {
                services.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
                next_catalog_notify = ingested + 8;
            }
            if job_cancelled || cancel.is_some_and(ScanCancelHandle::is_cancelled) {
                cancelled = true;
                drop(work);
                break 'pages;
            }
        }
    }

    if !cancelled && seen > 0 {
        let final_total = total.max(seen);
        services.events.emit(CoreEvent::ScanProgress {
            source_id,
            phase: ScanPhase::Artwork,
            done: seen,
            total: Some(final_total),
        });
    }

    if ingested > 0 {
        // 整批结束后统一清理一次过期的待确认封面候选，消除逐专辑写事务的 O(N²) 开销。
        let _ = services.library.dismiss_stale_artwork_candidates().await;
        services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
        tracing::info!(target: "core", %source_id, ?mode, ingested, "source artwork ingested");
    }
    if cancelled || cancel.is_some_and(ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }
    Ok(ingested)
}

/// 在发起在线封面补全前，先尝试从本地或 NAS 目录读取已存在的侧车封面（本地磁盘也回退内嵌封面）。
///
/// 命中并入库后返回 `Ok(true)`，避免 B 设备重复请求在线 API。
pub(crate) async fn find_and_store_for_track(
    services: &Arc<Services>,
    track_id: TrackId,
) -> Result<bool> {
    if services
        .library
        .effective_artwork_id(track_id)
        .await?
        .is_some()
    {
        return Ok(false);
    }
    let track = services.library.get_track(track_id).await?;
    let files = services.library.track_files(track_id).await?;
    let mut cache = DirListingCache::new();
    for file in files {
        if !file.source_kind.is_filesystem() || file.path.is_empty() {
            continue;
        }
        let Some(path) = VfsPath::parse(&file.path) else {
            continue;
        };
        let Some(vfs) = vfs_for(services, file.source_id).await else {
            continue;
        };
        if let Some(matched) = resolve_sidecar_cover(vfs.as_ref(), &path, &mut cache).await {
            if let Some(bytes) = read_cover_bytes(vfs.as_ref(), &matched).await {
                let target = ArtworkTarget {
                    track_id: (matched.is_track_specific || track.album_id.is_none())
                        .then_some(track_id),
                    album_id: (!matched.is_track_specific)
                        .then_some(track.album_id)
                        .flatten(),
                    replace_album: false,
                };
                if enrich::store_artwork_bytes(
                    &services.config.cache_dir,
                    &services.library,
                    target,
                    bytes,
                    "sidecar",
                )
                .await
                .is_ok()
                {
                    return Ok(true);
                }
            }
        }
        let nas_embedded_enabled = services
            .library
            .get_setting(crate::enrich_providers::SETTING_NAS_EMBEDDED_ARTWORK)
            .await
            .ok()
            .flatten()
            .is_none_or(|v| v != "false");
        let embedded = if file.source_kind == SourceKind::Local {
            read_embedded(vfs.as_ref(), &path).await
        } else if nas_embedded_enabled {
            read_embedded_once(vfs.as_ref(), &path, HEAD_WINDOW_NAS, TAIL_WINDOW_NAS).await
        } else {
            None
        };
        if let Some(bytes) = embedded {
            let target = ArtworkTarget {
                track_id: track.album_id.is_none().then_some(track_id),
                album_id: track.album_id,
                replace_album: false,
            };
            if enrich::store_artwork_bytes(
                &services.config.cache_dir,
                &services.library,
                target,
                bytes,
                "embedded",
            )
            .await
            .is_ok()
            {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

/// 供导出等功能按单文件读取侧车封面（单曲专用 → 同目录 → 上一级目录）。
pub(super) async fn load_sidecar_cover(vfs: &dyn Vfs, path: &VfsPath) -> Option<Vec<u8>> {
    let mut cache = DirListingCache::new();
    let matched = resolve_sidecar_cover(vfs, path, &mut cache).await?;
    read_cover_bytes(vfs, &matched).await
}

/// 先找单曲专用封面，再找目录侧车封面，最后读内嵌封面。
#[cfg(test)]
async fn load_cover(vfs: &dyn Vfs, path: &VfsPath) -> Option<(Vec<u8>, &'static str)> {
    if let Some(bytes) = load_sidecar_cover(vfs, path).await {
        return Some((bytes, "sidecar"));
    }
    read_embedded(vfs, path)
        .await
        .map(|bytes| (bytes, "embedded"))
}

async fn read_embedded_once(
    vfs: &dyn Vfs,
    path: &VfsPath,
    head: u64,
    tail: u64,
) -> Option<Vec<u8>> {
    read_embedded_once_cancellable(vfs, path, head, tail, None)
        .await
        .ok()
        .flatten()
}

async fn read_embedded_once_cancellable(
    vfs: &dyn Vfs,
    path: &VfsPath,
    head: u64,
    tail: u64,
    cancel: Option<&ScanCancelHandle>,
) -> Result<Option<Vec<u8>>> {
    let cancel_flag = cancel.map(|c| c.flag.as_ref());
    let cancel_notify = cancel.map(|c| c.notify.as_ref());
    let meta = match run_cancellable_io(vfs.stat(path), cancel_flag, cancel_notify, SCAN_IO_TIMEOUT)
        .await
    {
        Ok(m) => m,
        Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
        Err(_) => return Ok(None),
    };
    if !matches!(meta.kind, EntryKind::File) || meta.size == 0 {
        return Ok(None);
    }
    let data = match run_cancellable_io(
        partial::read_head_tail(vfs, path, meta.size, head, tail),
        cancel_flag,
        cancel_notify,
        SCAN_IO_TIMEOUT,
    )
    .await
    {
        Ok(d) => d,
        Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
        Err(_) => return Ok(None),
    };
    match lekis_scanner::tags::read_cover_art(path, &data) {
        Ok(Some(bytes)) if !bytes.is_empty() => Ok(Some(bytes)),
        _ => Ok(None),
    }
}

async fn read_embedded(vfs: &dyn Vfs, path: &VfsPath) -> Option<Vec<u8>> {
    read_embedded_cancellable(vfs, path, None)
        .await
        .ok()
        .flatten()
}

async fn read_embedded_cancellable(
    vfs: &dyn Vfs,
    path: &VfsPath,
    cancel: Option<&ScanCancelHandle>,
) -> Result<Option<Vec<u8>>> {
    let cancel_flag = cancel.map(|c| c.flag.as_ref());
    let cancel_notify = cancel.map(|c| c.notify.as_ref());
    let meta = match run_cancellable_io(vfs.stat(path), cancel_flag, cancel_notify, SCAN_IO_TIMEOUT)
        .await
    {
        Ok(m) => m,
        Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
        Err(_) => return Ok(None),
    };
    if !matches!(meta.kind, EntryKind::File) || meta.size == 0 {
        return Ok(None);
    }

    for (head, tail) in [
        (HEAD_WINDOW, TAIL_WINDOW),
        (HEAD_WINDOW_RETRY, TAIL_WINDOW_RETRY),
    ] {
        let data = match run_cancellable_io(
            partial::read_head_tail(vfs, path, meta.size, head, tail),
            cancel_flag,
            cancel_notify,
            SCAN_IO_TIMEOUT,
        )
        .await
        {
            Ok(d) => d,
            Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
            Err(_) => continue,
        };
        match lekis_scanner::tags::read_cover_art(path, &data) {
            Ok(Some(bytes)) if !bytes.is_empty() => return Ok(Some(bytes)),
            Ok(_) => return Ok(None),
            Err(e) => {
                tracing::debug!(
                    target: "core",
                    path = %path,
                    error = %e,
                    "embedded cover parse failed, retrying with a larger window"
                );
            }
        }
    }
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use lekis_vfs::local::LocalVfs;

    #[tokio::test]
    async fn sidecar_cover_wins_over_embedded_lookup() {
        let dir = std::env::temp_dir().join(format!(
            "lekis-sidecar-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(dir.join("album")).unwrap();
        std::fs::write(dir.join("album/cover.jpg"), b"sidecar-bytes").unwrap();
        let vfs = LocalVfs::new(&dir).unwrap();
        let path = VfsPath::parse("album/track.flac").unwrap();

        let (bytes, source) = load_cover(&vfs, &path).await.unwrap();
        assert_eq!(source, "sidecar");
        assert_eq!(bytes, b"sidecar-bytes");

        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[tokio::test]
    async fn sidecar_cover_matches_case_insensitively_and_webp() {
        let dir = std::env::temp_dir().join(format!(
            "lekis-sidecar-ci-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(dir.join("album")).unwrap();
        std::fs::write(dir.join("album/COVER.WEBP"), b"webp-bytes").unwrap();
        let vfs = LocalVfs::new(&dir).unwrap();
        let path = VfsPath::parse("album/track.flac").unwrap();

        let (bytes, source) = load_cover(&vfs, &path).await.unwrap();
        assert_eq!(source, "sidecar");
        assert_eq!(bytes, b"webp-bytes");

        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[tokio::test]
    async fn sidecar_cover_can_live_one_level_up() {
        let dir = std::env::temp_dir().join(format!(
            "lekis-sidecar-parent-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(dir.join("album/disc1")).unwrap();
        std::fs::write(dir.join("album/cover.jpg"), b"parent-bytes").unwrap();
        let vfs = LocalVfs::new(&dir).unwrap();
        let path = VfsPath::parse("album/disc1/track.flac").unwrap();

        let (bytes, source) = load_cover(&vfs, &path).await.unwrap();
        assert_eq!(source, "sidecar");
        assert_eq!(bytes, b"parent-bytes");

        std::fs::remove_dir_all(&dir).unwrap();
    }

    fn tiny_jpeg_bytes() -> Vec<u8> {
        let img =
            image::RgbImage::from_fn(4, 4, |x, y| image::Rgb([x as u8 * 40, y as u8 * 40, 120]));
        let mut out = Vec::new();
        image::DynamicImage::ImageRgb8(img)
            .write_to(
                &mut std::io::Cursor::new(&mut out),
                image::ImageFormat::Jpeg,
            )
            .unwrap();
        out
    }

    /// Issue #29 回归测试：`ingest_missing_with_cache` 跨多个分页批次处理全部专辑
    /// （超过单页 `ARTWORK_BATCH_SIZE = 256`），对无封面 / 坏图专辑不死循环，进度准确报告全库总数。
    #[tokio::test]
    async fn ingest_missing_paginates_across_multiple_batches_without_infinite_retry() {
        use crate::events::EventListener;
        use lekis_library::{ScannedFile, ScannedTags};
        use lekis_types::{SourceConfig, TrackSort};
        use std::sync::Mutex;

        let root = std::env::temp_dir().join(format!(
            "lekis-artwork-batches-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let music = root.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let valid_jpg = tiny_jpeg_bytes();

        // 300 张专辑（超过单页 256）：
        // - 0..3 与 297..300 带有效 cover.jpg（跨第一页和第二页末端）
        // - 4..6 带损坏的 cover.jpg（解码失败，保持 artwork_id IS NULL）
        // - 其余无封面（保持 artwork_id IS NULL）
        const TOTAL_ALBUMS: usize = 300;
        let mut files = Vec::with_capacity(TOTAL_ALBUMS);
        let services = crate::runtime::build_services(
            crate::CoreConfig::for_tests(&root),
            crate::PlatformServices::in_memory(),
            &tokio::runtime::Handle::current(),
        )
        .unwrap();
        let source_id = services
            .library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "Big DAV".into(),
                addresses: vec!["http://dav.local/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();

        let mut seeded_dirs: HashMap<String, Vec<lekis_scanner::SidecarEntry>> = HashMap::new();
        for i in 0..TOTAL_ALBUMS {
            let dir_name = format!("alb_{i:04}");
            let album_dir = music.join(&dir_name);
            std::fs::create_dir_all(&album_dir).unwrap();
            let mut sidecars = Vec::new();
            if !(3..TOTAL_ALBUMS - 3).contains(&i) {
                std::fs::write(album_dir.join("cover.jpg"), &valid_jpg).unwrap();
                sidecars.push(lekis_scanner::SidecarEntry {
                    name: "cover.jpg".into(),
                    size: valid_jpg.len() as u64,
                });
            } else if (4..7).contains(&i) {
                std::fs::write(album_dir.join("cover.jpg"), b"corrupt-image-bytes").unwrap();
                sidecars.push(lekis_scanner::SidecarEntry {
                    name: "cover.jpg".into(),
                    size: 19,
                });
            }
            seeded_dirs.insert(dir_name.clone(), sidecars);
            files.push(ScannedFile {
                source_id,
                path: format!("{dir_name}/01.flac"),
                size: 1024,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: format!("Track {i}"),
                    artists: vec!["Artist".into()],
                    album: Some(format!("Album {i:04}")),
                    duration_ms: 120_000,
                    ..Default::default()
                },
            });
        }
        services
            .library
            .upsert_scanned_batch(files, false)
            .await
            .unwrap();

        struct ProgressCollector(Mutex<Vec<(u64, Option<u64>)>>);
        impl EventListener for ProgressCollector {
            fn on_event(&self, event: CoreEvent) {
                if let CoreEvent::ScanProgress {
                    phase: ScanPhase::Artwork,
                    done,
                    total,
                    ..
                } = event
                {
                    self.0.lock().unwrap().push((done, total));
                }
            }
        }
        let collector = Arc::new(ProgressCollector(Mutex::new(Vec::new())));
        services.events.add(collector.clone());

        let vfs: Arc<dyn Vfs> = Arc::new(LocalVfs::new(&music).unwrap());
        let mut cache = DirListingCache::new();
        cache.seed(seeded_dirs);

        let ingested = ingest_missing_with_cache(
            services.clone(),
            source_id,
            SourceKind::WebDav,
            vfs,
            IngestMode::SidecarOnly,
            false,
            false,
            None,
            &mut cache,
        )
        .await
        .unwrap();
        assert_eq!(
            ingested, 6,
            "must ingest valid covers in both first and second batches"
        );

        let progress = collector.0.lock().unwrap().clone();
        assert_eq!(
            progress.first().copied(),
            Some((0, Some(TOTAL_ALBUMS as u64)))
        );
        assert_eq!(
            progress.last().copied(),
            Some((TOTAL_ALBUMS as u64, Some(TOTAL_ALBUMS as u64)))
        );

        let albums = services
            .library
            .list_albums(TrackSort::Title, 0, 500)
            .await
            .unwrap();
        let covered_count = albums.iter().filter(|a| a.artwork_id.is_some()).count();
        assert_eq!(covered_count, 6);

        drop(services);
        let _ = std::fs::remove_dir_all(&root);
    }

    /// Issue #28 回归测试：封面回填期间若 WebDAV/VFS 请求挂起，触发取消句柄必须立即中断并返回 `Cancelled`。
    #[tokio::test]
    async fn ingest_missing_aborts_hung_vfs_immediately_on_cancel() {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_library::{ScannedFile, ScannedTags};
        use lekis_types::SourceConfig;
        use lekis_vfs::{DirEntry, FileMeta, VfsCapabilities};

        struct HungCoverVfs;

        #[async_trait]
        impl Vfs for HungCoverVfs {
            fn kind(&self) -> SourceKind {
                SourceKind::WebDav
            }
            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: false,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 4,
                }
            }
            async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
                tokio::time::sleep(std::time::Duration::from_secs(60)).await;
                Ok(Vec::new())
            }
            async fn stat(&self, _path: &VfsPath) -> Result<FileMeta> {
                tokio::time::sleep(std::time::Duration::from_secs(60)).await;
                Err(LekisError::not_found("hung"))
            }
            async fn read_range(
                &self,
                _path: &VfsPath,
                _range: std::ops::Range<u64>,
            ) -> Result<Bytes> {
                tokio::time::sleep(std::time::Duration::from_secs(60)).await;
                Ok(Bytes::new())
            }
            async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }
            async fn create_dir_all(&self, _path: &VfsPath) -> Result<()> {
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }
        }

        let root = std::env::temp_dir().join(format!(
            "lekis-artwork-cancel-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&root).unwrap();
        let services = crate::runtime::build_services(
            crate::CoreConfig::for_tests(&root),
            crate::PlatformServices::in_memory(),
            &tokio::runtime::Handle::current(),
        )
        .unwrap();
        let source_id = services
            .library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "Hung DAV".into(),
                addresses: vec!["http://dav.local/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();
        services
            .library
            .upsert_scanned(vec![ScannedFile {
                source_id,
                path: "alb/01.flac".into(),
                size: 1024,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Track".into(),
                    artists: vec!["Artist".into()],
                    album: Some("Album".into()),
                    duration_ms: 100_000,
                    ..Default::default()
                },
            }])
            .await
            .unwrap();

        let cancel = ScanCancelHandle::new();
        let cancel_trigger = cancel.clone();
        let started = std::time::Instant::now();
        let trigger = tokio::spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(40)).await;
            cancel_trigger.cancel();
        });

        let mut cache = DirListingCache::new();
        let mut seeded = HashMap::new();
        seeded.insert(
            "alb".to_string(),
            vec![lekis_scanner::SidecarEntry {
                name: "cover.jpg".into(),
                size: 100,
            }],
        );
        cache.seed(seeded);

        let err = ingest_missing_with_cache(
            services.clone(),
            source_id,
            SourceKind::WebDav,
            Arc::new(HungCoverVfs),
            IngestMode::SidecarOnly,
            false,
            false,
            Some(cancel.as_ref()),
            &mut cache,
        )
        .await
        .unwrap_err();
        trigger.await.unwrap();
        assert_eq!(err.code, ErrorCode::Cancelled);
        assert!(
            started.elapsed() < std::time::Duration::from_secs(2),
            "cancelling during hung artwork read must return promptly"
        );

        drop(services);
        let _ = std::fs::remove_dir_all(&root);
    }

    /// Issue #26 回归测试：选择性/增量扫描开启 `only_cached_dirs` 后，封面回填绝不对未遍历目录发起 `list_dir`。
    #[tokio::test]
    async fn ingest_missing_only_cached_dirs_skips_unwalked_albums_without_vfs_calls() {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_library::{ScannedFile, ScannedTags};
        use lekis_types::SourceConfig;
        use lekis_vfs::{DirEntry, FileMeta, VfsCapabilities};
        use std::sync::atomic::{AtomicUsize, Ordering};

        struct CountingVfs {
            list_calls: Arc<AtomicUsize>,
        }

        #[async_trait]
        impl Vfs for CountingVfs {
            fn kind(&self) -> SourceKind {
                SourceKind::WebDav
            }
            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: false,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 4,
                }
            }
            async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
                self.list_calls.fetch_add(1, Ordering::Relaxed);
                Ok(Vec::new())
            }
            async fn stat(&self, _path: &VfsPath) -> Result<FileMeta> {
                Err(LekisError::not_found("none"))
            }
            async fn read_range(
                &self,
                _path: &VfsPath,
                _range: std::ops::Range<u64>,
            ) -> Result<Bytes> {
                Err(LekisError::not_found("none"))
            }
            async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }
            async fn create_dir_all(&self, _path: &VfsPath) -> Result<()> {
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }
        }

        let root = std::env::temp_dir().join(format!(
            "lekis-artwork-scoped-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&root).unwrap();
        let services = crate::runtime::build_services(
            crate::CoreConfig::for_tests(&root),
            crate::PlatformServices::in_memory(),
            &tokio::runtime::Handle::current(),
        )
        .unwrap();
        let source_id = services
            .library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "Scoped DAV".into(),
                addresses: vec!["http://dav.local/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();
        services
            .library
            .upsert_scanned(vec![
                ScannedFile {
                    source_id,
                    path: "walked/01.flac".into(),
                    size: 1024,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Walked".into(),
                        artists: vec!["Artist".into()],
                        album: Some("Walked Album".into()),
                        duration_ms: 100_000,
                        ..Default::default()
                    },
                },
                ScannedFile {
                    source_id,
                    path: "unwalked/01.flac".into(),
                    size: 1024,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Unwalked".into(),
                        artists: vec!["Artist".into()],
                        album: Some("Unwalked Album".into()),
                        duration_ms: 100_000,
                        ..Default::default()
                    },
                },
            ])
            .await
            .unwrap();

        let list_calls = Arc::new(AtomicUsize::new(0));
        let mut cache = DirListingCache::new();
        let mut seeded = HashMap::new();
        seeded.insert("walked".to_string(), Vec::new());
        cache.seed(seeded);

        let ingested = ingest_missing_with_cache(
            services.clone(),
            source_id,
            SourceKind::WebDav,
            Arc::new(CountingVfs {
                list_calls: list_calls.clone(),
            }),
            IngestMode::SidecarOnly,
            false,
            true,
            None,
            &mut cache,
        )
        .await
        .unwrap();
        assert_eq!(ingested, 0);
        assert_eq!(
            list_calls.load(Ordering::Relaxed),
            0,
            "only_cached_dirs must not call list_dir on unwalked directories"
        );

        drop(services);
        let _ = std::fs::remove_dir_all(&root);
    }
}
