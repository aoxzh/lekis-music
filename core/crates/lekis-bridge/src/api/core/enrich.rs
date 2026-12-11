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

/// 批量补全（核心 4 路并发 + 专辑优先去重 + 实时推送 `EnrichProgress`）。
pub async fn enrich_tracks(track_ids: Vec<i64>) -> Result<EnrichReportDto, CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().library().enrich_tracks(ids).await?.into())
}

/// 取消正在进行的批量元数据补全。
#[frb(sync)]
pub fn cancel_enrich_batch() {
    core().cancel_enrich_batch();
}

/// 元数据提供方状态（内置免 Key / 需 Key / 用户自定义 HTTP API）。
pub struct EnrichProviderInfoDto {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub enabled: bool,
    pub priority: u32,
    pub requires_key: bool,
    pub optional_key: bool,
    pub has_key: bool,
    pub circuit_open: bool,
    pub is_custom: bool,
    pub description: String,
}

impl From<lekis_core::EnrichProviderInfo> for EnrichProviderInfoDto {
    fn from(v: lekis_core::EnrichProviderInfo) -> Self {
        Self {
            id: v.id,
            name: v.name,
            kind: v.kind,
            enabled: v.enabled,
            priority: v.priority,
            requires_key: v.requires_key,
            optional_key: v.optional_key,
            has_key: v.has_key,
            circuit_open: v.circuit_open,
            is_custom: v.is_custom,
            description: v.description,
        }
    }
}

/// 元数据提供方连通性与匹配测试结果。
pub struct EnrichProviderTestResultDto {
    pub provider_id: String,
    pub kind: String,
    pub ok: bool,
    pub elapsed_ms: u64,
    pub match_count: u32,
    pub preview: Option<String>,
    pub error: Option<String>,
}

impl From<lekis_core::EnrichProviderTestResult> for EnrichProviderTestResultDto {
    fn from(v: lekis_core::EnrichProviderTestResult) -> Self {
        Self {
            provider_id: v.provider_id,
            kind: v.kind,
            ok: v.ok,
            elapsed_ms: v.elapsed_ms,
            match_count: v.match_count,
            preview: v.preview,
            error: v.error,
        }
    }
}

/// 用户自定义 HTTP API 元数据提供方配置（不含明文密钥）。
pub struct CustomEnrichApiDto {
    pub id: String,
    pub name: String,
    /// `"artwork"` 或 `"lyrics"`。
    pub kind: String,
    pub enabled: bool,
    /// `"GET"` 或 `"POST"`。
    pub method: String,
    pub url_template: String,
    pub body_template: Option<String>,
    /// `"none"` / `"bearer"` / `"header"` / `"query"`。
    pub auth_mode: String,
    pub auth_param_name: Option<String>,
    /// 额外请求头（`"Key: Value"` 列表或空）。
    pub extra_headers: Vec<(String, String)>,
    /// `"json_path"` / `"direct_image"` / `"plain_text"`。
    pub response_mode: String,
    pub response_path: Option<String>,
    pub confidence: f32,
}

impl From<lekis_core::CustomEnrichApiConfig> for CustomEnrichApiDto {
    fn from(v: lekis_core::CustomEnrichApiConfig) -> Self {
        Self {
            id: v.id,
            name: v.name,
            kind: v.kind.as_str().to_string(),
            enabled: v.enabled,
            method: v.method,
            url_template: v.url_template,
            body_template: v.body_template,
            auth_mode: match v.auth_mode {
                lekis_core::CustomApiAuthMode::None => "none",
                lekis_core::CustomApiAuthMode::Bearer => "bearer",
                lekis_core::CustomApiAuthMode::Header => "header",
                lekis_core::CustomApiAuthMode::Query => "query",
            }
            .to_string(),
            auth_param_name: v.auth_param_name,
            extra_headers: v.extra_headers.into_iter().collect(),
            response_mode: match v.response_mode {
                lekis_core::CustomApiResponseMode::JsonPath => "json_path",
                lekis_core::CustomApiResponseMode::DirectImage => "direct_image",
                lekis_core::CustomApiResponseMode::PlainText => "plain_text",
            }
            .to_string(),
            response_path: v.response_path,
            confidence: v.confidence,
        }
    }
}

impl TryFrom<CustomEnrichApiDto> for lekis_core::CustomEnrichApiConfig {
    type Error = CoreError;

    fn try_from(v: CustomEnrichApiDto) -> Result<Self, Self::Error> {
        let kind = match v.kind.trim().to_ascii_lowercase().as_str() {
            "artwork" => lekis_core::CustomApiKind::Artwork,
            "lyrics" => lekis_core::CustomApiKind::Lyrics,
            _ => {
                return Err(lekis_types::LekisError::invalid(
                    "自定义源类型必须是 artwork 或 lyrics",
                )
                .into());
            }
        };
        let auth_mode = match v.auth_mode.trim().to_ascii_lowercase().as_str() {
            "bearer" => lekis_core::CustomApiAuthMode::Bearer,
            "header" => lekis_core::CustomApiAuthMode::Header,
            "query" => lekis_core::CustomApiAuthMode::Query,
            _ => lekis_core::CustomApiAuthMode::None,
        };
        let response_mode = match v.response_mode.trim().to_ascii_lowercase().as_str() {
            "direct_image" => lekis_core::CustomApiResponseMode::DirectImage,
            "plain_text" => lekis_core::CustomApiResponseMode::PlainText,
            _ => lekis_core::CustomApiResponseMode::JsonPath,
        };
        Ok(Self {
            id: v.id,
            name: v.name,
            kind,
            enabled: v.enabled,
            method: v.method,
            url_template: v.url_template,
            body_template: v.body_template,
            auth_mode,
            auth_param_name: v.auth_param_name,
            extra_headers: v.extra_headers.into_iter().collect(),
            response_mode,
            response_path: v.response_path,
            confidence: v.confidence,
        })
    }
}

/// 列出全部内置 + 自定义元数据提供方状态。
pub async fn enrich_providers_status() -> Result<Vec<EnrichProviderInfoDto>, CoreError> {
    Ok(core()
        .enrich_providers_status()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 保存内置/自定义提供方开关与排序。
pub async fn save_enrich_provider_prefs(
    kind: String,
    disabled_ids: Vec<String>,
    order_ids: Vec<String>,
) -> Result<(), CoreError> {
    Ok(core()
        .save_enrich_provider_prefs(kind, disabled_ids, order_ids)
        .await?)
}

/// 为内置需 Key 提供方保存加密 API Key / Token。
pub async fn save_enrich_provider_key(
    provider_id: String,
    secret: String,
) -> Result<(), CoreError> {
    Ok(core().save_enrich_provider_key(provider_id, secret).await?)
}

/// 清除内置需 Key 提供方的加密 API Key / Token。
pub async fn delete_enrich_provider_key(provider_id: String) -> Result<(), CoreError> {
    Ok(core().delete_enrich_provider_key(provider_id).await?)
}

/// 列出用户自定义 HTTP API 元数据提供方配置。
pub async fn list_custom_enrich_apis() -> Result<Vec<CustomEnrichApiDto>, CoreError> {
    Ok(core()
        .list_custom_enrich_apis()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 新增或更新用户自定义 HTTP API 封面/歌词源（可选密钥写入系统加密钥匙串）。
pub async fn upsert_custom_enrich_api(
    config: CustomEnrichApiDto,
    secret: Option<String>,
) -> Result<CustomEnrichApiDto, CoreError> {
    let cfg: lekis_core::CustomEnrichApiConfig = config.try_into()?;
    Ok(core().upsert_custom_enrich_api(cfg, secret).await?.into())
}

/// 删除用户自定义 HTTP API 及其密钥。
pub async fn delete_custom_enrich_api(id: String) -> Result<(), CoreError> {
    Ok(core().delete_custom_enrich_api(id).await?)
}

/// 现场测试指定元数据提供方（内置或自定义）。
pub async fn test_enrich_provider(
    provider_id: String,
    kind: String,
    title: String,
    artist: String,
    album: Option<String>,
) -> Result<EnrichProviderTestResultDto, CoreError> {
    Ok(core()
        .test_enrich_provider(provider_id, kind, title, artist, album)
        .await?
        .into())
}

/// 重置全部元数据提供方的熔断器。
#[frb(sync)]
pub fn reset_enrich_circuit_breakers() {
    core().reset_enrich_circuit_breakers();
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
