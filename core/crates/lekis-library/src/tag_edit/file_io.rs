//! 基于 `lofty` 的音频标签文件读写、缓存备份、原子替换与回滚恢复。

use super::{
    effective_backup_dir, path_hash64, TagBackup, TagField, BACKUP_MAX_AGE_SECS, BACKUP_MAX_FILES,
    FIELDS, TAG_BACKUP_SUFFIX, TAG_BACKUP_VERSION,
};
use lekis_types::{now_ms, ErrorCode, LekisError, Result, TrackTagOverrides};
use lofty::ape::ApeTag;
use lofty::config::WriteOptions;
use lofty::file::{FileType, TaggedFile, TaggedFileExt};
use lofty::id3::v2::Id3v2Tag;
use lofty::picture::{Picture, PictureType};
use lofty::probe::Probe;
use lofty::tag::{ItemKey, Tag, TagExt, TagType};
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

/// 将字符串按 UTF-8 字符边界截断至不超过 `max_bytes` 字节，防止长 CJK 文件名触发 `ENAMETOOLONG`。
fn truncate_utf8_bytes(input: &str, max_bytes: usize) -> &str {
    if input.len() <= max_bytes {
        return input;
    }
    let mut end = max_bytes;
    while end > 0 && !input.is_char_boundary(end) {
        end -= 1;
    }
    &input[..end]
}

/// 备份文件路径：`<缓存/临时备份目录>/<截断文件名>-<路径哈希>.lekis-tags-backup.json`。
pub fn backup_path_for(file: &Path) -> PathBuf {
    let dir = effective_backup_dir();
    let stem = file
        .file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| "track".to_owned());
    let safe_name: String = stem
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_') || !c.is_ascii() {
                c
            } else {
                '_'
            }
        })
        .collect();
    let truncated = truncate_utf8_bytes(&safe_name, 120);
    let hash = path_hash64(file);
    dir.join(format!("{truncated}-{hash:016x}{TAG_BACKUP_SUFFIX}"))
}

/// 旧版同目录备份路径（仅用于向后兼容恢复旧版本留下的备份）。
pub(super) fn legacy_backup_path_for(file: &Path) -> PathBuf {
    let mut name = file
        .file_name()
        .map(|name| name.to_os_string())
        .unwrap_or_default();
    name.push(TAG_BACKUP_SUFFIX);
    file.with_file_name(name)
}

pub(super) fn read_file_tags(path: &Path) -> Result<TrackTagOverrides> {
    let metadata = std::fs::metadata(path).map_err(|e| io_error("读取音频文件信息", path, e))?;
    if !metadata.is_file() {
        return Err(LekisError::invalid(format!(
            "不是普通文件：{}",
            path.to_string_lossy()
        )));
    }
    let tagged = probe_file(path)?;
    ensure_supported(tagged.file_type(), path)?;
    let Some(tag) = tagged.primary_tag().or_else(|| tagged.first_tag()) else {
        return Ok(TrackTagOverrides::default());
    };
    Ok(snapshot_from_tag(tag))
}

fn probe_file(path: &Path) -> Result<TaggedFile> {
    let probe = Probe::open(path).map_err(|e| parse_error(path, e))?;
    let probe = probe.guess_file_type().map_err(|e| {
        if e.kind() == ErrorKind::NotFound || e.kind() == ErrorKind::PermissionDenied {
            io_error("读取音频文件", path, e)
        } else {
            LekisError::new(
                ErrorCode::Decode,
                format!("无法识别音频格式（{}）：{e}", path.to_string_lossy()),
            )
        }
    })?;
    probe.read().map_err(|e| parse_error(path, e))
}

fn parse_error(path: &Path, error: lofty::error::FileParseError) -> LekisError {
    let code = if error.is_unknown_format() {
        ErrorCode::Unsupported
    } else {
        ErrorCode::Decode
    };
    LekisError::new(
        code,
        format!("解析音频标签失败（{}）：{error}", path.to_string_lossy()),
    )
}

fn ensure_supported(file_type: FileType, path: &Path) -> Result<()> {
    match file_type {
        FileType::Mpeg
        | FileType::Flac
        | FileType::Mp4
        | FileType::Aac
        | FileType::Vorbis
        | FileType::Opus
        | FileType::Wav
        | FileType::Aiff
        | FileType::Ape => Ok(()),
        _ => Err(LekisError::unsupported(format!(
            "不支持的音频格式（支持 MP3 / FLAC / M4A / AAC / OGG / Opus / WAV / AIFF / APE）：{}",
            path.to_string_lossy()
        ))),
    }
}

fn snapshot_from_tag(tag: &Tag) -> TrackTagOverrides {
    TrackTagOverrides {
        title: text(tag, ItemKey::TrackTitle),
        artist: joined_text(tag, &[ItemKey::TrackArtist, ItemKey::TrackArtists], " / "),
        album: text(tag, ItemKey::AlbumTitle),
        album_artist: joined_text(tag, &[ItemKey::AlbumArtist, ItemKey::AlbumArtists], " / "),
        track_no: number(tag, ItemKey::TrackNumber),
        disc_no: number(tag, ItemKey::DiscNumber),
        year: year(tag),
        genre: joined_text(tag, &[ItemKey::Genre], "; "),
        comment: text(tag, ItemKey::Comment),
        composer: text(tag, ItemKey::Composer),
        lyricist: text(tag, ItemKey::Lyricist),
        musicbrainz_track_id: musicbrainz_id(tag, ItemKey::MusicBrainzRecordingId),
        musicbrainz_album_id: text(tag, ItemKey::MusicBrainzReleaseId),
    }
}

fn text(tag: &Tag, key: ItemKey) -> Option<String> {
    tag.get_string(key)
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
}

fn joined_text(tag: &Tag, keys: &[ItemKey], separator: &str) -> Option<String> {
    let mut values = Vec::new();
    for key in keys {
        for value in tag.get_strings(*key) {
            let value = value.trim();
            if !value.is_empty() && !values.iter().any(|existing| existing == value) {
                values.push(value.to_owned());
            }
        }
    }
    if values.is_empty() {
        None
    } else {
        Some(values.join(separator))
    }
}

fn number(tag: &Tag, key: ItemKey) -> Option<u32> {
    let raw = tag.get_string(key)?;
    raw.split(['/', ';', ','])
        .map(str::trim)
        .find_map(|part| part.parse::<u32>().ok())
        .filter(|value| *value > 0)
}

fn year(tag: &Tag) -> Option<i32> {
    for key in [ItemKey::RecordingDate, ItemKey::Year] {
        if let Some(raw) = tag.get_string(key) {
            let digits: String = raw
                .trim()
                .chars()
                .take_while(char::is_ascii_digit)
                .collect();
            if digits.len() >= 4 {
                if let Ok(value) = digits[..4].parse::<i32>() {
                    if (1000..=9999).contains(&value) {
                        return Some(value);
                    }
                }
            }
        }
    }
    None
}

fn musicbrainz_id(tag: &Tag, key: ItemKey) -> Option<String> {
    if let Some(value) = text(tag, key) {
        return Some(value);
    }
    tag.get_binary(key, true)
        .and_then(|bytes| std::str::from_utf8(bytes).ok())
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
}

pub(super) struct TagWriteOutput {
    pub(super) backup_path: String,
    pub(super) file_size: u64,
    pub(super) file_mtime_ms: i64,
    pub(super) current_tags: TrackTagOverrides,
}

pub(super) fn write_tags_with_backup(
    file: &Path,
    overrides: &TrackTagOverrides,
) -> Result<TagWriteOutput> {
    let metadata = std::fs::metadata(file).map_err(|e| io_error("读取音频文件信息", file, e))?;
    if metadata.permissions().readonly() {
        return Err(LekisError::new(
            ErrorCode::PermissionDenied,
            format!("文件是只读的：{}", file.to_string_lossy()),
        ));
    }
    let original = read_file_tags(file)?;
    let backup = TagBackup {
        version: TAG_BACKUP_VERSION,
        created_at_ms: now_ms(),
        file_path: file.to_string_lossy().into_owned(),
        file_size: metadata.len(),
        file_mtime_ms: modified_ms(&metadata),
        tags: original.clone(),
    };
    let backup_path = backup_path_for(file);
    write_backup_json(&backup_path, &backup)?;

    let write_result = write_tags_atomic(file, overrides, false);
    if let Err(error) = write_result {
        let recovery = ensure_original(file, &original);
        return Err(match recovery {
            Ok(()) => LekisError::new(
                error.code,
                format!("{}；已尝试从备份恢复原标签", error.message),
            ),
            Err(recovery_error) => LekisError::new(
                error.code,
                format!(
                    "{}；自动恢复也失败：{}（备份：{}）",
                    error.message,
                    recovery_error.message,
                    backup_path.to_string_lossy()
                ),
            ),
        });
    }

    #[cfg(test)]
    if take_forced_failure(file) {
        let recovery = ensure_original(file, &original);
        return Err(match recovery {
            Ok(()) => LekisError::internal("forced post-write failure (test); original restored"),
            Err(error) => LekisError::internal(format!(
                "forced post-write failure (test); restore failed: {}",
                error.message
            )),
        });
    }

    let written = read_file_tags(file)?;
    let mismatched = mismatched_fields(overrides, &written, false);
    if !mismatched.is_empty() {
        let recovery = ensure_original(file, &original);
        return Err(match recovery {
            Ok(()) => LekisError::new(
                ErrorCode::Decode,
                format!(
                    "写入后重新读取的标签不一致（{}）；已从备份恢复",
                    mismatched.join(", ")
                ),
            ),
            Err(error) => LekisError::new(
                ErrorCode::Decode,
                format!(
                    "写入后重新读取的标签不一致（{}），自动恢复失败：{}（备份：{}）",
                    mismatched.join(", "),
                    error.message,
                    backup_path.to_string_lossy()
                ),
            ),
        });
    }

    let new_metadata =
        std::fs::metadata(file).map_err(|e| io_error("读取写入后的文件信息", file, e))?;
    Ok(TagWriteOutput {
        backup_path: backup_path.to_string_lossy().into_owned(),
        file_size: new_metadata.len(),
        file_mtime_ms: modified_ms(&new_metadata),
        current_tags: written,
    })
}

fn mismatched_fields(
    expected: &TrackTagOverrides,
    actual: &TrackTagOverrides,
    all_fields: bool,
) -> Vec<String> {
    let mut out = Vec::new();
    for field in FIELDS {
        if !all_fields && !field.is_set(expected) {
            continue;
        }
        let matches = match field {
            TagField::TrackNo => expected.track_no == actual.track_no,
            TagField::DiscNo => expected.disc_no == actual.disc_no,
            TagField::Year => expected.year == actual.year,
            _ => {
                let expected = field.value(expected);
                let actual = field.value(actual);
                match (expected, actual) {
                    (Some(expected), Some(actual)) => values_equivalent(field, expected, actual),
                    (None, None) => true,
                    _ => false,
                }
            }
        };
        if !matches {
            out.push(field.key().to_owned());
        }
    }
    out
}

fn values_equivalent(field: TagField, expected: &str, actual: &str) -> bool {
    match field {
        TagField::Artist | TagField::AlbumArtist => {
            let expected: Vec<&str> = field.split_values(expected);
            let actual: Vec<&str> = actual.split(" / ").map(str::trim).collect();
            expected == actual
        }
        TagField::Genre => {
            let expected: Vec<&str> = field.split_values(expected);
            let actual: Vec<&str> = actual.split(';').map(str::trim).collect();
            expected == actual
        }
        _ => expected.trim() == actual.trim(),
    }
}

fn write_tags_atomic(file: &Path, values: &TrackTagOverrides, explicit_all: bool) -> Result<()> {
    let is_symlink = std::fs::symlink_metadata(file)
        .map(|m| m.file_type().is_symlink())
        .unwrap_or(false);
    let target_buf;
    let target: &Path = if is_symlink {
        target_buf =
            std::fs::canonicalize(file).map_err(|e| io_error("解析符号链接目标", file, e))?;
        &target_buf
    } else {
        file
    };
    let metadata =
        std::fs::metadata(target).map_err(|e| io_error("读取音频文件信息", target, e))?;
    if metadata.permissions().readonly() {
        return Err(LekisError::new(
            ErrorCode::PermissionDenied,
            format!("文件是只读的：{}", target.to_string_lossy()),
        ));
    }
    let parent = target.parent().ok_or_else(|| {
        LekisError::invalid(format!("文件没有父目录：{}", target.to_string_lossy()))
    })?;
    let temp = temp_path(parent, target)?;
    let cleanup = TempFileGuard(&temp);

    std::fs::copy(target, &temp).map_err(|e| io_error("复制到临时文件", &temp, e))?;
    apply_tags_to_path(&temp, values, explicit_all)?;
    std::fs::set_permissions(&temp, metadata.permissions())
        .map_err(|e| io_error("保留文件权限", &temp, e))?;
    if let Ok(handle) = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(&temp)
    {
        let _ = handle.sync_all();
    }
    std::fs::rename(&temp, target).map_err(|e| {
        if is_file_busy(&e) {
            LekisError::new(
                ErrorCode::PermissionDenied,
                format!(
                    "文件可能正在播放或被其它程序占用：{}（{e}）",
                    target.to_string_lossy()
                ),
            )
        } else {
            io_error("替换音频文件", target, e)
        }
    })?;
    cleanup.disarm();
    Ok(())
}

fn apply_tags_to_path(path: &Path, values: &TrackTagOverrides, explicit_all: bool) -> Result<()> {
    let (mut tag, fallback_snapshot) = {
        let tagged = probe_file(path)?;
        let file_type = tagged.file_type();
        ensure_supported(file_type, path)?;
        let tag_type = primary_tag_type(file_type, path)?;
        if let Some(primary) = tagged.primary_tag() {
            (primary.clone(), None)
        } else {
            let fallback = (!explicit_all)
                .then(|| tagged.first_tag().map(snapshot_from_tag))
                .flatten();
            (Tag::new(tag_type), fallback)
        }
    };

    if let Some(existing) = fallback_snapshot {
        write_fields(path, &mut tag, &existing, false)?;
    }
    write_fields(path, &mut tag, values, explicit_all)?;
    save_generic_tag(path, tag)
}

fn save_generic_tag(path: &Path, tag: Tag) -> Result<()> {
    if tag.tag_type() == TagType::Ape {
        let ape = ApeTag::from(tag);
        save_tag(path, &ape)
    } else {
        save_tag(path, &tag)
    }
}

fn write_fields(
    path: &Path,
    tag: &mut Tag,
    values: &TrackTagOverrides,
    explicit_all: bool,
) -> Result<()> {
    for field in FIELDS {
        if !explicit_all && !field.is_set(values) {
            continue;
        }
        if !field.write(tag, values) {
            return Err(LekisError::unsupported(format!(
                "当前格式不支持写入字段 {}：{}",
                field.key(),
                path.to_string_lossy()
            )));
        }
    }
    Ok(())
}

fn save_tag(path: &Path, tag: &impl TagExt) -> Result<()> {
    tag.save_to_path(path, WriteOptions::default())
        .map_err(|e| {
            LekisError::new(
                ErrorCode::Decode,
                format!("写入标签失败（{}）：{e}", path.to_string_lossy()),
            )
        })
}

/// Apply library metadata to a private export copy. Missing optional assets
/// retain embedded values when enabled; disabling them removes their tag items.
pub fn write_export_tags(
    path: &Path,
    values: &TrackTagOverrides,
    include_artwork: bool,
    artwork: Option<&[u8]>,
    include_lyrics: bool,
    lyrics: Option<&str>,
) -> Result<()> {
    let mut file = probe_file(path)?;
    let primary = primary_tag_type(file.file_type(), path)?;
    if file.primary_tag().is_none() {
        file.insert_tag(Tag::new(primary));
    }
    for original in file.tags() {
        let mut tag = original.clone();
        let main = tag.tag_type() == primary;
        let mut changed = main;
        if !include_artwork && !tag.pictures().is_empty() {
            while !tag.pictures().is_empty() {
                tag.remove_picture(tag.pictures().len() - 1);
            }
            changed = true;
        }
        let replace_lyrics = !include_lyrics || (main && lyrics.is_some());
        if replace_lyrics {
            for key in [ItemKey::Lyrics, ItemKey::UnsyncLyrics] {
                if tag.get(key).is_some() {
                    tag.remove_key(key);
                    changed = true;
                }
            }
        }
        if main {
            write_fields(path, &mut tag, values, false)?;
            if let Some(bytes) = artwork.filter(|_| include_artwork) {
                let mut picture = Picture::from_reader(&mut std::io::Cursor::new(bytes))
                    .map_err(|error| LekisError::invalid(format!("无法嵌入封面：{error}")))?;
                picture.set_pic_type(PictureType::CoverFront);
                tag.remove_picture_type(PictureType::CoverFront);
                tag.push_picture(picture);
            }
            if let Some(text) = lyrics.filter(|_| include_lyrics) {
                let key = if primary == TagType::Id3v2 {
                    ItemKey::UnsyncLyrics
                } else {
                    ItemKey::Lyrics
                };
                if !tag.insert_text(key, text.to_owned()) {
                    return Err(LekisError::unsupported("该格式不能写入歌词标签"));
                }
            }
        }
        if tag.tag_type() == TagType::Id3v2 && replace_lyrics {
            let mut id3 = Id3v2Tag::from(tag);
            id3.retain(|frame| frame.id().as_str() != "SYLT");
            save_tag(path, &id3)?;
        } else if changed {
            save_generic_tag(path, tag)?;
        }
    }
    Ok(())
}

fn primary_tag_type(file_type: FileType, path: &Path) -> Result<TagType> {
    match file_type {
        FileType::Mpeg
        | FileType::Flac
        | FileType::Mp4
        | FileType::Aac
        | FileType::Vorbis
        | FileType::Opus
        | FileType::Wav
        | FileType::Aiff
        | FileType::Ape => {
            let tag_type = file_type.primary_tag_type();
            if file_type.tag_support(tag_type).is_writable() {
                Ok(tag_type)
            } else {
                Err(LekisError::unsupported(format!(
                    "这种格式不支持写入标签：{}",
                    path.to_string_lossy()
                )))
            }
        }
        _ => Err(LekisError::unsupported(format!(
            "不支持的音频格式：{}",
            path.to_string_lossy()
        ))),
    }
}

fn write_backup_json(path: &Path, backup: &TagBackup) -> Result<()> {
    let json = serde_json::to_vec_pretty(backup)
        .map_err(|e| LekisError::internal(format!("serialize tag backup: {e}")))?;
    let parent = path.parent().ok_or_else(|| {
        LekisError::invalid(format!("备份文件没有父目录：{}", path.to_string_lossy()))
    })?;
    std::fs::create_dir_all(parent).map_err(|e| io_error("创建标签备份目录", parent, e))?;
    let temp = temp_path(parent, path)?;
    let cleanup = TempFileGuard(&temp);
    {
        use std::io::Write;
        let mut file =
            std::fs::File::create(&temp).map_err(|e| io_error("创建标签备份", &temp, e))?;
        file.write_all(&json)
            .map_err(|e| io_error("写入标签备份", &temp, e))?;
        file.sync_all()
            .map_err(|e| io_error("同步标签备份", &temp, e))?;
    }
    std::fs::rename(&temp, path).map_err(|e| io_error("替换标签备份", path, e))?;
    cleanup.disarm();
    prune_old_backups(parent);
    Ok(())
}

fn prune_old_backups(dir: &Path) {
    let Ok(rd) = std::fs::read_dir(dir) else {
        return;
    };
    let now = std::time::SystemTime::now();
    let mut kept: Vec<(std::time::SystemTime, PathBuf)> = Vec::new();
    for entry in rd.flatten() {
        let path = entry.path();
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if !name.ends_with(TAG_BACKUP_SUFFIX) {
            continue;
        }
        let modified = entry
            .metadata()
            .ok()
            .and_then(|m| m.modified().ok())
            .unwrap_or(UNIX_EPOCH);
        let expired = now
            .duration_since(modified)
            .map(|age| age.as_secs() > BACKUP_MAX_AGE_SECS)
            .unwrap_or(false);
        if expired {
            let _ = std::fs::remove_file(&path);
        } else {
            kept.push((modified, path));
        }
    }
    if kept.len() > BACKUP_MAX_FILES {
        kept.sort_by_key(|(mtime, _)| *mtime);
        let to_remove = kept.len() - BACKUP_MAX_FILES;
        for (_, path) in kept.into_iter().take(to_remove) {
            let _ = std::fs::remove_file(path);
        }
    }
}

pub(super) fn read_backup(path: &Path) -> Result<TagBackup> {
    let bytes = std::fs::read(path).map_err(|e| io_error("读取标签备份", path, e))?;
    let backup: TagBackup = serde_json::from_slice(&bytes).map_err(|e| {
        LekisError::new(
            ErrorCode::InvalidArgument,
            format!("标签备份格式不对（{}）：{e}", path.to_string_lossy()),
        )
    })?;
    if backup.version != TAG_BACKUP_VERSION {
        return Err(LekisError::unsupported(format!(
            "不支持的标签备份版本：{}",
            backup.version
        )));
    }
    Ok(backup)
}

pub(super) struct RestoreOutput {
    pub(super) backup_path: String,
    pub(super) file_size: u64,
    pub(super) file_mtime_ms: i64,
    pub(super) current_tags: TrackTagOverrides,
}

pub(super) fn restore_tags_with_backup(file: &Path) -> Result<RestoreOutput> {
    let primary_backup = backup_path_for(file);
    let legacy_backup = legacy_backup_path_for(file);
    let (backup_path, is_legacy) = if primary_backup.is_file() {
        (primary_backup, false)
    } else if legacy_backup.is_file() {
        (legacy_backup, true)
    } else {
        (primary_backup, false)
    };
    let backup = read_backup(&backup_path)?;
    write_tags_atomic(file, &backup.tags, true)?;
    let restored = read_file_tags(file)?;
    if !all_fields_match(&backup.tags, &restored) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!(
                "从备份恢复后重新读取的标签不一致（备份：{}）",
                backup_path.to_string_lossy()
            ),
        ));
    }
    if is_legacy {
        let _ = std::fs::remove_file(&backup_path);
    }
    let metadata =
        std::fs::metadata(file).map_err(|e| io_error("读取恢复后的文件信息", file, e))?;
    Ok(RestoreOutput {
        backup_path: backup_path.to_string_lossy().into_owned(),
        file_size: metadata.len(),
        file_mtime_ms: modified_ms(&metadata),
        current_tags: restored,
    })
}

fn all_fields_match(expected: &TrackTagOverrides, actual: &TrackTagOverrides) -> bool {
    mismatched_fields(expected, actual, true).is_empty()
}

fn ensure_original(file: &Path, original: &TrackTagOverrides) -> Result<()> {
    if let Ok(current) = read_file_tags(file) {
        if all_fields_match(original, &current) {
            return Ok(());
        }
    }
    write_tags_atomic(file, original, true)
}

pub(super) fn temp_path(parent: &Path, file: &Path) -> Result<PathBuf> {
    let stamp = std::time::SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|value| value.as_nanos())
        .unwrap_or(0);
    let name = file
        .file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| "track".to_owned());
    let truncated = truncate_utf8_bytes(&name, 120);
    Ok(parent.join(format!(
        ".{truncated}.lekis-tag-{}-{stamp}.tmp",
        std::process::id()
    )))
}

struct TempFileGuard<'a>(&'a Path);

impl TempFileGuard<'_> {
    fn disarm(self) {
        std::mem::forget(self);
    }
}

impl Drop for TempFileGuard<'_> {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(self.0);
    }
}

fn modified_ms(metadata: &std::fs::Metadata) -> i64 {
    metadata
        .modified()
        .ok()
        .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
        .map(|duration| duration.as_millis() as i64)
        .unwrap_or(0)
}

fn is_file_busy(error: &std::io::Error) -> bool {
    matches!(error.kind(), ErrorKind::PermissionDenied)
        || matches!(error.raw_os_error(), Some(32 | 33))
}

fn io_error(context: &str, path: &Path, error: std::io::Error) -> LekisError {
    let code = match error.kind() {
        ErrorKind::NotFound => ErrorCode::NotFound,
        ErrorKind::PermissionDenied => ErrorCode::PermissionDenied,
        _ if matches!(error.raw_os_error(), Some(32 | 33)) => ErrorCode::PermissionDenied,
        _ => ErrorCode::Io,
    };
    LekisError::new(
        code,
        format!("{context}失败（{}）：{error}", path.to_string_lossy()),
    )
}

#[cfg(test)]
pub(super) static FORCE_POST_WRITE_FAILURE: std::sync::Mutex<Option<PathBuf>> =
    std::sync::Mutex::new(None);

#[cfg(test)]
fn take_forced_failure(file: &Path) -> bool {
    let Ok(mut target) = FORCE_POST_WRITE_FAILURE.lock() else {
        return false;
    };
    if target.as_deref() == Some(file) {
        *target = None;
        true
    } else {
        false
    }
}
