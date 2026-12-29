//! 歌单与智能歌单领域服务。

use super::LibraryService;
use crate::remote_scan::{
    load_remote_playlist_link, save_remote_playlist_link, sync_remote_playlists, RemotePlaylistLink,
};
use crate::runtime::op_json;
use crate::{sync_engine, LekisCore};
use lekis_library::{
    ExternalPlaylistFormat, ExternalPlaylistImportReport, PlaylistEntry, PlaylistFolder,
};
use lekis_types::*;

/// 推送本地歌单到媒体服务器时的单批曲目上限（避免 OpenSubsonic / Plex 查询串过长）。
const REMOTE_PLAYLIST_PUSH_BATCH_SIZE: usize = 200;

impl LibraryService {
    /// 新建歌单。
    pub async fn create_playlist(&self, name: String) -> Result<PlaylistId> {
        let s = self.services.clone();
        let id = self
            .run(async move {
                let id = s.library.create_playlist(&name, None).await?;
                if let Ok(pl) = s.library.get_playlist(id).await {
                    let op = sync_engine::playlist_op(
                        &s.clock,
                        &pl.uid,
                        "name",
                        Some(serde_json::json!(pl.name)),
                    );
                    let _ = s
                        .library
                        .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                        .await;
                }
                Ok(id)
            })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(id)
    }

    /// 重命名歌单。
    pub async fn rename_playlist(&self, id: PlaylistId, name: String) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            s.library.rename_playlist(id, &name).await?;
            if let Ok(pl) = s.library.get_playlist(id).await {
                let op = sync_engine::playlist_op(
                    &s.clock,
                    &pl.uid,
                    "name",
                    Some(serde_json::json!(pl.name)),
                );
                let _ = s
                    .library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await;
            }
            Ok(())
        })
        .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 删除歌单（墓碑，可通过同步恢复；若关联了媒体服务器歌单则同步删除远端）。
    pub async fn delete_playlist(&self, id: PlaylistId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let link = load_remote_playlist_link(&s.library, id).await;
            let pl_uid = s.library.get_playlist(id).await.ok().map(|p| p.uid);
            s.library.delete_playlist(id).await?;
            if let Some(uid) = pl_uid {
                let op = sync_engine::playlist_op(
                    &s.clock,
                    &uid,
                    "deleted",
                    Some(serde_json::json!(true)),
                );
                let _ = s
                    .library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await;
            }
            if let Some(link) = link {
                let resolver = s.resolver.clone();
                tokio::spawn(async move {
                    if let Ok(server) = resolver.server_for(SourceId(link.source_id)).await {
                        if let Err(e) = server.delete_playlist(&link.remote_id).await {
                            tracing::debug!(
                                target: "core::remote_writeback",
                                source_id = link.source_id,
                                error = %e,
                                "media server delete_playlist write-back failed"
                            );
                        }
                    }
                });
            }
            Ok(())
        })
        .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 所有歌单。
    pub async fn list_playlists(&self) -> Result<Vec<lekis_library::Playlist>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_playlists().await })
            .await
    }

    /// 一个歌单的元数据。
    pub async fn get_playlist(&self, id: PlaylistId) -> Result<lekis_library::Playlist> {
        let s = self.services.clone();
        self.run(async move { s.library.get_playlist(id).await })
            .await
    }

    /// 歌单里的一页条目（占位曲目用 `track: None` 表示，PL-05）。
    pub async fn playlist_items(
        &self,
        id: PlaylistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<PlaylistEntry>> {
        let s = self.services.clone();
        self.run(async move { s.library.playlist_items(id, offset, limit).await })
            .await
    }

    /// 判断是否为不可持久化的临时/合成曲目 UID（副本试听、未入库直播、拖入文件、DLNA、电台、播客）。
    ///
    /// 这些 UID 在本地 `track` 表中永远没有对应曲目，写入歌单或同步日志只会留下无法播放的幽灵条目。
    fn is_ephemeral_track_uid(uid: &str) -> bool {
        matches!(
            uid.split_once(':').map(|(prefix, _)| prefix),
            Some("copy" | "vfs" | "drop" | "dlna" | "radio" | "podcast")
        )
    }

    /// 往歌单加曲目，返回新的位置键；若关联了媒体服务器歌单则异步写回。
    pub async fn add_to_playlist(
        &self,
        id: PlaylistId,
        track_uid: String,
        before_key: Option<String>,
        after_key: Option<String>,
    ) -> Result<String> {
        if Self::is_ephemeral_track_uid(&track_uid) {
            return Err(LekisError::unsupported(
                "临时播放条目不在资料库中，无法添加到歌单",
            ));
        }
        let s = self.services.clone();
        let uid_copy = track_uid.clone();
        let key = self
            .run(async move {
                let s_op = s.clone();
                let item = s
                    .library
                    .add_to_playlist_with_sync(
                        id,
                        TrackUid(track_uid),
                        before_key.as_deref(),
                        after_key.as_deref(),
                        move |playlist_uid, added| {
                            let op = sync_engine::playlist_item_op(
                                &s_op.clock,
                                playlist_uid,
                                &added.item_uid,
                                Some(&added.position_key),
                                Some(&added.track_uid),
                                added.added_at,
                            );
                            Ok((op.hlc.to_string(), op_json(&op)?))
                        },
                    )
                    .await?;
                if let Some(link) = load_remote_playlist_link(&s.library, id).await {
                    let source_id = SourceId(link.source_id);
                    if let Ok(Some(ext_id)) = s
                        .library
                        .find_external_id_by_uid(source_id, &uid_copy)
                        .await
                    {
                        let resolver = s.resolver.clone();
                        tokio::spawn(async move {
                            if let Ok(server) = resolver.server_for(source_id).await {
                                if let Err(e) =
                                    server.add_to_playlist(&link.remote_id, &[ext_id]).await
                                {
                                    tracing::debug!(
                                        target: "core::remote_writeback",
                                        %source_id,
                                        error = %e,
                                        "media server add_to_playlist write-back failed"
                                    );
                                }
                            }
                        });
                    }
                }
                Ok(item.position_key)
            })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(key)
    }

    /// 从歌单移除一条；若关联了媒体服务器歌单则异步写回。
    pub async fn remove_from_playlist(
        &self,
        id: PlaylistId,
        position_key: String,
        expected_track_uid: Option<String>,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let link = load_remote_playlist_link(&s.library, id).await;
            let s_op = s.clone();
            let removed = s
                .library
                .remove_from_playlist_with_sync(
                    id,
                    &position_key,
                    expected_track_uid.as_deref(),
                    move |playlist_uid, item| {
                        let op = sync_engine::playlist_item_op(
                            &s_op.clock,
                            playlist_uid,
                            &item.item_uid,
                            None,
                            None,
                            0,
                        );
                        Ok((op.hlc.to_string(), op_json(&op)?))
                    },
                )
                .await?;
            if let Some(link) = link {
                let source_id = SourceId(link.source_id);
                if let Ok(Some(ext_id)) = s
                    .library
                    .find_external_id_by_uid(source_id, &removed.track_uid)
                    .await
                {
                    let resolver = s.resolver.clone();
                    tokio::spawn(async move {
                        if let Ok(server) = resolver.server_for(source_id).await {
                            if let Err(e) = server
                                .remove_from_playlist(&link.remote_id, &ext_id, None)
                                .await
                            {
                                tracing::debug!(
                                    target: "core::remote_writeback",
                                    %source_id,
                                    error = %e,
                                    "media server remove_from_playlist write-back failed"
                                );
                            }
                        }
                    });
                }
            }
            Ok(())
        })
        .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 主动从指定媒体服务器拉取并关联全部远端歌单，返回同步的歌单数。
    pub async fn sync_source_playlists(&self, source_id: SourceId) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let server = s.resolver.server_for(source_id).await?;
            sync_remote_playlists(server, s.library.clone(), source_id, s.events.clone()).await
        })
        .await
    }

    /// 把本地歌单推送创建到指定媒体服务器，并建立双向写回绑定，返回服务器歌单 ID。
    pub async fn push_playlist_to_source(
        &self,
        id: PlaylistId,
        source_id: SourceId,
    ) -> Result<String> {
        let s = self.services.clone();
        self.run(async move {
            let playlist = s.library.get_playlist(id).await?;
            let mut ext_ids = Vec::new();
            let mut unmatched = 0usize;
            let mut pager = s.library.playlist_item_pager(id);
            while let Some(page) = pager.next_page().await? {
                for item in page {
                    if let Some(ext) = s
                        .library
                        .find_external_id_by_uid(source_id, &item.item.track_uid)
                        .await?
                    {
                        ext_ids.push(ext);
                    } else {
                        unmatched += 1;
                    }
                }
            }
            if unmatched > 0 {
                tracing::warn!(
                    target: "core::remote_playlist",
                    playlist_id = id.0,
                    %source_id,
                    matched = ext_ids.len(),
                    unmatched,
                    "skipping local playlist tracks without remote IDs on target server"
                );
            }
            let server = s.resolver.server_for(source_id).await?;
            let first_len = ext_ids.len().min(REMOTE_PLAYLIST_PUSH_BATCH_SIZE);
            let created = server
                .create_playlist(&playlist.name, &ext_ids[..first_len])
                .await?;
            let remaining = &ext_ids[first_len..];
            if !remaining.is_empty() {
                if created.external_id.trim().is_empty() {
                    return Err(LekisError::internal(
                        "media server created playlist without ID; cannot append remaining batches",
                    ));
                }
                for chunk in remaining.chunks(REMOTE_PLAYLIST_PUSH_BATCH_SIZE) {
                    server.add_to_playlist(&created.external_id, chunk).await?;
                }
            }
            if !created.external_id.trim().is_empty() {
                save_remote_playlist_link(
                    &s.library,
                    id,
                    &RemotePlaylistLink {
                        source_id: source_id.0,
                        remote_id: created.external_id.clone(),
                    },
                )
                .await?;
            }
            Ok(created.external_id)
        })
        .await
    }

    /// 在歌单里移动一条。
    pub async fn move_playlist_item(
        &self,
        id: PlaylistId,
        position_key: String,
        before_key: Option<String>,
        after_key: Option<String>,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let s_op = s.clone();
            let _ = s
                .library
                .move_playlist_item_with_sync(
                    id,
                    &position_key,
                    before_key.as_deref(),
                    after_key.as_deref(),
                    move |playlist_uid, _old_position_key, moved| {
                        let op = sync_engine::playlist_item_op(
                            &s_op.clock,
                            playlist_uid,
                            &moved.item_uid,
                            Some(&moved.position_key),
                            Some(&moved.track_uid),
                            moved.added_at,
                        );
                        Ok((op.hlc.to_string(), op_json(&op)?))
                    },
                )
                .await?;
            Ok(())
        })
        .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 给歌单设封面。
    pub async fn set_playlist_artwork(
        &self,
        id: PlaylistId,
        artwork_id: Option<ArtworkId>,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.set_playlist_artwork(id, artwork_id).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 把普通歌单导出成 M3U8 文本。智能歌单没有固定条目，返回 `invalid`。
    pub async fn export_playlist_m3u(&self, id: PlaylistId) -> Result<String> {
        let s = self.services.clone();
        self.run(async move { s.library.export_playlist_m3u(id).await })
            .await
    }

    /// 从 M3U / M3U8 文本新建一个普通歌单，返回匹配统计和缺失路径。
    pub async fn import_playlist_m3u(
        &self,
        name: String,
        content: String,
    ) -> Result<lekis_library::PlaylistImportReport> {
        let s = self.services.clone();
        let report = self
            .run(async move { s.library.import_playlist_m3u(&name, &content).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(report)
    }

    /// 把普通歌单导出成 XSPF 文本；智能歌单没有固定条目，返回 `invalid`。
    pub async fn export_playlist_xspf(&self, id: PlaylistId) -> Result<String> {
        let s = self.services.clone();
        self.run(async move { s.library.export_playlist_xspf(id).await })
            .await
    }

    /// 从 XSPF 文本新建一个普通歌单，返回匹配统计和缺失路径。
    pub async fn import_playlist_xspf(
        &self,
        name: String,
        content: String,
    ) -> Result<lekis_library::PlaylistImportReport> {
        let s = self.services.clone();
        let report = self
            .run(async move { s.library.import_playlist_xspf(&name, &content).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(report)
    }

    /// 所有智能歌单（`kind = smart`）。
    pub async fn smart_playlists(&self) -> Result<Vec<lekis_library::Playlist>> {
        let s = self.services.clone();
        let all = self
            .run(async move { s.library.list_playlists().await })
            .await?;
        Ok(all
            .into_iter()
            .filter(|p| p.kind == lekis_library::PlaylistKind::Smart)
            .collect())
    }

    /// 求值一个智能歌单，返回一页曲目。
    pub async fn smart_playlist_tracks(
        &self,
        id: PlaylistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.smart_playlist_tracks(id, offset, limit).await })
            .await
    }

    /// 读歌单规则（普通歌单返回 `None`）。
    pub async fn playlist_rules(
        &self,
        id: PlaylistId,
    ) -> Result<Option<lekis_library::SmartRules>> {
        let s = self.services.clone();
        self.run(async move { s.library.playlist_rules(id).await })
            .await
    }

    /// 设置 / 清除歌单规则；有规则时歌单自动变成智能歌单。
    pub async fn set_playlist_rules(
        &self,
        id: PlaylistId,
        rules: Option<lekis_library::SmartRules>,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let rules_json = rules.as_ref().and_then(|r| serde_json::to_string(r).ok());
            s.library.set_playlist_rules(id, rules.as_ref()).await?;
            if let Ok(pl) = s.library.get_playlist(id).await {
                let kind_op = sync_engine::playlist_op(
                    &s.clock,
                    &pl.uid,
                    "kind",
                    Some(serde_json::json!(if rules_json.is_some() {
                        "smart"
                    } else {
                        "static"
                    })),
                );
                let _ = s
                    .library
                    .enqueue_sync_op(kind_op.hlc.to_string(), op_json(&kind_op)?)
                    .await;
                let rule_op = sync_engine::playlist_op(
                    &s.clock,
                    &pl.uid,
                    "rules_json",
                    rules_json.map(|j| serde_json::json!(j)),
                );
                let _ = s
                    .library
                    .enqueue_sync_op(rule_op.hlc.to_string(), op_json(&rule_op)?)
                    .await;
            }
            Ok(())
        })
        .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 按规则预览曲目（不落库；规则编辑器用）。
    pub async fn evaluate_smart_rules(
        &self,
        rules: lekis_library::SmartRules,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.evaluate_smart_rules(&rules, offset, limit).await })
            .await
    }

    /// 按规则统计匹配曲目数（规则编辑器预览用）。
    pub async fn count_smart_rules(&self, rules: lekis_library::SmartRules) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.count_smart_rules(&rules).await })
            .await
    }

    /// 列出全部歌单文件夹（PL-01）。
    pub async fn list_playlist_folders(&self) -> Result<Vec<PlaylistFolder>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_playlist_folders().await })
            .await
    }

    /// 创建歌单文件夹（PL-01），返回文件夹 UID。
    pub async fn create_playlist_folder(&self, name: String) -> Result<String> {
        let s = self.services.clone();
        let uid = self
            .run(async move { s.library.create_playlist_folder(&name).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(uid)
    }

    /// 重命名歌单文件夹（PL-01）。
    pub async fn rename_playlist_folder(&self, uid: String, name: String) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.rename_playlist_folder(&uid, &name).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 删除歌单文件夹（其中的歌单会移回根目录，PL-01）。
    pub async fn delete_playlist_folder(&self, uid: String) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.delete_playlist_folder(&uid).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 把歌单移动到指定文件夹（`None` 表示根目录，PL-01）。
    pub async fn set_playlist_folder(
        &self,
        id: PlaylistId,
        folder_uid: Option<String>,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .set_playlist_folder(id, folder_uid.clone())
                .await?;
            if let Ok(pl) = s.library.get_playlist(id).await {
                let op = sync_engine::playlist_op(
                    &s.clock,
                    &pl.uid,
                    "folder_uid",
                    folder_uid.map(|u| serde_json::json!(u)),
                );
                let _ = s
                    .library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await;
            }
            Ok(())
        })
        .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(())
    }

    /// 获取歌单最多 4 张不重复封面 ID，用于 2×2 四宫格拼贴（PL-01）。
    pub async fn playlist_collage_artwork_ids(&self, id: PlaylistId) -> Result<Vec<ArtworkId>> {
        let s = self.services.clone();
        self.run(async move { s.library.playlist_collage_artwork_ids(id).await })
            .await
    }

    /// 从 iTunes XML / Spotify JSON / Spotify CSV 文本按元数据匹配导入歌单（PL-03）。
    pub async fn import_external_playlists(
        &self,
        format: ExternalPlaylistFormat,
        content: String,
        fallback_name: Option<String>,
    ) -> Result<Vec<ExternalPlaylistImportReport>> {
        let s = self.services.clone();
        let reports = self
            .run(async move {
                let default_name = fallback_name.unwrap_or_else(|| "Imported Playlist".to_string());
                s.library
                    .import_external_playlists(&content, format, &default_name)
                    .await
            })
            .await?;
        if !reports.is_empty() {
            self.services.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Playlists,
            });
        }
        Ok(reports)
    }
}

impl LekisCore {
    /// 主动从指定媒体服务器拉取并关联全部远端歌单，返回同步的歌单数。
    pub async fn sync_source_playlists(&self, source_id: SourceId) -> Result<u32> {
        self.library().sync_source_playlists(source_id).await
    }

    /// 把本地歌单推送创建到指定媒体服务器，并建立双向写回绑定，返回服务器歌单 ID。
    pub async fn push_playlist_to_source(
        &self,
        id: PlaylistId,
        source_id: SourceId,
    ) -> Result<String> {
        self.library().push_playlist_to_source(id, source_id).await
    }

    /// 新建歌单。
    pub async fn create_playlist(&self, name: String) -> Result<PlaylistId> {
        self.library().create_playlist(name).await
    }

    /// 重命名歌单。
    pub async fn rename_playlist(&self, id: PlaylistId, name: String) -> Result<()> {
        self.library().rename_playlist(id, name).await
    }

    /// 删除歌单（墓碑，可通过同步恢复）。
    pub async fn delete_playlist(&self, id: PlaylistId) -> Result<()> {
        self.library().delete_playlist(id).await
    }

    /// 所有歌单。
    pub async fn list_playlists(&self) -> Result<Vec<lekis_library::Playlist>> {
        self.library().list_playlists().await
    }

    /// 一个歌单的元数据。
    pub async fn get_playlist(&self, id: PlaylistId) -> Result<lekis_library::Playlist> {
        self.library().get_playlist(id).await
    }

    /// 歌单里的一页条目（占位曲目用 `track: None` 表示，PL-05）。
    pub async fn playlist_items(
        &self,
        id: PlaylistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<PlaylistEntry>> {
        self.library().playlist_items(id, offset, limit).await
    }

    /// 往歌单加曲目，返回新的位置键。
    pub async fn add_to_playlist(
        &self,
        id: PlaylistId,
        track_uid: String,
        before_key: Option<String>,
        after_key: Option<String>,
    ) -> Result<String> {
        self.library()
            .add_to_playlist(id, track_uid, before_key, after_key)
            .await
    }

    /// 从歌单移除一条。
    pub async fn remove_from_playlist(
        &self,
        id: PlaylistId,
        position_key: String,
        expected_track_uid: Option<String>,
    ) -> Result<()> {
        self.library()
            .remove_from_playlist(id, position_key, expected_track_uid)
            .await
    }

    /// 在歌单里移动一条。
    pub async fn move_playlist_item(
        &self,
        id: PlaylistId,
        position_key: String,
        before_key: Option<String>,
        after_key: Option<String>,
    ) -> Result<()> {
        self.library()
            .move_playlist_item(id, position_key, before_key, after_key)
            .await
    }

    /// 给歌单设封面。
    pub async fn set_playlist_artwork(
        &self,
        id: PlaylistId,
        artwork_id: Option<ArtworkId>,
    ) -> Result<()> {
        self.library().set_playlist_artwork(id, artwork_id).await
    }

    /// 把普通歌单导出成 M3U8 文本。智能歌单没有固定条目，返回 `invalid`。
    pub async fn export_playlist_m3u(&self, id: PlaylistId) -> Result<String> {
        self.library().export_playlist_m3u(id).await
    }

    /// 从 M3U / M3U8 文本新建一个普通歌单，返回匹配统计和缺失路径。
    pub async fn import_playlist_m3u(
        &self,
        name: String,
        content: String,
    ) -> Result<lekis_library::PlaylistImportReport> {
        self.library().import_playlist_m3u(name, content).await
    }

    /// 把普通歌单导出成 XSPF 文本；智能歌单没有固定条目，返回 `invalid`。
    pub async fn export_playlist_xspf(&self, id: PlaylistId) -> Result<String> {
        self.library().export_playlist_xspf(id).await
    }

    /// 从 XSPF 文本新建一个普通歌单，返回匹配统计和缺失路径。
    pub async fn import_playlist_xspf(
        &self,
        name: String,
        content: String,
    ) -> Result<lekis_library::PlaylistImportReport> {
        self.library().import_playlist_xspf(name, content).await
    }

    /// 所有智能歌单（`kind = smart`）。
    pub async fn smart_playlists(&self) -> Result<Vec<lekis_library::Playlist>> {
        self.library().smart_playlists().await
    }

    /// 求值一个智能歌单，返回一页曲目。
    pub async fn smart_playlist_tracks(
        &self,
        id: PlaylistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library()
            .smart_playlist_tracks(id, offset, limit)
            .await
    }

    /// 读歌单规则（普通歌单返回 `None`）。
    pub async fn playlist_rules(
        &self,
        id: PlaylistId,
    ) -> Result<Option<lekis_library::SmartRules>> {
        self.library().playlist_rules(id).await
    }

    /// 设置 / 清除歌单规则；有规则时歌单自动变成智能歌单。
    pub async fn set_playlist_rules(
        &self,
        id: PlaylistId,
        rules: Option<lekis_library::SmartRules>,
    ) -> Result<()> {
        self.library().set_playlist_rules(id, rules).await
    }

    /// 按规则预览曲目（不落库；规则编辑器用）。
    pub async fn evaluate_smart_rules(
        &self,
        rules: lekis_library::SmartRules,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library()
            .evaluate_smart_rules(rules, offset, limit)
            .await
    }

    /// 按规则统计匹配曲目数（规则编辑器预览用）。
    pub async fn count_smart_rules(&self, rules: lekis_library::SmartRules) -> Result<u64> {
        self.library().count_smart_rules(rules).await
    }

    /// 列出全部歌单文件夹（PL-01）。
    pub async fn list_playlist_folders(&self) -> Result<Vec<PlaylistFolder>> {
        self.library().list_playlist_folders().await
    }

    /// 创建歌单文件夹（PL-01）。
    pub async fn create_playlist_folder(&self, name: String) -> Result<String> {
        self.library().create_playlist_folder(name).await
    }

    /// 重命名歌单文件夹（PL-01）。
    pub async fn rename_playlist_folder(&self, uid: String, name: String) -> Result<()> {
        self.library().rename_playlist_folder(uid, name).await
    }

    /// 删除歌单文件夹（PL-01）。
    pub async fn delete_playlist_folder(&self, uid: String) -> Result<()> {
        self.library().delete_playlist_folder(uid).await
    }

    /// 把歌单移动到指定文件夹（PL-01）。
    pub async fn set_playlist_folder(
        &self,
        id: PlaylistId,
        folder_uid: Option<String>,
    ) -> Result<()> {
        self.library().set_playlist_folder(id, folder_uid).await
    }

    /// 获取歌单最多 4 张不重复封面 ID，用于 2×2 四宫格拼贴（PL-01）。
    pub async fn playlist_collage_artwork_ids(&self, id: PlaylistId) -> Result<Vec<ArtworkId>> {
        self.library().playlist_collage_artwork_ids(id).await
    }

    /// 从 iTunes XML / Spotify JSON / Spotify CSV 文本按元数据匹配导入歌单（PL-03）。
    pub async fn import_external_playlists(
        &self,
        format: ExternalPlaylistFormat,
        content: String,
        fallback_name: Option<String>,
    ) -> Result<Vec<ExternalPlaylistImportReport>> {
        self.library()
            .import_external_playlists(format, content, fallback_name)
            .await
    }
}
