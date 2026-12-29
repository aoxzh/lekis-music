//! 离线下载（OFF-01/02/03/04 的第一版）。
//!
//! 缓存放在应用数据目录的 `offline/` 下，不放进 SQLite。下载统一走
//! [`lekis_playback::MediaSource`]：文件系统 / SMB / WebDAV 用 VFS Range 读取，
//! 服务器源（OpenSubsonic / Jellyfin / Plex）用解析出来的 HTTP 地址流式读取。
//!
//! 写入策略：先写唯一的 `.part` 临时文件，完整落盘后再改名成最终文件；中途失败 / 取消只删临时文件。
//! 进度通过 [`CoreEvent::OfflineProgress`] 推送，不阻塞播放线程。

use crate::events::EventBus;
use crate::Services;
use lekis_library::{DbResultExt, Library, OfflineDownload, TrackFile};
use lekis_playback::decode::url_source::{
    validate_audio_payload_prefix, validate_audio_response_headers, validate_audio_transfer_len,
};
use lekis_playback::{MediaLocation, MediaSource};
use lekis_types::{now_ms, ErrorCode, LekisError, OfflineState, Result, SourceId, TrackId};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};
use tokio::io::AsyncWriteExt;

/// 并发离线下载数上限，避免批量下载时瞬间发起大量并发任务/连接。
const MAX_CONCURRENT_DOWNLOADS: usize = 4;
/// 并发本机 ffmpeg 离线转码数上限，避免把 CPU/磁盘打满。
const MAX_CONCURRENT_TRANSCODES: usize = 2;

fn download_semaphore() -> &'static tokio::sync::Semaphore {
    static SEM: OnceLock<tokio::sync::Semaphore> = OnceLock::new();
    SEM.get_or_init(|| tokio::sync::Semaphore::new(MAX_CONCURRENT_DOWNLOADS))
}

fn transcode_semaphore() -> &'static tokio::sync::Semaphore {
    static SEM: OnceLock<tokio::sync::Semaphore> = OnceLock::new();
    SEM.get_or_init(|| tokio::sync::Semaphore::new(MAX_CONCURRENT_TRANSCODES))
}

async fn acquire_with_cancel<'a>(
    sem: &'a tokio::sync::Semaphore,
    cancel: &AtomicBool,
) -> Result<tokio::sync::SemaphorePermit<'a>> {
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err(LekisError::new(ErrorCode::Io, "cancelled"));
        }
        match tokio::time::timeout(Duration::from_millis(200), sem.acquire()).await {
            Ok(Ok(permit)) => {
                if cancel.load(Ordering::Relaxed) {
                    return Err(LekisError::new(ErrorCode::Io, "cancelled"));
                }
                return Ok(permit);
            }
            Ok(Err(_)) => return Err(LekisError::internal("offline semaphore closed")),
            Err(_) => continue,
        }
    }
}

/// 离线下载复用的全局 HTTP 客户端连接池。
fn shared_http_client() -> Result<&'static reqwest::Client> {
    static CLIENT: OnceLock<std::result::Result<reqwest::Client, String>> = OnceLock::new();
    match CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(20))
            .read_timeout(Duration::from_secs(60))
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

/// 每次从源读取 / 写入的块大小。
const CHUNK: u64 = 512 * 1024;
/// 进度事件的最小间隔。
const EVENT_INTERVAL: Duration = Duration::from_millis(100);
/// 进度落库的最小间隔。
const DB_INTERVAL: Duration = Duration::from_millis(1_000);

/// 单曲离线下载调度的明确结果，供批量下载精确统计真正新增入队的任务数。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ScheduleOutcome {
    /// 成功新建了一条下载任务（已写入 `queued` 并启动后台任务）。
    Queued,
    /// 该曲目已有本机文件副本或已完成离线缓存，无需重复下载。
    AlreadyAvailable,
    /// 该曲目已在下载队列中或正在下载（幂等跳过）。
    Skipped,
}

/// 建一个下载任务（立即返回，真正的解析 / 拷贝在后台跑）。
pub(crate) async fn schedule(s: &Arc<Services>, track_id: TrackId) -> Result<ScheduleOutcome> {
    // 曲目必须存在；离线记录可以不存在（第一次下载）。
    let files = s.library.track_files(track_id).await?;
    if files
        .iter()
        .any(|f| f.source_kind == lekis_types::SourceKind::Local)
    {
        // 本机已经存在本地文件副本，无需重复下载到离线缓存。
        return Ok(ScheduleOutcome::AlreadyAvailable);
    }
    let first = files
        .first()
        .ok_or_else(|| LekisError::not_found(format!("no playable file for track {track_id}")))?;
    if let Some(existing) = current_row(&s.library, track_id).await? {
        if existing.state == OfflineState::Ready && Path::new(&existing.cache_path).is_file() {
            return Ok(ScheduleOutcome::AlreadyAvailable);
        }
        if existing.state == OfflineState::Downloading && active(s, track_id) {
            return Ok(ScheduleOutcome::Skipped);
        }
    }

    let token = Arc::new(AtomicBool::new(false));
    if let Ok(mut map) = s.downloads.lock() {
        if let Some(existing) = map.get(&track_id) {
            if !existing.load(Ordering::Relaxed) {
                return Ok(ScheduleOutcome::Skipped);
            }
        }
        map.insert(track_id, token.clone());
    }

    // 先落一条 queued 记录：解析源 / 连服务器失败时也能在下载页看到"失败 + 重试"，
    // 而不是什么状态都没有。
    let placeholder = s
        .config
        .data_dir
        .join("offline")
        .join(format!("{}.bin", track_id.0));
    if let Err(e) = s
        .library
        .upsert_offline_queued(
            track_id,
            first.source_id,
            placeholder.to_string_lossy().into_owned(),
            0,
        )
        .await
    {
        if let Ok(mut map) = s.downloads.lock() {
            if map.get(&track_id).is_some_and(|t| Arc::ptr_eq(t, &token)) {
                map.remove(&track_id);
            }
        }
        return Err(e);
    }
    s.events.emit(lekis_types::CoreEvent::OfflineChanged {
        track_id,
        state: OfflineState::Queued,
        error: None,
    });

    let services = s.clone();
    tokio::spawn(async move {
        let result = run_download(services.clone(), track_id, token.clone()).await;
        if let Err(e) = &result {
            if !token.load(Ordering::Relaxed) {
                tracing::warn!(target: "core::offline", %track_id, error = %e, "offline download failed");
            }
        }
        // 只有还是当前任务时才清理，避免覆盖用户刚发起的新下载。
        if let Ok(mut map) = services.downloads.lock() {
            if map.get(&track_id).is_some_and(|t| Arc::ptr_eq(t, &token)) {
                map.remove(&track_id);
            }
        }
    });
    Ok(ScheduleOutcome::Queued)
}

fn active(s: &Arc<Services>, track_id: TrackId) -> bool {
    s.downloads
        .lock()
        .ok()
        .and_then(|m| m.get(&track_id).map(|t| !t.load(Ordering::Relaxed)))
        .unwrap_or(false)
}

async fn current_row(library: &Library, track_id: TrackId) -> Result<Option<OfflineDownload>> {
    library.offline_download(track_id).await
}

/// 取消正在进行的下载（不删除记录；删除记录走 [`remove`]）。
pub(crate) fn cancel(s: &Services, track_id: TrackId) {
    if let Ok(map) = s.downloads.lock() {
        if let Some(token) = map.get(&track_id) {
            token.store(true, Ordering::Relaxed);
        }
    }
}

/// 删除一条下载：取消正在进行的任务、删记录、删最终文件和所有临时文件。
pub(crate) async fn remove(s: &Arc<Services>, track_id: TrackId) -> Result<()> {
    cancel(s, track_id);
    let removed = s.library.remove_offline_download(track_id).await?;
    let Some(row) = removed else {
        return Ok(());
    };
    remove_file_if_exists(Path::new(&row.cache_path)).await;
    remove_parts_for(&s.config.data_dir.join("offline"), track_id).await;
    s.events
        .emit(lekis_types::CoreEvent::OfflineRemoved { track_id });
    Ok(())
}

/// 启动时恢复：`downloading` → `queued`，并检查 `ready` 的缓存文件还在不在。
pub(crate) async fn recover(s: Arc<Services>) {
    match s.library.recover_stale_offline_downloads().await {
        Ok(n) if n > 0 => {
            tracing::info!(target: "core::offline", recovered = n, "stale offline downloads requeued");
        }
        Ok(_) => {}
        Err(e) => {
            tracing::warn!(target: "core::offline", error = %e, "cannot recover offline downloads")
        }
    }

    let rows = match s.library.offline_downloads().await {
        Ok(rows) => rows,
        Err(e) => {
            tracing::warn!(target: "core::offline", error = %e, "cannot list offline downloads");
            return;
        }
    };
    for row in rows {
        if row.state == OfflineState::Ready && !Path::new(&row.cache_path).is_file() {
            tracing::warn!(
                target: "core::offline",
                track_id = %row.track_id,
                path = %row.cache_path,
                "offline cache file is missing"
            );
            if let Err(e) = s
                .library
                .mark_offline_failed(
                    row.track_id,
                    lekis_types::tr!(
                        "缓存文件已丢失，请重新下载",
                        "Cached file is missing, please download again"
                    ),
                )
                .await
            {
                tracing::warn!(target: "core::offline", error = %e, "cannot mark missing cache file");
            }
        }
    }
    // 上次进程异常退出留下的临时文件。
    remove_stale_parts(&s.config.data_dir.join("offline")).await;
}

async fn run_download(s: Arc<Services>, track_id: TrackId, cancel: Arc<AtomicBool>) -> Result<()> {
    let result = run_download_inner(s.clone(), track_id, cancel.clone()).await;
    if let Err(e) = &result {
        if cancel.load(Ordering::Relaxed) {
            tracing::debug!(target: "core::offline", %track_id, "offline download cancelled");
            return Ok(());
        }
        // 记录还在才标失败；用户已经删除时不要复活它。
        if current_row(&s.library, track_id).await?.is_some() {
            let message = e.message.clone();
            let _ = s
                .library
                .mark_offline_failed(track_id, message.clone())
                .await;
            s.events.emit(lekis_types::CoreEvent::OfflineChanged {
                track_id,
                state: OfflineState::Failed,
                error: Some(message),
            });
        }
    }
    result
}

/// 离线下载转码档位（OFF-01，读取 `offline.quality` 设置项）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum OfflineTranscodeProfile {
    Original,
    Opus128,
    Opus192,
    Aac256,
}

impl OfflineTranscodeProfile {
    fn from_setting(raw: Option<&str>) -> Self {
        match raw.map(str::trim) {
            Some("opus_128") => Self::Opus128,
            Some("opus_192") => Self::Opus192,
            Some("aac_256") => Self::Aac256,
            _ => Self::Original,
        }
    }

    fn max_kbps(self) -> Option<u32> {
        match self {
            Self::Original => None,
            Self::Opus128 => Some(128),
            Self::Opus192 => Some(192),
            Self::Aac256 => Some(256),
        }
    }

    fn target_ext(self) -> Option<&'static str> {
        // 播放引擎已内建纯 Rust 原生 Opus 解码（`lekis-playback` + `rusty-opus`），
        // 因此 `opus_128`/`opus_192` 默认输出真正的 `.opus`（Ogg-Opus）；
        // 若系统 `ffmpeg` 未编入 `libopus`，`maybe_transcode_local` 会平滑回落到 AAC `.m4a` 或原文件。
        match self {
            Self::Original => None,
            Self::Opus128 | Self::Opus192 => {
                if lekis_playback::NATIVE_OPUS_DECODE_SUPPORTED {
                    Some("opus")
                } else {
                    Some("m4a")
                }
            }
            Self::Aac256 => Some("m4a"),
        }
    }

    fn ffmpeg_codec_candidates(self) -> &'static [(&'static str, &'static str, &'static str)] {
        match self {
            Self::Original => &[],
            Self::Opus128 => {
                if lekis_playback::NATIVE_OPUS_DECODE_SUPPORTED {
                    &[("opus", "libopus", "128k"), ("m4a", "aac", "128k")]
                } else {
                    &[("m4a", "aac", "128k")]
                }
            }
            Self::Opus192 => {
                if lekis_playback::NATIVE_OPUS_DECODE_SUPPORTED {
                    &[("opus", "libopus", "192k"), ("m4a", "aac", "192k")]
                } else {
                    &[("m4a", "aac", "192k")]
                }
            }
            Self::Aac256 => &[("m4a", "aac", "256k")],
        }
    }
}

async fn run_download_inner(
    s: Arc<Services>,
    track_id: TrackId,
    cancel: Arc<AtomicBool>,
) -> Result<()> {
    let download_permit = acquire_with_cancel(download_semaphore(), &cancel).await?;
    if current_row(&s.library, track_id).await?.is_none() {
        return Ok(());
    }
    let quality_setting = s
        .library
        .get_setting(crate::settings::OFFLINE_QUALITY)
        .await
        .ok()
        .flatten();
    let profile = OfflineTranscodeProfile::from_setting(quality_setting.as_deref());
    let resolver = s.resolver.clone();
    let (file, mut media) = resolver.resolve_file(track_id).await?;
    // 媒体服务器源在非原画档位时，直接请求服务端转码流（OFF-01）。
    let mut server_transcoded_mp3 = false;
    if let (Some(max_kbps), Some(ext_id)) = (profile.max_kbps(), file.external_id.as_deref()) {
        if matches!(
            file.source_kind,
            lekis_types::SourceKind::OpenSubsonic
                | lekis_types::SourceKind::Jellyfin
                | lekis_types::SourceKind::Emby
                | lekis_types::SourceKind::Plex
        ) {
            if let Ok(server) = resolver.server_for(file.source_id).await {
                if let Ok(target) = server
                    .stream(
                        ext_id,
                        lekis_providers::StreamQuality::Transcode { max_kbps },
                    )
                    .await
                {
                    media.location = MediaLocation::Url {
                        url: target.url,
                        headers: target.headers,
                    };
                    server_transcoded_mp3 = matches!(
                        file.source_kind,
                        lekis_types::SourceKind::OpenSubsonic
                            | lekis_types::SourceKind::Jellyfin
                            | lekis_types::SourceKind::Emby
                            | lekis_types::SourceKind::Plex
                    );
                }
            }
        }
    }
    if cancel.load(Ordering::Relaxed) {
        return Err(LekisError::new(ErrorCode::Io, "cancelled"));
    }
    let ext = if server_transcoded_mp3 {
        "mp3".to_string()
    } else {
        extension_for(&file, &media)
    };
    let final_path = s
        .config
        .data_dir
        .join("offline")
        .join(format!("{}.{ext}", track_id.0));
    let total_hint = media_total_hint(&s, &media).await?;
    let updated_path = final_path.to_string_lossy().into_owned();
    let total_for_db = total_hint.unwrap_or(0) as i64;
    let source_id_for_db = file.source_id.0;
    let updated = s
        .library
        .write(move |c| {
            let n = c
                .execute(
                    "UPDATE offline_download
                        SET source_id = ?2,
                            cache_path = ?3,
                            total_bytes = ?4,
                            state = 'queued',
                            error = NULL,
                            updated_at = ?5
                      WHERE track_id = ?1",
                    (
                        track_id.0,
                        source_id_for_db,
                        updated_path,
                        total_for_db,
                        now_ms(),
                    ),
                )
                .db()?;
            Ok(n > 0)
        })
        .await?;
    if !updated {
        // 用户在排队解析期间已删除该离线记录，不得复活它。
        return Ok(());
    }
    s.events.emit(lekis_types::CoreEvent::OfflineChanged {
        track_id,
        state: OfflineState::Queued,
        error: None,
    });

    let mut writer = CacheWriter::create(&final_path).await?;
    s.library.mark_offline_downloading(track_id).await?;
    s.events.emit(lekis_types::CoreEvent::OfflineChanged {
        track_id,
        state: OfflineState::Downloading,
        error: None,
    });
    let mut progress = Progress::new(&s, track_id, total_hint);

    let copy = match &media.location {
        MediaLocation::CachedFile { path } => Err(LekisError::invalid(format!(
            "refusing to download an already cached file: {path}"
        ))),
        MediaLocation::Vfs { source_id, path } => {
            let vfs = vfs_for(&s, *source_id).await?;
            let vfs_path = lekis_vfs::VfsPath::parse(path)
                .ok_or_else(|| LekisError::invalid(format!("invalid vfs path: {path}")))?;
            let meta = vfs.stat(&vfs_path).await.ok();
            let expected_len = meta.as_ref().map(|m| m.size);
            if let Some(size) = expected_len {
                progress.set_total(Some(size));
            }
            copy_vfs(
                &vfs,
                &vfs_path,
                expected_len,
                &mut writer,
                &mut progress,
                &cancel,
            )
            .await
        }
        MediaLocation::Url { url, headers } => {
            copy_http(url, headers, &mut writer, &mut progress, &cancel).await
        }
    };

    match copy {
        Ok(bytes) => {
            if cancel.load(Ordering::Relaxed) {
                writer.abort().await;
                return Err(LekisError::new(ErrorCode::Io, "cancelled"));
            }
            writer.finish().await?;
            // 释放网络下载槽位，再进入可能较慢的本机转码（转码单独受 TRANSCODE_SEMAPHORE 限制）。
            drop(download_permit);
            // 服务端已经按目标码率转码过的 MP3 直接落盘，不再做二次本机有损转码。
            let (stored_path, final_bytes) = if server_transcoded_mp3 {
                (final_path.clone(), bytes)
            } else {
                match maybe_transcode_local(&final_path, profile, bytes, &cancel).await {
                    Ok(res) => res,
                    Err(e) => {
                        remove_file_if_exists(&final_path).await;
                        return Err(e);
                    }
                }
            };
            if cancel.load(Ordering::Relaxed) {
                remove_file_if_exists(&stored_path).await;
                if stored_path != final_path {
                    remove_file_if_exists(&final_path).await;
                }
                return Err(LekisError::new(ErrorCode::Io, "cancelled"));
            }
            progress.finish(final_bytes).await?;
            // 原子更新现存记录为 ready（纯 UPDATE），避免在检查与写入间隙复活已被用户删除的记录。
            let stored_path_str = stored_path.to_string_lossy().into_owned();
            let marked = s
                .library
                .write(move |c| {
                    let n = c
                        .execute(
                            "UPDATE offline_download
                                SET cache_path = ?2,
                                    bytes = ?3,
                                    state = 'ready',
                                    error = NULL,
                                    updated_at = ?4
                              WHERE track_id = ?1",
                            (track_id.0, stored_path_str, final_bytes as i64, now_ms()),
                        )
                        .db()?;
                    Ok(n > 0)
                })
                .await?;
            if !marked {
                // 下载完成前用户删除了记录：缓存文件也一起清掉。
                remove_file_if_exists(&stored_path).await;
                if stored_path != final_path {
                    remove_file_if_exists(&final_path).await;
                }
                return Ok(());
            }
            s.events.emit(lekis_types::CoreEvent::OfflineProgress {
                track_id,
                downloaded: final_bytes,
                total: progress.total.or(Some(final_bytes)),
            });
            s.events.emit(lekis_types::CoreEvent::OfflineChanged {
                track_id,
                state: OfflineState::Ready,
                error: None,
            });
            Ok(())
        }
        Err(e) => {
            writer.abort().await;
            Err(e)
        }
    }
}

/// 本机离线转码（OFF-01）：
/// - `opus_128` / `opus_192` 在原生 Opus 解码启用时优先调用 `ffmpeg -c:a libopus` 输出真正的 `.opus`；
/// - 若 `ffmpeg` 缺少 `libopus` 编码器，则按候选顺序回落至 `-c:a aac` 输出 `.m4a`；
/// - 若系统未安装 `ffmpeg` 或转码失败，平滑回落保留原文件，不影响离线播放；
/// - 受 `MAX_CONCURRENT_TRANSCODES` 限制并响应 `cancel`，取消时立即终止 `ffmpeg` 并清理临时文件。
async fn maybe_transcode_local(
    source_path: &Path,
    profile: OfflineTranscodeProfile,
    original_bytes: u64,
    cancel: &AtomicBool,
) -> Result<(PathBuf, u64)> {
    let Some(preferred_ext) = profile.target_ext() else {
        return Ok((source_path.to_path_buf(), original_bytes));
    };
    if source_path
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case(preferred_ext))
    {
        return Ok((source_path.to_path_buf(), original_bytes));
    }

    let _permit = acquire_with_cancel(transcode_semaphore(), cancel).await?;

    for &(ext, codec, bitrate) in profile.ffmpeg_codec_candidates() {
        if cancel.load(Ordering::Relaxed) {
            return Err(LekisError::new(ErrorCode::Io, "cancelled"));
        }
        let out_path = source_path.with_extension(ext);
        let tmp_out = source_path.with_extension(format!("transcode.{ext}"));
        let mut cmd = tokio::process::Command::new("ffmpeg");
        cmd.args(["-y", "-v", "error", "-i"])
            .arg(source_path)
            .args(["-vn", "-c:a", codec, "-b:a", bitrate])
            .arg(&tmp_out)
            .kill_on_drop(true);
        #[cfg(windows)]
        {
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }
        let mut child = match cmd.spawn() {
            Ok(child) => child,
            Err(_) => {
                // 未找到 `ffmpeg` 可执行文件：无需重试其它编码器，直接保留原文件。
                remove_file_if_exists(&tmp_out).await;
                break;
            }
        };
        let status = loop {
            if cancel.load(Ordering::Relaxed) {
                let _ = child.kill().await;
                let _ = child.wait().await;
                remove_file_if_exists(&tmp_out).await;
                return Err(LekisError::new(ErrorCode::Io, "cancelled"));
            }
            match tokio::time::timeout(Duration::from_millis(200), child.wait()).await {
                Ok(res) => break res,
                Err(_) => continue,
            }
        };
        match status {
            Ok(st) if st.success() => {
                if cancel.load(Ordering::Relaxed) {
                    remove_file_if_exists(&tmp_out).await;
                    return Err(LekisError::new(ErrorCode::Io, "cancelled"));
                }
                if let Ok(meta) = tokio::fs::metadata(&tmp_out).await {
                    if meta.len() > 0 {
                        remove_file_if_exists(&out_path).await;
                        if tokio::fs::rename(&tmp_out, &out_path).await.is_ok() {
                            remove_file_if_exists(source_path).await;
                            return Ok((out_path, meta.len()));
                        }
                    }
                }
                remove_file_if_exists(&tmp_out).await;
            }
            Ok(_) | Err(_) => {
                remove_file_if_exists(&tmp_out).await;
                tracing::debug!(
                    target: "core::offline",
                    codec,
                    ext,
                    "ffmpeg offline transcode candidate failed, trying fallback"
                );
            }
        }
    }
    Ok((source_path.to_path_buf(), original_bytes))
}

async fn vfs_for(s: &Arc<Services>, source_id: SourceId) -> Result<Arc<dyn lekis_vfs::Vfs>> {
    if let Some(vfs) = s.vfs_get(source_id) {
        return Ok(vfs);
    }
    let config = s.library.get_source(source_id).await?;
    let vfs = s.open_vfs(&config)?;
    s.vfs_put(source_id, vfs.clone());
    Ok(vfs)
}

async fn media_total_hint(s: &Arc<Services>, media: &MediaSource) -> Result<Option<u64>> {
    if let MediaLocation::Vfs { source_id, path } = &media.location {
        if let Some(vfs_path) = lekis_vfs::VfsPath::parse(path) {
            let vfs = vfs_for(s, *source_id).await?;
            if let Ok(meta) = vfs.stat(&vfs_path).await {
                return Ok(Some(meta.size));
            }
        }
    }
    Ok(None)
}

async fn copy_vfs(
    vfs: &Arc<dyn lekis_vfs::Vfs>,
    path: &lekis_vfs::VfsPath,
    expected_len: Option<u64>,
    writer: &mut CacheWriter,
    progress: &mut Progress<'_>,
    cancel: &AtomicBool,
) -> Result<u64> {
    let mut offset = 0u64;
    let mut sniff_buf: Vec<u8> = Vec::with_capacity(512);
    let mut sniffed = false;
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err(LekisError::new(ErrorCode::Io, "cancelled"));
        }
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
        writer.write(&chunk).await?;
        offset += chunk.len() as u64;
        progress.report(offset).await?;
    }
    if !sniffed {
        validate_audio_payload_prefix(&sniff_buf)?;
    }
    validate_audio_transfer_len(offset, expected_len)?;
    Ok(offset)
}

async fn copy_http(
    url: &str,
    headers: &[(String, String)],
    writer: &mut CacheWriter,
    progress: &mut Progress<'_>,
    cancel: &AtomicBool,
) -> Result<u64> {
    let client = shared_http_client()?;
    let mut request = client.get(url).header("Accept-Encoding", "identity");
    for (name, value) in headers {
        request = request.header(name, value);
    }
    let mut response = request.send().await.map_err(|e| {
        LekisError::new(
            ErrorCode::Network,
            format!("offline download request: {}", e.without_url()),
        )
    })?;
    let expected_len =
        validate_audio_response_headers(response.status(), response.headers(), true)?;
    progress.set_total(expected_len.or(progress.total));
    let mut offset = 0u64;
    let mut sniff_buf: Vec<u8> = Vec::with_capacity(512);
    let mut sniffed = false;
    while let Some(chunk) = response.chunk().await.map_err(|e| {
        LekisError::new(
            ErrorCode::Network,
            format!("offline download body: {}", e.without_url()),
        )
    })? {
        if cancel.load(Ordering::Relaxed) {
            return Err(LekisError::new(ErrorCode::Io, "cancelled"));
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
        writer.write(&chunk).await?;
        offset += chunk.len() as u64;
        progress.report(offset).await?;
    }
    if !sniffed {
        validate_audio_payload_prefix(&sniff_buf)?;
    }
    validate_audio_transfer_len(offset, expected_len)?;
    Ok(offset)
}

/// 进度上报：事件最多 10 Hz，落库最多 1 Hz；结束 / 取消时不丢最后一次。
struct Progress<'a> {
    library: &'a Library,
    events: &'a EventBus,
    track_id: TrackId,
    total: Option<u64>,
    last_event: Instant,
    last_db: Instant,
    last_event_bytes: u64,
    last_db_bytes: u64,
}

impl<'a> Progress<'a> {
    fn new(s: &'a Services, track_id: TrackId, total: Option<u64>) -> Self {
        Self {
            library: &s.library,
            events: &s.events,
            track_id,
            total,
            last_event: Instant::now() - EVENT_INTERVAL,
            last_db: Instant::now() - DB_INTERVAL,
            last_event_bytes: 0,
            last_db_bytes: 0,
        }
    }

    fn set_total(&mut self, total: Option<u64>) {
        if total.is_some() {
            self.total = total;
            self.events.emit(lekis_types::CoreEvent::OfflineProgress {
                track_id: self.track_id,
                downloaded: self.last_event_bytes,
                total: self.total,
            });
        }
    }

    async fn finish(&mut self, downloaded: u64) -> Result<()> {
        if self.last_db_bytes != downloaded {
            self.library
                .update_offline_progress(self.track_id, downloaded, self.total)
                .await?;
            self.last_db_bytes = downloaded;
        }
        Ok(())
    }

    async fn report(&mut self, downloaded: u64) -> Result<()> {
        if downloaded == self.last_event_bytes {
            return Ok(());
        }
        if self.last_event.elapsed() >= EVENT_INTERVAL || Some(downloaded) == self.total {
            self.events.emit(lekis_types::CoreEvent::OfflineProgress {
                track_id: self.track_id,
                downloaded,
                total: self.total,
            });
            self.last_event = Instant::now();
            self.last_event_bytes = downloaded;
        }
        if self.last_db.elapsed() >= DB_INTERVAL {
            self.library
                .update_offline_progress(self.track_id, downloaded, self.total)
                .await?;
            self.last_db = Instant::now();
            self.last_db_bytes = downloaded;
        }
        Ok(())
    }
}

/// 先写 `.part`、再改名的缓存写入器。
struct CacheWriter {
    final_path: PathBuf,
    part_path: PathBuf,
    file: Option<tokio::fs::File>,
    bytes: u64,
}

impl CacheWriter {
    async fn create(final_path: &Path) -> Result<Self> {
        if let Some(parent) = final_path.parent() {
            tokio::fs::create_dir_all(parent)
                .await
                .map_err(|e| LekisError::new(ErrorCode::Io, format!("create offline dir: {e}")))?;
        }
        let name = final_path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("download");
        static PART_SEQ: AtomicU64 = AtomicU64::new(0);
        let part_path = final_path.with_file_name(format!(
            "{name}.{}.{:x}.{}.part",
            std::process::id(),
            lekis_types::now_ms(),
            PART_SEQ.fetch_add(1, Ordering::Relaxed)
        ));
        let file = tokio::fs::File::create(&part_path)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("create cache part: {e}")))?;
        Ok(Self {
            final_path: final_path.to_path_buf(),
            part_path,
            file: Some(file),
            bytes: 0,
        })
    }

    async fn write(&mut self, data: &[u8]) -> Result<()> {
        let Some(file) = self.file.as_mut() else {
            return Err(LekisError::new(ErrorCode::Io, "cache writer is closed"));
        };
        file.write_all(data)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("write cache: {e}")))?;
        self.bytes += data.len() as u64;
        Ok(())
    }

    async fn finish(mut self) -> Result<u64> {
        let file = self
            .file
            .take()
            .ok_or_else(|| LekisError::new(ErrorCode::Io, "cache writer is closed"))?;
        file.sync_all()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("flush cache: {e}")))?;
        drop(file);
        // Windows 上 rename 不能覆盖已有文件；重试同一个曲目时先删旧的最终文件。
        remove_file_if_exists(&self.final_path).await;
        tokio::fs::rename(&self.part_path, &self.final_path)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("rename cache: {e}")))?;
        Ok(self.bytes)
    }

    async fn abort(mut self) {
        self.file.take();
        remove_file_if_exists(&self.part_path).await;
    }
}

async fn remove_file_if_exists(path: &Path) {
    match tokio::fs::remove_file(path).await {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(e) => {
            tracing::warn!(target: "core::offline", path = %path.display(), error = %e, "cannot delete offline file")
        }
    }
}

fn is_temp_download_artifact(name: &str) -> bool {
    name.ends_with(".part") || name.contains(".transcode.")
}

async fn remove_parts_for(dir: &Path, track_id: TrackId) -> u64 {
    let prefix = format!("{}.", track_id.0);
    let Ok(mut entries) = tokio::fs::read_dir(dir).await else {
        return 0;
    };
    let mut removed = 0u64;
    while let Ok(Some(entry)) = entries.next_entry().await {
        let name = entry.file_name();
        let Some(name) = name.to_str() else { continue };
        if name.starts_with(&prefix)
            && is_temp_download_artifact(name)
            && tokio::fs::remove_file(entry.path()).await.is_ok()
        {
            removed += 1;
        }
    }
    removed
}

async fn remove_stale_parts(dir: &Path) {
    let Ok(mut entries) = tokio::fs::read_dir(dir).await else {
        return;
    };
    // 启动恢复和下载可能并发：只清掉明显陈旧的临时文件，避免删掉
    // 刚创建、正在写入的 `.part` / `.transcode.*`（旧实现会在测试/快速启动时偶发复现）。
    let cutoff = std::time::SystemTime::now()
        .checked_sub(std::time::Duration::from_secs(600))
        .unwrap_or(std::time::UNIX_EPOCH);
    while let Ok(Some(entry)) = entries.next_entry().await {
        let name = entry.file_name();
        let Some(name) = name.to_str() else { continue };
        if !is_temp_download_artifact(name) {
            continue;
        }
        let fresh = entry
            .metadata()
            .await
            .ok()
            .and_then(|m| m.modified().ok())
            .is_some_and(|m| m > cutoff);
        if fresh {
            continue;
        }
        let _ = tokio::fs::remove_file(entry.path()).await;
    }
}

/// 缓存文件扩展名：优先源内路径，其次服务器 ID，最后播放地址。
fn extension_for(file: &TrackFile, media: &MediaSource) -> String {
    let mut candidates = Vec::new();
    candidates.push(file.path.as_str());
    if let Some(external) = file.external_id.as_deref() {
        candidates.push(external);
    }
    if let MediaLocation::Url { url, .. } = &media.location {
        candidates.push(url.as_str());
    }
    for candidate in candidates {
        if let Some(ext) = extension_of(candidate) {
            return ext;
        }
    }
    "bin".into()
}

fn extension_of(raw: &str) -> Option<String> {
    let path = raw.split(['?', '#']).next().unwrap_or(raw);
    let ext = Path::new(path).extension()?.to_str()?.to_ascii_lowercase();
    if ext.is_empty()
        || ext.len() > 8
        || !ext.chars().all(|c| c.is_ascii_alphanumeric())
        || matches!(
            ext.as_str(),
            "view" | "php" | "asp" | "aspx" | "jsp" | "do" | "html" | "htm" | "xml" | "json"
        )
    {
        return None;
    }
    Some(ext)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    fn temp_dir(name: &str) -> PathBuf {
        static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
        let seq = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!(
            "lekis-offline-{name}-{}-{}-{seq}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[tokio::test]
    async fn cache_writer_is_atomic_and_cleans_up_on_abort() {
        let dir = temp_dir("atomic");
        let final_path = dir.join("7.flac");

        let mut writer = CacheWriter::create(&final_path).await.unwrap();
        writer.write(b"hello ").await.unwrap();
        writer.write(b"world").await.unwrap();
        assert!(!final_path.exists(), "最终文件在 finish 之前不能出现");
        let part = writer.part_path.clone();
        assert!(part.exists());
        assert_eq!(writer.finish().await.unwrap(), 11);
        assert_eq!(std::fs::read(&final_path).unwrap(), b"hello world");
        assert!(!part.exists(), "改名后不能留下 .part");

        let final_path = dir.join("8.flac");
        let mut writer = CacheWriter::create(&final_path).await.unwrap();
        writer.write(b"partial").await.unwrap();
        let part = writer.part_path.clone();
        writer.abort().await;
        assert!(!final_path.exists());
        assert!(!part.exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn cache_writer_replaces_old_file_after_successful_retry() {
        let dir = temp_dir("replace");
        let final_path = dir.join("9.mp3");
        std::fs::write(&final_path, b"old").unwrap();

        let mut writer = CacheWriter::create(&final_path).await.unwrap();
        writer.write(b"new").await.unwrap();
        writer.finish().await.unwrap();
        assert_eq!(std::fs::read(&final_path).unwrap(), b"new");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn extension_prefers_source_path_and_sanitizes() {
        let file = TrackFile {
            source_id: SourceId(1),
            source_kind: lekis_types::SourceKind::Local,
            path: "music/a.FLAC".into(),
            external_id: None,
            quality_score: 100,
            duration_ms: 1000,
            replaygain: Default::default(),
            start_ms: 0,
            end_ms: None,
            cue_path: None,
        };
        let media = MediaSource {
            track_id: TrackId(1),
            location: MediaLocation::Vfs {
                source_id: SourceId(1),
                path: "music/a.FLAC".into(),
            },
            duration_hint_ms: 1000,
            gain_db: None,
            range_ms: None,
        };
        assert_eq!(extension_for(&file, &media), "flac");

        let media = MediaSource {
            track_id: TrackId(1),
            location: MediaLocation::Url {
                url: "https://host/stream?token=1".into(),
                headers: Vec::new(),
            },
            duration_hint_ms: 0,
            gain_db: None,
            range_ms: None,
        };
        let file = TrackFile {
            path: String::new(),
            external_id: Some("track-id-without-extension".into()),
            ..file
        };
        assert_eq!(extension_for(&file, &media), "bin");
    }

    #[test]
    fn opus_offline_profile_targets_real_opus_with_aac_fallback() {
        const { assert!(lekis_playback::NATIVE_OPUS_DECODE_SUPPORTED) };
        assert_eq!(OfflineTranscodeProfile::Original.target_ext(), None);
        assert_eq!(OfflineTranscodeProfile::Opus128.target_ext(), Some("opus"));
        assert_eq!(OfflineTranscodeProfile::Opus192.target_ext(), Some("opus"));
        assert_eq!(OfflineTranscodeProfile::Aac256.target_ext(), Some("m4a"));

        assert_eq!(
            OfflineTranscodeProfile::Opus128.ffmpeg_codec_candidates(),
            &[("opus", "libopus", "128k"), ("m4a", "aac", "128k")]
        );
        assert_eq!(
            OfflineTranscodeProfile::Opus192.ffmpeg_codec_candidates(),
            &[("opus", "libopus", "192k"), ("m4a", "aac", "192k")]
        );
        assert_eq!(
            OfflineTranscodeProfile::Aac256.ffmpeg_codec_candidates(),
            &[("m4a", "aac", "256k")]
        );
    }

    #[tokio::test]
    async fn copy_vfs_handles_short_range_reads_and_cleans_transcode_artifacts() {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_types::SourceKind;
        use lekis_vfs::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
        use std::ops::Range;

        struct ShortReadVfs(Vec<u8>);

        #[async_trait]
        impl Vfs for ShortReadVfs {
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
                // Simulate a WebDAV server capping 206 responses to 64 KiB (< 512 KiB CHUNK).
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

        let mut payload = vec![0x55u8; 200 * 1024];
        payload[..4].copy_from_slice(b"fLaC");
        let dir = temp_dir("short-vfs");
        let cfg = crate::CoreConfig::for_tests(&dir);
        let core = crate::LekisCore::new(cfg, crate::PlatformServices::in_memory()).unwrap();
        let final_path = dir.join("1.flac");
        let mut writer = CacheWriter::create(&final_path).await.unwrap();
        let mut progress = Progress::new(&core.services, TrackId(1), Some(payload.len() as u64));
        let cancel = AtomicBool::new(false);
        let vfs: Arc<dyn Vfs> = Arc::new(ShortReadVfs(payload.clone()));
        let vpath = VfsPath::parse("track.flac").unwrap();

        let copied = copy_vfs(
            &vfs,
            &vpath,
            Some(payload.len() as u64),
            &mut writer,
            &mut progress,
            &cancel,
        )
        .await
        .unwrap();
        assert_eq!(copied, payload.len() as u64);
        writer.finish().await.unwrap();
        assert_eq!(std::fs::read(&final_path).unwrap(), payload);

        // Also verify *.transcode.* artifacts are removed by remove_parts_for.
        let transcode_tmp = dir.join("42.transcode.opus");
        std::fs::write(&transcode_tmp, b"partial").unwrap();
        assert_eq!(remove_parts_for(&dir, TrackId(42)).await, 1);
        assert!(!transcode_tmp.exists());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
