//! `Session` 运行时控制方法（暂停/恢复/跳转/音量/无缝预装/驱逐/停机与信号路径查询）。

use super::worker::{EvictWorkerOutcome, WorkerCmd};
use super::{EvictSessionOutcome, Session};
use crate::decode::PcmFormat;
use crate::dsp::DEFAULT_FADE_MS;
use crate::gapless::AudibleTrack;
use crate::output::OutputMode;
use crate::signal_path::SessionSignalInfo;
use crate::MediaSource;
use lekis_types::{LekisError, Result, TrackId};
use std::sync::atomic::Ordering;
use std::sync::mpsc;
use std::time::{Duration, Instant};

impl Session {
    /// 当前输出流是否处于暂停态。
    pub fn is_paused(&self) -> bool {
        self.paused
    }

    /// 解码器输出格式（内容格式）。
    pub fn format(&self) -> PcmFormat {
        self.format
    }

    /// 输出设备实际使用的格式。
    ///
    /// 和 [`Self::format`] 不同意味着解码线程正在做声道映射 / 重采样。
    pub fn device_format(&self) -> PcmFormat {
        self.device_format
    }

    /// 输出流**实际**使用的模式（独占打开失败时是共享）。
    pub fn output_mode(&self) -> OutputMode {
        self.output_mode
    }

    /// 是否真的走了比特完美链路（独占 + 原生格式 + 无 DSP）。
    pub fn native_bit_perfect(&self) -> bool {
        self.native_bit_perfect
    }

    /// 当前独占比特完美会话是否正在以 DoP（DSD over PCM）方式输出 DSD。
    pub fn is_dop(&self) -> bool {
        self.is_dop
    }

    /// 当前输出后端名称（如 `"WASAPI"` / `"WASAPI Exclusive"` / `"ALSA Direct"`）。
    pub fn output_backend(&self) -> &'static str {
        self.output.backend_name()
    }

    /// 提取当前会话侧的信号路径遥测信息（随无缝 / 交叉淡变可听边界自动更新）。
    pub(crate) fn signal_info(&self) -> SessionSignalInfo {
        let played = self.progress.played_samples();
        let (content_format, source_props, replaygain_db) = match self
            .timeline
            .audible_with_meta(played)
        {
            Some((track, Some(meta))) => (track.format, meta.props, meta.replaygain_db),
            Some((track, None)) => (track.format, self.source_props.clone(), self.replaygain_db),
            None => (self.format, self.source_props.clone(), self.replaygain_db),
        };
        SessionSignalInfo {
            active: true,
            source_props: Some(source_props),
            content_format: Some(content_format),
            device_format: Some(self.device_format),
            is_dop: self.is_dop,
            is_bit_perfect: self.native_bit_perfect,
            output_backend: self.output.backend_name().to_string(),
            output_mode: self.output_mode,
            replaygain_db,
        }
    }

    /// 当前曲目的时长（毫秒）。无缝切换后是下一首的时长。
    pub fn duration_ms(&self) -> Option<u64> {
        self.audible_track()
            .and_then(|track| track.duration_ms)
            .or(self.duration_ms)
    }

    /// 当前播放位置（毫秒）：已经真正被设备取走的样本对应的内容时间。
    ///
    /// 无缝拼接后位置从下一首的第一个样本重新计时（边界之前解码线程提前推送的
    /// 上一首尾巴不算下一首的时间）。
    pub fn position_ms(&self) -> u64 {
        let track = self.audible_track();
        let base = track.as_ref().map(|t| t.base_ms).unwrap_or(0);
        if self.samples_per_ms <= 0.0 {
            return base;
        }
        let played = self.progress.played_samples();
        let start = track.as_ref().map(|t| t.start_sample).unwrap_or(0);
        let gen = track.as_ref().map(|t| t.generation).unwrap_or(0);
        let prev_gen = self.pos_last_gen.load(Ordering::Acquire);
        if gen != prev_gen {
            self.pos_last_gen.store(gen, Ordering::Release);
            self.pos_last_played.store(start, Ordering::Release);
            self.pos_accum_us
                .store(base.saturating_mul(1_000), Ordering::Release);
            if self.tap.is_some() {
                if let Ok(mut guard) = self.tracked_next.lock() {
                    guard.prune_spatial_silence_before(start);
                }
            }
        }
        let last_played = self.pos_last_played.load(Ordering::Acquire);
        if played < last_played {
            // seek 刷新了播放计数，重置锚点到 base_ms
            self.pos_last_played.store(played, Ordering::Release);
            self.pos_accum_us
                .store(base.saturating_mul(1_000), Ordering::Release);
            if self.tap.is_some() {
                if let Ok(mut guard) = self.tracked_next.lock() {
                    guard.prune_spatial_silence_before(played);
                }
            }
        } else if played > last_played {
            let silence_overlap = if self.tap.is_some() {
                self.tracked_next
                    .lock()
                    .map(|mut guard| guard.consume_spatial_silence_overlap(last_played, played))
                    .unwrap_or(0)
            } else {
                0
            };
            let effective_delta = (played - last_played).saturating_sub(silence_overlap);
            let delta = effective_delta as f64;
            let rate = if self.native_bit_perfect {
                1.0
            } else {
                f64::from(self.tempo.effective_speed())
            };
            let delta_us = (delta / self.samples_per_ms * rate * 1_000.0).max(0.0) as u64;
            self.pos_last_played.store(played, Ordering::Release);
            self.pos_accum_us.fetch_add(delta_us, Ordering::AcqRel);
        }
        let pos = self.pos_accum_us.load(Ordering::Acquire) / 1_000;
        match track.and_then(|t| t.duration_ms.or(self.duration_ms)) {
            Some(duration) if duration > 0 => pos.min(duration),
            _ => pos,
        }
    }

    /// 当前**听得见**的曲目边界（不是解码线程提前切到的那首）。
    pub fn audible_track(&self) -> Option<AudibleTrack> {
        self.timeline.audible(self.progress.played_samples())
    }

    /// 解码线程正在解的曲目（可能领先可听位置约 300 ms）。
    pub fn active_track_id(&self) -> Option<TrackId> {
        self.timeline.active().map(|track| track.track_id)
    }

    /// 已完成的自然拼接次数（PLY-01 诊断 / 引擎推进队列用）。
    pub fn splice_count(&self) -> u64 {
        self.splices.load(Ordering::Acquire)
    }

    /// 预装下一首：解码线程会在当前曲目结束前打开它，EOF 时直接接着写同一条缓冲。
    ///
    /// 只是「预备」；队列语义仍由引擎控制。再次调用会替换上一首预装。
    /// 比特完美独占会话下，仅当下一首的采样率、位深、声道布局与当前流完全一致时拼接；
    /// 格式不一致则保留到 EOF 由引擎重建独占流以切换硬件时钟。
    pub fn queue_next(&mut self, media: MediaSource) {
        let token = self.next_token.fetch_add(1, Ordering::AcqRel) + 1;
        let track_id = media.track_id;
        if let Ok(mut guard) = self.tracked_next.lock() {
            guard.register_queued(token, track_id);
        }
        if self
            .commands
            .send(WorkerCmd::QueueNext {
                media: Box::new(media),
                token,
            })
            .is_err()
        {
            if let Ok(mut guard) = self.tracked_next.lock() {
                guard.cancel_queued(token);
            }
            tracing::debug!(target: "playback::gapless", "decode thread has stopped, cannot queue next");
        }
    }

    /// 取消预装（队列被编辑 / 关闭无缝播放）。已经拼进缓冲的样本无法撤回，
    /// 但解码线程会在真正切换前核对序号，不会把过期的下一首接上去。
    pub fn clear_next(&mut self) {
        self.next_token.fetch_add(1, Ordering::AcqRel);
        let _ = self.commands.send(WorkerCmd::ClearNext);
    }

    /// 同步驱逐指定曲目的预装解码器与后台预装线程（用于磁盘删除前释放 OS 文件句柄）。
    pub(crate) fn evict_track_sync(&mut self, track_id: TrackId) -> EvictSessionOutcome {
        if self.audible_track().map(|t| t.track_id) == Some(track_id)
            || self.active_track_id() == Some(track_id)
        {
            return EvictSessionOutcome::HeldByActive;
        }
        // 快速短路：若该曲目既不是当前活跃/可听曲目，也不在任何预装/交叉淡变追踪集合中，
        // 无需唤醒（甚至打断）可能处于暂停满缓冲状态的解码线程，直接返回 NotHeld。
        let maybe_held = self
            .tracked_next
            .lock()
            .map(|guard| guard.contains(track_id))
            .unwrap_or(true);
        if !maybe_held {
            return EvictSessionOutcome::NotHeld;
        }
        let (ack_tx, ack_rx) = mpsc::channel();
        self.evict_epoch.fetch_add(1, Ordering::AcqRel);
        if self
            .commands
            .send(WorkerCmd::EvictNext {
                track_id,
                ack: ack_tx,
            })
            .is_err()
        {
            return EvictSessionOutcome::NotHeld;
        }
        match ack_rx.recv_timeout(Duration::from_millis(500)) {
            Ok(EvictWorkerOutcome::HeldByActive) => EvictSessionOutcome::HeldByActive,
            Ok(EvictWorkerOutcome::Cleared { evicted: true }) => EvictSessionOutcome::ClearedNext,
            Ok(EvictWorkerOutcome::Cleared { evicted: false }) => EvictSessionOutcome::NotHeld,
            Err(mpsc::RecvTimeoutError::Timeout) => EvictSessionOutcome::HeldByActive,
            Err(mpsc::RecvTimeoutError::Disconnected) => EvictSessionOutcome::NotHeld,
        }
    }

    /// 停机并额外确保所有正在打开 `track_id` 的后台预装线程都被 join 回收后再返回。
    pub(crate) fn stop_releasing(&mut self, track_id: TrackId) {
        if let Ok(mut guard) = self.releasing_track.lock() {
            *guard = Some(track_id);
        }
        self.stop();
    }

    /// 跳转到指定位置。真正的解码器 seek 在解码线程上做，这里只投递命令。
    ///
    /// 共享模式先让输出回调把 20 ms 淡出走完，再投递 seek；flush 会把包络重置到
    /// 静音，等新位置的第一块样本到达后再淡入。比特完美链路不淡入淡出。
    pub fn seek(&mut self, position_ms: u64) -> Result<()> {
        if self.native_bit_perfect {
            tracing::debug!(
                target: "playback",
                position_ms,
                "bit-perfect exclusive output: skipping fade around seek to keep samples bit-exact"
            );
        } else if !self.paused {
            self.fade_out_and_wait();
        }
        self.seek_epoch.fetch_add(1, Ordering::AcqRel);
        let result = self
            .commands
            .send(WorkerCmd::Seek(position_ms))
            .map_err(|_| LekisError::internal("decode thread has stopped"));
        if result.is_ok() {
            if let Some(tap) = self.tap.as_ref() {
                if tap.is_active() {
                    tap.on_seek();
                }
            }
        }
        if !self.native_bit_perfect {
            // flush 在回调里还会再 reset 一次；这里保证暂停中 seek 之后恢复能淡入。
            self.fade_in();
        }
        result
    }

    /// 调音量（实时生效，无需重建流）。
    ///
    /// 比特完美独占链路不做任何增益运算，音量/ReplayGain 会被忽略（保持源码位模式）。
    pub fn set_volume(&mut self, volume: f32) {
        if self.native_bit_perfect {
            if (volume.clamp(0.0, 1.0) - 1.0).abs() > f32::EPSILON {
                tracing::warn!(
                    target: "playback",
                    volume,
                    "bit-perfect exclusive output ignores volume changes"
                );
            }
            return;
        }
        self.volume
            .store(volume.clamp(0.0, 1.0).to_bits(), Ordering::Release);
    }

    /// 暂停输出流（保留缓冲内容）。
    ///
    /// 共享模式：先请求淡出并等回调把 20 ms 斜坡走完，再真正暂停，避免波形被
    /// 硬切成静音产生"咔哒"。比特完美链路直接暂停（淡入淡出会改样本位模式）。
    pub fn pause(&mut self) -> Result<()> {
        if self.paused {
            return Ok(());
        }
        if self.native_bit_perfect {
            tracing::debug!(
                target: "playback",
                "bit-perfect exclusive output: pausing without a fade to keep samples bit-exact"
            );
        } else {
            self.fade_out_and_wait();
        }
        match self.output.pause() {
            Ok(()) => {
                self.paused = true;
                if let Some(meter) = self.meter.as_ref() {
                    meter.reset();
                }
                if let Some(spectrum) = self.spectrum.as_ref() {
                    spectrum.reset();
                }
                if let Some(tap) = self.tap.as_ref() {
                    if tap.is_active() {
                        tap.on_pause(true);
                    }
                }
                Ok(())
            }
            Err(e) => {
                // 没暂停成功：把音量斜坡恢复到 1，别让音乐继续响着却越来越轻。
                if !self.native_bit_perfect {
                    self.fade_in();
                }
                Err(e)
            }
        }
    }

    /// 继续播放。
    ///
    /// 共享模式从静音淡入；比特完美链路保持原始样本。
    pub fn resume(&mut self) -> Result<()> {
        if !self.native_bit_perfect {
            self.fade_in();
        } else {
            tracing::debug!(
                target: "playback",
                "bit-perfect exclusive output: resuming without a fade to keep samples bit-exact"
            );
        }
        match self.output.resume() {
            Ok(()) => {
                self.paused = false;
                if let Some(tap) = self.tap.as_ref() {
                    if tap.is_active() {
                        tap.on_pause(false);
                    }
                }
                Ok(())
            }
            Err(e) => {
                if !self.native_bit_perfect {
                    self.fade_out();
                }
                Err(e)
            }
        }
    }

    /// 请求淡出并等实时回调真正消费完斜坡（只用于共享模式）。
    ///
    /// 不看墙钟而是看 [`RingProgress`]：设备块大小不固定，只要已播放样本数
    /// 增加了「20 ms 对应的设备帧数」，就说明回调已经把整条斜坡渲染出去了。
    /// 缓冲已经播空时直接返回，避免在曲目结束后白等。
    fn fade_out_and_wait(&self) {
        let Some(fade) = self.fade.as_ref() else {
            return;
        };
        if self.progress.drained() {
            return;
        }
        fade.fade_out();
        let channels = u64::from(self.device_format.channels.max(1));
        let frames =
            crate::dsp::fade_frames(self.device_format.sample_rate, DEFAULT_FADE_MS) as u64;
        let needed = frames.saturating_mul(channels);
        let start = self.progress.played_samples();
        let deadline = Instant::now() + Duration::from_millis(60);
        while self.progress.played_samples() < start.saturating_add(needed)
            && Instant::now() < deadline
        {
            std::thread::sleep(Duration::from_millis(1));
        }
    }

    /// 请求淡入（只用于共享模式）。
    fn fade_in(&self) {
        if let Some(fade) = self.fade.as_ref() {
            fade.fade_in();
        }
    }

    /// 请求淡出但不等待（恢复失败时回滚用）。
    fn fade_out(&self) {
        if let Some(fade) = self.fade.as_ref() {
            fade.fade_out();
        }
    }

    /// 这首是否已经播完（解码器到达结尾**且**缓冲被播放空）。
    pub fn finished(&self) -> bool {
        self.eof.load(Ordering::Acquire) && self.progress.drained()
    }

    /// 取出并清空解码线程在播放中途记录的持续错误及其所属曲目（用于区分瞬态网络中断与自然播完）。
    pub fn take_decode_error(&self) -> Option<(TrackId, LekisError)> {
        self.decode_error.lock().ok().and_then(|mut g| g.take())
    }

    /// 解码线程是否已经退出。
    pub fn worker_finished(&self) -> bool {
        self.thread
            .as_ref()
            .map(|t| t.is_finished())
            .unwrap_or(true)
    }

    /// 欠载次数（诊断用）。
    pub fn underruns(&self) -> u64 {
        self.progress.underruns()
    }

    /// 干净收尾：停下解码线程、关掉输出流。
    ///
    /// 解码线程每 3 ms 检查一次停止标志，`push_blocking` 也会被同一个标志打断，
    /// 所以这里的 `join` 最多阻塞几毫秒（VFS 上一次 Range 读可能更久）。
    pub fn stop(&mut self) {
        if self.output_stopped {
            return;
        }
        self.output_stopped = true;
        if self.native_bit_perfect {
            tracing::debug!(
                target: "playback",
                "bit-perfect exclusive output: stopping without a fade to keep samples bit-exact"
            );
        } else if !self.paused {
            // 手动切歌 / 关设备：先淡出，避免旧波形被硬切。自然无缝拼接不经过
            // 这里（解码线程直接把下一首接进同一条缓冲），所以拼接点仍然逐样本精确。
            self.fade_out_and_wait();
        }
        self.stop.store(true, Ordering::Release);
        let _ = self.commands.send(WorkerCmd::Stop);
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
        let _ = self.output.stop();
        if let Some(meter) = self.meter.as_ref() {
            meter.reset();
        }
        if let Some(spectrum) = self.spectrum.as_ref() {
            spectrum.reset();
        }
        if let Some(tap) = self.tap.as_ref() {
            if tap.is_active() {
                tap.on_stop();
            }
        }
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.stop();
    }
}
