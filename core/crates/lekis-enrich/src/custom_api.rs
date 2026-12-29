//! 用户自定义 HTTP API 封面源与歌词源（高级选项）。
//!
//! 允许用户接入自己拥有 API 的自建或第三方元数据服务：
//! - 仅把非敏感结构（名称、URL 模板、请求方式、响应解析规则等）存入设置表；
//! - API Key / Token 一律存放在加密凭据库，由核心层在构造提供方时注入，绝不落盘明文或打印日志；
//! - 支持 URL 模板占位符：`{title}`、`{artist}`、`{album}`、`{duration_ms}`、`{duration_sec}`、
//!   `{mbid_release}`、`{mbid_recording}`（以及可选 `{api_key}`）；
//! - 封面支持「直出图片 URL」或「JSON 路径提取图片 URL」（如 `data.0.cover,results[0].artwork`）；
//! - 歌词支持「纯文本 / LRC 直出」或「JSON 路径提取歌词文本」（如 `syncedLyrics,plainLyrics`）。

use crate::cache::{album_cache_key, cache_key, TtlCache};
use crate::http;
use crate::providers::has_lyric_timestamp;
use crate::throttle::RateLimiter;
use crate::{ArtworkPayload, ArtworkProvider, Candidate, LyricsPayload, LyricsProvider, TrackHint};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, LyricsFormat, Result};
use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::time::Duration;

/// 最大允许读取的文本响应体（2 MiB）。
const MAX_TEXT_BODY: usize = 2 * 1024 * 1024;
/// 单个自定义源最多返回的候选条数。
const MAX_CANDIDATES: usize = 5;

/// 自定义 API 的用途分类。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CustomApiKind {
    /// 专辑 / 曲目封面源。
    Artwork,
    /// 歌词源。
    Lyrics,
}

impl CustomApiKind {
    /// 稳定字符串表示。
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Artwork => "artwork",
            Self::Lyrics => "lyrics",
        }
    }
}

/// 自定义 API 的鉴权传递方式。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CustomApiAuthMode {
    /// 无需鉴权（或用户直接在 URL 模板中使用 `{api_key}`）。
    #[default]
    None,
    /// `Authorization: Bearer <secret>`。
    Bearer,
    /// 自定义请求头（如 `X-API-Key: <secret>`）。
    Header,
    /// URL Query 参数（如 `?apikey=<secret>`）。
    Query,
}

/// 自定义 API 的响应解析模式。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CustomApiResponseMode {
    /// JSON 响应，通过点号/数组下标路径提取封面 URL 或歌词文本。
    #[default]
    JsonPath,
    /// 仅封面：渲染后的 URL 本身直接返回 `image/*` 图片字节。
    DirectImage,
    /// 仅歌词：响应体本身直接是 LRC / TTML / 纯文本歌词。
    PlainText,
}

/// 一条用户自定义 HTTP API 元数据提供方的配置（不含明文密钥）。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CustomEnrichApiConfig {
    /// 稳定唯一 ID（仅允许字母、数字、`-`、`_`，同时用于凭据键 `enrich.custom_api.<id>.secret`）。
    pub id: String,
    /// 展示名称。
    pub name: String,
    /// 用途：封面或歌词。
    pub kind: CustomApiKind,
    /// 是否启用。
    #[serde(default = "default_true")]
    pub enabled: bool,
    /// HTTP 方法：`"GET"` 或 `"POST"`。
    #[serde(default = "default_get")]
    pub method: String,
    /// 请求 URL 模板（支持 `{title}`、`{artist}`、`{album}` 等占位符）。
    pub url_template: String,
    /// 可选 POST JSON Body 模板。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub body_template: Option<String>,
    /// 鉴权方式。
    #[serde(default)]
    pub auth_mode: CustomApiAuthMode,
    /// 鉴权头名称或 Query 参数名（`Header` / `Query` 模式使用）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub auth_param_name: Option<String>,
    /// 额外非敏感 HTTP 请求头（例如 `Accept`、`Referer`）。
    #[serde(default)]
    pub extra_headers: BTreeMap<String, String>,
    /// 响应解析模式。
    #[serde(default)]
    pub response_mode: CustomApiResponseMode,
    /// JSON 提取路径（多个备用路径用逗号分隔，例如 `data.0.cover,cover_url` 或 `syncedLyrics,plainLyrics`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub response_path: Option<String>,
    /// 置信度（`0.55..=0.95`；`>= 0.85` 自动应用，`< 0.85` 进待确认队列）。
    #[serde(default = "default_confidence")]
    pub confidence: f32,
}

fn default_true() -> bool {
    true
}

fn default_get() -> String {
    "GET".to_string()
}

fn default_confidence() -> f32 {
    0.90
}

impl CustomEnrichApiConfig {
    /// 该自定义源在系统加密凭据库中的固定引用键。
    pub fn credential_ref(&self) -> String {
        custom_api_credential_ref(&self.id)
    }

    /// 注册到流水线时的统一提供方 ID（`custom:<id>`）。
    pub fn provider_id(&self) -> String {
        format!("custom:{}", self.id)
    }
}

/// 计算自定义 API 密钥在系统加密凭据库里的引用键。
pub fn custom_api_credential_ref(id: &str) -> String {
    format!("enrich.custom_api.{id}.secret")
}

/// 校验自定义 API 配置的合法性与安全边界。
pub fn validate_custom_api_config(cfg: &CustomEnrichApiConfig) -> Result<()> {
    let id = cfg.id.trim();
    if id.is_empty()
        || id.len() > 64
        || !id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
    {
        return Err(LekisError::invalid(
            "自定义源 ID 仅支持 1~64 位字母、数字、下划线或连字符",
        ));
    }
    if cfg.name.trim().is_empty() || cfg.name.chars().count() > 80 {
        return Err(LekisError::invalid("自定义源名称不能为空且不超过 80 字"));
    }
    let method = cfg.method.trim().to_ascii_uppercase();
    if !matches!(method.as_str(), "GET" | "POST") {
        return Err(LekisError::invalid("自定义 API 仅支持 GET 或 POST 方法"));
    }
    let url_tpl = cfg.url_template.trim();
    if url_tpl.is_empty() {
        return Err(LekisError::invalid("URL 模板不能为空"));
    }
    let dummy_hint = TrackHint {
        title: "Sample".into(),
        artists: vec!["Artist".into()],
        album: Some("Album".into()),
        duration_ms: 180_000,
        mbid_recording: Some("00000000-0000-0000-0000-000000000000".into()),
        mbid_release: Some("00000000-0000-0000-0000-000000000001".into()),
    };
    let rendered = render_url_template(url_tpl, &dummy_hint, Some("sample"))?;
    if !matches!(rendered.scheme(), "http" | "https") || rendered.host_str().is_none() {
        return Err(LekisError::invalid(
            "自定义 API 仅支持 http:// 或 https:// 地址",
        ));
    }
    match cfg.auth_mode {
        CustomApiAuthMode::Header | CustomApiAuthMode::Query => {
            if cfg
                .auth_param_name
                .as_deref()
                .map(str::trim)
                .is_none_or(str::is_empty)
            {
                return Err(LekisError::invalid("请填写鉴权请求头名称或 Query 参数名"));
            }
        }
        CustomApiAuthMode::None | CustomApiAuthMode::Bearer => {}
    }
    if cfg.response_mode == CustomApiResponseMode::JsonPath
        && cfg
            .response_path
            .as_deref()
            .map(str::trim)
            .is_none_or(str::is_empty)
    {
        return Err(LekisError::invalid("JSON 路径模式需要填写提取路径"));
    }
    if cfg.kind == CustomApiKind::Artwork && cfg.response_mode == CustomApiResponseMode::PlainText {
        return Err(LekisError::invalid("封面源不支持纯文本歌词响应模式"));
    }
    if cfg.kind == CustomApiKind::Lyrics && cfg.response_mode == CustomApiResponseMode::DirectImage
    {
        return Err(LekisError::invalid("歌词源不支持直出图片响应模式"));
    }
    Ok(())
}

fn encode_url_part(value: &str) -> String {
    utf8_percent_encode(value, NON_ALPHANUMERIC).to_string()
}

fn first_artist(hint: &TrackHint) -> &str {
    hint.artists
        .iter()
        .map(String::as_str)
        .map(str::trim)
        .find(|s| !s.is_empty())
        .unwrap_or("")
}

fn render_url_template(
    template: &str,
    hint: &TrackHint,
    secret: Option<&str>,
) -> Result<reqwest::Url> {
    let artist = first_artist(hint);
    let album = hint.album.as_deref().unwrap_or("").trim();
    let duration_sec = hint.duration_ms / 1000;
    let rendered = template
        .trim()
        .replace("{title}", &encode_url_part(hint.title.trim()))
        .replace("{artist}", &encode_url_part(artist))
        .replace("{album}", &encode_url_part(album))
        .replace("{duration_ms}", &hint.duration_ms.to_string())
        .replace("{duration_sec}", &duration_sec.to_string())
        .replace(
            "{mbid_release}",
            &encode_url_part(hint.mbid_release.as_deref().unwrap_or("")),
        )
        .replace(
            "{mbid_recording}",
            &encode_url_part(hint.mbid_recording.as_deref().unwrap_or("")),
        )
        .replace("{api_key}", &encode_url_part(secret.unwrap_or("")));
    let url = reqwest::Url::parse(&rendered)
        .map_err(|_| LekisError::invalid("自定义 API URL 模板渲染后不是有效地址"))?;
    if !matches!(url.scheme(), "http" | "https") || url.host_str().is_none() {
        return Err(LekisError::invalid("自定义 API 仅支持 http:// 或 https://"));
    }
    Ok(url)
}

fn json_escape_inner(value: &str) -> String {
    serde_json::to_string(value)
        .ok()
        .and_then(|s| s.strip_prefix('"')?.strip_suffix('"').map(str::to_string))
        .unwrap_or_default()
}

fn render_body_template(template: &str, hint: &TrackHint, secret: Option<&str>) -> String {
    let artist = first_artist(hint);
    let album = hint.album.as_deref().unwrap_or("").trim();
    let duration_sec = hint.duration_ms / 1000;
    template
        .replace("{title}", &json_escape_inner(hint.title.trim()))
        .replace("{artist}", &json_escape_inner(artist))
        .replace("{album}", &json_escape_inner(album))
        .replace("{duration_ms}", &hint.duration_ms.to_string())
        .replace("{duration_sec}", &duration_sec.to_string())
        .replace(
            "{mbid_release}",
            &json_escape_inner(hint.mbid_release.as_deref().unwrap_or("")),
        )
        .replace(
            "{mbid_recording}",
            &json_escape_inner(hint.mbid_recording.as_deref().unwrap_or("")),
        )
        .replace("{api_key}", &json_escape_inner(secret.unwrap_or("")))
}

/// 从 JSON 对象中按路径规范提取字符串列表。
///
/// 支持：
/// - 多个备用路径用逗号分隔：`syncedLyrics,plainLyrics`
/// - 点号与数组下标：`data.0.album.cover_xl` 或 `results[0].artworkUrl100`
/// - 数组通配遍历：`results[*].cover` 或 `results[].cover`
pub fn extract_json_strings(root: &serde_json::Value, path_spec: &str) -> Vec<String> {
    let mut results = Vec::new();
    for raw_path in path_spec.split(',') {
        let trimmed = raw_path.trim().trim_start_matches("$.");
        if trimmed.is_empty() {
            continue;
        }
        let segments = parse_path_segments(trimmed);
        let mut nodes = vec![root];
        for seg in &segments {
            let mut next = Vec::new();
            for node in nodes {
                match seg {
                    PathSeg::Key(k) => {
                        if let Some(child) = node.get(k.as_str()) {
                            next.push(child);
                        }
                    }
                    PathSeg::Index(idx) => {
                        if let Some(child) = node.get(*idx) {
                            next.push(child);
                        }
                    }
                    PathSeg::Wildcard => {
                        if let Some(arr) = node.as_array() {
                            next.extend(arr.iter());
                        }
                    }
                }
            }
            nodes = next;
            if nodes.is_empty() {
                break;
            }
        }
        for node in nodes {
            if let Some(s) = node.as_str().map(str::trim).filter(|s| !s.is_empty()) {
                if !results.iter().any(|existing| existing == s) {
                    results.push(s.to_string());
                }
            }
        }
        if !results.is_empty() {
            break;
        }
    }
    results
}

enum PathSeg {
    Key(String),
    Index(usize),
    Wildcard,
}

fn parse_path_segments(path: &str) -> Vec<PathSeg> {
    let mut out = Vec::new();
    for part in path.split('.') {
        let mut rest = part.trim();
        if rest.is_empty() {
            continue;
        }
        while let Some(open) = rest.find('[') {
            let prefix = &rest[..open];
            if !prefix.is_empty() {
                if let Ok(idx) = prefix.parse::<usize>() {
                    out.push(PathSeg::Index(idx));
                } else {
                    out.push(PathSeg::Key(prefix.to_string()));
                }
            }
            if let Some(rel_close) = rest[open + 1..].find(']') {
                let inner = rest[open + 1..open + 1 + rel_close].trim();
                if inner.is_empty() || inner == "*" {
                    out.push(PathSeg::Wildcard);
                } else if let Ok(idx) = inner.parse::<usize>() {
                    out.push(PathSeg::Index(idx));
                }
                rest = &rest[open + 1 + rel_close + 1..];
            } else {
                break;
            }
        }
        if !rest.is_empty() {
            if rest == "*" {
                out.push(PathSeg::Wildcard);
            } else if let Ok(idx) = rest.parse::<usize>() {
                out.push(PathSeg::Index(idx));
            } else {
                out.push(PathSeg::Key(rest.to_string()));
            }
        }
    }
    out
}

async fn execute_custom_request(
    client: &reqwest::Client,
    limiter: &RateLimiter,
    config: &CustomEnrichApiConfig,
    secret: Option<&str>,
    hint: &TrackHint,
) -> Result<Option<String>> {
    limiter.acquire().await;
    let mut url = render_url_template(&config.url_template, hint, secret)?;
    if config.auth_mode == CustomApiAuthMode::Query {
        if let (Some(param), Some(sec)) = (
            config
                .auth_param_name
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty()),
            secret.filter(|s| !s.is_empty()),
        ) {
            url.query_pairs_mut().append_pair(param, sec);
        }
    }

    let is_post = config.method.trim().eq_ignore_ascii_case("POST");
    let mut req = if is_post {
        client.post(url)
    } else {
        client.get(url)
    };

    for (k, v) in &config.extra_headers {
        let k = k.trim();
        if !k.is_empty() {
            req = req.header(k, v.trim());
        }
    }

    if let Some(sec) = secret.filter(|s| !s.is_empty()) {
        match config.auth_mode {
            CustomApiAuthMode::Bearer => {
                req = req.bearer_auth(sec);
            }
            CustomApiAuthMode::Header => {
                if let Some(name) = config
                    .auth_param_name
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    req = req.header(name, sec);
                }
            }
            CustomApiAuthMode::None | CustomApiAuthMode::Query => {}
        }
    }

    if is_post {
        if let Some(tpl) = config
            .body_template
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            let body = render_body_template(tpl, hint, secret);
            req = req
                .header(reqwest::header::CONTENT_TYPE, "application/json")
                .body(body);
        }
    }

    let response = req.send().await.map_err(http::network)?;
    let status = response.status();
    if status.as_u16() == 404 {
        return Ok(None);
    }
    if !status.is_success() {
        return Err(http::status(status.as_u16(), "自定义元数据 API"));
    }
    if let Some(len) = response.content_length() {
        if len as usize > MAX_TEXT_BODY {
            return Err(LekisError::invalid("自定义 API 响应超过 2 MiB 限制"));
        }
    }
    let bytes = response.bytes().await.map_err(http::network)?;
    if bytes.len() > MAX_TEXT_BODY {
        return Err(LekisError::invalid("自定义 API 响应超过 2 MiB 限制"));
    }
    let text = String::from_utf8(bytes.to_vec())
        .map_err(|_| LekisError::new(ErrorCode::Decode, "自定义 API 响应不是有效 UTF-8 文本"))?;
    Ok(Some(text))
}

/// 用户自定义 HTTP API 封面提供方。
pub struct CustomArtworkApiProvider {
    config: CustomEnrichApiConfig,
    secret: Option<String>,
    provider_id: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl CustomArtworkApiProvider {
    /// 根据配置与可选密钥构造封面提供方。
    pub fn new(config: CustomEnrichApiConfig, secret: Option<String>) -> Result<Self> {
        validate_custom_api_config(&config)?;
        if config.kind != CustomApiKind::Artwork {
            return Err(LekisError::invalid("配置类型不是封面源"));
        }
        let provider_id = config.provider_id();
        Ok(Self {
            config,
            secret,
            provider_id,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(250)),
            cache: TtlCache::new(),
        })
    }
}

/// 构造用于安全落盘/展示的脱敏直出封面 URL（绝不内嵌 `{api_key}` 或 `Query` 凭据）。
pub fn build_redacted_direct_image_url(
    config: &CustomEnrichApiConfig,
    hint: &TrackHint,
) -> Result<String> {
    let url = render_url_template(&config.url_template, hint, None)?;
    Ok(url.to_string())
}

/// 若给定 URL 中意外包含原始或 URL 编码后的密钥，将其脱敏替换，避免明文落盘。
pub fn redact_secret_from_url(url: &str, secret: Option<&str>) -> String {
    let Some(sec) = secret.filter(|s| !s.is_empty()) else {
        return url.to_string();
    };
    let encoded = encode_url_part(sec);
    let mut out = url.replace(sec, "[REDACTED]");
    if encoded != sec {
        out = out.replace(&encoded, "[REDACTED]");
    }
    out
}

/// 使用完整自定义 API 鉴权配置（`Bearer` / `Header` / `Query` / `{api_key}` / `extra_headers` / `POST` body）
/// 拉取 `DirectImage` 封面字节，并流式限制最大图片体积。
pub async fn fetch_custom_direct_image(
    config: &CustomEnrichApiConfig,
    secret: Option<&str>,
    hint: &TrackHint,
) -> Result<Vec<u8>> {
    validate_custom_api_config(config)?;
    let client = http::client()?;
    let mut url = render_url_template(&config.url_template, hint, secret)?;
    if config.auth_mode == CustomApiAuthMode::Query {
        if let (Some(param), Some(sec)) = (
            config
                .auth_param_name
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty()),
            secret.filter(|s| !s.is_empty()),
        ) {
            url.query_pairs_mut().append_pair(param, sec);
        }
    }

    let is_post = config.method.trim().eq_ignore_ascii_case("POST");
    let mut req = if is_post {
        client.post(url)
    } else {
        client.get(url)
    };
    for (k, v) in &config.extra_headers {
        let k = k.trim();
        if !k.is_empty() {
            req = req.header(k, v.trim());
        }
    }
    if let Some(sec) = secret.filter(|s| !s.is_empty()) {
        match config.auth_mode {
            CustomApiAuthMode::Bearer => {
                req = req.bearer_auth(sec);
            }
            CustomApiAuthMode::Header => {
                if let Some(name) = config
                    .auth_param_name
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    req = req.header(name, sec);
                }
            }
            CustomApiAuthMode::None | CustomApiAuthMode::Query => {}
        }
    }
    if is_post {
        if let Some(tpl) = config
            .body_template
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            let body = render_body_template(tpl, hint, secret);
            req = req
                .header(reqwest::header::CONTENT_TYPE, "application/json")
                .body(body);
        }
    }

    let mut response = req.send().await.map_err(http::network)?;
    let status = response.status();
    if !status.is_success() {
        return Err(http::status(status.as_u16(), "自定义封面 API"));
    }
    if let Some(len) = response.content_length() {
        if len as usize > crate::artwork_ingest::MAX_IMAGE_BYTES {
            return Err(LekisError::invalid(format!(
                "封面太大（{len} 字节），超过上限 {}",
                crate::artwork_ingest::MAX_IMAGE_BYTES
            )));
        }
    }
    if let Some(kind) = response
        .headers()
        .get(reqwest::header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
    {
        if !kind.starts_with("image/") && !kind.starts_with("application/octet-stream") {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("自定义封面 API 返回的不是图片：{kind}"),
            ));
        }
    }
    let mut bytes = Vec::with_capacity(
        response
            .content_length()
            .map(|n| (n as usize).min(crate::artwork_ingest::MAX_IMAGE_BYTES))
            .unwrap_or(0),
    );
    while let Some(chunk) = response.chunk().await.map_err(http::network)? {
        if bytes.len().saturating_add(chunk.len()) > crate::artwork_ingest::MAX_IMAGE_BYTES {
            return Err(LekisError::invalid(format!(
                "封面太大（超过上限 {} 字节）",
                crate::artwork_ingest::MAX_IMAGE_BYTES
            )));
        }
        bytes.extend_from_slice(&chunk);
    }
    if bytes.is_empty() {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "自定义封面 API 响应为空",
        ));
    }
    Ok(bytes)
}

#[async_trait]
impl ArtworkProvider for CustomArtworkApiProvider {
    fn name(&self) -> &str {
        &self.provider_id
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        if hint.title.trim().is_empty() && hint.album.is_none() {
            return Ok(Vec::new());
        }
        let key = album_cache_key(&self.provider_id, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }
        let confidence = self.config.confidence.clamp(0.55, 0.95);
        let candidates = match self.config.response_mode {
            CustomApiResponseMode::DirectImage => {
                // 不把 `{api_key}` 或 `Query` 密钥写入候选 URL（避免明文落盘至 `enrich_candidate.payload_json`）；
                // 实际拉图由 `fetch_custom_direct_image` 携带完整 `Bearer`/`Header`/`Query` 凭据执行。
                let redacted_url = build_redacted_direct_image_url(&self.config, hint)?;
                vec![Candidate {
                    payload: ArtworkPayload {
                        url: redacted_url,
                        width: None,
                        height: None,
                    },
                    source: self.provider_id.clone(),
                    matched: hint.clone(),
                    provider_confidence: confidence,
                }]
            }
            CustomApiResponseMode::JsonPath => {
                let Some(body) = execute_custom_request(
                    &self.client,
                    &self.limiter,
                    &self.config,
                    self.secret.as_deref(),
                    hint,
                )
                .await?
                else {
                    self.cache.insert(key, Vec::new());
                    return Ok(Vec::new());
                };
                let value: serde_json::Value = serde_json::from_str(&body).map_err(|e| {
                    LekisError::new(
                        ErrorCode::Decode,
                        format!("自定义封面 API JSON 解析失败：{e}"),
                    )
                })?;
                let path_spec = self.config.response_path.as_deref().unwrap_or("");
                extract_json_strings(&value, path_spec)
                    .into_iter()
                    .filter(|u| {
                        reqwest::Url::parse(u)
                            .is_ok_and(|parsed| matches!(parsed.scheme(), "http" | "https"))
                    })
                    .take(MAX_CANDIDATES)
                    .map(|url| Candidate {
                        payload: ArtworkPayload {
                            url,
                            width: None,
                            height: None,
                        },
                        source: self.provider_id.clone(),
                        matched: hint.clone(),
                        provider_confidence: confidence,
                    })
                    .collect()
            }
            CustomApiResponseMode::PlainText => Vec::new(),
        };
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

/// 用户自定义 HTTP API 歌词提供方。
pub struct CustomLyricsApiProvider {
    config: CustomEnrichApiConfig,
    secret: Option<String>,
    provider_id: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    cache: TtlCache<Vec<Candidate<LyricsPayload>>>,
}

impl CustomLyricsApiProvider {
    /// 根据配置与可选密钥构造歌词提供方。
    pub fn new(config: CustomEnrichApiConfig, secret: Option<String>) -> Result<Self> {
        validate_custom_api_config(&config)?;
        if config.kind != CustomApiKind::Lyrics {
            return Err(LekisError::invalid("配置类型不是歌词源"));
        }
        let provider_id = config.provider_id();
        Ok(Self {
            config,
            secret,
            provider_id,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(250)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl LyricsProvider for CustomLyricsApiProvider {
    fn name(&self) -> &str {
        &self.provider_id
    }

    async fn find_lyrics(&self, hint: &TrackHint) -> Result<Vec<Candidate<LyricsPayload>>> {
        if hint.title.trim().is_empty() {
            return Ok(Vec::new());
        }
        let key = cache_key(&self.provider_id, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }
        let Some(body) = execute_custom_request(
            &self.client,
            &self.limiter,
            &self.config,
            self.secret.as_deref(),
            hint,
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let confidence = self.config.confidence.clamp(0.55, 0.95);
        let texts = match self.config.response_mode {
            CustomApiResponseMode::PlainText => {
                let trimmed = body.trim();
                if trimmed.is_empty() {
                    Vec::new()
                } else {
                    vec![trimmed.to_string()]
                }
            }
            CustomApiResponseMode::JsonPath => {
                let value: serde_json::Value = serde_json::from_str(&body).map_err(|e| {
                    LekisError::new(
                        ErrorCode::Decode,
                        format!("自定义歌词 API JSON 解析失败：{e}"),
                    )
                })?;
                let path_spec = self.config.response_path.as_deref().unwrap_or("");
                extract_json_strings(&value, path_spec)
            }
            CustomApiResponseMode::DirectImage => Vec::new(),
        };

        let candidates: Vec<Candidate<LyricsPayload>> = texts
            .into_iter()
            .take(MAX_CANDIDATES)
            .map(|content| {
                let format = if content.contains("<tt ") && content.contains("</tt>") {
                    LyricsFormat::Ttml
                } else if has_lyric_timestamp(&content) {
                    LyricsFormat::Lrc
                } else {
                    LyricsFormat::Plain
                };
                Candidate {
                    payload: LyricsPayload { format, content },
                    source: self.provider_id.clone(),
                    matched: hint.clone(),
                    provider_confidence: confidence,
                }
            })
            .collect();

        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    #[test]
    fn extracts_json_paths_with_indices_wildcards_and_fallbacks() {
        let json: serde_json::Value = serde_json::json!({
            "data": {
                "items": [
                    { "cover": "https://cdn.example.com/1.jpg" },
                    { "cover": "https://cdn.example.com/2.jpg" }
                ],
                "plainLyrics": "hello line"
            }
        });
        assert_eq!(
            extract_json_strings(&json, "data.items[0].cover"),
            vec!["https://cdn.example.com/1.jpg"]
        );
        assert_eq!(
            extract_json_strings(&json, "data.items.1.cover"),
            vec!["https://cdn.example.com/2.jpg"]
        );
        assert_eq!(
            extract_json_strings(&json, "data.items[*].cover"),
            vec![
                "https://cdn.example.com/1.jpg",
                "https://cdn.example.com/2.jpg"
            ]
        );
        assert_eq!(
            extract_json_strings(&json, "data.syncedLyrics,data.plainLyrics"),
            vec!["hello line"]
        );
    }

    #[test]
    fn validates_custom_api_config_safely() {
        let mut cfg = CustomEnrichApiConfig {
            id: "my_cover_api".into(),
            name: "My Cover API".into(),
            kind: CustomApiKind::Artwork,
            enabled: true,
            method: "GET".into(),
            url_template: "https://api.example.com/cover?album={album}&artist={artist}".into(),
            body_template: None,
            auth_mode: CustomApiAuthMode::Header,
            auth_param_name: Some("X-API-Key".into()),
            extra_headers: BTreeMap::new(),
            response_mode: CustomApiResponseMode::JsonPath,
            response_path: Some("data.cover".into()),
            confidence: 0.9,
        };
        assert!(validate_custom_api_config(&cfg).is_ok());

        cfg.url_template = "file:///etc/passwd".into();
        assert!(validate_custom_api_config(&cfg).is_err());

        cfg.url_template = "https://api.example.com/cover".into();
        cfg.id = "bad id/path".into();
        assert!(validate_custom_api_config(&cfg).is_err());
    }

    #[test]
    fn json_escape_inner_preserves_embedded_quotes_in_body_template() {
        let hint = TrackHint {
            title: "\"Heroes\"".into(),
            artists: vec!["David Bowie".into()],
            ..Default::default()
        };
        let rendered =
            render_body_template(r#"{"title":"{title}","artist":"{artist}"}"#, &hint, None);
        let parsed: serde_json::Value = serde_json::from_str(&rendered).unwrap();
        assert_eq!(parsed["title"], "\"Heroes\"");
        assert_eq!(parsed["artist"], "David Bowie");
    }

    #[tokio::test]
    async fn direct_image_candidate_redacts_api_key_from_url() {
        let cfg = CustomEnrichApiConfig {
            id: "direct_secret".into(),
            name: "Direct Secret".into(),
            kind: CustomApiKind::Artwork,
            enabled: true,
            method: "GET".into(),
            url_template: "https://api.example.com/cover?t={title}&k={api_key}".into(),
            body_template: None,
            auth_mode: CustomApiAuthMode::Query,
            auth_param_name: Some("token".into()),
            extra_headers: BTreeMap::new(),
            response_mode: CustomApiResponseMode::DirectImage,
            response_path: None,
            confidence: 0.75,
        };
        let provider = CustomArtworkApiProvider::new(cfg, Some("super-secret-key".into())).unwrap();
        let hint = TrackHint {
            title: "Song".into(),
            ..Default::default()
        };
        let candidates = provider.find_artwork(&hint).await.unwrap();
        assert_eq!(candidates.len(), 1);
        assert!(!candidates[0].payload.url.contains("super-secret-key"));
    }
}
