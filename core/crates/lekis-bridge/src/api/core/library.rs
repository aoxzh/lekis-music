//! 音乐资料库浏览、搜索、离线缓存、库健康、统计与标签写回桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

// ---- 资料库 ----

pub async fn list_tracks(
    sort: TrackSortDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    let q = lekis_types::TrackQuery {
        sort: sort.into(),
        offset,
        limit,
    };
    Ok(core()
        .list_tracks(q)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// List persisted tracks with a copy in the selected source scope. Page limit is 1–500.
pub async fn list_tracks_by_source(
    scope: TrackSourceScopeDto,
    sort: TrackSortDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    let query = lekis_types::TrackQuery {
        sort: sort.into(),
        offset,
        limit,
    };
    Ok(core()
        .list_tracks_by_source(scope.into(), query)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// Albums with at least one track in the source; counts and ranking use that same scope.
pub async fn list_albums_by_source(
    scope: TrackSourceScopeDto,
    sort: TrackSortDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<AlbumDto>, CoreError> {
    Ok(core()
        .list_albums_by_source(scope.into(), sort.into(), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 按音源范围分页列出艺人（避免把整个音源目录拉进前端内存）。
pub async fn list_artists_by_source(
    scope: TrackSourceScopeDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<ArtistDto>, CoreError> {
    Ok(core()
        .list_artists_by_source(scope.into(), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 按音源范围分页列出流派及对应曲目数（按曲目数倒序）。
pub async fn list_genres_by_source(
    scope: TrackSourceScopeDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<GenreCountDto>, CoreError> {
    Ok(core()
        .list_genres_by_source(scope.into(), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 按音源范围分页列出收藏（喜欢）的曲目。
pub async fn list_loved_tracks_by_source(
    scope: TrackSourceScopeDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .list_loved_tracks_by_source(scope.into(), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// Return metadata for unique matching IDs in input order.
pub async fn track_metadata_by_source(
    scope: TrackSourceScopeDto,
    track_ids: Vec<i64>,
) -> Result<Vec<ScopedTrackMetadataDto>, CoreError> {
    Ok(core()
        .track_metadata_by_source(
            scope.into(),
            track_ids.into_iter().map(lekis_types::TrackId).collect(),
        )
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// Keep matching IDs, preserving playlist order and duplicate entries.
pub async fn filter_track_ids_by_source(
    scope: TrackSourceScopeDto,
    track_ids: Vec<i64>,
) -> Result<Vec<i64>, CoreError> {
    Ok(core()
        .filter_track_ids_by_source(
            scope.into(),
            track_ids.into_iter().map(lekis_types::TrackId).collect(),
        )
        .await?
        .into_iter()
        .map(|id| id.0)
        .collect())
}

/// 曲目详情（含收藏 / 评分 / 播放次数）。
pub async fn get_track(track_id: i64) -> Result<TrackDto, CoreError> {
    Ok(core()
        .get_track_with_state(lekis_types::TrackId(track_id))
        .await?
        .into())
}

// ---- 计数（滚动条）----

pub async fn count_tracks() -> Result<u64, CoreError> {
    Ok(core().library().count_tracks().await?)
}

pub async fn count_albums() -> Result<u64, CoreError> {
    Ok(core().library().count_albums().await?)
}

pub async fn count_artists() -> Result<u64, CoreError> {
    Ok(core().library().count_artists().await?)
}

pub async fn count_genre_tracks(name: String) -> Result<u64, CoreError> {
    Ok(core().library().count_genre_tracks(name).await?)
}

pub async fn count_loved() -> Result<u64, CoreError> {
    Ok(core().library().count_loved().await?)
}

/// 最近播放过的曲目（首页"继续收听"）。
pub async fn recently_played(limit: u32) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .recently_played(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn search(text: String, limit: u32) -> Result<SearchResultsDto, CoreError> {
    Ok(core().library().search(text, limit).await?.into())
}

// ---- 重复检测与库健康（LIB-10 / LIB-11）----

/// 分页列出重复组；每组的保留版本由核心挑选。
pub async fn duplicate_groups(
    offset: u32,
    limit: u32,
) -> Result<Vec<DuplicateGroupDto>, CoreError> {
    Ok(core()
        .duplicate_groups(offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 重复组总数。
pub async fn duplicate_group_count() -> Result<u64, CoreError> {
    Ok(core().library().duplicate_group_count().await?)
}

/// 库健康汇总。
pub async fn library_health_summary() -> Result<LibraryHealthSummaryDto, CoreError> {
    Ok(core().library().library_health_summary().await?.into())
}

/// 某一类健康问题的条目数。
pub async fn library_health_count(kind: HealthIssueKindDto) -> Result<u64, CoreError> {
    Ok(core().library().library_health_count(kind.into()).await?)
}

/// 某一类健康问题的一页条目。
pub async fn library_health_page(
    kind: HealthIssueKindDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<LibraryHealthEntryDto>, CoreError> {
    Ok(core()
        .library_health_page(kind.into(), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 扫描所有文件系统音源的可读性；一次性返回扫描结果。
pub async fn scan_library_health() -> Result<LibraryHealthScanReportDto, CoreError> {
    Ok(core().library().scan_library_health().await?.into())
}

// ---- 浏览维度（LIB-06）----

pub async fn list_albums(
    sort: TrackSortDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<AlbumDto>, CoreError> {
    Ok(core()
        .list_albums(sort.into(), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn get_album(album_id: i64) -> Result<AlbumDto, CoreError> {
    Ok(core()
        .get_album(lekis_types::AlbumId(album_id))
        .await?
        .into())
}

pub async fn album_tracks(
    album_id: i64,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .album_tracks(lekis_types::AlbumId(album_id), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// Page through an album's tracks in the selected source, in disc and track order.
pub async fn album_tracks_by_source(
    scope: TrackSourceScopeDto,
    album_id: i64,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .album_tracks_by_source(scope.into(), lekis_types::AlbumId(album_id), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 专辑的生效封面（专辑没有时取第一首有封面的曲目）。
pub async fn album_artwork(album_id: i64) -> Result<Option<ArtworkDto>, CoreError> {
    Ok(core()
        .album_artwork(lekis_types::AlbumId(album_id))
        .await?
        .map(Into::into))
}

/// 艺人头像（没有时在线查一次并缓存；查不到返回 `None`）。
pub async fn artist_artwork(artist_id: i64) -> Result<Option<ArtworkDto>, CoreError> {
    Ok(core()
        .artist_artwork(lekis_types::ArtistId(artist_id))
        .await?
        .map(Into::into))
}

/// 按 ID 取封面元数据。
pub async fn get_artwork(artwork_id: i64) -> Result<ArtworkDto, CoreError> {
    Ok(core()
        .get_artwork(lekis_types::ArtworkId(artwork_id))
        .await?
        .into())
}

pub async fn album_artists(album_id: i64) -> Result<Vec<ArtistDto>, CoreError> {
    Ok(core()
        .album_artists(lekis_types::AlbumId(album_id))
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn list_artists(offset: u32, limit: u32) -> Result<Vec<ArtistDto>, CoreError> {
    Ok(core()
        .list_artists(offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn get_artist(artist_id: i64) -> Result<ArtistDto, CoreError> {
    Ok(core()
        .get_artist(lekis_types::ArtistId(artist_id))
        .await?
        .into())
}

pub async fn artist_tracks(
    artist_id: i64,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .artist_tracks(lekis_types::ArtistId(artist_id), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn artist_albums(
    artist_id: i64,
    offset: u32,
    limit: u32,
) -> Result<Vec<AlbumDto>, CoreError> {
    Ok(core()
        .artist_albums(lekis_types::ArtistId(artist_id), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn list_genres(limit: u32) -> Result<Vec<GenreCountDto>, CoreError> {
    Ok(core()
        .list_genres(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn genre_tracks(
    name: String,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .genre_tracks(name, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn recently_added(limit: u32) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .recently_added(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn set_loved(track_id: i64, loved: bool) -> Result<(), CoreError> {
    Ok(core()
        .set_loved(lekis_types::TrackId(track_id), loved)
        .await?)
}

/// 给曲目打分（1~5；0 表示清除）。
pub async fn set_rating(track_id: i64, rating: i64) -> Result<(), CoreError> {
    Ok(core()
        .set_rating(lekis_types::TrackId(track_id), rating)
        .await?)
}

// ---- 设置 ----

/// 读一个设置项；不存在时返回 `None`。
pub async fn get_setting(key: String) -> Result<Option<String>, CoreError> {
    Ok(core().library().get_setting(key).await?)
}

/// 写一个设置项。`sync.` 前缀的设置项会跨设备同步。
pub async fn set_setting(key: String, value: String) -> Result<(), CoreError> {
    Ok(core().library().set_setting(key, value).await?)
}

// ---- 离线下载（OFF-01/02/04）----

/// 把一首歌加入离线下载队列。立即返回，进度通过 `coreEvents` 推送。
pub async fn download_track(track_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .download_track(lekis_types::TrackId(track_id))
        .await?)
}

/// 批量加入离线下载队列，返回成功入队 / 已在下载的条数。
pub async fn download_tracks(track_ids: Vec<i64>) -> Result<u32, CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().library().download_tracks(ids).await?)
}

/// 全部离线记录（下载中 / 排队 / 已完成 / 失败）。
pub async fn offline_downloads() -> Result<Vec<OfflineDownloadDto>, CoreError> {
    Ok(core()
        .offline_downloads()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 已下载曲目数 + 缓存总字节数。
pub async fn offline_stats() -> Result<OfflineStatsDto, CoreError> {
    Ok(core().library().offline_stats().await?.into())
}

/// 某首歌的离线状态；没有记录时为 `null`。
pub async fn offline_status(track_id: i64) -> Result<Option<OfflineDownloadDto>, CoreError> {
    Ok(core()
        .offline_status(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

/// 删除离线记录和缓存文件；正在下载时同时取消。
pub async fn remove_download(track_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .remove_download(lekis_types::TrackId(track_id))
        .await?)
}

// ---- 统计 / 覆盖层（DIS-06、ENR-07）----

/// 喜欢的曲目。
pub async fn loved_tracks(offset: u32, limit: u32) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .loved_tracks(offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 播放次数最多的曲目。
pub async fn most_played(limit: u32) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .most_played(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 有听歌记录的年份，新的在前（DIS-06）。
pub async fn listening_years() -> Result<Vec<i32>, CoreError> {
    Ok(core().library().listening_years().await?)
}

/// 某年/全部时间的听歌报告（DIS-06）。
pub async fn listening_summary(
    year: Option<i32>,
    top_limit: u32,
) -> Result<ListeningSummaryDto, CoreError> {
    Ok(core()
        .library()
        .listening_summary(year, top_limit)
        .await?
        .into())
}

/// 设置/清除曲目覆盖层（用户手工改的元数据，ENR-07）。
pub async fn set_track_overlay(
    track_id: i64,
    overlay: Option<TrackOverlayDto>,
) -> Result<(), CoreError> {
    Ok(core()
        .set_track_overlay(lekis_types::TrackId(track_id), overlay.map(Into::into))
        .await?)
}

// ---- 标签编辑与写回（LIB-13 / ENR-08）----

/// 读手工标签覆盖层；没有时返回 `None`。
pub async fn track_tag_overrides(track_id: i64) -> Result<Option<TrackTagOverridesDto>, CoreError> {
    Ok(core()
        .track_tag_overrides(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

/// 读本地音频文件里的实际标签（编辑对话框预填用）。
pub async fn read_track_file_tags(track_id: i64) -> Result<TrackTagOverridesDto, CoreError> {
    Ok(core()
        .read_track_file_tags(lekis_types::TrackId(track_id))
        .await?
        .into())
}

/// 保存标签覆盖层：只改资料库，不碰文件。
pub async fn set_track_tag_overrides(
    track_id: i64,
    fields: TrackTagOverridesDto,
) -> Result<(), CoreError> {
    Ok(core()
        .set_track_tag_overrides(lekis_types::TrackId(track_id), fields.into())
        .await?)
}

/// 清除标签覆盖层。
pub async fn clear_track_tag_overrides(track_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .clear_track_tag_overrides(lekis_types::TrackId(track_id))
        .await?)
}

/// 把覆盖层写回文件；返回备份路径和实际写入的字段。
pub async fn write_track_tags(track_id: i64) -> Result<TagWriteResultDto, CoreError> {
    Ok(core()
        .write_track_tags(lekis_types::TrackId(track_id))
        .await?
        .into())
}

/// 从 `<文件>.lekis-tags-backup.json` 恢复上一份原标签。
pub async fn restore_track_tags(track_id: i64) -> Result<TagWriteResultDto, CoreError> {
    Ok(core()
        .restore_track_tags(lekis_types::TrackId(track_id))
        .await?
        .into())
}

/// 批量写回。返回逐项结果，一首失败不会中断其余曲目。
pub async fn batch_write_track_tags(
    track_ids: Vec<i64>,
) -> Result<Vec<BatchTagWriteItemDto>, CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core()
        .batch_write_track_tags(ids)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 歌曲按标题排序时的首字母索引偏移（UIX-05）。
pub async fn track_index_offsets() -> Result<Vec<LetterOffsetDto>, CoreError> {
    Ok(core()
        .track_index_offsets()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 艺人列表的首字母索引偏移（UIX-05）。
pub async fn artist_index_offsets() -> Result<Vec<LetterOffsetDto>, CoreError> {
    Ok(core()
        .artist_index_offsets()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 按角色列出艺人（`album_artists_only = true` 仅专辑艺人，LIB-06）。
pub async fn list_artists_by_role(
    album_artists_only: bool,
    offset: u32,
    limit: u32,
) -> Result<Vec<ArtistDto>, CoreError> {
    Ok(core()
        .list_artists_by_role(album_artists_only, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 列出作曲家及曲目数（LIB-02 / LIB-06）。
pub async fn list_composers(limit: u32) -> Result<Vec<ComposerCountDto>, CoreError> {
    Ok(core()
        .list_composers(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 某位作曲家的曲目。
pub async fn list_composer_tracks(
    composer: String,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .list_composer_tracks(composer, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 列出所有年代及曲目数（LIB-06）。
pub async fn list_decades() -> Result<Vec<DecadeCountDto>, CoreError> {
    Ok(core()
        .list_decades()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 某个年代的曲目（如 `1990` 表示 1990..=1999）。
pub async fn list_decade_tracks(
    decade_start: i32,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .list_decade_tracks(decade_start, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 导出完整资料库用户数据备份 JSON（SET-02，不含任何密码/凭据）。
pub async fn export_full_backup() -> Result<String, CoreError> {
    Ok(core().export_full_backup().await?)
}

/// 从全量备份 JSON 恢复资料库状态（SET-02）。
pub async fn import_full_backup(raw_json: String) -> Result<BackupRestoreReportDto, CoreError> {
    Ok(core().import_full_backup(raw_json).await?.into())
}

/// 批量导出全部普通歌单为 `<歌单名>.m3u8` 文本映射（SET-02）。
pub async fn export_all_playlists_m3u(
) -> Result<std::collections::HashMap<String, String>, CoreError> {
    Ok(core()
        .export_all_playlists_m3u()
        .await?
        .into_iter()
        .collect())
}

/// 后台扫描尚未标记 ReplayGain 的本地曲目并写入 EBU R128 响度（PLY-03）。
pub async fn scan_missing_loudness(limit: u32) -> Result<LoudnessScanReportDto, CoreError> {
    Ok(core().scan_missing_loudness(limit).await?.into())
}

/// 通过 Chromaprint + AcoustID 声学指纹识别曲目 MBID（ENR-05）。
pub async fn identify_track_by_fingerprint(
    track_id: i64,
) -> Result<Option<AcoustIdMatchDto>, CoreError> {
    Ok(core()
        .identify_track_by_fingerprint(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

// ---- 本地文件展示与安全删除（Issue #23）----

/// 查询曲目优先级最高的本地文件副本详情（含移动硬盘重定位后的实时绝对路径与可删状态）。
pub async fn track_local_file_info(
    track_id: i64,
) -> Result<Option<LocalTrackFileInfoDto>, CoreError> {
    Ok(core()
        .track_local_file_info(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

/// 安全删除曲目的本地音频文件副本（支持桌面回收站或永久删除；自动释放播放句柄并保护 CUE/共享文件）。
pub async fn delete_local_track_file(
    track_id: i64,
    move_to_trash: bool,
) -> Result<DeleteLocalTrackResultDto, CoreError> {
    Ok(core()
        .delete_local_track_file(lekis_types::TrackId(track_id), move_to_trash)
        .await?
        .into())
}

/// 解析本地音源中指定相对子目录的实时本机绝对路径（空串解析根目录；非本地音源或目录不存在返回 `None`）。
pub async fn source_local_folder_path(
    source_id: i64,
    relative_path: String,
) -> Result<Option<String>, CoreError> {
    Ok(core()
        .source_local_folder_path(lekis_types::SourceId(source_id), relative_path)
        .await?)
}
