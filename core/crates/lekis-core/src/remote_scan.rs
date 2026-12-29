//! 服务器源的同步（SRC-04~06）：从媒体服务器分页拉曲目，写进统一资料库。
//!
//! 和文件扫描的区别：没有文件、没有标签读取，服务器给什么就是什么；进度事件沿用
//! `ScanProgress`（阶段用 `ReadingTags`，因为对 UI 来说"正在读元数据"是一样的）。

use crate::events::EventBus;
use lekis_library::{Library, RemoteTrackRow};
use lekis_providers::{MediaServer, RemoteTrack};
use lekis_types::{CoreEvent, LekisError, LibraryScope, PlaylistId, Result, ScanPhase, SourceId};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::Arc;

/// 本地歌单与媒体服务器远端歌单的双向绑定信息（保存在 `setting` 表里，零表结构变更）。
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub(crate) struct RemotePlaylistLink {
    pub(crate) source_id: i64,
    pub(crate) remote_id: String,
}

/// 本地歌单 ID 对应的远端绑定键。
pub(crate) fn remote_playlist_link_key(playlist_id: PlaylistId) -> String {
    format!("remote_playlist.link.{}", playlist_id.0)
}

/// 读取本地歌单关联的远端服务器歌单。
pub(crate) async fn load_remote_playlist_link(
    library: &Library,
    playlist_id: PlaylistId,
) -> Option<RemotePlaylistLink> {
    let raw = library
        .get_setting(&remote_playlist_link_key(playlist_id))
        .await
        .ok()
        .flatten()?;
    serde_json::from_str::<RemotePlaylistLink>(&raw).ok()
}

/// 写入本地歌单与远端服务器歌单的绑定关系。
pub(crate) async fn save_remote_playlist_link(
    library: &Library,
    playlist_id: PlaylistId,
    link: &RemotePlaylistLink,
) -> Result<()> {
    let raw = serde_json::to_string(link)
        .map_err(|e| LekisError::internal(format!("serialize remote playlist link: {e}")))?;
    library
        .set_setting(&remote_playlist_link_key(playlist_id), &raw)
        .await
}

/// 从媒体服务器拉取歌单并双向关联到本地歌单（幂等：同一远端歌单重复拉取原地增量补齐）。
pub(crate) async fn sync_remote_playlists(
    server: Arc<dyn MediaServer>,
    library: Library,
    source_id: SourceId,
    events: EventBus,
) -> Result<u32> {
    let summaries = server.list_playlists().await?;
    if summaries.is_empty() {
        return Ok(0);
    }
    let existing = library.list_playlists().await?;
    let mut synced = 0u32;

    for summary in summaries {
        if summary.external_id.trim().is_empty() || summary.name.trim().is_empty() {
            continue;
        }
        let detail = match server.get_playlist(&summary.external_id).await {
            Ok(mut p) => {
                if p.name.trim().is_empty() {
                    p.name = summary.name.clone();
                }
                p
            }
            Err(e) => {
                tracing::debug!(
                    target: "core::remote_playlist",
                    %source_id,
                    remote_id = %summary.external_id,
                    error = %e,
                    "跳过读取失败的远端歌单"
                );
                continue;
            }
        };

        let deterministic_uid = format!("remote:{}:{}", source_id.0, detail.external_id);
        let local_id = if let Some(found) = existing.iter().find(|p| p.uid == deterministic_uid) {
            if found.name != detail.name {
                let _ = library.rename_playlist(found.id, &detail.name).await;
            }
            found.id
        } else {
            match library
                .create_playlist(&detail.name, Some(deterministic_uid))
                .await
            {
                Ok(id) => id,
                Err(e) => {
                    tracing::warn!(
                        target: "core::remote_playlist",
                        %source_id,
                        remote_id = %detail.external_id,
                        error = %e,
                        "创建本地关联歌单失败"
                    );
                    continue;
                }
            }
        };

        save_remote_playlist_link(
            &library,
            local_id,
            &RemotePlaylistLink {
                source_id: source_id.0,
                remote_id: detail.external_id.clone(),
            },
        )
        .await?;

        // 使用共享分页迭代器读取全部现有条目；读取失败立即中止，绝不退回空集合导致重复追加。
        let existing_items = library.all_playlist_items(local_id).await?;
        let mut remaining_existing: HashMap<String, usize> = HashMap::new();
        for entry in existing_items {
            *remaining_existing.entry(entry.item.track_uid).or_insert(0) += 1;
        }

        // 按曲目出现次数（多重集）增量补齐缺失条目：既保证重复拉取幂等，又保留有意重复歌曲。
        let mut to_append = Vec::new();
        for ext_id in &detail.track_external_ids {
            if let Some(track_id) = library.find_track_by_external(source_id, ext_id).await? {
                let track = library.get_track(track_id).await?;
                if let Some(count) = remaining_existing.get_mut(&track.uid.0) {
                    if *count > 0 {
                        *count -= 1;
                        continue;
                    }
                }
                to_append.push(track.uid);
            }
        }
        if !to_append.is_empty() {
            library.append_to_playlist(local_id, to_append).await?;
        }
        synced += 1;
    }

    if synced > 0 {
        events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
    }
    Ok(synced)
}

/// 每页拉多少首。
pub(crate) const PAGE_SIZE: u32 = 500;

/// 服务器源的音质分（SRC-13）：服务器流通常是转码或原始有损，比本地无损文件低。
const SERVER_QUALITY_SCORE: i64 = 150;

/// 把一个 `RemoteTrack` 转成入库行。
pub(crate) fn to_row(track: &RemoteTrack) -> RemoteTrackRow {
    RemoteTrackRow {
        external_album_id: track.external_album_id.clone(),
        album_artists: track.album_artists.clone(),
        disc_no: track.disc_no,
        track_no: track.track_no,
        external_id: track.external_id.clone(),
        title: track.title.clone(),
        artists: track.artists.clone(),
        album: track.album.clone(),
        duration_ms: track.duration_ms,
        mbid_recording: track.mbid_recording.clone(),
        quality_score: SERVER_QUALITY_SCORE,
    }
}

/// 全量同步一个服务器源（保留旧签名供单测调用）。
#[cfg_attr(not(test), allow(dead_code))]
pub(crate) async fn sync_source(
    server: Arc<dyn MediaServer>,
    library: Library,
    source_id: SourceId,
    events: EventBus,
) -> Result<u64> {
    let stats =
        sync_source_cancellable(server, library, source_id, events.clone(), None, true).await?;
    Ok(stats.total)
}

/// 远端媒体服务器同步结果统计。
#[derive(Debug, Clone, Copy, Default)]
pub(crate) struct RemoteSyncOutcome {
    pub(crate) total: u64,
    pub(crate) added: u64,
    pub(crate) updated: u64,
    pub(crate) removed: u64,
}

/// 可取消、带单页超时的媒体服务器同步。
///
/// `emit_finished == false` 时由调用方（[`crate::runtime::ScanGuard`]）统一发出终态事件。
pub(crate) async fn sync_source_cancellable(
    server: Arc<dyn MediaServer>,
    library: Library,
    source_id: SourceId,
    events: EventBus,
    cancel: Option<&crate::runtime::ScanCancelHandle>,
    emit_finished: bool,
) -> Result<RemoteSyncOutcome> {
    let cancel_flag = cancel.map(|c| c.flag.as_ref());
    let cancel_notify = cancel.map(|c| c.notify.as_ref());
    lekis_scanner::run_cancellable_io(
        server.ping(),
        cancel_flag,
        cancel_notify,
        lekis_scanner::SCAN_IO_TIMEOUT,
    )
    .await?;

    let mut all: Vec<RemoteTrackRow> = Vec::new();
    let mut seen_ids: HashSet<String> = HashSet::new();
    let mut offset: u32 = 0;
    loop {
        if cancel.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
            return Err(LekisError::new(
                lekis_types::ErrorCode::Cancelled,
                "scan cancelled",
            ));
        }
        let page = lekis_scanner::run_cancellable_io(
            server.list_tracks(offset, PAGE_SIZE, None),
            cancel_flag,
            cancel_notify,
            lekis_scanner::SCAN_IO_TIMEOUT,
        )
        .await?;
        if page.is_empty() {
            break;
        }
        let got = page.len() as u32;
        let mut new_in_page = 0usize;
        for track in &page {
            if seen_ids.insert(track.external_id.clone()) {
                all.push(to_row(track));
                new_in_page += 1;
            }
        }
        events.emit(CoreEvent::ScanProgress {
            source_id,
            phase: ScanPhase::ReadingTags,
            done: all.len() as u64,
            total: None,
        });
        if new_in_page == 0 {
            tracing::warn!(
                target: "core",
                %source_id,
                offset,
                got,
                "media server pagination returned only duplicate IDs; stopping"
            );
            break;
        }
        offset = offset.saturating_add(got);
        // 防御：某些服务器在 offset 超界时还会重复返回最后一页。
        if offset > 5_000_000 {
            return Err(LekisError::internal(
                "media server pagination did not terminate",
            ));
        }
    }

    if cancel.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(
            lekis_types::ErrorCode::Cancelled,
            "scan cancelled",
        ));
    }

    // 安全护栏：若本地已有曲目但服务器本次返回空列表（常见于服务端重建索引或瞬时异常），
    // 拒绝执行整库清理，避免一次空同步把整个远端曲库全部清空。
    if all.is_empty() {
        let existing_count = library.remote_track_count(source_id).await?;
        if existing_count > 0 {
            tracing::warn!(
                target: "core",
                %source_id,
                existing_count,
                "media server returned empty catalog for non-empty source; refusing to prune"
            );
            return Err(LekisError::new(
                lekis_types::ErrorCode::Network,
                format!(
                    "媒体服务器返回空曲库（本地已有 {existing_count} 首），已中止同步以防止误清空资料库"
                ),
            ));
        }
    }

    let total = all.len() as u64;
    let stats = library.upsert_remote_tracks(source_id, all).await?;
    library.mark_scanned(source_id).await?;
    let auto_merge = library
        .get_setting(crate::settings::UNIFIED_AUTO_MERGE)
        .await
        .ok()
        .flatten()
        .map(|v| v.trim() != "false" && v.trim() != "0")
        .unwrap_or(true);
    if auto_merge {
        if let Err(e) = library.auto_merge_cross_source_tracks().await {
            tracing::warn!(target: "core::unified", %source_id, error = %e, "unified auto-merge after remote sync failed");
        }
    }
    if cancel.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
        return Err(LekisError::new(
            lekis_types::ErrorCode::Cancelled,
            "scan cancelled",
        ));
    }
    if let Err(e) =
        sync_remote_playlists(server.clone(), library.clone(), source_id, events.clone()).await
    {
        tracing::debug!(
            target: "core::remote_playlist",
            %source_id,
            error = %e,
            "media server playlist sync skipped or failed"
        );
    }
    if emit_finished {
        events.emit(CoreEvent::ScanFinished {
            source_id,
            added: stats.added,
            updated: stats.updated,
            removed: stats.removed,
        });
    }
    tracing::info!(target: "core", %source_id, total, ?stats, "media server sync finished");
    Ok(RemoteSyncOutcome {
        total,
        added: stats.added,
        updated: stats.updated,
        removed: stats.removed,
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use async_trait::async_trait;
    use lekis_providers::{StreamQuality, StreamTarget};
    use lekis_types::SourceKind;
    use std::sync::atomic::{AtomicU32, Ordering};
    use std::sync::Mutex;

    /// 假服务器：`total` 首歌，按 offset/limit 分页。
    struct FakeServer {
        total: u32,
        calls: AtomicU32,
        all_titles: Mutex<Vec<String>>,
    }

    impl FakeServer {
        fn new(total: u32) -> Self {
            Self {
                total,
                calls: AtomicU32::new(0),
                all_titles: Mutex::new((0..total).map(|i| format!("曲目{i}")).collect()),
            }
        }
    }

    #[async_trait]
    impl MediaServer for FakeServer {
        fn kind(&self) -> SourceKind {
            SourceKind::OpenSubsonic
        }

        async fn ping(&self) -> Result<()> {
            Ok(())
        }

        async fn list_tracks(
            &self,
            offset: u32,
            limit: u32,
            _since_ms: Option<i64>,
        ) -> Result<Vec<RemoteTrack>> {
            self.calls.fetch_add(1, Ordering::Relaxed);
            let total = self.total as usize;
            let titles = self.all_titles.lock().expect("lock");
            Ok(titles
                .iter()
                .take(total)
                .enumerate()
                .skip(offset as usize)
                .take(limit as usize)
                .map(|(i, t)| RemoteTrack {
                    external_album_id: None,
                    album_artists: vec![],
                    disc_no: None,
                    track_no: None,
                    external_id: format!("id{i}"),
                    title: t.clone(),
                    artists: vec!["周杰伦".into()],
                    album: Some("叶惠美".into()),
                    duration_ms: 200_000,
                    mbid_recording: None,
                    cover_id: None,
                })
                .collect())
        }

        async fn stream(&self, _id: &str, _q: StreamQuality) -> Result<StreamTarget> {
            Err(LekisError::not_implemented("fake stream"))
        }

        async fn scrobble(&self, _id: &str, _at: i64) -> Result<()> {
            Ok(())
        }
    }

    #[tokio::test]
    async fn paginates_until_short_page() -> Result<()> {
        let lib = Library::open(
            &std::env::temp_dir()
                .join(format!("lekis-remote-sync-{}", std::process::id()))
                .join("library.sqlite"),
        )
        .or_else(|_| {
            let dir =
                std::env::temp_dir().join(format!("lekis-remote-sync-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir)?;
            Library::open(&dir.join("library.sqlite"))
        })?;
        let source_id = lib
            .add_source(lekis_types::SourceConfig {
                id: None,
                kind: SourceKind::OpenSubsonic,
                name: "nav".into(),
                addresses: vec!["http://nav.local".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let server = Arc::new(FakeServer::new(1200));
        let n = sync_source(server.clone(), lib.clone(), source_id, EventBus::default()).await?;
        assert_eq!(n, 1200);
        // 1200 首 / 每页 500 → 4 次请求（500 + 500 + 200 + 0 空页终止，防止低页上限服务器截断）。
        assert_eq!(server.calls.load(Ordering::Relaxed), 4);
        assert_eq!(lib.remote_track_count(source_id).await?, 1200);

        // 服务器瞬时返回空列表时，不得清空已有 1200 首远端曲库。
        let empty_server = Arc::new(FakeServer::new(0));
        let err = sync_source(empty_server, lib.clone(), source_id, EventBus::default())
            .await
            .unwrap_err();
        assert_eq!(err.code, lekis_types::ErrorCode::Network);
        assert_eq!(lib.remote_track_count(source_id).await?, 1200);

        // 服务器页大小上限小于 PAGE_SIZE (例如仅返回 100/页) 时也必须完整分页，并汇报真实删除数。
        struct CappedServer {
            total: u32,
            cap: usize,
        }
        #[async_trait]
        impl MediaServer for CappedServer {
            fn kind(&self) -> SourceKind {
                SourceKind::OpenSubsonic
            }
            async fn ping(&self) -> Result<()> {
                Ok(())
            }
            async fn list_tracks(
                &self,
                offset: u32,
                limit: u32,
                _since_ms: Option<i64>,
            ) -> Result<Vec<RemoteTrack>> {
                let start = offset as usize;
                let end = (start + (limit as usize).min(self.cap)).min(self.total as usize);
                if start >= end {
                    return Ok(Vec::new());
                }
                Ok((start..end)
                    .map(|i| RemoteTrack {
                        external_album_id: None,
                        album_artists: vec![],
                        disc_no: None,
                        track_no: None,
                        external_id: format!("id{i}"),
                        title: format!("曲目{i}"),
                        artists: vec!["周杰伦".into()],
                        album: Some("叶惠美".into()),
                        duration_ms: 200_000,
                        mbid_recording: None,
                        cover_id: None,
                    })
                    .collect())
            }
            async fn stream(&self, _id: &str, _q: StreamQuality) -> Result<StreamTarget> {
                Err(LekisError::not_implemented("fake stream"))
            }
            async fn scrobble(&self, _id: &str, _at: i64) -> Result<()> {
                Ok(())
            }
        }

        struct CaptureRemoved(Arc<Mutex<Option<u64>>>);
        impl crate::EventListener for CaptureRemoved {
            fn on_event(&self, event: CoreEvent) {
                if let CoreEvent::ScanFinished { removed, .. } = event {
                    *self.0.lock().unwrap() = Some(removed);
                }
            }
        }

        let bus = EventBus::default();
        let captured = Arc::new(Mutex::new(None));
        bus.add(Arc::new(CaptureRemoved(captured.clone())));
        let capped = Arc::new(CappedServer {
            total: 350,
            cap: 100,
        });
        let n2 = sync_source(capped, lib.clone(), source_id, bus).await?;
        assert_eq!(n2, 350);
        assert_eq!(lib.remote_track_count(source_id).await?, 350);
        assert_eq!(*captured.lock().unwrap(), Some(850));
        Ok(())
    }

    #[test]
    fn row_keeps_external_id_and_scores_below_local_lossless() {
        let t = RemoteTrack {
            external_album_id: None,
            album_artists: vec![],
            disc_no: None,
            track_no: None,
            external_id: "abc".into(),
            title: "晴天".into(),
            artists: vec!["周杰伦".into()],
            album: Some("叶惠美".into()),
            duration_ms: 269_000,
            mbid_recording: None,
            cover_id: None,
        };
        let row = to_row(&t);
        assert_eq!(row.external_id, "abc");
        assert!(row.quality_score > 0);
        // 本地 16bit/44.1k 无损的分数至少是 600+60+40 = 700。
        assert!(row.quality_score < 700);
    }
}
