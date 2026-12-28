//! 多设备空间声场编组：主控分流、时钟同步、实时 PCM 二进制流与从设备接收端。
//!
//! ```text
//! 主控端（Host）                                        从设备（Member）
//!   PlaybackEngine ─► SpatialAudioTap
//!     ├─ 本机声道原地变换 ─► 本机 cpal 输出
//!     └─ 切分 10ms 帧 + play_at_master_us
//!          └─ GET /spatial/<token> (TCP_NODELAY) ──────► stream reader ─► SyncAudioSink (PI 微速抗漂移)
//!   每 2.5s ClockPing (取最小 RTT) ─────────────────────► ClockPong (单调微秒时间戳)
//! ```

use super::protocol::{
    Reply, Request, SpatialGroupMode, SpatialGroupState, SpatialLocateKind, SpatialMemberConfig,
    SpatialMemberStatus, SpatialPreset, SpatialRole,
};
use super::{crypto, platform_name, session_for, ConnectEvent};
use crate::Services;
use bytes::{BufMut, Bytes, BytesMut};
use lekis_playback::{
    decode_s16le, encode_s16le, monotonic_us, synthesize_locate_chime, synthesize_sync_click,
    AudioTap, EngineCommand, SpatialChannelConfig, SpatialChannelExtractor, SyncAudioSink,
    SyncPcmFrame,
};
use lekis_types::{ErrorCode, LekisError, Result};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::mpsc;

/// 本机设备在空间成员配置中的占位 ID。
pub const LOCAL_DEVICE_ID: &str = "self";
/// 实时二进制 PCM 包魔数（`"LS"`）。
const PACKET_MAGIC: u16 = 0x4C53;
/// 包头固定字节数。
const PACKET_HEADER_LEN: usize = 24;
/// 标志位：清空旧缓冲（seek / 切歌）。
const FLAG_FLUSH: u16 = 1 << 0;
/// 标志位：暂停静音。
const FLAG_PAUSED: u16 = 1 << 1;
/// 单包目标音频帧时长（20 ms，50 包/秒，大幅降低局域网 Wi-Fi 调度开销与抖动）。
const PACKET_MS: u32 = 20;
/// 每个远端成员的发送通道容量（约 2.56 秒 @ 20ms/包，彻底杜绝起播/跳转突发射包或短暂 Wi-Fi 抖动丢包）。
const MEMBER_QUEUE_CAP: usize = 128;
/// 周期时钟同步间隔。
const CLOCK_SYNC_INTERVAL: Duration = Duration::from_millis(2_500);
/// 每次时钟同步连续探测次数（首包唤醒 Android Wi-Fi 省电，取最小 RTT 滤除排队毛刺）。
const CLOCK_PROBES: usize = 5;
/// 单次周期时钟同步允许的最大偏移步进（微秒，±3 ms/2.5s 足以覆盖硬件晶振漂移且免疫 Wi-Fi 尖峰）。
const MAX_CLOCK_STEP_US: i64 = 3_000;
/// 同步校准点击音提前预约时长（微秒，确保全部设备准时同时响起）。
const SYNC_CLICK_LEAD_US: i64 = 350_000;
/// 主控/从机运行统计日志间隔。
const TELEMETRY_INTERVAL: Duration = Duration::from_secs(5);

/// 封装一包实时 PCM 二进制帧（24 字节头 + s16le 负载）。
pub(crate) fn encode_packet(
    flags: u16,
    seq: u32,
    play_at_master_us: i64,
    sample_rate: u32,
    channels: u16,
    pcm_s16le: &[u8],
) -> Bytes {
    let payload_len = pcm_s16le.len().min(u16::MAX as usize);
    let mut buf = BytesMut::with_capacity(PACKET_HEADER_LEN + payload_len);
    buf.put_u16_le(PACKET_MAGIC);
    buf.put_u16_le(flags);
    buf.put_u32_le(seq);
    buf.put_i64_le(play_at_master_us);
    buf.put_u32_le(sample_rate);
    buf.put_u16_le(channels);
    buf.put_u16_le(payload_len as u16);
    buf.put_slice(&pcm_s16le[..payload_len]);
    buf.freeze()
}

/// 从 TCP 流读出一包实时 PCM 帧；流正常结束返回 `Ok(None)`。
pub(crate) async fn read_packet<R: tokio::io::AsyncRead + Unpin>(
    reader: &mut R,
    pcm_buf: &mut Vec<u8>,
    f32_buf: &mut Vec<f32>,
) -> Result<Option<SyncPcmFrame>> {
    let mut header = [0u8; PACKET_HEADER_LEN];
    match reader.read_exact(&mut header).await {
        Ok(_) => {}
        Err(e) if e.kind() == std::io::ErrorKind::UnexpectedEof => return Ok(None),
        Err(e) => return Err(e.into()),
    }
    let magic = u16::from_le_bytes([header[0], header[1]]);
    if magic != PACKET_MAGIC {
        return Err(LekisError::invalid("invalid spatial pcm packet magic"));
    }
    let flags = u16::from_le_bytes([header[2], header[3]]);
    let seq = u32::from_le_bytes([header[4], header[5], header[6], header[7]]);
    let play_at_master_us = i64::from_le_bytes([
        header[8], header[9], header[10], header[11], header[12], header[13], header[14],
        header[15],
    ]);
    let sample_rate = u32::from_le_bytes([header[16], header[17], header[18], header[19]]);
    let channels = u16::from_le_bytes([header[20], header[21]]);
    let payload_len = usize::from(u16::from_le_bytes([header[22], header[23]]));

    pcm_buf.resize(payload_len, 0);
    if payload_len > 0 {
        reader.read_exact(pcm_buf).await?;
    }
    decode_s16le(pcm_buf, f32_buf);

    Ok(Some(SyncPcmFrame {
        seq,
        play_at_master_us,
        sample_rate: sample_rate.max(8_000),
        channels: channels.max(1),
        flush: (flags & FLAG_FLUSH) != 0,
        paused: (flags & FLAG_PAUSED) != 0,
        samples: f32_buf.clone(),
    }))
}

struct RemoteStreamSlot {
    device_id: String,
    token: String,
    extractor: SpatialChannelExtractor,
    tx: mpsc::Sender<Bytes>,
    rx: Option<mpsc::Receiver<Bytes>>,
    push_task: Option<tokio::task::AbortHandle>,
    connected: Arc<AtomicBool>,
    /// 该远端刚建连后的首包需要带 `FLAG_FLUSH`，避免消费掉建连前的旧缓存。
    needs_flush: bool,
    sent_packets: u64,
    dropped_packets: u64,
    extract_buf: Vec<f32>,
    wire_buf: Vec<u8>,
}

struct HostRouterState {
    host_included: bool,
    host_extractor: SpatialChannelExtractor,
    host_delay_ms: i32,
    remotes: Vec<RemoteStreamSlot>,
    seq: u32,
    pending_flush: bool,
    /// 平滑锁相的时间轴锚点，防止相邻两块时间戳因系统调度产生微抖动。
    timeline_play_us: Option<i64>,
    last_sample_rate: u32,
    last_telemetry: std::time::Instant,
}

impl Default for HostRouterState {
    fn default() -> Self {
        Self {
            host_included: false,
            host_extractor: SpatialChannelExtractor::new(48_000, SpatialChannelConfig::default()),
            host_delay_ms: 0,
            remotes: Vec::new(),
            seq: 0,
            pending_flush: false,
            timeline_play_us: None,
            last_sample_rate: 48_000,
            last_telemetry: std::time::Instant::now(),
        }
    }
}

/// 挂接在 [`lekis_playback::PlaybackEngine`] 上的实时空间声场分流钩子。
pub(crate) struct SpatialAudioTap {
    active: AtomicBool,
    router: Mutex<HostRouterState>,
}

impl SpatialAudioTap {
    pub(crate) fn new() -> Self {
        Self {
            active: AtomicBool::new(false),
            router: Mutex::new(HostRouterState::default()),
        }
    }

    fn set_active(&self, active: bool) {
        self.active.store(active, Ordering::Release);
    }

    /// 取出某个流令牌对应的接收端（由 `GET /spatial/<token>` 消费）。
    pub(crate) fn take_stream_receiver(
        &self,
        token: &str,
    ) -> Option<(String, mpsc::Receiver<Bytes>, Arc<AtomicBool>)> {
        let mut r = self.router.lock().ok()?;
        let slot = r.remotes.iter_mut().find(|s| s.token == token)?;
        let rx = slot.rx.take()?;
        Some((slot.device_id.clone(), rx, slot.connected.clone()))
    }

    fn clear_router(&self) {
        self.set_active(false);
        if let Ok(mut r) = self.router.lock() {
            for slot in &mut r.remotes {
                if let Some(task) = slot.push_task.take() {
                    task.abort();
                }
            }
            r.host_included = false;
            r.remotes.clear();
            r.pending_flush = false;
            r.timeline_play_us = None;
        }
    }

    fn set_push_task(&self, token: &str, handle: tokio::task::AbortHandle) {
        if let Ok(mut r) = self.router.lock() {
            if let Some(slot) = r.remotes.iter_mut().find(|s| s.token == token) {
                if let Some(old) = slot.push_task.replace(handle) {
                    old.abort();
                }
            }
        }
    }
}

impl AudioTap for SpatialAudioTap {
    fn is_active(&self) -> bool {
        self.active.load(Ordering::Acquire)
    }

    fn on_pcm(&self, samples: &mut [f32], sample_rate: u32, channels: u16, queued_frames: u64) {
        if !self.is_active() || samples.is_empty() {
            return;
        }
        let Ok(mut r) = self.router.lock() else {
            return;
        };
        let sr = sample_rate.max(8_000);
        let ch = usize::from(channels.max(1));
        let total_frames = samples.len() / ch;
        if total_frames == 0 {
            return;
        }

        // 用主机环形缓冲里待播帧数估算本块首样本真正离开本机 DAC 的单调时刻。
        let now_us = monotonic_us();
        let queued_us = (queued_frames.saturating_mul(1_000_000) / u64::from(sr)) as i64;
        let host_shift_us = i64::from(r.host_delay_ms) * 1_000;
        let measured_start_us = now_us
            .saturating_add(queued_us)
            .saturating_sub(host_shift_us);

        let chunk_start_us = match r.timeline_play_us {
            Some(expected)
                if r.last_sample_rate == sr
                    && !r.pending_flush
                    && (measured_start_us - expected).abs() < 150_000 =>
            {
                // 极柔和锁相跟随主机真实消耗节拍，避免突发调度抖动打断从机连续时间轴。
                expected + (measured_start_us - expected) / 32
            }
            _ => measured_start_us,
        };
        r.last_sample_rate = sr;

        let packet_frames = ((sr * PACKET_MS) / 1_000).max(128) as usize;
        let mut frame_offset = 0usize;
        let mut flush_all = r.pending_flush;
        r.pending_flush = false;

        while frame_offset < total_frames {
            let take = (total_frames - frame_offset).min(packet_frames);
            let slice = &samples[frame_offset * ch..(frame_offset + take) * ch];
            let play_at_us = chunk_start_us
                .saturating_add(((frame_offset as u64) * 1_000_000 / u64::from(sr)) as i64);
            let global_flush = flush_all;
            flush_all = false;
            r.seq = r.seq.wrapping_add(1);
            let seq = r.seq;

            for remote in &mut r.remotes {
                // 未建连前绝不往发送通道灌入陈旧包，防止建连瞬间把过期音频倾倒给从机。
                if !remote.connected.load(Ordering::Acquire) {
                    remote.needs_flush = true;
                    continue;
                }
                let flags = if global_flush || remote.needs_flush {
                    remote.needs_flush = false;
                    FLAG_FLUSH
                } else {
                    0
                };
                remote.extractor.ensure_sample_rate(sr);
                let out_ch =
                    remote
                        .extractor
                        .extract_into(slice, channels, &mut remote.extract_buf);
                encode_s16le(&remote.extract_buf, &mut remote.wire_buf);
                let pkt = encode_packet(flags, seq, play_at_us, sr, out_ch, &remote.wire_buf);
                if remote.tx.try_send(pkt).is_ok() {
                    remote.sent_packets = remote.sent_packets.saturating_add(1);
                } else {
                    remote.dropped_packets = remote.dropped_packets.saturating_add(1);
                }
            }
            frame_offset += take;
        }

        if r.last_telemetry.elapsed() >= TELEMETRY_INTERVAL && !r.remotes.is_empty() {
            r.last_telemetry = std::time::Instant::now();
            for remote in &r.remotes {
                tracing::info!(
                    target: "connect::spatial",
                    device_id = %remote.device_id,
                    connected = remote.connected.load(Ordering::Relaxed),
                    sent_packets = remote.sent_packets,
                    dropped_packets = remote.dropped_packets,
                    host_queued_ms = queued_us / 1_000,
                    sample_rate = sr,
                    "host spatial stream telemetry"
                );
            }
        }

        r.timeline_play_us = Some(
            chunk_start_us
                .saturating_add(((total_frames as u64) * 1_000_000 / u64::from(sr)) as i64),
        );

        // 主机自身音频原地渲染（若主机不在声场内则置静音，只保留平滑时钟节拍）。
        if r.host_included {
            r.host_extractor.ensure_sample_rate(sr);
            r.host_extractor.apply_in_place(samples, channels);
        } else {
            samples.fill(0.0);
        }
    }

    fn on_pause(&self, paused: bool) {
        if !self.is_active() {
            return;
        }
        let Ok(mut r) = self.router.lock() else {
            return;
        };
        if paused {
            r.timeline_play_us = None;
            r.seq = r.seq.wrapping_add(1);
            let pkt = encode_packet(
                FLAG_PAUSED,
                r.seq,
                monotonic_us(),
                r.last_sample_rate,
                1,
                &[],
            );
            for remote in &r.remotes {
                let _ = remote.tx.try_send(pkt.clone());
            }
        } else {
            r.pending_flush = true;
            r.timeline_play_us = None;
        }
    }

    fn on_seek(&self) {
        if !self.is_active() {
            return;
        }
        let Ok(mut r) = self.router.lock() else {
            return;
        };
        r.pending_flush = true;
        r.timeline_play_us = None;
        r.host_extractor.reset();
        r.seq = r.seq.wrapping_add(1);
        let pkt = encode_packet(
            FLAG_FLUSH,
            r.seq,
            monotonic_us(),
            r.last_sample_rate,
            1,
            &[],
        );
        for remote in &mut r.remotes {
            remote.extractor.reset();
            let _ = remote.tx.try_send(pkt.clone());
        }
    }

    fn on_stop(&self) {
        self.on_pause(true);
    }
}

struct HostRuntime {
    group_id: String,
    preset: SpatialPreset,
    members: Vec<SpatialMemberStatus>,
    /// device_id -> (clock_offset_us, rtt_ms, baseline_rtt_us)
    clock_stats: HashMap<String, (i64, u32, i64)>,
    sync_task: Option<tokio::task::AbortHandle>,
}

struct SlaveRuntime {
    group_id: String,
    host_name: String,
    role: SpatialRole,
    gain: f32,
    delay_ms: i32,
    muted: bool,
    now_playing_title: Option<String>,
    now_playing_artist: Option<String>,
    sink: Arc<Mutex<SyncAudioSink>>,
    reader_task: Option<tokio::task::AbortHandle>,
    /// 取消主控直推 `PUT /spatial-in/<token>` 入站流循环的信号（`stop_group()` 时立刻断开）。
    inbound_stop: tokio::sync::watch::Sender<bool>,
}

enum GroupRuntime {
    Inactive,
    Host(HostRuntime),
    Member(SlaveRuntime),
}

type InboundEntry = (
    String,
    Arc<Mutex<SyncAudioSink>>,
    tokio::sync::watch::Receiver<bool>,
);

/// 挂在 [`super::ConnectHub`] 里的空间声场协调器。
pub(crate) struct SpatialCoordinator {
    pub(crate) tap: Arc<SpatialAudioTap>,
    member_active: AtomicBool,
    pending_inbound: Mutex<HashMap<String, InboundEntry>>,
    state: Mutex<GroupRuntime>,
}

impl SpatialCoordinator {
    pub(crate) fn new() -> Self {
        Self {
            tap: Arc::new(SpatialAudioTap::new()),
            member_active: AtomicBool::new(false),
            pending_inbound: Mutex::new(HashMap::new()),
            state: Mutex::new(GroupRuntime::Inactive),
        }
    }

    /// 本机当前是否作为空间声场的从设备（音箱端）同步播放。
    pub(crate) fn is_member(&self) -> bool {
        self.member_active.load(Ordering::Acquire)
    }

    /// 获取前端展示用的空间声场状态快照。
    pub(crate) fn snapshot(&self, local_name: &str, local_platform: &str) -> SpatialGroupState {
        let Ok(guard) = self.state.lock() else {
            return SpatialGroupState::default();
        };
        match &*guard {
            GroupRuntime::Inactive => SpatialGroupState::default(),
            GroupRuntime::Host(host) => {
                // 实时刷新每个远端成员的流连通状态和 RTT。
                let conn_map: HashMap<String, bool> = self
                    .tap
                    .router
                    .lock()
                    .map(|r| {
                        r.remotes
                            .iter()
                            .map(|s| (s.device_id.clone(), s.connected.load(Ordering::Relaxed)))
                            .collect()
                    })
                    .unwrap_or_default();
                let members = host
                    .members
                    .iter()
                    .map(|m| {
                        let mut m = m.clone();
                        if !m.is_local {
                            m.connected = conn_map.get(&m.device_id).copied().unwrap_or(false);
                            if let Some(&(_, rtt, _)) = host.clock_stats.get(&m.device_id) {
                                m.rtt_ms = Some(rtt);
                            }
                        }
                        m
                    })
                    .collect();
                SpatialGroupState {
                    mode: SpatialGroupMode::Host,
                    group_id: Some(host.group_id.clone()),
                    host_name: Some(local_name.to_string()),
                    preset: host.preset,
                    local_role: host.members.iter().find(|m| m.is_local).map(|m| m.role),
                    now_playing_title: None,
                    now_playing_artist: None,
                    members,
                }
            }
            GroupRuntime::Member(slave) => SpatialGroupState {
                mode: SpatialGroupMode::Member,
                group_id: Some(slave.group_id.clone()),
                host_name: Some(slave.host_name.clone()),
                preset: SpatialPreset::Custom,
                local_role: Some(slave.role),
                now_playing_title: slave.now_playing_title.clone(),
                now_playing_artist: slave.now_playing_artist.clone(),
                members: vec![SpatialMemberStatus {
                    device_id: LOCAL_DEVICE_ID.to_string(),
                    name: local_name.to_string(),
                    platform: local_platform.to_string(),
                    is_local: true,
                    role: slave.role,
                    x: 0.0,
                    y: 0.0,
                    gain: slave.gain,
                    delay_ms: slave.delay_ms,
                    muted: slave.muted,
                    connected: true,
                    rtt_ms: None,
                }],
            },
        }
    }

    pub(crate) fn emit_state(&self, s: &Services) {
        let name = s
            .connect
            .settings()
            .map(|st| st.device_name)
            .unwrap_or_else(|| "Lekis".to_string());
        let platform = platform_name(s);
        let state = self.snapshot(&name, &platform);
        s.connect.emit(ConnectEvent::SpatialGroupChanged { state });
    }
}

/// 供 `GET /spatial/<token>` 使用：向从设备持续推流二进制 PCM 帧。
pub(crate) async fn serve_stream(mut stream: TcpStream, token: &str, s: Arc<Services>) {
    let Some((device_id, mut rx, connected)) = s.connect.spatial.tap.take_stream_receiver(token)
    else {
        let _ = stream
            .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            .await;
        return;
    };
    let _ = stream.set_nodelay(true);
    let head = "HTTP/1.1 200 OK\r\nContent-Type: application/x-lekis-pcm\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n";
    if stream.write_all(head.as_bytes()).await.is_err() {
        return;
    }
    connected.store(true, Ordering::Release);
    s.connect.spatial.emit_state(&s);
    tracing::info!(target: "connect::spatial", %device_id, "spatial pcm stream connected");

    while let Some(packet) = rx.recv().await {
        if stream.write_all(&packet).await.is_err() {
            break;
        }
    }

    connected.store(false, Ordering::Release);
    s.connect.spatial.emit_state(&s);
    tracing::info!(target: "connect::spatial", %device_id, "spatial pcm stream closed");
}

/// 通过 `ClockPing/ClockPong` 做多次探测，取最小 RTT 算出稳健的 `(clock_offset_us, rtt_ms, best_rtt_us)`。
///
/// 定义：`slave_us ≈ master_us + clock_offset_us`。
async fn measure_clock_offset(session: &super::client::Session) -> Result<(i64, u32, i64)> {
    let mut best_rtt: Option<i64> = None;
    let mut best_offset: i64 = 0;

    for _ in 0..CLOCK_PROBES {
        let t1 = monotonic_us();
        let reply = session
            .request(Request::ClockPing { client_tx_us: t1 })
            .await?;
        let t4 = monotonic_us();
        if let Reply::ClockPong {
            server_rx_us: t2,
            server_tx_us: t3,
            ..
        } = reply
        {
            let rtt = (t4 - t1).saturating_sub(t3 - t2).max(0);
            let offset = ((t2 - t1) + (t3 - t4)) / 2;
            if best_rtt.is_none_or(|cur| rtt < cur) {
                best_rtt = Some(rtt);
                best_offset = offset;
            }
        }
    }

    let rtt_us = best_rtt.ok_or_else(|| LekisError::invalid("unexpected clock pong reply"))?;
    Ok((best_offset, ((rtt_us + 500) / 1_000).max(0) as u32, rtt_us))
}

fn is_local_id(s: &Services, device_id: &str) -> bool {
    device_id == LOCAL_DEVICE_ID || device_id == s.device_id.0
}

fn calibration_key(device_id: &str) -> String {
    format!("connect.spatial.delay_ms.{device_id}")
}

/// 创建或更新多设备空间声场编组（本机作为主控端）。
pub(crate) async fn start_or_update_group(
    s: Arc<Services>,
    members: Vec<SpatialMemberConfig>,
    preset: SpatialPreset,
) -> Result<SpatialGroupState> {
    if members.is_empty() {
        stop_group(s.clone()).await?;
        let name = s
            .connect
            .settings()
            .map(|st| st.device_name)
            .unwrap_or_else(|| "Lekis".to_string());
        let platform = platform_name(&s);
        return Ok(s.connect.spatial.snapshot(&name, &platform));
    }

    let port = s.connect.port();
    if port == 0 {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            "connect is not started",
        ));
    }

    // 若本机当前是别的主机的从设备，先退出它。
    let was_member = s
        .connect
        .spatial
        .state
        .lock()
        .map(|g| matches!(*g, GroupRuntime::Member(_)))
        .unwrap_or(false);
    if was_member {
        stop_group(s.clone()).await?;
    }

    let local_name = s
        .connect
        .settings()
        .map(|st| st.device_name)
        .unwrap_or_else(|| "Lekis".to_string());
    let has_center = members.iter().any(|m| m.role == SpatialRole::Center);

    // 保留已有群组 ID、已连上的远端槽位与历史时钟偏移，同时先中止旧的 `clock_sync_loop`，
    // 防止热更新期间后台周期任务用旧配置 `UpdateSpatialMember` 覆盖刚下发的新配置。
    let (was_host, group_id, existing_remote_ids, prev_clock_stats, old_sync_task) = {
        let mut guard = s
            .connect
            .spatial
            .state
            .lock()
            .map_err(|_| LekisError::internal("spatial state poisoned"))?;
        match &mut *guard {
            GroupRuntime::Host(h) => (
                true,
                h.group_id.clone(),
                h.members
                    .iter()
                    .filter(|m| !m.is_local)
                    .map(|m| m.device_id.clone())
                    .collect::<Vec<_>>(),
                h.clock_stats.clone(),
                h.sync_task.take(),
            ),
            _ => (
                false,
                crypto::random_hex(8)?,
                Vec::new(),
                HashMap::new(),
                None,
            ),
        }
    };
    if let Some(task) = old_sync_task {
        task.abort();
    }

    // 先保存每台设备的延迟校准值（下次组队直接记住）。
    for m in &members {
        let key_id = if is_local_id(&s, &m.device_id) {
            LOCAL_DEVICE_ID
        } else {
            &m.device_id
        };
        let _ = s
            .library
            .set_setting(
                &calibration_key(key_id),
                &m.delay_ms.clamp(-500, 500).to_string(),
            )
            .await;
    }

    let new_remote_ids: Vec<String> = members
        .iter()
        .filter(|m| !is_local_id(&s, &m.device_id))
        .map(|m| m.device_id.clone())
        .collect();

    // 准备新的远端槽位 / 更新已有槽位（被移出的旧成员延迟到全部新成员成功后再发 LeaveSpatialGroup）。
    let mut statuses = Vec::with_capacity(members.len());
    let mut host_included = false;
    let mut host_cfg = SpatialChannelConfig::default();
    let mut host_delay_ms = 0i32;

    let mut remote_updates: Vec<(SpatialMemberConfig, String, String, bool)> = Vec::new();
    let devices_by_id: HashMap<String, super::ConnectDevice> = s
        .connect
        .devices()
        .into_iter()
        .map(|d| (d.device_id.clone(), d))
        .collect();

    for m in &members {
        if is_local_id(&s, &m.device_id) {
            host_included = true;
            host_delay_ms = m.delay_ms.clamp(-500, 500);
            host_cfg = SpatialChannelConfig {
                role: m.role.into(),
                x: m.x.clamp(-1.0, 1.0),
                y: m.y.clamp(-1.0, 1.0),
                gain: m.gain.clamp(0.0, 2.0),
                muted: m.muted,
                has_center_in_group: has_center,
            };
            statuses.push(SpatialMemberStatus {
                device_id: LOCAL_DEVICE_ID.to_string(),
                name: local_name.clone(),
                platform: platform_name(&s),
                is_local: true,
                role: m.role,
                x: m.x.clamp(-1.0, 1.0),
                y: m.y.clamp(-1.0, 1.0),
                gain: m.gain.clamp(0.0, 2.0),
                delay_ms: host_delay_ms,
                muted: m.muted,
                connected: true,
                rtt_ms: Some(0),
            });
        } else {
            let (name, platform) = devices_by_id
                .get(&m.device_id)
                .map(|d| (d.name.clone(), d.platform.clone()))
                .unwrap_or_else(|| (m.device_id.clone(), "unknown".to_string()));
            let already_joined = existing_remote_ids.contains(&m.device_id);
            remote_updates.push((m.clone(), name.clone(), platform.clone(), already_joined));
            statuses.push(SpatialMemberStatus {
                device_id: m.device_id.clone(),
                name,
                platform,
                is_local: false,
                role: m.role,
                x: m.x.clamp(-1.0, 1.0),
                y: m.y.clamp(-1.0, 1.0),
                gain: m.gain.clamp(0.0, 2.0),
                delay_ms: m.delay_ms.clamp(-500, 500),
                muted: m.muted,
                connected: already_joined,
                rtt_ms: None,
            });
        }
    }

    // 同步路由器里的主机配置与远端槽位（先保存旧状态，若后续远端握手/推流部分失败则完整回滚）。
    let was_active = s.connect.spatial.tap.active.load(Ordering::Acquire);
    let mut newly_created_tokens: HashMap<String, String> = HashMap::new();
    let (prev_host_included, prev_host_delay_ms, prev_host_extractor) = {
        let mut router = s
            .connect
            .spatial
            .tap
            .router
            .lock()
            .map_err(|_| LekisError::internal("spatial router poisoned"))?;
        let sr = router.last_sample_rate;
        let prev_included = router.host_included;
        let prev_delay = router.host_delay_ms;
        let prev_extractor = std::mem::replace(
            &mut router.host_extractor,
            SpatialChannelExtractor::new(sr, host_cfg),
        );
        router.host_included = host_included;
        router.host_delay_ms = host_delay_ms;

        for (cfg, _, _, _) in &remote_updates {
            let ch_cfg = SpatialChannelConfig {
                role: cfg.role.into(),
                x: cfg.x.clamp(-1.0, 1.0),
                y: cfg.y.clamp(-1.0, 1.0),
                gain: cfg.gain.clamp(0.0, 2.0),
                muted: cfg.muted,
                has_center_in_group: has_center,
            };
            if let Some(slot) = router
                .remotes
                .iter_mut()
                .find(|r| r.device_id == cfg.device_id)
            {
                slot.extractor.set_config(ch_cfg);
            } else {
                let token = crypto::random_hex(16)?;
                let (tx, rx) = mpsc::channel(MEMBER_QUEUE_CAP);
                newly_created_tokens.insert(cfg.device_id.clone(), token.clone());
                router.remotes.push(RemoteStreamSlot {
                    device_id: cfg.device_id.clone(),
                    token,
                    extractor: SpatialChannelExtractor::new(sr, ch_cfg),
                    tx,
                    rx: Some(rx),
                    push_task: None,
                    connected: Arc::new(AtomicBool::new(false)),
                    needs_flush: true,
                    sent_packets: 0,
                    dropped_packets: 0,
                    extract_buf: Vec::with_capacity(2_048),
                    wire_buf: Vec::with_capacity(4_096),
                });
            }
        }
        (prev_included, prev_delay, prev_extractor)
    };

    // 先激活 Tap，确保从设备连上立刻有流可读；并切共享模式兼容独占比特完美。
    s.connect.spatial.tap.set_active(true);
    let _ = s.engine.send(EngineCommand::RefreshOutputMode);

    let (now_title, now_artist) = host_now_playing(&s).await;

    // 逐台远端设备做时钟测距、下发 Join / Update，并采用主控直推模式建流（彻底避开反向建连/Tailscale/防火墙问题）。
    let mut clock_stats = HashMap::new();
    let mut newly_joined_peers: Vec<String> = Vec::new();
    let mut join_err: Option<LekisError> = None;

    for (cfg, _, _, already_joined) in &remote_updates {
        let session = match session_for(&s, &cfg.device_id).await {
            Ok(sess) => sess,
            Err(e) => {
                join_err = Some(e);
                break;
            }
        };

        if let Some(token) = newly_created_tokens.get(&cfg.device_id) {
            let (offset_us, rtt_ms, rtt_us) = match measure_clock_offset(&session).await {
                Ok(stats) => stats,
                Err(e) => {
                    join_err = Some(e);
                    break;
                }
            };
            clock_stats.insert(cfg.device_id.clone(), (offset_us, rtt_ms, rtt_us));

            let sample_rate = s
                .connect
                .spatial
                .tap
                .router
                .lock()
                .map(|r| r.last_sample_rate)
                .unwrap_or(48_000);
            let channels = lekis_playback::SpatialRole::from(cfg.role).output_channels();
            if let Err(e) = session
                .request(Request::JoinSpatialGroup {
                    group_id: group_id.clone(),
                    host_name: local_name.clone(),
                    stream_url: String::new(),
                    stream_token: Some(token.clone()),
                    sample_rate,
                    channels,
                    role: cfg.role,
                    gain: cfg.gain.clamp(0.0, 2.0),
                    delay_ms: cfg.delay_ms.clamp(-500, 500),
                    muted: cfg.muted,
                    initial_clock_offset_us: offset_us,
                    now_playing_title: now_title.clone(),
                    now_playing_artist: now_artist.clone(),
                })
                .await
            {
                join_err = Some(e);
                break;
            }
            newly_joined_peers.push(cfg.device_id.clone());

            // 主控端沿同一条已验证可达的 `(peer_host, peer_port)` 主动推流到从设备的 `PUT /spatial-in/<token>`。
            let Some((peer_host, peer_port)) = s.connect.device_addr(&cfg.device_id) else {
                join_err = Some(LekisError::not_found("spatial peer address not found"));
                break;
            };
            let push_socket = match connect_host_push_stream(&peer_host, peer_port, token).await {
                Ok(sock) => sock,
                Err(e) => {
                    join_err = Some(e);
                    break;
                }
            };
            if let Some((dev_id, rx, connected)) = s.connect.spatial.tap.take_stream_receiver(token)
            {
                connected.store(true, Ordering::Release);
                let weak_s = Arc::downgrade(&s);
                let handle = tokio::spawn(host_push_stream_writer(
                    push_socket,
                    rx,
                    connected,
                    weak_s,
                    dev_id,
                ))
                .abort_handle();
                s.connect.spatial.tap.set_push_task(token, handle);
            }
        } else if *already_joined {
            // 热更新已有成员：绝不因瞬时测距失败回落为 0 破坏时钟同步；
            // 已有稳定历史时钟统计时保留它并省略 `clock_offset_us`（由后台平滑同步任务继续微调）。
            let hot_clock_offset = if let Some(&prev) = prev_clock_stats.get(&cfg.device_id) {
                clock_stats.insert(cfg.device_id.clone(), prev);
                None
            } else if let Ok(stats) = measure_clock_offset(&session).await {
                clock_stats.insert(cfg.device_id.clone(), stats);
                Some(stats.0)
            } else {
                None
            };
            if let Err(e) = session
                .request(Request::UpdateSpatialMember {
                    group_id: group_id.clone(),
                    role: cfg.role,
                    gain: cfg.gain.clamp(0.0, 2.0),
                    delay_ms: cfg.delay_ms.clamp(-500, 500),
                    muted: cfg.muted,
                    clock_offset_us: hot_clock_offset,
                    now_playing_title: now_title.clone(),
                    now_playing_artist: now_artist.clone(),
                })
                .await
            {
                join_err = Some(e);
                break;
            }
        }
    }

    if let Some(err) = join_err {
        // 发生部分失败：通知已加入的新远端退出、中止已启动的推流任务、恢复路由器状态，
        // 若原先未处于空间声场激活态则关闭 Tap 并刷新输出模式，避免宿主机被永久静音；
        // 若原先已有活跃主控编组，恢复其后台时钟同步任务。
        for peer_id in &newly_joined_peers {
            if let Ok(session) = session_for(&s, peer_id).await {
                let _ = session
                    .request(Request::LeaveSpatialGroup {
                        group_id: group_id.clone(),
                    })
                    .await;
            }
        }
        let created_tokens: std::collections::HashSet<&str> =
            newly_created_tokens.values().map(String::as_str).collect();
        if let Ok(mut router) = s.connect.spatial.tap.router.lock() {
            router.remotes.retain_mut(|slot| {
                let is_new = created_tokens.contains(slot.token.as_str());
                if is_new {
                    if let Some(task) = slot.push_task.take() {
                        task.abort();
                    }
                }
                !is_new
            });
            router.host_included = prev_host_included;
            router.host_delay_ms = prev_host_delay_ms;
            router.host_extractor = prev_host_extractor;
        }
        if !was_active {
            s.connect.spatial.tap.set_active(false);
            let _ = s.engine.send(EngineCommand::RefreshOutputMode);
        }
        if was_host {
            if let Ok(mut guard) = s.connect.spatial.state.lock() {
                if let GroupRuntime::Host(h) = &mut *guard {
                    if h.group_id == group_id && h.sync_task.is_none() {
                        h.sync_task = Some(
                            tokio::spawn(clock_sync_loop(Arc::downgrade(&s), group_id.clone()))
                                .abort_handle(),
                        );
                    }
                }
            }
        }
        return Err(err);
    }

    // 全部新成员握手成功后，再通知被移出编组的旧远端设备退出并移除其路由器槽位（中止推流任务）。
    for old_id in &existing_remote_ids {
        if !new_remote_ids.contains(old_id) {
            if let Ok(session) = session_for(&s, old_id).await {
                let _ = session
                    .request(Request::LeaveSpatialGroup {
                        group_id: group_id.clone(),
                    })
                    .await;
            }
        }
    }
    if let Ok(mut router) = s.connect.spatial.tap.router.lock() {
        router.remotes.retain_mut(|slot| {
            let keep = new_remote_ids.contains(&slot.device_id);
            if !keep {
                if let Some(task) = slot.push_task.take() {
                    task.abort();
                }
            }
            keep
        });
    }

    // 启动（或重启）后台周期时钟同步任务。
    let prev_sync = {
        let mut guard = s
            .connect
            .spatial
            .state
            .lock()
            .map_err(|_| LekisError::internal("spatial state poisoned"))?;
        let prev = match &mut *guard {
            GroupRuntime::Host(h) => h.sync_task.take(),
            _ => None,
        };
        let sync_handle =
            tokio::spawn(clock_sync_loop(Arc::downgrade(&s), group_id.clone())).abort_handle();
        *guard = GroupRuntime::Host(HostRuntime {
            group_id,
            preset,
            members: statuses,
            clock_stats,
            sync_task: Some(sync_handle),
        });
        prev
    };
    if let Some(prev) = prev_sync {
        prev.abort();
    }

    s.connect.spatial.emit_state(&s);
    let platform = platform_name(&s);
    Ok(s.connect.spatial.snapshot(&local_name, &platform))
}

/// 后台周期时钟同步任务：每 2.5s 给所有远端成员测一次 RTT + 时钟偏移并热推修正。
async fn clock_sync_loop(weak: std::sync::Weak<Services>, group_id: String) {
    let mut ticker = tokio::time::interval(CLOCK_SYNC_INTERVAL);
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    ticker.tick().await;
    loop {
        ticker.tick().await;
        let Some(s) = weak.upgrade() else { return };
        let remote_members: Vec<SpatialMemberStatus> = {
            let Ok(guard) = s.connect.spatial.state.lock() else {
                return;
            };
            match &*guard {
                GroupRuntime::Host(h) if h.group_id == group_id => {
                    h.members.iter().filter(|m| !m.is_local).cloned().collect()
                }
                _ => return,
            }
        };
        if remote_members.is_empty() {
            continue;
        }
        let (now_title, now_artist) = host_now_playing(&s).await;
        let mut any_changed = false;
        for m in remote_members {
            let Ok(session) = session_for(&s, &m.device_id).await else {
                continue;
            };
            let Ok((measured_offset, rtt_ms, measured_rtt_us)) =
                measure_clock_offset(&session).await
            else {
                continue;
            };
            let smoothed_offset = {
                let Ok(mut guard) = s.connect.spatial.state.lock() else {
                    return;
                };
                match &mut *guard {
                    GroupRuntime::Host(h) if h.group_id == group_id => {
                        let prev = h.clock_stats.get(&m.device_id).copied();
                        let (next_offset, next_base_rtt) = match prev {
                            Some((prev_offset, _, prev_base_rtt)) => {
                                // 若本次探测 RTT 明显劣于历史局域网基线（+20 ms 以上），多半是 Android Wi-Fi 省电
                                // 或非对称排队尖峰，丢弃本次偏移更新，仅缓慢放宽基线防网络切换锁死。
                                if prev_base_rtt > 0 && measured_rtt_us > prev_base_rtt + 20_000 {
                                    (prev_offset, prev_base_rtt.saturating_add(500))
                                } else {
                                    let target = (prev_offset * 7 + measured_offset) / 8;
                                    let delta = (target - prev_offset)
                                        .clamp(-MAX_CLOCK_STEP_US, MAX_CLOCK_STEP_US);
                                    let base_rtt = if prev_base_rtt == 0 {
                                        measured_rtt_us
                                    } else {
                                        prev_base_rtt.min(measured_rtt_us)
                                    };
                                    (prev_offset + delta, base_rtt)
                                }
                            }
                            None => (measured_offset, measured_rtt_us),
                        };
                        h.clock_stats
                            .insert(m.device_id.clone(), (next_offset, rtt_ms, next_base_rtt));
                        any_changed = true;
                        next_offset
                    }
                    _ => return,
                }
            };
            let _ = session
                .request(Request::UpdateSpatialMember {
                    group_id: group_id.clone(),
                    role: m.role,
                    gain: m.gain,
                    delay_ms: m.delay_ms,
                    muted: m.muted,
                    clock_offset_us: Some(smoothed_offset),
                    now_playing_title: now_title.clone(),
                    now_playing_artist: now_artist.clone(),
                })
                .await;
        }
        if any_changed {
            s.connect.spatial.emit_state(&s);
        }
    }
}

/// 停止或退出当前空间声场编组（主控解散 / 成员退出通用）。
pub(crate) async fn stop_group(s: Arc<Services>) -> Result<()> {
    let taken = {
        let mut guard = s
            .connect
            .spatial
            .state
            .lock()
            .map_err(|_| LekisError::internal("spatial state poisoned"))?;
        std::mem::replace(&mut *guard, GroupRuntime::Inactive)
    };

    match taken {
        GroupRuntime::Inactive => {}
        GroupRuntime::Host(host) => {
            if let Some(task) = host.sync_task {
                task.abort();
            }
            s.connect.spatial.tap.clear_router();
            for m in host.members.into_iter().filter(|m| !m.is_local) {
                if let Ok(session) = session_for(&s, &m.device_id).await {
                    let _ = session
                        .request(Request::LeaveSpatialGroup {
                            group_id: host.group_id.clone(),
                        })
                        .await;
                }
            }
            let _ = s.engine.send(EngineCommand::RefreshOutputMode);
        }
        GroupRuntime::Member(slave) => {
            s.connect
                .spatial
                .member_active
                .store(false, Ordering::Release);
            let _ = slave.inbound_stop.send(true);
            if let Ok(mut map) = s.connect.spatial.pending_inbound.lock() {
                map.clear();
            }
            if let Some(task) = slave.reader_task {
                task.abort();
            }
            if let Ok(mut sink) = slave.sink.lock() {
                sink.stop();
            }
        }
    }

    s.connect.spatial.emit_state(&s);
    Ok(())
}

/// 播放单台设备的辨位提示音（点击画布节点或列表按钮时调用）。
pub(crate) async fn locate_device(s: Arc<Services>, device_id: String) -> Result<()> {
    if is_local_id(&s, &device_id) {
        play_local_oneshot_tone(SpatialLocateKind::Chime, None);
        return Ok(());
    }
    let session = session_for(&s, &device_id).await?;
    session
        .request(Request::SpatialLocateTone {
            kind: SpatialLocateKind::Chime,
            play_at_master_us: None,
        })
        .await
        .map(|_| ())
}

/// 让当前声场内的全部设备在同一主控时间戳同时发出清脆校准节拍音。
pub(crate) async fn trigger_sync_click(s: Arc<Services>) -> Result<()> {
    let members: Vec<SpatialMemberStatus> = {
        let guard = s
            .connect
            .spatial
            .state
            .lock()
            .map_err(|_| LekisError::internal("spatial state poisoned"))?;
        match &*guard {
            GroupRuntime::Host(h) => h.members.clone(),
            _ => return Err(LekisError::invalid("spatial group is not active as host")),
        }
    };
    let play_at = monotonic_us().saturating_add(SYNC_CLICK_LEAD_US);
    for m in members {
        if m.is_local {
            let local_target = play_at.saturating_add(i64::from(m.delay_ms) * 1_000);
            play_local_oneshot_tone(SpatialLocateKind::SyncClick, Some(local_target));
        } else if let Ok(session) = session_for(&s, &m.device_id).await {
            let _ = session
                .request(Request::SpatialLocateTone {
                    kind: SpatialLocateKind::SyncClick,
                    play_at_master_us: Some(play_at),
                })
                .await;
        }
    }
    Ok(())
}

/// 在本机后台播放一次短提示音（不干扰主播放会话）。
fn play_local_oneshot_tone(kind: SpatialLocateKind, play_at_local_us: Option<i64>) {
    std::thread::Builder::new()
        .name("lekis-spatial-tone".to_string())
        .spawn(move || {
            let rate = 48_000;
            let samples = match kind {
                SpatialLocateKind::Chime => synthesize_locate_chime(rate, 2),
                SpatialLocateKind::SyncClick => synthesize_sync_click(rate, 2),
            };
            if let Ok(mut sink) = SyncAudioSink::start(rate, 0, 0, 1.0, false) {
                sink.play_tone(samples, rate, 2, play_at_local_us);
                let wait_ms = match play_at_local_us {
                    Some(t) => ((t - monotonic_us()).max(0) / 1_000) as u64 + 280,
                    None => 420,
                };
                std::thread::sleep(Duration::from_millis(wait_ms.min(2_000)));
                sink.stop();
            }
        })
        .ok();
}

/// 读取已持久化的设备校准偏移（毫秒）。
pub(crate) async fn saved_calibration_ms(s: &Services, device_id: &str) -> i32 {
    let key_id = if is_local_id(s, device_id) {
        LOCAL_DEVICE_ID
    } else {
        device_id
    };
    s.library
        .get_setting(&calibration_key(key_id))
        .await
        .ok()
        .flatten()
        .and_then(|v| v.trim().parse::<i32>().ok())
        .unwrap_or(0)
        .clamp(-500, 500)
}

// ---------------------------------------------------------------------------
// 从设备侧请求处理（由 server.rs 派发）
// ---------------------------------------------------------------------------

pub(crate) fn handle_clock_ping(client_tx_us: i64) -> Reply {
    let rx = monotonic_us();
    let tx = monotonic_us();
    Reply::ClockPong {
        client_tx_us,
        server_rx_us: rx,
        server_tx_us: tx,
    }
}

#[allow(clippy::too_many_arguments)]
pub(crate) async fn handle_join(
    s: Arc<Services>,
    group_id: String,
    host_name: String,
    stream_url: String,
    stream_token: Option<String>,
    sample_rate: u32,
    role: SpatialRole,
    gain: f32,
    delay_ms: i32,
    muted: bool,
    initial_clock_offset_us: i64,
    now_playing_title: Option<String>,
    now_playing_artist: Option<String>,
) -> Result<Reply> {
    // 无论当前是否正在播放或缓冲，一律先暂停本地播放引擎避免双轨混音。
    let _ = s.engine.send(EngineCommand::Pause);

    // 停掉旧编组（无论是旧 Host 还是旧 Member）。
    stop_group(s.clone()).await?;

    let sink = SyncAudioSink::start(sample_rate, initial_clock_offset_us, delay_ms, gain, muted)?;
    let sink = Arc::new(Mutex::new(sink));
    let (inbound_stop_tx, inbound_stop_rx) = tokio::sync::watch::channel(false);

    let reader_task = if let Some(token) = stream_token {
        // 新版主推模式：登记入站令牌与停止信号，等待主控端立刻 `PUT /spatial-in/<token>` 推流。
        if let Ok(mut map) = s.connect.spatial.pending_inbound.lock() {
            map.insert(token, (group_id.clone(), sink.clone(), inbound_stop_rx));
        }
        None
    } else if !stream_url.is_empty() {
        // 兼容旧版拉流模式。
        Some(
            tokio::spawn(slave_stream_reader(
                Arc::downgrade(&s),
                group_id.clone(),
                stream_url,
                sink.clone(),
            ))
            .abort_handle(),
        )
    } else {
        return Err(LekisError::invalid("missing spatial stream token or url"));
    };

    {
        let mut guard = s
            .connect
            .spatial
            .state
            .lock()
            .map_err(|_| LekisError::internal("spatial state poisoned"))?;
        *guard = GroupRuntime::Member(SlaveRuntime {
            group_id,
            host_name,
            role,
            gain: gain.clamp(0.0, 2.0),
            delay_ms: delay_ms.clamp(-500, 500),
            muted,
            now_playing_title,
            now_playing_artist,
            sink,
            reader_task,
            inbound_stop: inbound_stop_tx,
        });
    }
    s.connect
        .spatial
        .member_active
        .store(true, Ordering::Release);
    s.connect.spatial.emit_state(&s);
    Ok(Reply::Ok)
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn handle_update(
    s: &Services,
    group_id: &str,
    role: SpatialRole,
    gain: f32,
    delay_ms: i32,
    muted: bool,
    clock_offset_us: Option<i64>,
    now_playing_title: Option<String>,
    now_playing_artist: Option<String>,
) -> Result<Reply> {
    let mut role_changed = false;
    {
        let mut guard = s
            .connect
            .spatial
            .state
            .lock()
            .map_err(|_| LekisError::internal("spatial state poisoned"))?;
        let GroupRuntime::Member(slave) = &mut *guard else {
            return Err(LekisError::not_found("not a spatial group member"));
        };
        if slave.group_id != group_id {
            return Err(LekisError::not_found("spatial group mismatch"));
        }
        if slave.role != role
            || (slave.gain - gain).abs() > 0.001
            || slave.delay_ms != delay_ms
            || slave.muted != muted
            || slave.now_playing_title != now_playing_title
            || slave.now_playing_artist != now_playing_artist
        {
            role_changed = true;
        }
        slave.role = role;
        slave.gain = gain.clamp(0.0, 2.0);
        slave.delay_ms = delay_ms.clamp(-500, 500);
        slave.muted = muted;
        slave.now_playing_title = now_playing_title;
        slave.now_playing_artist = now_playing_artist;
        if let Ok(sink) = slave.sink.lock() {
            sink.set_gain_and_mute(slave.gain, slave.muted);
            sink.set_calibration_ms(slave.delay_ms);
            if let Some(offset) = clock_offset_us {
                sink.set_clock_offset_us(offset);
            }
        };
    }
    if role_changed {
        s.connect.spatial.emit_state(s);
    }
    Ok(Reply::Ok)
}

pub(crate) async fn handle_leave(s: Arc<Services>, group_id: &str) -> Result<Reply> {
    let matches_group = s
        .connect
        .spatial
        .state
        .lock()
        .map(|g| matches!(&*g, GroupRuntime::Member(m) if m.group_id == group_id))
        .unwrap_or(false);
    if matches_group {
        stop_group(s).await?;
    }
    Ok(Reply::Ok)
}

pub(crate) fn handle_locate_tone(
    s: &Services,
    kind: SpatialLocateKind,
    play_at_master_us: Option<i64>,
) -> Result<Reply> {
    let rate = 48_000;
    let samples = match kind {
        SpatialLocateKind::Chime => synthesize_locate_chime(rate, 2),
        SpatialLocateKind::SyncClick => synthesize_sync_click(rate, 2),
    };
    let in_member_sink = s.connect.spatial.state.lock().ok().and_then(|g| match &*g {
        GroupRuntime::Member(m) => Some(m.sink.clone()),
        _ => None,
    });
    if let Some(sink) = in_member_sink {
        if let Ok(sink) = sink.lock() {
            sink.play_tone(samples, rate, 2, play_at_master_us);
            return Ok(Reply::Ok);
        }
    }
    play_local_oneshot_tone(kind, None);
    Ok(Reply::Ok)
}

/// 从设备的实时 PCM 流读取任务：连接主控 `/spatial/<token>` 并持续推给 [`SyncAudioSink`]。
async fn slave_stream_reader(
    weak: std::sync::Weak<Services>,
    group_id: String,
    stream_url: String,
    sink: Arc<Mutex<SyncAudioSink>>,
) {
    let Ok(parsed) = url::Url::parse(&stream_url) else {
        tracing::warn!(target: "connect::spatial", %stream_url, "invalid spatial stream url");
        return;
    };
    let Some(host) = parsed.host_str() else {
        return;
    };
    let port = parsed.port_or_known_default().unwrap_or(80);
    let path = parsed.path();
    let addr = format!("{host}:{port}");

    let mut socket = match tokio::time::timeout(Duration::from_secs(5), TcpStream::connect(&addr))
        .await
    {
        Ok(Ok(sock)) => sock,
        Ok(Err(e)) => {
            tracing::warn!(target: "connect::spatial", %addr, error = %e, "connect spatial stream failed");
            cleanup_disconnected_slave(&weak, &group_id);
            return;
        }
        Err(_) => {
            tracing::warn!(target: "connect::spatial", %addr, "connect spatial stream timed out");
            cleanup_disconnected_slave(&weak, &group_id);
            return;
        }
    };
    let _ = socket.set_nodelay(true);
    let req = format!("GET {path} HTTP/1.1\r\nHost: {host}:{port}\r\nConnection: close\r\n\r\n");
    if socket.write_all(req.as_bytes()).await.is_err() {
        cleanup_disconnected_slave(&weak, &group_id);
        return;
    }

    // 读完 HTTP 响应头（直到 `\r\n\r\n`）。
    let mut head_buf = Vec::with_capacity(256);
    let mut byte = [0u8; 1];
    loop {
        match socket.read_exact(&mut byte).await {
            Ok(_) => {
                head_buf.push(byte[0]);
                if head_buf.ends_with(b"\r\n\r\n") {
                    break;
                }
                if head_buf.len() > 4_096 {
                    cleanup_disconnected_slave(&weak, &group_id);
                    return;
                }
            }
            Err(_) => {
                cleanup_disconnected_slave(&weak, &group_id);
                return;
            }
        }
    }
    let head_str = String::from_utf8_lossy(&head_buf);
    if !head_str.starts_with("HTTP/1.1 200") {
        tracing::warn!(target: "connect::spatial", status = %head_str.lines().next().unwrap_or(""), "spatial stream rejected");
        cleanup_disconnected_slave(&weak, &group_id);
        return;
    }

    let mut pcm_buf = Vec::with_capacity(4_096);
    let mut f32_buf = Vec::with_capacity(2_048);
    loop {
        match read_packet(&mut socket, &mut pcm_buf, &mut f32_buf).await {
            Ok(Some(frame)) => {
                if let Ok(sink) = sink.lock() {
                    sink.push_frame(frame);
                }
            }
            Ok(None) => break,
            Err(e) => {
                tracing::debug!(target: "connect::spatial", error = %e, "spatial stream read ended");
                break;
            }
        }
    }
    cleanup_disconnected_slave(&weak, &group_id);
}

fn cleanup_disconnected_slave(weak: &std::sync::Weak<Services>, group_id: &str) {
    let Some(s) = weak.upgrade() else { return };
    let taken = s.connect.spatial.state.lock().ok().and_then(|mut guard| {
        if matches!(&*guard, GroupRuntime::Member(m) if m.group_id == group_id) {
            Some(std::mem::replace(&mut *guard, GroupRuntime::Inactive))
        } else {
            None
        }
    });
    if let Some(GroupRuntime::Member(slave)) = taken {
        s.connect
            .spatial
            .member_active
            .store(false, Ordering::Release);
        let _ = slave.inbound_stop.send(true);
        if let Ok(mut map) = s.connect.spatial.pending_inbound.lock() {
            map.clear();
        }
        if let Some(task) = slave.reader_task {
            task.abort();
        }
        if let Ok(mut sink) = slave.sink.lock() {
            sink.stop();
        }
        s.connect.spatial.emit_state(&s);
    }
}

/// 读取主控端当前播放曲目标题与艺人（供从设备界面展示同步状态）。
async fn host_now_playing(s: &Services) -> (Option<String>, Option<String>) {
    let Some(track_id) = s.engine.snapshot().track_id else {
        return (None, None);
    };
    let track = super::media::remote_track(s, track_id).await;
    let title = (!track.title.trim().is_empty()).then_some(track.title);
    let artist = (!track.artist.trim().is_empty()).then_some(track.artist);
    (title, artist)
}

/// 主控端主动连接从设备的 `PUT /spatial-in/<token>` 推流通道并等待 `200 OK`。
async fn connect_host_push_stream(host: &str, port: u16, token: &str) -> Result<TcpStream> {
    let addr = if host.contains(':') && !host.starts_with('[') {
        format!("[{host}]:{port}")
    } else {
        format!("{host}:{port}")
    };
    let mut socket = tokio::time::timeout(Duration::from_secs(5), TcpStream::connect(&addr))
        .await
        .map_err(|_| LekisError::new(ErrorCode::Network, "spatial stream connect timed out"))?
        .map_err(|e| LekisError::new(ErrorCode::Network, format!("spatial stream connect: {e}")))?;
    let _ = socket.set_nodelay(true);
    let head =
        format!("PUT /spatial-in/{token} HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n\r\n");
    socket.write_all(head.as_bytes()).await?;
    socket.flush().await?;

    // 等从设备回 `HTTP/1.1 200 OK\r\n\r\n` 后再发二进制 PCM 包。
    let mut resp = Vec::with_capacity(128);
    let mut byte = [0u8; 1];
    tokio::time::timeout(Duration::from_secs(5), async {
        loop {
            socket.read_exact(&mut byte).await?;
            resp.push(byte[0]);
            if resp.ends_with(b"\r\n\r\n") || resp.len() > 2_048 {
                break;
            }
        }
        Ok::<(), std::io::Error>(())
    })
    .await
    .map_err(|_| LekisError::new(ErrorCode::Network, "spatial stream handshake timed out"))??;

    let resp_str = String::from_utf8_lossy(&resp);
    if !resp_str.starts_with("HTTP/1.1 200") {
        return Err(LekisError::new(
            ErrorCode::Network,
            format!(
                "spatial peer rejected stream: {}",
                resp_str.lines().next().unwrap_or("")
            ),
        ));
    }
    Ok(socket)
}

/// 主控端后台推流协程：把 `SpatialAudioTap` 分出来的 PCM 帧写进从设备套接字。
async fn host_push_stream_writer(
    mut socket: TcpStream,
    mut rx: mpsc::Receiver<Bytes>,
    connected: Arc<AtomicBool>,
    weak: std::sync::Weak<Services>,
    device_id: String,
) {
    tracing::info!(target: "connect::spatial", %device_id, "host push spatial stream connected");
    while let Some(packet) = rx.recv().await {
        if socket.write_all(&packet).await.is_err() {
            break;
        }
    }
    connected.store(false, Ordering::Release);
    if let Some(s) = weak.upgrade() {
        s.connect.spatial.emit_state(&s);
    }
    tracing::info!(target: "connect::spatial", %device_id, "host push spatial stream closed");
}

/// 从设备端处理主控推过来的 `PUT /spatial-in/<token>` 实时 PCM 流。
pub(crate) async fn accept_inbound_stream(
    mut stream: TcpStream,
    token: &str,
    extra: Vec<u8>,
    s: Arc<Services>,
) {
    let entry = s
        .connect
        .spatial
        .pending_inbound
        .lock()
        .ok()
        .and_then(|mut map| map.remove(token));
    let Some((group_id, sink, mut stop_rx)) = entry else {
        let _ = stream
            .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            .await;
        return;
    };
    if *stop_rx.borrow() {
        let _ = stream
            .write_all(b"HTTP/1.1 410 Gone\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            .await;
        return;
    }
    let _ = stream.set_nodelay(true);
    let ok_head =
        "HTTP/1.1 200 OK\r\nContent-Type: application/x-lekis-pcm\r\nConnection: close\r\n\r\n";
    let write_ok = tokio::time::timeout(Duration::from_secs(5), async {
        stream.write_all(ok_head.as_bytes()).await?;
        stream.flush().await
    })
    .await;
    if !matches!(write_ok, Ok(Ok(()))) {
        cleanup_disconnected_slave(&Arc::downgrade(&s), &group_id);
        return;
    }
    tracing::info!(target: "connect::spatial", %group_id, "accepted inbound spatial pcm stream");

    let mut chained = std::io::Cursor::new(extra).chain(stream);
    let mut pcm_buf = Vec::with_capacity(4_096);
    let mut f32_buf = Vec::with_capacity(2_048);
    loop {
        if *stop_rx.borrow() {
            tracing::debug!(target: "connect::spatial", %group_id, "inbound spatial stream stopped");
            break;
        }
        tokio::select! {
            biased;
            _ = stop_rx.changed() => {
                tracing::debug!(target: "connect::spatial", %group_id, "inbound spatial stream cancelled by stop_group");
                break;
            }
            pkt = read_packet(&mut chained, &mut pcm_buf, &mut f32_buf) => {
                match pkt {
                    Ok(Some(frame)) => {
                        if let Ok(sink) = sink.lock() {
                            sink.push_frame(frame);
                        }
                    }
                    Ok(None) => break,
                    Err(e) => {
                        tracing::debug!(target: "connect::spatial", error = %e, "inbound spatial stream ended");
                        break;
                    }
                }
            }
        }
    }
    cleanup_disconnected_slave(&Arc::downgrade(&s), &group_id);
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn binary_pcm_packet_roundtrips_cleanly() {
        let mut wire_pcm = Vec::new();
        encode_s16le(&[0.5, -0.5, 0.25, -0.25], &mut wire_pcm);
        let pkt = encode_packet(FLAG_FLUSH, 42, 1_234_567, 48_000, 2, &wire_pcm);

        let mut cursor = &pkt[..];
        let mut pcm_buf = Vec::new();
        let mut f32_buf = Vec::new();
        let frame = read_packet(&mut cursor, &mut pcm_buf, &mut f32_buf)
            .await
            .unwrap()
            .unwrap();
        assert_eq!(frame.seq, 42);
        assert_eq!(frame.play_at_master_us, 1_234_567);
        assert_eq!(frame.sample_rate, 48_000);
        assert_eq!(frame.channels, 2);
        assert!(frame.flush);
        assert!(!frame.paused);
        assert_eq!(frame.samples.len(), 4);
        assert!((frame.samples[0] - 0.5).abs() < 0.001);
        assert!((frame.samples[1] - (-0.5)).abs() < 0.001);
    }

    #[test]
    fn host_audio_tap_splits_left_and_right_channels() {
        let tap = SpatialAudioTap::new();
        let (tx_r, mut rx_r) = mpsc::channel(8);
        {
            let mut router = tap.router.lock().unwrap();
            router.host_included = true;
            router.host_extractor = SpatialChannelExtractor::new(
                48_000,
                SpatialChannelConfig {
                    role: lekis_playback::SpatialRole::Left,
                    ..Default::default()
                },
            );
            router.remotes.push(RemoteStreamSlot {
                device_id: "remote-r".into(),
                token: "tok".into(),
                extractor: SpatialChannelExtractor::new(
                    48_000,
                    SpatialChannelConfig {
                        role: lekis_playback::SpatialRole::Right,
                        ..Default::default()
                    },
                ),
                tx: tx_r,
                rx: None,
                push_task: None,
                connected: Arc::new(AtomicBool::new(true)),
                needs_flush: true,
                sent_packets: 0,
                dropped_packets: 0,
                extract_buf: Vec::new(),
                wire_buf: Vec::new(),
            });
        }
        tap.set_active(true);

        // 480 帧立体声：左声道 0.6，右声道 -0.3。
        let mut samples = Vec::with_capacity(480 * 2);
        for _ in 0..480 {
            samples.push(0.6);
            samples.push(-0.3);
        }
        tap.on_pcm(&mut samples, 48_000, 2, 4_800);

        // 主机本地样本应全部被替换为左声道 0.6（镜像到双声道输出）。
        assert!((samples[0] - 0.6).abs() < 0.001);
        assert!((samples[1] - 0.6).abs() < 0.001);

        // 远端应收到一包单声道 -0.3 的帧。
        let pkt = rx_r.try_recv().expect("remote packet expected");
        assert!(pkt.len() > PACKET_HEADER_LEN);
        let payload = &pkt[PACKET_HEADER_LEN..];
        let mut decoded = Vec::new();
        decode_s16le(payload, &mut decoded);
        assert_eq!(decoded.len(), 480);
        assert!((decoded[0] - (-0.3)).abs() < 0.002);
    }
}
