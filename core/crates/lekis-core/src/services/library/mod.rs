//! 音乐资料库领域服务（目录查询、搜索、歌单、补全、标签、离线缓存与统计）。

pub mod enrich;
pub mod local_file;
pub mod playlists;
pub mod tags;

pub use local_file::{DeleteLocalTrackResult, LocalTrackFileInfo};

use crate::{
    connect, health, offline, podcast, radio,
    runtime::{op_json, run_on, Services},
    sync_engine, HealthScanReport, LekisCore,
};
use lekis_library::{
    BackupRestoreReport, ComposerCount, DecadeCount, DuplicateGroup, HealthIssueKind, LetterOffset,
    LibraryHealthEntry, LibraryHealthSummary, ListeningSummary, OfflineDownload, OfflineStats,
    TrackUserState,
};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

/// `lekis-node` 等服务端按 Range 流式输出曲目文件时返回的元数据摘要。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrackStreamMeta {
    /// 音源 ID。
    pub source_id: SourceId,
    /// 相对音源根目录的文件路径。
    pub path: String,
    /// 文件名（用于 `Content-Disposition` 下载文件名）。
    pub file_name: String,
    /// 音频文件总字节数。
    pub size: u64,
}

/// 音乐资料库领域服务。
#[derive(Clone)]
pub struct LibraryService {
    pub(crate) handle: Handle,
    pub(crate) services: Arc<Services>,
}

impl LibraryService {
    pub(crate) fn new(handle: Handle, services: Arc<Services>) -> Self {
        Self { handle, services }
    }

    pub(crate) async fn run<F, T>(&self, fut: F) -> Result<T>
    where
        F: Future<Output = Result<T>> + Send + 'static,
        T: Send + 'static,
    {
        run_on(&self.handle, fut).await
    }

    pub(crate) fn emit_library_changed(&self) {
        self.services.emit_library_changed();
    }

    /// 分页列出曲目。
    pub async fn list_tracks(&self, query: TrackQuery) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_track_rows(query).await })
            .await
    }

    /// Page through the library IDs carried by one group of sources.
    pub async fn list_tracks_by_source(
        &self,
        scope: TrackSourceScope,
        query: TrackQuery,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_tracks_by_source(scope, query).await })
            .await
    }

    /// List albums using only tracks belonging to the selected source.
    pub async fn list_albums_by_source(
        &self,
        scope: TrackSourceScope,
        sort: TrackSort,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Album>> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .list_albums_by_source(scope, sort, offset, limit)
                .await
        })
        .await
    }

    /// 按音源范围分页列出艺人。
    pub async fn list_artists_by_source(
        &self,
        scope: TrackSourceScope,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Artist>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_artists_by_source(scope, offset, limit).await })
            .await
    }

    /// 按音源范围分页列出流派及曲目数。
    pub async fn list_genres_by_source(
        &self,
        scope: TrackSourceScope,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<GenreCount>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_genres_by_source(scope, offset, limit).await })
            .await
    }

    /// 按音源范围分页列出收藏（喜欢）的曲目。
    pub async fn list_loved_tracks_by_source(
        &self,
        scope: TrackSourceScope,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .list_loved_tracks_by_source(scope, offset, limit)
                .await
        })
        .await
    }

    /// Fetch category metadata for the matching input tracks in one batch.
    pub async fn track_metadata_by_source(
        &self,
        scope: TrackSourceScope,
        ids: Vec<TrackId>,
    ) -> Result<Vec<ScopedTrackMetadata>> {
        let s = self.services.clone();
        self.run(async move { s.library.track_metadata_by_source(scope, ids).await })
            .await
    }

    /// Keep matching input IDs in their original order.
    pub async fn filter_track_ids_by_source(
        &self,
        scope: TrackSourceScope,
        ids: Vec<TrackId>,
    ) -> Result<Vec<TrackId>> {
        let s = self.services.clone();
        self.run(async move { s.library.filter_track_ids_by_source(scope, ids).await })
            .await
    }

    /// 曲目详情。
    ///
    /// 负数的合成 `TrackId` 表示网络电台（SRC-11），返回一个时长 0 的虚拟曲目，
    /// 让「正在播放」和播放队列不需要为电台单独做 UI。
    pub async fn get_track(&self, id: TrackId) -> Result<Track> {
        let s = self.services.clone();
        self.run(async move {
            if let Some(station_id) = RadioStationId::from_track_id(id) {
                let station = s.library.radio_station(station_id).await?;
                return Ok(radio::station_track(&station));
            }
            if let Some(episode_id) = PodcastEpisodeId::from_track_id(id) {
                let episode = s.library.podcast_episode(episode_id).await?;
                return Ok(podcast::episode_track(&episode));
            }
            if let Some(media) = connect::media::remote_media(&s, id) {
                return Ok(media.as_track(id));
            }
            if ConnectMediaId::from_track_id(id).is_some() {
                return Err(LekisError::not_found("远端曲目已失效"));
            }
            s.library.get_track(id).await
        })
        .await
    }

    /// 曲目详情 + 用户状态（收藏、评分、播放次数）。
    pub async fn get_track_with_state(&self, id: TrackId) -> Result<(Track, TrackUserState)> {
        let s = self.services.clone();
        self.run(async move {
            if let Some(station_id) = RadioStationId::from_track_id(id) {
                let station = s.library.radio_station(station_id).await?;
                let state = TrackUserState {
                    loved: station.favorite,
                    rating: None,
                    play_count: 0,
                    updated_hlc: None,
                };
                return Ok((radio::station_track(&station), state));
            }
            if let Some(episode_id) = PodcastEpisodeId::from_track_id(id) {
                let episode = s.library.podcast_episode(episode_id).await?;
                let state = TrackUserState {
                    loved: false,
                    rating: None,
                    play_count: 0,
                    updated_hlc: None,
                };
                return Ok((podcast::episode_track(&episode), state));
            }
            if let Some(media) = connect::media::remote_media(&s, id) {
                let state = TrackUserState {
                    loved: false,
                    rating: None,
                    play_count: 0,
                    updated_hlc: None,
                };
                return Ok((media.as_track(id), state));
            }
            if ConnectMediaId::from_track_id(id).is_some() {
                return Err(LekisError::not_found("远端曲目已失效"));
            }
            let track = s.library.get_track(id).await?;
            let state = s.library.user_state(track.uid.clone()).await?;
            Ok((track, state))
        })
        .await
    }

    /// 曲目总数。
    pub async fn count_tracks(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.track_count().await }).await
    }

    /// 专辑总数。
    pub async fn count_albums(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.album_count().await }).await
    }

    /// 艺人总数。
    pub async fn count_artists(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.artist_count().await })
            .await
    }

    /// 某个流派的曲目数。
    pub async fn count_genre_tracks(&self, name: String) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.genre_track_count(&name).await })
            .await
    }

    /// 收藏的曲目数。
    pub async fn count_loved(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.loved_count().await }).await
    }

    /// 最近播放过的曲目（首页"继续收听"）。
    pub async fn recently_played(&self, limit: u32) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.recently_played(limit).await })
            .await
    }

    /// 搜索。
    pub async fn search(&self, text: String, limit: u32) -> Result<SearchResults> {
        let s = self.services.clone();
        self.run(async move { s.library.search(&text, limit.min(100)).await })
            .await
    }

    /// 分页列出重复组。每组的保留版本按无损 / 音质 / 文件大小挑选。
    pub async fn duplicate_groups(&self, offset: u32, limit: u32) -> Result<Vec<DuplicateGroup>> {
        let s = self.services.clone();
        self.run(async move { s.library.duplicate_groups(offset, limit).await })
            .await
    }

    /// 重复组总数。
    pub async fn duplicate_group_count(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.duplicate_group_count().await })
            .await
    }

    /// 库健康汇总。
    pub async fn library_health_summary(&self) -> Result<LibraryHealthSummary> {
        let s = self.services.clone();
        self.run(async move { s.library.library_health_summary().await })
            .await
    }

    /// 某一类健康问题的条目数。
    pub async fn library_health_count(&self, kind: HealthIssueKind) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.library_health_count(kind).await })
            .await
    }

    /// 某一类健康问题的一页条目。
    pub async fn library_health_page(
        &self,
        kind: HealthIssueKind,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<LibraryHealthEntry>> {
        let s = self.services.clone();
        self.run(async move { s.library.library_health_page(kind, offset, limit).await })
            .await
    }

    /// 扫描所有文件系统音源的可读性，写入"损坏 / 不可读"状态。
    ///
    /// 一次性返回；每个文件只读 1 个字节，不解析标签，也不做频谱分析。
    /// 某个音源整体打不开时只记录音源级错误，不会把它的所有文件都标成损坏。
    pub async fn scan_library_health(&self) -> Result<HealthScanReport> {
        let s = self.services.clone();
        self.run(async move { health::scan(&s).await }).await
    }

    /// 专辑列表。`TrackSort::Artist` 按专辑艺人排序，其余维度同曲目列表。
    pub async fn list_albums(
        &self,
        sort: TrackSort,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Album>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_albums(sort, offset, limit).await })
            .await
    }

    /// 专辑详情。
    pub async fn get_album(&self, id: AlbumId) -> Result<Album> {
        let s = self.services.clone();
        self.run(async move { s.library.get_album(id).await }).await
    }

    /// 专辑的生效封面（专辑自己没有时取它第一首有封面的曲目）。
    pub async fn album_artwork(&self, id: AlbumId) -> Result<Option<lekis_library::ArtworkRow>> {
        let s = self.services.clone();
        self.run(async move {
            let album = s.library.get_album(id).await?;
            if let Some(hash) = album.artwork_hash {
                return s.library.artwork_by_hash(&hash).await;
            }
            for (source_id, external_id) in s.library.remote_album_sources(id).await? {
                let Ok(server) = s.resolver.server_for(source_id).await else {
                    continue;
                };
                let mut candidates = vec![external_id];
                candidates.extend(s.library.remote_album_track_ids(id, source_id).await?);
                for candidate in candidates {
                    let Ok(Some(bytes)) = server.album_artwork(&candidate).await else {
                        continue;
                    };
                    let target = crate::enrich::ArtworkTarget {
                        track_id: None,
                        album_id: Some(id),
                        replace_album: false,
                    };
                    if crate::enrich::store_artwork_bytes(
                        &s.config.cache_dir,
                        &s.library,
                        target,
                        bytes,
                        "server",
                    )
                    .await
                    .is_ok()
                    {
                        if let Some(hash) = s.library.get_album(id).await?.artwork_hash {
                            return s.library.artwork_by_hash(&hash).await;
                        }
                    }
                }
            }
            Ok(None)
        })
        .await
    }

    /// 艺人头像。没有时在线查一次（免 Key，名字须完全一致），查到就存下来。
    pub async fn artist_artwork(&self, id: ArtistId) -> Result<Option<lekis_library::ArtworkRow>> {
        let s = self.services.clone();
        self.run(async move { s.enrich.artist_artwork(&s.library, id).await })
            .await
    }

    /// 查询曲目最佳可流式读取的文件系统副本元数据（供 `lekis-node` `stream` / `download` 使用，NOD-06）。
    pub async fn stat_track_stream(&self, id: TrackId) -> Result<TrackStreamMeta> {
        let s = self.services.clone();
        self.run(async move {
            let files = s.library.track_files(id).await?;
            let chosen = files
                .into_iter()
                .filter(|f| f.source_kind.is_filesystem() && !f.path.is_empty())
                .max_by_key(|f| f.quality_score)
                .ok_or_else(|| {
                    LekisError::unsupported("track has no streamable filesystem source")
                })?;
            let vfs_path = lekis_vfs::VfsPath::parse(&chosen.path)
                .ok_or_else(|| LekisError::invalid("invalid track file path"))?;
            let vfs = crate::lyrics_local::vfs_for(&s, chosen.source_id)
                .await
                .ok_or_else(|| LekisError::not_found("track source VFS unavailable"))?;
            let meta = vfs.stat(&vfs_path).await?;
            let file_name = vfs_path.file_name().unwrap_or("audio").to_string();
            Ok(TrackStreamMeta {
                source_id: chosen.source_id,
                path: chosen.path,
                file_name,
                size: meta.size,
            })
        })
        .await
    }

    /// 按字节区间读取曲目文件（`start..end`，半开区间，供 HTTP Range 流式传输）。
    pub async fn read_track_range(
        &self,
        source_id: SourceId,
        path: String,
        range: std::ops::Range<u64>,
    ) -> Result<bytes::Bytes> {
        let s = self.services.clone();
        self.run(async move {
            let vfs_path = lekis_vfs::VfsPath::parse(&path)
                .ok_or_else(|| LekisError::invalid("invalid track file path"))?;
            let vfs = crate::lyrics_local::vfs_for(&s, source_id)
                .await
                .ok_or_else(|| LekisError::not_found("track source VFS unavailable"))?;
            vfs.read_range(&vfs_path, range).await
        })
        .await
    }

    /// 按 ID 取封面元数据。
    pub async fn get_artwork(&self, id: ArtworkId) -> Result<lekis_library::ArtworkRow> {
        let s = self.services.clone();
        self.run(async move { s.library.get_artwork(id).await })
            .await
    }

    /// 专辑里的曲目（按碟号 + 曲号）。
    pub async fn album_tracks(
        &self,
        id: AlbumId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.album_tracks(id, offset, limit).await })
            .await
    }

    /// Page through one album in disc order within the selected library source.
    pub async fn album_tracks_by_source(
        &self,
        scope: TrackSourceScope,
        id: AlbumId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .album_tracks_by_source(scope, id, offset, limit)
                .await
        })
        .await
    }

    /// 专辑的艺人署名。
    pub async fn album_artists(&self, id: AlbumId) -> Result<Vec<Artist>> {
        let s = self.services.clone();
        self.run(async move { s.library.album_artists(id).await })
            .await
    }

    /// 艺人列表。
    pub async fn list_artists(&self, offset: u32, limit: u32) -> Result<Vec<Artist>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_artists(offset, limit).await })
            .await
    }

    /// 艺人详情。
    pub async fn get_artist(&self, id: ArtistId) -> Result<Artist> {
        let s = self.services.clone();
        self.run(async move { s.library.get_artist(id).await })
            .await
    }

    /// 艺人参与的曲目。
    pub async fn artist_tracks(
        &self,
        id: ArtistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.artist_tracks(id, offset, limit).await })
            .await
    }

    /// 艺人的专辑。
    pub async fn artist_albums(&self, id: ArtistId, offset: u32, limit: u32) -> Result<Vec<Album>> {
        let s = self.services.clone();
        self.run(async move { s.library.artist_albums(id, offset, limit).await })
            .await
    }

    /// 流派列表（名称 + 曲目数）。
    pub async fn list_genres(&self, limit: u32) -> Result<Vec<GenreCount>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_genres(limit).await })
            .await
    }

    /// 某个流派的曲目。
    pub async fn genre_tracks(
        &self,
        name: String,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.genre_tracks(&name, offset, limit).await })
            .await
    }

    /// 最近添加的曲目（首页用）。
    pub async fn recently_added(&self, limit: u32) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.recently_added(limit).await })
            .await
    }

    /// 收藏 / 取消收藏。
    ///
    /// 电台的负合成 ID 映射到电台收藏；普通曲目走原有 `user_state` 和同步日志。
    pub async fn set_loved(&self, id: TrackId, loved: bool) -> Result<()> {
        if let Some(station_id) = RadioStationId::from_track_id(id) {
            crate::services::PlaybackService::new(self.handle.clone(), self.services.clone())
                .radio_set_favorite(station_id, loved)
                .await?;
            return Ok(());
        }
        // 播客单集没有收藏（订阅在节目级别）；远端曲目不在本机资料库里。
        if PodcastEpisodeId::from_track_id(id).is_some()
            || ConnectMediaId::from_track_id(id).is_some()
        {
            return Ok(());
        }
        let s = self.services.clone();
        self.run(async move {
            let track = s.library.get_track(id).await?;
            s.library.set_loved(track.uid.clone(), loved).await?;
            // SYN-01：同时记一条同步操作，等同步时推给其他设备。
            let op = sync_engine::track_state_op(
                &s.clock,
                &track.uid,
                "loved",
                Some(serde_json::json!(loved)),
            );
            s.library
                .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                .await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            // 媒体服务器红心双向写回（OpenSubsonic / Jellyfin / Emby / Plex），
            // 在后台尽力投递，不阻塞本地点击也不因断网报错。
            if let Ok(files) = s.library.track_files(id).await {
                let targets: Vec<(SourceId, String)> = files
                    .into_iter()
                    .filter(|f| {
                        matches!(
                            f.source_kind,
                            SourceKind::OpenSubsonic
                                | SourceKind::Jellyfin
                                | SourceKind::Emby
                                | SourceKind::Plex
                        )
                    })
                    .filter_map(|f| {
                        let ext = f.external_id?.trim().to_string();
                        if ext.is_empty() {
                            None
                        } else {
                            Some((f.source_id, ext))
                        }
                    })
                    .collect();
                if !targets.is_empty() {
                    let resolver = s.resolver.clone();
                    tokio::spawn(async move {
                        for (source_id, external_id) in targets {
                            if let Ok(server) = resolver.server_for(source_id).await {
                                if let Err(e) = server.set_loved(&external_id, loved).await {
                                    tracing::debug!(
                                        target: "core::remote_writeback",
                                        %source_id,
                                        loved,
                                        error = %e,
                                        "media server set_loved write-back failed"
                                    );
                                }
                            }
                        }
                    });
                }
            }
            Ok(())
        })
        .await
    }

    /// 给一首歌打分（1~5；0 表示清除评分）。
    pub async fn set_rating(&self, id: TrackId, rating: i64) -> Result<()> {
        if id.0 <= 0 {
            return Err(LekisError::unsupported("临时播放条目不支持评分"));
        }
        let s = self.services.clone();
        self.run(async move {
            let track = s.library.get_track(id).await?;
            s.library.set_rating(track.uid.clone(), rating).await?;
            let op = sync_engine::track_state_op(
                &s.clock,
                &track.uid,
                "rating",
                Some(serde_json::json!(rating)),
            );
            s.library
                .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                .await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            Ok(())
        })
        .await
    }

    /// 读一个设置项（SET-01~04）。
    ///
    /// `sync.http_token` 为敏感凭据，保存在平台加密凭据库而非明文 SQLite `kv` 表；
    /// 若旧版本曾将明文令牌写入 `kv`，首次读取时透明迁移到加密凭据库并清除明文行。
    pub async fn get_setting(&self, key: String) -> Result<Option<String>> {
        let s = self.services.clone();
        self.run(async move {
            if key == "sync.http_token" {
                if let Some(secret) = s
                    .platform
                    .credentials
                    .get("sync.http_token")
                    .map(|v| v.trim().to_string())
                    .filter(|v| !v.is_empty())
                {
                    return Ok(Some(secret));
                }
                if let Some(legacy) = s
                    .library
                    .get_setting("sync.http_token")
                    .await?
                    .map(|v| v.trim().to_string())
                    .filter(|v| !v.is_empty())
                {
                    if s.platform
                        .credentials
                        .set("sync.http_token", &legacy)
                        .is_ok()
                    {
                        let _ = s.library.delete_setting("sync.http_token").await;
                    }
                    return Ok(Some(legacy));
                }
                return Ok(None);
            }
            s.library.get_setting(&key).await
        })
        .await
    }

    /// 写一个设置项。
    pub async fn set_setting(&self, key: String, value: String) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            // `sync.http_token` 仅存平台加密凭据库，绝不写入明文 SQLite `kv` 或 `sync_outbox`。
            if key == "sync.http_token" {
                let trimmed = value.trim();
                if trimmed.is_empty() {
                    s.platform.credentials.delete("sync.http_token")?;
                } else {
                    s.platform.credentials.set("sync.http_token", trimmed)?;
                }
                let _ = s.library.delete_setting("sync.http_token").await;
                return Ok(());
            }
            s.library.set_setting(&key, &value).await?;
            s.apply_setting(&key, Some(&value));
            if key == crate::sidecars::SIDECAR_BACKFILL_SETTING && value == "pending" {
                let s_bg = s.clone();
                tokio::spawn(async move {
                    if let Err(error) = crate::sidecars::backfill_now(&s_bg).await {
                        tracing::debug!(
                            target: "core::sidecars",
                            code = %error.code.as_str(),
                            "manual sidecar backfill skipped"
                        );
                    }
                });
            }
            // 仅显式白名单内的便携 `sync.*` 偏好设置才跨设备同步（绝不同步凭据、本机音源 ID、摘要或内部 HLC）。
            if sync_engine::is_outbound_syncable_setting_key(&key) {
                let op = sync_engine::setting_op(&s.clock, &key, &value);
                s.library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await?;
            }
            Ok(())
        })
        .await
    }

    /// 歌曲按标题排序时的首字母索引表（UIX-05）。
    pub async fn track_index_offsets(&self) -> Result<Vec<LetterOffset>> {
        let s = self.services.clone();
        self.run(async move { s.library.track_title_index_offsets().await })
            .await
    }

    /// 艺人列表的首字母索引表（UIX-05）。
    pub async fn artist_index_offsets(&self) -> Result<Vec<LetterOffset>> {
        let s = self.services.clone();
        self.run(async move { s.library.artist_index_offsets().await })
            .await
    }

    /// 把一首歌加入离线下载队列。立即返回，进度靠 `OfflineProgress` / `OfflineChanged` 事件。
    ///
    /// 已下载且缓存文件还在时不重复下载；可重复调用。
    pub async fn download_track(&self, id: TrackId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            offline::schedule(&s, id).await?;
            Ok(())
        })
        .await
    }

    /// 批量加入下载队列，仅返回真正新建并入队的下载任务数（本机已有副本或已在队列/已就绪的不计入）。
    pub async fn download_tracks(&self, ids: Vec<TrackId>) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let mut count = 0u32;
            for id in ids {
                match offline::schedule(&s, id).await {
                    Ok(offline::ScheduleOutcome::Queued) => count += 1,
                    Ok(
                        offline::ScheduleOutcome::AlreadyAvailable
                        | offline::ScheduleOutcome::Skipped,
                    ) => {}
                    Err(e) => tracing::warn!(
                        target: "core::offline",
                        %id,
                        error = %e,
                        "cannot schedule offline download"
                    ),
                }
            }
            Ok(count)
        })
        .await
    }

    /// 全部离线记录（下载中 / 排队 / 已完成 / 失败）。
    pub async fn offline_downloads(&self) -> Result<Vec<OfflineDownload>> {
        let s = self.services.clone();
        self.run(async move { s.library.offline_downloads().await })
            .await
    }

    /// 已下载曲目数 + 缓存总字节数。
    pub async fn offline_stats(&self) -> Result<OfflineStats> {
        let s = self.services.clone();
        self.run(async move { s.library.offline_stats().await })
            .await
    }

    /// 某首歌的离线状态；没有记录时为 `None`。
    pub async fn offline_status(&self, id: TrackId) -> Result<Option<OfflineDownload>> {
        let s = self.services.clone();
        self.run(async move { s.library.offline_download(id).await })
            .await
    }

    /// 删除离线记录和缓存文件；正在下载时同时取消。
    pub async fn remove_download(&self, id: TrackId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { offline::remove(&s, id).await }).await
    }

    /// 收藏列表。
    pub async fn loved_tracks(&self, offset: u32, limit: u32) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_loved(offset, limit).await })
            .await
    }

    /// 播放最多的曲目。
    pub async fn most_played(&self, limit: u32) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.most_played(limit).await })
            .await
    }

    /// 有听歌记录的年份，新的在前（DIS-06）。
    pub async fn listening_years(&self) -> Result<Vec<i32>> {
        let s = self.services.clone();
        self.run(async move { s.library.listening_years().await })
            .await
    }

    /// 某年/全部时间的听歌统计（DIS-06）。
    pub async fn listening_summary(
        &self,
        year: Option<i32>,
        top_limit: u32,
    ) -> Result<ListeningSummary> {
        let s = self.services.clone();
        self.run(async move { s.library.listening_summary(year, top_limit).await })
            .await
    }

    /// 按角色列出艺人（`album_artists_only = true` 仅专辑主艺人，`false` 含参与艺人，LIB-06）。
    pub async fn list_artists_by_role(
        &self,
        album_artists_only: bool,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Artist>> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .list_artists_by_role(album_artists_only, offset, limit)
                .await
        })
        .await
    }

    /// 列出所有作曲家及曲目数（LIB-02 / LIB-06）。
    pub async fn list_composers(&self, limit: u32) -> Result<Vec<ComposerCount>> {
        let s = self.services.clone();
        self.run(async move {
            let mut rows = s.library.list_composers().await?;
            if limit > 0 {
                rows.truncate(limit as usize);
            }
            Ok(rows)
        })
        .await
    }

    /// 某位作曲家的曲目（LIB-02 / LIB-06）。
    pub async fn list_composer_tracks(
        &self,
        composer: String,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .list_composer_tracks(&composer, offset, limit)
                .await
        })
        .await
    }

    /// 列出所有年代（如 2020 / 2010 / 1990）及曲目数（LIB-06）。
    pub async fn list_decades(&self) -> Result<Vec<DecadeCount>> {
        let s = self.services.clone();
        self.run(async move { s.library.list_decades().await })
            .await
    }

    /// 某个年代的曲目（`decade_start = 1990` 表示 1990..=1999，LIB-06）。
    pub async fn list_decade_tracks(
        &self,
        decade_start: i32,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        let s = self.services.clone();
        self.run(async move {
            s.library
                .list_decade_tracks(decade_start, offset, limit)
                .await
        })
        .await
    }

    /// 导出完整资料库用户数据备份 JSON（SET-02，不含密码/Token/凭据）。
    pub async fn export_full_backup(&self) -> Result<String> {
        let s = self.services.clone();
        self.run(async move { s.library.export_full_backup().await })
            .await
    }

    /// 从全量备份 JSON 恢复设置、喜欢/评分/播放记录、歌单文件夹、歌单与元数据覆盖层（SET-02）。
    pub async fn import_full_backup(&self, raw_json: String) -> Result<BackupRestoreReport> {
        let s = self.services.clone();
        let report = self
            .run(async move { s.library.import_full_backup(&raw_json).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::UserState,
        });
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Playlists,
        });
        Ok(report)
    }

    /// 批量导出所有普通歌单为 `<名称>.m3u8` 文本映射（SET-02）。
    pub async fn export_all_playlists_m3u(
        &self,
    ) -> Result<std::collections::BTreeMap<String, String>> {
        let s = self.services.clone();
        self.run(async move { s.library.export_all_playlists_m3u().await })
            .await
    }

    /// 扫描未带 ReplayGain 标签的本地曲目并写入 EBU R128 响度值（PLY-03）。
    pub async fn scan_missing_loudness(&self, limit: u32) -> Result<crate::LoudnessScanReport> {
        let s = self.services.clone();
        let h = self.handle.clone();
        self.run(async move { crate::loudness::scan_missing_loudness(&s, limit, &h).await })
            .await
    }

    /// 用声学指纹（Chromaprint + AcoustID）识别曲目的 MusicBrainz Recording ID（ENR-05）。
    pub async fn identify_track_by_fingerprint(
        &self,
        id: TrackId,
    ) -> Result<Option<lekis_enrich::AcoustIdMatch>> {
        let s = self.services.clone();
        let h = self.handle.clone();
        self.run(async move { crate::loudness::identify_track_by_fingerprint(&s, id, &h).await })
            .await
    }
}

impl LekisCore {
    /// 分页列出曲目。
    pub async fn list_tracks(&self, query: TrackQuery) -> Result<Vec<TrackRow>> {
        self.library().list_tracks(query).await
    }

    /// Page through the library IDs carried by one group of sources.
    pub async fn list_tracks_by_source(
        &self,
        scope: TrackSourceScope,
        query: TrackQuery,
    ) -> Result<Vec<TrackRow>> {
        self.library().list_tracks_by_source(scope, query).await
    }

    /// List albums using only tracks belonging to the selected source.
    pub async fn list_albums_by_source(
        &self,
        scope: TrackSourceScope,
        sort: TrackSort,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Album>> {
        self.library()
            .list_albums_by_source(scope, sort, offset, limit)
            .await
    }

    /// 按音源范围分页列出艺人。
    pub async fn list_artists_by_source(
        &self,
        scope: TrackSourceScope,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Artist>> {
        self.library()
            .list_artists_by_source(scope, offset, limit)
            .await
    }

    /// 按音源范围分页列出流派及曲目数。
    pub async fn list_genres_by_source(
        &self,
        scope: TrackSourceScope,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<GenreCount>> {
        self.library()
            .list_genres_by_source(scope, offset, limit)
            .await
    }

    /// 按音源范围分页列出收藏（喜欢）的曲目。
    pub async fn list_loved_tracks_by_source(
        &self,
        scope: TrackSourceScope,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library()
            .list_loved_tracks_by_source(scope, offset, limit)
            .await
    }

    /// Fetch category metadata for the matching input tracks in one batch.
    pub async fn track_metadata_by_source(
        &self,
        scope: TrackSourceScope,
        ids: Vec<TrackId>,
    ) -> Result<Vec<ScopedTrackMetadata>> {
        self.library().track_metadata_by_source(scope, ids).await
    }

    /// Keep matching input IDs in their original order.
    pub async fn filter_track_ids_by_source(
        &self,
        scope: TrackSourceScope,
        ids: Vec<TrackId>,
    ) -> Result<Vec<TrackId>> {
        self.library().filter_track_ids_by_source(scope, ids).await
    }

    /// 曲目详情。
    ///
    /// 负数的合成 `TrackId` 表示网络电台（SRC-11），返回一个时长 0 的虚拟曲目，
    /// 让「正在播放」和播放队列不需要为电台单独做 UI。
    pub async fn get_track(&self, id: TrackId) -> Result<Track> {
        self.library().get_track(id).await
    }

    /// 曲目详情 + 用户状态（收藏、评分、播放次数）。
    pub async fn get_track_with_state(&self, id: TrackId) -> Result<(Track, TrackUserState)> {
        self.library().get_track_with_state(id).await
    }

    /// 查询曲目最佳可流式读取的文件系统副本元数据（NOD-06）。
    pub async fn stat_track_stream(&self, id: TrackId) -> Result<TrackStreamMeta> {
        self.library().stat_track_stream(id).await
    }

    /// 按字节区间读取曲目文件（`start..end`，供 HTTP Range 流式传输）。
    pub async fn read_track_range(
        &self,
        source_id: SourceId,
        path: String,
        range: std::ops::Range<u64>,
    ) -> Result<bytes::Bytes> {
        self.library()
            .read_track_range(source_id, path, range)
            .await
    }

    /// 曲目总数。
    pub async fn count_tracks(&self) -> Result<u64> {
        self.library().count_tracks().await
    }

    /// 专辑总数。
    pub async fn count_albums(&self) -> Result<u64> {
        self.library().count_albums().await
    }

    /// 艺人总数。
    pub async fn count_artists(&self) -> Result<u64> {
        self.library().count_artists().await
    }

    /// 某个流派的曲目数。
    pub async fn count_genre_tracks(&self, name: String) -> Result<u64> {
        self.library().count_genre_tracks(name).await
    }

    /// 收藏的曲目数。
    pub async fn count_loved(&self) -> Result<u64> {
        self.library().count_loved().await
    }

    /// 最近播放过的曲目（首页"继续收听"）。
    pub async fn recently_played(&self, limit: u32) -> Result<Vec<TrackRow>> {
        self.library().recently_played(limit).await
    }

    /// 搜索。
    pub async fn search(&self, text: String, limit: u32) -> Result<SearchResults> {
        self.library().search(text, limit).await
    }

    /// 分页列出重复组。每组的保留版本按无损 / 音质 / 文件大小挑选。
    pub async fn duplicate_groups(&self, offset: u32, limit: u32) -> Result<Vec<DuplicateGroup>> {
        self.library().duplicate_groups(offset, limit).await
    }

    /// 重复组总数。
    pub async fn duplicate_group_count(&self) -> Result<u64> {
        self.library().duplicate_group_count().await
    }

    /// 库健康汇总。
    pub async fn library_health_summary(&self) -> Result<LibraryHealthSummary> {
        self.library().library_health_summary().await
    }

    /// 某一类健康问题的条目数。
    pub async fn library_health_count(&self, kind: HealthIssueKind) -> Result<u64> {
        self.library().library_health_count(kind).await
    }

    /// 某一类健康问题的一页条目。
    pub async fn library_health_page(
        &self,
        kind: HealthIssueKind,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<LibraryHealthEntry>> {
        self.library()
            .library_health_page(kind, offset, limit)
            .await
    }

    /// 扫描所有文件系统音源的可读性，写入"损坏 / 不可读"状态。
    ///
    /// 一次性返回；每个文件只读 1 个字节，不解析标签，也不做频谱分析。
    /// 某个音源整体打不开时只记录音源级错误，不会把它的所有文件都标成损坏。
    pub async fn scan_library_health(&self) -> Result<HealthScanReport> {
        self.library().scan_library_health().await
    }

    /// 专辑列表。`TrackSort::Artist` 按专辑艺人排序，其余维度同曲目列表。
    pub async fn list_albums(
        &self,
        sort: TrackSort,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Album>> {
        self.library().list_albums(sort, offset, limit).await
    }

    /// 专辑详情。
    pub async fn get_album(&self, id: AlbumId) -> Result<Album> {
        self.library().get_album(id).await
    }

    /// 专辑的生效封面（专辑自己没有时取它第一首有封面的曲目）。
    pub async fn album_artwork(&self, id: AlbumId) -> Result<Option<lekis_library::ArtworkRow>> {
        self.library().album_artwork(id).await
    }

    /// 艺人头像。没有时在线查一次（免 Key，名字须完全一致），查到就存下来。
    pub async fn artist_artwork(&self, id: ArtistId) -> Result<Option<lekis_library::ArtworkRow>> {
        self.library().artist_artwork(id).await
    }

    /// 按 ID 取封面元数据。
    pub async fn get_artwork(&self, id: ArtworkId) -> Result<lekis_library::ArtworkRow> {
        self.library().get_artwork(id).await
    }

    /// 专辑里的曲目（按碟号 + 曲号）。
    pub async fn album_tracks(
        &self,
        id: AlbumId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library().album_tracks(id, offset, limit).await
    }

    /// Page through one album in disc order within the selected library source.
    pub async fn album_tracks_by_source(
        &self,
        scope: TrackSourceScope,
        id: AlbumId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library()
            .album_tracks_by_source(scope, id, offset, limit)
            .await
    }

    /// 专辑的艺人署名。
    pub async fn album_artists(&self, id: AlbumId) -> Result<Vec<Artist>> {
        self.library().album_artists(id).await
    }

    /// 艺人列表。
    pub async fn list_artists(&self, offset: u32, limit: u32) -> Result<Vec<Artist>> {
        self.library().list_artists(offset, limit).await
    }

    /// 艺人详情。
    pub async fn get_artist(&self, id: ArtistId) -> Result<Artist> {
        self.library().get_artist(id).await
    }

    /// 艺人参与的曲目。
    pub async fn artist_tracks(
        &self,
        id: ArtistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library().artist_tracks(id, offset, limit).await
    }

    /// 艺人的专辑。
    pub async fn artist_albums(&self, id: ArtistId, offset: u32, limit: u32) -> Result<Vec<Album>> {
        self.library().artist_albums(id, offset, limit).await
    }

    /// 流派列表（名称 + 曲目数）。
    pub async fn list_genres(&self, limit: u32) -> Result<Vec<GenreCount>> {
        self.library().list_genres(limit).await
    }

    /// 某个流派的曲目。
    pub async fn genre_tracks(
        &self,
        name: String,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library().genre_tracks(name, offset, limit).await
    }

    /// 最近添加的曲目（首页用）。
    pub async fn recently_added(&self, limit: u32) -> Result<Vec<TrackRow>> {
        self.library().recently_added(limit).await
    }

    /// 收藏 / 取消收藏。
    ///
    /// 电台的负合成 ID 映射到电台收藏；普通曲目走原有 `user_state` 和同步日志。
    pub async fn set_loved(&self, id: TrackId, loved: bool) -> Result<()> {
        self.library().set_loved(id, loved).await
    }

    /// 给一首歌打分（1~5；0 表示清除评分）。
    pub async fn set_rating(&self, id: TrackId, rating: i64) -> Result<()> {
        self.library().set_rating(id, rating).await
    }

    /// 读一个设置项（SET-01~04）。
    pub async fn get_setting(&self, key: String) -> Result<Option<String>> {
        self.library().get_setting(key).await
    }

    /// 写一个设置项。
    pub async fn set_setting(&self, key: String, value: String) -> Result<()> {
        self.library().set_setting(key, value).await
    }

    /// 歌曲按标题排序时的首字母索引表（UIX-05）。
    pub async fn track_index_offsets(&self) -> Result<Vec<LetterOffset>> {
        self.library().track_index_offsets().await
    }

    /// 艺人列表的首字母索引表（UIX-05）。
    pub async fn artist_index_offsets(&self) -> Result<Vec<LetterOffset>> {
        self.library().artist_index_offsets().await
    }

    /// 把一首歌加入离线下载队列。立即返回，进度靠 `OfflineProgress` / `OfflineChanged` 事件。
    ///
    /// 已下载且缓存文件还在时不重复下载；可重复调用。
    pub async fn download_track(&self, id: TrackId) -> Result<()> {
        self.library().download_track(id).await
    }

    /// 批量加入下载队列，返回成功入队 / 已在下载的条数。
    pub async fn download_tracks(&self, ids: Vec<TrackId>) -> Result<u32> {
        self.library().download_tracks(ids).await
    }

    /// 全部离线记录（下载中 / 排队 / 已完成 / 失败）。
    pub async fn offline_downloads(&self) -> Result<Vec<OfflineDownload>> {
        self.library().offline_downloads().await
    }

    /// 已下载曲目数 + 缓存总字节数。
    pub async fn offline_stats(&self) -> Result<OfflineStats> {
        self.library().offline_stats().await
    }

    /// 某首歌的离线状态；没有记录时为 `None`。
    pub async fn offline_status(&self, id: TrackId) -> Result<Option<OfflineDownload>> {
        self.library().offline_status(id).await
    }

    /// 删除离线记录和缓存文件；正在下载时同时取消。
    pub async fn remove_download(&self, id: TrackId) -> Result<()> {
        self.library().remove_download(id).await
    }

    /// 收藏列表。
    pub async fn loved_tracks(&self, offset: u32, limit: u32) -> Result<Vec<TrackRow>> {
        self.library().loved_tracks(offset, limit).await
    }

    /// 播放最多的曲目。
    pub async fn most_played(&self, limit: u32) -> Result<Vec<TrackRow>> {
        self.library().most_played(limit).await
    }

    /// 有听歌记录的年份，新的在前（DIS-06）。
    pub async fn listening_years(&self) -> Result<Vec<i32>> {
        self.library().listening_years().await
    }

    /// 某年/全部时间的听歌统计（DIS-06）。
    pub async fn listening_summary(
        &self,
        year: Option<i32>,
        top_limit: u32,
    ) -> Result<ListeningSummary> {
        self.library().listening_summary(year, top_limit).await
    }

    /// 按角色列出艺人（`album_artists_only = true` 仅专辑主艺人，LIB-06）。
    pub async fn list_artists_by_role(
        &self,
        album_artists_only: bool,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<Artist>> {
        self.library()
            .list_artists_by_role(album_artists_only, offset, limit)
            .await
    }

    /// 列出作曲家及曲目数（LIB-02 / LIB-06）。
    pub async fn list_composers(&self, limit: u32) -> Result<Vec<ComposerCount>> {
        self.library().list_composers(limit).await
    }

    /// 某位作曲家的曲目（LIB-02 / LIB-06）。
    pub async fn list_composer_tracks(
        &self,
        composer: String,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library()
            .list_composer_tracks(composer, offset, limit)
            .await
    }

    /// 列出所有年代及曲目数（LIB-06）。
    pub async fn list_decades(&self) -> Result<Vec<DecadeCount>> {
        self.library().list_decades().await
    }

    /// 某个年代的曲目（LIB-06）。
    pub async fn list_decade_tracks(
        &self,
        decade_start: i32,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<TrackRow>> {
        self.library()
            .list_decade_tracks(decade_start, offset, limit)
            .await
    }

    /// 导出完整资料库用户数据备份 JSON（SET-02）。
    pub async fn export_full_backup(&self) -> Result<String> {
        self.library().export_full_backup().await
    }

    /// 从全量备份 JSON 恢复资料库用户数据（SET-02）。
    pub async fn import_full_backup(&self, raw_json: String) -> Result<BackupRestoreReport> {
        self.library().import_full_backup(raw_json).await
    }

    /// 批量导出所有普通歌单为 `<名称>.m3u8` 文本映射（SET-02）。
    pub async fn export_all_playlists_m3u(
        &self,
    ) -> Result<std::collections::BTreeMap<String, String>> {
        self.library().export_all_playlists_m3u().await
    }

    /// 扫描未带 ReplayGain 标签的本地曲目并写入 EBU R128 响度值（PLY-03）。
    pub async fn scan_missing_loudness(&self, limit: u32) -> Result<crate::LoudnessScanReport> {
        self.library().scan_missing_loudness(limit).await
    }

    /// 用声学指纹（Chromaprint + AcoustID）识别曲目的 MusicBrainz Recording ID（ENR-05）。
    pub async fn identify_track_by_fingerprint(
        &self,
        id: TrackId,
    ) -> Result<Option<lekis_enrich::AcoustIdMatch>> {
        self.library().identify_track_by_fingerprint(id).await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};

    fn test_dir(name: &str) -> std::path::PathBuf {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-library-svc-{name}-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    #[tokio::test]
    async fn source_scoped_artists_genres_and_loved_tracks_paginate_cleanly() -> Result<()> {
        let dir = test_dir("scoped");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

        let local_sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Local".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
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
            lekis_library::ScannedFile {
                source_id: local_sid,
                path: "a.flac".into(),
                size: 100,
                mtime_ms: 1,
                tags: lekis_library::ScannedTags {
                    title: "Alpha".into(),
                    artists: vec!["Local Artist A".into()],
                    album: Some("Local Album".into()),
                    genres: vec!["Jazz".into()],
                    duration_ms: 180_000,
                    ..Default::default()
                },
            },
            lekis_library::ScannedFile {
                source_id: local_sid,
                path: "b.flac".into(),
                size: 100,
                mtime_ms: 2,
                tags: lekis_library::ScannedTags {
                    title: "Beta".into(),
                    artists: vec!["Local Artist B".into()],
                    album: Some("Local Album".into()),
                    genres: vec!["Jazz".into(), "Ambient".into()],
                    duration_ms: 200_000,
                    ..Default::default()
                },
            },
            lekis_library::ScannedFile {
                source_id: nas_sid,
                path: "c.flac".into(),
                size: 100,
                mtime_ms: 3,
                tags: lekis_library::ScannedTags {
                    title: "Gamma".into(),
                    artists: vec!["NAS Artist".into()],
                    album: Some("NAS Album".into()),
                    genres: vec!["Classical".into()],
                    duration_ms: 240_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

        let all = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(all.len(), 3);
        let alpha_id = all.iter().find(|t| t.title == "Alpha").unwrap().id;
        let gamma_id = all.iter().find(|t| t.title == "Gamma").unwrap().id;

        // Mark one local track and one NAS track as loved + rate local track.
        core.set_loved(alpha_id, true).await?;
        core.set_loved(gamma_id, true).await?;
        core.set_rating(alpha_id, 5).await?;

        // Source-scoped artists: local only sees Local Artist A & B, paginated.
        let local_artists = core
            .list_artists_by_source(TrackSourceScope::Local, 0, 10)
            .await?;
        assert_eq!(local_artists.len(), 2);
        assert!(local_artists.iter().all(|a| a.name.starts_with("Local")));

        let page1 = core
            .list_artists_by_source(TrackSourceScope::Local, 0, 1)
            .await?;
        let page2 = core
            .list_artists_by_source(TrackSourceScope::Local, 1, 1)
            .await?;
        assert_eq!(page1.len(), 1);
        assert_eq!(page2.len(), 1);
        assert_ne!(page1[0].id, page2[0].id);

        let nas_artists = core
            .list_artists_by_source(TrackSourceScope::Nas, 0, 10)
            .await?;
        assert_eq!(nas_artists.len(), 1);
        assert_eq!(nas_artists[0].name, "NAS Artist");

        // Source-scoped genres: local sees Jazz (2) and Ambient (1); NAS sees Classical (1).
        let local_genres = core
            .list_genres_by_source(TrackSourceScope::Local, 0, 10)
            .await?;
        assert_eq!(local_genres.len(), 2);
        assert_eq!(local_genres[0].name, "Jazz");
        assert_eq!(local_genres[0].track_count, 2);

        let nas_genres = core
            .list_genres_by_source(TrackSourceScope::Nas, 0, 10)
            .await?;
        assert_eq!(nas_genres.len(), 1);
        assert_eq!(nas_genres[0].name, "Classical");

        // Source-scoped loved tracks: isolated per source scope.
        let local_loved = core
            .list_loved_tracks_by_source(TrackSourceScope::Local, 0, 10)
            .await?;
        assert_eq!(local_loved.len(), 1);
        assert_eq!(local_loved[0].id, alpha_id);
        assert!(local_loved[0].loved);

        let nas_loved = core
            .list_loved_tracks_by_source(TrackSourceScope::Nas, 0, 10)
            .await?;
        assert_eq!(nas_loved.len(), 1);
        assert_eq!(nas_loved[0].id, gamma_id);

        // Settings round-trip.
        core.set_setting("ui.test_key".into(), "42".into()).await?;
        assert_eq!(
            core.get_setting("ui.test_key".into()).await?.as_deref(),
            Some("42")
        );

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
