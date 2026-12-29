//! 核心运行时设置实时生效（倍速 / 跳过静音 / EQ / 交叉淡变 / 交叉馈送 / 缓存上限等）。

use super::Services;
use crate::{resolver, settings, stream_cache};
use lekis_playback::EngineCommand;

impl Services {
    pub(crate) fn set_tracked_speed(&self, speed: f32) -> (f32, bool) {
        let clamped = if speed.is_finite() {
            speed.clamp(0.5, 3.0)
        } else {
            1.0
        };
        self.playback_speed_bits
            .store(clamped.to_bits(), std::sync::atomic::Ordering::Release);
        let skip = self.skip_silence.load(std::sync::atomic::Ordering::Acquire);
        (clamped, skip)
    }

    pub(crate) fn set_tracked_skip_silence(&self, enabled: bool) -> (f32, bool) {
        self.skip_silence
            .store(enabled, std::sync::atomic::Ordering::Release);
        let speed = f32::from_bits(
            self.playback_speed_bits
                .load(std::sync::atomic::Ordering::Acquire),
        );
        (speed, enabled)
    }

    fn apply_tracked_crossfeed(&self) {
        let enabled = self
            .crossfeed_enabled
            .load(std::sync::atomic::Ordering::Acquire);
        let preset = self
            .crossfeed_preset
            .lock()
            .map(|p| p.clone())
            .unwrap_or_else(|_| "default".into());
        let (cutoff_hz, feed_db) = crossfeed_preset_params(&preset);
        let _ = self.engine.send(EngineCommand::SetCrossfeed {
            enabled,
            cutoff_hz,
            feed_db,
        });
    }

    /// 让一个设置项立即生效（启动时和每次 `set_setting` 后调用）。
    pub(crate) fn apply_setting(&self, key: &str, value: Option<&str>) {
        match key {
            settings::GAPLESS => {
                let enabled = value.map(|v| v.trim() != "false").unwrap_or(true);
                let _ = self.engine.send(EngineCommand::SetGapless(enabled));
            }
            settings::AUTO_SKIP_UNPLAYABLE => {
                let enabled = value
                    .map(|v| v.trim() != "false" && v.trim() != "0")
                    .unwrap_or(true);
                let _ = self
                    .engine
                    .send(EngineCommand::SetAutoSkipUnplayable(enabled));
            }
            settings::REPLAYGAIN => self
                .resolver
                .set_replaygain_mode(resolver::ReplayGainMode::from_setting(value)),
            settings::EQ_ENABLED => {
                let mut current = self.eq.settings();
                current.enabled = value
                    .map(|value| value.trim() != "false" && value.trim() != "0")
                    .unwrap_or(false);
                self.eq.set(current);
            }
            settings::EQ_PREAMP => {
                let mut current = self.eq.settings();
                current.preamp_db = value
                    .and_then(|value| value.trim().parse::<f32>().ok())
                    .unwrap_or(0.0);
                self.eq.set(current);
            }
            settings::EQ_BANDS => {
                let mut current = self.eq.settings();
                if let Some(bands) = value.and_then(|value| {
                    serde_json::from_str::<Vec<f32>>(value)
                        .ok()
                        .map(|bands| lekis_playback::EqSettings::new(true, 0.0, &bands))
                }) {
                    current.bands_db = bands.bands_db;
                }
                self.eq.set(current);
            }
            settings::EQ_PRESET => {}
            crate::equalizer::SETTING_PEQ => {
                let peq = crate::equalizer::peq_from_json(value);
                self.eq.set_peq(&peq.to_playback());
            }
            settings::CROSSFADE_MS => {
                let ms = value
                    .and_then(|v| v.trim().parse::<u32>().ok())
                    .unwrap_or(0)
                    .min(lekis_playback::MAX_CROSSFADE_MS);
                self.crossfade.set_duration_ms(ms);
                let _ = self.engine.send(EngineCommand::SetCrossfade {
                    duration_ms: ms,
                    smart_silence: self.crossfade.smart_silence(),
                });
            }
            settings::CROSSFADE_SMART_SILENCE => {
                let enabled = value
                    .map(|v| v.trim() != "false" && v.trim() != "0")
                    .unwrap_or(true);
                self.crossfade.set_smart_silence(enabled);
                let _ = self.engine.send(EngineCommand::SetCrossfade {
                    duration_ms: self.crossfade.duration_ms(),
                    smart_silence: enabled,
                });
            }
            settings::STREAM_CACHE_LIMIT_MB => {
                let mb = value
                    .and_then(|v| v.trim().parse::<u64>().ok())
                    .unwrap_or(stream_cache::DEFAULT_STREAM_CACHE_LIMIT_MB);
                self.stream_cache.set_limit_mb(mb);
            }
            settings::PLAYBACK_SPEED => {
                let speed = value
                    .and_then(|v| v.trim().parse::<f32>().ok())
                    .unwrap_or(1.0);
                let (speed, skip_silence) = self.set_tracked_speed(speed);
                let _ = self.engine.send(EngineCommand::SetTempo {
                    speed,
                    skip_silence,
                });
            }
            settings::SKIP_SILENCE => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                let (speed, skip_silence) = self.set_tracked_skip_silence(enabled);
                let _ = self.engine.send(EngineCommand::SetTempo {
                    speed,
                    skip_silence,
                });
            }
            settings::PITCH_SEMITONES => {
                let semitones = value
                    .and_then(|v| v.trim().parse::<f32>().ok())
                    .filter(|v| v.is_finite())
                    .map(|v| v.clamp(-12.0, 12.0))
                    .unwrap_or(0.0);
                let _ = self.engine.send(EngineCommand::SetPitch(semitones));
            }
            settings::CROSSFEED_ENABLED => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                self.crossfeed_enabled
                    .store(enabled, std::sync::atomic::Ordering::Release);
                self.apply_tracked_crossfeed();
            }
            settings::CROSSFEED_PRESET => {
                let preset = value
                    .map(str::trim)
                    .filter(|v| !v.is_empty())
                    .unwrap_or("default")
                    .to_string();
                if let Ok(mut guard) = self.crossfeed_preset.lock() {
                    *guard = preset;
                }
                self.apply_tracked_crossfeed();
            }
            settings::BALANCE => {
                let balance = value
                    .and_then(|v| v.trim().parse::<f32>().ok())
                    .filter(|v| v.is_finite())
                    .map(|v| v.clamp(-1.0, 1.0))
                    .unwrap_or(0.0);
                let _ = self.engine.send(EngineCommand::SetBalance(balance));
            }
            settings::DOP_ENABLED => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                let _ = self.engine.send(EngineCommand::SetDopEnabled(enabled));
            }
            settings::OUTPUT_DEVICE => {
                let device_id = value
                    .map(str::trim)
                    .filter(|v| !v.is_empty())
                    .map(str::to_string);
                let _ = self.engine.send(EngineCommand::SetOutputDevice(device_id));
            }
            settings::OUTPUT_MODE => {
                let mode = match value.map(|v| v.trim().to_ascii_lowercase()).as_deref() {
                    Some("exclusive") => lekis_playback::OutputMode::Exclusive,
                    _ => lekis_playback::OutputMode::Shared,
                };
                let _ = self.engine.send(EngineCommand::SetOutputMode(mode));
            }
            settings::AUTOPLAY_ENABLED => {
                let enabled = value
                    .map(|v| v.trim() == "true" || v.trim() == "1")
                    .unwrap_or(false);
                self.autoplay_enabled
                    .store(enabled, std::sync::atomic::Ordering::Release);
                if enabled {
                    self.autoplay_notify.notify_one();
                }
            }
            settings::HOME_SSIDS => {
                if let Ok(env) = self.network_env.read() {
                    let away = crate::platform::evaluate_network_away(&env, value);
                    self.health.set_network(if away {
                        crate::selection::NetworkContext::Away
                    } else {
                        crate::selection::NetworkContext::Home
                    });
                }
            }
            settings::MOBILE_STREAM_QUALITY => self.resolver.set_mobile_stream_quality(
                crate::selection::MobileStreamQuality::from_setting(value),
            ),
            settings::PAUSE_ON_METERED => {
                let enabled = value
                    .map(|v| v.trim() != "false" && v.trim() != "0")
                    .unwrap_or(true);
                self.pause_on_metered
                    .store(enabled, std::sync::atomic::Ordering::Release);
                self.refresh_background_throttle();
            }
            _ => {}
        }
    }
}

/// BS2B 交叉馈送预设参数（与 UI `equalizer_page.dart` 中 `_CrossfeedPreset` 保持一致）。
fn crossfeed_preset_params(preset: &str) -> (f32, f32) {
    match preset {
        "cmoy" => (700.0, 6.0),
        "jmeier" => (650.0, 9.5),
        _ => (700.0, 4.5),
    }
}

/// Resolve the startup `(output_device, allow_exclusive)` target from saved settings
/// and currently enumerated devices.
///
/// - In headless environments (`devices.is_empty()`), keeps the saved preference verbatim.
/// - When other devices are online but a saved external DAC is offline, returns `(None, false)`
///   so we neither queue an invalid ID, apply the unplugged DAC's EQ to laptop speakers, nor
///   force fallback speakers into `Exclusive` mode.
pub(crate) fn resolve_startup_output_target(
    saved_device_id: Option<&str>,
    saved_device_name: Option<&str>,
    want_exclusive: bool,
    devices: &[lekis_playback::OutputDevice],
) -> (Option<String>, bool) {
    let Some(id) = saved_device_id.map(str::trim).filter(|s| !s.is_empty()) else {
        let allow_exclusive = if !want_exclusive {
            false
        } else if devices.is_empty() {
            true
        } else {
            devices
                .iter()
                .find(|d| d.is_default)
                .is_some_and(|d| d.supports_exclusive)
        };
        return (None, allow_exclusive);
    };

    if devices.is_empty() {
        return (Some(id.to_string()), want_exclusive);
    }

    if let Some(exact) = devices.iter().find(|d| d.id == id) {
        return (
            Some(exact.id.clone()),
            want_exclusive && exact.supports_exclusive,
        );
    }

    if let Some(name) = saved_device_name.map(str::trim).filter(|s| !s.is_empty()) {
        let prefix = id
            .strip_prefix("alsa:")
            .and_then(|r| r.split_once(':'))
            .map(|(p, _)| format!("alsa:{p}:"));
        if let Some(matched) = devices.iter().find(|d| {
            d.name.trim().eq_ignore_ascii_case(name)
                && prefix.as_deref().is_none_or(|p| d.id.starts_with(p))
        }) {
            return (
                Some(matched.id.clone()),
                want_exclusive && matched.supports_exclusive,
            );
        }
    }

    // Other devices are online, saved DAC is genuinely offline at t=0:
    // fall back to system default in Shared mode and default EQ.
    (None, false)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_playback::OutputDevice;

    fn dev(id: &str, name: &str, is_default: bool, supports_exclusive: bool) -> OutputDevice {
        OutputDevice {
            id: id.into(),
            name: name.into(),
            is_default,
            supports_exclusive,
        }
    }

    #[test]
    fn offline_saved_dac_falls_back_to_default_shared_mode() {
        let online = vec![dev("alsa:hw:CARD=0,DEV=0", "HDA Intel PCH", true, true)];
        let (target, exclusive) = resolve_startup_output_target(
            Some("alsa:hw:CARD=1,DEV=0"),
            Some("USB Audio DAC"),
            true,
            &online,
        );
        assert_eq!(target, None);
        assert!(
            !exclusive,
            "unplugged DAC exclusive preference must never lock fallback speakers"
        );
    }

    #[test]
    fn online_shifted_alsa_card_matches_by_name_and_prefix() {
        let online = vec![
            dev("alsa:hw:CARD=0,DEV=0", "HDA Intel PCH", true, false),
            dev("alsa:plughw:CARD=2,DEV=0", "USB Audio DAC", false, true),
            dev("alsa:hw:CARD=2,DEV=0", "USB Audio DAC", false, true),
        ];
        let (target, exclusive) = resolve_startup_output_target(
            Some("alsa:hw:CARD=1,DEV=0"),
            Some("USB Audio DAC"),
            true,
            &online,
        );
        assert_eq!(target.as_deref(), Some("alsa:hw:CARD=2,DEV=0"));
        assert!(exclusive);
    }

    #[test]
    fn headless_and_exact_matches_respect_device_exclusive_capability() {
        assert_eq!(
            resolve_startup_output_target(Some("dac-1"), None, true, &[]),
            (Some("dac-1".into()), true)
        );
        let online = vec![dev("speakers", "Built-in", true, false)];
        assert_eq!(
            resolve_startup_output_target(Some("speakers"), None, true, &online),
            (Some("speakers".into()), false)
        );
        assert_eq!(
            resolve_startup_output_target(None, None, true, &online),
            (None, false)
        );
    }
}
