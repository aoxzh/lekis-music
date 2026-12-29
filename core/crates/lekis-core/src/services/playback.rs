//! 播放控制、队列、均衡器、电台、听歌上报与会话恢复领域服务。

use crate::{
    connect, equalizer,
    equalizer::{DeviceEqProfile, EqualizerSettings, ParametricEqSettings},
    podcast, radio,
    radio::{RadioFilterOptions, RadioPage, RadioQuery},
    runtime::{op_json, run_on, Services},
    scrobble::{ScrobbleSettings, ScrobbleSettingsInput, ScrobbleStatus},
    settings, sync_engine, LekisCore,
};
use lekis_library::{PlaybackStateRow, TrackContext};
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
    handle: Handle,
    services: Arc<Services>,
}

impl PlaybackService {
    pub(crate) fn new(handle: Handle, services: Arc<Services>) -> Self {
        Self { handle, services }
    }

    async fn run<F, T>(&self, fut: F) -> Result<T>
    where
        F: Future<Output = Result<T>> + Send + 'static,
        T: Send + 'static,
    {
        run_on(&self.handle, fut).await
    }

    /// 浏览 / 搜索 Radio Browser，并把结果缓存到本地（返回带本机 ID 的电台）。
    pub async fn radio_browse(&self, query: RadioQuery) -> Result<RadioPage> {
        let s = self.services.clone();
        self.run(async move {
            let page = s.radio.browse(&query).await?;
            let stations = s.library.radio_upsert_many(page.stations).await?;
            Ok(RadioPage {
                stations,
                has_more: page.has_more,
            })
        })
        .await
    }

    /// 国家 / 语言 / 标签筛选选项（失败时 UI 可以用本地兜底列表）。
    pub async fn radio_filter_options(&self) -> Result<RadioFilterOptions> {
        let s = self.services.clone();
        self.run(async move { s.radio.filter_options().await })
            .await
    }

    /// 收藏的电台，最近播放的排前面。
    pub async fn radio_favorites(&self, limit: u32) -> Result<Vec<RadioStation>> {
        let s = self.services.clone();
        self.run(async move { s.library.radio_favorites(limit).await })
            .await
    }

    /// 最近播放过的电台。
    pub async fn radio_recent(&self, limit: u32) -> Result<Vec<RadioStation>> {
        let s = self.services.clone();
        self.run(async move { s.library.radio_recent(limit).await })
            .await
    }

    /// 用户自定义的电台。
    pub async fn radio_custom(&self, limit: u32) -> Result<Vec<RadioStation>> {
        let s = self.services.clone();
        self.run(async move { s.library.radio_custom(limit).await })
            .await
    }

    /// 添加自定义电台；`address` 可以是流地址，也可以是粘贴的 M3U / PLS 文本。
    ///
    /// 只接受 http/https。名称留空时用主机名。同一个流地址重复添加会更新名称和主页。
    pub async fn radio_add_custom(
        &self,
        name: String,
        address: String,
        homepage: Option<String>,
    ) -> Result<RadioStation> {
        let url = radio::parse_stream_address(&address)?;
        let homepage = radio::validate_homepage(homepage.as_deref())?;
        let mut name = name.trim().to_string();
        if name.is_empty() {
            name = url::Url::parse(&url)
                .ok()
                .and_then(|u| u.host_str().map(str::to_string))
                .unwrap_or_else(|| lekis_types::tr!("自定义电台", "Custom Radio"));
        }
        let s = self.services.clone();
        self.run(async move {
            let station = s
                .library
                .radio_add_custom(&name, &url, homepage.as_deref())
                .await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            Ok(station)
        })
        .await
    }

    /// 删除自定义电台（浏览缓存不能通过这个入口删除）。
    pub async fn radio_delete_custom(&self, id: RadioStationId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.radio_delete_custom(id).await })
            .await?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::UserState,
        });
        Ok(())
    }

    /// 收藏 / 取消收藏电台。
    pub async fn radio_set_favorite(&self, id: RadioStationId, favorite: bool) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.radio_set_favorite(id, favorite).await })
            .await?;
        self.services.events.emit(radio::favorite_event());
        Ok(())
    }

    /// 用一组电台替换播放队列并开始播放，返回队列长度。
    ///
    /// 电台映射成负数合成 `TrackId`，播放器把它当成时长未知的网络流：
    /// 不扫描、不 seek，进度条只显示已播放时间。
    pub async fn radio_play(&self, stations: Vec<RadioStationId>, start: u32) -> Result<u32> {
        if stations.is_empty() {
            return Err(LekisError::invalid("radio queue must not be empty"));
        }
        let s = self.services.clone();
        let (tracks, start, first) = self
            .run(async move {
                let mut tracks = Vec::with_capacity(stations.len());
                for id in &stations {
                    let station = s.library.radio_station(*id).await?;
                    tracks.push(station.id.track_id());
                }
                let start = (start as usize).min(tracks.len() - 1);
                let first = stations[start];
                s.library
                    .radio_mark_played(first, radio::played_at_now())
                    .await?;
                Ok((tracks, start, first))
            })
            .await?;
        let len = tracks.len() as u32;
        self.services
            .engine
            .send(EngineCommand::SetQueue { tracks, start })?;
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::UserState,
        });
        tracing::info!(target: "core::radio", station = %first, queue = len, "radio queue started");
        Ok(len)
    }

    /// 读取 10 段均衡器设置（PLY-04）。缺省值是关闭、平直曲线。
    pub async fn equalizer(&self) -> Result<EqualizerSettings> {
        let s = self.services.clone();
        self.run(async move {
            let enabled = s.library.get_setting(settings::EQ_ENABLED).await?;
            let preamp = s.library.get_setting(settings::EQ_PREAMP).await?;
            let bands = s.library.get_setting(settings::EQ_BANDS).await?;
            let preset = s.library.get_setting(settings::EQ_PRESET).await?;
            Ok(equalizer::from_values(
                enabled.as_deref(),
                preamp.as_deref(),
                bands.as_deref(),
                preset.as_deref(),
            ))
        })
        .await
    }

    /// 保存并立即应用 10 段均衡器设置。
    ///
    /// 输入会先钳制到合法范围；正在播放的共享输出会话会在下一个解码块使用新参数。
    /// 比特完美独占输出不经过 DSP，因此不受影响（UI 会提示）。
    pub async fn set_equalizer(&self, settings: EqualizerSettings) -> Result<()> {
        let settings = settings.sanitized();
        self.services
            .eq_overridden
            .store(true, std::sync::atomic::Ordering::Release);
        let s = self.services.clone();
        self.run(async move {
            let bands = serde_json::to_string(&settings.bands_db)
                .map_err(|e| LekisError::internal(format!("serialize eq bands: {e}")))?;
            s.library
                .set_setting(
                    settings::EQ_ENABLED,
                    if settings.enabled { "true" } else { "false" },
                )
                .await?;
            s.library
                .set_setting(settings::EQ_PREAMP, &settings.preamp_db.to_string())
                .await?;
            s.library.set_setting(settings::EQ_BANDS, &bands).await?;
            s.library
                .set_setting(
                    settings::EQ_PRESET,
                    settings.preset.as_deref().unwrap_or(""),
                )
                .await?;
            // 全部写完后一次性更新共享参数，避免解码线程看到半套设置。
            s.eq.set(settings.to_playback());
            Ok(())
        })
        .await
    }

    /// 读取全局参数均衡器（PEQ）设置。
    pub async fn parametric_eq(&self) -> Result<ParametricEqSettings> {
        let s = self.services.clone();
        self.run(async move {
            let raw = s.library.get_setting(equalizer::SETTING_PEQ).await?;
            Ok(equalizer::peq_from_json(raw.as_deref()))
        })
        .await
    }

    /// 保存并立即应用全局参数均衡器（PEQ）设置。
    pub async fn set_parametric_eq(&self, settings: ParametricEqSettings) -> Result<()> {
        let settings = settings.sanitized();
        self.services
            .eq_overridden
            .store(true, std::sync::atomic::Ordering::Release);
        let s = self.services.clone();
        self.run(async move {
            let json = serde_json::to_string(&settings)
                .map_err(|e| LekisError::internal(format!("serialize peq: {e}")))?;
            s.library.set_setting(equalizer::SETTING_PEQ, &json).await?;
            s.eq.set_peq(&settings.to_playback());
            Ok(())
        })
        .await
    }

    /// 导入 AutoEQ `ParametricEQ.txt` 文本并保存、立即激活为当前参数均衡器配置。
    pub async fn import_autoeq_parametric_eq(
        &self,
        text: String,
        name: Option<String>,
    ) -> Result<ParametricEqSettings> {
        let parsed = equalizer::parse_autoeq_parametric_eq(&text, name)?;
        self.set_parametric_eq(parsed.clone()).await?;
        Ok(parsed)
    }

    /// 列出所有按输出设备 ID 绑定的独立 EQ 配置（PLY-04）。
    pub async fn device_eq_profiles(&self) -> Result<Vec<DeviceEqProfile>> {
        let s = self.services.clone();
        self.run(async move {
            let raw = s
                .library
                .get_setting(equalizer::SETTING_DEVICE_EQ_PROFILES)
                .await?;
            Ok(equalizer::device_profiles_from_json(raw.as_deref()))
        })
        .await
    }

    /// 新增或更新某个输出设备的专属 EQ 配置（若当前正使用该设备，立即生效）。
    pub async fn set_device_eq_profile(&self, profile: DeviceEqProfile) -> Result<()> {
        let profile = profile.sanitized();
        if profile.device_id.is_empty() {
            return Err(LekisError::invalid("device_id must not be empty"));
        }
        let current_device = self.services.engine.snapshot().output_device;
        self.services
            .eq_overridden
            .store(true, std::sync::atomic::Ordering::Release);
        let s = self.services.clone();
        self.run(async move {
            let raw = s
                .library
                .get_setting(equalizer::SETTING_DEVICE_EQ_PROFILES)
                .await?;
            let mut profiles = equalizer::device_profiles_from_json(raw.as_deref());
            if let Some(existing) = profiles
                .iter_mut()
                .find(|p| p.device_id == profile.device_id)
            {
                *existing = profile.clone();
            } else {
                profiles.push(profile.clone());
            }
            let json = serde_json::to_string(&profiles)
                .map_err(|e| LekisError::internal(format!("serialize device eq profiles: {e}")))?;
            s.library
                .set_setting(equalizer::SETTING_DEVICE_EQ_PROFILES, &json)
                .await?;
            if equalizer::normalize_device_eq_id(current_device.as_deref()) == profile.device_id {
                s.eq.set(profile.graphic.to_playback());
                s.eq.set_peq(&profile.parametric.to_playback());
            }
            Ok(())
        })
        .await
    }

    /// 移除某个输出设备的专属 EQ 配置（若当前正使用该设备，恢复全局 EQ）。
    pub async fn remove_device_eq_profile(&self, device_id: String) -> Result<()> {
        let target = equalizer::normalize_device_eq_id(Some(device_id.as_str())).to_string();
        let current_device = self.services.engine.snapshot().output_device;
        self.services
            .eq_overridden
            .store(true, std::sync::atomic::Ordering::Release);
        let s = self.services.clone();
        self.run(async move {
            let raw = s
                .library
                .get_setting(equalizer::SETTING_DEVICE_EQ_PROFILES)
                .await?;
            let mut profiles = equalizer::device_profiles_from_json(raw.as_deref());
            profiles.retain(|p| p.device_id != target);
            let json = serde_json::to_string(&profiles)
                .map_err(|e| LekisError::internal(format!("serialize device eq profiles: {e}")))?;
            s.library
                .set_setting(equalizer::SETTING_DEVICE_EQ_PROFILES, &json)
                .await?;
            if equalizer::normalize_device_eq_id(current_device.as_deref()) == target {
                apply_eq_for_device_inner(&s, current_device.as_deref()).await;
            }
            Ok(())
        })
        .await
    }

    /// 按目标设备 ID 主动应用对应的专属 EQ 配置；若该设备无专属配置则恢复全局 EQ，
    /// 返回是否命中了设备专属配置。
    pub async fn apply_device_eq_profile(&self, device_id: Option<String>) -> Result<bool> {
        self.services
            .eq_overridden
            .store(true, std::sync::atomic::Ordering::Release);
        let s = self.services.clone();
        self.run(async move { Ok(apply_eq_for_device_inner(&s, device_id.as_deref()).await) })
            .await
    }

    /// 若本机正作为多设备空间声场的从设备（音箱端）同步播放，禁止同时启动独立的本地播放。
    fn ensure_not_spatial_member(&self) -> Result<()> {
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
        self.services.engine.send(EngineCommand::SetQueue {
            tracks,
            start: start as usize,
        })?;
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
        self.services
            .engine
            .send(EngineCommand::SetQueue { tracks, start })?;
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
        if self.services.engine.snapshot().queue.is_empty() {
            self.ensure_not_spatial_member()?;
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
        if self.services.engine.snapshot().queue.is_empty() {
            self.ensure_not_spatial_member()?;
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
        self.services.engine.send(EngineCommand::AddToQueue(tracks))
    }

    /// 插到当前曲目之后（"下一首播放"）。
    pub fn play_next(&self, tracks: Vec<TrackId>) -> Result<()> {
        if tracks.is_empty() {
            return Ok(());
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
                } else if ConnectMediaId::from_track_id(id).is_some() {
                    if let Some(media) = connect::media::remote_media(&s, id) {
                        rows.push(media.as_row(id));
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
    fn refresh_smart_shuffle_hints_for(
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

    /// 保存当前播放会话：队列、游标、进度、随机 / 循环模式和音量。
    ///
    /// 队列为空时清除旧记录。这是给 App 在暂停、跳转、队列变化和退到后台时调用的；
    /// 播放中由 App 节流调用，不要每个进度 tick 都写库。
    pub async fn save_playback_state(&self) -> Result<()> {
        let snap = self.services.engine.snapshot();
        // SRC-12：正在播的是播客单集时顺带记住进度（失败不影响会话保存）。
        if let Err(e) = podcast::save_progress(&self.handle, &self.services, &snap).await {
            tracing::debug!(target: "core::podcast", error = %e.message, "save podcast progress failed");
        }
        let s = self.services.clone();
        if snap.queue.is_empty() {
            return self
                .run(async move { s.library.clear_playback_state().await })
                .await;
        }
        let state = PlaybackStateRow {
            queue: snap.queue.to_vec(),
            current_index: snap.queue_index.unwrap_or(0),
            position_ms: snap.position_ms,
            shuffle: snap.shuffle,
            repeat: snap.repeat,
            volume: snap.volume,
            updated_at: now_ms(),
        };
        self.run(async move { s.library.save_playback_state(state).await })
            .await
    }

    /// 上次保存的播放会话（不恢复、不自动播放）。
    pub async fn playback_state(&self) -> Result<Option<PlaybackStateRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.load_playback_state().await })
            .await
    }

    /// 清除保存的播放会话。
    pub async fn clear_playback_state(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.clear_playback_state().await })
            .await
    }

    /// 恢复上次的播放会话：队列、游标、进度、模式和音量。
    ///
    /// 默认暂停在保存的位置；若开启了 [`crate::settings::AUTO_PLAY_ON_STARTUP`]，
    /// 则在定位到保存进度并还原音量后自动继续播放。
    /// 返回是否恢复出了队列。曲目已被删除时由资料库过滤并修正游标；
    /// 队列全部失效时返回 `false`，不会自动开始播放。
    pub async fn restore_playback_state(&self) -> Result<bool> {
        let s = self.services.clone();
        // 先确保启动期核心播放设置（ReplayGain / DoP / Gapless / Crossfade / EQ）已应用完毕，再恢复队列。
        let (state, auto_play) = self
            .run(async move {
                s.wait_playback_settings_ready().await;
                let state = s.library.load_playback_state().await?;
                let auto_play = s
                    .library
                    .get_setting(crate::settings::AUTO_PLAY_ON_STARTUP)
                    .await
                    .ok()
                    .flatten()
                    .is_some_and(|v| {
                        let trimmed = v.trim();
                        trimmed.eq_ignore_ascii_case("true") || trimmed == "1"
                    });
                Ok::<_, LekisError>((state, auto_play))
            })
            .await?;
        let Some(state) = state else {
            return Ok(false);
        };
        let engine = &self.services.engine;
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        let smart_ids = if state.shuffle == ShuffleMode::Smart && !state.queue.is_empty() {
            Some(state.queue.clone())
        } else {
            None
        };
        // 先还原目标音量，再以 `start_paused` / `initial_position_ms` 原子恢复队列：
        // 解码器会在输出流启动前完成预定位，且 `auto_play == false` 时在推入任何样本前暂停输出流，
        // 彻底杜绝 0:00 满音量漏声（含独占比特完美模式）。
        engine.send(EngineCommand::SetVolume(state.volume))?;
        engine.send(EngineCommand::RestoreQueue {
            tracks: state.queue,
            start: state.current_index as usize,
            shuffle: Some(state.shuffle),
            repeat: Some(state.repeat),
            start_paused: !auto_play,
            initial_position_ms: (state.position_ms > 0).then_some(state.position_ms),
            preserve_current_if_same: false,
        })?;
        if let Some(ids) = smart_ids {
            // 仅缓存智能随机提示供后续切歌/重新洗牌使用，绝不重排刚恢复的队列顺序与游标。
            let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
            let _ = engine.send(EngineCommand::QueryQueueVersion(ver_tx));
            self.refresh_smart_shuffle_hints_for(ids, false, gen, ver_rx);
        }
        Ok(true)
    }

    /// 记一次播放（DIS-06；scrobble 判定也用这条记录）。
    ///
    /// 电台只更新最近播放时间，不写曲目播放统计，也不产生 scrobble。
    pub async fn record_play(&self, id: TrackId, ms_played: u64) -> Result<()> {
        // 播客单集的进度由 save_playback_state 写回，不进曲目播放统计；
        // 远端曲目的播放记在控制端。
        if PodcastEpisodeId::from_track_id(id).is_some()
            || ConnectMediaId::from_track_id(id).is_some()
        {
            return Ok(());
        }
        if let Some(station_id) = RadioStationId::from_track_id(id) {
            let s = self.services.clone();
            self.run(async move {
                s.library
                    .radio_mark_played(station_id, radio::played_at_now())
                    .await
            })
            .await?;
            self.services.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            return Ok(());
        }
        let s = self.services.clone();
        self.run(async move {
            let track = s.library.get_track(id).await?;
            let started_at = now_ms();
            s.library
                .record_play(
                    track.uid.clone(),
                    s.device_id.0.clone(),
                    ms_played,
                    started_at,
                )
                .await?;
            let op = sync_engine::play_event_op(
                &s.clock,
                &track.uid.0,
                &s.device_id.0,
                started_at,
                ms_played as i64,
                true,
            );
            let _ = s
                .library
                .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                .await;
            Ok(())
        })
        .await
    }

    /// 从播放历史（最近播放与播放记录）中移除单首曲目，不影响收藏与评分。
    pub async fn remove_play_history_track(&self, id: TrackId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let _ = s.library.remove_play_history_track(id).await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            Ok(())
        })
        .await
    }

    /// 清空全部播放历史（最近播放与播放记录），不影响收藏、评分与歌单。
    pub async fn clear_play_history(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let _ = s.library.clear_play_history().await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            Ok(())
        })
        .await
    }

    /// 当前上报设置（不含明文凭据）。
    pub fn scrobble_settings(&self) -> ScrobbleSettings {
        self.services.scrobble.settings()
    }

    /// 已保存的上报设置：`None` 字段保留原凭据，`Some("")` 删除，`Some(v)` 覆盖。
    pub async fn set_scrobble_settings(
        &self,
        input: ScrobbleSettingsInput,
    ) -> Result<ScrobbleSettings> {
        let s = self.services.clone();
        self.run(async move { s.scrobble.update(input).await })
            .await
    }

    /// 上报状态：是否配置完整、队列条数、最近错误 / 成功时间。
    pub fn scrobble_status(&self) -> ScrobbleStatus {
        self.services.scrobble.status()
    }

    /// 测试连接（只读接口，不会产生 scrobble / now-playing）。
    pub async fn test_scrobble(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.scrobble.test().await }).await
    }

    /// 桌面端直接拖入本地音频文件或文件夹立即播放（不强制入库），返回成功加入队列的曲目数。
    pub async fn play_local_files(&self, paths: Vec<String>) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let audio_files = collect_dropped_audio_files(&paths);
            if audio_files.is_empty() {
                return Err(LekisError::invalid("未在拖入内容中找到可播放的音频文件"));
            }
            let mut track_ids = Vec::with_capacity(audio_files.len());
            for path in audio_files {
                let path_str = path.to_string_lossy().into_owned();
                let fallback_title = path
                    .file_stem()
                    .and_then(|s| s.to_str())
                    .unwrap_or("Local Audio")
                    .to_string();
                let (title, artist, album, duration_ms) =
                    match lekis_scanner::tags::read_tags_from_path(&path) {
                        Ok(tags) => (
                            if tags.title.trim().is_empty() {
                                fallback_title
                            } else {
                                tags.title
                            },
                            if tags.artists.is_empty() {
                                "Local File".to_string()
                            } else {
                                tags.artists.join(" / ")
                            },
                            tags.album,
                            tags.duration_ms,
                        ),
                        Err(_) => (fallback_title, "Local File".to_string(), None, 0),
                    };
                let tid = s
                    .resolver
                    .connect()
                    .insert(crate::connect::media::RemoteMedia {
                        location: crate::connect::media::RemoteLocation::CachedFile {
                            path: path_str.clone(),
                        },
                        via: crate::connect::protocol::MediaVia::Library,
                        track: crate::connect::protocol::TrackRef {
                            uid: format!("drop:{path_str}"),
                            mbid: None,
                            title,
                            artist,
                            album,
                            duration_ms,
                            files: Vec::new(),
                            stream_url: None,
                        },
                    });
                track_ids.push(tid);
            }
            let count = track_ids.len() as u32;
            s.engine.send(EngineCommand::SetQueue {
                tracks: track_ids,
                start: 0,
            })?;
            Ok(count)
        })
        .await
    }

    /// 直接流式播放文件系统音源（WebDAV / SMB / NFS / SFTP / 本地）中的指定相对路径列表，
    /// 无需先全量扫描入库；已入库文件优先复用库内曲目 ID，其余按 VFS Range 直接起播。
    pub async fn play_source_files(
        &self,
        source_id: SourceId,
        paths: Vec<String>,
        start_index: u32,
    ) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let source = s.library.get_source(source_id).await?;
            if !source.kind.is_filesystem() {
                return Err(LekisError::unsupported("当前音源不支持按路径直接播放"));
            }
            if !source.enabled {
                return Err(LekisError::unsupported(format!(
                    "音源「{}」已停用",
                    source.name
                )));
            }
            // 确保播放引擎可以通过 `vfs_access` 立即按 Range 读取该音源。
            let vfs = if let Some(vfs) = s.vfs_get(source_id) {
                vfs
            } else {
                let vfs = s.open_vfs(&source)?;
                s.vfs_put(source_id, vfs.clone());
                vfs
            };
            // Direct source playback can bypass Resolver::media_source, so install the
            // concrete VFS in the playback registry before queuing the synthetic track.
            lekis_playback::vfs_access::install(source_id, vfs);

            let mut valid_paths: Vec<lekis_vfs::VfsPath> = Vec::with_capacity(paths.len());
            let mut mapped_start: usize = 0;
            for (idx, raw) in paths.into_iter().enumerate() {
                let trimmed = raw.trim().replace('\\', "/");
                let trimmed = trimmed.trim_matches('/');
                let Some(vfs_path) = lekis_vfs::VfsPath::parse(trimmed) else {
                    continue;
                };
                if vfs_path.is_root() || !lekis_vfs::is_audio_file(&vfs_path) {
                    continue;
                }
                if idx == start_index as usize {
                    mapped_start = valid_paths.len();
                }
                valid_paths.push(vfs_path);
            }
            if valid_paths.is_empty() {
                return Err(LekisError::invalid("未找到可播放的音频文件"));
            }

            let path_strings: Vec<String> =
                valid_paths.iter().map(|p| p.as_str().to_string()).collect();
            let existing = s
                .library
                .find_track_ids_by_paths(source_id, path_strings)
                .await
                .unwrap_or_default();

            let mut track_ids = Vec::with_capacity(valid_paths.len());
            for vfs_path in valid_paths {
                let path_str = vfs_path.as_str().to_string();
                if let Some(&tid) = existing.get(&path_str) {
                    track_ids.push(tid);
                    continue;
                }
                let fallback = lekis_scanner::tags::tags_from_file_name(&vfs_path);
                let title = if fallback.title.trim().is_empty() {
                    vfs_path.file_name().unwrap_or("Audio").to_string()
                } else {
                    fallback.title
                };
                let artist = if fallback.artists.is_empty() {
                    source.name.clone()
                } else {
                    fallback.artists.join(" / ")
                };
                let tid = s
                    .resolver
                    .connect()
                    .insert(crate::connect::media::RemoteMedia {
                        location: crate::connect::media::RemoteLocation::Vfs {
                            source_id,
                            path: path_str.clone(),
                        },
                        via: crate::connect::protocol::MediaVia::SameSource,
                        track: crate::connect::protocol::TrackRef {
                            uid: format!("vfs:{}:{path_str}", source_id.0),
                            mbid: None,
                            title,
                            artist,
                            album: fallback.album,
                            duration_ms: 0,
                            files: Vec::new(),
                            stream_url: None,
                        },
                    });
                track_ids.push(tid);
            }

            let count = track_ids.len() as u32;
            let start = mapped_start.min(track_ids.len().saturating_sub(1));
            s.engine.send(EngineCommand::SetQueue {
                tracks: track_ids,
                start,
            })?;
            Ok(count)
        })
        .await
    }

    /// 直接试听曲目在指定音源与路径下的具体文件副本（用于「重复歌曲」页核对不同副本的真实音频）。
    ///
    /// 绕过统一资料库的自动选源与离线/流媒体缓存，直接按 VFS 读取 `(source_id, path)`；
    /// 非文件系统音源或缺少路径时回退为按 `track_id` 常规播放。
    pub async fn play_track_copy(
        &self,
        track_id: TrackId,
        source_id: Option<SourceId>,
        path: String,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let trimmed = path.trim().replace('\\', "/");
            let trimmed = trimmed.trim_matches('/').to_string();

            if let (Some(sid), false) = (source_id, trimmed.is_empty()) {
                if let Ok(source) = s.library.get_source(sid).await {
                    if source.kind.is_filesystem() {
                        if !source.enabled {
                            return Err(LekisError::unsupported(format!(
                                "音源「{}」已停用",
                                source.name
                            )));
                        }
                        let vfs = if let Some(vfs) = s.vfs_get(sid) {
                            vfs
                        } else {
                            let vfs = s.open_vfs(&source)?;
                            s.vfs_put(sid, vfs.clone());
                            vfs
                        };
                        // This path creates a synthetic ConnectMediaId and therefore does
                        // not pass through Resolver::media_source, which normally installs
                        // a VFS after reopening a stale connection.
                        lekis_playback::vfs_access::install(sid, vfs);
                        let vfs_path = lekis_vfs::VfsPath::parse(&trimmed).ok_or_else(|| {
                            LekisError::invalid(format!("无效的音频文件路径：{trimmed}"))
                        })?;
                        if vfs_path.is_root() {
                            return Err(LekisError::invalid("音频文件路径不能为空"));
                        }

                        let meta = s.library.get_track(track_id).await.ok();
                        let fallback = lekis_scanner::tags::tags_from_file_name(&vfs_path);
                        let file_name = vfs_path.file_name().unwrap_or("Audio").to_string();
                        let title = meta
                            .as_ref()
                            .map(|t| t.title.trim())
                            .filter(|t| !t.is_empty())
                            .map(str::to_string)
                            .or_else(|| {
                                let t = fallback.title.trim();
                                (!t.is_empty()).then(|| t.to_string())
                            })
                            .unwrap_or_else(|| file_name.clone());
                        let artist = meta
                            .as_ref()
                            .map(|t| {
                                t.artists
                                    .iter()
                                    .map(|a| a.name.trim())
                                    .filter(|a| !a.is_empty())
                                    .collect::<Vec<_>>()
                                    .join(" / ")
                            })
                            .filter(|a| !a.is_empty())
                            .or_else(|| {
                                (!fallback.artists.is_empty()).then(|| fallback.artists.join(" / "))
                            })
                            .unwrap_or_else(|| source.name.clone());
                        let album = meta
                            .as_ref()
                            .and_then(|t| t.album_title.clone())
                            .filter(|a| !a.trim().is_empty())
                            .or(fallback.album);
                        let duration_ms = meta.as_ref().map(|t| t.duration_ms).unwrap_or(0);

                        let copy_tid =
                            s.resolver
                                .connect()
                                .insert(crate::connect::media::RemoteMedia {
                                    location: crate::connect::media::RemoteLocation::Vfs {
                                        source_id: sid,
                                        path: vfs_path.as_str().to_string(),
                                    },
                                    via: crate::connect::protocol::MediaVia::SameSource,
                                    track: crate::connect::protocol::TrackRef {
                                        uid: format!(
                                            "copy:{}:{}:{}",
                                            track_id.0,
                                            sid.0,
                                            vfs_path.as_str()
                                        ),
                                        mbid: None,
                                        title,
                                        artist,
                                        album,
                                        duration_ms,
                                        files: Vec::new(),
                                        stream_url: None,
                                    },
                                });
                        s.engine.send(EngineCommand::SetQueue {
                            tracks: vec![copy_tid],
                            start: 0,
                        })?;
                        return Ok(());
                    }
                }
            }

            s.engine.send(EngineCommand::SetQueue {
                tracks: vec![track_id],
                start: 0,
            })?;
            Ok(())
        })
        .await
    }
}

/// 查找并把设备专属 EQ（或全局 EQ）同步到共享 `EqControl`，返回是否命中设备专属配置。
///
/// `None` 或空串会规范化成 [`equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID`]（`"__system_default__"`），
/// 与前端为系统默认输出保存设备配置时使用的键保持一致。
pub(crate) async fn apply_eq_for_device_inner(s: &Services, device_id: Option<&str>) -> bool {
    let id = equalizer::normalize_device_eq_id(device_id);
    if let Ok(raw) = s
        .library
        .get_setting(equalizer::SETTING_DEVICE_EQ_PROFILES)
        .await
    {
        let profiles = equalizer::device_profiles_from_json(raw.as_deref());
        if let Some(profile) = profiles.into_iter().find(|p| p.device_id == id) {
            s.eq.set(profile.graphic.to_playback());
            s.eq.set_peq(&profile.parametric.to_playback());
            tracing::debug!(
                target: "core::eq",
                device_id = %id,
                "applied per-device EQ profile"
            );
            return true;
        }
    }
    // 未命中设备专属配置：恢复全局 GEQ + PEQ 设置。
    let enabled = s
        .library
        .get_setting(settings::EQ_ENABLED)
        .await
        .ok()
        .flatten();
    let preamp = s
        .library
        .get_setting(settings::EQ_PREAMP)
        .await
        .ok()
        .flatten();
    let bands = s
        .library
        .get_setting(settings::EQ_BANDS)
        .await
        .ok()
        .flatten();
    let preset = s
        .library
        .get_setting(settings::EQ_PRESET)
        .await
        .ok()
        .flatten();
    let global_geq = equalizer::from_values(
        enabled.as_deref(),
        preamp.as_deref(),
        bands.as_deref(),
        preset.as_deref(),
    );
    let global_peq = equalizer::peq_from_json(
        s.library
            .get_setting(equalizer::SETTING_PEQ)
            .await
            .ok()
            .flatten()
            .as_deref(),
    );
    s.eq.set(global_geq.to_playback());
    s.eq.set_peq(&global_peq.to_playback());
    false
}

fn collect_dropped_audio_files(paths: &[String]) -> Vec<std::path::PathBuf> {
    const EXTS: &[&str] = &[
        "flac", "mp3", "m4a", "aac", "alac", "ogg", "oga", "opus", "wav", "aiff", "aif", "ape",
        "wv", "tta", "dsf", "dff", "wma", "mka",
    ];
    fn walk(dir: &std::path::Path, depth: u8, out: &mut Vec<std::path::PathBuf>) {
        if depth > 6 || out.len() >= 1000 {
            return;
        }
        let Ok(entries) = std::fs::read_dir(dir) else {
            return;
        };
        let mut children: Vec<std::path::PathBuf> =
            entries.filter_map(|e| e.ok().map(|e| e.path())).collect();
        children.sort();
        for child in children {
            if out.len() >= 1000 {
                break;
            }
            if child.is_dir() {
                walk(&child, depth + 1, out);
            } else if child.is_file() {
                let is_audio = child
                    .extension()
                    .and_then(|e| e.to_str())
                    .is_some_and(|ext| EXTS.contains(&ext.to_ascii_lowercase().as_str()));
                if is_audio {
                    out.push(child);
                }
            }
        }
    }
    let mut out = Vec::new();
    for raw in paths {
        let p = std::path::PathBuf::from(raw.trim());
        if p.is_dir() {
            walk(&p, 0, &mut out);
        } else if p.is_file() {
            let is_audio = p
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|ext| EXTS.contains(&ext.to_ascii_lowercase().as_str()));
            if is_audio {
                out.push(p);
            }
        }
    }
    out
}

impl LekisCore {
    /// 浏览 / 搜索 Radio Browser，并把结果缓存到本地（返回带本机 ID 的电台）。
    pub async fn radio_browse(&self, query: RadioQuery) -> Result<RadioPage> {
        self.playback().radio_browse(query).await
    }

    /// 国家 / 语言 / 标签筛选选项（失败时 UI 可以用本地兜底列表）。
    pub async fn radio_filter_options(&self) -> Result<RadioFilterOptions> {
        self.playback().radio_filter_options().await
    }

    /// 收藏的电台，最近播放的排前面。
    pub async fn radio_favorites(&self, limit: u32) -> Result<Vec<RadioStation>> {
        self.playback().radio_favorites(limit).await
    }

    /// 最近播放过的电台。
    pub async fn radio_recent(&self, limit: u32) -> Result<Vec<RadioStation>> {
        self.playback().radio_recent(limit).await
    }

    /// 用户自定义的电台。
    pub async fn radio_custom(&self, limit: u32) -> Result<Vec<RadioStation>> {
        self.playback().radio_custom(limit).await
    }

    /// 添加自定义电台；`address` 可以是流地址，也可以是粘贴的 M3U / PLS 文本。
    ///
    /// 只接受 http/https。名称留空时用主机名。同一个流地址重复添加会更新名称和主页。
    pub async fn radio_add_custom(
        &self,
        name: String,
        address: String,
        homepage: Option<String>,
    ) -> Result<RadioStation> {
        self.playback()
            .radio_add_custom(name, address, homepage)
            .await
    }

    /// 删除自定义电台（浏览缓存不能通过这个入口删除）。
    pub async fn radio_delete_custom(&self, id: RadioStationId) -> Result<()> {
        self.playback().radio_delete_custom(id).await
    }

    /// 收藏 / 取消收藏电台。
    pub async fn radio_set_favorite(&self, id: RadioStationId, favorite: bool) -> Result<()> {
        self.playback().radio_set_favorite(id, favorite).await
    }

    /// 用一组电台替换播放队列并开始播放，返回队列长度。
    ///
    /// 电台映射成负数合成 `TrackId`，播放器把它当成时长未知的网络流：
    /// 不扫描、不 seek，进度条只显示已播放时间。
    pub async fn radio_play(&self, stations: Vec<RadioStationId>, start: u32) -> Result<u32> {
        self.playback().radio_play(stations, start).await
    }

    /// 读取 10 段均衡器设置（PLY-04）。缺省值是关闭、平直曲线。
    pub async fn equalizer(&self) -> Result<EqualizerSettings> {
        self.playback().equalizer().await
    }

    /// 保存并立即应用 10 段均衡器设置。
    ///
    /// 输入会先钳制到合法范围；正在播放的共享输出会话会在下一个解码块使用新参数。
    /// 比特完美独占输出不经过 DSP，因此不受影响（UI 会提示）。
    pub async fn set_equalizer(&self, settings: EqualizerSettings) -> Result<()> {
        self.playback().set_equalizer(settings).await
    }

    /// 读取全局参数均衡器（PEQ）设置。
    pub async fn parametric_eq(&self) -> Result<ParametricEqSettings> {
        self.playback().parametric_eq().await
    }

    /// 保存并立即应用全局参数均衡器（PEQ）设置。
    pub async fn set_parametric_eq(&self, settings: ParametricEqSettings) -> Result<()> {
        self.playback().set_parametric_eq(settings).await
    }

    /// 导入 AutoEQ `ParametricEQ.txt` 文本并保存、立即激活为当前 PEQ 配置。
    pub async fn import_autoeq_parametric_eq(
        &self,
        text: String,
        name: Option<String>,
    ) -> Result<ParametricEqSettings> {
        self.playback()
            .import_autoeq_parametric_eq(text, name)
            .await
    }

    /// 列出所有按输出设备 ID 绑定的独立 EQ 配置。
    pub async fn device_eq_profiles(&self) -> Result<Vec<DeviceEqProfile>> {
        self.playback().device_eq_profiles().await
    }

    /// 新增或更新某个输出设备的专属 EQ 配置。
    pub async fn set_device_eq_profile(&self, profile: DeviceEqProfile) -> Result<()> {
        self.playback().set_device_eq_profile(profile).await
    }

    /// 移除某个输出设备的专属 EQ 配置。
    pub async fn remove_device_eq_profile(&self, device_id: String) -> Result<()> {
        self.playback().remove_device_eq_profile(device_id).await
    }

    /// 按输出设备 ID 主动应用对应的专属 EQ 配置（无专属配置时恢复全局 EQ）。
    pub async fn apply_device_eq_profile(&self, device_id: Option<String>) -> Result<bool> {
        self.playback().apply_device_eq_profile(device_id).await
    }

    /// 设置变调半音数（`-12.0..=+12.0`）。
    pub fn set_pitch_semitones(&self, semitones: f32) -> Result<()> {
        self.playback().set_pitch_semitones(semitones)
    }

    /// 配置 BS2B 耳机立体声交叉馈送。
    pub fn set_crossfeed(&self, enabled: bool, cutoff_hz: f32, feed_db: f32) -> Result<()> {
        self.playback().set_crossfeed(enabled, cutoff_hz, feed_db)
    }

    /// 设置立体声声道平衡（`-1.0..=1.0`）。
    pub fn set_balance(&self, balance: f32) -> Result<()> {
        self.playback().set_balance(balance)
    }

    /// 获取当前实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式）。
    pub fn vocal_reduction(&self) -> f32 {
        self.playback().vocal_reduction()
    }

    /// 设置实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式；不持久化）。
    pub fn set_vocal_reduction(&self, amount: f32) -> Result<()> {
        self.playback().set_vocal_reduction(amount)
    }

    /// 读取当前实时音频信号路径遥测快照。
    pub fn signal_path(&self) -> SignalPathInfo {
        self.playback().signal_path()
    }

    /// 开关独占比特完美模式下的 DSD DoP（0x05/0xFA）直出。
    pub fn set_dop_enabled(&self, enabled: bool) -> Result<()> {
        self.playback().set_dop_enabled(enabled)
    }

    /// 读取实时无锁 FFT 对数频谱（64 段归一化能量，`0.0..=1.0`）。
    pub fn audio_spectrum(&self) -> AudioSpectrum {
        self.playback().audio_spectrum()
    }

    /// 用一组曲目替换队列，从 `start` 开始播放；空列表表示清空队列并停止播放。
    pub fn play_tracks(&self, tracks: Vec<TrackId>, start: u32) -> Result<()> {
        self.playback().play_tracks(tracks, start)
    }

    /// 跳转到当前播放顺序中的第 `index` 首（保留既有随机顺序与播放历史）。
    pub fn play_queue_index(&self, index: u32) -> Result<()> {
        self.playback().play_queue_index(index)
    }

    /// 原样恢复队列顺序与游标（当前曲目未变时保持不断流，用于队列 Undo）。
    pub fn restore_queue(&self, tracks: Vec<TrackId>, start: u32) -> Result<()> {
        self.playback().restore_queue(tracks, start)
    }

    /// 原子清空当前曲目之后的全部待播曲目。
    pub fn queue_clear_upcoming(&self) -> Result<()> {
        self.playback().queue_clear_upcoming()
    }

    /// 原子随机打乱当前曲目之后的待播曲目。
    pub fn queue_shuffle_upcoming(&self) -> Result<()> {
        self.playback().queue_shuffle_upcoming()
    }

    /// 按播放顺序下标集合原子移除多个队列条目。
    pub fn queue_remove_indices(&self, indices: Vec<u32>) -> Result<()> {
        self.playback().queue_remove_indices(indices)
    }

    /// 把一个浏览上下文（整个曲库、专辑、艺人、流派、歌单、收藏）整体放进队列，
    /// 从 UI 列表里的第 `start_index` 行开始播放。
    ///
    /// 队列在核心里按上下文完整生成，不依赖 UI 已经加载了哪些行。歌单里的占位条目会被跳过，
    /// `start_index` 指向占位时从它后面第一首可播放的开始。
    pub async fn play_context(&self, context: TrackContext, start_index: u32) -> Result<u32> {
        self.playback().play_context(context, start_index).await
    }

    /// 把一个浏览上下文里的全部可播放曲目追加到队尾，返回入队曲目数。
    pub async fn add_context_to_queue(&self, context: TrackContext) -> Result<u32> {
        self.playback().add_context_to_queue(context).await
    }

    /// 把一个浏览上下文里的全部可播放曲目插到当前曲目之后，返回入队曲目数。
    pub async fn play_context_next(&self, context: TrackContext) -> Result<u32> {
        self.playback().play_context_next(context).await
    }

    /// 追加到队尾（队列为空时直接开始播放）。
    pub fn add_to_queue(&self, tracks: Vec<TrackId>) -> Result<()> {
        self.playback().add_to_queue(tracks)
    }

    /// 插到当前曲目之后（"下一首播放"）。
    pub fn play_next(&self, tracks: Vec<TrackId>) -> Result<()> {
        self.playback().play_next(tracks)
    }

    /// 从队列删除播放顺序里的第 `index` 首。
    pub fn queue_remove(&self, index: u32) -> Result<()> {
        self.playback().queue_remove(index)
    }

    /// 在队列里移动一首（播放顺序下标）。
    pub fn queue_move(&self, from: u32, to: u32) -> Result<()> {
        self.playback().queue_move(from, to)
    }

    /// 队列的一页（按播放顺序；`PlaybackSnapshot.queue_index` 是这个顺序里的下标）。
    pub async fn queue_items(&self, offset: u32, limit: u32) -> Result<Vec<TrackRow>> {
        self.playback().queue_items(offset, limit).await
    }

    /// 播放 / 继续。
    pub fn play(&self) -> Result<()> {
        self.playback().play()
    }

    /// 暂停。
    pub fn pause(&self) -> Result<()> {
        self.playback().pause()
    }

    /// 下一首。
    pub fn next(&self) -> Result<()> {
        self.playback().next()
    }

    /// 上一首。
    pub fn previous(&self) -> Result<()> {
        self.playback().previous()
    }

    /// 跳转。
    pub fn seek(&self, position_ms: u64) -> Result<()> {
        self.playback().seek(position_ms)
    }

    /// 循环模式。
    pub fn set_repeat(&self, mode: RepeatMode) -> Result<()> {
        self.playback().set_repeat(mode)
    }

    /// 随机模式。
    pub fn set_shuffle(&self, mode: ShuffleMode) -> Result<()> {
        self.playback().set_shuffle(mode)
    }

    /// 是否已开启 Autoplay / 无限电台（`∞`）。
    pub fn autoplay_enabled(&self) -> bool {
        self.playback().autoplay_enabled()
    }

    /// 开关 Autoplay / 无限电台（`∞`）并持久化。
    pub async fn set_autoplay_enabled(&self, enabled: bool) -> Result<()> {
        self.playback().set_autoplay_enabled(enabled).await
    }

    /// 设置播放倍速（`0.5..=3.0`，WSOLA 变速不变调）。
    pub async fn set_playback_speed(&self, speed: f32) -> Result<()> {
        self.playback().set_playback_speed(speed).await
    }

    /// 开关跳过静音。
    pub async fn set_skip_silence(&self, enabled: bool) -> Result<()> {
        self.playback().set_skip_silence(enabled).await
    }

    /// 设置或清除 A-B 复读区间（毫秒）。
    pub fn set_ab_loop(&self, a_ms: Option<u64>, b_ms: Option<u64>) -> Result<()> {
        self.playback().set_ab_loop(a_ms, b_ms)
    }

    /// 音量（0..=1）。
    pub fn set_volume(&self, volume: f32) -> Result<()> {
        self.playback().set_volume(volume)
    }

    /// 系统音频焦点"闪避"：`true` 时临时压到 30%，`false` 恢复。
    /// 不改用户音量（快照、遥控端、保存的会话都不受影响）。
    pub fn set_ducked(&self, ducked: bool) -> Result<()> {
        self.playback().set_ducked(ducked)
    }

    /// 切输出设备（PLY-05/PLY-12）。`None` 表示跟随系统默认。
    pub fn set_output_device(&self, device_id: Option<String>) -> Result<()> {
        self.playback().set_output_device(device_id)
    }

    /// 切输出模式：共享 / 独占（PLY-05）。
    pub fn set_output_mode(&self, mode: OutputMode) -> Result<()> {
        self.playback().set_output_mode(mode)
    }

    /// 列出本机可用的输出设备（PLY-12 热插拔时重新拉一次）。
    pub fn list_output_devices(&self) -> Result<Vec<OutputDevice>> {
        self.playback().list_output_devices()
    }

    /// 当前播放状态（UI 首次显示时用；之后靠事件更新）。
    pub fn playback_snapshot(&self) -> PlaybackSnapshot {
        self.playback().playback_snapshot()
    }

    /// 读取实时立体声输出电平（归一化 RMS，`0.0..=1.0`）。
    pub fn audio_levels(&self) -> AudioLevels {
        self.playback().audio_levels()
    }

    /// 触发一次过程式合成的随身听机械按键音效（独占模式下自动跳过）。
    pub fn play_mech_sound(&self, kind: MechSoundKind) {
        self.playback().play_mech_sound(kind);
    }

    /// 保存当前播放会话：队列、游标、进度、随机 / 循环模式和音量。
    ///
    /// 队列为空时清除旧记录。这是给 App 在暂停、跳转、队列变化和退到后台时调用的；
    /// 播放中由 App 节流调用，不要每个进度 tick 都写库。
    pub async fn save_playback_state(&self) -> Result<()> {
        self.playback().save_playback_state().await
    }

    /// 上次保存的播放会话（不恢复、不自动播放）。
    pub async fn playback_state(&self) -> Result<Option<PlaybackStateRow>> {
        self.playback().playback_state().await
    }

    /// 清除保存的播放会话。
    pub async fn clear_playback_state(&self) -> Result<()> {
        self.playback().clear_playback_state().await
    }

    /// 恢复上次的播放会话：队列、游标、进度、模式和音量，**暂停**在保存的位置。
    ///
    /// 返回是否恢复出了队列。曲目已被删除时由资料库过滤并修正游标；
    /// 队列全部失效时返回 `false`，不会自动开始播放。
    pub async fn restore_playback_state(&self) -> Result<bool> {
        self.playback().restore_playback_state().await
    }

    /// 记一次播放（DIS-06；scrobble 判定也用这条记录）。
    ///
    /// 电台只更新最近播放时间，不写曲目播放统计，也不产生 scrobble。
    pub async fn record_play(&self, id: TrackId, ms_played: u64) -> Result<()> {
        self.playback().record_play(id, ms_played).await
    }

    /// 从播放历史中移除单首曲目，不影响收藏与评分。
    pub async fn remove_play_history_track(&self, id: TrackId) -> Result<()> {
        self.playback().remove_play_history_track(id).await
    }

    /// 清空全部播放历史，不影响收藏、评分与歌单。
    pub async fn clear_play_history(&self) -> Result<()> {
        self.playback().clear_play_history().await
    }

    /// 当前上报设置（不含明文凭据）。
    pub fn scrobble_settings(&self) -> ScrobbleSettings {
        self.playback().scrobble_settings()
    }

    /// 已保存的上报设置：`None` 字段保留原凭据，`Some("")` 删除，`Some(v)` 覆盖。
    pub async fn set_scrobble_settings(
        &self,
        input: ScrobbleSettingsInput,
    ) -> Result<ScrobbleSettings> {
        self.playback().set_scrobble_settings(input).await
    }

    /// 上报状态：是否配置完整、队列条数、最近错误 / 成功时间。
    pub fn scrobble_status(&self) -> ScrobbleStatus {
        self.playback().scrobble_status()
    }

    /// 测试连接（只读接口，不会产生 scrobble / now-playing）。
    pub async fn test_scrobble(&self) -> Result<()> {
        self.playback().test_scrobble().await
    }

    /// 桌面端直接拖入本地音频文件或文件夹立即播放（不强制入库），返回成功加入队列的曲目数。
    pub async fn play_local_files(&self, paths: Vec<String>) -> Result<u32> {
        self.playback().play_local_files(paths).await
    }

    /// 直接流式播放文件系统音源中指定的相对路径列表（无需先扫描入库），返回加入队列的曲目数。
    pub async fn play_source_files(
        &self,
        source_id: SourceId,
        paths: Vec<String>,
        start_index: u32,
    ) -> Result<u32> {
        self.playback()
            .play_source_files(source_id, paths, start_index)
            .await
    }

    /// 直接试听曲目在指定音源与路径下的具体文件副本，绕过自动选源与缓存。
    pub async fn play_track_copy(
        &self,
        track_id: TrackId,
        source_id: Option<SourceId>,
        path: String,
    ) -> Result<()> {
        self.playback()
            .play_track_copy(track_id, source_id, path)
            .await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};

    fn test_dir(name: &str) -> std::path::PathBuf {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-playback-svc-{name}-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    #[test]
    fn queue_from_rows_skips_placeholders_and_clamps_start() {
        assert_eq!(queue_from_rows(vec![], 0), None);
        assert_eq!(queue_from_rows(vec![None, None], 0), None);

        let rows = vec![Some(TrackId(1)), None, Some(TrackId(2)), Some(TrackId(3))];
        assert_eq!(
            queue_from_rows(rows.clone(), 0),
            Some((vec![TrackId(1), TrackId(2), TrackId(3)], 0))
        );
        // Pointing at placeholder row 1 lands on the following playable track (index 1).
        assert_eq!(
            queue_from_rows(rows.clone(), 1),
            Some((vec![TrackId(1), TrackId(2), TrackId(3)], 1))
        );
        // Out-of-bounds start clamps to last track.
        assert_eq!(
            queue_from_rows(rows, 99),
            Some((vec![TrackId(1), TrackId(2), TrackId(3)], 2))
        );
    }

    #[tokio::test]
    async fn peq_autoeq_device_profiles_and_dsp_controls_work_end_to_end() -> Result<()> {
        let dir = test_dir("dsp");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

        // 10-band GEQ sanitization + persistence.
        core.set_equalizer(EqualizerSettings {
            enabled: true,
            preamp_db: 50.0,
            bands_db: vec![-99.0, 99.0],
            preset: Some("  ".into()),
        })
        .await?;
        let geq = core.equalizer().await?;
        assert!(geq.enabled);
        assert_eq!(geq.preamp_db, 12.0);
        assert_eq!(geq.bands_db.len(), 10);
        assert_eq!(geq.bands_db[0], -12.0);
        assert_eq!(geq.bands_db[1], 12.0);
        assert_eq!(geq.preset, None);

        // AutoEQ ParametricEQ.txt import & invalid input rejection.
        let autoeq = "Preamp: -5.2 dB\nFilter 1: ON PK Fc 1000 Hz Gain 3.0 dB Q 1.41\nFilter 2: ON LSC Fc 105 Hz Gain 4.0 dB Q 0.71";
        let peq = core
            .import_autoeq_parametric_eq(autoeq.into(), Some("HD 600".into()))
            .await?;
        assert!(peq.enabled);
        assert_eq!(peq.filters.len(), 2);
        assert_eq!(peq.name.as_deref(), Some("HD 600"));
        assert_eq!(core.parametric_eq().await?, peq);

        assert!(core
            .import_autoeq_parametric_eq("not valid autoeq".into(), None)
            .await
            .is_err());

        // Per-device EQ profiles validation, save, apply (hit/miss), and remove.
        let bad_profile = DeviceEqProfile {
            device_id: "   ".into(),
            device_name: "Empty".into(),
            graphic: geq.clone(),
            parametric: peq.clone(),
        };
        assert_eq!(
            core.set_device_eq_profile(bad_profile)
                .await
                .unwrap_err()
                .code,
            ErrorCode::InvalidArgument
        );

        let dac_profile = DeviceEqProfile {
            device_id: "dac:usb-1".into(),
            device_name: "USB DAC".into(),
            graphic: geq,
            parametric: peq,
        };
        core.set_device_eq_profile(dac_profile.clone()).await?;
        assert_eq!(core.device_eq_profiles().await?.len(), 1);
        assert!(
            core.apply_device_eq_profile(Some("dac:usb-1".into()))
                .await?
        );
        assert!(!core.apply_device_eq_profile(Some("unknown".into())).await?);
        core.remove_device_eq_profile("dac:usb-1".into()).await?;
        assert!(core.device_eq_profiles().await?.is_empty());

        // Audiophile DSP controls + 64-band FFT spectrum snapshot.
        core.set_pitch_semitones(2.5)?;
        core.set_crossfeed(true, 700.0, 4.5)?;
        core.set_balance(-0.25)?;
        core.set_dop_enabled(true)?;
        core.set_ab_loop(Some(1_000), Some(5_000))?;
        core.set_playback_speed(1.5).await?;
        core.set_skip_silence(true).await?;
        assert_eq!(
            core.get_setting(crate::settings::PLAYBACK_SPEED.into())
                .await?
                .as_deref(),
            Some("1.50")
        );

        let spectrum = core.audio_spectrum();
        assert_eq!(spectrum.bands.len(), lekis_playback::SPECTRUM_BANDS);
        assert!(spectrum.sample_rate > 0);

        // Validation guards.
        assert_eq!(
            core.radio_play(vec![], 0).await.unwrap_err().code,
            ErrorCode::InvalidArgument
        );
        assert_eq!(
            core.play_local_files(vec![]).await.unwrap_err().code,
            ErrorCode::InvalidArgument
        );

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// Issue #22：`add_context_to_queue` 与 `play_context_next` 解析 `FolderSubtree` 并按预期顺序入队。
    #[tokio::test]
    async fn context_queue_append_and_play_next_work_for_folder_subtrees() -> Result<()> {
        use lekis_library::{ScannedFile, ScannedTags};

        let dir = test_dir("ctx-queue");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let src = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let mk = |path: &str, title: &str| ScannedFile {
            source_id: src,
            path: path.into(),
            size: 1_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: title.into(),
                artists: vec!["Artist".into()],
                album: Some("Alb".into()),
                ..Default::default()
            },
        };
        core.services
            .library
            .upsert_scanned(vec![
                mk("Seed/01.flac", "Seed"),
                mk("Parent/Sub1/01.flac", "Sub1"),
                mk("Parent/Sub2/01.flac", "Sub2"),
                mk("Next/A/01.flac", "NextA"),
                mk("Next/B/01.flac", "NextB"),
            ])
            .await?;

        // Empty subtree returns 0 and leaves queue untouched.
        let empty = core
            .add_context_to_queue(TrackContext::FolderSubtree {
                source_id: src,
                path: "DoesNotExist".into(),
            })
            .await?;
        assert_eq!(empty, 0);

        // Start with Seed in the queue.
        let started = core
            .play_context(
                TrackContext::FolderSubtree {
                    source_id: src,
                    path: "Seed".into(),
                },
                0,
            )
            .await?;
        assert_eq!(started, 1);

        // Append Parent subtree (nested Sub1 + Sub2) to tail.
        let appended = core
            .add_context_to_queue(TrackContext::FolderSubtree {
                source_id: src,
                path: "Parent".into(),
            })
            .await?;
        assert_eq!(appended, 2);

        // Insert Next subtree right after current (index 0).
        let inserted = core
            .play_context_next(TrackContext::FolderSubtree {
                source_id: src,
                path: "Next".into(),
            })
            .await?;
        assert_eq!(inserted, 2);

        // Wait briefly for engine to process queued commands.
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while core.playback_snapshot().queue.len() < 5 && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        let items = core.queue_items(0, 20).await?;
        let titles: Vec<&str> = items.iter().map(|r| r.title.as_str()).collect();
        assert_eq!(titles, ["Seed", "NextA", "NextB", "Sub1", "Sub2"]);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// Issue #25：WebDAV 嵌套子文件夹超过 30 首与 500 首分页上限时，
    /// `play_context`、`play_context_next` 与 `add_context_to_queue` 必须把全部曲目入队。
    #[tokio::test]
    async fn play_context_folder_subtree_queues_all_tracks_past_30_and_500() -> Result<()> {
        use lekis_library::{ScannedFile, ScannedTags};

        let dir = test_dir("ctx-queue-550");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let src = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "WebDAV".into(),
                addresses: vec!["https://example.invalid/dav".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let total = 550usize;
        let files: Vec<ScannedFile> = (0..total)
            .map(|i| ScannedFile {
                source_id: src,
                path: format!(
                    "Root/Sub{:02}/Child{:02}/{:03}.flac",
                    i / 50,
                    (i / 10) % 5,
                    i
                ),
                size: 1_000,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: format!("T{i:03}"),
                    artists: vec!["Artist".into()],
                    album: Some("Alb".into()),
                    ..Default::default()
                },
            })
            .collect();
        core.services.library.upsert_scanned(files).await?;

        let ctx = TrackContext::FolderSubtree {
            source_id: src,
            path: "Root".into(),
        };
        let started = core.play_context(ctx.clone(), 0).await?;
        assert_eq!(started, total as u32);

        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while core.playback_snapshot().queue.len() < total && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert_eq!(core.playback_snapshot().queue.len(), total);

        let appended = core.add_context_to_queue(ctx.clone()).await?;
        assert_eq!(appended, total as u32);
        let inserted = core.play_context_next(ctx).await?;
        assert_eq!(inserted, total as u32);

        let expected = total * 3;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while core.playback_snapshot().queue.len() < expected
            && std::time::Instant::now() < deadline
        {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert_eq!(core.playback_snapshot().queue.len(), expected);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// Bug #2：重启恢复设置时保留非 1.0 倍速（不被紧随其后的 `skip_silence` 覆盖回 1.0），
    /// 并恢复 PEQ、Crossfeed、Balance、DoP、Pitch 与 Autoplay。
    #[tokio::test]
    async fn startup_restore_preserves_speed_with_skip_silence_and_restores_all_dsp_settings(
    ) -> Result<()> {
        let dir = test_dir("startup-restore");
        {
            let core1 = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
            core1.set_playback_speed(1.75).await?;
            core1.set_skip_silence(false).await?;
            core1
                .import_autoeq_parametric_eq(
                    "Preamp: -3.5 dB\nFilter 1: ON PK Fc 1000 Hz Gain 2.5 dB Q 1.41".into(),
                    Some("Studio".into()),
                )
                .await?;
            core1
                .set_setting(settings::CROSSFEED_ENABLED.into(), "true".into())
                .await?;
            core1
                .set_setting(settings::CROSSFEED_PRESET.into(), "jmeier".into())
                .await?;
            core1
                .set_setting(settings::BALANCE.into(), "-0.35".into())
                .await?;
            core1
                .set_setting(settings::DOP_ENABLED.into(), "true".into())
                .await?;
            core1
                .set_setting(settings::PITCH_SEMITONES.into(), "3.5".into())
                .await?;
            core1.set_autoplay_enabled(true).await?;
        }

        // Cold restart against the exact same data_dir.
        let core2 = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
        while std::time::Instant::now() < deadline {
            let snap = core2.playback_snapshot();
            let fx = core2.services.engine.dsp_fx();
            if (snap.playback_speed - 1.75).abs() < 1e-3
                && core2.autoplay_enabled()
                && fx.dop_enabled()
                && fx.crossfeed_enabled()
                && core2.services.eq.peq_settings().enabled
            {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(15)).await;
        }

        let snap = core2.playback_snapshot();
        assert!(
            (snap.playback_speed - 1.75).abs() < 1e-3,
            "expected restored speed 1.75, got {}",
            snap.playback_speed
        );
        assert!(!snap.skip_silence);

        let peq = core2.services.eq.peq_settings();
        assert!(peq.enabled, "PEQ must be restored on startup");
        assert!((peq.preamp_db - (-3.5)).abs() < 1e-3);
        assert_eq!(peq.filters.len(), 1);

        let fx = core2.services.engine.dsp_fx();
        assert!(fx.crossfeed_enabled(), "Crossfeed must be restored");
        assert!((fx.crossfeed_cutoff_hz() - 650.0).abs() < 1e-3);
        assert!((fx.crossfeed_feed_db() - 9.5).abs() < 1e-3);
        assert!((fx.balance() - (-0.35)).abs() < 1e-3);
        assert!(fx.dop_enabled(), "DoP must be restored");
        assert!((core2.services.engine.pitch_semitones() - 3.5).abs() < 1e-3);
        assert!(core2.autoplay_enabled(), "Autoplay must be restored");

        // Also test speed + skip_silence=true together.
        core2.set_playback_speed(1.5).await?;
        core2.set_skip_silence(true).await?;
        let deadline2 = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while std::time::Instant::now() < deadline2 {
            let s = core2.playback_snapshot();
            if (s.playback_speed - 1.5).abs() < 1e-3 && s.skip_silence {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        let s = core2.playback_snapshot();
        assert!((s.playback_speed - 1.5).abs() < 1e-3);
        assert!(s.skip_silence);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// Bug #8：System Default（`None` / `""`）与 `"__system_default__"` 键规范化后，
    /// 系统默认输出的专属 EQ 配置能够立即生效、自动加载并在删除后回退全局 EQ。
    #[tokio::test]
    async fn system_default_device_eq_profile_applies_and_reverts_cleanly() -> Result<()> {
        let dir = test_dir("sys-default-eq");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

        // Global EQ: disabled, preamp 0.0.
        core.set_equalizer(EqualizerSettings {
            enabled: false,
            preamp_db: 0.0,
            bands_db: vec![0.0; 10],
            preset: None,
        })
        .await?;
        assert!(!core.services.eq.settings().enabled);

        // Save a per-device profile keyed under "__system_default__" while current device is None.
        let sys_geq = EqualizerSettings {
            enabled: true,
            preamp_db: -2.0,
            bands_db: vec![3.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0],
            preset: None,
        };
        let sys_profile = DeviceEqProfile {
            device_id: equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID.into(),
            device_name: "System Default".into(),
            graphic: sys_geq,
            parametric: ParametricEqSettings::default(),
        };
        core.set_device_eq_profile(sys_profile).await?;

        // Because current output_device is None (System Default), it must have applied immediately.
        let active = core.services.eq.settings();
        assert!(
            active.enabled,
            "System Default profile should apply immediately"
        );
        assert!((active.preamp_db - (-2.0)).abs() < 1e-3);

        // Applying with None, empty string, or "__system_default__" all hit the profile.
        assert!(core.apply_device_eq_profile(None).await?);
        assert!(core.apply_device_eq_profile(Some("  ".into())).await?);
        assert!(
            core.apply_device_eq_profile(Some(equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID.into()))
                .await?
        );

        // Switching to an unknown device misses and restores global (disabled) EQ.
        assert!(
            !core
                .apply_device_eq_profile(Some("bt:headphones".into()))
                .await?
        );
        assert!(!core.services.eq.settings().enabled);

        // Switching back to System Default (None) hits and re-applies the profile.
        assert!(core.apply_device_eq_profile(None).await?);
        assert!(core.services.eq.settings().enabled);

        // Removing "__system_default__" while current device is None reverts to global EQ.
        core.remove_device_eq_profile(equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID.into())
            .await?;
        assert!(!core.services.eq.settings().enabled);
        assert!(!core.apply_device_eq_profile(None).await?);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// Autoplay：开关持久化与队尾自动追加推荐曲目端到端验证。
    #[tokio::test]
    async fn autoplay_setting_persists_and_appends_candidates_near_queue_end() -> Result<()> {
        use lekis_library::{ScannedFile, ScannedTags};

        let dir = test_dir("autoplay-e2e");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        assert!(!core.autoplay_enabled());

        let src = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "RadioLib".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let mut files = Vec::new();
        for i in 0..15 {
            files.push(ScannedFile {
                source_id: src,
                path: format!("Rock/Track{i:02}.flac"),
                size: 1_000,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: format!("Track {i:02}"),
                    artists: vec![format!("Band {}", i % 5)],
                    album: Some(format!("Album {i}")),
                    genres: vec!["Rock".into()],
                    year: Some(2000 + (i % 5)),
                    ..Default::default()
                },
            });
        }
        core.services.library.upsert_scanned(files).await?;
        let first_id = core
            .services
            .library
            .folder_subtree_track_ids(src, "Rock", 0, 1)
            .await?[0];

        core.set_autoplay_enabled(true).await?;
        assert!(core.autoplay_enabled());
        assert_eq!(
            core.get_setting(settings::AUTOPLAY_ENABLED.into())
                .await?
                .as_deref(),
            Some("true")
        );

        // Starting a 1-track queue puts remaining == 0 (<= 1), triggering autoplay to append up to 10 tracks.
        core.play_tracks(vec![first_id], 0)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
        while core.playback_snapshot().queue.len() <= 1 && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        let q = core.playback_snapshot().queue;
        assert!(
            q.len() > 1 && q.len() <= 11,
            "expected autoplay to append 1..=10 tracks, got queue len {}",
            q.len()
        );
        assert_eq!(q[0], first_id);

        core.set_autoplay_enabled(false).await?;
        assert!(!core.autoplay_enabled());

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    /// 验证实时人声消减（`vocal_reduction` / `set_vocal_reduction`）与信号路径遥测（`signal_path`）
    /// 在 `lekis-core` 中的端到端透传、钳制与不持久化语义。
    #[tokio::test]
    async fn vocal_reduction_and_signal_path_roundtrip_without_persisting() -> Result<()> {
        let dir = test_dir("vocal-signal-path");
        {
            let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
            assert_eq!(core.vocal_reduction(), 0.0);

            // Clamps values above 1.0 and below 0.0, and maps NaN to 0.0.
            core.set_vocal_reduction(1.5)?;
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
            while (core.vocal_reduction() - 1.0).abs() > 1e-6
                && std::time::Instant::now() < deadline
            {
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
            assert!((core.vocal_reduction() - 1.0).abs() < 1e-6);

            core.set_vocal_reduction(0.65)?;
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
            while (core.vocal_reduction() - 0.65).abs() > 1e-6
                && std::time::Instant::now() < deadline
            {
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
            assert!((core.vocal_reduction() - 0.65).abs() < 1e-6);

            let path = core.signal_path();
            assert_eq!(path.output_mode, "shared");
            assert!(!path.is_bit_perfect);
            assert!((path.vocal_reduction - 0.65).abs() < 1e-6);

            core.set_vocal_reduction(f32::NAN)?;
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
            while core.vocal_reduction().abs() > 1e-6 && std::time::Instant::now() < deadline {
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
            assert_eq!(core.vocal_reduction(), 0.0);

            // Set non-zero right before dropping to confirm it does NOT persist across restarts.
            core.set_vocal_reduction(0.8)?;
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
            while (core.vocal_reduction() - 0.8).abs() > 1e-6
                && std::time::Instant::now() < deadline
            {
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
        }

        let core_restarted =
            LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        assert_eq!(
            core_restarted.vocal_reduction(),
            0.0,
            "vocal reduction must reset to 0.0 on restart"
        );
        assert_eq!(core_restarted.signal_path().vocal_reduction, 0.0);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn remove_and_clear_play_history_update_recent_and_emit_user_state_event() -> Result<()> {
        let dir = test_dir("play-history-hygiene");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

        let source = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "local".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        core.services
            .library
            .upsert_scanned(vec![
                lekis_library::ScannedFile {
                    source_id: source,
                    path: "a.flac".into(),
                    size: 100,
                    mtime_ms: 1,
                    tags: lekis_library::ScannedTags {
                        title: "Alpha".into(),
                        artists: vec!["Artist".into()],
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                },
                lekis_library::ScannedFile {
                    source_id: source,
                    path: "b.flac".into(),
                    size: 100,
                    mtime_ms: 2,
                    tags: lekis_library::ScannedTags {
                        title: "Beta".into(),
                        artists: vec!["Artist".into()],
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                },
            ])
            .await?;

        let tracks = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(tracks.len(), 2);
        let a = tracks[0].id;
        let b = tracks[1].id;

        core.set_loved(a, true).await?;
        core.record_play(a, 60_000).await?;
        core.record_play(b, 60_000).await?;
        assert_eq!(core.recently_played(10).await?.len(), 2);

        let seen = Arc::new(std::sync::Mutex::new(Vec::<CoreEvent>::new()));
        struct Collector(Arc<std::sync::Mutex<Vec<CoreEvent>>>);
        impl crate::EventListener for Collector {
            fn on_event(&self, event: CoreEvent) {
                if let Ok(mut g) = self.0.lock() {
                    g.push(event);
                }
            }
        }
        core.services.events.add(Arc::new(Collector(seen.clone())));

        core.remove_play_history_track(a).await?;
        let after_remove = core.recently_played(10).await?;
        assert_eq!(after_remove.len(), 1);
        assert_eq!(after_remove[0].id, b);
        assert_eq!(core.loved_tracks(0, 10).await?.len(), 1);

        core.clear_play_history().await?;
        assert!(core.recently_played(10).await?.is_empty());
        assert_eq!(core.loved_tracks(0, 10).await?.len(), 1);

        let user_state_events = seen
            .lock()
            .unwrap()
            .iter()
            .filter(|e| {
                matches!(
                    e,
                    CoreEvent::LibraryChanged {
                        scope: LibraryScope::UserState
                    }
                )
            })
            .count();
        assert!(user_state_events >= 2);

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn auto_skip_unplayable_emits_track_skipped_event_with_title_and_honors_setting(
    ) -> Result<()> {
        let dir = test_dir("auto-skip-core");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

        let source = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "local".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        // Both files are missing on disk, so Track 1 fails and auto-skips to Track 2, emitting TrackSkipped with Track 1's title.
        core.services
            .library
            .upsert_scanned(vec![
                lekis_library::ScannedFile {
                    source_id: source,
                    path: "missing_1.flac".into(),
                    size: 100,
                    mtime_ms: 1,
                    tags: lekis_library::ScannedTags {
                        title: "Missing First Track".into(),
                        artists: vec!["Artist".into()],
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                },
                lekis_library::ScannedFile {
                    source_id: source,
                    path: "missing_2.flac".into(),
                    size: 100,
                    mtime_ms: 2,
                    tags: lekis_library::ScannedTags {
                        title: "Missing Second Track".into(),
                        artists: vec!["Artist".into()],
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                },
            ])
            .await?;

        let tracks = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(tracks.len(), 2);
        let first_id = tracks[0].id;
        let second_id = tracks[1].id;

        let seen = Arc::new(std::sync::Mutex::new(Vec::<CoreEvent>::new()));
        struct Collector(Arc<std::sync::Mutex<Vec<CoreEvent>>>);
        impl crate::EventListener for Collector {
            fn on_event(&self, event: CoreEvent) {
                if let Ok(mut g) = self.0.lock() {
                    g.push(event);
                }
            }
        }
        core.services.events.add(Arc::new(Collector(seen.clone())));

        core.play_tracks(vec![first_id, second_id], 0)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
        while std::time::Instant::now() < deadline {
            let has_skip = seen.lock().unwrap().iter().any(|e| {
                matches!(
                    e,
                    CoreEvent::TrackSkipped { track_id, title, .. }
                        if *track_id == first_id && title == "Missing First Track"
                )
            });
            if has_skip {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        assert!(
            seen.lock().unwrap().iter().any(|e| {
                matches!(
                    e,
                    CoreEvent::TrackSkipped { track_id, title, reason }
                        if *track_id == first_id
                            && title == "Missing First Track"
                            && !reason.is_empty()
                )
            }),
            "expected TrackSkipped event with track title and non-empty reason"
        );

        // Disabling `playback.auto_skip_unplayable` prevents emitting TrackSkipped.
        core.set_setting(crate::settings::AUTO_SKIP_UNPLAYABLE.into(), "false".into())
            .await?;
        seen.lock().unwrap().clear();
        core.play_tracks(vec![first_id, second_id], 0)?;
        tokio::time::sleep(std::time::Duration::from_millis(200)).await;
        assert!(
            !seen
                .lock()
                .unwrap()
                .iter()
                .any(|e| matches!(e, CoreEvent::TrackSkipped { .. })),
            "auto-skip disabled should not emit TrackSkipped"
        );

        drop(core);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
