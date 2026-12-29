//! Canonical filename metadata & track/disc number parser.
//!
//! Single source of truth shared by `lekis-scanner` (filename tag fallback),
//! `lekis-library/src/db.rs` (`lekis_path_track_no` / `lekis_path_disc_no` SQLite functions),
//! and `lekis-library/src/scanned` (ingest identity disambiguation).

/// Parsed metadata extracted from a relative or absolute audio file path.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct FilenameMeta {
    /// Normalized parent directory path (`/`-separated, without leading/trailing slashes).
    pub dir: String,
    /// Immediate parent folder name, if present (commonly used as album fallback).
    pub album: Option<String>,
    /// File name without final extension (trimmed).
    pub raw_stem: String,
    /// Leading disc number when a `disc-track` or `disc_track` prefix is present.
    pub disc_no: Option<u32>,
    /// Leading track number when a leading numeric prefix is present.
    pub track_no: Option<u32>,
    /// Fallback artists parsed from `Artist - Title` after stripping leading numbers.
    pub artists: Vec<String>,
    /// Non-empty fallback title. Numeric-only stems keep `raw_stem` so distinct
    /// files like `01.mp3`, `1-01.wav`, and `01 - 02.ape` never collapse to empty titles.
    pub title: String,
}

/// Parse normalized directory, album folder, disc/track numbers, artist, and title from a path.
///
/// Handles both Unix (`/`) and Windows (`\`) path separators, leading track numbers
/// (`03. Song.flac`, `03.99% (インスト).mp3`), disc+track prefixes (`1-03 Song.flac`,
/// `1 - 03 Song.flac`, `01_02 Song.flac`), `Artist - Title` patterns, and numeric-only
/// stems (`01.mp3`, `1-01.wav`, `01 - 02.ape`, `01..mp3`, `1984.mp3`).
pub fn parse_filename_meta(path: &str) -> FilenameMeta {
    let trimmed_path = path.trim_matches(['/', '\\']);
    let (raw_dir, raw_name) = match trimmed_path.rsplit_once(['/', '\\']) {
        Some((d, n)) => (d, n),
        None => ("", trimmed_path),
    };

    let dir_parts: Vec<&str> = raw_dir
        .split(['/', '\\'])
        .filter(|seg| !seg.is_empty())
        .collect();
    let dir = dir_parts.join("/");
    let album = dir_parts.last().map(|seg| (*seg).to_string());

    let name = raw_name.trim();
    let raw_stem = name
        .rsplit_once('.')
        .map(|(stem, _)| stem)
        .unwrap_or(name)
        .trim();

    let (raw_disc_no, track_no, remainder) = match parse_leading_numbers(raw_stem) {
        Some((disc, track, tail)) => (
            disc,
            Some(track),
            tail.trim_start_matches(is_separator_char).trim(),
        ),
        None => (None, None, raw_stem),
    };
    let disc_no = raw_disc_no.or_else(|| {
        track_no.and_then(|_| dir_parts.last().and_then(|seg| parse_disc_folder_hint(seg)))
    });

    let has_non_numeric_content = remainder
        .chars()
        .any(|c| !c.is_ascii_digit() && !is_separator_char(c));

    let (artists, title) = if has_non_numeric_content {
        match remainder.split_once(" - ") {
            Some((artist, title)) if !artist.trim().is_empty() && !title.trim().is_empty() => {
                (vec![artist.trim().to_string()], title.trim().to_string())
            }
            _ => (Vec::new(), remainder.to_string()),
        }
    } else {
        let fallback_title = if raw_stem.is_empty() { name } else { raw_stem };
        (Vec::new(), fallback_title.to_string())
    };

    FilenameMeta {
        dir,
        album,
        raw_stem: raw_stem.to_string(),
        disc_no,
        track_no,
        artists,
        title,
    }
}

/// Extract leading `(disc_no, track_no)` from a file path.
///
/// Falls back to an immediate parent disc folder hint (`CD1`, `Disc 1`, `Disk 1`, etc.)
/// when a track number is present and the filename itself does not specify a disc number.
pub fn parse_path_numbers(path: &str) -> Option<(Option<u32>, u32)> {
    let trimmed_path = path.trim_matches(['/', '\\']);
    let (raw_dir, raw_name) = match trimmed_path.rsplit_once(['/', '\\']) {
        Some((d, n)) => (d, n),
        None => ("", trimmed_path),
    };
    let name = raw_name.trim();
    let stem = name
        .rsplit_once('.')
        .map(|(stem, _)| stem)
        .unwrap_or(name)
        .trim();
    let (disc, track, _) = parse_leading_numbers(stem)?;
    let disc = disc.or_else(|| {
        raw_dir
            .rsplit(['/', '\\'])
            .find(|seg| !seg.is_empty())
            .and_then(parse_disc_folder_hint)
    });
    Some((disc, track))
}

/// Extract `(normalized_dir, Option<(disc_no, track_no)>)` from a file path.
pub fn parse_path_dir_and_numbers(path: &str) -> (String, Option<(Option<u32>, u32)>) {
    let meta = parse_filename_meta(path);
    let numbers = meta.track_no.map(|track| (meta.disc_no, track));
    (meta.dir, numbers)
}

/// Extract `(normalized_dir, lowercase_raw_stem)` from a file path.
pub fn parse_path_dir_and_stem(path: &str) -> (String, String) {
    let meta = parse_filename_meta(path);
    (meta.dir, meta.raw_stem.to_ascii_lowercase())
}

fn is_separator_char(c: char) -> bool {
    matches!(c, '.' | ' ' | '-' | '_' | '、' | '．' | '\u{3000}')
}

fn is_number_boundary(rest: &str) -> bool {
    rest.is_empty() || rest.starts_with(is_separator_char)
}

fn parse_disc_folder_hint(segment: &str) -> Option<u32> {
    let trimmed = segment.trim();
    let lower = trimmed.to_ascii_lowercase();
    let after_prefix = lower
        .strip_prefix("disc")
        .or_else(|| lower.strip_prefix("disk"))
        .or_else(|| lower.strip_prefix("cd"))?;
    let digits = after_prefix.trim_start_matches([' ', '_', '-', '\u{3000}']);
    if digits.is_empty() || !digits.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    digits
        .parse::<u32>()
        .ok()
        .filter(|&n| (1..=99).contains(&n))
}

fn leading_u32(value: &str) -> Option<(u32, &str)> {
    let end = value
        .char_indices()
        .take_while(|(_, c)| c.is_ascii_digit())
        .last()
        .map(|(idx, c)| idx + c.len_utf8())?;
    let number = value[..end].parse::<u32>().ok()?;
    Some((number, &value[end..]))
}

/// Parse bracketed leading numbers like `(01) Title`, `[01] Title`, `[1-02] Title`,
/// `（01）Title`, or `【01】Title`.
fn parse_bracketed_numbers(stem: &str) -> Option<(Option<u32>, u32, &str)> {
    let (open, close) = [('(', ')'), ('[', ']'), ('（', '）'), ('【', '】')]
        .into_iter()
        .find(|(o, _)| stem.starts_with(*o))?;
    let inner_and_rest = stem.strip_prefix(open)?;
    let (inner, after_close) = inner_and_rest.split_once(close)?;
    let inner = inner.trim();
    let (first, rest) = leading_u32(inner)?;
    let (disc, track) = if rest.is_empty() {
        (None, first)
    } else {
        let sep = rest.trim_start();
        if !sep.starts_with(['-', '_']) {
            return None;
        }
        let after_sep = sep.trim_start_matches(is_separator_char);
        let (second, second_rest) = leading_u32(after_sep)?;
        if !second_rest.trim().is_empty() {
            return None;
        }
        (Some(first), second)
    };
    Some((disc, track, after_close))
}

/// Parse leading `track` or `disc-track` / `disc - track` / `disc_track` from a trimmed stem.
///
/// Supports ASCII/CJK separators (`.`, space, `-`, `_`, `、`, `．`, fullwidth space `\u{3000}`)
/// and bracketed prefixes (`(01) Title`, `[01] Title`), while requiring a separator or
/// end-of-stem after unbracketed numbers so titles like `24K Magic` or `3AM` are preserved.
fn parse_leading_numbers(stem: &str) -> Option<(Option<u32>, u32, &str)> {
    if let Some(bracketed) = parse_bracketed_numbers(stem) {
        return Some(bracketed);
    }
    let (first, rest) = leading_u32(stem)?;
    if !is_number_boundary(rest) {
        return None;
    }

    let sep = rest.trim_start_matches([' ', '\u{3000}']);
    let has_disc_separator = sep.starts_with(['-', '_']);
    if has_disc_separator {
        let after_sep = sep.trim_start_matches(is_separator_char);
        if let Some((second, second_rest)) = leading_u32(after_sep) {
            if is_number_boundary(second_rest) {
                return Some((Some(first), second, second_rest));
            }
        }
    }

    Some((None, first, rest))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn table_driven_filename_meta_parsing() {
        struct Case<'a> {
            path: &'a str,
            dir: &'a str,
            album: Option<&'a str>,
            disc: Option<u32>,
            track: Option<u32>,
            artists: &'a [&'a str],
            title: &'a str,
        }

        let cases = [
            Case {
                path: "周杰伦/叶惠美/03. 晴天.flac",
                dir: "周杰伦/叶惠美",
                album: Some("叶惠美"),
                disc: None,
                track: Some(3),
                artists: &[],
                title: "晴天",
            },
            Case {
                path: "misc/Jay Chou - 晴天.mp3",
                dir: "misc",
                album: Some("misc"),
                disc: None,
                track: None,
                artists: &["Jay Chou"],
                title: "晴天",
            },
            Case {
                path: "Album/03. Song.flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(3),
                artists: &[],
                title: "Song",
            },
            Case {
                path: r"Artist\Album\03. Song.flac",
                dir: "Artist/Album",
                album: Some("Album"),
                disc: None,
                track: Some(3),
                artists: &[],
                title: "Song",
            },
            Case {
                path: "Album/1-03 Song.flac",
                dir: "Album",
                album: Some("Album"),
                disc: Some(1),
                track: Some(3),
                artists: &[],
                title: "Song",
            },
            Case {
                path: r"Album\1 - 03 Song.flac",
                dir: "Album",
                album: Some("Album"),
                disc: Some(1),
                track: Some(3),
                artists: &[],
                title: "Song",
            },
            Case {
                path: "Album/1 - 03 Artist - Song.flac",
                dir: "Album",
                album: Some("Album"),
                disc: Some(1),
                track: Some(3),
                artists: &["Artist"],
                title: "Song",
            },
            Case {
                path: "Album/03.99% (インスト).mp3",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(3),
                artists: &[],
                title: "99% (インスト)",
            },
            Case {
                path: "Album/04.上弦の月 (インスト).mp3",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(4),
                artists: &[],
                title: "上弦の月 (インスト)",
            },
            Case {
                path: "album/01.mp3",
                dir: "album",
                album: Some("album"),
                disc: None,
                track: Some(1),
                artists: &[],
                title: "01",
            },
            Case {
                path: "album/02.mp3",
                dir: "album",
                album: Some("album"),
                disc: None,
                track: Some(2),
                artists: &[],
                title: "02",
            },
            Case {
                path: "album/003.flac",
                dir: "album",
                album: Some("album"),
                disc: None,
                track: Some(3),
                artists: &[],
                title: "003",
            },
            Case {
                path: "album/1-01.wav",
                dir: "album",
                album: Some("album"),
                disc: Some(1),
                track: Some(1),
                artists: &[],
                title: "1-01",
            },
            Case {
                path: "album/2-01.wav",
                dir: "album",
                album: Some("album"),
                disc: Some(2),
                track: Some(1),
                artists: &[],
                title: "2-01",
            },
            Case {
                path: "album/01 - 02.ape",
                dir: "album",
                album: Some("album"),
                disc: Some(1),
                track: Some(2),
                artists: &[],
                title: "01 - 02",
            },
            Case {
                path: "album/1984.mp3",
                dir: "album",
                album: Some("album"),
                disc: None,
                track: Some(1984),
                artists: &[],
                title: "1984",
            },
            Case {
                path: "album/01..mp3",
                dir: "album",
                album: Some("album"),
                disc: None,
                track: Some(1),
                artists: &[],
                title: "01.",
            },
            Case {
                path: "album/24K Magic.flac",
                dir: "album",
                album: Some("album"),
                disc: None,
                track: None,
                artists: &[],
                title: "24K Magic",
            },
            Case {
                path: "01.flac",
                dir: "",
                album: None,
                disc: None,
                track: Some(1),
                artists: &[],
                title: "01",
            },
            Case {
                path: r"C:\Music\Disc 1\02_05 Track Name.flac",
                dir: "C:/Music/Disc 1",
                album: Some("Disc 1"),
                disc: Some(2),
                track: Some(5),
                artists: &[],
                title: "Track Name",
            },
            Case {
                path: "Album/01、歌名.flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(1),
                artists: &[],
                title: "歌名",
            },
            Case {
                path: "Album/02．晴天.flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(2),
                artists: &[],
                title: "晴天",
            },
            Case {
                path: "Album/03\u{3000}夜曲.flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(3),
                artists: &[],
                title: "夜曲",
            },
            Case {
                path: "Album/(01) Title.flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(1),
                artists: &[],
                title: "Title",
            },
            Case {
                path: "Album/[02] 标题.flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(2),
                artists: &[],
                title: "标题",
            },
            Case {
                path: "Album/【1-03】序曲.flac",
                dir: "Album",
                album: Some("Album"),
                disc: Some(1),
                track: Some(3),
                artists: &[],
                title: "序曲",
            },
            Case {
                path: "Album/CD1/01. Intro.flac",
                dir: "Album/CD1",
                album: Some("CD1"),
                disc: Some(1),
                track: Some(1),
                artists: &[],
                title: "Intro",
            },
            Case {
                path: "Album/Disc 2/01. Intro.flac",
                dir: "Album/Disc 2",
                album: Some("Disc 2"),
                disc: Some(2),
                track: Some(1),
                artists: &[],
                title: "Intro",
            },
            Case {
                path: "Album/Disk 3/04.mp3",
                dir: "Album/Disk 3",
                album: Some("Disk 3"),
                disc: Some(3),
                track: Some(4),
                artists: &[],
                title: "04",
            },
            Case {
                path: "Album/(01).flac",
                dir: "Album",
                album: Some("Album"),
                disc: None,
                track: Some(1),
                artists: &[],
                title: "(01)",
            },
        ];

        for c in cases {
            let meta = parse_filename_meta(c.path);
            assert_eq!(meta.dir, c.dir, "dir mismatch for {}", c.path);
            assert_eq!(
                meta.album.as_deref(),
                c.album,
                "album mismatch for {}",
                c.path
            );
            assert_eq!(meta.disc_no, c.disc, "disc mismatch for {}", c.path);
            assert_eq!(meta.track_no, c.track, "track mismatch for {}", c.path);
            let expected_artists: Vec<String> =
                c.artists.iter().map(|s| (*s).to_string()).collect();
            assert_eq!(
                meta.artists, expected_artists,
                "artists mismatch for {}",
                c.path
            );
            assert_eq!(meta.title, c.title, "title mismatch for {}", c.path);
            assert!(
                !meta.title.is_empty(),
                "title must never be empty: {}",
                c.path
            );
            assert_eq!(
                parse_path_numbers(c.path),
                c.track.map(|t| (c.disc, t)),
                "parse_path_numbers mismatch for {}",
                c.path
            );
        }
    }

    #[test]
    fn unix_and_windows_separators_produce_identical_dir_and_numbers() {
        assert_eq!(
            parse_path_dir_and_numbers("Artist/Album/1 - 03 Song.flac"),
            parse_path_dir_and_numbers(r"Artist\Album\1 - 03 Song.flac")
        );
        assert_eq!(
            parse_path_dir_and_numbers("Album/03.flac"),
            parse_path_dir_and_numbers("Album/03.mp3")
        );
        assert_eq!(
            parse_path_dir_and_stem("Album/03.flac"),
            parse_path_dir_and_stem(r"Album\03.MP3")
        );
    }
}
