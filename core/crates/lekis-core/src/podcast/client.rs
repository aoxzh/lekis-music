//! 播客 HTTP 客户端与 Apple Podcasts 目录解析。

use super::feed::parse_feed;
use super::util::{nonempty, validate_http_url};
use super::{
    DirectoryPodcast, ParsedFeed, CONNECT_TIMEOUT, DIRECTORY_TIMEOUT, FEED_TIMEOUT, ITUNES_BASE,
    MAX_FEED_BYTES, PODCAST_DIRECTORY_MAX, USER_AGENT,
};
use lekis_types::{ErrorCode, LekisError, PodcastEpisodeId, Result};
use serde::Deserialize;
use std::collections::HashSet;
use std::sync::Mutex;
use std::time::Duration;

// ---------------------------------------------------------------------------
// HTTP 客户端
// ---------------------------------------------------------------------------

/// 播客网络客户端（目录 + RSS）及实例级离线清理队列。
pub(crate) struct PodcastClient {
    pub(super) client: reqwest::Client,
    itunes_base: String,
    /// 等待当前播客单集停止/切歌后再自动删除离线文件的队列（避免在 Windows 播放中直接 unlink 导致文件锁孤儿）。
    pending_auto_delete: Mutex<HashSet<PodcastEpisodeId>>,
}

impl PodcastClient {
    pub(crate) fn new() -> Result<Self> {
        Self::with_base(ITUNES_BASE.to_string())
    }

    /// 指定目录地址（测试注入本地 HTTP 服务）。
    pub(crate) fn with_base(itunes_base: String) -> Result<Self> {
        let client = reqwest::Client::builder()
            .connect_timeout(CONNECT_TIMEOUT)
            .user_agent(USER_AGENT)
            .redirect(reqwest::redirect::Policy::limited(8))
            .build()
            .map_err(|e| {
                LekisError::new(
                    ErrorCode::Network,
                    format!("cannot build podcast client: {e}"),
                )
            })?;
        Ok(Self {
            client,
            itunes_base: itunes_base.trim_end_matches('/').to_string(),
            pending_auto_delete: Mutex::new(HashSet::new()),
        })
    }

    pub(super) fn schedule_pending_auto_delete(&self, id: PodcastEpisodeId) {
        if let Ok(mut set) = self.pending_auto_delete.lock() {
            set.insert(id);
        }
    }

    pub(super) fn cancel_pending_auto_delete(&self, id: PodcastEpisodeId) {
        if let Ok(mut set) = self.pending_auto_delete.lock() {
            set.remove(&id);
        }
    }

    pub(super) fn snapshot_pending_auto_deletes(
        &self,
        active_episode: Option<PodcastEpisodeId>,
        active_released: bool,
    ) -> Vec<PodcastEpisodeId> {
        let Ok(set) = self.pending_auto_delete.lock() else {
            return Vec::new();
        };
        set.iter()
            .copied()
            .filter(|id| active_released || Some(*id) != active_episode)
            .collect()
    }

    /// 关键词搜索。
    pub(crate) async fn search(
        &self,
        term: &str,
        country: &str,
        limit: u32,
    ) -> Result<Vec<DirectoryPodcast>> {
        let query = {
            let mut ser = url::form_urlencoded::Serializer::new(String::new());
            ser.append_pair("media", "podcast");
            ser.append_pair("entity", "podcast");
            ser.append_pair("term", term.trim());
            ser.append_pair("limit", &limit.clamp(1, PODCAST_DIRECTORY_MAX).to_string());
            if let Some(country) = clean_country(country) {
                ser.append_pair("country", &country);
            }
            ser.finish()
        };
        let url = format!("{}/search?{query}", self.itunes_base);
        let body = self.get_text(&url, DIRECTORY_TIMEOUT).await?;
        parse_itunes_results(&body)
    }

    /// 分地区排行榜（可按 Apple 分类 ID 过滤）。
    pub(crate) async fn top(
        &self,
        country: &str,
        genre_id: Option<u32>,
        limit: u32,
    ) -> Result<Vec<DirectoryPodcast>> {
        let country = clean_country(country).unwrap_or_else(|| "us".to_string());
        let limit = limit.clamp(1, PODCAST_DIRECTORY_MAX);
        let genre = genre_id.map(|g| format!("/genre={g}")).unwrap_or_default();
        let url = format!(
            "{}/{country}/rss/toppodcasts/limit={limit}{genre}/json",
            self.itunes_base
        );
        let body = self.get_text(&url, DIRECTORY_TIMEOUT).await?;
        parse_itunes_top(&body)
    }

    /// 按目录 ID 取 RSS 地址。
    pub(crate) async fn lookup(&self, itunes_id: i64) -> Result<DirectoryPodcast> {
        let url = format!("{}/lookup?id={itunes_id}&entity=podcast", self.itunes_base);
        let body = self.get_text(&url, DIRECTORY_TIMEOUT).await?;
        parse_itunes_results(&body)?
            .into_iter()
            .find(|p| p.itunes_id == Some(itunes_id) && p.feed_url.is_some())
            .ok_or_else(|| {
                LekisError::not_found(format!(
                    "podcast {itunes_id} has no public RSS feed in the Apple directory"
                ))
            })
    }

    /// 抓取并解析 RSS。
    pub(crate) async fn fetch_feed(&self, feed_url: &str) -> Result<ParsedFeed> {
        let body = self.get_text(feed_url, FEED_TIMEOUT).await?;
        parse_feed(&body, feed_url)
    }

    async fn get_text(&self, url: &str, timeout: Duration) -> Result<String> {
        let mut response = self
            .client
            .get(url)
            .timeout(timeout)
            .send()
            .await
            .map_err(|e| {
                LekisError::new(ErrorCode::Network, format!("request {url} failed: {e}"))
            })?;
        let status = response.status();
        if !status.is_success() {
            return Err(LekisError::new(
                match status.as_u16() {
                    429 => ErrorCode::RateLimited,
                    404 | 410 => ErrorCode::NotFound,
                    _ => ErrorCode::Network,
                },
                format!("request {url} returned HTTP {status}"),
            ));
        }
        let content_type_charset = response
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            .and_then(extract_http_charset);
        if response
            .content_length()
            .is_some_and(|len| len as usize > MAX_FEED_BYTES)
        {
            return Err(LekisError::invalid(format!("{url} is too large")));
        }
        let mut body = Vec::new();
        while let Some(chunk) = tokio::time::timeout(timeout, response.chunk())
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, format!("read {url} timed out")))?
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("read {url} failed: {e}")))?
        {
            if body.len() + chunk.len() > MAX_FEED_BYTES {
                return Err(LekisError::invalid(format!("{url} is too large")));
            }
            body.extend_from_slice(&chunk);
        }
        Ok(decode_text_bytes(&body, content_type_charset.as_deref()))
    }
}

/// 从 `Content-Type: application/xml; charset=Shift_JIS` 中提取 `charset` 参数。
fn extract_http_charset(content_type: &str) -> Option<String> {
    for part in content_type.split(';').skip(1) {
        let trimmed = part.trim();
        if let Some((k, v)) = trimmed.split_once('=') {
            if k.trim().eq_ignore_ascii_case("charset") {
                let cleaned = v.trim().trim_matches('"').trim_matches('\'').trim();
                if !cleaned.is_empty() {
                    return Some(cleaned.to_string());
                }
            }
        }
    }
    None
}

/// 从 XML 头部 `<?xml version="1.0" encoding="..."?>` 中提取编码声明。
fn extract_xml_prolog_encoding(bytes: &[u8]) -> Option<String> {
    let prefix = &bytes[..bytes.len().min(256)];
    let text = String::from_utf8_lossy(prefix);
    let trimmed = text.trim_start_matches('\u{feff}').trim_start();
    let prolog_end = trimmed.find("?>")?;
    let prolog = &trimmed[..prolog_end];
    if !prolog.starts_with("<?xml") {
        return None;
    }
    let lower = prolog.to_ascii_lowercase();
    let idx = lower.find("encoding")?;
    let after = prolog[idx + "encoding".len()..].trim_start();
    let after = after.strip_prefix('=')?.trim_start();
    let quote = after.chars().next()?;
    if quote != '"' && quote != '\'' {
        return None;
    }
    let rest = &after[1..];
    let end = rest.find(quote)?;
    let enc = rest[..end].trim();
    (!enc.is_empty()).then(|| enc.to_string())
}

/// 按 BOM、HTTP `Content-Type` 或 XML `encoding="..."` 解码可能非 UTF-8 的 RSS/Atom 文本。
pub(super) fn decode_text_bytes(bytes: &[u8], http_charset: Option<&str>) -> String {
    if let Some((enc, bom_len)) = encoding_rs::Encoding::for_bom(bytes) {
        let (decoded, _, _) = enc.decode(&bytes[bom_len..]);
        return decoded.into_owned();
    }
    let declared = http_charset
        .map(str::to_string)
        .or_else(|| extract_xml_prolog_encoding(bytes));
    if let Some(label) = declared {
        if let Some(enc) = encoding_rs::Encoding::for_label(label.as_bytes()) {
            let (decoded, _, _) = enc.decode(bytes);
            return decoded.into_owned();
        }
    }
    if let Ok(utf8) = std::str::from_utf8(bytes) {
        return utf8.to_string();
    }
    String::from_utf8_lossy(bytes).into_owned()
}

fn clean_country(country: &str) -> Option<String> {
    let c = country.trim().to_ascii_lowercase();
    (c.len() == 2 && c.chars().all(|ch| ch.is_ascii_alphabetic())).then_some(c)
}

// ---------------------------------------------------------------------------
// Apple 目录 JSON
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct ItunesResults {
    #[serde(default)]
    results: Vec<ItunesItem>,
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ItunesItem {
    #[serde(default)]
    kind: Option<String>,
    #[serde(default)]
    collection_id: Option<i64>,
    #[serde(default)]
    track_id: Option<i64>,
    #[serde(default)]
    collection_name: Option<String>,
    #[serde(default)]
    track_name: Option<String>,
    #[serde(default)]
    artist_name: Option<String>,
    #[serde(default)]
    feed_url: Option<String>,
    #[serde(default)]
    artwork_url600: Option<String>,
    #[serde(default)]
    artwork_url100: Option<String>,
    #[serde(default)]
    primary_genre_name: Option<String>,
    #[serde(default)]
    track_count: Option<i64>,
}

/// 解析 `/search` 和 `/lookup` 的 JSON。
pub fn parse_itunes_results(json: &str) -> Result<Vec<DirectoryPodcast>> {
    let parsed: ItunesResults = serde_json::from_str(json)
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("invalid iTunes JSON: {e}")))?;
    let mut seen = std::collections::HashSet::new();
    Ok(parsed
        .results
        .into_iter()
        .filter(|item| item.kind.as_deref().is_none_or(|k| k == "podcast"))
        .filter_map(|item| {
            let title = nonempty(item.collection_name.or(item.track_name))?;
            let itunes_id = item.collection_id.or(item.track_id);
            let feed_url = item.feed_url.and_then(|u| validate_http_url(&u).ok());
            let key = itunes_id
                .map(|id| format!("id:{id}"))
                .or_else(|| feed_url.clone())
                .unwrap_or_else(|| title.clone());
            if !seen.insert(key) {
                return None;
            }
            Some(DirectoryPodcast {
                itunes_id,
                title,
                author: nonempty(item.artist_name),
                artwork_url: nonempty(item.artwork_url600.or(item.artwork_url100))
                    .and_then(|u| validate_http_url(&u).ok()),
                feed_url,
                genre: nonempty(item.primary_genre_name),
                episode_count: item.track_count.filter(|c| *c > 0).map(|c| c as u32),
                local_id: None,
                subscribed: false,
            })
        })
        .collect())
}

/// 解析旧版 iTunes RSS 排行榜 JSON（`/{cc}/rss/toppodcasts/.../json`）。
///
/// 结构是 Atom 转出来的：`feed.entry[]`，值都包在 `{"label": ...}` 里；
/// 只有一条时 `entry` 是对象而不是数组。
pub fn parse_itunes_top(json: &str) -> Result<Vec<DirectoryPodcast>> {
    let root: serde_json::Value = serde_json::from_str(json)
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("invalid iTunes JSON: {e}")))?;
    let entries = match root.pointer("/feed/entry") {
        Some(serde_json::Value::Array(items)) => items.clone(),
        Some(item @ serde_json::Value::Object(_)) => vec![item.clone()],
        _ => Vec::new(),
    };
    let label = |v: &serde_json::Value, path: &str| -> Option<String> {
        v.pointer(path)
            .and_then(|l| l.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
    };
    Ok(entries
        .iter()
        .filter_map(|entry| {
            let title = label(entry, "/im:name/label")?;
            let itunes_id = label(entry, "/id/attributes/im:id").and_then(|s| s.parse().ok());
            let artwork = entry
                .pointer("/im:image")
                .and_then(|v| v.as_array())
                .and_then(|images| images.last())
                .and_then(|img| img.pointer("/label"))
                .and_then(|l| l.as_str())
                .map(upscale_artwork)
                .and_then(|u| validate_http_url(&u).ok());
            Some(DirectoryPodcast {
                itunes_id,
                title,
                author: label(entry, "/im:artist/label"),
                artwork_url: artwork,
                feed_url: None,
                genre: label(entry, "/category/attributes/label"),
                episode_count: None,
                local_id: None,
                subscribed: false,
            })
        })
        .collect())
}

/// Apple 的缩略图地址里带尺寸（`.../170x170bb.png`），换成 600px。
fn upscale_artwork(url: &str) -> String {
    if let Some((head, tail)) = url.rsplit_once('/') {
        if let Some((size, ext)) = tail.split_once("bb.") {
            if size.contains('x') && size.split('x').all(|n| n.parse::<u32>().is_ok()) {
                return format!("{head}/600x600bb.{ext}");
            }
        }
    }
    url.to_string()
}
