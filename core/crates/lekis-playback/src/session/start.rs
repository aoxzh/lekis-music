//! `Session::start_with_options` 启动装配及共享 / 比特完美输出通道建立。

use super::decode_native::decode_loop_native;
use super::decode_shared::decode_loop;
use super::worker::{
    samples_per_ms, ActiveTrack, NativeActiveTrack, PreparedResult, TrackedNextTracks, WorkerCmd,
    WorkerCtx, WorkerWire,
};
use super::{OutputFactory, Session, SessionStartOptions, BUFFER_MS, SPATIAL_BUFFER_MS};
use crate::crossfade::CrossfadeControl;
use crate::decode::{open_decoder, NativeSampleFormat, PcmFormat};
use crate::dsp::{db_to_linear, DspFxControl, FadeControl};
use crate::eq::{EqControl, ParametricEq};
use crate::gapless::{TrackSignalMeta, TrackTimeline};
use crate::meter::{AudioLevelMeter, NativeMeterMode, SpectrumTap};
use crate::output::bitperfect::{choose_decode_path, DecodePath, NativePlan};
use crate::output::ring_source::{ring_buffer_faded, ring_buffer_of, RingProgress};
use crate::output::{AudioOutput, OutputMode};
use crate::resample::FormatConverter;
use crate::spatial::AudioTap;
use crate::tempo::TempoControl;
use crate::MediaSource;
use lekis_types::{AudioProps, LekisError, Result, TrackId};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64};
use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use tokio::runtime::Handle;
use tokio::sync::oneshot;

impl Session {
    /// 带启动选项（静音预定位 / 暂停态启动）的完整装配入口。
    #[allow(clippy::too_many_arguments)]
    pub async fn start_with_options(
        media: &MediaSource,
        device_id: Option<&str>,
        mode: OutputMode,
        volume: f32,
        handle: Handle,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        fx: Arc<DspFxControl>,
        meter: Option<Arc<AudioLevelMeter>>,
        spectrum: Option<Arc<SpectrumTap>>,
        tap: Option<Arc<dyn AudioTap>>,
        output_factory: Arc<dyn OutputFactory>,
        options: SessionStartOptions,
    ) -> Result<Self> {
        let stop = Arc::new(AtomicBool::new(false));
        let volume_atom = Arc::new(AtomicU32::new(volume.clamp(0.0, 1.0).to_bits()));
        let eof = Arc::new(AtomicBool::new(false));
        let decode_error = Arc::new(Mutex::new(None));
        let splices = Arc::new(AtomicU64::new(0));
        let next_token = Arc::new(AtomicU64::new(0));
        let seek_epoch = Arc::new(AtomicU64::new(0));
        let evict_epoch = Arc::new(AtomicU64::new(0));
        let releasing_track = Arc::new(Mutex::new(None));
        let tracked_next = Arc::new(Mutex::new(TrackedNextTracks::default()));
        let gain_linear = media.gain_db.map(db_to_linear).unwrap_or(1.0);

        // 解码线程先把「打开解码器 + 可选初始 seek」做完再回报格式，这样引擎能按真实格式建缓冲和输出流，
        // 且从非零位置恢复 / 重建流时绝不会从 0:00 漏出哪怕一毫秒音频。
        let (ready_tx, ready_rx) = oneshot::channel::<
            Result<(
                PcmFormat,
                Option<NativeSampleFormat>,
                Option<PcmFormat>,
                Option<u64>,
                AudioProps,
                u64,
            )>,
        >();
        let (wire_tx, wire_rx) = mpsc::channel::<WorkerWire>();
        let (cmd_tx, cmd_rx) = mpsc::channel::<WorkerCmd>();
        let (prepare_tx, prepare_rx) = mpsc::channel::<PreparedResult>();

        let thread_media = media.clone();
        let t_stop = stop.clone();
        let t_volume = volume_atom.clone();
        let t_eof = eof.clone();
        let t_decode_error = decode_error.clone();
        let t_splices = splices.clone();
        let t_next_token = next_token.clone();
        let t_seek_epoch = seek_epoch.clone();
        let t_evict_epoch = evict_epoch.clone();
        let t_releasing_track = releasing_track.clone();
        let t_tracked_next = tracked_next.clone();
        let t_eq = eq.clone();
        let t_crossfade = crossfade.clone();
        let t_tempo = tempo.clone();
        let t_fx = fx.clone();
        let t_tap = tap.clone();
        let initial_seek_ms = options.initial_position_ms.filter(|&ms| ms > 0);
        let t_vfs = options.vfs_provider.clone();
        let join = std::thread::Builder::new()
            .name("lekis-decode".to_string())
            .spawn(move || {
                let mut decoder = match open_decoder(&thread_media, &handle, t_vfs.clone()) {
                    Ok(decoder) => decoder,
                    Err(e) => {
                        let _ = ready_tx.send(Err(e));
                        return;
                    }
                };
                let format = decoder.format();
                let native = decoder.native_format();
                let dop_format = decoder.dop_format();
                let duration = decoder.duration_ms();
                let props = decoder.props().clone();
                let actual_start_ms = match initial_seek_ms {
                    Some(req_ms) => match decoder.seek(req_ms) {
                        Ok(actual) => actual,
                        Err(e) => {
                            tracing::warn!(
                                target: "playback",
                                position_ms = req_ms,
                                error = %e,
                                "initial pre-start seek failed; starting from 0ms"
                            );
                            0
                        }
                    },
                    None => 0,
                };
                if ready_tx
                    .send(Ok((
                        format,
                        native,
                        dop_format,
                        duration,
                        props,
                        actual_start_ms,
                    )))
                    .is_err()
                {
                    return;
                }
                let Ok(wire) = wire_rx.recv() else {
                    return;
                };
                match wire {
                    WorkerWire::Shared {
                        writer,
                        progress,
                        device_format,
                        timeline,
                    } => {
                        let mut ctx = WorkerCtx {
                            writer,
                            progress,
                            stop: t_stop,
                            volume: t_volume,
                            eof: t_eof,
                            timeline,
                            decode_error: t_decode_error,
                            splices: t_splices,
                            next_token: t_next_token,
                            seek_epoch: t_seek_epoch,
                            seen_seek_epoch: 0,
                            evict_epoch: t_evict_epoch,
                            seen_evict_epoch: 0,
                            releasing_track: t_releasing_track,
                            tracked_next: t_tracked_next,
                            pending_pcm: Vec::new(),
                            pending_pcm_offset: 0,
                        };
                        let converter = match FormatConverter::new(format, device_format) {
                            Ok(converter) => converter,
                            Err(e) => {
                                tracing::warn!(
                                    target: "playback",
                                    error = %e,
                                    "cannot build format converter, playing without conversion"
                                );
                                None
                            }
                        };
                        let active = ActiveTrack {
                            track_id: thread_media.track_id,
                            props: decoder.props().clone(),
                            decoder,
                            converter,
                            format,
                            duration_ms: duration
                                .or(Some(thread_media.duration_hint_ms).filter(|hint| *hint > 0)),
                            gain_db: thread_media.gain_db,
                            gain_linear,
                        };
                        let mut equalizer = ParametricEq::new(
                            t_eq.clone(),
                            device_format.sample_rate,
                            device_format.channels,
                        );
                        decode_loop(
                            active,
                            actual_start_ms,
                            &mut ctx,
                            cmd_rx,
                            device_format,
                            handle,
                            t_vfs,
                            prepare_tx,
                            prepare_rx,
                            &mut equalizer,
                            &t_crossfade,
                            &t_tempo,
                            &t_fx,
                            t_tap.as_ref(),
                        );
                    }
                    WorkerWire::Native {
                        writer,
                        progress,
                        timeline,
                        active_track_id,
                        active_format,
                        active_native,
                        active_duration_ms,
                        use_dop,
                    } => {
                        if use_dop {
                            let _ = decoder.enable_dop();
                        }
                        if t_eq.any_enabled() {
                            tracing::warn!(
                                target: "playback::eq",
                                "equalizer is bypassed on bit-perfect exclusive output; switch to shared mode to use EQ"
                            );
                        }
                        let mut ctx = WorkerCtx::<i32> {
                            writer,
                            progress,
                            stop: t_stop,
                            volume: t_volume,
                            eof: t_eof,
                            timeline,
                            decode_error: t_decode_error,
                            splices: t_splices,
                            next_token: t_next_token,
                            seek_epoch: t_seek_epoch,
                            seen_seek_epoch: 0,
                            evict_epoch: t_evict_epoch,
                            seen_evict_epoch: 0,
                            releasing_track: t_releasing_track,
                            tracked_next: t_tracked_next,
                            pending_pcm: Vec::new(),
                            pending_pcm_offset: 0,
                        };
                        decode_loop_native(
                            NativeActiveTrack {
                                track_id: active_track_id,
                                decoder,
                                format: active_format,
                                native: active_native,
                                duration_ms: active_duration_ms,
                                use_dop,
                            },
                            &mut ctx,
                            cmd_rx,
                            handle,
                            t_vfs,
                            &t_crossfade,
                            &t_fx,
                        );
                    }
                }
            })
            .map_err(|e| LekisError::internal(format!("cannot spawn decode thread: {e}")))?;

        let ready = match ready_rx.await {
            Ok(result) => result,
            Err(_) => {
                let _ = join.join();
                return Err(LekisError::internal("decode thread exited during startup"));
            }
        };
        let (format, native_format, dop_format, duration_ms, props, actual_start_ms) = match ready {
            Ok(v) => v,
            Err(e) => {
                let _ = join.join();
                return Err(e);
            }
        };
        if format.sample_rate == 0 || format.channels == 0 {
            drop(wire_tx);
            let _ = join.join();
            return Err(LekisError::invalid("decoder reported an empty pcm format"));
        }

        let effective_duration =
            duration_ms.or(Some(media.duration_hint_ms).filter(|hint| *hint > 0));
        let timeline = TrackTimeline::new_with_meta(
            media.track_id,
            effective_duration,
            format,
            TrackSignalMeta {
                props: props.clone(),
                replaygain_db: media.gain_db,
            },
        );
        if actual_start_ms > 0 {
            timeline.rebase(media.track_id, effective_duration, format, actual_start_ms);
        }
        let mut output = output_factory.create();

        // PLY-05：独占请求先协商原生格式。
        // 若开启 DoP 且当前曲目为 DSD，优先协商 DoP 24-bit 容器格式（DSD64 → 176.4 kHz）；
        // 失败则自动回落常规 24-bit PCM 抽取，绝不把 DoP 帧送进共享模式。
        let mut native_candidate: Option<(NativeSampleFormat, NativePlan, PcmFormat, bool)> = None;
        if mode == OutputMode::Exclusive {
            if fx.dop_enabled() {
                if let Some(dop_fmt) = dop_format {
                    let dop_native = NativeSampleFormat::Int { bits: 24 };
                    match output_factory.plan_native(device_id, dop_fmt, dop_native) {
                        Ok(Some(plan)) => {
                            tracing::info!(
                                target: "playback::output",
                                dop_rate = dop_fmt.sample_rate,
                                channels = dop_fmt.channels,
                                "negotiated DoP (DSD over PCM) bit-perfect exclusive output"
                            );
                            native_candidate = Some((dop_native, plan, dop_fmt, true));
                        }
                        Ok(None) | Err(_) => {
                            tracing::warn!(
                                target: "playback::output",
                                dop_rate = dop_fmt.sample_rate,
                                "DoP exclusive rate rejected by device, falling back to DSD→PCM"
                            );
                        }
                    }
                }
            }
            if native_candidate.is_none() {
                match native_format {
                    Some(native) => match output_factory.plan_native(device_id, format, native) {
                        Ok(Some(plan)) => native_candidate = Some((native, plan, format, false)),
                        Ok(None) => tracing::warn!(
                            target: "playback::output",
                            "no native exclusive backend on this platform, falling back to shared mode"
                        ),
                        Err(e) => tracing::warn!(
                            target: "playback::output",
                            error = %e,
                            "device rejected the source format in exclusive mode, falling back to shared mode"
                        ),
                    },
                    None => tracing::warn!(
                        target: "playback::output",
                        "decoder has no native sample format, falling back to shared mode"
                    ),
                }
            }
        }
        let decode_path = choose_decode_path(mode, native_format, native_candidate.is_some());
        let native_setup = match decode_path {
            DecodePath::BitPerfect => native_candidate,
            DecodePath::Shared => None,
        };

        let mut active_content_format = format;
        let mut active_is_dop = false;
        let (actual, progress, wire, native_bit_perfect, fade) = match native_setup {
            Some((native, plan, req_fmt, use_dop)) => {
                if use_dop {
                    timeline.rebase(media.track_id, effective_duration, req_fmt, actual_start_ms);
                }
                match setup_native_output(
                    &mut *output,
                    device_id,
                    req_fmt,
                    native,
                    plan,
                    timeline.clone(),
                    meter.clone(),
                    spectrum.clone(),
                    media.track_id,
                    effective_duration,
                    use_dop,
                ) {
                    Ok((actual, progress, wire)) => {
                        active_content_format = req_fmt;
                        active_is_dop = use_dop;
                        if actual != plan.format {
                            tracing::warn!(
                                target: "playback::output",
                                planned_rate = plan.format.sample_rate,
                                planned_channels = plan.format.channels,
                                actual_rate = actual.sample_rate,
                                actual_channels = actual.channels,
                                "exclusive device format changed between negotiation and stream start"
                            );
                        }
                        if (volume - 1.0).abs() > f32::EPSILON || media.gain_db.is_some() {
                            tracing::warn!(
                                target: "playback::output",
                                volume,
                                replay_gain = ?media.gain_db,
                                "bit-perfect exclusive output ignores volume and ReplayGain"
                            );
                        }
                        if eq.any_enabled() {
                            tracing::warn!(
                                target: "playback::eq",
                                "equalizer is bypassed on bit-perfect exclusive output; switch to shared mode to use EQ"
                            );
                        }
                        (actual, progress, wire, true, None)
                    }
                    Err(e) => {
                        if use_dop {
                            // 恢复时间轴到常规 PCM 格式，防止 DoP 失败退回共享时速率错位。
                            timeline.rebase(
                                media.track_id,
                                effective_duration,
                                format,
                                actual_start_ms,
                            );
                        }
                        tracing::warn!(
                            target: "playback::output",
                            error = %e,
                            "exclusive open failed (device busy or unsupported), falling back to shared mode"
                        );
                        let _ = output.stop();
                        match setup_shared_output(
                            output_factory.as_ref(),
                            &mut *output,
                            device_id,
                            format,
                            timeline.clone(),
                            meter.clone(),
                            spectrum.clone(),
                            if tap.as_ref().is_some_and(|t| t.is_active()) {
                                SPATIAL_BUFFER_MS
                            } else {
                                BUFFER_MS
                            },
                        ) {
                            Ok((actual, progress, wire, fade)) => {
                                (actual, progress, wire, false, Some(fade))
                            }
                            Err(e) => {
                                drop(wire_tx);
                                let _ = join.join();
                                let _ = output.stop();
                                return Err(e);
                            }
                        }
                    }
                }
            }
            None => match setup_shared_output(
                output_factory.as_ref(),
                &mut *output,
                device_id,
                format,
                timeline.clone(),
                meter.clone(),
                spectrum.clone(),
                if tap.as_ref().is_some_and(|t| t.is_active()) {
                    SPATIAL_BUFFER_MS
                } else {
                    BUFFER_MS
                },
            ) {
                Ok((actual, progress, wire, fade)) => (actual, progress, wire, false, Some(fade)),
                Err(e) => {
                    drop(wire_tx);
                    let _ = join.join();
                    let _ = output.stop();
                    return Err(e);
                }
            },
        };

        let actual_mode = output.output_mode();
        if mode == OutputMode::Exclusive && actual_mode != OutputMode::Exclusive {
            tracing::warn!(
                target: "playback::output",
                "playback snapshot will reflect shared mode because exclusive output is unavailable"
            );
        }
        if actual != active_content_format {
            tracing::debug!(
                target: "playback",
                content_rate = active_content_format.sample_rate,
                content_channels = active_content_format.channels,
                device_rate = actual.sample_rate,
                device_channels = actual.channels,
                "converting content format to the device format (PLY-07)"
            );
        }

        // 若请求以暂停态启动（如恢复会话 auto_play=false 或暂停态切设备），
        // 在解码线程推入任何样本前先暂停输出流，确保绝无一毫秒漏声。
        let mut started_paused = false;
        if options.start_paused {
            match output.pause() {
                Ok(()) => {
                    started_paused = true;
                }
                Err(e) => {
                    tracing::warn!(
                        target: "playback",
                        error = %e,
                        "cannot pre-pause output before decode starts"
                    );
                }
            }
        }

        if wire_tx.send(wire).is_err() {
            let _ = join.join();
            let _ = output.stop();
            return Err(LekisError::internal(
                "decode thread died before playback started",
            ));
        }
        drop(wire_tx);

        tracing::debug!(
            target: "playback",
            track = %media.track_id,
            codec = ?props.codec,
            sample_rate = props.sample_rate,
            channels = props.channels,
            bit_depth = ?props.bit_depth,
            bit_perfect = native_bit_perfect,
            mode = ?actual_mode,
            start_paused = started_paused,
            initial_position_ms = actual_start_ms,
            "playback session started"
        );

        let initial_gen = timeline.active().map(|t| t.generation).unwrap_or(0);
        let samples_per_ms = samples_per_ms(actual);
        Ok(Self {
            output,
            progress,
            stop,
            volume: volume_atom,
            eof,
            decode_error,
            commands: cmd_tx,
            thread: Some(join),
            format: active_content_format,
            device_format: actual,
            duration_ms,
            samples_per_ms,
            timeline,
            splices,
            next_token,
            seek_epoch,
            evict_epoch,
            releasing_track,
            tracked_next,
            native_bit_perfect,
            is_dop: active_is_dop,
            output_mode: actual_mode,
            source_props: props,
            replaygain_db: media.gain_db,
            fade,
            paused: started_paused,
            output_stopped: false,
            meter,
            spectrum,
            tap,
            tempo,
            pos_last_played: AtomicU64::new(0),
            pos_accum_us: AtomicU64::new(actual_start_ms.saturating_mul(1_000)),
            pos_last_gen: AtomicU64::new(initial_gen),
        })
    }
}

/// 环形缓冲按指定毫秒容量建（设备格式）。
fn buffer_capacity(format: PcmFormat, buffer_ms: u64) -> usize {
    let samples = u64::from(format.sample_rate) * u64::from(format.channels) / 1_000 * buffer_ms;
    usize::try_from(samples.max(4_096)).unwrap_or(4_096)
}

/// 共享模式链路：f32 环形缓冲 + cpal 流（支持样本级无缝拼接）。
#[allow(clippy::too_many_arguments)]
fn setup_shared_output(
    factory: &dyn OutputFactory,
    output: &mut dyn AudioOutput,
    device_id: Option<&str>,
    content_format: PcmFormat,
    timeline: TrackTimeline,
    meter: Option<Arc<AudioLevelMeter>>,
    spectrum: Option<Arc<SpectrumTap>>,
    buffer_ms: u64,
) -> Result<(PcmFormat, RingProgress, WorkerWire, FadeControl)> {
    let planned = factory.plan_format(device_id, content_format)?;
    if planned.sample_rate == 0 || planned.channels == 0 {
        return Err(LekisError::invalid("output reported an empty pcm format"));
    }
    // 20 ms 淡入淡出在输出回调里执行；ReplayGain / 音量仍然只在解码线程算一次。
    let (writer, mut source, progress, fade) = ring_buffer_faded(
        buffer_capacity(planned, buffer_ms),
        planned.channels,
        planned.sample_rate,
    );
    if let Some(meter) = meter {
        source = source.with_meter(meter);
    }
    if let Some(spectrum) = spectrum {
        source = source.with_spectrum(spectrum);
    }
    let actual = output.start(
        device_id,
        content_format,
        OutputMode::Shared,
        Box::new(source),
    )?;
    let wire = WorkerWire::Shared {
        writer,
        progress: progress.clone(),
        device_format: actual,
        timeline,
    };
    Ok((actual, progress, wire, fade))
}

/// 比特完美链路：左对齐 i32 环形缓冲 + 独占流（WASAPI / AAudio / ALSA `hw:`）。
#[allow(clippy::too_many_arguments)]
fn setup_native_output(
    output: &mut dyn AudioOutput,
    device_id: Option<&str>,
    content_format: PcmFormat,
    native: NativeSampleFormat,
    plan: NativePlan,
    timeline: TrackTimeline,
    meter: Option<Arc<AudioLevelMeter>>,
    spectrum: Option<Arc<SpectrumTap>>,
    active_track_id: TrackId,
    active_duration_ms: Option<u64>,
    use_dop: bool,
) -> Result<(PcmFormat, RingProgress, WorkerWire)> {
    if plan.format.sample_rate == 0 || plan.format.channels == 0 {
        return Err(LekisError::invalid(
            "exclusive output reported an empty pcm format",
        ));
    }
    let (writer, mut source, progress) = ring_buffer_of::<i32>(
        buffer_capacity(plan.format, BUFFER_MS),
        plan.format.channels,
    );
    let meter_mode = if use_dop {
        NativeMeterMode::SkipDop
    } else if native == NativeSampleFormat::Float32 {
        NativeMeterMode::Float32Bits
    } else {
        NativeMeterMode::Int32
    };
    source = source
        .with_sample_rate(plan.format.sample_rate)
        .with_native_meter_mode(meter_mode);
    if let Some(meter) = meter {
        source = source.with_meter(meter);
    }
    if let Some(spectrum) = spectrum {
        source = source.with_spectrum(spectrum);
    }
    let actual = output.start_native(device_id, content_format, native, Box::new(source))?;
    let wire = WorkerWire::Native {
        writer,
        progress: progress.clone(),
        timeline,
        active_track_id,
        active_format: actual,
        active_native: native,
        active_duration_ms,
        use_dop,
    };
    Ok((actual, progress, wire))
}
