//! Plex（SRC-06，P1）。
//!
//! 认证：`X-Plex-Token` 请求头（token 由 plex.tv 的 PIN 授权流程拿到，用户不在 App 里输密码）。
//! token **不放在 URL 里**：URL 会进日志、进代理缓存、进浏览历史，请求头不会。
//!
//! 端点：
//! - `GET /`（或 `/identity`）：连通性检查，返回 `MediaContainer`；
//! - `GET /library/sections`：发现音乐库。Plex 的库是"多 section"的，这里选第一个
//!   `type="artist"` 的 section 并缓存（音乐库的 section 类型叫 `artist`，不是 `music`）；
//! - `GET /library/sections/{id}/all?type=10`：拉曲目（`type=10` 是 track）；
//! - `GET /library/metadata/{ratingKey}`：拿 `Media` / `Part`，`Part.key` 才是真正的文件路径；
//! - `GET /:/scrobble?key={ratingKey}&identifier=com.plexapp.plugins.library`：播放上报。
//!
//! Plex 只给 XML（`Accept: application/xml`），解析用 `crate::xml` 里的小树。

use crate::xml::{self, XmlElement};
use crate::{http, MediaServer, RemotePlaylist, RemoteTrack, StreamQuality, StreamTarget};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, Lyrics, LyricsFormat, Result, SourceKind};
use reqwest::Url;

/// Plex 音乐库的 section 类型。注意是 `artist` 而不是 `music`：
/// Plex 把音乐库的 section 标成 `artist`（里面装的是艺人），曲目在 `type=10`。
const MUSIC_SECTION_TYPE: &str = "artist";

/// Plex 的 track 类型编号。
const TRACK_TYPE: &str = "10";

/// 分页上限（服务端对 `/all` 的最大值没有硬性文档，1000 是社区实践经验）。
const MAX_PAGE: u32 = 1000;

/// Plex 客户端的唯一标识，转码会话要用；构造时随机生成一次。
const CLIENT_IDENTIFIER_HEADER: &str = "X-Plex-Client-Identifier";

/// Plex 客户端。
pub struct Plex {
    /// 服务器根地址，例如 `http://192.168.1.10:32400`。
    base_url: String,
    /// plex.tv 授权拿到的 token。
    token: String,
    /// 复用连接的 HTTP 客户端。
    client: reqwest::Client,
    /// 本机客户端标识（Plex 的转码会话要求同一客户端复用同一个 ID）。
    client_id: String,
    /// 缓存的音乐 section ID（第一次 `list_tracks` 时发现）。
    section_id: tokio::sync::Mutex<Option<String>>,
}

impl Plex {
    /// 创建客户端。
    ///
    /// 构造**不发任何网络请求**；section 发现推迟到第一次 [`MediaServer::list_tracks`]。
    pub fn new(base_url: &str, token: String) -> Result<Self> {
        let base_url = base_url.trim_end_matches('/');
        if !(base_url.starts_with("http://") || base_url.starts_with("https://")) {
            return Err(LekisError::invalid("Plex 地址必须以 http(s):// 开头"));
        }
        if token.trim().is_empty() {
            return Err(LekisError::invalid("Plex token 不能为空"));
        }
        Ok(Self {
            base_url: base_url.to_string(),
            token,
            client: http::client().unwrap_or_default(),
            client_id: uuid::Uuid::new_v4().simple().to_string(),
            section_id: tokio::sync::Mutex::new(None),
        })
    }

    /// Plex 要求的公共请求头。
    ///
    /// 注意 token 在这里以请求头的形式带上，URL 里没有凭据。
    fn headers(&self) -> Vec<(&'static str, String)> {
        vec![
            ("X-Plex-Token", self.token.clone()),
            ("Accept", "application/xml".to_string()),
            // 让服务器删掉 Plex Web 专属的 `X-Plex-...` 前缀差异；Plex 会照常返回 XML。
            ("X-Plex-Product", "LekisMusic".to_string()),
            ("X-Plex-Version", env!("CARGO_PKG_VERSION").to_string()),
            (CLIENT_IDENTIFIER_HEADER, self.client_id.clone()),
        ]
    }

    /// 拼地址（`path` 以 `/` 开头；不覆盖 base 里的路径前缀）。
    fn url(&self, path: &str, query: &[(&str, String)]) -> Result<Url> {
        let mut url = http::join(&self.base_url, path)?;
        if !query.is_empty() {
            let mut pairs = url.query_pairs_mut();
            for (key, value) in query {
                pairs.append_pair(key, value);
            }
        }
        Ok(url)
    }

    /// 带 Plex 头发 GET，返回响应体文本。
    async fn get_text(&self, url: Url, what: &str) -> Result<String> {
        let mut request = self.client.get(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, what)?;
        response.text().await.map_err(http::network)
    }

    async fn lyrics_get(
        &self,
        client: &reqwest::Client,
        url: Url,
        limit: usize,
    ) -> Result<Option<Vec<u8>>> {
        let mut request = client.get(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let mut response = request.send().await.map_err(http::network)?;
        if response.status() == reqwest::StatusCode::NOT_FOUND {
            return Ok(None);
        }
        http::ensure_status(&response, "plex lyrics")?;
        if response.content_length().is_some_and(|n| n > limit as u64) {
            return Err(LekisError::invalid("Plex lyrics response too large"));
        }
        let mut data = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(http::network)? {
            if data.len() + chunk.len() > limit {
                return Err(LekisError::invalid("Plex lyrics response too large"));
            }
            data.extend_from_slice(&chunk);
        }
        Ok(Some(data))
    }

    /// 取 `MediaContainer` 根元素。
    async fn container(
        &self,
        path: &str,
        query: &[(&str, String)],
        what: &str,
    ) -> Result<XmlElement> {
        let url = self.url(path, query)?;
        let body = self.get_text(url, what).await?;
        let root = xml::parse(&body)?;
        if !root.local_name().eq_ignore_ascii_case("MediaContainer") {
            return Err(LekisError::new(
                ErrorCode::Internal,
                format!(
                    "{what}：期望 MediaContainer，实际是 <{}>",
                    root.local_name()
                ),
            ));
        }
        Ok(root)
    }

    /// 发现并缓存音乐 section 的 ID。
    ///
    /// 选第一个 `type="artist"` 的 section；如果一个都没有，再退让选 `type="music"`
    /// （极老的服务器和第三方实现会用 `music`）。
    async fn section_id(&self) -> Result<String> {
        if let Some(id) = self.section_id.lock().await.clone() {
            return Ok(id);
        }

        let root = self
            .container("/library/sections", &[], "plex /library/sections")
            .await?;
        let id = select_music_section(&root)?;
        *self.section_id.lock().await = Some(id.clone());
        Ok(id)
    }
}

/// 手写 `Debug`：**不能泄露 token**。
impl std::fmt::Debug for Plex {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Plex")
            .field("base_url", &self.base_url)
            .field("token", &"<redacted>")
            .finish_non_exhaustive()
    }
}

#[async_trait]
impl MediaServer for Plex {
    fn kind(&self) -> SourceKind {
        SourceKind::Plex
    }

    async fn ping(&self) -> Result<()> {
        // `/identity` 不需要选库，是最轻的连通性检查。
        // 老版本没有 `/identity` 时退化到 `/`。
        match self.container("/identity", &[], "plex ping").await {
            Ok(root) => {
                tracing::debug!(
                    target: "lekis_providers::plex",
                    machine = root.attr("machineIdentifier").unwrap_or("?"),
                    version = root.attr("version").unwrap_or("?"),
                    "服务器连通"
                );
                Ok(())
            }
            Err(error) if error.code == ErrorCode::NotFound => {
                self.container("/", &[], "plex ping").await.map(|_| ())
            }
            Err(error) => Err(error),
        }
    }

    async fn list_tracks(
        &self,
        offset: u32,
        limit: u32,
        since_ms: Option<i64>,
    ) -> Result<Vec<RemoteTrack>> {
        let limit = limit.clamp(1, MAX_PAGE);
        let section = self.section_id().await?;

        let mut query: Vec<(&str, String)> = vec![
            ("type", TRACK_TYPE.to_string()),
            ("X-Plex-Container-Start", offset.to_string()),
            ("X-Plex-Container-Size", limit.to_string()),
        ];
        if since_ms.is_some() {
            // 增量：按加入时间倒序，遇到比 since 老的就停（Plex 没有"某时间之后"的过滤参数）。
            query.push(("sort", "addedAt:desc".to_string()));
        }
        let root = self
            .container(
                &format!("/library/sections/{section}/all"),
                &query,
                "plex /library/sections/{section}/all",
            )
            .await?;

        let cutoff = since_ms.map(|ms| ms.div_euclid(1000));
        let mut tracks = Vec::new();
        for track in root.children_named("Track") {
            if let Some(cutoff) = cutoff {
                // `addedAt` 是 Unix 秒；解析不出来就当它是新的（宁多拉不少拉）。
                if let Some(added) = track.attr_parse::<i64>("addedAt") {
                    if added < cutoff {
                        break;
                    }
                }
            }
            tracks.push(track_to_remote(track));
        }
        Ok(tracks)
    }

    async fn stream(&self, external_id: &str, quality: StreamQuality) -> Result<StreamTarget> {
        // 先查这个曲目，拿 Media/Part 的 key —— 那才是文件路径（曲目的 key 是元数据 URL）。
        let part = self.part_key(external_id).await?;
        let headers: Vec<(String, String)> = self
            .headers()
            .into_iter()
            .filter(|(name, _)| *name != "Accept")
            .map(|(name, value)| (name.to_string(), value))
            .collect();

        match quality {
            StreamQuality::Original => {
                // `Part.key` 已经是 `/library/parts/...` 形式的绝对路径。
                let url = http::join(&self.base_url, &part)?;
                Ok(StreamTarget {
                    url: url.to_string(),
                    headers,
                    // Plex 的直连文件支持 Range。
                    seekable: true,
                })
            }
            StreamQuality::Transcode { max_kbps } => {
                // Plex 通用音频转码端点：path 必须传 `/library/metadata/{id}` 而非 `/library/parts/...`，
                // maxAudioBitrate 单位为 kbps，端点带 `.mp3` 并声明 `audioCodec=mp3` 确保输出
                // symphonia 0.6.1 稳定支持的纯 MP3 HTTP 流。
                let metadata_path =
                    format!("/library/metadata/{}", encode_path_segment(external_id));
                let query = vec![
                    ("path", metadata_path),
                    ("maxAudioBitrate", max_kbps.to_string()),
                    ("audioCodec", "mp3".to_string()),
                    ("directPlay", "0".to_string()),
                    ("directStream", "0".to_string()),
                    ("protocol", "http".to_string()),
                    ("mediaIndex", "0".to_string()),
                    ("partIndex", "0".to_string()),
                    ("session", uuid::Uuid::new_v4().simple().to_string()),
                ];
                let url = self.url("/music/:/transcode/universal/start.mp3", &query)?;
                Ok(StreamTarget {
                    url: url.to_string(),
                    headers,
                    // 转码流不支持 Range。
                    seekable: false,
                })
            }
        }
    }

    async fn album_artwork(&self, album_id: &str) -> Result<Option<Vec<u8>>> {
        let album_id = album_id.trim();
        if album_id.is_empty() || album_id == "." || album_id == ".." {
            return Ok(None);
        }
        let url = self.url(
            &format!("/library/metadata/{}/thumb", encode_path_segment(album_id)),
            &[],
        )?;
        let mut request = self.client.get(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let mut response = request.send().await.map_err(http::network)?;
        if response.status() == reqwest::StatusCode::NOT_FOUND
            || response.status() == reqwest::StatusCode::NO_CONTENT
        {
            return Ok(None);
        }
        http::ensure_status(&response, "plex album artwork")?;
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
        if bytes.is_empty() {
            return Ok(None);
        }
        Ok(Some(bytes))
    }

    async fn lyrics(&self, external_id: &str) -> Result<Option<Lyrics>> {
        // 复用已安装同源/防降级重定向策略的 `self.client`，不向跨源泄露 Plex token。
        let url = self.url(
            &format!("/library/metadata/{}", encode_path_segment(external_id)),
            &[],
        )?;
        let Some(metadata) = self.lyrics_get(&self.client, url, 2 * 1024 * 1024).await? else {
            return Ok(None);
        };
        let root = xml::parse(&String::from_utf8_lossy(&metadata))?;
        let key = root
            .children_named("Track")
            .flat_map(|track| track.children_named("Media"))
            .flat_map(|media| media.children_named("Part"))
            .flat_map(|part| part.children_named("Stream"))
            .find(|stream| {
                stream.attr("streamType") == Some("4")
                    && stream
                        .attr("format")
                        .is_some_and(|f| f.eq_ignore_ascii_case("lrc"))
            })
            .and_then(|stream| stream.attr("key"));
        let Some(key) = key else { return Ok(None) };
        if key.is_empty()
            || key.starts_with("//")
            || key.contains('\\')
            || key.contains("://")
            || key.chars().any(char::is_control)
        {
            return Err(LekisError::invalid(
                "Plex lyric stream key is not a relative path",
            ));
        }
        let path = if key.starts_with('/') {
            key.to_owned()
        } else {
            format!("/{key}")
        };
        let url = self.url(&path, &[])?;
        let base = Url::parse(&self.base_url)
            .map_err(|_| LekisError::invalid("invalid Plex server URL"))?;
        if url.origin() != base.origin() {
            return Err(LekisError::invalid("Plex lyric stream is not same-origin"));
        }
        let Some(data) = self.lyrics_get(&self.client, url, 1024 * 1024).await? else {
            return Ok(None);
        };
        let content = String::from_utf8(data)
            .map_err(|_| LekisError::invalid("Plex lyrics are not UTF-8"))?;
        if content.trim().is_empty() {
            return Ok(None);
        }
        Ok(Some(Lyrics {
            format: LyricsFormat::Lrc,
            content,
            source: "server:plex".into(),
            offset_ms: 0,
            confidence: 1.0,
        }))
    }

    async fn scrobble(&self, external_id: &str, played_at_ms: i64) -> Result<()> {
        // Plex 的 scrobble 用 ratingKey；时间由服务器自己记，我们只需要触发一次。
        let _ = played_at_ms;
        let url = self.url(
            "/:/scrobble",
            &[
                ("key", external_id.to_string()),
                ("identifier", "com.plexapp.plugins.library".to_string()),
            ],
        )?;
        let mut request = self.client.get(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, "plex scrobble")
    }

    async fn set_loved(&self, external_id: &str, loved: bool) -> Result<()> {
        if external_id.trim().is_empty() {
            return Err(LekisError::invalid("empty ratingKey"));
        }
        let url = self.url(
            "/:/rate",
            &[
                ("key", external_id.to_string()),
                ("identifier", "com.plexapp.plugins.library".to_string()),
                ("rating", if loved { "10" } else { "-1" }.to_string()),
            ],
        )?;
        let mut request = self.client.put(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, "plex rate")
    }

    async fn list_playlists(&self) -> Result<Vec<RemotePlaylist>> {
        let root = self
            .container(
                "/playlists",
                &[("playlistType", "audio".to_string())],
                "plex list playlists",
            )
            .await?;
        Ok(root
            .children
            .iter()
            .filter(|el| el.local_name().eq_ignore_ascii_case("Playlist"))
            .filter_map(|el| {
                let id = el.attr("ratingKey")?.trim().to_string();
                let name = el.attr("title")?.trim().to_string();
                if id.is_empty() || name.is_empty() {
                    return None;
                }
                let comment = el
                    .attr("summary")
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty());
                let track_count = el
                    .attr("leafCount")
                    .and_then(|s| s.parse::<u32>().ok())
                    .unwrap_or(0);
                Some(RemotePlaylist {
                    external_id: id,
                    name,
                    comment,
                    track_count,
                    track_external_ids: Vec::new(),
                })
            })
            .collect())
    }

    async fn get_playlist(&self, playlist_id: &str) -> Result<RemotePlaylist> {
        if playlist_id.trim().is_empty() {
            return Err(LekisError::invalid("empty playlist ID"));
        }
        let root = self
            .container(
                &format!("/playlists/{}/items", encode_path_segment(playlist_id)),
                &[],
                "plex get playlist",
            )
            .await?;
        let name = root.attr("title").unwrap_or_default().to_string();
        let track_external_ids: Vec<String> = root
            .children
            .iter()
            .filter(|el| el.local_name().eq_ignore_ascii_case("Track"))
            .filter_map(|el| el.attr("ratingKey").map(|s| s.to_string()))
            .collect();
        Ok(RemotePlaylist {
            external_id: playlist_id.to_string(),
            name,
            comment: None,
            track_count: track_external_ids.len() as u32,
            track_external_ids,
        })
    }

    async fn create_playlist(
        &self,
        name: &str,
        track_external_ids: &[String],
    ) -> Result<RemotePlaylist> {
        let name = name.trim();
        if name.is_empty() {
            return Err(LekisError::invalid("empty playlist name"));
        }
        let machine_id = self.machine_identifier().await?;
        let uri = format!(
            "server://{machine_id}/com.plexapp.plugins.library/library/metadata/{}",
            track_external_ids.join(",")
        );
        let url = self.url(
            "/playlists",
            &[
                ("type", "audio".to_string()),
                ("title", name.to_string()),
                ("smart", "0".to_string()),
                ("uri", uri),
            ],
        )?;
        let mut request = self.client.post(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, "plex create playlist")?;
        let body = response.text().await.map_err(http::network)?;
        let external_id = xml::parse(&body)
            .ok()
            .and_then(|root| {
                root.children
                    .iter()
                    .find(|el| el.local_name().eq_ignore_ascii_case("Playlist"))
                    .and_then(|el| el.attr("ratingKey").map(|s| s.to_string()))
            })
            .unwrap_or_default();
        Ok(RemotePlaylist {
            external_id,
            name: name.to_string(),
            comment: None,
            track_count: track_external_ids.len() as u32,
            track_external_ids: track_external_ids.to_vec(),
        })
    }

    async fn add_to_playlist(
        &self,
        playlist_id: &str,
        track_external_ids: &[String],
    ) -> Result<()> {
        if playlist_id.trim().is_empty() || track_external_ids.is_empty() {
            return Ok(());
        }
        let machine_id = self.machine_identifier().await?;
        let uri = format!(
            "server://{machine_id}/com.plexapp.plugins.library/library/metadata/{}",
            track_external_ids.join(",")
        );
        let url = self.url(
            &format!("/playlists/{}/items", encode_path_segment(playlist_id)),
            &[("uri", uri)],
        )?;
        let mut request = self.client.put(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, "plex add to playlist")
    }

    async fn remove_from_playlist(
        &self,
        playlist_id: &str,
        track_external_id: &str,
        index: Option<usize>,
    ) -> Result<()> {
        if playlist_id.trim().is_empty() {
            return Err(LekisError::invalid("empty playlist ID"));
        }
        let root = self
            .container(
                &format!("/playlists/{}/items", encode_path_segment(playlist_id)),
                &[],
                "plex playlist items",
            )
            .await?;
        let tracks: Vec<&XmlElement> = root
            .children
            .iter()
            .filter(|el| el.local_name().eq_ignore_ascii_case("Track"))
            .collect();
        let playlist_item_id = index
            .and_then(|i| tracks.get(i).copied())
            .filter(|el| el.attr("ratingKey") == Some(track_external_id))
            .or_else(|| {
                tracks
                    .iter()
                    .copied()
                    .find(|el| el.attr("ratingKey") == Some(track_external_id))
            })
            .and_then(|el| el.attr("playlistItemID").map(|s| s.to_string()));
        let Some(item_id) = playlist_item_id else {
            return Ok(());
        };
        let url = self.url(
            &format!(
                "/playlists/{}/items/{}",
                encode_path_segment(playlist_id),
                encode_path_segment(&item_id)
            ),
            &[],
        )?;
        let mut request = self.client.delete(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, "plex remove from playlist")
    }

    async fn delete_playlist(&self, playlist_id: &str) -> Result<()> {
        if playlist_id.trim().is_empty() {
            return Err(LekisError::invalid("empty playlist ID"));
        }
        let url = self.url(
            &format!("/playlists/{}", encode_path_segment(playlist_id)),
            &[],
        )?;
        let mut request = self.client.delete(url);
        for (name, value) in self.headers() {
            request = request.header(name, value);
        }
        let response = request.send().await.map_err(http::network)?;
        http::ensure_status(&response, "plex delete playlist")
    }
}

impl Plex {
    /// 获取服务器的 `machineIdentifier`（用于创建/更新 Plex 歌单 URI）。
    async fn machine_identifier(&self) -> Result<String> {
        let root = self.container("/", &[], "plex identity").await?;
        root.attr("machineIdentifier")
            .map(|s| s.to_string())
            .filter(|s| !s.is_empty())
            .ok_or_else(|| LekisError::internal("plex server missing machineIdentifier"))
    }
    /// 取曲目的 `Part.key`（真正的文件路径）。
    async fn part_key(&self, external_id: &str) -> Result<String> {
        let root = self
            .container(
                &format!("/library/metadata/{}", encode_path_segment(external_id)),
                &[],
                "plex /library/metadata",
            )
            .await?;
        // 响应里是 `<MediaContainer><Track ...><Media><Part key="..."/></Media></Track>`。
        let track = root
            .children
            .iter()
            .find(|child| matches_local(child, "Track"))
            .or_else(|| root.child("Track"))
            .ok_or_else(|| {
                LekisError::new(
                    ErrorCode::NotFound,
                    format!("plex：曲目 {external_id} 不在资料库里"),
                )
            })?;
        let part = track
            .child("Media")
            .and_then(|media| media.child("Part"))
            .ok_or_else(|| {
                LekisError::new(
                    ErrorCode::NotFound,
                    format!("plex：曲目 {external_id} 没有可播放的 Part"),
                )
            })?;
        let key = part.attr("key").ok_or_else(|| {
            LekisError::new(
                ErrorCode::Internal,
                format!("plex：曲目 {external_id} 的 Part 没有 key"),
            )
        })?;
        if key.is_empty() {
            return Err(LekisError::new(
                ErrorCode::Internal,
                format!("plex：曲目 {external_id} 的 Part key 为空"),
            ));
        }
        Ok(key.to_string())
    }
}

fn matches_local(element: &XmlElement, name: &str) -> bool {
    element.local_name().eq_ignore_ascii_case(name)
}

/// 从 `/library/sections` 的结果里挑音乐库。
fn select_music_section(root: &XmlElement) -> Result<String> {
    let directories: Vec<&XmlElement> = root.children_named("Directory").collect();
    let pick = directories
        .iter()
        .find(|dir| {
            dir.attr("type")
                .is_some_and(|kind| kind.eq_ignore_ascii_case(MUSIC_SECTION_TYPE))
        })
        .or_else(|| {
            // 极老的服务器 / 第三方实现可能用 `music`。
            directories.iter().find(|dir| {
                dir.attr("type")
                    .is_some_and(|kind| kind.eq_ignore_ascii_case("music"))
            })
        });

    match pick {
        Some(dir) => dir
            .attr("key")
            .map(|key| key.to_string())
            .ok_or_else(|| LekisError::new(ErrorCode::Internal, "plex：音乐库 section 没有 key")),
        None => Err(LekisError::new(
            ErrorCode::NotFound,
            "plex：服务器上找不到音乐库（type=artist 的 section）",
        )),
    }
}

/// `Track` 元素 → [`RemoteTrack`]。
fn track_to_remote(track: &XmlElement) -> RemoteTrack {
    // Plex 把专辑和艺人放在 `parentTitle` / `grandparentTitle` 里；
    // 新版本也可能带 `<ParentTitle>` 这样的子元素，两种都认。
    let album = track
        .attr("parentTitle")
        .map(str::to_string)
        .or_else(|| track.child("parentTitle").map(|e| e.text.clone()))
        .filter(|album| !album.is_empty());
    let grandparent = track
        .attr("grandparentTitle")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let original_artist = track
        .attr("originalTitle")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let artist = original_artist
        .or_else(|| grandparent.clone())
        .unwrap_or_default();
    let album_artists = grandparent.into_iter().collect();

    let mbid = track
        .attributes
        .iter()
        .find(|(key, _)| key.eq_ignore_ascii_case("guid"))
        .map(|(_, value)| value.trim().to_string())
        .and_then(|guid| guid.strip_prefix("mbid://").map(str::to_string))
        .or_else(|| {
            // 新版本给 `<Guid id="mbid://..."/>` 子元素。
            track
                .children_named("Guid")
                .filter_map(|guid| guid.attr("id"))
                .find_map(|id| id.strip_prefix("mbid://").map(str::to_string))
        });

    let external_album_id = track
        .attr("parentRatingKey")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);

    RemoteTrack {
        external_album_id: external_album_id.clone(),
        album_artists,
        disc_no: track.attr_parse::<u32>("parentIndex").filter(|&n| n > 0),
        track_no: track.attr_parse::<u32>("index").filter(|&n| n > 0),
        external_id: track.attr("ratingKey").unwrap_or_default().to_string(),
        title: track.attr("title").unwrap_or_default().to_string(),
        artists: if artist.is_empty() {
            Vec::new()
        } else {
            vec![artist]
        },
        album,
        // Plex 的 duration 是毫秒，和我们的单位一致。
        duration_ms: track.attr_parse("duration").unwrap_or(0),
        mbid_recording: mbid,
        // Plex 的封面用 thumb 路径（`/library/metadata/{id}/thumb/...`），
        // 这里把 ratingKey 当封面 ID，取图时再拼 thumb 路径。
        cover_id: external_album_id.or_else(|| track.attr("ratingKey").map(str::to_string)),
    }
}

/// 路径段编码（ratingKey 一般是整数，但仍按通用规则处理）。
fn encode_path_segment(segment: &str) -> String {
    use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};
    const SET: &percent_encoding::AsciiSet = &NON_ALPHANUMERIC
        .remove(b'-')
        .remove(b'_')
        .remove(b'.')
        .remove(b'~');
    utf8_percent_encode(segment, SET).to_string()
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    /// 真实的 `/library/sections` 响应形状（两个库：一个电影，一个音乐）。
    const SECTIONS: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<MediaContainer size="2" allowSync="1" title1="Lekis">
  <Directory allowSync="1" art="/:/resources/movie-fanart.jpg" key="1" librarySectionID="1"
             librarySectionTitle="Movies" librarySectionUUID="uuid-1" type="movie" title="Movies" />
  <Directory allowSync="1" art="/:/resources/artist-fanart.jpg" key="3" librarySectionID="3"
             librarySectionTitle="Music" librarySectionUUID="uuid-3" type="artist" title="音乐" />
</MediaContainer>"#;

    /// `/library/sections/3/all?type=10` 的响应形状。
    const TRACKS: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<MediaContainer size="2" totalSize="2" offset="0">
  <Track ratingKey="1001" key="track-key-1001" guid="plex://track/5d07bca3"
         type="track" title="Bohemian Rhapsody" grandparentTitle="Queen"
         parentTitle="A Night at the Opera" parentRatingKey="900" duration="354000"
         addedAt="1714600000" index="11" parentIndex="1">
    <Media id="2001" duration="354000" bitrate="1411" audioChannels="2" audioCodec="flac" container="flac">
      <Part id="3001" key="part-key-3001" duration="354000" size="62500000" />
    </Media>
  </Track>
  <Track ratingKey="1002" key="track-key-1002" guid="mbid://b1a9c0f4-1c1e-4f5a-9a4e-000000000001"
         type="track" title="Love of My Life" grandparentTitle="Queen"
         parentTitle="A Night at the Opera" parentRatingKey="900" duration="219000"
         addedAt="1714500000" index="9" parentIndex="1">
    <Media id="2002" duration="219000" audioChannels="2" audioCodec="mp3" container="mp3">
      <Part id="3002" key="part-key-3002" duration="219000" />
    </Media>
  </Track>
</MediaContainer>"#;

    #[test]
    fn selects_first_music_section() {
        let root = xml::parse(SECTIONS).unwrap();
        assert_eq!(select_music_section(&root).unwrap(), "3");
    }

    #[test]
    fn falls_back_to_music_type_and_reports_missing_section() {
        let music = r#"<MediaContainer>
            <Directory key="7" type="music" title="Music" />
        </MediaContainer>"#;
        assert_eq!(
            select_music_section(&xml::parse(music).unwrap()).unwrap(),
            "7"
        );

        let none =
            r#"<MediaContainer><Directory key="1" type="movie" title="Movies" /></MediaContainer>"#;
        let error = select_music_section(&xml::parse(none).unwrap()).unwrap_err();
        assert_eq!(error.code, ErrorCode::NotFound);
    }

    #[test]
    fn parses_track_list() {
        let root = xml::parse(TRACKS).unwrap();
        let tracks: Vec<RemoteTrack> = root.children_named("Track").map(track_to_remote).collect();
        assert_eq!(tracks.len(), 2);

        assert_eq!(tracks[0].external_id, "1001");
        assert_eq!(tracks[0].title, "Bohemian Rhapsody");
        assert_eq!(tracks[0].artists, vec!["Queen".to_string()]);
        assert_eq!(tracks[0].album_artists, vec!["Queen".to_string()]);
        assert_eq!(tracks[0].album.as_deref(), Some("A Night at the Opera"));
        assert_eq!(tracks[0].external_album_id.as_deref(), Some("900"));
        assert_eq!(tracks[0].disc_no, Some(1));
        assert_eq!(tracks[0].track_no, Some(11));
        assert_eq!(tracks[0].duration_ms, 354_000);
        // ratingKey 本身就是封面 ID 的来源（父专辑优先）。
        assert_eq!(tracks[0].cover_id.as_deref(), Some("900"));
        assert_eq!(tracks[0].mbid_recording, None);

        // `<Track>` 上的 `mbid://` guid 直接当 MusicBrainz 录音 ID。
        assert_eq!(
            tracks[1].mbid_recording.as_deref(),
            Some("b1a9c0f4-1c1e-4f5a-9a4e-000000000001")
        );
        assert_eq!(tracks[1].duration_ms, 219_000);
    }

    #[test]
    fn mbid_from_guid_child_element() {
        let xml_text = r#"<MediaContainer><Track ratingKey="5" title="X" duration="1000">
            <Guid id="mbid://11111111-2222-3333-4444-555555555555" />
        </Track></MediaContainer>"#;
        let root = xml::parse(xml_text).unwrap();
        let track = track_to_remote(root.child("Track").unwrap());
        assert_eq!(
            track.mbid_recording.as_deref(),
            Some("11111111-2222-3333-4444-555555555555")
        );
    }

    #[test]
    fn incremental_cutoff_breaks_on_older_tracks() {
        // 模拟 list_tracks 的过滤逻辑：addedAt 倒序，遇到比 cutoff 老的就停。
        let root = xml::parse(TRACKS).unwrap();
        let cutoff_seconds = 1714600000i64; // 第一首歌加入的时间
        let mut kept = Vec::new();
        for track in root.children_named("Track") {
            if let Some(added) = track.attr_parse::<i64>("addedAt") {
                if added < cutoff_seconds {
                    break;
                }
            }
            kept.push(track_to_remote(track));
        }
        assert_eq!(kept.len(), 1, "只应保留 addedAt >= cutoff 的曲目");
        assert_eq!(kept[0].external_id, "1001");
    }

    #[test]
    fn extracts_part_key_for_streaming() {
        let root = xml::parse(TRACKS).unwrap();
        // 复刻 part_key() 的取法。
        let track = root
            .children
            .iter()
            .find(|child| matches_local(child, "Track"))
            .unwrap();
        let part = track
            .child("Media")
            .and_then(|media| media.child("Part"))
            .unwrap();
        assert_eq!(part.attr("key"), Some("part-key-3001"));
    }

    #[test]
    fn constructor_rejects_bad_arguments() {
        assert_eq!(
            Plex::new("192.168.1.10:32400", "t".into())
                .unwrap_err()
                .code,
            ErrorCode::InvalidArgument
        );
        assert_eq!(
            Plex::new("http://x:32400", "  ".into()).unwrap_err().code,
            ErrorCode::InvalidArgument
        );
        let plex = Plex::new("http://x:32400/", "abc".into()).unwrap();
        assert_eq!(plex.base_url, "http://x:32400");
        assert_eq!(plex.kind(), SourceKind::Plex);
    }

    #[test]
    fn token_stays_in_headers_not_url() {
        let plex = Plex::new("http://x:32400", "super-secret-token".into()).unwrap();
        let url = plex
            .url("/library/sections/3/all", &[("type", "10".to_string())])
            .unwrap();
        assert!(
            !url.as_str().contains("super-secret-token"),
            "token 不能出现在 URL 里：{url}"
        );
        let headers = plex.headers();
        assert!(headers
            .iter()
            .any(|(name, value)| *name == "X-Plex-Token" && value == "super-secret-token"));
        assert!(headers.iter().any(|(name, _)| *name == "Accept"));
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod server_lyrics_tests {
    use super::*;
    use std::io::{Read, Write};

    #[tokio::test]
    async fn lrc_stream_uses_plex_auth_and_rejects_external_key() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let task = std::thread::spawn(move || {
            for (expected, body) in [
                ("/library/metadata/42", "<MediaContainer><Track><Media><Part><Stream streamType=\"4\" format=\"lrc\" key=\"/library/parts/4/lyrics\"/></Part></Media></Track></MediaContainer>"),
                ("/library/parts/4/lyrics", "[00:01.00]Hello"),
                ("/library/metadata/43", "<MediaContainer><Track><Media><Part><Stream streamType=\"4\" format=\"lrc\" key=\"https://evil.invalid/lyrics\"/></Part></Media></Track></MediaContainer>"),
            ] {
                let (mut stream, _) = listener.accept().unwrap();
                let mut buf = [0; 4096]; let count = stream.read(&mut buf).unwrap();
                let request = String::from_utf8_lossy(&buf[..count]).to_ascii_lowercase();
                assert!(request.starts_with(&format!("get {expected} ")));
                assert!(request.contains("x-plex-token: secret"));
                write!(stream, "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len()).unwrap();
            }
        });
        let plex = Plex::new(&format!("http://{addr}"), "secret".into()).unwrap();
        let lyric = plex.lyrics("42").await.unwrap().unwrap();
        assert_eq!(lyric.format, LyricsFormat::Lrc);
        assert_eq!(lyric.content, "[00:01.00]Hello");
        assert!(plex.lyrics("43").await.is_err());
        task.join().unwrap();
    }

    #[tokio::test]
    async fn does_not_forward_plex_token_on_redirect() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let task = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut buf = [0; 4096];
            let _ = stream.read(&mut buf).unwrap();
            stream.write_all(b"HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:9/steal\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").unwrap();
        });
        let plex = Plex::new(&format!("http://{addr}"), "secret".into()).unwrap();
        assert!(plex.lyrics("42").await.is_err());
        task.join().unwrap();
    }
}

// ---------------------------------------------------------------------------
// Plex PIN / QR 授权登录与自动发现（SRC-06）
// ---------------------------------------------------------------------------

/// `plex.tv/api/v2/pins` 生成的一次授权 PIN（用户打开网页或扫码输入 `code`）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlexPin {
    /// plex.tv 分配的 PIN ID（轮询授权状态用）。
    pub id: i64,
    /// 4 位短码（例如 `"ABCD"`）。
    pub code: String,
    /// 本次授权绑定的客户端标识符（轮询与后续发现服务器须复用同一个）。
    pub client_identifier: String,
    /// 供浏览器打开或生成二维码的授权页 URL。
    pub auth_url: String,
    /// 有效期（秒）。
    pub expires_in: i64,
}

/// 轮询 PIN 状态的结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlexPinStatus {
    /// 是否已完成授权。
    pub authorized: bool,
    /// 授权成功后 plex.tv 下发的 `X-Plex-Token`（未授权时为 `None`）。
    pub auth_token: Option<String>,
    /// 剩余有效秒数（0 表示已过期）。
    pub expires_in: i64,
}

/// 通过 `plex.tv/api/v2/resources` 发现的一台 Plex Media Server。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlexServerResource {
    /// 服务器显示名称。
    pub name: String,
    /// 客户端标识符（服务器机器 ID）。
    pub client_identifier: String,
    /// 是否由当前用户自有。
    pub owned: bool,
    /// 可用连接地址列表（局域网地址优先，随后是公网 / 中继地址）。
    pub connections: Vec<String>,
    /// 该服务器专用的访问令牌（若为共享服务器可能与账号主 token 不同）。
    pub access_token: Option<String>,
}

fn plex_tv_headers(client_id: &str) -> [(&'static str, String); 4] {
    [
        ("Accept", "application/json".to_string()),
        ("X-Plex-Product", "LekisMusic".to_string()),
        ("X-Plex-Version", env!("CARGO_PKG_VERSION").to_string()),
        (CLIENT_IDENTIFIER_HEADER, client_id.to_string()),
    ]
}

/// 向 `https://plex.tv/api/v2/pins` 申请一个新的 4 位 PIN 授权码（SRC-06）。
pub async fn create_pin() -> Result<PlexPin> {
    create_pin_at("https://plex.tv").await
}

async fn create_pin_at(host: &str) -> Result<PlexPin> {
    let client = http::client()?;
    let client_id = uuid::Uuid::new_v4().simple().to_string();
    let url = format!("{}/api/v2/pins?strong=true", host.trim_end_matches('/'));
    let mut req = client.post(&url);
    for (k, v) in plex_tv_headers(&client_id) {
        req = req.header(k, v);
    }
    let resp = req.send().await.map_err(http::network)?;
    http::ensure_status(&resp, "plex create pin")?;
    let val: serde_json::Value = resp.json().await.map_err(http::network)?;
    let id = val
        .get("id")
        .and_then(|v| v.as_i64())
        .ok_or_else(|| LekisError::internal("plex pin response missing id"))?;
    let code = val
        .get("code")
        .and_then(|v| v.as_str())
        .ok_or_else(|| LekisError::internal("plex pin response missing code"))?
        .to_string();
    let expires_in = val
        .get("expiresIn")
        .and_then(|v| v.as_i64())
        .unwrap_or(1800);
    let auth_url = format!(
        "https://app.plex.tv/auth#?clientID={client_id}&code={code}&context%5Bdevice%5D%5Bproduct%5D=LekisMusic"
    );
    Ok(PlexPin {
        id,
        code,
        client_identifier: client_id,
        auth_url,
        expires_in,
    })
}

/// 轮询某个 Plex PIN 是否已被用户在网页/扫码确认授权（SRC-06）。
pub async fn poll_pin(pin_id: i64, client_identifier: &str) -> Result<PlexPinStatus> {
    poll_pin_at("https://plex.tv", pin_id, client_identifier).await
}

async fn poll_pin_at(host: &str, pin_id: i64, client_identifier: &str) -> Result<PlexPinStatus> {
    let client = http::client()?;
    let url = format!("{}/api/v2/pins/{pin_id}", host.trim_end_matches('/'));
    let mut req = client.get(&url);
    for (k, v) in plex_tv_headers(client_identifier) {
        req = req.header(k, v);
    }
    let resp = req.send().await.map_err(http::network)?;
    http::ensure_status(&resp, "plex poll pin")?;
    let val: serde_json::Value = resp.json().await.map_err(http::network)?;
    let auth_token = val
        .get("authToken")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let expires_in = val.get("expiresIn").and_then(|v| v.as_i64()).unwrap_or(0);
    Ok(PlexPinStatus {
        authorized: auth_token.is_some(),
        auth_token,
        expires_in,
    })
}

/// 使用已获得的 `X-Plex-Token` 从 plex.tv 列出用户关联的 Plex Media Server 列表（SRC-06）。
pub async fn discover_resources(
    auth_token: &str,
    client_identifier: &str,
) -> Result<Vec<PlexServerResource>> {
    discover_resources_at("https://plex.tv", auth_token, client_identifier).await
}

async fn discover_resources_at(
    host: &str,
    auth_token: &str,
    client_identifier: &str,
) -> Result<Vec<PlexServerResource>> {
    if auth_token.trim().is_empty() {
        return Err(LekisError::invalid("Plex auth token 不能为空"));
    }
    let client = http::client()?;
    let url = format!(
        "{}/api/v2/resources?includeHttps=1&includeRelay=1",
        host.trim_end_matches('/')
    );
    let mut req = client.get(&url).header("X-Plex-Token", auth_token.trim());
    for (k, v) in plex_tv_headers(client_identifier) {
        req = req.header(k, v);
    }
    let resp = req.send().await.map_err(http::network)?;
    http::ensure_status(&resp, "plex resources")?;
    let arr: Vec<serde_json::Value> = resp.json().await.map_err(http::network)?;
    let mut out = Vec::new();
    for item in arr {
        let provides = item
            .get("provides")
            .and_then(|v| v.as_str())
            .unwrap_or_default();
        if !provides.split(',').any(|p| p.trim() == "server") {
            continue;
        }
        let name = item
            .get("name")
            .and_then(|v| v.as_str())
            .unwrap_or("Plex Server")
            .to_string();
        let client_identifier = item
            .get("clientIdentifier")
            .and_then(|v| v.as_str())
            .unwrap_or_default()
            .to_string();
        let owned = item.get("owned").and_then(|v| v.as_bool()).unwrap_or(false);
        let access_token = item
            .get("accessToken")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        let mut local_urls = Vec::new();
        let mut remote_urls = Vec::new();
        if let Some(conns) = item.get("connections").and_then(|v| v.as_array()) {
            for conn in conns {
                let Some(uri) = conn
                    .get("uri")
                    .and_then(|v| v.as_str())
                    .map(str::trim)
                    .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
                else {
                    continue;
                };
                let is_local = conn.get("local").and_then(|v| v.as_bool()).unwrap_or(false);
                if is_local {
                    local_urls.push(uri.to_string());
                } else {
                    remote_urls.push(uri.to_string());
                }
            }
        }
        let mut connections = local_urls;
        connections.extend(remote_urls);
        if !connections.is_empty() {
            out.push(PlexServerResource {
                name,
                client_identifier,
                owned,
                connections,
                access_token,
            });
        }
    }
    Ok(out)
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod pin_tests {
    use super::*;
    use std::io::{Read, Write};

    #[tokio::test]
    async fn pin_create_poll_and_discover_roundtrip() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let responses = [
            r#"{"id":991,"code":"WXYZ","expiresIn":1800}"#.to_string(),
            r#"{"id":991,"code":"WXYZ","authToken":"tok-abc","expiresIn":1700}"#.to_string(),
            r#"[{"name":"Home NAS","clientIdentifier":"srv-1","provides":"server","owned":true,"accessToken":"srv-tok","connections":[{"uri":"https://remote.example:32400","local":false},{"uri":"http://192.168.1.50:32400","local":true}]}]"#.to_string(),
        ];
        let server = std::thread::spawn(move || {
            for body in responses {
                let (mut stream, _) = listener.accept().unwrap();
                let mut buf = [0u8; 4096];
                let _ = stream.read(&mut buf).unwrap();
                write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                )
                .unwrap();
            }
        });
        let host = format!("http://{addr}");
        let pin = create_pin_at(&host).await.unwrap();
        assert_eq!(pin.id, 991);
        assert_eq!(pin.code, "WXYZ");
        assert!(pin.auth_url.contains("WXYZ"));

        let status = poll_pin_at(&host, pin.id, &pin.client_identifier)
            .await
            .unwrap();
        assert!(status.authorized);
        assert_eq!(status.auth_token.as_deref(), Some("tok-abc"));

        let servers = discover_resources_at(&host, "tok-abc", &pin.client_identifier)
            .await
            .unwrap();
        assert_eq!(servers.len(), 1);
        assert_eq!(servers[0].name, "Home NAS");
        assert_eq!(servers[0].connections[0], "http://192.168.1.50:32400");
        server.join().unwrap();
    }

    #[tokio::test]
    async fn transcode_stream_uses_metadata_path_kbps_and_mp3_endpoint() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let xml = r#"<MediaContainer size="1">
            <Track ratingKey="42" title="Test">
                <Media><Part key="/library/parts/99/file.flac"/></Media>
            </Track>
        </MediaContainer>"#;
        let server_thread = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut buf = [0u8; 4096];
            let _ = stream.read(&mut buf).unwrap();
            write!(
                stream,
                "HTTP/1.1 200 OK\r\nContent-Type: application/xml\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{xml}",
                xml.len()
            )
            .unwrap();
        });

        let plex = Plex::new(&format!("http://{addr}"), "test-token".to_string()).unwrap();
        let target = plex
            .stream("42", StreamQuality::Transcode { max_kbps: 192 })
            .await
            .unwrap();
        server_thread.join().unwrap();

        assert!(!target.seekable);
        assert!(
            target
                .url
                .contains("/music/:/transcode/universal/start.mp3?"),
            "expected .mp3 transcode endpoint, got {}",
            target.url
        );
        assert!(
            target.url.contains("path=%2Flibrary%2Fmetadata%2F42"),
            "expected metadata path, got {}",
            target.url
        );
        assert!(
            target.url.contains("maxAudioBitrate=192"),
            "expected kbps bitrate (192), got {}",
            target.url
        );
        assert!(
            target.url.contains("audioCodec=mp3"),
            "expected audioCodec=mp3, got {}",
            target.url
        );
    }
}
