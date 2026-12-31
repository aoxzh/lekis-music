//! Jellyfin / Emby JSON 响应解析。
//!
//! Emby 4.8/4.9 的 `BaseItemDto` / `UserDto` 存在大量可空数组、可空字符串、可空 Map 值、
//! 有符号整型（可能为 `-1`）以及整型/字符串混用 ID。
//! Serde 默认的 `#[serde(default)]` 仅处理缺失字段，遇到显式 JSON `null` 会直接失败并映射为
//! `ErrorCode::Internal`。本模块统一提供容错反序列化器，确保单条脏元数据不会拖垮整轮扫描。

use crate::RemoteTrack;
use lekis_types::{ErrorCode, LekisError, Lyrics, LyricsFormat, Result};
use serde::{Deserialize, Deserializer};
use std::collections::BTreeMap;

/// `RunTimeTicks` 是 100 纳秒单位。
pub(crate) const TICKS_PER_MS: u64 = 10_000;

/// 兼容字符串与整数的标量反序列化中间类型。
#[derive(Deserialize)]
#[serde(untagged)]
enum StringOrScalar {
    Str(String),
    Int(i64),
    UInt(u64),
}

impl StringOrScalar {
    fn into_string(self) -> String {
        match self {
            Self::Str(s) => s,
            Self::Int(n) => n.to_string(),
            Self::UInt(n) => n.to_string(),
        }
    }
}

fn de_id_string<'de, D>(deserializer: D) -> std::result::Result<String, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<StringOrScalar> = Option::deserialize(deserializer)?;
    Ok(opt.map(StringOrScalar::into_string).unwrap_or_default())
}

fn de_opt_id_string<'de, D>(deserializer: D) -> std::result::Result<Option<String>, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<StringOrScalar> = Option::deserialize(deserializer)?;
    Ok(opt.map(StringOrScalar::into_string))
}

fn de_string_or_null<'de, D>(deserializer: D) -> std::result::Result<String, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<String> = Option::deserialize(deserializer)?;
    Ok(opt.unwrap_or_default())
}

fn de_bool_or_null<'de, D>(deserializer: D) -> std::result::Result<bool, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<bool> = Option::deserialize(deserializer)?;
    Ok(opt.unwrap_or(false))
}

fn de_vec_skip_nulls<'de, D, T>(deserializer: D) -> std::result::Result<Vec<T>, D::Error>
where
    D: Deserializer<'de>,
    T: Deserialize<'de>,
{
    let opt: Option<Vec<Option<T>>> = Option::deserialize(deserializer)?;
    Ok(opt.unwrap_or_default().into_iter().flatten().collect())
}

fn de_string_vec_skip_nulls<'de, D>(deserializer: D) -> std::result::Result<Vec<String>, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<Vec<Option<StringOrScalar>>> = Option::deserialize(deserializer)?;
    Ok(opt
        .unwrap_or_default()
        .into_iter()
        .flatten()
        .map(StringOrScalar::into_string)
        .collect())
}

fn de_string_map_skip_nulls<'de, D>(
    deserializer: D,
) -> std::result::Result<BTreeMap<String, String>, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<BTreeMap<String, Option<StringOrScalar>>> = Option::deserialize(deserializer)?;
    Ok(opt
        .unwrap_or_default()
        .into_iter()
        .filter_map(|(k, v)| v.map(|val| (k, val.into_string())))
        .collect())
}

fn de_opt_nonneg_u32<'de, D>(deserializer: D) -> std::result::Result<Option<u32>, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<i64> = Option::deserialize(deserializer)?;
    Ok(opt.and_then(|v| if v < 0 { None } else { u32::try_from(v).ok() }))
}

fn de_opt_nonneg_u64<'de, D>(deserializer: D) -> std::result::Result<Option<u64>, D::Error>
where
    D: Deserializer<'de>,
{
    let opt: Option<i64> = Option::deserialize(deserializer)?;
    Ok(opt.and_then(|v| if v < 0 { None } else { Some(v as u64) }))
}

// ---------------------------------------------------------------------------
// DTO 模型
// ---------------------------------------------------------------------------

/// `/Items` 与 `/Users/{uid}/Items` 响应。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct ItemsResponse {
    /// 条目列表（兼容 `null` 数组及数组内 `null` 元素）。
    #[serde(deserialize_with = "de_vec_skip_nulls")]
    pub(crate) items: Vec<Item>,
    /// 总数（分页终止判断用；负数或 `null` 视为未知）。
    #[serde(deserialize_with = "de_opt_nonneg_u32")]
    pub(crate) total_record_count: Option<u32>,
}

/// 单个媒体条目（只保留核心需要的字段，全字段容忍 `null` 与负数）。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct Item {
    /// 条目 ID（兼容整数或字符串）。
    #[serde(deserialize_with = "de_id_string")]
    pub(crate) id: String,
    /// 名字（曲名 / 歌单名）。
    #[serde(deserialize_with = "de_string_or_null")]
    pub(crate) name: String,
    /// 专辑名。
    pub(crate) album: Option<String>,
    /// 专辑 ID（兼容整数或字符串）。
    #[serde(deserialize_with = "de_opt_id_string")]
    pub(crate) album_id: Option<String>,
    /// 碟号（负数视为 `None`）。
    #[serde(deserialize_with = "de_opt_nonneg_u32")]
    pub(crate) parent_index_number: Option<u32>,
    /// 曲号（负数视为 `None`）。
    #[serde(deserialize_with = "de_opt_nonneg_u32")]
    pub(crate) index_number: Option<u32>,
    /// 曲目艺人字符串列表。
    #[serde(deserialize_with = "de_string_vec_skip_nulls")]
    pub(crate) artists: Vec<String>,
    /// 曲目艺人对象引用列表（`Artists` 为空时兜底）。
    #[serde(deserialize_with = "de_vec_skip_nulls")]
    pub(crate) artist_items: Vec<ArtistRef>,
    /// 专辑艺人列表。
    #[serde(deserialize_with = "de_vec_skip_nulls")]
    pub(crate) album_artists: Vec<ArtistRef>,
    /// 单数专辑艺人字段（`AlbumArtists` 为空时兜底）。
    pub(crate) album_artist: Option<String>,
    /// 时长（100 纳秒 ticks；负数视为 `None` → 0 ms）。
    #[serde(deserialize_with = "de_opt_nonneg_u64")]
    pub(crate) run_time_ticks: Option<u64>,
    /// 外部 ID 映射（`ProviderIds`，兼容 `null` 值与大小写）。
    #[serde(deserialize_with = "de_string_map_skip_nulls")]
    pub(crate) provider_ids: BTreeMap<String, String>,
    /// 图片标签（`ImageTags`，跳过 `null` 值）。
    #[serde(deserialize_with = "de_string_map_skip_nulls")]
    pub(crate) image_tags: BTreeMap<String, String>,
    /// 专辑主图标签（`ImageTags.Primary` 缺失时兜底）。
    #[serde(deserialize_with = "de_opt_id_string")]
    pub(crate) album_primary_image_tag: Option<String>,
    /// 歌单内条目 ID（用于 `DELETE /Playlists/{id}/Items?EntryIds=...`）。
    #[serde(deserialize_with = "de_opt_id_string")]
    pub(crate) playlist_item_id: Option<String>,
    /// 歌单包含的子条目数。
    #[serde(deserialize_with = "de_opt_nonneg_u32")]
    pub(crate) child_count: Option<u32>,
    /// 简介 / 备注。
    pub(crate) overview: Option<String>,
}

/// 创建歌单响应。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct CreatePlaylistResponse {
    /// 新建歌单 ID（兼容整数或字符串）。
    #[serde(deserialize_with = "de_id_string")]
    pub(crate) id: String,
}

/// 艺人引用。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct ArtistRef {
    /// 艺人 ID（兼容整数或字符串，仅防反序列化失败）。
    #[serde(deserialize_with = "de_opt_id_string")]
    #[allow(dead_code)]
    pub(crate) id: Option<String>,
    /// 名字。
    #[serde(deserialize_with = "de_string_or_null")]
    pub(crate) name: String,
}

/// `/System/Info` 响应（只要名字、版本和产品标识）。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct SystemInfo {
    /// 服务器 ID（兼容整数或字符串）。
    #[serde(deserialize_with = "de_opt_id_string")]
    pub(crate) id: Option<String>,
    /// 服务器名。
    pub(crate) server_name: Option<String>,
    /// 版本号。
    pub(crate) version: Option<String>,
    /// 产品名（Emby / Jellyfin）。
    pub(crate) product_name: Option<String>,
}

/// `/Users/AuthenticateByName` 响应。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct AuthResponse {
    /// AccessToken。
    #[serde(deserialize_with = "de_string_or_null")]
    pub(crate) access_token: String,
    /// 用户对象。
    pub(crate) user: Option<AuthUser>,
}

/// 登录响应或 `/Users/Me` 里的用户对象。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct AuthUser {
    /// 用户 ID（兼容整数或字符串）。
    #[serde(deserialize_with = "de_id_string")]
    pub(crate) id: String,
    /// 用户名。
    #[allow(dead_code)]
    pub(crate) name: Option<String>,
}

/// 用户权限策略。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct UserPolicy {
    /// 是否管理员。
    #[serde(deserialize_with = "de_bool_or_null")]
    pub(crate) is_administrator: bool,
    /// 是否已禁用。
    #[serde(deserialize_with = "de_bool_or_null")]
    pub(crate) is_disabled: bool,
}

/// `/Users` 或 `/Users/Query` 中的单个用户摘要。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
pub(crate) struct UserSummary {
    /// 用户 ID（兼容整数或字符串）。
    #[serde(deserialize_with = "de_id_string")]
    pub(crate) id: String,
    /// 用户名。
    pub(crate) name: Option<String>,
    /// 权限策略。
    pub(crate) policy: Option<UserPolicy>,
}

impl UserSummary {
    pub(crate) fn is_admin(&self) -> bool {
        self.policy.as_ref().is_some_and(|p| p.is_administrator)
    }

    pub(crate) fn is_disabled(&self) -> bool {
        self.policy.as_ref().is_some_and(|p| p.is_disabled)
    }
}

/// `/Users/Query` 分页响应。
#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "PascalCase", default)]
struct UsersQueryResponse {
    #[serde(deserialize_with = "de_vec_skip_nulls")]
    items: Vec<UserSummary>,
}

/// 同时兼容 `/Users` 的 JSON 数组与 `/Users/Query` 的 `{"Items": [...]}` 包装。
#[derive(Deserialize)]
#[serde(untagged)]
enum UsersEnvelope {
    Array(#[serde(deserialize_with = "de_vec_skip_nulls")] Vec<UserSummary>),
    Query(UsersQueryResponse),
}

// ---------------------------------------------------------------------------
// 解析函数
// ---------------------------------------------------------------------------

/// 解析 `/Items` 响应结构（供曲目与歌单共用）。
pub(crate) fn parse_items_response(body: &str, what: &str) -> Result<ItemsResponse> {
    serde_json::from_str(body)
        .map_err(|e| LekisError::new(ErrorCode::Internal, format!("{what}：响应解析失败：{e}")))
}

/// 解析 `/Items` 响应为曲目列表（跳过缺少 `Id` 的脏条目）。
#[cfg(test)]
pub(crate) fn parse_items(body: &str) -> Result<Vec<RemoteTrack>> {
    let response = parse_items_response(body, "jellyfin /Items")?;
    Ok(response
        .items
        .iter()
        .filter(|item| !item.id.trim().is_empty())
        .map(item_to_track)
        .collect())
}

/// 分页场景解析 `/Items`：当 `offset > 0` 且已达到 `TotalRecordCount` 时返回空页以安全结束翻页。
pub(crate) fn parse_items_for_offset(body: &str, offset: u32) -> Result<Vec<RemoteTrack>> {
    let response = parse_items_response(body, "jellyfin /Items")?;
    if offset > 0
        && response
            .total_record_count
            .is_some_and(|t| t > 0 && offset >= t)
    {
        return Ok(Vec::new());
    }
    Ok(response
        .items
        .iter()
        .filter(|item| !item.id.trim().is_empty())
        .map(item_to_track)
        .collect())
}

/// 解析 `/System/Info` 响应，要求至少包含一个非空服务器标识字段，防止 HTTP 200 `{}` / 错误 JSON 误锁 `/emby`。
pub(crate) fn parse_system_info(body: &str) -> Result<SystemInfo> {
    let info: SystemInfo = serde_json::from_str(body).map_err(|e| {
        LekisError::new(
            ErrorCode::Internal,
            format!("jellyfin ping：响应不是合法的服务器信息：{e}"),
        )
    })?;
    let has_identity = [
        info.id.as_deref(),
        info.server_name.as_deref(),
        info.version.as_deref(),
        info.product_name.as_deref(),
    ]
    .into_iter()
    .flatten()
    .any(|s| !s.trim().is_empty());
    if !has_identity {
        return Err(LekisError::new(
            ErrorCode::Internal,
            "jellyfin ping：响应缺少服务器标识字段",
        ));
    }
    Ok(info)
}

/// 解析 `/Users/Me` 响应里的用户 ID。
pub(crate) fn parse_current_user(body: &str) -> Result<String> {
    let user: AuthUser = serde_json::from_str(body).map_err(|e| {
        LekisError::new(
            ErrorCode::Internal,
            format!("jellyfin /Users/Me：响应解析失败：{e}"),
        )
    })?;
    let id = user.id.trim();
    if id.is_empty() {
        return Err(LekisError::new(
            ErrorCode::Internal,
            "jellyfin /Users/Me：用户 ID 为空",
        ));
    }
    Ok(id.to_string())
}

/// 解析 `/Users`（JSON 数组）或 `/Users/Query`（`{"Items": [...]}`）响应。
pub(crate) fn parse_users_response(body: &str) -> Result<Vec<UserSummary>> {
    let envelope: UsersEnvelope = serde_json::from_str(body).map_err(|e| {
        LekisError::new(
            ErrorCode::Internal,
            format!("jellyfin /Users：响应解析失败：{e}"),
        )
    })?;
    let users = match envelope {
        UsersEnvelope::Array(list) => list,
        UsersEnvelope::Query(q) => q.items,
    };
    Ok(users)
}

/// 从用户列表里选出最合适的用户 ID：
/// 1) 匹配配置的 `username`（忽略大小写）；
/// 2) 首个未禁用的管理员；
/// 3) 首个未禁用的普通用户；
/// 4) 首个有效用户。
pub(crate) fn pick_best_user(
    users: &[UserSummary],
    configured_username: Option<&str>,
) -> Option<String> {
    let valid: Vec<&UserSummary> = users.iter().filter(|u| !u.id.trim().is_empty()).collect();
    if valid.is_empty() {
        return None;
    }
    if let Some(target) = configured_username.map(str::trim).filter(|s| !s.is_empty()) {
        if let Some(found) = valid.iter().find(|u| {
            u.name
                .as_deref()
                .is_some_and(|n| n.trim().eq_ignore_ascii_case(target))
        }) {
            return Some(found.id.trim().to_string());
        }
    }
    if let Some(admin) = valid.iter().find(|u| !u.is_disabled() && u.is_admin()) {
        return Some(admin.id.trim().to_string());
    }
    if let Some(active) = valid.iter().find(|u| !u.is_disabled()) {
        return Some(active.id.trim().to_string());
    }
    valid.first().map(|u| u.id.trim().to_string())
}

/// 解析 `/Users/AuthenticateByName` 登录响应。
pub(crate) fn parse_auth_response(body: &str) -> Result<AuthResponse> {
    let auth: AuthResponse = serde_json::from_str(body).map_err(|e| {
        LekisError::new(
            ErrorCode::Internal,
            format!("jellyfin 登录：响应解析失败：{e}"),
        )
    })?;
    if auth.access_token.trim().is_empty() {
        return Err(LekisError::new(
            ErrorCode::Auth,
            "jellyfin 登录：服务器没有返回 AccessToken",
        ));
    }
    Ok(auth)
}

/// 解析创建歌单响应（容错）。
pub(crate) fn parse_create_playlist_response(body: &str) -> CreatePlaylistResponse {
    serde_json::from_str(body).unwrap_or_default()
}

fn provider_id<'a>(ids: &'a BTreeMap<String, String>, key: &str) -> Option<&'a str> {
    ids.get(key)
        .or_else(|| {
            ids.iter()
                .find(|(k, _)| k.eq_ignore_ascii_case(key))
                .map(|(_, v)| v)
        })
        .map(String::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
}

/// `Item` → [`RemoteTrack`]。
fn item_to_track(item: &Item) -> RemoteTrack {
    let mut album_artists: Vec<String> = item
        .album_artists
        .iter()
        .map(|a| a.name.trim().to_owned())
        .filter(|s| !s.is_empty())
        .collect();
    if album_artists.is_empty() {
        if let Some(single) = item
            .album_artist
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            album_artists.push(single.to_owned());
        }
    }

    let mut artists: Vec<String> = item
        .artists
        .iter()
        .map(|name| name.trim().to_string())
        .filter(|name| !name.is_empty())
        .collect();
    if artists.is_empty() {
        artists = item
            .artist_items
            .iter()
            .map(|artist| artist.name.trim().to_string())
            .filter(|name| !name.is_empty())
            .collect();
    }
    if artists.is_empty() {
        artists = album_artists.clone();
    }

    let mbid_recording = provider_id(&item.provider_ids, "MusicBrainzRecording")
        .or_else(|| provider_id(&item.provider_ids, "MusicBrainzTrack"))
        .map(str::to_string);

    let cover_id = item
        .image_tags
        .get("Primary")
        .or_else(|| item.image_tags.get("primary"))
        .map(|s| s.trim().to_string())
        .filter(|id| !id.is_empty())
        .or_else(|| {
            item.album_primary_image_tag
                .as_deref()
                .map(str::trim)
                .filter(|id| !id.is_empty())
                .map(str::to_string)
        })
        // 没有图片标签但条目本身有 ID 时，Jellyfin / Emby 仍可按条目 ID 出图。
        .or_else(|| (!item.id.trim().is_empty()).then(|| item.id.trim().to_string()));

    RemoteTrack {
        external_album_id: item
            .album_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string),
        album_artists,
        disc_no: item.parent_index_number,
        track_no: item.index_number,
        external_id: item.id.trim().to_string(),
        title: item.name.clone(),
        artists,
        album: item
            .album
            .as_deref()
            .map(str::trim)
            .filter(|a| !a.is_empty())
            .map(str::to_string),
        duration_ms: item.run_time_ticks.unwrap_or(0) / TICKS_PER_MS,
        mbid_recording,
        cover_id,
    }
}

// ---------------------------------------------------------------------------
// 歌词解析
// ---------------------------------------------------------------------------

#[derive(Deserialize, Default)]
#[serde(rename_all = "PascalCase", default)]
struct ServerLyrics {
    #[serde(alias = "lyrics", deserialize_with = "de_vec_skip_nulls")]
    lyrics: Vec<ServerLyricLine>,
}

#[derive(Deserialize, Default)]
#[serde(rename_all = "PascalCase", default)]
struct ServerLyricLine {
    #[serde(alias = "start")]
    start: Option<i64>,
    #[serde(alias = "text")]
    text: Option<String>,
}

/// 解析 Jellyfin `/Audio/{id}/Lyrics` 响应。
pub(crate) fn parse_lyrics(body: &str) -> Result<Option<Lyrics>> {
    let response: ServerLyrics = serde_json::from_str(body).map_err(|e| {
        LekisError::new(
            ErrorCode::Internal,
            format!("jellyfin lyrics: invalid response: {e}"),
        )
    })?;
    let lines: Vec<_> = response
        .lyrics
        .into_iter()
        .filter_map(|line| {
            line.text
                .filter(|text| !text.trim().is_empty())
                .map(|text| (line.start, text))
        })
        .collect();
    if lines.is_empty() {
        return Ok(None);
    }
    // Mixed timed and untimed data is kept as plain text so no line is lost.
    let timed = lines
        .iter()
        .all(|(start, _)| start.is_some_and(|value| value >= 0));
    let content = lines
        .into_iter()
        .map(|(start, text)| {
            let text = text.replace(['\r', '\n'], " ");
            if let Some(ticks) = start.filter(|_| timed) {
                let ms = ticks as u64 / TICKS_PER_MS;
                format!(
                    "[{:02}:{:02}.{:03}]{}",
                    ms / 60_000,
                    (ms / 1000) % 60,
                    ms % 1000,
                    text
                )
            } else {
                text
            }
        })
        .collect::<Vec<_>>()
        .join("\n");
    Ok(Some(Lyrics {
        format: if timed {
            LyricsFormat::Lrc
        } else {
            LyricsFormat::Plain
        },
        content,
        source: "server:jellyfin".into(),
        offset_ms: 0,
        confidence: 1.0,
    }))
}
