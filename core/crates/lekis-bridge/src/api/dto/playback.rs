//! 播放状态、均衡器、会话恢复、听歌上报、输出设备与同步 DTO。

#[allow(unused_imports)]
use super::*;
#[allow(unused_imports)]
use lekis_types as t;
#[allow(unused_imports)]
use lekis_types::{
    LibraryScope, PlaybackState, RepeatMode, ScanPhase, ShuffleMode, SourceKind, SyncState,
    TrackSort,
};
#[allow(unused_imports)]
use std::collections::HashMap;
#[allow(unused_imports)]
use std::path::PathBuf;

// ---------------------------------------------------------------------------
// 播放
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlaybackStateDto {
    Idle,
    Loading,
    Playing,
    Paused,
    Buffering,
    Ended,
}

mirror_enum!(PlaybackStateDto <=> PlaybackState { Idle, Loading, Playing, Paused, Buffering, Ended });

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RepeatModeDto {
    Off,
    All,
    One,
}

mirror_enum!(RepeatModeDto <=> RepeatMode { Off, All, One });

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShuffleModeDto {
    Off,
    Random,
    Smart,
}

mirror_enum!(ShuffleModeDto <=> ShuffleMode { Off, Random, Smart });

#[derive(Debug, Clone)]
pub struct PlaybackSnapshotDto {
    pub state: PlaybackStateDto,
    pub track_id: Option<i64>,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub queue_len: u32,
    pub queue_index: Option<u32>,
    pub volume: f32,
    /// 当前输出设备（`None` = 跟随系统默认，PLY-05）。
    pub output_device: Option<String>,
    /// 当前输出模式（PLY-12）。
    pub output_mode: OutputModeDto,
    /// 循环模式。
    pub repeat: RepeatModeDto,
    /// 随机模式。
    pub shuffle: ShuffleModeDto,
    /// 是否预解析下一首（`playback.gapless`）。
    pub gapless: bool,
    /// 队列内容版本号：变了就重新调 `queue_items`。`queue_index` 是播放顺序里的下标。
    pub queue_version: u64,
    /// 当前倍速（`0.5..=3.0`，默认 `1.0`）。
    pub playback_speed: f32,
    /// 是否开启跳过静音。
    pub skip_silence: bool,
    /// A-B 复读起点（毫秒）。
    pub ab_loop_a_ms: Option<u64>,
    /// A-B 复读终点（毫秒）。
    pub ab_loop_b_ms: Option<u64>,
}

impl From<lekis_core::PlaybackSnapshot> for PlaybackSnapshotDto {
    fn from(s: lekis_core::PlaybackSnapshot) -> Self {
        Self {
            state: s.state.into(),
            track_id: s.track_id.map(|t| t.0),
            position_ms: s.position_ms,
            duration_ms: s.duration_ms,
            queue_len: s.queue_len,
            queue_index: s.queue_index,
            volume: s.volume,
            output_device: s.output_device,
            output_mode: s.output_mode.into(),
            repeat: s.repeat.into(),
            shuffle: s.shuffle.into(),
            gapless: s.gapless,
            queue_version: s.queue_version,
            playback_speed: s.playback_speed,
            skip_silence: s.skip_silence,
            ab_loop_a_ms: s.ab_loop_a_ms,
            ab_loop_b_ms: s.ab_loop_b_ms,
        }
    }
}

/// 实时立体声输出电平（归一化 RMS，`0.0..=1.0`），供随身听双 VU 表驱动。
#[derive(Debug, Clone, Copy, Default)]
pub struct AudioLevelsDto {
    /// 左声道电平。
    pub left: f32,
    /// 右声道电平。
    pub right: f32,
}

impl From<lekis_core::AudioLevels> for AudioLevelsDto {
    fn from(v: lekis_core::AudioLevels) -> Self {
        Self {
            left: v.left,
            right: v.right,
        }
    }
}

/// 实时无锁 FFT 对数频谱快照（64 段归一化能量，`0.0..=1.0`）。
#[derive(Debug, Clone, PartialEq)]
pub struct AudioSpectrumDto {
    /// 64 段对数分布频带能量（`20 Hz..20 kHz`，归一化到 `0.0..=1.0`）。
    pub bands: Vec<f32>,
    /// 采集时的输出设备采样率（Hz）。
    pub sample_rate: u32,
}

impl From<lekis_playback::AudioSpectrum> for AudioSpectrumDto {
    fn from(v: lekis_playback::AudioSpectrum) -> Self {
        Self {
            bands: v.bands,
            sample_rate: v.sample_rate,
        }
    }
}

/// 实时音频信号路径遥测快照（Signal Path Telemetry）。
#[derive(Debug, Clone, PartialEq)]
pub struct SignalPathDto {
    /// 音源编码名称（如 `"FLAC"` / `"MP3"` / `"DSD"` / `"Opus"`），空闲时为 `None`。
    pub source_codec: Option<String>,
    /// 音源采样率（Hz），空闲时为 `None`。
    pub source_sample_rate: Option<u32>,
    /// 音源位深（bit；无损如 `Some(16)` / `Some(24)`，DSD 为 `Some(1)`，有损或空闲为 `None`）。
    pub source_bits_per_sample: Option<u16>,
    /// 音源声道数，空闲时为 `None`。
    pub source_channels: Option<u16>,
    /// 音源码率（kbps），未知或空闲时为 `None`。
    pub source_bitrate_kbps: Option<u32>,
    /// 当前是否正在以 DoP（DSD over PCM）方式输出 DSD。
    pub is_dop: bool,
    /// 当前是否走真正的比特完美独占链路。
    pub is_bit_perfect: bool,
    /// 重采样器是否激活（共享模式下内容采样率与输出设备采样率不同）。
    pub resampler_active: bool,
    /// 输出设备实际采样率（Hz），空闲时为 `None`。
    pub output_sample_rate: Option<u32>,
    /// 输出后端名称（如 `"WASAPI"` / `"WASAPI Exclusive"` / `"CoreAudio"` / `"ALSA Direct"`）。
    pub output_backend: String,
    /// 输出设备 ID（`None` 表示系统默认输出设备）。
    pub output_device: Option<String>,
    /// 输出模式标识（`"shared"` 或 `"exclusive"`）。
    pub output_mode: String,
    /// 当前生效的 ReplayGain 增益（dB）；未配置、空闲或比特完美模式下为 `None`。
    pub replaygain_db: Option<f32>,
    /// 10 段图形均衡器（GEQ）是否生效。
    pub geq_active: bool,
    /// 参数均衡器（PEQ）是否生效。
    pub peq_active: bool,
    /// 当前生效的 PEQ 滤波器段数（未启用或比特完美旁路时为 `0`）。
    pub peq_band_count: u32,
    /// BS2B 耳机交叉馈送是否生效。
    pub crossfeed_active: bool,
    /// 实时人声消减量（`0.0..=1.0`，Sing / 卡拉 OK 模式；比特完美下为 `0.0`）。
    pub vocal_reduction: f32,
    /// 立体声声道平衡（`-1.0..=1.0`，比特完美下为 `0.0`）。
    pub balance: f32,
    /// 播放倍速（`0.5..=3.0`，比特完美下为 `1.0`）。
    pub tempo_speed: f32,
    /// 变调半音数（`-12.0..=+12.0`，比特完美下为 `0.0`）。
    pub pitch_semitones: f32,
    /// 是否开启跳过静音（比特完美下为 `false`）。
    pub skip_silence: bool,
    /// 前瞻真实峰值限幅器是否生效。
    pub limiter_active: bool,
}

impl From<lekis_playback::SignalPathInfo> for SignalPathDto {
    fn from(info: lekis_playback::SignalPathInfo) -> Self {
        Self {
            source_codec: info.source_codec,
            source_sample_rate: info.source_sample_rate,
            source_bits_per_sample: info.source_bits_per_sample,
            source_channels: info.source_channels,
            source_bitrate_kbps: info.source_bitrate_kbps,
            is_dop: info.is_dop,
            is_bit_perfect: info.is_bit_perfect,
            resampler_active: info.resampler_active,
            output_sample_rate: info.output_sample_rate,
            output_backend: info.output_backend,
            output_device: info.output_device,
            output_mode: info.output_mode,
            replaygain_db: info.replaygain_db,
            geq_active: info.geq_active,
            peq_active: info.peq_active,
            peq_band_count: info.peq_band_count,
            crossfeed_active: info.crossfeed_active,
            vocal_reduction: info.vocal_reduction,
            balance: info.balance,
            tempo_speed: info.tempo_speed,
            pitch_semitones: info.pitch_semitones,
            skip_silence: info.skip_silence,
            limiter_active: info.limiter_active,
        }
    }
}

/// 随身听机械按键音效种类。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MechSoundKindDto {
    /// 琴键按下锁止。
    KeyDown,
    /// 琴键回弹 / 小按钮轻触。
    KeyUp,
    /// 自动停止 / 弹仓落锁。
    AutoStop,
}

impl From<MechSoundKindDto> for lekis_core::MechSoundKind {
    fn from(v: MechSoundKindDto) -> Self {
        match v {
            MechSoundKindDto::KeyDown => Self::KeyDown,
            MechSoundKindDto::KeyUp => Self::KeyUp,
            MechSoundKindDto::AutoStop => Self::AutoStop,
        }
    }
}

/// 10 段均衡器设置（PLY-04）。
#[derive(Debug, Clone, PartialEq)]
pub struct EqualizerDto {
    /// 是否启用。
    pub enabled: bool,
    /// 前级增益（dB，-12..=+12）。
    pub preamp_db: f32,
    /// 10 段增益（dB），顺序为 31 Hz 到 16 kHz。
    pub bands_db: Vec<f32>,
    /// 当前预设 ID；`None` 表示自定义 / 平直。
    pub preset: Option<String>,
}

impl From<lekis_core::EqualizerSettings> for EqualizerDto {
    fn from(value: lekis_core::EqualizerSettings) -> Self {
        Self {
            enabled: value.enabled,
            preamp_db: value.preamp_db,
            bands_db: value.bands_db,
            preset: value.preset,
        }
    }
}

impl From<EqualizerDto> for lekis_core::EqualizerSettings {
    fn from(value: EqualizerDto) -> Self {
        Self {
            enabled: value.enabled,
            preamp_db: value.preamp_db,
            bands_db: value.bands_db,
            preset: value.preset,
        }
    }
}

/// 内置均衡器预设分类。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EqPresetCategoryDto {
    /// 通用音乐风格 / 听感预设。
    Style,
    /// 耳机型号 AutoEQ 风格预设。
    Headphone,
}

mirror_enum!(EqPresetCategoryDto <=> lekis_playback::EqPresetCategory { Style, Headphone });

/// 内置均衡器预设。
#[derive(Debug, Clone)]
pub struct EqualizerPresetDto {
    /// 稳定 ID。
    pub id: String,
    /// 显示名称。
    pub name: String,
    /// 来源 / 适用场景说明。
    pub description: String,
    /// 预设分类（音乐风格 vs 耳机型号）。
    pub category: EqPresetCategoryDto,
    /// 建议 preamp（dB）。
    pub preamp_db: f32,
    /// 10 段增益（dB）。
    pub bands_db: Vec<f32>,
}

impl From<&lekis_playback::EqPreset> for EqualizerPresetDto {
    fn from(value: &lekis_playback::EqPreset) -> Self {
        Self {
            id: value.id.to_string(),
            name: value.name.to_string(),
            description: value.description.to_string(),
            category: value.category.into(),
            preamp_db: value.preamp_db,
            bands_db: value.bands_db.to_vec(),
        }
    }
}

/// 参数均衡器（PEQ）双二阶滤波器类型（PLY-04）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ParametricEqFilterKindDto {
    /// 峰值滤波器（PK）。
    Peaking,
    /// 低频搁架（LS / LSC）。
    LowShelf,
    /// 高频搁架（HS / HSC）。
    HighShelf,
    /// 低通（LP / LPQ）。
    LowPass,
    /// 高通（HP / HPQ）。
    HighPass,
}

mirror_enum!(ParametricEqFilterKindDto <=> lekis_core::equalizer::ParametricEqFilterKind {
    Peaking, LowShelf, HighShelf, LowPass, HighPass
});

/// 单段参数均衡器滤波器（PLY-04）。
#[derive(Debug, Clone, PartialEq)]
pub struct ParametricEqFilterDto {
    /// 是否启用该频段。
    pub enabled: bool,
    /// 滤波器类型。
    pub kind: ParametricEqFilterKindDto,
    /// 中心 / 截止频率（Hz）。
    pub frequency_hz: f32,
    /// 增益（dB，-24..=+24）。
    pub gain_db: f32,
    /// 品质因数 Q（0.1..=20.0）。
    pub q: f32,
}

impl From<lekis_core::equalizer::ParametricEqFilter> for ParametricEqFilterDto {
    fn from(f: lekis_core::equalizer::ParametricEqFilter) -> Self {
        Self {
            enabled: f.enabled,
            kind: f.kind.into(),
            frequency_hz: f.frequency_hz,
            gain_db: f.gain_db,
            q: f.q,
        }
    }
}

impl From<ParametricEqFilterDto> for lekis_core::equalizer::ParametricEqFilter {
    fn from(f: ParametricEqFilterDto) -> Self {
        Self {
            enabled: f.enabled,
            kind: f.kind.into(),
            frequency_hz: f.frequency_hz,
            gain_db: f.gain_db,
            q: f.q,
        }
    }
}

/// 参数均衡器（PEQ / AutoEQ）配置（PLY-04）。
#[derive(Debug, Clone, PartialEq)]
pub struct ParametricEqDto {
    /// 是否启用 PEQ 滤波器组。
    pub enabled: bool,
    /// 前级增益（dB，-24..=+24）。
    pub preamp_db: f32,
    /// 滤波器列表（最多 32 段）。
    pub filters: Vec<ParametricEqFilterDto>,
    /// 可选配置名称（如导入的 AutoEQ 耳机型号）。
    pub name: Option<String>,
}

impl From<lekis_core::equalizer::ParametricEqSettings> for ParametricEqDto {
    fn from(s: lekis_core::equalizer::ParametricEqSettings) -> Self {
        Self {
            enabled: s.enabled,
            preamp_db: s.preamp_db,
            filters: s.filters.into_iter().map(Into::into).collect(),
            name: s.name,
        }
    }
}

impl From<ParametricEqDto> for lekis_core::equalizer::ParametricEqSettings {
    fn from(s: ParametricEqDto) -> Self {
        Self {
            enabled: s.enabled,
            preamp_db: s.preamp_db,
            filters: s.filters.into_iter().map(Into::into).collect(),
            name: s.name,
        }
    }
}

/// 按输出设备 ID 绑定的独立均衡器配置（PLY-04）。
#[derive(Debug, Clone, PartialEq)]
pub struct DeviceEqProfileDto {
    /// 输出设备稳定 ID。
    pub device_id: String,
    /// 设备显示名。
    pub device_name: String,
    /// 该设备的 10 段图形均衡器设置。
    pub graphic: EqualizerDto,
    /// 该设备的参数均衡器（PEQ / AutoEQ）设置。
    pub parametric: ParametricEqDto,
}

impl From<lekis_core::equalizer::DeviceEqProfile> for DeviceEqProfileDto {
    fn from(p: lekis_core::equalizer::DeviceEqProfile) -> Self {
        Self {
            device_id: p.device_id,
            device_name: p.device_name,
            graphic: p.graphic.into(),
            parametric: p.parametric.into(),
        }
    }
}

impl From<DeviceEqProfileDto> for lekis_core::equalizer::DeviceEqProfile {
    fn from(p: DeviceEqProfileDto) -> Self {
        Self {
            device_id: p.device_id,
            device_name: p.device_name,
            graphic: p.graphic.into(),
            parametric: p.parametric.into(),
        }
    }
}

/// 保存下来的播放会话（重启后恢复用）。
#[derive(Debug, Clone)]
pub struct PlaybackSessionDto {
    /// 按播放顺序排列的曲目 ID。
    pub queue: Vec<i64>,
    /// 当前曲目在队列里的下标。
    pub current_index: u32,
    /// 当前曲目进度（毫秒）。
    pub position_ms: u64,
    /// 随机模式。
    pub shuffle: ShuffleModeDto,
    /// 循环模式。
    pub repeat: RepeatModeDto,
    /// 音量（0..=1）。
    pub volume: f32,
    /// 最后一次保存时间（Unix 毫秒）。
    pub updated_at: i64,
}

impl From<lekis_core::PlaybackStateRow> for PlaybackSessionDto {
    fn from(s: lekis_core::PlaybackStateRow) -> Self {
        Self {
            queue: s.queue.into_iter().map(|id| id.0).collect(),
            current_index: s.current_index,
            position_ms: s.position_ms,
            shuffle: s.shuffle.into(),
            repeat: s.repeat.into(),
            volume: s.volume,
            updated_at: s.updated_at,
        }
    }
}

// ---------------------------------------------------------------------------
// 听歌记录上报（DIS-07）
// ---------------------------------------------------------------------------

/// 上报设置的安全视图：只有"凭据是否已保存"，没有明文。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScrobbleSettingsDto {
    /// 是否启用。
    pub enabled: bool,
    /// `lastfm` / `listenbrainz` / `librefm`。
    pub service: String,
    /// 用户名。
    pub username: Option<String>,
    /// 是否发送 now-playing。
    pub now_playing: bool,
    /// 是否已保存 API key。
    pub has_api_key: bool,
    /// 是否已保存 API secret。
    pub has_api_secret: bool,
    /// 是否已保存 session key。
    pub has_session_key: bool,
    /// 是否已保存 user token。
    pub has_user_token: bool,
}

impl From<lekis_core::ScrobbleSettings> for ScrobbleSettingsDto {
    fn from(s: lekis_core::ScrobbleSettings) -> Self {
        Self {
            enabled: s.enabled,
            service: s.service,
            username: s.username,
            now_playing: s.now_playing,
            has_api_key: s.has_api_key,
            has_api_secret: s.has_api_secret,
            has_session_key: s.has_session_key,
            has_user_token: s.has_user_token,
        }
    }
}

/// 修改上报设置。凭据是 `Option<String>`：`None` 保留，`Some("")` 清除。
#[derive(Debug, Clone, Default)]
pub struct ScrobbleSettingsInputDto {
    /// 是否启用。
    pub enabled: bool,
    /// `lastfm` / `listenbrainz` / `librefm`。
    pub service: String,
    /// 用户名（空字符串清除）。
    pub username: String,
    /// 是否发送 now-playing。
    pub now_playing: bool,
    /// 新 API key。
    pub api_key: Option<String>,
    /// 新 API secret。
    pub api_secret: Option<String>,
    /// 新 session key。
    pub session_key: Option<String>,
    /// 新 user token。
    pub user_token: Option<String>,
}

impl From<ScrobbleSettingsInputDto> for lekis_core::ScrobbleSettingsInput {
    fn from(s: ScrobbleSettingsInputDto) -> Self {
        Self {
            enabled: s.enabled,
            service: s.service,
            username: s.username,
            now_playing: s.now_playing,
            api_key: s.api_key,
            api_secret: s.api_secret,
            session_key: s.session_key,
            user_token: s.user_token,
        }
    }
}

/// 上报状态。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScrobbleStatusDto {
    /// 是否已配置完整。
    pub configured: bool,
    /// 用户是否打开开关。
    pub enabled: bool,
    /// 服务标识。
    pub service: String,
    /// 待补报条数。
    pub queued: u32,
    /// 最近错误（不含凭据）。
    pub last_error: Option<String>,
    /// 最近成功上报 / 测试的 Unix 毫秒。
    pub last_success_at_ms: Option<i64>,
}

impl From<lekis_core::ScrobbleStatus> for ScrobbleStatusDto {
    fn from(s: lekis_core::ScrobbleStatus) -> Self {
        Self {
            configured: s.configured,
            enabled: s.enabled,
            service: s.service,
            queued: s.queued,
            last_error: s.last_error,
            last_success_at_ms: s.last_success_at_ms,
        }
    }
}

/// 输出模式（PLY-05）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OutputModeDto {
    /// 共享模式（系统混音）。
    Shared,
    /// 独占 / 比特完美。
    Exclusive,
}

mirror_enum!(OutputModeDto <=> lekis_playback::OutputMode { Shared, Exclusive });

/// 一个音频输出设备（PLY-12）。
#[derive(Debug, Clone)]
pub struct OutputDeviceDto {
    /// 稳定 ID。
    pub id: String,
    /// 显示名称。
    pub name: String,
    /// 是否是系统默认设备。
    pub is_default: bool,
    /// 是否支持独占 / 比特完美。
    pub supports_exclusive: bool,
}

impl From<lekis_playback::OutputDevice> for OutputDeviceDto {
    fn from(d: lekis_playback::OutputDevice) -> Self {
        Self {
            id: d.id,
            name: d.name,
            is_default: d.is_default,
            supports_exclusive: d.supports_exclusive,
        }
    }
}

/// 一轮同步的结果（SYN-01）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SyncReportDto {
    /// 推给对方的操作数。
    pub pushed: u64,
    /// 从对方拉下来的操作数。
    pub pulled: u64,
    /// 实际改变本地状态的操作数。
    pub applied: u64,
    /// 同步共享为只读导致跳过了本机推送。
    pub push_skipped_read_only: bool,
    /// 本轮同步后本机仍待推送的 outbox 操作数。
    pub pending_outbox: u64,
    /// 同步通道中发现的远端设备数（不含本机）。
    pub remote_devices: u32,
}

impl From<lekis_core::SyncReport> for SyncReportDto {
    fn from(r: lekis_core::SyncReport) -> Self {
        Self {
            pushed: r.pushed,
            pulled: r.pulled,
            applied: r.applied,
            push_skipped_read_only: r.push_skipped_read_only,
            pending_outbox: r.pending_outbox,
            remote_devices: r.remote_devices,
        }
    }
}

/// 一次手动同步日志快照压缩的结果统计（SYN-05）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SyncCompactionReportDto {
    /// 被折入快照的日志分片数。
    pub compacted_segments: u64,
    /// 合并后写入快照的操作总数。
    pub retained_ops: u64,
    /// 成功清理的旧分片数。
    pub deleted_segments: u64,
}

impl From<lekis_core::services::SyncCompactionReport> for SyncCompactionReportDto {
    fn from(r: lekis_core::services::SyncCompactionReport) -> Self {
        Self {
            compacted_segments: r.compacted_segments,
            retained_ops: r.retained_ops,
            deleted_segments: r.deleted_segments,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn playback_enums_and_snapshot_convert_losslessly() {
        for s in [
            PlaybackStateDto::Idle,
            PlaybackStateDto::Loading,
            PlaybackStateDto::Playing,
            PlaybackStateDto::Paused,
            PlaybackStateDto::Buffering,
            PlaybackStateDto::Ended,
        ] {
            let dom: PlaybackState = s.into();
            assert_eq!(PlaybackStateDto::from(dom), s);
        }
        for r in [RepeatModeDto::Off, RepeatModeDto::All, RepeatModeDto::One] {
            let dom: RepeatMode = r.into();
            assert_eq!(RepeatModeDto::from(dom), r);
        }
        for sh in [
            ShuffleModeDto::Off,
            ShuffleModeDto::Random,
            ShuffleModeDto::Smart,
        ] {
            let dom: ShuffleMode = sh.into();
            assert_eq!(ShuffleModeDto::from(dom), sh);
        }
        for m in [OutputModeDto::Shared, OutputModeDto::Exclusive] {
            let dom: lekis_playback::OutputMode = m.into();
            assert_eq!(OutputModeDto::from(dom), m);
        }

        let snap = lekis_core::PlaybackSnapshot {
            state: PlaybackState::Playing,
            track_id: Some(t::TrackId(99)),
            position_ms: 12_345,
            duration_ms: 240_000,
            queue_len: 10,
            queue_index: Some(2),
            volume: 0.75,
            output_device: Some("wasapi:dac".into()),
            output_mode: lekis_playback::OutputMode::Exclusive,
            repeat: RepeatMode::All,
            shuffle: ShuffleMode::Smart,
            gapless: true,
            queue: std::sync::Arc::from(vec![t::TrackId(99)]),
            queue_version: 5,
            queue_session_id: 0,
            playback_speed: 1.25,
            skip_silence: true,
            ab_loop_a_ms: Some(1_000),
            ab_loop_b_ms: Some(9_000),
        };
        let dto = PlaybackSnapshotDto::from(snap);
        assert_eq!(dto.state, PlaybackStateDto::Playing);
        assert_eq!(dto.track_id, Some(99));
        assert_eq!(dto.output_mode, OutputModeDto::Exclusive);
        assert_eq!(dto.playback_speed, 1.25);
        assert!(dto.skip_silence);
        assert_eq!(dto.ab_loop_a_ms, Some(1_000));
        assert_eq!(dto.ab_loop_b_ms, Some(9_000));
    }

    #[test]
    fn peq_device_eq_and_spectrum_dtos_roundtrip() {
        for kind in [
            ParametricEqFilterKindDto::Peaking,
            ParametricEqFilterKindDto::LowShelf,
            ParametricEqFilterKindDto::HighShelf,
            ParametricEqFilterKindDto::LowPass,
            ParametricEqFilterKindDto::HighPass,
        ] {
            let dom: lekis_core::equalizer::ParametricEqFilterKind = kind.into();
            assert_eq!(ParametricEqFilterKindDto::from(dom), kind);
        }

        let profile_dto = DeviceEqProfileDto {
            device_id: "coreaudio:hd650".into(),
            device_name: "HD 650 DAC".into(),
            graphic: EqualizerDto {
                enabled: false,
                preamp_db: -2.0,
                bands_db: vec![0.0; 10],
                preset: Some("flat".into()),
            },
            parametric: ParametricEqDto {
                enabled: true,
                preamp_db: -4.5,
                filters: vec![ParametricEqFilterDto {
                    enabled: true,
                    kind: ParametricEqFilterKindDto::LowShelf,
                    frequency_hz: 105.0,
                    gain_db: 3.5,
                    q: 0.71,
                }],
                name: Some("AutoEQ HD 650".into()),
            },
        };
        let dom: lekis_core::equalizer::DeviceEqProfile = profile_dto.clone().into();
        let back = DeviceEqProfileDto::from(dom);
        assert_eq!(back, profile_dto);

        let spectrum = AudioSpectrumDto::from(lekis_playback::AudioSpectrum {
            bands: vec![0.25; 64],
            sample_rate: 96_000,
        });
        assert_eq!(spectrum.bands.len(), 64);
        assert_eq!(spectrum.sample_rate, 96_000);

        let compact = SyncCompactionReportDto::from(lekis_core::services::SyncCompactionReport {
            compacted_segments: 12,
            retained_ops: 340,
            deleted_segments: 11,
        });
        assert_eq!(compact.compacted_segments, 12);
        assert_eq!(compact.retained_ops, 340);
        assert_eq!(compact.deleted_segments, 11);

        let signal = SignalPathDto::from(lekis_playback::SignalPathInfo {
            source_codec: Some("FLAC".into()),
            source_sample_rate: Some(96_000),
            source_bits_per_sample: Some(24),
            source_channels: Some(2),
            source_bitrate_kbps: Some(2_800),
            is_dop: false,
            is_bit_perfect: false,
            resampler_active: true,
            output_sample_rate: Some(48_000),
            output_backend: "WASAPI".into(),
            output_device: Some("dac-usb".into()),
            output_mode: "shared".into(),
            replaygain_db: Some(-4.2),
            geq_active: false,
            peq_active: true,
            peq_band_count: 5,
            crossfeed_active: true,
            vocal_reduction: 0.75,
            balance: -0.1,
            tempo_speed: 1.25,
            pitch_semitones: 1.0,
            skip_silence: true,
            limiter_active: true,
        });
        assert_eq!(signal.source_codec.as_deref(), Some("FLAC"));
        assert_eq!(signal.source_sample_rate, Some(96_000));
        assert_eq!(signal.source_bits_per_sample, Some(24));
        assert_eq!(signal.source_channels, Some(2));
        assert_eq!(signal.source_bitrate_kbps, Some(2_800));
        assert!(signal.resampler_active);
        assert_eq!(signal.output_sample_rate, Some(48_000));
        assert_eq!(signal.output_backend, "WASAPI");
        assert_eq!(signal.output_device.as_deref(), Some("dac-usb"));
        assert_eq!(signal.output_mode, "shared");
        assert_eq!(signal.replaygain_db, Some(-4.2));
        assert!(signal.peq_active);
        assert_eq!(signal.peq_band_count, 5);
        assert!(signal.crossfeed_active);
        assert!((signal.vocal_reduction - 0.75).abs() < 1e-6);
        assert!((signal.balance - (-0.1)).abs() < 1e-6);
        assert!((signal.tempo_speed - 1.25).abs() < 1e-6);
        assert!((signal.pitch_semitones - 1.0).abs() < 1e-6);
        assert!(signal.skip_silence);
        assert!(signal.limiter_active);
    }
}
