//! 音频信号路径遥测快照（Signal Path Telemetry）。
//!
//! 把当前播放会话的音源属性、重采样状态、输出后端 / 模式、比特完美 / DoP 判定
//! 与所有实时 DSP 节点的状态汇总成一个轻量的值对象 [`SignalPathInfo`]，供 UI 展示
//! 类似 Roon Signal Path 的透明音频链路视图。

use crate::decode::PcmFormat;
use crate::dsp::DspFxControl;
use crate::eq::EqControl;
use crate::output::OutputMode;
use crate::tempo::TempoControl;
use lekis_types::{AudioProps, Codec};

/// 音频信号路径遥测快照。
#[derive(Debug, Clone, PartialEq)]
pub struct SignalPathInfo {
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
    /// 当前是否走真正的比特完美独占链路（独占模式且无 DSP / 重采样改动样本）。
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
    /// 当前生效的 PEQ 滤波器段数（PEQ 未启用或比特完美旁路时为 `0`）。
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
    /// 前瞻真实峰值限幅器是否生效（共享播放会话激活时为 `true`，空闲或比特完美为 `false`）。
    pub limiter_active: bool,
}

impl Default for SignalPathInfo {
    fn default() -> Self {
        Self {
            source_codec: None,
            source_sample_rate: None,
            source_bits_per_sample: None,
            source_channels: None,
            source_bitrate_kbps: None,
            is_dop: false,
            is_bit_perfect: false,
            resampler_active: false,
            output_sample_rate: None,
            output_backend: String::new(),
            output_device: None,
            output_mode: output_mode_str(OutputMode::Shared).to_string(),
            replaygain_db: None,
            geq_active: false,
            peq_active: false,
            peq_band_count: 0,
            crossfeed_active: false,
            vocal_reduction: 0.0,
            balance: 0.0,
            tempo_speed: 1.0,
            pitch_semitones: 0.0,
            skip_silence: false,
            limiter_active: false,
        }
    }
}

/// 引擎内部缓存的会话侧信号路径状态（通过 `watch` 通道发布给 `PlaybackEngine`）。
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct SessionSignalInfo {
    pub active: bool,
    pub source_props: Option<AudioProps>,
    pub content_format: Option<PcmFormat>,
    pub device_format: Option<PcmFormat>,
    pub is_dop: bool,
    pub is_bit_perfect: bool,
    pub output_backend: String,
    pub output_mode: OutputMode,
    pub replaygain_db: Option<f32>,
}

impl SessionSignalInfo {
    pub(crate) fn idle(backend: &str, mode: OutputMode) -> Self {
        Self {
            active: false,
            source_props: None,
            content_format: None,
            device_format: None,
            is_dop: false,
            is_bit_perfect: false,
            output_backend: backend.to_string(),
            output_mode: mode,
            replaygain_db: None,
        }
    }
}

/// 把 [`Codec`] 转成面向 UI 展示的规范名称。
pub fn codec_display_name(codec: &Codec) -> String {
    match codec {
        Codec::Mp3 => "MP3".to_string(),
        Codec::Aac => "AAC".to_string(),
        Codec::Alac => "ALAC".to_string(),
        Codec::Flac => "FLAC".to_string(),
        Codec::Wav => "WAV".to_string(),
        Codec::Aiff => "AIFF".to_string(),
        Codec::Vorbis => "Vorbis".to_string(),
        Codec::Opus => "Opus".to_string(),
        Codec::Ape => "APE".to_string(),
        Codec::WavPack => "WavPack".to_string(),
        Codec::Tta => "TTA".to_string(),
        Codec::Dsd => "DSD".to_string(),
        Codec::Other(name) => name.clone(),
    }
}

/// 把 [`OutputMode`] 转成稳定小写标识（`"shared"` / `"exclusive"`）。
pub fn output_mode_str(mode: OutputMode) -> &'static str {
    match mode {
        OutputMode::Shared => "shared",
        OutputMode::Exclusive => "exclusive",
    }
}

/// 结合会话态遥测与实时无锁 DSP 控制句柄组装完整的 [`SignalPathInfo`]。
pub(crate) fn build_signal_path(
    session: &SessionSignalInfo,
    output_device: Option<String>,
    eq: &EqControl,
    fx: &DspFxControl,
    tempo: &TempoControl,
) -> SignalPathInfo {
    let source_codec = session
        .source_props
        .as_ref()
        .map(|p| codec_display_name(&p.codec));
    let source_sample_rate = session
        .source_props
        .as_ref()
        .map(|p| p.sample_rate)
        .filter(|&sr| sr > 0)
        .or_else(|| session.content_format.map(|f| f.sample_rate));
    let source_bits_per_sample = session
        .source_props
        .as_ref()
        .and_then(|p| p.bit_depth)
        .map(u16::from);
    let source_channels = session
        .source_props
        .as_ref()
        .map(|p| u16::from(p.channels))
        .filter(|&ch| ch > 0)
        .or_else(|| session.content_format.map(|f| f.channels));
    let source_bitrate_kbps = session.source_props.as_ref().and_then(|p| p.bitrate_kbps);

    let resampler_active = match (
        session.active,
        session.content_format,
        session.device_format,
    ) {
        (true, Some(content), Some(device)) if !session.is_bit_perfect => {
            content.sample_rate != device.sample_rate
        }
        _ => false,
    };

    let is_dsd = session
        .source_props
        .as_ref()
        .is_some_and(|p| p.codec == Codec::Dsd);

    let dsp_bypassed = session.active
        && session.is_bit_perfect
        && session.output_mode == OutputMode::Exclusive
        && !resampler_active;

    // DSD 只有在 DoP（DSD over PCM）独占直出时才算严格比特完美；
    // 若走 32× FIR 抽取为 PCM，即使独占输出绕过了 EQ/限幅器，也不标成比特完美。
    let is_bit_perfect = dsp_bypassed && (!is_dsd || session.is_dop);

    let output_sample_rate = if session.active {
        session.device_format.map(|f| f.sample_rate)
    } else {
        None
    };

    if dsp_bypassed {
        SignalPathInfo {
            source_codec,
            source_sample_rate,
            source_bits_per_sample,
            source_channels,
            source_bitrate_kbps,
            is_dop: session.is_dop,
            is_bit_perfect,
            resampler_active: false,
            output_sample_rate,
            output_backend: session.output_backend.clone(),
            output_device,
            output_mode: output_mode_str(session.output_mode).to_string(),
            replaygain_db: None,
            geq_active: false,
            peq_active: false,
            peq_band_count: 0,
            crossfeed_active: false,
            vocal_reduction: 0.0,
            balance: 0.0,
            tempo_speed: 1.0,
            pitch_semitones: 0.0,
            skip_silence: false,
            limiter_active: false,
        }
    } else {
        let peq_active = eq.peq_enabled();
        let peq_band_count = if peq_active {
            eq.peq_active_band_count() as u32
        } else {
            0
        };
        SignalPathInfo {
            source_codec,
            source_sample_rate,
            source_bits_per_sample,
            source_channels,
            source_bitrate_kbps,
            is_dop: false,
            is_bit_perfect: false,
            resampler_active,
            output_sample_rate,
            output_backend: session.output_backend.clone(),
            output_device,
            output_mode: output_mode_str(session.output_mode).to_string(),
            replaygain_db: if session.active {
                session.replaygain_db
            } else {
                None
            },
            geq_active: eq.enabled(),
            peq_active,
            peq_band_count,
            crossfeed_active: fx.crossfeed_enabled(),
            vocal_reduction: fx.vocal_reduction(),
            balance: fx.balance(),
            tempo_speed: tempo.speed(),
            pitch_semitones: tempo.pitch_semitones(),
            skip_silence: tempo.skip_silence(),
            limiter_active: session.active,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::eq::{EqSettings, PeqFilter, PeqFilterKind, PeqSettings};

    fn sample_props(
        codec: Codec,
        sr: u32,
        bits: Option<u8>,
        ch: u8,
        br: Option<u32>,
    ) -> AudioProps {
        AudioProps {
            codec,
            sample_rate: sr,
            bit_depth: bits,
            channels: ch,
            bitrate_kbps: br,
        }
    }

    #[test]
    fn build_signal_path_shared_reports_resampler_and_live_dsp() {
        let session = SessionSignalInfo {
            active: true,
            source_props: Some(sample_props(Codec::Flac, 44_100, Some(24), 2, Some(1_600))),
            content_format: Some(PcmFormat {
                sample_rate: 44_100,
                channels: 2,
            }),
            device_format: Some(PcmFormat {
                sample_rate: 48_000,
                channels: 2,
            }),
            is_dop: false,
            is_bit_perfect: false,
            output_backend: "WASAPI".to_string(),
            output_mode: OutputMode::Shared,
            replaygain_db: Some(-3.5),
        };
        let eq = EqControl::new(EqSettings {
            enabled: true,
            preamp_db: -2.0,
            bands_db: [0.0; 10],
        });
        eq.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: -1.0,
            filters: vec![
                PeqFilter {
                    enabled: true,
                    kind: PeqFilterKind::Peaking,
                    frequency_hz: 1_000.0,
                    gain_db: 2.0,
                    q: 1.4,
                },
                PeqFilter {
                    enabled: false,
                    kind: PeqFilterKind::LowShelf,
                    frequency_hz: 100.0,
                    gain_db: 3.0,
                    q: 0.7,
                },
            ],
        });
        let fx = DspFxControl::default();
        fx.set_crossfeed(true, 700.0, 4.5);
        fx.set_vocal_reduction(0.8);
        fx.set_balance(-0.25);
        let tempo = TempoControl::default();
        tempo.set_speed(1.25);
        tempo.set_pitch_semitones(2.0);
        tempo.set_skip_silence(true);

        let info = build_signal_path(&session, Some("dac-1".to_string()), &eq, &fx, &tempo);
        assert_eq!(info.source_codec.as_deref(), Some("FLAC"));
        assert_eq!(info.source_sample_rate, Some(44_100));
        assert_eq!(info.source_bits_per_sample, Some(24));
        assert_eq!(info.source_channels, Some(2));
        assert_eq!(info.source_bitrate_kbps, Some(1_600));
        assert!(!info.is_dop);
        assert!(!info.is_bit_perfect);
        assert!(info.resampler_active);
        assert_eq!(info.output_sample_rate, Some(48_000));
        assert_eq!(info.output_backend, "WASAPI");
        assert_eq!(info.output_device.as_deref(), Some("dac-1"));
        assert_eq!(info.output_mode, "shared");
        assert_eq!(info.replaygain_db, Some(-3.5));
        assert!(info.geq_active);
        assert!(info.peq_active);
        assert_eq!(info.peq_band_count, 1);
        assert!(info.crossfeed_active);
        assert!((info.vocal_reduction - 0.8).abs() < 1e-6);
        assert!((info.balance - (-0.25)).abs() < 1e-6);
        assert!((info.tempo_speed - 1.25).abs() < 1e-6);
        assert!((info.pitch_semitones - 2.0).abs() < 1e-6);
        assert!(info.skip_silence);
        assert!(info.limiter_active);
    }

    #[test]
    fn build_signal_path_bit_perfect_dop_reports_all_dsp_bypassed() {
        let session = SessionSignalInfo {
            active: true,
            source_props: Some(sample_props(Codec::Dsd, 2_822_400, Some(1), 2, Some(5_645))),
            content_format: Some(PcmFormat {
                sample_rate: 176_400,
                channels: 2,
            }),
            device_format: Some(PcmFormat {
                sample_rate: 176_400,
                channels: 2,
            }),
            is_dop: true,
            is_bit_perfect: true,
            output_backend: "WASAPI Exclusive".to_string(),
            output_mode: OutputMode::Exclusive,
            replaygain_db: Some(-4.0),
        };
        let eq = EqControl::new(EqSettings {
            enabled: true,
            preamp_db: 0.0,
            bands_db: [3.0; 10],
        });
        let fx = DspFxControl::default();
        fx.set_crossfeed(true, 700.0, 4.5);
        fx.set_vocal_reduction(0.9);
        fx.set_balance(0.5);
        let tempo = TempoControl::default();
        tempo.set_speed(1.5);
        tempo.set_pitch_semitones(-3.0);
        tempo.set_skip_silence(true);

        let info = build_signal_path(&session, None, &eq, &fx, &tempo);
        assert_eq!(info.source_codec.as_deref(), Some("DSD"));
        assert_eq!(info.source_sample_rate, Some(2_822_400));
        assert_eq!(info.source_bits_per_sample, Some(1));
        assert!(info.is_dop);
        assert!(info.is_bit_perfect);
        assert!(!info.resampler_active);
        assert_eq!(info.output_sample_rate, Some(176_400));
        assert_eq!(info.output_mode, "exclusive");
        assert_eq!(info.replaygain_db, None);
        assert!(!info.geq_active);
        assert!(!info.peq_active);
        assert_eq!(info.peq_band_count, 0);
        assert!(!info.crossfeed_active);
        assert_eq!(info.vocal_reduction, 0.0);
        assert_eq!(info.balance, 0.0);
        assert_eq!(info.tempo_speed, 1.0);
        assert_eq!(info.pitch_semitones, 0.0);
        assert!(!info.skip_silence);
        assert!(!info.limiter_active);
    }

    #[test]
    fn build_signal_path_exclusive_dsd_to_pcm_bypasses_dsp_but_is_not_bit_perfect() {
        let session = SessionSignalInfo {
            active: true,
            source_props: Some(sample_props(Codec::Dsd, 2_822_400, Some(1), 2, Some(5_645))),
            content_format: Some(PcmFormat {
                sample_rate: 88_200,
                channels: 2,
            }),
            device_format: Some(PcmFormat {
                sample_rate: 88_200,
                channels: 2,
            }),
            is_dop: false,
            is_bit_perfect: true,
            output_backend: "WASAPI Exclusive".to_string(),
            output_mode: OutputMode::Exclusive,
            replaygain_db: Some(-3.0),
        };
        let eq = EqControl::new(EqSettings {
            enabled: true,
            preamp_db: 0.0,
            bands_db: [2.0; 10],
        });
        let fx = DspFxControl::default();
        let tempo = TempoControl::default();

        let info = build_signal_path(&session, None, &eq, &fx, &tempo);
        assert_eq!(info.source_codec.as_deref(), Some("DSD"));
        assert_eq!(info.source_sample_rate, Some(2_822_400));
        assert_eq!(info.source_bits_per_sample, Some(1));
        assert_eq!(info.output_sample_rate, Some(88_200));
        assert!(!info.is_dop);
        assert!(
            !info.is_bit_perfect,
            "32x decimated DSD->PCM must not claim bit-perfect DSD"
        );
        assert!(
            !info.geq_active,
            "exclusive native pipeline still bypasses EQ"
        );
        assert!(!info.limiter_active);
        assert_eq!(info.replaygain_db, None);
    }
}
