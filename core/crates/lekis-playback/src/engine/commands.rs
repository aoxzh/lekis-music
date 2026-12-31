//! 引擎命令分发（`EngineCommand` 处理）。

use super::state::{AutoSkipDirection, State};
use super::{EngineCommand, LoadOptions, PlaybackEndReason};
use crate::output::OutputMode;
use crate::session::EvictSessionOutcome;
use lekis_types::{LekisError, PlaybackState, RepeatMode};

impl State {
    /// 处理一条命令（不含 Shutdown）。
    pub(super) async fn handle(&mut self, cmd: EngineCommand) {
        if self.preview.is_some()
            && !matches!(
                &cmd,
                EngineCommand::FinishSourcePreview { .. }
                    | EngineCommand::SetVolume(_)
                    | EngineCommand::SetDuck(_)
                    | EngineCommand::AutoplayAppend { .. }
            )
        {
            let _ = self.finish_preview(false);
        }
        match cmd {
            EngineCommand::PreviewSource { id, media, reply } => {
                let result = self.start_preview(id, media).await;
                if reply.send(result).is_err() && self.preview.is_some() {
                    let _ = self.finish_preview(false);
                }
                return;
            }
            EngineCommand::FinishSourcePreview { id, keep, reply } => {
                let result = if self.preview.as_ref().is_some_and(|active| active.id == id) {
                    self.finish_preview(keep)
                } else {
                    Err(LekisError::invalid("试听已结束"))
                };
                let _ = reply.send(result);
            }
            EngineCommand::ReloadSource(track) => {
                self.invalidate_prefetch();
                self.queued_media = None;
                if self.snap.track_id == Some(track) {
                    self.reopen_session().await;
                }
            }
            EngineCommand::EvictTrack {
                track_id,
                remove_from_queue,
                reply,
            } => {
                self.drain_prefetch();
                let mut evicted = self.prefetched.iter().any(|(id, _)| *id == track_id);
                self.invalidate_prefetch();
                if self
                    .queued_media
                    .as_ref()
                    .is_some_and(|(id, _)| *id == track_id)
                {
                    self.queued_media = None;
                    evicted = true;
                }
                if self.queued_next == Some(track_id) {
                    self.queued_next = None;
                    evicted = true;
                }

                if remove_from_queue {
                    let outcome = self.queue.remove_track(track_id);
                    if outcome.removed_count > 0 {
                        self.queue_dirty = true;
                        evicted = true;
                    }
                    let audible_is_target = self
                        .session
                        .as_ref()
                        .is_some_and(|s| s.audible_track().map(|t| t.track_id) == Some(track_id));
                    if outcome.was_current
                        || audible_is_target
                        || self.snap.track_id == Some(track_id)
                    {
                        let was_playing = self.snap.state == PlaybackState::Playing;
                        self.close_session_releasing(track_id);
                        self.ab_loop_a_ms = None;
                        self.ab_loop_b_ms = None;
                        self.snap.ab_loop_a_ms = None;
                        self.snap.ab_loop_b_ms = None;
                        self.current_media = None;
                        self.queued_media = None;
                        self.queued_next = None;
                        self.gapless_next_invalidated = false;
                        self.last_track_generation = 0;
                        self.last_audible_splice_count = 0;
                        self.last_decoded_splice_count = 0;
                        self.snap.position_ms = 0;
                        evicted = true;
                        if self.queue.is_empty() {
                            self.snap.queue_session_id = self.alloc_queue_session_id();
                            self.snap.track_id = None;
                            self.snap.duration_ms = 0;
                            self.snap.state = PlaybackState::Idle;
                            self.refresh_queue_fields();
                            self.record_end(PlaybackEndReason::Cleared);
                        } else if was_playing {
                            self.load_current().await;
                        } else {
                            self.snap.track_id = self.queue.current();
                            self.snap.duration_ms = 0;
                            if self.snap.state != PlaybackState::Idle {
                                self.snap.state = PlaybackState::Paused;
                            }
                            self.refresh_queue_fields();
                        }
                    } else {
                        let mut needs_reopen = self
                            .current_media
                            .as_ref()
                            .is_some_and(|m| m.track_id == track_id);
                        if let Some(session) = self.session.as_mut() {
                            match session.evict_track_sync(track_id) {
                                EvictSessionOutcome::NotHeld => {}
                                EvictSessionOutcome::ClearedNext => {
                                    evicted = true;
                                }
                                EvictSessionOutcome::HeldByActive => {
                                    evicted = true;
                                    needs_reopen = true;
                                }
                            }
                        }
                        if needs_reopen {
                            let resume_at = self
                                .session
                                .as_ref()
                                .map(|s| s.position_ms())
                                .unwrap_or(self.snap.position_ms);
                            let was_playing = self.snap.state == PlaybackState::Playing;
                            self.close_session_releasing(track_id);
                            self.reopen_after_close(resume_at, was_playing).await;
                        }
                    }
                    self.refresh_queue_fields();
                    self.sync_gapless_next();
                    self.spawn_prefetch();
                    self.pump_gapless();
                } else {
                    let is_current_audible = self.snap.track_id == Some(track_id)
                        || self
                            .current_media
                            .as_ref()
                            .is_some_and(|m| m.track_id == track_id)
                        || self.session.as_ref().is_some_and(|s| {
                            s.audible_track().map(|t| t.track_id) == Some(track_id)
                        });
                    if is_current_audible {
                        let pos = self
                            .session
                            .as_ref()
                            .map(|s| s.position_ms())
                            .unwrap_or(self.snap.position_ms);
                        let had_session = self.session.is_some();
                        self.close_session_releasing(track_id);
                        self.current_media = None;
                        self.queued_media = None;
                        self.queued_next = None;
                        self.gapless_next_invalidated = false;
                        self.last_track_generation = 0;
                        self.last_audible_splice_count = 0;
                        self.last_decoded_splice_count = 0;
                        self.snap.position_ms = pos;
                        if self.snap.state == PlaybackState::Playing {
                            self.snap.state = PlaybackState::Paused;
                        }
                        if had_session {
                            evicted = true;
                        }
                    } else if let Some(session) = self.session.as_mut() {
                        match session.evict_track_sync(track_id) {
                            EvictSessionOutcome::NotHeld => {}
                            EvictSessionOutcome::ClearedNext => {
                                evicted = true;
                            }
                            EvictSessionOutcome::HeldByActive => {
                                evicted = true;
                                let pos = session.position_ms();
                                let was_playing = self.snap.state == PlaybackState::Playing;
                                self.close_session_releasing(track_id);
                                self.reopen_after_close(pos, was_playing).await;
                            }
                        }
                    }
                    self.refresh_queue_fields();
                }
                let _ = reply.send(evicted);
                return;
            }
            EngineCommand::RestoreQueue {
                tracks,
                start,
                shuffle,
                repeat,
                start_paused,
                initial_position_ms,
                preserve_current_if_same,
                queue_session_id,
            } => {
                let prev_track = self.snap.track_id;
                let was_empty = self.queue.is_empty();
                let has_live_session = self.session.is_some();
                let target_shuffle = shuffle.unwrap_or_else(|| self.queue.shuffle());
                let target_repeat = repeat.unwrap_or_else(|| self.queue.repeat());
                self.queue_dirty = true;
                self.queue
                    .restore_ordered(tracks, start, target_shuffle, target_repeat);
                self.invalidate_prefetch();
                if self.queue.is_empty() {
                    self.snap.queue_session_id = self.alloc_queue_session_id();
                    self.close_session();
                    self.clear_active_track_state(true);
                    self.snap.position_ms = 0;
                    self.snap.duration_ms = 0;
                    self.snap.state = PlaybackState::Ended;
                    self.refresh_queue_fields();
                    self.record_end(PlaybackEndReason::Cleared);
                } else {
                    if let Some(explicit_id) = queue_session_id.filter(|&v| v != 0) {
                        self.snap.queue_session_id = explicit_id;
                    } else if !(preserve_current_if_same
                        && !was_empty
                        && self.snap.queue_session_id != 0)
                    {
                        self.snap.queue_session_id = self.alloc_queue_session_id();
                    }
                    if preserve_current_if_same
                        && has_live_session
                        && prev_track == self.queue.current()
                    {
                        // 队列 Undo 等场景：当前正在播放/暂停的曲目未变，保持会话与播放进度不断流。
                    } else {
                        self.snap.position_ms = initial_position_ms.unwrap_or(0);
                        self.load_current_with_options(
                            AutoSkipDirection::Forward,
                            LoadOptions {
                                start_paused,
                                initial_position_ms,
                                preserve_ab_loop: false,
                            },
                        )
                        .await;
                    }
                }
            }
            EngineCommand::JumpToQueueIndex(pos) => {
                if self.queue.jump_to(pos).is_none() {
                    return;
                }
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::ClearUpcoming => {
                if self.queue.clear_upcoming() > 0 {
                    self.queue_dirty = true;
                    self.invalidate_gapless_next();
                    self.spawn_prefetch();
                }
            }
            EngineCommand::ShuffleUpcoming => {
                if self.queue.shuffle_upcoming(lekis_types::now_ms() as u64) > 0 {
                    self.queue_dirty = true;
                    self.invalidate_gapless_next();
                    self.spawn_prefetch();
                }
            }
            EngineCommand::RemoveQueueIndices(indices) => {
                let outcome = self.queue.remove_indices(&indices);
                if outcome.removed_count == 0 {
                    return;
                }
                self.queue_dirty = true;
                if outcome.removed_current {
                    self.snap.position_ms = 0;
                    if self.queue.is_empty() {
                        self.snap.queue_session_id = self.alloc_queue_session_id();
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = None;
                        self.snap.duration_ms = 0;
                        self.snap.state = PlaybackState::Idle;
                        self.refresh_queue_fields();
                        self.record_end(PlaybackEndReason::Cleared);
                    } else if self.snap.state == PlaybackState::Playing {
                        self.load_current().await;
                    } else {
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = self.queue.current();
                        self.snap.duration_ms = 0;
                        if self.snap.state != PlaybackState::Idle {
                            self.snap.state = PlaybackState::Paused;
                        }
                    }
                } else {
                    self.invalidate_gapless_next();
                }
                self.spawn_prefetch();
            }
            EngineCommand::QueryQueueVersion(reply) => {
                self.refresh_queue_fields();
                let _ = reply.send(self.snap.queue_version);
                return;
            }
            EngineCommand::SetQueue { tracks, start } => {
                self.queue_dirty = true;
                self.queue.set(tracks, start);
                self.snap.queue_session_id = self.alloc_queue_session_id();
                self.prefetched.clear();
                self.snap.position_ms = 0;
                if self.queue.is_empty() {
                    self.close_session();
                    self.ab_loop_a_ms = None;
                    self.ab_loop_b_ms = None;
                    self.snap.ab_loop_a_ms = None;
                    self.snap.ab_loop_b_ms = None;
                    self.current_media = None;
                    self.queued_media = None;
                    self.queued_next = None;
                    self.gapless_next_invalidated = false;
                    self.last_track_generation = 0;
                    self.last_audible_splice_count = 0;
                    self.last_decoded_splice_count = 0;
                    self.snap.duration_ms = 0;
                    self.snap.state = PlaybackState::Ended;
                    self.refresh_queue_fields();
                    self.record_end(PlaybackEndReason::Cleared);
                } else {
                    self.load_current().await;
                }
            }
            EngineCommand::AutoContinueQueue {
                expected_queue_version,
                expected_end_seq,
                tracks,
            } => {
                if tracks.is_empty() {
                    return;
                }
                let still_same_natural_end = self.snap.state == PlaybackState::Ended
                    && self.snap.queue_version == expected_queue_version
                    && self.snap.repeat == RepeatMode::Off
                    && !self.queue.is_empty()
                    && self.end_info.is_some_and(|info| {
                        info.reason == PlaybackEndReason::Natural && info.seq == expected_end_seq
                    });
                if !still_same_natural_end {
                    tracing::debug!(
                        target: "playback",
                        expected_queue_version,
                        current_queue_version = self.snap.queue_version,
                        expected_end_seq,
                        "ignoring stale auto-continue queue after state or queue changed"
                    );
                    return;
                }
                self.queue_dirty = true;
                self.queue.set(tracks, 0);
                self.snap.queue_session_id = self.alloc_queue_session_id();
                self.prefetched.clear();
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::AutoplayAppend {
                expected_queue_version,
                tracks,
            } => {
                if tracks.is_empty() {
                    return;
                }
                let can_append = !self.queue.is_empty()
                    && self.snap.queue_version == expected_queue_version
                    && self.queue.repeat() == RepeatMode::Off
                    && !matches!(self.snap.state, PlaybackState::Ended | PlaybackState::Idle);
                if !can_append {
                    tracing::debug!(
                        target: "playback",
                        expected_queue_version,
                        current_queue_version = self.snap.queue_version,
                        state = ?self.snap.state,
                        queue_len = self.queue.len(),
                        repeat = ?self.queue.repeat(),
                        "ignoring stale autoplay append after state or queue changed"
                    );
                    return;
                }
                self.queue_dirty = true;
                self.queue.append(tracks);
                self.spawn_prefetch();
            }
            EngineCommand::Play => {
                if self.session.is_some() {
                    if let Err(e) = self.session.as_mut().map(|s| s.resume()).unwrap_or(Ok(())) {
                        tracing::warn!(target: "playback", error = %e, "cannot resume output");
                    } else {
                        self.snap.state = PlaybackState::Playing;
                        self.clear_end();
                    }
                } else if self.queue.current().is_some() {
                    // 上次解析失败、驱逐释放句柄后暂停、或结束后用户已显式拖动进度条：
                    // 保留当前暂停/已 seek 的 `position_ms` 从该处恢复，仅当位置为 0 时从头开播。
                    let resume_pos = if matches!(
                        self.snap.state,
                        PlaybackState::Paused | PlaybackState::Ended
                    ) && self.snap.position_ms > 0
                    {
                        Some(self.snap.position_ms)
                    } else {
                        None
                    };
                    self.snap.position_ms = resume_pos.unwrap_or(0);
                    self.load_current_with_options(
                        AutoSkipDirection::Forward,
                        LoadOptions {
                            start_paused: false,
                            initial_position_ms: resume_pos,
                            preserve_ab_loop: resume_pos.is_some(),
                        },
                    )
                    .await;
                }
            }
            EngineCommand::Pause => {
                if self.snap.state == PlaybackState::Playing {
                    if let Some(session) = self.session.as_mut() {
                        if let Err(e) = session.pause() {
                            tracing::warn!(target: "playback", error = %e, "cannot pause output");
                        }
                    }
                    self.snap.state = PlaybackState::Paused;
                    self.clear_end();
                }
            }
            EngineCommand::Next => {
                if self.queue.advance(true).is_none() {
                    self.close_session();
                    self.snap.position_ms = 0;
                    self.snap.state = PlaybackState::Ended;
                    self.refresh_queue_fields();
                    self.record_end(PlaybackEndReason::Stopped);
                    return;
                }
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::Previous => {
                let moved_back =
                    if self.snap.state == PlaybackState::Ended || self.snap.position_ms <= 3_000 {
                        let prev_pos = self.queue.position();
                        self.queue.previous();
                        self.queue.position() != prev_pos
                    } else {
                        false
                    };
                self.snap.position_ms = 0;
                let dir = if moved_back {
                    AutoSkipDirection::Backward
                } else {
                    AutoSkipDirection::None
                };
                self.load_current_with_skip(dir).await;
            }
            EngineCommand::Seek(ms) => {
                let target = match self.snap.duration_ms {
                    0 => ms,
                    duration => ms.min(duration),
                };
                self.snap.position_ms = target;
                let audible = self
                    .session
                    .as_ref()
                    .and_then(|session| session.audible_track());
                let active = self
                    .session
                    .as_ref()
                    .and_then(|session| session.active_track_id());
                // 解码器已经拼到下一首、但耳朵还在上一首的最后 300 ms：用户点的
                // 是「上一首」的进度条，不能把 seek 应用到还没播到的下一首。
                // 手动 seek 允许有缝：在这一首上重建会话再跳。
                let mut restarted_paused = false;
                if let (Some(audible), Some(active)) = (audible, active) {
                    if audible.track_id != active {
                        tracing::debug!(
                            target: "playback::gapless",
                            audible = %audible.track_id,
                            decoding = %active,
                            target_ms = target,
                            "seek targets the audible track; restarting before the splice"
                        );
                        let was_playing = self.snap.state == PlaybackState::Playing;
                        self.load_current_with_skip(AutoSkipDirection::None).await;
                        self.snap.position_ms = target;
                        restarted_paused = !was_playing;
                    }
                }
                if let Some(session) = self.session.as_mut() {
                    if let Err(e) = session.seek(target) {
                        tracing::warn!(target: "playback", position_ms = target, error = %e, "seek failed");
                    } else if restarted_paused {
                        let _ = session.pause();
                        self.snap.state = PlaybackState::Paused;
                    }
                }
            }
            EngineCommand::SetRepeat(mode) => {
                self.queue.set_repeat(mode);
                // 重复 / 循环模式变了，「下一首」可能就不一样了：丢掉已预装的下一首。
                self.invalidate_gapless_next();
                self.spawn_prefetch();
            }
            EngineCommand::SetShuffle(mode) => {
                if mode != self.queue.shuffle() {
                    self.queue_dirty = true;
                    self.queue.set_shuffle(mode, lekis_types::now_ms() as u64);
                    self.invalidate_gapless_next();
                    self.spawn_prefetch();
                }
            }
            EngineCommand::AddToQueue(tracks) | EngineCommand::PlayNext(tracks)
                if self.queue.is_empty() =>
            {
                if tracks.is_empty() {
                    return;
                }
                self.queue_dirty = true;
                self.queue.set(tracks, 0);
                self.snap.queue_session_id = self.alloc_queue_session_id();
                self.prefetched.clear();
                self.snap.position_ms = 0;
                self.load_current().await;
            }
            EngineCommand::AddToQueue(tracks) => {
                self.queue_dirty = true;
                self.queue.append(tracks);
                self.spawn_prefetch();
            }
            EngineCommand::PlayNext(tracks) => {
                self.queue_dirty = true;
                self.queue.insert_after_current(tracks);
                self.invalidate_gapless_next();
                self.spawn_prefetch();
            }
            EngineCommand::RemoveFromQueue(pos) => {
                let was_current = self.queue.position() == Some(pos);
                if self.queue.remove_at(pos).is_none() {
                    return;
                }
                self.queue_dirty = true;
                if was_current {
                    self.snap.position_ms = 0;
                    if self.queue.is_empty() {
                        self.snap.queue_session_id = self.alloc_queue_session_id();
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = None;
                        self.snap.duration_ms = 0;
                        self.snap.state = PlaybackState::Idle;
                        self.refresh_queue_fields();
                        self.record_end(PlaybackEndReason::Cleared);
                    } else if self.snap.state == PlaybackState::Playing {
                        self.load_current().await;
                    } else {
                        // 暂停中：换成新的当前曲目，但不出声；清掉旧曲 A-B 复读与媒体缓存，用户点播放时再加载。
                        self.close_session();
                        self.clear_active_track_state(true);
                        self.snap.track_id = self.queue.current();
                        self.snap.duration_ms = 0;
                        if self.snap.state != PlaybackState::Idle {
                            self.snap.state = PlaybackState::Paused;
                        }
                    }
                }
                self.spawn_prefetch();
            }
            EngineCommand::MoveInQueue { from, to } => {
                if self.queue.move_item(from, to) && from != to {
                    self.queue_dirty = true;
                    self.spawn_prefetch();
                }
            }
            EngineCommand::SetGapless(enabled) => {
                self.gapless = enabled;
                self.snap.gapless = enabled;
                // 解码线程在 EOF 时读这个开关：关掉后即使为交叉淡入淡出预装了下一首，
                // 也不会在 EOF 做样本级拼接（正在播的会话立即生效，不用重开）。
                self.crossfade.set_gapless(enabled);
                if self.needs_preopen() {
                    self.spawn_prefetch();
                } else {
                    self.prefetched.clear();
                    self.invalidate_gapless_next();
                }
            }
            EngineCommand::SetCrossfade {
                duration_ms,
                smart_silence,
            } => {
                self.crossfade.set_duration_ms(duration_ms);
                self.crossfade.set_smart_silence(smart_silence);
                if self.needs_preopen() {
                    self.spawn_prefetch();
                    self.pump_gapless();
                } else {
                    self.prefetched.clear();
                    self.invalidate_gapless_next();
                }
            }
            EngineCommand::SetTempo {
                speed,
                skip_silence,
            } => {
                self.tempo.set_speed(speed);
                self.tempo.set_skip_silence(skip_silence);
                self.snap.playback_speed = self.tempo.speed();
                self.snap.skip_silence = self.tempo.skip_silence();
            }
            EngineCommand::SetPitch(semitones) => {
                self.tempo.set_pitch_semitones(semitones);
            }
            EngineCommand::SetCrossfeed {
                enabled,
                cutoff_hz,
                feed_db,
            } => {
                self.fx.set_crossfeed(enabled, cutoff_hz, feed_db);
            }
            EngineCommand::SetBalance(balance) => {
                self.fx.set_balance(balance);
            }
            EngineCommand::SetVocalReduction(amount) => {
                self.fx.set_vocal_reduction(amount);
            }
            EngineCommand::SetDopEnabled(enabled) => {
                let prev = self.fx.dop_enabled();
                self.fx.set_dop_enabled(enabled);
                if prev != enabled && self.mode == OutputMode::Exclusive && self.session.is_some() {
                    self.reopen_session().await;
                }
            }
            EngineCommand::SetAbLoop { a_ms, b_ms } => {
                let (a, b) = match (a_ms, b_ms) {
                    (Some(a), Some(b)) if b <= a => (Some(b), Some(a)),
                    pair => pair,
                };
                self.ab_loop_a_ms = a;
                self.ab_loop_b_ms = b;
                self.snap.ab_loop_a_ms = a;
                self.snap.ab_loop_b_ms = b;
                if self.ab_loop_active() {
                    // A-B 复读生效期间抑制无缝拼接与交叉淡变，防止 B 点接近曲尾时提前切入下一首。
                    self.invalidate_gapless_next();
                }
            }
            EngineCommand::SetShuffleHints {
                hints,
                rebuild,
                expected_queue_version,
            } => {
                if let Some(expected) = expected_queue_version {
                    if self.snap.queue_version != expected {
                        return;
                    }
                }
                if rebuild {
                    let before = self.queue.ordered();
                    self.queue.set_smart_hints(hints);
                    if self.queue.ordered() != before {
                        self.queue_dirty = true;
                        self.invalidate_gapless_next();
                        self.spawn_prefetch();
                    }
                } else {
                    self.queue.seed_smart_hints(hints);
                }
            }
            EngineCommand::SetVolume(v) => {
                let v = v.clamp(0.0, 1.0);
                self.snap.volume = v;
                let effective = self.effective_volume();
                if let Some(preview) = &mut self.preview {
                    preview.session.set_volume(effective);
                }
                if let Some(session) = self.session.as_mut() {
                    session.set_volume(effective);
                }
            }
            EngineCommand::SetDuck(d) => {
                self.duck = d.clamp(0.0, 1.0);
                let effective = self.effective_volume();
                if let Some(preview) = &mut self.preview {
                    preview.session.set_volume(effective);
                }
                if let Some(session) = self.session.as_mut() {
                    session.set_volume(effective);
                }
            }
            EngineCommand::SetOutputDevice(device_id) => {
                let target_gen = self.pending_output.device_gen();
                if let Some(requested) = device_id.as_deref() {
                    if !self.device_exists(requested) {
                        tracing::warn!(
                            target: "playback",
                            device = %requested,
                            "requested output device is not present, keeping the current one"
                        );
                        self.pending_output.clear_device_if_gen(target_gen);
                        return;
                    }
                }
                if device_id == self.device_id {
                    // 同一个设备：不重建流（重建会有一声咔嗒）。
                    self.pending_output.clear_device_if_gen(target_gen);
                    return;
                }
                self.device_id = device_id.clone();
                self.snap.output_device = device_id;
                self.pending_output.clear_device_if_gen(target_gen);
                self.reopen_session().await;
            }
            EngineCommand::SetOutputMode(mode) => {
                let target_gen = self.pending_output.mode_gen();
                if mode == self.mode {
                    self.pending_output.clear_mode_if_gen(target_gen);
                    return;
                }
                self.mode = mode;
                self.snap.output_mode = mode;
                self.pending_output.clear_mode_if_gen(target_gen);
                self.reopen_session().await;
            }
            EngineCommand::SetAutoSkipUnplayable(enabled) => {
                self.auto_skip_unplayable = enabled;
            }
            EngineCommand::RefreshOutputMode => {
                let tap_active = self.tap.as_ref().is_some_and(|t| t.is_active());
                let want_shared = tap_active || self.mode == OutputMode::Shared;
                let is_native = self
                    .session
                    .as_ref()
                    .is_some_and(|s| s.native_bit_perfect());
                if (want_shared && is_native) || (!want_shared && !is_native) {
                    self.reopen_session().await;
                }
            }
            EngineCommand::Shutdown => {}
        }
        self.refresh_queue_fields();
        // 队列可能刚被编辑过：如果「下一首」变了，通知会话丢掉旧的预装，再补一次预解析。
        self.sync_gapless_next();
        self.spawn_prefetch();
        // 编辑发生时解码器可能已经把旧歌拼进缓冲（还没播到）。样本收不回来，
        // 只能重建会话回到可听曲目，让队列编辑立刻生效（手动操作允许有缝）。
        if self.gapless_next_invalidated {
            self.gapless_next_invalidated = false;
            let pending_splice = self
                .session
                .as_ref()
                .map(|session| session.splice_count() > self.last_audible_splice_count)
                .unwrap_or(false);
            if pending_splice
                && matches!(
                    self.snap.state,
                    PlaybackState::Playing | PlaybackState::Paused
                )
            {
                tracing::info!(
                    target: "playback::gapless",
                    "queue edited after a splice was decoded; restarting to honor the edit"
                );
                self.reopen_session().await;
            }
        }
        self.pump_gapless();
    }
}
