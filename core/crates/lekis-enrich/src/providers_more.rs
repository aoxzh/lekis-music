//! 更多内置专辑封面与歌词提供方（免 Key 扩展 + 用户自带 API Key 官方源）。
//!
//! | 提供方 | 类型 | 认证 | 说明 |
//! |---|---|---|---|
//! | [`QqMusicArtwork`] | 封面 | 免 Key | QQ 音乐 800×800 专辑封面，华语/日韩/ACG 命中快 |
//! | [`KugouArtwork`] | 封面 | 免 Key | 酷狗专辑检索封面，国内直连快 |
//! | [`TheAudioDbArtwork`] | 封面 | 默认免 Key（可填 Patreon Key） | Jellyfin 常用开源音乐库高清专辑封面 |
//! | [`LastFmArtwork`] | 封面 | 用户 API Key | Last.fm `album.getinfo` / `album.search` |
//! | [`DiscogsArtwork`] | 封面 | 用户 Personal Token | Discogs 黑胶 / CD / 古典 / 独立发行封面 |
//! | [`FanartTvArtwork`] | 封面 | 用户 API Key | Jellyfin 标配高清专辑封面（按 MBID） |
//! | [`VocaDbLyrics`] | 歌词 | 免 Key | VocaDB 公开歌曲歌词（Vocaloid / 同人 / ACG） |
//! | [`KuwoLyrics`] | 歌词 | 免 Key | 酷我公开同步歌词（LRC） |
//! | [`MusixmatchLyrics`] | 歌词 | 用户 API Key | Musixmatch 官方歌词匹配 API |

use crate::cache::{album_cache_key, cache_key, TtlCache};
use crate::http;
use crate::providers::{clean_acg_query, has_lyric_timestamp, lyrics_matching};
use crate::scoring::score_match;
use crate::throttle::{Backoff, RateLimiter};
use crate::{ArtworkPayload, ArtworkProvider, Candidate, LyricsPayload, LyricsProvider, TrackHint};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, LyricsFormat, Result};
use serde::Deserialize;
use std::time::Duration;

const MAX_CANDIDATES: usize = 5;
const INLINE_BACKOFF_CAP: Duration = Duration::from_millis(1500);
const QQ_HEADERS: &[(&str, &str)] = &[("Referer", "https://y.qq.com/")];
const KUWO_HEADERS: &[(&str, &str)] = &[("Referer", "https://m.kuwo.cn/")];

fn decode(e: serde_json::Error) -> LekisError {
    LekisError::new(ErrorCode::Decode, format!("提供方响应解析失败：{e}"))
}

fn as_confidence(score: f64) -> f32 {
    (score as f32).clamp(0.0, 1.0)
}

fn first_artist(hint: &TrackHint) -> &str {
    hint.artists
        .iter()
        .map(String::as_str)
        .map(str::trim)
        .find(|s| !s.is_empty())
        .unwrap_or("")
}

fn to_https(url: &str) -> String {
    if let Some(rest) = url.strip_prefix("http://") {
        format!("https://{rest}")
    } else {
        url.to_string()
    }
}

fn sort_and_filter<T>(mut candidates: Vec<Candidate<T>>, hint: &TrackHint) -> Vec<Candidate<T>> {
    candidates.sort_by(|a, b| b.provider_confidence.total_cmp(&a.provider_confidence));
    if !hint.title.trim().is_empty() {
        candidates.retain(|c| c.provider_confidence >= crate::REVIEW_THRESHOLD);
    }
    candidates.truncate(MAX_CANDIDATES);
    candidates
}

fn album_match_hint(hint: &TrackHint) -> TrackHint {
    TrackHint {
        title: hint
            .album
            .clone()
            .filter(|a| !a.trim().is_empty())
            .unwrap_or_else(|| hint.title.clone()),
        artists: hint.artists.clone(),
        album: hint.album.clone(),
        duration_ms: 0,
        mbid_recording: None,
        mbid_release: None,
    }
}

async fn fetch_with_headers(
    client: &reqwest::Client,
    limiter: &RateLimiter,
    backoff: &Backoff,
    url: reqwest::Url,
    headers: &[(&str, &str)],
    what: &str,
) -> Result<Option<String>> {
    limiter.acquire().await;
    match http::get_text_with_headers(client, url, headers, what).await {
        Ok(body) => {
            backoff.reset();
            Ok(body)
        }
        Err(error) => {
            if matches!(error.code, ErrorCode::RateLimited | ErrorCode::Network) {
                let delay = backoff.record_failure().min(INLINE_BACKOFF_CAP);
                tracing::warn!(
                    target: "lekis_enrich::providers_more",
                    provider = what,
                    failures = backoff.failures(),
                    delay_ms = delay.as_millis() as u64,
                    "提供方请求失败，短暂退避"
                );
                tokio::time::sleep(delay).await;
            }
            Err(error)
        }
    }
}

// ============================================================================
// QQ 音乐专辑封面（免 Key，800×800）
// ============================================================================

/// QQ 音乐公开检索封面提供方（免 Key，国内直连快，华语 / 日韩 / ACG 命中率高）。
pub struct QqMusicArtwork {
    base_url: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl QqMusicArtwork {
    /// 官方公开检索地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://c.y.qq.com";

    /// 使用默认地址创建。
    pub fn new() -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL)
    }

    /// 使用自定义地址创建（测试 / 代理）。
    pub fn with_base_url(base_url: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        if base_url.is_empty() {
            return Err(LekisError::invalid("QQ 音乐地址为空"));
        }
        Ok(Self {
            base_url,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(500)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl ArtworkProvider for QqMusicArtwork {
    fn name(&self) -> &str {
        "qqmusic"
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        let target = hint
            .album
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| hint.title.trim());
        let cleaned = clean_acg_query(target);
        let q_title = if cleaned.is_empty() {
            target
        } else {
            cleaned.as_str()
        };
        let query = format!("{q_title} {}", first_artist(hint))
            .trim()
            .to_string();
        if query.is_empty() {
            return Ok(Vec::new());
        }
        let key = album_cache_key(&format!("{}/qq-album", self.base_url), hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(&self.base_url, "/soso/fcgi-bin/client_search_cp")?;
        url.query_pairs_mut()
            .append_pair("w", &query)
            .append_pair("format", "json")
            .append_pair("p", "1")
            .append_pair("n", "6");
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            QQ_HEADERS,
            "QQMusic /client_search_cp (artwork)",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_qq_artwork(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_qq_artwork(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<ArtworkPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        data: Option<Data>,
    }
    #[derive(Deserialize)]
    struct Data {
        #[serde(default)]
        song: Option<SongList>,
    }
    #[derive(Deserialize)]
    struct SongList {
        #[serde(default)]
        list: Vec<Song>,
    }
    #[derive(Deserialize)]
    struct Song {
        #[serde(default)]
        songname: String,
        #[serde(default)]
        albumname: String,
        #[serde(default)]
        albummid: String,
        #[serde(default)]
        interval: u64,
        #[serde(default)]
        singer: Vec<Singer>,
    }
    #[derive(Deserialize)]
    struct Singer {
        #[serde(default)]
        name: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let songs = resp
        .data
        .and_then(|d| d.song)
        .map(|s| s.list)
        .unwrap_or_default();
    let album_hint = album_match_hint(hint);
    let mut seen_mids = std::collections::HashSet::new();
    let mut out = Vec::new();
    for song in songs {
        let mid = song.albummid.trim();
        if mid.is_empty()
            || !mid.chars().all(|c| c.is_ascii_alphanumeric())
            || !seen_mids.insert(mid.to_string())
        {
            continue;
        }
        let artist_name = song
            .singer
            .into_iter()
            .map(|s| s.name)
            .filter(|n| !n.trim().is_empty())
            .collect::<Vec<_>>()
            .join(" / ");
        let album_opt = (!song.albumname.trim().is_empty()).then(|| song.albumname.clone());
        let duration_ms = song.interval.saturating_mul(1000);
        // 同时按曲目和专辑打分取高者（支持按专辑名搜索也支持单曲名搜索）。
        let track_score = score_match(
            hint,
            &song.songname,
            &artist_name,
            album_opt.as_deref(),
            duration_ms,
        );
        let album_score = album_opt
            .as_deref()
            .map(|alb| score_match(&album_hint, alb, &artist_name, Some(alb), 0))
            .unwrap_or(0.0);
        let confidence = as_confidence(track_score.max(album_score));
        let url = format!("https://y.gtimg.cn/music/photo_new/T002R800x800M000{mid}.jpg");
        out.push(Candidate {
            payload: ArtworkPayload {
                url,
                width: Some(800),
                height: Some(800),
            },
            source: source.to_string(),
            matched: TrackHint {
                title: song.songname,
                artists: if artist_name.is_empty() {
                    Vec::new()
                } else {
                    vec![artist_name]
                },
                album: album_opt,
                duration_ms,
                mbid_recording: None,
                mbid_release: None,
            },
            provider_confidence: confidence,
        });
    }
    Ok(sort_and_filter(out, hint))
}

// ============================================================================
// 酷狗专辑封面（免 Key）
// ============================================================================

/// 酷狗公开专辑搜索封面提供方（免 Key，国内直连快）。
pub struct KugouArtwork {
    base_url: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl KugouArtwork {
    /// 官方公开专辑搜索地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://mobilecdn.kugou.com";

    /// 使用默认地址创建。
    pub fn new() -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL)
    }

    /// 使用自定义地址创建。
    pub fn with_base_url(base_url: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        if base_url.is_empty() {
            return Err(LekisError::invalid("酷狗地址为空"));
        }
        Ok(Self {
            base_url,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(600)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl ArtworkProvider for KugouArtwork {
    fn name(&self) -> &str {
        "kugou"
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        let target = hint
            .album
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| hint.title.trim());
        let cleaned = clean_acg_query(target);
        let q_title = if cleaned.is_empty() {
            target
        } else {
            cleaned.as_str()
        };
        let query = format!("{q_title} {}", first_artist(hint))
            .trim()
            .to_string();
        if query.is_empty() {
            return Ok(Vec::new());
        }
        let key = album_cache_key(&format!("{}/kugou-album", self.base_url), hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(&self.base_url, "/api/v3/search/album")?;
        url.query_pairs_mut()
            .append_pair("keyword", &query)
            .append_pair("page", "1")
            .append_pair("pagesize", "6");
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &[],
            "KuGou /api/v3/search/album",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_kugou_artwork(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_kugou_artwork(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<ArtworkPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        data: Option<Data>,
    }
    #[derive(Deserialize)]
    struct Data {
        #[serde(default)]
        info: Vec<AlbumItem>,
    }
    #[derive(Deserialize)]
    struct AlbumItem {
        #[serde(default)]
        albumname: String,
        #[serde(default)]
        singername: String,
        #[serde(default)]
        imgurl: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let items = resp.data.map(|d| d.info).unwrap_or_default();
    let album_hint = album_match_hint(hint);
    let mut out = Vec::new();
    for item in items {
        let raw = item.imgurl.trim();
        if raw.is_empty() {
            continue;
        }
        let img = to_https(&raw.replace("{size}", "400"));
        if !img.starts_with("https://") {
            continue;
        }
        let confidence = as_confidence(score_match(
            &album_hint,
            &item.albumname,
            &item.singername,
            Some(&item.albumname),
            0,
        ));
        out.push(Candidate {
            payload: ArtworkPayload {
                url: img,
                width: Some(400),
                height: Some(400),
            },
            source: source.to_string(),
            matched: TrackHint {
                title: hint.title.clone(),
                artists: if item.singername.is_empty() {
                    Vec::new()
                } else {
                    vec![item.singername]
                },
                album: Some(item.albumname),
                duration_ms: hint.duration_ms,
                mbid_recording: None,
                mbid_release: None,
            },
            provider_confidence: confidence,
        });
    }
    Ok(sort_and_filter(out, hint))
}

// ============================================================================
// TheAudioDB（Jellyfin 官方内置源，支持默认公共测试 Key "2" 或用户私有 Key）
// ============================================================================

/// TheAudioDB 专辑封面提供方（默认使用官方公共只读 Key `"2"`，支持用户配置自己的 API Key）。
pub struct TheAudioDbArtwork {
    base_url: String,
    api_key: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl TheAudioDbArtwork {
    /// 官方地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://www.theaudiodb.com";
    /// 官方公共只读 Key。
    pub const PUBLIC_API_KEY: &'static str = "2";

    /// 用官方公共 Key 创建。
    pub fn new() -> Result<Self> {
        Self::with_base_url_and_key(Self::DEFAULT_BASE_URL, Self::PUBLIC_API_KEY)
    }

    /// 用自定义 API Key 创建（为空时退回官方公共 Key `"2"`）。
    pub fn with_api_key(api_key: &str) -> Result<Self> {
        let key = api_key.trim();
        let effective = if key.is_empty() {
            Self::PUBLIC_API_KEY
        } else {
            key
        };
        Self::with_base_url_and_key(Self::DEFAULT_BASE_URL, effective)
    }

    /// 用自定义地址与 Key 创建。
    pub fn with_base_url_and_key(base_url: &str, api_key: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        let api_key = api_key.trim().to_string();
        if base_url.is_empty() || api_key.is_empty() {
            return Err(LekisError::invalid("TheAudioDB 地址或 API Key 为空"));
        }
        if !api_key
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
        {
            return Err(LekisError::invalid("TheAudioDB API Key 格式无效"));
        }
        Ok(Self {
            base_url,
            api_key,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(800)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl ArtworkProvider for TheAudioDbArtwork {
    fn name(&self) -> &str {
        "theaudiodb"
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        let artist = first_artist(hint);
        let album = hint
            .album
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let Some(album) = album else {
            return Ok(Vec::new());
        };
        if artist.is_empty() {
            return Ok(Vec::new());
        }
        let key = album_cache_key(&self.base_url, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(
            &self.base_url,
            &format!("/api/v1/json/{}/searchalbum.php", self.api_key),
        )?;
        url.query_pairs_mut()
            .append_pair("s", artist)
            .append_pair("a", album);
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &[],
            "TheAudioDB /searchalbum.php",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_theaudiodb_artwork(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_theaudiodb_artwork(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<ArtworkPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        album: Option<Vec<AlbumItem>>,
    }
    #[derive(Deserialize)]
    struct AlbumItem {
        #[serde(rename = "strAlbum", default)]
        str_album: String,
        #[serde(rename = "strArtist", default)]
        str_artist: String,
        #[serde(rename = "strAlbumThumbHQ", default)]
        thumb_hq: Option<String>,
        #[serde(rename = "strAlbumThumb", default)]
        thumb: Option<String>,
        #[serde(rename = "strMusicBrainzID", default)]
        mbid_release_group: Option<String>,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let items = resp.album.unwrap_or_default();
    let album_hint = album_match_hint(hint);
    let mut out = Vec::new();
    for item in items {
        let Some(raw) = item
            .thumb_hq
            .filter(|s| !s.trim().is_empty())
            .or_else(|| item.thumb.filter(|s| !s.trim().is_empty()))
        else {
            continue;
        };
        let url = to_https(raw.trim());
        if !url.starts_with("https://") {
            continue;
        }
        let confidence = as_confidence(score_match(
            &album_hint,
            &item.str_album,
            &item.str_artist,
            Some(&item.str_album),
            0,
        ));
        out.push(Candidate {
            payload: ArtworkPayload {
                url,
                width: Some(1000),
                height: Some(1000),
            },
            source: source.to_string(),
            matched: TrackHint {
                title: hint.title.clone(),
                artists: if item.str_artist.is_empty() {
                    Vec::new()
                } else {
                    vec![item.str_artist]
                },
                album: Some(item.str_album),
                duration_ms: hint.duration_ms,
                mbid_recording: None,
                mbid_release: item.mbid_release_group.filter(|s| !s.trim().is_empty()),
            },
            provider_confidence: confidence,
        });
    }
    Ok(sort_and_filter(out, hint))
}

// ============================================================================
// Last.fm 专辑封面（用户自带 API Key）
// ============================================================================

/// Last.fm 官方 `album.getinfo` 封面提供方（需要用户配置自己的 API Key）。
pub struct LastFmArtwork {
    base_url: String,
    api_key: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl LastFmArtwork {
    /// 官方地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://ws.audioscrobbler.com";

    /// 使用用户 API Key 创建。
    pub fn new(api_key: &str) -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL, api_key)
    }

    /// 使用自定义地址与 API Key 创建。
    pub fn with_base_url(base_url: &str, api_key: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        let api_key = api_key.trim().to_string();
        if base_url.is_empty() || api_key.is_empty() {
            return Err(LekisError::invalid("Last.fm 地址或 API Key 为空"));
        }
        Ok(Self {
            base_url,
            api_key,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(500)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl ArtworkProvider for LastFmArtwork {
    fn name(&self) -> &str {
        "lastfm"
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        let artist = first_artist(hint);
        let album = hint
            .album
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let Some(album) = album else {
            return Ok(Vec::new());
        };
        if artist.is_empty() {
            return Ok(Vec::new());
        }
        let key = album_cache_key(&self.base_url, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(&self.base_url, "/2.0/")?;
        url.query_pairs_mut()
            .append_pair("method", "album.getinfo")
            .append_pair("api_key", &self.api_key)
            .append_pair("artist", artist)
            .append_pair("album", album)
            .append_pair("autocorrect", "1")
            .append_pair("format", "json");
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &[],
            "Last.fm album.getinfo",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_lastfm_artwork(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_lastfm_artwork(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<ArtworkPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        album: Option<Album>,
    }
    #[derive(Deserialize)]
    struct Album {
        #[serde(default)]
        name: String,
        #[serde(default)]
        artist: String,
        #[serde(default)]
        mbid: String,
        #[serde(default)]
        image: Vec<Image>,
    }
    #[derive(Deserialize)]
    struct Image {
        #[serde(rename = "#text", default)]
        text: String,
        #[serde(default)]
        size: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let Some(album) = resp.album else {
        return Ok(Vec::new());
    };
    let best = ["mega", "extralarge", "large"]
        .iter()
        .find_map(|sz| {
            album
                .image
                .iter()
                .find(|img| img.size == *sz && !img.text.trim().is_empty())
                .map(|img| img.text.trim().to_string())
        })
        .or_else(|| {
            album
                .image
                .iter()
                .rev()
                .find(|img| !img.text.trim().is_empty())
                .map(|img| img.text.trim().to_string())
        });
    let Some(raw) = best else {
        return Ok(Vec::new());
    };
    let url = to_https(&raw);
    if !url.starts_with("https://") {
        return Ok(Vec::new());
    }
    let album_hint = album_match_hint(hint);
    let confidence = as_confidence(score_match(
        &album_hint,
        &album.name,
        &album.artist,
        Some(&album.name),
        0,
    ));
    let candidate = Candidate {
        payload: ArtworkPayload {
            url,
            width: None,
            height: None,
        },
        source: source.to_string(),
        matched: TrackHint {
            title: hint.title.clone(),
            artists: if album.artist.is_empty() {
                Vec::new()
            } else {
                vec![album.artist]
            },
            album: Some(album.name),
            duration_ms: hint.duration_ms,
            mbid_recording: None,
            mbid_release: (!album.mbid.trim().is_empty()).then_some(album.mbid),
        },
        provider_confidence: confidence,
    };
    Ok(sort_and_filter(vec![candidate], hint))
}

// ============================================================================
// Discogs 专辑封面（用户自带 Personal Access Token）
// ============================================================================

/// Discogs 官方数据库封面提供方（黑胶 / CD / 古典 / 独立发行极强，需用户 Personal Token）。
pub struct DiscogsArtwork {
    base_url: String,
    token: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl DiscogsArtwork {
    /// 官方地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://api.discogs.com";

    /// 使用用户 Personal Access Token 创建。
    pub fn new(token: &str) -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL, token)
    }

    /// 使用自定义地址与 Token 创建。
    pub fn with_base_url(base_url: &str, token: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        let token = token.trim().to_string();
        if base_url.is_empty() || token.is_empty() {
            return Err(LekisError::invalid("Discogs 地址或 Token 为空"));
        }
        Ok(Self {
            base_url,
            token,
            client: http::client()?,
            // Discogs 认证用户限额 60 次/分钟。
            limiter: RateLimiter::new(Duration::from_millis(1050)),
            backoff: Backoff::new(Duration::from_secs(2), Duration::from_secs(60)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl ArtworkProvider for DiscogsArtwork {
    fn name(&self) -> &str {
        "discogs"
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        let album = hint
            .album
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| hint.title.trim());
        let artist = first_artist(hint);
        if album.is_empty() {
            return Ok(Vec::new());
        }
        let key = album_cache_key(&self.base_url, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(&self.base_url, "/database/search")?;
        {
            let mut q = url.query_pairs_mut();
            q.append_pair("type", "release")
                .append_pair("release_title", album)
                .append_pair("per_page", "5");
            if !artist.is_empty() {
                q.append_pair("artist", artist);
            }
        }
        let auth = format!("Discogs token={}", self.token);
        let headers = [("Authorization", auth.as_str())];
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &headers,
            "Discogs /database/search",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_discogs_artwork(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_discogs_artwork(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<ArtworkPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        results: Vec<Item>,
    }
    #[derive(Deserialize)]
    struct Item {
        #[serde(default)]
        title: String,
        #[serde(default)]
        cover_image: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let album_hint = album_match_hint(hint);
    let mut out = Vec::new();
    for item in resp.results {
        let raw = item.cover_image.trim();
        if raw.is_empty() || raw.ends_with("spacer.gif") {
            continue;
        }
        let url = to_https(raw);
        if !url.starts_with("https://") {
            continue;
        }
        // Discogs 返回的 `title` 通常形如 `"Artist - Album Title"`。
        let (artist_part, album_part) = item
            .title
            .split_once(" - ")
            .map(|(a, b)| (a.trim(), b.trim()))
            .unwrap_or(("", item.title.trim()));
        let confidence = as_confidence(score_match(
            &album_hint,
            album_part,
            artist_part,
            Some(album_part),
            0,
        ));
        out.push(Candidate {
            payload: ArtworkPayload {
                url,
                width: None,
                height: None,
            },
            source: source.to_string(),
            matched: TrackHint {
                title: hint.title.clone(),
                artists: if artist_part.is_empty() {
                    Vec::new()
                } else {
                    vec![artist_part.to_string()]
                },
                album: Some(album_part.to_string()),
                duration_ms: hint.duration_ms,
                mbid_recording: None,
                mbid_release: None,
            },
            provider_confidence: confidence,
        });
    }
    Ok(sort_and_filter(out, hint))
}

// ============================================================================
// fanart.tv 高清专辑封面（Jellyfin 标配源，需用户 API Key + MBID）
// ============================================================================

/// fanart.tv 官方音乐高清封面提供方（按 MBID 精确获取 1000×1000 封面，需用户 API Key）。
pub struct FanartTvArtwork {
    base_url: String,
    api_key: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<ArtworkPayload>>>,
}

impl FanartTvArtwork {
    /// 官方地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://webservice.fanart.tv";

    /// 使用用户 API Key 创建。
    pub fn new(api_key: &str) -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL, api_key)
    }

    /// 使用自定义地址与 API Key 创建。
    pub fn with_base_url(base_url: &str, api_key: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        let api_key = api_key.trim().to_string();
        if base_url.is_empty() || api_key.is_empty() {
            return Err(LekisError::invalid("fanart.tv 地址或 API Key 为空"));
        }
        Ok(Self {
            base_url,
            api_key,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(600)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl ArtworkProvider for FanartTvArtwork {
    fn name(&self) -> &str {
        "fanarttv"
    }

    async fn find_artwork(&self, hint: &TrackHint) -> Result<Vec<Candidate<ArtworkPayload>>> {
        let Some(mbid) =
            hint.mbid_release.as_deref().map(str::trim).filter(|s| {
                !s.is_empty() && s.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
            })
        else {
            return Ok(Vec::new());
        };
        let key = album_cache_key(&self.base_url, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let url = http::join(&self.base_url, &format!("/v3/music/albums/{mbid}"))?;
        let headers = [("api-key", self.api_key.as_str())];
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &headers,
            "fanart.tv /v3/music/albums",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_fanarttv_artwork(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_fanarttv_artwork(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<ArtworkPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        albums: std::collections::HashMap<String, AlbumEntry>,
    }
    #[derive(Deserialize)]
    struct AlbumEntry {
        #[serde(default)]
        albumcover: Vec<Cover>,
    }
    #[derive(Deserialize)]
    struct Cover {
        #[serde(default)]
        url: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let mut out = Vec::new();
    for entry in resp.albums.into_values() {
        for cover in entry.albumcover {
            let url = to_https(cover.url.trim());
            if !url.starts_with("https://") {
                continue;
            }
            out.push(Candidate {
                payload: ArtworkPayload {
                    url,
                    width: Some(1000),
                    height: Some(1000),
                },
                source: source.to_string(),
                matched: hint.clone(),
                provider_confidence: 0.95,
            });
            if out.len() >= MAX_CANDIDATES {
                break;
            }
        }
    }
    Ok(out)
}

// ============================================================================
// VocaDB 歌词（免 Key，Vocaloid / 日语同人 / ACG）
// ============================================================================

/// VocaDB 公开歌词提供方（免 Key，覆盖大量 Vocaloid / 同人 / 日语 ACG 原文与罗马音歌词）。
pub struct VocaDbLyrics {
    base_url: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<LyricsPayload>>>,
}

impl VocaDbLyrics {
    /// 官方公开 API 地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://vocadb.net";

    /// 使用官方地址创建。
    pub fn new() -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL)
    }

    /// 使用自定义地址创建。
    pub fn with_base_url(base_url: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        if base_url.is_empty() {
            return Err(LekisError::invalid("VocaDB 地址为空"));
        }
        Ok(Self {
            base_url,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(800)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl LyricsProvider for VocaDbLyrics {
    fn name(&self) -> &str {
        "vocadb"
    }

    async fn find_lyrics(&self, hint: &TrackHint) -> Result<Vec<Candidate<LyricsPayload>>> {
        let title = clean_acg_query(&hint.title);
        let query = if title.is_empty() {
            hint.title.trim().to_string()
        } else {
            title
        };
        if query.is_empty() {
            return Ok(Vec::new());
        }
        let key = cache_key(&format!("{}/songs-lyrics", self.base_url), hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(&self.base_url, "/api/songs")?;
        url.query_pairs_mut()
            .append_pair("query", &query)
            .append_pair("fields", "Lyrics")
            .append_pair("maxResults", "5")
            .append_pair("nameMatchMode", "Auto");
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &[],
            "VocaDB /api/songs (lyrics)",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_vocadb_lyrics(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_vocadb_lyrics(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<LyricsPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        items: Vec<Song>,
    }
    #[derive(Deserialize)]
    struct Song {
        #[serde(default)]
        name: String,
        #[serde(rename = "artistString", default)]
        artist_string: String,
        #[serde(rename = "lengthSeconds", default)]
        length_seconds: u64,
        #[serde(default)]
        lyrics: Vec<LyricItem>,
    }
    #[derive(Deserialize)]
    struct LyricItem {
        #[serde(rename = "translationType", default)]
        translation_type: String,
        #[serde(default)]
        value: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let mut out = Vec::new();
    for song in resp.items {
        let best_lyric = song
            .lyrics
            .iter()
            .find(|l| {
                l.translation_type.eq_ignore_ascii_case("Original") && !l.value.trim().is_empty()
            })
            .or_else(|| song.lyrics.iter().find(|l| !l.value.trim().is_empty()));
        let Some(lyric) = best_lyric else {
            continue;
        };
        let content = lyric.value.trim();
        let matched = TrackHint {
            title: song.name,
            artists: if song.artist_string.trim().is_empty() {
                Vec::new()
            } else {
                vec![song.artist_string]
            },
            album: None,
            duration_ms: song.length_seconds.saturating_mul(1000),
            mbid_recording: None,
            mbid_release: None,
        };
        let Some(confidence) = lyrics_matching::confidence(hint, &matched) else {
            continue;
        };
        let format = if has_lyric_timestamp(content) {
            LyricsFormat::Lrc
        } else {
            LyricsFormat::Plain
        };
        out.push(Candidate {
            payload: LyricsPayload {
                format,
                content: content.to_string(),
            },
            source: source.to_string(),
            matched,
            provider_confidence: confidence,
        });
    }
    Ok(sort_and_filter(out, hint))
}

// ============================================================================
// 酷我音乐同步歌词（免 Key）
// ============================================================================

/// 酷我音乐公开同步歌词提供方（免 Key，华语 / 流行 / 日韩同步 LRC 覆盖广）。
pub struct KuwoLyrics {
    search_base_url: String,
    lyric_base_url: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<LyricsPayload>>>,
}

impl KuwoLyrics {
    /// 官方公开搜索地址。
    pub const DEFAULT_SEARCH_BASE_URL: &'static str = "https://search.kuwo.cn";
    /// 官方公开歌词地址。
    pub const DEFAULT_LYRIC_BASE_URL: &'static str = "https://m.kuwo.cn";

    /// 使用默认地址创建。
    pub fn new() -> Result<Self> {
        Self::with_base_urls(Self::DEFAULT_SEARCH_BASE_URL, Self::DEFAULT_LYRIC_BASE_URL)
    }

    /// 使用自定义地址创建（测试 / 代理）。
    pub fn with_base_urls(search_base: &str, lyric_base: &str) -> Result<Self> {
        let search_base_url = search_base.trim().trim_end_matches('/').to_string();
        let lyric_base_url = lyric_base.trim().trim_end_matches('/').to_string();
        if search_base_url.is_empty() || lyric_base_url.is_empty() {
            return Err(LekisError::invalid("酷我地址为空"));
        }
        Ok(Self {
            search_base_url,
            lyric_base_url,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(700)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl LyricsProvider for KuwoLyrics {
    fn name(&self) -> &str {
        "kuwo"
    }

    async fn find_lyrics(&self, hint: &TrackHint) -> Result<Vec<Candidate<LyricsPayload>>> {
        if hint.title.trim().is_empty() {
            return Ok(Vec::new());
        }
        let key = cache_key(&format!("{}/kuwo-lyrics", self.search_base_url), hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let query = format!("{} {}", hint.title.trim(), first_artist(hint))
            .trim()
            .to_string();
        let mut search_url = http::join(&self.search_base_url, "/r.s")?;
        search_url
            .query_pairs_mut()
            .append_pair("all", &query)
            .append_pair("ft", "music")
            .append_pair("itemset", "web_2013")
            .append_pair("client", "kt")
            .append_pair("pn", "0")
            .append_pair("rn", "5")
            .append_pair("rformat", "json")
            .append_pair("encoding", "utf8");
        let Some(search_body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            search_url,
            KUWO_HEADERS,
            "KuWo /r.s",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let songs = parse_kuwo_search(&search_body)?;
        let mut scored: Vec<(String, TrackHint, f32)> = songs
            .into_iter()
            .filter_map(|(rid, matched)| {
                let conf = lyrics_matching::confidence(hint, &matched)?;
                Some((rid, matched, conf))
            })
            .filter(|(_, _, conf)| *conf >= crate::REVIEW_THRESHOLD)
            .collect();
        scored.sort_by(|a, b| b.2.total_cmp(&a.2));

        let mut out = Vec::new();
        for (rid, matched, confidence) in scored.into_iter().take(2) {
            let mut lrc_url = http::join(&self.lyric_base_url, "/newh5/singles/songinfoandlrc")?;
            lrc_url.query_pairs_mut().append_pair("musicId", &rid);
            let Some(lrc_body) = fetch_with_headers(
                &self.client,
                &self.limiter,
                &self.backoff,
                lrc_url,
                KUWO_HEADERS,
                "KuWo /songinfoandlrc",
            )
            .await?
            else {
                continue;
            };
            if let Some(payload) = parse_kuwo_lrc(&lrc_body)? {
                out.push(Candidate {
                    payload,
                    source: self.name().to_string(),
                    matched,
                    provider_confidence: confidence,
                });
            }
        }

        let candidates = sort_and_filter(out, hint);
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_kuwo_search(body: &str) -> Result<Vec<(String, TrackHint)>> {
    // 酷我旧 JSON 接口偶尔使用单引号，做一次轻量兼容后再解析。
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        abslist: Vec<Song>,
    }
    #[derive(Deserialize)]
    struct Song {
        #[serde(rename = "MUSICRID", default)]
        music_rid: String,
        #[serde(rename = "SONGNAME", default)]
        song_name: String,
        #[serde(rename = "ARTIST", default)]
        artist: String,
        #[serde(rename = "ALBUM", default)]
        album: String,
        #[serde(rename = "DURATION", default)]
        duration: String,
    }

    let normalized = if body.trim_start().starts_with("{'") {
        body.replace('\'', "\"")
    } else {
        body.to_string()
    };
    let resp: Resp = serde_json::from_str(&normalized).map_err(decode)?;
    let mut out = Vec::new();
    for item in resp.abslist {
        let rid = item
            .music_rid
            .trim()
            .strip_prefix("MUSIC_")
            .unwrap_or(item.music_rid.trim())
            .to_string();
        if rid.is_empty() || !rid.chars().all(|c| c.is_ascii_digit()) {
            continue;
        }
        let duration_ms = item
            .duration
            .trim()
            .parse::<u64>()
            .unwrap_or(0)
            .saturating_mul(1000);
        out.push((
            rid,
            TrackHint {
                title: item.song_name,
                artists: if item.artist.trim().is_empty() {
                    Vec::new()
                } else {
                    vec![item.artist]
                },
                album: (!item.album.trim().is_empty()).then_some(item.album),
                duration_ms,
                mbid_recording: None,
                mbid_release: None,
            },
        ));
    }
    Ok(out)
}

fn parse_kuwo_lrc(body: &str) -> Result<Option<LyricsPayload>> {
    #[derive(Deserialize)]
    struct Resp {
        #[serde(default)]
        data: Option<Data>,
    }
    #[derive(Deserialize)]
    struct Data {
        #[serde(default)]
        lrclist: Option<Vec<LrcLine>>,
    }
    #[derive(Deserialize)]
    struct LrcLine {
        #[serde(rename = "lineLyric", default)]
        text: String,
        #[serde(default)]
        time: String,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    let lines = resp.data.and_then(|d| d.lrclist).unwrap_or_default();
    if lines.is_empty() {
        return Ok(None);
    }
    let mut buf = String::new();
    let mut synced = false;
    for line in lines {
        let text = line.text.trim();
        if text.is_empty() {
            continue;
        }
        if let Ok(sec) = line.time.trim().parse::<f64>() {
            if sec.is_finite() && sec >= 0.0 {
                let total_cs = (sec * 100.0).round() as u64;
                let mins = total_cs / 6000;
                let secs = (total_cs % 6000) / 100;
                let cs = total_cs % 100;
                buf.push_str(&format!("[{mins:02}:{secs:02}.{cs:02}]{text}\n"));
                synced = true;
                continue;
            }
        }
        buf.push_str(text);
        buf.push('\n');
    }
    let trimmed = buf.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }
    Ok(Some(LyricsPayload {
        format: if synced {
            LyricsFormat::Lrc
        } else {
            LyricsFormat::Plain
        },
        content: trimmed.to_string(),
    }))
}

// ============================================================================
// Musixmatch 官方歌词 API（用户自带 API Key）
// ============================================================================

/// Musixmatch 官方歌词匹配提供方（需用户配置自己的 Musixmatch API Key）。
pub struct MusixmatchLyrics {
    base_url: String,
    api_key: String,
    client: reqwest::Client,
    limiter: RateLimiter,
    backoff: Backoff,
    cache: TtlCache<Vec<Candidate<LyricsPayload>>>,
}

impl MusixmatchLyrics {
    /// 官方 API 地址。
    pub const DEFAULT_BASE_URL: &'static str = "https://api.musixmatch.com";

    /// 使用用户 API Key 创建。
    pub fn new(api_key: &str) -> Result<Self> {
        Self::with_base_url(Self::DEFAULT_BASE_URL, api_key)
    }

    /// 使用自定义地址与 API Key 创建。
    pub fn with_base_url(base_url: &str, api_key: &str) -> Result<Self> {
        let base_url = base_url.trim().trim_end_matches('/').to_string();
        let api_key = api_key.trim().to_string();
        if base_url.is_empty() || api_key.is_empty() {
            return Err(LekisError::invalid("Musixmatch 地址或 API Key 为空"));
        }
        Ok(Self {
            base_url,
            api_key,
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(600)),
            backoff: Backoff::new(Duration::from_secs(1), Duration::from_secs(30)),
            cache: TtlCache::new(),
        })
    }
}

#[async_trait]
impl LyricsProvider for MusixmatchLyrics {
    fn name(&self) -> &str {
        "musixmatch"
    }

    async fn find_lyrics(&self, hint: &TrackHint) -> Result<Vec<Candidate<LyricsPayload>>> {
        if hint.title.trim().is_empty() {
            return Ok(Vec::new());
        }
        let key = cache_key(&self.base_url, hint);
        if let Some(cached) = self.cache.get(&key) {
            return Ok(cached);
        }

        let mut url = http::join(&self.base_url, "/ws/1.1/matcher.lyrics.get")?;
        {
            let mut q = url.query_pairs_mut();
            q.append_pair("apikey", &self.api_key)
                .append_pair("q_track", hint.title.trim());
            let artist = first_artist(hint);
            if !artist.is_empty() {
                q.append_pair("q_artist", artist);
            }
        }
        let Some(body) = fetch_with_headers(
            &self.client,
            &self.limiter,
            &self.backoff,
            url,
            &[],
            "Musixmatch matcher.lyrics.get",
        )
        .await?
        else {
            self.cache.insert(key, Vec::new());
            return Ok(Vec::new());
        };

        let candidates = parse_musixmatch_lyrics(self.name(), hint, &body)?;
        self.cache.insert(key, candidates.clone());
        Ok(candidates)
    }
}

fn parse_musixmatch_lyrics(
    source: &str,
    hint: &TrackHint,
    body: &str,
) -> Result<Vec<Candidate<LyricsPayload>>> {
    #[derive(Deserialize)]
    struct Resp {
        message: Message,
    }
    #[derive(Deserialize)]
    struct Message {
        header: Header,
        #[serde(default)]
        body: serde_json::Value,
    }
    #[derive(Deserialize)]
    struct Header {
        status_code: u16,
    }

    let resp: Resp = serde_json::from_str(body).map_err(decode)?;
    if resp.message.header.status_code == 404 {
        return Ok(Vec::new());
    }
    if resp.message.header.status_code == 401 || resp.message.header.status_code == 402 {
        return Err(LekisError::new(
            ErrorCode::Auth,
            "Musixmatch API Key 无效或额度已用尽",
        ));
    }
    if resp.message.header.status_code != 200 {
        return Err(http::status(
            resp.message.header.status_code,
            "Musixmatch matcher.lyrics.get",
        ));
    }
    let lyrics_body = resp
        .message
        .body
        .get("lyrics")
        .and_then(|v| v.get("lyrics_body"))
        .and_then(|v| v.as_str())
        .map(str::trim)
        .unwrap_or("");
    if lyrics_body.is_empty() {
        return Ok(Vec::new());
    }
    let format = if has_lyric_timestamp(lyrics_body) {
        LyricsFormat::Lrc
    } else {
        LyricsFormat::Plain
    };
    Ok(vec![Candidate {
        payload: LyricsPayload {
            format,
            content: lyrics_body.to_string(),
        },
        source: source.to_string(),
        matched: hint.clone(),
        provider_confidence: 0.88,
    }])
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    fn sample_hint() -> TrackHint {
        TrackHint {
            title: "晴天".into(),
            artists: vec!["周杰伦".into()],
            album: Some("叶惠美".into()),
            duration_ms: 269_000,
            mbid_recording: None,
            mbid_release: Some("9c1f7c1e-1111-4a2b-8888-000000000001".into()),
        }
    }

    #[test]
    fn parses_qq_music_artwork_800px() {
        let body = r#"{"data":{"song":{"list":[{"songname":"晴天","albumname":"叶惠美","albummid":"000MkMni19ClKG","interval":269,"singer":[{"name":"周杰伦"}]}]}}}"#;
        let out = parse_qq_artwork("qqmusic", &sample_hint(), body).unwrap();
        assert_eq!(out.len(), 1);
        assert_eq!(
            out[0].payload.url,
            "https://y.gtimg.cn/music/photo_new/T002R800x800M000000MkMni19ClKG.jpg"
        );
        assert!(out[0].provider_confidence >= crate::AUTO_APPLY_THRESHOLD);
    }

    #[test]
    fn parses_kugou_and_theaudiodb_artwork() {
        let kg = r#"{"data":{"info":[{"albumname":"叶惠美","singername":"周杰伦","imgurl":"http://imge.kugou.com/stdmusic/{size}/cover.jpg"}]}}"#;
        let out = parse_kugou_artwork("kugou", &sample_hint(), kg).unwrap();
        assert_eq!(out.len(), 1);
        assert_eq!(
            out[0].payload.url,
            "https://imge.kugou.com/stdmusic/400/cover.jpg"
        );

        let adb = r#"{"album":[{"strAlbum":"叶惠美","strArtist":"周杰伦","strAlbumThumbHQ":"https://r2.theaudiodb.com/images/media/album/thumb/yhm.jpg"}]}"#;
        let out2 = parse_theaudiodb_artwork("theaudiodb", &sample_hint(), adb).unwrap();
        assert_eq!(out2.len(), 1);
        assert!(out2[0].provider_confidence >= crate::AUTO_APPLY_THRESHOLD);
    }

    #[test]
    fn parses_lastfm_discogs_and_fanarttv_artwork() {
        let lfm = r##"{"album":{"name":"叶惠美","artist":"周杰伦","image":[{"#text":"https://lastfm.freetls.fastly.net/i/u/300x300/abc.jpg","size":"extralarge"}]}}"##;
        assert_eq!(
            parse_lastfm_artwork("lastfm", &sample_hint(), lfm)
                .unwrap()
                .len(),
            1
        );

        let discogs = r#"{"results":[{"title":"周杰伦 - 叶惠美","cover_image":"https://i.discogs.com/real.jpg"},{"title":"周杰伦 - 叶惠美","cover_image":"https://s.discogs.com/spacer.gif"}]}"#;
        let d_out = parse_discogs_artwork("discogs", &sample_hint(), discogs).unwrap();
        assert_eq!(d_out.len(), 1);
        assert_eq!(d_out[0].payload.url, "https://i.discogs.com/real.jpg");

        let fanart = r#"{"albums":{"mbid":{"albumcover":[{"url":"http://assets.fanart.tv/fanart/music/a/albumcover/1.jpg"}]}}}"#;
        let f_out = parse_fanarttv_artwork("fanarttv", &sample_hint(), fanart).unwrap();
        assert_eq!(f_out.len(), 1);
        assert!(f_out[0].payload.url.starts_with("https://"));
    }

    #[test]
    fn parses_vocadb_kuwo_and_musixmatch_lyrics() {
        let vdb_hint = TrackHint {
            title: "千本桜".into(),
            artists: vec!["黒うさP".into()],
            duration_ms: 244_000,
            ..Default::default()
        };
        let vdb = r#"{"items":[{"name":"千本桜","artistString":"黒うさP","lengthSeconds":244,"lyrics":[{"translationType":"Original","value":"大胆不敵にハイカラ革命"}]}]}"#;
        let v_out = parse_vocadb_lyrics("vocadb", &vdb_hint, vdb).unwrap();
        assert_eq!(v_out.len(), 1);
        assert_eq!(v_out[0].payload.format, LyricsFormat::Plain);

        let kuwo_lrc = r#"{"data":{"lrclist":[{"lineLyric":"故事的小黄花","time":"12.34"},{"lineLyric":"从出生那年就飘着","time":"16.50"}]}}"#;
        let parsed = parse_kuwo_lrc(kuwo_lrc).unwrap().unwrap();
        assert_eq!(parsed.format, LyricsFormat::Lrc);
        assert!(parsed.content.contains("[00:12.34]故事的小黄花"));

        let mxm = r#"{"message":{"header":{"status_code":200},"body":{"lyrics":{"lyrics_body":"[00:10.00]Hello world"}}}}"#;
        let m_out = parse_musixmatch_lyrics("musixmatch", &sample_hint(), mxm).unwrap();
        assert_eq!(m_out.len(), 1);
        assert_eq!(m_out[0].payload.format, LyricsFormat::Lrc);
    }
}
