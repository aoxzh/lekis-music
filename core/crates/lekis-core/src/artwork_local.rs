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
use crate::Services;
use lekis_types::{
    ArtworkId, CoreEvent, LibraryScope, Result, ScanPhase, SourceId, SourceKind, TrackId,
};
use lekis_vfs::{partial, EntryKind, Vfs, VfsPath};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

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

    /// 将遍历阶段失败/不可列举的目录标记为已知空缓存，避免扫后回填再次发起必然失败的 `list_dir`。
    pub(crate) fn mark_incomplete(&mut self, dirs: &[String]) {
        for dir in dirs {
            self.entries.entry(dir.clone()).or_insert(None);
        }
    }

    pub(crate) fn contains(&self, dir: &str) -> bool {
        self.entries.contains_key(dir)
    }

    pub(crate) async fn get(&mut self, vfs: &dyn Vfs, dir: &VfsPath) -> Option<&[DirFile]> {
        let key = dir.as_str().to_string();
        if !self.entries.contains_key(&key) {
            let listed = match vfs.list_dir(dir).await {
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
        self.entries.get(&key).and_then(|v| v.as_deref())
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
    let dir = audio.parent().unwrap_or_else(VfsPath::root);
    if let Some(files) = cache.get(vfs, &dir).await {
        if let Some(file_name) = audio.file_name() {
            if let Some((stem, _)) = file_name.rsplit_once('.') {
                let stem_lower = stem.to_ascii_lowercase();
                for ext in TRACK_COVER_EXTS_LOWER {
                    let candidate = format!("{stem_lower}.{ext}");
                    if let Some(found) = find_file_ci(files, &candidate) {
                        if (1..=MAX_SIDECAR_BYTES).contains(&found.size) {
                            return Some(MatchedCover {
                                path: dir.join(&found.name),
                                size: found.size,
                                is_track_specific: true,
                            });
                        }
                    }
                }
            }
        }
        for name in SIDECAR_NAMES_LOWER {
            if let Some(found) = find_file_ci(files, name) {
                if (1..=MAX_SIDECAR_BYTES).contains(&found.size) {
                    return Some(MatchedCover {
                        path: dir.join(&found.name),
                        size: found.size,
                        is_track_specific: false,
                    });
                }
            }
        }
    }
    // 多碟专辑的封面经常放在上一级目录（如 `album/disc1/track.flac` → `album/cover.jpg`）。
    if !dir.is_root() {
        if let Some(parent) = dir.parent() {
            if let Some(files) = cache.get(vfs, &parent).await {
                for name in SIDECAR_NAMES_LOWER {
                    if let Some(found) = find_file_ci(files, name) {
                        if (1..=MAX_SIDECAR_BYTES).contains(&found.size) {
                            return Some(MatchedCover {
                                path: parent.join(&found.name),
                                size: found.size,
                                is_track_specific: false,
                            });
                        }
                    }
                }
            }
        }
    }
    None
}

async fn read_cover_bytes(vfs: &dyn Vfs, matched: &MatchedCover) -> Option<Vec<u8>> {
    match vfs.read_range(&matched.path, 0..matched.size).await {
        Ok(bytes) if !bytes.is_empty() => Some(bytes.to_vec()),
        Ok(_) => None,
        Err(e) => {
            tracing::debug!(
                target: "core",
                path = %matched.path,
                error = %e,
                "sidecar cover read failed"
            );
            None
        }
    }
}

enum ArtworkJob {
    /// 多个候选共享同一张侧车封面：只下载并编码一次，再把 `ArtworkId` 复用到同组其余候选。
    SidecarGroup {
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
    services: &Services,
    target: ArtworkTarget,
    art_id: ArtworkId,
) -> bool {
    let mut attached = false;
    if let Some(track_id) = target.track_id {
        if services
            .library
            .set_track_artwork(track_id, Some(art_id))
            .await
            .is_ok()
        {
            attached = true;
        }
    }
    if let Some(album_id) = target.album_id {
        if services
            .library
            .get_album(album_id)
            .await
            .ok()
            .is_some_and(|a| a.artwork_id.is_none())
            && services
                .library
                .set_album_artwork(album_id, Some(art_id))
                .await
                .is_ok()
        {
            attached = true;
        }
    }
    attached
}

async fn try_ingest_embedded(
    services: &Services,
    vfs: &dyn Vfs,
    mode: IngestMode,
    nas_embedded_enabled: bool,
    path: &VfsPath,
    target: ArtworkTarget,
) -> bool {
    let bytes = if mode == IngestMode::SidecarAndEmbedded {
        read_embedded(vfs, path).await
    } else if nas_embedded_enabled && target.album_id.is_some() {
        // Jellyfin 专辑优先思路：`artwork_candidates` 已按专辑去重为每专辑 1 首代表曲，
        // 只对这 1 首做轻量头部试读就能为整张 NAS 专辑补上内嵌封面，省掉大量在线刮削。
        read_embedded_once(vfs, path, HEAD_WINDOW_NAS, TAIL_WINDOW_NAS).await
    } else {
        None
    };
    let Some(bytes) = bytes else {
        return false;
    };
    match enrich::store_artwork_bytes_with_options(
        &services.config.cache_dir,
        &services.library,
        target,
        bytes,
        "embedded",
        false,
    )
    .await
    {
        Ok(_) => true,
        Err(e) => {
            tracing::warn!(
                target: "core",
                path = %path,
                error = %e,
                "local embedded artwork ingest failed"
            );
            false
        }
    }
}

/// 给一个源补全缺失的封面（复用 `cache` 减少 `list_dir` 次数）。返回成功补上的数量。
#[allow(clippy::too_many_arguments)]
pub(crate) async fn ingest_missing_with_cache(
    services: Arc<Services>,
    source_id: SourceId,
    source_kind: SourceKind,
    vfs: Arc<dyn Vfs>,
    mode: IngestMode,
    fast_mode: bool,
    restrict_to_walked: bool,
    cancel: Option<Arc<AtomicBool>>,
    cache: &mut DirListingCache,
) -> Result<usize> {
    if cancel.as_ref().is_some_and(|c| c.load(Ordering::Relaxed)) {
        return Ok(0);
    }
    // 全量获取缺封面候选，不设 2000 截断上限，避免大型曲库后半部分专辑永远无法扫到封面。
    let mut candidates = services.library.artwork_candidates(source_id, None).await?;
    if restrict_to_walked {
        candidates.retain(|candidate| {
            VfsPath::parse(&candidate.path).is_some_and(|p| {
                let dir = p.parent().unwrap_or_else(VfsPath::root);
                cache.contains(dir.as_str())
            })
        });
    }
    if candidates.is_empty() {
        return Ok(0);
    }
    let total = candidates.len() as u64;
    tracing::info!(
        target: "core",
        %source_id,
        ?mode,
        candidates = candidates.len(),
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

    // 第一步：利用遍历阶段预填的目录缓存匹配侧车封面，并按侧车路径分组去重（同目录/多碟共享 cover.jpg 只下载编码一次）。
    let mut sidecar_order: Vec<String> = Vec::new();
    let mut sidecar_groups: HashMap<String, (MatchedCover, Vec<(VfsPath, ArtworkTarget)>)> =
        HashMap::new();
    let mut embedded_jobs: Vec<ArtworkJob> = Vec::new();
    let mut seen = 0u64;
    let mut next_progress = 4u64;

    for candidate in candidates {
        if cancel.as_ref().is_some_and(|c| c.load(Ordering::Relaxed)) {
            return Ok(0);
        }
        let Some(path) = VfsPath::parse(&candidate.path) else {
            seen += 1;
            continue;
        };
        let target = ArtworkTarget {
            track_id: candidate.album_id.is_none().then_some(candidate.track_id),
            album_id: candidate.album_id,
            replace_album: false,
        };
        if let Some(matched) = resolve_sidecar_cover(vfs.as_ref(), &path, cache).await {
            let key = matched.path.as_str().to_string();
            if let Some((_, items)) = sidecar_groups.get_mut(&key) {
                items.push((path, target));
            } else {
                sidecar_order.push(key.clone());
                sidecar_groups.insert(key, (matched, vec![(path, target)]));
            }
        } else if mode == IngestMode::SidecarAndEmbedded
            || (nas_embedded_enabled && target.album_id.is_some())
        {
            embedded_jobs.push(ArtworkJob::Embedded { path, target });
        } else {
            seen += 1;
            if seen >= next_progress || seen == total {
                services.events.emit(CoreEvent::ScanProgress {
                    source_id,
                    phase: ScanPhase::Artwork,
                    done: seen,
                    total: Some(total),
                });
                next_progress = seen.saturating_add(4);
            }
        }
    }

    let mut jobs: Vec<ArtworkJob> = Vec::with_capacity(sidecar_order.len() + embedded_jobs.len());
    for key in sidecar_order {
        if let Some((matched, items)) = sidecar_groups.remove(&key) {
            jobs.push(ArtworkJob::SidecarGroup { matched, items });
        }
    }
    jobs.extend(embedded_jobs);

    // 第二步：按协议建议并发度并发下载、编码与入库，避免串行逐张拉取拖慢大曲库扫描。
    let suggested = vfs.capabilities().suggested_concurrency;
    let concurrency = if suggested == 0 {
        4
    } else {
        suggested.clamp(1, 8)
    };

    use futures_util::stream::{self, StreamExt};
    let mut ingested = 0usize;
    let mut next_catalog_notify = 8usize;
    let mut work = stream::iter(jobs)
        .map(|job| {
            let services = Arc::clone(&services);
            let vfs = Arc::clone(&vfs);
            let cancel = cancel.clone();
            async move {
                if cancel.as_ref().is_some_and(|c| c.load(Ordering::Relaxed)) {
                    return (0u64, 0usize);
                }
                match job {
                    ArtworkJob::SidecarGroup { matched, items } => {
                        let count = items.len() as u64;
                        let mut added = 0usize;
                        if let Some(bytes) = read_cover_bytes(vfs.as_ref(), &matched).await {
                            if cancel.as_ref().is_some_and(|c| c.load(Ordering::Relaxed)) {
                                return (0, 0);
                            }
                            if let Some((first_path, first_target)) = items.first() {
                                match enrich::store_artwork_bytes_with_options(
                                    &services.config.cache_dir,
                                    &services.library,
                                    *first_target,
                                    bytes,
                                    "sidecar",
                                    false,
                                )
                                .await
                                {
                                    Ok(art_id) => {
                                        added += 1;
                                        for (_, target) in items.iter().skip(1) {
                                            if cancel
                                                .as_ref()
                                                .is_some_and(|c| c.load(Ordering::Relaxed))
                                            {
                                                break;
                                            }
                                            if attach_existing_artwork(&services, *target, art_id)
                                                .await
                                            {
                                                added += 1;
                                            }
                                        }
                                        return (count, added);
                                    }
                                    Err(e) => {
                                        tracing::warn!(
                                            target: "core",
                                            path = %first_path,
                                            error = %e,
                                            "local artwork ingest failed"
                                        );
                                    }
                                }
                            }
                        }
                        // 侧车读取或解码失败时，若允许内嵌封面则逐项回退。
                        if mode == IngestMode::SidecarAndEmbedded || nas_embedded_enabled {
                            for (path, target) in &items {
                                if cancel.as_ref().is_some_and(|c| c.load(Ordering::Relaxed)) {
                                    break;
                                }
                                if try_ingest_embedded(
                                    &services,
                                    vfs.as_ref(),
                                    mode,
                                    nas_embedded_enabled,
                                    path,
                                    *target,
                                )
                                .await
                                {
                                    added += 1;
                                }
                            }
                        }
                        (count, added)
                    }
                    ArtworkJob::Embedded { path, target } => {
                        let ok = try_ingest_embedded(
                            &services,
                            vfs.as_ref(),
                            mode,
                            nas_embedded_enabled,
                            &path,
                            target,
                        )
                        .await;
                        (1u64, usize::from(ok))
                    }
                }
            }
        })
        .buffer_unordered(concurrency);

    while let Some((processed, added)) = work.next().await {
        if cancel.as_ref().is_some_and(|c| c.load(Ordering::Relaxed)) {
            drop(work);
            break;
        }
        seen = (seen + processed).min(total);
        ingested += added;
        if seen >= next_progress || seen == total {
            services.events.emit(CoreEvent::ScanProgress {
                source_id,
                phase: ScanPhase::Artwork,
                done: seen,
                total: Some(total),
            });
            next_progress = seen.saturating_add(4);
        }
        if ingested >= next_catalog_notify {
            services.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog,
            });
            next_catalog_notify = ingested.saturating_add(8);
        }
    }

    if ingested > 0 {
        // 整批封面入库结束后统一清理过期封面候选，避免每张图都执行全表更新。
        let _ = services.library.dismiss_stale_artwork_candidates().await;
        services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
        tracing::info!(target: "core", %source_id, ?mode, ingested, "source artwork ingested");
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
                    album_id: track.album_id,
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
    let meta = vfs.stat(path).await.ok()?;
    if !matches!(meta.kind, EntryKind::File) || meta.size == 0 {
        return None;
    }
    let data = partial::read_head_tail(vfs, path, meta.size, head, tail)
        .await
        .ok()?;
    match lekis_scanner::tags::read_cover_art(path, &data) {
        Ok(Some(bytes)) if !bytes.is_empty() => Some(bytes),
        _ => None,
    }
}

async fn read_embedded(vfs: &dyn Vfs, path: &VfsPath) -> Option<Vec<u8>> {
    let meta = vfs.stat(path).await.ok()?;
    if !matches!(meta.kind, EntryKind::File) || meta.size == 0 {
        return None;
    }

    for (head, tail) in [
        (HEAD_WINDOW, TAIL_WINDOW),
        (HEAD_WINDOW_RETRY, TAIL_WINDOW_RETRY),
    ] {
        let Ok(data) = partial::read_head_tail(vfs, path, meta.size, head, tail).await else {
            continue;
        };
        match lekis_scanner::tags::read_cover_art(path, &data) {
            Ok(Some(bytes)) if !bytes.is_empty() => return Some(bytes),
            Ok(_) => return None,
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
    None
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
}
