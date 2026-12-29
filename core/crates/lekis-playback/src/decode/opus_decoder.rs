//! 纯 Rust Opus 解码器适配器（基于 `rusty-opus`，RFC 6716 / RFC 7845 / RFC 8251）。
//!
//! 直接实现 symphonia 0.6 的 [`AudioDecoder`] 特征，从而让 Ogg-Opus（`.opus`）、
//! WebM/MKV-Opus、MP4-Opus、CAF-Opus 与 HTTP/VFS 分块流全部获得原生无 C 依赖的
//! 解码、精确 seek、无缝裁切（`pre_skip` / `trim_start` / `trim_end`）和 `OpusHead`
//! 输出增益补偿（RFC 7845 §5.1）。

use rusty_opus::multistream::{ChannelLayout, OpusMSDecoder};
use rusty_opus::OpusDecoder;
use symphonia::core::audio::{
    AsGenericAudioBufferRef, AudioBuffer, AudioMut, AudioSpec, Channels, GenericAudioBufferRef,
};
use symphonia::core::codecs::audio::well_known::CODEC_ID_OPUS;
use symphonia::core::codecs::audio::{
    AudioCodecParameters, AudioDecoder, AudioDecoderOptions, FinalizeResult,
};
use symphonia::core::codecs::CodecInfo;
use symphonia::core::errors::{decode_error, unsupported_error, Result as SymResult};
use symphonia::core::packet::PacketRef;

/// Opus 标准内部采样率（RFC 6716 / RFC 7845：所有 Opus 音频均以 48 kHz 输出）。
const OPUS_SAMPLE_RATE: u32 = 48_000;

/// 单个 Opus 包在 48 kHz 下的最大每声道帧数（120 ms = 5760 帧，RFC 6716 §3.2.5）。
const MAX_OPUS_FRAME_SAMPLES: usize = 5_760;

static OPUS_CODEC_INFO: CodecInfo = CodecInfo {
    short_name: "opus",
    long_name: "Opus (pure Rust via rusty-opus)",
    profiles: &[],
};

/// 单流（单声道 / 立体声）或多流（环绕声 mapping family 1 / 255）解码器内核。
enum OpusBackend {
    Single(Box<OpusDecoder>),
    Multi(OpusMSDecoder),
}

/// 供 `reset()` 重建解码器使用的配置快照。
#[derive(Clone)]
enum OpusBackendConfig {
    Single { channels: usize },
    Multi { layout: ChannelLayout },
}

impl OpusBackendConfig {
    fn instantiate(&self) -> SymResult<OpusBackend> {
        match self {
            Self::Single { channels } => OpusDecoder::new(OPUS_SAMPLE_RATE as i32, *channels)
                .map(|dec| OpusBackend::Single(Box::new(dec)))
                .map_err(|_| symphonia::core::errors::Error::DecodeError("opus: init failed")),
            Self::Multi { layout } => {
                OpusMSDecoder::with_layout(OPUS_SAMPLE_RATE as i32, layout.clone())
                    .map(OpusBackend::Multi)
                    .map_err(|_| {
                        symphonia::core::errors::Error::DecodeError("opus: multistream init failed")
                    })
            }
        }
    }
}

/// 包装 `rusty-opus` 的 symphonia [`AudioDecoder`] 实现。
pub struct RustyOpusAudioDecoder {
    opts: AudioDecoderOptions,
    params: AudioCodecParameters,
    config: OpusBackendConfig,
    backend: OpusBackend,
    channels: usize,
    /// 来自 `OpusHead` 字节 10..12 的初始编码器延迟（48 kHz 样本数）。
    /// 当容器 demuxer（如 symphonia Ogg / MP4）未写入 `Packet::trim_start` 时由解码器裁切。
    pre_skip: usize,
    /// 当前流起点尚未裁切完的 `pre_skip` 样本数。
    remaining_pre_skip: usize,
    /// `reset()` 之后等待首个数据包（用于判断 seek 回流起点 `pts == 0` 时重新裁切 `pre_skip`）。
    awaiting_first_packet_after_reset: bool,
    /// 来自 `OpusHead` 字节 16..18（Q7.8 dB）的线性输出增益。
    output_gain: f32,
    /// 解码交错样本复用缓冲。
    interleaved: Vec<f32>,
    /// 输出平面音频缓冲（按 symphonia 规范）。
    buf: AudioBuffer<f32>,
}

impl RustyOpusAudioDecoder {
    /// 根据 symphonia 容器探测出的 [`AudioCodecParameters`] 创建纯 Rust Opus 解码器。
    pub fn try_new(params: &AudioCodecParameters, opts: &AudioDecoderOptions) -> SymResult<Self> {
        if params.codec != CODEC_ID_OPUS {
            return unsupported_error("opus: codec id is not OPUS");
        }

        let extra = params.extra_data.as_deref();
        let parsed = extra.and_then(parse_opus_head);

        let (channels, pre_skip, output_gain, config) = if let Some(head) = parsed {
            let cfg = if head.mapping_family == 0 && (1..=2).contains(&head.channels) {
                OpusBackendConfig::Single {
                    channels: head.channels,
                }
            } else if let Some(raw) = extra {
                let layout = ChannelLayout::from_opus_head(raw).map_err(|_| {
                    symphonia::core::errors::Error::Unsupported(
                        "opus: unsupported channel mapping in OpusHead",
                    )
                })?;
                OpusBackendConfig::Multi { layout }
            } else {
                return unsupported_error("opus: missing OpusHead for multistream layout");
            };
            (
                head.channels,
                usize::from(head.pre_skip),
                head.output_gain_linear,
                cfg,
            )
        } else {
            // 非 Ogg 容器（如部分 Matroska / MP4 变体）可能未附带完整 OpusHead：
            // 退回 codec_params 声道数构造单声道 / 立体声解码器。
            let ch = params
                .channels
                .as_ref()
                .map(|c| c.count())
                .filter(|&c| c > 0)
                .unwrap_or(2);
            if !(1..=2).contains(&ch) {
                return unsupported_error(
                    "opus: multichannel stream without OpusHead is unsupported",
                );
            }
            (ch, 0, 1.0, OpusBackendConfig::Single { channels: ch })
        };

        let backend = config.instantiate()?;

        let sym_channels = params
            .channels
            .clone()
            .filter(|c| c.count() == channels)
            .unwrap_or(Channels::Discrete(channels as u16));

        let mut updated_params = params.clone();
        updated_params
            .with_sample_rate(OPUS_SAMPLE_RATE)
            .with_channels(sym_channels.clone());

        let spec = AudioSpec::new(OPUS_SAMPLE_RATE, sym_channels);
        let buf = AudioBuffer::new(spec, MAX_OPUS_FRAME_SAMPLES);
        let interleaved = vec![0.0f32; MAX_OPUS_FRAME_SAMPLES * channels];

        Ok(Self {
            opts: *opts,
            params: updated_params,
            config,
            backend,
            channels,
            pre_skip,
            remaining_pre_skip: pre_skip,
            awaiting_first_packet_after_reset: false,
            output_gain,
            interleaved,
            buf,
        })
    }

    fn decode_inner(&mut self, packet: &PacketRef<'_>) -> SymResult<()> {
        self.buf.clear();
        let data = packet.data;
        if data.is_empty() {
            return Ok(());
        }

        let needed = MAX_OPUS_FRAME_SAMPLES * self.channels;
        if self.interleaved.len() < needed {
            self.interleaved.resize(needed, 0.0);
        }

        let decoded_frames = match &mut self.backend {
            OpusBackend::Single(dec) => dec
                .decode(
                    data,
                    MAX_OPUS_FRAME_SAMPLES,
                    &mut self.interleaved[..needed],
                )
                .map_err(|_| symphonia::core::errors::Error::DecodeError("opus: decode failed"))?,
            OpusBackend::Multi(dec) => dec
                .decode(
                    data,
                    MAX_OPUS_FRAME_SAMPLES,
                    &mut self.interleaved[..needed],
                )
                .map_err(|_| {
                    symphonia::core::errors::Error::DecodeError("opus: multistream decode failed")
                })?,
        };

        if decoded_frames == 0 {
            return Ok(());
        }

        if decoded_frames > self.buf.capacity() {
            return decode_error("opus: decoded frame exceeds maximum Opus duration");
        }

        self.buf.render_uninit(Some(decoded_frames));
        let gain = self.output_gain;
        let apply_gain = (gain - 1.0).abs() > 1e-6;
        let nch = self.channels;
        for ch in 0..nch {
            let Some(plane) = self.buf.plane_mut(ch) else {
                return decode_error("opus: missing output audio plane");
            };
            if apply_gain {
                for (frame, dst) in plane.iter_mut().enumerate().take(decoded_frames) {
                    let s = self.interleaved[frame * nch + ch] * gain;
                    *dst = if s.is_finite() { s } else { 0.0 };
                }
            } else {
                for (frame, dst) in plane.iter_mut().enumerate().take(decoded_frames) {
                    let s = self.interleaved[frame * nch + ch];
                    *dst = if s.is_finite() { s } else { 0.0 };
                }
            }
        }

        if self.awaiting_first_packet_after_reset {
            self.awaiting_first_packet_after_reset = false;
            if packet.pts.get() == 0 && packet.trim_start.get() == 0 {
                self.remaining_pre_skip = self.pre_skip;
            }
        }

        if self.opts.gapless {
            let pkt_trim_start = packet.trim_start.get() as usize;
            let trim_start = if pkt_trim_start > 0 {
                // demuxer 已显式提供 trim_start，避免与 OpusHead::pre_skip 重复裁切。
                self.remaining_pre_skip = 0;
                pkt_trim_start
            } else if self.remaining_pre_skip > 0 {
                let skip = self.remaining_pre_skip.min(decoded_frames);
                self.remaining_pre_skip -= skip;
                skip
            } else {
                0
            };
            self.buf.trim(trim_start, packet.trim_end.get() as usize);
        }

        Ok(())
    }
}

impl AudioDecoder for RustyOpusAudioDecoder {
    fn reset(&mut self) {
        self.buf.clear();
        self.remaining_pre_skip = 0;
        self.awaiting_first_packet_after_reset = true;
        if let Ok(fresh) = self.config.instantiate() {
            self.backend = fresh;
        }
    }

    fn codec_info(&self) -> &CodecInfo {
        &OPUS_CODEC_INFO
    }

    fn codec_params(&self) -> &AudioCodecParameters {
        &self.params
    }

    fn decode_ref(&mut self, packet: &PacketRef<'_>) -> SymResult<GenericAudioBufferRef<'_>> {
        if let Err(err) = self.decode_inner(packet) {
            self.buf.clear();
            Err(err)
        } else {
            Ok(self.buf.as_generic_audio_buffer_ref())
        }
    }

    fn finalize(&mut self) -> FinalizeResult {
        Default::default()
    }

    fn last_decoded(&self) -> GenericAudioBufferRef<'_> {
        self.buf.as_generic_audio_buffer_ref()
    }
}

struct ParsedOpusHead {
    channels: usize,
    pre_skip: u16,
    output_gain_linear: f32,
    mapping_family: u8,
}

/// 解析 RFC 7845 §5.1 `OpusHead` 或 ISO BMFF `dOps` 识别头。
///
/// `symphonia-format-isomp4` 会把 `b"OpusHead"` 拼在原始 MP4 `dOps` atom（`version == 0`）
/// 前面且不做字节序转换；按 ISO BMFF Opus §4.3.2，`dOps` 中的 `PreSkip`（10..12）与
/// `OutputGain`（16..18）为大端序，而 Ogg/MKV `OpusHead`（`version >= 1`）为小端序。
fn parse_opus_head(buf: &[u8]) -> Option<ParsedOpusHead> {
    if buf.len() < 19 || &buf[0..8] != b"OpusHead" {
        return None;
    }
    let version = buf[8];
    if version > 0x0f {
        return None;
    }
    let channels = usize::from(buf[9]);
    if channels == 0 {
        return None;
    }
    let (pre_skip, output_gain_q78) = if version == 0 {
        (
            u16::from_be_bytes([buf[10], buf[11]]),
            i16::from_be_bytes([buf[16], buf[17]]),
        )
    } else {
        (
            u16::from_le_bytes([buf[10], buf[11]]),
            i16::from_le_bytes([buf[16], buf[17]]),
        )
    };
    let gain_db = f32::from(output_gain_q78) / 256.0;
    let output_gain_linear = 10f32.powf(gain_db / 20.0);
    let mapping_family = buf[18];
    Some(ParsedOpusHead {
        channels,
        pre_skip,
        output_gain_linear,
        mapping_family,
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::parse_opus_head;
    use crate::decode::{Decoder, NativeSampleFormat, PcmFormat, SymphoniaDecoder};
    use lekis_types::Codec;
    use rusty_opus::{Application, OpusEncoder};

    /// RFC 3533 Ogg 页校验用标准多项式 `0x04C11DB7`（无反转 CRC32）。
    fn ogg_crc32(data: &[u8]) -> u32 {
        let mut crc = 0u32;
        for &byte in data {
            crc ^= u32::from(byte) << 24;
            for _ in 0..8 {
                if crc & 0x8000_0000 != 0 {
                    crc = (crc << 1) ^ 0x04C1_1DB7;
                } else {
                    crc <<= 1;
                }
            }
        }
        crc
    }

    /// 构造一个合法的 Ogg 页（支持单包或多包）。
    fn make_ogg_page(
        header_type: u8,
        granule: u64,
        serial: u32,
        seq: u32,
        packets: &[&[u8]],
    ) -> Vec<u8> {
        let mut lacing = Vec::new();
        let mut body_len = 0usize;
        for pkt in packets {
            let mut rem = pkt.len();
            while rem >= 255 {
                lacing.push(255u8);
                rem -= 255;
            }
            lacing.push(rem as u8);
            body_len += pkt.len();
        }
        let mut page = Vec::with_capacity(27 + lacing.len() + body_len);
        page.extend_from_slice(b"OggS");
        page.push(0); // version
        page.push(header_type);
        page.extend_from_slice(&granule.to_le_bytes());
        page.extend_from_slice(&serial.to_le_bytes());
        page.extend_from_slice(&seq.to_le_bytes());
        page.extend_from_slice(&0u32.to_le_bytes()); // CRC placeholder
        page.push(lacing.len() as u8);
        page.extend_from_slice(&lacing);
        for pkt in packets {
            page.extend_from_slice(pkt);
        }
        let crc = ogg_crc32(&page);
        page[22..26].copy_from_slice(&crc.to_le_bytes());
        page
    }

    /// 用 `rusty-opus` 编码一段真实 48 kHz 立体声正弦波并封装成符合 RFC 7845 的 `.opus` 文件。
    fn build_ogg_opus(freq_hz: f32, num_20ms_frames: usize, output_gain_q78: i16) -> Vec<u8> {
        const RATE: usize = 48_000;
        const FRAME: usize = 960; // 20 ms
        const PRE_SKIP: u16 = 312;
        let serial = 0x1234_5678u32;

        let mut head = Vec::with_capacity(19);
        head.extend_from_slice(b"OpusHead");
        head.push(1); // version
        head.push(2); // channels = stereo
        head.extend_from_slice(&PRE_SKIP.to_le_bytes());
        head.extend_from_slice(&(RATE as u32).to_le_bytes());
        head.extend_from_slice(&output_gain_q78.to_le_bytes());
        head.push(0); // mapping family 0

        let mut tags = Vec::new();
        tags.extend_from_slice(b"OpusTags");
        let vendor = b"lekis-test";
        tags.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
        tags.extend_from_slice(vendor);
        tags.extend_from_slice(&0u32.to_le_bytes()); // 0 user comments

        let mut enc = OpusEncoder::new(RATE as i32, 2, Application::Audio).unwrap();
        enc.bitrate_bps = 128_000;

        let mut out = Vec::new();
        out.extend_from_slice(&make_ogg_page(0x02, 0, serial, 0, &[&head]));
        out.extend_from_slice(&make_ogg_page(0x00, 0, serial, 1, &[&tags]));

        let mut granule = 0u64;
        let mut pcm = vec![0.0f32; FRAME * 2];
        let mut pkt = [0u8; 4000];
        for (seq, f) in (2u32..).zip(0..num_20ms_frames) {
            for i in 0..FRAME {
                let sample_idx = f * FRAME + i;
                let s = (2.0 * std::f32::consts::PI * freq_hz * sample_idx as f32 / RATE as f32)
                    .sin()
                    * 0.5;
                pcm[i * 2] = s;
                pcm[i * 2 + 1] = s;
            }
            let len = enc.encode(&pcm, FRAME, &mut pkt).unwrap();
            granule += FRAME as u64;
            let flags = if f + 1 == num_20ms_frames { 0x04 } else { 0x00 };
            out.extend_from_slice(&make_ogg_page(flags, granule, serial, seq, &[&pkt[..len]]));
        }
        out
    }

    #[test]
    fn decodes_and_seeks_real_ogg_opus_stream() {
        // 30 × 20 ms = 600 ms of 440 Hz stereo audio.
        let opus_bytes = build_ogg_opus(440.0, 30, 0);
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(opus_bytes)), Some("opus"))
                .expect("open ogg-opus");

        assert_eq!(dec.props().codec, Codec::Opus);
        assert_eq!(
            dec.format(),
            PcmFormat {
                sample_rate: 48_000,
                channels: 2
            }
        );
        assert_eq!(dec.native_format(), Some(NativeSampleFormat::Float32));
        let dur = dec.duration_ms().expect("opus duration");
        assert!(
            (dur as i64 - 593).abs() <= 20,
            "expected ~593ms after pre_skip, got {dur}ms"
        );

        let mut samples = Vec::new();
        while dec.decode_next(&mut samples).expect("decode opus") {}
        assert!(!samples.is_empty());
        assert!(samples.iter().all(|s| s.is_finite()));
        let peak = samples.iter().fold(0.0f32, |acc, &v| acc.max(v.abs()));
        assert!(
            peak > 0.2,
            "decoded opus should contain audible sine wave, peak={peak}"
        );

        // Seek to midway (~300 ms) and decode remainder.
        let actual = dec.seek(300).expect("seek opus");
        assert!((actual as i64 - 300).abs() <= 25, "actual={actual}");
        let mut tail = Vec::new();
        while dec.decode_next(&mut tail).expect("decode after seek") {}
        assert!(!tail.is_empty());
        assert!(
            tail.len() < samples.len() * 3 / 4,
            "seeked tail {} should be clearly shorter than full {}",
            tail.len(),
            samples.len()
        );
    }

    #[test]
    fn opus_head_output_gain_is_applied() {
        // -6 dB in Q7.8 = -6 * 256 = -1536
        let unity = build_ogg_opus(440.0, 12, 0);
        let atten = build_ogg_opus(440.0, 12, -1536);

        let rms_of = |bytes: Vec<u8>| -> f32 {
            let mut dec =
                SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(bytes)), Some("opus"))
                    .unwrap();
            let mut out = Vec::new();
            while dec.decode_next(&mut out).unwrap() {}
            let mid = &out[out.len() / 2..];
            (mid.iter().map(|s| s * s).sum::<f32>() / mid.len().max(1) as f32).sqrt()
        };

        let r0 = rms_of(unity);
        let r_att = rms_of(atten);
        let db = 20.0 * (r_att / r0.max(1e-6)).log10();
        assert!(
            (db - (-6.0)).abs() < 1.0,
            "expected ~-6 dB output gain, got {db:.2} dB"
        );
    }

    #[test]
    fn parse_opus_head_decodes_mp4_dops_be_and_ogg_le_fields() {
        let make_head = |version: u8, pre_skip: u16, gain_q78: i16| -> Vec<u8> {
            let mut h = Vec::with_capacity(19);
            h.extend_from_slice(b"OpusHead");
            h.push(version);
            h.push(2); // stereo
            if version == 0 {
                h.extend_from_slice(&pre_skip.to_be_bytes());
                h.extend_from_slice(&48_000u32.to_be_bytes());
                h.extend_from_slice(&gain_q78.to_be_bytes());
            } else {
                h.extend_from_slice(&pre_skip.to_le_bytes());
                h.extend_from_slice(&48_000u32.to_le_bytes());
                h.extend_from_slice(&gain_q78.to_le_bytes());
            }
            h.push(0);
            h
        };

        // MP4 dOps (version 0): -0.5 dB = -128 (0xFF80 BE) must NOT parse as -127 dB silence,
        // and +0.49 dB = +125 (0x007D BE) must NOT parse as +125 dB clipping blast.
        let mp4_neg = parse_opus_head(&make_head(0, 312, -128)).unwrap();
        assert_eq!(mp4_neg.pre_skip, 312);
        let expected_neg = 10f32.powf((-128.0 / 256.0) / 20.0);
        assert!(
            (mp4_neg.output_gain_linear - expected_neg).abs() < 1e-5,
            "mp4 -0.5dB gain mismatch: {} vs {expected_neg}",
            mp4_neg.output_gain_linear
        );

        let mp4_pos = parse_opus_head(&make_head(0, 384, 125)).unwrap();
        assert_eq!(mp4_pos.pre_skip, 384);
        let expected_pos = 10f32.powf((125.0 / 256.0) / 20.0);
        assert!(
            (mp4_pos.output_gain_linear - expected_pos).abs() < 1e-5,
            "mp4 +0.49dB gain mismatch: {} vs {expected_pos}",
            mp4_pos.output_gain_linear
        );

        // Ogg/MKV OpusHead (version 1): little-endian pre_skip and output_gain.
        let ogg_neg = parse_opus_head(&make_head(1, 312, -128)).unwrap();
        assert_eq!(ogg_neg.pre_skip, 312);
        assert!((ogg_neg.output_gain_linear - expected_neg).abs() < 1e-5);

        let ogg_pos = parse_opus_head(&make_head(1, 384, 125)).unwrap();
        assert_eq!(ogg_pos.pre_skip, 384);
        assert!((ogg_pos.output_gain_linear - expected_pos).abs() < 1e-5);
    }

    #[test]
    fn ogg_opus_trims_initial_pre_skip_and_handles_seek_to_zero() {
        // 30 × 20 ms = 28,800 raw frames; PRE_SKIP = 312 -> 28,488 valid stereo frames.
        let opus_bytes = build_ogg_opus(440.0, 30, 0);
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(opus_bytes)), Some("opus"))
                .expect("open ogg-opus");

        let mut full = Vec::new();
        while dec.decode_next(&mut full).expect("decode full") {}
        assert_eq!(
            full.len() / 2,
            30 * 960 - 312,
            "Ogg-Opus initial pre_skip (312 samples) must be trimmed"
        );

        // Seeking back to 0 ms must also trim pre_skip cleanly.
        let pos = dec.seek(0).expect("seek to 0");
        assert_eq!(pos, 0);
        let mut replay = Vec::new();
        while dec.decode_next(&mut replay).expect("decode replay") {}
        assert_eq!(
            replay.len() / 2,
            30 * 960 - 312,
            "Ogg-Opus seek to 0 ms must still trim pre_skip"
        );
    }
}
