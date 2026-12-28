//! DLNA / UPnP MediaServer 客户端（SRC-09，`ContentDirectory:1`）。
//!
//! 给定设备的 UPnP 根描述 XML URL（例如 `http://192.168.1.10:8200/rootDesc.xml`），
//! 本模块会：
//! 1. 拉取设备描述 XML 并定位 `urn:schemas-upnp-org:service:ContentDirectory:1` 的 `controlURL`；
//! 2. 通过 SOAP `Browse`（`BrowseDirectChildren`）迭代遍历音频容器，解析 DIDL-Lite 元数据；
//! 3. 将每条音频曲目的直链 `<res>` URL 映射为 [`MediaServer::stream`] 可播放地址，
//!    并按需返回 `<upnp:albumArtURI>` 专辑封面字节。

use crate::xml::{self, XmlElement};
use crate::{http, MediaServer, RemoteTrack, StreamQuality, StreamTarget};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, Result, SourceKind};
use reqwest::Url;
use std::collections::{HashMap, HashSet, VecDeque};
use tokio::sync::Mutex;

const CONTENT_DIRECTORY_SERVICE: &str = "urn:schemas-upnp-org:service:ContentDirectory:1";
const BROWSE_PAGE_SIZE: u32 = 200;
const MAX_CONTAINERS: usize = 2_000;
const MAX_TRACKS: usize = 50_000;

#[derive(Debug, Clone)]
struct DlnaTrackEntry {
    track: RemoteTrack,
    stream_url: String,
    artwork_url: Option<String>,
}

/// DLNA / UPnP MediaServer 客户端。
pub struct DlnaMediaServer {
    /// 设备描述 XML 地址（如 `http://192.168.1.10:8200/rootDesc.xml`）。
    location_url: String,
    client: reqwest::Client,
    /// 缓存解析出的 `ContentDirectory:1` SOAP controlURL。
    control_url: Mutex<Option<String>>,
    /// 遍历后的曲目索引（`external_id` -> 音频直链与封面地址）。
    catalog: Mutex<Option<Vec<DlnaTrackEntry>>>,
    /// 按 `external_id` 快速查找直链与封面地址。
    by_id: Mutex<HashMap<String, (String, Option<String>)>>,
    /// 按专辑名称快速查找封面地址。
    art_by_album: Mutex<HashMap<String, String>>,
}

impl DlnaMediaServer {
    /// 创建客户端（构造时不发网络请求）。
    pub fn new(location_url: &str) -> Result<Self> {
        let trimmed = location_url.trim();
        if !(trimmed.starts_with("http://") || trimmed.starts_with("https://")) {
            return Err(LekisError::invalid(
                "DLNA MediaServer 地址必须以 http(s):// 开头",
            ));
        }
        Ok(Self {
            location_url: trimmed.to_string(),
            client: http::client().unwrap_or_default(),
            control_url: Mutex::new(None),
            catalog: Mutex::new(None),
            by_id: Mutex::new(HashMap::new()),
            art_by_album: Mutex::new(HashMap::new()),
        })
    }

    async fn resolve_control_url(&self) -> Result<String> {
        if let Some(cached) = self.control_url.lock().await.clone() {
            return Ok(cached);
        }
        let base = Url::parse(&self.location_url)
            .map_err(|e| LekisError::invalid(format!("DLNA URL 无效：{e}")))?;
        let resp = self
            .client
            .get(base.clone())
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&resp, "dlna device description")?;
        let body = resp.text().await.map_err(http::network)?;
        let root = xml::parse(&body)?;
        let raw_ctrl = find_content_directory_control_url(&root).ok_or_else(|| {
            LekisError::new(
                ErrorCode::Unsupported,
                "设备未暴露 UPnP ContentDirectory:1 服务",
            )
        })?;
        let resolved = base
            .join(raw_ctrl.trim())
            .map_err(|e| LekisError::invalid(format!("DLNA controlURL 无效：{e}")))?
            .to_string();
        *self.control_url.lock().await = Some(resolved.clone());
        Ok(resolved)
    }

    /// 调用一次 `ContentDirectory:1#Browse`。
    async fn browse_children(
        &self,
        control_url: &str,
        object_id: &str,
        start: u32,
        count: u32,
    ) -> Result<(String, u32, u32)> {
        let envelope = format!(
            concat!(
                r#"<?xml version="1.0" encoding="utf-8"?>"#,
                r#"<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" "#,
                r#"s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">"#,
                r#"<s:Body><u:Browse xmlns:u="{svc}">"#,
                r#"<ObjectID>{obj}</ObjectID>"#,
                r#"<BrowseFlag>BrowseDirectChildren</BrowseFlag>"#,
                r#"<Filter>*</Filter>"#,
                r#"<StartingIndex>{start}</StartingIndex>"#,
                r#"<RequestedCount>{count}</RequestedCount>"#,
                r#"<SortCriteria></SortCriteria>"#,
                r#"</u:Browse></s:Body></s:Envelope>"#
            ),
            svc = CONTENT_DIRECTORY_SERVICE,
            obj = xml_escape(object_id),
            start = start,
            count = count,
        );
        let resp = self
            .client
            .post(control_url)
            .header("Content-Type", "text/xml; charset=\"utf-8\"")
            .header(
                "SOAPACTION",
                format!("\"{CONTENT_DIRECTORY_SERVICE}#Browse\""),
            )
            .body(envelope)
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&resp, "dlna browse")?;
        let body = resp.text().await.map_err(http::network)?;
        let root = xml::parse(&body)?;
        let result_xml = find_descendant_text(&root, "Result").unwrap_or_default();
        let returned = find_descendant_text(&root, "NumberReturned")
            .and_then(|v| v.trim().parse::<u32>().ok())
            .unwrap_or(0);
        let total = find_descendant_text(&root, "TotalMatches")
            .and_then(|v| v.trim().parse::<u32>().ok())
            .unwrap_or(returned);
        Ok((result_xml, returned, total))
    }

    /// 完整遍历 ContentDirectory 中的音频目录（带循环保护与上限）。
    async fn load_catalog(&self) -> Result<Vec<DlnaTrackEntry>> {
        if let Some(cached) = self.catalog.lock().await.clone() {
            return Ok(cached);
        }
        let control_url = self.resolve_control_url().await?;
        let base = Url::parse(&self.location_url).ok();
        let mut queue: VecDeque<String> = VecDeque::from(["0".to_string()]);
        let mut visited: HashSet<String> = HashSet::from(["0".to_string()]);
        let mut tracks: Vec<DlnaTrackEntry> = Vec::new();
        let mut seen_tracks: HashSet<String> = HashSet::new();

        while let Some(container_id) = queue.pop_front() {
            if visited.len() > MAX_CONTAINERS || tracks.len() >= MAX_TRACKS {
                break;
            }
            let mut start = 0u32;
            loop {
                let (didl_xml, returned, total) = match self
                    .browse_children(&control_url, &container_id, start, BROWSE_PAGE_SIZE)
                    .await
                {
                    Ok(res) => res,
                    Err(e) => {
                        if container_id == "0" && start == 0 {
                            return Err(e);
                        }
                        tracing::debug!(
                            target: "providers::dlna",
                            container = %container_id,
                            error = %e,
                            "skipping unreadable DLNA container"
                        );
                        break;
                    }
                };
                if didl_xml.trim().is_empty() {
                    break;
                }
                let Ok(didl) = xml::parse(&didl_xml) else {
                    break;
                };
                let mut page_count = 0u32;
                for child in &didl.children {
                    page_count += 1;
                    match child.local_name() {
                        "container" => {
                            if let Some(cid) = child.attr("id").map(str::trim) {
                                if !cid.is_empty()
                                    && visited.len() < MAX_CONTAINERS
                                    && !is_non_music_container(child)
                                    && visited.insert(cid.to_string())
                                {
                                    queue.push_back(cid.to_string());
                                }
                            }
                        }
                        "item" => {
                            if tracks.len() >= MAX_TRACKS {
                                break;
                            }
                            if let Some(entry) = parse_didl_audio_item(child, base.as_ref()) {
                                if seen_tracks.insert(entry.track.external_id.clone()) {
                                    tracks.push(entry);
                                }
                            }
                        }
                        _ => {}
                    }
                }
                let step = returned.max(page_count);
                if step == 0 {
                    break;
                }
                if total > 0 {
                    if start.saturating_add(step) >= total {
                        break;
                    }
                } else if step < BROWSE_PAGE_SIZE {
                    break;
                }
                start = start.saturating_add(step);
            }
        }

        let mut map = self.by_id.lock().await;
        map.clear();
        let mut album_art = self.art_by_album.lock().await;
        album_art.clear();
        for entry in &tracks {
            map.insert(
                entry.track.external_id.clone(),
                (entry.stream_url.clone(), entry.artwork_url.clone()),
            );
            if let (Some(album), Some(art)) = (
                entry.track.external_album_id.as_deref(),
                entry.artwork_url.as_deref(),
            ) {
                album_art
                    .entry(album.to_string())
                    .or_insert_with(|| art.to_string());
            }
        }
        drop(album_art);
        drop(map);
        *self.catalog.lock().await = Some(tracks.clone());
        Ok(tracks)
    }
}

#[async_trait]
impl MediaServer for DlnaMediaServer {
    fn kind(&self) -> SourceKind {
        SourceKind::Dlna
    }

    async fn ping(&self) -> Result<()> {
        let ctrl = self.resolve_control_url().await?;
        self.browse_children(&ctrl, "0", 0, 1).await.map(|_| ())
    }

    async fn list_tracks(
        &self,
        offset: u32,
        limit: u32,
        _since_ms: Option<i64>,
    ) -> Result<Vec<RemoteTrack>> {
        if offset == 0 {
            *self.catalog.lock().await = None;
        }
        let all = self.load_catalog().await?;
        let start = offset as usize;
        if start >= all.len() {
            return Ok(Vec::new());
        }
        let end = start.saturating_add(limit as usize).min(all.len());
        Ok(all[start..end].iter().map(|e| e.track.clone()).collect())
    }

    async fn stream(&self, external_id: &str, _quality: StreamQuality) -> Result<StreamTarget> {
        if let Some((url, _)) = self.by_id.lock().await.get(external_id).cloned() {
            return Ok(StreamTarget {
                url,
                headers: Vec::new(),
                seekable: true,
            });
        }
        // 冷启动播放已入库的曲目时，`external_id` 本身或重扫缓存都可解析出直链。
        if external_id.starts_with("http://") || external_id.starts_with("https://") {
            return Ok(StreamTarget {
                url: external_id.to_string(),
                headers: Vec::new(),
                seekable: true,
            });
        }
        let _ = self.load_catalog().await?;
        if let Some((url, _)) = self.by_id.lock().await.get(external_id).cloned() {
            return Ok(StreamTarget {
                url,
                headers: Vec::new(),
                seekable: true,
            });
        }
        Err(LekisError::not_found(format!(
            "DLNA track {external_id} not found"
        )))
    }

    async fn album_artwork(&self, album_id: &str) -> Result<Option<Vec<u8>>> {
        // 先查索引（曲目 external_id 或专辑名），切勿直接把音频流直链当封面整文件拉回内存。
        let lookup = |by_id: &HashMap<String, (String, Option<String>)>,
                      art_by_album: &HashMap<String, String>| {
            if let Some((_, art)) = by_id.get(album_id) {
                return Some(art.clone());
            }
            if let Some(art) = art_by_album.get(album_id) {
                return Some(Some(art.clone()));
            }
            None
        };

        let mut resolved = {
            let by_id = self.by_id.lock().await;
            let art_by_album = self.art_by_album.lock().await;
            lookup(&by_id, &art_by_album)
        };
        if resolved.is_none() && self.catalog.lock().await.is_none() {
            let _ = self.load_catalog().await;
            let by_id = self.by_id.lock().await;
            let art_by_album = self.art_by_album.lock().await;
            resolved = lookup(&by_id, &art_by_album);
        }

        let Some(url) = resolved.flatten() else {
            return Ok(None);
        };
        let mut resp = self.client.get(&url).send().await.map_err(http::network)?;
        if !resp.status().is_success() {
            return Ok(None);
        }
        const MAX_ARTWORK_BYTES: usize = 16 * 1024 * 1024;
        if resp
            .content_length()
            .is_some_and(|n| n > MAX_ARTWORK_BYTES as u64)
        {
            return Ok(None);
        }
        let mut bytes = Vec::new();
        while let Some(chunk) = resp.chunk().await.map_err(http::network)? {
            if bytes.len().saturating_add(chunk.len()) > MAX_ARTWORK_BYTES {
                return Ok(None);
            }
            bytes.extend_from_slice(&chunk);
        }
        if bytes.is_empty() {
            return Ok(None);
        }
        Ok(Some(bytes))
    }

    async fn scrobble(&self, _external_id: &str, _played_at_ms: i64) -> Result<()> {
        Ok(())
    }
}

fn find_content_directory_control_url(el: &XmlElement) -> Option<String> {
    if el.local_name().eq_ignore_ascii_case("service") {
        let st = el
            .child("serviceType")
            .map(|c| c.text.trim())
            .unwrap_or_default();
        if st.eq_ignore_ascii_case(CONTENT_DIRECTORY_SERVICE)
            || st.to_ascii_lowercase().contains("contentdirectory")
        {
            if let Some(ctrl) = el.child("controlURL") {
                let t = ctrl.text.trim();
                if !t.is_empty() {
                    return Some(t.to_string());
                }
            }
        }
    }
    for child in &el.children {
        if let Some(found) = find_content_directory_control_url(child) {
            return Some(found);
        }
    }
    None
}

fn find_descendant_text(el: &XmlElement, local: &str) -> Option<String> {
    if el.local_name().eq_ignore_ascii_case(local) {
        return Some(el.text.clone());
    }
    for child in &el.children {
        if let Some(found) = find_descendant_text(child, local) {
            return Some(found);
        }
    }
    None
}

fn is_non_music_container(el: &XmlElement) -> bool {
    let cls = el
        .child("class")
        .map(|c| c.text.trim().to_ascii_lowercase())
        .unwrap_or_default();
    if cls.contains("video") || cls.contains("photo") || cls.contains("image") {
        return true;
    }
    let title = el
        .child("title")
        .map(|c| c.text.trim().to_ascii_lowercase())
        .unwrap_or_default();
    matches!(
        title.as_str(),
        "video" | "videos" | "photos" | "pictures" | "images" | "视频" | "照片" | "图片"
    )
}

fn parse_didl_audio_item(item: &XmlElement, base: Option<&Url>) -> Option<DlnaTrackEntry> {
    let class = item
        .child("class")
        .map(|c| c.text.trim().to_ascii_lowercase())
        .unwrap_or_default();
    let res = item
        .children_named("res")
        .find(|r| {
            let proto = r
                .attr("protocolInfo")
                .unwrap_or_default()
                .to_ascii_lowercase();
            let url = r.text.trim();
            !url.is_empty() && proto.contains("audio")
        })
        .or_else(|| {
            if !class.contains("audioitem") {
                return None;
            }
            item.children_named("res").find(|r| {
                let proto = r
                    .attr("protocolInfo")
                    .unwrap_or_default()
                    .to_ascii_lowercase();
                let url = r.text.trim();
                !url.is_empty() && !proto.contains("image/") && !proto.contains("video/")
            })
        })?;
    let raw_url = res.text.trim();
    let stream_url = resolve_url(raw_url, base)?;
    let title = item
        .child("title")
        .map(|c| c.text.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "Untitled".to_string());
    let artist = item
        .child("artist")
        .or_else(|| item.child("creator"))
        .map(|c| c.text.trim().to_string())
        .filter(|s| !s.is_empty());
    let album = item
        .child("album")
        .map(|c| c.text.trim().to_string())
        .filter(|s| !s.is_empty());
    let track_no = item
        .child("originalTrackNumber")
        .and_then(|c| c.text.trim().parse::<u32>().ok());
    let duration_ms = res
        .attr("duration")
        .and_then(parse_dlna_duration_ms)
        .unwrap_or(0);
    let artwork_url = item
        .child("albumArtURI")
        .map(|c| c.text.trim())
        .filter(|s| !s.is_empty())
        .and_then(|raw| resolve_url(raw, base));

    // 用直链作为稳定 external_id：即便设备重启后重新分配 objectID，冷启动仍可直接播放。
    let external_id = stream_url.clone();
    let artists = artist.into_iter().collect::<Vec<_>>();
    Some(DlnaTrackEntry {
        track: RemoteTrack {
            external_id,
            title,
            artists: artists.clone(),
            album: album.clone(),
            external_album_id: album,
            album_artists: artists,
            disc_no: None,
            track_no,
            duration_ms,
            mbid_recording: None,
            cover_id: artwork_url.clone(),
        },
        stream_url,
        artwork_url,
    })
}

fn resolve_url(raw: &str, base: Option<&Url>) -> Option<String> {
    if raw.starts_with("http://") || raw.starts_with("https://") {
        return Some(raw.to_string());
    }
    base?.join(raw).ok().map(|u| u.to_string())
}

fn parse_dlna_duration_ms(raw: &str) -> Option<u64> {
    let parts: Vec<&str> = raw.trim().split(':').collect();
    if parts.len() != 3 {
        return None;
    }
    let h: u64 = parts[0].parse().ok()?;
    let m: u64 = parts[1].parse().ok()?;
    let s: f64 = parts[2].parse().ok()?;
    if !s.is_finite() || s < 0.0 {
        return None;
    }
    Some(((h * 3600 + m * 60) as f64 * 1000.0 + s * 1000.0).round() as u64)
}

fn xml_escape(raw: &str) -> String {
    raw.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;")
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use std::io::{Read, Write};

    #[test]
    fn parses_duration_and_didl_audio_item() {
        assert_eq!(parse_dlna_duration_ms("0:04:12.500"), Some(252_500));
        let xml = r#"<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
            <item id="64$1">
                <dc:title>Moonlight</dc:title>
                <upnp:artist>Claude</upnp:artist>
                <upnp:album>Suite</upnp:album>
                <upnp:originalTrackNumber>3</upnp:originalTrackNumber>
                <upnp:class>object.item.audioItem.musicTrack</upnp:class>
                <upnp:albumArtURI>/art/1.jpg</upnp:albumArtURI>
                <res protocolInfo="http-get:*:audio/flac:*" duration="0:03:20.000">/media/1.flac</res>
            </item>
        </DIDL-Lite>"#;
        let root = xml::parse(xml).unwrap();
        let base = Url::parse("http://192.168.1.9:8200/rootDesc.xml").unwrap();
        let entry = parse_didl_audio_item(&root.children[0], Some(&base)).unwrap();
        assert_eq!(entry.track.title, "Moonlight");
        assert_eq!(entry.track.artists, vec!["Claude"]);
        assert_eq!(entry.track.album.as_deref(), Some("Suite"));
        assert_eq!(entry.track.track_no, Some(3));
        assert_eq!(entry.track.duration_ms, 200_000);
        assert_eq!(entry.stream_url, "http://192.168.1.9:8200/media/1.flac");
        assert_eq!(
            entry.artwork_url.as_deref(),
            Some("http://192.168.1.9:8200/art/1.jpg")
        );
    }

    #[test]
    fn didl_skips_leading_image_res_and_picks_audio_stream() {
        let xml = r#"<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
            <item id="64$2">
                <dc:title>Cover First</dc:title>
                <upnp:artist>Artist</upnp:artist>
                <upnp:class>object.item.audioItem.musicTrack</upnp:class>
                <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_TN">/covers/2.jpg</res>
                <res protocolInfo="http-get:*:audio/flac:*" duration="0:02:10">/media/2.flac</res>
            </item>
        </DIDL-Lite>"#;
        let root = xml::parse(xml).unwrap();
        let base = Url::parse("http://192.168.1.9:8200/rootDesc.xml").unwrap();
        let entry = parse_didl_audio_item(&root.children[0], Some(&base)).unwrap();
        assert_eq!(entry.stream_url, "http://192.168.1.9:8200/media/2.flac");
    }

    #[tokio::test]
    async fn walks_content_directory_and_streams_track() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let desc = r#"<root><device><serviceList><service>
            <serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
            <controlURL>/ctl/ContentDir</controlURL>
        </service></serviceList></device></root>"#;
        let didl = xml_escape(
            r#"<DIDL-Lite><item id="1"><dc:title>Nocturne</dc:title><upnp:artist>Chopin</upnp:artist><upnp:class>object.item.audioItem.musicTrack</upnp:class><res protocolInfo="http-get:*:audio/flac:*" duration="0:04:00">/audio/1.flac</res></item></DIDL-Lite>"#,
        );
        let soap_resp = format!(
            r#"<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1"><Result>{didl}</Result><NumberReturned>1</NumberReturned><TotalMatches>1</TotalMatches></u:BrowseResponse></s:Body></s:Envelope>"#
        );

        let server = std::thread::spawn(move || {
            for body in [desc.to_string(), soap_resp] {
                let (mut stream, _) = listener.accept().unwrap();
                let mut buf = [0u8; 4096];
                let _ = stream.read(&mut buf).unwrap();
                write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                )
                .unwrap();
            }
        });

        let client = DlnaMediaServer::new(&format!("http://{addr}/rootDesc.xml")).unwrap();
        let tracks = client.list_tracks(0, 50, None).await.unwrap();
        assert_eq!(tracks.len(), 1);
        assert_eq!(tracks[0].title, "Nocturne");
        let target = client
            .stream(&tracks[0].external_id, StreamQuality::Original)
            .await
            .unwrap();
        assert_eq!(target.url, format!("http://{addr}/audio/1.flac"));
        server.join().unwrap();
    }
}
