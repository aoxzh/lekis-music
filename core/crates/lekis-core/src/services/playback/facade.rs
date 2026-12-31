//! `LekisCore` 面向外部 / FFI 的播放、队列、EQ、电台与听歌上报转发入口。

use crate::{
    equalizer::{DeviceEqProfile, EqualizerSettings, ParametricEqSettings},
    radio::{RadioFilterOptions, RadioPage, RadioQuery},
    scrobble::{ScrobbleSettings, ScrobbleSettingsInput, ScrobbleStatus},
    services::{QueueStashItem, SwitchQueueStashResult},
    LekisCore,
};
use lekis_library::{PlaybackStateRow, TrackContext};
use lekis_playback::{
    AudioLevels, AudioSpectrum, MechSoundKind, OutputDevice, OutputMode, PlaybackSnapshot,
    SignalPathInfo,
};
use lekis_types::*;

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

    /// 查询当前播放队列绑定的命名队列暂存 ID（未绑定返回 `None`）。
    pub fn active_queue_stash_id(&self) -> Option<i64> {
        self.playback().active_queue_stash_id()
    }

    /// 列出全部命名队列暂存（按最近使用 / 更新时间倒序）。
    pub async fn list_queue_stashes(&self) -> Result<Vec<QueueStashItem>> {
        self.playback().list_queue_stashes().await
    }

    /// 将当前播放队列保存为命名暂存（或覆写 `overwrite_id` 指定的暂存）。
    pub async fn stash_current_queue(
        &self,
        name: String,
        overwrite_id: Option<i64>,
    ) -> Result<QueueStashItem> {
        self.playback()
            .stash_current_queue(name, overwrite_id)
            .await
    }

    /// 切换至目标命名队列暂存，恢复其精确播放顺序、游标、进度、随机与循环模式。
    pub async fn switch_queue_stash(
        &self,
        id: i64,
        auto_play: bool,
        stash_current_as: Option<String>,
    ) -> Result<SwitchQueueStashResult> {
        self.playback()
            .switch_queue_stash(id, auto_play, stash_current_as)
            .await
    }

    /// 将上一次切换暂存时被替换的未保存队列补存为一条命名暂存。
    pub async fn stash_last_replaced_queue(&self, name: String) -> Result<QueueStashItem> {
        self.playback().stash_last_replaced_queue(name).await
    }

    /// 开启一条全新的空白队列（可选先将当前未保存队列暂存为 `stash_current_as`）。
    pub async fn start_new_queue(
        &self,
        stash_current_as: Option<String>,
    ) -> Result<Option<QueueStashItem>> {
        self.playback().start_new_queue(stash_current_as).await
    }

    /// 重命名指定的命名队列暂存。
    pub async fn rename_queue_stash(&self, id: i64, name: String) -> Result<QueueStashItem> {
        self.playback().rename_queue_stash(id, name).await
    }

    /// 删除指定的命名队列暂存（若当前正绑定该暂存则仅解绑，不中断播放）。
    pub async fn delete_queue_stash(&self, id: i64) -> Result<()> {
        self.playback().delete_queue_stash(id).await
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
