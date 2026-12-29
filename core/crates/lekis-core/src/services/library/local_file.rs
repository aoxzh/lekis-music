//! Issue #23：本地音频文件路径解析（含移动硬盘卷重定位）与安全删除（回收站 / 永久删除）。

use super::LibraryService;
use crate::{offline, runtime::Services, LekisCore};
use lekis_playback::EngineCommand;
use lekis_types::*;
use lekis_vfs::{LocalVfs, VfsPath};
use std::path::{Path, PathBuf};
use std::sync::Arc;

/// 曲目优先级最高的本地文件副本实时信息（供「在文件管理器中显示」与「从磁盘删除」使用）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalTrackFileInfo {
    /// 所属本地音源 ID。
    pub source_id: SourceId,
    /// 源内规范化相对路径（`file.path`）。
    pub relative_path: String,
    /// 经移动硬盘重定位与路径校验后的本机绝对路径。
    pub absolute_path: String,
    /// 文件大小（字节；文件存在时取磁盘实时大小，否则回退资料库记录值）。
    pub size_bytes: u64,
    /// 音质徽章（如 `FLAC 24/96`）。
    pub format: Option<String>,
    /// 该文件当前是否存在于磁盘上。
    pub exists_on_disk: bool,
    /// 共享同一底层文件的曲目总数（`> 1` 时禁止单曲删除）。
    pub shared_track_count: u32,
    /// 是否属于 CUE 整轨分轨文件（为 `true` 时禁止单曲删除）。
    pub is_cue: bool,
    /// 除当前本地副本之外的其他音源副本数（`> 0` 时仅删本地副本，不移除曲目）。
    pub other_source_count: u32,
    /// 是否允许安全删除该本地文件副本。
    pub can_delete_file: bool,
    /// 若禁止删除，给出面向用户的拦截原因。
    pub delete_blocked_reason: Option<String>,
}

/// 删除本地曲目文件后的执行摘要。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeleteLocalTrackResult {
    /// 已删除（或已确认不存在）的本机绝对路径。
    pub deleted_path: String,
    /// 文件是否实际移入了系统回收站 / 废纸篓（永久删除或文件原本缺失时为 `false`）。
    pub trashed: bool,
    /// 该曲目是否因无其他剩余来源而从资料库移除。
    pub track_removed: bool,
    /// 该曲目是否已从播放队列中同步驱逐。
    pub queue_evicted: bool,
}

/// 同步释放播放引擎持有的指定曲目解码 / 预装句柄（可选从队列彻底移除），避免 Windows 文件锁。
pub(crate) async fn evict_track_from_engine(
    services: &Services,
    track_id: TrackId,
    remove_from_queue: bool,
) -> bool {
    let (tx, rx) = tokio::sync::oneshot::channel();
    if services
        .engine
        .send(EngineCommand::EvictTrack {
            track_id,
            remove_from_queue,
            reply: tx,
        })
        .is_ok()
    {
        rx.await.unwrap_or(false)
    } else {
        false
    }
}

/// 曲目即将从资料库移除时，尽力清理其离线下载与流媒体磁盘缓存，避免 SQLite 级联删行后留下孤立文件。
pub(crate) async fn cleanup_removed_track_caches(services: &Arc<Services>, track_id: TrackId) {
    let _ = offline::remove(services, track_id).await;
    let _ = services.stream_cache.invalidate(track_id, None).await;
}

/// 将本地音源根路径（含移动硬盘卷重定位）与规范化 [`VfsPath`] 拼接为本机绝对路径。
fn resolve_local_path(
    root_path: &str,
    volume_id: Option<&str>,
    volume_mount_point: Option<&str>,
    vfs_path: &VfsPath,
) -> Result<PathBuf> {
    let local = LocalVfs::open_or_relink(root_path, volume_id, volume_mount_point.map(Path::new))?;
    let mut full = local.root().to_path_buf();
    for part in vfs_path.as_str().split('/').filter(|s| !s.is_empty()) {
        full.push(part);
    }
    Ok(full)
}

/// 删除磁盘上的单个音频文件（绝不触碰同目录侧车文件如 `cover.jpg` / `.lekis-meta.json`）。
///
/// 返回 `Ok(true)` 表示文件已实际移入系统回收站；`Ok(false)` 表示永久删除或文件原本已不存在。
async fn delete_audio_file_on_disk(abs_path: &Path, move_to_trash: bool) -> Result<bool> {
    match tokio::fs::symlink_metadata(abs_path).await {
        Ok(meta) => {
            if meta.is_dir() {
                return Err(LekisError::invalid("目标路径是目录，拒绝删除"));
            }
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            return Ok(false);
        }
        Err(e) => {
            return Err(LekisError::new(
                ErrorCode::Io,
                format!("读取本地文件状态失败: {e}"),
            ));
        }
    }

    #[cfg(any(target_os = "windows", target_os = "macos", target_os = "linux"))]
    if move_to_trash {
        let path_owned = abs_path.to_path_buf();
        let trash_res = tokio::task::spawn_blocking(move || trash::delete(&path_owned))
            .await
            .map_err(|e| LekisError::internal(format!("trash worker panicked: {e}")))?;
        return match trash_res {
            Ok(()) => Ok(true),
            Err(e) => {
                // 若文件在调用期间已被外部删除，按成功处理以便继续清理资料库。
                if matches!(
                    tokio::fs::symlink_metadata(abs_path).await,
                    Err(ref io_err) if io_err.kind() == std::io::ErrorKind::NotFound
                ) {
                    Ok(false)
                } else {
                    Err(LekisError::new(
                        ErrorCode::Io,
                        format!("移入系统回收站失败: {e}"),
                    ))
                }
            }
        };
    }

    #[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
    let _ = move_to_trash;

    match tokio::fs::remove_file(abs_path).await {
        Ok(()) => Ok(false),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(false),
        Err(e) => Err(LekisError::new(
            ErrorCode::Io,
            format!("删除本地音频文件失败: {e}"),
        )),
    }
}

impl LibraryService {
    /// 查询曲目优先级最高的本地文件副本详情（含移动硬盘重定位后的实时绝对路径与可删状态）。
    pub async fn track_local_file_info(&self, id: TrackId) -> Result<Option<LocalTrackFileInfo>> {
        let Some(lib) = id.as_library_track() else {
            return Ok(None);
        };
        let s = self.services.clone();
        self.run(async move {
            let Some(copy) = s.library.local_track_file_copy(lib.track_id()).await? else {
                return Ok(None);
            };
            let vfs_path = VfsPath::parse(&copy.relative_path)
                .filter(|p| !p.is_root())
                .ok_or_else(|| LekisError::invalid("本地文件路径非法"))?;
            let abs_path = resolve_local_path(
                &copy.root_path,
                copy.volume_id.as_deref(),
                copy.volume_mount_point.as_deref(),
                &vfs_path,
            )?;
            let meta = tokio::fs::metadata(&abs_path).await.ok();
            let exists_on_disk = meta.as_ref().is_some_and(|m| m.is_file());
            let size_bytes = meta
                .filter(|m| m.is_file())
                .map(|m| m.len())
                .unwrap_or(copy.size_bytes);

            Ok(Some(LocalTrackFileInfo {
                source_id: copy.source_id,
                relative_path: vfs_path.as_str().to_string(),
                absolute_path: abs_path.to_string_lossy().into_owned(),
                size_bytes,
                format: copy.format,
                exists_on_disk,
                shared_track_count: copy.shared_track_count,
                is_cue: copy.is_cue,
                other_source_count: copy.other_source_count,
                can_delete_file: copy.can_delete_file,
                delete_blocked_reason: copy.delete_blocked_reason,
            }))
        })
        .await
    }

    /// 解析本地音源中指定相对子目录的实时本机绝对路径（空串解析根目录）；
    /// 非本地音源或目标目录不存在于磁盘时返回 `Ok(None)`，路径越界（`..`）返回 `Invalid`。
    pub async fn source_local_folder_path(
        &self,
        source_id: SourceId,
        relative_path: String,
    ) -> Result<Option<String>> {
        let s = self.services.clone();
        self.run(async move {
            let source = s.library.get_source(source_id).await?;
            if source.kind != SourceKind::Local {
                return Ok(None);
            }
            let vfs_path = VfsPath::parse(&relative_path)
                .ok_or_else(|| LekisError::invalid("文件夹路径非法"))?;
            let volume_id = source
                .options
                .get("volume_id")
                .map(|v| v.trim())
                .filter(|v| !v.is_empty());
            let volume_mount = source
                .options
                .get("volume_mount_point")
                .map(|v| v.trim())
                .filter(|v| !v.is_empty());
            let Some(root_path) = source.effective_local_root() else {
                return Err(LekisError::invalid(
                    "local source root must be an absolute path",
                ));
            };
            let abs_path = resolve_local_path(root_path, volume_id, volume_mount, &vfs_path)?;
            if tokio::fs::metadata(&abs_path)
                .await
                .is_ok_and(|m| m.is_dir())
            {
                Ok(Some(abs_path.to_string_lossy().into_owned()))
            } else {
                Ok(None)
            }
        })
        .await
    }

    /// 安全删除曲目的本地音频文件副本（支持桌面回收站 / 永久删除）。
    ///
    /// 严格保护 CUE 整轨与多曲目共享文件；删除磁盘文件前同步释放播放引擎解码/预装句柄，
    /// 并在曲目无其他剩余来源时驱逐播放队列、清理离线与流媒体缓存，随后广播 `Catalog` 变更。
    pub async fn delete_local_track_file(
        &self,
        id: TrackId,
        move_to_trash: bool,
    ) -> Result<DeleteLocalTrackResult> {
        let track_id = id.require_library_track("删除本地曲目文件")?.track_id();
        let s = self.services.clone();
        self.run(async move {
            let copy = s
                .library
                .local_track_file_copy(track_id)
                .await?
                .ok_or_else(|| LekisError::unsupported("该曲目没有可删除的本地文件副本"))?;
            if !copy.can_delete_file {
                return Err(LekisError::unsupported(
                    copy.delete_blocked_reason
                        .unwrap_or_else(|| "当前本地文件副本不允许单曲删除".to_string()),
                ));
            }
            let vfs_path = VfsPath::parse(&copy.relative_path)
                .filter(|p| !p.is_root())
                .ok_or_else(|| LekisError::invalid("本地文件路径非法"))?;
            let normalized_path = vfs_path.as_str().to_string();

            // TOCTOU 二次校验：执行任何驱逐或磁盘删除前再次核验 CUE / 多曲目共享保护。
            let exists_in_library = s
                .library
                .ensure_file_copy_deletable(copy.source_id, normalized_path.clone())
                .await?;
            if !exists_in_library {
                return Err(LekisError::not_found("资料库中未找到对应的本地文件副本"));
            }

            let abs_path = resolve_local_path(
                &copy.root_path,
                copy.volume_id.as_deref(),
                copy.volume_mount_point.as_deref(),
                &vfs_path,
            )?;

            // 先同步释放播放引擎持有的文件句柄（Windows 共享锁）；无其他音源副本时一并驱逐队列。
            let remove_from_queue = copy.other_source_count == 0;
            let evicted = evict_track_from_engine(&s, track_id, remove_from_queue).await;
            let queue_evicted = remove_from_queue && evicted;

            // 仅删除音频文件本身，不动 cover.jpg / .lekis-meta.json 等目录侧车文件。
            let trashed = delete_audio_file_on_disk(&abs_path, move_to_trash).await?;

            // 若预计会级联删除 track 行，先于 remove_file_copy 清理磁盘缓存（避免 ON DELETE CASCADE
            // 抹掉缓存表记录后找不到对应磁盘路径）。
            if remove_from_queue {
                cleanup_removed_track_caches(&s, track_id).await;
            }

            s.library
                .remove_file_copy(copy.source_id, normalized_path)
                .await?;

            let track_removed = matches!(
                s.library.get_track(track_id).await,
                Err(ref e) if e.code == ErrorCode::NotFound
            );
            if track_removed && !remove_from_queue {
                cleanup_removed_track_caches(&s, track_id).await;
            }

            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog,
            });

            Ok(DeleteLocalTrackResult {
                deleted_path: abs_path.to_string_lossy().into_owned(),
                trashed,
                track_removed,
                queue_evicted,
            })
        })
        .await
    }
}

impl LekisCore {
    /// 查询曲目优先级最高的本地文件副本详情（Issue #23）。
    pub async fn track_local_file_info(
        &self,
        track_id: TrackId,
    ) -> Result<Option<LocalTrackFileInfo>> {
        self.library().track_local_file_info(track_id).await
    }

    /// 解析本地音源中指定子目录的实时绝对路径（Issue #23）。
    pub async fn source_local_folder_path(
        &self,
        source_id: SourceId,
        relative_path: String,
    ) -> Result<Option<String>> {
        self.library()
            .source_local_folder_path(source_id, relative_path)
            .await
    }

    /// 安全删除曲目的本地音频文件副本（Issue #23）。
    pub async fn delete_local_track_file(
        &self,
        track_id: TrackId,
        move_to_trash: bool,
    ) -> Result<DeleteLocalTrackResult> {
        self.library()
            .delete_local_track_file(track_id, move_to_trash)
            .await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, EventListener, PlatformServices};
    use lekis_library::{CueTrackSlice, ScannedFile, ScannedTags};
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    fn test_dir(name: &str) -> PathBuf {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-local-file-{name}-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    fn write_pcm_wav(path: &Path, frames: u32) {
        let sample_rate = 8_000u32;
        let channels = 2u16;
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
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent).unwrap();
        }
        std::fs::write(path, buf).unwrap();
    }

    struct CaptureEvents(Mutex<Vec<CoreEvent>>);

    impl EventListener for CaptureEvents {
        fn on_event(&self, event: CoreEvent) {
            self.0.lock().unwrap().push(event);
        }
    }

    async fn add_local_source(core: &LekisCore, music_dir: &Path) -> Result<SourceId> {
        core.add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local".into(),
            addresses: vec![music_dir.to_string_lossy().into_owned()],
            root_path: music_dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await
    }

    #[tokio::test]
    async fn track_local_file_info_and_source_local_folder_path_basics() -> Result<()> {
        let dir = test_dir("info-folder");
        let music = dir.join("music");
        let album_dir = music.join("Artist").join("Album");
        std::fs::create_dir_all(&album_dir).unwrap();
        let wav_path = album_dir.join("01. Track.wav");
        write_pcm_wav(&wav_path, 8_000);
        let expected_size = std::fs::metadata(&wav_path).unwrap().len();

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let local_sid = add_local_source(&core, &music).await?;
        let webdav_sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "NAS".into(),
                addresses: vec!["http://127.0.0.1:8080/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: local_sid,
                path: "Artist/Album/01. Track.wav".into(),
                size: 10, // 故意与磁盘真实大小不同，验证 info 返回磁盘实时大小
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Local Track".into(),
                    artists: vec!["Artist".into()],
                    album: Some("Album".into()),
                    duration_ms: 1_000,
                    audio: Some(AudioProps {
                        codec: Codec::Wav,
                        sample_rate: 8_000,
                        bit_depth: Some(16),
                        channels: 2,
                        bitrate_kbps: Some(256),
                    }),
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: webdav_sid,
                path: "remote.flac".into(),
                size: 500,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Remote Only".into(),
                    artists: vec!["Remote Artist".into()],
                    duration_ms: 1_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

        let rows = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        let local_id = rows.iter().find(|r| r.title == "Local Track").unwrap().id;
        let remote_id = rows.iter().find(|r| r.title == "Remote Only").unwrap().id;

        // 1) 本地曲目返回实时绝对路径与磁盘大小。
        let info = core
            .track_local_file_info(local_id)
            .await?
            .expect("local info");
        assert_eq!(info.source_id, local_sid);
        assert_eq!(info.relative_path, "Artist/Album/01. Track.wav");
        assert_eq!(PathBuf::from(&info.absolute_path), wav_path);
        assert!(info.exists_on_disk);
        assert_eq!(info.size_bytes, expected_size);
        assert_eq!(info.shared_track_count, 1);
        assert!(!info.is_cue);
        assert_eq!(info.other_source_count, 0);
        assert!(info.can_delete_file);
        assert!(info.delete_blocked_reason.is_none());

        // 2) 非本地曲目与合成负数 ID 返回 None。
        assert_eq!(core.track_local_file_info(remote_id).await?, None);
        assert_eq!(core.track_local_file_info(TrackId(-42)).await?, None);
        assert_eq!(core.track_local_file_info(TrackId(0)).await?, None);

        // 3) source_local_folder_path：空串解析根、子目录解析真实路径、文件/缺失返回 None、越界报错、非本地返回 None。
        assert_eq!(
            core.source_local_folder_path(local_sid, String::new())
                .await?
                .map(PathBuf::from),
            Some(music.clone())
        );
        assert_eq!(
            core.source_local_folder_path(local_sid, "Artist/Album".into())
                .await?
                .map(PathBuf::from),
            Some(album_dir.clone())
        );
        assert_eq!(
            core.source_local_folder_path(local_sid, "Artist/Missing".into())
                .await?,
            None
        );
        assert_eq!(
            core.source_local_folder_path(local_sid, "Artist/Album/01. Track.wav".into())
                .await?,
            None
        );
        let err = core
            .source_local_folder_path(local_sid, "../escape".into())
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::InvalidArgument);
        assert_eq!(
            core.source_local_folder_path(webdav_sid, String::new())
                .await?,
            None
        );

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn delete_local_track_file_normal_preserves_sidecars_and_cleans_caches() -> Result<()> {
        let dir = test_dir("delete-normal");
        let music = dir.join("music");
        let album_dir = music.join("Album");
        std::fs::create_dir_all(&album_dir).unwrap();
        let wav_path = album_dir.join("song.wav");
        let cover_path = album_dir.join("cover.jpg");
        let sidecar_path = album_dir.join(".lekis-meta.json");
        write_pcm_wav(&wav_path, 4_000);
        std::fs::write(&cover_path, b"jpeg").unwrap();
        std::fs::write(&sidecar_path, b"{}").unwrap();

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let events = Arc::new(CaptureEvents(Mutex::new(Vec::new())));
        core.add_listener(events.clone());

        let local_sid = add_local_source(&core, &music).await?;
        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![ScannedFile {
            source_id: local_sid,
            path: "Album/song.wav".into(),
            size: std::fs::metadata(&wav_path).unwrap().len(),
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Delete Me".into(),
                artists: vec!["Artist".into()],
                album: Some("Album".into()),
                duration_ms: 500,
                ..Default::default()
            },
        }])
        .await?;

        let track_id = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;

        // 预先植入离线缓存与流媒体缓存磁盘文件 + DB 行，验证删除曲目后不会留下孤立缓存文件。
        let offline_file = dir.join("offline").join(format!("{}.wav", track_id.0));
        let stream_file = dir.join("stream_cache").join(format!("{}.wav", track_id.0));
        std::fs::create_dir_all(offline_file.parent().unwrap()).unwrap();
        std::fs::create_dir_all(stream_file.parent().unwrap()).unwrap();
        std::fs::write(&offline_file, b"offline-cache").unwrap();
        std::fs::write(&stream_file, b"stream-cache").unwrap();
        lib.upsert_offline_queued(
            track_id,
            local_sid,
            offline_file.to_string_lossy().into_owned(),
            13,
        )
        .await?;
        lib.stream_cache_upsert(
            track_id,
            local_sid,
            stream_file.to_string_lossy().into_owned(),
            12,
        )
        .await?;

        let result = core.delete_local_track_file(track_id, false).await?;
        assert_eq!(PathBuf::from(&result.deleted_path), wav_path);
        assert!(!result.trashed);
        assert!(result.track_removed);
        assert!(!result.queue_evicted);

        assert!(!wav_path.exists(), "audio file must be deleted");
        assert!(cover_path.exists(), "cover.jpg sidecar must be preserved");
        assert!(
            sidecar_path.exists(),
            ".lekis-meta.json sidecar must be preserved"
        );
        assert!(
            !offline_file.exists(),
            "offline cache file must be removed to avoid orphans"
        );
        assert!(
            !stream_file.exists(),
            "stream cache file must be removed to avoid orphans"
        );
        assert!(core.get_track(track_id).await.is_err());
        assert!(events.0.lock().unwrap().iter().any(|e| matches!(
            e,
            CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog
            }
        )));

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn delete_local_track_file_blocks_cue_shared_remote_and_synthetic() -> Result<()> {
        let dir = test_dir("delete-blocked");
        let music = dir.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let cue_wav = music.join("disc.wav");
        let shared_wav = music.join("shared.wav");
        write_pcm_wav(&cue_wav, 8_000);
        write_pcm_wav(&shared_wav, 8_000);

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let local_sid = add_local_source(&core, &music).await?;
        let webdav_sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "NAS".into(),
                addresses: vec!["http://127.0.0.1:8080/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let lib = core.library().services.library.clone();
        // 1) CUE 整轨分轨。
        lib.upsert_cue_file(
            local_sid,
            "disc.wav".into(),
            std::fs::metadata(&cue_wav).unwrap().len(),
            1,
            None,
            "disc.cue".into(),
            vec![
                CueTrackSlice {
                    start_ms: 0,
                    end_ms: Some(500),
                    tags: ScannedTags {
                        title: "Cue Track 1".into(),
                        artists: vec!["Cue Artist".into()],
                        album: Some("Cue Album".into()),
                        duration_ms: 500,
                        ..Default::default()
                    },
                },
                CueTrackSlice {
                    start_ms: 500,
                    end_ms: Some(1_000),
                    tags: ScannedTags {
                        title: "Cue Track 2".into(),
                        artists: vec!["Cue Artist".into()],
                        album: Some("Cue Album".into()),
                        duration_ms: 500,
                        ..Default::default()
                    },
                },
            ],
        )
        .await?;

        // 2) 多曲目共享同一非 CUE 文件（通过直接写入第二条 track_file 构造）。
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: local_sid,
                path: "shared.wav".into(),
                size: std::fs::metadata(&shared_wav).unwrap().len(),
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Shared A".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 1_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: webdav_sid,
                path: "remote.flac".into(),
                size: 100,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Remote Track".into(),
                    artists: vec!["Remote".into()],
                    duration_ms: 1_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

        let rows = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 20,
            })
            .await?;
        let cue_id = rows.iter().find(|r| r.title == "Cue Track 1").unwrap().id;
        let shared_a_id = rows.iter().find(|r| r.title == "Shared A").unwrap().id;
        let remote_id = rows.iter().find(|r| r.title == "Remote Track").unwrap().id;

        // 让 Remote Track 也绑定到 shared.wav 的同一 file_id，模拟多曲目共享底层文件。
        {
            let db_path = core.config().data_dir.join("library.sqlite");
            let conn = rusqlite::Connection::open(&db_path).unwrap();
            let shared_file_id: i64 = conn
                .query_row(
                    "SELECT id FROM file WHERE source_id = ?1 AND path = 'shared.wav'",
                    rusqlite::params![local_sid.0],
                    |r| r.get(0),
                )
                .unwrap();
            conn.execute(
                "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score, start_ms, end_ms, cue_path)
                 VALUES (?1, ?2, ?3, '', 10, 0, NULL, NULL)",
                rusqlite::params![remote_id.0, shared_file_id, local_sid.0],
            )
            .unwrap();
        }

        // CUE 被拦截且磁盘文件保留。
        let cue_info = core.track_local_file_info(cue_id).await?.unwrap();
        assert!(cue_info.is_cue);
        assert!(!cue_info.can_delete_file);
        assert!(cue_info.delete_blocked_reason.is_some());
        let err = core
            .delete_local_track_file(cue_id, false)
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);
        assert!(cue_wav.exists());

        // 多曲目共享文件被拦截且磁盘文件保留。
        let shared_info = core.track_local_file_info(shared_a_id).await?.unwrap();
        assert_eq!(shared_info.shared_track_count, 2);
        assert!(!shared_info.can_delete_file);
        let err = core
            .delete_local_track_file(shared_a_id, false)
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);
        assert!(shared_wav.exists());

        // 合成负数 ID 被拦截。
        let err = core
            .delete_local_track_file(TrackId(-1), false)
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);

        // 纯远端曲目（再建一首没有本地副本的）被拦截。
        lib.upsert_scanned(vec![ScannedFile {
            source_id: webdav_sid,
            path: "remote_only_2.flac".into(),
            size: 100,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Pure Remote".into(),
                artists: vec!["Remote".into()],
                duration_ms: 1_000,
                ..Default::default()
            },
        }])
        .await?;
        let pure_remote_id = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 20,
            })
            .await?
            .into_iter()
            .find(|r| r.title == "Pure Remote")
            .unwrap()
            .id;
        let err = core
            .delete_local_track_file(pure_remote_id, false)
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn delete_local_track_file_evicts_playing_track_and_releases_handle() -> Result<()> {
        let dir = test_dir("delete-playing");
        let music = dir.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let wav_a = music.join("01. Active.wav");
        let wav_b = music.join("02. Next.wav");
        write_pcm_wav(&wav_a, 32_000); // ~4 s
        write_pcm_wav(&wav_b, 32_000);

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let local_sid = add_local_source(&core, &music).await?;
        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: local_sid,
                path: "01. Active.wav".into(),
                size: std::fs::metadata(&wav_a).unwrap().len(),
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Active".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: local_sid,
                path: "02. Next.wav".into(),
                size: std::fs::metadata(&wav_b).unwrap().len(),
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Next".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

        let rows = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        let active_id = rows.iter().find(|r| r.title == "Active").unwrap().id;
        let next_id = rows.iter().find(|r| r.title == "Next").unwrap().id;

        // 开始播放 Active，并等待引擎进入队列并打开解码文件句柄。
        core.play_tracks(vec![active_id, next_id], 0)?;
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            let snap = core.playback_snapshot();
            if snap.track_id == Some(active_id) && snap.queue_len == 2 {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert_eq!(core.playback_snapshot().track_id, Some(active_id));

        // 即使文件处于播放/已打开状态，Windows 上也能无锁冲突地同步释放并删除。
        let res = core.delete_local_track_file(active_id, false).await?;
        assert!(res.track_removed);
        assert!(res.queue_evicted);
        assert!(!wav_a.exists());
        assert!(wav_b.exists());

        let snap = core.playback_snapshot();
        assert_eq!(snap.queue_len, 1);
        assert_eq!(&*snap.queue, &[next_id]);
        assert_eq!(snap.track_id, Some(next_id));

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn delete_local_track_file_multi_source_keeps_track_and_queue_entry() -> Result<()> {
        let dir = test_dir("delete-multi-source");
        let music = dir.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let wav_path = music.join("unified.wav");
        write_pcm_wav(&wav_path, 16_000);

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let local_sid = add_local_source(&core, &music).await?;
        let nas_sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "NAS".into(),
                addresses: vec!["http://127.0.0.1:8080/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: local_sid,
                path: "unified.wav".into(),
                size: std::fs::metadata(&wav_path).unwrap().len(),
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Unified Song".into(),
                    artists: vec!["Same Artist".into()],
                    album: Some("Same Album".into()),
                    duration_ms: 2_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: nas_sid,
                path: "unified.flac".into(),
                size: 50_000,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Unified Song".into(),
                    artists: vec!["Same Artist".into()],
                    album: Some("Same Album".into()),
                    duration_ms: 2_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

        let rows = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(rows.len(), 1);
        let track_id = rows[0].id;

        let info = core.track_local_file_info(track_id).await?.unwrap();
        assert_eq!(info.other_source_count, 1);
        assert!(info.can_delete_file);

        // 入队播放后再删本地副本：应释放本地文件句柄，但保留曲目与队列项。
        core.play_tracks(vec![track_id], 0)?;
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            if core.playback_snapshot().track_id == Some(track_id) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }

        let res = core.delete_local_track_file(track_id, false).await?;
        assert!(!wav_path.exists());
        assert!(!res.track_removed);
        assert!(!res.queue_evicted);

        // 曲目与远端副本依然存在，播放队列项未被移除。
        assert!(core.get_track(track_id).await.is_ok());
        assert_eq!(core.track_local_file_info(track_id).await?, None);
        let sources = core.track_sources(track_id).await?;
        assert_eq!(sources.len(), 1);
        assert_eq!(sources[0].source_id, nas_sid);
        assert_eq!(&*core.playback_snapshot().queue, &[track_id]);

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn delete_local_track_file_missing_on_disk_cleans_library_cleanly() -> Result<()> {
        let dir = test_dir("delete-missing");
        let music = dir.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let wav_a = music.join("gone_perm.wav");
        let wav_b = music.join("gone_trash.wav");
        write_pcm_wav(&wav_a, 4_000);
        write_pcm_wav(&wav_b, 4_000);

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let local_sid = add_local_source(&core, &music).await?;
        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: local_sid,
                path: "gone_perm.wav".into(),
                size: 100,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Gone Perm".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 500,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: local_sid,
                path: "gone_trash.wav".into(),
                size: 100,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Gone Trash".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 500,
                    ..Default::default()
                },
            },
        ])
        .await?;

        // 模拟文件已在外部被删。
        std::fs::remove_file(&wav_a).unwrap();
        std::fs::remove_file(&wav_b).unwrap();

        let rows = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        let id_perm = rows.iter().find(|r| r.title == "Gone Perm").unwrap().id;
        let id_trash = rows.iter().find(|r| r.title == "Gone Trash").unwrap().id;

        let info = core.track_local_file_info(id_perm).await?.unwrap();
        assert!(!info.exists_on_disk);
        assert!(info.can_delete_file);

        let r1 = core.delete_local_track_file(id_perm, false).await?;
        assert!(!r1.trashed);
        assert!(r1.track_removed);
        assert!(core.get_track(id_perm).await.is_err());

        let r2 = core.delete_local_track_file(id_trash, true).await?;
        assert!(!r2.trashed);
        assert!(r2.track_removed);
        assert!(core.get_track(id_trash).await.is_err());

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn delete_duplicate_file_evicts_playing_handle_and_cleans_disk_caches() -> Result<()> {
        let dir = test_dir("delete-dup");
        let music = dir.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let wav_path = music.join("dup.wav");
        write_pcm_wav(&wav_path, 32_000);

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let local_sid = add_local_source(&core, &music).await?;
        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![ScannedFile {
            source_id: local_sid,
            path: "dup.wav".into(),
            size: std::fs::metadata(&wav_path).unwrap().len(),
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Dup Playing".into(),
                artists: vec!["Artist".into()],
                duration_ms: 4_000,
                ..Default::default()
            },
        }])
        .await?;
        let track_id = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;

        let offline_file = dir.join("offline").join(format!("{}.wav", track_id.0));
        let stream_file = dir.join("stream_cache").join(format!("{}.wav", track_id.0));
        std::fs::create_dir_all(offline_file.parent().unwrap()).unwrap();
        std::fs::create_dir_all(stream_file.parent().unwrap()).unwrap();
        std::fs::write(&offline_file, b"off").unwrap();
        std::fs::write(&stream_file, b"str").unwrap();
        lib.upsert_offline_queued(
            track_id,
            local_sid,
            offline_file.to_string_lossy().into_owned(),
            3,
        )
        .await?;
        lib.stream_cache_upsert(
            track_id,
            local_sid,
            stream_file.to_string_lossy().into_owned(),
            3,
        )
        .await?;

        core.play_tracks(vec![track_id], 0)?;
        let deadline = Instant::now() + Duration::from_secs(3);
        while Instant::now() < deadline {
            if core.playback_snapshot().track_id == Some(track_id) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }

        let removed = core
            .delete_duplicate_file(local_sid, "dup.wav".into(), true)
            .await?;
        assert!(removed);
        assert!(!wav_path.exists());
        assert!(!offline_file.exists());
        assert!(!stream_file.exists());
        assert_eq!(core.playback_snapshot().queue_len, 0);

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// Issue #23：旧版 UI 添加的本地音源在 SQLite 中 `root_path = ''`、绝对路径仅存于
    /// `addresses_json[0]` 时，`track_local_file_info`、`source_local_folder_path` 与
    /// `delete_local_track_file` 必须全部通过回退路径正常工作。
    #[tokio::test]
    async fn empty_root_path_legacy_local_source_supports_info_folder_and_delete() -> Result<()> {
        let dir = test_dir("legacy-empty-root");
        let music = dir.join("music");
        let sub = music.join("Artist").join("Album");
        std::fs::create_dir_all(&sub).unwrap();
        let wav_path = sub.join("01. Legacy.wav");
        write_pcm_wav(&wav_path, 4_000);
        let expected_size = std::fs::metadata(&wav_path).unwrap().len();

        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        // 1) 写时规范化：add_source 传入空 root_path 自动镜像 addresses[0]。
        let sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Legacy Local".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        let saved_sources = core.list_sources().await?;
        let saved = saved_sources.iter().find(|s| s.id == Some(sid)).unwrap();
        assert_eq!(PathBuf::from(&saved.root_path), music);

        // 2) 模拟已存在旧库：直接把 SQLite 中该源的 root_path 置空，验证读时回退。
        let db_path = dir.join("data").join("library.sqlite");
        {
            let conn = rusqlite::Connection::open(&db_path).expect("open sqlite");
            conn.execute(
                "UPDATE source SET root_path = '' WHERE id = ?1",
                rusqlite::params![sid.0],
            )
            .expect("clear root_path");
        }

        let lib = core.library().services.library.clone();
        lib.upsert_scanned(vec![ScannedFile {
            source_id: sid,
            path: "Artist/Album/01. Legacy.wav".into(),
            size: expected_size,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Legacy Track".into(),
                artists: vec!["Artist".into()],
                album: Some("Album".into()),
                duration_ms: 500,
                ..Default::default()
            },
        }])
        .await?;
        let track_id = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;

        let info = core
            .track_local_file_info(track_id)
            .await?
            .expect("local info with empty root_path");
        assert_eq!(PathBuf::from(&info.absolute_path), wav_path);
        assert!(info.exists_on_disk);
        assert!(info.can_delete_file);

        assert_eq!(
            core.source_local_folder_path(sid, String::new())
                .await?
                .map(PathBuf::from),
            Some(music.clone())
        );
        assert_eq!(
            core.source_local_folder_path(sid, "Artist/Album".into())
                .await?
                .map(PathBuf::from),
            Some(sub.clone())
        );

        let res = core.delete_local_track_file(track_id, false).await?;
        assert_eq!(PathBuf::from(&res.deleted_path), wav_path);
        assert!(res.track_removed);
        assert!(!wav_path.exists());

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
