//! 播放控制、队列、均衡器、电台、听歌上报与会话恢复领域服务。

mod facade;
mod queue_stash;
mod radio_eq;
mod session_direct;

pub use queue_stash::{QueueStashItem, SwitchQueueStashResult};

#[cfg(test)]
mod tests;
#[cfg(test)]
mod tests_stash_restore;
#[cfg(test)]
mod tests_vfs_issue32;

pub(crate) use radio_eq::apply_eq_for_device_inner;

use crate::{
    podcast, radio,
    runtime::{run_on, Services},
};
use lekis_library::TrackContext;
use lekis_playback::{
    AudioLevels, AudioSpectrum, EngineCommand, MechSoundKind, MechSoundPlayer, OutputDevice,
    OutputMode, PlaybackSnapshot, SignalPathInfo,
};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

/// 闪避时的音量系数（和常见播放器一致，压到 30%）。
const DUCK_GAIN: f32 = 0.3;

/// 上下文行（`None` 是歌单占位）→ 可播放的队列 + 起始下标。没有任何可播放曲目时返回 `None`。
pub(crate) fn queue_from_rows(
    rows: Vec<Option<TrackId>>,
    start_row: usize,
) -> Option<(Vec<TrackId>, usize)> {
    let start_row = start_row.min(rows.len().saturating_sub(1));
    // 起始行之前有几首可播放的，就是队列里的起始下标（起始行是占位时自然落到它后面那首）。
    let start = rows[..start_row].iter().filter(|r| r.is_some()).count();
    let tracks: Vec<TrackId> = rows.into_iter().flatten().collect();
    if tracks.is_empty() {
        return None;
    }
    let last = tracks.len() - 1;
    Some((tracks, start.min(last)))
}

/// 音乐播放引擎、队列、EQ、电台与听歌上报领域服务。
#[derive(Clone)]
pub struct PlaybackService {
    pub(super) handle: Handle,
    pub(super) services: Arc<Services>,
}

impl PlaybackService {
    pub(crate) fn new(handle: Handle, services: Arc<Services>) -> Self {
        Self { handle, services }
    }

    pub(super) async fn run<F, T>(&self, fut: F) -> Result<T>
    where
        F: Future<Output = Result<T>> + Send + 'static,
        T: Send + 'static,
    {
        run_on(&self.handle, fut).await
    }

    pub(super) fn ensure_not_spatial_member(&self) -> Result<()> {
        if self.services.connect.spatial.is_member() {
            return Err(LekisError::invalid(
                "spatial_member_active: leave the spatial soundfield before playing locally",
            ));
        }
        Ok(())
    }

    /// 用一组曲目替换队列，从 `start` 开始播放；空列表表示清空队列并停止播放。
    pub fn play_tracks(&self, tracks: Vec<TrackId>, start: u32) -> Result<()> {
        let is_empty = tracks.is_empty();
        if !is_empty {
            self.ensure_not_spatial_member()?;
        }
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        let smart_ids =
            if !is_empty && self.services.engine.snapshot().shuffle == ShuffleMode::Smart {
                Some(tracks.clone())
            } else {
                None
            };
        self.services.replace_queue(tracks, start as usize)?;
        if let Some(ids) = smart_ids {
            let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
            let _ = self
                .services
                .engine
                .send(EngineCommand::QueryQueueVersion(ver_tx));
            self.refresh_smart_shuffle_hints_for(ids, true, gen, ver_rx);
        }
        Ok(())
    }

    /// 在保留既有播放顺序（含随机顺序与播放历史）的前提下直接跳转到队列中的第 `index` 首。
    pub fn play_queue_index(&self, index: u32) -> Result<()> {
        self.ensure_not_spatial_member()?;
        self.services
            .engine
            .send(EngineCommand::JumpToQueueIndex(index as usize))
    }

    /// 原样恢复已保存顺序的队列与游标（用于队列 Undo）：不重新洗牌，且当前曲目未变时保持不断流。
    pub fn restore_queue(&self, tracks: Vec<TrackId>, start: u32) -> Result<()> {
        if tracks.is_empty() {
            return Ok(());
        }
        self.ensure_not_spatial_member()?;
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        let snap = self.services.engine.snapshot();
        let smart_ids = if snap.shuffle == ShuffleMode::Smart {
            Some(tracks.clone())
        } else {
            None
        };
        self.services.engine.send(EngineCommand::RestoreQueue {
            tracks,
            start: start as usize,
            shuffle: None,
            repeat: None,
            start_paused: snap.state == PlaybackState::Paused,
            initial_position_ms: None,
            preserve_current_if_same: true,
            queue_session_id: None,
        })?;
        if let Some(ids) = smart_ids {
            let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
            let _ = self
                .services
                .engine
                .send(EngineCommand::QueryQueueVersion(ver_tx));
            self.refresh_smart_shuffle_hints_for(ids, false, gen, ver_rx);
        }
        Ok(())
    }

    /// 原子清空当前曲目之后的全部待播曲目。
    pub fn queue_clear_upcoming(&self) -> Result<()> {
        self.services.engine.send(EngineCommand::ClearUpcoming)
    }

    /// 原子随机打乱当前曲目之后的待播曲目。
    pub fn queue_shuffle_upcoming(&self) -> Result<()> {
        self.services.engine.send(EngineCommand::ShuffleUpcoming)
    }

    /// 按播放顺序下标集合一次性原子移除队列中的多个条目。
    pub fn queue_remove_indices(&self, indices: Vec<u32>) -> Result<()> {
        if indices.is_empty() {
            return Ok(());
        }
        let converted = indices.into_iter().map(|i| i as usize).collect();
        self.services
            .engine
            .send(EngineCommand::RemoveQueueIndices(converted))
    }

    /// 把一个浏览上下文（整个曲库、专辑、艺人、流派、歌单、收藏）整体放进队列，
    /// 从 UI 列表里的第 `start_index` 行开始播放。
    ///
    /// 队列在核心里按上下文完整生成，不依赖 UI 已经加载了哪些行。歌单里的占位条目会被跳过，
    /// `start_index` 指向占位时从它后面第一首可播放的开始。
    pub async fn play_context(&self, context: TrackContext, start_index: u32) -> Result<u32> {
        self.ensure_not_spatial_member()?;
        let s = self.services.clone();
        let rows = self
            .run(async move { s.library.context_track_ids(context).await })
            .await?;
        let (tracks, start) = queue_from_rows(rows, start_index as usize)
            .ok_or_else(|| LekisError::invalid("nothing playable in this context"))?;
        let len = tracks.len() as u32;
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        let smart_ids = if self.services.engine.snapshot().shuffle == ShuffleMode::Smart {
            Some(tracks.clone())
        } else {
            None
        };
        self.services.replace_queue(tracks, start)?;
        if let Some(ids) = smart_ids {
            let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
            let _ = self
                .services
                .engine
                .send(EngineCommand::QueryQueueVersion(ver_tx));
            self.refresh_smart_shuffle_hints_for(ids, true, gen, ver_rx);
        }
        Ok(len)
    }

    /// 把一个浏览上下文里的全部可播放曲目追加到队列末尾（队列为空时直接开始播放），返回入队曲目数。
    pub async fn add_context_to_queue(&self, context: TrackContext) -> Result<u32> {
        let s = self.services.clone();
        let rows = self
            .run(async move { s.library.context_track_ids(context).await })
            .await?;
        let tracks: Vec<TrackId> = rows.into_iter().flatten().collect();
        if tracks.is_empty() {
            return Ok(0);
        }
        let snap = self.services.engine.snapshot();
        if snap.queue.is_empty() {
            self.ensure_not_spatial_member()?;
            self.services.detach_active_stash_if_empty_snapshot(&snap);
        }
        let count = tracks.len() as u32;
        self.services
            .engine
            .send(EngineCommand::AddToQueue(tracks))?;
        Ok(count)
    }

    /// 把一个浏览上下文里的全部可播放曲目插到当前曲目之后（"下一首播放"，队列为空时直接开始播放），返回入队曲目数。
    pub async fn play_context_next(&self, context: TrackContext) -> Result<u32> {
        let s = self.services.clone();
        let rows = self
            .run(async move { s.library.context_track_ids(context).await })
            .await?;
        let tracks: Vec<TrackId> = rows.into_iter().flatten().collect();
        if tracks.is_empty() {
            return Ok(0);
        }
        let snap = self.services.engine.snapshot();
        if snap.queue.is_empty() {
            self.ensure_not_spatial_member()?;
            self.services.detach_active_stash_if_empty_snapshot(&snap);
        }
        let count = tracks.len() as u32;
        self.services.engine.send(EngineCommand::PlayNext(tracks))?;
        Ok(count)
    }

    /// 追加到队尾（队列为空时直接开始播放）。
    pub fn add_to_queue(&self, tracks: Vec<TrackId>) -> Result<()> {
        if tracks.is_empty() {
            return Ok(());
        }
        let snap = self.services.engine.snapshot();
        if snap.queue.is_empty() {
            self.services.detach_active_stash_if_empty_snapshot(&snap);
        }
        self.services.engine.send(EngineCommand::AddToQueue(tracks))
    }

    /// 插到当前曲目之后（"下一首播放"）。
    pub fn play_next(&self, tracks: Vec<TrackId>) -> Result<()> {
        if tracks.is_empty() {
            return Ok(());
        }
        let snap = self.services.engine.snapshot();
        if snap.queue.is_empty() {
            self.services.detach_active_stash_if_empty_snapshot(&snap);
        }
        self.services.engine.send(EngineCommand::PlayNext(tracks))
    }

    /// 从队列删除播放顺序里的第 `index` 首。
    pub fn queue_remove(&self, index: u32) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::RemoveFromQueue(index as usize))
    }

    /// 在队列里移动一首（播放顺序下标）。
    pub fn queue_move(&self, from: u32, to: u32) -> Result<()> {
        self.services.engine.send(EngineCommand::MoveInQueue {
            from: from as usize,
            to: to as usize,
        })
    }

    /// 队列的一页（按播放顺序；`PlaybackSnapshot.queue_index` 是这个顺序里的下标）。
    pub async fn queue_items(&self, offset: u32, limit: u32) -> Result<Vec<TrackRow>> {
        let limit = limit.clamp(1, TrackQuery::MAX_LIMIT) as usize;
        let ids: Vec<TrackId> = self
            .services
            .engine
            .snapshot()
            .queue
            .iter()
            .skip(offset as usize)
            .take(limit)
            .copied()
            .collect();
        let s = self.services.clone();
        self.run(async move {
            let mut rows = Vec::with_capacity(ids.len());
            for id in ids {
                if let Some(station_id) = RadioStationId::from_track_id(id) {
                    match s.library.radio_station(station_id).await {
                        Ok(station) => {
                            rows.push(radio::station_track_row(&station));
                            continue;
                        }
                        Err(e) if e.code == ErrorCode::NotFound => {}
                        Err(e) => return Err(e),
                    }
                } else if let Some(episode_id) = PodcastEpisodeId::from_track_id(id) {
                    match s.library.podcast_episode(episode_id).await {
                        Ok(episode) => {
                            rows.push(podcast::episode_track_row(&episode));
                            continue;
                        }
                        Err(e) if e.code == ErrorCode::NotFound => {}
                        Err(e) => return Err(e),
                    }
                } else if let Some(media_id) = ConnectMediaId::from_track_id(id) {
                    if let Some(row) = s.resolver.connect().row(media_id) {
                        rows.push(row);
                        continue;
                    }
                } else {
                    match s.library.track_row(id).await {
                        Ok(row) => {
                            rows.push(row);
                            continue;
                        }
                        // 曲目在队列里但已经被删（源被移除）：给一行占位，保持下标对齐。
                        Err(e) if e.code != ErrorCode::NotFound => return Err(e),
                        Err(_) => {}
                    }
                }
                rows.push(TrackRow {
                    id,
                    title: String::new(),
                    artist_line: String::new(),
                    album_title: None,
                    duration_ms: 0,
                    artwork_id: None,
                    quality_badge: None,
                    loved: false,
                    is_local: false,
                });
            }
            Ok(rows)
        })
        .await
    }

    /// 播放 / 继续。
    pub fn play(&self) -> Result<()> {
        self.ensure_not_spatial_member()?;
        self.services.engine.send(EngineCommand::Play)
    }

    /// 暂停。
    pub fn pause(&self) -> Result<()> {
        self.services.engine.send(EngineCommand::Pause)
    }

    /// 下一首。
    pub fn next(&self) -> Result<()> {
        self.ensure_not_spatial_member()?;
        self.services.engine.send(EngineCommand::Next)
    }

    /// 上一首。
    pub fn previous(&self) -> Result<()> {
        self.ensure_not_spatial_member()?;
        self.services.engine.send(EngineCommand::Previous)
    }

    /// 跳转。
    pub fn seek(&self, position_ms: u64) -> Result<()> {
        self.ensure_not_spatial_member()?;
        self.services.engine.send(EngineCommand::Seek(position_ms))
    }

    /// 循环模式。
    pub fn set_repeat(&self, mode: RepeatMode) -> Result<()> {
        self.services.engine.send(EngineCommand::SetRepeat(mode))
    }

    /// 随机模式（切到 `ShuffleMode::Smart` 时自动加载艺人 / 偏好权重进行智能打散）。
    pub fn set_shuffle(&self, mode: ShuffleMode) -> Result<()> {
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        self.services.engine.send(EngineCommand::SetShuffle(mode))?;
        if mode == ShuffleMode::Smart {
            self.refresh_smart_shuffle_hints(gen);
        }
        Ok(())
    }

    /// 是否已开启 Autoplay / 无限电台（`∞`）。
    pub fn autoplay_enabled(&self) -> bool {
        self.services
            .autoplay_enabled
            .load(std::sync::atomic::Ordering::Acquire)
    }

    /// 开关 Autoplay / 无限电台（`∞`）并持久化；打开时立即检查当前队尾是否需要补曲。
    pub async fn set_autoplay_enabled(&self, enabled: bool) -> Result<()> {
        self.services
            .autoplay_enabled
            .store(enabled, std::sync::atomic::Ordering::Release);
        if enabled {
            self.services.autoplay_notify.notify_one();
        }
        let s = self.services.clone();
        self.run(async move {
            s.library
                .set_setting(
                    crate::settings::AUTOPLAY_ENABLED,
                    if enabled { "true" } else { "false" },
                )
                .await
        })
        .await
    }

    /// 设置播放倍速（`0.5..=3.0`，WSOLA 变速不变调）并持久化。
    pub async fn set_playback_speed(&self, speed: f32) -> Result<()> {
        let (clamped, skip) = self.services.set_tracked_speed(speed);
        self.services.engine.send(EngineCommand::SetTempo {
            speed: clamped,
            skip_silence: skip,
        })?;
        let s = self.services.clone();
        self.run(async move {
            s.library
                .set_setting(crate::settings::PLAYBACK_SPEED, &format!("{clamped:.2}"))
                .await
        })
        .await
    }

    /// 开关跳过静音（播客长停顿平滑提速跳过）并持久化。
    pub async fn set_skip_silence(&self, enabled: bool) -> Result<()> {
        let (speed, skip) = self.services.set_tracked_skip_silence(enabled);
        self.services.engine.send(EngineCommand::SetTempo {
            speed,
            skip_silence: skip,
        })?;
        let s = self.services.clone();
        self.run(async move {
            s.library
                .set_setting(
                    crate::settings::SKIP_SILENCE,
                    if enabled { "true" } else { "false" },
                )
                .await
        })
        .await
    }

    /// 设置或清除 A-B 复读区间（毫秒）。
    pub fn set_ab_loop(&self, a_ms: Option<u64>, b_ms: Option<u64>) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::SetAbLoop { a_ms, b_ms })
    }

    /// 异步收集当前队列曲目的艺人信息与红心/评分偏好，喂给播放引擎做智能随机打散（PLY-09）。
    fn refresh_smart_shuffle_hints(&self, gen: u64) {
        let snap = self.services.engine.snapshot();
        if snap.queue.is_empty() {
            return;
        }
        let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
        let _ = self
            .services
            .engine
            .send(EngineCommand::QueryQueueVersion(ver_tx));
        self.refresh_smart_shuffle_hints_for(
            snap.queue.iter().copied().collect(),
            true,
            gen,
            ver_rx,
        );
    }

    /// 异步收集指定曲目列表的艺人信息与红心/评分偏好，直接喂给播放引擎做智能随机打散，
    /// 绑定精确 `expected_queue_version` 与请求代数 `gen`，确保过期的异步查询绝不覆盖新队列。
    /// `rebuild == false` 时仅写入提示缓存，不重排已恢复的队列顺序与游标。
    pub(super) fn refresh_smart_shuffle_hints_for(
        &self,
        ids: Vec<TrackId>,
        rebuild: bool,
        gen: u64,
        version_rx: tokio::sync::oneshot::Receiver<u64>,
    ) {
        if ids.is_empty() {
            return;
        }
        let s = self.services.clone();
        self.handle.spawn(async move {
            let Ok(expected_queue_version) = version_rx.await else {
                return;
            };
            let mut hints = std::collections::HashMap::with_capacity(ids.len());
            for id in ids {
                if s.smart_shuffle_gen
                    .load(std::sync::atomic::Ordering::Acquire)
                    != gen
                {
                    return;
                }
                if id.0 <= 0 {
                    continue;
                }
                if let Ok(track) = s.library.get_track(id).await {
                    let artist_key = track
                        .artists
                        .first()
                        .map(|a| a.name.clone())
                        .unwrap_or_default();
                    let mut weight = 1.0f32;
                    if let Ok(state) = s.library.user_state(track.uid).await {
                        if state.loved {
                            weight += 0.6;
                        }
                        if let Some(r) = state.rating {
                            if r >= 4 {
                                weight += 0.35;
                            } else if r <= 2 && r > 0 {
                                weight = (weight - 0.35).max(0.35);
                            }
                        }
                    }
                    hints.insert(
                        id,
                        lekis_playback::queue::ShuffleHint { artist_key, weight },
                    );
                }
            }
            if s.smart_shuffle_gen
                .load(std::sync::atomic::Ordering::Acquire)
                != gen
            {
                return;
            }
            if !hints.is_empty() {
                let _ = s.engine.send(EngineCommand::SetShuffleHints {
                    hints,
                    rebuild,
                    expected_queue_version: Some(expected_queue_version),
                });
            }
        });
    }

    /// 音量（0..=1）。
    pub fn set_volume(&self, volume: f32) -> Result<()> {
        self.services.engine.send(EngineCommand::SetVolume(volume))
    }

    /// 系统音频焦点"闪避"：`true` 时临时压到 30%，`false` 恢复。
    /// 不改用户音量（快照、遥控端、保存的会话都不受影响）。
    pub fn set_ducked(&self, ducked: bool) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::SetDuck(if ducked { DUCK_GAIN } else { 1.0 }))
    }

    /// 设置变调半音数（`-12.0..=+12.0`，与 WSOLA 倍速独立联动）。
    pub fn set_pitch_semitones(&self, semitones: f32) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::SetPitch(semitones))
    }

    /// 配置 BS2B 耳机立体声交叉馈送（实时生效，比特完美模式自动旁路）。
    pub fn set_crossfeed(&self, enabled: bool, cutoff_hz: f32, feed_db: f32) -> Result<()> {
        self.services
            .crossfeed_enabled
            .store(enabled, std::sync::atomic::Ordering::Release);
        self.services.engine.send(EngineCommand::SetCrossfeed {
            enabled,
            cutoff_hz,
            feed_db,
        })
    }

    /// 设置立体声声道平衡（`-1.0` 纯左、`0.0` 居中、`+1.0` 纯右）。
    pub fn set_balance(&self, balance: f32) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::SetBalance(balance))
    }

    /// 获取当前实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式）。
    pub fn vocal_reduction(&self) -> f32 {
        self.services.engine.vocal_reduction()
    }

    /// 设置实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式）。
    ///
    /// 仅作用于当前会话，不持久化到数据库，避免下次启动时意外静音人声。
    pub fn set_vocal_reduction(&self, amount: f32) -> Result<()> {
        let clamped = if amount.is_finite() {
            amount.clamp(0.0, 1.0)
        } else {
            0.0
        };
        self.services
            .engine
            .send(EngineCommand::SetVocalReduction(clamped))
    }

    /// 读取当前实时音频信号路径遥测快照（音源属性、重采样、比特完美 / DoP 与全量 DSP 状态）。
    pub fn signal_path(&self) -> SignalPathInfo {
        self.services.engine.signal_path()
    }

    /// 开关独占比特完美模式下的 DSD DoP（DSD over PCM，0x05/0xFA 标记）输出。
    pub fn set_dop_enabled(&self, enabled: bool) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::SetDopEnabled(enabled))
    }

    /// 切输出设备（PLY-05/PLY-12）。`None` 表示跟随系统默认。
    ///
    /// 切换设备时自动检查并应用该设备绑定的专属 EQ 配置（无专属配置则恢复全局 EQ）。
    pub fn set_output_device(&self, device_id: Option<String>) -> Result<()> {
        let target = device_id.clone();
        self.services
            .eq_overridden
            .store(true, std::sync::atomic::Ordering::Release);
        self.services
            .engine
            .send(EngineCommand::SetOutputDevice(device_id))?;
        let s = self.services.clone();
        self.handle.spawn(async move {
            let _ = apply_eq_for_device_inner(&s, target.as_deref()).await;
        });
        Ok(())
    }

    /// 切输出模式：共享 / 独占（PLY-05）。
    pub fn set_output_mode(&self, mode: OutputMode) -> Result<()> {
        self.services
            .engine
            .send(EngineCommand::SetOutputMode(mode))
    }

    /// 列出本机可用的输出设备（PLY-12 热插拔时重新拉一次）。
    pub fn list_output_devices(&self) -> Result<Vec<OutputDevice>> {
        lekis_playback::list_output_devices()
    }

    /// 当前播放状态（UI 首次显示时用；之后靠事件更新）。
    pub fn playback_snapshot(&self) -> PlaybackSnapshot {
        self.services.engine.snapshot()
    }

    /// 读取实时立体声输出电平（归一化 RMS，`0.0..=1.0`，供随身听 VU 表驱动）。
    pub fn audio_levels(&self) -> AudioLevels {
        self.services.engine.audio_levels()
    }

    /// 读取实时无锁 FFT 对数频谱（64 段归一化能量，`0.0..=1.0`，供可视化器驱动）。
    pub fn audio_spectrum(&self) -> AudioSpectrum {
        self.services.engine.audio_spectrum()
    }

    /// 触发一次过程式合成的随身听机械按键音效。
    ///
    /// 当前处于比特完美独占模式时自动跳过，避免干扰独占音频设备。
    pub fn play_mech_sound(&self, kind: MechSoundKind) {
        if self.services.engine.snapshot().output_mode == OutputMode::Exclusive {
            return;
        }
        MechSoundPlayer::global().play(kind);
    }
}
