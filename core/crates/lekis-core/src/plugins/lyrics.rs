use super::{PluginInfo, PluginManager};
use lekis_enrich::{Candidate, LyricsPayload, TrackHint, AUTO_APPLY_THRESHOLD};
use lekis_plugin_host::Capability;
use lekis_types::{LyricsFormat, Result, SourceKind, TrackId};
use serde::Deserialize;
use serde_json::json;
use std::collections::HashMap;
use std::time::Duration;

#[derive(Deserialize)]
struct PluginLyrics {
    content: String,
    format: LyricsFormat,
    #[serde(default)]
    translation: Option<String>,
    confidence: Option<f32>,
}

/// Normalize LRC timestamp tags (e.g. `[01:02.34]` / `[01:02.340]`) to milliseconds for matching.
fn parse_lrc_line_timestamp(line: &str) -> Option<(u64, &str, &str)> {
    let trimmed = line.trim_start();
    if !trimmed.starts_with('[') {
        return None;
    }
    let close = trimmed.find(']')?;
    let inner = &trimmed[1..close];
    let (mins_str, rest) = inner.split_once(':')?;
    let mins: u64 = mins_str.parse().ok()?;
    let (secs_str, frac_str) = match rest.split_once('.').or_else(|| rest.split_once(':')) {
        Some((s, f)) => (s, Some(f)),
        None => (rest, None),
    };
    let secs: u64 = secs_str.parse().ok()?;
    let millis = match frac_str {
        None | Some("") => 0,
        Some(f) => {
            if !f.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            match f.len() {
                1 => f.parse::<u64>().ok()? * 100,
                2 => f.parse::<u64>().ok()? * 10,
                _ => f[..3].parse::<u64>().ok()?,
            }
        }
    };
    let total_ms = mins
        .saturating_mul(60_000)
        .saturating_add(secs.saturating_mul(1_000))
        .saturating_add(millis);
    Some((total_ms, &trimmed[..=close], &trimmed[close + 1..]))
}

/// Interleave plugin-provided `translation` lyrics with `primary` lyrics so the bilingual parser renders both.
pub(crate) fn merge_plugin_lyrics_translation(
    format: LyricsFormat,
    primary: &str,
    translation: &str,
) -> String {
    let trans_trimmed = translation.trim();
    if trans_trimmed.is_empty() {
        return primary.to_string();
    }
    match format {
        LyricsFormat::Ttml => {
            // Do not inject raw text outside TTML XML, which would break XML parsing.
            primary.to_string()
        }
        LyricsFormat::Lrc | LyricsFormat::EnhancedLrc => {
            let mut trans_by_ms: std::collections::BTreeMap<u64, String> =
                std::collections::BTreeMap::new();
            for line in trans_trimmed.lines() {
                if let Some((ms, _, body)) = parse_lrc_line_timestamp(line) {
                    let body = body.trim();
                    if !body.is_empty() {
                        trans_by_ms.entry(ms).or_insert_with(|| body.to_string());
                    }
                }
            }
            if !trans_by_ms.is_empty() {
                let mut out = String::with_capacity(primary.len() + trans_trimmed.len() + 16);
                let mut matched_any = false;
                for line in primary.lines() {
                    out.push_str(line);
                    out.push('\n');
                    if let Some((ms, tag, body)) = parse_lrc_line_timestamp(line) {
                        if !body.trim().is_empty() {
                            if let Some(t) = trans_by_ms.get(&ms) {
                                out.push_str(tag);
                                out.push_str(t);
                                out.push('\n');
                                matched_any = true;
                            }
                        }
                    }
                }
                if matched_any {
                    return out.trim_end_matches('\n').to_string();
                }
                // No exact timestamp match (e.g. offset or different timestamps): append timestamped lines.
                return format!("{}\n{}", primary.trim_end(), trans_trimmed);
            }
            // Untimestamped translation: pair line-by-line if non-empty lyric counts match.
            let trans_lines: Vec<&str> = trans_trimmed
                .lines()
                .map(str::trim)
                .filter(|l| !l.is_empty())
                .collect();
            let lyric_count = primary
                .lines()
                .filter(|l| {
                    parse_lrc_line_timestamp(l).is_some_and(|(_, _, body)| !body.trim().is_empty())
                })
                .count();
            if !trans_lines.is_empty() && lyric_count == trans_lines.len() {
                let mut out = String::with_capacity(primary.len() + trans_trimmed.len() + 16);
                let mut idx = 0;
                for line in primary.lines() {
                    out.push_str(line);
                    out.push('\n');
                    if let Some((_, tag, body)) = parse_lrc_line_timestamp(line) {
                        if !body.trim().is_empty() {
                            if let Some(t) = trans_lines.get(idx) {
                                out.push_str(tag);
                                out.push_str(t);
                                out.push('\n');
                            }
                            idx += 1;
                        }
                    }
                }
                return out.trim_end_matches('\n').to_string();
            }
            format!("{}\n\n{}", primary.trim_end(), trans_trimmed)
        }
        LyricsFormat::Plain => {
            let orig_lines: Vec<&str> = primary
                .lines()
                .map(str::trim)
                .filter(|l| !l.is_empty())
                .collect();
            let trans_lines: Vec<&str> = trans_trimmed
                .lines()
                .map(str::trim)
                .filter(|l| !l.is_empty())
                .collect();
            if !orig_lines.is_empty() && orig_lines.len() == trans_lines.len() {
                let mut out = String::with_capacity(primary.len() + trans_trimmed.len() + 16);
                for (o, t) in orig_lines.iter().zip(trans_lines.iter()) {
                    out.push_str(o);
                    out.push('\n');
                    out.push_str(t);
                    out.push('\n');
                }
                return out.trim_end_matches('\n').to_string();
            }
            format!("{}\n\n{}", primary.trim_end(), trans_trimmed)
        }
    }
}

impl PluginManager {
    pub(crate) async fn lyric_candidates(
        &self,
        plugins: Vec<PluginInfo>,
        id: TrackId,
        hint: &TrackHint,
    ) -> Result<Vec<Candidate<LyricsPayload>>> {
        let mut origins = HashMap::new();
        for file in self.library.track_files(id).await? {
            if file.source_kind == SourceKind::Plugin {
                if let Some(external) = file.external_id {
                    let source = self.library.get_source(file.source_id).await?;
                    origins.insert(source.root_path, external);
                }
            }
        }
        let track = json!({"title": hint.title, "artists": hint.artists, "album": hint.album, "durationMs": hint.duration_ms, "mbidRecording": hint.mbid_recording});
        let mut candidates = Vec::new();
        let deadline = tokio::time::Instant::now() + Duration::from_secs(8);
        let mut plugins = plugins;
        plugins.sort_by_key(|p| !origins.contains_key(&p.id));
        for plugin in plugins.into_iter().filter(|p| p.enabled) {
            let origin = origins.get(&plugin.id);
            let provides_lyrics = plugin.kinds.iter().any(|k| k == "lyrics");
            let mygo_origin = origin.is_some() && plugin.compatibility.as_deref() == Some("mygo");
            if !(provides_lyrics || mygo_origin) {
                continue;
            }
            if tokio::time::Instant::now() >= deadline {
                break;
            }
            let params = json!({"id": origin, "track": track});
            let until = deadline.min(tokio::time::Instant::now() + Duration::from_secs(4));
            let Ok(Ok(value)) =
                tokio::time::timeout_at(until, self.call(&plugin.id, Capability::Lyrics, params))
                    .await
            else {
                continue;
            };
            let Ok(result) = serde_json::from_value::<PluginLyrics>(value) else {
                continue;
            };
            if result.content.trim().is_empty() || result.content.len() > 1024 * 1024 {
                continue;
            }
            let content = match result.translation.as_deref() {
                Some(trans)
                    if !trans.trim().is_empty()
                        && result.content.len().saturating_add(trans.len()) <= 2 * 1024 * 1024 =>
                {
                    merge_plugin_lyrics_translation(result.format, &result.content, trans)
                }
                _ => result.content,
            };
            // Only a source receiving its own item ID can establish identity directly.
            let maximum = if origin.is_some() {
                1.0
            } else {
                AUTO_APPLY_THRESHOLD - 0.01
            };
            candidates.push(Candidate {
                payload: LyricsPayload {
                    format: result.format,
                    content,
                },
                source: format!("plugin:{}", plugin.id),
                matched: hint.clone(),
                provider_confidence: result.confidence.unwrap_or(maximum).clamp(0.0, maximum),
            });
        }
        Ok(candidates)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_lrc_line_timestamp_rejects_non_ascii_utf8_fraction_without_panicking() {
        assert_eq!(parse_lrc_line_timestamp("[00:01.1中]hello"), None);
        assert_eq!(parse_lrc_line_timestamp("[00:01.😀]hello"), None);
        assert_eq!(parse_lrc_line_timestamp("[00:01.12x]hello"), None);
        assert_eq!(
            parse_lrc_line_timestamp("[00:01.2]a"),
            Some((1_200, "[00:01.2]", "a"))
        );
        assert_eq!(
            parse_lrc_line_timestamp("[00:01.23]b"),
            Some((1_230, "[00:01.23]", "b"))
        );
        assert_eq!(
            parse_lrc_line_timestamp("[00:01.2345]c"),
            Some((1_234, "[00:01.2345]", "c"))
        );
    }
}
