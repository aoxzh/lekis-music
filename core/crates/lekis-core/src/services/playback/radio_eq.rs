//! 网络电台与 10 段 / 参数均衡器、设备 EQ 配置管理。

use super::PlaybackService;
use crate::{
    equalizer,
    equalizer::{DeviceEqProfile, EqualizerSettings, ParametricEqSettings},
    radio,
    radio::{RadioFilterOptions, RadioPage, RadioQuery},
    runtime::Services,
    settings,
};
use lekis_playback::EngineCommand;
use lekis_types::*;

impl PlaybackService {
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
}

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
