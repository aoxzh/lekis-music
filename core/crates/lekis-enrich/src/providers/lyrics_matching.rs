//! Conservative lyric identity checks, including explicit kana-script equivalents.
use super::{LyricsFormat, TrackHint};

pub(crate) fn width_fold(value: &str) -> String {
    value
        .chars()
        .map(|ch| match ch {
            '\u{ff01}'..='\u{ff5e}' => char::from_u32(ch as u32 - 0xfee0).unwrap_or(ch),
            '\u{3000}' => ' ',
            _ => ch,
        })
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn key(value: &str) -> String {
    width_fold(value)
        .chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(char::to_lowercase)
        .collect()
}

// Only the one-to-one modern kana range is converted. Kanji readings and
// half-width or compatibility forms are deliberately not inferred.
fn kana_fold(value: &str) -> String {
    value
        .chars()
        .map(|c| match c {
            '\u{30a1}'..='\u{30f6}' => char::from_u32(c as u32 - 0x60).unwrap_or(c),
            _ => c,
        })
        .collect()
}

fn kana_alternate(value: &str, to_katakana: bool) -> String {
    value
        .chars()
        .map(|c| match c {
            '\u{3041}'..='\u{3096}' if to_katakana => char::from_u32(c as u32 + 0x60).unwrap_or(c),
            '\u{30a1}'..='\u{30f6}' if !to_katakana => char::from_u32(c as u32 - 0x60).unwrap_or(c),
            _ => c,
        })
        .collect()
}

fn equivalent_kana(a: &str, b: &str) -> bool {
    let (a, b) = (key(a), key(b));
    a != b && kana_fold(&a) == kana_fold(&b)
}

fn is_media_label(value: &str) -> bool {
    matches!(
        key(value).as_str(),
        "officialmusicvideo"
            | "officialvideo"
            | "officialaudio"
            | "musicvideo"
            | "lyricvideo"
            | "lyricsvideo"
            | "officialmv"
            | "mv"
            | "pv"
            | "公式mv"
            | "公式musicvideo"
            | "歌詞付き"
    )
}

pub(super) fn clean_title(title: &str, artists: &[String]) -> String {
    let mut out = width_fold(title);
    // Quoted titles in official uploads are safe only when the prefix identifies
    // the tagged artist. Do not extract arbitrary anime names from brackets.
    for (open, close) in [('「', '」'), ('『', '』')] {
        if let Some((prefix, rest)) = out.split_once(open) {
            if let Some((name, suffix)) = rest.split_once(close) {
                if !name.trim().is_empty()
                    && is_media_label(suffix)
                    && artists.iter().any(|a| key(a) == key(prefix))
                {
                    return name.trim().to_string();
                }
            }
        }
    }
    loop {
        let before = out.clone();
        for (open, close) in [('(', ')'), ('[', ']'), ('【', '】')] {
            if out.ends_with(close) {
                if let Some(pos) = out.rfind(open) {
                    if pos > 0
                        && is_media_label(&out[pos + open.len_utf8()..out.len() - close.len_utf8()])
                    {
                        out.truncate(pos);
                        out = out
                            .trim()
                            .trim_end_matches(['-', '–', '—', '|'])
                            .trim()
                            .to_string();
                    }
                }
            }
        }
        for suffix in [
            "Official Music Video",
            "Official Video",
            "Official Audio",
            "Music Video",
            "Lyric Video",
            "Official MV",
        ] {
            if out.to_lowercase().ends_with(&suffix.to_lowercase()) && out.len() > suffix.len() {
                out.truncate(out.len() - suffix.len());
                out = out
                    .trim()
                    .trim_end_matches(['-', '–', '—', '|'])
                    .trim()
                    .to_string();
            }
        }
        if out == before {
            return out;
        }
    }
}

pub(super) fn normalized_hint(hint: &TrackHint) -> TrackHint {
    TrackHint {
        title: clean_title(&hint.title, &hint.artists),
        artists: hint.artists.iter().map(|a| width_fold(a)).collect(),
        album: hint.album.as_ref().map(|a| width_fold(a)),
        ..hint.clone()
    }
}

// Upload captions start with quality / format labels such as `【官方MV】`,
// `【4K/Hi-Res】` or `[Official Video]`. They describe the video, not the song,
// so strip them before looking for an artist/title pair.
fn is_caption_label(value: &str) -> bool {
    let compact = key(value);
    if compact.is_empty() {
        return false;
    }
    if is_media_label(value) {
        return true;
    }
    const MARKERS: &[&str] = &[
        "官方",
        "视频",
        "影片",
        "中字",
        "字幕",
        "双字",
        "完整版",
        "高清",
        "无损",
        "试听",
        "现场",
        "official",
        "musicvideo",
        "lyricvideo",
        "video",
        "audio",
        "mv",
        "pv",
        "4k",
        "8k",
        "hires",
        "1080p",
        "720p",
        "hd",
        "remaster",
    ];
    MARKERS.iter().any(|marker| compact.contains(marker))
}

fn strip_leading_caption_labels(mut value: &str) -> &str {
    loop {
        let mut stripped = false;
        for (open, close) in [('【', '】'), ('[', ']')] {
            let Some(inner) = value.strip_prefix(open) else {
                continue;
            };
            let Some((label, tail)) = inner.split_once(close) else {
                continue;
            };
            if !is_caption_label(label) {
                continue;
            }
            value = tail.trim_start_matches(|c: char| {
                c.is_whitespace() || matches!(c, '｜' | '|' | '·' | '-' | '–' | '—')
            });
            stripped = true;
            break;
        }
        if !stripped {
            return value;
        }
    }
}

/// Whether `value` begins with a media label such as `Official Music Video`,
/// even when a performer or `VOCAL: ...` note follows it.
fn starts_with_media_label(value: &str) -> bool {
    if is_media_label(value) {
        return true;
    }
    let mut prefix = String::new();
    for word in value.split_whitespace().take(5) {
        if !prefix.is_empty() {
            prefix.push(' ');
        }
        prefix.push_str(word);
        if is_media_label(&prefix) {
            return true;
        }
    }
    value
        .split(['-', '–', '—', '|'])
        .next()
        .is_some_and(is_media_label)
}

/// Quoted titles (「」, 『』, 《》) are explicit in a way that a bare dash is not.
/// Anime uploads put the work and OP/ED label before the song; everything else
/// is normally `Artist「Song」` or `Artist《Song》`.
fn quoted_identity(value: &str) -> Option<(String, String)> {
    for (open, close) in [('「', '」'), ('『', '』'), ('《', '》')] {
        let Some((context, rest)) = value.split_once(open) else {
            continue;
        };
        let Some((song, tail)) = rest.split_once(close) else {
            continue;
        };
        let (context, song, tail) = (context.trim(), song.trim(), tail.trim());
        if context.is_empty() || song.is_empty() {
            continue;
        }
        let context_key = key(context);
        let anime_theme = [
            "op主题曲",
            "ed主题曲",
            "op主題歌",
            "ed主題歌",
            "オープニングテーマ",
            "エンディングテーマ",
        ]
        .iter()
        .any(|label| context_key.ends_with(label));
        if anime_theme {
            let artist = tail
                .split(['【', '〖', '[', '(', '（'])
                .next()
                .unwrap_or("")
                .trim();
            if !artist.is_empty() {
                return Some((song.to_string(), artist.to_string()));
            }
        }
        if tail.is_empty() || starts_with_media_label(tail) {
            return Some((song.to_string(), context.to_string()));
        }
    }
    None
}

fn separator_identities(value: &str, had_caption: bool, hint: &TrackHint) -> Vec<(String, String)> {
    let tagged = |part: &str| hint.artists.iter().any(|artist| key(artist) == key(part));
    let mut out = Vec::new();
    for (offset, separator) in value.match_indices(['|', '–', '—', '-', '/']) {
        let (left, right) = (&value[..offset], &value[offset + separator.len()..]);
        let (first, second) = (left.trim(), right.trim());
        if first.is_empty() || second.is_empty() {
            continue;
        }
        if tagged(second) {
            out.push((first.into(), second.into()));
        } else if tagged(first) {
            out.push((second.into(), first.into()));
        } else {
            let spaced = left.ends_with(' ') && right.starts_with(' ');
            let version_word = matches!(
                key(second).as_str(),
                "live" | "remix" | "cover" | "acoustic" | "instrumental"
            );
            if (separator == "|" || spaced)
                && !value[offset + separator.len()..].contains(['|', '—', '–'])
                && !version_word
            {
                out.push((second.into(), first.into()));
            } else if separator == "-" && had_caption {
                // `【官方MV】念-薛之谦` and `【官方MV】薛之谦-念` are both common.
                // Both orientations are search hints; the identity gate still
                // requires the candidate to agree on title, artist and version.
                let before = left.chars().next_back();
                let after = right.chars().next();
                if before.is_some_and(|c| !c.is_ascii_alphanumeric())
                    && after.is_some_and(|c| !c.is_ascii_alphanumeric())
                {
                    out.push((first.into(), second.into()));
                    out.push((second.into(), first.into()));
                }
            }
        }
        if !out.is_empty() {
            break;
        }
    }
    out
}

// Video platforms often supply the uploader as artist. Extract explicit
// artist/title pairs only as a search hint; it is not trusted for auto-apply.
fn video_identities(hint: &TrackHint) -> Vec<(String, String)> {
    let folded = width_fold(&hint.title);
    let body = strip_leading_caption_labels(&folded);
    let had_caption = body.len() != folded.len();
    let clean = clean_title(body, &[]);
    let mut out = Vec::new();
    let mut push = |song: String, artist: String| {
        let pair = (song.trim().to_string(), artist.trim().to_string());
        if !pair.0.is_empty() && !pair.1.is_empty() && !out.contains(&pair) {
            out.push(pair);
        }
    };
    if let Some((song, artist)) = quoted_identity(body).or_else(|| quoted_identity(&clean)) {
        push(song, artist);
    }
    for (song, artist) in separator_identities(&clean, had_caption, hint) {
        push(song, artist);
    }
    out
}

fn space_scripts(text: &str) -> String {
    let mut out = String::new();
    let mut previous = None;
    for ch in text.chars() {
        let script = match ch {
            'a'..='z' | 'A'..='Z' => Some(false),
            '\u{3040}'..='\u{30ff}' | '\u{3400}'..='\u{9fff}' | '\u{ac00}'..='\u{d7a3}' => {
                Some(true)
            }
            _ => None,
        };
        if previous.is_some() && script.is_some() && previous != script {
            out.push(' ');
        }
        out.push(ch);
        previous = script;
    }
    out
}

pub(crate) fn search_variants(hint: &TrackHint) -> Vec<(String, Option<String>)> {
    let artist = hint
        .artists
        .iter()
        .find(|a| !a.trim().is_empty())
        .map(|a| a.trim().to_string());
    let mut variants = Vec::new();
    let mut push = |title: String, artist: Option<String>| {
        let query = (title, artist);
        if !query.0.is_empty() && !variants.contains(&query) {
            variants.push(query);
        }
    };
    push(hint.title.trim().into(), artist.clone());
    let clean = clean_title(&hint.title, &hint.artists);
    let identities = video_identities(hint);
    for (song, performer) in &identities {
        push(song.clone(), Some(performer.clone()));
    }
    push(clean.clone(), artist.clone());
    let (song, performer) = identities.first().map_or_else(
        || (clean.clone(), artist.clone()),
        |(song, performer)| (song.clone(), Some(performer.clone())),
    );
    push(space_scripts(&song), performer);
    if artist.is_some() {
        push(clean, None);
    }
    // Keep every existing search first, then add at most four script alternatives.
    // Each remains subject to the original identity and version gates.
    let original = variants.clone();
    for (title, artist) in original {
        for to_katakana in [false, true] {
            let alternate = (
                kana_alternate(&title, to_katakana),
                artist.as_ref().map(|a| kana_alternate(a, to_katakana)),
            );
            if alternate != (title.clone(), artist.clone()) && !variants.contains(&alternate) {
                variants.push(alternate);
                if variants.len() >= 8 {
                    return variants;
                }
            }
        }
    }
    variants
}

pub(crate) fn versions(title: &str) -> Vec<bool> {
    let folded = width_fold(title).to_lowercase();
    let compact = key(title);
    [
        &["tvsize", "tvサイズ", "テレビサイズ"][..],
        &["shortversion", "shortver", "ショートバージョン"],
        &["live", "ライブ", "ライヴ", "现场", "現場"],
        &["remix", "リミックス"],
        &["instrumental", "offvocal", "カラオケ", "karaoke", "伴奏"],
        &["cover", "カバー", "歌ってみた", "翻唱"],
        &["acoustic", "アコースティック"],
    ]
    .iter()
    .map(|group| {
        group.iter().any(|v| {
            if v.is_ascii() {
                // ASCII version words must start/end at word boundaries: Deliver is not Live.
                folded.match_indices(v).any(|(start, _)| {
                    let end = start + v.len();
                    !folded[..start]
                        .chars()
                        .next_back()
                        .is_some_and(|c| c.is_ascii_alphanumeric())
                        && !folded[end..]
                            .chars()
                            .next()
                            .is_some_and(|c| c.is_ascii_alphanumeric())
                }) || folded
                    .split(|c: char| !c.is_ascii_alphanumeric())
                    .filter(|s| !s.is_empty())
                    .collect::<Vec<_>>()
                    .windows(2)
                    .any(|pair| pair.concat() == *v)
            } else {
                compact.contains(v)
            }
        })
    })
    .collect()
}

/// Identity is a gate before the weighted score. Duration cannot compensate for
/// an unrelated title/artist, or turn TV-size and live recordings into an album cut.
pub(crate) fn confidence(hint: &TrackHint, matched: &TrackHint) -> Option<f32> {
    if let Some(score) = confidence_direct(hint, matched) {
        return Some(score);
    }
    // A label such as Live or Cover must survive extraction and agree with the record.
    if versions(&hint.title) != versions(&matched.title) {
        return None;
    }
    let mut best = None;
    for (title, artist) in video_identities(hint) {
        let inferred = TrackHint {
            title,
            artists: vec![artist],
            ..hint.clone()
        };
        if let Some(score) = confidence_direct(&inferred, matched) {
            let score = score.min(super::super::AUTO_APPLY_THRESHOLD - 0.01);
            best = Some(best.map_or(score, |current: f32| current.max(score)));
        }
    }
    best
}

fn confidence_direct(hint: &TrackHint, matched: &TrackHint) -> Option<f32> {
    let mut hint = normalized_hint(hint);
    let mut matched = normalized_hint(matched);
    // Only substitute when the entire normalized field is otherwise identical;
    // this cannot make a partial/fuzzy Japanese match cross the identity gate.
    if equivalent_kana(&hint.title, &matched.title) {
        hint.title = kana_fold(&hint.title);
        matched.title = kana_fold(&matched.title);
    }
    for a in &mut hint.artists {
        for b in &mut matched.artists {
            if equivalent_kana(a, b) {
                *a = kana_fold(a);
                *b = kana_fold(b);
            }
        }
    }
    let title = super::super::scoring::similarity(&hint.title, &matched.title);
    if title < 0.75 || versions(&hint.title) != versions(&matched.title) {
        return None;
    }
    let artist = hint
        .artists
        .iter()
        .filter(|a| !a.trim().is_empty())
        .flat_map(|a| {
            matched
                .artists
                .iter()
                .filter(|b| !b.trim().is_empty())
                .map(move |b| super::super::scoring::similarity(a, b))
        })
        .reduce(f32::max);
    if artist.is_some_and(|score| score < 0.6) {
        return None;
    }
    if hint.duration_ms > 0
        && matched.duration_ms > 0
        && hint.duration_ms.abs_diff(matched.duration_ms) > 10_000
    {
        return None;
    }
    let score = super::as_confidence(super::score_match(
        &hint,
        &matched.title,
        &matched.artists.join(" / "),
        matched.album.as_deref(),
        matched.duration_ms,
    ));
    // A search without an artist is a useful manual candidate, never a reason
    // to guess a performer automatically. Likewise, fuzzy title variants need review.
    Some(if artist.is_none() || title < 0.95 {
        score.min(super::super::AUTO_APPLY_THRESHOLD - 0.01)
    } else {
        score
    })
}

pub(super) fn has_synced_hit(candidates: &[super::Candidate<super::LyricsPayload>]) -> bool {
    candidates.iter().any(|c| {
        c.payload.format != LyricsFormat::Plain
            && c.provider_confidence >= super::super::AUTO_APPLY_THRESHOLD
    })
}

pub(super) fn sort(candidates: &mut Vec<super::Candidate<super::LyricsPayload>>) {
    candidates.sort_by(|a, b| {
        // Strong synced lyrics (TTML > EnhancedLrc > Lrc) precede a plain fallback.
        // A low-confidence synced candidate must not hide a reliable plain transcription of the right song.
        let rank = |c: &super::Candidate<super::LyricsPayload>| {
            let format_tier = match c.payload.format {
                LyricsFormat::Ttml => 3u8,
                LyricsFormat::EnhancedLrc => 2u8,
                LyricsFormat::Lrc => 1u8,
                LyricsFormat::Plain => 0u8,
            };
            (
                c.provider_confidence >= super::super::AUTO_APPLY_THRESHOLD,
                format_tier > 0,
                format_tier,
            )
        };
        rank(b)
            .cmp(&rank(a))
            .then(b.provider_confidence.total_cmp(&a.provider_confidence))
    });
    candidates.dedup_by(|a, b| a.payload == b.payload && a.matched == b.matched);
    candidates.truncate(super::MAX_CANDIDATES);
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::providers::{Candidate, LyricsPayload, MAX_CANDIDATES};
    use crate::AUTO_APPLY_THRESHOLD;

    fn make_hint(title: &str, artists: &[&str], duration_ms: u64) -> TrackHint {
        TrackHint {
            title: title.into(),
            artists: artists.iter().map(|s| (*s).into()).collect(),
            album: None,
            duration_ms,
            mbid_recording: None,
            mbid_release: None,
        }
    }

    fn make_candidate(
        format: LyricsFormat,
        content: &str,
        title: &str,
        confidence: f32,
    ) -> Candidate<LyricsPayload> {
        Candidate {
            payload: LyricsPayload {
                format,
                content: content.into(),
            },
            source: "test".into(),
            matched: make_hint(title, &["Artist"], 200_000),
            provider_confidence: confidence,
        }
    }

    #[test]
    fn width_fold_and_clean_title_strip_media_labels_conservatively() {
        assert_eq!(width_fold("ＡＢＣ　１２３　（Ｌｉｖｅ）"), "ABC 123 (Live)");
        assert_eq!(width_fold("  Hello   \u{3000} World  "), "Hello World");

        // Quoted title extracted ONLY when prefix matches tagged artist and suffix is a media label.
        assert_eq!(
            clean_title(
                "YOASOBI「アイドル」Official Music Video",
                &["YOASOBI".into()]
            ),
            "アイドル"
        );
        assert_eq!(
            clean_title("米津玄師『Lemon』公式MV", &["米津玄師".into()]),
            "Lemon"
        );
        // Unrelated anime/work prefix must NOT blindly extract quoted title.
        assert_eq!(
            clean_title(
                "推しの子「アイドル」Official Music Video",
                &["YOASOBI".into()]
            ),
            "推しの子「アイドル」"
        );

        // Chained trailing media suffixes & bracketed labels are stripped; real version labels survive.
        assert_eq!(
            clean_title("Starlight (Official Music Video) 【歌詞付き】", &[]),
            "Starlight"
        );
        assert_eq!(clean_title("Starlight - Official Audio", &[]), "Starlight");
        assert_eq!(
            clean_title("Starlight (Live) [Official Video]", &[]),
            "Starlight (Live)"
        );
    }

    #[test]
    fn versions_detects_recording_variants_without_false_positives() {
        // Word boundaries prevent "Deliver" or "Alive" from matching "live".
        assert_eq!(versions("Deliver Us"), vec![false; 7]);
        assert_eq!(versions("Still Alive"), vec![false; 7]);

        assert!(versions("Song (TV Size)")[0]);
        assert!(versions("Song TVサイズ")[0]);
        assert!(versions("Song (Short Ver.)")[1]);
        assert!(versions("Song (Live at Budokan)")[2]);
        assert!(versions("曲名（現場版）")[2]);
        assert!(versions("Song (Club Remix)")[3]);
        assert!(versions("Song (Off Vocal)")[4]);
        assert!(versions("Song 伴奏")[4]);
        assert!(versions("Song 歌ってみた")[5]);
        assert!(versions("Song (Acoustic)")[6]);
    }

    #[test]
    fn confidence_accepts_exact_and_kana_alias_matches_and_rejects_mismatches() {
        // Exact match with artist & matching duration -> auto-apply confidence.
        let wanted = make_hint("夜に駆ける", &["YOASOBI"], 261_000);
        let exact = make_hint("夜に駆ける", &["YOASOBI"], 261_500);
        let score = confidence(&wanted, &exact).unwrap();
        assert!(
            score >= AUTO_APPLY_THRESHOLD,
            "exact match score {score} should reach AUTO_APPLY_THRESHOLD"
        );

        // Kana script equivalence (hiragana <-> katakana) and fullwidth aliases match strongly.
        let hiragana = make_hint("あいみょん", &["あいみょん"], 210_000);
        let katakana = make_hint("アイミョン", &["アイミョン"], 210_000);
        let kana_score = confidence(&hiragana, &katakana).unwrap();
        assert!(
            kana_score >= AUTO_APPLY_THRESHOLD,
            "equivalent kana score {kana_score} should pass auto-apply"
        );

        let fullwidth = make_hint(
            "Ｂｌｕｅ　Ｂｉｒｄ (Official MV)",
            &["Ｉｋｉｍｏｎｏ"],
            215_000,
        );
        let ascii = make_hint("Blue Bird", &["Ikimono"], 215_000);
        assert!(confidence(&fullwidth, &ascii).unwrap() >= AUTO_APPLY_THRESHOLD);

        // Duration mismatch > 10s must be rejected; <= 10s is tolerated; 0 (unknown) is allowed.
        let too_far = make_hint("夜に駆ける", &["YOASOBI"], 271_001);
        assert!(confidence(&wanted, &too_far).is_none());

        let at_limit = make_hint("夜に駆ける", &["YOASOBI"], 271_000);
        assert!(confidence(&wanted, &at_limit).is_some());

        let unknown_dur = make_hint("夜に駆ける", &["YOASOBI"], 0);
        assert!(confidence(&wanted, &unknown_dur).is_some());

        // Version mismatch (Live / TV Size / Instrumental / Remix / Cover) must be rejected.
        for wrong_version in [
            "夜に駆ける (Live)",
            "夜に駆ける (TV Size)",
            "夜に駆ける (Instrumental)",
            "夜に駆ける (Remix)",
            "夜に駆ける (Cover)",
        ] {
            assert!(
                confidence(&wanted, &make_hint(wrong_version, &["YOASOBI"], 261_000)).is_none(),
                "version mismatch should reject {wrong_version}"
            );
        }

        // Unrelated artist must be rejected even with identical title & duration.
        assert!(confidence(
            &wanted,
            &make_hint("夜に駆ける", &["Completely Other"], 261_000)
        )
        .is_none());

        // Missing artist caps score below AUTO_APPLY_THRESHOLD so it requires manual review.
        let no_artist = make_hint("夜に駆ける", &[], 261_000);
        let no_artist_score = confidence(&no_artist, &exact).unwrap();
        assert!(no_artist_score < AUTO_APPLY_THRESHOLD);
    }

    #[test]
    fn video_caption_identity_extraction_and_search_variants() {
        // Anime OP/ED quoted identity + caption label stripping.
        let anime_upload = make_hint(
            "【官方MV】葬送的芙莉莲 OP主题曲《勇者》YOASOBI【4K/Hi-Res】",
            &["AnimeChannel"],
            196_000,
        );
        let variants = search_variants(&anime_upload);
        assert!(
            variants.contains(&("勇者".into(), Some("YOASOBI".into()))),
            "expected extracted anime theme identity in {variants:?}"
        );
        // Video-inferred match works as review candidate (< AUTO_APPLY_THRESHOLD).
        let inferred =
            confidence(&anime_upload, &make_hint("勇者", &["YOASOBI"], 196_000)).unwrap();
        assert!(inferred < AUTO_APPLY_THRESHOLD);

        // Both orientations for captioned CJK dash titles (`【官方MV】念-薛之谦`).
        let cjk_dash = make_hint("【官方MV】念-薛之谦", &["UploadBot"], 240_000);
        let dash_variants = search_variants(&cjk_dash);
        assert!(dash_variants.contains(&("念".into(), Some("薛之谦".into()))));
        assert!(dash_variants.contains(&("薛之谦".into(), Some("念".into()))));

        // Kana script variants are appended and total count is capped at 8.
        let kana_hint = make_hint("アイネクライネ", &["米津玄師"], 289_000);
        let kana_variants = search_variants(&kana_hint);
        assert!(kana_variants.len() <= 8);
        assert!(kana_variants.contains(&("あいねくらいね".into(), Some("米津玄師".into()))));
    }

    #[test]
    fn synced_preference_sorting_dedup_and_truncation() {
        let weak_lrc = make_candidate(LyricsFormat::Lrc, "[00:01.00]weak", "Song", 0.70);
        let strong_plain = make_candidate(LyricsFormat::Plain, "strong plain", "Song", 0.96);
        let strong_lrc = make_candidate(LyricsFormat::Lrc, "[00:01.00]strong", "Song", 0.90);
        let strong_lrc_dup = strong_lrc.clone();
        let best_lrc = make_candidate(LyricsFormat::Lrc, "[00:01.00]best", "Song", 0.98);
        let weak_plain = make_candidate(LyricsFormat::Plain, "weak plain", "Song", 0.65);
        let extra_plain_1 = make_candidate(LyricsFormat::Plain, "extra 1", "Song", 0.60);
        let extra_plain_2 = make_candidate(LyricsFormat::Plain, "extra 2", "Song", 0.55);

        assert!(!has_synced_hit(&[weak_lrc.clone(), strong_plain.clone()]));
        assert!(has_synced_hit(&[strong_plain.clone(), strong_lrc.clone()]));

        let mut candidates = vec![
            weak_plain,
            extra_plain_2,
            strong_plain.clone(),
            weak_lrc.clone(),
            strong_lrc.clone(),
            strong_lrc_dup,
            best_lrc.clone(),
            extra_plain_1,
        ];
        sort(&mut candidates);

        // Truncated to MAX_CANDIDATES (5), duplicates collapsed.
        assert_eq!(candidates.len(), MAX_CANDIDATES);
        // Strong synced first (highest confidence first), then strong plain, then weak synced, then weak plain.
        assert_eq!(candidates[0].payload.content, "[00:01.00]best");
        assert_eq!(candidates[1].payload.content, "[00:01.00]strong");
        assert_eq!(candidates[2].payload.content, "strong plain");
        assert_eq!(candidates[3].payload.content, "[00:01.00]weak");
        assert_eq!(candidates[4].payload.content, "weak plain");
    }
}
