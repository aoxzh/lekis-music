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
#[derive(Debug, Clone)]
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

/// 内置均衡器预设。
#[derive(Debug, Clone)]
pub struct EqualizerPresetDto {
    /// 稳定 ID。
    pub id: String,
    /// 显示名称。
    pub name: String,
    /// 来源 / 适用场景说明。
    pub description: String,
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
            preamp_db: value.preamp_db,
            bands_db: value.bands_db.to_vec(),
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
}

impl From<lekis_core::SyncReport> for SyncReportDto {
    fn from(r: lekis_core::SyncReport) -> Self {
        Self {
            pushed: r.pushed,
            pulled: r.pulled,
            applied: r.applied,
        }
    }
}
