//! Google Cast v2（Chromecast）纯 Rust 异步客户端。
//!
//! - 发现：使用工作区已有的 `mdns-sd` 浏览 `_googlecast._tcp.local.`；
//! - 传输：基于 `tokio-rustls` + `ring`（不引入 `aws-lc-rs`，桌面与 Android 交叉编译零障碍）；
//! - 协议：4 字节大端长度前缀 + 极简 `CastMessage` Protobuf 编解码 + JSON 载荷
//!   （Connection / Heartbeat / Receiver / Default Media Receiver `CC1AD845`）。

use super::{CastDevice, CastKind, CastMediaItem};
use lekis_types::{ErrorCode, LekisError, Result};
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::{ClientConfig, DigitallySignedStruct, SignatureScheme};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::{mpsc, oneshot};
use tokio_rustls::TlsConnector;

const SERVICE_TYPE: &str = "_googlecast._tcp.local.";
const DEFAULT_MEDIA_RECEIVER_APP_ID: &str = "CC1AD845";
const SENDER_ID: &str = "sender-0";
const RECEIVER_ID: &str = "receiver-0";

const NS_CONNECTION: &str = "urn:x-cast:com.google.cast.tp.connection";
const NS_HEARTBEAT: &str = "urn:x-cast:com.google.cast.tp.heartbeat";
const NS_RECEIVER: &str = "urn:x-cast:com.google.cast.receiver";
const NS_MEDIA: &str = "urn:x-cast:com.google.cast.media";

const HEARTBEAT_INTERVAL: Duration = Duration::from_secs(5);
const READ_IDLE_TIMEOUT: Duration = Duration::from_secs(20);
const WRITE_TIMEOUT: Duration = Duration::from_secs(8);
const OUT_QUEUE_CAP: usize = 64;

/// 局域网 Chromecast 使用自签名证书；与 `rust_cast::connect_without_host_verification` 一致。
#[derive(Debug)]
struct LanCastCertVerifier;

impl ServerCertVerifier for LanCastCertVerifier {
    fn verify_server_cert(
        &self,
        _end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp_response: &[u8],
        _now: UnixTime,
    ) -> std::result::Result<ServerCertVerified, rustls::Error> {
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn verify_tls13_signature(
        &self,
        _message: &[u8],
        _cert: &CertificateDer<'_>,
        _dss: &DigitallySignedStruct,
    ) -> std::result::Result<HandshakeSignatureValid, rustls::Error> {
        Ok(HandshakeSignatureValid::assertion())
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        vec![
            SignatureScheme::RSA_PKCS1_SHA256,
            SignatureScheme::RSA_PKCS1_SHA384,
            SignatureScheme::RSA_PKCS1_SHA512,
            SignatureScheme::ECDSA_NISTP256_SHA256,
            SignatureScheme::ECDSA_NISTP384_SHA384,
            SignatureScheme::RSA_PSS_SHA256,
            SignatureScheme::RSA_PSS_SHA384,
            SignatureScheme::RSA_PSS_SHA512,
            SignatureScheme::ED25519,
        ]
    }
}

/// 通过 mDNS 扫描局域网里的 Chromecast / Google Cast 设备。
pub async fn discover(timeout: Duration) -> Result<Vec<CastDevice>> {
    tokio::task::spawn_blocking(move || discover_blocking(timeout))
        .await
        .map_err(|e| LekisError::internal(format!("chromecast mdns task: {e}")))?
}

fn discover_blocking(timeout: Duration) -> Result<Vec<CastDevice>> {
    let mdns = mdns_sd::ServiceDaemon::new()
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("mdns daemon: {e}")))?;
    let rx = mdns
        .browse(SERVICE_TYPE)
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("mdns browse: {e}")))?;
    let deadline = std::time::Instant::now() + timeout;
    let mut found: HashMap<String, CastDevice> = HashMap::new();
    while let Some(rem) = deadline.checked_duration_since(std::time::Instant::now()) {
        match rx.recv_timeout(rem.min(Duration::from_millis(100))) {
            Ok(mdns_sd::ServiceEvent::ServiceResolved(info)) => {
                let ip = info
                    .get_addresses()
                    .iter()
                    .find(|ip| ip.is_ipv4())
                    .or_else(|| info.get_addresses().iter().next())
                    .map(|ip| ip.to_string());
                let Some(host) = ip else { continue };
                let props = info.get_properties();
                let id = props
                    .get_property_val_str("id")
                    .map(str::to_string)
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| info.get_fullname().to_string());
                let name = props
                    .get_property_val_str("fn")
                    .map(str::to_string)
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| info.get_fullname().to_string());
                let model = props
                    .get_property_val_str("md")
                    .map(str::to_string)
                    .filter(|s| !s.is_empty());
                found.insert(
                    id.clone(),
                    CastDevice {
                        id,
                        name,
                        model,
                        kind: CastKind::Chromecast,
                        host,
                        port: info.get_port(),
                        location_url: None,
                    },
                );
            }
            Ok(_) => {}
            // 100ms 轮询片超时时通道仍连接，必须继续等待直到 `deadline` 到期；仅在通道断开时提前退出。
            Err(_) if rx.is_disconnected() => break,
            Err(_) => continue,
        }
    }
    let _ = mdns.stop_browse(SERVICE_TYPE);
    let _ = mdns.shutdown();
    Ok(found.into_values().collect())
}

/// 一条 Cast v2 通道消息。
#[derive(Debug, Clone)]
struct CastMessage {
    source_id: String,
    destination_id: String,
    namespace: String,
    payload_utf8: String,
}

impl CastMessage {
    /// 编码为 `extensions.api.cast_channel.CastMessage` Protobuf 字节流。
    fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(64 + self.payload_utf8.len());
        // field 1: protocol_version = 0 (CASTV2_1_0), varint (wire type 0)
        push_varint(&mut out, 1 << 3);
        push_varint(&mut out, 0);
        // field 2: source_id
        push_string(&mut out, 2, &self.source_id);
        // field 3: destination_id
        push_string(&mut out, 3, &self.destination_id);
        // field 4: namespace
        push_string(&mut out, 4, &self.namespace);
        // field 5: payload_type = 0 (STRING), varint (wire type 0)
        push_varint(&mut out, 5 << 3);
        push_varint(&mut out, 0);
        // field 6: payload_utf8
        push_string(&mut out, 6, &self.payload_utf8);
        out
    }

    /// 从 Protobuf 字节流解码 `CastMessage`。
    fn decode(mut bytes: &[u8]) -> Result<Self> {
        let mut source_id = String::new();
        let mut destination_id = String::new();
        let mut namespace = String::new();
        let mut payload_utf8 = String::new();
        while !bytes.is_empty() {
            let tag = read_varint(&mut bytes)?;
            let field = tag >> 3;
            let wire = tag & 0x7;
            match wire {
                0 => {
                    let _ = read_varint(&mut bytes)?;
                }
                2 => {
                    let len = read_varint(&mut bytes)? as usize;
                    if len > bytes.len() {
                        return Err(LekisError::new(
                            ErrorCode::Network,
                            "truncated cast protobuf message",
                        ));
                    }
                    let (chunk, rest) = bytes.split_at(len);
                    bytes = rest;
                    let text = String::from_utf8_lossy(chunk).into_owned();
                    match field {
                        2 => source_id = text,
                        3 => destination_id = text,
                        4 => namespace = text,
                        6 => payload_utf8 = text,
                        _ => {}
                    }
                }
                5 => {
                    if bytes.len() < 4 {
                        return Err(LekisError::new(
                            ErrorCode::Network,
                            "truncated cast fixed32",
                        ));
                    }
                    bytes = &bytes[4..];
                }
                1 => {
                    if bytes.len() < 8 {
                        return Err(LekisError::new(
                            ErrorCode::Network,
                            "truncated cast fixed64",
                        ));
                    }
                    bytes = &bytes[8..];
                }
                _ => {
                    return Err(LekisError::new(
                        ErrorCode::Network,
                        format!("unsupported cast wire type {wire}"),
                    ))
                }
            }
        }
        Ok(Self {
            source_id,
            destination_id,
            namespace,
            payload_utf8,
        })
    }
}

fn push_varint(out: &mut Vec<u8>, mut v: u64) {
    loop {
        let byte = (v & 0x7f) as u8;
        v >>= 7;
        if v == 0 {
            out.push(byte);
            break;
        }
        out.push(byte | 0x80);
    }
}

fn push_string(out: &mut Vec<u8>, field: u64, value: &str) {
    push_varint(out, (field << 3) | 2);
    push_varint(out, value.len() as u64);
    out.extend_from_slice(value.as_bytes());
}

fn read_varint(bytes: &mut &[u8]) -> Result<u64> {
    let mut result = 0u64;
    let mut shift = 0u32;
    loop {
        let (&b, rest) = bytes
            .split_first()
            .ok_or_else(|| LekisError::new(ErrorCode::Network, "truncated cast varint"))?;
        *bytes = rest;
        result |= u64::from(b & 0x7f) << shift;
        if b & 0x80 == 0 {
            return Ok(result);
        }
        shift += 7;
        if shift >= 64 {
            return Err(LekisError::new(ErrorCode::Network, "cast varint overflow"));
        }
    }
}

/// Chromecast 媒体通道状态快照（含 `playerState` 与 `idleReason`，用于队列自动续播）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct CastMediaStatus {
    pub(crate) is_playing: bool,
    pub(crate) position_ms: u64,
    pub(crate) player_state: String,
    pub(crate) idle_reason: Option<String>,
    pub(crate) media_session_id: i64,
}

impl CastMediaStatus {
    /// 曲目是否已自然播放完毕（Google Cast 协议：`playerState == "IDLE"` 且 `idleReason == "FINISHED"`）。
    pub(crate) fn is_finished(&self) -> bool {
        self.player_state == "IDLE" && self.idle_reason.as_deref() == Some("FINISHED")
    }
}

enum WriterCmd {
    Message(CastMessage),
    Flush(oneshot::Sender<()>),
    Close,
}

enum PendingWaiter {
    Launch {
        tx: oneshot::Sender<Result<String>>,
    },
    Load {
        expected_content_id: String,
        tx: oneshot::Sender<Result<CastMediaStatus>>,
    },
    GetStatus {
        tx: oneshot::Sender<Result<Option<CastMediaStatus>>>,
    },
}

struct SessionShared {
    alive: AtomicBool,
    media_session_id: AtomicI64,
    transport_id: RwLock<Option<String>>,
    dead_reason: Mutex<Option<String>>,
    pending: Mutex<HashMap<u64, PendingWaiter>>,
}

impl SessionShared {
    fn new() -> Self {
        Self {
            alive: AtomicBool::new(true),
            media_session_id: AtomicI64::new(0),
            transport_id: RwLock::new(None),
            dead_reason: Mutex::new(None),
            pending: Mutex::new(HashMap::new()),
        }
    }

    fn is_alive(&self) -> bool {
        self.alive.load(Ordering::Acquire)
    }

    fn dead_error(&self, fallback: &str) -> LekisError {
        let msg = self
            .dead_reason
            .lock()
            .ok()
            .and_then(|g| g.clone())
            .unwrap_or_else(|| fallback.to_string());
        LekisError::new(ErrorCode::Network, msg)
    }

    fn mark_dead(&self, reason: impl Into<String>) {
        let reason = reason.into();
        if self.alive.swap(false, Ordering::AcqRel) {
            if let Ok(mut slot) = self.dead_reason.lock() {
                if slot.is_none() {
                    *slot = Some(reason.clone());
                }
            }
        }
        if let Ok(mut pending) = self.pending.lock() {
            for (_, waiter) in pending.drain() {
                let err = LekisError::new(ErrorCode::Network, reason.clone());
                match waiter {
                    PendingWaiter::Launch { tx } => {
                        let _ = tx.send(Err(err));
                    }
                    PendingWaiter::Load { tx, .. } => {
                        let _ = tx.send(Err(err));
                    }
                    PendingWaiter::GetStatus { tx } => {
                        let _ = tx.send(Err(err));
                    }
                }
            }
        }
    }

    fn current_transport_id(&self) -> Option<String> {
        self.transport_id.read().ok().and_then(|g| g.clone())
    }
}

/// 一条已建立的 Chromecast 控制会话（由独立帧读写与心跳任务驱动，调用方超时不会破坏 TLS 帧边界）。
pub(crate) struct CastSession {
    transport_id: String,
    shared: Arc<SessionShared>,
    tx_out: mpsc::Sender<WriterCmd>,
    next_request_id: AtomicU64,
    tasks: Vec<tokio::task::AbortHandle>,
}

impl Drop for CastSession {
    fn drop(&mut self) {
        self.shared.mark_dead("chromecast session closed");
        for task in &self.tasks {
            task.abort();
        }
    }
}

impl CastSession {
    /// 连接 Chromecast、启动 Default Media Receiver 并加载音频流。
    pub(crate) async fn connect_and_load(
        host: &str,
        port: u16,
        item: &CastMediaItem,
    ) -> Result<Self> {
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let config = ClientConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .map_err(|e| LekisError::internal(format!("rustls versions: {e}")))?
            .dangerous()
            .with_custom_certificate_verifier(Arc::new(LanCastCertVerifier))
            .with_no_client_auth();

        let connector = TlsConnector::from(Arc::new(config));
        let tcp = tokio::time::timeout(Duration::from_secs(8), TcpStream::connect((host, port)))
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, "chromecast connect timeout"))?
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("chromecast tcp: {e}")))?;

        let server_name = ServerName::try_from(host.to_string())
            .or_else(|_| ServerName::try_from("chromecast.local".to_string()))
            .map_err(|e| LekisError::invalid(format!("cast server name: {e}")))?;

        let stream =
            tokio::time::timeout(Duration::from_secs(8), connector.connect(server_name, tcp))
                .await
                .map_err(|_| LekisError::new(ErrorCode::Network, "chromecast tls timeout"))?
                .map_err(|e| LekisError::new(ErrorCode::Network, format!("chromecast tls: {e}")))?;

        Self::connect_and_load_stream(stream, item, HEARTBEAT_INTERVAL, READ_IDLE_TIMEOUT).await
    }

    async fn connect_and_load_stream<S>(
        stream: S,
        item: &CastMediaItem,
        heartbeat_interval: Duration,
        read_idle_timeout: Duration,
    ) -> Result<Self>
    where
        S: AsyncRead + AsyncWrite + Unpin + Send + 'static,
    {
        let (read_half, write_half) = tokio::io::split(stream);
        let shared = Arc::new(SessionShared::new());
        let (tx_out, rx_out) = mpsc::channel::<WriterCmd>(OUT_QUEUE_CAP);

        let reader_handle = tokio::spawn(reader_loop(
            read_half,
            shared.clone(),
            tx_out.clone(),
            read_idle_timeout,
        ))
        .abort_handle();
        let writer_handle = tokio::spawn(writer_loop(
            write_half,
            shared.clone(),
            rx_out,
            heartbeat_interval,
        ))
        .abort_handle();

        let mut sess = Self {
            transport_id: String::new(),
            shared,
            tx_out,
            next_request_id: AtomicU64::new(1),
            tasks: vec![reader_handle, writer_handle],
        };

        // 1) 建立 receiver-0 连接
        sess.send_json(RECEIVER_ID, NS_CONNECTION, json!({ "type": "CONNECT" }))
            .await?;

        // 2) 启动 Default Media Receiver 应用并等待对应 `appId == CC1AD845` 的 transportId
        let launch_id = sess.alloc_req();
        let (launch_tx, launch_rx) = oneshot::channel();
        sess.insert_waiter(launch_id, PendingWaiter::Launch { tx: launch_tx })?;
        if let Err(e) = sess
            .send_json(
                RECEIVER_ID,
                NS_RECEIVER,
                json!({
                    "type": "LAUNCH",
                    "appId": DEFAULT_MEDIA_RECEIVER_APP_ID,
                    "requestId": launch_id,
                }),
            )
            .await
        {
            sess.remove_waiter(launch_id);
            return Err(e);
        }

        let transport_id = match tokio::time::timeout(Duration::from_secs(10), launch_rx).await {
            Ok(Ok(Ok(tid))) => tid,
            Ok(Ok(Err(e))) => return Err(e),
            Ok(Err(_)) => {
                return Err(sess
                    .shared
                    .dead_error("chromecast disconnected while launching receiver"))
            }
            Err(_) => {
                sess.remove_waiter(launch_id);
                return Err(LekisError::new(
                    ErrorCode::Network,
                    "chromecast did not report Default Media Receiver transportId",
                ));
            }
        };
        sess.transport_id = transport_id.clone();
        if let Ok(mut tid_slot) = sess.shared.transport_id.write() {
            *tid_slot = Some(transport_id.clone());
        }

        // 3) 建立媒体应用传输通道连接
        sess.send_json(&transport_id, NS_CONNECTION, json!({ "type": "CONNECT" }))
            .await?;

        // 4) 发送 LOAD 指令并等待对应媒体会话状态或 LOAD_FAILED
        sess.load_item(item).await?;
        Ok(sess)
    }

    /// 底层 Cast v2 会话是否仍存活（未发生 EOF / 连接错误 / 接收端关闭 / 心跳超时）。
    pub(crate) fn is_alive(&self) -> bool {
        self.shared.is_alive()
    }

    /// 在已建立的 Chromecast 会话上加载下一首曲目（复用 TLS 与已启动的 Default Media Receiver）。
    pub(crate) async fn load_item(&self, item: &CastMediaItem) -> Result<()> {
        self.ensure_alive()?;
        let load_id = self.alloc_req();
        let (load_tx, load_rx) = oneshot::channel();
        self.insert_waiter(
            load_id,
            PendingWaiter::Load {
                expected_content_id: item.stream_url.clone(),
                tx: load_tx,
            },
        )?;

        let mut images = Vec::new();
        if let Some(art) = &item.artwork_url {
            images.push(json!({ "url": art }));
        }
        if let Err(e) = self
            .send_json(
                &self.transport_id,
                NS_MEDIA,
                json!({
                    "type": "LOAD",
                    "requestId": load_id,
                    "autoplay": true,
                    "currentTime": (item.start_position_ms as f64) / 1000.0,
                    "media": {
                        "contentId": item.stream_url,
                        "streamType": "BUFFERED",
                        "contentType": item.mime_type,
                        "metadata": {
                            "metadataType": 3,
                            "title": item.title,
                            "artist": item.artist,
                            "albumName": item.album,
                            "images": images,
                        }
                    }
                }),
            )
            .await
        {
            self.remove_waiter(load_id);
            return Err(e);
        }

        match tokio::time::timeout(Duration::from_secs(10), load_rx).await {
            Ok(Ok(Ok(status))) => {
                if status.media_session_id != 0 {
                    self.shared
                        .media_session_id
                        .store(status.media_session_id, Ordering::Release);
                }
                Ok(())
            }
            Ok(Ok(Err(e))) => Err(e),
            Ok(Err(_)) => Err(self
                .shared
                .dead_error("chromecast disconnected while loading media")),
            Err(_) => {
                self.remove_waiter(load_id);
                Err(LekisError::new(
                    ErrorCode::Network,
                    "chromecast LOAD timed out waiting for MEDIA_STATUS",
                ))
            }
        }
    }

    pub(crate) async fn play(&self) -> Result<()> {
        self.ensure_alive()?;
        let req = self.alloc_req();
        self.send_json(
            &self.transport_id,
            NS_MEDIA,
            json!({
                "type": "PLAY",
                "mediaSessionId": self.shared.media_session_id.load(Ordering::Acquire),
                "requestId": req,
            }),
        )
        .await
    }

    pub(crate) async fn pause(&self) -> Result<()> {
        self.ensure_alive()?;
        let req = self.alloc_req();
        self.send_json(
            &self.transport_id,
            NS_MEDIA,
            json!({
                "type": "PAUSE",
                "mediaSessionId": self.shared.media_session_id.load(Ordering::Acquire),
                "requestId": req,
            }),
        )
        .await
    }

    pub(crate) async fn seek(&self, position_ms: u64) -> Result<()> {
        self.ensure_alive()?;
        let req = self.alloc_req();
        self.send_json(
            &self.transport_id,
            NS_MEDIA,
            json!({
                "type": "SEEK",
                "mediaSessionId": self.shared.media_session_id.load(Ordering::Acquire),
                "currentTime": (position_ms as f64) / 1000.0,
                "requestId": req,
            }),
        )
        .await
    }

    pub(crate) async fn set_volume(&self, volume: f32) -> Result<()> {
        self.ensure_alive()?;
        let req = self.alloc_req();
        self.send_json(
            RECEIVER_ID,
            NS_RECEIVER,
            json!({
                "type": "SET_VOLUME",
                "volume": { "level": volume.clamp(0.0, 1.0) },
                "requestId": req,
            }),
        )
        .await
    }

    pub(crate) async fn stop(&self) -> Result<()> {
        if self.shared.is_alive() {
            let req = self.alloc_req();
            let _ = self
                .send_json(
                    &self.transport_id,
                    NS_MEDIA,
                    json!({
                        "type": "STOP",
                        "mediaSessionId": self.shared.media_session_id.load(Ordering::Acquire),
                        "requestId": req,
                    }),
                )
                .await;
            let _ = self
                .send_json(
                    &self.transport_id,
                    NS_CONNECTION,
                    json!({ "type": "CLOSE" }),
                )
                .await;
            let (flush_tx, flush_rx) = oneshot::channel();
            if self.tx_out.send(WriterCmd::Flush(flush_tx)).await.is_ok() {
                let _ = tokio::time::timeout(Duration::from_millis(500), flush_rx).await;
            }
        }
        self.shared.mark_dead("chromecast stopped");
        let _ = self.tx_out.try_send(WriterCmd::Close);
        Ok(())
    }

    /// 轮询最新媒体状态，按 `requestId` 精确匹配应答（含 `idleReason` 供队列自动续播判定）。
    pub(crate) async fn poll_media_status(&self) -> Result<Option<CastMediaStatus>> {
        self.ensure_alive()?;
        let req = self.alloc_req();
        let (tx, rx) = oneshot::channel();
        self.insert_waiter(req, PendingWaiter::GetStatus { tx })?;
        if let Err(e) = self
            .send_json(
                &self.transport_id,
                NS_MEDIA,
                json!({
                    "type": "GET_STATUS",
                    "requestId": req,
                }),
            )
            .await
        {
            self.remove_waiter(req);
            return Err(e);
        }

        match tokio::time::timeout(Duration::from_secs(3), rx).await {
            Ok(Ok(Ok(status))) => {
                if let Some(st) = &status {
                    if st.media_session_id != 0 {
                        self.shared
                            .media_session_id
                            .store(st.media_session_id, Ordering::Release);
                    }
                }
                Ok(status)
            }
            Ok(Ok(Err(e))) => Err(e),
            Ok(Err(_)) => Err(self
                .shared
                .dead_error("chromecast disconnected during GET_STATUS")),
            Err(_) => {
                self.remove_waiter(req);
                if !self.shared.is_alive() {
                    Err(self
                        .shared
                        .dead_error("chromecast disconnected during GET_STATUS"))
                } else {
                    Ok(None)
                }
            }
        }
    }

    fn ensure_alive(&self) -> Result<()> {
        if self.shared.is_alive() {
            Ok(())
        } else {
            Err(self.shared.dead_error("chromecast session is closed"))
        }
    }

    fn alloc_req(&self) -> u64 {
        self.next_request_id.fetch_add(1, Ordering::Relaxed)
    }

    fn insert_waiter(&self, req_id: u64, waiter: PendingWaiter) -> Result<()> {
        let mut guard = self
            .shared
            .pending
            .lock()
            .map_err(|_| LekisError::internal("chromecast waiter map poisoned"))?;
        if !self.shared.is_alive() {
            return Err(self.shared.dead_error("chromecast session is closed"));
        }
        guard.insert(req_id, waiter);
        Ok(())
    }

    fn remove_waiter(&self, req_id: u64) {
        if let Ok(mut guard) = self.shared.pending.lock() {
            guard.remove(&req_id);
        }
    }

    async fn send_json(&self, dest: &str, namespace: &str, payload: Value) -> Result<()> {
        self.ensure_alive()?;
        let msg = CastMessage {
            source_id: SENDER_ID.to_string(),
            destination_id: dest.to_string(),
            namespace: namespace.to_string(),
            payload_utf8: payload.to_string(),
        };
        tokio::time::timeout(WRITE_TIMEOUT, self.tx_out.send(WriterCmd::Message(msg)))
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, "chromecast outbound queue timeout"))?
            .map_err(|_| self.shared.dead_error("chromecast writer closed"))
    }
}

async fn write_cast_frame<W: AsyncWrite + Unpin>(writer: &mut W, msg: &CastMessage) -> Result<()> {
    let encoded = msg.encode();
    let len = (encoded.len() as u32).to_be_bytes();
    tokio::time::timeout(WRITE_TIMEOUT, async {
        writer
            .write_all(&len)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("cast write len: {e}")))?;
        writer
            .write_all(&encoded)
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("cast write body: {e}")))?;
        writer
            .flush()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("cast flush: {e}")))?;
        Ok(())
    })
    .await
    .map_err(|_| LekisError::new(ErrorCode::Network, "cast write timeout"))?
}

async fn read_cast_frame<R: AsyncRead + Unpin>(reader: &mut R) -> Result<CastMessage> {
    let mut len_buf = [0u8; 4];
    reader
        .read_exact(&mut len_buf)
        .await
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("cast read len: {e}")))?;
    let len = u32::from_be_bytes(len_buf) as usize;
    if len == 0 || len > 2 * 1024 * 1024 {
        return Err(LekisError::new(
            ErrorCode::Network,
            format!("invalid cast frame length {len}"),
        ));
    }
    let mut body = vec![0u8; len];
    reader
        .read_exact(&mut body)
        .await
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("cast read body: {e}")))?;
    CastMessage::decode(&body)
}

async fn writer_loop<W: AsyncWrite + Unpin>(
    mut writer: W,
    shared: Arc<SessionShared>,
    mut rx_out: mpsc::Receiver<WriterCmd>,
    heartbeat_interval: Duration,
) {
    let mut heartbeat = tokio::time::interval(heartbeat_interval);
    heartbeat.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    heartbeat.tick().await;
    loop {
        tokio::select! {
            cmd = rx_out.recv() => {
                match cmd {
                    Some(WriterCmd::Message(msg)) => {
                        if let Err(e) = write_cast_frame(&mut writer, &msg).await {
                            shared.mark_dead(e.message);
                            break;
                        }
                    }
                    Some(WriterCmd::Flush(done)) => {
                        let _ = tokio::time::timeout(WRITE_TIMEOUT, writer.flush()).await;
                        let _ = done.send(());
                    }
                    Some(WriterCmd::Close) | None => break,
                }
            }
            _ = heartbeat.tick() => {
                if !shared.is_alive() {
                    break;
                }
                let ping = CastMessage {
                    source_id: SENDER_ID.to_string(),
                    destination_id: RECEIVER_ID.to_string(),
                    namespace: NS_HEARTBEAT.to_string(),
                    payload_utf8: r#"{"type":"PING"}"#.to_string(),
                };
                if let Err(e) = write_cast_frame(&mut writer, &ping).await {
                    shared.mark_dead(e.message);
                    break;
                }
            }
        }
    }
    let _ = writer.shutdown().await;
}

async fn reader_loop<R: AsyncRead + Unpin>(
    mut reader: R,
    shared: Arc<SessionShared>,
    tx_out: mpsc::Sender<WriterCmd>,
    read_idle_timeout: Duration,
) {
    loop {
        let msg = match tokio::time::timeout(read_idle_timeout, read_cast_frame(&mut reader)).await
        {
            Ok(Ok(m)) => m,
            Ok(Err(e)) => {
                shared.mark_dead(e.message);
                break;
            }
            Err(_) => {
                shared.mark_dead("chromecast heartbeat/read idle timeout");
                break;
            }
        };
        if !handle_incoming_message(&msg, &shared, &tx_out) {
            break;
        }
    }
    let _ = tx_out.try_send(WriterCmd::Close);
}

/// 分发一条完整的 Cast v2 帧；返回 `false` 表示会话已终止应立即退出读循环。
fn handle_incoming_message(
    msg: &CastMessage,
    shared: &SessionShared,
    tx_out: &mpsc::Sender<WriterCmd>,
) -> bool {
    let Ok(val) = serde_json::from_str::<Value>(&msg.payload_utf8) else {
        return true;
    };
    let msg_type = val.get("type").and_then(Value::as_str).unwrap_or_default();

    if msg.namespace == NS_HEARTBEAT {
        if msg_type == "PING" {
            let dest = if msg.source_id.is_empty() {
                RECEIVER_ID
            } else {
                msg.source_id.as_str()
            };
            let _ = tx_out.try_send(WriterCmd::Message(CastMessage {
                source_id: SENDER_ID.to_string(),
                destination_id: dest.to_string(),
                namespace: NS_HEARTBEAT.to_string(),
                payload_utf8: r#"{"type":"PONG"}"#.to_string(),
            }));
        }
        return true;
    }

    if msg.namespace == NS_CONNECTION && msg_type == "CLOSE" {
        let matches_active = msg.source_id == RECEIVER_ID
            || shared
                .current_transport_id()
                .is_some_and(|tid| tid == msg.source_id);
        if matches_active {
            shared.mark_dead(format!("chromecast closed channel ({})", msg.source_id));
            return false;
        }
        return true;
    }

    if msg.namespace == NS_RECEIVER {
        let req_id = val.get("requestId").and_then(Value::as_u64).unwrap_or(0);
        if msg_type == "LAUNCH_ERROR" {
            let reason = val
                .get("reason")
                .and_then(Value::as_str)
                .unwrap_or("unknown");
            let err = LekisError::new(
                ErrorCode::Network,
                format!("chromecast LAUNCH_ERROR: {reason}"),
            );
            fail_launch_waiter(shared, req_id, err);
            return true;
        }
        if msg_type == "RECEIVER_STATUS" {
            if let Some(tid) = extract_receiver_transport_id(&val, DEFAULT_MEDIA_RECEIVER_APP_ID) {
                resolve_launch_waiter(shared, tid);
            } else if let Some(active_tid) = shared.current_transport_id() {
                // 若设备已切走 Default Media Receiver（例如用户改播 YouTube），主动终止当前死会话。
                if val.pointer("/status/applications").is_some()
                    && !receiver_status_has_transport_id(&val, &active_tid)
                {
                    shared.mark_dead("chromecast switched away from media receiver");
                    return false;
                }
            }
        }
        return true;
    }

    if msg.namespace == NS_MEDIA {
        let req_id = val.get("requestId").and_then(Value::as_u64).unwrap_or(0);
        if msg_type == "MEDIA_STATUS" {
            let fallback_mid = shared.media_session_id.load(Ordering::Acquire);
            let status_opt = val
                .pointer("/status/0")
                .and_then(Value::as_object)
                .map(|obj| parse_media_status_object(obj, fallback_mid));
            if let Some(st) = &status_opt {
                if st.media_session_id != 0 {
                    shared
                        .media_session_id
                        .store(st.media_session_id, Ordering::Release);
                }
            }
            let content_id = val
                .pointer("/status/0/media/contentId")
                .and_then(Value::as_str);
            resolve_media_status_waiter(shared, req_id, status_opt, content_id);
        } else if matches!(
            msg_type,
            "LOAD_FAILED" | "LOAD_CANCELLED" | "INVALID_REQUEST" | "INVALID_PLAYER_STATE"
        ) {
            let detail = val
                .get("detailedErrorCode")
                .and_then(Value::as_i64)
                .map(|c| format!("code {c}"))
                .or_else(|| {
                    val.get("reason")
                        .and_then(Value::as_str)
                        .map(str::to_string)
                })
                .unwrap_or_else(|| "rejected by receiver".to_string());
            let err = LekisError::new(
                ErrorCode::Network,
                format!("chromecast {msg_type}: {detail}"),
            );
            fail_media_waiter(
                shared,
                req_id,
                matches!(msg_type, "LOAD_FAILED" | "LOAD_CANCELLED"),
                err,
            );
        }
    }
    true
}

/// 仅筛选目标 `appId`（默认 `CC1AD845`）的 `transportId`，防止误连正在运行的其他接收端应用。
fn extract_receiver_transport_id(val: &Value, expected_app_id: &str) -> Option<String> {
    let apps = val.pointer("/status/applications")?.as_array()?;
    for app in apps {
        if app.get("appId").and_then(Value::as_str) == Some(expected_app_id) {
            if let Some(tid) = app
                .get("transportId")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
            {
                return Some(tid.to_string());
            }
        }
    }
    None
}

fn receiver_status_has_transport_id(val: &Value, transport_id: &str) -> bool {
    val.pointer("/status/applications")
        .and_then(Value::as_array)
        .is_some_and(|apps| {
            apps.iter()
                .any(|app| app.get("transportId").and_then(Value::as_str) == Some(transport_id))
        })
}

fn resolve_launch_waiter(shared: &SessionShared, tid: String) {
    let Ok(mut pending) = shared.pending.lock() else {
        return;
    };
    let key = pending
        .iter()
        .find_map(|(&k, w)| matches!(w, PendingWaiter::Launch { .. }).then_some(k));
    if let Some(k) = key {
        if let Some(PendingWaiter::Launch { tx }) = pending.remove(&k) {
            let _ = tx.send(Ok(tid));
        }
    }
}

fn fail_launch_waiter(shared: &SessionShared, req_id: u64, err: LekisError) {
    let Ok(mut pending) = shared.pending.lock() else {
        return;
    };
    let key = if req_id != 0 && matches!(pending.get(&req_id), Some(PendingWaiter::Launch { .. })) {
        Some(req_id)
    } else {
        pending
            .iter()
            .find_map(|(&k, w)| matches!(w, PendingWaiter::Launch { .. }).then_some(k))
    };
    if let Some(k) = key {
        if let Some(PendingWaiter::Launch { tx }) = pending.remove(&k) {
            let _ = tx.send(Err(err));
        }
    }
}

fn resolve_media_status_waiter(
    shared: &SessionShared,
    req_id: u64,
    status_opt: Option<CastMediaStatus>,
    content_id: Option<&str>,
) {
    let Ok(mut pending) = shared.pending.lock() else {
        return;
    };
    if req_id != 0 {
        let should_take = match pending.get(&req_id) {
            Some(PendingWaiter::GetStatus { .. }) => true,
            Some(PendingWaiter::Load { .. }) => status_opt.is_some(),
            _ => false,
        };
        if should_take {
            match pending.remove(&req_id) {
                Some(PendingWaiter::GetStatus { tx }) => {
                    let _ = tx.send(Ok(status_opt));
                }
                Some(PendingWaiter::Load { tx, .. }) => {
                    if let Some(st) = status_opt {
                        let _ = tx.send(Ok(st));
                    }
                }
                _ => {}
            }
            return;
        }
    }
    // 少数旧款接收端在 LOAD 后回推的 MEDIA_STATUS 带 requestId=0；仅在 contentId 精确匹配时才认领。
    if req_id == 0 {
        if let (Some(st), Some(cid)) = (status_opt, content_id) {
            let key = pending.iter().find_map(|(&k, w)| match w {
                PendingWaiter::Load {
                    expected_content_id,
                    ..
                } if expected_content_id == cid => Some(k),
                _ => None,
            });
            if let Some(k) = key {
                if let Some(PendingWaiter::Load { tx, .. }) = pending.remove(&k) {
                    let _ = tx.send(Ok(st));
                }
            }
        }
    }
}

fn fail_media_waiter(shared: &SessionShared, req_id: u64, is_load_error: bool, err: LekisError) {
    let Ok(mut pending) = shared.pending.lock() else {
        return;
    };
    let key = if req_id != 0 && pending.contains_key(&req_id) {
        Some(req_id)
    } else if is_load_error {
        pending
            .iter()
            .find_map(|(&k, w)| matches!(w, PendingWaiter::Load { .. }).then_some(k))
    } else {
        None
    };
    if let Some(k) = key {
        match pending.remove(&k) {
            Some(PendingWaiter::Load { tx, .. }) => {
                let _ = tx.send(Err(err));
            }
            Some(PendingWaiter::GetStatus { tx }) => {
                let _ = tx.send(Err(err));
            }
            Some(PendingWaiter::Launch { tx }) => {
                let _ = tx.send(Err(err));
            }
            None => {}
        }
    }
}

fn parse_media_status_object(
    status: &serde_json::Map<String, Value>,
    fallback_mid: i64,
) -> CastMediaStatus {
    let media_session_id = status
        .get("mediaSessionId")
        .and_then(Value::as_i64)
        .unwrap_or(fallback_mid);
    let player_state = status
        .get("playerState")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_string();
    let idle_reason = status
        .get("idleReason")
        .and_then(Value::as_str)
        .map(str::to_string);
    let is_playing = player_state == "PLAYING" || player_state == "BUFFERING";
    let position_ms = status
        .get("currentTime")
        .and_then(Value::as_f64)
        .map(|sec| (sec.max(0.0) * 1000.0) as u64)
        .unwrap_or(0);
    CastMediaStatus {
        is_playing,
        position_ms,
        player_state,
        idle_reason,
        media_session_id,
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_types::TrackId;

    fn sample_item(url: &str) -> CastMediaItem {
        CastMediaItem {
            track_id: TrackId(1),
            stream_url: url.to_string(),
            artwork_url: None,
            mime_type: "audio/flac".to_string(),
            title: "Test Track".to_string(),
            artist: "Test Artist".to_string(),
            album: "Test Album".to_string(),
            duration_ms: 180_000,
            start_position_ms: 0,
        }
    }

    async fn mock_write_json<W: AsyncWrite + Unpin>(
        w: &mut W,
        source: &str,
        dest: &str,
        ns: &str,
        payload: Value,
    ) {
        let msg = CastMessage {
            source_id: source.into(),
            destination_id: dest.into(),
            namespace: ns.into(),
            payload_utf8: payload.to_string(),
        };
        write_cast_frame(w, &msg).await.unwrap();
    }

    #[test]
    fn cast_message_protobuf_roundtrips() {
        let msg = CastMessage {
            source_id: "sender-0".into(),
            destination_id: "receiver-0".into(),
            namespace: NS_HEARTBEAT.into(),
            payload_utf8: r#"{"type":"PING"}"#.into(),
        };
        let encoded = msg.encode();
        let decoded = CastMessage::decode(&encoded).unwrap();
        assert_eq!(decoded.source_id, "sender-0");
        assert_eq!(decoded.destination_id, "receiver-0");
        assert_eq!(decoded.namespace, NS_HEARTBEAT);
        assert_eq!(decoded.payload_utf8, r#"{"type":"PING"}"#);
    }

    #[test]
    fn receiver_transport_id_filters_by_default_media_receiver_app_id() {
        let wrong_first = json!({
            "type": "RECEIVER_STATUS",
            "status": {
                "applications": [
                    { "appId": "233637DE", "transportId": "youtube-tid" },
                    { "appId": "CC1AD845", "transportId": "dmr-tid" }
                ]
            }
        });
        assert_eq!(
            extract_receiver_transport_id(&wrong_first, DEFAULT_MEDIA_RECEIVER_APP_ID).as_deref(),
            Some("dmr-tid")
        );

        let only_other = json!({
            "type": "RECEIVER_STATUS",
            "status": {
                "applications": [
                    { "appId": "233637DE", "transportId": "youtube-tid" }
                ]
            }
        });
        assert_eq!(
            extract_receiver_transport_id(&only_other, DEFAULT_MEDIA_RECEIVER_APP_ID),
            None
        );
    }

    #[tokio::test]
    async fn ignores_wrong_receiver_app_and_correlates_request_ids() {
        let (client_io, mut server_io) = tokio::io::duplex(16 * 1024);
        let item = sample_item("http://192.168.1.5:47655/stream/a.flac");

        let server = tokio::spawn(async move {
            // 1) CONNECT receiver-0
            let m = read_cast_frame(&mut server_io).await.unwrap();
            assert_eq!(m.namespace, NS_CONNECTION);
            // 2) LAUNCH CC1AD845
            let launch = read_cast_frame(&mut server_io).await.unwrap();
            let launch_v: Value = serde_json::from_str(&launch.payload_utf8).unwrap();
            let launch_req = launch_v["requestId"].as_u64().unwrap();
            // 先推一个无关应用的 RECEIVER_STATUS，必须被忽略。
            mock_write_json(
                &mut server_io,
                RECEIVER_ID,
                SENDER_ID,
                NS_RECEIVER,
                json!({
                    "type": "RECEIVER_STATUS",
                    "requestId": 0,
                    "status": { "applications": [{ "appId": "YOUTUBE", "transportId": "yt-99" }] }
                }),
            )
            .await;
            // 再推真正的 Default Media Receiver。
            mock_write_json(
                &mut server_io,
                RECEIVER_ID,
                SENDER_ID,
                NS_RECEIVER,
                json!({
                    "type": "RECEIVER_STATUS",
                    "requestId": launch_req,
                    "status": { "applications": [{ "appId": DEFAULT_MEDIA_RECEIVER_APP_ID, "transportId": "dmr-42" }] }
                }),
            )
            .await;

            // 3) CONNECT dmr-42
            let conn = read_cast_frame(&mut server_io).await.unwrap();
            assert_eq!(conn.destination_id, "dmr-42");

            // 4) LOAD
            let load = read_cast_frame(&mut server_io).await.unwrap();
            let load_v: Value = serde_json::from_str(&load.payload_utf8).unwrap();
            let load_req = load_v["requestId"].as_u64().unwrap();
            mock_write_json(
                &mut server_io,
                "dmr-42",
                SENDER_ID,
                NS_MEDIA,
                json!({
                    "type": "MEDIA_STATUS",
                    "requestId": load_req,
                    "status": [{ "mediaSessionId": 77, "playerState": "PLAYING", "currentTime": 1.5 }]
                }),
            )
            .await;

            // 5) GET_STATUS：先发一条旧 requestId 的噪声状态，再发真正匹配的应答。
            let gs = read_cast_frame(&mut server_io).await.unwrap();
            let gs_v: Value = serde_json::from_str(&gs.payload_utf8).unwrap();
            assert_eq!(gs_v["type"], "GET_STATUS");
            let gs_req = gs_v["requestId"].as_u64().unwrap();
            mock_write_json(
                &mut server_io,
                "dmr-42",
                SENDER_ID,
                NS_MEDIA,
                json!({
                    "type": "MEDIA_STATUS",
                    "requestId": 999999,
                    "status": [{ "mediaSessionId": 77, "playerState": "PAUSED", "currentTime": 0.0 }]
                }),
            )
            .await;
            mock_write_json(
                &mut server_io,
                "dmr-42",
                SENDER_ID,
                NS_MEDIA,
                json!({
                    "type": "MEDIA_STATUS",
                    "requestId": gs_req,
                    "status": [{ "mediaSessionId": 77, "playerState": "PLAYING", "currentTime": 42.0 }]
                }),
            )
            .await;

            // 保持连接直到客户端结束
            let _ = read_cast_frame(&mut server_io).await;
        });

        let sess = CastSession::connect_and_load_stream(
            client_io,
            &item,
            Duration::from_secs(60),
            Duration::from_secs(10),
        )
        .await
        .unwrap();
        assert_eq!(sess.transport_id, "dmr-42");
        assert!(sess.is_alive());

        let st = sess.poll_media_status().await.unwrap().unwrap();
        assert_eq!(st.media_session_id, 77);
        assert_eq!(st.position_ms, 42_000);
        assert!(st.is_playing);

        sess.stop().await.unwrap();
        let _ = server.await;
    }

    #[tokio::test]
    async fn load_failed_returns_error_instead_of_silent_ok() {
        let (client_io, mut server_io) = tokio::io::duplex(16 * 1024);
        let item = sample_item("http://192.168.1.5:47655/stream/broken.flac");

        let server = tokio::spawn(async move {
            let _ = read_cast_frame(&mut server_io).await.unwrap();
            let launch = read_cast_frame(&mut server_io).await.unwrap();
            let launch_v: Value = serde_json::from_str(&launch.payload_utf8).unwrap();
            let launch_req = launch_v["requestId"].as_u64().unwrap();
            mock_write_json(
                &mut server_io,
                RECEIVER_ID,
                SENDER_ID,
                NS_RECEIVER,
                json!({
                    "type": "RECEIVER_STATUS",
                    "requestId": launch_req,
                    "status": { "applications": [{ "appId": DEFAULT_MEDIA_RECEIVER_APP_ID, "transportId": "dmr-1" }] }
                }),
            )
            .await;
            let _ = read_cast_frame(&mut server_io).await.unwrap();
            let load = read_cast_frame(&mut server_io).await.unwrap();
            let load_v: Value = serde_json::from_str(&load.payload_utf8).unwrap();
            let load_req = load_v["requestId"].as_u64().unwrap();
            mock_write_json(
                &mut server_io,
                "dmr-1",
                SENDER_ID,
                NS_MEDIA,
                json!({
                    "type": "LOAD_FAILED",
                    "requestId": load_req,
                    "detailedErrorCode": 104
                }),
            )
            .await;
        });

        let err = CastSession::connect_and_load_stream(
            client_io,
            &item,
            Duration::from_secs(60),
            Duration::from_secs(10),
        )
        .await
        .err()
        .expect("LOAD_FAILED must fail connect_and_load");
        assert!(err.message.contains("LOAD_FAILED"), "{}", err.message);
        let _ = server.await;
    }

    #[tokio::test]
    async fn eof_tears_down_session_and_fails_pending_waiters() {
        let (client_io, mut server_io) = tokio::io::duplex(16 * 1024);
        let item = sample_item("http://192.168.1.5:47655/stream/a.flac");

        let server = tokio::spawn(async move {
            let _ = read_cast_frame(&mut server_io).await.unwrap();
            let launch = read_cast_frame(&mut server_io).await.unwrap();
            let launch_v: Value = serde_json::from_str(&launch.payload_utf8).unwrap();
            mock_write_json(
                &mut server_io,
                RECEIVER_ID,
                SENDER_ID,
                NS_RECEIVER,
                json!({
                    "type": "RECEIVER_STATUS",
                    "requestId": launch_v["requestId"],
                    "status": { "applications": [{ "appId": DEFAULT_MEDIA_RECEIVER_APP_ID, "transportId": "dmr-eof" }] }
                }),
            )
            .await;
            let _ = read_cast_frame(&mut server_io).await.unwrap();
            let load = read_cast_frame(&mut server_io).await.unwrap();
            let load_v: Value = serde_json::from_str(&load.payload_utf8).unwrap();
            mock_write_json(
                &mut server_io,
                "dmr-eof",
                SENDER_ID,
                NS_MEDIA,
                json!({
                    "type": "MEDIA_STATUS",
                    "requestId": load_v["requestId"],
                    "status": [{ "mediaSessionId": 3, "playerState": "PLAYING", "currentTime": 0.0 }]
                }),
            )
            .await;
            // 收到 GET_STATUS 后直接断开连接模拟网络中断。
            let _ = read_cast_frame(&mut server_io).await.unwrap();
            drop(server_io);
        });

        let sess = CastSession::connect_and_load_stream(
            client_io,
            &item,
            Duration::from_secs(60),
            Duration::from_secs(10),
        )
        .await
        .unwrap();
        assert!(sess.poll_media_status().await.is_err());
        assert!(!sess.is_alive());
        assert!(sess.pause().await.is_err());
        let _ = server.await;
    }
}
