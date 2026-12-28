//! NAS / 远端流媒体播放缓存管理（OFF-03）。
//!
//! - 缓存目录：`<cache_dir>/stream_cache/`；
//! - 默认上限：2048 MB（2 GiB），由设置项 `cache.stream_limit_mb` 控制（`0` = 关闭自动缓存）；
//! - 播放远端曲目（SMB / WebDAV / NFS / SFTP / OpenSubsonic / Jellyfin / Emby / Plex）时，
//!   如果尚未缓存且处于上限内，在后台把完整音频文件原子写入缓存并按 LRU 裁剪；
//! - 再次播放或断网 / NAS 不可达时，选源层优先命中本机缓存，无需重新拉取。

use lekis_library::Library;
use lekis_playback::decode::url_source::{
    validate_audio_payload_prefix, validate_audio_response_headers, validate_audio_transfer_len,
};
use lekis_playback::{MediaLocation, MediaSource};
use lekis_types::{ErrorCode, LekisError, Result, SourceId, SourceKind, TrackId};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use tokio::io::AsyncWriteExt;

/// 流媒体缓存复用的全局 HTTP 客户端连接池，避免每首歌重建 TLS 上下文与连接池。
fn shared_http_client() -> Result<&'static reqwest::Client> {
    static CLIENT: OnceLock<std::result::Result<reqwest::Client, String>> = OnceLock::new();
    match CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .connect_timeout(std::time::Duration::from_secs(15))
            .read_timeout(std::time::Duration::from_secs(45))
            .pool_max_idle_per_host(4)
            .build()
            .map_err(|e| e.to_string())
    }) {
        Ok(client) => Ok(client),
        Err(msg) => Err(LekisError::new(
            ErrorCode::Network,
            format!("http client: {msg}"),
        )),
    }
}

/// 默认流媒体播放缓存上限（MB）：2 GiB。
pub const DEFAULT_STREAM_CACHE_LIMIT_MB: u64 = 2048;

/// 单文件最大允许进入自动流媒体缓存的大小（512 MiB，避免整张超大 DSD/WAV 镜像一次吃光配额）。
const MAX_SINGLE_CACHED_FILE_BYTES: u64 = 512 * 1024 * 1024;

/// 每次读取 / 写入的块大小。
const CHUNK: u64 = 512 * 1024;

/// 流媒体播放缓存管理器。
pub(crate) struct StreamCacheManager {
    library: Library,
    dir: PathBuf,
    limit_mb: AtomicU64,
    in_flight: Mutex<HashSet<TrackId>>,
}

impl StreamCacheManager {
    pub(crate) fn new(library: Library, cache_dir: &Path) -> Self {
        Self {
            library,
            dir: cache_dir.join("stream_cache"),
            limit_mb: AtomicU64::new(DEFAULT_STREAM_CACHE_LIMIT_MB),
            in_flight: Mutex::new(HashSet::new()),
        }
    }

    pub(crate) fn limit_mb(&self) -> u64 {
        self.limit_mb.load(Ordering::Acquire)
    }

    pub(crate) fn limit_bytes(&self) -> u64 {
        self.limit_mb().saturating_mul(1024 * 1024)
    }

    /// 更新缓存上限（MB），并异步执行一次 LRU 裁剪。
    pub(crate) fn set_limit_mb(self: &Arc<Self>, mb: u64) {
        self.limit_mb.store(mb, Ordering::Release);
        let mgr = self.clone();
        tokio::spawn(async move {
            let _ = mgr.evict_if_needed(None).await;
        });
    }

    /// 查询该曲目是否有可用的本机流媒体缓存；若磁盘文件存在则刷新 LRU 并返回完整条目（含 `source_id`）。
    pub(crate) async fn lookup_ready_entry(
        &self,
        track_id: TrackId,
    ) -> Option<lekis_library::StreamCacheEntry> {
        let entry = self.library.stream_cache_get(track_id).await.ok()??;
        if Path::new(&entry.cache_path).is_file() {
            let _ = self.library.stream_cache_touch(track_id).await;
            return Some(entry);
        }
        // 磁盘文件被系统清理掉了：顺手清掉失效数据库记录。
        let _ = self.library.stream_cache_remove(track_id).await;
        None
    }

    /// 查询该曲目是否有可用的本机流媒体缓存；若磁盘文件存在则刷新 LRU 并返回路径。
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) async fn lookup_ready(&self, track_id: TrackId) -> Option<String> {
        self.lookup_ready_entry(track_id)
            .await
            .map(|entry| entry.cache_path)
    }

    /// 作废指定曲目的流媒体缓存条目并删除磁盘文件（例如解码发现损坏或错误载荷污染时）。
    pub(crate) async fn invalidate(&self, track_id: TrackId, expected_path: Option<&str>) -> bool {
        let Some(entry) = self.library.stream_cache_get(track_id).await.ok().flatten() else {
            return false;
        };
        if let Some(expected) = expected_path {
            if entry.cache_path != expected {
                return false;
            }
        }
        let _ = self.library.stream_cache_remove(track_id).await;
        let _ = tokio::fs::remove_file(&entry.cache_path).await;
        true
    }

    /// 启动后台任务缓存刚解析出的远端曲目（幂等去重、不阻塞播放启动）。
    pub(crate) fn schedule_cache(
        self: &Arc<Self>,
        track_id: TrackId,
        source_id: SourceId,
        source_kind: SourceKind,
        media: MediaSource,
    ) {
        if self.limit_bytes() == 0 {
            return;
        }
        // 仅缓存可有限读取的远端音频（NAS / 媒体服务器），不缓存本机文件或无限电台流。
        if !matches!(
            source_kind,
            SourceKind::Smb
                | SourceKind::WebDav
                | SourceKind::Nfs
                | SourceKind::Sftp
                | SourceKind::OpenSubsonic
                | SourceKind::Jellyfin
                | SourceKind::Emby
                | SourceKind::Plex
                | SourceKind::Dlna
        ) {
            return;
        }
        if matches!(media.location, MediaLocation::CachedFile { .. }) {
            return;
        }
        // CUE 整轨镜像的虚拟曲目不要按单曲整份重复缓存。
        if media.range_ms.is_some() {
            return;
        }
        {
            let Ok(mut set) = self.in_flight.lock() else {
                return;
            };
            if !set.insert(track_id) {
                return;
            }
        }
        let mgr = self.clone();
        tokio::spawn(async move {
            let res = mgr.cache_now(track_id, source_id, &media).await;
            if let Err(e) = res {
                tracing::debug!(
                    target: "core::stream_cache",
                    %track_id,
                    error = %e,
                    "background stream cache skipped"
                );
            }
            if let Ok(mut set) = mgr.in_flight.lock() {
                set.remove(&track_id);
            }
        });
    }

    async fn cache_now(
        &self,
        track_id: TrackId,
        source_id: SourceId,
        media: &MediaSource,
    ) -> Result<()> {
        let limit = self.limit_bytes();
        if limit == 0 {
            return Ok(());
        }
        // 已缓存且文件存在则跳过。
        if let Some(existing) = self.library.stream_cache_get(track_id).await? {
            if Path::new(&existing.cache_path).is_file() {
                let _ = self.library.stream_cache_touch(track_id).await;
                return Ok(());
            }
        }
        tokio::fs::create_dir_all(&self.dir)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("create stream cache dir: {e}")))?;

        let ext = guess_ext(&media.location);
        let final_path = self.dir.join(format!("{}.{ext}", track_id.0));
        let part_path = self.dir.join(format!(
            "{}.{}.{}.part",
            track_id.0,
            std::process::id(),
            lekis_types::now_ms()
        ));

        let max_bytes = limit.min(MAX_SINGLE_CACHED_FILE_BYTES);
        let written = match &media.location {
            MediaLocation::Vfs {
                source_id: vfs_sid,
                path,
            } => {
                let Some(vfs) = lekis_playback::vfs_access::resolve(*vfs_sid) else {
                    return Ok(());
                };
                let Some(vpath) = lekis_vfs::VfsPath::parse(path) else {
                    return Ok(());
                };
                let expected_len = match vfs.stat(&vpath).await {
                    Ok(meta) => {
                        if meta.size > max_bytes || meta.size == 0 {
                            return Ok(());
                        }
                        Some(meta.size)
                    }
                    Err(_) => None,
                };
                copy_vfs_to_part(&vfs, &vpath, expected_len, &part_path, max_bytes).await
            }
            MediaLocation::Url { url, headers } => {
                copy_http_to_part(url, headers, &part_path, max_bytes).await
            }
            MediaLocation::CachedFile { .. } => return Ok(()),
        };

        let bytes = match written {
            Ok(n) if n > 0 => n,
            Ok(_) => {
                let _ = tokio::fs::remove_file(&part_path).await;
                return Ok(());
            }
            Err(e) => {
                let _ = tokio::fs::remove_file(&part_path).await;
                return Err(e);
            }
        };

        let _ = tokio::fs::remove_file(&final_path).await;
        if let Err(e) = tokio::fs::rename(&part_path, &final_path).await {
            let _ = tokio::fs::remove_file(&part_path).await;
            return Err(LekisError::new(
                ErrorCode::Io,
                format!("rename stream cache: {e}"),
            ));
        }

        if let Err(e) = self
            .library
            .stream_cache_upsert(
                track_id,
                source_id,
                final_path.to_string_lossy().into_owned(),
                bytes,
            )
            .await
        {
            let _ = tokio::fs::remove_file(&final_path).await;
            return Err(e);
        }
        self.evict_if_needed(Some(track_id)).await?;
        tracing::debug!(
            target: "core::stream_cache",
            %track_id,
            bytes,
            "cached remote stream for offline playback"
        );
        Ok(())
    }

    /// 执行 LRU 淘汰并删除磁盘文件。
    pub(crate) async fn evict_if_needed(&self, protect: Option<TrackId>) -> Result<u64> {
        let limit = self.limit_bytes();
        let evicted = self.library.stream_cache_evict_to(limit, protect).await?;
        let mut freed = 0u64;
        for entry in evicted {
            freed += entry.bytes;
            let _ = tokio::fs::remove_file(&entry.cache_path).await;
        }
        Ok(freed)
    }

    /// 清空全部流媒体播放缓存（数据库 + 磁盘）。
    pub(crate) async fn clear_all(&self) -> Result<u64> {
        let entries = self.library.stream_cache_clear().await?;
        let mut freed = 0u64;
        for entry in entries {
            freed += entry.bytes;
            let _ = tokio::fs::remove_file(&entry.cache_path).await;
        }
        // 顺手清理目录里可能残留的孤立文件 / .part 临时文件。
        if let Ok(mut rd) = tokio::fs::read_dir(&self.dir).await {
            while let Ok(Some(item)) = rd.next_entry().await {
                if let Ok(meta) = item.metadata().await {
                    if meta.is_file() {
                        let _ = tokio::fs::remove_file(item.path()).await;
                    }
                }
            }
        }
        Ok(freed)
    }
}

async fn copy_vfs_to_part(
    vfs: &Arc<dyn lekis_vfs::Vfs>,
    path: &lekis_vfs::VfsPath,
    expected_len: Option<u64>,
    part_path: &Path,
    max_bytes: u64,
) -> Result<u64> {
    let mut file = tokio::fs::File::create(part_path)
        .await
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("create stream cache part: {e}")))?;
    let mut offset = 0u64;
    let mut sniff_buf: Vec<u8> = Vec::with_capacity(512);
    let mut sniffed = false;
    loop {
        if expected_len.is_some_and(|expected| offset >= expected) {
            break;
        }
        let req_end = match expected_len {
            Some(expected) => offset.saturating_add(CHUNK).min(expected),
            None => offset.saturating_add(CHUNK),
        };
        let chunk = vfs.read_range(path, offset..req_end).await?;
        if chunk.is_empty() {
            break;
        }
        offset += chunk.len() as u64;
        if offset > max_bytes {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "track exceeds stream cache limit",
            ));
        }
        if !sniffed {
            let need = 512usize.saturating_sub(sniff_buf.len());
            if need > 0 {
                let take = need.min(chunk.len());
                sniff_buf.extend_from_slice(&chunk[..take]);
            }
            if sniff_buf.len() >= 64 {
                validate_audio_payload_prefix(&sniff_buf)?;
                sniffed = true;
            }
        }
        file.write_all(&chunk)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("write stream cache: {e}")))?;
    }
    if !sniffed {
        validate_audio_payload_prefix(&sniff_buf)?;
    }
    validate_audio_transfer_len(offset, expected_len)?;
    file.flush()
        .await
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("flush stream cache: {e}")))?;
    Ok(offset)
}

async fn copy_http_to_part(
    url: &str,
    headers: &[(String, String)],
    part_path: &Path,
    max_bytes: u64,
) -> Result<u64> {
    let client = shared_http_client()?;
    let mut req = client.get(url).header("Accept-Encoding", "identity");
    for (k, v) in headers {
        req = req.header(k.as_str(), v.as_str());
    }
    let mut resp = req.send().await.map_err(|e| {
        LekisError::new(
            ErrorCode::Network,
            format!("stream cache http: {}", e.without_url()),
        )
    })?;
    let expected_len = validate_audio_response_headers(resp.status(), resp.headers(), true)?;
    if let Some(len) = expected_len {
        if len > max_bytes {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "remote file exceeds stream cache limit",
            ));
        }
    }
    let mut file = tokio::fs::File::create(part_path)
        .await
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("create stream cache part: {e}")))?;
    let mut total = 0u64;
    let mut sniff_buf: Vec<u8> = Vec::with_capacity(512);
    let mut sniffed = false;
    while let Some(chunk) = resp.chunk().await.map_err(|e| {
        LekisError::new(
            ErrorCode::Network,
            format!("stream cache chunk: {}", e.without_url()),
        )
    })? {
        total += chunk.len() as u64;
        if total > max_bytes {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "remote file exceeds stream cache limit",
            ));
        }
        if !sniffed {
            let need = 512usize.saturating_sub(sniff_buf.len());
            if need > 0 {
                let take = need.min(chunk.len());
                sniff_buf.extend_from_slice(&chunk[..take]);
            }
            if sniff_buf.len() >= 64 {
                validate_audio_payload_prefix(&sniff_buf)?;
                sniffed = true;
            }
        }
        file.write_all(&chunk)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("write stream cache: {e}")))?;
    }
    if !sniffed {
        validate_audio_payload_prefix(&sniff_buf)?;
    }
    validate_audio_transfer_len(total, expected_len)?;
    file.flush()
        .await
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("flush stream cache: {e}")))?;
    Ok(total)
}

fn guess_ext(loc: &MediaLocation) -> String {
    let raw = match loc {
        MediaLocation::Vfs { path, .. } => path.as_str(),
        MediaLocation::Url { url, .. } => url.split(['?', '#']).next().unwrap_or(url),
        MediaLocation::CachedFile { path } => path.as_str(),
    };
    Path::new(raw)
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
        .filter(|e| {
            !e.is_empty()
                && e.len() <= 8
                && e.chars().all(|c| c.is_ascii_alphanumeric())
                && !matches!(
                    e.as_str(),
                    "view"
                        | "php"
                        | "asp"
                        | "aspx"
                        | "jsp"
                        | "do"
                        | "html"
                        | "htm"
                        | "xml"
                        | "json"
                )
        })
        .unwrap_or_else(|| "bin".to_string())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::platform::{MemoryCredentialStore, NetworkEnvironment};
    use crate::resolver::Resolver;
    use crate::selection::{NetworkContext, SourceHealth};
    use axum::{
        body::Body,
        http::{HeaderMap, StatusCode},
        routing::get,
        Router,
    };
    use lekis_library::{ScannedFile, ScannedTags};
    use lekis_types::{SourceConfig, TrackQuery, TrackSort};
    use lekis_vfs::LocalVfs;
    use std::collections::BTreeMap;
    use std::sync::atomic::AtomicU32;
    use tokio::net::TcpListener;

    static NEXT_DIR: AtomicU32 = AtomicU32::new(0);

    fn temp_root(tag: &str) -> PathBuf {
        let id = NEXT_DIR.fetch_add(1, Ordering::SeqCst);
        let root = std::env::temp_dir().join(format!(
            "lekis-stream-cache-{tag}-{}-{id}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        root
    }

    async fn seed_tracks(
        library: &Library,
        kind: SourceKind,
        root: &Path,
        count: usize,
    ) -> (SourceId, Vec<TrackId>) {
        let source_id = library
            .add_source(SourceConfig {
                id: None,
                kind,
                name: "Remote".into(),
                addresses: vec![root.to_string_lossy().into_owned()],
                root_path: root.to_string_lossy().into_owned(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await
            .unwrap();
        let files: Vec<ScannedFile> = (0..count)
            .map(|i| ScannedFile {
                source_id,
                path: format!("track_{i}.flac"),
                size: 4096,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: format!("Track {i}"),
                    artists: vec!["Artist".into()],
                    duration_ms: 180_000,
                    ..Default::default()
                },
            })
            .collect();
        library.upsert_scanned(files).await.unwrap();
        let ids = library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 50,
            })
            .await
            .unwrap()
            .into_iter()
            .map(|r| r.id)
            .collect();
        (source_id, ids)
    }

    #[test]
    fn guess_ext_filters_web_scripts_and_preserves_audio_extensions() {
        assert_eq!(
            guess_ext(&MediaLocation::Url {
                url: "https://nas.local/music/song.FLAC?token=abc#frag".into(),
                headers: vec![],
            }),
            "flac"
        );
        assert_eq!(
            guess_ext(&MediaLocation::Vfs {
                source_id: SourceId(1),
                path: "album/01.opus".into(),
            }),
            "opus"
        );
        for non_audio in [
            "https://srv.local/rest/stream.view?id=1",
            "https://srv.local/play.php?id=1",
            "https://srv.local/index.html",
            "https://srv.local/noext",
            "https://srv.local/weird.toolongext",
        ] {
            assert_eq!(
                guess_ext(&MediaLocation::Url {
                    url: non_audio.into(),
                    headers: vec![],
                }),
                "bin",
                "url={non_audio}"
            );
        }
    }

    #[tokio::test]
    async fn lru_eviction_respects_touch_order_protection_and_zero_limit() {
        let root = temp_root("lru");
        let library = Library::open(&root.join("library.sqlite")).unwrap();
        let (source_id, tracks) = seed_tracks(&library, SourceKind::WebDav, &root, 3).await;
        let mgr = Arc::new(StreamCacheManager::new(library.clone(), &root));
        std::fs::create_dir_all(&mgr.dir).unwrap();

        // Write three 600 KiB files -> total 1.8 MiB.
        let file_bytes = 600 * 1024usize;
        let payload = vec![0xABu8; file_bytes];
        let mut paths = Vec::new();
        for &tid in &tracks {
            let p = mgr.dir.join(format!("{}.flac", tid.0));
            std::fs::write(&p, &payload).unwrap();
            library
                .stream_cache_upsert(
                    tid,
                    source_id,
                    p.to_string_lossy().into_owned(),
                    file_bytes as u64,
                )
                .await
                .unwrap();
            // Ensure distinct monotonic last_used timestamps across entries.
            tokio::time::sleep(std::time::Duration::from_millis(15)).await;
            paths.push(p);
        }

        // Touch track 0 via lookup_ready so track 1 becomes the least recently used.
        assert_eq!(
            mgr.lookup_ready(tracks[0]).await,
            Some(paths[0].to_string_lossy().into_owned())
        );

        // Lower limit to 1 MiB (1024 KiB) while protecting track 1 -> track 2 (600 KiB) evicted,
        // wait: track 1 is oldest & protected, track 2 is second-oldest, track 0 was just touched!
        // Let's lower limit to 1 MiB and protect tracks[1]: total 1800 KiB -> must evict tracks[2]
        // (down to 1200 KiB) and tracks[0] (down to 600 KiB <= 1024 KiB), keeping protected tracks[1].
        mgr.limit_mb.store(1, Ordering::Release);
        let freed = mgr.evict_if_needed(Some(tracks[1])).await.unwrap();
        assert_eq!(freed, (file_bytes * 2) as u64);
        assert!(!paths[2].exists());
        assert!(!paths[0].exists());
        assert!(paths[1].exists(), "protected track must not be evicted");

        // Re-add tracks[0] and tracks[2] with clear order: tracks[1] (oldest) < tracks[0] < tracks[2] (newest).
        for &tid in &[tracks[0], tracks[2]] {
            let p = mgr.dir.join(format!("{}.flac", tid.0));
            std::fs::write(&p, &payload).unwrap();
            library
                .stream_cache_upsert(
                    tid,
                    source_id,
                    p.to_string_lossy().into_owned(),
                    file_bytes as u64,
                )
                .await
                .unwrap();
            tokio::time::sleep(std::time::Duration::from_millis(15)).await;
        }
        // Touch tracks[1] so tracks[0] is now LRU. Limit = 1 MiB with no protect evicts tracks[0] & tracks[2]?
        // Wait: 1800 KiB -> 1200 KiB -> 600 KiB; let's test limit=1 MiB with 2x400 KiB? Even better:
        // set tracks[0] as LRU by touching tracks[1] and tracks[2] in order, then evict with 1 MiB limit:
        // tracks[0] (oldest) is evicted first, then tracks[1] (second oldest), leaving newest tracks[2].
        mgr.lookup_ready(tracks[1]).await;
        tokio::time::sleep(std::time::Duration::from_millis(15)).await;
        mgr.lookup_ready(tracks[2]).await;
        let freed2 = mgr.evict_if_needed(None).await.unwrap();
        assert_eq!(freed2, (file_bytes * 2) as u64);
        assert!(mgr.lookup_ready(tracks[0]).await.is_none());
        assert!(mgr.lookup_ready(tracks[1]).await.is_none());
        assert!(mgr.lookup_ready(tracks[2]).await.is_some());

        // Setting limit to 0 via set_limit_mb evicts everything (even previously cached tracks).
        mgr.set_limit_mb(0);
        for _ in 0..40 {
            if library.stream_cache_stats().await.unwrap().count == 0 {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        assert_eq!(mgr.limit_mb(), 0);
        assert_eq!(mgr.limit_bytes(), 0);
        assert_eq!(library.stream_cache_stats().await.unwrap().count, 0);
        assert!(!paths[2].exists());

        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn lookup_ready_cleans_stale_db_entry_and_clear_all_removes_orphans() {
        let root = temp_root("stale-clear");
        let library = Library::open(&root.join("library.sqlite")).unwrap();
        let (source_id, tracks) = seed_tracks(&library, SourceKind::Jellyfin, &root, 2).await;
        let mgr = StreamCacheManager::new(library.clone(), &root);
        std::fs::create_dir_all(&mgr.dir).unwrap();

        // Track 0 has a DB entry whose disk file was externally deleted.
        let missing = mgr.dir.join("missing.flac");
        library
            .stream_cache_upsert(
                tracks[0],
                source_id,
                missing.to_string_lossy().into_owned(),
                1234,
            )
            .await
            .unwrap();
        assert_eq!(mgr.lookup_ready(tracks[0]).await, None);
        assert!(library.stream_cache_get(tracks[0]).await.unwrap().is_none());

        // Track 1 has a valid cached file + an orphan .part file in the cache directory.
        let valid = mgr.dir.join("valid.flac");
        let orphan = mgr.dir.join("999.1.part");
        std::fs::write(&valid, b"audio-data").unwrap();
        std::fs::write(&orphan, b"partial").unwrap();
        library
            .stream_cache_upsert(
                tracks[1],
                source_id,
                valid.to_string_lossy().into_owned(),
                10,
            )
            .await
            .unwrap();

        let freed = mgr.clear_all().await.unwrap();
        assert_eq!(freed, 10);
        assert!(!valid.exists());
        assert!(!orphan.exists());
        assert_eq!(library.stream_cache_stats().await.unwrap().count, 0);

        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn single_file_cap_rejects_oversized_http_and_vfs_streams_and_cleans_part() {
        assert_eq!(MAX_SINGLE_CACHED_FILE_BYTES, 512 * 1024 * 1024);
        let root = temp_root("single-cap");
        let library = Library::open(&root.join("library.sqlite")).unwrap();
        let (source_id, tracks) = seed_tracks(&library, SourceKind::OpenSubsonic, &root, 2).await;

        let big_body = vec![0x42u8; 4096];
        let small_body = b"small-audio-ok".to_vec();
        let big_for_cl = big_body.clone();
        let big_for_stream = big_body.clone();
        let small_for_ok = small_body.clone();

        let app = Router::new()
            .route(
                "/with-length.flac",
                get(move || {
                    let body = big_for_cl.clone();
                    async move { body }
                }),
            )
            .route(
                "/chunked-no-length.flac",
                get(move || {
                    let body = big_for_stream.clone();
                    async move {
                        let stream = futures_util::stream::iter(vec![
                            Ok::<_, std::io::Error>(bytes::Bytes::from(body[..2048].to_vec())),
                            Ok(bytes::Bytes::from(body[2048..].to_vec())),
                        ]);
                        Body::from_stream(stream)
                    }
                }),
            )
            .route(
                "/small.flac",
                get(move |headers: HeaderMap| {
                    let body = small_for_ok.clone();
                    async move {
                        if headers.get("x-auth").and_then(|v| v.to_str().ok()) != Some("ok") {
                            return (StatusCode::UNAUTHORIZED, Vec::new());
                        }
                        (StatusCode::OK, body)
                    }
                }),
            );
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        let part1 = root.join("cl.part");
        let err_cl = copy_http_to_part(
            &format!("http://{addr}/with-length.flac"),
            &[],
            &part1,
            1024,
        )
        .await
        .unwrap_err();
        assert_eq!(err_cl.code, ErrorCode::Unsupported);

        let part2 = root.join("chunked.part");
        let err_chunked = copy_http_to_part(
            &format!("http://{addr}/chunked-no-length.flac"),
            &[],
            &part2,
            1024,
        )
        .await
        .unwrap_err();
        assert_eq!(err_chunked.code, ErrorCode::Unsupported);

        // VFS single-file cap rejection via copy_vfs_to_part.
        let vfs_dir = root.join("vfs");
        std::fs::create_dir_all(&vfs_dir).unwrap();
        std::fs::write(vfs_dir.join("big.flac"), &big_body).unwrap();
        let vfs: Arc<dyn lekis_vfs::Vfs> = Arc::new(LocalVfs::new(&vfs_dir).unwrap());
        let part3 = root.join("vfs.part");
        let err_vfs = copy_vfs_to_part(
            &vfs,
            &lekis_vfs::VfsPath::parse("big.flac").unwrap(),
            Some(big_body.len() as u64),
            &part3,
            1024,
        )
        .await
        .unwrap_err();
        assert_eq!(err_vfs.code, ErrorCode::Unsupported);

        // End-to-end cache_now with limit = 1 MiB rejects >1 MiB HTTP file and leaves no .part file.
        let mgr = StreamCacheManager::new(library.clone(), &root);
        mgr.limit_mb.store(1, Ordering::Release);
        let ok_media = MediaSource {
            track_id: tracks[0],
            location: MediaLocation::Url {
                url: format!("http://{addr}/small.flac"),
                headers: vec![("X-Auth".into(), "ok".into())],
            },
            duration_hint_ms: 1000,
            gain_db: None,
            range_ms: None,
        };
        mgr.cache_now(tracks[0], source_id, &ok_media)
            .await
            .unwrap();
        let cached_path = mgr.lookup_ready(tracks[0]).await.unwrap();
        assert_eq!(std::fs::read(&cached_path).unwrap(), small_body);

        // VFS file exceeding limit_bytes is cleanly skipped in cache_now without failing or leaking .part.
        let big_vfs_file = vfs_dir.join("huge.flac");
        std::fs::write(&big_vfs_file, vec![0u8; 1024 * 1024 + 128]).unwrap();
        let vfs_sid = SourceId(888_001);
        lekis_playback::vfs_access::install(vfs_sid, vfs);
        let huge_media = MediaSource {
            track_id: tracks[1],
            location: MediaLocation::Vfs {
                source_id: vfs_sid,
                path: "huge.flac".into(),
            },
            duration_hint_ms: 1000,
            gain_db: None,
            range_ms: None,
        };
        mgr.cache_now(tracks[1], source_id, &huge_media)
            .await
            .unwrap();
        assert!(mgr.lookup_ready(tracks[1]).await.is_none());
        let leftover_parts: Vec<_> = std::fs::read_dir(&mgr.dir)
            .unwrap()
            .filter_map(|e| e.ok())
            .filter(|e| e.path().extension().and_then(|s| s.to_str()) == Some("part"))
            .collect();
        assert!(leftover_parts.is_empty());

        lekis_playback::vfs_access::uninstall(vfs_sid);
        server.abort();
        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn metered_pause_and_away_network_suppress_background_stream_caching() {
        // 1. Verify NetworkEnvironment metered pause logic.
        let metered_wifi = NetworkEnvironment {
            away: false,
            metered: true,
            low_battery: false,
            current_ssid: Some("OfficeWiFi".into()),
        };
        assert!(metered_wifi.should_throttle_background(true));
        assert!(!metered_wifi.should_throttle_background(false));

        let low_batt = NetworkEnvironment {
            away: false,
            metered: false,
            low_battery: true,
            current_ssid: None,
        };
        assert!(low_batt.should_throttle_background(false));

        // 2. Wire Resolver + StreamCacheManager against a VFS-backed WebDAV source.
        let root = temp_root("metered");
        let remote_dir = root.join("nas");
        std::fs::create_dir_all(&remote_dir).unwrap();
        std::fs::write(remote_dir.join("track_0.flac"), b"lossless-stream-payload").unwrap();

        let library = Library::open(&root.join("library.sqlite")).unwrap();
        // Keep a disabled sentinel row at id=9100 so parallel tests sharing global `vfs_access`
        // get a unique SourceId(9101) instead of colliding on SourceId(1).
        library
            .write(|c| {
                c.execute(
                    "INSERT INTO source (id, kind, name, addresses_json, root_path, options_json, enabled, created_at)
                     VALUES (9100, 'local', 'pad', '[\"/tmp\"]', '', '{}', 0, 0)",
                    [],
                )
                .map_err(|e| LekisError::internal(e.to_string()))?;
                Ok(())
            })
            .await
            .unwrap();
        let (source_id, tracks) = seed_tracks(&library, SourceKind::WebDav, &remote_dir, 1).await;
        let vfs: Arc<dyn lekis_vfs::Vfs> = Arc::new(LocalVfs::new(&remote_dir).unwrap());
        lekis_playback::vfs_access::install(source_id, vfs);

        let health = Arc::new(SourceHealth::new());
        let mgr = Arc::new(StreamCacheManager::new(library.clone(), &root));
        let resolver = Resolver::new(
            library.clone(),
            health.clone(),
            Arc::new(MemoryCredentialStore::default()),
        )
        .with_stream_cache(mgr.clone());

        // Metered pause enabled (background_throttled = true): resolve succeeds, but does NOT cache!
        health.set_network(NetworkContext::Home);
        resolver.set_background_throttled(true);
        let media = resolver.resolve(tracks[0]).await.unwrap();
        assert!(matches!(media.location, MediaLocation::Vfs { .. }));
        tokio::time::sleep(std::time::Duration::from_millis(120)).await;
        assert!(
            mgr.lookup_ready(tracks[0]).await.is_none(),
            "stream cache must remain paused while metered/throttled"
        );

        // Away network context (even when unthrottled) also skips caching.
        resolver.set_background_throttled(false);
        health.set_network(NetworkContext::Away);
        let _ = resolver.resolve(tracks[0]).await.unwrap();
        tokio::time::sleep(std::time::Duration::from_millis(120)).await;
        assert!(
            mgr.lookup_ready(tracks[0]).await.is_none(),
            "stream cache must not cache while Away"
        );

        // Unmetered Home network: resolve triggers background caching and subsequent resolve hits cache!
        health.set_network(NetworkContext::Home);
        let _ = resolver.resolve(tracks[0]).await.unwrap();
        let mut cached = None;
        for _ in 0..50 {
            if let Some(p) = mgr.lookup_ready(tracks[0]).await {
                cached = Some(p);
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        let cached_path = cached.expect("background stream cache should finish on unmetered Home");
        assert_eq!(
            std::fs::read(&cached_path).unwrap(),
            b"lossless-stream-payload"
        );

        // Next resolve hits the local CachedFile directly.
        let hit = resolver.resolve(tracks[0]).await.unwrap();
        assert_eq!(
            hit.location,
            MediaLocation::CachedFile { path: cached_path }
        );

        // Also confirm schedule_cache ignores Local sources.
        mgr.schedule_cache(
            TrackId(777),
            source_id,
            SourceKind::Local,
            MediaLocation::Vfs {
                source_id,
                path: "track_0.flac".into(),
            }
            .into_media_for_test(TrackId(777)),
        );
        tokio::time::sleep(std::time::Duration::from_millis(60)).await;
        assert!(mgr.lookup_ready(TrackId(777)).await.is_none());

        lekis_playback::vfs_access::uninstall(source_id);
        let _ = std::fs::remove_dir_all(&root);
    }

    trait MediaTestExt {
        fn into_media_for_test(self, track_id: TrackId) -> MediaSource;
    }
    impl MediaTestExt for MediaLocation {
        fn into_media_for_test(self, track_id: TrackId) -> MediaSource {
            MediaSource {
                track_id,
                location: self,
                duration_hint_ms: 0,
                gain_db: None,
                range_ms: None,
            }
        }
    }

    #[tokio::test]
    async fn copy_vfs_to_part_handles_short_range_reads_and_skips_cue_slices() {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_vfs::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
        use std::ops::Range;

        struct CappedVfs(Vec<u8>);

        #[async_trait]
        impl Vfs for CappedVfs {
            fn kind(&self) -> SourceKind {
                SourceKind::WebDav
            }
            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: false,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 1,
                }
            }
            async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
                Ok(Vec::new())
            }
            async fn stat(&self, _path: &VfsPath) -> Result<FileMeta> {
                Ok(FileMeta {
                    kind: EntryKind::File,
                    size: self.0.len() as u64,
                    mtime_ms: 0,
                })
            }
            async fn read_range(&self, _path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
                let start = (range.start as usize).min(self.0.len());
                let end = (range.end as usize)
                    .min(start + 64 * 1024)
                    .min(self.0.len());
                Ok(Bytes::copy_from_slice(&self.0[start..end]))
            }
            async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
                Err(LekisError::unsupported("read-only"))
            }
            async fn create_dir_all(&self, _dir: &VfsPath) -> Result<()> {
                Err(LekisError::unsupported("read-only"))
            }
        }

        let root = temp_root("short-read-cue");
        let mut payload = vec![0x33u8; 200 * 1024];
        payload[..4].copy_from_slice(b"fLaC");
        let part = root.join("part.flac");
        let vfs: Arc<dyn Vfs> = Arc::new(CappedVfs(payload.clone()));
        let vpath = VfsPath::parse("song.flac").unwrap();
        let written = copy_vfs_to_part(
            &vfs,
            &vpath,
            Some(payload.len() as u64),
            &part,
            10 * 1024 * 1024,
        )
        .await
        .unwrap();
        assert_eq!(written, payload.len() as u64);
        assert_eq!(std::fs::read(&part).unwrap(), payload);

        // CUE range_ms slices must not be auto stream-cached.
        let library = Library::open(&root.join("library.sqlite")).unwrap();
        let mgr = Arc::new(StreamCacheManager::new(library, &root));
        mgr.schedule_cache(
            TrackId(888),
            SourceId(1),
            SourceKind::WebDav,
            MediaSource {
                track_id: TrackId(888),
                location: MediaLocation::Vfs {
                    source_id: SourceId(1),
                    path: "disc.flac".into(),
                },
                duration_hint_ms: 1000,
                gain_db: None,
                range_ms: Some((0, Some(1000))),
            },
        );
        tokio::time::sleep(std::time::Duration::from_millis(60)).await;
        assert!(mgr.lookup_ready(TrackId(888)).await.is_none());

        let _ = std::fs::remove_dir_all(&root);
    }
}
