//! 共享模式解码循环：解码、增益、重采样、倍速、EQ、交叉淡变与无缝拼接。

use super::splice::{
    emit_pcm_chunk, flush_converter_tail, flush_limiter_tail, flush_tempo_tail, splice_next,
    sync_active_format,
};
use super::worker::{
    apply_gain, apply_seek, frames_to_ms, is_transient_decode_error, prepare_next, run_tempo,
    transient_decode_retry_delay, wait_transient_retry, ActiveCrossfade, ActiveTrack,
    EvictWorkerOutcome, PreparedConverter, PreparedResult, PreparedTrack, PreparingTracker,
    WorkerCmd, WorkerCtx, MAX_TRANSIENT_DECODE_RETRIES,
};
use super::PUMP_INTERVAL;
use crate::crossfade::{CrossfadeControl, CrossfadeMixer, LoudnessDetector};
use crate::decode::PcmFormat;
use crate::dsp::{CrossfeedProcessor, DspFxControl, DspNode, LookAheadLimiter, VocalAttenuator};
use crate::eq::ParametricEq;
use crate::gapless::TrackSignalMeta;
use crate::resample::FormatConverter;
use crate::spatial::AudioTap;
use crate::tempo::{TempoControl, TempoProcessor};
use crate::vfs_provider::VfsProvider;
use lekis_types::ErrorCode;
use std::sync::atomic::Ordering;
use std::sync::mpsc::{Receiver, Sender, TryRecvError};
use std::sync::Arc;
use std::time::Duration;
use tokio::runtime::Handle;

#[allow(clippy::too_many_arguments)]
pub(super) fn decode_loop(
    mut active: ActiveTrack,
    initial_position_ms: u64,
    ctx: &mut WorkerCtx,
    commands: Receiver<WorkerCmd>,
    device_format: PcmFormat,
    handle: Handle,
    vfs_provider: Arc<dyn VfsProvider>,
    prepare_tx: Sender<PreparedResult>,
    prepare_rx: Receiver<PreparedResult>,
    equalizer: &mut ParametricEq,
    crossfade: &CrossfadeControl,
    tempo: &TempoControl,
    fx: &DspFxControl,
    tap: Option<&Arc<dyn AudioTap>>,
) {
    let device_channels = usize::from(device_format.channels.max(1));
    let mut buffer: Vec<f32> = Vec::with_capacity(device_channels * 4_096);
    let mut converted: Vec<f32> = Vec::with_capacity(device_channels * 8_192);
    let mut stretched: Vec<f32> = Vec::with_capacity(device_channels * 8_192);
    let mut mixed: Vec<f32> = Vec::with_capacity(device_channels * 8_192);
    let mut vocal = VocalAttenuator::new(device_format.sample_rate);
    let mut crossfeed = CrossfeedProcessor::new(device_format.sample_rate);
    let mut limiter = LookAheadLimiter::new(device_format.sample_rate, device_format.channels);
    let mut tempo_proc = TempoProcessor::new(device_format.sample_rate, device_format.channels);
    let mut loudness = LoudnessDetector::new(device_format.sample_rate, device_format.channels);
    let pump_threshold = device_channels * 1_024;

    let mut prepare_tracker = PreparingTracker::new(prepare_rx, ctx.releasing_track.clone());
    // 已经预装好、等当前曲目进入尾段或 EOF 的下一首。
    let mut prepared: Option<PreparedTrack> = None;
    let mut preparing_token: Option<u64> = None;
    // 当前正在进行的交叉淡入淡出混音（PLY-02）。
    let mut xfade: Option<ActiveCrossfade> = None;
    // 当前曲目已输出的设备帧数（用于估算距结尾的剩余时长，初始对齐 pre-start seek 位置，seek 时同步重置）。
    let mut active_device_frames: u64 =
        initial_position_ms.saturating_mul(u64::from(device_format.sample_rate)) / 1_000;
    // 暂停态 seek 后等待音频回调确认 flush 的握手序号：确认前暂停解码推样，避免新样本被清掉或 pushed 虚高。
    let mut pending_flush_seq: Option<u64> = None;
    // 曲目已解码至 EOF 并完成尾音排空，仅剩 `pending_pcm` 待恢复后推入环形缓冲。
    let mut eof_flushed = false;
    // 当前帧/包连续瞬态网络/I/O 失败计数（解码成功、seek 或切轨时清零）。
    let mut transient_decode_retries = 0usize;

    loop {
        if ctx.stop.load(Ordering::Relaxed) {
            return;
        }
        // 0) 先回收已结束的预装线程（join happens-after results.send），再同轮排空通道，
        // 保证不会有任何携带文件句柄的 `PreparedResult` 脱离 `tracked_next` 追踪。
        let mut prepare_changed = prepare_tracker.reap_finished();
        while let Ok(message) = prepare_tracker.try_recv() {
            prepare_changed = true;
            if preparing_token == Some(message.token) {
                preparing_token = None;
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            if message.token != token_now {
                // 队列已经改过 / 被取消：丢掉过期的预装结果。
                continue;
            }
            match message.result {
                Ok(track) => {
                    tracing::debug!(
                        target: "playback::gapless",
                        from = %active.track_id,
                        to = %track.track_id,
                        content_rate = track.format.sample_rate,
                        content_channels = track.format.channels,
                        device_rate = device_format.sample_rate,
                        device_channels = device_format.channels,
                        "next track pre-opened for gapless/crossfade"
                    );
                    prepared = Some(track);
                }
                Err(e) => {
                    tracing::warn!(
                        target: "playback::gapless",
                        error = %e,
                        "cannot pre-open next track; track boundary will fall back to a session restart"
                    );
                }
            }
        }
        if prepare_changed {
            let prep_ids = prepare_tracker.track_ids();
            ctx.sync_tracked_next(
                None,
                prepared.as_ref().map(|p| p.track_id),
                &prep_ids,
                xfade.as_ref().map(|cf| cf.next.track_id),
                xfade.as_ref().map(|_| active.track_id),
            );
        }

        // 1) 处理控制命令（seek / 预装 / 取消预装 / 同步驱逐 / stop）。
        loop {
            match commands.try_recv() {
                Ok(WorkerCmd::Seek(ms)) => {
                    ctx.seen_seek_epoch = ctx.seek_epoch.load(Ordering::Acquire);
                    ctx.clear_pending_pcm();
                    eof_flushed = false;
                    transient_decode_retries = 0;
                    // 交叉淡变后半段（boundary_pushed == true）UI 和时间轴已切到下一首：
                    // 先把 active 晋升为 cf.next，确保 seek 作用于听得见的那一首而非已淡出的旧歌。
                    if let Some(cf) = xfade.take() {
                        if cf.boundary_pushed {
                            active = cf.next;
                        }
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        None,
                        None,
                    );
                    if let Some(outcome) = apply_seek(
                        &mut *active.decoder,
                        ctx,
                        ms,
                        active.track_id,
                        active.duration_ms,
                        active.format,
                    ) {
                        pending_flush_seq = outcome.pending_flush;
                        active_device_frames = outcome
                            .actual_ms
                            .saturating_mul(u64::from(device_format.sample_rate))
                            / 1_000;
                        // seek 后重采样器里的 overlap 和残留样本都是上一段的，必须清掉；
                        // 若曲目先前已在 EOF 尾音阶段排空并消费了转换器，且内容格式与设备格式不同，须重新建回。
                        if let Some(converter) = active.converter.as_mut() {
                            converter.reset();
                        } else if active.format != device_format {
                            active.converter = FormatConverter::new(active.format, device_format)
                                .ok()
                                .flatten();
                        }
                        // 滤波器与限幅器前瞻历史同样属于上一段音频，清掉避免 seek 后的爆音。
                        equalizer.reset();
                        vocal.reset();
                        crossfeed.reset();
                        limiter.reset();
                        tempo_proc.reset();
                        loudness.reset();
                    }
                }
                Ok(WorkerCmd::QueueNext { media, token }) => {
                    prepared = None;
                    preparing_token = Some(token);
                    let media = *media;
                    let target_track_id = media.track_id;
                    // 若正在交叉淡变（A -> B），新预装的 C 紧跟 B 而非 A，需按 B 的格式决定是否复用转换器。
                    let content_format = xfade
                        .as_ref()
                        .map(|cf| cf.next.format)
                        .unwrap_or(active.format);
                    let handle = handle.clone();
                    let vfs_provider = vfs_provider.clone();
                    let results = prepare_tx.clone();
                    let spawned = std::thread::Builder::new()
                        .name("lekis-prepare".to_string())
                        .spawn(move || {
                            let result = prepare_next(
                                &media,
                                token,
                                content_format,
                                device_format,
                                &handle,
                                vfs_provider,
                            );
                            let _ = results.send(PreparedResult { token, result });
                        });
                    match spawned {
                        Ok(join) => {
                            prepare_tracker.push(target_track_id, join);
                            tracing::debug!(
                                target: "playback::gapless",
                                token,
                                "next track queued for gapless playback"
                            );
                        }
                        Err(e) => {
                            tracing::warn!(
                                target: "playback::gapless",
                                error = %e,
                                "cannot spawn pre-open thread; track boundary will fall back to a session restart"
                            );
                        }
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        Some(token),
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        xfade.as_ref().map(|cf| cf.next.track_id),
                        xfade.as_ref().map(|_| active.track_id),
                    );
                }
                Ok(WorkerCmd::ClearNext) => {
                    prepared = None;
                    preparing_token = None;
                    // 交叉淡变后半段（boundary_pushed == true）下一首已可听：保留 xfade 收尾，
                    // 仅取消后续预装，避免杀掉正在听的下一首并倒回旧歌。
                    if xfade.as_ref().is_some_and(|cf| !cf.boundary_pushed) {
                        xfade = None;
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        None,
                        &prep_ids,
                        xfade.as_ref().map(|cf| cf.next.track_id),
                        xfade.as_ref().map(|_| active.track_id),
                    );
                    tracing::debug!(target: "playback::gapless", "gapless next track cleared");
                }
                Ok(WorkerCmd::EvictNext { track_id, ack }) => {
                    ctx.seen_evict_epoch = ctx.evict_epoch.load(Ordering::Acquire);
                    let mut evicted = false;
                    if prepared.as_ref().is_some_and(|p| p.track_id == track_id) {
                        prepared = None;
                        preparing_token = None;
                        evicted = true;
                    }
                    if prepare_tracker.join_track(track_id) {
                        evicted = true;
                    }
                    // 无条件扫描并清理 `prepare_rx` 中可能已由先前结束的预装线程送入的结果句柄。
                    let mut kept = Vec::new();
                    while let Ok(msg) = prepare_tracker.try_recv() {
                        if msg
                            .result
                            .as_ref()
                            .is_ok_and(|track| track.track_id == track_id)
                        {
                            evicted = true;
                            if preparing_token == Some(msg.token) {
                                preparing_token = None;
                            }
                        } else {
                            kept.push(msg);
                        }
                    }
                    for msg in kept {
                        let _ = prepare_tx.send(msg);
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        None,
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        xfade.as_ref().map(|cf| cf.next.track_id),
                        xfade.as_ref().map(|_| active.track_id),
                    );
                    let held_active = active.track_id == track_id
                        || xfade
                            .as_ref()
                            .is_some_and(|cf| cf.next.track_id == track_id);
                    let outcome = if held_active {
                        EvictWorkerOutcome::HeldByActive
                    } else {
                        EvictWorkerOutcome::Cleared { evicted }
                    };
                    let _ = ack.send(outcome);
                }
                Ok(WorkerCmd::Stop) | Err(TryRecvError::Disconnected) => return,
                Err(TryRecvError::Empty) => break,
            }
        }

        // 1.5) 暂停态 seek 尚未被回调确认清空：暂缓继续解码写缓冲，防止新样本被延迟清空误删。
        if let Some(seq) = pending_flush_seq {
            if ctx.progress.is_flush_acked(seq) {
                ctx.progress.reset_samples();
                ctx.clear_spatial_silence_spans();
                pending_flush_seq = None;
            } else {
                std::thread::sleep(PUMP_INTERVAL);
                continue;
            }
        }

        // 1.75) 若上次因 `EvictNext` 唤醒暂存了未写完的样本尾部，优先无损排空。
        if !ctx.drain_pending_pcm() {
            std::thread::sleep(PUMP_INTERVAL);
            continue;
        }
        if eof_flushed {
            if ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                std::thread::sleep(PUMP_INTERVAL);
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        // 2) 缓冲快满了就等消费者腾地方。
        if ctx.writer.vacant_len() < pump_threshold {
            std::thread::sleep(PUMP_INTERVAL);
            continue;
        }

        // 2.5) PLY-02：如果正在交叉淡入淡出，同时解码当前曲目与下一首并按等功率曲线混音。
        if let Some(mut cf) = xfade.take() {
            let vol_bits = ctx.volume.load(Ordering::Acquire);
            // 解出一块 outgoing（如果还没 EOF）。
            let outgoing_slice: &[f32] = if !cf.outgoing_eof {
                buffer.clear();
                match active.decoder.decode_next(&mut buffer) {
                    Ok(true) if !buffer.is_empty() => {
                        sync_active_format(&mut active, device_format);
                        apply_gain(
                            &mut buffer,
                            active.gain_linear,
                            vol_bits,
                            active.format.channels.max(1),
                        );
                        match active.converter.as_mut() {
                            Some(conv) => {
                                converted.clear();
                                conv.process(&buffer, &mut converted);
                                &converted
                            }
                            None => &buffer,
                        }
                    }
                    Ok(true) => &[],
                    Ok(false) | Err(_) => {
                        cf.outgoing_eof = true;
                        &[]
                    }
                }
            } else {
                &[]
            };

            let target_samples = if !outgoing_slice.is_empty() {
                outgoing_slice.len()
            } else {
                (cf.mixer.remaining_frames().min(2_048)) * device_channels
            };

            // 补足 incoming_queue 到至少 target_samples（除非下一首也 EOF）。
            while !cf.incoming_eof && cf.incoming_queue.len() < target_samples {
                cf.incoming_buf.clear();
                match cf.next.decoder.decode_next(&mut cf.incoming_buf) {
                    Ok(true) if !cf.incoming_buf.is_empty() => {
                        sync_active_format(&mut cf.next, device_format);
                        apply_gain(
                            &mut cf.incoming_buf,
                            cf.next.gain_linear,
                            vol_bits,
                            cf.next.format.channels.max(1),
                        );
                        match cf.next.converter.as_mut() {
                            Some(conv) => {
                                cf.incoming_converted.clear();
                                conv.process(&cf.incoming_buf, &mut cf.incoming_converted);
                                cf.incoming_queue.extend_from_slice(&cf.incoming_converted);
                            }
                            None => cf.incoming_queue.extend_from_slice(&cf.incoming_buf),
                        }
                    }
                    Ok(true) => {}
                    Ok(false) | Err(_) => {
                        cf.incoming_eof = true;
                        break;
                    }
                }
            }

            let in_take = cf.incoming_queue.len().min(target_samples);
            mixed.clear();
            let consumed_frames =
                cf.mixer
                    .mix_chunk(outgoing_slice, &cf.incoming_queue[..in_take], &mut mixed);
            let consumed_samples = consumed_frames * device_channels;
            let drain_in = consumed_samples.min(cf.incoming_queue.len());
            cf.incoming_queue.drain(..drain_in);
            // 本块之前下一首已经混进缓冲的帧数 = 边界处下一首的起始内容位置。
            let incoming_before = cf.incoming_frames;
            cf.incoming_frames = cf
                .incoming_frames
                .saturating_add((drain_in / device_channels) as u64);

            if !mixed.is_empty() {
                // 在交叉淡入淡出到达中点（50%）时登记下一首的可听边界，UI 同步切到下一首。
                // 此时下一首已经播了约一半过渡时长，边界的起始位置必须计入这段，
                // 否则进度条会落后实际声音 `crossfade_ms / 2`。
                if !cf.boundary_pushed && cf.mixer.progress() >= 0.5 {
                    let start_pushed = ctx
                        .progress
                        .pushed_samples()
                        .saturating_add(ctx.pending_pcm_len() as u64);
                    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
                    let base_ms = frames_to_ms(incoming_before, device_format.sample_rate);
                    ctx.timeline.push_boundary_with_meta(
                        start_pushed,
                        cf.next.track_id,
                        cf.next.duration_ms,
                        cf.next.format,
                        splice_count,
                        base_ms,
                        TrackSignalMeta {
                            props: cf.next.props.clone(),
                            replaygain_db: cf.next.gain_db,
                        },
                    );
                    ctx.eof.store(false, Ordering::Release);
                    cf.boundary_pushed = true;
                }
                // 交叉淡变期间同样走倍速 / 变调，避免过渡时突然掉回 1.0×。
                if let Some(out) = run_tempo(&mut mixed, &mut stretched, &mut tempo_proc, tempo) {
                    emit_pcm_chunk(
                        out,
                        device_format,
                        equalizer,
                        &mut vocal,
                        &mut crossfeed,
                        fx,
                        &mut limiter,
                        ctx,
                        tap,
                    );
                }
                if ctx.stop.load(Ordering::Relaxed) {
                    return;
                }
            }

            if cf.mixer.is_finished() || (cf.outgoing_eof && cf.incoming_eof) {
                // 过渡结束：确保边界已经推入，再无缝把 active 切到 next。
                if !cf.boundary_pushed {
                    let start_pushed = ctx
                        .progress
                        .pushed_samples()
                        .saturating_add(ctx.pending_pcm_len() as u64);
                    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
                    let base_ms = frames_to_ms(cf.incoming_frames, device_format.sample_rate);
                    ctx.timeline.push_boundary_with_meta(
                        start_pushed,
                        cf.next.track_id,
                        cf.next.duration_ms,
                        cf.next.format,
                        splice_count,
                        base_ms,
                        TrackSignalMeta {
                            props: cf.next.props.clone(),
                            replaygain_db: cf.next.gain_db,
                        },
                    );
                    ctx.eof.store(false, Ordering::Release);
                }
                // 把 incoming_queue 里已经多解出来的部分原样推出去，保证下一首逐样本连续。
                if !cf.incoming_queue.is_empty() {
                    let mut rem = std::mem::take(&mut cf.incoming_queue);
                    cf.incoming_frames = cf
                        .incoming_frames
                        .saturating_add((rem.len() / device_channels) as u64);
                    if let Some(out) = run_tempo(&mut rem, &mut stretched, &mut tempo_proc, tempo) {
                        emit_pcm_chunk(
                            out,
                            device_format,
                            equalizer,
                            &mut vocal,
                            &mut crossfeed,
                            fx,
                            &mut limiter,
                            ctx,
                            tap,
                        );
                    }
                    if ctx.stop.load(Ordering::Relaxed) {
                        return;
                    }
                }
                let incoming_frames = cf.incoming_frames;
                active = cf.next;
                // 下一首已播帧数 = 交叉淡变期间及收尾时已推出的全部下一首帧。
                active_device_frames = incoming_frames;
                transient_decode_retries = 0;
                loudness.reset();
                let prep_ids = prepare_tracker.track_ids();
                ctx.sync_tracked_next(
                    None,
                    prepared.as_ref().map(|p| p.track_id),
                    &prep_ids,
                    None,
                    None,
                );
                tracing::info!(
                    target: "playback::crossfade",
                    track = %active.track_id,
                    "crossfade completed"
                );
            } else {
                xfade = Some(cf);
            }
            continue;
        }

        // 3) 解一块，套上增益/限幅，转成设备格式，写进环形缓冲。
        buffer.clear();
        let mut transient_fatal = false;
        let at_end = match active.decoder.decode_next(&mut buffer) {
            Ok(true) => {
                transient_decode_retries = 0;
                false
            }
            Ok(false) => {
                transient_decode_retries = 0;
                true
            }
            Err(e) if e.code == ErrorCode::Cancelled => {
                tracing::debug!(target: "playback", error = %e, "decode cancelled, stopping worker");
                return;
            }
            Err(e) if is_transient_decode_error(&e) => {
                if transient_decode_retries < MAX_TRANSIENT_DECODE_RETRIES {
                    let delay = transient_decode_retry_delay(transient_decode_retries);
                    transient_decode_retries += 1;
                    tracing::warn!(
                        target: "playback",
                        track = %active.track_id,
                        attempt = transient_decode_retries,
                        delay_ms = delay.as_millis() as u64,
                        error = %e,
                        "transient mid-track decode error; retrying same track"
                    );
                    let _ = wait_transient_retry(
                        delay,
                        &ctx.stop,
                        &ctx.seek_epoch,
                        ctx.seen_seek_epoch,
                    );
                    continue;
                }
                // 持续瞬态网络/I/O 中断：绝不静默无缝跳到下一首（Issue #40），
                // 上报错误后结束本会话，由引擎在当前播放位置原地重连或暂停告警。
                tracing::warn!(
                    target: "playback",
                    track = %active.track_id,
                    error = %e,
                    "transient mid-track decode error persisted; handing off to engine for recovery"
                );
                ctx.record_decode_error(active.track_id, e);
                prepared = None;
                transient_fatal = true;
                true
            }
            Err(e) => {
                // 坏包/坏文件不阻塞播放：记录后当作本曲结束，能接下一首就接。
                tracing::warn!(target: "playback", error = %e, "decode failed, ending track");
                true
            }
        };

        if at_end {
            // 若下一首预装线程仍在后台打开且无缝开启，短暂等待其完成，避免短曲目在高负载下错失拼接。
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let gapless = crossfade.gapless() && !transient_fatal;
            if prepared.is_none() && preparing_token == Some(token_now) && gapless {
                if let Ok(message) = prepare_tracker.recv_timeout(Duration::from_millis(120)) {
                    if preparing_token == Some(message.token) {
                        preparing_token = None;
                    }
                    if message.token == ctx.next_token.load(Ordering::Acquire) {
                        if let Ok(track) = message.result {
                            prepared = Some(track);
                        }
                    }
                }
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let fresh = prepared
                .as_ref()
                .is_some_and(|track| track.token == token_now);
            // 关闭无缝播放（`playback.gapless = false`）：预装只是给交叉淡入淡出用的，
            // EOF 时不做样本级拼接。丢掉预装，让这一首自然播完、缓冲放空，
            // 引擎看到 `finished()` 后重新开流播下一首（正常的换曲间隔）。
            if fresh && !gapless {
                tracing::debug!(
                    target: "playback::gapless",
                    track = %active.track_id,
                    "gapless playback disabled; not splicing the pre-opened next track at EOF"
                );
                prepared = None;
            }
            if fresh && gapless {
                if let Some(next) = prepared.take() {
                    if splice_next(
                        &mut active,
                        next,
                        ctx,
                        device_format,
                        &mut converted,
                        &mut stretched,
                        &mut tempo_proc,
                        tempo,
                        equalizer,
                        &mut vocal,
                        &mut crossfeed,
                        fx,
                        &mut limiter,
                        tap,
                    ) {
                        active_device_frames = 0;
                        loudness.reset();
                        let prep_ids = prepare_tracker.track_ids();
                        ctx.sync_tracked_next(None, None, &prep_ids, None, None);
                        continue;
                    }
                    // 停止标志在拼接过程中被置位：直接收尾。
                    return;
                }
            }
            // 没有可用的下一首：依次排空转换器尾巴、变速/变调处理器残留与前瞻限幅器尾音，再报 EOF。
            flush_converter_tail(
                &mut active,
                ctx,
                device_format,
                &mut stretched,
                &mut tempo_proc,
                tempo,
                equalizer,
                &mut vocal,
                &mut crossfeed,
                fx,
                &mut limiter,
                tap,
            );
            flush_tempo_tail(
                &mut tempo_proc,
                tempo,
                &mut stretched,
                device_format,
                equalizer,
                &mut vocal,
                &mut crossfeed,
                fx,
                &mut limiter,
                ctx,
                tap,
            );
            flush_limiter_tail(&mut limiter, device_format, ctx, tap);
            if ctx.has_pending_pcm()
                || ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                // 暂停态下被 `EvictNext` / `Seek` 唤醒导致部分 EOF 尾音暂存在 `pending_pcm`，
                // 或尚有控制命令待处理：回到主循环立刻响应命令，等恢复后由 Step 1.75 无损排空再标记 EOF。
                eof_flushed = true;
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        if buffer.is_empty() {
            continue;
        }
        // 解码器可能在首帧或流中途修正真实采样率 / 声道数（例如容器头缺失或切换单双声道），
        // 在增益与重采样之前同步重建转换级，避免按错误格式播放导致倍速变调。
        if active.decoder.format() != active.format {
            flush_converter_tail(
                &mut active,
                ctx,
                device_format,
                &mut stretched,
                &mut tempo_proc,
                tempo,
                equalizer,
                &mut vocal,
                &mut crossfeed,
                fx,
                &mut limiter,
                tap,
            );
            sync_active_format(&mut active, device_format);
        }
        let content_channels = active.format.channels.max(1);
        apply_gain(
            &mut buffer,
            active.gain_linear,
            ctx.volume.load(Ordering::Acquire),
            content_channels,
        );
        // 重采样在解码线程上做，实时回调只拿已经转好的设备格式样本。
        let to_push: &mut [f32] = match active.converter.as_mut() {
            Some(converter) => {
                converted.clear();
                converter.process(&buffer, &mut converted);
                &mut converted
            }
            None => &mut buffer,
        };
        if to_push.is_empty() {
            continue;
        }
        let pushed_frames = (to_push.len() / device_channels) as u64;
        active_device_frames = active_device_frames.saturating_add(pushed_frames);

        // PLY-02：检查是否到达交叉淡入淡出触发点。
        let cf_ms = crossfade.duration_ms();
        let smart_silence = crossfade.smart_silence();
        if cf_ms > 0 {
            if smart_silence {
                loudness.feed(to_push);
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let has_fresh_next = prepared
                .as_ref()
                .is_some_and(|track| track.token == token_now);
            if has_fresh_next {
                if let Some(dur_ms) = active.duration_ms {
                    // 短于 2 倍过渡时长的曲目不做交叉淡变，避免整首歌被吞掉。
                    if dur_ms > u64::from(cf_ms).saturating_mul(2) {
                        let elapsed_ms = active_device_frames.saturating_mul(1_000)
                            / u64::from(device_format.sample_rate.max(1));
                        let remaining_ms = dur_ms.saturating_sub(elapsed_ms);
                        let trigger_by_time = remaining_ms <= u64::from(cf_ms);
                        let trigger_by_silence = smart_silence
                            && remaining_ms <= u64::from(cf_ms).saturating_add(3_000)
                            && loudness.is_trailing_silence(150);
                        if trigger_by_time || trigger_by_silence {
                            if let Some(next_prep) = prepared.take() {
                                let next_conv = match next_prep.converter {
                                    PreparedConverter::Reuse => {
                                        FormatConverter::new(next_prep.format, device_format)
                                            .ok()
                                            .flatten()
                                    }
                                    PreparedConverter::Direct => None,
                                    PreparedConverter::Convert(c) => Some(*c),
                                };
                                let next_active = ActiveTrack {
                                    track_id: next_prep.track_id,
                                    props: next_prep.props,
                                    decoder: next_prep.decoder,
                                    converter: next_conv,
                                    format: next_prep.format,
                                    duration_ms: next_prep.duration_ms,
                                    gain_db: next_prep.gain_db,
                                    gain_linear: next_prep.gain_linear,
                                };
                                let eff_ms = (remaining_ms as u32).min(cf_ms).max(100);
                                tracing::info!(
                                    target: "playback::crossfade",
                                    from = %active.track_id,
                                    to = %next_active.track_id,
                                    duration_ms = eff_ms,
                                    trigger_by_silence,
                                    "starting equal-power crossfade"
                                );
                                let next_track_id = next_active.track_id;
                                xfade = Some(ActiveCrossfade {
                                    next: next_active,
                                    mixer: CrossfadeMixer::new(
                                        device_format.sample_rate,
                                        device_format.channels,
                                        eff_ms,
                                    ),
                                    incoming_buf: Vec::with_capacity(device_channels * 4_096),
                                    incoming_converted: Vec::with_capacity(device_channels * 8_192),
                                    incoming_queue: Vec::with_capacity(device_channels * 8_192),
                                    outgoing_eof: false,
                                    incoming_eof: false,
                                    boundary_pushed: false,
                                    incoming_frames: 0,
                                });
                                // 同步登记淡出曲目与淡入曲目，确保交叉淡变后半段（timeline 已切至下一首）
                                // 驱逐淡出曲目时不会因快速短路漏关其仍被 active.decoder 占用的文件句柄。
                                let prep_ids = prepare_tracker.track_ids();
                                ctx.sync_tracked_next(
                                    None,
                                    None,
                                    &prep_ids,
                                    Some(next_track_id),
                                    Some(active.track_id),
                                );
                            }
                        }
                    }
                }
            }
        }

        // EQ 必须按设备采样率运行，所以放在重采样 / 声道映射之后；
        // 倍速不变调 / 跳过静音在 EQ 前运行（1.0× 且关闭跳过静音时完全旁路零开销）；
        // 限幅也放在 EQ 之后，才能拦住均衡器带来的正增益削波。
        let Some(final_push) = run_tempo(to_push, &mut stretched, &mut tempo_proc, tempo) else {
            continue;
        };
        emit_pcm_chunk(
            final_push,
            device_format,
            equalizer,
            &mut vocal,
            &mut crossfeed,
            fx,
            &mut limiter,
            ctx,
            tap,
        );
    }
}
