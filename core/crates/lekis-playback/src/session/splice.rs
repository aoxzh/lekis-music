//! 共享模式无缝拼接、转换器/倍速/限幅器尾部排空与环形缓冲写入辅助。

use super::worker::{
    process_output, run_tempo, samples_per_ms, ActiveTrack, PreparedConverter, PreparedTrack,
    WorkerCtx,
};
use super::SPATIAL_LEAD_SILENCE_MS;
use crate::decode::PcmFormat;
use crate::dsp::{CrossfeedProcessor, DspFxControl, LookAheadLimiter, VocalAttenuator};
use crate::eq::ParametricEq;
use crate::gapless::TrackSignalMeta;
use crate::resample::FormatConverter;
use crate::spatial::AudioTap;
use crate::tempo::{TempoControl, TempoProcessor};
use std::sync::atomic::Ordering;
use std::sync::Arc;

/// 把预装好的下一首接进同一条环形缓冲。返回 `false` 表示播放正在停止。
#[allow(clippy::too_many_arguments)]
pub(super) fn splice_next(
    active: &mut ActiveTrack,
    next: PreparedTrack,
    ctx: &mut WorkerCtx,
    device_format: PcmFormat,
    converted: &mut Vec<f32>,
    stretched: &mut Vec<f32>,
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    tap: Option<&Arc<dyn AudioTap>>,
) -> bool {
    let format_changed = next.format != active.format;
    let (converter, mut flushed) = match next.converter {
        PreparedConverter::Reuse if !format_changed => (active.converter.take(), None),
        PreparedConverter::Reuse => {
            // 防御性校验：即使预装阶段误判 Reuse（例如交叉淡变或中途格式变更），也绝不复用不匹配的重采样器。
            let mut tail = Vec::new();
            if let Some(mut old) = active.converter.take() {
                old.finish(&mut tail);
            }
            let rebuilt = match FormatConverter::new(next.format, device_format) {
                Ok(converter) => converter,
                Err(e) => {
                    tracing::warn!(
                        target: "playback::resample",
                        error = %e,
                        "cannot rebuild format converter during gapless splice; playing without conversion"
                    );
                    None
                }
            };
            (rebuilt, Some(tail))
        }
        PreparedConverter::Direct => {
            let mut tail = Vec::new();
            if let Some(mut old) = active.converter.take() {
                old.finish(&mut tail);
            }
            (None, Some(tail))
        }
        PreparedConverter::Convert(converter) => {
            let mut tail = Vec::new();
            if let Some(mut old) = active.converter.take() {
                old.finish(&mut tail);
            }
            (Some(*converter), Some(tail))
        }
    };
    if let Some(tail) = flushed.as_mut() {
        if !tail.is_empty() {
            if let Some(out) = run_tempo(tail, stretched, tempo_proc, tempo) {
                emit_pcm_chunk(
                    out,
                    device_format,
                    equalizer,
                    vocal,
                    crossfeed,
                    fx,
                    limiter,
                    ctx,
                    tap,
                );
            }
            if ctx.stop.load(Ordering::Relaxed) {
                return false;
            }
        }
    }
    converted.clear();

    // 边界点加上限幅器前瞻延迟线及尚未排空的 `pending_pcm` 中的上一首尾音样本数。
    let latency_samples = limiter.buffered_samples() as u64;
    let start_pushed = ctx
        .progress
        .pushed_samples()
        .saturating_add(ctx.pending_pcm_len() as u64)
        .saturating_add(latency_samples);
    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
    let generation = ctx.timeline.push_boundary_with_meta(
        start_pushed,
        next.track_id,
        next.duration_ms,
        next.format,
        splice_count,
        0,
        TrackSignalMeta {
            props: next.props.clone(),
            replaygain_db: next.gain_db,
        },
    );
    ctx.eof.store(false, Ordering::Release);

    let buffered_samples = ctx.writer.occupied_len();
    let device_spm = samples_per_ms(device_format);
    let buffered_ms = if device_spm > 0.0 {
        buffered_samples as f64 / device_spm
    } else {
        0.0
    };
    tracing::info!(
        target: "playback::gapless",
        from = %active.track_id,
        to = %next.track_id,
        splice_sample = start_pushed,
        generation,
        splice_count,
        buffered_samples,
        buffered_ms,
        gap_ms = 0.0,
        format_changed,
        "gapless splice: next track continues in the same output stream"
    );

    *active = ActiveTrack {
        track_id: next.track_id,
        props: next.props,
        decoder: next.decoder,
        converter,
        format: next.format,
        duration_ms: next.duration_ms,
        gain_db: next.gain_db,
        gain_linear: next.gain_linear,
    };
    true
}

/// 曲目结束且没有下一首可接时，把转换器里不足一块的尾巴吐出来（经由变速/变调处理器保持顺序）。
#[allow(clippy::too_many_arguments)]
pub(super) fn flush_converter_tail(
    active: &mut ActiveTrack,
    ctx: &mut WorkerCtx,
    device_format: PcmFormat,
    stretched: &mut Vec<f32>,
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let Some(mut converter) = active.converter.take() else {
        return;
    };
    let mut tail = Vec::new();
    converter.finish(&mut tail);
    if !tail.is_empty() {
        if let Some(out) = run_tempo(&mut tail, stretched, tempo_proc, tempo) {
            emit_pcm_chunk(
                out,
                device_format,
                equalizer,
                vocal,
                crossfeed,
                fx,
                limiter,
                ctx,
                tap,
            );
        }
    }
}

/// 曲目自然结束时排空变速/变调处理器内部尚未凑满窗口的尾段样本，避免末尾 68–120 ms 被截断。
#[allow(clippy::too_many_arguments)]
pub(super) fn flush_tempo_tail(
    tempo_proc: &mut TempoProcessor,
    tempo: &TempoControl,
    stretched: &mut Vec<f32>,
    device_format: PcmFormat,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    if !tempo_proc.has_buffered() {
        return;
    }
    tempo_proc.flush(stretched, tempo);
    if !stretched.is_empty() {
        emit_pcm_chunk(
            stretched,
            device_format,
            equalizer,
            vocal,
            crossfeed,
            fx,
            limiter,
            ctx,
            tap,
        );
    }
}

/// 曲目自然结束时排空前瞻限幅器延迟线中的最后 ~5 ms 尾音，避免截断。
pub(super) fn flush_limiter_tail(
    limiter: &mut LookAheadLimiter,
    device_format: PcmFormat,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let mut tail = Vec::new();
    limiter.flush(&mut tail);
    if !tail.is_empty() {
        push_pcm_to_ring(&mut tail, device_format, ctx, tap);
    }
}

/// 当解码器在首帧或流中途更新了真实 [`PcmFormat`] 时，同步更新 `active.format`
/// 并按新格式重建 [`FormatConverter`]，防止因容器头与实际解码格式不一致导致倍速失真。
pub(super) fn sync_active_format(active: &mut ActiveTrack, device_format: PcmFormat) {
    let actual = active.decoder.format();
    if actual == active.format || actual.sample_rate == 0 || actual.channels == 0 {
        return;
    }
    tracing::info!(
        target: "playback::resample",
        track = %active.track_id,
        old_rate = active.format.sample_rate,
        old_channels = active.format.channels,
        new_rate = actual.sample_rate,
        new_channels = actual.channels,
        device_rate = device_format.sample_rate,
        device_channels = device_format.channels,
        "decoder reported updated pcm format; rebuilding format converter"
    );
    active.format = actual;
    active.converter = match FormatConverter::new(actual, device_format) {
        Ok(converter) => converter,
        Err(e) => {
            tracing::warn!(
                target: "playback::resample",
                error = %e,
                "cannot rebuild format converter after format change; playing without conversion"
            );
            None
        }
    };
}

/// 共享链路统一出口：人声消减 → EQ → 交叉馈送 → 声道平衡 → 前瞻限幅 → 可选声场分流 → 推入本机环形缓冲。
#[allow(clippy::too_many_arguments)]
pub(super) fn emit_pcm_chunk(
    samples: &mut [f32],
    device_format: PcmFormat,
    equalizer: &mut ParametricEq,
    vocal: &mut VocalAttenuator,
    crossfeed: &mut CrossfeedProcessor,
    fx: &DspFxControl,
    limiter: &mut LookAheadLimiter,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let valid = process_output(
        samples,
        device_format.channels,
        equalizer,
        vocal,
        crossfeed,
        fx,
        limiter,
    );
    if valid > 0 {
        push_pcm_to_ring(&mut samples[..valid], device_format, ctx, tap);
    }
}

pub(super) fn push_pcm_to_ring(
    samples: &mut [f32],
    device_format: PcmFormat,
    ctx: &mut WorkerCtx,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    if let Some(tap) = tap {
        if tap.is_active() {
            let ch = usize::from(device_format.channels.max(1));
            let channels = ch as u64;
            let sr = u64::from(device_format.sample_rate.max(8_000));
            if ctx.writer.occupied_len() == 0 {
                let lead_samples =
                    ((sr.saturating_mul(SPATIAL_LEAD_SILENCE_MS) / 1_000) * channels) as usize;
                let max_lead = ctx.writer.vacant_len() * 2 / 3;
                let mut pad_samples = lead_samples.min(max_lead);
                // 向下对齐到声道数整数倍，防止奇数个样本造成左右声道错位互换。
                pad_samples -= pad_samples % ch;
                if pad_samples > 0 {
                    let pad_start = ctx.progress.pushed_samples();
                    let zeros = vec![0.0f32; pad_samples];
                    let pushed = ctx.writer.push_blocking(&zeros, &ctx.stop) as u64;
                    if pushed > 0 {
                        ctx.progress.add_pushed(pushed);
                        ctx.record_spatial_silence_span(
                            pad_start,
                            pad_start.saturating_add(pushed),
                        );
                    }
                }
            }
            let queued_frames = match ctx.progress.playout_origin_us() {
                Some(origin_us) => {
                    let pushed_frames = ctx.progress.pushed_samples() / channels;
                    let pushed_us = (pushed_frames.saturating_mul(1_000_000) / sr) as i64;
                    let play_us = origin_us.saturating_add(pushed_us);
                    let lead_us = play_us
                        .saturating_sub(crate::sync_sink::monotonic_us())
                        .max(0);
                    (lead_us as u64).saturating_mul(sr) / 1_000_000
                }
                None => (ctx.writer.occupied_len() as u64) / channels,
            };
            tap.on_pcm(
                samples,
                device_format.sample_rate,
                device_format.channels,
                queued_frames,
            );
        }
    }
    ctx.push_samples(samples);
}
