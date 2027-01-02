//! 纯 Rust Monkey's Audio（APE）解码器适配器（基于 `ape-decoder`）。
//!
//! 支持 8 / 16 / 24 / 32 bit 无损 APE 流式逐帧解码、精准 seek 和比特完美原生整数输出，
//! 适用于本地文件、NAS（`VfsMediaSource`）和 HTTP Range 流（`HttpRangeSource`）。

use super::{classify_io_error, Decoder, NativeSampleFormat, PcmFormat};
use ape_decoder::{ApeDecoder, ApeError};
use lekis_types::{AudioProps, Codec, ErrorCode, LekisError, Result};
use std::io::{Read, Seek, SeekFrom};

/// 单次 `decode_next` / `decode_next_native` 最多输出的音频帧数（约 93 ms @ 44.1 kHz）。
///
/// APE 单帧通常包含 73,728 帧（Normal/High ≈ 1.67 s）、294,912 帧（Extra High ≈ 6.69 s）
/// 甚至 1,179,648 帧（Insane ≈ 26.75 s）。按小块流式切片吐出可避免解码线程在推送整帧时
/// 长时间阻塞控制命令（预装下一首、音量、EQ、交叉淡变）并在 CUE 分轨末尾减少无谓转换与内存峰值。
const DECODE_CHUNK_FRAMES: usize = 4_096;

/// 将底层 `Read + Seek` 包装为"读满缓冲或直到 EOF"的适配器。
///
/// `ape-decoder` 在 `read_frame_data` 中仅调用一次 `reader.read(&mut frame_data)`，并在
/// 单次返回字节数少于整帧长度时立刻报 `short read on frame data` 错误。而 `VfsMediaSource`
/// （全部本地与 NAS 文件系统音源）、`HttpRangeSource`（256 KiB 对齐块缓存）及 Android FUSE
/// 等 `std::io::Read` 实现均会在块边界返回部分字节，导致跨块或超过 256 KiB 的 APE 帧解码失败，
/// 表现为 APE+CUE 仅播放约 1 秒后连环跳轨（Issue #36）。
struct FullReadSeek<R> {
    inner: R,
}

impl<R: Read> Read for FullReadSeek<R> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let mut total = 0usize;
        while total < buf.len() {
            match self.inner.read(&mut buf[total..]) {
                Ok(0) => break,
                Ok(n) => total += n,
                // 仅重试带 `raw_os_error()` 的真系统 `EINTR`；`io_bridge` 构造的合成
                // `ErrorKind::Interrupted` 表示协作取消，必须立刻向上传播以免自旋。
                Err(e)
                    if e.kind() == std::io::ErrorKind::Interrupted
                        && e.raw_os_error().is_some() =>
                {
                    continue;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(total)
    }

    fn read_exact(&mut self, buf: &mut [u8]) -> std::io::Result<()> {
        let mut remaining = buf;
        while !remaining.is_empty() {
            match self.inner.read(remaining) {
                Ok(0) => {
                    return Err(std::io::Error::new(
                        std::io::ErrorKind::UnexpectedEof,
                        "failed to fill whole buffer",
                    ));
                }
                Ok(n) => remaining = &mut remaining[n..],
                // 仅重试带 `raw_os_error()` 的真系统 `EINTR`；`io_bridge` 构造的合成
                // `ErrorKind::Interrupted` 表示协作取消，禁止沿用 stdlib 默认 `read_exact`
                // 无限重试 `Interrupted`，确保文件头解析阶段也能立刻响应取消。
                Err(e)
                    if e.kind() == std::io::ErrorKind::Interrupted
                        && e.raw_os_error().is_some() =>
                {
                    continue;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(())
    }
}

impl<R: Seek> Seek for FullReadSeek<R> {
    fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
        self.inner.seek(pos)
    }
}

fn map_ape_error(err: ApeError, context: &str) -> LekisError {
    match err {
        ApeError::Io(io_err) => classify_io_error(&io_err, context, ErrorCode::Io),
        other => LekisError::new(ErrorCode::Decode, format!("{context}: {other}")),
    }
}

/// APE 解码器。
pub struct ApeAudioDecoder<R: Read + Seek + Send> {
    inner: ApeDecoder<FullReadSeek<R>>,
    props: AudioProps,
    pcm: PcmFormat,
    duration_ms: Option<u64>,
    native: Option<NativeSampleFormat>,
    bits_per_sample: u16,
    block_align: usize,
    is_floating_point: bool,
    is_signed_8bit: bool,
    is_big_endian: bool,
    next_frame: u32,
    total_frames: u32,
    skip_frames: u32,
    decoded_pcm: Vec<u8>,
    decoded_offset: usize,
    eof: bool,
}

impl<R: Read + Seek + Send> ApeAudioDecoder<R> {
    /// 打开一个 APE 字节流。
    pub fn open(reader: R) -> Result<Self> {
        let inner = ApeDecoder::new(FullReadSeek { inner: reader })
            .map_err(|e| map_ape_error(e, "open ape failed"))?;
        let info = inner.info().clone();
        if info.sample_rate == 0 || info.channels == 0 || info.block_align == 0 {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "ape header has zero sample rate, channels, or block align",
            ));
        }
        let duration_ms = if info.duration_ms > 0 {
            Some(info.duration_ms)
        } else if info.total_samples > 0 {
            Some(info.total_samples.saturating_mul(1_000) / u64::from(info.sample_rate))
        } else {
            None
        };
        let bit_depth = u8::try_from(info.bits_per_sample).ok();
        let native = if info.is_floating_point && info.bits_per_sample == 32 {
            Some(NativeSampleFormat::Float32)
        } else if matches!(info.bits_per_sample, 8 | 16 | 24 | 32) && !info.is_floating_point {
            Some(NativeSampleFormat::Int {
                bits: info.bits_per_sample as u8,
            })
        } else {
            None
        };
        let props = AudioProps {
            codec: Codec::Ape,
            sample_rate: info.sample_rate,
            bit_depth,
            channels: info.channels.min(255) as u8,
            bitrate_kbps: (info.average_bitrate_kbps > 0).then_some(info.average_bitrate_kbps),
        };
        let pcm = PcmFormat {
            sample_rate: info.sample_rate,
            channels: info.channels,
        };
        Ok(Self {
            total_frames: info.total_frames,
            bits_per_sample: info.bits_per_sample,
            block_align: usize::from(info.block_align),
            is_floating_point: info.is_floating_point,
            is_signed_8bit: info.is_signed_8bit,
            is_big_endian: info.is_big_endian,
            inner,
            props,
            pcm,
            duration_ms,
            native,
            next_frame: 0,
            skip_frames: 0,
            decoded_pcm: Vec::new(),
            decoded_offset: 0,
            eof: false,
        })
    }

    fn clear_decoded_buffer(&mut self) {
        self.decoded_pcm = Vec::new();
        self.decoded_offset = 0;
    }

    /// 取出下一小块原始 PCM 字节在 `self.decoded_pcm` 中的区间 `[start, end)`，
    /// 每次最多输出 [`DECODE_CHUNK_FRAMES`] 帧，按需解码下一 APE 帧。
    fn next_pcm_chunk(&mut self) -> Result<Option<(usize, usize)>> {
        loop {
            if self.decoded_offset < self.decoded_pcm.len() {
                let avail = self.decoded_pcm.len() - self.decoded_offset;
                let max_bytes = DECODE_CHUNK_FRAMES.saturating_mul(self.block_align);
                let mut take = avail.min(max_bytes);
                if self.block_align > 1 {
                    take -= take % self.block_align;
                }
                if take == 0 {
                    self.clear_decoded_buffer();
                    continue;
                }
                let start = self.decoded_offset;
                let end = start + take;
                self.decoded_offset = end;
                return Ok(Some((start, end)));
            }
            self.clear_decoded_buffer();
            if self.eof || self.next_frame >= self.total_frames {
                self.eof = true;
                return Ok(None);
            }
            let frame_idx = self.next_frame;
            let pcm_bytes = self
                .inner
                .decode_frame(frame_idx)
                .map_err(|e| map_ape_error(e, &format!("ape decode frame {frame_idx}")))?;
            self.next_frame = frame_idx + 1;
            let skip_bytes = (self.skip_frames as usize).saturating_mul(self.block_align);
            self.skip_frames = 0;
            self.decoded_pcm = pcm_bytes;
            self.decoded_offset = skip_bytes.min(self.decoded_pcm.len());
        }
    }
}

impl<R: Read + Seek + Send> Decoder for ApeAudioDecoder<R> {
    fn props(&self) -> &AudioProps {
        &self.props
    }

    fn format(&self) -> PcmFormat {
        self.pcm
    }

    fn duration_ms(&self) -> Option<u64> {
        self.duration_ms
    }

    fn decode_next(&mut self, out: &mut Vec<f32>) -> Result<bool> {
        let Some((start, end)) = self.next_pcm_chunk()? else {
            return Ok(false);
        };
        let res = pcm_bytes_to_f32(
            &self.decoded_pcm[start..end],
            self.bits_per_sample,
            self.is_floating_point,
            self.is_signed_8bit,
            self.is_big_endian,
            out,
        );
        if self.decoded_offset >= self.decoded_pcm.len() {
            self.clear_decoded_buffer();
        }
        res?;
        Ok(true)
    }

    fn seek(&mut self, position_ms: u64) -> Result<u64> {
        self.clear_decoded_buffer();
        if let Some(total) = self.duration_ms {
            if position_ms >= total {
                self.next_frame = self.total_frames;
                self.skip_frames = 0;
                self.eof = true;
                return Ok(total);
            }
        }
        let sr = u64::from(self.pcm.sample_rate);
        let target_sample = position_ms.saturating_mul(sr) / 1_000;
        if self.total_frames == 0 || target_sample >= self.inner.info().total_samples {
            self.next_frame = self.total_frames;
            self.skip_frames = 0;
            self.eof = true;
            return Ok(self.duration_ms.unwrap_or(position_ms));
        }
        let seeked = self
            .inner
            .seek(target_sample)
            .map_err(|e| map_ape_error(e, "ape seek failed"))?;
        self.next_frame = seeked.frame_index;
        self.skip_frames = seeked.skip_samples;
        self.eof = false;
        let actual_ms = seeked
            .actual_sample
            .saturating_mul(1_000)
            .saturating_add(sr / 2)
            / sr;
        Ok(actual_ms)
    }

    fn native_format(&self) -> Option<NativeSampleFormat> {
        self.native
    }

    fn decode_next_native(&mut self, out: &mut Vec<i32>) -> Result<bool> {
        if self.native.is_none() {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "ape stream has no bit-perfect sample format",
            ));
        }
        let Some((start, end)) = self.next_pcm_chunk()? else {
            return Ok(false);
        };
        let res = pcm_bytes_to_native_i32(
            &self.decoded_pcm[start..end],
            self.bits_per_sample,
            self.is_floating_point,
            self.is_signed_8bit,
            self.is_big_endian,
            out,
        );
        if self.decoded_offset >= self.decoded_pcm.len() {
            self.clear_decoded_buffer();
        }
        res?;
        Ok(true)
    }
}

fn pcm_bytes_to_f32(
    bytes: &[u8],
    bits: u16,
    is_float: bool,
    is_signed_8: bool,
    is_be: bool,
    out: &mut Vec<f32>,
) -> Result<()> {
    match (bits, is_float) {
        (8, false) => {
            out.reserve(bytes.len());
            for &b in bytes {
                let s = if is_signed_8 {
                    (b as i8) as f32 / 128.0
                } else {
                    (i16::from(b) - 128) as f32 / 128.0
                };
                out.push(s);
            }
        }
        (16, false) => {
            out.reserve(bytes.len() / 2);
            for chunk in bytes.chunks_exact(2) {
                let v = if is_be {
                    i16::from_be_bytes([chunk[0], chunk[1]])
                } else {
                    i16::from_le_bytes([chunk[0], chunk[1]])
                };
                out.push(f32::from(v) / 32_768.0);
            }
        }
        (24, false) => {
            out.reserve(bytes.len() / 3);
            for chunk in bytes.chunks_exact(3) {
                let raw = if is_be {
                    i32::from_be_bytes([chunk[0], chunk[1], chunk[2], 0]) >> 8
                } else {
                    i32::from_le_bytes([0, chunk[0], chunk[1], chunk[2]]) >> 8
                };
                out.push((raw as f32) / 8_388_608.0);
            }
        }
        (32, false) => {
            out.reserve(bytes.len() / 4);
            for chunk in bytes.chunks_exact(4) {
                let v = if is_be {
                    i32::from_be_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                } else {
                    i32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                };
                out.push((v as f64 / 2_147_483_648.0) as f32);
            }
        }
        (32, true) => {
            out.reserve(bytes.len() / 4);
            for chunk in bytes.chunks_exact(4) {
                let v = if is_be {
                    f32::from_be_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                } else {
                    f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                };
                out.push(v);
            }
        }
        _ => {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("unsupported ape bit depth: {bits}"),
            ))
        }
    }
    Ok(())
}

fn pcm_bytes_to_native_i32(
    bytes: &[u8],
    bits: u16,
    is_float: bool,
    is_signed_8: bool,
    is_be: bool,
    out: &mut Vec<i32>,
) -> Result<()> {
    match (bits, is_float) {
        (8, false) => {
            out.reserve(bytes.len());
            for &b in bytes {
                let s = if is_signed_8 {
                    i32::from(b as i8) << 24
                } else {
                    (i32::from(b) - 128) << 24
                };
                out.push(s);
            }
        }
        (16, false) => {
            out.reserve(bytes.len() / 2);
            for chunk in bytes.chunks_exact(2) {
                let v = if is_be {
                    i16::from_be_bytes([chunk[0], chunk[1]])
                } else {
                    i16::from_le_bytes([chunk[0], chunk[1]])
                };
                out.push(i32::from(v) << 16);
            }
        }
        (24, false) => {
            out.reserve(bytes.len() / 3);
            for chunk in bytes.chunks_exact(3) {
                let v = if is_be {
                    i32::from_be_bytes([chunk[0], chunk[1], chunk[2], 0])
                } else {
                    i32::from_le_bytes([0, chunk[0], chunk[1], chunk[2]])
                };
                out.push(v);
            }
        }
        (32, false) => {
            out.reserve(bytes.len() / 4);
            for chunk in bytes.chunks_exact(4) {
                let v = if is_be {
                    i32::from_be_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                } else {
                    i32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                };
                out.push(v);
            }
        }
        (32, true) => {
            out.reserve(bytes.len() / 4);
            for chunk in bytes.chunks_exact(4) {
                let v = if is_be {
                    f32::from_be_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                } else {
                    f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]])
                };
                out.push(v.to_bits() as i32);
            }
        }
        _ => {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("unsupported ape native bit depth: {bits}"),
            ))
        }
    }
    Ok(())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn converts_16_and_24_bit_pcm_to_f32_and_native() {
        let mut f32_out = Vec::new();
        let mut native_out = Vec::new();
        let mut raw16 = Vec::new();
        raw16.extend_from_slice(&(-16_384i16).to_le_bytes());
        raw16.extend_from_slice(&(16_384i16).to_le_bytes());
        pcm_bytes_to_f32(&raw16, 16, false, false, false, &mut f32_out).unwrap();
        pcm_bytes_to_native_i32(&raw16, 16, false, false, false, &mut native_out).unwrap();
        assert!((f32_out[0] - (-0.5)).abs() < 1e-6);
        assert!((f32_out[1] - 0.5).abs() < 1e-6);
        assert_eq!(native_out[0], i32::from(-16_384i16) << 16);
        assert_eq!(native_out[1], i32::from(16_384i16) << 16);

        let mut f32_24 = Vec::new();
        let mut native_24 = Vec::new();
        let v: i32 = -4_194_304; // -0.5 in 24-bit signed
        let raw24 = &v.to_le_bytes()[..3];
        pcm_bytes_to_f32(raw24, 24, false, false, false, &mut f32_24).unwrap();
        pcm_bytes_to_native_i32(raw24, 24, false, false, false, &mut native_24).unwrap();
        assert!((f32_24[0] - (-0.5)).abs() < 1e-6);
        assert_eq!(native_24[0], v << 8);
    }

    #[test]
    fn map_ape_error_preserves_transient_io_error_code() {
        let timeout_err =
            ApeError::Io(std::io::Error::new(std::io::ErrorKind::TimedOut, "timeout"));
        assert_eq!(
            map_ape_error(timeout_err, "open ape").code,
            ErrorCode::Network
        );

        let wrapped = ApeError::Io(std::io::Error::other(LekisError::new(
            ErrorCode::RateLimited,
            "429",
        )));
        assert_eq!(
            map_ape_error(wrapped, "read ape").code,
            ErrorCode::RateLimited
        );

        assert_eq!(
            map_ape_error(ApeError::InvalidChecksum, "decode ape").code,
            ErrorCode::Decode
        );
    }
}
