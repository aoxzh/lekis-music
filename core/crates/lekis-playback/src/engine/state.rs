//! 引擎内部状态机、事件主循环、会话生命周期与预览管理。

use super::{
    list_output_devices, CacheInvalidationRequest, EngineCommand, LoadErrorNotice, LoadOptions,
    PendingOutputTarget, PlaybackEndInfo, PlaybackEndReason, PlaybackSnapshot, ResolveRequest,
    SkippedTrackNotice, TICK_MS,
};
use crate::crossfade::CrossfadeControl;
use crate::dsp::DspFxControl;
use crate::eq::EqControl;
use crate::gapless::AudibleTrack;
use crate::meter::{AudioLevelMeter, SpectrumTap};
use crate::output::OutputMode;
use crate::queue::Queue;
use crate::session::{OutputFactory, Session, SessionStartOptions};
use crate::signal_path::SessionSignalInfo;
use crate::spatial::AudioTap;
use crate::tempo::TempoControl;
use crate::vfs_provider::VfsProvider;
use crate::MediaSource;
use lekis_types::{LekisError, PlaybackState, Result, TrackId};
use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::runtime::Handle;
use tokio::sync::{broadcast, mpsc, watch};

/// 自动跳过无法播放曲目时的步进方向。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum AutoSkipDirection {
    /// 不自动跳过（如切换输出设备重建会话或手动 Seek 重启会话）。
    None,
    /// 向后一首自动跳过。
    Forward,
    /// 向前一首自动跳过（用户点击“上一首”落到坏曲目时）。
    Backward,
}

/// 引擎内部状态。会把 `snap` 回写到 watch 通道。
pub(super) struct State {
    pub(super) queue: Queue,
    pub(super) snap: PlaybackSnapshot,
    pub(super) resolver: mpsc::Sender<ResolveRequest>,
    /// 缓存 / 离线文件解码失败时通知上层作废该缓存项的通道。
    pub(super) cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
    /// 解码线程里做 VFS 阻塞读要用。
    pub(super) handle: Handle,
    /// 当前曲目的播放会话（没在播时为 `None`）。
    pub(super) session: Option<Session>,
    pub(super) preview: Option<SourcePreview>,
    /// 已解析好、等着播的曲目（无缝换曲用）。
    pub(super) prefetched: VecDeque<(TrackId, MediaSource)>,
    pub(super) prefetch_rx: mpsc::UnboundedReceiver<(TrackId, Result<MediaSource>)>,
    pub(super) prefetch_tx: mpsc::UnboundedSender<(TrackId, Result<MediaSource>)>,
    /// 当前曲目的媒体（repeat-one 时再预装一份用）。
    pub(super) current_media: Option<MediaSource>,
    /// 已经交给会话预装、还没真正接上的下一首。
    pub(super) queued_media: Option<(TrackId, MediaSource)>,
    /// 会话里已经预装的是哪一首（避免重复投递）。
    pub(super) queued_next: Option<TrackId>,
    /// 上一次看到的可听边界 generation（区分自然切换 / seek 重建）。
    pub(super) last_track_generation: u64,
    /// 上一次可听的拼接次数（引擎按增量推进队列）。
    pub(super) last_audible_splice_count: u64,
    /// 上一次观察到的解码侧拼接次数（通常比可听边界领先一个缓冲区）。
    ///
    /// 很短的单曲（或单曲循环）会在可听边界到达之前就再次 EOF，所以预装不能等
    /// 队列推进：解码侧一拼上下一首，就立刻预装「下下首」。
    pub(super) last_decoded_splice_count: u64,
    /// 会话输出后端工厂（生产 = cpal，测试可注入空输出）。
    pub(super) output_factory: Arc<dyn OutputFactory>,
    pub(super) vfs_provider: Arc<dyn VfsProvider>,
    /// 10 段均衡器参数（所有会话共享，运行中修改立即生效）。
    pub(super) eq: Arc<EqControl>,
    /// 交叉淡入淡出参数（所有会话共享，运行中修改对下一首切歌立即生效）。
    pub(super) crossfade: Arc<CrossfadeControl>,
    /// 倍速不变调 / 变调 / 跳过静音参数（所有会话共享，运行中立即生效）。
    pub(super) tempo: Arc<TempoControl>,
    /// 发烧友 DSP 效果参数（交叉馈送 / 声道平衡 / DoP 开关，所有会话共享）。
    pub(super) fx: Arc<DspFxControl>,
    /// A-B 复读区间（换曲自动清空）。
    pub(super) ab_loop_a_ms: Option<u64>,
    pub(super) ab_loop_b_ms: Option<u64>,
    /// 实时立体声电平表（挂接到每条输出会话的环形缓冲回调中）。
    pub(super) meter: Arc<AudioLevelMeter>,
    /// 无锁实时 FFT 频谱采集器（挂接到每条输出会话的环形缓冲回调中）。
    pub(super) spectrum: Arc<SpectrumTap>,
    /// 可选的多设备声场实时 PCM 分流钩子。
    pub(super) tap: Option<Arc<dyn AudioTap>>,
    /// 用户选定的输出设备（PLY-05），`None` = 跟随系统默认。
    pub(super) device_id: Option<String>,
    /// 输出模式（PLY-12）。
    pub(super) mode: OutputMode,
    /// 是否开启样本级无缝播放（`playback.gapless`）。
    pub(super) gapless: bool,
    /// 遇到无法解析或打开的曲目时是否自动跳到下一首（`playback.auto_skip_unplayable`）。
    pub(super) auto_skip_unplayable: bool,
    /// 自动跳过曲目通知通道。
    pub(super) skipped_tx: broadcast::Sender<SkippedTrackNotice>,
    pub(super) load_error_watch_tx: watch::Sender<Option<LoadErrorNotice>>,
    pub(super) load_error_tx: broadcast::Sender<LoadErrorNotice>,
    /// 队列内容变了、快照里的 `queue` 需要重建。
    pub(super) queue_dirty: bool,
    /// 刚才因为队列编辑取消了预装：如果解码器已经拼上旧歌但还没播到，
    /// 需要重建会话，让编辑立刻生效（否则会听到与队列不一致的下一首）。
    pub(super) gapless_next_invalidated: bool,
    /// 命令通道。放在状态里，是为了打开曲目（网络源可能要等十几秒）的时候
    /// 也能继续收命令，不让整个播放器卡住。
    pub(super) inbox: mpsc::UnboundedReceiver<EngineCommand>,
    /// 音频焦点闪避系数（1 = 不压低），见 [`EngineCommand::SetDuck`]。
    pub(super) duck: f32,
    /// 加载期间收到、要等加载结束（或马上，排在最前）处理的命令。
    pub(super) pending: VecDeque<EngineCommand>,
    /// 快照通道（加载期间也要把音量 / 暂停之类的变化推出去）。
    pub(super) snapshot_tx: watch::Sender<PlaybackSnapshot>,
    /// 同步记录尚未被引擎消费的输出设备 / 模式目标，与 [`PlaybackEngine::snapshot`] 共享。
    pub(super) pending_output: Arc<PendingOutputTarget>,
    /// 单调递增的队列会话 ID 分配器，与 [`PlaybackEngine`] 共享。
    pub(super) next_queue_session_id: Arc<AtomicU64>,
    /// 会话侧信号路径遥测通道。
    pub(super) session_signal_tx: watch::Sender<SessionSignalInfo>,
    /// 结束态元信息及其发布通道。
    pub(super) end_info: Option<PlaybackEndInfo>,
    pub(super) end_seq: u64,
    pub(super) end_info_tx: watch::Sender<Option<PlaybackEndInfo>>,
}

pub(super) struct SourcePreview {
    pub(super) id: u32,
    pub(super) session: Session,
    pub(super) media: MediaSource,
    pub(super) original_state: PlaybackState,
}

impl State {
    #[allow(clippy::too_many_arguments)]
    pub(super) fn new(
        resolver: mpsc::Sender<ResolveRequest>,
        cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
        handle: Handle,
        snap: PlaybackSnapshot,
        eq: Arc<EqControl>,
        crossfade: Arc<CrossfadeControl>,
        tempo: Arc<TempoControl>,
        fx: Arc<DspFxControl>,
        meter: Arc<AudioLevelMeter>,
        spectrum: Arc<SpectrumTap>,
        tap: Option<Arc<dyn AudioTap>>,
        output_factory: Arc<dyn OutputFactory>,
        vfs_provider: Arc<dyn VfsProvider>,
        inbox: mpsc::UnboundedReceiver<EngineCommand>,
        snapshot_tx: watch::Sender<PlaybackSnapshot>,
        pending_output: Arc<PendingOutputTarget>,
        next_queue_session_id: Arc<AtomicU64>,
        session_signal_tx: watch::Sender<SessionSignalInfo>,
        end_info_tx: watch::Sender<Option<PlaybackEndInfo>>,
        skipped_tx: broadcast::Sender<SkippedTrackNotice>,
        load_error_watch_tx: watch::Sender<Option<LoadErrorNotice>>,
        load_error_tx: broadcast::Sender<LoadErrorNotice>,
    ) -> Self {
        let (tx, rx) = mpsc::unbounded_channel();
        Self {
            queue: Queue::default(),
            snap,
            resolver,
            cache_invalidator,
            handle,
            session: None,
            preview: None,
            prefetched: VecDeque::new(),
            prefetch_rx: rx,
            prefetch_tx: tx,
            current_media: None,
            queued_media: None,
            queued_next: None,
            last_track_generation: 0,
            last_audible_splice_count: 0,
            last_decoded_splice_count: 0,
            output_factory,
            vfs_provider,
            eq,
            crossfade,
            tempo,
            fx,
            ab_loop_a_ms: None,
            ab_loop_b_ms: None,
            meter,
            spectrum,
            tap,
            device_id: None,
            mode: OutputMode::Shared,
            gapless: true,
            auto_skip_unplayable: true,
            skipped_tx,
            load_error_watch_tx,
            load_error_tx,
            queue_dirty: false,
            gapless_next_invalidated: false,
            inbox,
            duck: 1.0,
            pending: VecDeque::new(),
            snapshot_tx,
            pending_output,
            next_queue_session_id,
            session_signal_tx,
            end_info: None,
            end_seq: 0,
            end_info_tx,
        }
    }

    /// 分配一个新的唯一非零队列会话 ID（队列替换、清空或从空重建时调用）。
    pub(super) fn alloc_queue_session_id(&self) -> u64 {
        loop {
            let id = self.next_queue_session_id.fetch_add(1, Ordering::Relaxed);
            if id != 0 {
                return id;
            }
        }
    }

    /// 记录一次明确的播放结束原因（调用前需先完成 `refresh_queue_fields` 以确保版本号一致）。
    pub(super) fn record_end(&mut self, reason: PlaybackEndReason) {
        self.end_seq = self.end_seq.wrapping_add(1);
        self.end_info = Some(PlaybackEndInfo {
            reason,
            queue_version: self.snap.queue_version,
            last_track_id: self.snap.track_id,
            seq: self.end_seq,
        });
    }

    /// 清除结束态标记（恢复播放、重新加载或进入暂停态时调用）。
    pub(super) fn clear_end(&mut self) {
        self.end_info = None;
    }

    /// 实际给输出的音量：用户音量 × 闪避系数。
    pub(super) fn effective_volume(&self) -> f32 {
        self.snap.volume * self.duck
    }

    /// 把当前快照与会话信号路径遥测推给订阅者。
    pub(super) fn publish(&self) {
        self.end_info_tx.send_if_modified(|current| {
            if *current != self.end_info {
                *current = self.end_info;
                true
            } else {
                false
            }
        });
        self.snapshot_tx.send_replace(self.snap.clone());
        let signal = match self.session.as_ref() {
            Some(session) => session.signal_info(),
            None => SessionSignalInfo::idle(
                self.output_factory.default_backend_name(),
                self.snap.output_mode,
            ),
        };
        self.session_signal_tx.send_replace(signal);
    }

    pub(super) fn ab_loop_active(&self) -> bool {
        matches!(
            (self.ab_loop_a_ms, self.ab_loop_b_ms),
            (Some(a), Some(b)) if b > a.saturating_add(200)
        )
    }

    pub(super) fn clear_active_track_state(&mut self, clear_ab_loop: bool) {
        if clear_ab_loop {
            self.ab_loop_a_ms = None;
            self.ab_loop_b_ms = None;
            self.snap.ab_loop_a_ms = None;
            self.snap.ab_loop_b_ms = None;
        }
        self.current_media = None;
        self.queued_media = None;
        self.queued_next = None;
        self.gapless_next_invalidated = false;
        self.last_track_generation = 0;
        self.last_audible_splice_count = 0;
        self.last_decoded_splice_count = 0;
    }

    /// 关掉当前会话（幂等）。会停掉 cpal 流并 join 解码线程。
    pub(super) fn close_session(&mut self) {
        if let Some(mut session) = self.session.take() {
            session.stop();
        }
        self.meter.reset();
        self.spectrum.reset();
    }

    /// 关掉当前会话并额外等待所有打开 `track_id` 的后台预装线程回收（用于删盘前彻底释放 OS 文件句柄）。
    pub(super) fn close_session_releasing(&mut self, track_id: TrackId) {
        if let Some(mut session) = self.session.take() {
            session.stop_releasing(track_id);
        }
        self.meter.reset();
        self.spectrum.reset();
    }

    /// 这个设备 ID 是否真的在系统里（枚举失败时不做判断，交给后端兜底）。
    pub(super) fn device_exists(&self, device_id: &str) -> bool {
        match list_output_devices() {
            Ok(devices) if devices.is_empty() => true,
            Ok(devices) => {
                crate::output::cpal_device_match::output_device_matches(device_id, &devices)
            }
            Err(e) => {
                tracing::debug!(target: "playback", error = %e, "cannot enumerate devices");
                true
            }
        }
    }

    /// 换设备 / 换模式后重建会话，并从当前播放位置接着放。
    pub(super) async fn reopen_session(&mut self) {
        if self.session.is_none() {
            // 没在播（或上次启动失败）：只记下选择，下次 load_current 生效。
            return;
        }
        let resume_at = self.session.as_ref().map(|s| s.position_ms()).unwrap_or(0);
        let was_playing = self.snap.state == PlaybackState::Playing;
        self.reopen_after_close(resume_at, was_playing).await;
    }

    pub(super) async fn reopen_after_close(&mut self, resume_at: u64, was_playing: bool) {
        self.load_current_with_options(
            AutoSkipDirection::None,
            LoadOptions {
                start_paused: !was_playing,
                initial_position_ms: (resume_at > 0).then_some(resume_at),
                preserve_ab_loop: true,
            },
        )
        .await;
    }

    /// 定时推进：回写播放位置、处理"这首放完了"。
    pub(super) async fn on_tick(&mut self) {
        if self.preview.is_some() {
            return;
        }
        let Some(session) = self.session.as_ref() else {
            return;
        };
        let position = session.position_ms();
        let finished = session.finished();
        let worker_dead = session.worker_finished();
        let underruns = session.underruns();
        let audible = session.audible_track();
        let active_id = session.active_track_id();
        let decoded_splices = session.splice_count();
        self.snap.position_ms = position;

        // A-B 复读：播到 B 点（或 B 距 EOF 极近已触发流结束）后跳回 A 点。
        if self.snap.state == PlaybackState::Playing {
            if let (Some(a), Some(b)) = (self.ab_loop_a_ms, self.ab_loop_b_ms) {
                if b > a.saturating_add(200)
                    && (position >= b || finished || (worker_dead && underruns > 0))
                {
                    let audible_matches =
                        audible.as_ref().map(|t| t.track_id) == self.snap.track_id;
                    let active_matches = active_id == self.snap.track_id;
                    if !worker_dead && audible_matches && active_matches {
                        if let Some(session) = self.session.as_mut() {
                            if session.seek(a).is_ok() {
                                self.snap.position_ms = a;
                                return;
                            }
                        }
                    }
                    // 解码线程已在 EOF 提前退出，或存在已排队的拼接/交叉淡变：
                    // 在当前曲目 A 点原地重建会话并保留 A-B 区间，绝不误切下一首或停止。
                    self.reopen_after_close(a, true).await;
                    return;
                }
            }
        }

        // 0) 解码侧已经接上的下一首（可能还领先可听位置 300 ms）：先把内部媒体状态
        //    前移，才能马上预装「下下首」，避免短曲在队列推进前又 EOF。
        self.observe_decoded_splices();

        // 1) 解码线程已经拼接的下一首，只有播放位置追上拼接点后才算「可听」。
        //    这时才推进队列，UI 不会提前 300 ms 跳到下一首。
        if let Some(track) = audible.as_ref() {
            if track.generation != self.last_track_generation {
                self.last_track_generation = track.generation;
                self.handle_audible_boundary(track, decoded_splices);
            }
        }

        if finished || (worker_dead && underruns > 0) {
            let decode_error = self.session.as_ref().and_then(Session::take_decode_error);
            if let Some((err_track_id, err)) = decode_error {
                if self.snap.track_id == Some(err_track_id)
                    && super::loader::is_transient_load_error(
                        &err,
                        self.current_media.as_ref().map(|m| &m.location),
                    )
                {
                    // 播放中途遇到持续瞬态网络/I/O 中断（Issue #40）：绝不静默跳到下一首，
                    // 而是在当前播放位置原地重建会话（重连恢复或暂停提示错误）。
                    // 若出错的是已预拼接但尚未可听的下一首，则让下方正常推进到下一首再由 load_current 重试。
                    tracing::warn!(
                        target: "playback",
                        track = %err_track_id,
                        position_ms = position,
                        error = %err,
                        "mid-track transient decode error; reopening current track at last position instead of advancing"
                    );
                    let was_playing = self.snap.state == PlaybackState::Playing;
                    self.reopen_after_close(position, was_playing).await;
                    return;
                }
            }
            // 没有可接的下一首（关闭无缝、预装失败、队列结束）：退回重建会话。
            tracing::debug!(
                target: "playback",
                track = ?self.snap.track_id,
                position_ms = position,
                decoded_splices,
                "track finished without a gapless splice, advancing"
            );
            let began = Instant::now();
            let next = self.queue.advance(false);
            self.snap.position_ms = 0;
            if next.is_none() {
                self.close_session();
                self.snap.state = PlaybackState::Ended;
                self.refresh_queue_fields();
                self.record_end(PlaybackEndReason::Natural);
                return;
            }
            self.load_current().await;
            if self.snap.state == PlaybackState::Playing {
                let gap_ms = began.elapsed().as_millis() as u64;
                if self.gapless {
                    tracing::warn!(
                        target: "playback::gapless",
                        track = ?self.snap.track_id,
                        gap_ms,
                        "no prepared next track; restarted the output (audible gap)"
                    );
                } else {
                    tracing::debug!(
                        target: "playback::gapless",
                        track = ?self.snap.track_id,
                        gap_ms,
                        "gapless playback disabled, session restarted"
                    );
                }
            }
        } else {
            self.refresh_queue_fields();
            // 若解码侧刚完成无缝拼接前移，立即发起下一首预解析并收割已就绪的预装。
            self.spawn_prefetch();
            self.drain_prefetch();
            self.pump_gapless();
        }
    }

    pub(super) async fn start_preview(&mut self, id: u32, media: MediaSource) -> Result<()> {
        if self.snap.track_id != Some(media.track_id) {
            return Err(LekisError::invalid("当前曲目已变化"));
        }
        let was_playing = self.snap.state == PlaybackState::Playing;
        if let Some(session) = self.session.as_mut() {
            if was_playing {
                session.pause()?;
            }
            self.snap.position_ms = session.position_ms();
        }
        let original_state = self.snap.state;
        let effective_mode = if self.tap.as_ref().is_some_and(|t| t.is_active()) {
            OutputMode::Shared
        } else {
            self.mode
        };
        let opening = Session::start_with_options(
            &media,
            self.device_id.as_deref(),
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
                start_paused: false,
                initial_position_ms: None,
                vfs_provider: self.vfs_provider.clone(),
            },
        );
        let candidate = tokio::select! {
            result = opening => result,
            command = self.inbox.recv() => {
                self.pending.push_back(command.unwrap_or(EngineCommand::Shutdown));
                Err(LekisError::invalid("播放操作已中断试听"))
            }
        };
        match candidate {
            Ok(session) => {
                self.snap.state = PlaybackState::Paused;
                self.preview = Some(SourcePreview {
                    id,
                    media,
                    session,
                    original_state,
                });
                Ok(())
            }
            Err(error) => {
                if was_playing {
                    if let Some(original) = &mut self.session {
                        original.resume()?;
                    }
                }
                Err(error)
            }
        }
    }

    pub(super) fn finish_preview(&mut self, keep: bool) -> Result<()> {
        let Some(mut preview) = self.preview.take() else {
            return Ok(());
        };
        let was_playing = preview.original_state == PlaybackState::Playing;
        let prepared = if keep {
            let pause = if was_playing {
                Ok(())
            } else {
                preview.session.pause()
            };
            pause.and_then(|()| preview.session.seek(self.snap.position_ms))
        } else {
            Ok(())
        };
        if keep && prepared.is_ok() {
            self.close_session();
            self.snap.duration_ms = preview
                .session
                .duration_ms()
                .unwrap_or(preview.media.duration_hint_ms);
            self.snap.output_mode = preview.session.output_mode();
            self.snap.state = if was_playing {
                PlaybackState::Playing
            } else {
                PlaybackState::Paused
            };
            self.current_media = Some(preview.media);
            self.last_track_generation = preview
                .session
                .audible_track()
                .map_or(0, |track| track.generation);
            self.last_audible_splice_count = 0;
            self.last_decoded_splice_count = 0;
            self.queued_media = None;
            self.queued_next = None;
            self.invalidate_prefetch();
            self.session = Some(preview.session);
        } else {
            drop(preview.session);
            if was_playing {
                if let Some(original) = &mut self.session {
                    original.resume()?;
                }
            }
            self.snap.state = preview.original_state;
        }
        prepared
    }

    pub(super) fn invalidate_prefetch(&mut self) {
        self.prefetched.clear();
        (self.prefetch_tx, self.prefetch_rx) = mpsc::unbounded_channel();
    }

    /// 可听曲目变了：只有**自然拼接**才推进队列；seek 重建只同步曲目信息。
    pub(super) fn handle_audible_boundary(&mut self, track: &AudibleTrack, decoded_splices: u64) {
        let natural = track
            .splice_count
            .saturating_sub(self.last_audible_splice_count);
        // 仅当真正切到另一首（自然拼接或换曲）时才清除 A-B 复读；同曲 seek（含 A-B 回跳）保留区间。
        if natural > 0 || self.snap.track_id != Some(track.track_id) {
            self.ab_loop_a_ms = None;
            self.ab_loop_b_ms = None;
            self.snap.ab_loop_a_ms = None;
            self.snap.ab_loop_b_ms = None;
        }
        if natural > 0 {
            for _ in 0..natural {
                self.queue.advance(false);
            }
            self.last_audible_splice_count = track.splice_count;

            // 注意：`queued_next` / `queued_media` 已经由 `observe_decoded_splices`
            // 前移到「下下首」，这里不能清掉——那是还没播到的预装。
            tracing::info!(
                target: "playback::gapless",
                track = %track.track_id,
                splice_count = track.splice_count,
                decoded_splices,
                position_ms = self.snap.position_ms,
                "audible gapless boundary: queue advanced"
            );
            self.spawn_prefetch();
        }

        if self.snap.track_id != Some(track.track_id) {
            // seek 落进已经拼接的下一首时，队列可能还停在上一首；按 splice_count
            // 的增量在上面已经补过了，这里兜底同步一下显示。
            tracing::debug!(
                target: "playback::gapless",
                from = ?self.snap.track_id,
                to = %track.track_id,
                "sync snapshot to the audible track"
            );
            self.snap.track_id = Some(track.track_id);
        }
        if let Some(duration) = track.duration_ms {
            self.snap.duration_ms = duration;
        }
        if let Some(session) = self.session.as_ref() {
            self.snap.position_ms = session.position_ms();
        }
    }
}

#[allow(clippy::too_many_arguments)]
pub(super) async fn run(
    commands: mpsc::UnboundedReceiver<EngineCommand>,
    snapshot: watch::Sender<PlaybackSnapshot>,
    pending_output: Arc<PendingOutputTarget>,
    next_queue_session_id: Arc<AtomicU64>,
    session_signal: watch::Sender<SessionSignalInfo>,
    end_info: watch::Sender<Option<PlaybackEndInfo>>,
    skipped_tx: broadcast::Sender<SkippedTrackNotice>,
    load_error_watch_tx: watch::Sender<Option<LoadErrorNotice>>,
    load_error_tx: broadcast::Sender<LoadErrorNotice>,
    resolver: mpsc::Sender<ResolveRequest>,
    cache_invalidator: Option<mpsc::Sender<CacheInvalidationRequest>>,
    eq: Arc<EqControl>,
    crossfade: Arc<CrossfadeControl>,
    tempo: Arc<TempoControl>,
    fx: Arc<DspFxControl>,
    meter: Arc<AudioLevelMeter>,
    spectrum: Arc<SpectrumTap>,
    tap: Option<Arc<dyn AudioTap>>,
    output_factory: Arc<dyn OutputFactory>,
    vfs_provider: Arc<dyn VfsProvider>,
) {
    let mut state = State::new(
        resolver,
        cache_invalidator,
        Handle::current(),
        PlaybackSnapshot::default(),
        eq,
        crossfade,
        tempo,
        fx,
        meter,
        spectrum,
        tap,
        output_factory,
        vfs_provider,
        commands,
        snapshot,
        pending_output,
        next_queue_session_id,
        session_signal,
        end_info,
        skipped_tx,
        load_error_watch_tx,
        load_error_tx,
    );
    let mut ticker = tokio::time::interval(Duration::from_millis(TICK_MS));
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    // 第一条 tick 会立刻触发；先消费掉，别让首帧快照多跳一次。
    ticker.tick().await;

    loop {
        // 加载期间攒下的命令先处理（打断加载的那条排在最前）。
        if let Some(cmd) = state.pending.pop_front() {
            if matches!(cmd, EngineCommand::Shutdown) {
                break;
            }
            state.handle(cmd).await;
            state.publish();
            continue;
        }
        tokio::select! {
            command = state.inbox.recv() => {
                match command {
                    Some(EngineCommand::Shutdown) | None => break,
                    Some(cmd) => state.handle(cmd).await,
                }
            }
            Some((id, result)) = state.prefetch_rx.recv() => {
                state.store_prefetch(id, result);
                state.drain_prefetch();
                state.pump_gapless();
            }
            _ = ticker.tick() => state.on_tick().await,
        }
        state.publish();
    }

    // Shutdown：停流 + join 解码线程（幂等，重复调用安全）。
    state.close_session();
    state.publish();
    tracing::debug!(target: "playback", "engine task exiting");
}
