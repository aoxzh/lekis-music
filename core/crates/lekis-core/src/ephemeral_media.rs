//! 临时播放媒体（`PlayableId::ConnectMedia`）的只读封面与歌词解析。
//!
//! 严格遵守 v2.0 四层身份隔离契约：
//! - 临时媒体（`DroppedFile` / `UnindexedVfs` / `TrackCopy` / `ConnectPeer` / `DlnaCast`）
//!   仅在内存 [`crate::connect::media::RemoteMediaRegistry`] 中缓存封面引用与歌词，
//!   **绝不写入** `track` / `album` / `lyrics` / `user_state` / `playlist_item` 曲库表；
//! - 封面缩略图复用内容寻址的本机 WebP 缓存，但不绑定任何曲库实体。

use crate::artwork_local;
use crate::connect::media::RemoteLocation;
use crate::enrich::{self, ArtworkTarget};
use crate::lyrics_local;
use crate::runtime::Services;
use lekis_playback::VfsProvider as _;
use lekis_types::{ArtworkId, ConnectMediaId, Lyrics, Result, TrackId};
use lekis_vfs::local::LocalVfs;
use lekis_vfs::VfsPath;
use std::path::{Path, PathBuf};
use std::sync::Arc;

/// 临时 VFS 媒体单曲按需读取的初始头尾与扩展上限。
const EPHEMERAL_COVER_HEAD: u64 = 4 * 1024 * 1024;
const EPHEMERAL_COVER_TAIL: u64 = 1024 * 1024;
const EPHEMERAL_LYRICS_HEAD: u64 = 2 * 1024 * 1024;
const EPHEMERAL_LYRICS_TAIL: u64 = 1024 * 1024;
const EPHEMERAL_VFS_MAX_WINDOW: u64 = 24 * 1024 * 1024;

/// 解析临时媒体（`ConnectMediaId`）的封面：支持本机拖放/打开方式、未入库 VFS、副本试听与局域网接力。
pub(crate) async fn resolve_artwork(
    s: &Arc<Services>,
    id: TrackId,
) -> Result<Option<lekis_library::ArtworkRow>> {
    let Some(media_id) = ConnectMediaId::from_track_id(id) else {
        return Ok(None);
    };
    let registry = s.resolver.connect();
    if let Some(cached) = registry.cached_artwork_entry(media_id) {
        return match cached {
            Some(art_id) => match s.library.get_artwork(art_id).await {
                Ok(row) => Ok(Some(row)),
                Err(_) => Ok(None),
            },
            None => Ok(None),
        };
    }

    let gate = registry.gate_for(media_id);
    let _guard = gate.lock().await;
    if let Some(cached) = registry.cached_artwork_entry(media_id) {
        return match cached {
            Some(art_id) => match s.library.get_artwork(art_id).await {
                Ok(row) => Ok(Some(row)),
                Err(_) => Ok(None),
            },
            None => Ok(None),
        };
    }

    let Some(media) = registry.get(media_id) else {
        return Ok(None);
    };

    let mut resolved: Option<ArtworkId> = None;
    match &media.location {
        RemoteLocation::CachedFile { path } => {
            let local_path = PathBuf::from(path);
            if let Some((bytes, source)) = load_local_path_cover(&local_path).await {
                resolved = store_detached_artwork(s, bytes, source).await;
            }
        }
        RemoteLocation::Vfs { source_id, path } => {
            if let (Some(vfs_path), Ok(vfs)) = (
                VfsPath::parse(path),
                s.vfs_provider.get_vfs(*source_id).await,
            ) {
                let loaded = if let Some(bytes) =
                    artwork_local::load_sidecar_cover(vfs.as_ref(), &vfs_path).await
                {
                    Some((bytes, "sidecar"))
                } else {
                    lekis_scanner::embedded::read_vfs_cover_art(
                        vfs.as_ref(),
                        &vfs_path,
                        EPHEMERAL_COVER_HEAD,
                        EPHEMERAL_COVER_TAIL,
                        EPHEMERAL_VFS_MAX_WINDOW,
                        None,
                        None,
                    )
                    .await
                    .ok()
                    .flatten()
                    .filter(|b| !b.is_empty())
                    .map(|bytes| (bytes, "embedded"))
                };
                if let Some((bytes, source)) = loaded {
                    resolved = store_detached_artwork(s, bytes, source).await;
                }
            }
            if resolved.is_none() {
                resolved =
                    fetch_connect_stream_artwork(s, id, media.track.stream_url.as_deref()).await;
            }
        }
        RemoteLocation::Url { .. } => {
            resolved = fetch_connect_stream_artwork(s, id, media.track.stream_url.as_deref()).await;
        }
    }

    registry.remember_artwork_opt(media_id, resolved);
    match resolved {
        Some(art_id) => s.library.get_artwork(art_id).await.map(Some),
        None => Ok(None),
    }
}

/// 解析临时媒体（`ConnectMediaId`）的只读歌词：侧车优先，回退内嵌标签，仅缓存于内存。
pub(crate) async fn resolve_lyrics(s: &Arc<Services>, id: TrackId) -> Result<Option<Lyrics>> {
    let Some(media_id) = ConnectMediaId::from_track_id(id) else {
        return Ok(None);
    };
    let registry = s.resolver.connect();
    if let Some(cached) = registry.cached_lyrics_entry(media_id) {
        return Ok(cached);
    }

    let gate = registry.gate_for(media_id);
    let _guard = gate.lock().await;
    if let Some(cached) = registry.cached_lyrics_entry(media_id) {
        return Ok(cached);
    }

    let Some(media) = registry.get(media_id) else {
        return Ok(None);
    };

    let resolved = match &media.location {
        RemoteLocation::CachedFile { path } => {
            let local_path = PathBuf::from(path);
            load_local_path_lyrics(&local_path).await
        }
        RemoteLocation::Vfs { source_id, path } => {
            if let (Some(vfs_path), Ok(vfs)) = (
                VfsPath::parse(path),
                s.vfs_provider.get_vfs(*source_id).await,
            ) {
                if let Some(text) = lyrics_local::read_sidecar(vfs.as_ref(), &vfs_path).await {
                    Some(lyrics_local::make(text, "sidecar"))
                } else {
                    lekis_scanner::embedded::read_vfs_lyrics(
                        vfs.as_ref(),
                        &vfs_path,
                        EPHEMERAL_LYRICS_HEAD,
                        EPHEMERAL_LYRICS_TAIL,
                        EPHEMERAL_VFS_MAX_WINDOW,
                        None,
                        None,
                    )
                    .await
                    .ok()
                    .flatten()
                    .map(|text| lyrics_local::make(text, "embedded"))
                }
            } else {
                None
            }
        }
        RemoteLocation::Url { .. } => None,
    };

    registry.remember_lyrics(media_id, resolved.clone());
    Ok(resolved)
}

async fn store_detached_artwork(s: &Services, bytes: Vec<u8>, source: &str) -> Option<ArtworkId> {
    let target = ArtworkTarget {
        track_id: None,
        album_id: None,
        replace_album: false,
    };
    match enrich::store_artwork_bytes_batch_item(
        &s.config.cache_dir,
        &s.library,
        target,
        bytes,
        source,
    )
    .await
    {
        Ok(art_id) => Some(art_id),
        Err(error) => {
            tracing::debug!(
                target: "core",
                source,
                error = %error,
                "detached ephemeral artwork decode/store failed"
            );
            None
        }
    }
}

async fn fetch_connect_stream_artwork(
    s: &Services,
    id: TrackId,
    stream_url: Option<&str>,
) -> Option<ArtworkId> {
    let url = stream_url.and_then(crate::connect::stream::artwork_url_for)?;
    let target = ArtworkTarget {
        track_id: None,
        album_id: None,
        replace_album: false,
    };
    match enrich::store_artwork(&s.config.cache_dir, &s.library, target, &url, "connect").await {
        Ok(art_id) => Some(art_id),
        Err(error) => {
            tracing::debug!(target: "connect", %id, error = %error, "remote artwork unavailable");
            None
        }
    }
}

fn local_vfs_for_path(path: &Path, include_parent_dir: bool) -> Option<(LocalVfs, VfsPath)> {
    let file_name = path.file_name()?.to_str()?;
    let parent = path.parent()?;
    if include_parent_dir {
        if let (Some(grandparent), Some(parent_name)) =
            (parent.parent(), parent.file_name().and_then(|n| n.to_str()))
        {
            if let (Ok(vfs), Some(vfs_path)) = (
                LocalVfs::new(grandparent),
                VfsPath::parse(&format!("{parent_name}/{file_name}")),
            ) {
                return Some((vfs, vfs_path));
            }
        }
    }
    let vfs = LocalVfs::new(parent).ok()?;
    let vfs_path = VfsPath::parse(file_name)?;
    Some((vfs, vfs_path))
}

async fn load_local_path_cover(path: &Path) -> Option<(Vec<u8>, &'static str)> {
    if let Some((vfs, vfs_path)) = local_vfs_for_path(path, true) {
        if let Some(bytes) = artwork_local::load_sidecar_cover(&vfs, &vfs_path).await {
            return Some((bytes, "sidecar"));
        }
    }
    let owned = path.to_path_buf();
    let embedded = tokio::task::spawn_blocking(move || {
        lekis_scanner::embedded::read_cover_art_from_path(&owned)
    })
    .await
    .ok()?
    .ok()
    .flatten()?;
    (!embedded.is_empty()).then_some((embedded, "embedded"))
}

async fn load_local_path_lyrics(path: &Path) -> Option<Lyrics> {
    if let Some((vfs, vfs_path)) = local_vfs_for_path(path, false) {
        if let Some(text) = lyrics_local::read_sidecar(&vfs, &vfs_path).await {
            return Some(lyrics_local::make(text, "sidecar"));
        }
    }
    let owned = path.to_path_buf();
    let embedded =
        tokio::task::spawn_blocking(move || lekis_scanner::embedded::read_lyrics_from_path(&owned))
            .await
            .ok()?
            .ok()
            .flatten()?;
    Some(lyrics_local::make(embedded, "embedded"))
}
