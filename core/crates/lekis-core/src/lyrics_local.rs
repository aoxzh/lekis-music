//! 本地歌词：同名逐字歌词、LRC、TTML、WebVTT 或 TXT 侧车，再退回内嵌歌词标签。
//!
//! 按需调用（打开"正在播放"时），找到就写进 `lyrics` 表，下次直接命中。

use crate::artwork_local::{find_file_ci, DirFile, DirListingCache};
use crate::Services;
use lekis_types::{Lyrics, LyricsFormat, Result, SourceId, SourceKind, TrackId};
use lekis_vfs::{EntryKind, Vfs, VfsPath};
use std::sync::Arc;

mod karaoke;
mod webvtt;

/// 侧车歌词扩展名（按优先级排序，匹配时忽略 ASCII 大小写）。
pub(super) const LYRICS_EXTS_LOWER: &[&str] =
    &["elrc", "qrc", "yrc", "krc", "lrc", "ttml", "vtt", "txt"];

/// 侧车歌词的大小上限（正常 LRC 只有几 KB）。
const MAX_SIDECAR_BYTES: u64 = 1024 * 1024;
/// 内嵌歌词的初始头尾窗口及远端 VFS 按容器结构补读的最大上限。
const HEAD_WINDOW: u64 = 2 * 1024 * 1024;
const TAIL_WINDOW: u64 = 1024 * 1024;
const REMOTE_MAX_WINDOW: u64 = 16 * 1024 * 1024;

/// 找一首歌的本地歌词并入库（按需播放时调用：侧车优先，再读内嵌标签）。
pub(crate) async fn find_and_store(
    services: &Arc<Services>,
    id: TrackId,
) -> Result<Option<Lyrics>> {
    find_and_store_inner(services, id, true).await
}

/// 批量补全前快速检查侧车歌词（本地磁盘同时检查内嵌歌词，NAS 只检查侧车避免大块头尾读取）。
pub(crate) async fn find_and_store_for_enrich(
    services: &Arc<Services>,
    id: TrackId,
) -> Result<Option<Lyrics>> {
    find_and_store_inner(services, id, false).await
}

async fn find_and_store_inner(
    services: &Arc<Services>,
    id: TrackId,
    embedded_on_remote: bool,
) -> Result<Option<Lyrics>> {
    let files = services.library.track_files(id).await?;
    let mut cache = DirListingCache::new();
    for file in files {
        if !file.source_kind.is_filesystem() || file.path.is_empty() {
            continue;
        }
        let Some(path) = VfsPath::parse(&file.path) else {
            continue;
        };
        let Some(vfs) = vfs_for(services, file.source_id).await else {
            continue;
        };
        let dir = path.parent().unwrap_or_else(VfsPath::root);
        let sidecar = if let Some(listing) = cache.get(vfs.as_ref(), &dir).await {
            read_sidecar_from_listing(vfs.as_ref(), &path, listing).await
        } else {
            read_sidecar(vfs.as_ref(), &path).await
        };
        if let Some(text) = sidecar {
            let lyrics = make(text, "sidecar");
            services.library.save_lyrics(id, lyrics.clone()).await?;
            return Ok(Some(lyrics));
        }
        if embedded_on_remote || file.source_kind == SourceKind::Local {
            if let Some(text) =
                read_embedded(vfs.as_ref(), &path, file.source_kind == SourceKind::Local).await
            {
                let lyrics = make(text, "embedded");
                services.library.save_lyrics(id, lyrics.clone()).await?;
                return Ok(Some(lyrics));
            }
        }
    }
    Ok(None)
}

pub(crate) async fn vfs_for(services: &Arc<Services>, source_id: SourceId) -> Option<Arc<dyn Vfs>> {
    use lekis_playback::VfsProvider;
    services.vfs_provider.get_vfs(source_id).await.ok()
}

#[cfg(test)]
async fn load(vfs: &dyn Vfs, path: &VfsPath) -> Option<Lyrics> {
    if let Some(text) = read_sidecar(vfs, path).await {
        return Some(make(text, "sidecar"));
    }
    read_embedded(vfs, path, true)
        .await
        .map(|text| make(text, "embedded"))
}

pub(super) fn make(content: String, source: &str) -> Lyrics {
    Lyrics {
        format: detect_format(&content),
        content,
        source: source.into(),
        offset_ms: 0,
        confidence: 1.0,
    }
}

/// 按内容判断格式：有 `[m:ss` / `[mm:ss` / `[mmm:ss` 时间戳是 LRC（兼容 `\r` 换行与元数据前缀），
/// 行内还有 `<m:ss` / `<mm:ss` 是逐字 LRC，`<tt` 开头是 TTML。
pub(crate) fn detect_format(content: &str) -> LyricsFormat {
    let content = content.trim_start_matches('\u{feff}');
    let head = content.trim_start();
    if head.starts_with("<?xml") || head.starts_with("<tt") {
        return LyricsFormat::Ttml;
    }
    let is_stamp = |s: &str| {
        let b = s.as_bytes();
        let mut i = 0;
        while i < b.len() && i < 3 && b[i].is_ascii_digit() {
            i += 1;
        }
        (1..=3).contains(&i)
            && i + 2 < b.len()
            && b[i] == b':'
            && b[i + 1].is_ascii_digit()
            && b[i + 2].is_ascii_digit()
    };
    let mut timed = false;
    for raw_line in content.split(['\n', '\r']) {
        let line = raw_line.trim();
        if line.is_empty() {
            continue;
        }
        if line
            .match_indices('[')
            .any(|(idx, _)| is_stamp(&line[idx + 1..]))
        {
            timed = true;
            if line
                .match_indices('<')
                .any(|(idx, _)| is_stamp(&line[idx + 1..]))
            {
                return LyricsFormat::EnhancedLrc;
            }
        }
    }
    if timed {
        LyricsFormat::Lrc
    } else {
        LyricsFormat::Plain
    }
}

/// 复用已缓存的目录文件列表读取同名侧车歌词（零多余 `stat` 请求，不区分大小写）。
pub(super) async fn read_sidecar_from_listing(
    vfs: &dyn Vfs,
    audio: &VfsPath,
    files: &[DirFile],
) -> Option<String> {
    read_sidecar_from_listing_cancellable(vfs, audio, files, None)
        .await
        .ok()
        .flatten()
}

/// 可取消、带超时的目录侧车歌词读取（供扫后回填响应用户取消）。
pub(super) async fn read_sidecar_from_listing_cancellable(
    vfs: &dyn Vfs,
    audio: &VfsPath,
    files: &[DirFile],
    cancel: Option<&crate::runtime::ScanCancelHandle>,
) -> Result<Option<String>> {
    let dir = audio.parent().unwrap_or_else(VfsPath::root);
    let Some(stem_path) = audio.as_str().rsplit_once('.').map(|(s, _)| s) else {
        return Ok(None);
    };
    let Some(file_name) = audio.file_name() else {
        return Ok(None);
    };
    let Some((stem, _)) = file_name.rsplit_once('.') else {
        return Ok(None);
    };
    let stem_lower = stem.to_ascii_lowercase();
    let cancel_flag = cancel.map(|c| c.flag.as_ref());
    let cancel_notify = cancel.map(|c| c.notify.as_ref());
    for &ext in LYRICS_EXTS_LOWER {
        if cancel.is_some_and(crate::runtime::ScanCancelHandle::is_cancelled) {
            return Err(lekis_types::LekisError::new(
                lekis_types::ErrorCode::Cancelled,
                "scan cancelled",
            ));
        }
        let candidate_lower = format!("{stem_lower}.{ext}");
        let Some(found) = find_file_ci(files, &candidate_lower) else {
            continue;
        };
        if !(1..=MAX_SIDECAR_BYTES).contains(&found.size) {
            continue;
        }
        let path = dir.join(&found.name);
        let bytes = match lekis_scanner::run_cancellable_io(
            vfs.read_range(&path, 0..found.size),
            cancel_flag,
            cancel_notify,
            lekis_scanner::SCAN_IO_TIMEOUT,
        )
        .await
        {
            Ok(b) => b,
            Err(e) if e.code == lekis_types::ErrorCode::Cancelled => return Err(e),
            Err(_) => continue,
        };
        if bytes.len() as u64 != found.size {
            continue;
        }
        let actual_ext = found.name.rsplit_once('.').map(|(_, e)| e).unwrap_or(ext);
        if let Some(parsed) = parse_sidecar_bytes(vfs, stem_path, actual_ext, &bytes).await {
            return Ok(Some(parsed));
        }
    }
    Ok(None)
}

pub(super) async fn read_sidecar(vfs: &dyn Vfs, audio: &VfsPath) -> Option<String> {
    let mut cache = DirListingCache::new();
    let dir = audio.parent().unwrap_or_else(VfsPath::root);
    if let Some(files) = cache.get(vfs, &dir).await {
        return read_sidecar_from_listing(vfs, audio, files).await;
    }
    let stem_path = audio.as_str().rsplit_once('.').map(|(s, _)| s)?;
    for &ext in LYRICS_EXTS_LOWER {
        let Some(path) = VfsPath::parse(&format!("{stem_path}.{ext}")) else {
            continue;
        };
        let Some(bytes) = sidecar_bytes(vfs, &path).await else {
            continue;
        };
        if let Some(parsed) = parse_sidecar_bytes(vfs, stem_path, ext, &bytes).await {
            return Some(parsed);
        }
    }
    None
}

async fn parse_sidecar_bytes(
    vfs: &dyn Vfs,
    stem_path: &str,
    ext: &str,
    bytes: &[u8],
) -> Option<String> {
    if let Some(format) = karaoke::Format::from_ext(ext) {
        return karaoke::read(format, bytes, vfs, stem_path, ext).await;
    }
    let text = decode_text(bytes);
    if ext.eq_ignore_ascii_case("vtt") {
        webvtt::to_ttml(&text)
    } else if !text.trim().is_empty() {
        Some(text)
    } else {
        None
    }
}

async fn sidecar_bytes(vfs: &dyn Vfs, path: &VfsPath) -> Option<bytes::Bytes> {
    let meta = vfs.stat(path).await.ok()?;
    if meta.kind != EntryKind::File || !(1..=MAX_SIDECAR_BYTES).contains(&meta.size) {
        return None;
    }
    let bytes = vfs.read_range(path, 0..meta.size).await.ok()?;
    (bytes.len() as u64 == meta.size).then_some(bytes)
}

/// UTF-8（含 BOM）/ UTF-16 BOM；都不是时按有损 UTF-8 解。
fn decode_text(bytes: &[u8]) -> String {
    if let Some(rest) = bytes.strip_prefix(&[0xEF, 0xBB, 0xBF]) {
        return String::from_utf8_lossy(rest).into_owned();
    }
    let utf16 = |le: bool, rest: &[u8]| {
        let units: Vec<u16> = rest
            .chunks_exact(2)
            .map(|c| {
                if le {
                    u16::from_le_bytes([c[0], c[1]])
                } else {
                    u16::from_be_bytes([c[0], c[1]])
                }
            })
            .collect();
        String::from_utf16_lossy(&units)
    };
    if let Some(rest) = bytes.strip_prefix(&[0xFF, 0xFE]) {
        return utf16(true, rest);
    }
    if let Some(rest) = bytes.strip_prefix(&[0xFE, 0xFF]) {
        return utf16(false, rest);
    }
    String::from_utf8_lossy(bytes).into_owned()
}

async fn read_embedded(vfs: &dyn Vfs, path: &VfsPath, is_local: bool) -> Option<String> {
    let max_window = if is_local {
        lekis_scanner::tags::MAX_HEAD
    } else {
        REMOTE_MAX_WINDOW
    };
    match lekis_scanner::embedded::read_vfs_lyrics(
        vfs,
        path,
        HEAD_WINDOW,
        TAIL_WINDOW,
        max_window,
        None,
        None,
    )
    .await
    {
        Ok(found) => found,
        Err(e) => {
            tracing::debug!(target: "core", path = %path, error = %e, "embedded lyrics parse failed");
            None
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_formats() {
        assert_eq!(
            detect_format("[00:01.00]hello\n[00:02.00]world"),
            LyricsFormat::Lrc
        );
        assert_eq!(
            detect_format("[00:01.00]<00:01.00>he<00:01.50>llo"),
            LyricsFormat::EnhancedLrc
        );
        assert_eq!(
            detect_format("[ar:someone]\njust text"),
            LyricsFormat::Plain
        );
        assert_eq!(
            detect_format("<?xml version=\"1.0\"?><tt>"),
            LyricsFormat::Ttml
        );
        assert_eq!(
            detect_format("[kuwo:117]\r[ver:v1.0]\r[0:05.00]cr-only line"),
            LyricsFormat::Lrc
        );
        assert_eq!(
            detect_format("[kuwo:117][ver:v1.0][00:00.00]inline meta"),
            LyricsFormat::Lrc
        );
    }

    #[tokio::test]
    async fn reads_elrc_sidecar_with_japanese_word_timestamps() {
        let root = std::env::temp_dir().join(format!("lekis-elrc-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        std::fs::write(
            root.join("track.ELRC"),
            "[00:01.00]<00:01.00>原<00:01.50>文",
        )
        .unwrap();
        let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
        let lyrics = load(&vfs, &VfsPath::parse("track.flac").unwrap())
            .await
            .unwrap();
        assert_eq!(lyrics.format, LyricsFormat::EnhancedLrc);
        assert_eq!(lyrics.source, "sidecar");
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn converts_webvtt_blocks_to_frontend_ttml() {
        let input = "WEBVTT title\r\nKind: captions\r\n\r\n\
            NOTE\tcomment\r\n00:00.000 --> 00:01.000\r\nignore\r\n \t\r\n\
            STYLE\r\n::cue { color: lime }\r\n\r\n\
            REGION\r\nid:main\r\n\r\n\
            verse 1\r\n00:01.007 --> 00:04.120 align:start position:10%\r\n\
            <v 声優><c.blue><b>春</b> &amp; <i>夏</i></c></v>\r\n\
            <00:02.010><u>&lt;tag&gt;</u> [00:03.00]\r\n\r\n\
            01:40:05.123 --> 01:40:06.456\r\n<lang en>last\u{0}</lang>";
        let expected = "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body><div>\
            <p begin=\"1007ms\" end=\"4120ms\">春 &amp; 夏<br/>&lt;tag&gt; [00:03.00]</p>\
            <p begin=\"6005123ms\" end=\"6006456ms\">last</p></div></body></tt>";
        assert_eq!(webvtt::to_ttml(input).as_deref(), Some(expected));
        assert_eq!(detect_format(expected), LyricsFormat::Ttml);
    }

    #[test]
    fn skips_invalid_webvtt_cues_and_recovers_at_next_block() {
        for timing in [
            "00:61.123 --> 01:02.000",
            "01:60:00.000 --> 02:00:00.000",
            "00:00.00 --> 00:01.000",
            "00:01.000 --> 00:01.000",
            "00:02.000 --> 00:01.000",
            "00:00.000 --> broken",
            "9999999999999999999:00:00.000 --> 9999999999999999999:01:00.000",
        ] {
            let input = format!("WEBVTT\n\n{timing}\nbad");
            assert!(webvtt::to_ttml(&input).is_none());
            let recovered =
                webvtt::to_ttml(&format!("{input}\n\n00:00.001 --> 00:02.000\nok")).unwrap();
            assert!(recovered.contains(">ok</p>"));
            assert!(!recovered.contains("bad"));
        }
        for input in [
            "WEBVTTjunk\n\n00:00.000 --> 00:01.000\ntext",
            "WEBVTT\n\n00:00.000 --> 00:01.000\n<i></i>&nbsp;",
            "WEBVTT\n\nNOTE\n00:00.000 --> 00:01.000\nhidden",
        ] {
            assert!(webvtt::to_ttml(input).is_none());
        }
    }

    #[tokio::test]
    async fn loads_webvtt_in_sidecar_order_and_falls_back() {
        let root = std::env::temp_dir().join(format!("lekis-vtt-read-{}", std::process::id()));
        std::fs::create_dir_all(&root).unwrap();
        let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
        let audio = VfsPath::parse("disc.one.flac").unwrap();
        let vtt = root.join("disc.one.VTT");
        std::fs::write(&vtt, "\u{feff}WEBVTT\r\r00:01.001 --> 00:02.002\rtext").unwrap();
        let txt = root.join("disc.one.txt");
        std::fs::write(&txt, "fallback").unwrap();
        let lrc = root.join("disc.one.lrc");
        std::fs::write(&lrc, "[00:01.00]preferred").unwrap();
        assert_eq!(load(&vfs, &audio).await.unwrap().format, LyricsFormat::Lrc);
        std::fs::remove_file(lrc).unwrap();
        let lyrics = load(&vfs, &audio).await.unwrap();
        assert_eq!(lyrics.source, "sidecar");
        assert_eq!(lyrics.format, LyricsFormat::Ttml);
        assert!(lyrics
            .content
            .contains("<p begin=\"1001ms\" end=\"2002ms\">text</p>"));
        std::fs::OpenOptions::new()
            .write(true)
            .open(&vtt)
            .unwrap()
            .set_len(MAX_SIDECAR_BYTES + 1)
            .unwrap();
        assert_eq!(load(&vfs, &audio).await.unwrap().content, "fallback");
        std::fs::write(vtt, "WEBVTT\n\nNOTE ignore me").unwrap();
        assert_eq!(load(&vfs, &audio).await.unwrap().content, "fallback");
        std::fs::remove_file(txt).unwrap();
        assert!(load(&vfs, &audio).await.is_none());
        let mut flac = b"fLaC\x00\x00\x00\x22".to_vec();
        let mut stream_info = [0u8; 34];
        stream_info[..4].copy_from_slice(&[0x10, 0, 0x10, 0]);
        stream_info[10..18].copy_from_slice(&[0x0a, 0xc4, 0x42, 0xf0, 0, 0, 0xac, 0x44]);
        flac.extend_from_slice(&stream_info);
        let comment = b"LYRICS=embedded line";
        flac.extend_from_slice(&[0x84, 0, 0, (12 + comment.len()) as u8]);
        flac.extend_from_slice(&0u32.to_le_bytes());
        flac.extend_from_slice(&1u32.to_le_bytes());
        flac.extend_from_slice(&(comment.len() as u32).to_le_bytes());
        flac.extend_from_slice(comment);
        std::fs::write(root.join(audio.as_str()), flac).unwrap();
        let embedded = load(&vfs, &audio).await.unwrap();
        assert_eq!(embedded.source, "embedded");
        assert_eq!(embedded.content, "embedded line");
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn decodes_bom() {
        assert_eq!(decode_text(b"\xEF\xBB\xBFabc"), "abc");
        assert_eq!(decode_text(&[0xFF, 0xFE, b'a', 0, b'b', 0]), "ab");
        assert_eq!(
            detect_format("\u{feff}<?xml version=\"1.0\"?><tt></tt>"),
            LyricsFormat::Ttml
        );
        assert_eq!(
            detect_format("\u{feff}[00:01.00]<00:01.00>hi"),
            LyricsFormat::EnhancedLrc
        );
        assert_eq!(detect_format("\u{feff}[00:01.00]hi"), LyricsFormat::Lrc);
        assert!(karaoke::Format::from_ext("Qrc").is_some());
        assert!(karaoke::Format::from_ext("Krc").is_some());
        assert!(karaoke::Format::from_ext("Yrc").is_some());
    }
}
