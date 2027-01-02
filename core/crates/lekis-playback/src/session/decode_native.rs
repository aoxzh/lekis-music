//! 比特完美独占模式（含 DoP）解码循环与同格式无缝拼接。

use super::worker::{
    apply_seek_native, is_transient_decode_error, prepare_next_native,
    transient_decode_retry_delay, wait_transient_retry, EvictWorkerOutcome, NativeActiveTrack,
    PreparedNativeResult, PreparedNativeTrack, PreparingTracker, WorkerCmd, WorkerCtx,
    MAX_TRANSIENT_DECODE_RETRIES,
};
use super::PUMP_INTERVAL;
use crate::crossfade::CrossfadeControl;
use crate::dsp::DspFxControl;
use crate::gapless::TrackSignalMeta;
use crate::vfs_provider::VfsProvider;
use lekis_types::ErrorCode;
use std::sync::atomic::Ordering;
use std::sync::mpsc::{self, Receiver, TryRecvError};
use std::sync::Arc;
use std::time::Duration;
use tokio::runtime::Handle;

/// 比特完美解码循环（PLY-05 + 同格式样本级无缝拼接）。
///
/// - **不**套 ReplayGain、音量、EQ、交叉馈送、平衡或限幅器，也**不**重采样；
/// - 预装的下一首若采样率、位深（`NativeSampleFormat`）、声道数及 DoP 状态与当前流完全一致，
///   EOF 时直接在同一条 `i32` 环形缓冲无缝拼接，不重启独占设备；
/// - 若下一首格式不同，安全放弃预装并在 EOF 通知引擎重启会话重新协商硬件格式。
pub(super) fn decode_loop_native(
    mut active: NativeActiveTrack,
    ctx: &mut WorkerCtx<i32>,
    commands: Receiver<WorkerCmd>,
    handle: Handle,
    vfs_provider: Arc<dyn VfsProvider>,
    crossfade: &CrossfadeControl,
    fx: &DspFxControl,
) {
    let channels = active.format.channels.max(1);
    let mut buffer: Vec<i32> = Vec::with_capacity(usize::from(channels) * 4_096);
    let pump_threshold = usize::from(channels) * 1_024;
    let (prepare_tx, prepare_rx) = mpsc::channel::<PreparedNativeResult>();
    let mut prepare_tracker = PreparingTracker::new(prepare_rx, ctx.releasing_track.clone());
    let mut prepared: Option<PreparedNativeTrack> = None;
    let mut preparing_token: Option<u64> = None;
    let mut pending_flush_seq: Option<u64> = None;
    let mut eof_flushed = false;
    let mut transient_decode_retries = 0usize;

    loop {
        if ctx.stop.load(Ordering::Relaxed) {
            return;
        }
        // 0) 先回收已结束的比特完美预装线程，再同轮排空结果通道，避免句柄脱离 `tracked_next`。
        let mut prepare_changed = prepare_tracker.reap_finished();
        while let Ok(msg) = prepare_tracker.try_recv() {
            prepare_changed = true;
            if preparing_token == Some(msg.token) {
                preparing_token = None;
            }
            if msg.token != ctx.next_token.load(Ordering::Acquire) {
                continue;
            }
            match msg.result {
                Ok(Some(track)) => {
                    tracing::debug!(
                        target: "playback::gapless",
                        from = %active.track_id,
                        to = %track.track_id,
                        rate = track.format.sample_rate,
                        channels = track.format.channels,
                        native = ?active.native,
                        dop = active.use_dop,
                        "bit-perfect next track matches exact format; armed for gapless splice"
                    );
                    prepared = Some(track);
                }
                Ok(None) => {
                    prepared = None;
                }
                Err(e) => {
                    tracing::warn!(
                        target: "playback::gapless",
                        error = %e,
                        "bit-perfect pre-open failed; will restart stream at EOF"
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
                None,
                None,
            );
        }

        // 1) 控制命令。
        loop {
            match commands.try_recv() {
                Ok(WorkerCmd::Seek(ms)) => {
                    ctx.seen_seek_epoch = ctx.seek_epoch.load(Ordering::Acquire);
                    ctx.clear_pending_pcm();
                    eof_flushed = false;
                    transient_decode_retries = 0;
                    if let Some(outcome) = apply_seek_native(&mut *active.decoder, ctx, ms) {
                        pending_flush_seq = outcome.pending_flush;
                    }
                }
                Ok(WorkerCmd::QueueNext { media, token }) => {
                    prepared = None;
                    preparing_token = Some(token);
                    let media = *media;
                    let target_track_id = media.track_id;
                    let expected_fmt = active.format;
                    let expected_native = active.native;
                    let expected_dop = active.use_dop;
                    let dop_enabled = fx.dop_enabled();
                    let h = handle.clone();
                    let vfs_provider = vfs_provider.clone();
                    let tx = prepare_tx.clone();
                    if let Ok(join) = std::thread::Builder::new()
                        .name("lekis-prepare-native".to_string())
                        .spawn(move || {
                            let res = prepare_next_native(
                                &media,
                                token,
                                expected_fmt,
                                expected_native,
                                expected_dop,
                                dop_enabled,
                                &h,
                                vfs_provider,
                            );
                            let _ = tx.send(PreparedNativeResult { token, result: res });
                        })
                    {
                        prepare_tracker.push(target_track_id, join);
                    }
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(
                        Some(token),
                        prepared.as_ref().map(|p| p.track_id),
                        &prep_ids,
                        None,
                        None,
                    );
                }
                Ok(WorkerCmd::ClearNext) => {
                    prepared = None;
                    preparing_token = None;
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(None, None, &prep_ids, None, None);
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
                    let mut kept = Vec::new();
                    while let Ok(msg) = prepare_tracker.try_recv() {
                        if msg
                            .result
                            .as_ref()
                            .ok()
                            .and_then(|o| o.as_ref())
                            .is_some_and(|track| track.track_id == track_id)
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
                        None,
                        None,
                    );
                    let outcome = if active.track_id == track_id {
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

        // 1.5) 暂停态 seek 等待回调确认清空后再继续解码写缓冲。
        if let Some(seq) = pending_flush_seq {
            if ctx.progress.is_flush_acked(seq) {
                ctx.progress.reset_samples();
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

        // 3) 解一块原生样本，原样写进 i32 环形缓冲。
        buffer.clear();
        let mut transient_fatal = false;
        let at_end = match active.decoder.decode_next_native(&mut buffer) {
            Ok(true) => {
                transient_decode_retries = 0;
                false
            }
            Ok(false) => {
                transient_decode_retries = 0;
                true
            }
            Err(e) if e.code == ErrorCode::Cancelled => {
                tracing::debug!(target: "playback", error = %e, "native decode cancelled, stopping worker");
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
                        "transient mid-track native decode error; retrying same track"
                    );
                    let _ = wait_transient_retry(
                        delay,
                        &ctx.stop,
                        &ctx.seek_epoch,
                        ctx.seen_seek_epoch,
                    );
                    continue;
                }
                tracing::warn!(
                    target: "playback",
                    track = %active.track_id,
                    error = %e,
                    "transient mid-track native decode error persisted; handing off to engine for recovery"
                );
                ctx.record_decode_error(active.track_id, e);
                prepared = None;
                transient_fatal = true;
                true
            }
            Err(e) => {
                tracing::warn!(target: "playback", error = %e, "native decode failed, ending track");
                true
            }
        };

        if at_end {
            // 若下一首预装线程正在后台打开且尚未超时，短暂等待避免短曲目错失同格式拼接。
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let allow_gapless = crossfade.gapless() && !transient_fatal;
            if prepared.is_none() && preparing_token == Some(token_now) && allow_gapless {
                if let Ok(msg) = prepare_tracker.recv_timeout(Duration::from_millis(120)) {
                    if preparing_token == Some(msg.token) {
                        preparing_token = None;
                    }
                    if msg.token == ctx.next_token.load(Ordering::Acquire) {
                        if let Ok(Some(track)) = msg.result {
                            prepared = Some(track);
                        }
                    }
                }
            }
            let token_now = ctx.next_token.load(Ordering::Acquire);
            let fresh = prepared.as_ref().is_some_and(|t| t.token == token_now);
            if fresh && allow_gapless {
                if let Some(next) = prepared.take() {
                    let start_pushed = ctx
                        .progress
                        .pushed_samples()
                        .saturating_add(ctx.pending_pcm_len() as u64);
                    let splice_count = ctx.splices.fetch_add(1, Ordering::AcqRel) + 1;
                    let generation = ctx.timeline.push_boundary_with_meta(
                        start_pushed,
                        next.track_id,
                        next.duration_ms,
                        next.format,
                        splice_count,
                        0,
                        TrackSignalMeta {
                            props: next.props,
                            replaygain_db: None,
                        },
                    );
                    ctx.eof.store(false, Ordering::Release);
                    tracing::info!(
                        target: "playback::gapless",
                        from = %active.track_id,
                        to = %next.track_id,
                        splice_sample = start_pushed,
                        generation,
                        splice_count,
                        bit_perfect = true,
                        "bit-perfect gapless splice: exact format match in same exclusive stream"
                    );
                    active.track_id = next.track_id;
                    active.decoder = next.decoder;
                    active.format = next.format;
                    active.duration_ms = next.duration_ms;
                    let prep_ids = prepare_tracker.track_ids();
                    ctx.sync_tracked_next(None, None, &prep_ids, None, None);
                    continue;
                }
            }
            if ctx.has_pending_pcm()
                || ctx.seek_epoch.load(Ordering::Acquire) != ctx.seen_seek_epoch
                || ctx.evict_epoch.load(Ordering::Acquire) != ctx.seen_evict_epoch
            {
                eof_flushed = true;
                continue;
            }
            ctx.eof.store(true, Ordering::Release);
            return;
        }

        if buffer.is_empty() {
            continue;
        }
        ctx.push_samples(&buffer);
    }
}
