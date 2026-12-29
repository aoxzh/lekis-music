//! 媒体投放：Chromecast（Google Cast v2）与 DLNA / UPnP 音箱、功放。
//!
//! - 常规兼容格式（FLAC / MP3 / AAC / OGG / Opus / WAV 等）直接复用 Lekis Connect 局域网
//!   HTTP Range 服务（`http://<LAN IP>:<port>/stream/<token>.<ext>`）；
//! - 接收端不支持的格式（APE / TTA / DSD / WavPack 等）自动通过 [`transcode`] 模块在局域网
//!   实时解码并流式输出 WAV / FLAC；
//! - 投放期间后台自动轮询设备端状态，当曲目自然播完时按队列与循环模式自动续播下一首。

pub mod chromecast;
pub mod dlna;
pub mod dlna_receiver;
pub mod transcode;

pub use dlna_receiver::DlnaReceiverStatus;
pub use transcode::{needs_transcode, CastTranscodeFormat};

use crate::{LekisCore, Services};
use lekis_types::{ErrorCode, LekisError, RepeatMode, Result, TrackId};
use std::net::{IpAddr, SocketAddr, UdpSocket};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::Mutex;

/// 后台队列续播监控轮询间隔。
const CAST_MONITOR_POLL_INTERVAL: Duration = Duration::from_millis(1_500);

/// 投放协议类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CastKind {
    /// Google Cast / Chromecast。
    Chromecast,
    /// DLNA / UPnP MediaRenderer（网络音箱、Hi-Fi 功放、数播、电视）。
    Dlna,
}

/// 局域网里发现的一台可投放设备。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CastDevice {
    /// 稳定设备标识（Chromecast UUID / DLNA UDN）。
    pub id: String,
    /// 显示名称。
    pub name: String,
    /// 型号（可选）。
    pub model: Option<String>,
    /// 投放协议类型。
    pub kind: CastKind,
    /// 设备 IP 或主机名。
    pub host: String,
    /// 端口（Chromecast 默认 8009，DLNA 为设备描述 URL 端口）。
    pub port: u16,
    /// DLNA 设备描述 XML 地址（Chromecast 为 `None`）。
    pub location_url: Option<String>,
}

/// 投送到远端设备时的曲目元数据。
#[derive(Debug, Clone)]
pub(crate) struct CastMediaItem {
    pub track_id: TrackId,
    pub stream_url: String,
    pub artwork_url: Option<String>,
    pub mime_type: String,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_ms: u64,
    pub start_position_ms: u64,
}

/// 当前投放会话的状态快照。
#[derive(Debug, Clone, PartialEq)]
pub struct CastPlaybackState {
    /// 目标设备 ID。
    pub device_id: String,
    /// 目标设备名。
    pub device_name: String,
    /// 协议类型。
    pub kind: CastKind,
    /// 是否正在播放。
    pub is_playing: bool,
    /// 当前播放进度（毫秒）。
    pub position_ms: u64,
    /// 曲目总时长（毫秒）。
    pub duration_ms: u64,
    /// 目标设备音量（`0.0..=1.0`）。
    pub volume: f32,
    /// 正在投放的曲目 ID。
    pub track_id: Option<TrackId>,
    /// 标题。
    pub title: String,
    /// 艺人。
    pub artist: String,
    /// 专辑。
    pub album: String,
}

#[derive(Clone)]
enum ActiveBackend {
    Chromecast(Arc<chromecast::CastSession>),
    Dlna(Arc<dlna::DlnaSession>),
}

impl ActiveBackend {
    async fn stop(&self) {
        match self {
            ActiveBackend::Chromecast(sess) => {
                let _ = sess.stop().await;
            }
            ActiveBackend::Dlna(sess) => {
                let _ = sess.stop().await;
            }
        }
    }
}

/// 已通过 `SetNextAVTransportURI` 预装到 DLNA 渲染器的下一曲目信息，
/// 供轮询 `TrackURI` 时识别设备已无缝切到下一首，避免再调 `load_item` 重播 `N+1`。
#[derive(Debug, Clone)]
struct ArmedDlnaNext {
    queue_index: usize,
    track_id: TrackId,
    stream_url: String,
    title: String,
    artist: String,
    album: String,
    duration_ms: u64,
}

struct ActiveCast {
    session_gen: u64,
    device: CastDevice,
    backend: ActiveBackend,
    state: CastPlaybackState,
    /// 投放队列快照与当前曲目下标（用于曲目自然播完自动续播）。
    queue: Vec<TrackId>,
    queue_index: usize,
    /// 当前曲目是否曾真正进入 PLAYING 态（避免起播缓冲期误判为已播完）。
    observed_playing: bool,
    /// 是否由用户主动暂停（主动暂停不触发自动续播）。
    user_paused: bool,
    /// 当前正在播放曲目对应的局域网流地址（用于区分重复 TrackId 复用 token 时的 DLNA 无缝切曲误判）。
    current_stream_url: Option<String>,
    /// DLNA 已调用过 `SetNextAVTransportURI` 的目标曲目，避免重复发送并检测无缝切换。
    dlna_next_armed: Option<ArmedDlnaNext>,
    /// 后台自动续播监控任务句柄。
    monitor_task: Option<tokio::task::JoinHandle<()>>,
}

impl ActiveCast {
    fn abort_monitor(&mut self) {
        if let Some(task) = self.monitor_task.take() {
            task.abort();
        }
    }

    /// 应用 DLNA 轮询到的传输状态；若检测到设备已通过 `SetNextAVTransportURI` 无缝切到下一首，
    /// 推进本地队列状态并返回 `true`（monitor 与 `cast_status` 共享，消除两者之间的状态竞态）。
    fn apply_dlna_transport_status(&mut self, st: &dlna::DlnaTransportStatus) -> bool {
        let gapless_hit = self.dlna_next_armed.as_ref().is_some_and(|armed| {
            is_dlna_gapless_hit(
                &armed.stream_url,
                self.current_stream_url.as_deref(),
                st.track_uri.as_deref(),
                st.position_ms,
                self.state.position_ms,
            )
        });
        if gapless_hit {
            if let Some(armed) = self.dlna_next_armed.take() {
                self.queue_index = armed.queue_index;
                self.current_stream_url = Some(armed.stream_url);
                self.state.track_id = Some(armed.track_id);
                self.state.title = armed.title;
                self.state.artist = armed.artist;
                self.state.album = armed.album;
                self.state.duration_ms = if st.duration_ms > 0 {
                    st.duration_ms
                } else {
                    armed.duration_ms
                };
                self.state.position_ms = st.position_ms;
                self.state.is_playing = st.is_playing;
                self.observed_playing = st.is_playing;
                tracing::info!(
                    target: "core::cast",
                    track_id = %armed.track_id,
                    queue_index = armed.queue_index,
                    device = %self.state.device_name,
                    "DLNA renderer advanced gaplessly via SetNextAVTransportURI"
                );
                return true;
            }
        }
        self.state.is_playing = st.is_playing;
        self.state.position_ms = st.position_ms;
        if st.duration_ms > 0 {
            self.state.duration_ms = st.duration_ms;
        }
        if st.is_playing {
            self.observed_playing = true;
        }
        false
    }
}

/// 核心持有的投放管理器。
#[derive(Default)]
pub(crate) struct CastHub {
    active: Mutex<Option<ActiveCast>>,
    dlna_receiver: Mutex<Option<dlna_receiver::RunningReceiver>>,
    transcode: transcode::CastTranscodeHub,
    session_seq: AtomicU64,
}

impl CastHub {
    pub(crate) fn new() -> Self {
        Self::default()
    }
}

/// 探测本机用来访问目标设备的最佳局域网 IP（通过 OS 路由表，不发送任何数据包）。
fn local_ip_for(remote_host: &str, remote_port: u16) -> Result<IpAddr> {
    let target: SocketAddr = format!("{remote_host}:{remote_port}")
        .parse()
        .or_else(|_| -> std::result::Result<SocketAddr, ()> {
            use std::net::ToSocketAddrs;
            (remote_host, remote_port)
                .to_socket_addrs()
                .ok()
                .and_then(|mut it| it.find(SocketAddr::is_ipv4))
                .ok_or(())
        })
        .map_err(|_| LekisError::invalid(format!("invalid cast host: {remote_host}")))?;
    let bind_addr = if target.is_ipv4() {
        "0.0.0.0:0"
    } else {
        "[::]:0"
    };
    let sock = UdpSocket::bind(bind_addr)
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("bind udp probe: {e}")))?;
    sock.connect(target)
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("route probe: {e}")))?;
    let local = sock
        .local_addr()
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("local addr: {e}")))?;
    Ok(local.ip())
}

fn mime_for_ext(ext: &str) -> &'static str {
    match ext.to_ascii_lowercase().as_str() {
        "flac" => "audio/flac",
        "mp3" => "audio/mpeg",
        "m4a" | "mp4" | "aac" | "alac" => "audio/mp4",
        "ogg" | "oga" | "opus" => "audio/ogg",
        "wav" => "audio/wav",
        "aif" | "aiff" => "audio/aiff",
        "dsf" => "audio/dsd",
        "dff" => "audio/x-dff",
        "ape" => "audio/x-ape",
        "wv" => "audio/x-wavpack",
        _ => "audio/mpeg",
    }
}

/// 根据队列长度、当前下标、循环模式和是否为用户手动切歌计算下一首下标。
///
/// - 自动续播（`user_initiated == false`）：`RepeatMode::One` 留在当前曲目；
/// - 用户手动下一首（`user_initiated == true`）：`RepeatMode::One` 也切到下一首（与本地队列一致）。
pub(crate) fn next_cast_queue_index(
    queue_len: usize,
    current_index: usize,
    repeat: RepeatMode,
    user_initiated: bool,
) -> Option<usize> {
    if queue_len == 0 {
        return None;
    }
    if repeat == RepeatMode::One && !user_initiated {
        return Some(current_index.min(queue_len - 1));
    }
    if current_index + 1 < queue_len {
        Some(current_index + 1)
    } else if repeat != RepeatMode::Off {
        Some(0)
    } else {
        None
    }
}

/// 估算队列快照与当前位置：若本地引擎队列里包含 `track_id` 则沿用整条队列以支持自动续播，
/// 优先使用 `snap.queue_index`（处理队列中含重复曲目的情况），否则退回首次出现下标或单曲队列。
fn snapshot_cast_queue_from(
    queue: &[TrackId],
    queue_index: Option<u32>,
    track_id: TrackId,
) -> (Vec<TrackId>, usize) {
    if let Some(idx) = queue_index.map(|i| i as usize) {
        if queue.get(idx) == Some(&track_id) {
            return (queue.to_vec(), idx);
        }
    }
    if let Some(pos) = queue.iter().position(|&id| id == track_id) {
        (queue.to_vec(), pos)
    } else {
        (vec![track_id], 0)
    }
}

fn snapshot_cast_queue(s: &Services, track_id: TrackId) -> (Vec<TrackId>, usize) {
    let snap = s.engine.snapshot();
    snapshot_cast_queue_from(&snap.queue, snap.queue_index, track_id)
}

/// 为指定曲目准备局域网可访问的 HTTP 流地址和封面地址：
/// - 接收端原生支持的格式复用 Connect HTTP Range 服务；
/// - APE / TTA / DSD / WV（及 Chromecast 的 AIFF）自动走实时 WAV/FLAC 转码服务。
async fn prepare_media_item_with_services(
    s: &Arc<Services>,
    connect_port: u16,
    device: &CastDevice,
    track_id: TrackId,
    position_ms: u64,
) -> Result<CastMediaItem> {
    let ip = local_ip_for(&device.host, device.port)?;
    let host_part = match ip {
        IpAddr::V4(v4) => v4.to_string(),
        IpAddr::V6(v6) => format!("[{v6}]"),
    };
    let track = s.library.get_track(track_id).await?;
    let files = s.library.track_files(track_id).await?;
    let ext = files
        .first()
        .and_then(|f| crate::connect::stream::extension_of(&f.path))
        .unwrap_or("flac")
        .to_ascii_lowercase();

    let connect_running = connect_port > 0 && s.connect.is_started();
    let connect_token = s.connect.tokens.issue(track_id)?;
    let artwork_url = if connect_running {
        Some(format!(
            "http://{host_part}:{connect_port}/artwork/{connect_token}"
        ))
    } else {
        None
    };

    let (stream_url, mime_type) = if transcode::needs_transcode(device.kind, &ext) {
        let fmt = transcode::select_transcode_format(false);
        let tc_port = s.cast.transcode.ensure_started(s.clone()).await?;
        let tc_token = s.cast.transcode.issue_token(track_id, device.kind, fmt)?;
        tracing::info!(
            target: "core::cast",
            %track_id,
            source_ext = %ext,
            target_ext = fmt.ext(),
            device = %device.name,
            "using on-the-fly transcode fallback for unsupported cast format"
        );
        (
            format!(
                "http://{host_part}:{tc_port}/cast-transcode/{tc_token}.{}",
                fmt.ext()
            ),
            fmt.mime_type().to_string(),
        )
    } else {
        if !connect_running {
            return Err(LekisError::new(
                ErrorCode::Network,
                "connect HTTP stream server is not running (port 0)",
            ));
        }
        (
            format!("http://{host_part}:{connect_port}/stream/{connect_token}.{ext}"),
            mime_for_ext(&ext).to_string(),
        )
    };

    let artist = track
        .artists
        .iter()
        .map(|a| a.name.as_str())
        .collect::<Vec<_>>()
        .join(" / ");
    Ok(CastMediaItem {
        track_id,
        stream_url,
        artwork_url,
        mime_type,
        title: track.title,
        artist,
        album: track.album_title.unwrap_or_default(),
        duration_ms: track.duration_ms,
        start_position_ms: position_ms,
    })
}

async fn prepare_media_item(
    core: &LekisCore,
    s: &Arc<Services>,
    device: &CastDevice,
    track_id: TrackId,
    position_ms: u64,
) -> Result<CastMediaItem> {
    // 确保 Connect HTTP 流服务已经启动（承载直出音频与封面，不强制开 mDNS）。
    let mut port = if s.connect.is_started() {
        s.connect.port()
    } else {
        0
    };
    if port == 0 {
        port = core
            .connect_start(crate::connect::ConnectStartOptions {
                port: None,
                mdns: false,
            })
            .await?;
    }
    if port == 0 || !s.connect.is_started() {
        return Err(LekisError::new(
            ErrorCode::Network,
            "connect HTTP stream server failed to bind a valid port",
        ));
    }
    prepare_media_item_with_services(s, port, device, track_id, position_ms).await
}

/// 启动后台自动续播监控：定期检查接收端状态，曲目播完后自动推送队列中的下一首。
fn spawn_cast_monitor(s: Arc<Services>, session_gen: u64) -> tokio::task::JoinHandle<()> {
    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(CAST_MONITOR_POLL_INTERVAL);
        // 跳过首拍，给接收端留出初始起播缓冲窗口。
        ticker.tick().await;
        loop {
            ticker.tick().await;
            let action = poll_and_check_advance(&s, session_gen).await;
            match action {
                MonitorAction::Continue => {}
                MonitorAction::Stop => break,
                MonitorAction::Advance {
                    device,
                    next_index,
                    next_track_id,
                } => {
                    if let Err(e) =
                        advance_cast_to(&s, session_gen, &device, next_index, next_track_id).await
                    {
                        tracing::warn!(
                            target: "core::cast",
                            %next_track_id,
                            error = %e,
                            "cast queue auto-continuation failed"
                        );
                    }
                }
            }
        }
    })
}

enum MonitorAction {
    Continue,
    Stop,
    Advance {
        device: CastDevice,
        next_index: usize,
        next_track_id: TrackId,
    },
}

/// 判定 DLNA 渲染器上报的 `TrackURI` 与播放位置是否表明已无缝切入预装的下一首。
///
/// 同一 `TrackId` 在 Connect 流服务中会复用同一个 token（如 `RepeatMode::One`、单曲 `RepeatMode::All`
/// 或相邻重复 `[A, A]`），此时 `armed_stream_url == current_stream_url`；仅在播放进度明显回绕
/// （回退超过 3 秒）时才认定发生了曲目切换，防止每拍轮询反复误推进并重发 `SetNextAVTransportURI`。
fn is_dlna_gapless_hit(
    armed_stream_url: &str,
    current_stream_url: Option<&str>,
    reported_track_uri: Option<&str>,
    reported_position_ms: u64,
    prev_position_ms: u64,
) -> bool {
    if reported_track_uri != Some(armed_stream_url) {
        return false;
    }
    if current_stream_url == Some(armed_stream_url) {
        reported_position_ms.saturating_add(3_000) < prev_position_ms
    } else {
        true
    }
}

async fn poll_and_check_advance(s: &Arc<Services>, session_gen: u64) -> MonitorAction {
    // 1) 若 DLNA 正在播放且尚未给当前曲目预装下一首，尝试 SetNextAVTransportURI（不持锁准备媒体与发起 LAN SOAP）。
    let (dlna_preload_candidate, backend_for_poll) = {
        let guard = s.cast.active.lock().await;
        let Some(active) = guard.as_ref() else {
            return MonitorAction::Stop;
        };
        if active.session_gen != session_gen {
            return MonitorAction::Stop;
        }
        let preload = if let ActiveBackend::Dlna(sess) = &active.backend {
            if active.observed_playing {
                let repeat = s.engine.snapshot().repeat;
                next_cast_queue_index(active.queue.len(), active.queue_index, repeat, false)
                    .and_then(|next_idx| {
                        let next_id = active.queue[next_idx];
                        let already_armed = active
                            .dlna_next_armed
                            .as_ref()
                            .is_some_and(|a| a.queue_index == next_idx && a.track_id == next_id);
                        (!already_armed).then(|| {
                            (
                                active.device.clone(),
                                sess.clone(),
                                active.queue_index,
                                next_idx,
                                next_id,
                            )
                        })
                    })
            } else {
                None
            }
        } else {
            None
        };
        (preload, active.backend.clone())
    };
    if let Some((device, dlna_sess, cur_idx, next_idx, next_id)) = dlna_preload_candidate {
        let port = s.connect.port();
        if let Ok(next_item) = prepare_media_item_with_services(s, port, &device, next_id, 0).await
        {
            if dlna_sess.set_next_item(&next_item).await.is_ok() {
                let mut guard = s.cast.active.lock().await;
                if let Some(active) = guard
                    .as_mut()
                    .filter(|a| a.session_gen == session_gen && a.queue_index == cur_idx)
                {
                    active.dlna_next_armed = Some(ArmedDlnaNext {
                        queue_index: next_idx,
                        track_id: next_id,
                        stream_url: next_item.stream_url,
                        title: next_item.title,
                        artist: next_item.artist,
                        album: next_item.album,
                        duration_ms: next_item.duration_ms,
                    });
                }
            }
        }
    }

    // 2) 不持 `s.cast.active` 锁发起网络轮询，避免慢设备阻塞其他投放控制命令。
    enum PollOutcome {
        Chromecast(Result<Option<chromecast::CastMediaStatus>>, bool),
        Dlna(Result<dlna::DlnaTransportStatus>),
    }
    let outcome = match &backend_for_poll {
        ActiveBackend::Chromecast(sess) => {
            let res = sess.poll_media_status().await;
            PollOutcome::Chromecast(res, sess.is_alive())
        }
        ActiveBackend::Dlna(sess) => PollOutcome::Dlna(sess.poll_transport_status().await),
    };

    let mut guard = s.cast.active.lock().await;
    let Some(active) = guard.as_mut() else {
        return MonitorAction::Stop;
    };
    if active.session_gen != session_gen {
        return MonitorAction::Stop;
    }

    let finished = match outcome {
        PollOutcome::Chromecast(Ok(Some(st)), _) => {
            active.state.is_playing = st.is_playing;
            active.state.position_ms = st.position_ms;
            if st.is_playing {
                active.observed_playing = true;
            }
            !active.user_paused && st.is_finished()
        }
        PollOutcome::Chromecast(Err(e), false) => {
            tracing::warn!(
                target: "core::cast",
                device = %active.state.device_name,
                error = %e,
                "chromecast session died; tearing down active cast"
            );
            guard.take();
            return MonitorAction::Stop;
        }
        PollOutcome::Chromecast(_, false) => {
            guard.take();
            return MonitorAction::Stop;
        }
        PollOutcome::Chromecast(_, true) => false,
        PollOutcome::Dlna(Ok(st)) => {
            if active.apply_dlna_transport_status(&st) {
                return MonitorAction::Continue;
            }
            !active.user_paused && active.observed_playing && st.is_stopped()
        }
        PollOutcome::Dlna(Err(_)) => false,
    };

    if !finished {
        return MonitorAction::Continue;
    }

    let repeat = s.engine.snapshot().repeat;
    match next_cast_queue_index(active.queue.len(), active.queue_index, repeat, false) {
        Some(next_index) => {
            let next_track_id = active.queue[next_index];
            // 立即标记 `observed_playing = false`，避免下一拍重复触发续播。
            active.observed_playing = false;
            active.dlna_next_armed = None;
            MonitorAction::Advance {
                device: active.device.clone(),
                next_index,
                next_track_id,
            }
        }
        None => {
            active.state.is_playing = false;
            active.observed_playing = false;
            MonitorAction::Continue
        }
    }
}

async fn advance_cast_to(
    s: &Arc<Services>,
    session_gen: u64,
    device: &CastDevice,
    next_index: usize,
    next_track_id: TrackId,
) -> Result<()> {
    let connect_port = s.connect.port();
    let item = prepare_media_item_with_services(s, connect_port, device, next_track_id, 0).await?;

    let backend = {
        let guard = s.cast.active.lock().await;
        let Some(active) = guard.as_ref() else {
            return Ok(());
        };
        if active.session_gen != session_gen {
            return Ok(());
        }
        active.backend.clone()
    };

    match &backend {
        ActiveBackend::Chromecast(sess) => sess.load_item(&item).await?,
        ActiveBackend::Dlna(sess) => sess.load_item(&item).await?,
    }

    let mut guard = s.cast.active.lock().await;
    let Some(active) = guard.as_mut() else {
        return Ok(());
    };
    if active.session_gen != session_gen {
        return Ok(());
    }
    active.queue_index = next_index;
    active.observed_playing = false;
    active.user_paused = false;
    active.current_stream_url = Some(item.stream_url);
    active.dlna_next_armed = None;
    active.state.is_playing = true;
    active.state.position_ms = 0;
    active.state.duration_ms = item.duration_ms;
    active.state.track_id = Some(item.track_id);
    active.state.title = item.title;
    active.state.artist = item.artist;
    active.state.album = item.album;
    tracing::info!(
        target: "core::cast",
        track_id = %next_track_id,
        queue_index = next_index,
        device = %active.state.device_name,
        "cast auto-advanced to next queue track"
    );
    Ok(())
}

impl LekisCore {
    /// 扫描局域网里的 Chromecast 与 DLNA / UPnP 音箱、功放。
    pub async fn cast_discover(&self, timeout_ms: u32) -> Result<Vec<CastDevice>> {
        let timeout = Duration::from_millis(u64::from(timeout_ms.clamp(500, 10_000)));
        self.run(async move {
            let (cc_res, dlna_res) =
                tokio::join!(chromecast::discover(timeout), dlna::discover(timeout),);
            let mut out = Vec::new();
            match cc_res {
                Ok(list) => out.extend(list),
                Err(e) => {
                    tracing::debug!(target: "core::cast", error = %e, "chromecast discovery failed")
                }
            }
            match dlna_res {
                Ok(list) => out.extend(list),
                Err(e) => {
                    tracing::debug!(target: "core::cast", error = %e, "dlna discovery failed")
                }
            }
            out.sort_by_key(|a| a.name.to_lowercase());
            out.dedup_by(|a, b| a.id == b.id && a.kind == b.kind);
            Ok(out)
        })
        .await
    }

    /// 把指定曲目投放到 Chromecast 或 DLNA 设备播放，成功后暂停本机播放。
    ///
    /// 自动捕获当前播放队列以支持曲目结束后的自动续播，并对接收端不支持的格式
    /// （APE / TTA / DSD / WV 等）启用实时 WAV/FLAC 转码回退。
    pub async fn cast_play_track(
        &self,
        device: CastDevice,
        track_id: TrackId,
        position_ms: u64,
    ) -> Result<CastPlaybackState> {
        let s = self.services.clone();
        let item = prepare_media_item(self, &s, &device, track_id, position_ms).await?;

        let active_cast = self
            .run(async move {
                // 先停掉之前的投放会话与后台监控（不持锁做网络 STOP）。
                let old_prior = {
                    let mut guard = s.cast.active.lock().await;
                    guard.take()
                };
                if let Some(mut old) = old_prior {
                    old.abort_monitor();
                    old.backend.stop().await;
                }

                let backend = match device.kind {
                    CastKind::Chromecast => {
                        let sess = chromecast::CastSession::connect_and_load(
                            &device.host,
                            device.port,
                            &item,
                        )
                        .await?;
                        ActiveBackend::Chromecast(Arc::new(sess))
                    }
                    CastKind::Dlna => {
                        let loc = device.location_url.as_deref().ok_or_else(|| {
                            LekisError::invalid("DLNA device is missing location URL")
                        })?;
                        let sess = dlna::DlnaSession::connect_and_load(loc, &item).await?;
                        ActiveBackend::Dlna(Arc::new(sess))
                    }
                };

                let (queue, queue_index) = snapshot_cast_queue(&s, item.track_id);
                let session_gen = s.cast.session_seq.fetch_add(1, Ordering::AcqRel) + 1;
                let state = CastPlaybackState {
                    device_id: device.id.clone(),
                    device_name: device.name.clone(),
                    kind: device.kind,
                    is_playing: true,
                    position_ms: item.start_position_ms,
                    duration_ms: item.duration_ms,
                    volume: 0.8,
                    track_id: Some(item.track_id),
                    title: item.title,
                    artist: item.artist,
                    album: item.album,
                };
                let current_stream_url = Some(item.stream_url);
                let monitor = spawn_cast_monitor(s.clone(), session_gen);
                let displaced = {
                    let mut guard = s.cast.active.lock().await;
                    guard.replace(ActiveCast {
                        session_gen,
                        device,
                        backend,
                        state: state.clone(),
                        queue,
                        queue_index,
                        observed_playing: false,
                        user_paused: false,
                        current_stream_url,
                        dlna_next_armed: None,
                        monitor_task: Some(monitor),
                    })
                };
                // 并发 `cast_play_track` 时，被挤掉的旧会话必须中止监控并通知远端停止，防止泄漏。
                if let Some(mut old) = displaced {
                    old.abort_monitor();
                    old.backend.stop().await;
                }
                Ok::<_, LekisError>(state)
            })
            .await?;

        let _ = self.pause();
        Ok(active_cast)
    }

    /// 暂停当前投放播放。
    pub async fn cast_pause(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, backend) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Err(LekisError::not_found("no active cast session"));
                };
                (active.session_gen, active.backend.clone())
            };
            match &backend {
                ActiveBackend::Chromecast(sess) => sess.pause().await?,
                ActiveBackend::Dlna(sess) => sess.pause().await?,
            }
            let mut guard = s.cast.active.lock().await;
            if let Some(active) = guard.as_mut().filter(|a| a.session_gen == session_gen) {
                active.user_paused = true;
                active.state.is_playing = false;
            }
            Ok(())
        })
        .await
    }

    /// 恢复当前投放播放。
    pub async fn cast_resume(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, backend) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Err(LekisError::not_found("no active cast session"));
                };
                (active.session_gen, active.backend.clone())
            };
            match &backend {
                ActiveBackend::Chromecast(sess) => sess.play().await?,
                ActiveBackend::Dlna(sess) => sess.play().await?,
            }
            let mut guard = s.cast.active.lock().await;
            if let Some(active) = guard.as_mut().filter(|a| a.session_gen == session_gen) {
                active.user_paused = false;
                active.state.is_playing = true;
            }
            Ok(())
        })
        .await
    }

    /// 投放进度跳转（毫秒）。
    pub async fn cast_seek(&self, position_ms: u64) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, backend) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Err(LekisError::not_found("no active cast session"));
                };
                (active.session_gen, active.backend.clone())
            };
            match &backend {
                ActiveBackend::Chromecast(sess) => sess.seek(position_ms).await?,
                ActiveBackend::Dlna(sess) => sess.seek(position_ms).await?,
            }
            let mut guard = s.cast.active.lock().await;
            if let Some(active) = guard.as_mut().filter(|a| a.session_gen == session_gen) {
                active.state.position_ms = position_ms;
            }
            Ok(())
        })
        .await
    }

    /// 投放队列手动切到下一首。
    pub async fn cast_next(&self) -> Result<CastPlaybackState> {
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, device, next_index, next_track_id) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Err(LekisError::not_found("no active cast session"));
                };
                let repeat = s.engine.snapshot().repeat;
                let next_idx =
                    next_cast_queue_index(active.queue.len(), active.queue_index, repeat, true)
                        .ok_or_else(|| LekisError::not_found("end of cast queue"))?;
                (
                    active.session_gen,
                    active.device.clone(),
                    next_idx,
                    active.queue[next_idx],
                )
            };
            advance_cast_to(&s, session_gen, &device, next_index, next_track_id).await?;
            let guard = s.cast.active.lock().await;
            guard
                .as_ref()
                .map(|a| a.state.clone())
                .ok_or_else(|| LekisError::not_found("no active cast session"))
        })
        .await
    }

    /// 投放队列手动切到上一首。
    pub async fn cast_previous(&self) -> Result<CastPlaybackState> {
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, device, prev_index, prev_track_id) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Err(LekisError::not_found("no active cast session"));
                };
                if active.queue.is_empty() {
                    return Err(LekisError::not_found("cast queue is empty"));
                }
                let prev_idx = if active.queue_index > 0 {
                    active.queue_index - 1
                } else {
                    active.queue.len() - 1
                };
                (
                    active.session_gen,
                    active.device.clone(),
                    prev_idx,
                    active.queue[prev_idx],
                )
            };
            advance_cast_to(&s, session_gen, &device, prev_index, prev_track_id).await?;
            let guard = s.cast.active.lock().await;
            guard
                .as_ref()
                .map(|a| a.state.clone())
                .ok_or_else(|| LekisError::not_found("no active cast session"))
        })
        .await
    }

    /// 设置投放设备音量（`0.0..=1.0`）。
    pub async fn cast_set_volume(&self, volume: f32) -> Result<()> {
        let v = volume.clamp(0.0, 1.0);
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, backend) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Err(LekisError::not_found("no active cast session"));
                };
                (active.session_gen, active.backend.clone())
            };
            match &backend {
                ActiveBackend::Chromecast(sess) => sess.set_volume(v).await?,
                ActiveBackend::Dlna(sess) => sess.set_volume(v).await?,
            }
            let mut guard = s.cast.active.lock().await;
            if let Some(active) = guard.as_mut().filter(|a| a.session_gen == session_gen) {
                active.state.volume = v;
            }
            Ok(())
        })
        .await
    }

    /// 停止并断开当前投放会话。
    pub async fn cast_stop(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let taken = {
                let mut guard = s.cast.active.lock().await;
                guard.take()
            };
            if let Some(mut active) = taken {
                active.abort_monitor();
                active.backend.stop().await;
            }
            Ok(())
        })
        .await
    }

    /// 获取当前投放会话的最新状态（刷新设备端播放进度与状态）。
    pub async fn cast_status(&self) -> Result<Option<CastPlaybackState>> {
        let s = self.services.clone();
        self.run(async move {
            let (session_gen, backend) = {
                let guard = s.cast.active.lock().await;
                let Some(active) = guard.as_ref() else {
                    return Ok(None);
                };
                (active.session_gen, active.backend.clone())
            };

            enum StatusPoll {
                Chromecast(Result<Option<chromecast::CastMediaStatus>>, bool),
                Dlna(Result<dlna::DlnaTransportStatus>, Result<f32>),
            }
            let polled = match &backend {
                ActiveBackend::Chromecast(sess) => {
                    let res = sess.poll_media_status().await;
                    StatusPoll::Chromecast(res, sess.is_alive())
                }
                ActiveBackend::Dlna(sess) => {
                    let (st, vol) = tokio::join!(sess.poll_transport_status(), sess.get_volume());
                    StatusPoll::Dlna(st, vol)
                }
            };

            let mut guard = s.cast.active.lock().await;
            let Some(active) = guard.as_mut() else {
                return Ok(None);
            };
            if active.session_gen != session_gen {
                return Ok(Some(active.state.clone()));
            }
            match polled {
                StatusPoll::Chromecast(Ok(Some(st)), _) => {
                    active.state.is_playing = st.is_playing;
                    active.state.position_ms = st.position_ms;
                    if st.is_playing {
                        active.observed_playing = true;
                    }
                }
                StatusPoll::Chromecast(_, false) => {
                    if let Some(mut dead) = guard.take() {
                        dead.abort_monitor();
                    }
                    return Ok(None);
                }
                StatusPoll::Chromecast(_, true) => {}
                StatusPoll::Dlna(st_res, vol_res) => {
                    if let Ok(st) = st_res {
                        active.apply_dlna_transport_status(&st);
                    }
                    if let Ok(vol) = vol_res {
                        active.state.volume = vol;
                    }
                }
            }
            Ok(Some(active.state.clone()))
        })
        .await
    }

    /// 启动本机 DLNA MediaRenderer 接收端（CST-04），让手机音乐 App 推送音频到本机播放。
    pub async fn start_dlna_receiver(&self, friendly_name: String) -> Result<DlnaReceiverStatus> {
        let s = self.services.clone();
        self.run(async move {
            let mut guard = s.cast.dlna_receiver.lock().await;
            if let Some(old) = guard.take() {
                old.stop().await;
            }
            let running = dlna_receiver::start(s.clone(), friendly_name).await?;
            let status = running.status();
            *guard = Some(running);
            Ok(status)
        })
        .await
    }

    /// 停止本机 DLNA MediaRenderer 接收端（CST-04）。
    pub async fn stop_dlna_receiver(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let mut guard = s.cast.dlna_receiver.lock().await;
            if let Some(old) = guard.take() {
                old.stop().await;
            }
            Ok(())
        })
        .await
    }

    /// 查询本机 DLNA MediaRenderer 接收端状态（CST-04）。
    pub async fn dlna_receiver_status(&self) -> Result<DlnaReceiverStatus> {
        let s = self.services.clone();
        self.run(async move {
            let guard = s.cast.dlna_receiver.lock().await;
            Ok(guard
                .as_ref()
                .map(|r| r.status())
                .unwrap_or_else(|| DlnaReceiverStatus {
                    running: false,
                    friendly_name: "Lekis Music".to_string(),
                    port: 0,
                    location_url: None,
                    udn: format!("uuid:lekis-dmr-{}", s.device_id.0),
                }))
        })
        .await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn cast_queue_auto_continuation_respects_repeat_modes() {
        assert_eq!(next_cast_queue_index(3, 0, RepeatMode::Off, false), Some(1));
        assert_eq!(next_cast_queue_index(3, 2, RepeatMode::Off, false), None);
        assert_eq!(next_cast_queue_index(3, 2, RepeatMode::All, false), Some(0));
        assert_eq!(next_cast_queue_index(3, 1, RepeatMode::One, false), Some(1));
        // 手动下一首在单曲循环下应正常推进到下一首（末尾绕回队首）。
        assert_eq!(next_cast_queue_index(3, 1, RepeatMode::One, true), Some(2));
        assert_eq!(next_cast_queue_index(3, 2, RepeatMode::One, true), Some(0));
        assert_eq!(next_cast_queue_index(0, 0, RepeatMode::All, false), None);
    }

    #[test]
    fn snapshot_cast_queue_prefers_exact_queue_index_for_duplicates() {
        let q = vec![TrackId(1), TrackId(2), TrackId(1), TrackId(3)];
        let (out, idx) = snapshot_cast_queue_from(&q, Some(2), TrackId(1));
        assert_eq!(out, q);
        assert_eq!(idx, 2);

        // 若 queue_index 不匹配目标曲目，退回首次出现下标。
        let (_, idx_fallback) = snapshot_cast_queue_from(&q, Some(1), TrackId(1));
        assert_eq!(idx_fallback, 0);
    }

    #[test]
    fn dlna_gapless_hit_guards_repeated_track_token_reuse() {
        let url_a = "http://192.168.1.2:41831/stream/tokA.flac";
        let url_b = "http://192.168.1.2:41831/stream/tokB.flac";

        // 不同曲目（不同 URI）：只要 TrackURI 切到 B 就命中。
        assert!(!is_dlna_gapless_hit(
            url_b,
            Some(url_a),
            Some(url_a),
            12_000,
            10_000
        ));
        assert!(is_dlna_gapless_hit(
            url_b,
            Some(url_a),
            Some(url_b),
            500,
            180_000
        ));

        // 同一 TrackId 复用 token（RepeatMode::One / 单曲循环 / [A, A]）：
        // 正常向前播放绝不误判为无缝切曲。
        assert!(!is_dlna_gapless_hit(
            url_a,
            Some(url_a),
            Some(url_a),
            12_000,
            10_500
        ));
        assert!(!is_dlna_gapless_hit(
            url_a,
            Some(url_a),
            Some(url_a),
            10_000,
            12_000
        ));
        // 仅在进度明显回绕（回退 > 3 秒）时判定已切入下一次播放。
        assert!(is_dlna_gapless_hit(
            url_a,
            Some(url_a),
            Some(url_a),
            1_000,
            180_000
        ));
    }
}
