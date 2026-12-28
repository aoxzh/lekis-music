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
use quick_xml::events::Event;
use quick_xml::{Reader, XmlVersion};
use socket2::{Domain, Protocol, Socket, Type};
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::{watch, Mutex};

const SSDP_ADDR: Ipv4Addr = Ipv4Addr::new(239, 255, 255, 250);
const SSDP_PORT: u16 = 1900;
/// `CACHE-CONTROL: max-age=1800` 的一半以内定期重发 `ssdp:alive`，防止局域网控制端老化移除。
const SSDP_ALIVE_REFRESH_INTERVAL: Duration = Duration::from_secs(600);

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
    stopped: Arc<AtomicBool>,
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

    pub(crate) async fn stop(self) {
        let _ = self.shutdown.send(true);
        for mut task in self.tasks {
            if tokio::time::timeout(Duration::from_secs(2), &mut task)
                .await
                .is_err()
            {
                task.abort();
            }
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
    let lan_ip = detect_lan_ipv4();
    let local_ip = lan_ip.unwrap_or(Ipv4Addr::LOCALHOST);
    let location_url = format!("http://{local_ip}:{port}/device.xml");

    let state = ReceiverState {
        services,
        udn: udn.clone(),
        friendly_name: name.clone(),
        current_uri: Arc::new(Mutex::new(String::new())),
        current_meta: Arc::new(Mutex::new(String::new())),
        stopped: Arc::new(AtomicBool::new(true)),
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
        run_ssdp_responder(ssdp_loc, ssdp_udn, lan_ip, ssdp_shutdown).await;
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
                st.stopped.store(false, Ordering::Release);
                let _ = st.services.engine.send(EngineCommand::SetQueue {
                    tracks: vec![track_id],
                    start: 0,
                });
            }
            String::new()
        }
        "Play" => {
            st.stopped.store(false, Ordering::Release);
            let _ = st.services.engine.send(EngineCommand::Play);
            String::new()
        }
        "Pause" => {
            let _ = st.services.engine.send(EngineCommand::Pause);
            String::new()
        }
        "Stop" => {
            st.stopped.store(true, Ordering::Release);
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
                PlaybackState::Playing => {
                    st.stopped.store(false, Ordering::Release);
                    "PLAYING"
                }
                PlaybackState::Loading | PlaybackState::Buffering => "TRANSITIONING",
                _ if st.stopped.load(Ordering::Acquire) => "STOPPED",
                PlaybackState::Paused => "PAUSED_PLAYBACK",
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
                    let mut muted = st.muted.lock().await;
                    *muted = false;
                    *st.pre_mute_volume.lock().await = norm;
                    drop(muted);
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

fn sanitize_soap_action(action: &str) -> String {
    let cleaned: String = action
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect();
    if cleaned
        .chars()
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic() || c == '_')
    {
        cleaned
    } else {
        "Action".to_string()
    }
}

fn soap_ok(service: &str, action: &str, inner: &str) -> impl IntoResponse {
    let act = sanitize_soap_action(action);
    let body = format!(
        concat!(
            r#"<?xml version="1.0" encoding="utf-8"?>"#,
            r#"<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" "#,
            r#"s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">"#,
            r#"<s:Body><u:{act}Response xmlns:u="{svc}">{inner}</u:{act}Response></s:Body></s:Envelope>"#
        ),
        act = act,
        svc = xml_escape(service),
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

fn local_name_eq(name: &str, expected: &str) -> bool {
    let bare = name.rsplit_once(':').map_or(name, |(_, b)| b);
    bare.eq_ignore_ascii_case(expected)
}

fn xml_tag_text(xml: &str, local: &str) -> Option<String> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(false);
    let mut depth = 0usize;
    let mut capturing = false;
    let mut buf = String::new();
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => {
                if capturing {
                    depth += 1;
                } else if local_name_eq(e.name().as_ref(), local) {
                    capturing = true;
                    depth = 1;
                }
            }
            Ok(Event::Empty(e)) => {
                if !capturing && local_name_eq(e.name().as_ref(), local) {
                    return Some(String::new());
                }
            }
            Ok(Event::Text(text)) if capturing => {
                let raw = text.into_inner();
                let decoded = quick_xml::escape::unescape(&raw)
                    .map(|c| c.into_owned())
                    .unwrap_or_else(|_| raw.into_owned());
                buf.push_str(&decoded);
            }
            Ok(Event::CData(cdata)) if capturing => {
                buf.push_str(&cdata.into_inner());
            }
            Ok(Event::GeneralRef(reference)) if capturing => {
                let raw = format!("&{};", reference.as_ref());
                match quick_xml::escape::unescape(&raw) {
                    Ok(v) => buf.push_str(&v),
                    Err(_) => buf.push_str(&raw),
                }
            }
            Ok(Event::End(_)) if capturing => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    return Some(buf.trim().to_string());
                }
            }
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
    }
    capturing.then(|| buf.trim().to_string())
}

fn xml_attr_value(xml: &str, attr: &str) -> Option<String> {
    let mut reader = Reader::from_str(xml);
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) | Ok(Event::Empty(e)) => {
                for a in e.attributes().with_checks(false).flatten() {
                    if local_name_eq(a.key.as_ref(), attr) {
                        if let Ok(val) = a.normalized_value(XmlVersion::Implicit1_0) {
                            return Some(val.into_owned());
                        }
                    }
                }
            }
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
    }
    None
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

fn is_virtual_iface_name(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    [
        "docker",
        "veth",
        "br-",
        "virbr",
        "vmnet",
        "vbox",
        "wsl",
        "hyper-v",
        "vethernet",
        "tailscale",
        "utun",
        "tun",
        "tap",
        "wg",
        "lo",
    ]
    .iter()
    .any(|prefix| lower.starts_with(prefix) || lower.contains("vethernet"))
}

fn select_best_lan_ipv4(candidates: &[(String, Ipv4Addr)]) -> Option<Ipv4Addr> {
    candidates
        .iter()
        .filter(|(_, ip)| !ip.is_loopback() && !ip.is_unspecified())
        .min_by_key(|(name, ip)| {
            let virtual_pen = u8::from(is_virtual_iface_name(name));
            let octets = ip.octets();
            let range_rank = if ip.is_link_local() {
                4u8
            } else if octets[0] == 192 && octets[1] == 168 {
                0u8
            } else if octets[0] == 10 {
                1u8
            } else if octets[0] == 172 && (16..=31).contains(&octets[1]) {
                2u8
            } else {
                3u8
            };
            (virtual_pen, range_rank)
        })
        .map(|(_, ip)| *ip)
}

fn detect_lan_ipv4() -> Option<Ipv4Addr> {
    // 1) 优先通过本机路由表确定默认出口网卡，避免多网卡/Docker/WSL 场景误选虚拟网桥。
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("8.8.8.8:80").is_ok() {
            if let Ok(addr) = sock.local_addr() {
                if let std::net::IpAddr::V4(ip) = addr.ip() {
                    if !ip.is_loopback() && !ip.is_unspecified() && !ip.is_link_local() {
                        return Some(ip);
                    }
                }
            }
        }
    }
    // 2) 离线纯局域网（无默认外网网关）时枚举本机网络接口，挑选非回环 LAN IPv4。
    let addrs = if_addrs::get_if_addrs().ok()?;
    let candidates: Vec<(String, Ipv4Addr)> = addrs
        .into_iter()
        .filter(|iface| !iface.is_loopback())
        .filter_map(|iface| match iface.addr.ip() {
            std::net::IpAddr::V4(ip) => Some((iface.name, ip)),
            std::net::IpAddr::V6(_) => None,
        })
        .collect();
    select_best_lan_ipv4(&candidates)
}

fn ssdp_usn(udn: &str, nt: &str) -> String {
    if nt == udn {
        udn.to_string()
    } else {
        format!("{udn}::{nt}")
    }
}

async fn send_ssdp_alive(
    sock: &tokio::net::UdpSocket,
    multicast: SocketAddr,
    location_url: &str,
    udn: &str,
    targets: &[String],
) {
    for nt in targets {
        let usn = ssdp_usn(udn, nt);
        let notify = format!(
            "NOTIFY * HTTP/1.1\r\n\
             HOST: 239.255.255.250:1900\r\n\
             CACHE-CONTROL: max-age=1800\r\n\
             LOCATION: {location_url}\r\n\
             NT: {nt}\r\n\
             NTS: ssdp:alive\r\n\
             SERVER: LekisMusic/1.0 UPnP/1.1\r\n\
             USN: {usn}\r\n\r\n"
        );
        let _ = sock.send_to(notify.as_bytes(), multicast).await;
    }
}

async fn send_ssdp_byebye(
    sock: &tokio::net::UdpSocket,
    multicast: SocketAddr,
    udn: &str,
    targets: &[String],
) {
    for nt in targets {
        let usn = ssdp_usn(udn, nt);
        let notify = format!(
            "NOTIFY * HTTP/1.1\r\n\
             HOST: 239.255.255.250:1900\r\n\
             NT: {nt}\r\n\
             NTS: ssdp:byebye\r\n\
             USN: {usn}\r\n\r\n"
        );
        let _ = sock.send_to(notify.as_bytes(), multicast).await;
    }
}

async fn run_ssdp_responder(
    location_url: String,
    udn: String,
    lan_ip: Option<Ipv4Addr>,
    mut shutdown: watch::Receiver<bool>,
) {
    let std_sock = match bind_ssdp_socket(lan_ip) {
        Ok(s) => s,
        Err(e) => {
            tracing::warn!(target: "core::dlna_receiver", error = %e, "SSDP multicast socket unavailable; HTTP renderer remains active");
            return;
        }
    };
    let Ok(sock) = tokio::net::UdpSocket::from_std(std_sock) else {
        return;
    };
    let multicast = SocketAddr::from((SSDP_ADDR, SSDP_PORT));
    let targets: Vec<String> = vec![
        "upnp:rootdevice".to_string(),
        udn.clone(),
        "urn:schemas-upnp-org:device:MediaRenderer:1".to_string(),
        "urn:schemas-upnp-org:service:AVTransport:1".to_string(),
        "urn:schemas-upnp-org:service:RenderingControl:1".to_string(),
        "urn:schemas-upnp-org:service:ConnectionManager:1".to_string(),
    ];
    send_ssdp_alive(&sock, multicast, &location_url, &udn, &targets).await;

    let mut refresh = tokio::time::interval(SSDP_ALIVE_REFRESH_INTERVAL);
    refresh.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    refresh.tick().await;

    let mut buf = [0u8; 4096];
    loop {
        tokio::select! {
            _ = shutdown.changed() => {
                send_ssdp_byebye(&sock, multicast, &udn, &targets).await;
                break;
            }
            _ = refresh.tick() => {
                send_ssdp_alive(&sock, multicast, &location_url, &udn, &targets).await;
            }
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
                    || targets.iter().any(|t| t.eq_ignore_ascii_case(st));
                if !matched {
                    continue;
                }
                let reply_st = if st.eq_ignore_ascii_case("ssdp:all") {
                    "urn:schemas-upnp-org:device:MediaRenderer:1"
                } else {
                    st
                };
                let usn = ssdp_usn(&udn, reply_st);
                let reply = format!(
                    "HTTP/1.1 200 OK\r\n\
                     CACHE-CONTROL: max-age=1800\r\n\
                     EXT:\r\n\
                     LOCATION: {location_url}\r\n\
                     SERVER: LekisMusic/1.0 UPnP/1.1\r\n\
                     ST: {reply_st}\r\n\
                     USN: {usn}\r\n\r\n"
                );
                let _ = sock.send_to(reply.as_bytes(), from).await;
            }
        }
    }
}

fn bind_ssdp_socket(lan_ip: Option<Ipv4Addr>) -> std::io::Result<UdpSocket> {
    let sock = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    sock.set_reuse_address(true)?;
    #[cfg(all(unix, not(target_os = "solaris"), not(target_os = "illumos")))]
    {
        let _ = sock.set_reuse_port(true);
    }
    sock.bind(&SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, SSDP_PORT).into())?;
    sock.set_nonblocking(true)?;
    let iface = lan_ip
        .filter(|ip| !ip.is_loopback() && !ip.is_unspecified())
        .unwrap_or(Ipv4Addr::UNSPECIFIED);
    if iface != Ipv4Addr::UNSPECIFIED {
        let _ = sock.set_multicast_if_v4(&iface);
    }
    let std_sock: UdpSocket = sock.into();
    if std_sock.join_multicast_v4(&SSDP_ADDR, &iface).is_err() && iface != Ipv4Addr::UNSPECIFIED {
        let _ = std_sock.join_multicast_v4(&SSDP_ADDR, &Ipv4Addr::UNSPECIFIED);
    }
    Ok(std_sock)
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

    #[test]
    fn xml_parser_handles_cdata_entities_and_single_quoted_attrs() {
        let soap = r#"<s:Envelope><s:Body><u:SetAVTransportURI><CurrentURI><![CDATA[http://192.168.1.5:8080/a&b.flac]]></CurrentURI><CurrentURIMetaData><![CDATA[<DIDL-Lite><item><dc:title>Rock &amp; Roll</dc:title><upnp:artist>A &lt;B&gt;</upnp:artist><res duration='00:02:30'>http://x/1.flac</res></item></DIDL-Lite>]]></CurrentURIMetaData></u:SetAVTransportURI></s:Body></s:Envelope>"#;
        let uri = xml_tag_text(soap, "CurrentURI").unwrap();
        assert_eq!(uri, "http://192.168.1.5:8080/a&b.flac");
        let meta = xml_tag_text(soap, "CurrentURIMetaData").unwrap();
        let (title, artist, _, dur) = parse_didl_summary(&meta, &uri);
        assert_eq!(title, "Rock & Roll");
        assert_eq!(artist, "A <B>");
        assert_eq!(dur, 150_000);
    }

    #[test]
    fn sanitizes_untrusted_soap_action_names() {
        assert_eq!(sanitize_soap_action("Play"), "Play");
        assert_eq!(sanitize_soap_action("Play\"><evil/>"), "Playevil");
        assert_eq!(sanitize_soap_action("123bad"), "Action");
        assert_eq!(sanitize_soap_action(""), "Action");
    }

    #[test]
    fn selects_physical_lan_ipv4_over_virtual_and_link_local() {
        let chosen = select_best_lan_ipv4(&[
            ("lo".into(), Ipv4Addr::LOCALHOST),
            ("docker0".into(), Ipv4Addr::new(172, 17, 0, 1)),
            ("eth0".into(), Ipv4Addr::new(169, 254, 10, 2)),
            ("wlan0".into(), Ipv4Addr::new(192, 168, 1, 42)),
        ]);
        assert_eq!(chosen, Some(Ipv4Addr::new(192, 168, 1, 42)));
    }
}
