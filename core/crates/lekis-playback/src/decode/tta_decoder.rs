//! 纯 Rust True Audio（TTA）流式解码器适配器（基于 `oxideav-tta`）。
//!
//! 只把 TTA1 文件头与 seek 表（通常仅几 KiB）读入内存，播放与跳转时按帧从底层
//! `Read + Seek` 流按需定位并仅读取单帧字节（约 30–150 KiB），避免整轨数百 MiB
//! 读入内存；同时保留 16/24-bit 比特完美输出与精确 seek。

use super::{Decoder, NativeSampleFormat, PcmFormat};
use lekis_types::{AudioProps, Codec, ErrorCode, LekisError, Result};
use oxideav_tta::{FrameDescriptor, StreamHeader};
use std::io::{Cursor, Read, Seek, SeekFrom};

/// TTA1 固定流头长度（字节）：`"TTA1"` + 14 字节元数据 + 4 字节 CRC32。
const TTA1_HEADER_LEN: usize = 22;

/// 单个 ID3v2 前缀最大允许跳过长度（64 MiB，防止畸形头导致越界）。
const MAX_ID3V2_PREFIX_BYTES: u64 = 64 * 1024 * 1024;

/// seek 表最大允许字节数（16 MiB，对应超过 400 万帧 ≈ 1200 小时音频）。
const MAX_SEEK_TABLE_BYTES: usize = 16 * 1024 * 1024;

/// 单帧最大允许读入字节数（32 MiB，防畸形 seek 表耗尽内存）。
const MAX_SINGLE_FRAME_BYTES: usize = 32 * 1024 * 1024;

/// TTA1 流式解码器（按帧按需读取，内存占用 `O(单帧)`）。
pub struct TtaAudioDecoder<R: Read + Seek + Send = Cursor<Vec<u8>>> {
    reader: R,
    header: StreamHeader,
    frames: Vec<FrameDescriptor>,
    seek_table_ok: bool,
    props: AudioProps,
    pcm: PcmFormat,
    duration_ms: Option<u64>,
    native: Option<NativeSampleFormat>,
    /// 复用的单帧字节缓冲，避免每帧重新分配。
    frame_buf: Vec<u8>,
    next_frame: usize,
    skip_samples_in_frame: usize,
    eof: bool,
}

impl<R: Read + Seek + Send> TtaAudioDecoder<R> {
    /// 从任意可定位的 `Read + Seek` 流打开 TTA1 解码器。
    ///
    /// 只读取可选的 ID3v2 头、22 字节 TTA1 流头与 seek 表，不会把整轨音轨载入内存。
    pub fn open(mut reader: R) -> Result<Self> {
        let total_file_bytes = reader.seek(SeekFrom::End(0)).ok();
        reader
            .seek(SeekFrom::Start(0))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek tta start failed: {e}")))?;

        let id3_skip = skip_id3v2_prefix(&mut reader)?;
        let mut raw_header = [0u8; TTA1_HEADER_LEN];
        reader.read_exact(&mut raw_header).map_err(|e| {
            LekisError::new(ErrorCode::Decode, format!("read tta header failed: {e}"))
        })?;
        if &raw_header[0..4] != b"TTA1" {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "invalid tta header magic (expected TTA1)",
            ));
        }
        let sample_rate = u32::from_le_bytes([
            raw_header[10],
            raw_header[11],
            raw_header[12],
            raw_header[13],
        ]);
        let total_samples = u32::from_le_bytes([
            raw_header[14],
            raw_header[15],
            raw_header[16],
            raw_header[17],
        ]);
        if sample_rate == 0 {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "tta header has zero sample rate",
            ));
        }

        // 与 `oxideav-tta` spec/01 §4.1 一致的帧数公式：regular = floor(sr * 256 / 245)。
        let regular_frame_samples = (u64::from(sample_rate) * 256 / 245).max(1);
        let frame_count = if total_samples == 0 {
            0usize
        } else {
            usize::try_from(u64::from(total_samples).div_ceil(regular_frame_samples))
                .map_err(|_| LekisError::new(ErrorCode::Decode, "tta frame count overflow"))?
        };
        let seek_table_len = frame_count
            .checked_mul(4)
            .and_then(|n| n.checked_add(4))
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "tta seek table size overflow"))?;
        if seek_table_len > MAX_SEEK_TABLE_BYTES {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "tta seek table exceeds 16 MiB safety limit",
            ));
        }

        // 只把 22 字节头 + seek 表喂给 `oxideav_tta::Decoder::new`，复用它的完整头校验与 CRC 校验。
        let mut prefix = Vec::with_capacity(TTA1_HEADER_LEN + seek_table_len);
        prefix.extend_from_slice(&raw_header);
        prefix.resize(TTA1_HEADER_LEN + seek_table_len, 0);
        reader
            .read_exact(&mut prefix[TTA1_HEADER_LEN..])
            .map_err(|e| {
                LekisError::new(
                    ErrorCode::Decode,
                    format!("read tta seek table failed: {e}"),
                )
            })?;

        let (header, mut frames, seek_table_ok) = {
            let parsed = oxideav_tta::Decoder::new(&prefix)
                .map_err(|e| LekisError::new(ErrorCode::Decode, format!("open tta failed: {e}")))?;
            (parsed.header, parsed.frames, parsed.seek_table_crc_ok)
        };
        if header.sample_rate == 0 || header.channels == 0 {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "tta header has zero sample rate or channels",
            ));
        }
        // `prefix` 从 ID3v2 之后开始，因此给每个帧描述符补回 `id3_skip` 偏移量。
        if id3_skip > 0 {
            for frame in &mut frames {
                frame.file_offset = frame.file_offset.saturating_add(id3_skip);
            }
        }

        let duration_ms = if header.total_samples > 0 {
            Some(
                u64::from(header.total_samples).saturating_mul(1_000)
                    / u64::from(header.sample_rate),
            )
        } else {
            None
        };
        let bitrate_kbps = duration_ms.and_then(|ms| {
            let size = total_file_bytes.or_else(|| {
                frames
                    .last()
                    .map(|f| f.file_offset.saturating_add(u64::from(f.disk_size)))
            })?;
            size.saturating_mul(8)
                .checked_div(ms)
                .and_then(|v| u32::try_from(v).ok())
        });
        let bit_depth = u8::try_from(header.bits_per_sample).ok();
        let native = match header.bits_per_sample {
            8 | 16 | 24 => Some(NativeSampleFormat::Int {
                bits: header.bits_per_sample as u8,
            }),
            _ => None,
        };
        let props = AudioProps {
            codec: Codec::Tta,
            sample_rate: header.sample_rate,
            bit_depth,
            channels: header.channels.min(255) as u8,
            bitrate_kbps,
        };
        let pcm = PcmFormat {
            sample_rate: header.sample_rate,
            channels: header.channels,
        };
        Ok(Self {
            reader,
            header,
            frames,
            seek_table_ok,
            props,
            pcm,
            duration_ms,
            native,
            frame_buf: Vec::new(),
            next_frame: 0,
            skip_samples_in_frame: 0,
            eof: false,
        })
    }

    fn decode_next_i32(&mut self) -> Result<Option<(Vec<i32>, usize)>> {
        if self.eof || self.next_frame >= self.frames.len() {
            self.eof = true;
            return Ok(None);
        }
        let idx = self.next_frame;
        self.next_frame += 1;
        let frame = self.frames[idx];
        let disk_size = frame.disk_size as usize;
        if disk_size == 0 {
            self.eof = true;
            return Ok(None);
        }
        if disk_size > MAX_SINGLE_FRAME_BYTES {
            return Err(LekisError::new(
                ErrorCode::Decode,
                format!("tta frame {idx} size {disk_size} exceeds safety limit"),
            ));
        }

        self.reader
            .seek(SeekFrom::Start(frame.file_offset))
            .map_err(|e| {
                LekisError::new(ErrorCode::Io, format!("tta seek frame {idx} failed: {e}"))
            })?;
        self.frame_buf.resize(disk_size, 0);
        if let Err(e) = self.reader.read_exact(&mut self.frame_buf) {
            if e.kind() == std::io::ErrorKind::UnexpectedEof {
                self.eof = true;
                return Ok(None);
            }
            return Err(LekisError::new(
                ErrorCode::Io,
                format!("tta read frame {idx} failed: {e}"),
            ));
        }

        let samples =
            oxideav_tta::decode_frame(&self.header, &frame, &self.frame_buf).map_err(|e| {
                LekisError::new(ErrorCode::Decode, format!("tta decode frame {idx}: {e}"))
            })?;
        let skip = self
            .skip_samples_in_frame
            .saturating_mul(usize::from(self.pcm.channels.max(1)));
        self.skip_samples_in_frame = 0;
        let start = skip.min(samples.len());
        Ok(Some((samples, start)))
    }
}

impl TtaAudioDecoder<Cursor<Vec<u8>>> {
    /// 从完整 TTA1 字节缓冲构造解码器（兼容旧调用方与单元测试）。
    pub fn from_bytes(bytes: Vec<u8>) -> Result<Self> {
        Self::open(Cursor::new(bytes))
    }
}

/// 跳过位于文件开头的连续 ID3v2 标签（若有），返回 TTA1 头所在字节偏移。
fn skip_id3v2_prefix<R: Read + Seek>(reader: &mut R) -> Result<u64> {
    let mut offset = 0u64;
    loop {
        reader
            .seek(SeekFrom::Start(offset))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek tta prefix: {e}")))?;
        let mut hdr = [0u8; 10];
        if reader.read_exact(&mut hdr).is_err() {
            reader
                .seek(SeekFrom::Start(offset))
                .map_err(|e| LekisError::new(ErrorCode::Io, format!("rewind tta prefix: {e}")))?;
            return Ok(offset);
        }
        if &hdr[0..3] != b"ID3" {
            reader
                .seek(SeekFrom::Start(offset))
                .map_err(|e| LekisError::new(ErrorCode::Io, format!("rewind tta header: {e}")))?;
            return Ok(offset);
        }
        // ID3v2 synchsafe 28-bit size
        if (hdr[6] | hdr[7] | hdr[8] | hdr[9]) & 0x80 != 0 {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "invalid synchsafe size in TTA ID3v2 prefix",
            ));
        }
        let body_len = (u64::from(hdr[6]) << 21)
            | (u64::from(hdr[7]) << 14)
            | (u64::from(hdr[8]) << 7)
            | u64::from(hdr[9]);
        let footer_len = if hdr[5] & 0x10 != 0 { 10u64 } else { 0u64 };
        let next = offset
            .checked_add(10)
            .and_then(|v| v.checked_add(body_len))
            .and_then(|v| v.checked_add(footer_len))
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "TTA ID3v2 prefix overflow"))?;
        if next > MAX_ID3V2_PREFIX_BYTES {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "TTA ID3v2 prefix exceeds 64 MiB limit",
            ));
        }
        offset = next;
    }
}

impl<R: Read + Seek + Send> Decoder for TtaAudioDecoder<R> {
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
        let scale = match self.header.bits_per_sample {
            8 => 128.0f32,
            16 => 32_768.0f32,
            24 => 8_388_608.0f32,
            other => {
                return Err(LekisError::new(
                    ErrorCode::Unsupported,
                    format!("unsupported tta bit depth: {other}"),
                ))
            }
        };
        loop {
            let Some((samples, start)) = self.decode_next_i32()? else {
                return Ok(false);
            };
            let slice = &samples[start..];
            if slice.is_empty() {
                continue;
            }
            out.reserve(slice.len());
            for &s in slice {
                out.push(s as f32 / scale);
            }
            return Ok(true);
        }
    }

    fn seek(&mut self, position_ms: u64) -> Result<u64> {
        if !self.seek_table_ok {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "tta seek table CRC failed; stream is unseekable",
            ));
        }
        let requested = match self.duration_ms {
            Some(total) => position_ms.min(total),
            None => position_ms,
        };
        let target_sample = (requested.saturating_mul(u64::from(self.pcm.sample_rate)) / 1_000)
            .min(u64::from(self.header.total_samples.saturating_sub(1)));
        let mut cursor = 0u64;
        let mut target_frame = 0usize;
        let mut skip_in_frame = 0usize;
        for (i, frame) in self.frames.iter().enumerate() {
            let count = u64::from(frame.sample_count);
            if target_sample < cursor + count || i + 1 == self.frames.len() {
                target_frame = i;
                skip_in_frame = (target_sample.saturating_sub(cursor)) as usize;
                break;
            }
            cursor += count;
        }
        self.next_frame = target_frame;
        self.skip_samples_in_frame = skip_in_frame;
        self.eof = false;
        let actual_ms = target_sample.saturating_mul(1_000) / u64::from(self.pcm.sample_rate);
        Ok(actual_ms)
    }

    fn native_format(&self) -> Option<NativeSampleFormat> {
        self.native
    }

    fn decode_next_native(&mut self, out: &mut Vec<i32>) -> Result<bool> {
        let shift = match self.header.bits_per_sample {
            8 => 24u32,
            16 => 16u32,
            24 => 8u32,
            other => {
                return Err(LekisError::new(
                    ErrorCode::Unsupported,
                    format!("unsupported tta native bit depth: {other}"),
                ))
            }
        };
        loop {
            let Some((samples, start)) = self.decode_next_i32()? else {
                return Ok(false);
            };
            let slice = &samples[start..];
            if slice.is_empty() {
                continue;
            }
            out.reserve(slice.len());
            for &s in slice {
                out.push(s.wrapping_shl(shift));
            }
            return Ok(true);
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::Arc;

    struct CountingCursor {
        inner: Cursor<Vec<u8>>,
        bytes_read: Arc<AtomicU64>,
    }

    impl Read for CountingCursor {
        fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
            let n = self.inner.read(buf)?;
            self.bytes_read.fetch_add(n as u64, Ordering::Relaxed);
            Ok(n)
        }
    }

    impl Seek for CountingCursor {
        fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
            self.inner.seek(pos)
        }
    }

    fn encode_test_tta(sample_rate: u32, channels: u16, frames_per_ch: usize) -> Vec<u8> {
        let mut pcm = Vec::with_capacity(frames_per_ch * usize::from(channels));
        for i in 0..frames_per_ch {
            let v = (((i as f32) * 0.05).sin() * 12_000.0) as i32;
            for ch in 0..channels {
                pcm.push(if ch % 2 == 0 { v } else { -v });
            }
        }
        oxideav_tta::encode(&pcm, channels, 16, sample_rate).expect("encode tta")
    }

    #[test]
    fn streams_tta_without_loading_full_file_and_seeks_directly() {
        // 3 秒音频 -> 约 3 个 TTA 帧。
        let tta = encode_test_tta(16_000, 2, 48_000);
        let file_len = tta.len() as u64;
        let read_counter = Arc::new(AtomicU64::new(0));
        let cursor = CountingCursor {
            inner: Cursor::new(tta.clone()),
            bytes_read: read_counter.clone(),
        };

        let mut dec = TtaAudioDecoder::open(cursor).expect("open streaming tta");
        assert_eq!(dec.props().codec, Codec::Tta);
        assert_eq!(
            dec.format(),
            PcmFormat {
                sample_rate: 16_000,
                channels: 2
            }
        );
        // 打开时只应读流头 + seek 表（远小于完整文件体积）。
        let opened_bytes = read_counter.load(Ordering::Relaxed);
        assert!(
            opened_bytes < file_len / 4,
            "open should only read header+seektable, read {opened_bytes} of {file_len}"
        );

        // 直接跳到第 2.2 秒并解码最后一帧：不应线性读前面跳过的帧。
        let actual = dec.seek(2_200).expect("seek tta");
        assert!((actual as i64 - 2_200).abs() <= 5);
        let mut tail = Vec::new();
        while dec.decode_next(&mut tail).expect("decode tail") {}
        assert!(!tail.is_empty());
        let total_read = read_counter.load(Ordering::Relaxed);
        assert!(
            total_read < file_len * 2 / 3,
            "direct frame seek should skip earlier frames: read {total_read} of {file_len}"
        );
    }

    #[test]
    fn handles_id3v2_prefix_and_native_bit_perfect_decode() {
        let raw_tta = encode_test_tta(8_000, 1, 2_000);
        // 拼一个 20 字节 ID3v2.3 前缀（10 字节头 + 10 字节空载荷）。
        let mut with_id3 = Vec::with_capacity(20 + raw_tta.len());
        with_id3.extend_from_slice(b"ID3\x03\x00\x00\x00\x00\x00\x0a");
        with_id3.extend_from_slice(&[0u8; 10]);
        with_id3.extend_from_slice(&raw_tta);

        let mut dec = TtaAudioDecoder::from_bytes(with_id3).expect("open tta with id3v2");
        assert_eq!(
            dec.native_format(),
            Some(NativeSampleFormat::Int { bits: 16 })
        );
        let mut native = Vec::new();
        while dec.decode_next_native(&mut native).expect("native decode") {}
        assert_eq!(native.len(), 2_000);
        assert!(native.iter().all(|s| s & 0xffff == 0));
    }
}
