//! 解码。
//!
//! 主解码器：symphonia（纯 Rust：MP3、AAC、ALAC、FLAC、WAV、AIFF、Vorbis……），
//! 加上纯 Rust Opus（`rusty-opus`，无缝挂载到 symphonia Ogg/MKV/MP4/CAF demuxer）。
//! 长尾无损格式（APE、TTA、DSD）：纯 Rust 解码器（`ape-decoder`、`oxideav-tta`、`dsd2pcm`），
//! 无需动态链接 FFmpeg。
//! CUE 整轨分轨播放：[`BoundedDecoder`] 把任意底层解码器裁剪到 `[start_ms, end_ms)` 区间。
//!
//! 无缝播放（PLY-01）要求：解码器必须去掉 MP3 / AAC / Opus 的编码器延迟（encoder delay）
//! 和尾部填充（padding），信息来自 LAME/Xing 头、iTunSMPB 或 `OpusHead::pre_skip`。
//! symphonia 的 `AudioDecoderOptions::gapless`（默认开启）会按 demuxer 给出的
//! `Packet::trim_start` / `trim_end` 自动裁掉这些帧，所以这里不用再手算。

#[cfg(test)]
mod ape_cue_resilience_tests;
#[cfg(test)]
mod ape_cue_tests;
pub mod ape_decoder;
pub mod bounded_decoder;
pub mod dsd_decoder;
pub mod media_source;
pub mod opus_decoder;
pub mod symphonia_decoder;
pub mod tta_decoder;
pub mod url_source;

pub use ape_decoder::ApeAudioDecoder;
pub use bounded_decoder::BoundedDecoder;
pub use dsd_decoder::DsdAudioDecoder;
pub use media_source::VfsMediaSource;
pub use opus_decoder::RustyOpusAudioDecoder;
pub use symphonia_decoder::SymphoniaDecoder;
pub use tta_decoder::TtaAudioDecoder;
pub use url_source::HttpRangeSource;

/// 本构建是否已启用纯 Rust 原生 Opus 解码（供 `lekis-core` 离线转码与播放能力探测用）。
pub const NATIVE_OPUS_DECODE_SUPPORTED: bool = true;

use crate::io_bridge;
use crate::vfs_provider::VfsProvider;
use crate::{MediaLocation, MediaSource};
use lekis_types::{ErrorCode, LekisError, Result};
use std::sync::Arc;
use std::time::Duration;
use tokio::runtime::Handle;

/// VFS 打开与 `stat` 元数据探测超时，防止 SMB/WebDAV/NFS 断网或休眠时永久卡死解码线程。
const VFS_STAT_TIMEOUT: Duration = Duration::from_secs(10);

/// 将 `MediaSource` 读取或探测过程中抛出的 `std::io::Error` 归类为结构化 [`LekisError`]。
///
/// 若 `std::io::Error` 内层封装了原始 [`LekisError`]（如 `VfsMediaSource` 透传的
/// `Network` / `RateLimited` / `Auth` / `Cancelled`），则保留其真实错误码，避免把瞬态网络
/// 或远端音源故障误判为单曲 `Decode` 损坏从而触发连环自动跳过（Issue #32）。
pub(crate) fn classify_io_error(
    err: &std::io::Error,
    context: &str,
    default_code: ErrorCode,
) -> LekisError {
    if let Some(inner) = err.get_ref().and_then(|e| e.downcast_ref::<LekisError>()) {
        return LekisError::new(inner.code, format!("{context}: {}", inner.message));
    }
    let code = match err.kind() {
        std::io::ErrorKind::TimedOut
        | std::io::ErrorKind::ConnectionRefused
        | std::io::ErrorKind::ConnectionReset
        | std::io::ErrorKind::ConnectionAborted
        | std::io::ErrorKind::NotConnected
        | std::io::ErrorKind::BrokenPipe
        | std::io::ErrorKind::AddrNotAvailable
        | std::io::ErrorKind::AddrInUse => ErrorCode::Network,
        std::io::ErrorKind::Interrupted => ErrorCode::Cancelled,
        std::io::ErrorKind::NotFound => ErrorCode::NotFound,
        std::io::ErrorKind::PermissionDenied => ErrorCode::PermissionDenied,
        std::io::ErrorKind::UnexpectedEof => ErrorCode::Decode,
        _ => default_code,
    };
    LekisError::new(code, format!("{context}: {err}"))
}

/// 将 symphonia 探测错误映射为保留底层网络/限流/取消错误码的结构化 [`LekisError`]。
pub(crate) fn map_symphonia_probe_error(
    err: symphonia::core::errors::Error,
    mime_type: Option<&str>,
) -> LekisError {
    let prefix = match mime_type {
        Some(ct) => format!("probe failed (content-type={ct})"),
        None => "probe failed".to_string(),
    };
    match err {
        symphonia::core::errors::Error::IoError(io_err) => {
            classify_io_error(&io_err, &prefix, ErrorCode::Io)
        }
        symphonia::core::errors::Error::Unsupported(reason) => {
            LekisError::new(ErrorCode::Unsupported, format!("{prefix}: {reason}"))
        }
        other => LekisError::new(ErrorCode::Decode, format!("{prefix}: {other}")),
    }
}

/// 魔数探测时最多连续跳过的 ID3v2 标签数及总字节上限（64 MiB）。
const MAX_ID3V2_TAGS_TO_SKIP: usize = 8;
const MAX_ID3V2_TOTAL_SKIP_BYTES: u64 = 64 * 1024 * 1024;

/// 解码输出的音频格式。引擎内部统一用 f32 交错样本。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PcmFormat {
    /// 采样率。
    pub sample_rate: u32,
    /// 声道数。
    pub channels: u16,
}

/// 解码器的原生样本格式（PLY-05 比特完美输出用）。
///
/// 比特完美链路不经过 f32：整数源以**左对齐的 i32** 交错样本传递（16 bit 的样本在高 16 位，
/// 低位全零；24 bit 在高 24 位），这样无论设备容器是 16 / 24 / 24-in-32 / 32 bit，
/// 打包时都只是截取高位字节，不做任何算术。浮点源以 f32 的**位模式**（`f32::to_bits`）传递。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NativeSampleFormat {
    /// 整数 PCM，`bits` 是有效位数（8 / 16 / 20 / 24 / 32……）。
    Int {
        /// 有效位数。
        bits: u8,
    },
    /// 32 位浮点（浮点 WAV；有损编码的解码输出也是这个）。
    Float32,
}

/// 解码器。在解码线程上使用，不能在实时线程上调用。
pub trait Decoder: Send {
    /// 流信息。
    fn props(&self) -> &lekis_types::AudioProps;

    /// 输出格式。
    fn format(&self) -> PcmFormat;

    /// 总时长（毫秒），未知时为 `None`（网络电台）。
    fn duration_ms(&self) -> Option<u64>;

    /// 解码下一块样本，追加到 `out`。返回 `Ok(false)` 表示到达结尾。
    fn decode_next(&mut self, out: &mut Vec<f32>) -> Result<bool>;

    /// 跳转到指定位置（毫秒）。返回实际跳到的位置。
    fn seek(&mut self, position_ms: u64) -> Result<u64>;

    /// 原生样本格式；`None` 表示这个解码器不支持比特完美输出（例如 f64 源）。
    fn native_format(&self) -> Option<NativeSampleFormat> {
        None
    }

    /// 若该解码器支持 DoP（DSD over PCM）比特完美直出，返回 DoP 容器 PCM 格式
    /// （如 DSD64 → 176.4 kHz 24-bit）；非 DSD 解码器返回 `None`。
    fn dop_format(&self) -> Option<PcmFormat> {
        None
    }

    /// 激活 DoP（DSD over PCM，0x05/0xFA 标记）输出模式。
    ///
    /// **安全约定**：仅可在独占比特完美输出已成功按 [`Self::dop_format`] 打开时调用，
    /// 切勿在共享混音模式下激活。返回 `true` 表示激活成功。
    fn enable_dop(&mut self) -> bool {
        false
    }

    /// 按 [`Self::native_format`] 解码下一块样本（左对齐 i32 或 f32 位模式），追加到 `out`。
    /// 返回 `Ok(false)` 表示到达结尾。和 [`Self::decode_next`] 共享同一个读取位置，二者择一使用。
    fn decode_next_native(&mut self, out: &mut Vec<i32>) -> Result<bool> {
        let _ = out;
        Err(LekisError::new(
            ErrorCode::Unsupported,
            "decoder has no native (bit-perfect) output",
        ))
    }
}

/// 按 [`MediaSource`] 打开解码器。
///
/// - `CachedFile`：直接读本地文件（`std::fs::File` 已经实现 symphonia 的 `MediaSource`）。
/// - `Vfs`：通过实例注入的 [`VfsProvider`] 按 `source_id` 获取或懒打开 [`lekis_vfs::Vfs`] 并分块读取，
///   见 [`VfsMediaSource`]。
/// - `Url`：HTTP Range 分块读取（[`HttpRangeSource`]），`MediaLocation` 里的请求头会
///   附加到每个请求上（服务器源的 token 在头里）。
///
/// **必须在一个没有 tokio 运行时上下文的线程上调用**：VFS 的 `get_vfs`/`stat`/`read_range`
/// 是异步的，这里通过 [`io_bridge::block_on_timeout`] 在运行时上下文内安全执行超时等待。
pub fn open_decoder(
    media: &MediaSource,
    handle: &Handle,
    vfs_provider: Arc<dyn VfsProvider>,
) -> Result<Box<dyn Decoder>> {
    let inner: Box<dyn Decoder> = match &media.location {
        MediaLocation::CachedFile { path } => {
            let file = std::fs::File::open(path).map_err(|e| {
                classify_io_error(&e, &format!("cannot open {path}"), ErrorCode::Io)
            })?;
            let ext = extension_of(path);
            open_for_source_with_options(Box::new(file), ext.as_deref(), None, true)?
        }
        MediaLocation::Vfs { source_id, path } => {
            let vfs = match io_bridge::block_on_timeout(
                handle,
                VFS_STAT_TIMEOUT,
                vfs_provider.get_vfs(*source_id),
            ) {
                Ok(Ok(vfs)) => vfs,
                Ok(Err(e)) => return Err(e),
                Err(_) => {
                    return Err(LekisError::new(
                        ErrorCode::Network,
                        format!(
                            "vfs open timed out after {VFS_STAT_TIMEOUT:?} for source {}",
                            source_id.0
                        ),
                    ));
                }
            };
            let Some(vfs_path) = lekis_vfs::VfsPath::parse(path) else {
                return Err(LekisError::invalid(format!("invalid vfs path: {path}")));
            };
            let ext = vfs_path.extension().map(|e| e.to_ascii_lowercase());
            let len =
                match io_bridge::block_on_timeout(handle, VFS_STAT_TIMEOUT, vfs.stat(&vfs_path)) {
                    Ok(Ok(meta)) => Some(meta.size),
                    Ok(Err(e))
                        if matches!(
                            e.code,
                            ErrorCode::Network
                                | ErrorCode::RateLimited
                                | ErrorCode::Auth
                                | ErrorCode::Cancelled
                                | ErrorCode::NotFound
                                | ErrorCode::PermissionDenied
                        ) =>
                    {
                        return Err(e);
                    }
                    Ok(Err(e)) => {
                        tracing::debug!(
                            target: "playback::decode",
                            source = %source_id,
                            path = %path,
                            error = %e,
                            "stat failed, byte length unknown"
                        );
                        None
                    }
                    Err(_) => {
                        return Err(LekisError::new(
                            ErrorCode::Network,
                            format!("vfs stat timed out after {VFS_STAT_TIMEOUT:?} for {path}"),
                        ));
                    }
                };
            let source = VfsMediaSource::new(vfs, vfs_path, len, handle.clone());
            // NAS / 远端 VFS：不预构建完整 seek 索引，避免开播扫描整轨。
            open_for_source_with_options(Box::new(source), ext.as_deref(), None, false)?
        }
        MediaLocation::Url { url, headers } => {
            let ext = extension_of_url(url);
            let source =
                HttpRangeSource::new_with_handle(url.clone(), headers.clone(), handle.clone())?;
            let mime = source.content_type().map(str::to_owned);
            let safe_url = url.split(['?', '#']).next().unwrap_or(url);
            tracing::debug!(
                target: "playback::decode",
                url = %safe_url,
                byte_len = ?source.byte_len(),
                seekable = source.is_seekable(),
                content_type = ?mime,
                headers = headers.len(),
                "opened http range source"
            );
            // HTTP 流：不预构建完整 seek 索引，避免首播前触发多次远端扫描。
            open_for_source_with_options(Box::new(source), ext.as_deref(), mime.as_deref(), false)?
        }
    };
    if let Some((start_ms, end_ms)) = media.range_ms {
        if start_ms > 0 || end_ms.is_some() {
            return Ok(Box::new(BoundedDecoder::new(inner, start_ms, end_ms)?));
        }
    }
    Ok(inner)
}

/// 根据扩展名和文件魔数路由到对应的解码器（APE / TTA / DSD 走纯 Rust 专用解码器，
/// 其余含 Opus 走 symphonia）。
fn open_for_source_with_options(
    mut source: Box<dyn symphonia::core::io::MediaSource + Send + Sync>,
    ext: Option<&str>,
    mime: Option<&str>,
    prebuild_seek_index: bool,
) -> Result<Box<dyn Decoder>> {
    let ext_lower = ext.map(str::to_ascii_lowercase);
    match ext_lower.as_deref() {
        Some("ape") => return Ok(Box::new(ApeAudioDecoder::open(source)?)),
        Some("tta") => return Ok(Box::new(TtaAudioDecoder::open(source)?)),
        Some("dsf" | "dff") => return Ok(Box::new(DsdAudioDecoder::open(source)?)),
        _ => {}
    }
    if let Some(m) = mime.map(|m| m.split(';').next().unwrap_or(m).trim().to_ascii_lowercase()) {
        match m.as_str() {
            "audio/x-ape" | "audio/ape" | "audio/x-monkeys-audio" => {
                return Ok(Box::new(ApeAudioDecoder::open(source)?));
            }
            "audio/x-tta" | "audio/tta" => {
                return Ok(Box::new(TtaAudioDecoder::open(source)?));
            }
            "audio/x-dsf" | "audio/dsf" | "audio/x-dff" | "audio/dff" | "audio/x-dsd"
            | "audio/dsd" => {
                return Ok(Box::new(DsdAudioDecoder::open(source)?));
            }
            _ => {}
        }
    }
    // 无扩展名（如服务器流地址或 .bin 流缓存）时，如果可 seek，跳过前导 ID3v2 标签后
    // 按 4 字节魔数探测 APE（`MAC ` / `MACF`）/ TTA / DSD，再倒回偏移 0。
    if source.is_seekable() {
        if let Some(magic) = peek_magic_skipping_id3v2(&mut *source) {
            match &magic {
                b"MAC " | b"MACF" => return Ok(Box::new(ApeAudioDecoder::open(source)?)),
                b"TTA1" => return Ok(Box::new(TtaAudioDecoder::open(source)?)),
                b"DSD " | b"FRM8" => return Ok(Box::new(DsdAudioDecoder::open(source)?)),
                _ => {}
            }
        }
    }
    let effective_mime = mime.or(match ext_lower.as_deref() {
        Some("opus") => Some("audio/ogg"),
        _ => None,
    });
    Ok(Box::new(SymphoniaDecoder::open_source_with_options(
        source,
        ext,
        effective_mime,
        prebuild_seek_index,
    )?))
}

/// 跳过前导 ID3v2 synchsafe 标签并读取 4 字节容器魔数，最后总是将流倒回字节 0。
fn peek_magic_skipping_id3v2<R: std::io::Read + std::io::Seek + ?Sized>(
    source: &mut R,
) -> Option<[u8; 4]> {
    let mut offset = 0u64;
    let mut result = None;

    for _ in 0..=MAX_ID3V2_TAGS_TO_SKIP {
        if source.seek(std::io::SeekFrom::Start(offset)).is_err() {
            break;
        }
        let mut hdr = [0u8; 10];
        let mut filled = 0usize;
        while filled < hdr.len() {
            match source.read(&mut hdr[filled..]) {
                Ok(0) => break,
                Ok(n) => filled += n,
                Err(_) => {
                    filled = 0;
                    break;
                }
            }
        }
        if filled < 4 {
            break;
        }
        if filled == 10
            && &hdr[0..3] == b"ID3"
            && hdr[3] != 0xFF
            && hdr[4] != 0xFF
            && hdr[6..10].iter().all(|&b| b & 0x80 == 0)
        {
            let body_size = (u64::from(hdr[6]) << 21)
                | (u64::from(hdr[7]) << 14)
                | (u64::from(hdr[8]) << 7)
                | u64::from(hdr[9]);
            let footer = if (hdr[5] & 0x10) != 0 { 10u64 } else { 0u64 };
            let next_offset = offset
                .saturating_add(10)
                .saturating_add(body_size)
                .saturating_add(footer);
            if next_offset > MAX_ID3V2_TOTAL_SKIP_BYTES {
                break;
            }
            offset = next_offset;
            continue;
        }
        result = Some([hdr[0], hdr[1], hdr[2], hdr[3]]);
        break;
    }

    let _ = source.seek(std::io::SeekFrom::Start(0));
    result
}

/// 从路径里取小写扩展名（symphonia 用它猜容器格式）。
fn extension_of(path: &str) -> Option<String> {
    std::path::Path::new(path)
        .extension()
        .and_then(|e| e.to_str())
        .map(|e| e.to_ascii_lowercase())
}

/// 从 URL 里取小写扩展名：去掉 query / fragment 之后再看路径的最后一段。
///
/// `https://host/a/b.flac?token=x` → `Some("flac")`；电台地址（没有扩展名）→ `None`，
/// symphonia 会退回按内容探测。
fn extension_of_url(url: &str) -> Option<String> {
    let without_fragment = url.split('#').next().unwrap_or(url);
    let without_query = without_fragment
        .split('?')
        .next()
        .unwrap_or(without_fragment);
    extension_of(without_query)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    /// URL 的扩展名要从路径里取，query / fragment 不能干扰。
    #[test]
    fn url_extension_ignores_query_and_fragment() {
        assert_eq!(
            extension_of_url("https://host/music/a.flac?token=abc"),
            Some("flac".to_string())
        );
        assert_eq!(
            extension_of_url("https://host/music/a.mp3#t=10"),
            Some("mp3".to_string())
        );
        assert_eq!(extension_of_url("https://host/radio/stream"), None);
        assert_eq!(extension_of_url("https://host/a.b/c"), None);
    }

    fn id3v2_tag(body_len: usize, with_footer: bool) -> Vec<u8> {
        let mut tag = Vec::with_capacity(10 + body_len + if with_footer { 10 } else { 0 });
        tag.extend_from_slice(b"ID3");
        tag.push(4); // ID3v2.4
        tag.push(0);
        tag.push(if with_footer { 0x10 } else { 0x00 });
        let n = body_len as u32;
        tag.push(((n >> 21) & 0x7f) as u8);
        tag.push(((n >> 14) & 0x7f) as u8);
        tag.push(((n >> 7) & 0x7f) as u8);
        tag.push((n & 0x7f) as u8);
        tag.resize(10 + body_len, 0xAA);
        if with_footer {
            tag.extend_from_slice(b"3DI\x04\x00\x10\x00\x00\x00\x00");
        }
        tag
    }

    #[test]
    fn magic_sniff_skips_id3v2_and_detects_macf_and_tta1() {
        use std::io::{Cursor, Seek};

        // Raw MACF (APE)
        let mut c = Cursor::new(b"MACFrest".to_vec());
        assert_eq!(peek_magic_skipping_id3v2(&mut c), Some(*b"MACF"));
        assert_eq!(c.stream_position().unwrap(), 0);

        // ID3v2-prefixed TTA1
        let mut data = id3v2_tag(32, false);
        data.extend_from_slice(b"TTA1payload");
        let mut c = Cursor::new(data);
        assert_eq!(peek_magic_skipping_id3v2(&mut c), Some(*b"TTA1"));
        assert_eq!(c.stream_position().unwrap(), 0);

        // Stacked ID3v2 (with footer) + MACF
        let mut stacked = id3v2_tag(16, true);
        stacked.extend_from_slice(&id3v2_tag(8, false));
        stacked.extend_from_slice(b"MACFdata");
        let mut c = Cursor::new(stacked);
        assert_eq!(peek_magic_skipping_id3v2(&mut c), Some(*b"MACF"));
        assert_eq!(c.stream_position().unwrap(), 0);
    }
}
