//! Jellyfin / Emby（SRC-05）。两者核心协议同源，按 `ServerFlavor` 精准区分 Emby 4.8/4.9 协议细节。
//!
//! 要点：
//! - **Emby `/emby` 前缀自动探测与缓存**：对 `SourceKind::Emby`，若配置地址不以 `/emby` 结尾，
//!   自动优先探测 `/emby/System/Info`（失败 404/405/非 JSON 时回退根路径 `/System/Info`），
//!   缓存生效基地址，绝不拼出 `/emby/emby`；
//! - **认证头**：同时发送 `X-Emby-Token` 与 `X-Emby-Authorization`（Emby 使用 `Emby ...`，
//!   Jellyfin 使用 `MediaBrowser ...`），token 绝不进入 URL query 或日志；
//! - **用户 ID 解析优先级**：显式配置 `user_id` → Jellyfin `/Users/Me` → `/Users` 数组 → `/Users/Query`
//!   分页对象（优先匹配 `username`，其次活跃管理员、活跃普通用户、首个用户），仅缓存 `Some(id)` 以便瞬时故障可重试；
//! - **曲目分页**：优先 `/Users/{uid}/Items`（404/405 回退 `/Items`），精简 `Fields=ProviderIds`（不请求 `MediaSources`），
//!   稳定排序 `SortBy=SortName&SortOrder=Ascending&EnableTotalRecordCount=true`。

pub(crate) mod parse;
mod playlists;

#[cfg(test)]
mod tests;

use crate::datetime::format_iso8601_ms;
use crate::http;
use crate::{MediaServer, RemotePlaylist, RemoteTrack, StreamQuality, StreamTarget};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, Lyrics, Result, SourceKind};
use parse::{
    parse_auth_response, parse_current_user, parse_items_for_offset, parse_lyrics,
    parse_system_info, parse_users_response, pick_best_user, SystemInfo,
};

/// 分页上限：`/Items` 单次最多 2000 条比较稳妥。
const MAX_PAGE: u32 = 2000;

/// 客户端类型分支，替代散落的 `if kind == Emby` 字符串/条件判断。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum ServerFlavor {
    Jellyfin,
    Emby,
}

impl ServerFlavor {
    fn from_kind(kind: SourceKind) -> Result<Self> {
        match kind {
            SourceKind::Jellyfin => Ok(Self::Jellyfin),
            SourceKind::Emby => Ok(Self::Emby),
            _ => Err(LekisError::invalid(format!(
                "not a jellyfin-like source: {kind:?}"
            ))),
        }
    }

    fn auth_scheme(self) -> &'static str {
        match self {
            Self::Emby => "Emby",
            Self::Jellyfin => "MediaBrowser",
        }
    }
}

/// 用户名密码登录结果（供核心层直接将 `access_token` 写入加密凭据库）。
#[derive(Clone, PartialEq, Eq)]
pub struct MediaServerAuth {
    /// 服务器颁发的 AccessToken（敏感凭据，不进日志）。
    pub access_token: String,
    /// 登录用户的 ID。
    pub user_id: String,
    /// 服务器名称（可选，从 `/System/Info` 尽力获取）。
    pub server_name: Option<String>,
    /// 探测并规范化后的基地址（例如带 `/emby` 前缀）。
    pub resolved_base_url: String,
}

impl std::fmt::Debug for MediaServerAuth {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("MediaServerAuth")
            .field("access_token", &"<redacted>")
            .field("user_id", &self.user_id)
            .field("server_name", &self.server_name)
            .field("resolved_base_url", &self.resolved_base_url)
            .finish()
    }
}

/// Jellyfin / Emby 客户端。
pub struct Jellyfin {
    /// 具体数据源类型。
    kind: SourceKind,
    /// 协议分支（Jellyfin / Emby）。
    pub(super) flavor: ServerFlavor,
    /// 用户配置的原始根地址（已去尾斜杠并完成 URL 语法校验）。
    base_url: String,
    /// 生效基地址缓存（Jellyfin 或已带 `/emby` 时构造即填满；Emby 未带 `/emby` 时首次探测成功后写入）。
    resolved_base_url: tokio::sync::OnceCell<String>,
    /// API key 或登录拿到的 AccessToken。
    api_key: String,
    /// 复用连接的 HTTP 客户端。
    pub(super) client: reqwest::Client,
    /// 设备 ID（`X-Emby-Authorization` 与 `/Audio/{id}/universal` 要求带）。构造时随机生成一次。
    device_id: String,
    /// 可选用户名提示（从 `options["username"]` 传入，供 `/Users` 自动选用户匹配）。
    configured_username: Option<String>,
    /// 懒加载的用户 ID（仅缓存 `Some(id)`，瞬时错误下次调用可重试）。
    user_id: tokio::sync::OnceCell<String>,
}

impl Jellyfin {
    /// 创建客户端。
    ///
    /// 构造**不发任何网络请求**，但会立即校验 URL 语法（防止损坏的备用地址滞后报错）；
    /// 连通性和 token 有效性在 [`MediaServer::ping`] 里验证。
    /// `kind` 只接受 [`SourceKind::Jellyfin`] 和 [`SourceKind::Emby`]。
    pub fn new(kind: SourceKind, base_url: &str, api_key: String) -> Result<Self> {
        let flavor = ServerFlavor::from_kind(kind)?;
        let normalized = validate_base_url(base_url)?;
        let api_key = validate_api_key(&api_key)?;
        let resolved_base_url = if flavor == ServerFlavor::Jellyfin || has_emby_prefix(&normalized)
        {
            tokio::sync::OnceCell::new_with(Some(normalized.clone()))
        } else {
            tokio::sync::OnceCell::new()
        };
        Ok(Self {
            kind,
            flavor,
            base_url: normalized,
            resolved_base_url,
            api_key,
            client: http::client()?,
            device_id: uuid::Uuid::new_v4().simple().to_string(),
            configured_username: None,
            user_id: tokio::sync::OnceCell::new(),
        })
    }

    /// 指定已知的用户 ID（例如从 `options["user_id"]` 传入），避免额外请求 `/Users`。
    pub fn with_user_id(mut self, user_id: Option<String>) -> Self {
        if let Some(id) = user_id
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
        {
            self.user_id = tokio::sync::OnceCell::new_with(Some(id));
        }
        self
    }

    /// 指定用户名提示（从 `options["username"]` 传入），供 `/Users` 用户匹配使用。
    pub fn with_username(mut self, username: Option<String>) -> Self {
        self.configured_username = username
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        self
    }

    /// 用用户名密码登录，返回拿到 token 的客户端。
    ///
    /// 对 Emby 会自动探测 `/emby/Users/AuthenticateByName` 并回退根路径 `/Users/AuthenticateByName`。
    /// 密码只在请求体里出现一次，不写日志、不保存。
    pub async fn login_with_password(
        kind: SourceKind,
        base_url: &str,
        username: &str,
        password: &str,
    ) -> Result<Self> {
        let (client, _) = Self::login_inner(kind, base_url, username, password).await?;
        Ok(client)
    }

    /// 用用户名密码登录并返回结构化认证信息（含 `access_token`、`user_id`、`server_name`、
    /// `resolved_base_url`），供核心层安全写入加密凭据库。
    pub async fn authenticate_with_password(
        kind: SourceKind,
        base_url: &str,
        username: &str,
        password: &str,
    ) -> Result<MediaServerAuth> {
        let (client, auth_user_id) = Self::login_inner(kind, base_url, username, password).await?;
        let user_id = if !auth_user_id.is_empty() {
            auth_user_id
        } else {
            client.user_id().await.ok().flatten().unwrap_or_default()
        };
        let resolved_base_url = client.resolved_base_url().to_string();
        let server_name = client
            .fetch_system_info_at(&resolved_base_url)
            .await
            .ok()
            .and_then(|info| info.server_name)
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        Ok(MediaServerAuth {
            access_token: client.api_key,
            user_id,
            server_name,
            resolved_base_url,
        })
    }

    async fn login_inner(
        kind: SourceKind,
        base_url: &str,
        username: &str,
        password: &str,
    ) -> Result<(Self, String)> {
        let username = username.trim();
        if username.is_empty() {
            return Err(LekisError::invalid("用户名不能为空"));
        }
        let mut client = Self::new(kind, base_url, "pending-login".to_string())?
            .with_username(Some(username.to_string()));
        let candidates: Vec<String> =
            if client.flavor == ServerFlavor::Emby && !has_emby_prefix(&client.base_url) {
                vec![format!("{}/emby", client.base_url), client.base_url.clone()]
            } else {
                vec![client.base_url.clone()]
            };

        let body = serde_json::json!({ "Username": username, "Pw": password });
        let auth_header = client.authorization_header(false);
        let mut last_error = None;
        let mut winner = None;

        for (idx, candidate) in candidates.iter().enumerate() {
            let url = http::join(candidate, "/Users/AuthenticateByName")?;
            let mut req = client
                .client
                .post(url)
                .header("X-Emby-Authorization", &auth_header);
            if client.flavor == ServerFlavor::Jellyfin {
                req = req.header("Authorization", &auth_header);
            }
            let response = match req.json(&body).send().await {
                Ok(resp) => resp,
                Err(e) => return Err(http::network(e)),
            };
            if let Err(err) = http::ensure_status(&response, "jellyfin login") {
                let can_fallback = idx + 1 < candidates.len()
                    && matches!(err.code, ErrorCode::NotFound | ErrorCode::Unsupported);
                if can_fallback {
                    last_error = Some(err);
                    continue;
                }
                return Err(err);
            }
            let text = response.text().await.map_err(http::network)?;
            match parse_auth_response(&text) {
                Ok(auth) => {
                    winner = Some((candidate.clone(), auth));
                    break;
                }
                Err(err) => {
                    let can_fallback =
                        idx + 1 < candidates.len() && err.code == ErrorCode::Internal;
                    if can_fallback {
                        last_error = Some(err);
                        continue;
                    }
                    return Err(err);
                }
            }
        }

        let (resolved_base, auth) = winner.ok_or_else(|| {
            last_error.unwrap_or_else(|| LekisError::internal("jellyfin login failed"))
        })?;
        client.api_key = validate_api_key(&auth.access_token)?;
        client.resolved_base_url = tokio::sync::OnceCell::new_with(Some(resolved_base));
        let user_id = auth
            .user
            .map(|u| u.id.trim().to_string())
            .filter(|id| !id.is_empty())
            .unwrap_or_default();
        if !user_id.is_empty() {
            client.user_id = tokio::sync::OnceCell::new_with(Some(user_id.clone()));
        }
        tracing::info!(target: "lekis_providers::jellyfin", "登录成功");
        Ok((client, user_id))
    }

    /// 返回当前生效基地址（已探测缓存则返回缓存值，否则返回原始配置地址）。
    pub fn resolved_base_url(&self) -> &str {
        self.resolved_base_url
            .get()
            .map(String::as_str)
            .unwrap_or(&self.base_url)
    }

    /// 返回已缓存的用户 ID（不触发网络请求）。
    pub fn cached_user_id(&self) -> Option<&str> {
        self.user_id.get().map(String::as_str)
    }

    /// 构造 `X-Emby-Authorization` 认证头（已转义双引号与反斜杠，防头注入）。
    pub(super) fn authorization_header(&self, include_token: bool) -> String {
        let scheme = self.flavor.auth_scheme();
        let device_id = escape_auth_param(&self.device_id);
        let version = escape_auth_param(env!("CARGO_PKG_VERSION"));
        if include_token {
            let token = escape_auth_param(&self.api_key);
            format!(
                "{scheme} Client=\"Lekis Music\", Device=\"Lekis\", DeviceId=\"{device_id}\", Version=\"{version}\", Token=\"{token}\""
            )
        } else {
            format!(
                "{scheme} Client=\"Lekis Music\", Device=\"Lekis\", DeviceId=\"{device_id}\", Version=\"{version}\""
            )
        }
    }

    /// 返回同时包含 `X-Emby-Token` 与 `X-Emby-Authorization` 的认证头列表。
    pub(super) fn auth_headers(&self) -> Vec<(String, String)> {
        vec![
            ("X-Emby-Token".to_string(), self.api_key.clone()),
            (
                "X-Emby-Authorization".to_string(),
                self.authorization_header(true),
            ),
        ]
    }

    /// 给任意请求附加标准认证头（`X-Emby-Token` + `X-Emby-Authorization`）。
    pub(super) fn with_auth(&self, builder: reqwest::RequestBuilder) -> reqwest::RequestBuilder {
        builder
            .header("X-Emby-Token", &self.api_key)
            .header("X-Emby-Authorization", self.authorization_header(true))
    }

    /// 在指定 `base` 上拼完整地址（token 走请求头，绝不放在 URL query 里）。
    pub(super) fn url_at(
        &self,
        base: &str,
        path: &str,
        query: &[(&str, String)],
    ) -> Result<reqwest::Url> {
        let mut url = http::join(base, path)?;
        if !query.is_empty() {
            let mut pairs = url.query_pairs_mut();
            for (key, value) in query {
                pairs.append_pair(key, value);
            }
        }
        Ok(url)
    }

    /// 解析并缓存 Emby `/emby` 前缀：
    /// - Jellyfin 或已以 `/emby` 结尾的地址零网络开销直接返回；
    /// - Emby 未带 `/emby` 时优先探测 `/emby/System/Info`，404/405/非 JSON 响应时回退 `/System/Info`；
    /// - 网络/认证错误不写入缓存，后续调用可重试。
    pub(super) async fn resolve_base_url(&self) -> Result<&str> {
        self.resolved_base_url
            .get_or_try_init(|| async {
                let emby_candidate = format!("{}/emby", self.base_url);
                match self.fetch_system_info_at(&emby_candidate).await {
                    Ok(info) => {
                        log_system_info(&info);
                        Ok(emby_candidate)
                    }
                    Err(err)
                        if matches!(
                            err.code,
                            ErrorCode::NotFound | ErrorCode::Unsupported | ErrorCode::Internal
                        ) =>
                    {
                        tracing::debug!(
                            target: "lekis_providers::jellyfin",
                            error = %err,
                            "Emby /emby 前缀探测未命中，回退根路径"
                        );
                        let info = self.fetch_system_info_at(&self.base_url).await?;
                        log_system_info(&info);
                        Ok(self.base_url.clone())
                    }
                    Err(err) => Err(err),
                }
            })
            .await
            .map(String::as_str)
    }

    async fn fetch_system_info_at(&self, base: &str) -> Result<SystemInfo> {
        let url = self.url_at(base, "/System/Info", &[])?;
        let text = self.get_text(url, "jellyfin ping").await?;
        parse_system_info(&text)
    }

    /// 带认证头发 GET，返回响应体文本。
    pub(super) async fn get_text(&self, url: reqwest::Url, what: &str) -> Result<String> {
        let response = self
            .with_auth(self.client.get(url))
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&response, what)?;
        response.text().await.map_err(http::network)
    }

    /// 解析并缓存用户 ID（仅缓存 `Some(id)`，瞬时失败可重试）：
    /// 1) 构造时通过 `with_user_id` 预置；
    /// 2) Jellyfin 先试 `GET /Users/Me`；
    /// 3) Emby（及 `/Users/Me` 不可用的管理员 API Key）走 `GET /Users` → 回退 `GET /Users/Query`。
    ///
    /// 传输与限流错误（`Network` / `Io` / `RateLimited`）直接向上传播，绝不静默吞掉。
    pub(super) async fn user_id(&self) -> Result<Option<String>> {
        enum ProbeFailure {
            Unavailable,
            Error(LekisError),
        }

        match self
            .user_id
            .get_or_try_init(|| async {
                match self.resolve_user_id().await {
                    Ok(Some(id)) => Ok(id),
                    Ok(None) => Err(ProbeFailure::Unavailable),
                    Err(err) => Err(ProbeFailure::Error(err)),
                }
            })
            .await
        {
            Ok(id) => Ok(Some(id.clone())),
            Err(ProbeFailure::Unavailable) => Ok(None),
            Err(ProbeFailure::Error(err)) => Err(err),
        }
    }

    /// 解析必须存在的用户 ID；传输/限流等错误原样传播，仅在服务器正常应答但无可用用户时返回 `ErrorCode::Auth`。
    pub(super) async fn require_user_id(&self) -> Result<String> {
        self.user_id()
            .await?
            .ok_or_else(|| LekisError::new(ErrorCode::Auth, "jellyfin user id unavailable"))
    }

    async fn resolve_user_id(&self) -> Result<Option<String>> {
        let base = self.resolve_base_url().await?;

        if self.flavor == ServerFlavor::Jellyfin {
            let url = self.url_at(base, "/Users/Me", &[])?;
            match self.get_text(url, "jellyfin /Users/Me").await {
                Ok(text) => {
                    if let Ok(id) = parse_current_user(&text) {
                        return Ok(Some(id));
                    }
                }
                Err(err) if is_transport_or_rate_limit(&err) => return Err(err),
                Err(_) => {}
            }
        }

        let url = self.url_at(base, "/Users", &[])?;
        match self.get_text(url, "jellyfin /Users").await {
            Ok(text) => {
                if let Ok(users) = parse_users_response(&text) {
                    if let Some(id) = pick_best_user(&users, self.configured_username.as_deref()) {
                        return Ok(Some(id));
                    }
                }
            }
            Err(err) if is_transport_or_rate_limit(&err) => return Err(err),
            Err(_) => {}
        }

        let url = self.url_at(base, "/Users/Query", &[])?;
        match self.get_text(url, "jellyfin /Users/Query").await {
            Ok(text) => {
                if let Ok(users) = parse_users_response(&text) {
                    if let Some(id) = pick_best_user(&users, self.configured_username.as_deref()) {
                        return Ok(Some(id));
                    }
                }
            }
            Err(err) if is_transport_or_rate_limit(&err) => return Err(err),
            Err(_) => {}
        }

        Ok(None)
    }
}

/// 手写 `Debug`：**不能泄露 token**。
impl std::fmt::Debug for Jellyfin {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Jellyfin")
            .field("kind", &self.kind)
            .field("base_url", &self.base_url)
            .field("resolved_base_url", &self.resolved_base_url.get())
            .field("api_key", &"<redacted>")
            .finish_non_exhaustive()
    }
}

#[async_trait]
impl MediaServer for Jellyfin {
    fn kind(&self) -> SourceKind {
        self.kind
    }

    async fn ping(&self) -> Result<()> {
        if let Some(base) = self.resolved_base_url.get() {
            let info = self.fetch_system_info_at(base).await?;
            log_system_info(&info);
            return Ok(());
        }
        // Emby 未缓存基地址时，`resolve_base_url` 本身已实发 `/System/Info` 并校验合法性。
        self.resolve_base_url().await?;
        Ok(())
    }

    async fn album_artwork(&self, album_id: &str) -> Result<Option<Vec<u8>>> {
        let base = self.resolve_base_url().await?;
        let url = self.url_at(
            base,
            &format!("/Items/{}/Images/Primary", encode_path_segment(album_id)),
            &[],
        )?;
        let mut response = self
            .with_auth(self.client.get(url))
            .send()
            .await
            .map_err(http::network)?;
        if response.status() == reqwest::StatusCode::NOT_FOUND {
            return Ok(None);
        }
        http::ensure_status(&response, "jellyfin album artwork")?;
        const LIMIT: usize = 16 * 1024 * 1024;
        if response.content_length().is_some_and(|n| n > LIMIT as u64) {
            return Err(LekisError::invalid("album artwork too large"));
        }
        let mut bytes = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(http::network)? {
            if bytes.len() + chunk.len() > LIMIT {
                return Err(LekisError::invalid("album artwork too large"));
            }
            bytes.extend_from_slice(&chunk);
        }
        Ok(Some(bytes))
    }

    async fn list_tracks(
        &self,
        offset: u32,
        limit: u32,
        since_ms: Option<i64>,
    ) -> Result<Vec<RemoteTrack>> {
        let base = self.resolve_base_url().await?;
        let limit = limit.clamp(1, MAX_PAGE);
        let mut query: Vec<(&str, String)> = vec![
            ("IncludeItemTypes", "Audio".to_string()),
            ("Recursive", "true".to_string()),
            ("StartIndex", offset.to_string()),
            ("Limit", limit.to_string()),
            // 仅请求额外非默认字段 `ProviderIds`；绝不请求 `MediaSources` 以防 Emby 巨幅膨胀超时。
            ("Fields", "ProviderIds".to_string()),
            ("SortBy", "SortName".to_string()),
            ("SortOrder", "Ascending".to_string()),
            ("EnableImages", "true".to_string()),
            ("EnableTotalRecordCount", "true".to_string()),
        ];
        if let Some(since) = since_ms {
            query.push(("MinDateLastSaved", format_iso8601_ms(since)));
        }
        if let Some(uid) = self.user_id().await? {
            let user_path = format!("/Users/{}/Items", encode_path_segment(&uid));
            let url = self.url_at(base, &user_path, &query)?;
            match self.get_text(url, "jellyfin /Users/{uid}/Items").await {
                Ok(text) => return parse_items_for_offset(&text, offset),
                Err(e) if matches!(e.code, ErrorCode::NotFound | ErrorCode::Unsupported) => {
                    tracing::debug!(
                        target: "lekis_providers::jellyfin",
                        error = %e,
                        "/Users/{{uid}}/Items 不可用，回退到 /Items"
                    );
                }
                Err(e) => return Err(e),
            }
        }
        let url = self.url_at(base, "/Items", &query)?;
        let text = self.get_text(url, "jellyfin /Items").await?;
        parse_items_for_offset(&text, offset)
    }

    async fn stream(&self, external_id: &str, quality: StreamQuality) -> Result<StreamTarget> {
        let base = self.resolve_base_url().await?;
        let headers = self.auth_headers();
        let mut query: Vec<(&str, String)> = Vec::new();
        if let Some(user_id) = self.user_id().await? {
            query.push(("UserId", user_id));
        }
        match quality {
            StreamQuality::Original => {
                // `Static=true` 要求直接给原文件，服务端不会偷偷转码；支持 Range。
                query.push(("Static", "true".to_string()));
                let url = self.url_at(
                    base,
                    &format!("/Audio/{}/stream", encode_path_segment(external_id)),
                    &query,
                )?;
                Ok(StreamTarget {
                    url: url.to_string(),
                    headers,
                    seekable: true,
                })
            }
            StreamQuality::Transcode { max_kbps } => {
                // universal 端点：由服务器决定直连还是转码；Emby 4.8/4.9 要求携带
                // `UserId`、`DeviceId`、`PlaySessionId` 与 `MaxStreamingBitrate`。
                // 必须使用 symphonia 0.6 原生支持的 MP3 容器（不含 MPEG-TS 与 Opus）。
                query.push(("MaxStreamingBitrate", (max_kbps * 1000).to_string()));
                query.push(("DeviceId", self.device_id.clone()));
                query.push(("PlaySessionId", uuid::Uuid::new_v4().simple().to_string()));
                query.push(("AudioCodec", "mp3".to_string()));
                query.push(("TranscodingContainer", "mp3".to_string()));
                query.push(("TranscodingProtocol", "http".to_string()));
                query.push((
                    "Container",
                    "mp3,aac,m4a|aac,m4b|aac,flac,alac,m4a|alac,wav,ogg|vorbis".to_string(),
                ));
                let url = self.url_at(
                    base,
                    &format!("/Audio/{}/universal", encode_path_segment(external_id)),
                    &query,
                )?;
                Ok(StreamTarget {
                    url: url.to_string(),
                    headers,
                    seekable: false,
                })
            }
        }
    }

    async fn lyrics(&self, external_id: &str) -> Result<Option<Lyrics>> {
        if self.flavor != ServerFlavor::Jellyfin {
            return Ok(None);
        }
        if external_id == "." || external_id == ".." || external_id.is_empty() {
            return Err(LekisError::invalid("invalid Jellyfin item ID"));
        }
        let base = self.resolve_base_url().await?;
        let url = self.url_at(
            base,
            &format!("/Audio/{}/Lyrics", encode_path_segment(external_id)),
            &[],
        )?;
        let response = self
            .with_auth(self.client.get(url))
            .send()
            .await
            .map_err(http::network)?;
        if response.status() == reqwest::StatusCode::NOT_FOUND
            || response.status() == reqwest::StatusCode::NO_CONTENT
        {
            return Ok(None);
        }
        http::ensure_status(&response, "jellyfin lyrics")?;
        parse_lyrics(&response.text().await.map_err(http::network)?)
    }

    async fn scrobble(&self, external_id: &str, played_at_ms: i64) -> Result<()> {
        let base = self.resolve_base_url().await?;
        // 优先走 `/Users/{uid}/PlayedItems/{id}`：空请求体 + 可选 `?DatePlayed=<utc-iso8601>`，
        // 避免 Emby 4.8/4.9 拒绝 `Content-Type: application/json` + `"true"` 请求体（HTTP 400）。
        if let Some(user_id) = self.user_id().await? {
            let mut query = Vec::new();
            if played_at_ms > 0 {
                query.push(("DatePlayed", format_iso8601_ms(played_at_ms)));
            }
            let url = self.url_at(
                base,
                &format!(
                    "/Users/{}/PlayedItems/{}",
                    encode_path_segment(&user_id),
                    encode_path_segment(external_id)
                ),
                &query,
            )?;
            let response = self
                .with_auth(self.client.post(url))
                .send()
                .await
                .map_err(http::network)?;
            if response.status().is_success() {
                return Ok(());
            }
            tracing::debug!(
                target: "lekis_providers::jellyfin",
                status = response.status().as_u16(),
                "PlayedItems 失败，回退尝试 Sessions/Playing/Stopped"
            );
        }

        let url = self.url_at(base, "/Sessions/Playing/Stopped", &[])?;
        let body = serde_json::json!({
            "ItemId": external_id,
            "PlaySessionId": uuid::Uuid::new_v4().simple().to_string(),
            "PositionTicks": 0,
            "CanSeek": false,
            "IsPaused": false,
            "IsMuted": false,
            "PlayMethod": "DirectStream",
        });
        let response = self
            .with_auth(self.client.post(url))
            .json(&body)
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&response, "jellyfin scrobble")
    }

    async fn set_loved(&self, external_id: &str, loved: bool) -> Result<()> {
        if external_id.trim().is_empty() {
            return Err(LekisError::invalid("empty item ID"));
        }
        let base = self.resolve_base_url().await?;
        let user_id = self.require_user_id().await?;
        let url = self.url_at(
            base,
            &format!(
                "/Users/{}/FavoriteItems/{}",
                encode_path_segment(&user_id),
                encode_path_segment(external_id)
            ),
            &[],
        )?;
        let builder = if loved {
            self.client.post(url)
        } else {
            self.client.delete(url)
        };
        let response = self
            .with_auth(builder)
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(
            &response,
            if loved {
                "jellyfin favorite"
            } else {
                "jellyfin unfavorite"
            },
        )
    }

    async fn list_playlists(&self) -> Result<Vec<RemotePlaylist>> {
        self.list_playlists_impl().await
    }
    async fn get_playlist(&self, id: &str) -> Result<RemotePlaylist> {
        self.get_playlist_impl(id).await
    }
    async fn create_playlist(&self, name: &str, ids: &[String]) -> Result<RemotePlaylist> {
        self.create_playlist_impl(name, ids).await
    }
    async fn add_to_playlist(&self, id: &str, ids: &[String]) -> Result<()> {
        self.add_to_playlist_impl(id, ids).await
    }
    async fn remove_from_playlist(
        &self,
        id: &str,
        track_id: &str,
        idx: Option<usize>,
    ) -> Result<()> {
        self.remove_from_playlist_impl(id, track_id, idx).await
    }
    async fn delete_playlist(&self, id: &str) -> Result<()> {
        self.delete_playlist_impl(id).await
    }
}

fn log_system_info(info: &SystemInfo) {
    tracing::debug!(
        target: "lekis_providers::jellyfin",
        server = info.server_name.as_deref().unwrap_or("?"),
        version = info.version.as_deref().unwrap_or("?"),
        "服务器连通"
    );
}

fn is_transport_or_rate_limit(err: &LekisError) -> bool {
    matches!(
        err.code,
        ErrorCode::Network | ErrorCode::Io | ErrorCode::RateLimited
    )
}

fn validate_api_key(raw: &str) -> Result<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(LekisError::invalid("Jellyfin / Emby API key 不能为空"));
    }
    if trimmed.contains(['\r', '\n']) || reqwest::header::HeaderValue::from_str(trimmed).is_err() {
        return Err(LekisError::invalid(
            "Jellyfin / Emby API key 包含非法字符或换行符",
        ));
    }
    Ok(trimmed.to_string())
}

fn validate_base_url(raw: &str) -> Result<String> {
    let trimmed = raw.trim().trim_end_matches('/');
    let parsed = reqwest::Url::parse(trimmed)
        .map_err(|e| LekisError::invalid(format!("Jellyfin / Emby 地址无效：{e}")))?;
    if !matches!(parsed.scheme(), "http" | "https") || parsed.host_str().is_none() {
        return Err(LekisError::invalid(
            "Jellyfin / Emby 地址必须是以 http(s):// 开头的有效主机地址",
        ));
    }
    Ok(trimmed.to_string())
}

/// 判断基地址最后一个非空路径段是否为 `emby`（忽略大小写，避免误匹配 `/myemby` 与重复 `/emby/emby`）。
pub(super) fn has_emby_prefix(base_url: &str) -> bool {
    let Ok(parsed) = reqwest::Url::parse(base_url) else {
        return false;
    };
    parsed
        .path_segments()
        .and_then(|mut segs| segs.rfind(|s| !s.is_empty()))
        .is_some_and(|last| last.eq_ignore_ascii_case("emby"))
}

/// 转义 `X-Emby-Authorization` 参数值中的引号与反斜杠，剥离换行防头注入。
pub(super) fn escape_auth_param(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\r' | '\n' => {}
            _ => out.push(ch),
        }
    }
    out
}

/// 把 ID 放进路径里（Jellyfin / Emby 的 ID 一般是 32 位十六进制或数字，仍按通用规则编码）。
pub(super) fn encode_path_segment(segment: &str) -> String {
    use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};
    const SET: &percent_encoding::AsciiSet = &NON_ALPHANUMERIC
        .remove(b'-')
        .remove(b'_')
        .remove(b'.')
        .remove(b'~');
    utf8_percent_encode(segment, SET).to_string()
}
