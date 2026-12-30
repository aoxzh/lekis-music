//! 单一真相的内嵌封面与内嵌歌词提取管线。
//!
//! 统一覆盖：
//! - **所有主流音频容器与标签格式**：FLAC 原生 `PICTURE` 块 / Vorbis `METADATA_BLOCK_PICTURE` &
//!   `COVERART` / ID3v2 `APIC` / MP4 `covr` / APE 封面 / WAV & AIFF ID3v2 / DSF 尾部 ID3v2；
//! - **全量内嵌歌词字段**：Vorbis `LYRICS` / `UNSYNCEDLYRICS` / `SYNCEDLYRICS` / `SYNCLYRICS` /
//!   `LYRIC` / `UNSYNCED LYRICS` / `LYRICS:*` / `LRC`、ID3v2 `SYLT`（同步时间戳自动转 LRC） /
//!   `USLT` / `TXXX:LYRICS|UNSYNCEDLYRICS|SYNCEDLYRICS`、MP4 `©lyr` 与自由格式原子、APE 歌词字段、
//!   以及 DSF 尾部 ID3v2；
//! - **双传输路径**：本机绝对路径直读（`File` 原生 seek，无头尾窗口截断）与 VFS 渐进式
//!   `wanted_window` 补读（带上限与可取消超时，彻底消除大封面截断与重复重试循环）。

use std::fmt::Write as _;
use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::Path;
use std::sync::atomic::AtomicBool;

use bytes::Bytes;
use lekis_library::ScannedTags;
use lekis_types::{ErrorCode, LekisError, Result};
use lekis_vfs::partial::{self, PartialFile};
use lekis_vfs::{EntryKind, Vfs, VfsPath};
use lofty::ape::ApeTag;
use lofty::config::ParseOptions;
use lofty::file::{AudioFile, FileType, TaggedFile, TaggedFileExt};
use lofty::id3::v2::{
    Frame, Id3v2Tag, SyncTextContentType, SynchronizedTextFrame, TimestampFormat,
};
use lofty::mp4::{AtomData, AtomIdent, Ilst};
use lofty::ogg::tag::VorbisComments;
use lofty::picture::PictureType;
use lofty::probe::Probe;
use lofty::tag::{ItemKey, Tag, TagType};

use crate::tags::{self, MAX_HEAD};
use crate::{run_cancellable_io, SCAN_IO_TIMEOUT};

/// DSF/DFF 本地路径标签探测时的最大头部读取上限（80 字节头 + 常见 DFF 属性块）。
const LOCAL_DSD_HEADER_PROBE: u64 = 256 * 1024;

/// 渐进式 VFS 补读最多尝试次数（初始窗口 + 最多 3 次按容器结构扩展）。
const MAX_VFS_READ_ATTEMPTS: usize = 4;

/// 直接从本机文件路径读取音频标签与时长（支持 DSF/DFF，标签缺失时自动按文件名兜底）。
pub fn read_tags_from_path(path: &Path) -> Result<ScannedTags> {
    if let Some(dsd_tags) = try_read_local_dsd_tags(path)? {
        return Ok(dsd_tags);
    }
    let tagged = probe_local_path(path, true, false)?;
    let mut tags = ScannedTags::default();
    if let Some(tag) = tags::pick_tag(&tagged) {
        tags::apply_tag(&mut tags, tag);
    }
    let props = tagged.properties();
    tags.duration_ms = u64::try_from(props.duration().as_millis()).unwrap_or(0);
    if tags.title.trim().is_empty() || tags.artists.is_empty() || tags.album.is_none() {
        let fallback = lekis_types::filename_meta::parse_filename_meta(&path.to_string_lossy());
        if tags.title.trim().is_empty() {
            tags.title = fallback.title;
        }
        if tags.artists.is_empty() {
            tags.artists = fallback.artists;
        }
        if tags
            .album
            .as_deref()
            .is_none_or(|album| album.trim().is_empty())
        {
            tags.album = fallback.album;
        }
    }
    Ok(tags)
}

/// 从 [`PartialFile`] 读取最合适的内嵌封面（优先 `CoverFront`，其次 `Other`，再回退任意非空图）。
pub fn read_cover_art(path: &VfsPath, data: &PartialFile) -> Result<Option<Vec<u8>>> {
    if let Some(dsd_tag) = try_read_dsf_id3v2_from_partial(data, true)? {
        return Ok(dsd_tag.as_ref().and_then(pick_best_picture_from_tag));
    }
    let tagged = tags::read_tagged_file_with_options(path, data, false, true)?;
    Ok(extract_cover_art_from_tagged(&tagged))
}

/// 直接从本机文件路径读取最合适的内嵌封面（原生 `File` 随机 seek，零窗口截断）。
pub fn read_cover_art_from_path(path: &Path) -> Result<Option<Vec<u8>>> {
    if let Some(dsd_tag) = try_read_dsf_id3v2_from_path(path, true)? {
        return Ok(dsd_tag.as_ref().and_then(pick_best_picture_from_tag));
    }
    let tagged = probe_local_path(path, false, true)?;
    Ok(extract_cover_art_from_tagged(&tagged))
}

/// 从 [`PartialFile`] 读取内嵌歌词（优先同步歌词，覆盖 Vorbis / ID3v2 USLT+SYLT+TXXX / MP4 / APE / DSF）。
pub fn read_lyrics(path: &VfsPath, data: &PartialFile) -> Result<Option<String>> {
    if let Some(dsd_tag) = try_read_dsf_id3v2_from_partial(data, false)? {
        return Ok(dsd_tag.as_ref().and_then(|tag| {
            let mut candidates = Vec::new();
            collect_lyrics_from_tag(tag, &mut candidates);
            pick_best_lyrics(candidates)
        }));
    }
    let tagged = tags::read_tagged_file_with_options(path, data, false, false)?;
    Ok(extract_lyrics_from_tagged(&tagged))
}

/// 直接从本机文件路径读取内嵌歌词（原生 `File` 随机 seek，大封面不会截断歌词块）。
pub fn read_lyrics_from_path(path: &Path) -> Result<Option<String>> {
    if let Some(dsd_tag) = try_read_dsf_id3v2_from_path(path, false)? {
        return Ok(dsd_tag.as_ref().and_then(|tag| {
            let mut candidates = Vec::new();
            collect_lyrics_from_tag(tag, &mut candidates);
            pick_best_lyrics(candidates)
        }));
    }
    let tagged = probe_local_path(path, false, false)?;
    Ok(extract_lyrics_from_tagged(&tagged))
}

/// 通过 VFS 渐进式 `wanted_window` 补读提取音频内嵌封面（自动跳过截断并支持取消）。
#[allow(clippy::too_many_arguments)]
pub async fn read_vfs_cover_art(
    vfs: &dyn Vfs,
    path: &VfsPath,
    initial_head: u64,
    initial_tail: u64,
    max_window: u64,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
) -> Result<Option<Vec<u8>>> {
    read_vfs_embedded(
        vfs,
        path,
        initial_head,
        initial_tail,
        max_window,
        cancel,
        cancel_notify,
        read_cover_art,
    )
    .await
}

/// 通过 VFS 渐进式 `wanted_window` 补读提取音频内嵌歌词（大封面在前时自动扩展窗口）。
#[allow(clippy::too_many_arguments)]
pub async fn read_vfs_lyrics(
    vfs: &dyn Vfs,
    path: &VfsPath,
    initial_head: u64,
    initial_tail: u64,
    max_window: u64,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
) -> Result<Option<String>> {
    read_vfs_embedded(
        vfs,
        path,
        initial_head,
        initial_tail,
        max_window,
        cancel,
        cancel_notify,
        read_lyrics,
    )
    .await
}

#[allow(clippy::too_many_arguments)]
async fn read_vfs_embedded<T, F>(
    vfs: &dyn Vfs,
    path: &VfsPath,
    initial_head: u64,
    initial_tail: u64,
    max_window: u64,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
    parse: F,
) -> Result<Option<T>>
where
    T: Send + 'static,
    F: Fn(&VfsPath, &PartialFile) -> Result<Option<T>> + Copy + Send + Sync + 'static,
{
    let meta =
        match run_cancellable_io(vfs.stat(path), cancel, cancel_notify, SCAN_IO_TIMEOUT).await {
            Ok(m) => m,
            Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
            Err(_) => return Ok(None),
        };
    if !matches!(meta.kind, EntryKind::File) || meta.size == 0 {
        return Ok(None);
    }

    let cap = max_window.clamp(1, MAX_HEAD);
    let mut head = initial_head.min(cap).min(meta.size);
    let mut tail = initial_tail.min(cap).min(meta.size);

    for attempt in 0..MAX_VFS_READ_ATTEMPTS {
        let data = match run_cancellable_io(
            partial::read_head_tail(vfs, path, meta.size, head, tail),
            cancel,
            cancel_notify,
            SCAN_IO_TIMEOUT,
        )
        .await
        {
            Ok(d) => d,
            Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
            Err(_) => return Ok(None),
        };
        let path_owned = path.clone();
        let (parsed, wanted) = tokio::task::spawn_blocking(move || {
            let result = parse(&path_owned, &data);
            let wanted = if result.is_err() {
                tags::wanted_window(&data)
            } else {
                None
            };
            (result, wanted)
        })
        .await
        .map_err(|e| LekisError::internal(format!("embedded tag task: {e}")))?;

        match parsed {
            Ok(found) => return Ok(found),
            Err(err) => {
                if let Some(w) = wanted {
                    let next_head = w.head.min(cap).min(meta.size);
                    let next_tail = w.tail.min(cap).min(meta.size);
                    if attempt + 1 < MAX_VFS_READ_ATTEMPTS && (next_head > head || next_tail > tail)
                    {
                        tracing::debug!(
                            target: "scanner",
                            path = %path,
                            head = next_head,
                            tail = next_tail,
                            "embedded media outside read window, expanding"
                        );
                        head = next_head;
                        tail = next_tail;
                        continue;
                    }
                }
                tracing::debug!(
                    target: "scanner",
                    path = %path,
                    error = %err,
                    "embedded media parse failed"
                );
                return Ok(None);
            }
        }
    }
    Ok(None)
}

fn probe_local_path(
    path: &Path,
    read_properties: bool,
    read_cover_art: bool,
) -> Result<TaggedFile> {
    let options = ParseOptions::new()
        .read_properties(read_properties)
        .read_cover_art(read_cover_art);
    let guessed = Probe::open(path)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("open audio file: {e}")))?
        .options(options)
        .guess_file_type();
    if let Ok(probe) = guessed {
        if probe
            .file_type()
            .is_some_and(|ft| !matches!(ft, FileType::Custom(_)))
        {
            return probe
                .read()
                .map_err(|e| LekisError::new(ErrorCode::Decode, format!("read audio tags: {e}")));
        }
    }
    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("无法识别音频格式：{}", path.display()),
        ));
    };
    let Some(file_type) = FileType::from_ext(ext).filter(|ft| !matches!(ft, FileType::Custom(_)))
    else {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("无法识别音频格式：{}", path.display()),
        ));
    };
    let file = File::open(path)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("open audio file: {e}")))?;
    Probe::with_file_type(file, file_type)
        .options(options)
        .read()
        .map_err(|e| LekisError::new(ErrorCode::Decode, format!("read audio tags: {e}")))
}

fn sorted_tags(tagged: &TaggedFile) -> Vec<&Tag> {
    let mut list: Vec<&Tag> = tagged.tags().iter().collect();
    list.sort_by_key(|tag| std::cmp::Reverse(tags::tag_rank(tag.tag_type())));
    list
}

fn extract_cover_art_from_tagged(tagged: &TaggedFile) -> Option<Vec<u8>> {
    for tag in sorted_tags(tagged) {
        if let Some(bytes) = pick_best_picture_from_tag(tag) {
            return Some(bytes);
        }
    }
    None
}

fn pick_best_picture_from_tag(tag: &Tag) -> Option<Vec<u8>> {
    let mut best: Option<(u8, &[u8])> = None;
    for picture in tag.pictures() {
        let data = picture.data();
        if data.is_empty() {
            continue;
        }
        let rank = match picture.pic_type() {
            PictureType::CoverFront => 3,
            PictureType::Other => 2,
            _ => 1,
        };
        if best.is_none_or(|(best_rank, _)| rank > best_rank) {
            best = Some((rank, data));
            if rank == 3 {
                break;
            }
        }
    }
    best.map(|(_, data)| data.to_vec())
}

fn extract_lyrics_from_tagged(tagged: &TaggedFile) -> Option<String> {
    let mut candidates = Vec::new();
    for tag in sorted_tags(tagged) {
        collect_lyrics_from_tag(tag, &mut candidates);
    }
    pick_best_lyrics(candidates)
}

#[derive(Debug)]
struct LyricsCandidate {
    text: String,
    synced: bool,
}

fn push_candidate(out: &mut Vec<LyricsCandidate>, raw: &str, force_synced: bool) {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return;
    }
    let synced = force_synced || looks_like_synced_lyrics(trimmed);
    if !out.iter().any(|existing| existing.text == trimmed) {
        out.push(LyricsCandidate {
            text: trimmed.to_string(),
            synced,
        });
    }
}

fn pick_best_lyrics(candidates: Vec<LyricsCandidate>) -> Option<String> {
    if let Some(pos) = candidates.iter().position(|c| c.synced) {
        return Some(candidates.into_iter().nth(pos)?.text);
    }
    candidates.into_iter().next().map(|c| c.text)
}

fn collect_lyrics_from_tag(tag: &Tag, out: &mut Vec<LyricsCandidate>) {
    // 1. 通用映射字段（遍历全部值，避免首个空帧遮挡后续有效歌词）。
    for key in [ItemKey::Lyrics, ItemKey::UnsyncLyrics] {
        for value in tag.get_strings(key) {
            push_candidate(out, value, false);
        }
    }

    // 2. 格式专属保留字段（lofty 0.25 默认在 companion_tag 中保留非标准键与 ID3v2 SYLT/TXXX）。
    match tag.tag_type() {
        TagType::VorbisComments => {
            let vorbis = VorbisComments::from(tag.clone());
            for (k, v) in vorbis.items() {
                if let Some(prefer_synced) = is_lyrics_field_key(k) {
                    push_candidate(out, v, prefer_synced && looks_like_synced_lyrics(v));
                }
            }
        }
        TagType::Id3v2 => {
            let id3 = Id3v2Tag::from(tag.clone());
            for frame in &id3 {
                match frame {
                    Frame::Binary(bf) if bf.id().as_str().eq_ignore_ascii_case("SYLT") => {
                        if let Ok(sylt) = SynchronizedTextFrame::parse(&bf.data, bf.flags()) {
                            if let Some(lrc) = format_sylt_as_lrc(&sylt) {
                                push_candidate(out, &lrc, true);
                            }
                        }
                    }
                    Frame::UnsynchronizedText(uslt) => {
                        push_candidate(out, &uslt.content, false);
                    }
                    Frame::UserText(txxx) if is_lyrics_field_key(&txxx.description).is_some() => {
                        push_candidate(out, &txxx.content, false);
                    }
                    _ => {}
                }
            }
        }
        TagType::Ape => {
            let ape = ApeTag::from(tag.clone());
            for item in &ape {
                if is_lyrics_field_key(item.key()).is_some() {
                    if let Some(text) = item.value().text() {
                        push_candidate(out, text, false);
                    }
                }
            }
        }
        TagType::Mp4Ilst => {
            let ilst = Ilst::from(tag.clone());
            for atom in &ilst {
                if let AtomIdent::Freeform { name, .. } = atom.ident() {
                    if is_lyrics_field_key(name).is_some() {
                        for data in atom.data() {
                            if let AtomData::UTF8(s) | AtomData::UTF16(s) = data {
                                push_candidate(out, s, false);
                            }
                        }
                    }
                }
            }
        }
        _ => {}
    }
}

/// 判断扩展字段名是否代表歌词键；返回值 `Some(true)` 表示字段名显式声明同步歌词。
fn is_lyrics_field_key(raw: &str) -> Option<bool> {
    let upper = raw.trim().to_ascii_uppercase();
    let base = upper.split_once(':').map_or(upper.as_str(), |(lhs, _)| lhs);
    match base {
        "SYNCEDLYRICS" | "SYNCLYRICS" | "SYNCED LYRICS" | "SYNC LYRICS" | "SYNCED_LYRICS"
        | "LRC" | "SYLT" => Some(true),
        "LYRICS" | "LYRIC" | "UNSYNCEDLYRICS" | "UNSYNCED LYRICS" | "UNSYNCED_LYRICS" | "USLT" => {
            Some(false)
        }
        _ => None,
    }
}

/// 快速判断一段文本是否含 LRC / TTML 时间戳。
fn looks_like_synced_lyrics(content: &str) -> bool {
    let trimmed = content.trim_start_matches('\u{feff}').trim_start();
    if trimmed.starts_with("<?xml") || trimmed.starts_with("<tt") {
        return true;
    }
    let bytes = trimmed.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'[' {
            let mut j = i + 1;
            let mut min_digits = 0usize;
            while j < bytes.len() && bytes[j].is_ascii_digit() && min_digits < 3 {
                j += 1;
                min_digits += 1;
            }
            if (1..=3).contains(&min_digits)
                && j + 2 < bytes.len()
                && bytes[j] == b':'
                && bytes[j + 1].is_ascii_digit()
                && bytes[j + 2].is_ascii_digit()
            {
                return true;
            }
        }
        i += 1;
    }
    false
}

/// 将 ID3v2 `SYLT` 毫秒级同步歌词帧转为标准 LRC 文本。
fn format_sylt_as_lrc(frame: &SynchronizedTextFrame<'_>) -> Option<String> {
    if frame.timestamp_format != TimestampFormat::MS
        || !matches!(
            frame.content_type,
            SyncTextContentType::Lyrics | SyncTextContentType::Other
        )
        || frame.content.is_empty()
    {
        return None;
    }

    let has_newlines = frame
        .content
        .iter()
        .any(|(_, s)| s.contains('\n') || s.contains('\r'));
    let mut lines: Vec<(u32, String)> = Vec::new();

    if !has_newlines {
        for (ms, text) in &frame.content {
            let cleaned = text.trim();
            if !cleaned.is_empty() {
                lines.push((*ms, cleaned.to_string()));
            }
        }
    } else {
        let mut current_ms: Option<u32> = None;
        let mut current_text = String::new();
        for (ms, raw) in &frame.content {
            let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
            for (part_idx, part) in normalized.split('\n').enumerate() {
                if part_idx > 0 {
                    if let Some(start) = current_ms.take() {
                        let trimmed = current_text.trim();
                        if !trimmed.is_empty() {
                            lines.push((start, trimmed.to_string()));
                        }
                    }
                    current_text.clear();
                }
                if !part.is_empty() {
                    if current_ms.is_none() {
                        current_ms = Some(*ms);
                    }
                    current_text.push_str(part);
                }
            }
        }
        if let Some(start) = current_ms {
            let trimmed = current_text.trim();
            if !trimmed.is_empty() {
                lines.push((start, trimmed.to_string()));
            }
        }
    }

    if lines.is_empty() {
        return None;
    }

    let mut out = String::new();
    for (ms, text) in lines {
        let mins = ms / 60_000;
        let secs = (ms % 60_000) / 1_000;
        let cs = (ms % 1_000) / 10;
        let _ = writeln!(out, "[{mins:02}:{secs:02}.{cs:02}]{text}");
    }
    Some(out.trim_end().to_string())
}

// ---------------------------------------------------------------------------
// DSF / DFF 本机与 PartialFile 辅助
// ---------------------------------------------------------------------------

fn parse_standalone_id3v2_any(raw: &[u8], read_cover_art: bool) -> Option<Tag> {
    if !raw.starts_with(b"ID3") {
        return None;
    }
    let options = ParseOptions::new()
        .read_properties(false)
        .read_cover_art(read_cover_art);
    let tagged = Probe::with_file_type(io::Cursor::new(raw), FileType::Mpeg)
        .options(options)
        .read()
        .ok()?;
    sorted_tags(&tagged).into_iter().next().cloned()
}

fn try_read_dsf_id3v2_from_partial(
    data: &PartialFile,
    read_cover_art: bool,
) -> Result<Option<Option<Tag>>> {
    let Some(hdr) = data.head.get(0..28) else {
        return Ok(None);
    };
    if &hdr[0..4] != b"DSD " {
        return Ok(None);
    }
    let meta_offset = u64::from_le_bytes([
        hdr[20], hdr[21], hdr[22], hdr[23], hdr[24], hdr[25], hdr[26], hdr[27],
    ]);
    if meta_offset < 80 || meta_offset >= data.size {
        return Ok(Some(None));
    }
    let Some(raw) = partial_slice(data, meta_offset, data.size - meta_offset) else {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "DSF ID3v2 metadata outside current head/tail window",
        ));
    };
    Ok(Some(parse_standalone_id3v2_any(raw, read_cover_art)))
}

fn partial_slice(data: &PartialFile, at: u64, len: u64) -> Option<&[u8]> {
    let end = at.checked_add(len)?;
    if end <= data.head.len() as u64 {
        return data.head.get(at as usize..end as usize);
    }
    let tail_at = data.tail_offset();
    if !data.tail.is_empty() && at >= tail_at && end <= data.size {
        return data
            .tail
            .get((at - tail_at) as usize..(end - tail_at) as usize);
    }
    None
}

fn try_read_dsf_id3v2_from_path(path: &Path, read_cover_art: bool) -> Result<Option<Option<Tag>>> {
    let mut file = File::open(path)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("open audio file: {e}")))?;
    let size = file
        .metadata()
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("stat audio file: {e}")))?
        .len();
    if size < 28 {
        return Ok(None);
    }
    let mut hdr = [0u8; 28];
    file.read_exact(&mut hdr)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("read audio header: {e}")))?;
    if &hdr[0..4] != b"DSD " {
        return Ok(None);
    }
    let meta_offset = u64::from_le_bytes([
        hdr[20], hdr[21], hdr[22], hdr[23], hdr[24], hdr[25], hdr[26], hdr[27],
    ]);
    if meta_offset < 80 || meta_offset >= size {
        return Ok(Some(None));
    }
    let meta_len = size - meta_offset;
    if meta_len > MAX_HEAD {
        return Ok(Some(None));
    }
    file.seek(SeekFrom::Start(meta_offset))
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek DSF metadata: {e}")))?;
    let mut raw = vec![0u8; meta_len as usize];
    file.read_exact(&mut raw)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("read DSF metadata: {e}")))?;
    Ok(Some(parse_standalone_id3v2_any(&raw, read_cover_art)))
}

fn try_read_local_dsd_tags(path: &Path) -> Result<Option<ScannedTags>> {
    let mut file = File::open(path)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("open audio file: {e}")))?;
    let size = file
        .metadata()
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("stat audio file: {e}")))?
        .len();
    if size < 16 {
        return Ok(None);
    }
    let mut magic = [0u8; 16];
    file.read_exact(&mut magic)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("read audio header: {e}")))?;
    let is_dsf = &magic[0..4] == b"DSD ";
    let is_dff = &magic[0..4] == b"FRM8" && &magic[12..16] == b"DSD ";
    if !is_dsf && !is_dff {
        return Ok(None);
    }
    let head_len = size.min(LOCAL_DSD_HEADER_PROBE) as usize;
    file.seek(SeekFrom::Start(0))
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek DSD head: {e}")))?;
    let mut head = vec![0u8; head_len];
    file.read_exact(&mut head)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("read DSD head: {e}")))?;

    let tail = if is_dsf && (head_len as u64) < size && head.len() >= 28 {
        let meta_offset = u64::from_le_bytes([
            head[20], head[21], head[22], head[23], head[24], head[25], head[26], head[27],
        ]);
        if meta_offset >= 80 && meta_offset < size && size - meta_offset <= MAX_HEAD {
            let tail_len = (size - meta_offset) as usize;
            file.seek(SeekFrom::Start(meta_offset))
                .map_err(|e| LekisError::new(ErrorCode::Io, format!("seek DSF tail: {e}")))?;
            let mut buf = vec![0u8; tail_len];
            file.read_exact(&mut buf)
                .map_err(|e| LekisError::new(ErrorCode::Io, format!("read DSF tail: {e}")))?;
            Bytes::from(buf)
        } else {
            Bytes::new()
        }
    } else {
        Bytes::new()
    };

    let data = PartialFile {
        size,
        head: Bytes::from(head),
        tail,
    };
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("track.dsf");
    let vfs_path = VfsPath::parse(name).unwrap_or_else(VfsPath::root);
    tags::try_read_dsd_tags(&vfs_path, &data)
}

#[cfg(test)]
mod tests;
