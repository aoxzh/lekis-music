//! Output device lookup and Linux ALSA card-index fallback helpers.
//!
//! `cpal 0.18.2` ALSA `host.device_by_id()` normalizes requested IDs by appending `,DEV=0`
//! while `Device::id()` returns raw `HintIter` strings (e.g. `alsa:sysdefault:CARD=DAC`),
//! causing card-level DAC IDs to always fail `device_by_id`. We match `output_devices()`
//! by exact `id` string first, then fall back to `device_by_id`, and on Linux also handle
//! numeric kernel card-index shifts (`hw:CARD=1,DEV=0` -> `hw:CARD=2,DEV=0`) via ALSA card
//! ID / display name matching.

use cpal::traits::{DeviceTrait, HostTrait};
use cpal::{Device, Host};
use lekis_types::{ErrorCode, LekisError, Result};

/// Parsed Linux ALSA PCM identifier components.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct AlsaIdParts {
    pub(crate) prefix: String,
    pub(crate) card: Option<String>,
    pub(crate) dev: Option<u32>,
}

/// Candidate entry used for pure matching logic and unit tests.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct DeviceMatchCandidate {
    pub(crate) id: String,
    pub(crate) name: String,
    pub(crate) alsa_card_id: Option<String>,
}

/// Parse `alsa:<prefix>:...` / `<prefix>:...` device strings into comparable parts.
pub(crate) fn parse_alsa_id_parts(id: &str) -> Option<AlsaIdParts> {
    let raw = id.strip_prefix("alsa:")?;
    let (prefix, rest) = raw.split_once(':')?;
    let prefix = prefix.trim().to_ascii_lowercase();
    if prefix.is_empty() {
        return None;
    }

    let mut card: Option<String> = None;
    let mut dev: Option<u32> = None;

    if rest.contains('=') {
        for part in rest.split(',') {
            let Some((k, v)) = part.split_once('=') else {
                continue;
            };
            match k.trim().to_ascii_uppercase().as_str() {
                "CARD" => {
                    let v = v.trim();
                    if !v.is_empty() {
                        card = Some(v.to_string());
                    }
                }
                "DEV" => {
                    dev = v.trim().parse::<u32>().ok();
                }
                _ => {}
            }
        }
    } else if let Some((c, d)) = rest.split_once(',') {
        let c = c.trim();
        if !c.is_empty() {
            card = Some(c.to_string());
        }
        dev = d.trim().parse::<u32>().ok();
    } else {
        let c = rest.trim();
        if !c.is_empty() {
            card = Some(c.to_string());
        }
    }

    Some(AlsaIdParts { prefix, card, dev })
}

fn is_numeric_card(card: Option<&str>) -> bool {
    card.is_some_and(|c| !c.is_empty() && c.chars().all(|ch| ch.is_ascii_digit()))
}

/// Match `requested_id` against enumerated output devices.
///
/// Order:
/// 1. Exact string equality on `id` (fixes `cpal 0.18.2` ALSA `,DEV=0` mismatch);
/// 2. Named ALSA card (e.g. `CARD=DAC`): match same `(prefix, dev)` against card token or `alsa_card_id`;
/// 3. Numeric ALSA card-index shift (`alsa:hw:CARD=1,DEV=0` -> `alsa:hw:CARD=2,DEV=0`):
///    ONLY match when an explicit non-empty `expected_name` matches `candidate.name`
///    (case-insensitively, trimmed) for the same `(prefix, dev)` — never hijack a remaining
///    onboard `CARD=0` solely because it is the only `hw:...,DEV=0` device left.
pub(crate) fn match_candidate_index(
    requested_id: &str,
    expected_name: Option<&str>,
    candidates: &[DeviceMatchCandidate],
) -> Option<usize> {
    if let Some(idx) = candidates.iter().position(|c| c.id == requested_id) {
        return Some(idx);
    }

    let req_parts = parse_alsa_id_parts(requested_id)?;
    let req_dev = req_parts.dev.unwrap_or(0);

    // If the requested ID uses a named card (e.g. `CARD=DAC`), match same (prefix, dev)
    // against ALSA card ID or case-insensitive card token.
    if let Some(ref req_card) = req_parts.card {
        if !is_numeric_card(Some(req_card.as_str())) {
            if let Some(idx) = candidates.iter().position(|c| {
                let Some(parts) = parse_alsa_id_parts(&c.id) else {
                    return false;
                };
                if parts.prefix != req_parts.prefix || parts.dev.unwrap_or(0) != req_dev {
                    return false;
                }
                parts
                    .card
                    .as_deref()
                    .is_some_and(|card| card.eq_ignore_ascii_case(req_card))
                    || c.alsa_card_id
                        .as_deref()
                        .is_some_and(|card| card.eq_ignore_ascii_case(req_card))
            }) {
                return Some(idx);
            }
        }
    }

    // Numeric card-index shift fallback requires an explicit matching device display name.
    if is_numeric_card(req_parts.card.as_deref()) {
        let expected = expected_name.map(str::trim).filter(|s| !s.is_empty())?;
        return candidates.iter().position(|c| {
            let Some(parts) = parse_alsa_id_parts(&c.id) else {
                return false;
            };
            parts.prefix == req_parts.prefix
                && parts.dev.unwrap_or(0) == req_dev
                && c.name.trim().eq_ignore_ascii_case(expected)
        });
    }
    None
}

/// Match `requested_id` against a list of `OutputDevice`s (exact first, then ALSA fallback).
pub(crate) fn output_device_matches(requested_id: &str, devices: &[super::OutputDevice]) -> bool {
    let candidates: Vec<DeviceMatchCandidate> = devices
        .iter()
        .map(|d| DeviceMatchCandidate {
            id: d.id.clone(),
            name: d.name.clone(),
            alsa_card_id: query_alsa_card_id(&d.id),
        })
        .collect();
    match_candidate_index(requested_id, None, &candidates).is_some()
}

#[cfg(target_os = "linux")]
fn query_alsa_card_id(device_id: &str) -> Option<String> {
    let parts = parse_alsa_id_parts(device_id)?;
    let card = parts.card?;
    let ctl_name = format!("hw:{card}");
    let ctl = alsa::ctl::Ctl::new(&ctl_name, false).ok()?;
    let info = ctl.card_info().ok()?;
    let id = info.get_id().ok()?.trim().to_string();
    (!id.is_empty()).then_some(id)
}

#[cfg(not(target_os = "linux"))]
fn query_alsa_card_id(_device_id: &str) -> Option<String> {
    None
}

/// Find the requested output device from `host`, matching enumerated `d.id()` strings first
/// before falling back to `host.device_by_id`, ALSA card-shift fallback, and system default.
pub(crate) fn find_output_device(host: &Host, device_id: Option<&str>) -> Result<Device> {
    if let Some(id) = device_id {
        if let Ok(iter) = host.output_devices() {
            let mut enumerated: Vec<(Device, DeviceMatchCandidate)> = Vec::new();
            for device in iter {
                let Ok(dev_id) = device.id() else {
                    continue;
                };
                let id_str = dev_id.to_string();
                if id_str == id {
                    return Ok(device);
                }
                let name = device
                    .description()
                    .map(|desc| desc.name().to_string())
                    .unwrap_or_else(|_| id_str.clone());
                let alsa_card_id = query_alsa_card_id(&id_str);
                enumerated.push((
                    device,
                    DeviceMatchCandidate {
                        id: id_str,
                        name,
                        alsa_card_id,
                    },
                ));
            }
            if !enumerated.is_empty() {
                let candidates: Vec<DeviceMatchCandidate> =
                    enumerated.iter().map(|(_, c)| c.clone()).collect();
                if let Some(idx) = match_candidate_index(id, None, &candidates) {
                    tracing::info!(
                        target: "playback::output",
                        requested = %id,
                        matched = %candidates[idx].id,
                        "matched output device via ALSA fallback"
                    );
                    return Ok(enumerated.swap_remove(idx).0);
                }
            }
        }
        if let Ok(parsed) = id.parse::<cpal::DeviceId>() {
            if let Some(device) = host.device_by_id(&parsed) {
                return Ok(device);
            }
        }
        tracing::warn!(
            target: "playback::output",
            device = %id,
            "requested output device not found, falling back to default"
        );
    }
    host.default_output_device()
        .ok_or_else(|| LekisError::new(ErrorCode::Unsupported, "no audio output device"))
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn parses_alsa_hint_and_hw_ids() {
        assert_eq!(
            parse_alsa_id_parts("alsa:sysdefault:CARD=DAC"),
            Some(AlsaIdParts {
                prefix: "sysdefault".into(),
                card: Some("DAC".into()),
                dev: None,
            })
        );
        assert_eq!(
            parse_alsa_id_parts("alsa:hw:CARD=2,DEV=1"),
            Some(AlsaIdParts {
                prefix: "hw".into(),
                card: Some("2".into()),
                dev: Some(1),
            })
        );
        assert_eq!(
            parse_alsa_id_parts("alsa:hw:1,0"),
            Some(AlsaIdParts {
                prefix: "hw".into(),
                card: Some("1".into()),
                dev: Some(0),
            })
        );
    }

    #[test]
    fn exact_id_matches_card_level_alsa_hint_without_dev_mutation() {
        let candidates = vec![
            DeviceMatchCandidate {
                id: "alsa:default".into(),
                name: "Default".into(),
                alsa_card_id: None,
            },
            DeviceMatchCandidate {
                id: "alsa:sysdefault:CARD=DAC".into(),
                name: "USB Audio DAC".into(),
                alsa_card_id: Some("DAC".into()),
            },
        ];
        assert_eq!(
            match_candidate_index("alsa:sysdefault:CARD=DAC", None, &candidates),
            Some(1)
        );
    }

    #[test]
    fn alsa_fallback_matches_shifted_card_index_same_prefix_and_dev() {
        let candidates = vec![
            DeviceMatchCandidate {
                id: "alsa:plughw:CARD=2,DEV=0".into(),
                name: "USB DAC Plug".into(),
                alsa_card_id: Some("DAC".into()),
            },
            DeviceMatchCandidate {
                id: "alsa:hw:CARD=2,DEV=0".into(),
                name: "USB DAC Direct".into(),
                alsa_card_id: Some("DAC".into()),
            },
            DeviceMatchCandidate {
                id: "alsa:hw:CARD=2,DEV=1".into(),
                name: "USB DAC S/PDIF".into(),
                alsa_card_id: Some("DAC".into()),
            },
        ];
        // Numeric CARD=N shift requires an explicit matching device name.
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=1,DEV=0", None, &candidates),
            None
        );
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=1,DEV=0", Some("USB DAC Direct"), &candidates),
            Some(1)
        );
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=DAC,DEV=0", None, &candidates),
            Some(1)
        );
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=DAC,DEV=1", None, &candidates),
            Some(2)
        );
    }

    #[test]
    fn unplugged_numeric_card_does_not_hijack_remaining_onboard_card() {
        let candidates = vec![DeviceMatchCandidate {
            id: "alsa:hw:CARD=0,DEV=0".into(),
            name: "HDA Intel PCH".into(),
            alsa_card_id: Some("PCH".into()),
        }];
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=1,DEV=0", None, &candidates),
            None
        );
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=1,DEV=0", Some("USB Audio DAC"), &candidates),
            None
        );
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=1,DEV=0", Some(" HDA Intel PCH "), &candidates),
            Some(0)
        );
    }

    #[test]
    fn alsa_fallback_does_not_cross_match_wrong_prefix_or_dev() {
        let candidates = vec![DeviceMatchCandidate {
            id: "alsa:plughw:CARD=2,DEV=0".into(),
            name: "USB DAC".into(),
            alsa_card_id: Some("DAC".into()),
        }];
        assert_eq!(
            match_candidate_index("alsa:hw:CARD=1,DEV=0", Some("USB DAC"), &candidates),
            None
        );
        assert_eq!(
            match_candidate_index("alsa:plughw:CARD=1,DEV=1", Some("USB DAC"), &candidates),
            None
        );
    }
}
