//! 元数据补全、歌词、封面与在线专辑检索桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

// ---- 元数据补全（ENR-01/03/06/07）----

/// 给一首歌跑补全流水线（封面 + 歌词）。
pub async fn enrich_track(track_id: i64) -> Result<EnrichReportDto, CoreError> {
    Ok(core()
        .enrich_track(lekis_types::TrackId(track_id))
        .await?
        .into())
}

/// 批量补全。`track_ids` 为空时补全所有缺封面/歌词的曲目。
pub async fn enrich_tracks(track_ids: Vec<i64>) -> Result<EnrichReportDto, CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().library().enrich_tracks(ids).await?.into())
}

/// 待确认队列里的候选（ENR-06）。
pub async fn pending_candidates(limit: u32) -> Result<Vec<EnrichCandidateDto>, CoreError> {
    Ok(core()
        .pending_candidates(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 待确认队列长度。
pub async fn pending_candidate_count() -> Result<u64, CoreError> {
    Ok(core().library().pending_candidate_count().await?)
}

/// 接受一条候选并应用。
pub async fn accept_candidate(candidate_id: i64) -> Result<(), CoreError> {
    Ok(core().library().accept_candidate(candidate_id).await?)
}

/// 拒绝一条候选。
pub async fn reject_candidate(candidate_id: i64) -> Result<(), CoreError> {
    Ok(core().library().reject_candidate(candidate_id).await?)
}

/// 接受队列里的全部候选，返回应用条数。
pub async fn accept_all_candidates() -> Result<u64, CoreError> {
    Ok(core().library().accept_all_candidates().await?)
}

// ---- 歌词 / 封面 ----

/// 取当前生效的歌词。
pub async fn lyrics(track_id: i64) -> Result<Option<LyricsDto>, CoreError> {
    Ok(core()
        .lyrics(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

/// 强制重试在线歌词查找，保留当前歌词版本。
pub async fn retry_lyrics(track_id: i64) -> Result<Option<LyricsDto>, CoreError> {
    Ok(core()
        .retry_lyrics(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

/// 选择属于此曲目的已存储歌词版本。
pub async fn activate_lyrics(track_id: i64, lyrics_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .activate_lyrics(lekis_types::TrackId(track_id), lyrics_id)
        .await?)
}

/// 取一首歌的全部歌词版本（按来源优先级排序）。
pub async fn lyrics_versions(track_id: i64) -> Result<Vec<LyricsRowDto>, CoreError> {
    Ok(core()
        .lyrics_versions(lekis_types::TrackId(track_id))
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 手工写一份歌词（ENR-07），返回这条歌词的 ID。
pub async fn set_lyrics(track_id: i64, lyrics: LyricsDto) -> Result<i64, CoreError> {
    Ok(core()
        .set_lyrics(lekis_types::TrackId(track_id), lyrics.into())
        .await?)
}

/// 调整歌词整体偏移（毫秒）。正数 = 歌词提前出现（与 LRC `[offset:]` 相同）。
pub async fn set_lyrics_offset(track_id: i64, offset_ms: i32) -> Result<(), CoreError> {
    Ok(core()
        .set_lyrics_offset(lekis_types::TrackId(track_id), offset_ms)
        .await?)
}

/// 取曲目封面（曲目没有时回落到专辑封面）。
pub async fn artwork(track_id: i64) -> Result<Option<ArtworkDto>, CoreError> {
    Ok(core()
        .artwork(lekis_types::TrackId(track_id))
        .await?
        .map(Into::into))
}

/// 封面图片的本机绝对路径：不小于 `width` 的最近一档（128 / 256 / 512 / 1024），
/// 缺这一档时从已有的最大一份就地生成。文件不存在时 UI 显示占位图。
#[frb(sync)]
pub fn artwork_path(hash: String, width: u32) -> String {
    core().library().artwork_path(hash, width)
}

/// 手动指定曲目封面。
pub async fn set_track_artwork(track_id: i64, artwork_id: Option<i64>) -> Result<(), CoreError> {
    Ok(core()
        .set_track_artwork(
            lekis_types::TrackId(track_id),
            artwork_id.map(lekis_types::ArtworkId),
        )
        .await?)
}

/// 用用户选的图片（原始字节）当封面：给了 `album_id` 换专辑封面，
/// `track_ids` 里的曲目钉上这张图。返回换之前的状态（交给 [`restore_artwork`] 撤销）。
pub async fn set_artwork_from_image(
    image: Vec<u8>,
    track_ids: Vec<i64>,
    album_id: Option<i64>,
) -> Result<ArtworkChangeDto, CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core()
        .set_artwork_from_image(image, ids, album_id.map(lekis_types::AlbumId))
        .await?
        .into())
}

/// 把用户选的图片存进封面缓存，返回封面 ID（再交给 `set_playlist_artwork` 之类）。
pub async fn import_artwork(image: Vec<u8>) -> Result<i64, CoreError> {
    Ok(core().library().import_artwork(image).await?.0)
}

/// 撤销一次换封面。
pub async fn restore_artwork(change: ArtworkChangeDto) -> Result<(), CoreError> {
    Ok(core().library().restore_artwork(change.into()).await?)
}

/// A transient Spotify catalogue album, shown with Spotify attribution.
pub struct SpotifyAlbumDto {
    pub id: String,
    pub title: String,
    pub artists: Vec<String>,
    pub release_date: Option<String>,
    pub image_url: Option<String>,
    pub spotify_url: String,
}

/// Search Spotify using the token in the platform credential store.
pub async fn search_spotify_albums(
    album: String,
    artist: String,
    market: String,
) -> Result<Vec<SpotifyAlbumDto>, CoreError> {
    Ok(core()
        .search_spotify_albums(album, artist, market)
        .await?
        .into_iter()
        .map(|a| SpotifyAlbumDto {
            id: a.id,
            title: a.title,
            artists: a.artists,
            release_date: a.release_date,
            image_url: a.image_url,
            spotify_url: a.spotify_url,
        })
        .collect())
}

/// Search with an ephemeral token, for platforms without encrypted credential storage.
pub async fn search_spotify_albums_session(
    album: String,
    artist: String,
    market: String,
    token: String,
) -> Result<Vec<SpotifyAlbumDto>, CoreError> {
    let rows = lekis_core::search_spotify_albums_with_token(token, album, artist, market).await?;
    Ok(rows
        .into_iter()
        .map(|a| SpotifyAlbumDto {
            id: a.id,
            title: a.title,
            artists: a.artists,
            release_date: a.release_date,
            image_url: a.image_url,
            spotify_url: a.spotify_url,
        })
        .collect())
}

/// Search Apple Music using a stored developer token.
pub async fn search_apple_albums(
    album: String,
    artist: String,
    market: String,
) -> Result<Vec<SpotifyAlbumDto>, CoreError> {
    Ok(core()
        .search_apple_albums(album, artist, market)
        .await?
        .into_iter()
        .map(|a| SpotifyAlbumDto {
            id: a.id,
            title: a.title,
            artists: vec![a.artist],
            release_date: a.release_date,
            image_url: a.image_url,
            spotify_url: a.external_url,
        })
        .collect())
}
/// Search Apple Music with a session-only developer token.
pub async fn search_apple_albums_session(
    album: String,
    artist: String,
    market: String,
    token: String,
) -> Result<Vec<SpotifyAlbumDto>, CoreError> {
    Ok(
        lekis_core::search_apple_albums_with_token(token, album, artist, market)
            .await?
            .into_iter()
            .map(|a| SpotifyAlbumDto {
                id: a.id,
                title: a.title,
                artists: vec![a.artist],
                release_date: a.release_date,
                image_url: a.image_url,
                spotify_url: a.external_url,
            })
            .collect(),
    )
}
