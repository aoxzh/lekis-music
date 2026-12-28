//! 基于 symphonia 的 [`Decoder`] 实现。
//!
//! 支持的容器/编码取决于 symphonia 启用的 feature（workspace 里是 `features = ["all"]`）：
//! MP3、AAC（ADTS / MP4）、ALAC、FLAC、WAV、AIFF、OGG Vorbis、CAF、MKV 等。
//!
//! **关于无缝播放（PLY-01）**：MP3/AAC 的编码器延迟和尾部填充由 demuxer 写进
//! `Packet::trim_start` / `Packet::trim_end`，symphonia 的解码器在 `gapless = true`（默认）
//! 时会在每个包上自动裁掉这些帧（见 symphonia-bundle-mp3 的 `decoder.rs`）。
//! 所以我们不需要自己算 LAME 延迟，只要别关掉 gapless。

use super::opus_decoder::RustyOpusAudioDecoder;
use super::{Decoder, NativeSampleFormat, PcmFormat};
use lekis_types::{AudioProps, Codec, ErrorCode, LekisError, Result};
use symphonia::core::audio::sample::SampleFormat;
use symphonia::core::audio::GenericAudioBufferRef;
use symphonia::core::codecs::audio::well_known as codec_ids;
use symphonia::core::codecs::audio::{AudioCodecParameters, AudioDecoder, AudioDecoderOptions};
use symphonia::core::errors::{Error as SymError, SeekErrorKind};
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, FormatReader, SeekMode, SeekTo, TrackType};
use symphonia::core::io::{MediaSource, MediaSourceStream, MediaSourceStreamOptions};
use symphonia::core::meta::MetadataOptions;
use symphonia::core::units::{Time, TimeBase, Timestamp};

/// symphonia 解码器。
pub struct SymphoniaDecoder {
    format: Box<dyn FormatReader>,
    decoder: Box<dyn AudioDecoder>,
    track_id: u32,
    /// 曲目时间基，用于把 duration / seek 结果换算成毫秒。
    time_base: Option<TimeBase>,
    /// 已输出的总样本数（= 帧数 × 声道数）。
    samples_out: u64,
    /// seek 之后需要丢掉前导帧直到到达该目标时间戳（按 `packet.pts + packet.trim_start`
    /// 精确换算，避免双裁 LAME `enc_delay` 或误计 Vorbis 首包静音帧）。
    seek_target_ts: Option<Timestamp>,
    /// 防御性记录上一包的 `first_valid_ts`，防止异常容器 PTS 不递增时死循环丢包。
    seek_prev_pkt_ts: Option<Timestamp>,
    /// 是否远端流（VFS / HTTP，不预构建 seek 索引；远端 MP3 使用 `SeekMode::Coarse` 避免从 0 线性扫包）。
    is_remote: bool,
    pcm: PcmFormat,
    props: AudioProps,
    duration_ms: Option<u64>,
    /// 复用缓冲区，避免每包都分配。
    scratch: Vec<f32>,
    /// 比特完美链路用的复用缓冲区（左对齐 i32 / f32 位模式）。
    scratch_native: Vec<i32>,
    /// 浮点源走比特完美链路时的 f32 中转缓冲。
    scratch_float: Vec<f32>,
    /// 原生样本格式（PLY-05）。
    native: Option<NativeSampleFormat>,
    eof: bool,
}

/// 一次解码要往哪里写。
enum Sink<'a> {
    /// 共享模式链路：f32 交错样本。
    F32(&'a mut Vec<f32>),
    /// 比特完美链路：左对齐 i32（整数源）或 f32 位模式（浮点源）。
    Native(&'a mut Vec<i32>, NativeSampleFormat),
}

impl SymphoniaDecoder {
    /// 从本地文件打开（本地文件可快速随机读，启用 `prebuild_seek_index = true`）。
    pub fn open_file(file: std::fs::File, extension: Option<&str>) -> Result<Self> {
        let byte_len = file.metadata().ok().map(|m| m.len());
        Self::open_boxed(Box::new(file), extension, None, byte_len, true)
    }

    /// 从任意 symphonia 媒体源打开（默认按本地快速可寻址源处理）。
    pub fn open_source(
        source: Box<dyn MediaSource + Send + Sync>,
        extension: Option<&str>,
    ) -> Result<Self> {
        Self::open_source_with_mime(source, extension, None)
    }

    /// 从任意 symphonia 媒体源打开，并附带可选 MIME 类型提示（例如 HTTP `Content-Type`）。
    pub fn open_source_with_mime(
        source: Box<dyn MediaSource + Send + Sync>,
        extension: Option<&str>,
        mime_type: Option<&str>,
    ) -> Result<Self> {
        Self::open_source_with_options(source, extension, mime_type, true)
    }

    /// 从任意 symphonia 媒体源打开，显式控制是否预构建完整 seek 索引。
    ///
    /// 本地文件传 `true`（毫秒级完成，拖动进度条不卡顿）；NAS / HTTP 等远端流应传 `false`，
    /// 避免在打开阶段扫描整轨文件拉高首播延迟与网络流量。
    pub fn open_source_with_options(
        source: Box<dyn MediaSource + Send + Sync>,
        extension: Option<&str>,
        mime_type: Option<&str>,
        prebuild_seek_index: bool,
    ) -> Result<Self> {
        let byte_len = source.byte_len();
        Self::open_boxed(source, extension, mime_type, byte_len, prebuild_seek_index)
    }

    fn open_boxed(
        source: Box<dyn MediaSource + Send + Sync>,
        extension: Option<&str>,
        mime_type: Option<&str>,
        byte_len: Option<u64>,
        prebuild_seek_index: bool,
    ) -> Result<Self> {
        let mss = MediaSourceStream::new(source, MediaSourceStreamOptions::default());
        let mut hint = Hint::new();
        if let Some(ext) = extension {
            hint.with_extension(ext);
        }
        if let Some(mime) = mime_type.filter(|m| is_audio_mime_hint(m)) {
            hint.mime_type(mime);
        }
        // 仅对本地快速随机访问源预建 seek 索引；远端 VFS / HTTP 流避免开播全文件扫描（PLY-08）。
        let mut fmt_opts = FormatOptions::default();
        fmt_opts.prebuild_seek_index = prebuild_seek_index;

        let format = symphonia::default::get_probe()
            .probe(&hint, mss, fmt_opts, MetadataOptions::default())
            .map_err(|e| {
                let msg = match mime_type {
                    Some(ct) => format!("probe failed (content-type={ct}): {e}"),
                    None => format!("probe failed: {e}"),
                };
                LekisError::new(ErrorCode::Decode, msg)
            })?;

        let (track_id, codec_params, time_base, track_duration, num_frames) = {
            let track = format
                .default_track(TrackType::Audio)
                .ok_or_else(|| LekisError::new(ErrorCode::Decode, "no audio track found"))?;
            let params = track
                .codec_params
                .as_ref()
                .and_then(|p| p.audio())
                .ok_or_else(|| {
                    LekisError::new(ErrorCode::Decode, "audio track has no codec parameters")
                })?
                .clone();
            (
                track.id,
                params,
                track.time_base,
                track.duration,
                track.num_frames,
            )
        };

        // gapless = true（默认）：按 Packet 的 trim 信息裁掉 MP3/AAC 的编码器延迟和填充。
        let decoder = make_symphonia_decoder(&codec_params)?;

        // 解码器初始化时会解析编码专属头（如 AAC 的 esds / AudioSpecificConfig），
        // 修正容器头里与实际解码输出不一致的采样率或声道数（例如喜马拉雅等 HE-AAC
        // 播客的 mp4a 盒声明 44.1 kHz，而 AAC-LC 核心解码实际输出 22.05 kHz）。
        // 必须优先使用解码器修正后的参数，避免重采样器按错误速率导致 2× 倍速和失真。
        let effective_params = decoder.codec_params();
        let sample_rate = effective_params
            .sample_rate
            .or(codec_params.sample_rate)
            .unwrap_or(44_100);
        let channels = effective_params
            .channels
            .as_ref()
            .or(codec_params.channels.as_ref())
            .map(|c| c.count())
            .filter(|c| *c > 0)
            .unwrap_or(2) as u16;
        let duration_ms = track_duration_ms(track_duration, time_base, num_frames, sample_rate);

        let native = native_format_of(effective_params).or_else(|| native_format_of(&codec_params));

        let props = AudioProps {
            codec: map_codec(effective_params),
            sample_rate,
            bit_depth: effective_params
                .bits_per_sample
                .or(codec_params.bits_per_sample)
                .and_then(|b| u8::try_from(b).ok()),
            channels: channels.min(255) as u8,
            // 容器里没有平均码率字段：用「文件大小 / 时长」估算（VBR 时是平均值）。
            bitrate_kbps: estimate_bitrate(byte_len, duration_ms),
        };

        Ok(Self {
            format,
            decoder,
            track_id,
            time_base,
            samples_out: 0,
            seek_target_ts: None,
            seek_prev_pkt_ts: None,
            is_remote: !prebuild_seek_index,
            pcm: PcmFormat {
                sample_rate,
                channels,
            },
            props,
            duration_ms,
            scratch: Vec::new(),
            scratch_native: Vec::new(),
            scratch_float: Vec::new(),
            native,
            eof: false,
        })
    }

    /// 已输出的样本数（帧数 × 声道）。
    pub fn samples_out(&self) -> u64 {
        self.samples_out
    }

    /// 解码下一个包，按 `sink` 要求的表示写出去。
    fn decode_into(&mut self, sink: Sink<'_>) -> Result<bool> {
        if self.eof {
            return Ok(false);
        }
        loop {
            let packet = match self.format.next_packet() {
                Ok(Some(packet)) => packet,
                Ok(None) => {
                    self.eof = true;
                    return Ok(false);
                }
                Err(SymError::ResetRequired) => {
                    // 链式 OGG 之类：当作结尾处理（symphonia 官方示例也这么说）。
                    self.eof = true;
                    return Ok(false);
                }
                Err(SymError::IoError(e)) => {
                    return Err(LekisError::new(
                        ErrorCode::Io,
                        format!("read packet failed: {e}"),
                    ))
                }
                Err(e) => {
                    tracing::debug!(target: "playback::decode", error = %e, "format error, treating as end of stream");
                    self.eof = true;
                    return Ok(false);
                }
            };
            if packet.track_id != self.track_id {
                continue;
            }
            match self.decoder.decode(&packet) {
                Ok(decoded) => {
                    if decoded.frames() == 0 {
                        continue;
                    }
                    // 借用冲突：decoded 借了 self.decoder，所以先把需要的字段拆出来。
                    let spec_rate = decoded.spec().rate();
                    let spec_channels = decoded.spec().channels().count();
                    let total = decoded.samples_interleaved();
                    match &sink {
                        Sink::F32(_) => {
                            self.scratch.resize(total, 0.0);
                            decoded.copy_to_slice_interleaved(self.scratch.as_mut_slice());
                        }
                        Sink::Native(_, native) => {
                            self.scratch_native.resize(total, 0);
                            copy_native(
                                &decoded,
                                *native,
                                &mut self.scratch_native,
                                &mut self.scratch_float,
                            );
                        }
                    }
                    if spec_rate > 0
                        && spec_channels > 0
                        && (spec_rate != self.pcm.sample_rate
                            || spec_channels != self.pcm.channels as usize)
                    {
                        self.pcm.sample_rate = spec_rate;
                        self.pcm.channels = spec_channels.min(255) as u16;
                        self.props.sample_rate = spec_rate;
                        self.props.channels = (self.pcm.channels.min(255)) as u8;
                    }
                    let mut start = 0usize;
                    if let Some(target_ts) = self.seek_target_ts {
                        let first_valid_ts = packet.pts.saturating_add(packet.trim_start);
                        if self
                            .seek_prev_pkt_ts
                            .is_some_and(|prev| first_valid_ts <= prev)
                        {
                            // 容器 PTS 未递增时停止丢包，防止异常流丢空整轨。
                            self.seek_target_ts = None;
                            self.seek_prev_pkt_ts = None;
                        } else if first_valid_ts >= target_ts {
                            self.seek_target_ts = None;
                            self.seek_prev_pkt_ts = None;
                        } else if let Some(tb) = self.time_base {
                            let per_frame = usize::from(self.pcm.channels.max(1));
                            let decoded_frames = (total / per_frame) as u64;
                            let delta_ticks =
                                i128::from(target_ts.get()) - i128::from(first_valid_ts.get());
                            let numer = i128::from(tb.numer.get());
                            let denom = i128::from(tb.denom.get());
                            let rate = i128::from(self.pcm.sample_rate.max(1));
                            let skip_f_i128 =
                                (delta_ticks.saturating_mul(numer).saturating_mul(rate)
                                    + denom / 2)
                                    / denom;
                            let skip_f = u64::try_from(skip_f_i128.max(0)).unwrap_or(u64::MAX);
                            if skip_f >= decoded_frames {
                                self.seek_prev_pkt_ts = Some(first_valid_ts);
                                continue;
                            }
                            self.seek_target_ts = None;
                            self.seek_prev_pkt_ts = None;
                            start = (skip_f as usize).saturating_mul(per_frame).min(total);
                        } else {
                            self.seek_target_ts = None;
                            self.seek_prev_pkt_ts = None;
                        }
                    }
                    match sink {
                        Sink::F32(out) => out.extend_from_slice(&self.scratch[start..]),
                        Sink::Native(out, _) => {
                            out.extend_from_slice(&self.scratch_native[start..]);
                        }
                    }
                    self.samples_out += (total - start) as u64;
                    return Ok(true);
                }
                Err(SymError::DecodeError(_)) | Err(SymError::IoError(_)) => {
                    // 坏包跳过（symphonia 官方示例同样的处理）。
                    continue;
                }
                Err(e) => {
                    tracing::debug!(target: "playback::decode", error = %e, "decoder error, treating as end of stream");
                    self.eof = true;
                    return Ok(false);
                }
            }
        }
    }
}

/// 仅向 symphonia 传递有意义的媒体 MIME 提示，过滤掉 `application/octet-stream` 等泛化类型。
fn is_audio_mime_hint(mime: &str) -> bool {
    mime.starts_with("audio/") || mime.starts_with("video/") || mime == "application/ogg"
}

/// 把一包解码结果按原生格式拷出来（比特完美链路）。
///
/// - 整数源：symphonia 的整数 → i32 转换全是无损的**左移**（i16 `<< 16`、i24 `<< 8`，
///   无符号先减偏置），FLAC 解码器本身就输出左对齐的 i32。所以这里得到的是左对齐 i32，
///   有效位以下全是零。
/// - 浮点源：f32 原样拷贝，再取位模式。
fn copy_native(
    decoded: &GenericAudioBufferRef<'_>,
    native: NativeSampleFormat,
    out: &mut [i32],
    float_scratch: &mut Vec<f32>,
) {
    match native {
        NativeSampleFormat::Int { .. } => decoded.copy_to_slice_interleaved::<i32, _>(out),
        NativeSampleFormat::Float32 => {
            float_scratch.resize(out.len(), 0.0);
            decoded.copy_to_slice_interleaved::<f32, _>(float_scratch.as_mut_slice());
            for (dst, src) in out.iter_mut().zip(float_scratch.iter()) {
                *dst = src.to_bits() as i32;
            }
        }
    }
}

/// 根据编码参数推断原生样本格式。`None` = 不支持比特完美（f64、未知编码）。
fn native_format_of(params: &AudioCodecParameters) -> Option<NativeSampleFormat> {
    let declared_bits = params
        .bits_per_sample
        .and_then(|b| u8::try_from(b).ok())
        .filter(|b| (1..=32).contains(b));
    if let Some(format) = params.sample_format {
        let width = match format {
            SampleFormat::U8 | SampleFormat::S8 => 8,
            SampleFormat::U16 | SampleFormat::S16 => 16,
            SampleFormat::U24 | SampleFormat::S24 => 24,
            SampleFormat::U32 | SampleFormat::S32 => 32,
            SampleFormat::F32 => return Some(NativeSampleFormat::Float32),
            SampleFormat::F64 => return None,
        };
        let bits = declared_bits.map(|b| b.min(width)).unwrap_or(width);
        return Some(NativeSampleFormat::Int { bits });
    }
    let id = params.codec;
    if id == codec_ids::CODEC_ID_PCM_F32LE
        || id == codec_ids::CODEC_ID_PCM_F32BE
        || id == codec_ids::CODEC_ID_PCM_F32LE_PLANAR
        || id == codec_ids::CODEC_ID_PCM_F32BE_PLANAR
    {
        return Some(NativeSampleFormat::Float32);
    }
    if id == codec_ids::CODEC_ID_PCM_F64LE
        || id == codec_ids::CODEC_ID_PCM_F64BE
        || id == codec_ids::CODEC_ID_PCM_F64LE_PLANAR
        || id == codec_ids::CODEC_ID_PCM_F64BE_PLANAR
    {
        return None;
    }
    // 无损整数编码：位深来自 STREAMINFO / 容器头。
    let lossless_int = id == codec_ids::CODEC_ID_FLAC
        || id == codec_ids::CODEC_ID_ALAC
        || id == codec_ids::CODEC_ID_WAVPACK
        || id == codec_ids::CODEC_ID_MONKEYS_AUDIO
        || id == codec_ids::CODEC_ID_TTA
        || is_pcm(id);
    if lossless_int {
        return declared_bits.map(|bits| NativeSampleFormat::Int { bits });
    }
    // 有损编码（MP3 / AAC / Vorbis / Opus）：解码器输出就是 f32，这里的"比特完美"
    // 指的是解码结果原样送到设备，不再经过任何处理。
    if id == codec_ids::CODEC_ID_MP1
        || id == codec_ids::CODEC_ID_MP2
        || id == codec_ids::CODEC_ID_MP3
        || id == codec_ids::CODEC_ID_AAC
        || id == codec_ids::CODEC_ID_VORBIS
        || id == codec_ids::CODEC_ID_OPUS
    {
        return Some(NativeSampleFormat::Float32);
    }
    None
}

impl Decoder for SymphoniaDecoder {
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
        self.decode_into(Sink::F32(out))
    }

    fn native_format(&self) -> Option<NativeSampleFormat> {
        self.native
    }

    fn decode_next_native(&mut self, out: &mut Vec<i32>) -> Result<bool> {
        let Some(native) = self.native else {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                "this stream has no bit-perfect sample format",
            ));
        };
        self.decode_into(Sink::Native(out, native))
    }

    fn seek(&mut self, position_ms: u64) -> Result<u64> {
        // 跳转到曲目末尾或超出总时长时直接短路置 EOF：
        // FLAC / MP4 / MP3 demuxer 对 `ts == num_frames` 会报 OutOfRange / UnexpectedEof
        //（FLAC 还会把 reader 停在 EOF 导致后续无法恢复）。
        if let Some(total) = self.duration_ms {
            if position_ms >= total {
                self.eof = true;
                self.seek_target_ts = None;
                self.seek_prev_pkt_ts = None;
                self.samples_out = total
                    .saturating_mul(u64::from(self.pcm.sample_rate))
                    .saturating_mul(u64::from(self.pcm.channels))
                    / 1000;
                return Ok(total);
            }
        }
        let requested = position_ms;
        let target_nanos = i128::from(requested).saturating_mul(1_000_000);
        let Some(target_time) = Time::try_from_nanos_i128(target_nanos) else {
            return Err(LekisError::invalid(format!(
                "seek target {requested} ms out of range"
            )));
        };

        // RFC 7845 §4.7：Opus seek 后需要提前 80 ms 预热 LPC/MDCT 状态，再丢弃前导帧到目标点。
        const OPUS_SEEK_PREROLL_MS: u64 = 80;
        let seek_ms = if self.props.codec == Codec::Opus {
            requested.saturating_sub(OPUS_SEEK_PREROLL_MS)
        } else {
            requested
        };
        let seek_nanos = i128::from(seek_ms).saturating_mul(1_000_000);
        let Some(seek_time) = Time::try_from_nanos_i128(seek_nanos) else {
            return Err(LekisError::invalid(format!(
                "seek target {seek_ms} ms out of range"
            )));
        };

        // 远端 MP3 无内置 seek 表：Accurate 会倒回字节 0 线性扫包，改用 Coarse 避免大流量卡顿。
        let seek_mode = if self.is_remote && self.props.codec == Codec::Mp3 {
            SeekMode::Coarse
        } else {
            SeekMode::Accurate
        };

        let seeked = match self.format.seek(
            seek_mode,
            SeekTo::Time {
                time: seek_time,
                track_id: Some(self.track_id),
            },
        ) {
            Ok(seeked) => seeked,
            Err(SymError::SeekError(SeekErrorKind::Unseekable))
                if seek_mode == SeekMode::Coarse =>
            {
                self.format
                    .seek(
                        SeekMode::Accurate,
                        SeekTo::Time {
                            time: seek_time,
                            track_id: Some(self.track_id),
                        },
                    )
                    .map_err(|e| LekisError::new(ErrorCode::Decode, format!("seek failed: {e}")))?
            }
            Err(e) => {
                return Err(LekisError::new(
                    ErrorCode::Decode,
                    format!("seek failed: {e}"),
                ))
            }
        };

        self.decoder.reset();
        self.eof = false;
        self.seek_prev_pkt_ts = None;

        // 目标时间戳以用户请求的 `requested` 为准（Opus 预热 seek 的 `required_ts` 是提前 80 ms 的）。
        let target_ts = if self.props.codec == Codec::Opus {
            self.time_base
                .and_then(|tb| tb.calc_timestamp(target_time))
                .unwrap_or(seeked.required_ts)
        } else {
            seeked.required_ts
        };

        // 若实际落点超过目标（如 FLAC 过冲或 Coarse seek），如实汇报 actual_ms；
        // 若落在目标之前，记下 `seek_target_ts` 在 `decode_into` 里按包时间戳精确裁切。
        let actual_ms = if seeked.actual_ts > target_ts {
            self.seek_target_ts = None;
            match self.time_base {
                Some(tb) => {
                    let ms = tb.calc_time_saturating(seeked.actual_ts).as_millis();
                    let clamped = u64::try_from(ms.max(0)).unwrap_or(requested);
                    match self.duration_ms {
                        Some(total) => clamped.min(total),
                        None => clamped,
                    }
                }
                None => requested,
            }
        } else if seeked.actual_ts < target_ts && self.time_base.is_some() {
            self.seek_target_ts = Some(target_ts);
            requested
        } else {
            self.seek_target_ts = None;
            requested
        };

        self.samples_out = actual_ms
            .saturating_mul(u64::from(self.pcm.sample_rate))
            .saturating_mul(u64::from(self.pcm.channels))
            / 1000;
        Ok(actual_ms)
    }
}

/// 创建 symphonia 音频解码器：
/// - `CODEC_ID_OPUS` 路由至纯 Rust [`RustyOpusAudioDecoder`]（symphonia 0.6 默认不内置 Opus）；
/// - 显式层级信令的 HE-AAC（AOT=5 SBR / AOT=29 PS）若被拒绝，回退剥离外壳以 AAC-LC 核心解码。
fn make_symphonia_decoder(codec_params: &AudioCodecParameters) -> Result<Box<dyn AudioDecoder>> {
    let opts = AudioDecoderOptions::default();
    if codec_params.codec == codec_ids::CODEC_ID_OPUS {
        return RustyOpusAudioDecoder::try_new(codec_params, &opts)
            .map(|dec| Box::new(dec) as Box<dyn AudioDecoder>)
            .map_err(|e| LekisError::new(ErrorCode::Decode, format!("opus decoder init: {e}")));
    }
    let registry = symphonia::default::get_codecs();
    match registry.make_audio_decoder(codec_params, &opts) {
        Ok(decoder) => Ok(decoder),
        Err(first_err) => {
            if codec_params.codec == codec_ids::CODEC_ID_AAC {
                if let Some((lc_asc, core_rate)) = codec_params
                    .extra_data
                    .as_deref()
                    .and_then(extract_he_aac_core_asc)
                {
                    let mut fallback = codec_params.clone();
                    fallback.extra_data = Some(lc_asc.to_vec().into_boxed_slice());
                    fallback.sample_rate = Some(core_rate);
                    if let Ok(decoder) = registry.make_audio_decoder(&fallback, &opts) {
                        tracing::info!(
                            target: "playback::decode",
                            core_rate,
                            "decoded explicit HE-AAC stream via AAC-LC core fallback"
                        );
                        return Ok(decoder);
                    }
                }
            }
            Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("unsupported codec {:?}: {first_err}", codec_params.codec),
            ))
        }
    }
}

/// 从显式层级信令的 HE-AAC（`audioObjectType` 为 5=SBR 或 29=PS）的 `AudioSpecificConfig`
/// 中提取 2 字节 AAC-LC 核心配置及核心采样率。
fn extract_he_aac_core_asc(asc: &[u8]) -> Option<([u8; 2], u32)> {
    const RATES: [u32; 13] = [
        96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025,
        8_000, 7_350,
    ];
    let mut bit_pos = 0usize;
    let read_bits = |pos: &mut usize, count: usize| -> Option<u32> {
        if *pos + count > asc.len() * 8 {
            return None;
        }
        let mut val = 0u32;
        for _ in 0..count {
            let byte = asc[*pos / 8];
            let bit = (byte >> (7 - (*pos % 8))) & 1;
            val = (val << 1) | u32::from(bit);
            *pos += 1;
        }
        Some(val)
    };
    let read_aot = |pos: &mut usize| -> Option<u32> {
        let aot = read_bits(pos, 5)?;
        if aot == 31 {
            Some(32 + read_bits(pos, 6)?)
        } else {
            Some(aot)
        }
    };

    let aot = read_aot(&mut bit_pos)?;
    if aot != 5 && aot != 29 {
        return None;
    }
    let sfi = read_bits(&mut bit_pos, 4)?;
    if sfi >= 13 {
        return None;
    }
    let core_rate = RATES[sfi as usize];
    let ch = read_bits(&mut bit_pos, 4)?;
    if !(1..=2).contains(&ch) {
        return None;
    }
    let ext_sfi = read_bits(&mut bit_pos, 4)?;
    if ext_sfi == 15 {
        let _ = read_bits(&mut bit_pos, 24)?;
    }
    let base_aot = read_aot(&mut bit_pos)?;
    if base_aot != 2 {
        return None;
    }
    // AAC-LC (2) + core samplingFrequencyIndex + core channelConfiguration + 3-bit GASpecificConfig(0)
    let b0 = ((2u8) << 3) | (((sfi as u8) >> 1) & 0x07);
    let b1 = (((sfi as u8) & 0x01) << 7) | (((ch as u8) & 0x0f) << 3);
    Some(([b0, b1], core_rate))
}

/// 从 `Track` 的时长信息推毫秒数。
fn track_duration_ms(
    duration: Option<symphonia::core::units::Duration>,
    time_base: Option<TimeBase>,
    num_frames: Option<u64>,
    sample_rate: u32,
) -> Option<u64> {
    if let (Some(dur), Some(tb)) = (duration, time_base) {
        let time = tb.calc_duration(dur)?;
        let ms = time.as_millis();
        if ms > 0 {
            return Some(ms as u64);
        }
    }
    // 退路：帧数 ÷ 采样率。
    if let Some(frames) = num_frames {
        if sample_rate > 0 {
            return Some(frames.saturating_mul(1000) / u64::from(sample_rate));
        }
    }
    None
}

/// 用文件大小和时长估算平均码率（kbps）。
fn estimate_bitrate(byte_len: Option<u64>, duration_ms: Option<u64>) -> Option<u32> {
    let len = byte_len?;
    let ms = duration_ms?;
    if ms == 0 {
        return None;
    }
    // bits / second / 1000 = bytes * 8 * 1000 / ms / 1000
    let kbps = len.saturating_mul(8) / ms.max(1);
    u32::try_from(kbps).ok().filter(|v| *v > 0)
}

/// symphonia 的编码 ID → 领域里的 [`Codec`]。
fn map_codec(params: &AudioCodecParameters) -> Codec {
    let id = params.codec;
    if id == codec_ids::CODEC_ID_MP1
        || id == codec_ids::CODEC_ID_MP2
        || id == codec_ids::CODEC_ID_MP3
    {
        return Codec::Mp3;
    }
    if id == codec_ids::CODEC_ID_AAC {
        return Codec::Aac;
    }
    if id == codec_ids::CODEC_ID_ALAC {
        return Codec::Alac;
    }
    if id == codec_ids::CODEC_ID_FLAC {
        return Codec::Flac;
    }
    if id == codec_ids::CODEC_ID_VORBIS {
        return Codec::Vorbis;
    }
    if id == codec_ids::CODEC_ID_OPUS {
        return Codec::Opus;
    }
    if id == codec_ids::CODEC_ID_WAVPACK {
        return Codec::WavPack;
    }
    if id == codec_ids::CODEC_ID_MONKEYS_AUDIO {
        return Codec::Ape;
    }
    if id == codec_ids::CODEC_ID_TTA {
        return Codec::Tta;
    }
    // PCM 家族：WAV / AIFF 都是它，具体容器看不出来，统一报 Wav（AIFF 由扩展名区分）。
    if is_pcm(id) {
        return Codec::Wav;
    }
    Codec::Other(format!("{:?}", params.codec))
}

fn is_pcm(id: symphonia::core::codecs::audio::AudioCodecId) -> bool {
    // AudioCodecId 的内部值是私有的，没有转 u32 的公开 API，所以只能逐个比对已注册的 PCM 常量。
    const PCM_IDS: &[symphonia::core::codecs::audio::AudioCodecId] = &[
        codec_ids::CODEC_ID_PCM_S32LE,
        codec_ids::CODEC_ID_PCM_S32LE_PLANAR,
        codec_ids::CODEC_ID_PCM_S32BE,
        codec_ids::CODEC_ID_PCM_S32BE_PLANAR,
        codec_ids::CODEC_ID_PCM_S24LE,
        codec_ids::CODEC_ID_PCM_S24LE_PLANAR,
        codec_ids::CODEC_ID_PCM_S24BE,
        codec_ids::CODEC_ID_PCM_S24BE_PLANAR,
        codec_ids::CODEC_ID_PCM_S16LE,
        codec_ids::CODEC_ID_PCM_S16LE_PLANAR,
        codec_ids::CODEC_ID_PCM_S16BE,
        codec_ids::CODEC_ID_PCM_S16BE_PLANAR,
        codec_ids::CODEC_ID_PCM_S8,
        codec_ids::CODEC_ID_PCM_S8_PLANAR,
        codec_ids::CODEC_ID_PCM_U32LE,
        codec_ids::CODEC_ID_PCM_U32LE_PLANAR,
        codec_ids::CODEC_ID_PCM_U32BE,
        codec_ids::CODEC_ID_PCM_U32BE_PLANAR,
        codec_ids::CODEC_ID_PCM_U24LE,
        codec_ids::CODEC_ID_PCM_U24LE_PLANAR,
        codec_ids::CODEC_ID_PCM_U24BE,
        codec_ids::CODEC_ID_PCM_U24BE_PLANAR,
        codec_ids::CODEC_ID_PCM_U16LE,
        codec_ids::CODEC_ID_PCM_U16LE_PLANAR,
        codec_ids::CODEC_ID_PCM_U16BE,
        codec_ids::CODEC_ID_PCM_U16BE_PLANAR,
        codec_ids::CODEC_ID_PCM_U8,
        codec_ids::CODEC_ID_PCM_U8_PLANAR,
        codec_ids::CODEC_ID_PCM_F32LE,
        codec_ids::CODEC_ID_PCM_F32LE_PLANAR,
        codec_ids::CODEC_ID_PCM_F32BE,
        codec_ids::CODEC_ID_PCM_F32BE_PLANAR,
        codec_ids::CODEC_ID_PCM_F64LE,
        codec_ids::CODEC_ID_PCM_F64LE_PLANAR,
        codec_ids::CODEC_ID_PCM_F64BE,
        codec_ids::CODEC_ID_PCM_F64BE_PLANAR,
        codec_ids::CODEC_ID_PCM_ALAW,
        codec_ids::CODEC_ID_PCM_MULAW,
    ];
    PCM_IDS.contains(&id)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
pub(crate) mod tests {
    use super::*;
    use crate::decode::Decoder;

    /// 生成一个最小但合法的 16-bit PCM WAV：RIFF 头 + fmt + data。
    pub(crate) fn wav_bytes(sample_rate: u32, channels: u16, frames: usize) -> Vec<u8> {
        let bits = 16u16;
        let block_align = channels * bits / 8;
        let data_len = (frames as u32) * u32::from(block_align);
        let mut buf = Vec::with_capacity(44 + data_len as usize);
        buf.extend_from_slice(b"RIFF");
        buf.extend_from_slice(&(36 + data_len).to_le_bytes());
        buf.extend_from_slice(b"WAVE");
        buf.extend_from_slice(b"fmt ");
        buf.extend_from_slice(&16u32.to_le_bytes()); // fmt 块长度
        buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
        buf.extend_from_slice(&channels.to_le_bytes());
        buf.extend_from_slice(&sample_rate.to_le_bytes());
        buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes()); // byte rate
        buf.extend_from_slice(&block_align.to_le_bytes());
        buf.extend_from_slice(&bits.to_le_bytes());
        buf.extend_from_slice(b"data");
        buf.extend_from_slice(&data_len.to_le_bytes());
        // 采样值：左声道从 0 递增的锯齿，右声道取反，便于校验顺序。
        for i in 0..frames {
            let v = ((i % 1000) as i32 * 32 - 16_000) as i16;
            for ch in 0..channels {
                let s = if ch % 2 == 0 { v } else { v.wrapping_neg() };
                buf.extend_from_slice(&s.to_le_bytes());
            }
        }
        buf
    }

    /// 生成一个最小但合法的 24-bit PCM WAV（每样本 3 字节 packed）。
    pub(crate) fn wav_bytes_24(sample_rate: u32, channels: u16, frames: usize) -> Vec<u8> {
        let bits = 24u16;
        let block_align = channels * bits / 8;
        let data_len = (frames as u32) * u32::from(block_align);
        let mut buf = Vec::with_capacity(44 + data_len as usize);
        buf.extend_from_slice(b"RIFF");
        buf.extend_from_slice(&(36 + data_len).to_le_bytes());
        buf.extend_from_slice(b"WAVE");
        buf.extend_from_slice(b"fmt ");
        buf.extend_from_slice(&16u32.to_le_bytes());
        buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
        buf.extend_from_slice(&channels.to_le_bytes());
        buf.extend_from_slice(&sample_rate.to_le_bytes());
        buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes());
        buf.extend_from_slice(&block_align.to_le_bytes());
        buf.extend_from_slice(&bits.to_le_bytes());
        buf.extend_from_slice(b"data");
        buf.extend_from_slice(&data_len.to_le_bytes());
        for i in 0..frames {
            let v = (i as i32 % 1_000) - 500;
            for ch in 0..channels {
                let s = if ch % 2 == 0 { v } else { -v };
                buf.extend_from_slice(&s.to_le_bytes()[..3]);
            }
        }
        buf
    }

    /// 生成一个最小但合法的 32-bit float WAV（IEEE float，format tag 3）。
    pub(crate) fn wav_bytes_f32(sample_rate: u32, channels: u16, values: &[f32]) -> Vec<u8> {
        let bits = 32u16;
        let block_align = channels * bits / 8;
        let frames = values.len() / usize::from(channels);
        let data_len = (frames as u32) * u32::from(block_align);
        let mut buf = Vec::with_capacity(44 + data_len as usize);
        buf.extend_from_slice(b"RIFF");
        buf.extend_from_slice(&(36 + data_len).to_le_bytes());
        buf.extend_from_slice(b"WAVE");
        buf.extend_from_slice(b"fmt ");
        buf.extend_from_slice(&16u32.to_le_bytes());
        buf.extend_from_slice(&3u16.to_le_bytes()); // IEEE float
        buf.extend_from_slice(&channels.to_le_bytes());
        buf.extend_from_slice(&sample_rate.to_le_bytes());
        buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes());
        buf.extend_from_slice(&block_align.to_le_bytes());
        buf.extend_from_slice(&bits.to_le_bytes());
        buf.extend_from_slice(b"data");
        buf.extend_from_slice(&data_len.to_le_bytes());
        for value in values {
            buf.extend_from_slice(&value.to_le_bytes());
        }
        buf
    }

    #[test]
    fn decodes_generated_wav() {
        let rate = 44_100;
        let channels = 2u16;
        let frames = 4_410; // 0.1 秒
        let bytes = wav_bytes(rate, channels, frames);
        let cursor = std::io::Cursor::new(bytes);
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(cursor), Some("wav")).expect("wav 应该能打开");
        assert_eq!(
            dec.format(),
            PcmFormat {
                sample_rate: rate,
                channels
            }
        );
        assert_eq!(dec.props().codec, Codec::Wav);
        let dur = dec.duration_ms().expect("wav 有时长");
        assert!((dur as i64 - 100).abs() <= 2, "duration = {dur}");

        let mut out = Vec::new();
        let mut blocks = 0;
        while dec.decode_next(&mut out).expect("decode") {
            blocks += 1;
            if blocks > 10_000 {
                break;
            }
        }
        assert_eq!(
            out.len(),
            frames * usize::from(channels),
            "样本数必须等于帧数 × 声道"
        );
        // 第一帧：左声道是 -16000/32768（负），右声道取反（正）。
        assert!(out[0] < 0.0, "left = {}", out[0]);
        assert!(out[1] > 0.0, "right = {}", out[1]);
        assert!((out[0] + out[1]).abs() < 1e-6);
        // 全部样本都在 [-1, 1]。
        assert!(out.iter().all(|s| s.abs() <= 1.0));
    }

    /// 比特完美链路：16 bit WAV 必须解成左对齐 i32（低 16 位为零），
    /// 打包回 16 bit 后与原始 WAV 字节完全一致。
    #[test]
    fn decodes_native_i16_left_aligned() {
        use crate::output::bitperfect::{pack_into, NativePacking};

        let bytes = wav_bytes(44_100, 2, 1_000);
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(bytes)), Some("wav"))
                .expect("open wav");
        assert_eq!(
            dec.native_format(),
            Some(NativeSampleFormat::Int { bits: 16 })
        );

        let mut out = Vec::new();
        assert!(dec.decode_next_native(&mut out).expect("native decode"));
        assert!(out.len() >= 2);
        assert_eq!(out[0], i32::from(-16_000i16) << 16);
        assert_eq!(out[1], i32::from(16_000i16) << 16);
        assert_eq!(out[0] & 0xffff, 0, "16 bit 样本必须左对齐");
        assert_eq!(out[1] & 0xffff, 0, "16 bit 样本必须左对齐");

        let mut packed = [0u8; 2];
        assert_eq!(pack_into(&out[..1], NativePacking::Int16, &mut packed), 2);
        assert_eq!(packed, (-16_000i16).to_le_bytes());
    }

    #[test]
    fn decodes_native_i24_left_aligned() {
        use crate::output::bitperfect::{pack_into, NativePacking};

        let bytes = wav_bytes_24(96_000, 2, 500);
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(bytes)), Some("wav"))
                .expect("open 24-bit wav");
        assert_eq!(
            dec.native_format(),
            Some(NativeSampleFormat::Int { bits: 24 })
        );

        let mut out = Vec::new();
        assert!(dec.decode_next_native(&mut out).expect("native decode"));
        assert!(out.len() >= 2);
        let left = -500i32;
        let right = 500i32;
        assert_eq!(out[0], left << 8, "24 bit 样本必须左对齐");
        assert_eq!(out[1], right << 8, "24 bit 样本必须左对齐");

        // packed 容器：取左对齐 i32 的高 3 字节，等于原始 WAV 的 3 字节。
        let mut packed = [0u8; 3];
        assert_eq!(
            pack_into(&out[..1], NativePacking::Int24Packed, &mut packed),
            3
        );
        assert_eq!(packed, left.to_le_bytes()[..3]);
        // 24-in-32 容器：整个 i32 原样写出。
        let mut in32 = [0u8; 4];
        assert_eq!(pack_into(&out[..1], NativePacking::Int24In32, &mut in32), 4);
        assert_eq!(in32, out[0].to_le_bytes());
    }

    /// 浮点源必须原样保留 f32 位模式（包括 -0.0），到设备前只做字节打包。
    #[test]
    fn preserves_native_f32_bit_patterns() {
        use crate::output::bitperfect::{pack_into, NativePacking};

        let values = [0.5f32, -0.25, 0.0, -0.0, 1.0, -1.0];
        let bytes = wav_bytes_f32(48_000, 2, &values);
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(bytes)), Some("wav"))
                .expect("open float wav");
        assert_eq!(dec.native_format(), Some(NativeSampleFormat::Float32));

        let mut out = Vec::new();
        assert!(dec.decode_next_native(&mut out).expect("native decode"));
        assert_eq!(out.len(), values.len());
        for (dst, src) in out.iter().zip(values) {
            assert_eq!(*dst, src.to_bits() as i32, "f32 位模式被改写：{src}");
        }

        let mut packed = [0u8; 24];
        assert_eq!(
            pack_into(&out, NativePacking::Float32, &mut packed),
            values.len() * 4
        );
        for (chunk, src) in packed.chunks_exact(4).zip(values) {
            assert_eq!(chunk, src.to_bits().to_le_bytes());
        }
    }

    #[test]
    fn seek_lands_on_requested_frame() {
        let rate = 8_000;
        let channels = 2u16;
        let frames = 8_000; // 1 秒
        let bytes = wav_bytes(rate, channels, frames);
        let mut dec = SymphoniaDecoder::open_source(
            Box::new(std::io::Cursor::new(bytes.clone())),
            Some("wav"),
        )
        .expect("open wav");
        let actual = dec.seek(500).expect("seek to 500ms");
        assert!((actual as i64 - 500).abs() <= 20, "actual = {actual}");

        let mut out = Vec::new();
        assert!(dec.decode_next(&mut out).expect("decode after seek"));
        assert!(!out.is_empty());
        // 500ms 落在第 4000 帧：锯齿值应该是 (4000 % 1000)*32 - 16000 = -16000。
        // 换算成 f32 后约 -0.488。
        let expected = (-16_000f32) / 32_768.0;
        assert!(
            (out[0] - expected).abs() < 0.01,
            "first sample after seek = {}, expected ≈ {}",
            out[0],
            expected
        );
        // seek 之后样本数应该只剩一半左右。
        let mut total = out.len();
        while dec.decode_next(&mut out).expect("decode") {
            total = out.len();
        }
        let remaining = total / usize::from(channels);
        assert!(
            (3_900..=4_100).contains(&remaining),
            "remaining frames = {remaining}"
        );
    }

    /// 喜马拉雅等 HE-AAC 播客的 mp4a 容器声明 44.1 kHz，但 esds AudioSpecificConfig
    /// （`13 90 56 e5 a0`）里的 AAC-LC 核心采样率是 22.05 kHz。
    /// `make_symphonia_decoder` 必须以解码器修正后的 22.05 kHz 为准，避免 2× 倍速失真。
    #[test]
    fn he_aac_backwards_compatible_uses_decoder_core_sample_rate() {
        let mut params = AudioCodecParameters::new();
        params
            .for_codec(codec_ids::CODEC_ID_AAC)
            .with_sample_rate(44_100)
            .with_extra_data(vec![0x13, 0x90, 0x56, 0xe5, 0xa0].into_boxed_slice());
        let decoder = make_symphonia_decoder(&params).expect("he-aac backwards-compatible opens");
        assert_eq!(decoder.codec_params().sample_rate, Some(22_050));
        assert_eq!(
            decoder.codec_params().channels.as_ref().map(|c| c.count()),
            Some(2)
        );
    }

    /// 显式层级信令的 HE-AAC（AOT=5 SBR, core 22.05 kHz stereo, ext 44.1 kHz, base AAC-LC）
    /// 应自动剥离 SBR 外壳并按 22.05 kHz 核心流正常构造解码器。
    #[test]
    fn explicit_he_aac_sbr_falls_back_to_aac_lc_core() {
        // 5b AOT=5 (00101), 4b sfi=7 (0111 -> 22050), 4b ch=2 (0010),
        // 4b ext_sfi=4 (0100 -> 44100), 5b base_aot=2 (00010), 2b pad (00)
        // Bits: 00101_011 | 1_0010_010 | 0_00010_00 = 0x2B, 0x92, 0x08
        let explicit_sbr = [0x2Bu8, 0x92, 0x08];
        let (core_asc, core_rate) =
            extract_he_aac_core_asc(&explicit_sbr).expect("extract explicit HE-AAC core");
        assert_eq!(core_rate, 22_050);
        assert_eq!(core_asc, [0x13, 0x90]);

        let mut params = AudioCodecParameters::new();
        params
            .for_codec(codec_ids::CODEC_ID_AAC)
            .with_sample_rate(44_100)
            .with_extra_data(explicit_sbr.to_vec().into_boxed_slice());
        let decoder = make_symphonia_decoder(&params).expect("explicit HE-AAC fallback opens");
        assert_eq!(decoder.codec_params().sample_rate, Some(22_050));
        assert_eq!(
            decoder.codec_params().channels.as_ref().map(|c| c.count()),
            Some(2)
        );
    }

    #[test]
    fn seek_at_or_past_duration_short_circuits_to_eof_without_error() {
        let bytes = wav_bytes(44_100, 2, 44_100); // exact 1000 ms
        let mut dec =
            SymphoniaDecoder::open_source(Box::new(std::io::Cursor::new(bytes)), Some("wav"))
                .expect("open wav");
        let total = dec.duration_ms().expect("wav duration");
        assert_eq!(total, 1_000);

        // Seeking exactly to duration_ms or past it must succeed and mark EOF.
        assert_eq!(dec.seek(total).expect("seek to exact EOF"), total);
        let mut out = Vec::new();
        assert!(!dec.decode_next(&mut out).expect("eof after seek"));
        assert!(out.is_empty());

        assert_eq!(dec.seek(total + 5_000).expect("seek past EOF"), total);
        assert!(!dec.decode_next(&mut out).expect("eof after seek past end"));

        // Seeking back into the track must recover cleanly from EOF.
        let pos = dec.seek(500).expect("seek back to 500ms");
        assert!((pos as i64 - 500).abs() <= 10);
        assert!(dec.decode_next(&mut out).expect("decode after recovery"));
        assert!(!out.is_empty());
    }
}
