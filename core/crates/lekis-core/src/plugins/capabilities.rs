//! 补全未接入的插件能力调用：Artwork、Scrobble、Metadata、Playlist / ImportPlaylist 与 Album / Artist 详情。

use super::{PluginManager, SourceTrack};
use lekis_enrich::TrackHint;
use lekis_plugin_host::{Capability, Permissions, PluginKind};
use lekis_types::{LekisError, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::Duration;

/// 封面插件返回的单条候选封面（地址已按清单网络权限校验）。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginArtworkCandidate {
    /// 来源插件 ID。
    pub plugin_id: String,
    /// 已通过 HTTPS 与插件网络白名单校验的封面地址。
    pub url: String,
    /// 可选宽度（像素）。
    pub width: Option<u32>,
    /// 可选高度（像素）。
    pub height: Option<u32>,
    /// 插件自报匹配置信度（已夹取至 `0.0..=1.0`）。
    pub confidence: f32,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawPluginArtwork {
    url: String,
    #[serde(default)]
    width: Option<u32>,
    #[serde(default)]
    height: Option<u32>,
    #[serde(default)]
    confidence: Option<f32>,
}

/// Scrobble 事件类型（与 SDK `ScrobbleParams.kind` 对齐）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PluginScrobbleKind {
    /// 刚开始播放（正在播放状态）。
    NowPlaying,
    /// 达到计入播放条件后的正式上报。
    Scrobble,
}

/// 传给 Scrobbler 插件的播放上报负载。
#[derive(Debug, Clone, PartialEq)]
pub struct PluginScrobbleEvent {
    /// 曲目线索。
    pub track: TrackHint,
    /// 开始播放时间戳（Unix 毫秒）。
    pub started_at_ms: u64,
    /// 实际已播放时长（毫秒）。
    pub played_ms: u64,
    /// 上报阶段（`NowPlaying` / `Scrobble`）。
    pub kind: PluginScrobbleKind,
}

/// 元数据插件返回的曲目标签候选。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginMetadataResult {
    /// 来源插件 ID。
    pub plugin_id: String,
    /// 曲目标题。
    pub title: Option<String>,
    /// 艺人列表。
    pub artists: Vec<String>,
    /// 专辑名。
    pub album: Option<String>,
    /// 专辑艺人列表。
    pub album_artists: Vec<String>,
    /// 发行年份。
    pub year: Option<i32>,
    /// 流派列表。
    pub genres: Vec<String>,
    /// 音轨号。
    pub track_no: Option<u32>,
    /// 碟号。
    pub disc_no: Option<u32>,
    /// MusicBrainz Recording ID。
    pub mbid_recording: Option<String>,
    /// MusicBrainz Release ID。
    pub mbid_release: Option<String>,
    /// 备注 / 简介。
    pub comment: Option<String>,
    /// 匹配置信度（已夹取至 `0.0..=1.0`）。
    pub confidence: f32,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawPluginMetadata {
    #[serde(default)]
    title: Option<String>,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default)]
    album: Option<String>,
    #[serde(default)]
    album_artists: Vec<String>,
    #[serde(default)]
    year: Option<i32>,
    #[serde(default)]
    genres: Vec<String>,
    #[serde(default)]
    track_no: Option<u32>,
    #[serde(default)]
    disc_no: Option<u32>,
    #[serde(default)]
    mbid_recording: Option<String>,
    #[serde(default)]
    mbid_release: Option<String>,
    #[serde(default)]
    comment: Option<String>,
    #[serde(default)]
    confidence: Option<f32>,
}

/// 歌单或歌单导入插件返回的单首曲目。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginPlaylistTrack {
    /// 上游曲目 ID（纯文本导入场景可为空）。
    #[serde(default)]
    pub id: Option<String>,
    /// 曲目标题。
    pub title: String,
    /// 艺人列表。
    #[serde(default)]
    pub artists: Vec<String>,
    /// 专辑名。
    #[serde(default)]
    pub album: Option<String>,
    /// 时长（毫秒）。
    #[serde(default)]
    pub duration_ms: u64,
    /// 已校验网络权限的封面地址（可选）。
    #[serde(default)]
    pub artwork_url: Option<String>,
}

/// 歌单详情或歌单导入结果。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginPlaylistDetail {
    /// 歌单 ID。
    pub id: String,
    /// 歌单标题。
    pub title: String,
    /// 歌单描述（可选）。
    pub description: Option<String>,
    /// 已校验网络权限的封面地址（可选）。
    pub artwork_url: Option<String>,
    /// 歌单曲目列表（上限 1000 首）。
    pub tracks: Vec<PluginPlaylistTrack>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawPluginPlaylist {
    #[serde(default)]
    id: Option<String>,
    title: String,
    #[serde(default)]
    description: Option<String>,
    #[serde(default)]
    artwork_url: Option<String>,
    #[serde(default)]
    tracks: Vec<RawPlaylistTrack>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawPlaylistTrack {
    #[serde(default)]
    id: Option<String>,
    title: String,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default)]
    album: Option<String>,
    #[serde(default)]
    duration_ms: u64,
    #[serde(default)]
    artwork_url: Option<String>,
}

/// 专辑详情能力（`Capability::Album`）返回的结构。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginAlbumDetail {
    /// 专辑 ID。
    pub id: String,
    /// 专辑标题。
    pub title: String,
    /// 艺人列表。
    pub artists: Vec<String>,
    /// 发行年份。
    pub year: Option<i32>,
    /// 已校验权限的封面地址。
    pub artwork_url: Option<String>,
    /// 专辑曲目列表。
    pub tracks: Vec<PluginPlaylistTrack>,
}

/// 艺人详情中的专辑摘要（与 SDK `PluginAlbum` 对齐）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginAlbumSummary {
    /// 专辑 ID。
    pub id: String,
    /// 专辑标题。
    pub title: String,
    /// 艺人列表。
    #[serde(default)]
    pub artists: Vec<String>,
    /// 发行年份。
    #[serde(default)]
    pub year: Option<i32>,
    /// 已校验权限的封面地址。
    #[serde(default)]
    pub artwork_url: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawPluginAlbumSummary {
    id: String,
    title: String,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default)]
    year: Option<i32>,
    #[serde(default)]
    artwork_url: Option<String>,
}

/// 艺人详情能力（`Capability::Artist`）返回的结构。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginArtistDetail {
    /// 艺人 ID。
    pub id: String,
    /// 艺人名。
    pub name: String,
    /// 已校验权限的艺人头像地址。
    pub image_url: Option<String>,
    /// 热门 / 代表曲目。
    pub tracks: Vec<PluginPlaylistTrack>,
    /// 艺人专辑列表。
    #[serde(default)]
    pub albums: Vec<PluginAlbumSummary>,
}

fn track_hint_json(hint: &TrackHint) -> Value {
    json!({
        "title": hint.title,
        "artists": hint.artists,
        "album": hint.album,
        "durationMs": hint.duration_ms,
        "mbidRecording": hint.mbid_recording,
    })
}

fn validate_optional_permitted_url(
    permissions: &Permissions,
    raw: Option<String>,
) -> Option<String> {
    let url = raw?.trim().to_string();
    if url.is_empty()
        || url.len() > 8192
        || lekis_plugin_host::has_backslash_in_authority(&url)
        || !permissions.allows_url(&url)
    {
        return None;
    }
    let parsed = url::Url::parse(&url).ok()?;
    if parsed.scheme() != "https"
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        || !permissions.allows_url(parsed.as_str())
    {
        return None;
    }
    Some(parsed.into())
}

fn validate_required_permitted_url(permissions: &Permissions, raw: &str) -> Result<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty()
        || trimmed.len() > 8192
        || lekis_plugin_host::has_backslash_in_authority(trimmed)
        || !permissions.allows_url(trimmed)
    {
        return Err(LekisError::unsupported("插件返回的地址超出声明的网络权限"));
    }
    let parsed = url::Url::parse(trimmed).map_err(|_| LekisError::invalid("插件返回的地址无效"))?;
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(LekisError::unsupported("插件返回的地址不能包含凭据"));
    }
    if !permissions.allows_url(parsed.as_str()) {
        return Err(LekisError::unsupported("插件返回的地址超出声明的网络权限"));
    }
    Ok(parsed.into())
}

fn parse_playlist_detail(
    value: Value,
    fallback_id: &str,
    permissions: &Permissions,
) -> Result<PluginPlaylistDetail> {
    let raw: RawPluginPlaylist = serde_json::from_value(value)
        .map_err(|e| LekisError::invalid(format!("插件歌单结果无效：{e}")))?;
    let title = raw.title.trim().to_string();
    if title.is_empty() {
        return Err(LekisError::invalid("插件返回的歌单标题为空"));
    }
    let id = raw
        .id
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| fallback_id.to_string());
    let mut tracks = Vec::new();
    for track in raw.tracks.into_iter().take(1000) {
        let track_title = track.title.trim().to_string();
        if track_title.is_empty() || track.duration_ms > i64::MAX as u64 {
            continue;
        }
        tracks.push(PluginPlaylistTrack {
            id: track
                .id
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            title: track_title,
            artists: track
                .artists
                .into_iter()
                .map(|a| a.trim().to_string())
                .filter(|a| !a.is_empty())
                .collect(),
            album: track
                .album
                .map(|a| a.trim().to_string())
                .filter(|a| !a.is_empty()),
            duration_ms: track.duration_ms,
            artwork_url: validate_optional_permitted_url(permissions, track.artwork_url),
        });
    }
    Ok(PluginPlaylistDetail {
        id,
        title,
        description: raw
            .description
            .map(|d| d.trim().to_string())
            .filter(|d| !d.is_empty()),
        artwork_url: validate_optional_permitted_url(permissions, raw.artwork_url),
        tracks,
    })
}

fn source_track_to_playlist_track(
    track: SourceTrack,
    permissions: &Permissions,
) -> Option<PluginPlaylistTrack> {
    let title = track.title.trim().to_string();
    if title.is_empty() {
        return None;
    }
    Some(PluginPlaylistTrack {
        id: (!track.id.trim().is_empty()).then_some(track.id),
        title,
        artists: track.artists,
        album: track.album,
        duration_ms: track.duration_ms,
        artwork_url: validate_optional_permitted_url(permissions, track.artwork_url),
    })
}

impl PluginManager {
    /// 调用指定封面插件（`kinds` 需包含 `artwork`）查询单条封面候选。
    pub async fn artwork_from_plugin(
        &self,
        plugin_id: &str,
        hint: &TrackHint,
        min_size: Option<u32>,
    ) -> Result<Option<PluginArtworkCandidate>> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::Artwork) {
            return Err(LekisError::unsupported("插件未声明 artwork 能力"));
        }
        let mut params = json!({ "track": track_hint_json(hint) });
        if let Some(size) = min_size {
            params["minSize"] = json!(size);
        }
        let value = self.call(plugin_id, Capability::Artwork, params).await?;
        if value.is_null() {
            return Ok(None);
        }
        let raw: RawPluginArtwork = serde_json::from_value(value)
            .map_err(|e| LekisError::invalid(format!("插件封面结果无效：{e}")))?;
        let permissions = Permissions::new(&manifest.permissions, &[]);
        let url = validate_required_permitted_url(&permissions, &raw.url)?;
        Ok(Some(PluginArtworkCandidate {
            plugin_id: manifest.id,
            url,
            width: raw.width,
            height: raw.height,
            confidence: raw.confidence.unwrap_or(0.8).clamp(0.0, 1.0),
        }))
    }

    /// 扇出查询全部已启用的封面插件，按置信度降序返回通过网络权限校验的候选。
    pub async fn artwork_candidates_from_plugins(
        &self,
        hint: &TrackHint,
        min_size: Option<u32>,
    ) -> Result<Vec<PluginArtworkCandidate>> {
        let plugins = self.list().await?;
        let deadline = tokio::time::Instant::now() + Duration::from_secs(8);
        let mut out = Vec::new();
        for plugin in plugins
            .into_iter()
            .filter(|p| p.enabled && p.error.is_none() && p.kinds.iter().any(|k| k == "artwork"))
        {
            if tokio::time::Instant::now() >= deadline {
                break;
            }
            let until = deadline.min(tokio::time::Instant::now() + Duration::from_secs(4));
            if let Ok(Ok(Some(candidate))) =
                tokio::time::timeout_at(until, self.artwork_from_plugin(&plugin.id, hint, min_size))
                    .await
            {
                out.push(candidate);
            }
        }
        out.sort_by(|a, b| {
            b.confidence
                .partial_cmp(&a.confidence)
                .unwrap_or(std::cmp::Ordering::Equal)
        });
        Ok(out)
    }

    /// 调用指定 Scrobbler 插件（`kinds` 需包含 `scrobbler`）上报播放记录。
    pub async fn scrobble(&self, plugin_id: &str, event: &PluginScrobbleEvent) -> Result<()> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::Scrobbler) {
            return Err(LekisError::unsupported("插件未声明 scrobbler 能力"));
        }
        let params = json!({
            "track": track_hint_json(&event.track),
            "startedAt": event.started_at_ms,
            "playedMs": event.played_ms,
            "kind": event.kind,
        });
        let _ = self.call(plugin_id, Capability::Scrobble, params).await?;
        Ok(())
    }

    /// 向全部已启用的 Scrobbler 插件分发一次播放上报（单插件超时或失败不阻断其余插件）。
    pub async fn scrobble_all(&self, event: &PluginScrobbleEvent) -> Vec<(String, Result<()>)> {
        let Ok(plugins) = self.list().await else {
            return Vec::new();
        };
        let mut results = Vec::new();
        for plugin in plugins
            .into_iter()
            .filter(|p| p.enabled && p.error.is_none() && p.kinds.iter().any(|k| k == "scrobbler"))
        {
            let outcome = match tokio::time::timeout(
                Duration::from_secs(5),
                self.scrobble(&plugin.id, event),
            )
            .await
            {
                Ok(res) => res,
                Err(_) => Err(LekisError::new(
                    lekis_types::ErrorCode::Plugin,
                    format!("scrobbler 插件 {} 超时", plugin.id),
                )),
            };
            results.push((plugin.id, outcome));
        }
        results
    }

    /// 调用指定元数据插件（`kinds` 需包含 `metadata`）补全曲目标签。
    pub async fn metadata_from_plugin(
        &self,
        plugin_id: &str,
        hint: &TrackHint,
    ) -> Result<Option<PluginMetadataResult>> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::Metadata) {
            return Err(LekisError::unsupported("插件未声明 metadata 能力"));
        }
        let params = json!({ "track": track_hint_json(hint) });
        let value = self.call(plugin_id, Capability::Metadata, params).await?;
        if value.is_null() {
            return Ok(None);
        }
        let raw: RawPluginMetadata = serde_json::from_value(value)
            .map_err(|e| LekisError::invalid(format!("插件元数据结果无效：{e}")))?;
        Ok(Some(PluginMetadataResult {
            plugin_id: manifest.id,
            title: raw
                .title
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            artists: raw
                .artists
                .into_iter()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect(),
            album: raw
                .album
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            album_artists: raw
                .album_artists
                .into_iter()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect(),
            year: raw.year,
            genres: raw
                .genres
                .into_iter()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
                .collect(),
            track_no: raw.track_no,
            disc_no: raw.disc_no,
            mbid_recording: raw
                .mbid_recording
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            mbid_release: raw
                .mbid_release
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            comment: raw
                .comment
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            confidence: raw.confidence.unwrap_or(0.8).clamp(0.0, 1.0),
        }))
    }

    /// 扇出查询全部已启用的元数据插件，按置信度降序返回候选。
    pub async fn metadata_candidates_from_plugins(
        &self,
        hint: &TrackHint,
    ) -> Result<Vec<PluginMetadataResult>> {
        let plugins = self.list().await?;
        let deadline = tokio::time::Instant::now() + Duration::from_secs(8);
        let mut out = Vec::new();
        for plugin in plugins
            .into_iter()
            .filter(|p| p.enabled && p.error.is_none() && p.kinds.iter().any(|k| k == "metadata"))
        {
            if tokio::time::Instant::now() >= deadline {
                break;
            }
            let until = deadline.min(tokio::time::Instant::now() + Duration::from_secs(4));
            if let Ok(Ok(Some(candidate))) =
                tokio::time::timeout_at(until, self.metadata_from_plugin(&plugin.id, hint)).await
            {
                out.push(candidate);
            }
        }
        out.sort_by(|a, b| {
            b.confidence
                .partial_cmp(&a.confidence)
                .unwrap_or(std::cmp::Ordering::Equal)
        });
        Ok(out)
    }

    /// 调用插件的 `playlist` 能力获取歌单详情与曲目列表。
    pub async fn playlist(
        &self,
        plugin_id: &str,
        playlist_id: &str,
    ) -> Result<PluginPlaylistDetail> {
        let playlist_id = playlist_id.trim();
        if playlist_id.is_empty() {
            return Err(LekisError::invalid("歌单 ID 不能为空"));
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::Source)
            && !manifest.kinds.contains(&PluginKind::PlaylistImporter)
        {
            return Err(LekisError::unsupported(
                "插件未声明 source 或 playlist_importer 能力",
            ));
        }
        let value = self
            .call(
                plugin_id,
                Capability::Playlist,
                json!({ "id": playlist_id }),
            )
            .await?;
        let permissions = Permissions::new(&manifest.permissions, &[]);
        parse_playlist_detail(value, playlist_id, &permissions)
    }

    /// 调用歌单导入插件的 `importPlaylist` 能力解析外部歌单链接或文本。
    pub async fn import_playlist(
        &self,
        plugin_id: &str,
        input: &str,
    ) -> Result<PluginPlaylistDetail> {
        let input = input.trim();
        if input.is_empty() {
            return Err(LekisError::invalid("歌单导入输入不能为空"));
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::PlaylistImporter)
            && !manifest.kinds.contains(&PluginKind::Source)
        {
            return Err(LekisError::unsupported("插件未声明 playlist_importer 能力"));
        }
        let params = if input.starts_with("https://") || input.starts_with("http://") {
            json!({ "url": input, "input": input })
        } else {
            json!({ "text": input, "input": input })
        };
        let value = self
            .call(plugin_id, Capability::ImportPlaylist, params)
            .await?;
        let permissions = Permissions::new(&manifest.permissions, &[]);
        parse_playlist_detail(value, "imported", &permissions)
    }

    /// 调用插件的 `album` 能力读取专辑详情。
    pub async fn album_detail(&self, plugin_id: &str, album_id: &str) -> Result<PluginAlbumDetail> {
        let album_id = album_id.trim();
        if album_id.is_empty() {
            return Err(LekisError::invalid("专辑 ID 不能为空"));
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::Source)
            && !manifest.kinds.contains(&PluginKind::Metadata)
        {
            return Err(LekisError::unsupported(
                "插件未声明 source 或 metadata 能力",
            ));
        }
        let value = self
            .call(plugin_id, Capability::Album, json!({ "id": album_id }))
            .await?;
        let permissions = Permissions::new(&manifest.permissions, &[]);
        let title = value
            .get("title")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| LekisError::invalid("插件专辑结果缺少 title"))?
            .to_string();
        let id = value
            .get("id")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(album_id)
            .to_string();
        let artists = value
            .get("artists")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string)
                    .collect()
            })
            .unwrap_or_default();
        let year = value
            .get("year")
            .and_then(Value::as_i64)
            .and_then(|y| i32::try_from(y).ok());
        let artwork_url = validate_optional_permitted_url(
            &permissions,
            value
                .get("artworkUrl")
                .and_then(Value::as_str)
                .map(str::to_string),
        );
        let tracks = value
            .get("tracks")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .take(500)
                    .filter_map(|item| serde_json::from_value::<SourceTrack>(item.clone()).ok())
                    .filter_map(|t| source_track_to_playlist_track(t, &permissions))
                    .collect()
            })
            .unwrap_or_default();
        Ok(PluginAlbumDetail {
            id,
            title,
            artists,
            year,
            artwork_url,
            tracks,
        })
    }

    /// 调用插件的 `artist` 能力读取艺人详情。
    pub async fn artist_detail(
        &self,
        plugin_id: &str,
        artist_id: &str,
    ) -> Result<PluginArtistDetail> {
        let artist_id = artist_id.trim();
        if artist_id.is_empty() {
            return Err(LekisError::invalid("艺人 ID 不能为空"));
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest.kinds.contains(&PluginKind::Source)
            && !manifest.kinds.contains(&PluginKind::Metadata)
        {
            return Err(LekisError::unsupported(
                "插件未声明 source 或 metadata 能力",
            ));
        }
        let value = self
            .call(plugin_id, Capability::Artist, json!({ "id": artist_id }))
            .await?;
        let permissions = Permissions::new(&manifest.permissions, &[]);
        let name = value
            .get("name")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| LekisError::invalid("插件艺人结果缺少 name"))?
            .to_string();
        let id = value
            .get("id")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(artist_id)
            .to_string();
        let image_url = validate_optional_permitted_url(
            &permissions,
            value
                .get("imageUrl")
                .and_then(Value::as_str)
                .map(str::to_string),
        );
        let tracks = value
            .get("tracks")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .take(500)
                    .filter_map(|item| serde_json::from_value::<SourceTrack>(item.clone()).ok())
                    .filter_map(|t| source_track_to_playlist_track(t, &permissions))
                    .collect()
            })
            .unwrap_or_default();
        let albums = value
            .get("albums")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .take(200)
                    .filter_map(|item| {
                        serde_json::from_value::<RawPluginAlbumSummary>(item.clone()).ok()
                    })
                    .filter_map(|album| {
                        let id = album.id.trim().to_string();
                        let title = album.title.trim().to_string();
                        if id.is_empty() || title.is_empty() {
                            return None;
                        }
                        Some(PluginAlbumSummary {
                            id,
                            title,
                            artists: album
                                .artists
                                .into_iter()
                                .map(|a| a.trim().to_string())
                                .filter(|a| !a.is_empty())
                                .collect(),
                            year: album.year,
                            artwork_url: validate_optional_permitted_url(
                                &permissions,
                                album.artwork_url,
                            ),
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        Ok(PluginArtistDetail {
            id,
            name,
            image_url,
            tracks,
            albums,
        })
    }
}
