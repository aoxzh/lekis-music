//! 曲目解析、瞬态容错重试、防雪崩自动跳过、预解析与无缝衔接调度。

use super::state::{AutoSkipDirection, State};
use super::{
    EngineCommand, LoadErrorNotice, LoadOptions, PlaybackEndReason, SkippedTrackNotice,
    MAX_CONSECUTIVE_SKIPS, PREFETCH_QUEUE_LIMIT,
};
use crate::output::OutputMode;
use crate::session::{Session, SessionStartOptions};
use crate::{MediaLocation, MediaSource};
use lekis_types::{ErrorCode, LekisError, PlaybackState, Result, TrackId};
use std::time::Duration;
use tokio::sync::oneshot;

/// 瞬态音源/网络/超时错误触发单次重试前的有界退避时长（Issue #32）。
const TRANSIENT_RETRY_BACKOFF: Duration = Duration::from_millis(350);

/// 判定曲目加载失败是否属于瞬态音源/网络/超时类错误（不应触发连环 `auto_skip` 跳过整份队列）。
pub(crate) fn is_transient_load_error(err: &LekisError, location: Option<&MediaLocation>) -> bool {
    match err.code {
        ErrorCode::Network
        | ErrorCode::RateLimited
        | ErrorCode::Auth
        | ErrorCode::Cancelled
        | ErrorCode::NotImplemented
        | ErrorCode::Database => true,
        ErrorCode::Io => matches!(
            location,
            Some(MediaLocation::Vfs { .. } | MediaLocation::Url { .. })
        ),
        ErrorCode::NotFound
        | ErrorCode::Decode
        | ErrorCode::Unsupported
        | ErrorCode::InvalidArgument
        | ErrorCode::PermissionDenied
        | ErrorCode::Plugin
        | ErrorCode::Internal => false,
    }
}

enum RetryBackoffOutcome {
    Ready,
    Preempted,
    Paused,
}

impl State {
    /// 解析当前曲目并开始播放（若开启自动跳过，则遇到无法播放的曲目时在有界上限内跳至下一首）。
    pub(super) async fn load_current(&mut self) {
        self.load_current_with_skip(AutoSkipDirection::Forward)
            .await;
    }

    /// 解析当前曲目并开始播放；`skip_dir` 控制遇到不可播放曲目时是否及向哪一方向自动跳过。
    pub(super) async fn load_current_with_skip(&mut self, skip_dir: AutoSkipDirection) {
        self.load_current_with_options(skip_dir, LoadOptions::default())
            .await;
    }

    pub(super) async fn load_current_with_options(
        &mut self,
        skip_dir: AutoSkipDirection,
        options: LoadOptions,
    ) {
        let initial_pos = self.queue.position();
        let allow_auto_skip = skip_dir != AutoSkipDirection::None;
        let max_skips = if allow_auto_skip && self.auto_skip_unplayable {
            self.queue
                .len()
                .saturating_sub(1)
                .min(MAX_CONSECUTIVE_SKIPS)
        } else {
            0
        };
        let mut consecutive_skips = 0usize;
        let mut retried_corrupt_cache = false;
        let mut retried_transient = false;
        let mut requested_initial_pos = options.initial_position_ms.filter(|&ms| ms > 0);
        let mut start_paused = options.start_paused;

        loop {
            self.close_session();
            self.clear_active_track_state(!options.preserve_ab_loop);
            self.snap.track_id = self.queue.current();
            self.refresh_queue_fields();
            let Some(track_id) = self.snap.track_id else {
                self.snap.state = PlaybackState::Ended;
                self.snap.position_ms = 0;
                self.snap.duration_ms = 0;
                self.record_end(PlaybackEndReason::Stopped);
                return;
            };

            self.clear_end();
            self.snap.state = if start_paused {
                PlaybackState::Paused
            } else {
                PlaybackState::Loading
            };
            self.snap.position_ms = requested_initial_pos.unwrap_or(0);
            // 让界面马上看到"正在加载"（解析 / 打开网络源可能要好几秒）。
            self.publish();
            // 上一首预装过的媒体也许正好就是这一首（手动 Next / 回退），`resolve` 会复用它。
            let resolved = self.resolve(track_id).await;
            self.queued_media = None;
            // 先按用户的请求显示；会话真正开流后如果降级，会用实际模式覆盖。
            self.snap.output_mode = self.mode;

            let (failure_error, failure_is_transient) = match resolved {
                Ok(media) => {
                    // 时长先按解析结果填，解码器打开后会用真实值覆盖。
                    self.snap.duration_ms = media.duration_hint_ms;
                    // 打开会话可能很慢（网络源连不上时要等到连接超时）。这期间继续收命令：
                    // 换歌 / 换队列 / 退出 / 驱逐当前曲目直接放弃这次加载；驱逐无关曲目就地立刻响应；
                    // 暂停、播放、音量、跳转先记下来，会话开好后先暂停/定位再还原音量，绝不漏声。
                    let device_id = self.device_id.clone();
                    let start_media = media.clone();
                    let effective_mode = if self.tap.as_ref().is_some_and(|t| t.is_active()) {
                        OutputMode::Shared
                    } else {
                        self.mode
                    };
                    let start = Session::start_with_options(
                        &start_media,
                        device_id.as_deref(),
                        effective_mode,
                        self.effective_volume(),
                        self.handle.clone(),
                        self.eq.clone(),
                        self.crossfade.clone(),
                        self.tempo.clone(),
                        self.fx.clone(),
                        Some(self.meter.clone()),
                        Some(self.spectrum.clone()),
                        self.tap.clone(),
                        self.output_factory.clone(),
                        SessionStartOptions {
                            start_paused,
                            initial_position_ms: requested_initial_pos,
                            vfs_provider: self.vfs_provider.clone(),
                        },
                    );
                    tokio::pin!(start);
                    let mut pause_after = start_paused;
                    let mut seek_after: Option<u64> = None;
                    let started = loop {
                        tokio::select! {
                            result = &mut start => break Some(result),
                            command = self.inbox.recv() => {
                                match command {
                                    None | Some(EngineCommand::Shutdown) => {
                                        self.pending.push_front(EngineCommand::Shutdown);
                                        break None;
                                    }
                                    Some(
                                        cmd @ (EngineCommand::SetQueue { .. }
                                        | EngineCommand::RestoreQueue { .. }
                                        | EngineCommand::JumpToQueueIndex(_)
                                        | EngineCommand::Next
                                        | EngineCommand::Previous),
                                    ) => {
                                        self.pending.push_front(cmd);
                                        break None;
                                    }
                                    Some(
                                        EngineCommand::EvictTrack {
                                            track_id: evict_id,
                                            remove_from_queue,
                                            reply,
                                        },
                                    ) => {
                                        if evict_id == track_id {
                                            self.pending.push_front(EngineCommand::EvictTrack {
                                                track_id: evict_id,
                                                remove_from_queue,
                                                reply,
                                            });
                                            break None;
                                        }
                                        // 正在加载的不是待删曲目：立刻释放预解析缓存/队列条目并答复，
                                        // 不阻塞磁盘删除，也不中断慢网络加载。
                                        self.drain_prefetch();
                                        let mut evicted = self
                                            .prefetched
                                            .iter()
                                            .any(|(id, _)| *id == evict_id);
                                        self.prefetched.retain(|(id, _)| *id != evict_id);
                                        if self
                                            .queued_media
                                            .as_ref()
                                            .is_some_and(|(id, _)| *id == evict_id)
                                        {
                                            self.queued_media = None;
                                            evicted = true;
                                        }
                                        if self.queued_next == Some(evict_id) {
                                            self.queued_next = None;
                                            evicted = true;
                                        }
                                        if remove_from_queue {
                                            let outcome = self.queue.remove_track(evict_id);
                                            if outcome.removed_count > 0 {
                                                self.queue_dirty = true;
                                                evicted = true;
                                                if self.queue.is_empty() {
                                                    self.snap.queue_session_id =
                                                        self.alloc_queue_session_id();
                                                }
                                                self.refresh_queue_fields();
                                            }
                                        }
                                        let _ = reply.send(evicted);
                                    }
                                    Some(EngineCommand::QueryQueueVersion(reply)) => {
                                        self.refresh_queue_fields();
                                        let _ = reply.send(self.snap.queue_version);
                                    }
                                    Some(EngineCommand::Pause) => {
                                        pause_after = true;
                                        self.snap.state = PlaybackState::Paused;
                                    }
                                    Some(EngineCommand::Play) => {
                                        pause_after = false;
                                        self.snap.state = PlaybackState::Loading;
                                    }
                                    Some(EngineCommand::SetVolume(v)) => {
                                        self.snap.volume = v.clamp(0.0, 1.0);
                                    }
                                    Some(EngineCommand::SetDuck(d)) => {
                                        self.duck = d.clamp(0.0, 1.0);
                                    }
                                    Some(EngineCommand::Seek(ms)) => {
                                        seek_after = Some(ms);
                                        self.snap.position_ms = ms;
                                    }
                                    Some(EngineCommand::SetAutoSkipUnplayable(enabled)) => {
                                        self.auto_skip_unplayable = enabled;
                                    }
                                    Some(other) => self.pending.push_back(other),
                                }
                                self.publish();
                            }
                        }
                    };
                    let Some(started) = started else {
                        tracing::debug!(target: "playback", %track_id, "load abandoned for a newer command");
                        return;
                    };
                    match started {
                        Ok(mut session) => {
                            // 严格顺序：若需暂停或加载期间收到新 Seek，必须先暂停并完成定位，
                            // 最后才应用目标音量，绝不在 0:00 处以满音量漏声。
                            if pause_after && !session.is_paused() {
                                session.set_volume(0.0);
                                if let Err(e) = session.pause() {
                                    tracing::warn!(target: "playback", error = %e, "cannot pause output");
                                }
                            }
                            if let Some(ms) = seek_after {
                                if !pause_after {
                                    session.set_volume(0.0);
                                }
                                match session.seek(ms) {
                                    Ok(()) => self.snap.position_ms = ms,
                                    Err(e) => {
                                        tracing::warn!(target: "playback", position_ms = ms, error = %e, "seek after load failed")
                                    }
                                }
                            } else {
                                self.snap.position_ms = session.position_ms();
                            }
                            session.set_volume(self.effective_volume());
                            if !pause_after && session.is_paused() {
                                if let Err(e) = session.resume() {
                                    tracing::warn!(target: "playback", error = %e, "cannot resume pre-paused output");
                                }
                            }
                            if let Some(duration) = session.duration_ms() {
                                self.snap.duration_ms = duration;
                            }
                            self.last_track_generation = session
                                .audible_track()
                                .map(|track| track.generation)
                                .unwrap_or(0);
                            self.last_audible_splice_count = session.splice_count();
                            self.last_decoded_splice_count = session.splice_count();
                            // 请求独占但设备忙 / 格式不支持时会话已退回共享：快照必须反映实际模式。
                            self.snap.output_mode = session.output_mode();
                            tracing::debug!(
                                target: "playback",
                                %track_id,
                                rate = session.format().sample_rate,
                                channels = session.format().channels,
                                device_rate = session.device_format().sample_rate,
                                device_channels = session.device_format().channels,
                                bit_perfect = session.native_bit_perfect(),
                                actual_mode = ?session.output_mode(),
                                "playing"
                            );
                            if pause_after {
                                self.snap.state = PlaybackState::Paused;
                            } else {
                                self.snap.state = PlaybackState::Playing;
                            }
                            let _ = self.load_error_watch_tx.send(None);
                            self.session = Some(session);
                            self.current_media = Some(media);
                            // 先把下一首解析好，再尽量立刻预装进当前会话（无缝换曲）。
                            self.spawn_prefetch();
                            self.drain_prefetch();
                            self.pump_gapless();
                            return;
                        }
                        Err(e) => {
                            // 没有音频设备、格式不支持、文件坏了……都不 panic。
                            tracing::warn!(target: "playback", %track_id, error = %e, "cannot start playback session");
                            // 本地缓存 / 离线文件解码或探测失败：作废损坏缓存条目并向原源执行一次有界重试。
                            if !retried_corrupt_cache
                                && matches!(
                                    e.code,
                                    ErrorCode::Decode | ErrorCode::Unsupported | ErrorCode::Io
                                )
                            {
                                if let MediaLocation::CachedFile { path } = &start_media.location {
                                    tracing::warn!(
                                        target: "playback",
                                        %track_id,
                                        path = %path,
                                        error = %e,
                                        "cached audio failed to decode; invalidating cache and retrying original source"
                                    );
                                    self.invalidate_cached_media(track_id, path.clone()).await;
                                    self.prefetched.retain(|(id, _)| *id != track_id);
                                    if self
                                        .queued_media
                                        .as_ref()
                                        .is_some_and(|(id, _)| *id == track_id)
                                    {
                                        self.queued_media = None;
                                    }
                                    retried_corrupt_cache = true;
                                    if pause_after {
                                        self.snap.state = PlaybackState::Paused;
                                        return;
                                    }
                                    continue;
                                }
                            }
                            if pause_after {
                                self.snap.state = PlaybackState::Paused;
                                return;
                            }
                            let transient =
                                is_transient_load_error(&e, Some(&start_media.location));
                            (e, transient)
                        }
                    }
                }
                Err(e) => {
                    tracing::warn!(target: "playback", %track_id, error = %e, "cannot resolve track");
                    if start_paused {
                        self.snap.state = PlaybackState::Paused;
                        return;
                    }
                    let transient = is_transient_load_error(&e, None);
                    (e, transient)
                }
            };

            // 检查自动跳过前是否已收到抢占命令（换歌 / 暂停 / 驱逐 / 退出）。
            let mut preempted = false;
            let mut paused_by_user = false;
            while let Ok(cmd) = self.inbox.try_recv() {
                match cmd {
                    EngineCommand::Shutdown
                    | EngineCommand::SetQueue { .. }
                    | EngineCommand::RestoreQueue { .. }
                    | EngineCommand::JumpToQueueIndex(_)
                    | EngineCommand::Next
                    | EngineCommand::Previous
                    | EngineCommand::EvictTrack { .. } => {
                        self.pending.push_front(cmd);
                        preempted = true;
                        break;
                    }
                    EngineCommand::QueryQueueVersion(reply) => {
                        self.refresh_queue_fields();
                        let _ = reply.send(self.snap.queue_version);
                    }
                    EngineCommand::Pause => {
                        paused_by_user = true;
                        self.snap.state = PlaybackState::Paused;
                    }
                    EngineCommand::SetAutoSkipUnplayable(enabled) => {
                        self.auto_skip_unplayable = enabled;
                    }
                    other => self.pending.push_back(other),
                }
            }
            if preempted {
                return;
            }
            if paused_by_user {
                self.snap.state = PlaybackState::Paused;
                return;
            }

            let failure_reason = failure_error.to_string();
            // Issue #32：瞬态音源/网络/超时/限流/鉴权/取消错误不能触发连环 auto_skip 跳过整份队列。
            // 先对当前曲目带退避重试一次；若重试仍失败则上报单条错误并暂停在当前曲目。
            if failure_is_transient {
                if !retried_transient {
                    retried_transient = true;
                    self.prefetched.retain(|(id, _)| *id != track_id);
                    if self
                        .queued_media
                        .as_ref()
                        .is_some_and(|(id, _)| *id == track_id)
                    {
                        self.queued_media = None;
                    }
                    tracing::warn!(
                        target: "playback",
                        %track_id,
                        code = %failure_error.code.as_str(),
                        reason = %failure_reason,
                        "transient load error; retrying same track once after backoff"
                    );
                    match self
                        .wait_retry_backoff(track_id, TRANSIENT_RETRY_BACKOFF)
                        .await
                    {
                        RetryBackoffOutcome::Ready => continue,
                        RetryBackoffOutcome::Preempted => return,
                        RetryBackoffOutcome::Paused => {
                            self.snap.state = PlaybackState::Paused;
                            return;
                        }
                    }
                }
                tracing::warn!(
                    target: "playback",
                    %track_id,
                    code = %failure_error.code.as_str(),
                    reason = %failure_reason,
                    "transient source/network failure persisted after retry; pausing without cascade auto-skip"
                );
                self.record_load_error(LoadErrorNotice {
                    track_id,
                    code: failure_error.code,
                    reason: failure_reason,
                    transient: true,
                });
                self.snap.state = PlaybackState::Paused;
                return;
            }

            if allow_auto_skip && self.auto_skip_unplayable && consecutive_skips < max_skips {
                let prev_pos = self.queue.position();
                let advanced = match skip_dir {
                    AutoSkipDirection::Forward => {
                        // 失败自动跳过按用户方向寻找「不同」的候选曲目：即使处于 RepeatMode::One，
                        // 也必须越过当前坏曲目继续前进，并防止绕回起点死循环。
                        self.queue.advance(true).is_some()
                            && self.queue.position() != prev_pos
                            && self.queue.position() != initial_pos
                    }
                    AutoSkipDirection::Backward => {
                        self.queue.previous().is_some()
                            && self.queue.position() != prev_pos
                            && self.queue.position() != initial_pos
                    }
                    AutoSkipDirection::None => false,
                };
                if advanced {
                    consecutive_skips += 1;
                    retried_corrupt_cache = false;
                    retried_transient = false;
                    // 自动跳过到下一首后不再沿用前一首的起始定位或预暂停状态。
                    requested_initial_pos = None;
                    start_paused = false;
                    tracing::info!(
                        target: "playback",
                        skipped_track = %track_id,
                        consecutive_skips,
                        direction = ?skip_dir,
                        reason = %failure_reason,
                        "auto-skipping unplayable track"
                    );
                    let _ = self.skipped_tx.send(SkippedTrackNotice {
                        track_id,
                        reason: failure_reason,
                    });
                    self.refresh_queue_fields();
                    self.publish();
                    continue;
                }
                if self.queue.position() != prev_pos {
                    self.queue.set_position(prev_pos);
                }
            }

            self.record_load_error(LoadErrorNotice {
                track_id,
                code: failure_error.code,
                reason: failure_reason,
                transient: false,
            });
            // 整批尝试均失败、无下一首或到达跳过上限：保持 / 回滚到起始曲目并暂停，避免队列游标丢失或停在任意失败项上。
            if self.queue.position() != initial_pos {
                self.queue.set_position(initial_pos);
                self.snap.track_id = self.queue.current();
                self.refresh_queue_fields();
            }
            self.snap.state = PlaybackState::Paused;
            return;
        }
    }

    fn record_load_error(&self, notice: LoadErrorNotice) {
        let _ = self.load_error_watch_tx.send(Some(notice.clone()));
        let _ = self.load_error_tx.send(notice);
    }

    /// 瞬态失败重试退避期间继续响应抢占命令（换歌 / 暂停 / 驱逐 / 退出），避免阻塞用户交互。
    async fn wait_retry_backoff(
        &mut self,
        track_id: TrackId,
        delay: Duration,
    ) -> RetryBackoffOutcome {
        let sleep = tokio::time::sleep(delay);
        tokio::pin!(sleep);
        loop {
            tokio::select! {
                _ = &mut sleep => return RetryBackoffOutcome::Ready,
                command = self.inbox.recv() => {
                    match command {
                        None | Some(EngineCommand::Shutdown) => {
                            self.pending.push_front(EngineCommand::Shutdown);
                            return RetryBackoffOutcome::Preempted;
                        }
                        Some(
                            cmd @ (EngineCommand::SetQueue { .. }
                            | EngineCommand::RestoreQueue { .. }
                            | EngineCommand::JumpToQueueIndex(_)
                            | EngineCommand::Next
                            | EngineCommand::Previous),
                        ) => {
                            self.pending.push_front(cmd);
                            return RetryBackoffOutcome::Preempted;
                        }
                        Some(EngineCommand::EvictTrack {
                            track_id: evict_id,
                            remove_from_queue,
                            reply,
                        }) => {
                            if evict_id == track_id {
                                self.pending.push_front(EngineCommand::EvictTrack {
                                    track_id: evict_id,
                                    remove_from_queue,
                                    reply,
                                });
                                return RetryBackoffOutcome::Preempted;
                            }
                            self.drain_prefetch();
                            let mut evicted =
                                self.prefetched.iter().any(|(id, _)| *id == evict_id);
                            self.prefetched.retain(|(id, _)| *id != evict_id);
                            if remove_from_queue {
                                let outcome = self.queue.remove_track(evict_id);
                                if outcome.removed_count > 0 {
                                    self.queue_dirty = true;
                                    evicted = true;
                                    if self.queue.is_empty() {
                                        self.snap.queue_session_id = self.alloc_queue_session_id();
                                    }
                                    self.refresh_queue_fields();
                                }
                            }
                            let _ = reply.send(evicted);
                        }
                        Some(EngineCommand::QueryQueueVersion(reply)) => {
                            self.refresh_queue_fields();
                            let _ = reply.send(self.snap.queue_version);
                        }
                        Some(EngineCommand::Pause) => {
                            self.snap.state = PlaybackState::Paused;
                            return RetryBackoffOutcome::Paused;
                        }
                        Some(EngineCommand::SetVolume(v)) => {
                            self.snap.volume = v.clamp(0.0, 1.0);
                        }
                        Some(EngineCommand::SetDuck(d)) => {
                            self.duck = d.clamp(0.0, 1.0);
                        }
                        Some(EngineCommand::SetAutoSkipUnplayable(enabled)) => {
                            self.auto_skip_unplayable = enabled;
                        }
                        Some(other) => self.pending.push_back(other),
                    }
                    self.publish();
                }
            }
        }
    }

    /// 通知上层作废损坏的本地缓存 / 离线条目并等待其完成，确保后续重试直接回源。
    pub(super) async fn invalidate_cached_media(&mut self, track_id: TrackId, path: String) {
        let Some(tx) = self.cache_invalidator.clone() else {
            return;
        };
        let (ack_tx, ack_rx) = oneshot::channel();
        if tx.send((track_id, path, ack_tx)).await.is_ok() {
            let _ = ack_rx.await;
        }
    }

    /// 优先用预解析结果，否则现场向 resolver 要。
    pub(super) async fn resolve(&mut self, track_id: TrackId) -> Result<MediaSource> {
        self.drain_prefetch();
        if let Some(pos) = self.prefetched.iter().position(|(id, _)| *id == track_id) {
            if let Some((_, media)) = self.prefetched.remove(pos) {
                return Ok(media);
            }
        }
        // 手动切到已经预装的那一首：媒体已经解析过，不用再走一遍网络 / 源选择。
        if let Some((id, _)) = self.queued_media.as_ref() {
            if *id == track_id {
                if let Some((_, media)) = self.queued_media.take() {
                    return Ok(media);
                }
            }
        }
        let (tx, rx) = oneshot::channel();
        self.resolver
            .send((track_id, tx))
            .await
            .map_err(|_| LekisError::internal("resolver channel closed"))?;
        match rx.await {
            Ok(result) => result,
            Err(_) => Err(LekisError::internal("resolver dropped the request")),
        }
    }

    /// 把一条预解析结果写入缓存（去重并受 [`PREFETCH_QUEUE_LIMIT`] 上限约束）。
    pub(super) fn store_prefetch(&mut self, id: TrackId, result: Result<MediaSource>) {
        match result {
            Ok(media) => {
                if self.prefetched.iter().any(|(existing, _)| *existing == id) {
                    return;
                }
                self.prefetched.push_back((id, media));
                while self.prefetched.len() > PREFETCH_QUEUE_LIMIT {
                    self.prefetched.pop_front();
                }
            }
            Err(e) => {
                tracing::debug!(target: "playback", %id, error = %e, "prefetch failed");
            }
        }
    }

    /// 收集后台预解析任务的结果。
    pub(super) fn drain_prefetch(&mut self) {
        while let Ok((id, result)) = self.prefetch_rx.try_recv() {
            self.store_prefetch(id, result);
        }
    }

    /// 是否需要预装下一首（开启无缝播放或交叉淡入淡出时都需要；A-B 复读激活时抑制预装与交叉淡变）。
    pub(super) fn needs_preopen(&self) -> bool {
        !self.ab_loop_active() && (self.gapless || self.crossfade.duration_ms() > 0)
    }

    /// 后台解析下一首，结果进 `prefetch_rx`。
    pub(super) fn spawn_prefetch(&mut self) {
        if !self.needs_preopen() {
            return;
        }
        let Some(next) = self.gapless_lookahead() else {
            return;
        };
        if self.queued_next == Some(next)
            || self.current_media.as_ref().map(|m| m.track_id) == Some(next)
            || self.prefetched.iter().any(|(id, _)| *id == next)
        {
            return;
        }
        let resolver = self.resolver.clone();
        let results = self.prefetch_tx.clone();
        // 后台任务独立跑：不阻塞引擎命令循环，解析失败也只是丢掉这条缓存。
        tokio::spawn(async move {
            let (tx, rx) = oneshot::channel();
            if resolver.send((next, tx)).await.is_err() {
                return;
            }
            if let Ok(result) = rx.await {
                let _ = results.send((next, result));
            }
        });
    }

    /// 把已经解析好的下一首交给会话预装（同一条输出流里拼接）。
    ///
    /// 只预装一首，样本不会整首缓存；解码线程解多少写多少，环形缓冲仍然只有 300 ms。
    pub(super) fn pump_gapless(&mut self) {
        if !self.needs_preopen() || self.session.is_none() {
            return;
        }
        // 独占请求但退回到共享采样率锁定的会话（如 Android USB 共享锁）不做样本级拼接，
        // 避免把下一首不同采样率的曲目锁死在旧共享流上；真正的原生比特完美独占流允许预装，
        // 会话解码线程仅在采样率、位深、声道数完全一致时执行比特完美无缝拼接。
        let is_native = self
            .session
            .as_ref()
            .is_some_and(Session::native_bit_perfect);
        if self.mode == OutputMode::Exclusive && !is_native {
            return;
        }
        if is_native && !self.gapless {
            return;
        }
        // 解码线程可能已经拼上了下一首（还没播到）：先推进内部媒体状态，
        // 这样下面算出来的是「下下首」。
        self.observe_decoded_splices();
        let Some(next) = self.gapless_lookahead() else {
            return;
        };
        if self.queued_next == Some(next) {
            return;
        }
        // repeat-one 或相同曲目紧邻：仅当 current_media 本身就是 next 时才直接复用，
        // 避免双曲 RepeatMode::All / [A, B, A] 在 B 提前拼接后误将 media_B 复用为 A。
        let media = if self
            .current_media
            .as_ref()
            .is_some_and(|m| m.track_id == next)
        {
            self.current_media.clone()
        } else {
            self.take_prefetched(next)
        };
        let Some(media) = media else {
            return;
        };
        let Some(session) = self.session.as_mut() else {
            return;
        };
        session.queue_next(media.clone());
        self.queued_next = Some(next);
        self.queued_media = Some((next, media));
    }

    /// 解码侧拼接次数增加：被预装的那首已经接上解码器，内部媒体状态前移。
    ///
    /// 这时**不**推进队列游标（UI 还应该显示上一首，直到可听边界到达）。
    pub(super) fn observe_decoded_splices(&mut self) {
        let Some(session) = self.session.as_ref() else {
            return;
        };
        let decoded = session.splice_count();
        if decoded <= self.last_decoded_splice_count {
            return;
        }
        let steps = decoded - self.last_decoded_splice_count;
        self.last_decoded_splice_count = decoded;
        for _ in 0..steps {
            if let Some((_id, media)) = self.queued_media.take() {
                self.current_media = Some(media);
            }
            self.queued_next = None;
        }
        tracing::debug!(
            target: "playback::gapless",
            decoded_splices = decoded,
            "decoder spliced the next track; queue cursor still waits for the audible boundary"
        );
    }

    /// 无缝播放当前应该预装的曲目（考虑已经拼接、但还没可听的那一首）。
    pub(super) fn gapless_lookahead(&self) -> Option<TrackId> {
        if !self.needs_preopen() || self.session.is_none() {
            return None;
        }
        let decoded_ahead = self
            .session
            .as_ref()?
            .splice_count()
            .saturating_sub(self.last_audible_splice_count);
        let steps = usize::try_from(decoded_ahead)
            .unwrap_or(usize::MAX)
            .saturating_add(1);
        self.queue.peek_next_steps(steps)
    }

    /// 队列编辑后，「下一首」可能变了：让会话丢掉已经预装的那一首。
    pub(super) fn invalidate_gapless_next(&mut self) {
        self.queued_next = None;
        self.queued_media = None;
        self.gapless_next_invalidated = true;
        if let Some(session) = self.session.as_mut() {
            session.clear_next();
        }
    }

    /// 队列游标或顺序变化后核对一次：预装或已提前拼接的下一首还是不是当前队列的下一首。
    pub(super) fn sync_gapless_next(&mut self) {
        // 先把解码侧已经拼接的曲目前移，避免把「已经接上的那一首」当成过期预装清掉。
        self.observe_decoded_splices();
        if let Some(session) = self.session.as_ref() {
            let decoded_ahead = session
                .splice_count()
                .saturating_sub(self.last_audible_splice_count);
            if decoded_ahead > 0 {
                let expected = usize::try_from(decoded_ahead)
                    .ok()
                    .and_then(|steps| self.queue.peek_next_steps(steps));
                if session.active_track_id() != expected {
                    self.invalidate_gapless_next();
                    return;
                }
            }
        }
        let Some(queued) = self.queued_next else {
            return;
        };
        if self.gapless_lookahead() != Some(queued) {
            self.invalidate_gapless_next();
        }
    }

    /// 从预解析缓存里取出一首（如果有）。
    pub(super) fn take_prefetched(&mut self, track_id: TrackId) -> Option<MediaSource> {
        let pos = self.prefetched.iter().position(|(id, _)| *id == track_id)?;
        self.prefetched.remove(pos).map(|(_, media)| media)
    }

    /// 回写队列相关的快照字段。
    pub(super) fn refresh_queue_fields(&mut self) {
        self.snap.queue_len = self.queue.len() as u32;
        self.snap.queue_index = self.queue.position().map(|i| i as u32);
        self.snap.track_id = self.queue.current();
        self.snap.repeat = self.queue.repeat();
        self.snap.shuffle = self.queue.shuffle();
        if self.queue_dirty {
            self.queue_dirty = false;
            self.snap.queue = std::sync::Arc::from(self.queue.ordered());
            self.snap.queue_version = self.snap.queue_version.wrapping_add(1);
        }
    }
}
