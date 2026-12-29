//! 播放引擎（PLY-01~13）。
//!
//! ```text
//! MediaSource（VFS Range 读 / HTTP 流）→ 预读缓冲
//!   → Decoder（symphonia；长尾格式用 FFmpeg）→ f32 交错样本
//!   → DSP 链：ReplayGain → EQ → 淡入淡出混音 → 限幅器
//!   → 重采样（只在需要时）→ AudioOutput（cpal / WASAPI 独占 / AAudio / ALSA hw）
//! ```
//!
//! **实时线程规则**：输出回调里不能分配内存、加锁、做 IO、写日志。
//! 解码线程把样本写进无锁环形缓冲区，输出回调只从里面读。
//!
//! 引擎不决定"播哪个文件"：lekis-core 把曲目解析成 [`MediaSource`] 之后再交给引擎。

pub mod crossfade;
pub mod decode;
pub mod dsp;
pub mod engine;
pub mod eq;
pub mod gapless;
pub mod io_bridge;
pub mod mech_sfx;
pub mod meter;
pub mod output;
pub mod queue;
pub mod resample;
pub mod session;
pub mod signal_path;
pub mod spatial;
pub mod sync_sink;
pub mod tempo;
pub mod vfs_provider;

#[cfg(test)]
pub(crate) mod test_support;

pub use crossfade::{
    measure_integrated_lufs, CrossfadeControl, CrossfadeMixer, CrossfadeSettings, LoudnessDetector,
    DEFAULT_SILENCE_THRESHOLD_LUFS, MAX_CROSSFADE_MS,
};
pub use decode::dsd_decoder::{DOP_MARKER_A, DOP_MARKER_B};
pub use decode::{
    open_decoder, ApeAudioDecoder, BoundedDecoder, Decoder, DsdAudioDecoder, HttpRangeSource,
    NativeSampleFormat, PcmFormat, RustyOpusAudioDecoder, SymphoniaDecoder, TtaAudioDecoder,
    VfsMediaSource, NATIVE_OPUS_DECODE_SUPPORTED,
};
pub use dsp::{
    apply_balance, CrossfeedProcessor, DspFxControl, LookAheadLimiter, VocalAttenuator,
    DEFAULT_CROSSFEED_CUTOFF_HZ, DEFAULT_CROSSFEED_FEED_DB, DEFAULT_LIMITER_CEILING,
    DEFAULT_LIMITER_LOOKAHEAD_MS, DEFAULT_LIMITER_RELEASE_MS, VOCAL_BAND_HIGH_HZ,
    VOCAL_BAND_LOW_HZ,
};
pub use engine::{
    list_output_devices, EngineCommand, LoadErrorNotice, PlaybackEngine, PlaybackSnapshot,
    SkippedTrackNotice,
};
pub use eq::{
    parse_autoeq_parametric_eq, preset as eq_preset, EqControl, EqPreset, EqPresetCategory,
    EqSettings, ParametricEq, PeqFilter, PeqFilterKind, PeqSettings, BAND_COUNT,
    BAND_FREQUENCIES_HZ, DEFAULT_Q, MAX_GAIN_DB, MAX_PEQ_FILTERS, MAX_PEQ_GAIN_DB, MIN_GAIN_DB,
    MIN_PEQ_GAIN_DB, PRESETS as EQ_PRESETS,
};
pub use gapless::{AudibleTrack, TrackTimeline};
pub use mech_sfx::{synthesize_mech_sound, MechSoundKind, MechSoundPlayer, MECH_SAMPLE_RATE};
pub use meter::{
    AudioLevelMeter, AudioLevels, AudioSpectrum, NativeMeterMode, SpectrumTap, SPECTRUM_BANDS,
};
pub use output::{
    AudioOutput, CpalOutput, NativePacking, NativePlan, NativeSampleSource, OutputDevice,
    OutputMode, SampleSource,
};
pub use queue::{Queue, RemoveTrackOutcome};
pub use resample::FormatConverter;
pub use session::{CpalOutputFactory, OutputFactory, Session};
pub use signal_path::{codec_display_name, output_mode_str, SignalPathInfo};
pub use spatial::{
    decode_s16le, encode_s16le, synthesize_locate_chime, synthesize_sync_click, AudioTap,
    SpatialChannelConfig, SpatialChannelExtractor, SpatialRole,
};
pub use sync_sink::{monotonic_us, SyncAudioSink, SyncPcmFrame, SyncSinkStats};
pub use tempo::{
    TempoControl, TempoProcessor, MAX_PITCH_SEMITONES, MAX_PLAYBACK_SPEED, MIN_PITCH_SEMITONES,
    MIN_PLAYBACK_SPEED,
};
pub use vfs_provider::{MapVfsProvider, NoopVfsProvider, VfsProvider};

use lekis_types::TrackId;

/// 一首可以播放的媒体（已经选好源）。
#[derive(Debug, Clone, PartialEq)]
pub struct MediaSource {
    /// 对应的曲目。
    pub track_id: TrackId,
    /// 读取方式。
    pub location: MediaLocation,
    /// 已知时长（毫秒），用于进度条；解码后会用实际值覆盖。
    pub duration_hint_ms: u64,
    /// ReplayGain（dB），由 core 根据用户设置选好"曲目增益"还是"专辑增益"。
    pub gain_db: Option<f32>,
    /// CUE 整轨分轨区间 `(start_ms, end_ms)`；普通单曲文件为 `None`。
    pub range_ms: Option<(u64, Option<u64>)>,
}

/// 媒体位置。
#[derive(Debug, Clone, PartialEq)]
pub enum MediaLocation {
    /// 某个文件系统类源里的文件（由 core 注入的读取器负责 Range 读取）。
    Vfs {
        /// 源 ID。
        source_id: lekis_types::SourceId,
        /// 路径。
        path: String,
    },
    /// HTTP(S) 地址（服务器源、插件源、网络电台）。
    Url {
        /// 地址。
        url: String,
        /// 请求头。
        headers: Vec<(String, String)>,
    },
    /// 本地缓存 / 离线文件的绝对路径。
    CachedFile {
        /// 路径。
        path: String,
    },
}
