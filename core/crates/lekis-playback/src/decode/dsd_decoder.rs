//! 纯 Rust DSD（DSF / DFF）实时解码器（基于 `dsd2pcm`）。
//!
//! 特点：
//! - 直接解析 DSF 块布局与 DFF 字节交错 `DSD ` 数据块，`seek()` 通过字节偏移公式
//!   直接 `SeekFrom::Start(...)` 跳转（O(1)），不再从字节 0 线性读取跳过前缀；
//! - 常规输出经每声道独立的 32× FIR 低通抽取器（`Decimator`）实时转换为 88.2 / 176.4 /
//!   352.8 kHz 高精度 f32 / 24-bit 左对齐 PCM；
//! - 支持 **DoP（DSD over PCM，v1.1，交替 `0x05` / `0xFA` 标记字节）** 比特完美直出：
//!   仅在会话层确认独占比特完美输出已按 DoP 容器速率（DSD64 → 176.4 kHz、DSD128 → 352.8 kHz）
//!   打开后启用，绝不将 DoP 帧送入系统混音器。

use super::{Decoder, NativeSampleFormat, PcmFormat};
use dsd2pcm::decimator::{self, Cutoff, Decimator, PcmRate, GRID_TO_UNIT, IDLE};
use lekis_types::{AudioProps, Codec, ErrorCode, LekisError, Result};
use std::io::{Read, Seek, SeekFrom};

/// 解析出的 DSD 音频基本规格。
#[derive(Debug, Clone, Copy)]
struct DsdStreamInfo {
    channels: u16,
    sample_rate: u32,
    samples: u64,
}

/// 每次从 DSD 容器读取的每声道字节数（4096 字节 = 32768 个 DSD 样本 ≈ 11.6 ms @ DSD64）。
const READ_BYTES_PER_CH: usize = 4_096;

/// 抽取器尾部冲刷用的静音字节数（覆盖 FIR 滤波器群延迟）。
const FLUSH_IDLE_BYTES: usize = 512;

/// DSF 允许的最大每声道块大小（1 MiB）。
const MAX_DSF_BLOCK: usize = 1 << 20;

/// DFF 允许的最大顶层 / 子块数量（防畸形文件死循环）。
const MAX_DFF_CHUNKS: usize = 1_024;

/// DoP v1.1 交替帧标记字节。
pub const DOP_MARKER_A: u8 = 0x05;
/// DoP v1.1 交替帧标记字节。
pub const DOP_MARKER_B: u8 = 0xFA;

/// 容器布局元数据（用于 O(1) 字节偏移定位与流式按块读取）。
#[derive(Debug, Clone, Copy)]
enum DsdLayout {
    /// Sony DSF v1.01：每组 `channels * block_size` 字节，声道按块交错。
    Dsf {
        data_start: u64,
        block_size: usize,
        lsb_first: bool,
    },
    /// Philips DSDIFF 1.5 未压缩 `DSD ` 块：逐字节按声道交错，MSB 优先。
    Dff { data_start: u64 },
}

/// 可直接 O(1) 字节定位的 DSF / DFF 原始 DSD 流读取器（输出统一为 MSB-first 每声道字节）。
struct DirectDsdStream<R: Read + Seek + Send> {
    reader: R,
    layout: DsdLayout,
    info: DsdStreamInfo,
    total_bytes_per_ch: u64,
    /// 当前每声道已读取的字节偏移。
    byte_pos_per_ch: u64,
    /// DSF 块内待消费偏移（seek 落在块中间时跳过前导字节，避免重读）。
    dsf_block_buf: Vec<Vec<u8>>,
    dsf_block_offset: usize,
    dsf_block_valid: usize,
    raw_buf: Vec<u8>,
}

impl<R: Read + Seek + Send> DirectDsdStream<R> {
    fn open(mut reader: R) -> Result<Self> {
        let file_len = reader
            .seek(SeekFrom::End(0))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek dsd end: {e}")))?;
        reader
            .seek(SeekFrom::Start(0))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek dsd start: {e}")))?;
        let mut magic = [0u8; 4];
        reader
            .read_exact(&mut magic)
            .map_err(|e| LekisError::new(ErrorCode::Decode, format!("read dsd magic: {e}")))?;
        reader
            .seek(SeekFrom::Start(0))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("rewind dsd start: {e}")))?;

        let (layout, info, total_bytes_per_ch) = match &magic {
            b"DSD " => parse_dsf_header(&mut reader, file_len)?,
            b"FRM8" => parse_dff_header(&mut reader, file_len)?,
            _ => {
                return Err(LekisError::new(
                    ErrorCode::Decode,
                    "unrecognized DSD container (expected DSF or DFF)",
                ))
            }
        };

        let nch = usize::from(info.channels);
        let block_cap = match layout {
            DsdLayout::Dsf { block_size, .. } => block_size,
            DsdLayout::Dff { .. } => 0,
        };
        let mut stream = Self {
            reader,
            layout,
            info,
            total_bytes_per_ch,
            byte_pos_per_ch: 0,
            dsf_block_buf: vec![Vec::with_capacity(block_cap); nch],
            dsf_block_offset: 0,
            dsf_block_valid: 0,
            raw_buf: Vec::new(),
        };
        stream.seek_byte_per_ch(0)?;
        Ok(stream)
    }

    fn info(&self) -> DsdStreamInfo {
        self.info
    }

    /// 直接按字节偏移 O(1) 定位到指定每声道 DSD 字节位置。
    fn seek_byte_per_ch(&mut self, target_byte: u64) -> Result<()> {
        let clamped = target_byte.min(self.total_bytes_per_ch);
        self.byte_pos_per_ch = clamped;
        self.dsf_block_offset = 0;
        self.dsf_block_valid = 0;
        let ch = u64::from(self.info.channels);

        match self.layout {
            DsdLayout::Dsf {
                data_start,
                block_size,
                ..
            } => {
                let bs = block_size as u64;
                let group = clamped / bs;
                let in_block = (clamped % bs) as usize;
                let file_offset = data_start
                    .checked_add(group.saturating_mul(bs).saturating_mul(ch))
                    .ok_or_else(|| {
                        LekisError::new(ErrorCode::Decode, "dsf seek offset overflow")
                    })?;
                self.reader
                    .seek(SeekFrom::Start(file_offset))
                    .map_err(|e| {
                        LekisError::new(ErrorCode::Io, format!("dsf direct seek failed: {e}"))
                    })?;
                // 如果落在块中间，立即只读这一个块组并把块内游标设到 `in_block`。
                if in_block > 0 && clamped < self.total_bytes_per_ch {
                    self.read_one_dsf_group()?;
                    self.dsf_block_offset = in_block.min(self.dsf_block_valid);
                }
            }
            DsdLayout::Dff { data_start } => {
                let file_offset = data_start
                    .checked_add(clamped.saturating_mul(ch))
                    .ok_or_else(|| {
                        LekisError::new(ErrorCode::Decode, "dff seek offset overflow")
                    })?;
                self.reader
                    .seek(SeekFrom::Start(file_offset))
                    .map_err(|e| {
                        LekisError::new(ErrorCode::Io, format!("dff direct seek failed: {e}"))
                    })?;
            }
        }
        Ok(())
    }

    fn read_one_dsf_group(&mut self) -> Result<usize> {
        let DsdLayout::Dsf {
            block_size,
            lsb_first,
            ..
        } = self.layout
        else {
            return Ok(0);
        };
        let nch = usize::from(self.info.channels);
        let group_start_byte = (self.byte_pos_per_ch / block_size as u64) * block_size as u64;
        let remaining_from_group = self.total_bytes_per_ch.saturating_sub(group_start_byte);
        let valid = (block_size as u64).min(remaining_from_group) as usize;
        if valid == 0 {
            self.dsf_block_offset = 0;
            self.dsf_block_valid = 0;
            return Ok(0);
        }

        let total = block_size * nch;
        self.raw_buf.resize(total, 0);
        self.reader
            .read_exact(&mut self.raw_buf)
            .map_err(|e| LekisError::new(ErrorCode::Decode, format!("dsf read block: {e}")))?;

        let at_eof = group_start_byte + valid as u64 >= self.total_bytes_per_ch;
        let pad_bits = if at_eof {
            (self.info.samples.div_ceil(8) * 8 - self.info.samples) as u32
        } else {
            0
        };
        let pad_mask = if pad_bits > 0 {
            ((1u16 << pad_bits) - 1) as u8
        } else {
            0
        };

        for (c, ch_buf) in self.dsf_block_buf.iter_mut().enumerate().take(nch) {
            ch_buf.clear();
            let src = &self.raw_buf[c * block_size..c * block_size + valid];
            if lsb_first {
                ch_buf.extend(src.iter().map(|b| b.reverse_bits()));
            } else {
                ch_buf.extend_from_slice(src);
            }
            if pad_mask != 0 {
                if let Some(last) = ch_buf.last_mut() {
                    *last = (*last & !pad_mask) | (IDLE & pad_mask);
                }
            }
        }
        self.dsf_block_offset = 0;
        self.dsf_block_valid = valid;
        Ok(valid)
    }

    /// 读取最多 `max_bytes` 每声道的 MSB-first DSD 字节追加到 `out[ch]`。
    fn read_bytes(&mut self, max_bytes: usize, out: &mut [Vec<u8>]) -> Result<usize> {
        let remaining = self.total_bytes_per_ch.saturating_sub(self.byte_pos_per_ch);
        if remaining == 0 || max_bytes == 0 {
            return Ok(0);
        }
        let nch = usize::from(self.info.channels);
        match self.layout {
            DsdLayout::Dsf { .. } => {
                let mut delivered = 0usize;
                let want = (max_bytes as u64).min(remaining) as usize;
                while delivered < want {
                    if self.dsf_block_offset >= self.dsf_block_valid
                        && self.read_one_dsf_group()? == 0
                    {
                        break;
                    }
                    let avail = self.dsf_block_valid - self.dsf_block_offset;
                    let take = avail.min(want - delivered);
                    let start = self.dsf_block_offset;
                    for (c, dst) in out.iter_mut().enumerate().take(nch) {
                        dst.extend_from_slice(&self.dsf_block_buf[c][start..start + take]);
                    }
                    self.dsf_block_offset += take;
                    self.byte_pos_per_ch += take as u64;
                    delivered += take;
                }
                Ok(delivered)
            }
            DsdLayout::Dff { .. } => {
                let n = (max_bytes as u64).min(remaining) as usize;
                self.raw_buf.resize(n * nch, 0);
                self.reader.read_exact(&mut self.raw_buf).map_err(|e| {
                    LekisError::new(ErrorCode::Decode, format!("dff read data: {e}"))
                })?;
                for (c, dst) in out.iter_mut().enumerate().take(nch) {
                    dst.reserve(n);
                    dst.extend(self.raw_buf.iter().skip(c).step_by(nch).copied());
                }
                self.byte_pos_per_ch += n as u64;
                Ok(n)
            }
        }
    }
}

fn read_exact_arr<R: Read, const N: usize>(reader: &mut R) -> Result<[u8; N]> {
    let mut buf = [0u8; N];
    reader
        .read_exact(&mut buf)
        .map_err(|e| LekisError::new(ErrorCode::Decode, format!("dsd header read failed: {e}")))?;
    Ok(buf)
}

fn check_dsd_rate(rate: u32) -> Result<()> {
    // 兼容所有标准 DSD64..DSD1024（44.1k 与 48k 族）。
    let valid = matches!(
        rate,
        2_822_400
            | 3_072_000
            | 5_644_800
            | 6_144_000
            | 11_289_600
            | 12_288_000
            | 22_579_200
            | 24_576_000
            | 45_158_400
            | 49_152_000
    );
    if !valid {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("unsupported DSD sample rate: {rate}"),
        ));
    }
    Ok(())
}

fn parse_dsf_header<R: Read + Seek>(
    reader: &mut R,
    file_len: u64,
) -> Result<(DsdLayout, DsdStreamInfo, u64)> {
    let hdr = read_exact_arr::<_, 28>(reader)?;
    if &hdr[0..4] != b"DSD " || u64::from_le_bytes(hdr[4..12].try_into().unwrap_or([0; 8])) != 28 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "malformed DSF DSD chunk",
        ));
    }
    let fmt = read_exact_arr::<_, 12>(reader)?;
    if &fmt[0..4] != b"fmt " {
        return Err(LekisError::new(ErrorCode::Decode, "missing DSF fmt chunk"));
    }
    let fmt_size = u64::from_le_bytes(fmt[4..12].try_into().unwrap_or([0; 8]));
    if !(52..=4_096).contains(&fmt_size) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("invalid DSF fmt chunk size {fmt_size}"),
        ));
    }
    let body = read_exact_arr::<_, 40>(reader)?;
    if fmt_size > 52 {
        reader
            .seek(SeekFrom::Current((fmt_size - 52) as i64))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("skip DSF fmt ext: {e}")))?;
    }
    let version = u32::from_le_bytes([body[0], body[1], body[2], body[3]]);
    let format_id = u32::from_le_bytes([body[4], body[5], body[6], body[7]]);
    let channels = u32::from_le_bytes([body[12], body[13], body[14], body[15]]);
    let sample_rate = u32::from_le_bytes([body[16], body[17], body[18], body[19]]);
    let bits = u32::from_le_bytes([body[20], body[21], body[22], body[23]]);
    let samples = u64::from_le_bytes(body[24..32].try_into().unwrap_or([0; 8]));
    let block_size = u32::from_le_bytes([body[32], body[33], body[34], body[35]]) as usize;

    if version != 1 || format_id != 0 {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            format!("unsupported DSF version={version} format_id={format_id}"),
        ));
    }
    if !(1..=6).contains(&channels) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("invalid DSF channel count {channels}"),
        ));
    }
    check_dsd_rate(sample_rate)?;
    let lsb_first = match bits {
        1 => true,
        8 => false,
        _ => {
            return Err(LekisError::new(
                ErrorCode::Decode,
                format!("invalid DSF bits per sample {bits}"),
            ))
        }
    };
    if block_size == 0 || block_size > MAX_DSF_BLOCK {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("invalid DSF block size {block_size}"),
        ));
    }

    let data = read_exact_arr::<_, 12>(reader)?;
    if &data[0..4] != b"data" {
        return Err(LekisError::new(ErrorCode::Decode, "missing DSF data chunk"));
    }
    let data_size = u64::from_le_bytes(data[4..12].try_into().unwrap_or([0; 8]));
    if data_size < 12 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "DSF data chunk too small",
        ));
    }
    let data_len = data_size - 12;
    let data_start = reader
        .stream_position()
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("dsf data position: {e}")))?;
    if data_start
        .checked_add(data_len)
        .is_none_or(|end| end > file_len)
    {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "truncated DSF data chunk",
        ));
    }
    let bytes_per_ch = samples.div_ceil(8);
    let blocks = bytes_per_ch.div_ceil(block_size as u64);
    let needed = blocks
        .checked_mul(block_size as u64)
        .and_then(|v| v.checked_mul(u64::from(channels)));
    if needed.is_none_or(|n| n > data_len) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "DSF sample count exceeds audio data",
        ));
    }

    Ok((
        DsdLayout::Dsf {
            data_start,
            block_size,
            lsb_first,
        },
        DsdStreamInfo {
            channels: channels as u16,
            sample_rate,
            samples,
        },
        bytes_per_ch,
    ))
}

fn parse_dff_header<R: Read + Seek>(
    reader: &mut R,
    file_len: u64,
) -> Result<(DsdLayout, DsdStreamInfo, u64)> {
    let hdr = read_exact_arr::<_, 12>(reader)?;
    if &hdr[0..4] != b"FRM8" {
        return Err(LekisError::new(ErrorCode::Decode, "not a DSDIFF file"));
    }
    let form_size = u64::from_be_bytes(hdr[4..12].try_into().unwrap_or([0; 8]));
    let form_type = read_exact_arr::<_, 4>(reader)?;
    if &form_type != b"DSD " {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "DSDIFF form type is not DSD",
        ));
    }
    let form_end = 12u64.saturating_add(form_size).min(file_len);
    let mut pos = 16u64;
    let mut rate = None;
    let mut channels = None;
    let mut have_cmpr = false;

    for _ in 0..MAX_DFF_CHUNKS {
        if pos + 12 > form_end {
            break;
        }
        reader
            .seek(SeekFrom::Start(pos))
            .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek dff chunk: {e}")))?;
        let ck = read_exact_arr::<_, 12>(reader)?;
        let size = u64::from_be_bytes(ck[4..12].try_into().unwrap_or([0; 8]));
        let body = pos + 12;
        let end = body.checked_add(size).filter(|&e| e <= form_end);
        match &ck[0..4] {
            b"DSD " => {
                let Some(end) = end else {
                    return Err(LekisError::new(
                        ErrorCode::Decode,
                        "truncated DFF DSD chunk",
                    ));
                };
                let (Some(sample_rate), Some(ch)) = (rate, channels) else {
                    return Err(LekisError::new(
                        ErrorCode::Decode,
                        "DFF DSD chunk appeared before PROP",
                    ));
                };
                if !have_cmpr {
                    return Err(LekisError::new(ErrorCode::Decode, "DFF missing CMPR chunk"));
                }
                let bytes_per_ch = (end - body) / u64::from(ch);
                let samples = bytes_per_ch.checked_mul(8).ok_or_else(|| {
                    LekisError::new(ErrorCode::Decode, "DFF sample count overflow")
                })?;
                return Ok((
                    DsdLayout::Dff { data_start: body },
                    DsdStreamInfo {
                        channels: ch,
                        sample_rate,
                        samples,
                    },
                    bytes_per_ch,
                ));
            }
            b"DST " => {
                return Err(LekisError::new(
                    ErrorCode::Unsupported,
                    "DST-compressed DSDIFF is not supported",
                ))
            }
            b"PROP" => {
                let Some(end) = end else {
                    return Err(LekisError::new(ErrorCode::Decode, "truncated DFF PROP"));
                };
                let pt = read_exact_arr::<_, 4>(reader)?;
                if &pt != b"SND " {
                    return Err(LekisError::new(
                        ErrorCode::Decode,
                        "DFF PROP chunk is not SND",
                    ));
                }
                let mut p = body + 4;
                for _ in 0..MAX_DFF_CHUNKS {
                    if p + 12 > end {
                        break;
                    }
                    reader.seek(SeekFrom::Start(p)).map_err(|e| {
                        LekisError::new(ErrorCode::Io, format!("seek dff prop: {e}"))
                    })?;
                    let sc = read_exact_arr::<_, 12>(reader)?;
                    let ssize = u64::from_be_bytes(sc[4..12].try_into().unwrap_or([0; 8]));
                    let sbody = p + 12;
                    let Some(send) = sbody.checked_add(ssize).filter(|&e| e <= end) else {
                        return Err(LekisError::new(ErrorCode::Decode, "truncated DFF subchunk"));
                    };
                    match &sc[0..4] {
                        b"FS  " if ssize >= 4 => {
                            let fs = u32::from_be_bytes(read_exact_arr::<_, 4>(reader)?);
                            check_dsd_rate(fs)?;
                            rate = Some(fs);
                        }
                        b"CHNL" if ssize >= 2 => {
                            let n = u16::from_be_bytes(read_exact_arr::<_, 2>(reader)?);
                            if !(1..=6).contains(&n) {
                                return Err(LekisError::new(
                                    ErrorCode::Decode,
                                    format!("invalid DFF channels {n}"),
                                ));
                            }
                            channels = Some(n);
                        }
                        b"CMPR" if ssize >= 4 => {
                            let tag = read_exact_arr::<_, 4>(reader)?;
                            if &tag == b"DST " {
                                return Err(LekisError::new(
                                    ErrorCode::Unsupported,
                                    "DST-compressed DSDIFF is not supported",
                                ));
                            }
                            if &tag != b"DSD " {
                                return Err(LekisError::new(
                                    ErrorCode::Unsupported,
                                    "unsupported DFF compression",
                                ));
                            }
                            have_cmpr = true;
                        }
                        _ => {}
                    }
                    p = (send + (ssize & 1)).min(end);
                }
                pos = end;
            }
            _ => {
                let Some(end) = end else {
                    return Err(LekisError::new(ErrorCode::Decode, "truncated DFF chunk"));
                };
                pos = end;
            }
        }
        if pos & 1 == 1 && pos < form_end {
            pos += 1;
        }
    }
    Err(LekisError::new(
        ErrorCode::Decode,
        "DSDIFF file has no DSD audio chunk",
    ))
}

/// DSD 实时解码器（支持 O(1) 字节偏移 seek、32× PCM 抽取与 DoP 24-bit 直出）。
pub struct DsdAudioDecoder<R: Read + Seek + Send> {
    stream: DirectDsdStream<R>,
    dsd_info: DsdStreamInfo,
    decimators: Vec<Decimator>,
    props: AudioProps,
    /// 32× 抽取后的 PCM 格式（DSD64 → 88.2 kHz）。
    pcm: PcmFormat,
    /// DoP 封装格式（DSD64 → 176.4 kHz / 24-bit）。
    dop_pcm: PcmFormat,
    /// 当前是否处于 DoP 输出模式（仅由会话在独占比特完美打开成功后激活）。
    dop_active: bool,
    /// DoP 交替标记相位：`false` → `0x05`，`true` → `0xFA`。
    dop_marker_phase: bool,
    /// DoP 模式下单次读取残留的奇数字节（每声道最多 1 字节）。
    dop_carry: Vec<Option<u8>>,
    duration_ms: Option<u64>,
    total_pcm_frames: u64,
    emitted_pcm_frames: u64,
    skip_pcm_frames: u64,
    dsd_bufs: Vec<Vec<u8>>,
    pcm_ch_bufs: Vec<Vec<f64>>,
    eof: bool,
    flushed: bool,
}

impl<R: Read + Seek + Send> DsdAudioDecoder<R> {
    /// 打开一个 DSF 或 DFF 字节流（默认 32× PCM 抽取模式，可按需启用 DoP）。
    pub fn open(reader: R) -> Result<Self> {
        let stream = DirectDsdStream::open(reader)?;
        let info = stream.info();
        if info.sample_rate == 0 || info.channels == 0 {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "dsd header has zero sample rate or channels",
            ));
        }
        // Decimator(Hz88200) 是固定 32× 抽取：
        // DSD64 (2.8224 MHz) → 88.2 kHz, DSD128 → 176.4 kHz, DSD256 → 352.8 kHz,
        // 48k×64 (3.072 MHz) → 96 kHz。
        let decimation = PcmRate::Hz88200.decimation(); // 32
        let pcm_rate = (u64::from(info.sample_rate) / decimation).max(1) as u32;
        // DoP v1.1：每帧封装 16 bit DSD（2 字节），容器采样率 = DSD 采样率 / 16。
        let dop_rate = (u64::from(info.sample_rate) / 16).max(1) as u32;
        let total_pcm_frames = info.samples.div_ceil(decimation);
        let duration_ms = if info.samples > 0 {
            Some(info.samples.saturating_mul(1_000) / u64::from(info.sample_rate))
        } else {
            None
        };
        let channels = info.channels;
        let decimators = build_decimators(channels)?;
        let props = AudioProps {
            codec: Codec::Dsd,
            sample_rate: info.sample_rate,
            bit_depth: Some(1),
            channels: channels.min(255) as u8,
            bitrate_kbps: Some(
                (u64::from(info.sample_rate).saturating_mul(u64::from(channels)) / 1_000) as u32,
            ),
        };
        let pcm = PcmFormat {
            sample_rate: pcm_rate,
            channels,
        };
        let dop_pcm = PcmFormat {
            sample_rate: dop_rate,
            channels,
        };
        let nch = usize::from(channels);
        Ok(Self {
            stream,
            dsd_info: info,
            decimators,
            props,
            pcm,
            dop_pcm,
            dop_active: false,
            dop_marker_phase: false,
            dop_carry: vec![None; nch],
            duration_ms,
            total_pcm_frames,
            emitted_pcm_frames: 0,
            skip_pcm_frames: 0,
            dsd_bufs: vec![Vec::with_capacity(READ_BYTES_PER_CH); nch],
            pcm_ch_bufs: vec![Vec::with_capacity(READ_BYTES_PER_CH); nch],
            eof: false,
            flushed: false,
        })
    }

    /// 是否已启用 DoP（DSD over PCM）模式。
    pub fn is_dop_active(&self) -> bool {
        self.dop_active
    }

    /// 解码下一批每声道 f64 样本（仍在 2^26 网格上），返回实际帧数。
    fn decode_block_grid(&mut self) -> Result<usize> {
        if self.eof || self.emitted_pcm_frames >= self.total_pcm_frames {
            self.eof = true;
            return Ok(0);
        }
        let nch = usize::from(self.pcm.channels);
        loop {
            for b in &mut self.dsd_bufs {
                b.clear();
            }
            for b in &mut self.pcm_ch_bufs {
                b.clear();
            }
            let read_bytes = self
                .stream
                .read_bytes(READ_BYTES_PER_CH, &mut self.dsd_bufs)?;
            if read_bytes > 0 {
                for ch in 0..nch {
                    self.decimators[ch].push(&self.dsd_bufs[ch], &mut self.pcm_ch_bufs[ch]);
                }
            } else if !self.flushed {
                self.flushed = true;
                let idle = [IDLE; FLUSH_IDLE_BYTES];
                for ch in 0..nch {
                    self.decimators[ch].push(&idle, &mut self.pcm_ch_bufs[ch]);
                }
            } else {
                self.eof = true;
                return Ok(0);
            }

            let frames = self.pcm_ch_bufs.iter().map(Vec::len).min().unwrap_or(0);
            if frames == 0 {
                if self.flushed {
                    self.eof = true;
                    return Ok(0);
                }
                continue;
            }
            return Ok(frames);
        }
    }

    /// 按 DoP v1.1 规范把原始 DSD 字节封装成 24-bit 左对齐 `i32` 帧。
    ///
    /// 每帧所有声道共用同一个交替标记字节（`0x05` / `0xFA`），随后各承载 2 字节（16 bit）
    /// MSB-first DSD 比特流：`((marker << 24) | (b0 << 16) | (b1 << 8)) as i32`。
    fn decode_next_dop(&mut self, out: &mut Vec<i32>) -> Result<bool> {
        if self.eof {
            return Ok(false);
        }
        let nch = usize::from(self.dop_pcm.channels);
        for (ch, buf) in self.dsd_bufs.iter_mut().enumerate().take(nch) {
            buf.clear();
            if let Some(carry) = self.dop_carry[ch].take() {
                buf.push(carry);
            }
        }
        let read_bytes = self
            .stream
            .read_bytes(READ_BYTES_PER_CH, &mut self.dsd_bufs)?;
        let avail_bytes = self
            .dsd_bufs
            .iter()
            .take(nch)
            .map(Vec::len)
            .min()
            .unwrap_or(0);
        if avail_bytes == 0 {
            self.eof = true;
            return Ok(false);
        }

        let mut pair_count = avail_bytes / 2;
        if avail_bytes % 2 == 1 {
            if read_bytes == 0 || self.stream.byte_pos_per_ch >= self.stream.total_bytes_per_ch {
                // 文件尾剩 1 个奇数字节：补 1 字节 DSD 静音模式 `0x69` 凑齐最后一帧。
                for buf in self.dsd_bufs.iter_mut().take(nch) {
                    buf.push(IDLE);
                }
                pair_count += 1;
            } else {
                for ch in 0..nch {
                    self.dop_carry[ch] = Some(self.dsd_bufs[ch][avail_bytes - 1]);
                }
            }
        }
        if pair_count == 0 {
            self.eof = true;
            return Ok(false);
        }

        out.reserve(pair_count * nch);
        for frame in 0..pair_count {
            let marker = if self.dop_marker_phase {
                DOP_MARKER_B
            } else {
                DOP_MARKER_A
            };
            self.dop_marker_phase = !self.dop_marker_phase;
            let idx = frame * 2;
            for ch_buf in self.dsd_bufs.iter().take(nch) {
                let b0 = ch_buf[idx];
                let b1 = ch_buf[idx + 1];
                let word = (u32::from(marker) << 24) | (u32::from(b0) << 16) | (u32::from(b1) << 8);
                out.push(word as i32);
            }
        }
        Ok(true)
    }
}

fn build_decimators(channels: u16) -> Result<Vec<Decimator>> {
    let mut out = Vec::with_capacity(usize::from(channels));
    for _ in 0..channels {
        out.push(
            Decimator::new(PcmRate::Hz88200, Cutoff::Standard)
                .map_err(|e| LekisError::internal(format!("dsd decimator init: {e}")))?,
        );
    }
    Ok(out)
}

impl<R: Read + Seek + Send> Decoder for DsdAudioDecoder<R> {
    fn props(&self) -> &AudioProps {
        &self.props
    }

    fn format(&self) -> PcmFormat {
        if self.dop_active {
            self.dop_pcm
        } else {
            self.pcm
        }
    }

    fn duration_ms(&self) -> Option<u64> {
        self.duration_ms
    }

    fn decode_next(&mut self, out: &mut Vec<f32>) -> Result<bool> {
        let nch = usize::from(self.pcm.channels);
        loop {
            let frames = self.decode_block_grid()?;
            if frames == 0 {
                return Ok(false);
            }
            let skip = (self.skip_pcm_frames as usize).min(frames);
            self.skip_pcm_frames = self.skip_pcm_frames.saturating_sub(skip as u64);
            let remaining = self
                .total_pcm_frames
                .saturating_sub(self.emitted_pcm_frames) as usize;
            let usable = (frames - skip).min(remaining);
            if usable == 0 {
                if remaining == 0 {
                    self.eof = true;
                    return Ok(false);
                }
                continue;
            }
            out.reserve(usable * nch);
            // DSD 基准电平比 PCM 低 6 dB（SACD 规范）；用 +6 dB（2×）补偿回常规响度并限幅到 [-1, 1]。
            let scale = GRID_TO_UNIT * 2.0;
            #[allow(clippy::needless_range_loop)]
            for i in skip..skip + usable {
                for ch_buf in self.pcm_ch_bufs.iter().take(nch) {
                    let s = (ch_buf[i] * scale).clamp(-1.0, 1.0) as f32;
                    out.push(s);
                }
            }
            self.emitted_pcm_frames += usable as u64;
            if self.emitted_pcm_frames >= self.total_pcm_frames {
                self.eof = true;
            }
            return Ok(true);
        }
    }

    fn seek(&mut self, position_ms: u64) -> Result<u64> {
        let requested = match self.duration_ms {
            Some(total) => position_ms.min(total),
            None => position_ms,
        };
        if self.dop_active {
            let total_dop_frames = self.dsd_info.samples.div_ceil(16);
            let target_dop_frame = (requested.saturating_mul(u64::from(self.dop_pcm.sample_rate))
                / 1_000)
                .min(total_dop_frames);
            let target_dsd_byte = target_dop_frame.saturating_mul(2);
            self.stream.seek_byte_per_ch(target_dsd_byte)?;
            self.dop_marker_phase = false;
            self.dop_carry.fill(None);
            self.eof = false;
            self.flushed = false;
            let actual_ms =
                target_dop_frame.saturating_mul(1_000) / u64::from(self.dop_pcm.sample_rate);
            return Ok(actual_ms);
        }

        let target_pcm_frame = (requested.saturating_mul(u64::from(self.pcm.sample_rate)) / 1_000)
            .min(self.total_pcm_frames);
        // 32 DSD bits = 4 bytes per PCM frame；留 256 字节 FIR 预热窗口，直接 O(1) 定位到目标偏移！
        let target_dsd_bytes = target_pcm_frame.saturating_mul(4);
        let warmup_bytes = target_dsd_bytes.min(256);
        let seek_byte = target_dsd_bytes - warmup_bytes;

        self.stream.seek_byte_per_ch(seek_byte)?;
        self.decimators = build_decimators(self.pcm.channels)?;
        self.eof = false;
        self.flushed = false;
        self.skip_pcm_frames = warmup_bytes / 4;
        self.emitted_pcm_frames = target_pcm_frame;
        let actual_ms = target_pcm_frame.saturating_mul(1_000) / u64::from(self.pcm.sample_rate);
        Ok(actual_ms)
    }

    fn native_format(&self) -> Option<NativeSampleFormat> {
        Some(NativeSampleFormat::Int { bits: 24 })
    }

    fn dop_format(&self) -> Option<PcmFormat> {
        Some(self.dop_pcm)
    }

    fn enable_dop(&mut self) -> bool {
        self.dop_active = true;
        self.dop_marker_phase = false;
        self.dop_carry.fill(None);
        true
    }

    fn decode_next_native(&mut self, out: &mut Vec<i32>) -> Result<bool> {
        if self.dop_active {
            return self.decode_next_dop(out);
        }
        let nch = usize::from(self.pcm.channels);
        let mut q_ch: Vec<Vec<i32>> = vec![Vec::new(); nch];
        loop {
            let frames = self.decode_block_grid()?;
            if frames == 0 {
                return Ok(false);
            }
            let skip = (self.skip_pcm_frames as usize).min(frames);
            self.skip_pcm_frames = self.skip_pcm_frames.saturating_sub(skip as u64);
            let remaining = self
                .total_pcm_frames
                .saturating_sub(self.emitted_pcm_frames) as usize;
            let usable = (frames - skip).min(remaining);
            if usable == 0 {
                if remaining == 0 {
                    self.eof = true;
                    return Ok(false);
                }
                continue;
            }
            let gain = decimator::db_to_linear(6.0);
            for (ch, q_buf) in q_ch.iter_mut().enumerate().take(nch) {
                q_buf.clear();
                decimator::quantise(&self.pcm_ch_bufs[ch][skip..skip + usable], gain, q_buf);
            }
            out.reserve(usable * nch);
            #[allow(clippy::needless_range_loop)]
            for i in 0..usable {
                for ch_buf in &q_ch {
                    // 24-bit 有符号整数左对齐到高 24 位（PLY-05）。
                    out.push(ch_buf[i].wrapping_shl(8));
                }
            }
            self.emitted_pcm_frames += usable as u64;
            if self.emitted_pcm_frames >= self.total_pcm_frames {
                self.eof = true;
            }
            return Ok(true);
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use dsd2pcm::dff::DffWriter;
    use dsd2pcm::dsf::DsfWriter;
    use dsd2pcm::io::DsdWrite;
    use std::io::Cursor;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::Arc;

    struct CountingReader {
        inner: Cursor<Vec<u8>>,
        bytes_read: Arc<AtomicU64>,
    }

    impl Read for CountingReader {
        fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
            let n = self.inner.read(buf)?;
            self.bytes_read.fetch_add(n as u64, Ordering::Relaxed);
            Ok(n)
        }
    }

    impl Seek for CountingReader {
        fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
            self.inner.seek(pos)
        }
    }

    fn make_dsf_bytes(bytes_per_ch: usize) -> Vec<u8> {
        let mut cur = Cursor::new(Vec::new());
        let mut writer = DsfWriter::new(&mut cur, 2, 2_822_400, None).unwrap();
        let data = vec![vec![0x69u8; bytes_per_ch]; 2];
        writer.write_bytes(&data).unwrap();
        writer.finish((bytes_per_ch as u64) * 8).unwrap();
        cur.into_inner()
    }

    fn make_dff_bytes(bytes_per_ch: usize) -> Vec<u8> {
        let mut cur = Cursor::new(Vec::new());
        let mut writer = DffWriter::new(&mut cur, 2, 2_822_400).unwrap();
        let data = vec![vec![0x69u8; bytes_per_ch]; 2];
        writer.write_bytes(&data).unwrap();
        writer.finish((bytes_per_ch as u64) * 8).unwrap();
        cur.into_inner()
    }

    #[test]
    fn decodes_dsf_and_dff_to_88200_pcm() {
        for bytes in [make_dsf_bytes(8_192), make_dff_bytes(8_192)] {
            let mut dec = DsdAudioDecoder::open(Cursor::new(bytes)).unwrap();
            assert_eq!(dec.props().codec, Codec::Dsd);
            assert_eq!(
                dec.format(),
                PcmFormat {
                    sample_rate: 88_200,
                    channels: 2
                }
            );
            let mut out = Vec::new();
            while dec.decode_next(&mut out).unwrap() {}
            // 8192 bytes * 8 bits / 32 decimation = 2048 PCM frames * 2 channels = 4096 samples
            assert_eq!(out.len(), 4_096);
            // Idle pattern 0x69 decimates to near-zero silence
            assert!(out.iter().all(|s| s.abs() < 0.01));

            // Seek midway
            let actual = dec.seek(10).unwrap();
            assert!((actual as i64 - 10).abs() <= 2);
            let mut tail = Vec::new();
            while dec.decode_next(&mut tail).unwrap() {}
            assert!(!tail.is_empty());
            assert!(tail.len() < 4_096);
        }
    }

    /// 大文件直接 seek 到末尾附近：必须 O(1) 按字节偏移定位，不能线性读取前缀。
    #[test]
    fn direct_byte_offset_seek_skips_prefix_for_dsf_and_dff() {
        // 320 KiB / ch ≈ 0.93s @ DSD64 (总音频 ~640 KiB)
        for (name, bytes) in [
            ("dsf", make_dsf_bytes(320 * 1024)),
            ("dff", make_dff_bytes(320 * 1024)),
        ] {
            let counter = Arc::new(AtomicU64::new(0));
            let reader = CountingReader {
                inner: Cursor::new(bytes),
                bytes_read: counter.clone(),
            };
            let mut dec = DsdAudioDecoder::open(reader).unwrap();
            let after_open = counter.load(Ordering::Relaxed);
            assert!(
                after_open < 4_096,
                "{name}: open read too much ({after_open})"
            );

            // 跳到 850 ms（约文件 92% 位置）并读一块。
            let actual = dec.seek(850).unwrap();
            assert!((actual as i64 - 850).abs() <= 5);
            let mut out = Vec::new();
            assert!(dec.decode_next(&mut out).unwrap());
            assert!(!out.is_empty());

            let total_read = counter.load(Ordering::Relaxed);
            assert!(
                total_read < 48 * 1024,
                "{name}: direct seek should not scan prefix, read {total_read} bytes"
            );
        }
    }

    /// DoP 模式必须输出 176.4 kHz 24-bit 左对齐帧，高字节严格交替 0x05 / 0xFA，载荷为原始 DSD 字节。
    #[test]
    fn dop_packs_alternating_markers_and_raw_dsd_bytes() {
        let mut cur = Cursor::new(Vec::new());
        let mut writer = DsfWriter::new(&mut cur, 2, 2_822_400, None).unwrap();
        let ch0 = vec![0x12u8, 0x34, 0x56, 0x78];
        let ch1 = vec![0x9Au8, 0xBC, 0xDE, 0xF0];
        writer.write_bytes(&[ch0, ch1]).unwrap();
        writer.finish(4 * 8).unwrap();

        let mut dec = DsdAudioDecoder::open(Cursor::new(cur.into_inner())).unwrap();
        assert_eq!(
            dec.dop_format(),
            Some(PcmFormat {
                sample_rate: 176_400,
                channels: 2
            })
        );
        assert!(dec.enable_dop());
        assert!(dec.is_dop_active());
        assert_eq!(dec.format().sample_rate, 176_400);

        let mut out = Vec::new();
        assert!(dec.decode_next_native(&mut out).unwrap());
        assert_eq!(out.len(), 4); // 2 DoP frames * 2 channels
                                  // Frame 0: marker 0x05
        assert_eq!(out[0] as u32, 0x05_12_34_00);
        assert_eq!(out[1] as u32, 0x05_9A_BC_00);
        // Frame 1: marker 0xFA
        assert_eq!(out[2] as u32, 0xFA_56_78_00);
        assert_eq!(out[3] as u32, 0xFA_DE_F0_00);
    }
}
