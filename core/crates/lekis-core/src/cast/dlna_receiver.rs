//! 本机 DLNA / UPnP MediaRenderer 接收端（CST-04）。
//!
//! 启用后桌面端会在局域网广播自身为标准的 `MediaRenderer:1`（`AVTransport:1` +
//! `RenderingControl:1` + `ConnectionManager:1`），允许手机上的音乐 App（QQ 音乐、
//! 网易云音乐、BubbleUPnP、Symfonium、mconnect 等）将音频流直接推送到本机
//! [`lekis_playback::PlaybackEngine`] 播放并双向同步进度与音量。

use crate::connect::media::{RemoteLocation, RemoteMedia};
use crate::connect::protocol::{MediaVia, TrackRef};
use crate::Services;
use axum::body::Bytes;
use axum::extract::State;
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::IntoResponse;
use axum::routing::{get, post};
use axum::Router;
use lekis_playback::EngineCommand;
use lekis_types::{ErrorCode, LekisError, PlaybackState, Result};
use std::net::{Ipv4Addr, SocketAddr, UdpSocket};
use std::sync::Arc;
use tokio::sync::{watch, Mutex};

const SSDP_ADDR: Ipv4Addr = Ipv4Addr::new(239, 255, 255, 250);
const SSDP_PORT: u16 = 1900;

/// 本机 DLNA 渲染器接收端的运行状态。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DlnaReceiverStatus {
    /// 是否正在运行。
    pub running: bool,
    /// 对外广播的友好名称。
    pub friendly_name: String,
    /// HTTP 监听端口（未启动时为 0）。
    pub port: u16,
    /// 局域网设备描述 XML 地址（如 `http://192.168.1.5:49152/device.xml`）。
    pub location_url: Option<String>,
    /// 设备 UDN（如 `uuid:lekis-...`）。
    pub udn: String,
}

#[derive(Clone)]
struct ReceiverState {
    services: Arc<Services>,
    udn: String,
    friendly_name: String,
    current_uri: Arc<Mutex<String>>,
    current_meta: Arc<Mutex<String>>,
    muted: Arc<Mutex<bool>>,
    pre_mute_volume: Arc<Mutex<f32>>,
}

pub(crate) struct RunningReceiver {
    status: DlnaReceiverStatus,
    shutdown: watch::Sender<bool>,
    tasks: Vec<tokio::task::JoinHandle<()>>,
}

impl RunningReceiver {
    pub(crate) fn status(&self) -> DlnaReceiverStatus {
        self.status.clone()
    }

    pub(crate) fn stop(self) {
        let _ = self.shutdown.send(true);
        for task in self.tasks {
            task.abort();
        }
    }
}

/// 启动本机 DLNA MediaRenderer HTTP/SOAP 服务与 SSDP 响应器。
pub(crate) async fn start(
    services: Arc<Services>,
    friendly_name: String,
) -> Result<RunningReceiver> {
    let name = {
        let trimmed = friendly_name.trim();
        if trimmed.is_empty() {
            "Lekis Music".to_string()
        } else {
            trimmed.to_string()
        }
    };
    let udn = format!("uuid:lekis-dmr-{}", services.device_id.0);
    let listener = tokio::net::TcpListener::bind(("0.0.0.0", 0))
        .await
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("bind dlna receiver: {e}")))?;
    let port = listener
        .local_addr()
        .map_err(|e| LekisError::internal(format!("dlna receiver addr: {e}")))?
        .port();
    let local_ip = detect_lan_ipv4().unwrap_or(Ipv4Addr::LOCALHOST);
    let location_url = format!("http://{local_ip}:{port}/device.xml");

    let state = ReceiverState {
        services,
        udn: udn.clone(),
        friendly_name: name.clone(),
        current_uri: Arc::new(Mutex::new(String::new())),
        current_meta: Arc::new(Mutex::new(String::new())),
        muted: Arc::new(Mutex::new(false)),
        pre_mute_volume: Arc::new(Mutex::new(1.0)),
    };

    let router = build_router(state);
    let (shutdown_tx, mut shutdown_rx) = watch::channel(false);

    let http_task = tokio::spawn(async move {
        let server = axum::serve(listener, router).with_graceful_shutdown(async move {
            let _ = shutdown_rx.changed().await;
        });
        if let Err(e) = server.await {
            tracing::debug!(target: "core::dlna_receiver", error = %e, "dlna receiver http exited");
        }
    });

    let ssdp_shutdown = shutdown_tx.subscribe();
    let ssdp_loc = location_url.clone();
    let ssdp_udn = udn.clone();
    let ssdp_task = tokio::spawn(async move {
        run_ssdp_responder(ssdp_loc, ssdp_udn, ssdp_shutdown).await;
    });

    let status = DlnaReceiverStatus {
        running: true,
        friendly_name: name,
        port,
        location_url: Some(location_url),
        udn,
    };
    tracing::info!(
        target: "core::dlna_receiver",
        port,
        name = %status.friendly_name,
        "local DLNA MediaRenderer receiver started"
    );

    Ok(RunningReceiver {
        status,
        shutdown: shutdown_tx,
        tasks: vec![http_task, ssdp_task],
    })
}

fn build_router(state: ReceiverState) -> Router {
    Router::new()
        .route("/device.xml", get(handle_device_xml))
        .route("/scpd/avtransport.xml", get(handle_avtransport_scpd))
        .route(
            "/scpd/renderingcontrol.xml",
            get(handle_rendering_control_scpd),
        )
        .route(
            "/scpd/connectionmanager.xml",
            get(handle_connection_manager_scpd),
        )
        .route("/upnp/control/avtransport", post(handle_avtransport_soap))
        .route(
            "/upnp/control/renderingcontrol",
            post(handle_rendering_control_soap),
        )
        .route(
            "/upnp/control/connectionmanager",
            post(handle_connection_manager_soap),
        )
        .with_state(state)
}

async fn handle_device_xml(State(st): State<ReceiverState>) -> impl IntoResponse {
    let xml = format!(
        concat!(
            r#"<?xml version="1.0" encoding="utf-8"?>"#,
            r#"<root xmlns="urn:schemas-upnp-org:device-1-0">"#,
            r#"<specVersion><major>1</major><minor>0</minor></specVersion>"#,
            r#"<device>"#,
            r#"<deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>"#,
            r#"<friendlyName>{name}</friendlyName>"#,
            r#"<manufacturer>Lekis Music</manufacturer>"#,
            r#"<modelName>Lekis Music Desktop Renderer</modelName>"#,
            r#"<modelNumber>1.0</modelNumber>"#,
            r#"<UDN>{udn}</UDN>"#,
            r#"<serviceList>"#,
            r#"<service>"#,
            r#"<serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>"#,
            r#"<serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>"#,
            r#"<SCPDURL>/scpd/avtransport.xml</SCPDURL>"#,
            r#"<controlURL>/upnp/control/avtransport</controlURL>"#,
            r#"<eventSubURL>/upnp/event/avtransport</eventSubURL>"#,
            r#"</service>"#,
            r#"<service>"#,
            r#"<serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>"#,
            r#"<serviceId>urn:upnp-org:serviceId:RenderingControl</serviceId>"#,
            r#"<SCPDURL>/scpd/renderingcontrol.xml</SCPDURL>"#,
            r#"<controlURL>/upnp/control/renderingcontrol</controlURL>"#,
            r#"<eventSubURL>/upnp/event/renderingcontrol</eventSubURL>"#,
            r#"</service>"#,
            r#"<service>"#,
            r#"<serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>"#,
            r#"<serviceId>urn:upnp-org:serviceId:ConnectionManager</serviceId>"#,
            r#"<SCPDURL>/scpd/connectionmanager.xml</SCPDURL>"#,
            r#"<controlURL>/upnp/control/connectionmanager</controlURL>"#,
            r#"<eventSubURL>/upnp/event/connectionmanager</eventSubURL>"#,
            r#"</service>"#,
            r#"</serviceList>"#,
            r#"</device></root>"#
        ),
        name = xml_escape(&st.friendly_name),
        udn = xml_escape(&st.udn),
    );
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        xml,
    )
}

async fn handle_avtransport_scpd() -> impl IntoResponse {
    const XML: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<scpd xmlns="urn:schemas-upnp-org:service-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <actionList>
    <action><name>SetAVTransportURI</name></action>
    <action><name>Play</name></action>
    <action><name>Pause</name></action>
    <action><name>Stop</name></action>
    <action><name>Seek</name></action>
    <action><name>GetTransportInfo</name></action>
    <action><name>GetPositionInfo</name></action>
    <action><name>GetMediaInfo</name></action>
  </actionList>
  <serviceStateTable/>
</scpd>"#;
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        XML,
    )
}

async fn handle_rendering_control_scpd() -> impl IntoResponse {
    const XML: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<scpd xmlns="urn:schemas-upnp-org:service-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <actionList>
    <action><name>GetVolume</name></action>
    <action><name>SetVolume</name></action>
    <action><name>GetMute</name></action>
    <action><name>SetMute</name></action>
  </actionList>
  <serviceStateTable/>
</scpd>"#;
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        XML,
    )
}

async fn handle_connection_manager_scpd() -> impl IntoResponse {
    const XML: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<scpd xmlns="urn:schemas-upnp-org:service-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <actionList>
    <action><name>GetProtocolInfo</name></action>
  </actionList>
  <serviceStateTable/>
</scpd>"#;
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        XML,
    )
}

async fn handle_avtransport_soap(
    State(st): State<ReceiverState>,
    headers: HeaderMap,
    body: Bytes,
) -> impl IntoResponse {
    let action = soap_action(&headers);
    let body_str = String::from_utf8_lossy(&body);
    let svc = "urn:schemas-upnp-org:service:AVTransport:1";

    let inner = match action.as_str() {
        "SetAVTransportURI" => {
            let uri = xml_tag_text(&body_str, "CurrentURI").unwrap_or_default();
            let meta = xml_tag_text(&body_str, "CurrentURIMetaData").unwrap_or_default();
            if uri.starts_with("http://") || uri.starts_with("https://") {
                *st.current_uri.lock().await = uri.clone();
                *st.current_meta.lock().await = meta.clone();
                let (title, artist, album, duration_ms) = parse_didl_summary(&meta, &uri);
                let track_id = st.services.resolver.connect().insert(RemoteMedia {
                    location: RemoteLocation::Url { url: uri.clone() },
                    via: MediaVia::Stream,
                    track: TrackRef {
                        uid: format!("dlna:{uri}"),
                        mbid: None,
                        title,
                        artist,
                        album,
                        duration_ms,
                        files: Vec::new(),
                        stream_url: Some(uri),
                    },
                });
                let _ = st.services.engine.send(EngineCommand::SetQueue {
                    tracks: vec![track_id],
                    start: 0,
                });
            }
            String::new()
        }
        "Play" => {
            let _ = st.services.engine.send(EngineCommand::Play);
            String::new()
        }
        "Pause" => {
            let _ = st.services.engine.send(EngineCommand::Pause);
            String::new()
        }
        "Stop" => {
            let _ = st.services.engine.send(EngineCommand::Pause);
            let _ = st.services.engine.send(EngineCommand::Seek(0));
            String::new()
        }
        "Seek" => {
            if let Some(target) = xml_tag_text(&body_str, "Target") {
                if let Some(ms) = parse_hms_ms(&target) {
                    let _ = st.services.engine.send(EngineCommand::Seek(ms));
                }
            }
            String::new()
        }
        "GetTransportInfo" => {
            let snap = st.services.engine.snapshot();
            let state = match snap.state {
                PlaybackState::Playing => "PLAYING",
                PlaybackState::Paused => "PAUSED_PLAYBACK",
                PlaybackState::Loading | PlaybackState::Buffering => "TRANSITIONING",
                PlaybackState::Idle | PlaybackState::Ended => "STOPPED",
            };
            format!(
                "<CurrentTransportState>{state}</CurrentTransportState>\
                 <CurrentTransportStatus>OK</CurrentTransportStatus>\
                 <CurrentSpeed>1</CurrentSpeed>"
            )
        }
        "GetPositionInfo" => {
            let snap = st.services.engine.snapshot();
            let dur = format_hms_ms(snap.duration_ms);
            let pos = format_hms_ms(snap.position_ms);
            let uri = st.current_uri.lock().await.clone();
            let meta = st.current_meta.lock().await.clone();
            format!(
                "<Track>1</Track>\
                 <TrackDuration>{dur}</TrackDuration>\
                 <TrackMetaData>{}</TrackMetaData>\
                 <TrackURI>{}</TrackURI>\
                 <RelTime>{pos}</RelTime>\
                 <AbsTime>{pos}</AbsTime>\
                 <RelCount>2147483647</RelCount>\
                 <AbsCount>2147483647</AbsCount>",
                xml_escape(&meta),
                xml_escape(&uri),
            )
        }
        "GetMediaInfo" => {
            let snap = st.services.engine.snapshot();
            let dur = format_hms_ms(snap.duration_ms);
            let uri = st.current_uri.lock().await.clone();
            let meta = st.current_meta.lock().await.clone();
            format!(
                "<NrTracks>1</NrTracks>\
                 <MediaDuration>{dur}</MediaDuration>\
                 <CurrentURI>{}</CurrentURI>\
                 <CurrentURIMetaData>{}</CurrentURIMetaData>\
                 <PlayMedium>NETWORK</PlayMedium>",
                xml_escape(&uri),
                xml_escape(&meta),
            )
        }
        _ => String::new(),
    };
    soap_ok(svc, &action, &inner)
}

async fn handle_rendering_control_soap(
    State(st): State<ReceiverState>,
    headers: HeaderMap,
    body: Bytes,
) -> impl IntoResponse {
    let action = soap_action(&headers);
    let body_str = String::from_utf8_lossy(&body);
    let svc = "urn:schemas-upnp-org:service:RenderingControl:1";

    let inner = match action.as_str() {
        "GetVolume" => {
            let vol = (st.services.engine.snapshot().volume.clamp(0.0, 1.0) * 100.0).round() as u32;
            format!("<CurrentVolume>{vol}</CurrentVolume>")
        }
        "SetVolume" => {
            if let Some(raw) = xml_tag_text(&body_str, "DesiredVolume") {
                if let Ok(v) = raw.trim().parse::<u32>() {
                    let norm = (v.min(100) as f32) / 100.0;
                    *st.pre_mute_volume.lock().await = norm;
                    let _ = st.services.engine.send(EngineCommand::SetVolume(norm));
                }
            }
            String::new()
        }
        "GetMute" => {
            let m = if *st.muted.lock().await { "1" } else { "0" };
            format!("<CurrentMute>{m}</CurrentMute>")
        }
        "SetMute" => {
            if let Some(raw) = xml_tag_text(&body_str, "DesiredMute") {
                let want_mute = raw.trim() == "1" || raw.trim().eq_ignore_ascii_case("true");
                let mut muted = st.muted.lock().await;
                if want_mute && !*muted {
                    *st.pre_mute_volume.lock().await = st.services.engine.snapshot().volume;
                    let _ = st.services.engine.send(EngineCommand::SetVolume(0.0));
                    *muted = true;
                } else if !want_mute && *muted {
                    let restore = *st.pre_mute_volume.lock().await;
                    let _ = st.services.engine.send(EngineCommand::SetVolume(restore));
                    *muted = false;
                }
            }
            String::new()
        }
        _ => String::new(),
    };
    soap_ok(svc, &action, &inner)
}

async fn handle_connection_manager_soap(headers: HeaderMap) -> impl IntoResponse {
    let action = soap_action(&headers);
    let svc = "urn:schemas-upnp-org:service:ConnectionManager:1";
    let inner = if action == "GetProtocolInfo" {
        "<Source></Source><Sink>http-get:*:audio/flac:*,http-get:*:audio/mpeg:*,http-get:*:audio/mp4:*,http-get:*:audio/ogg:*,http-get:*:audio/wav:*,http-get:*:audio/aac:*,http-get:*:audio/x-flac:*,http-get:*:*:*</Sink>"
    } else {
        ""
    };
    soap_ok(svc, &action, inner)
}

fn soap_ok(service: &str, action: &str, inner: &str) -> impl IntoResponse {
    let act = if action.is_empty() { "Action" } else { action };
    let body = format!(
        concat!(
            r#"<?xml version="1.0" encoding="utf-8"?>"#,
            r#"<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" "#,
            r#"s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">"#,
            r#"<s:Body><u:{act}Response xmlns:u="{svc}">{inner}</u:{act}Response></s:Body></s:Envelope>"#
        ),
        act = act,
        svc = service,
        inner = inner,
    );
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        body,
    )
}

fn soap_action(headers: &HeaderMap) -> String {
    let raw = headers
        .get("soapaction")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default()
        .trim()
        .trim_matches('"');
    raw.rsplit_once('#').map_or(raw, |(_, a)| a).to_string()
}

fn parse_didl_summary(didl: &str, uri: &str) -> (String, String, Option<String>, u64) {
    let title = xml_tag_text(didl, "title")
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            uri.rsplit('/')
                .next()
                .filter(|s| !s.is_empty())
                .unwrap_or("DLNA Stream")
                .to_string()
        });
    let artist = xml_tag_text(didl, "artist")
        .or_else(|| xml_tag_text(didl, "creator"))
        .unwrap_or_else(|| "DLNA Cast".to_string());
    let album = xml_tag_text(didl, "album").filter(|s| !s.is_empty());
    let duration_ms = xml_attr_value(didl, "duration")
        .and_then(|s| parse_hms_ms(&s))
        .unwrap_or(0);
    (title, artist, album, duration_ms)
}

fn xml_tag_text(xml: &str, local: &str) -> Option<String> {
    let mut pos = 0usize;
    while let Some(open) = xml[pos..].find('<') {
        let start = pos + open + 1;
        let end = start + xml[start..].find('>')?;
        let tag = &xml[start..end];
        pos = end + 1;
        if tag.starts_with('/') || tag.starts_with('?') || tag.starts_with('!') {
            continue;
        }
        let name = tag
            .split_whitespace()
            .next()
            .unwrap_or("")
            .trim_end_matches('/');
        let bare = name.rsplit_once(':').map_or(name, |(_, b)| b);
        if bare.eq_ignore_ascii_case(local) {
            if tag.ends_with('/') {
                return Some(String::new());
            }
            let close = xml[pos..].find("</")?;
            return Some(xml_unescape(xml[pos..pos + close].trim()));
        }
    }
    None
}

fn xml_attr_value(xml: &str, attr: &str) -> Option<String> {
    let needle = format!("{attr}=\"");
    let start = xml.find(&needle)? + needle.len();
    let end = start + xml[start..].find('"')?;
    Some(xml[start..end].to_string())
}

fn parse_hms_ms(raw: &str) -> Option<u64> {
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

fn format_hms_ms(ms: u64) -> String {
    let total_secs = ms / 1000;
    let h = total_secs / 3600;
    let m = (total_secs % 3600) / 60;
    let s = total_secs % 60;
    format!("{h:02}:{m:02}:{s:02}")
}

fn xml_escape(raw: &str) -> String {
    raw.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;")
}

fn xml_unescape(raw: &str) -> String {
    raw.replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
        .replace("&amp;", "&")
}

fn detect_lan_ipv4() -> Option<Ipv4Addr> {
    let sock = UdpSocket::bind("0.0.0.0:0").ok()?;
    sock.connect("8.8.8.8:80").ok()?;
    match sock.local_addr().ok()?.ip() {
        std::net::IpAddr::V4(ip) if !ip.is_loopback() => Some(ip),
        _ => None,
    }
}

async fn run_ssdp_responder(
    location_url: String,
    udn: String,
    mut shutdown: watch::Receiver<bool>,
) {
    let std_sock = match bind_ssdp_socket() {
        Ok(s) => s,
        Err(e) => {
            tracing::debug!(target: "core::dlna_receiver", error = %e, "SSDP multicast socket unavailable; HTTP renderer remains active");
            return;
        }
    };
    if std_sock.set_nonblocking(true).is_err() {
        return;
    }
    let Ok(sock) = tokio::net::UdpSocket::from_std(std_sock) else {
        return;
    };
    let multicast = SocketAddr::from((SSDP_ADDR, SSDP_PORT));
    let targets = [
        "upnp:rootdevice",
        "urn:schemas-upnp-org:device:MediaRenderer:1",
        "urn:schemas-upnp-org:service:AVTransport:1",
        "urn:schemas-upnp-org:service:RenderingControl:1",
    ];
    for nt in targets {
        let notify = format!(
            "NOTIFY * HTTP/1.1\r\n\
             HOST: 239.255.255.250:1900\r\n\
             CACHE-CONTROL: max-age=1800\r\n\
             LOCATION: {location_url}\r\n\
             NT: {nt}\r\n\
             NTS: ssdp:alive\r\n\
             SERVER: LekisMusic/1.0 UPnP/1.1\r\n\
             USN: {udn}::{nt}\r\n\r\n"
        );
        let _ = sock.send_to(notify.as_bytes(), multicast).await;
    }

    let mut buf = [0u8; 4096];
    loop {
        tokio::select! {
            _ = shutdown.changed() => break,
            res = sock.recv_from(&mut buf) => {
                let Ok((n, from)) = res else { continue };
                let text = String::from_utf8_lossy(&buf[..n]);
                if !text.starts_with("M-SEARCH") {
                    continue;
                }
                let st = text
                    .lines()
                    .find_map(|line| {
                        let (k, v) = line.split_once(':')?;
                        k.trim().eq_ignore_ascii_case("st").then(|| v.trim())
                    })
                    .unwrap_or("");
                let matched = st.eq_ignore_ascii_case("ssdp:all")
                    || st.eq_ignore_ascii_case("upnp:rootdevice")
                    || st.eq_ignore_ascii_case("urn:schemas-upnp-org:device:MediaRenderer:1")
                    || st.eq_ignore_ascii_case("urn:schemas-upnp-org:service:AVTransport:1")
                    || st.eq_ignore_ascii_case("urn:schemas-upnp-org:service:RenderingControl:1");
                if !matched {
                    continue;
                }
                let reply_st = if st.eq_ignore_ascii_case("ssdp:all") {
                    "urn:schemas-upnp-org:device:MediaRenderer:1"
                } else {
                    st
                };
                let reply = format!(
                    "HTTP/1.1 200 OK\r\n\
                     CACHE-CONTROL: max-age=1800\r\n\
                     EXT:\r\n\
                     LOCATION: {location_url}\r\n\
                     SERVER: LekisMusic/1.0 UPnP/1.1\r\n\
                     ST: {reply_st}\r\n\
                     USN: {udn}::{reply_st}\r\n\r\n"
                );
                let _ = sock.send_to(reply.as_bytes(), from).await;
            }
        }
    }
}

fn bind_ssdp_socket() -> std::io::Result<UdpSocket> {
    let sock = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, SSDP_PORT))?;
    let _ = sock.join_multicast_v4(&SSDP_ADDR, &Ipv4Addr::UNSPECIFIED);
    Ok(sock)
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn parses_didl_summary_and_hms_times() {
        assert_eq!(parse_hms_ms("00:03:45"), Some(225_000));
        assert_eq!(format_hms_ms(225_000), "00:03:45");
        let didl = r#"<DIDL-Lite><item><dc:title>River</dc:title><upnp:artist>Adele</upnp:artist><upnp:album>25</upnp:album><res duration="00:04:10">http://192.168.1.2/a.flac</res></item></DIDL-Lite>"#;
        let (title, artist, album, dur) = parse_didl_summary(didl, "http://192.168.1.2/a.flac");
        assert_eq!(title, "River");
        assert_eq!(artist, "Adele");
        assert_eq!(album.as_deref(), Some("25"));
        assert_eq!(dur, 250_000);
    }
}
