//! 把补全到的封面、歌词与目录级元数据（`.lekis-meta.json`）写回音源目录，并在其它设备
//! 扫描或补全时直接复用，像 Jellyfin 侧车一样避免多台设备重复扫描和重复联网刮削。
//!
//! 只处理文件系统音源（本地磁盘、SMB、WebDAV、SFTP、NFS），媒体服务器源没有可写的
//! 目录。所有写入都是 best-effort：只读共享、权限不足或网络错误只记日志，不影响补全
//! 本身。可以在设置里用 `enrich.write_sidecars=false` 关掉。
//!
//! 命名规则和扫描器 / Jellyfin / 常见播放器保持一致：
//! - 专辑封面：目录里的 `cover.jpg`（不区分大小写跳过已有 `cover.*` / `folder.*` / `front.*` 等；
//!   同一目录混放多张专辑时自动退回 `<歌曲名>.jpg`，避免污染混合单曲目录）；
//! - 单曲封面：`<歌曲名>.jpg`（无专辑或混合目录 / 曲目独立封面时使用）；
//! - 歌词：与音频同名的 `.lrc` / `.ttml` / `.txt`（不区分大小写跳过已有侧车）；
//! - 目录元数据：同目录的 `.lekis-meta.json`（仅在有标签覆盖层、手工标签修改、非零歌词偏移
//!   或近期无匹配记录时才创建，随专辑文件夹一起迁移）。

use crate::artwork_local::{
    self, find_file_ci, DirListingCache, IngestMode, SIDECAR_NAMES_LOWER, TRACK_COVER_EXTS_LOWER,
};
use crate::enrich::tier_for;
use crate::lyrics_local::{self, vfs_for, LYRICS_EXTS_LOWER};
use crate::Services;
use bytes::Bytes;
use lekis_library::EnrichCandidateRow;
use lekis_types::{
    now_ms, CoreEvent, ErrorCode, LekisError, LibraryScope, Lyrics, LyricsFormat, Result, SourceId,
    TrackId, TrackOverlay, TrackQuery, TrackSort, TrackTagOverrides,
};
use lekis_vfs::{EntryKind, Vfs, VfsPath};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};

/// 关闭侧车写入的设置键；缺省为开启。
pub(crate) const WRITE_SIDECARS_SETTING: &str = "enrich.write_sidecars";

/// 旧版本补全结果迁移到侧车文件的一次性标记（设为 `"pending"` 可手动触发重新写回）。
pub(crate) const SIDECAR_BACKFILL_SETTING: &str = "enrich.sidecars_backfill";

/// 放在每个专辑/歌曲目录内的轻量元数据侧车文件名。
pub(crate) const DIR_META_FILE: &str = ".lekis-meta.json";

/// `.lekis-meta.json` 当前格式版本；遇到更高版本时跳过读写，避免覆盖新版本字段。
const DIR_META_VERSION: u32 = 1;

/// 单个 `.lekis-meta.json` 允许的最大字节数。
const MAX_DIR_META_BYTES: u64 = 2 * 1024 * 1024;

/// 在线补全“无匹配”标记在 `.lekis-meta.json` 里的有效期（30 天）。
/// 其它设备在有效期内跳过重复联网刮削；用户显式手动重试不受此限制。
pub(crate) const ENRICH_MISS_TTL_MS: i64 = 30 * 24 * 60 * 60 * 1000;

/// 单次扫描后侧车歌词 / `.lekis-meta.json` 回填的上限。
const MAX_HYDRATE_TRACKS: usize = 10_000;

static BACKFILL_RUNNING: AtomicBool = AtomicBool::new(false);

fn dir_meta_lock() -> &'static tokio::sync::Mutex<()> {
    static LOCK: OnceLock<tokio::sync::Mutex<()>> = OnceLock::new();
    LOCK.get_or_init(|| tokio::sync::Mutex::new(()))
}

/// 单个目录里的 `.lekis-meta.json` 结构。
#[derive(Debug, Clone, Serialize, Deserialize)]
struct DirMetaFile {
    version: u32,
    #[serde(default)]
    tracks: BTreeMap<String, TrackDirMeta>,
}

impl Default for DirMetaFile {
    fn default() -> Self {
        Self {
            version: DIR_META_VERSION,
            tracks: BTreeMap::new(),
        }
    }
}

/// 单首音频文件在 `.lekis-meta.json` 中共享的补充信息。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub(crate) struct TrackDirMeta {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) overlay: Option<TrackOverlay>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) tag_overrides: Option<TrackTagOverrides>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) lyrics_offset_ms: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) lyrics_missed_at_ms: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) artwork_missed_at_ms: Option<i64>,
    #[serde(default)]
    pub(crate) updated_at_ms: i64,
}

impl TrackDirMeta {
    fn is_empty(&self) -> bool {
        self.overlay.as_ref().is_none_or(TrackOverlay::is_empty)
            && self
                .tag_overrides
                .as_ref()
                .is_none_or(TrackTagOverrides::is_empty)
            && self.lyrics_offset_ms.unwrap_or(0) == 0
            && self.lyrics_missed_at_ms.is_none()
            && self.artwork_missed_at_ms.is_none()
    }

    fn content_eq(&self, other: &Self) -> bool {
        self.overlay == other.overlay
            && self.tag_overrides == other.tag_overrides
            && self.lyrics_offset_ms == other.lyrics_offset_ms
            && self.lyrics_missed_at_ms == other.lyrics_missed_at_ms
            && self.artwork_missed_at_ms == other.artwork_missed_at_ms
    }
}

/// 写回结果摘要：区分“只读跳过”与“NAS 离线 / 网络抖动等临时失败”。
#[derive(Debug, Clone, Copy, Default)]
struct PersistOutcome {
    had_transient_failure: bool,
}

fn is_transient_error(error: &LekisError) -> bool {
    !matches!(
        error.code,
        ErrorCode::PermissionDenied | ErrorCode::Unsupported
    )
}

/// 把一首歌的生效封面、歌词及 `.lekis-meta.json` 写到它所有文件系统副本旁边。
///
/// `overwrite = false` 时保留现有侧车文件（补全 / 迁移用）；用户手动改封面或歌词时传
/// `true`，让源目录跟着更新。
pub(crate) async fn persist_for_track(
    services: &Arc<Services>,
    track_id: TrackId,
    overwrite: bool,
) -> Result<()> {
    let _ = persist_for_track_checked(services, track_id, overwrite, false, false).await?;
    Ok(())
}

/// 记录在线补全“确实无匹配”的负缓存标记，供其它设备在 [`ENRICH_MISS_TTL_MS`] 内跳过重复查询。
pub(crate) async fn record_enrich_miss(
    services: &Arc<Services>,
    track_id: TrackId,
    lyrics_missed: bool,
    artwork_missed: bool,
) -> Result<()> {
    if !lyrics_missed && !artwork_missed {
        return Ok(());
    }
    let _ =
        persist_for_track_checked(services, track_id, false, lyrics_missed, artwork_missed).await?;
    Ok(())
}

/// 仅同步一首歌的 `.lekis-meta.json`（标签覆盖层、手工标签编辑、歌词整体偏移）。
pub(crate) async fn persist_metadata_for_track(
    services: &Arc<Services>,
    track_id: TrackId,
) -> Result<()> {
    if !sidecars_enabled(services).await? {
        return Ok(());
    }
    let files = services.library.track_files(track_id).await?;
    if files.is_empty() {
        return Ok(());
    }
    let overlay = services
        .library
        .track_overlay(track_id)
        .await?
        .filter(|o| !o.is_empty());
    let tag_overrides = services
        .library
        .track_tag_overrides(track_id)
        .await?
        .filter(|o| !o.is_empty());
    let lyrics = services.library.active_lyrics(track_id).await?;
    let lyrics_offset_ms = lyrics.as_ref().map(|l| l.offset_ms).filter(|&ms| ms != 0);
    let has_lyrics = lyrics.is_some();
    let has_artwork = services
        .library
        .effective_artwork_id(track_id)
        .await?
        .is_some();

    for file in files {
        if !file.source_kind.is_filesystem()
            || file.path.is_empty()
            || file
                .cue_path
                .as_deref()
                .is_some_and(|p| !p.trim().is_empty())
        {
            continue;
        }
        let Some(path) = VfsPath::parse(&file.path) else {
            continue;
        };
        let Some(file_name) = path.file_name() else {
            continue;
        };
        let dir = path.parent().unwrap_or_else(VfsPath::root);
        let Some(vfs) = vfs_for(services, file.source_id).await else {
            continue;
        };
        if !vfs.capabilities().writable {
            continue;
        }
        let meta_exists = match vfs.list_dir(&dir).await {
            Ok(entries) => entries.iter().any(|e| {
                matches!(e.meta.kind, EntryKind::File)
                    && e.path
                        .file_name()
                        .is_some_and(|n| n.eq_ignore_ascii_case(DIR_META_FILE))
            }),
            Err(_) => continue,
        };
        let update = MetaUpdate {
            overlay: overlay.clone(),
            tag_overrides: tag_overrides.clone(),
            lyrics_offset_ms,
            clear_lyrics_miss: has_lyrics,
            clear_artwork_miss: has_artwork,
            mark_lyrics_miss: false,
            mark_artwork_miss: false,
        };
        if let Err(error) =
            update_dir_meta(vfs.as_ref(), &dir, file_name, meta_exists, update).await
        {
            tracing::debug!(
                target: "core::sidecars",
                path = %path,
                code = %error.code.as_str(),
                "writing directory metadata sidecar failed"
            );
        }
    }
    Ok(())
}

/// 读取其它设备在 `.lekis-meta.json` 里留下的近期“无匹配”负缓存标记：
/// 返回 `(skip_lyrics, skip_artwork)`。
pub(crate) async fn recent_enrich_misses(
    services: &Arc<Services>,
    track_id: TrackId,
) -> (bool, bool) {
    let Ok(files) = services.library.track_files(track_id).await else {
        return (false, false);
    };
    let now = now_ms();
    let mut skip_lyrics = false;
    let mut skip_artwork = false;
    for file in files {
        if !file.source_kind.is_filesystem()
            || file.path.is_empty()
            || file
                .cue_path
                .as_deref()
                .is_some_and(|p| !p.trim().is_empty())
        {
            continue;
        }
        let Some(path) = VfsPath::parse(&file.path) else {
            continue;
        };
        let Some(file_name) = path.file_name() else {
            continue;
        };
        let dir = path.parent().unwrap_or_else(VfsPath::root);
        let Some(vfs) = vfs_for(services, file.source_id).await else {
            continue;
        };
        let Ok(Some(meta)) = read_dir_meta(vfs.as_ref(), &dir).await else {
            continue;
        };
        let Some(entry) = meta.tracks.get(file_name) else {
            continue;
        };
        if let Some(at) = entry.lyrics_missed_at_ms {
            if now.saturating_sub(at) < ENRICH_MISS_TTL_MS {
                skip_lyrics = true;
            }
        }
        if let Some(at) = entry.artwork_missed_at_ms {
            if now.saturating_sub(at) < ENRICH_MISS_TTL_MS {
                skip_artwork = true;
            }
        }
        if skip_lyrics && skip_artwork {
            break;
        }
    }
    (skip_lyrics, skip_artwork)
}

async fn persist_for_track_checked(
    services: &Arc<Services>,
    track_id: TrackId,
    overwrite: bool,
    mark_lyrics_miss: bool,
    mark_artwork_miss: bool,
) -> Result<PersistOutcome> {
    let mut outcome = PersistOutcome::default();
    if !sidecars_enabled(services).await? {
        return Ok(outcome);
    }
    let files = services.library.track_files(track_id).await?;
    if files.is_empty() {
        return Ok(outcome);
    }
    let track = services.library.get_track(track_id).await?;
    let album_art = match track.album_id {
        Some(album_id) => services.library.album_own_artwork(album_id).await?,
        None => None,
    };
    let artwork = services.library.effective_artwork(track_id).await?;
    let lyrics = services.library.active_lyrics(track_id).await?;
    let overlay = services
        .library
        .track_overlay(track_id)
        .await?
        .filter(|o| !o.is_empty());
    let tag_overrides = services
        .library
        .track_tag_overrides(track_id)
        .await?
        .filter(|o| !o.is_empty());
    let lyrics_offset_ms = lyrics.as_ref().map(|l| l.offset_ms).filter(|&ms| ms != 0);

    let need_lyrics = lyrics
        .as_ref()
        .is_some_and(|lyrics| !matches!(lyrics.source.as_str(), "sidecar" | "embedded"));
    let need_cover = artwork
        .as_ref()
        .is_some_and(|artwork| !matches!(artwork.source.as_str(), "sidecar" | "embedded"));
    let need_meta = overlay.is_some()
        || tag_overrides.is_some()
        || lyrics_offset_ms.is_some()
        || mark_lyrics_miss
        || mark_artwork_miss;
    if !need_lyrics && !need_cover && !need_meta {
        return Ok(outcome);
    }
    let mut written_album_dirs = HashSet::new();

    for file in files {
        if !file.source_kind.is_filesystem()
            || file.path.is_empty()
            || file
                .cue_path
                .as_deref()
                .is_some_and(|p| !p.trim().is_empty())
        {
            continue;
        }
        let Some(path) = VfsPath::parse(&file.path) else {
            continue;
        };
        let dir = path.parent().unwrap_or_else(VfsPath::root);
        let Some(vfs) = vfs_for(services, file.source_id).await else {
            outcome.had_transient_failure = true;
            continue;
        };
        if !vfs.capabilities().writable {
            continue;
        }
        // 一个目录只列一次；用小写文件名集合判断侧车是否已存在，省去逐个 stat 且跨平台不区分大小写。
        let entries = match vfs.list_dir(&dir).await {
            Ok(entries) => entries,
            Err(error) => {
                if is_transient_error(&error) {
                    outcome.had_transient_failure = true;
                }
                continue;
            }
        };
        let names_lower: HashSet<String> = entries
            .iter()
            .filter(|entry| matches!(entry.meta.kind, EntryKind::File))
            .filter_map(|entry| entry.path.file_name().map(str::to_ascii_lowercase))
            .collect();
        let meta_exists = names_lower.contains(DIR_META_FILE);

        if need_lyrics {
            if let Some(lyrics) = &lyrics {
                if let Err(error) =
                    persist_lyrics(vfs.as_ref(), &path, lyrics, &names_lower, overwrite).await
                {
                    if is_transient_error(&error) {
                        outcome.had_transient_failure = true;
                    }
                    tracing::debug!(
                        target: "core::sidecars",
                        path = %path,
                        code = %error.code.as_str(),
                        "writing lyrics sidecar failed"
                    );
                }
            }
        }
        if need_cover {
            if let Some(artwork) = &artwork {
                let mut album_level = album_art == Some(artwork.id);
                // 混合单曲/下载目录（包含其它专辑或无专辑曲目）不写目录级 cover.jpg，
                // 改写 `<歌曲名>.jpg`，避免给同目录其它专辑套错封面。
                if album_level {
                    if let Some(album_id) = track.album_id {
                        if services
                            .library
                            .dir_has_other_album(file.source_id, dir.as_str(), album_id)
                            .await
                            .unwrap_or(false)
                        {
                            album_level = false;
                        }
                    }
                }
                let dir_key = format!("{}:{}", file.source_id.0, dir.as_str());
                if !album_level || written_album_dirs.insert(dir_key) {
                    if let Err(error) = persist_cover(
                        services,
                        vfs.as_ref(),
                        &dir,
                        &path,
                        artwork,
                        album_level,
                        &names_lower,
                        overwrite,
                    )
                    .await
                    {
                        if is_transient_error(&error) {
                            outcome.had_transient_failure = true;
                        }
                        tracing::debug!(
                            target: "core::sidecars",
                            path = %path,
                            code = %error.code.as_str(),
                            "writing cover sidecar failed"
                        );
                    }
                }
            }
        }
        if need_meta || (meta_exists && (lyrics.is_some() || artwork.is_some())) {
            if let Some(file_name) = path.file_name() {
                let update = MetaUpdate {
                    overlay: overlay.clone(),
                    tag_overrides: tag_overrides.clone(),
                    lyrics_offset_ms,
                    clear_lyrics_miss: lyrics.is_some(),
                    clear_artwork_miss: artwork.is_some(),
                    mark_lyrics_miss,
                    mark_artwork_miss,
                };
                if let Err(error) =
                    update_dir_meta(vfs.as_ref(), &dir, file_name, meta_exists, update).await
                {
                    if is_transient_error(&error) {
                        outcome.had_transient_failure = true;
                    }
                    tracing::debug!(
                        target: "core::sidecars",
                        path = %path,
                        code = %error.code.as_str(),
                        "writing directory metadata sidecar failed"
                    );
                }
            }
        }
    }
    Ok(outcome)
}

/// 一张专辑的所有曲目都尝试写一遍（多碟目录需要每个目录各有一张封面）。
pub(crate) async fn persist_for_album(
    services: &Arc<Services>,
    album_id: lekis_types::AlbumId,
    overwrite: bool,
) -> Result<()> {
    let mut offset = 0u32;
    loop {
        let tracks = services.library.album_tracks(album_id, offset, 200).await?;
        if tracks.is_empty() {
            return Ok(());
        }
        for track in &tracks {
            if let Err(error) = persist_for_track(services, track.id, overwrite).await {
                tracing::debug!(
                    target: "core::sidecars",
                    track = track.id.0,
                    code = %error.code.as_str(),
                    "writing album sidecar failed"
                );
            }
        }
        if tracks.len() < 200 {
            return Ok(());
        }
        offset += tracks.len() as u32;
    }
}

/// 用户接受一条补全候选后，把结果写到候选涉及的曲目 / 专辑旁边。
pub(crate) async fn persist_for_candidate(
    services: &Arc<Services>,
    row: &EnrichCandidateRow,
) -> Result<()> {
    if let Some(track_id) = row.track_id {
        return persist_for_track(services, track_id, false).await;
    }
    let Some(album_id) = row.album_id else {
        return Ok(());
    };
    persist_for_album(services, album_id, false).await
}

/// 扫描完成后，从本地磁盘或 NAS 目录复用已有的侧车封面、侧车歌词与 `.lekis-meta.json`。
///
/// 整趟回填共享同一个 [`DirListingCache`]，并优先复用扫描遍历阶段已经拿到的 `walk_dir_files`，
/// 避免对 WebDAV / NAS 再次发出一整轮 `list_dir` / `PROPFIND` 请求。
/// 若在封面或侧车回填期间收到取消信号，立即返回 `Err(Cancelled)` 供上层发出终态事件。
#[allow(clippy::too_many_arguments)]
pub(crate) async fn hydrate_source_after_scan(
    services: Arc<Services>,
    source_id: SourceId,
    source_kind: lekis_types::SourceKind,
    vfs: Arc<dyn Vfs>,
    include_embedded_artwork: bool,
    fast_mode: bool,
    only_cached_dirs: bool,
    walk_dir_files: std::collections::HashMap<String, Vec<lekis_scanner::SidecarEntry>>,
    incomplete_dirs: Vec<VfsPath>,
    cancel: Option<Arc<crate::runtime::ScanCancelHandle>>,
) -> Result<()> {
    let cancel_ref = cancel.as_deref();
    if cancel_ref.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }
    let mut cache = DirListingCache::new();
    cache.seed(walk_dir_files);
    cache.seed_failed(&incomplete_dirs);
    let mode = if include_embedded_artwork {
        IngestMode::SidecarAndEmbedded
    } else {
        IngestMode::SidecarOnly
    };
    match artwork_local::ingest_missing_with_cache(
        services.clone(),
        source_id,
        source_kind,
        vfs.clone(),
        mode,
        fast_mode,
        cancel_ref,
        &mut cache,
    )
    .await
    {
        Ok(_) => {}
        Err(error) if error.code == ErrorCode::Cancelled => return Err(error),
        Err(error) => {
            tracing::warn!(
                target: "core::sidecars",
                %source_id,
                error = %error,
                "artwork sidecar ingest failed"
            );
        }
    }

    if cancel_ref.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }

    let targets = services
        .library
        .sidecar_hydrate_targets(source_id, MAX_HYDRATE_TRACKS)
        .await?;
    if targets.is_empty() {
        return Ok(());
    }

    let mut by_dir: BTreeMap<String, Vec<lekis_library::SidecarHydrateTarget>> = BTreeMap::new();
    for target in targets {
        if target.has_active_lyrics
            && target.has_overlay
            && target.has_tag_overrides
            && target.lyrics_offset_ms != 0
        {
            continue;
        }
        let Some(path) = VfsPath::parse(&target.path) else {
            continue;
        };
        let dir = path
            .parent()
            .map(|p| p.as_str().to_string())
            .unwrap_or_default();
        if only_cached_dirs && !cache.contains_dir(&dir) {
            continue;
        }
        by_dir.entry(dir).or_default().push(target);
    }

    let mut lyrics_hydrated = 0usize;
    let mut meta_hydrated = 0usize;
    let mut cancelled = false;
    let cancel_flag = cancel_ref.map(|c| c.flag.as_ref());
    let cancel_notify = cancel_ref.map(|c| c.notify.as_ref());

    'dirs: for (dir_str, dir_targets) in by_dir {
        if cancel_ref.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
            cancelled = true;
            break;
        }
        let dir = VfsPath::parse(&dir_str).unwrap_or_else(VfsPath::root);
        let files = match cache.get_cancellable(vfs.as_ref(), &dir, cancel_ref).await {
            Ok(Some(list)) => list.to_vec(),
            Ok(None) => continue,
            Err(e) if e.code == ErrorCode::Cancelled => {
                cancelled = true;
                break;
            }
            Err(_) => continue,
        };
        let dir_meta = if let Some(meta_file) = find_file_ci(&files, DIR_META_FILE) {
            if (1..=MAX_DIR_META_BYTES).contains(&meta_file.size) {
                let meta_path = dir.join(&meta_file.name);
                match lekis_scanner::run_cancellable_io(
                    vfs.read_range(&meta_path, 0..meta_file.size),
                    cancel_flag,
                    cancel_notify,
                    lekis_scanner::SCAN_IO_TIMEOUT,
                )
                .await
                {
                    Ok(raw) => parse_dir_meta(&raw),
                    Err(e) if e.code == ErrorCode::Cancelled => {
                        cancelled = true;
                        break;
                    }
                    Err(_) => None,
                }
            } else {
                None
            }
        } else {
            None
        };

        for target in dir_targets {
            if cancel_ref.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
                cancelled = true;
                break 'dirs;
            }
            let Some(path) = VfsPath::parse(&target.path) else {
                continue;
            };
            let mut has_lyrics = target.has_active_lyrics;
            if !has_lyrics {
                match lyrics_local::read_sidecar_from_listing_cancellable(
                    vfs.as_ref(),
                    &path,
                    &files,
                    cancel_ref,
                )
                .await
                {
                    Ok(Some(text)) => {
                        let lyrics = lyrics_local::make(text, "sidecar");
                        if services
                            .library
                            .save_lyrics(target.track_id, lyrics)
                            .await
                            .is_ok()
                        {
                            has_lyrics = true;
                            lyrics_hydrated += 1;
                        }
                    }
                    Ok(None) => {}
                    Err(e) if e.code == ErrorCode::Cancelled => {
                        cancelled = true;
                        break 'dirs;
                    }
                    Err(_) => {}
                }
            }

            if let Some(entry) = dir_meta
                .as_ref()
                .and_then(|m| path.file_name().and_then(|n| m.tracks.get(n)))
            {
                if !target.has_overlay {
                    if let Some(overlay) = entry.overlay.as_ref().filter(|o| !o.is_empty()) {
                        if services
                            .library
                            .set_track_overlay(target.track_id, Some(overlay.clone()))
                            .await
                            .is_ok()
                        {
                            meta_hydrated += 1;
                        }
                    }
                }
                if !target.has_tag_overrides {
                    if let Some(overrides) = entry.tag_overrides.as_ref().filter(|o| !o.is_empty())
                    {
                        if services
                            .library
                            .apply_sidecar_tag_overrides(target.track_id, overrides.clone())
                            .await
                            .is_ok()
                        {
                            meta_hydrated += 1;
                        }
                    }
                }
                if has_lyrics && target.lyrics_offset_ms == 0 {
                    if let Some(offset_ms) = entry.lyrics_offset_ms.filter(|&ms| ms != 0) {
                        if services
                            .library
                            .set_lyrics_offset(target.track_id, offset_ms)
                            .await
                            .is_ok()
                        {
                            meta_hydrated += 1;
                        }
                    }
                }
            }
        }
    }

    if lyrics_hydrated > 0 || meta_hydrated > 0 {
        services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
        tracing::info!(
            target: "core::sidecars",
            %source_id,
            lyrics_hydrated,
            meta_hydrated,
            "hydrated directory sidecars after scan"
        );
    }
    if cancelled || cancel_ref.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }
    Ok(())
}

/// 升级到带侧车写回的新版本后，把旧版本已经补全到缓存里的封面 / 歌词 / 覆盖层一次性写回源目录。
///
/// 这是后台任务：不阻塞启动，失败只记日志；仅在没有临时失败（如 NAS 离线）时才写入 `done` 标记，
/// 避免 NAS 暂时不可达时永久跳过。
pub(crate) async fn backfill_if_needed(services: &Arc<Services>) -> Result<()> {
    // Unit tests spin up short-lived cores and delete their temp libraries; a
    // background writer racing them makes assertions non-deterministic.
    if cfg!(test) {
        return Ok(());
    }
    // Give the app time to finish startup and let a first play start before a
    // big migration saturates a NAS connection.
    tokio::time::sleep(std::time::Duration::from_secs(20)).await;
    run_backfill(services).await
}

/// 用户在设置页手动点击重新写回时立即在后台运行（无 20 秒启动延迟）。
pub(crate) async fn backfill_now(services: &Arc<Services>) -> Result<()> {
    if cfg!(test) {
        return Ok(());
    }
    run_backfill(services).await
}

async fn run_backfill(services: &Arc<Services>) -> Result<()> {
    if services
        .library
        .get_setting(SIDECAR_BACKFILL_SETTING)
        .await?
        .as_deref()
        == Some("done")
    {
        return Ok(());
    }
    if !sidecars_enabled(services).await? {
        return Ok(());
    }
    if BACKFILL_RUNNING
        .compare_exchange(false, true, Ordering::AcqRel, Ordering::Acquire)
        .is_err()
    {
        return Ok(());
    }
    struct Guard;
    impl Drop for Guard {
        fn drop(&mut self) {
            BACKFILL_RUNNING.store(false, Ordering::Release);
        }
    }
    let _guard = Guard;

    const PAGE: u32 = 500;
    let mut offset = 0u32;
    let mut checked = 0u64;
    let mut had_transient_failure = false;
    loop {
        let tracks = services
            .library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset,
                limit: PAGE,
            })
            .await?;
        if tracks.is_empty() {
            break;
        }
        for track in &tracks {
            match persist_for_track_checked(services, track.id, false, false, false).await {
                Ok(out) => had_transient_failure |= out.had_transient_failure,
                Err(error) => {
                    if is_transient_error(&error) {
                        had_transient_failure = true;
                    }
                    tracing::debug!(
                        target: "core::sidecars",
                        track = track.id.0,
                        code = %error.code.as_str(),
                        "backfilling sidecar failed"
                    );
                }
            }
            checked += 1;
        }
        if tracks.len() < PAGE as usize {
            break;
        }
        offset += tracks.len() as u32;
    }
    if had_transient_failure {
        tracing::info!(
            target: "core::sidecars",
            checked,
            "sidecar backfill paused with unreachable sources; will retry next startup"
        );
    } else {
        services
            .library
            .set_setting(SIDECAR_BACKFILL_SETTING, "done")
            .await?;
        tracing::info!(target: "core::sidecars", checked, "sidecar backfill complete");
    }
    Ok(())
}

async fn sidecars_enabled(services: &Arc<Services>) -> Result<bool> {
    let value = services.library.get_setting(WRITE_SIDECARS_SETTING).await?;
    Ok(value.as_deref() != Some("false"))
}

struct MetaUpdate {
    overlay: Option<TrackOverlay>,
    tag_overrides: Option<TrackTagOverrides>,
    lyrics_offset_ms: Option<i32>,
    clear_lyrics_miss: bool,
    clear_artwork_miss: bool,
    mark_lyrics_miss: bool,
    mark_artwork_miss: bool,
}

fn parse_dir_meta(raw: &[u8]) -> Option<DirMetaFile> {
    let parsed: DirMetaFile = serde_json::from_slice(raw).ok()?;
    if parsed.version == 0 || parsed.version > DIR_META_VERSION {
        return None;
    }
    Some(parsed)
}

async fn read_dir_meta(vfs: &dyn Vfs, dir: &VfsPath) -> Result<Option<DirMetaFile>> {
    let path = dir.join(DIR_META_FILE);
    let meta = match vfs.stat(&path).await {
        Ok(m) => m,
        Err(e) if e.code == ErrorCode::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    if !matches!(meta.kind, EntryKind::File) || !(1..=MAX_DIR_META_BYTES).contains(&meta.size) {
        return Ok(None);
    }
    let raw = vfs.read_range(&path, 0..meta.size).await?;
    Ok(parse_dir_meta(&raw))
}

async fn update_dir_meta(
    vfs: &dyn Vfs,
    dir: &VfsPath,
    file_name: &str,
    meta_exists: bool,
    update: MetaUpdate,
) -> Result<()> {
    let _guard = dir_meta_lock().lock().await;
    let path = dir.join(DIR_META_FILE);
    let mut doc = if meta_exists {
        let meta = match vfs.stat(&path).await {
            Ok(m) => Some(m),
            Err(e) if e.code == ErrorCode::NotFound => None,
            Err(e) => return Err(e),
        };
        if let Some(m) = meta {
            if matches!(m.kind, EntryKind::File) && (1..=MAX_DIR_META_BYTES).contains(&m.size) {
                let raw = vfs.read_range(&path, 0..m.size).await?;
                match serde_json::from_slice::<DirMetaFile>(&raw) {
                    Ok(existing) if existing.version > DIR_META_VERSION => {
                        // 新版本写的元数据文件，保持原样不覆盖。
                        return Ok(());
                    }
                    Ok(existing) if existing.version >= 1 => existing,
                    _ => DirMetaFile::default(),
                }
            } else {
                DirMetaFile::default()
            }
        } else {
            DirMetaFile::default()
        }
    } else {
        DirMetaFile::default()
    };

    let previous = doc.tracks.get(file_name).cloned();
    let mut next = previous.clone().unwrap_or_default();
    next.overlay = update.overlay.filter(|o| !o.is_empty());
    next.tag_overrides = update.tag_overrides.filter(|o| !o.is_empty());
    next.lyrics_offset_ms = update.lyrics_offset_ms.filter(|&ms| ms != 0);
    if update.clear_lyrics_miss {
        next.lyrics_missed_at_ms = None;
    } else if update.mark_lyrics_miss {
        next.lyrics_missed_at_ms = Some(now_ms());
    }
    if update.clear_artwork_miss {
        next.artwork_missed_at_ms = None;
    } else if update.mark_artwork_miss {
        next.artwork_missed_at_ms = Some(now_ms());
    }

    if next.is_empty() {
        if previous.is_none() {
            return Ok(());
        }
        doc.tracks.remove(file_name);
        if doc.tracks.is_empty() {
            let _ = vfs.delete_file(&path).await;
            return Ok(());
        }
    } else {
        if previous.as_ref().is_some_and(|prev| prev.content_eq(&next)) {
            return Ok(());
        }
        next.updated_at_ms = now_ms();
        doc.tracks.insert(file_name.to_string(), next);
    }

    doc.version = DIR_META_VERSION;
    let payload = serde_json::to_vec_pretty(&doc)
        .map_err(|e| LekisError::internal(format!("编码目录元数据失败：{e}")))?;
    vfs.write_atomic(&path, Bytes::from(payload)).await
}

async fn persist_lyrics(
    vfs: &dyn Vfs,
    audio: &VfsPath,
    lyrics: &Lyrics,
    names_lower: &HashSet<String>,
    overwrite: bool,
) -> Result<()> {
    if matches!(lyrics.source.as_str(), "sidecar" | "embedded") {
        return Ok(());
    }
    if lyrics.content.trim().is_empty() {
        return Ok(());
    }
    let Some(stem) = audio.as_str().rsplit_once('.').map(|(stem, _)| stem) else {
        return Ok(());
    };
    let base_lower = stem
        .rsplit_once('/')
        .map(|(_, name)| name)
        .unwrap_or(stem)
        .to_ascii_lowercase();
    let ext = match lyrics.format {
        LyricsFormat::Plain => "txt",
        LyricsFormat::Lrc | LyricsFormat::EnhancedLrc => "lrc",
        LyricsFormat::Ttml => "ttml",
    };
    if !overwrite
        && LYRICS_EXTS_LOWER
            .iter()
            .any(|candidate| names_lower.contains(&format!("{base_lower}.{candidate}")))
    {
        return Ok(());
    }
    let Some(target) = VfsPath::parse(&format!("{stem}.{ext}")) else {
        return Ok(());
    };
    vfs.write_atomic(&target, Bytes::from(lyrics.content.clone().into_bytes()))
        .await
}

#[allow(clippy::too_many_arguments)]
async fn persist_cover(
    services: &Arc<Services>,
    vfs: &dyn Vfs,
    dir: &VfsPath,
    audio: &VfsPath,
    artwork: &lekis_library::ArtworkRow,
    album_level: bool,
    names_lower: &HashSet<String>,
    overwrite: bool,
) -> Result<()> {
    let Some(stem) = audio.as_str().rsplit_once('.').map(|(stem, _)| stem) else {
        return Ok(());
    };
    let file_name_lower = stem
        .rsplit_once('/')
        .map(|(_, name)| name)
        .unwrap_or(stem)
        .to_ascii_lowercase();
    let target = if album_level {
        if !overwrite
            && SIDECAR_NAMES_LOWER
                .iter()
                .any(|name| names_lower.contains(*name))
        {
            return Ok(());
        }
        dir.join("cover.jpg")
    } else {
        if !overwrite
            && TRACK_COVER_EXTS_LOWER
                .iter()
                .any(|ext| names_lower.contains(&format!("{file_name_lower}.{ext}")))
        {
            return Ok(());
        }
        let Some(target) = VfsPath::parse(&format!("{stem}.jpg")) else {
            return Ok(());
        };
        target
    };
    if !overwrite
        && names_lower.contains(&target.file_name().unwrap_or_default().to_ascii_lowercase())
    {
        return Ok(());
    }
    let width = tier_for(artwork.width.unwrap_or(1024));
    let cache_path = crate::enrich::artwork_file_path(&services.config, &artwork.hash, width);
    let bytes = match tokio::fs::read(&cache_path).await {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(()),
        Err(error) => {
            return Err(LekisError::new(
                ErrorCode::Io,
                format!("读取封面缓存失败：{error}"),
            ));
        }
    };
    let jpeg = tokio::task::spawn_blocking(move || webp_to_jpeg(&bytes))
        .await
        .map_err(|error| LekisError::internal(format!("封面转码任务失败：{error}")))??;
    vfs.write_atomic(&target, Bytes::from(jpeg)).await
}

/// 缓存里的是 WebP；侧车统一写 JPEG，兼容不认 WebP 的播放器 / 扫描器。
pub(super) fn webp_to_jpeg(bytes: &[u8]) -> Result<Vec<u8>> {
    let image = image::load_from_memory_with_format(bytes, image::ImageFormat::WebP)
        .map_err(|error| LekisError::new(ErrorCode::Decode, format!("封面解码失败：{error}")))?;
    let mut output = Vec::new();
    image
        .write_to(
            &mut std::io::Cursor::new(&mut output),
            image::ImageFormat::Jpeg,
        )
        .map_err(|error| LekisError::new(ErrorCode::Decode, format!("封面编码失败：{error}")))?;
    Ok(output)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    fn unique_temp(tag: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "lekis-sidecars-{tag}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[tokio::test]
    async fn existing_vtt_blocks_automatic_lyrics_writeback() {
        let root = unique_temp("vtt-write");
        let audio = VfsPath::parse("song.flac").unwrap();
        let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
        let lyrics = Lyrics {
            format: LyricsFormat::Lrc,
            content: "[00:01.00]new".into(),
            source: "manual".into(),
            offset_ms: 0,
            confidence: 1.0,
        };
        for name in ["song.vtt", "song.VTT"] {
            std::fs::write(root.join(name), "original").unwrap();
            let names_lower = HashSet::from([name.to_ascii_lowercase()]);
            persist_lyrics(&vfs, &audio, &lyrics, &names_lower, false)
                .await
                .unwrap();
            assert!(!root.join("song.lrc").exists());
            persist_lyrics(&vfs, &audio, &lyrics, &names_lower, true)
                .await
                .unwrap();
            assert_eq!(
                std::fs::read_to_string(root.join("song.lrc")).unwrap(),
                lyrics.content
            );
            assert_eq!(
                std::fs::read_to_string(root.join(name)).unwrap(),
                "original"
            );
            std::fs::remove_file(root.join("song.lrc")).unwrap();
            std::fs::remove_file(root.join(name)).unwrap();
        }
        std::fs::remove_dir_all(root).unwrap();
    }

    #[tokio::test]
    async fn dir_meta_round_trip_and_cleanup() {
        let root = unique_temp("dir-meta");
        let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
        let dir = VfsPath::root();

        // 空更新不会在干净目录里创建多余的 .lekis-meta.json。
        update_dir_meta(
            &vfs,
            &dir,
            "a.flac",
            false,
            MetaUpdate {
                overlay: None,
                tag_overrides: None,
                lyrics_offset_ms: None,
                clear_lyrics_miss: false,
                clear_artwork_miss: false,
                mark_lyrics_miss: false,
                mark_artwork_miss: false,
            },
        )
        .await
        .unwrap();
        assert!(!root.join(DIR_META_FILE).exists());

        // 写入手工标签覆盖层、歌词偏移与负缓存标记。
        let overrides = TrackTagOverrides {
            title: Some("晴天 (Live)".into()),
            year: Some(2004),
            ..Default::default()
        };
        update_dir_meta(
            &vfs,
            &dir,
            "a.flac",
            false,
            MetaUpdate {
                overlay: None,
                tag_overrides: Some(overrides.clone()),
                lyrics_offset_ms: Some(-350),
                clear_lyrics_miss: false,
                clear_artwork_miss: false,
                mark_lyrics_miss: false,
                mark_artwork_miss: true,
            },
        )
        .await
        .unwrap();
        let loaded = read_dir_meta(&vfs, &dir).await.unwrap().unwrap();
        assert_eq!(loaded.version, DIR_META_VERSION);
        let entry = loaded.tracks.get("a.flac").unwrap();
        assert_eq!(entry.tag_overrides.as_ref(), Some(&overrides));
        assert_eq!(entry.lyrics_offset_ms, Some(-350));
        assert!(entry.artwork_missed_at_ms.is_some());

        // 清空全部字段后自动删掉空文件，保持目录整洁。
        update_dir_meta(
            &vfs,
            &dir,
            "a.flac",
            true,
            MetaUpdate {
                overlay: None,
                tag_overrides: None,
                lyrics_offset_ms: None,
                clear_lyrics_miss: true,
                clear_artwork_miss: true,
                mark_lyrics_miss: false,
                mark_artwork_miss: false,
            },
        )
        .await
        .unwrap();
        assert!(!root.join(DIR_META_FILE).exists());

        std::fs::remove_dir_all(root).unwrap();
    }

    #[tokio::test]
    async fn dir_meta_preserves_newer_format_version() {
        let root = unique_temp("dir-meta-future");
        let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
        let raw = r#"{"version":99,"tracks":{"future.flac":{"updated_at_ms":1}}}"#;
        std::fs::write(root.join(DIR_META_FILE), raw).unwrap();

        assert!(read_dir_meta(&vfs, &VfsPath::root())
            .await
            .unwrap()
            .is_none());
        update_dir_meta(
            &vfs,
            &VfsPath::root(),
            "a.flac",
            true,
            MetaUpdate {
                overlay: None,
                tag_overrides: None,
                lyrics_offset_ms: Some(120),
                clear_lyrics_miss: false,
                clear_artwork_miss: false,
                mark_lyrics_miss: false,
                mark_artwork_miss: false,
            },
        )
        .await
        .unwrap();
        assert_eq!(
            std::fs::read_to_string(root.join(DIR_META_FILE)).unwrap(),
            raw
        );

        std::fs::remove_dir_all(root).unwrap();
    }

    #[tokio::test]
    async fn hydrate_source_after_scan_reuses_cover_lyrics_and_dir_meta_for_nas_mode() {
        let root = unique_temp("hydrate");
        let music = root.join("music");
        let album_dir = music.join("Jay").join("Yeh");
        std::fs::create_dir_all(&album_dir).unwrap();
        std::fs::write(album_dir.join("01.flac"), b"dummy-audio").unwrap();

        // 写一张合法的 JPEG cover.jpg + 同名 .lrc + .lekis-meta.json（模拟 A 设备落盘结果）。
        let img =
            image::RgbImage::from_fn(8, 8, |x, y| image::Rgb([x as u8 * 20, y as u8 * 20, 90]));
        let mut jpg = Vec::new();
        image::DynamicImage::ImageRgb8(img)
            .write_to(
                &mut std::io::Cursor::new(&mut jpg),
                image::ImageFormat::Jpeg,
            )
            .unwrap();
        std::fs::write(album_dir.join("cover.jpg"), &jpg).unwrap();
        std::fs::write(album_dir.join("01.lrc"), "[00:01.00]故事的小黄花\n").unwrap();
        let meta_json = serde_json::json!({
            "version": 1,
            "tracks": {
                "01.flac": {
                    "tag_overrides": { "title": "晴天 (修)", "year": 2003 },
                    "lyrics_offset_ms": 250,
                    "updated_at_ms": 1700000000000i64
                }
            }
        });
        std::fs::write(
            album_dir.join(DIR_META_FILE),
            serde_json::to_vec_pretty(&meta_json).unwrap(),
        )
        .unwrap();

        let core = crate::LekisCore::with_runtime(
            crate::CoreConfig::for_tests(&root),
            crate::PlatformServices::in_memory(),
            tokio::runtime::Handle::current(),
        )
        .unwrap();
        let services = core.services.clone();
        let source_id = services
            .library
            .add_source(lekis_types::SourceConfig {
                id: None,
                kind: lekis_types::SourceKind::Smb,
                name: "nas".into(),
                addresses: vec!["smb://nas/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await
            .unwrap();
        services
            .library
            .upsert_scanned(vec![lekis_library::ScannedFile {
                source_id,
                path: "Jay/Yeh/01.flac".into(),
                size: 11,
                mtime_ms: 100,
                tags: lekis_library::ScannedTags {
                    title: "01".into(),
                    artists: vec!["周杰伦".into()],
                    album: Some("叶惠美".into()),
                    duration_ms: 269_000,
                    ..Default::default()
                },
            }])
            .await
            .unwrap();
        let tracks = services
            .library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        let track_id = tracks[0].id;
        let vfs: Arc<dyn Vfs> = Arc::new(lekis_vfs::local::LocalVfs::new(&music).unwrap());

        // 以 NAS 模式（include_embedded_artwork = false）执行扫描后侧车复用。
        hydrate_source_after_scan(
            services.clone(),
            source_id,
            lekis_types::SourceKind::WebDav,
            vfs,
            false,
            false,
            false,
            std::collections::HashMap::new(),
            Vec::new(),
            None,
        )
        .await
        .unwrap();

        assert!(
            services
                .library
                .effective_artwork(track_id)
                .await
                .unwrap()
                .is_some_and(|a| a.source == "sidecar"),
            "NAS scan should ingest cover.jpg sidecar"
        );
        let lyr = services
            .library
            .active_lyrics(track_id)
            .await
            .unwrap()
            .expect("NAS scan should ingest 01.lrc sidecar");
        assert_eq!(lyr.source, "sidecar");
        assert_eq!(lyr.offset_ms, 250);
        assert!(lyr.content.contains("故事的小黄花"));
        let track = services.library.get_track(track_id).await.unwrap();
        assert_eq!(track.title, "晴天 (修)");
        assert_eq!(track.year, Some(2003));

        drop(core);
        let _ = std::fs::remove_dir_all(root);
    }

    #[tokio::test]
    async fn mixed_album_folder_writes_track_cover_instead_of_cover_jpg() {
        let root = unique_temp("mixed-dir");
        let music = root.join("music");
        let singles = music.join("Singles");
        std::fs::create_dir_all(&singles).unwrap();
        std::fs::write(singles.join("a.flac"), b"a").unwrap();
        std::fs::write(singles.join("b.flac"), b"b").unwrap();

        let core = crate::LekisCore::with_runtime(
            crate::CoreConfig::for_tests(&root),
            crate::PlatformServices::in_memory(),
            tokio::runtime::Handle::current(),
        )
        .unwrap();
        let services = core.services.clone();
        let source_id = services
            .library
            .add_source(lekis_types::SourceConfig {
                id: None,
                kind: lekis_types::SourceKind::Local,
                name: "local".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await
            .unwrap();
        services
            .library
            .upsert_scanned(vec![
                lekis_library::ScannedFile {
                    source_id,
                    path: "Singles/a.flac".into(),
                    size: 1,
                    mtime_ms: 1,
                    tags: lekis_library::ScannedTags {
                        title: "Alpha".into(),
                        artists: vec!["Artist A".into()],
                        album: Some("Album A".into()),
                        duration_ms: 180_000,
                        ..Default::default()
                    },
                },
                lekis_library::ScannedFile {
                    source_id,
                    path: "Singles/b.flac".into(),
                    size: 1,
                    mtime_ms: 1,
                    tags: lekis_library::ScannedTags {
                        title: "Beta".into(),
                        artists: vec!["Artist B".into()],
                        album: Some("Album B".into()),
                        duration_ms: 200_000,
                        ..Default::default()
                    },
                },
            ])
            .await
            .unwrap();
        let rows = services
            .library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        let track_a = services.library.get_track(rows[0].id).await.unwrap();
        let img =
            image::RgbImage::from_fn(8, 8, |x, y| image::Rgb([x as u8 * 10, y as u8 * 20, 40]));
        let mut png = Vec::new();
        image::DynamicImage::ImageRgb8(img)
            .write_to(&mut std::io::Cursor::new(&mut png), image::ImageFormat::Png)
            .unwrap();
        crate::enrich::store_artwork_bytes(
            &services.config.cache_dir,
            &services.library,
            crate::enrich::ArtworkTarget {
                track_id: Some(track_a.id),
                album_id: track_a.album_id,
                replace_album: true,
            },
            png,
            "itunes",
        )
        .await
        .unwrap();

        persist_for_track(&services, track_a.id, false)
            .await
            .unwrap();
        assert!(
            !singles.join("cover.jpg").exists(),
            "mixed-album directory must not get a shared cover.jpg"
        );
        assert!(
            singles.join("a.jpg").exists(),
            "mixed-album track should receive track-specific a.jpg"
        );

        drop(core);
        let _ = std::fs::remove_dir_all(root);
    }

    #[test]
    fn jpeg_sidecar_round_trips_a_webp_image() {
        let source =
            image::RgbImage::from_fn(8, 8, |x, y| image::Rgb([x as u8 * 16, y as u8 * 16, 128]));
        let mut webp = Vec::new();
        image::DynamicImage::ImageRgb8(source)
            .write_to(
                &mut std::io::Cursor::new(&mut webp),
                image::ImageFormat::WebP,
            )
            .unwrap();
        let jpeg = webp_to_jpeg(&webp).unwrap();
        assert!(jpeg.starts_with(&[0xFF, 0xD8, 0xFF]));
        let decoded = image::load_from_memory_with_format(&jpeg, image::ImageFormat::Jpeg).unwrap();
        assert_eq!(decoded.width(), 8);
        assert_eq!(decoded.height(), 8);
    }
}
