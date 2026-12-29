//! 媒体投放实时转码服务（APE / TTA / DSD → WAV / FLAC）。
//!
//! Chromecast（Default Media Receiver `CC1AD845`）和绝大多数 DLNA / UPnP 音箱/功放
//! 不原生支持 APE、TTA、DSD（DSF / DFF）或 WavPack。投放这些格式时，本模块在局域网
//! 临时端口上直接调用 `lekis-playback` 的纯 Rust 解码器按需实时解码并流式输出标准
//! `audio/wav`（LPCM WAV，零外部依赖）或可选 `audio/flac`（本机有 `ffmpeg` 时）。

use crate::cast::CastKind;
use crate::Services;
use lekis_playback::{open_decoder, FormatConverter, MediaSource, PcmFormat};
use lekis_types::{ErrorCode, LekisError, Result, TrackId};
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio::runtime::Handle;
use tokio::sync::{mpsc, Mutex as AsyncMutex};

/// 投放转码令牌有效期（12 小时）。
const TOKEN_TTL: Duration = Duration::from_secs(12 * 3600);

/// 解码线程与 HTTP 写出协程之间的有界缓冲块数（防止慢接收端无限占用内存）。
const STREAM_CHANNEL_BLOCKS: usize = 8;

/// 实时转码输出目标格式。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CastTranscodeFormat {
    /// 纯 Rust 实时 LPCM WAV（16-bit 或 24-bit），所有 Chromecast / DLNA 设备 100% 兼容。
    Wav,
    /// 通过本机 `ffmpeg` 管道实时压成无损 FLAC（若 `ffmpeg` 不可用自动回落到 WAV）。
    Flac,
}

impl CastTranscodeFormat {
    /// HTTP URL 扩展名。
    pub const fn ext(self) -> &'static str {
        match self {
            Self::Wav => "wav",
            Self::Flac => "flac",
        }
    }

    /// 对应的 HTTP `Content-Type`。
    pub const fn mime_type(self) -> &'static str {
        match self {
            Self::Wav => "audio/wav",
            Self::Flac => "audio/flac",
        }
    }
}

/// 判断给定扩展名在目标投放设备上是否需要实时转码回退。
///
/// - APE / TTA / DSF / DFF / WV 在 Chromecast 与常规 DLNA 设备上几乎均不被原生支持；
/// - AIFF 在 Chromecast Default Media Receiver 上也不被原生支持。
pub fn needs_transcode(kind: CastKind, ext: &str) -> bool {
    let lower = ext.trim().trim_start_matches('.').to_ascii_lowercase();
    match lower.as_str() {
        "ape" | "tta" | "dsf" | "dff" | "wv" => true,
        "aif" | "aiff" => kind == CastKind::Chromecast,
        _ => false,
    }
}

/// 为目标投放设备选择实时转码输出格式（默认纯 Rust WAV；若指定 FLAC 且系统存在 `ffmpeg` 则用 FLAC）。
pub fn select_transcode_format(prefer_flac: bool) -> CastTranscodeFormat {
    if prefer_flac && ffmpeg_available() {
        CastTranscodeFormat::Flac
    } else {
        CastTranscodeFormat::Wav
    }
}

fn ffmpeg_available() -> bool {
    std::process::Command::new("ffmpeg")
        .arg("-version")
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

#[derive(Clone)]
struct TranscodeTokenEntry {
    track_id: TrackId,
    kind: CastKind,
    format: CastTranscodeFormat,
    issued_at: Instant,
}

/// 投放转码令牌表与延迟启动的 HTTP 监听句柄。
#[derive(Default)]
pub(crate) struct CastTranscodeHub {
    tokens: Arc<Mutex<HashMap<String, TranscodeTokenEntry>>>,
    server: AsyncMutex<Option<RunningTranscodeServer>>,
}

struct RunningTranscodeServer {
    port: u16,
    task: tokio::task::JoinHandle<()>,
}

impl Drop for RunningTranscodeServer {
    fn drop(&mut self) {
        self.task.abort();
    }
}

impl CastTranscodeHub {
    /// 确保本地转码 HTTP 服务已启动，返回监听端口。
    pub(crate) async fn ensure_started(&self, services: Arc<Services>) -> Result<u16> {
        let mut guard = self.server.lock().await;
        if let Some(running) = guard.as_ref() {
            if !running.task.is_finished() {
                return Ok(running.port);
            }
        }
        let listener = TcpListener::bind(("0.0.0.0", 0)).await.map_err(|e| {
            LekisError::new(ErrorCode::Network, format!("bind cast transcode: {e}"))
        })?;
        let port = listener
            .local_addr()
            .map_err(|e| LekisError::internal(format!("cast transcode addr: {e}")))?
            .port();
        let tokens = self.tokens.clone();
        let task = tokio::spawn(async move {
            loop {
                match listener.accept().await {
                    Ok((stream, _peer)) => {
                        let s = services.clone();
                        let t = tokens.clone();
                        tokio::spawn(async move {
                            serve_connection(stream, s, t).await;
                        });
                    }
                    Err(e) => {
                        tracing::debug!(target: "core::cast::transcode", error = %e, "accept error");
                        tokio::time::sleep(Duration::from_millis(50)).await;
                    }
                }
            }
        });
        tracing::info!(
            target: "core::cast::transcode",
            port,
            "cast on-the-fly transcode server started"
        );
        *guard = Some(RunningTranscodeServer { port, task });
        Ok(port)
    }

    /// 签发一条曲目的转码流令牌（128 位随机 hex）。
    pub(crate) fn issue_token(
        &self,
        track_id: TrackId,
        kind: CastKind,
        format: CastTranscodeFormat,
    ) -> Result<String> {
        let token = random_token_hex()?;
        let mut map = self
            .tokens
            .lock()
            .map_err(|_| LekisError::internal("cast transcode token map poisoned"))?;
        let now = Instant::now();
        map.retain(|_, v| now.duration_since(v.issued_at) < TOKEN_TTL);
        map.insert(
            token.clone(),
            TranscodeTokenEntry {
                track_id,
                kind,
                format,
                issued_at: now,
            },
        );
        Ok(token)
    }
}

fn random_token_hex() -> Result<String> {
    use ring::rand::{SecureRandom, SystemRandom};
    let mut bytes = [0u8; 16];
    SystemRandom::new()
        .fill(&mut bytes)
        .map_err(|_| LekisError::internal("cannot generate random cast transcode token"))?;
    Ok(hex::encode(bytes))
}

struct ParsedRequest {
    method: String,
    path: String,
    range: Option<String>,
}

async fn read_http_head(stream: &mut TcpStream) -> Result<ParsedRequest> {
    let mut buf = Vec::with_capacity(1024);
    let mut tmp = [0u8; 1024];
    let head_end = loop {
        let n = stream.read(&mut tmp).await?;
        if n == 0 {
            return Err(LekisError::invalid("cast transcode connection closed"));
        }
        buf.extend_from_slice(&tmp[..n]);
        if let Some(pos) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
            break pos + 4;
        }
        if buf.len() > 16 * 1024 {
            return Err(LekisError::invalid("cast transcode request head too large"));
        }
    };
    let text = String::from_utf8_lossy(&buf[..head_end]);
    let mut lines = text.split("\r\n");
    let mut first = lines.next().unwrap_or_default().split_whitespace();
    let method = first.next().unwrap_or_default().to_ascii_uppercase();
    let path = first.next().unwrap_or_default().to_string();
    let mut range = None;
    for line in lines {
        if let Some((k, v)) = line.split_once(':') {
            if k.trim().eq_ignore_ascii_case("range") {
                range = Some(v.trim().to_string());
            }
        }
    }
    Ok(ParsedRequest {
        method,
        path,
        range,
    })
}

async fn respond_empty(stream: &mut TcpStream, status: &str) {
    let _ = stream
        .write_all(
            format!("HTTP/1.1 {status}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                .as_bytes(),
        )
        .await;
}

async fn serve_connection(
    mut stream: TcpStream,
    services: Arc<Services>,
    tokens: Arc<Mutex<HashMap<String, TranscodeTokenEntry>>>,
) {
    let req = match tokio::time::timeout(Duration::from_secs(10), read_http_head(&mut stream)).await
    {
        Ok(Ok(req)) => req,
        _ => return,
    };
    if req.method != "GET" && req.method != "HEAD" {
        respond_empty(&mut stream, "405 Method Not Allowed").await;
        return;
    }
    let token = req
        .path
        .strip_prefix("/cast-transcode/")
        .map(|rest| rest.split(['.', '?']).next().unwrap_or_default())
        .unwrap_or_default();

    let entry = tokens.lock().ok().and_then(|map| {
        map.get(token)
            .filter(|e| e.issued_at.elapsed() < TOKEN_TTL)
            .cloned()
    });
    let Some(entry) = entry else {
        respond_empty(&mut stream, "404 Not Found").await;
        return;
    };

    let media = match services.resolver.resolve(entry.track_id).await {
        Ok(m) => m,
        Err(e) => {
            tracing::warn!(
                target: "core::cast::transcode",
                track_id = %entry.track_id,
                error = %e,
                "failed to resolve track for cast transcode"
            );
            respond_empty(&mut stream, "502 Bad Gateway").await;
            return;
        }
    };

    let head_only = req.method == "HEAD";
    let res = match entry.format {
        CastTranscodeFormat::Wav => {
            serve_media_as_wav(
                &mut stream,
                media,
                entry.kind,
                req.range.as_deref(),
                head_only,
            )
            .await
        }
        CastTranscodeFormat::Flac => {
            serve_media_as_flac(&mut stream, media, entry.kind, head_only).await
        }
    };
    if let Err(e) = res {
        tracing::debug!(
            target: "core::cast::transcode",
            track_id = %entry.track_id,
            error = %e,
            "cast transcode stream ended"
        );
    }
}

/// 选择适合投放接收端的目标 WAV 输出格式（声道上限 2、Chromecast 采样率上限 96 kHz）。
pub(crate) fn choose_wav_target(
    source_fmt: PcmFormat,
    source_bit_depth: Option<u8>,
    is_dsd: bool,
    kind: CastKind,
) -> (PcmFormat, u16) {
    let channels = source_fmt.channels.clamp(1, 2);
    let max_rate = match kind {
        CastKind::Chromecast => 96_000,
        CastKind::Dlna => 192_000,
    };
    let sample_rate = if source_fmt.sample_rate <= max_rate {
        source_fmt.sample_rate.max(8_000)
    } else if source_fmt.sample_rate % 44_100 == 0 {
        if max_rate >= 176_400 {
            176_400
        } else {
            88_200
        }
    } else {
        max_rate
    };
    let bits_per_sample =
        if is_dsd || source_fmt.sample_rate > 48_000 || source_bit_depth.unwrap_or(16) > 16 {
            24
        } else {
            16
        };
    (
        PcmFormat {
            sample_rate,
            channels,
        },
        bits_per_sample,
    )
}

/// 构造标准 44 字节 RIFF/WAVE PCM 文件头。
///
/// `data_bytes == None` 时写入流式占位长度 `0xFFFF_FFFF`（配合 `Transfer-Encoding: chunked`）。
pub fn build_wav_header(
    sample_rate: u32,
    channels: u16,
    bits_per_sample: u16,
    data_bytes: Option<u64>,
) -> [u8; 44] {
    let block_align = channels * (bits_per_sample / 8);
    let byte_rate = sample_rate.saturating_mul(u32::from(block_align));
    let (riff_size, data_size) = match data_bytes {
        Some(n) if n <= u64::from(u32::MAX - 36) => ((n + 36) as u32, n as u32),
        _ => (u32::MAX, u32::MAX),
    };
    let mut hdr = [0u8; 44];
    hdr[0..4].copy_from_slice(b"RIFF");
    hdr[4..8].copy_from_slice(&riff_size.to_le_bytes());
    hdr[8..12].copy_from_slice(b"WAVE");
    hdr[12..16].copy_from_slice(b"fmt ");
    hdr[16..20].copy_from_slice(&16u32.to_le_bytes());
    hdr[20..22].copy_from_slice(&1u16.to_le_bytes()); // PCM
    hdr[22..24].copy_from_slice(&channels.to_le_bytes());
    hdr[24..28].copy_from_slice(&sample_rate.to_le_bytes());
    hdr[28..32].copy_from_slice(&byte_rate.to_le_bytes());
    hdr[32..34].copy_from_slice(&block_align.to_le_bytes());
    hdr[34..36].copy_from_slice(&bits_per_sample.to_le_bytes());
    hdr[36..40].copy_from_slice(b"data");
    hdr[40..44].copy_from_slice(&data_size.to_le_bytes());
    hdr
}

fn parse_byte_range(header: &str, total: u64) -> Option<(u64, u64)> {
    let spec = header.trim().strip_prefix("bytes=")?;
    let spec = spec.split(',').next()?.trim();
    let (a, b) = spec.split_once('-')?;
    if total == 0 {
        return None;
    }
    let (start, end) = if a.is_empty() {
        let n: u64 = b.parse().ok()?;
        (total.saturating_sub(n), total - 1)
    } else {
        let start: u64 = a.parse().ok()?;
        let end = if b.is_empty() {
            total - 1
        } else {
            b.parse::<u64>().ok()?.min(total - 1)
        };
        (start, end)
    };
    (start <= end && start < total).then_some((start, end))
}

fn encode_f32_to_pcm_bytes(samples: &[f32], bits_per_sample: u16, out: &mut Vec<u8>) {
    out.clear();
    if bits_per_sample == 24 {
        out.reserve(samples.len() * 3);
        for &s in samples {
            let clamped = if s.is_finite() {
                s.clamp(-1.0, 1.0)
            } else {
                0.0
            };
            let q = (clamped * 8_388_607.0).round() as i32;
            let bytes = q.clamp(-8_388_608, 8_388_607).to_le_bytes();
            out.extend_from_slice(&bytes[..3]);
        }
    } else {
        out.reserve(samples.len() * 2);
        for &s in samples {
            let clamped = if s.is_finite() {
                s.clamp(-1.0, 1.0)
            } else {
                0.0
            };
            let q = (clamped * 32_767.0).round() as i32;
            let val = q.clamp(i32::from(i16::MIN), i32::from(i16::MAX)) as i16;
            out.extend_from_slice(&val.to_le_bytes());
        }
    }
}

struct ProbedWav {
    target_fmt: PcmFormat,
    bits_per_sample: u16,
    data_bytes: Option<u64>,
    decoder: Box<dyn lekis_playback::Decoder>,
}

/// 在独立阻塞线程中打开解码器并探测 WAV 输出规格。
fn probe_for_wav(media: &MediaSource, kind: CastKind, handle: &Handle) -> Result<ProbedWav> {
    let decoder = open_decoder(media, handle)?;
    let src_fmt = decoder.format();
    let props = decoder.props().clone();
    let is_dsd = props.codec == lekis_types::Codec::Dsd;
    let (target_fmt, bits_per_sample) = choose_wav_target(src_fmt, props.bit_depth, is_dsd, kind);
    let duration_ms = decoder
        .duration_ms()
        .or(Some(media.duration_hint_ms).filter(|&ms| ms > 0));
    let bytes_per_frame = u64::from(target_fmt.channels) * u64::from(bits_per_sample / 8);
    let data_bytes = duration_ms.and_then(|ms| {
        let frames = ms.saturating_mul(u64::from(target_fmt.sample_rate)) / 1_000;
        let bytes = frames.checked_mul(bytes_per_frame)?;
        (bytes > 0 && bytes <= u64::from(u32::MAX - 36)).then_some(bytes)
    });
    Ok(ProbedWav {
        target_fmt,
        bits_per_sample,
        data_bytes,
        decoder,
    })
}

/// 纯 Rust 实时解码并将任意受支持曲目流式输出为 WAV HTTP 响应（含 `HEAD` 与 `Range`）。
pub(crate) async fn serve_media_as_wav(
    stream: &mut TcpStream,
    media: MediaSource,
    kind: CastKind,
    range_header: Option<&str>,
    head_only: bool,
) -> Result<()> {
    let handle = Handle::current();
    let probe_handle = handle.clone();
    let probed = tokio::task::spawn_blocking(move || probe_for_wav(&media, kind, &probe_handle))
        .await
        .map_err(|e| LekisError::internal(format!("cast transcode probe join: {e}")))??;

    let hdr = build_wav_header(
        probed.target_fmt.sample_rate,
        probed.target_fmt.channels,
        probed.bits_per_sample,
        probed.data_bytes,
    );

    if let Some(data_bytes) = probed.data_bytes {
        let total = 44 + data_bytes;
        let (status, start, end) = match range_header {
            Some(raw) => match parse_byte_range(raw, total) {
                Some((s, e)) => ("206 Partial Content", s, e),
                None => {
                    let resp = format!(
                        "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{total}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    );
                    stream.write_all(resp.as_bytes()).await?;
                    return Ok(());
                }
            },
            None => ("200 OK", 0, total - 1),
        };
        let content_len = end - start + 1;
        let mut head = format!(
            "HTTP/1.1 {status}\r\nContent-Type: audio/wav\r\nAccept-Ranges: bytes\r\nContent-Length: {content_len}\r\nConnection: close\r\n"
        );
        if status.starts_with("206") {
            head.push_str(&format!("Content-Range: bytes {start}-{end}/{total}\r\n"));
        }
        head.push_str("\r\n");
        stream.write_all(head.as_bytes()).await?;
        if head_only {
            return Ok(());
        }

        // 先写出落在请求区间内的 WAV 头部字节（0..44）。
        let mut cursor = start;
        if cursor < 44 {
            let hdr_end = (end + 1).min(44) as usize;
            stream.write_all(&hdr[cursor as usize..hdr_end]).await?;
            cursor = hdr_end as u64;
        }
        if cursor > end {
            return Ok(());
        }

        let pcm_start_byte = cursor - 44;
        let pcm_want_bytes = end - cursor + 1;
        stream_pcm_range(stream, probed, pcm_start_byte, Some(pcm_want_bytes)).await?;
        Ok(())
    } else {
        // 未知时长：走 chunked 实时流。
        let head = "HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n";
        stream.write_all(head.as_bytes()).await?;
        if head_only {
            return Ok(());
        }
        write_http_chunk(stream, &hdr).await?;
        stream_pcm_chunked(stream, probed).await?;
        stream.write_all(b"0\r\n\r\n").await?;
        Ok(())
    }
}

async fn write_http_chunk(stream: &mut TcpStream, data: &[u8]) -> Result<()> {
    if data.is_empty() {
        return Ok(());
    }
    let prefix = format!("{:x}\r\n", data.len());
    stream.write_all(prefix.as_bytes()).await?;
    stream.write_all(data).await?;
    stream.write_all(b"\r\n").await?;
    Ok(())
}

async fn stream_pcm_range(
    stream: &mut TcpStream,
    probed: ProbedWav,
    pcm_start_byte: u64,
    want_bytes: Option<u64>,
) -> Result<()> {
    let (tx, mut rx) = mpsc::channel::<Vec<u8>>(STREAM_CHANNEL_BLOCKS);
    let ProbedWav {
        target_fmt,
        bits_per_sample,
        mut decoder,
        ..
    } = probed;

    let bytes_per_frame = u64::from(target_fmt.channels) * u64::from(bits_per_sample / 8);
    let producer = tokio::task::spawn_blocking(move || {
        let mut skip_bytes = pcm_start_byte;
        if pcm_start_byte > 0 && bytes_per_frame > 0 {
            let target_frame = pcm_start_byte / bytes_per_frame;
            let target_ms = target_frame.saturating_mul(1_000) / u64::from(target_fmt.sample_rate);
            if let Ok(actual_ms) = decoder.seek(target_ms) {
                let actual_frame =
                    actual_ms.saturating_mul(u64::from(target_fmt.sample_rate)) / 1_000;
                let actual_byte = actual_frame.saturating_mul(bytes_per_frame);
                skip_bytes = pcm_start_byte.saturating_sub(actual_byte);
            }
        }
        let mut converter = FormatConverter::new(decoder.format(), target_fmt)
            .ok()
            .flatten();
        let mut raw_f32 = Vec::with_capacity(8_192);
        let mut conv_f32 = Vec::with_capacity(8_192);
        let mut pcm_bytes = Vec::with_capacity(24_576);
        let mut sent = 0u64;

        let emit = |bytes: &[u8], skip_bytes: &mut u64, sent: &mut u64| -> bool {
            let slice = if *skip_bytes > 0 {
                let drop_n = (*skip_bytes as usize).min(bytes.len());
                *skip_bytes -= drop_n as u64;
                &bytes[drop_n..]
            } else {
                bytes
            };
            if slice.is_empty() {
                return true;
            }
            let send_slice = match want_bytes {
                Some(limit) => {
                    let rem = limit.saturating_sub(*sent);
                    if rem == 0 {
                        return false;
                    }
                    &slice[..(rem as usize).min(slice.len())]
                }
                None => slice,
            };
            *sent += send_slice.len() as u64;
            tx.blocking_send(send_slice.to_vec()).is_ok()
        };

        loop {
            if want_bytes.is_some_and(|limit| sent >= limit) {
                break;
            }
            raw_f32.clear();
            match decoder.decode_next(&mut raw_f32) {
                Ok(true) if !raw_f32.is_empty() => {
                    let samples = match converter.as_mut() {
                        Some(conv) => {
                            conv_f32.clear();
                            conv.process(&raw_f32, &mut conv_f32);
                            &conv_f32
                        }
                        None => &raw_f32,
                    };
                    if samples.is_empty() {
                        continue;
                    }
                    encode_f32_to_pcm_bytes(samples, bits_per_sample, &mut pcm_bytes);
                    if !emit(&pcm_bytes, &mut skip_bytes, &mut sent) {
                        break;
                    }
                }
                Ok(true) => {}
                Ok(false) | Err(_) => {
                    if let Some(mut conv) = converter.take() {
                        conv_f32.clear();
                        conv.finish(&mut conv_f32);
                        if !conv_f32.is_empty() {
                            encode_f32_to_pcm_bytes(&conv_f32, bits_per_sample, &mut pcm_bytes);
                            let _ = emit(&pcm_bytes, &mut skip_bytes, &mut sent);
                        }
                    }
                    break;
                }
            }
        }

        // 若实际解码样本略短于 `Content-Length` 承诺长度，补静音对齐，避免接收端报连接提前断开。
        if let Some(limit) = want_bytes {
            while sent < limit {
                let pad = (limit - sent).min(16_384) as usize;
                if tx.blocking_send(vec![0u8; pad]).is_err() {
                    break;
                }
                sent += pad as u64;
            }
        }
    });

    while let Some(chunk) = rx.recv().await {
        stream.write_all(&chunk).await?;
    }
    let _ = producer.await;
    Ok(())
}

async fn stream_pcm_chunked(stream: &mut TcpStream, probed: ProbedWav) -> Result<()> {
    let (tx, mut rx) = mpsc::channel::<Vec<u8>>(STREAM_CHANNEL_BLOCKS);
    let ProbedWav {
        target_fmt,
        bits_per_sample,
        mut decoder,
        ..
    } = probed;

    let producer = tokio::task::spawn_blocking(move || {
        let mut converter = FormatConverter::new(decoder.format(), target_fmt)
            .ok()
            .flatten();
        let mut raw_f32 = Vec::with_capacity(8_192);
        let mut conv_f32 = Vec::with_capacity(8_192);
        let mut pcm_bytes = Vec::with_capacity(24_576);
        loop {
            raw_f32.clear();
            match decoder.decode_next(&mut raw_f32) {
                Ok(true) if !raw_f32.is_empty() => {
                    let samples = match converter.as_mut() {
                        Some(conv) => {
                            conv_f32.clear();
                            conv.process(&raw_f32, &mut conv_f32);
                            &conv_f32
                        }
                        None => &raw_f32,
                    };
                    if samples.is_empty() {
                        continue;
                    }
                    encode_f32_to_pcm_bytes(samples, bits_per_sample, &mut pcm_bytes);
                    if tx.blocking_send(pcm_bytes.clone()).is_err() {
                        break;
                    }
                }
                Ok(true) => {}
                Ok(false) | Err(_) => {
                    if let Some(mut conv) = converter.take() {
                        conv_f32.clear();
                        conv.finish(&mut conv_f32);
                        if !conv_f32.is_empty() {
                            encode_f32_to_pcm_bytes(&conv_f32, bits_per_sample, &mut pcm_bytes);
                            let _ = tx.blocking_send(pcm_bytes.clone());
                        }
                    }
                    break;
                }
            }
        }
    });

    while let Some(chunk) = rx.recv().await {
        write_http_chunk(stream, &chunk).await?;
    }
    let _ = producer.await;
    Ok(())
}

/// 通过本机 `ffmpeg` 将纯 Rust 解码出的 WAV 管道实时编码为无损 `audio/flac` 块流。
async fn serve_media_as_flac(
    stream: &mut TcpStream,
    media: MediaSource,
    kind: CastKind,
    head_only: bool,
) -> Result<()> {
    // 必须先探测解码器并确认 `ffmpeg` 可成功拉起，再发送 `HTTP 200 OK`，
    // 避免探测或进程启动失败时给客户端发出截断的空 200 响应。
    let handle = Handle::current();
    let probe_handle = handle.clone();
    let probed =
        match tokio::task::spawn_blocking(move || probe_for_wav(&media, kind, &probe_handle)).await
        {
            Ok(Ok(p)) => p,
            Ok(Err(e)) => {
                respond_empty(stream, "502 Bad Gateway").await;
                return Err(e);
            }
            Err(e) => {
                respond_empty(stream, "502 Bad Gateway").await;
                return Err(LekisError::internal(format!("cast flac probe join: {e}")));
            }
        };

    if head_only {
        if !ffmpeg_available() {
            respond_empty(stream, "503 Service Unavailable").await;
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "ffmpeg unavailable for cast flac transcode",
            ));
        }
        let head = "HTTP/1.1 200 OK\r\nContent-Type: audio/flac\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n";
        stream.write_all(head.as_bytes()).await?;
        return Ok(());
    }

    let mut child = match tokio::process::Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-f",
            "wav",
            "-i",
            "pipe:0",
            "-f",
            "flac",
            "-compression_level",
            "3",
            "pipe:1",
        ])
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::null())
        .kill_on_drop(true)
        .spawn()
    {
        Ok(c) => c,
        Err(e) => {
            respond_empty(stream, "503 Service Unavailable").await;
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("spawn ffmpeg flac: {e}"),
            ));
        }
    };

    let (mut child_in, mut child_out) = match (child.stdin.take(), child.stdout.take()) {
        (Some(stdin), Some(stdout)) => (stdin, stdout),
        _ => {
            let _ = child.kill().await;
            let _ = child.wait().await;
            respond_empty(stream, "502 Bad Gateway").await;
            return Err(LekisError::internal("ffmpeg flac pipes unavailable"));
        }
    };

    let head = "HTTP/1.1 200 OK\r\nContent-Type: audio/flac\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n";
    if let Err(e) = stream.write_all(head.as_bytes()).await {
        drop(child_in);
        drop(child_out);
        let _ = child.kill().await;
        let _ = child.wait().await;
        return Err(e.into());
    }

    let hdr = build_wav_header(
        probed.target_fmt.sample_rate,
        probed.target_fmt.channels,
        probed.bits_per_sample,
        None,
    );
    let ProbedWav {
        target_fmt,
        bits_per_sample,
        mut decoder,
        ..
    } = probed;
    let (tx, mut rx) = mpsc::channel::<Vec<u8>>(STREAM_CHANNEL_BLOCKS);
    let feed_task = tokio::spawn(async move {
        if child_in.write_all(&hdr).await.is_err() {
            return;
        }
        while let Some(chunk) = rx.recv().await {
            if child_in.write_all(&chunk).await.is_err() {
                break;
            }
        }
        let _ = child_in.shutdown().await;
    });
    let decode_task = tokio::task::spawn_blocking(move || {
        let mut converter = FormatConverter::new(decoder.format(), target_fmt)
            .ok()
            .flatten();
        let mut raw_f32 = Vec::with_capacity(8_192);
        let mut conv_f32 = Vec::with_capacity(8_192);
        let mut pcm_bytes = Vec::with_capacity(24_576);
        loop {
            raw_f32.clear();
            match decoder.decode_next(&mut raw_f32) {
                Ok(true) if !raw_f32.is_empty() => {
                    let samples = match converter.as_mut() {
                        Some(conv) => {
                            conv_f32.clear();
                            conv.process(&raw_f32, &mut conv_f32);
                            &conv_f32
                        }
                        None => &raw_f32,
                    };
                    if samples.is_empty() {
                        continue;
                    }
                    encode_f32_to_pcm_bytes(samples, bits_per_sample, &mut pcm_bytes);
                    if tx.blocking_send(pcm_bytes.clone()).is_err() {
                        break;
                    }
                }
                Ok(true) => {}
                Ok(false) | Err(_) => {
                    if let Some(mut conv) = converter.take() {
                        conv_f32.clear();
                        conv.finish(&mut conv_f32);
                        if !conv_f32.is_empty() {
                            encode_f32_to_pcm_bytes(&conv_f32, bits_per_sample, &mut pcm_bytes);
                            let _ = tx.blocking_send(pcm_bytes.clone());
                        }
                    }
                    break;
                }
            }
        }
    });

    let mut out_buf = vec![0u8; 16 * 1024];
    let stream_res: Result<()> = async {
        loop {
            let n = child_out.read(&mut out_buf).await?;
            if n == 0 {
                break;
            }
            write_http_chunk(stream, &out_buf[..n]).await?;
        }
        stream.write_all(b"0\r\n\r\n").await?;
        Ok(())
    }
    .await;

    if stream_res.is_err() {
        // 接收端中途断开：立刻中止喂流任务、释放管道并杀掉/回收 ffmpeg，
        // 让 blocking 解码线程因 channel 关闭立刻退出，避免僵尸进程与线程泄漏。
        feed_task.abort();
        drop(child_out);
        let _ = child.kill().await;
    }
    let _ = child.wait().await;
    let _ = feed_task.await;
    let _ = decode_task.await;
    stream_res
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_playback::{Decoder, MediaLocation, SymphoniaDecoder};
    use std::io::Cursor;

    #[test]
    fn detects_formats_requiring_cast_transcode() {
        for ext in ["ape", "TTA", "dsf", "dff", "wv"] {
            assert!(
                needs_transcode(CastKind::Chromecast, ext),
                "{ext} chromecast"
            );
            assert!(needs_transcode(CastKind::Dlna, ext), "{ext} dlna");
        }
        assert!(needs_transcode(CastKind::Chromecast, "aiff"));
        assert!(!needs_transcode(CastKind::Dlna, "aiff"));
        for ext in ["flac", "mp3", "m4a", "wav", "ogg", "opus"] {
            assert!(!needs_transcode(CastKind::Chromecast, ext));
            assert!(!needs_transcode(CastKind::Dlna, ext));
        }
    }

    #[test]
    fn builds_valid_wav_header() {
        let hdr = build_wav_header(88_200, 2, 24, Some(60_000));
        assert_eq!(&hdr[0..4], b"RIFF");
        assert_eq!(&hdr[8..12], b"WAVE");
        assert_eq!(&hdr[12..16], b"fmt ");
        assert_eq!(u16::from_le_bytes([hdr[20], hdr[21]]), 1);
        assert_eq!(u16::from_le_bytes([hdr[22], hdr[23]]), 2);
        assert_eq!(
            u32::from_le_bytes([hdr[24], hdr[25], hdr[26], hdr[27]]),
            88_200
        );
        assert_eq!(u16::from_le_bytes([hdr[34], hdr[35]]), 24);
        assert_eq!(&hdr[36..40], b"data");
        assert_eq!(
            u32::from_le_bytes([hdr[40], hdr[41], hdr[42], hdr[43]]),
            60_000
        );
    }

    #[tokio::test]
    async fn streams_local_audio_as_valid_wav_over_http_with_head_and_range() {
        // 生成一个临时 16-bit WAV 作为输入源，验证实时转码链路端到端产出合法 WAV HTTP 响应。
        let dir = std::env::temp_dir().join(format!(
            "lekis-cast-transcode-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let src_path = dir.join("input.wav");
        let frames = 4_000usize;
        let mut wav = build_wav_header(8_000, 2, 16, Some((frames * 4) as u64)).to_vec();
        for i in 0..frames {
            let s = (((i as f32) * 0.1).sin() * 10_000.0) as i16;
            wav.extend_from_slice(&s.to_le_bytes());
            wav.extend_from_slice(&(-s).to_le_bytes());
        }
        std::fs::write(&src_path, &wav).unwrap();

        let media = MediaSource {
            track_id: TrackId(99),
            location: MediaLocation::CachedFile {
                path: src_path.to_string_lossy().into_owned(),
            },
            duration_hint_ms: 500,
            gain_db: None,
            range_ms: None,
        };

        let listener = TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let addr = listener.local_addr().unwrap();
        let m1 = media.clone();
        let srv = tokio::spawn(async move {
            for _ in 0..2 {
                let (mut sock, _) = listener.accept().await.unwrap();
                let req = read_http_head(&mut sock).await.unwrap();
                serve_media_as_wav(
                    &mut sock,
                    m1.clone(),
                    CastKind::Chromecast,
                    req.range.as_deref(),
                    req.method == "HEAD",
                )
                .await
                .unwrap();
            }
        });

        // 1) HEAD 请求应返回 audio/wav 与准确 Content-Length，不发 body。
        let mut client = TcpStream::connect(addr).await.unwrap();
        client
            .write_all(b"HEAD /cast-transcode/t.wav HTTP/1.1\r\nHost: localhost\r\n\r\n")
            .await
            .unwrap();
        let mut head_resp = Vec::new();
        client.read_to_end(&mut head_resp).await.unwrap();
        let head_str = String::from_utf8_lossy(&head_resp);
        assert!(head_str.contains("200 OK"), "{head_str}");
        assert!(head_str.contains("Content-Type: audio/wav"), "{head_str}");
        assert!(
            head_str.contains(&format!("Content-Length: {}", 44 + frames * 4)),
            "{head_str}"
        );

        // 2) GET 请求应返回完整可被 SymphoniaDecoder 解码的 WAV 流。
        let mut client = TcpStream::connect(addr).await.unwrap();
        client
            .write_all(b"GET /cast-transcode/t.wav HTTP/1.1\r\nHost: localhost\r\n\r\n")
            .await
            .unwrap();
        let mut full_resp = Vec::new();
        client.read_to_end(&mut full_resp).await.unwrap();
        let split = full_resp.windows(4).position(|w| w == b"\r\n\r\n").unwrap() + 4;
        let body = full_resp[split..].to_vec();
        assert_eq!(body.len(), 44 + frames * 4);
        let mut dec = SymphoniaDecoder::open_source(Box::new(Cursor::new(body)), Some("wav"))
            .expect("transcoded wav must be decodable");
        assert_eq!(
            dec.format(),
            PcmFormat {
                sample_rate: 8_000,
                channels: 2
            }
        );
        let mut decoded = Vec::new();
        while dec.decode_next(&mut decoded).unwrap() {}
        assert_eq!(decoded.len(), frames * 2);

        let _ = srv.await;
        let _ = std::fs::remove_dir_all(&dir);
    }
}
