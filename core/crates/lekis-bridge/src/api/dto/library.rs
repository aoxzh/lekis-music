//! 资料库、曲目、专辑、艺人、标签、离线缓存与库健康 DTO。

#[allow(unused_imports)]
use super::*;
#[allow(unused_imports)]
use lekis_types as t;
#[allow(unused_imports)]
use lekis_types::{
    LibraryScope, PlaybackState, RepeatMode, ScanPhase, ShuffleMode, SourceKind, SyncState,
    TrackSort,
};
#[allow(unused_imports)]
use std::collections::HashMap;
#[allow(unused_imports)]
use std::path::PathBuf;

// ---------------------------------------------------------------------------
// 资料库
// ---------------------------------------------------------------------------

/// 可以整体播放的浏览上下文（`play_context`）。顺序和对应列表页一致。
#[derive(Debug, Clone)]
pub enum PlayContextDto {
    /// 全部曲目，按某个维度排序（和 `list_tracks` 一致）。
    Library { sort: TrackSortDto },
    /// 一张专辑。
    Album { album_id: i64 },
    /// 一位艺人参与的曲目（和 `artist_tracks` 一致）。
    Artist { artist_id: i64 },
    /// 一个流派（和 `genre_tracks` 一致）。
    Genre { name: String },
    /// 一个歌单（行号含占位条目，和 `playlist_items` 一致）。
    Playlist { playlist_id: i64 },
    /// 收藏列表（和 `loved_tracks` 一致）。
    Loved,
    /// 一个文件夹的直属曲目（和 `folder_tracks` 一致）。
    Folder { source_id: i64, path: String },
    /// 一个文件夹及其全部子文件夹下的递归曲目（Issue #22，和 `folder_subtree_tracks` 一致）。
    FolderSubtree { source_id: i64, path: String },
    SourceLibrary {
        scope: TrackSourceScopeDto,
        sort: TrackSortDto,
    },
}

impl From<PlayContextDto> for lekis_core::TrackContext {
    fn from(c: PlayContextDto) -> Self {
        match c {
            PlayContextDto::Library { sort } => Self::Library(sort.into()),
            PlayContextDto::SourceLibrary { scope, sort } => {
                Self::SourceLibrary(scope.into(), sort.into())
            }
            PlayContextDto::Album { album_id } => Self::Album(t::AlbumId(album_id)),
            PlayContextDto::Artist { artist_id } => Self::Artist(t::ArtistId(artist_id)),
            PlayContextDto::Genre { name } => Self::Genre(name),
            PlayContextDto::Playlist { playlist_id } => Self::Playlist(t::PlaylistId(playlist_id)),
            PlayContextDto::Loved => Self::Loved,
            PlayContextDto::Folder { source_id, path } => Self::Folder {
                source_id: t::SourceId(source_id),
                path,
            },
            PlayContextDto::FolderSubtree { source_id, path } => Self::FolderSubtree {
                source_id: t::SourceId(source_id),
                path,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrackSortDto {
    Title,
    Artist,
    Album,
    RecentlyAdded,
    MostPlayed,
    ReleaseYear,
    FileModified,
}

mirror_enum!(TrackSortDto <=> TrackSort {
    Title,
    Artist,
    Album,
    RecentlyAdded,
    MostPlayed,
    ReleaseYear,
    FileModified
});

/// Which source copies qualify a track for this list.
#[derive(Debug, Clone)]
pub enum TrackSourceScopeDto {
    Local,
    Nas,
    Plugin { plugin_id: String },
}

impl From<TrackSourceScopeDto> for t::TrackSourceScope {
    fn from(scope: TrackSourceScopeDto) -> Self {
        match scope {
            TrackSourceScopeDto::Local => Self::Local,
            TrackSourceScopeDto::Nas => Self::Nas,
            TrackSourceScopeDto::Plugin { plugin_id } => Self::Plugin(plugin_id),
        }
    }
}

#[derive(Debug, Clone)]
pub struct ScopedArtistCreditDto {
    pub artist_id: Option<i64>,
    pub name: String,
    pub role: String,
}

#[derive(Debug, Clone)]
pub struct ScopedTrackMetadataDto {
    pub track_id: i64,
    pub album_id: Option<i64>,
    pub album_artist: Option<String>,
    pub artists: Vec<ScopedArtistCreditDto>,
    pub genres: Vec<String>,
}

impl From<t::ScopedTrackMetadata> for ScopedTrackMetadataDto {
    fn from(row: t::ScopedTrackMetadata) -> Self {
        Self {
            track_id: row.track_id.0,
            album_id: row.album_id.map(|id| id.0),
            album_artist: row.album_artist,
            artists: row
                .artists
                .into_iter()
                .map(|credit| ScopedArtistCreditDto {
                    artist_id: credit.artist_id.map(|id| id.0),
                    name: credit.name,
                    role: credit.role.as_str().to_owned(),
                })
                .collect(),
            genres: row.genres,
        }
    }
}

#[derive(Debug, Clone)]
pub struct TrackRowDto {
    pub id: i64,
    pub title: String,
    pub artist_line: String,
    pub album_title: Option<String>,
    pub duration_ms: u64,
    pub artwork_id: Option<i64>,
    pub quality_badge: Option<String>,
    pub loved: bool,
    /// 是否已存在本地文件副本（来自本机文件夹音源）。
    pub is_local: bool,
}

impl From<t::TrackRow> for TrackRowDto {
    fn from(r: t::TrackRow) -> Self {
        Self {
            id: r.id.0,
            title: r.title,
            artist_line: r.artist_line,
            album_title: r.album_title,
            duration_ms: r.duration_ms,
            artwork_id: r.artwork_id.map(|a| a.0),
            quality_badge: r.quality_badge,
            loved: r.loved,
            is_local: r.is_local,
        }
    }
}

/// 曲目优先级最高的本地文件副本实时信息（Issue #23）。
#[derive(Debug, Clone)]
pub struct LocalTrackFileInfoDto {
    /// 所属本地音源 ID。
    pub source_id: i64,
    /// 源内规范化相对路径。
    pub relative_path: String,
    /// 经移动硬盘重定位与路径校验后的本机绝对路径。
    pub absolute_path: String,
    /// 文件大小（字节）。
    pub size_bytes: u64,
    /// 音质徽章（如 `FLAC 24/96`）。
    pub format: Option<String>,
    /// 文件当前是否存在于磁盘上。
    pub exists_on_disk: bool,
    /// 共享同一底层文件的曲目总数。
    pub shared_track_count: u32,
    /// 是否属于 CUE 整轨分轨文件。
    pub is_cue: bool,
    /// 除当前本地副本之外的其他音源副本数。
    pub other_source_count: u32,
    /// 是否允许安全删除该本地文件副本。
    pub can_delete_file: bool,
    /// 若禁止删除，给出拦截原因。
    pub delete_blocked_reason: Option<String>,
}

impl From<lekis_core::LocalTrackFileInfo> for LocalTrackFileInfoDto {
    fn from(info: lekis_core::LocalTrackFileInfo) -> Self {
        Self {
            source_id: info.source_id.0,
            relative_path: info.relative_path,
            absolute_path: info.absolute_path,
            size_bytes: info.size_bytes,
            format: info.format,
            exists_on_disk: info.exists_on_disk,
            shared_track_count: info.shared_track_count,
            is_cue: info.is_cue,
            other_source_count: info.other_source_count,
            can_delete_file: info.can_delete_file,
            delete_blocked_reason: info.delete_blocked_reason,
        }
    }
}

/// 删除本地曲目文件后的执行摘要（Issue #23）。
#[derive(Debug, Clone)]
pub struct DeleteLocalTrackResultDto {
    /// 已删除（或已确认不存在）的本机绝对路径。
    pub deleted_path: String,
    /// 是否实际移入了系统回收站 / 废纸篓。
    pub trashed: bool,
    /// 该曲目是否因无其他剩余来源而从资料库移除。
    pub track_removed: bool,
    /// 该曲目是否已从播放队列中同步驱逐。
    pub queue_evicted: bool,
}

impl From<lekis_core::DeleteLocalTrackResult> for DeleteLocalTrackResultDto {
    fn from(r: lekis_core::DeleteLocalTrackResult) -> Self {
        Self {
            deleted_path: r.deleted_path,
            trashed: r.trashed,
            track_removed: r.track_removed,
            queue_evicted: r.queue_evicted,
        }
    }
}

/// 月度/小时听歌柱状图的一格（DIS-06）。
#[derive(Debug, Clone, Copy, Default)]
pub struct ListeningBucketDto {
    pub index: u32,
    pub plays: u64,
    pub played_ms: u64,
}

/// 按听歌时长排名的艺人。
#[derive(Debug, Clone, Default)]
pub struct ArtistListeningDto {
    pub artist: String,
    pub plays: u64,
    pub played_ms: u64,
}

/// 按听歌时长排名的专辑。
#[derive(Debug, Clone, Default)]
pub struct AlbumListeningDto {
    pub title: String,
    pub artist: String,
    pub plays: u64,
    pub played_ms: u64,
}

/// 按听歌时长排名的曲目。
#[derive(Debug, Clone)]
pub struct TrackListeningDto {
    pub track: TrackRowDto,
    pub plays: u64,
    pub played_ms: u64,
}

/// 年度/全部时间听歌报告（DIS-06）。
#[derive(Debug, Clone, Default)]
pub struct ListeningSummaryDto {
    pub total_plays: u64,
    pub total_played_ms: u64,
    pub unique_tracks: u64,
    pub unique_artists: u64,
    pub unique_albums: u64,
    pub first_played_at: Option<i64>,
    pub last_played_at: Option<i64>,
    pub available_years: Vec<i32>,
    pub months: Vec<ListeningBucketDto>,
    pub hours: Vec<ListeningBucketDto>,
    pub top_artists: Vec<ArtistListeningDto>,
    pub top_albums: Vec<AlbumListeningDto>,
    pub top_tracks: Vec<TrackListeningDto>,
}

impl From<lekis_core::ListeningSummary> for ListeningSummaryDto {
    fn from(s: lekis_core::ListeningSummary) -> Self {
        Self {
            total_plays: s.total_plays,
            total_played_ms: s.total_played_ms,
            unique_tracks: s.unique_tracks,
            unique_artists: s.unique_artists,
            unique_albums: s.unique_albums,
            first_played_at: s.first_played_at,
            last_played_at: s.last_played_at,
            available_years: s.available_years,
            months: s
                .months
                .into_iter()
                .map(|b| ListeningBucketDto {
                    index: b.index,
                    plays: b.plays,
                    played_ms: b.played_ms,
                })
                .collect(),
            hours: s
                .hours
                .into_iter()
                .map(|b| ListeningBucketDto {
                    index: b.index,
                    plays: b.plays,
                    played_ms: b.played_ms,
                })
                .collect(),
            top_artists: s
                .top_artists
                .into_iter()
                .map(|a| ArtistListeningDto {
                    artist: a.artist,
                    plays: a.plays,
                    played_ms: a.played_ms,
                })
                .collect(),
            top_albums: s
                .top_albums
                .into_iter()
                .map(|a| AlbumListeningDto {
                    title: a.title,
                    artist: a.artist,
                    plays: a.plays,
                    played_ms: a.played_ms,
                })
                .collect(),
            top_tracks: s
                .top_tracks
                .into_iter()
                .map(|t| TrackListeningDto {
                    track: t.track.into(),
                    plays: t.plays,
                    played_ms: t.played_ms,
                })
                .collect(),
        }
    }
}

/// 曲目覆盖层：用户手工改过的元数据（ENR-07）。空字段表示"用文件标签的原值"。
#[derive(Debug, Clone, Default)]
pub struct TrackOverlayDto {
    pub title: Option<String>,
    pub artists: Option<Vec<String>>,
    pub album_title: Option<String>,
    pub year: Option<i32>,
    pub track_no: Option<u32>,
    pub disc_no: Option<u32>,
    pub genres: Option<Vec<String>>,
    /// 覆盖层来源（`manual` / `enrich`）。
    pub source: Option<String>,
}

impl From<TrackOverlayDto> for t::TrackOverlay {
    fn from(o: TrackOverlayDto) -> Self {
        Self {
            title: o.title,
            artists: o.artists,
            album_title: o.album_title,
            year: o.year,
            track_no: o.track_no,
            disc_no: o.disc_no,
            genres: o.genres,
            source: o.source,
        }
    }
}

impl From<t::TrackOverlay> for TrackOverlayDto {
    fn from(o: t::TrackOverlay) -> Self {
        Self {
            title: o.title,
            artists: o.artists,
            album_title: o.album_title,
            year: o.year,
            track_no: o.track_no,
            disc_no: o.disc_no,
            genres: o.genres,
            source: o.source,
        }
    }
}

/// 手工编辑的标签字段（LIB-13）。空字段表示"不覆盖 / 不修改"。
#[derive(Debug, Clone, Default)]
pub struct TrackTagOverridesDto {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub album_artist: Option<String>,
    pub track_no: Option<u32>,
    pub disc_no: Option<u32>,
    pub year: Option<i32>,
    pub genre: Option<String>,
    pub comment: Option<String>,
    pub composer: Option<String>,
    pub lyricist: Option<String>,
    pub musicbrainz_track_id: Option<String>,
    pub musicbrainz_album_id: Option<String>,
}

impl From<TrackTagOverridesDto> for t::TrackTagOverrides {
    fn from(o: TrackTagOverridesDto) -> Self {
        Self {
            title: o.title,
            artist: o.artist,
            album: o.album,
            album_artist: o.album_artist,
            track_no: o.track_no,
            disc_no: o.disc_no,
            year: o.year,
            genre: o.genre,
            comment: o.comment,
            composer: o.composer,
            lyricist: o.lyricist,
            musicbrainz_track_id: o.musicbrainz_track_id,
            musicbrainz_album_id: o.musicbrainz_album_id,
        }
    }
}

impl From<t::TrackTagOverrides> for TrackTagOverridesDto {
    fn from(o: t::TrackTagOverrides) -> Self {
        Self {
            title: o.title,
            artist: o.artist,
            album: o.album,
            album_artist: o.album_artist,
            track_no: o.track_no,
            disc_no: o.disc_no,
            year: o.year,
            genre: o.genre,
            comment: o.comment,
            composer: o.composer,
            lyricist: o.lyricist,
            musicbrainz_track_id: o.musicbrainz_track_id,
            musicbrainz_album_id: o.musicbrainz_album_id,
        }
    }
}

/// 一次标签写回 / 恢复的结果。
#[derive(Debug, Clone)]
pub struct TagWriteResultDto {
    pub track_id: i64,
    pub file_path: String,
    pub backup_path: String,
    pub fields: Vec<String>,
}

impl From<lekis_library::TagWriteResult> for TagWriteResultDto {
    fn from(r: lekis_library::TagWriteResult) -> Self {
        Self {
            track_id: r.track_id.0,
            file_path: r.file_path,
            backup_path: r.backup_path,
            fields: r.fields,
        }
    }
}

/// 批量写回的一项结果。
#[derive(Debug, Clone)]
pub struct BatchTagWriteItemDto {
    pub track_id: i64,
    pub result: Option<TagWriteResultDto>,
    pub error_kind: Option<crate::api::error::ErrorKind>,
    pub error: Option<String>,
}

impl From<lekis_library::BatchTagWriteItem> for BatchTagWriteItemDto {
    fn from(item: lekis_library::BatchTagWriteItem) -> Self {
        Self {
            track_id: item.track_id.0,
            result: item.result.map(Into::into),
            error_kind: item.error_code.map(Into::into),
            error: item.error,
        }
    }
}

#[derive(Debug, Clone)]
pub struct TrackDto {
    pub id: i64,
    pub uid: String,
    pub title: String,
    pub artists: Vec<String>,
    pub album_id: Option<i64>,
    pub album_title: Option<String>,
    pub track_no: Option<u32>,
    pub disc_no: Option<u32>,
    pub year: Option<i32>,
    pub duration_ms: u64,
    pub genres: Vec<String>,
    pub quality_badge: Option<String>,
    pub artwork_id: Option<i64>,
    /// 曲目上手工改过的元数据（没有就是 `None`）。
    pub overlay: Option<TrackOverlayDto>,
    /// 是否收藏。
    pub loved: bool,
    /// 评分 1~5（没评过为 `None`）。
    pub rating: Option<i64>,
    /// 播放次数。
    pub play_count: i64,
    /// 是否已存在本地文件副本（来自本机文件夹音源）。
    pub is_local: bool,
}

impl From<(t::Track, lekis_core::TrackUserState)> for TrackDto {
    fn from((tr, state): (t::Track, lekis_core::TrackUserState)) -> Self {
        let mut dto = Self::from(tr);
        dto.loved = state.loved;
        dto.rating = state.rating;
        dto.play_count = state.play_count;
        dto
    }
}

impl From<t::Track> for TrackDto {
    fn from(tr: t::Track) -> Self {
        Self {
            id: tr.id.0,
            uid: tr.uid.0,
            title: tr.title,
            artists: tr.artists.into_iter().map(|a| a.name).collect(),
            album_id: tr.album_id.map(|a| a.0),
            album_title: tr.album_title,
            track_no: tr.track_no,
            disc_no: tr.disc_no,
            year: tr.year,
            duration_ms: tr.duration_ms,
            genres: tr.genres,
            quality_badge: tr.audio.as_ref().map(t::AudioProps::quality_badge),
            artwork_id: tr.artwork_id.map(|a| a.0),
            overlay: tr.overlay.map(Into::into),
            loved: false,
            rating: None,
            play_count: 0,
            is_local: tr.is_local,
        }
    }
}

/// 离线下载状态（OFF-01/02）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OfflineStateDto {
    Queued,
    Downloading,
    Ready,
    Failed,
}

mirror_enum!(OfflineStateDto <=> t::OfflineState { Queued, Downloading, Ready, Failed });

/// 一条离线下载记录。
#[derive(Debug, Clone)]
pub struct OfflineDownloadDto {
    /// 曲目。
    pub track_id: i64,
    /// 下载时使用的音源。
    pub source_id: i64,
    /// 缓存文件的本机绝对路径。
    pub cache_path: String,
    /// 已写字节数。
    pub bytes: u64,
    /// 源文件总字节数（未知时为 0）。
    pub total_bytes: u64,
    /// 状态。
    pub state: OfflineStateDto,
    /// 最近一次失败 / 取消原因（给开发者看）。
    pub error: Option<String>,
    /// 创建时间（Unix 毫秒）。
    pub created_at: i64,
    /// 最后更新时间（Unix 毫秒）。
    pub updated_at: i64,
}

impl From<lekis_library::OfflineDownload> for OfflineDownloadDto {
    fn from(d: lekis_library::OfflineDownload) -> Self {
        Self {
            track_id: d.track_id.0,
            source_id: d.source_id.0,
            cache_path: d.cache_path,
            bytes: d.bytes,
            total_bytes: d.total_bytes,
            state: d.state.into(),
            error: d.error,
            created_at: d.created_at,
            updated_at: d.updated_at,
        }
    }
}

/// 离线下载汇总。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct OfflineStatsDto {
    /// 已下载曲目数。
    pub count: u64,
    /// 缓存总字节数。
    pub bytes: u64,
}

impl From<lekis_library::OfflineStats> for OfflineStatsDto {
    fn from(s: lekis_library::OfflineStats) -> Self {
        Self {
            count: s.count,
            bytes: s.bytes,
        }
    }
}

/// 专辑（LIB-06）。
#[derive(Debug, Clone)]
pub struct AlbumDto {
    pub id: i64,
    pub title: String,
    pub artist_line: String,
    pub year: Option<i32>,
    pub track_count: u32,
    pub artwork_id: Option<i64>,
    pub mbid_release: Option<String>,
    /// 生效封面的哈希（专辑自己没有时取第一首有封面的曲目），直接传给 `artwork_path`。
    pub artwork_hash: Option<String>,
}

impl From<t::Album> for AlbumDto {
    fn from(a: t::Album) -> Self {
        Self {
            id: a.id.0,
            title: a.title,
            artist_line: a.artist_line,
            year: a.year,
            track_count: a.track_count,
            artwork_id: a.artwork_id.map(|x| x.0),
            mbid_release: a.mbid_release,
            artwork_hash: a.artwork_hash,
        }
    }
}

/// 艺人（LIB-06）。
#[derive(Debug, Clone)]
pub struct ArtistDto {
    pub id: i64,
    pub name: String,
    pub sort_name: Option<String>,
    pub aliases: Vec<String>,
    pub artwork_id: Option<i64>,
    pub mbid: Option<String>,
}

impl From<t::Artist> for ArtistDto {
    fn from(a: t::Artist) -> Self {
        Self {
            id: a.id.0,
            name: a.name,
            sort_name: a.sort_name,
            aliases: a.aliases,
            artwork_id: a.artwork_id.map(|x| x.0),
            mbid: a.mbid,
        }
    }
}

/// 流派及其曲目数（LIB-06）。
#[derive(Debug, Clone)]
pub struct GenreCountDto {
    pub name: String,
    pub track_count: u32,
}

impl From<t::GenreCount> for GenreCountDto {
    fn from(g: t::GenreCount) -> Self {
        Self {
            name: g.name,
            track_count: g.track_count,
        }
    }
}

#[derive(Debug, Clone)]
pub struct SearchResultsDto {
    pub tracks: Vec<TrackRowDto>,
    pub albums: Vec<AlbumDto>,
    pub artists: Vec<ArtistDto>,
}

impl From<t::SearchResults> for SearchResultsDto {
    fn from(r: t::SearchResults) -> Self {
        Self {
            tracks: r.tracks.into_iter().map(Into::into).collect(),
            albums: r.albums.into_iter().map(Into::into).collect(),
            artists: r.artists.into_iter().map(Into::into).collect(),
        }
    }
}

// ---------------------------------------------------------------------------
// 重复检测与库健康（LIB-10 / LIB-11）
// ---------------------------------------------------------------------------

/// 重复组里的一个文件版本。
#[derive(Debug, Clone)]
pub struct DuplicateTrackDto {
    /// 曲目 ID（同一组的多个文件可能属于同一首曲目）。
    pub track_id: i64,
    /// 音源。
    pub source_id: Option<i64>,
    /// 标题。
    pub title: String,
    /// 艺人署名。
    pub artist_line: String,
    /// 专辑。
    pub album_title: Option<String>,
    /// 专辑 ID。
    pub album_id: Option<i64>,
    /// 文件路径。
    pub path: String,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// 文件大小（字节）。
    pub size_bytes: u64,
    /// 音质标签（如 `FLAC 24/96`）。
    pub format: Option<String>,
    /// 编码名。
    pub codec: Option<String>,
    /// 平均码率（kbps）。
    pub bitrate_kbps: Option<u32>,
    /// 位深。
    pub bit_depth: Option<u8>,
    /// 采样率（Hz）。
    pub sample_rate: Option<u32>,
    /// 资料库音质分。
    pub quality_score: i64,
    /// 是否建议保留。每组恰好一个。
    pub suggested_keep: bool,
}

impl From<lekis_library::DuplicateTrack> for DuplicateTrackDto {
    fn from(t: lekis_library::DuplicateTrack) -> Self {
        Self {
            track_id: t.track_id.0,
            source_id: t.source_id.map(|s| s.0),
            title: t.title,
            artist_line: t.artist_line,
            album_title: t.album_title,
            album_id: t.album_id.map(|a| a.0),
            path: t.path,
            duration_ms: t.duration_ms,
            size_bytes: t.size_bytes,
            format: t.format,
            codec: t.codec,
            bitrate_kbps: t.bitrate_kbps,
            bit_depth: t.bit_depth,
            sample_rate: t.sample_rate,
            quality_score: t.quality_score,
            suggested_keep: t.suggested_keep,
        }
    }
}

/// 一组重复曲目。
#[derive(Debug, Clone)]
pub struct DuplicateGroupDto {
    /// 分组用的规范化键（不展示）。
    pub key: String,
    /// 代表标题。
    pub title: String,
    /// 代表艺人。
    pub artist_line: String,
    /// 代表专辑。
    pub album_title: Option<String>,
    /// 代表专辑 ID。
    pub album_id: Option<i64>,
    /// 组内一致的 MusicBrainz Recording ID。
    pub mbid_recording: Option<String>,
    /// 建议保留的曲目。
    pub keep_track_id: i64,
    /// 所有版本，按推荐顺序排列。
    pub tracks: Vec<DuplicateTrackDto>,
}

impl From<lekis_library::DuplicateGroup> for DuplicateGroupDto {
    fn from(g: lekis_library::DuplicateGroup) -> Self {
        Self {
            key: g.key,
            title: g.title,
            artist_line: g.artist_line,
            album_title: g.album_title,
            album_id: g.album_id.map(|a| a.0),
            mbid_recording: g.mbid_recording,
            keep_track_id: g.keep_track_id.0,
            tracks: g.tracks.into_iter().map(Into::into).collect(),
        }
    }
}

/// 健康问题类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HealthIssueKindDto {
    /// 缺封面。
    MissingCover,
    /// 缺歌词。
    MissingLyrics,
    /// 缺标题 / 艺人。
    MissingTags,
    /// 疑似假无损。
    FakeLossless,
    /// 损坏 / 不可读文件。
    Unreadable,
}

mirror_enum!(HealthIssueKindDto <=> lekis_core::HealthIssueKind {
    MissingCover, MissingLyrics, MissingTags, FakeLossless, Unreadable
});

/// 库健康汇总。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct LibraryHealthSummaryDto {
    /// 曲目总数。
    pub total_tracks: u64,
    /// 重复组数量。
    pub duplicate_groups: u64,
    /// 缺封面。
    pub missing_cover: u64,
    /// 缺歌词。
    pub missing_lyrics: u64,
    /// 缺标题 / 艺人。
    pub missing_tags: u64,
    /// 疑似假无损。
    pub fake_lossless: u64,
    /// 损坏 / 不可读文件。
    pub unreadable_files: u64,
}

impl From<lekis_core::LibraryHealthSummary> for LibraryHealthSummaryDto {
    fn from(s: lekis_core::LibraryHealthSummary) -> Self {
        Self {
            total_tracks: s.total_tracks,
            duplicate_groups: s.duplicate_groups,
            missing_cover: s.missing_cover,
            missing_lyrics: s.missing_lyrics,
            missing_tags: s.missing_tags,
            fake_lossless: s.fake_lossless,
            unreadable_files: s.unreadable_files,
        }
    }
}

/// 健康报告的一条。
#[derive(Debug, Clone)]
pub struct LibraryHealthEntryDto {
    /// 问题类型。
    pub kind: HealthIssueKindDto,
    /// 曲目。
    pub track_id: i64,
    /// 标题。
    pub title: String,
    /// 艺人。
    pub artist_line: String,
    /// 专辑。
    pub album_title: Option<String>,
    /// 专辑 ID。
    pub album_id: Option<i64>,
    /// 音源。
    pub source_id: Option<i64>,
    /// 文件路径。
    pub path: String,
    /// 音质标签。
    pub format: Option<String>,
    /// 编码名。
    pub codec: Option<String>,
    /// 平均码率（kbps）。
    pub bitrate_kbps: Option<u32>,
    /// 位深。
    pub bit_depth: Option<u8>,
    /// 采样率（Hz）。
    pub sample_rate: Option<u32>,
    /// 文件大小（字节）。
    pub size_bytes: u64,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// 额外说明（不可读文件的原因）。
    pub detail: Option<String>,
}

impl From<lekis_library::LibraryHealthEntry> for LibraryHealthEntryDto {
    fn from(e: lekis_library::LibraryHealthEntry) -> Self {
        Self {
            kind: e.kind.into(),
            track_id: e.track_id.0,
            title: e.title,
            artist_line: e.artist_line,
            album_title: e.album_title,
            album_id: e.album_id.map(|a| a.0),
            source_id: e.source_id.map(|s| s.0),
            path: e.path,
            format: e.format,
            codec: e.codec,
            bitrate_kbps: e.bitrate_kbps,
            bit_depth: e.bit_depth,
            sample_rate: e.sample_rate,
            size_bytes: e.size_bytes,
            duration_ms: e.duration_ms,
            detail: e.detail,
        }
    }
}

/// 一次健康扫描的结果。
#[derive(Debug, Clone, Default)]
pub struct LibraryHealthScanReportDto {
    /// 扫描的音源数。
    pub sources: u32,
    /// 检查的文件数。
    pub files_checked: u64,
    /// 不可读文件数（包括之前已标记的）。
    pub unreadable: u64,
    /// 恢复正常的文件数。
    pub cleared: u64,
    /// 打不开的音源数。
    pub failed_sources: u32,
    /// 音源级错误。
    pub errors: Vec<String>,
}

impl From<lekis_core::HealthScanReport> for LibraryHealthScanReportDto {
    fn from(r: lekis_core::HealthScanReport) -> Self {
        Self {
            sources: r.sources,
            files_checked: r.files_checked,
            unreadable: r.unreadable,
            cleared: r.cleared,
            failed_sources: r.failed_sources,
            errors: r.errors,
        }
    }
}

/// 字母 / 拼音快速索引条的一项（UIX-05）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LetterOffsetDto {
    pub letter: String,
    pub offset: u32,
}

impl From<lekis_core::LetterOffset> for LetterOffsetDto {
    fn from(l: lekis_core::LetterOffset) -> Self {
        Self {
            letter: l.letter,
            offset: l.offset,
        }
    }
}

/// 作曲家浏览条目（LIB-02 / LIB-06）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ComposerCountDto {
    pub name: String,
    pub track_count: u32,
}

impl From<lekis_core::ComposerCount> for ComposerCountDto {
    fn from(c: lekis_core::ComposerCount) -> Self {
        Self {
            name: c.name,
            track_count: c.track_count,
        }
    }
}

/// 年代浏览条目（LIB-06）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecadeCountDto {
    pub decade: i32,
    pub track_count: u32,
}

impl From<lekis_core::DecadeCount> for DecadeCountDto {
    fn from(d: lekis_core::DecadeCount) -> Self {
        Self {
            decade: d.decade,
            track_count: d.track_count,
        }
    }
}

/// 完整资料库备份恢复报告（SET-02）。
#[derive(Debug, Clone, Default)]
pub struct BackupRestoreReportDto {
    pub settings_restored: u32,
    pub user_states_restored: u32,
    pub folders_restored: u32,
    pub playlists_restored: u32,
    pub playlist_items_restored: u32,
    pub overlays_restored: u32,
}

impl From<lekis_core::BackupRestoreReport> for BackupRestoreReportDto {
    fn from(r: lekis_core::BackupRestoreReport) -> Self {
        Self {
            settings_restored: r.settings_restored,
            user_states_restored: r.user_states_restored,
            folders_restored: r.folders_restored,
            playlists_restored: r.playlists_restored,
            playlist_items_restored: r.playlist_items_restored,
            overlays_restored: r.overlays_restored,
        }
    }
}

/// EBU R128 响度扫描报告（PLY-03）。
#[derive(Debug, Clone, Default)]
pub struct LoudnessScanReportDto {
    pub scanned: u32,
    pub updated: u32,
    pub failed: u32,
}

impl From<lekis_core::LoudnessScanReport> for LoudnessScanReportDto {
    fn from(r: lekis_core::LoudnessScanReport) -> Self {
        Self {
            scanned: r.scanned,
            updated: r.updated,
            failed: r.failed,
        }
    }
}

/// AcoustID 声学指纹识别结果（ENR-05）。
#[derive(Debug, Clone)]
pub struct AcoustIdMatchDto {
    pub score: f32,
    pub recording_mbid: String,
    pub title: Option<String>,
    pub artists: Vec<String>,
    pub duration_secs: Option<u32>,
}

impl From<lekis_core::AcoustIdMatch> for AcoustIdMatchDto {
    fn from(m: lekis_core::AcoustIdMatch) -> Self {
        Self {
            score: m.score,
            recording_mbid: m.recording_mbid,
            title: m.title,
            artists: m.artists,
            duration_secs: m.duration_secs,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::error::ErrorKind;

    #[test]
    fn play_context_and_source_scope_convert_all_variants() {
        let contexts = [
            PlayContextDto::Library {
                sort: TrackSortDto::Title,
            },
            PlayContextDto::SourceLibrary {
                scope: TrackSourceScopeDto::Local,
                sort: TrackSortDto::MostPlayed,
            },
            PlayContextDto::SourceLibrary {
                scope: TrackSourceScopeDto::Nas,
                sort: TrackSortDto::RecentlyAdded,
            },
            PlayContextDto::SourceLibrary {
                scope: TrackSourceScopeDto::Plugin {
                    plugin_id: "org.example.src".into(),
                },
                sort: TrackSortDto::Artist,
            },
            PlayContextDto::Album { album_id: 10 },
            PlayContextDto::Artist { artist_id: 20 },
            PlayContextDto::Genre {
                name: "Jazz".into(),
            },
            PlayContextDto::Playlist { playlist_id: 30 },
            PlayContextDto::Loved,
            PlayContextDto::Folder {
                source_id: 5,
                path: "rock/2020".into(),
            },
        ];
        for ctx in contexts {
            let dom: lekis_core::TrackContext = ctx.into();
            match dom {
                lekis_core::TrackContext::SourceLibrary(t::TrackSourceScope::Plugin(id), _) => {
                    assert_eq!(id, "org.example.src");
                }
                lekis_core::TrackContext::Folder { source_id, path } => {
                    assert_eq!(source_id, t::SourceId(5));
                    assert_eq!(path, "rock/2020");
                }
                _ => {}
            }
        }
    }

    #[test]
    fn track_overlay_tag_overrides_and_user_state_dtos_convert() {
        let overlay = TrackOverlayDto {
            title: Some("Custom".into()),
            artists: Some(vec!["A".into(), "B".into()]),
            album_title: Some("Alb".into()),
            year: Some(2024),
            track_no: Some(3),
            disc_no: Some(1),
            genres: Some(vec!["Ambient".into()]),
            source: Some("manual".into()),
        };
        let dom_ov: t::TrackOverlay = overlay.into();
        let back_ov = TrackOverlayDto::from(dom_ov);
        assert_eq!(back_ov.title.as_deref(), Some("Custom"));
        assert_eq!(back_ov.year, Some(2024));

        let tags = TrackTagOverridesDto {
            title: Some("T".into()),
            artist: Some("Ar".into()),
            album: Some("Al".into()),
            composer: Some("Comp".into()),
            ..Default::default()
        };
        let dom_tags: t::TrackTagOverrides = tags.into();
        let back_tags = TrackTagOverridesDto::from(dom_tags);
        assert_eq!(back_tags.composer.as_deref(), Some("Comp"));

        let track = t::Track {
            id: t::TrackId(7),
            uid: t::TrackUid("uid-7".into()),
            title: "Song".into(),
            sort_title: None,
            artists: vec![t::ArtistCredit {
                artist_id: Some(t::ArtistId(1)),
                name: "Singer".into(),
                role: t::ArtistRole::Main,
            }],
            album_id: Some(t::AlbumId(2)),
            album_title: Some("Album".into()),
            track_no: Some(1),
            disc_no: Some(1),
            year: Some(2025),
            duration_ms: 180_000,
            genres: vec!["Pop".into()],
            mbid_recording: None,
            audio: None,
            replaygain: t::ReplayGain::default(),
            artwork_id: Some(t::ArtworkId(9)),
            overlay: None,
            is_local: true,
        };
        let state = lekis_core::TrackUserState {
            loved: true,
            rating: Some(5),
            play_count: 12,
            updated_hlc: None,
        };
        let dto = TrackDto::from((track, state));
        assert_eq!(dto.id, 7);
        assert!(dto.loved);
        assert_eq!(dto.rating, Some(5));
        assert_eq!(dto.play_count, 12);

        let batch = BatchTagWriteItemDto::from(lekis_library::BatchTagWriteItem {
            track_id: t::TrackId(7),
            result: None,
            error_code: Some(t::ErrorCode::PermissionDenied),
            error: Some("read-only".into()),
        });
        assert_eq!(batch.error_kind, Some(ErrorKind::PermissionDenied));

        let local_info = LocalTrackFileInfoDto::from(lekis_core::LocalTrackFileInfo {
            source_id: t::SourceId(3),
            relative_path: "Artist/Album/01.flac".into(),
            absolute_path: "/music/Artist/Album/01.flac".into(),
            size_bytes: 123_456,
            format: Some("FLAC 24/96".into()),
            exists_on_disk: true,
            shared_track_count: 1,
            is_cue: false,
            other_source_count: 1,
            can_delete_file: true,
            delete_blocked_reason: None,
        });
        assert_eq!(local_info.source_id, 3);
        assert!(local_info.can_delete_file);

        let del_res = DeleteLocalTrackResultDto::from(lekis_core::DeleteLocalTrackResult {
            deleted_path: "/music/Artist/Album/01.flac".into(),
            trashed: true,
            track_removed: false,
            queue_evicted: false,
        });
        assert!(del_res.trashed);

        let ctx: lekis_core::TrackContext = PlayContextDto::FolderSubtree {
            source_id: 42,
            path: "Classical/Bach".into(),
        }
        .into();
        match ctx {
            lekis_core::TrackContext::FolderSubtree { source_id, path } => {
                assert_eq!(source_id, t::SourceId(42));
                assert_eq!(path, "Classical/Bach");
            }
            other => panic!("unexpected context: {other:?}"),
        }
    }
}
