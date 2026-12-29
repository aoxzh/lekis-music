//! 播放控制、队列、会话恢复、输出设备、均衡器、电台与听歌上报桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

// ---- 网络电台（SRC-11）----

/// 浏览 / 搜索 Radio Browser。`country_code` 用 ISO 3166-1（`CN`），
/// `language` / `tag` 用 Radio Browser 的原始值。结果会缓存到本地，返回带本机 ID。
#[allow(clippy::too_many_arguments)]
pub async fn radio_browse(
    search: String,
    country_code: Option<String>,
    language: Option<String>,
    tag: Option<String>,
    sort: RadioSortDto,
    offset: u32,
    limit: u32,
) -> Result<RadioPageDto, CoreError> {
    let page = core()
        .radio_browse(lekis_core::RadioQuery {
            search,
            country_code,
            language,
            tag,
            sort: sort.into(),
            offset,
            limit: limit.clamp(1, lekis_core::RADIO_PAGE_MAX),
        })
        .await?;
    Ok(RadioPageDto {
        stations: page.stations.into_iter().map(Into::into).collect(),
        has_more: page.has_more,
    })
}

/// 国家 / 语言 / 标签筛选选项。
pub async fn radio_filter_options() -> Result<RadioFilterOptionsDto, CoreError> {
    Ok(core().playback().radio_filter_options().await?.into())
}

/// 收藏的电台。
pub async fn radio_favorites(limit: u32) -> Result<Vec<RadioStationDto>, CoreError> {
    Ok(core()
        .radio_favorites(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 最近播放过的电台。
pub async fn radio_recent(limit: u32) -> Result<Vec<RadioStationDto>, CoreError> {
    Ok(core()
        .radio_recent(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 用户自定义的电台。
pub async fn radio_custom(limit: u32) -> Result<Vec<RadioStationDto>, CoreError> {
    Ok(core()
        .radio_custom(limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 添加自定义电台。`address` 可以是流地址，也可以是粘贴的 M3U / PLS 文本。
pub async fn radio_add_custom(
    name: String,
    address: String,
    homepage: Option<String>,
) -> Result<RadioStationDto, CoreError> {
    Ok(core()
        .radio_add_custom(name, address, homepage)
        .await?
        .into())
}

/// 删除自定义电台。
pub async fn radio_delete_custom(station_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .radio_delete_custom(lekis_types::RadioStationId(station_id))
        .await?)
}

/// 收藏 / 取消收藏电台。
pub async fn radio_set_favorite(station_id: i64, favorite: bool) -> Result<(), CoreError> {
    Ok(core()
        .radio_set_favorite(lekis_types::RadioStationId(station_id), favorite)
        .await?)
}

/// 用一组电台替换播放队列并从 `start` 开始播放。
pub async fn radio_play(station_ids: Vec<i64>, start: u32) -> Result<u32, CoreError> {
    Ok(core()
        .radio_play(
            station_ids
                .into_iter()
                .map(lekis_types::RadioStationId)
                .collect(),
            start,
        )
        .await?)
}

// ---- 均衡器（PLY-04） ----

/// 读取 10 段均衡器设置；缺省为关闭、平直曲线。
pub async fn equalizer() -> Result<EqualizerDto, CoreError> {
    Ok(core().playback().equalizer().await?.into())
}

/// 保存并立即应用均衡器设置。输入会被钳制到合法范围。
pub async fn set_equalizer(settings: EqualizerDto) -> Result<(), CoreError> {
    Ok(core().playback().set_equalizer(settings.into()).await?)
}

/// 内置的 AutoEQ 风格预设（近似曲线，不是官方测量数据）。
#[frb(sync)]
pub fn equalizer_presets() -> Vec<EqualizerPresetDto> {
    lekis_core::equalizer::presets()
        .iter()
        .map(EqualizerPresetDto::from)
        .collect()
}

/// 读取全局参数均衡器（PEQ）设置（PLY-04）。
pub async fn parametric_eq() -> Result<ParametricEqDto, CoreError> {
    Ok(core().playback().parametric_eq().await?.into())
}

/// 保存并立即应用全局参数均衡器（PEQ）设置。
pub async fn set_parametric_eq(settings: ParametricEqDto) -> Result<(), CoreError> {
    Ok(core().playback().set_parametric_eq(settings.into()).await?)
}

/// 导入 AutoEQ `ParametricEQ.txt` 文本并保存、立即激活为当前参数均衡器配置。
pub async fn import_autoeq_parametric_eq(
    text: String,
    name: Option<String>,
) -> Result<ParametricEqDto, CoreError> {
    Ok(core()
        .playback()
        .import_autoeq_parametric_eq(text, name)
        .await?
        .into())
}

/// 列出所有按输出设备 ID 绑定的独立 EQ 配置（PLY-04）。
pub async fn device_eq_profiles() -> Result<Vec<DeviceEqProfileDto>, CoreError> {
    Ok(core()
        .playback()
        .device_eq_profiles()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 新增或更新某个输出设备的专属 EQ 配置（若当前正使用该设备则立即生效）。
pub async fn set_device_eq_profile(profile: DeviceEqProfileDto) -> Result<(), CoreError> {
    Ok(core()
        .playback()
        .set_device_eq_profile(profile.into())
        .await?)
}

/// 移除某个输出设备的专属 EQ 配置（若当前正使用该设备则恢复全局 EQ）。
pub async fn remove_device_eq_profile(device_id: String) -> Result<(), CoreError> {
    Ok(core()
        .playback()
        .remove_device_eq_profile(device_id)
        .await?)
}

/// 按目标设备 ID 主动应用对应的专属 EQ 配置；返回是否命中了设备专属配置。
pub async fn apply_device_eq_profile(device_id: Option<String>) -> Result<bool, CoreError> {
    Ok(core().playback().apply_device_eq_profile(device_id).await?)
}

// ---- 播放（非阻塞）----

#[frb(sync)]
pub fn play_tracks(track_ids: Vec<i64>, start: u32) -> Result<(), CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().playback().play_tracks(ids, start)?)
}

/// 在保留既有播放顺序（含随机顺序与播放历史）的前提下直接跳转到队列中的第 `index` 首。
#[frb(sync)]
pub fn play_queue_index(index: u32) -> Result<(), CoreError> {
    Ok(core().playback().play_queue_index(index)?)
}

/// 原样恢复队列顺序与游标（用于队列 Undo）：不重新洗牌，当前曲目未变时保持不断流。
#[frb(sync)]
pub fn restore_queue(track_ids: Vec<i64>, start: u32) -> Result<(), CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().playback().restore_queue(ids, start)?)
}

/// 原子清空当前曲目之后的全部待播曲目。
#[frb(sync)]
pub fn queue_clear_upcoming() -> Result<(), CoreError> {
    Ok(core().playback().queue_clear_upcoming()?)
}

/// 原子随机打乱当前曲目之后的待播曲目。
#[frb(sync)]
pub fn queue_shuffle_upcoming() -> Result<(), CoreError> {
    Ok(core().playback().queue_shuffle_upcoming()?)
}

/// 按播放顺序下标集合原子批量移除多个队列条目。
#[frb(sync)]
pub fn queue_remove_indices(indices: Vec<u32>) -> Result<(), CoreError> {
    Ok(core().playback().queue_remove_indices(indices)?)
}

/// 把整个浏览上下文放进队列，从列表第 `start_index` 行开始播放。返回队列长度。
pub async fn play_context(context: PlayContextDto, start_index: u32) -> Result<u32, CoreError> {
    Ok(core()
        .playback()
        .play_context(context.into(), start_index)
        .await?)
}

/// 把整个浏览上下文里的全部可播放曲目追加到队列末尾，返回入队曲目数。
pub async fn add_context_to_queue(context: PlayContextDto) -> Result<u32, CoreError> {
    Ok(core()
        .playback()
        .add_context_to_queue(context.into())
        .await?)
}

/// 把整个浏览上下文里的全部可播放曲目插到当前曲目之后（"下一首播放"），返回入队曲目数。
pub async fn play_context_next(context: PlayContextDto) -> Result<u32, CoreError> {
    Ok(core().playback().play_context_next(context.into()).await?)
}

/// 追加到队尾（队列为空时直接开始播放）。
#[frb(sync)]
pub fn add_to_queue(track_ids: Vec<i64>) -> Result<(), CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().playback().add_to_queue(ids)?)
}

/// 插到当前曲目之后（"下一首播放"）。
#[frb(sync)]
pub fn play_next(track_ids: Vec<i64>) -> Result<(), CoreError> {
    let ids = track_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core().playback().play_next(ids)?)
}

/// 删除队列里（播放顺序）第 `index` 首。
#[frb(sync)]
pub fn queue_remove(index: u32) -> Result<(), CoreError> {
    Ok(core().playback().queue_remove(index)?)
}

/// 在队列里移动一首（播放顺序下标）。
#[frb(sync)]
pub fn queue_move(from: u32, to: u32) -> Result<(), CoreError> {
    Ok(core().playback().queue_move(from, to)?)
}

/// 队列的一页（播放顺序）。`PlaybackSnapshotDto.queue_version` 变了就重新拉。
pub async fn queue_items(offset: u32, limit: u32) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .queue_items(offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

#[frb(sync)]
pub fn play() -> Result<(), CoreError> {
    Ok(core().playback().play()?)
}

#[frb(sync)]
pub fn pause() -> Result<(), CoreError> {
    Ok(core().playback().pause()?)
}

#[frb(sync)]
pub fn next() -> Result<(), CoreError> {
    Ok(core().playback().next()?)
}

#[frb(sync)]
pub fn previous() -> Result<(), CoreError> {
    Ok(core().playback().previous()?)
}

#[frb(sync)]
pub fn seek(position_ms: u64) -> Result<(), CoreError> {
    Ok(core().playback().seek(position_ms)?)
}

#[frb(sync)]
pub fn set_repeat(mode: RepeatModeDto) -> Result<(), CoreError> {
    Ok(core().playback().set_repeat(mode.into())?)
}

#[frb(sync)]
pub fn set_shuffle(mode: ShuffleModeDto) -> Result<(), CoreError> {
    Ok(core().playback().set_shuffle(mode.into())?)
}

/// 是否已开启 Autoplay / 无限电台（`∞`）。
#[frb(sync)]
pub fn autoplay_enabled() -> bool {
    core().playback().autoplay_enabled()
}

/// 开关 Autoplay / 无限电台（`∞`）并持久化。
pub async fn set_autoplay_enabled(enabled: bool) -> Result<(), CoreError> {
    Ok(core().playback().set_autoplay_enabled(enabled).await?)
}

/// 设置播放倍速（`0.5..=3.0`，WSOLA 变速不变调）。
pub async fn set_playback_speed(speed: f32) -> Result<(), CoreError> {
    Ok(core().playback().set_playback_speed(speed).await?)
}

/// 设置变调半音数（`-12.0..=+12.0`，与 WSOLA 倍速独立联动）。
#[frb(sync)]
pub fn set_pitch_semitones(semitones: f32) -> Result<(), CoreError> {
    Ok(core().playback().set_pitch_semitones(semitones)?)
}

/// 配置 BS2B 耳机立体声交叉馈送（实时生效，比特完美独占模式自动旁路）。
#[frb(sync)]
pub fn set_crossfeed(enabled: bool, cutoff_hz: f32, feed_db: f32) -> Result<(), CoreError> {
    Ok(core()
        .playback()
        .set_crossfeed(enabled, cutoff_hz, feed_db)?)
}

/// 设置立体声声道平衡（`-1.0` 纯左、`0.0` 居中、`+1.0` 纯右）。
#[frb(sync)]
pub fn set_balance(balance: f32) -> Result<(), CoreError> {
    Ok(core().playback().set_balance(balance)?)
}

/// 读取当前实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式）。
#[frb(sync)]
pub fn vocal_reduction() -> f32 {
    core().playback().vocal_reduction()
}

/// 设置实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式；比特完美独占模式自动旁路）。
#[frb(sync)]
pub fn set_vocal_reduction(amount: f32) -> Result<(), CoreError> {
    Ok(core().playback().set_vocal_reduction(amount)?)
}

/// 读取当前实时音频信号路径遥测快照（音源属性、重采样、比特完美 / DoP 与全量 DSP 状态）。
#[frb(sync)]
pub fn signal_path() -> SignalPathDto {
    core().playback().signal_path().into()
}

/// 开关独占比特完美模式下的 DSD DoP（DSD over PCM，`0x05`/`0xFA` 标记）输出。
#[frb(sync)]
pub fn set_dop_enabled(enabled: bool) -> Result<(), CoreError> {
    Ok(core().playback().set_dop_enabled(enabled)?)
}

/// 开关跳过静音。
pub async fn set_skip_silence(enabled: bool) -> Result<(), CoreError> {
    Ok(core().playback().set_skip_silence(enabled).await?)
}

/// 设置或清除 A-B 复读区间（毫秒）。
#[frb(sync)]
pub fn set_ab_loop(a_ms: Option<u64>, b_ms: Option<u64>) -> Result<(), CoreError> {
    Ok(core().playback().set_ab_loop(a_ms, b_ms)?)
}

#[frb(sync)]
pub fn set_volume(volume: f32) -> Result<(), CoreError> {
    Ok(core().playback().set_volume(volume)?)
}

/// 系统音频焦点闪避（压低到 30% / 恢复），不改用户音量。
#[frb(sync)]
pub fn set_ducked(ducked: bool) -> Result<(), CoreError> {
    Ok(core().playback().set_ducked(ducked)?)
}

#[frb(sync)]
pub fn playback_snapshot() -> PlaybackSnapshotDto {
    core().playback().playback_snapshot().into()
}

/// 读取当前实时左右声道电平（归一化 RMS，`0.0..=1.0`），供随身听 VU 表轮询。
#[frb(sync)]
pub fn audio_levels() -> AudioLevelsDto {
    core().playback().audio_levels().into()
}

/// 读取当前实时无锁 FFT 对数频谱快照（64 段归一化能量，`0.0..=1.0`），供实时频谱可视化器轮询。
#[frb(sync)]
pub fn get_audio_spectrum() -> AudioSpectrumDto {
    core().playback().audio_spectrum().into()
}

/// 播放一次过程式合成的随身听机械按键音效（独占模式下自动跳过）。
#[frb(sync)]
pub fn play_mech_sound(kind: MechSoundKindDto) {
    core().playback().play_mech_sound(kind.into());
}

// ---- 播放会话持久化（重启后接着听）----

/// 保存当前播放会话（队列、游标、进度、随机 / 循环模式、音量）。
///
/// 队列为空时清除旧记录。暂停、跳转、队列变化和退到后台时调用；
/// 播放中请节流（例如每 10 秒一次），不要每个进度 tick 都写库。
pub async fn save_playback_state() -> Result<(), CoreError> {
    Ok(core().playback().save_playback_state().await?)
}

/// 上次保存的播放会话；没有可恢复的会话时为 `null`。
pub async fn playback_state() -> Result<Option<PlaybackSessionDto>, CoreError> {
    Ok(core().playback().playback_state().await?.map(Into::into))
}

/// 清除已保存的播放会话。
pub async fn clear_playback_state() -> Result<(), CoreError> {
    Ok(core().playback().clear_playback_state().await?)
}

/// 恢复上次的播放会话（暂停在保存的进度上，不自动播放）。返回是否恢复出队列。
pub async fn restore_playback_state() -> Result<bool, CoreError> {
    Ok(core().playback().restore_playback_state().await?)
}

// ---- 输出设备（PLY-05/PLY-12）----

/// 列出所有可用的音频输出设备。
#[frb(sync)]
pub fn list_output_devices() -> Result<Vec<OutputDeviceDto>, CoreError> {
    Ok(core()
        .list_output_devices()?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 切换输出设备；`None` 表示跟随系统默认。播放中切换会从当前位置续播。
#[frb(sync)]
pub fn set_output_device(device_id: Option<String>) -> Result<(), CoreError> {
    Ok(core().playback().set_output_device(device_id)?)
}

/// 切换输出模式（共享 / 独占）。播放中切换会从当前位置续播。
///
/// 返回引擎实际使用的模式：Android 上模式由 USB DAC 直出开关决定（见 `usb_output`），
/// 请求与之矛盾时会被忽略，界面应以返回值为准。
#[frb(sync)]
pub fn set_output_mode(mode: OutputModeDto) -> Result<OutputModeDto, CoreError> {
    let effective = crate::usb_audio::effective_output_mode(mode.into());
    core().playback().set_output_mode(effective)?;
    Ok(effective.into())
}

// ---- 听歌记录上报（DIS-07）----

/// 当前上报设置（不含明文凭据）。
#[frb(sync)]
pub fn scrobble_settings() -> ScrobbleSettingsDto {
    core().playback().scrobble_settings().into()
}

/// 保存上报设置。凭据字段传 `null` 表示保留已保存的值。
pub async fn set_scrobble_settings(
    settings: ScrobbleSettingsInputDto,
) -> Result<ScrobbleSettingsDto, CoreError> {
    Ok(core()
        .playback()
        .set_scrobble_settings(settings.into())
        .await?
        .into())
}

/// 上报状态（队列条数、最近错误 / 成功时间）。
#[frb(sync)]
pub fn scrobble_status() -> ScrobbleStatusDto {
    core().playback().scrobble_status().into()
}

/// 测试当前上报配置：只做只读校验，不会产生 scrobble / now-playing。
pub async fn test_scrobble() -> Result<(), CoreError> {
    Ok(core().playback().test_scrobble().await?)
}

/// 记一次播放（写播放历史 + 累加播放次数）。
pub async fn record_play(track_id: i64, ms_played: u64) -> Result<(), CoreError> {
    Ok(core()
        .record_play(lekis_types::TrackId(track_id), ms_played)
        .await?)
}

/// 从播放历史（最近播放）中移除单首曲目，不影响收藏与评分。
pub async fn remove_play_history_track(track_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .remove_play_history_track(lekis_types::TrackId(track_id))
        .await?)
}

/// 清空全部播放历史，不影响收藏、评分与歌单。
pub async fn clear_play_history() -> Result<(), CoreError> {
    Ok(core().clear_play_history().await?)
}

/// 桌面端直接拖入本地音频文件或目录立即播放（不强制入库），返回入队曲目数。
pub async fn play_local_files(paths: Vec<String>) -> Result<u32, CoreError> {
    Ok(core().play_local_files(paths).await?)
}

/// 直接流式播放文件系统音源中指定的相对路径列表（无需先全量扫描入库），返回入队曲目数。
pub async fn play_source_files(
    source_id: i64,
    paths: Vec<String>,
    start_index: u32,
) -> Result<u32, CoreError> {
    Ok(core()
        .play_source_files(lekis_types::SourceId(source_id), paths, start_index)
        .await?)
}

/// 直接试听曲目在指定音源与路径下的具体文件副本（用于「重复歌曲」核对实际音频，绕过自动选源与缓存）。
pub async fn play_track_copy(
    track_id: i64,
    source_id: Option<i64>,
    path: String,
) -> Result<(), CoreError> {
    Ok(core()
        .play_track_copy(
            lekis_types::TrackId(track_id),
            source_id.map(lekis_types::SourceId),
            path,
        )
        .await?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn equalizer_presets_are_well_formed_ten_band_dtos() {
        let presets = equalizer_presets();
        let style_count = presets
            .iter()
            .filter(|p| p.category == EqPresetCategoryDto::Style)
            .count();
        let headphone_count = presets
            .iter()
            .filter(|p| p.category == EqPresetCategoryDto::Headphone)
            .count();
        assert!(style_count >= 9);
        assert!(headphone_count >= 10);
        for preset in presets {
            assert!(!preset.id.is_empty());
            assert!(!preset.name.is_empty());
            assert_eq!(preset.bands_db.len(), 10);
            assert!(preset.preamp_db.is_finite());
            assert!(preset.bands_db.iter().all(|g| g.is_finite()));
        }
    }
}
