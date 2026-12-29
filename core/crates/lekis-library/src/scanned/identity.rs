//! 强类型曲目目录身份解析（[`CatalogIdentity`]）与顺序无关的对称碰撞消歧。
//!
//! 规则：
//! 1. 有 MBID 时始终使用 [`CatalogIdentity::ExactMbid`]；
//! 2. 正常曲目使用 [`CatalogIdentity::CompleteMetadata`]，与既有 `TrackUid::from_metadata`
//!    哈希算法 100% 保持兼容（保证 HLC 跨设备同步不破坏）；
//! 3. 缺少标题或同专辑内出现元数据相同但曲号/碟号/文件名主干明确不同的曲目时，使用
//!    [`CatalogIdentity::ScopedFallback`] 对称消歧（同时重键已存在的碰撞曲目），
//!    从而保证任意扫描顺序（正序、逆序、单条分批、乱序）最终收敛到完全一致的 `TrackUid` 集合。

use super::migrator::UserDataMigrator;
use super::ScannedFile;
use crate::db::DbResultExt;
use crate::normalize::norm_key;
use lekis_types::filename_meta::{
    parse_path_dir_and_numbers, parse_path_dir_and_stem, parse_path_numbers,
};
use lekis_types::{Result, SourceId, TrackUid};
use rusqlite::{params, OptionalExtension, Transaction};

/// 结构化的碰撞消歧作用域。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DisambiguationScope {
    /// 同专辑内按 `(disc_no, track_no)` 槽位消歧（独立于扩展名与扫描顺序：
    /// `03.flac` 与 `03.mp3` 共享同一槽位，`03.flac` 与 `04.flac` 获得稳定独立的 UID）。
    AlbumSlot {
        /// 碟号（单碟或未指定时为 `None`）。
        disc_no: Option<u32>,
        /// 曲号。
        track_no: u32,
    },
    /// 兜底文件按 `(source_id, normalized_dir, lowercase_stem)` 消歧
    /// （同目录下 `01.flac` 与 `01.mp3` 合并，`01.mp3` 与 `02.mp3` 保持独立）。
    SourceDirStem {
        /// 音源 ID。
        source_id: SourceId,
        /// 归一化后的父目录路径（`/` 分隔）。
        dir: String,
        /// 小写无扩展名文件名主干。
        stem: String,
    },
}

/// 扫描入库时的强类型曲目目录身份。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CatalogIdentity {
    /// 权威 MusicBrainz Recording ID（`mb:<uuid>`）。
    ExactMbid(String),
    /// 完整元数据身份（与 `TrackUid::from_metadata` 100% 兼容）。
    CompleteMetadata {
        /// 艺人展示行。
        artist_line: String,
        /// 曲目标题。
        title: String,
        /// 专辑名（无专辑时为空串）。
        album: String,
        /// 时长（毫秒）。
        duration_ms: u64,
    },
    /// 保守作用域兜底身份（替代原先内联拼接 `\x1fsrc:...:path:...` 的字符串黑魔法）。
    ScopedFallback {
        /// 艺人展示行。
        artist_line: String,
        /// 曲目标题（可为空）。
        title: String,
        /// 专辑名（无专辑时为空串）。
        album: String,
        /// 时长（毫秒）。
        duration_ms: u64,
        /// 决定性消歧作用域。
        scope: DisambiguationScope,
    },
}

impl CatalogIdentity {
    /// 计算跨设备或同库稳定的 [`TrackUid`]。
    pub fn to_uid(&self) -> TrackUid {
        match self {
            Self::ExactMbid(mbid) => TrackUid::from_mbid(mbid),
            Self::CompleteMetadata {
                artist_line,
                title,
                album,
                duration_ms,
            } => TrackUid::from_metadata(artist_line, title, album, *duration_ms),
            Self::ScopedFallback {
                artist_line,
                title,
                album,
                duration_ms,
                scope,
            } => {
                let scoped_title = match scope {
                    DisambiguationScope::AlbumSlot { disc_no, track_no } => {
                        format!("{title}\x1fslot:{}:{track_no}", canonical_disc(*disc_no))
                    }
                    DisambiguationScope::SourceDirStem {
                        source_id,
                        dir,
                        stem,
                    } => format!("{title}\x1fsrc:{}:dir:{dir}:stem:{stem}", source_id.0),
                };
                TrackUid::from_metadata(artist_line, &scoped_title, album, *duration_ms)
            }
        }
    }
}

/// 同一元数据家族中已存在的候选曲目信息。
struct FamilyTrack {
    id: i64,
    uid: String,
    track_no: Option<u32>,
    disc_no: Option<u32>,
    duration_ms: i64,
    files: Vec<LinkedFileMeta>,
}

struct LinkedFileMeta {
    source_id: i64,
    path: String,
    size: i64,
    content_sig: Option<String>,
}

/// 身份解析输出：确定的 [`CatalogIdentity`] / [`TrackUid`]，以及（若命中）已存在的 `track.id`。
pub(super) struct ResolvedIdentity {
    pub(super) identity: CatalogIdentity,
    pub(super) uid: TrackUid,
    pub(super) existing_track_id: Option<i64>,
}

/// 为当前待入库文件解析强类型 [`CatalogIdentity`]，并在必要时对同家族已有碰撞曲目执行
/// 对称重键，保证最终 `TrackUid` 集合对扫描顺序与分批边界完全不敏感。
pub(super) fn resolve_catalog_identity(
    tx: &Transaction<'_>,
    f: &ScannedFile,
    file_id: i64,
    artist_line: &str,
    album_id: Option<i64>,
) -> Result<ResolvedIdentity> {
    let t = &f.tags;
    let album_str = t.album.as_deref().unwrap_or("");

    // 1. 有非空 MBID：权威身份，不做元数据碰撞消歧。
    if let Some(mbid) = t
        .mbid_recording
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        let identity = CatalogIdentity::ExactMbid(mbid.to_string());
        let uid = identity.to_uid();
        let existing_track_id = find_track_id_by_uid(tx, &uid)?;
        return Ok(ResolvedIdentity {
            identity,
            uid,
            existing_track_id,
        });
    }

    // 2. 空标题文件：始终采用顺序无关的 SourceDirStem 兜底身份。
    if t.title.trim().is_empty() {
        let (dir, stem) = parse_path_dir_and_stem(&f.path);
        let identity = CatalogIdentity::ScopedFallback {
            artist_line: artist_line.to_string(),
            title: String::new(),
            album: album_str.to_string(),
            duration_ms: t.duration_ms,
            scope: DisambiguationScope::SourceDirStem {
                source_id: f.source_id,
                dir,
                stem,
            },
        };
        let uid = identity.to_uid();
        let existing_track_id = find_track_id_by_uid(tx, &uid)?;
        return Ok(ResolvedIdentity {
            identity,
            uid,
            existing_track_id,
        });
    }

    let base_identity = CatalogIdentity::CompleteMetadata {
        artist_line: artist_line.to_string(),
        title: t.title.clone(),
        album: album_str.to_string(),
        duration_ms: t.duration_ms,
    };
    let base_uid = base_identity.to_uid();

    // 查出同元数据家族（无 MBID、同专辑/无专辑、同规范化标题与艺人、同 2s 时长桶）中
    // 关联了其他文件的已有曲目。
    let family = load_metadata_family(tx, file_id, album_id, &t.title, artist_line, t.duration_ms)?;
    if family.is_empty() {
        let existing_track_id = find_track_id_by_uid(tx, &base_uid)?;
        return Ok(ResolvedIdentity {
            identity: base_identity,
            uid: base_uid,
            existing_track_id,
        });
    }

    // 物理内容签名一致意味着当前文件与家族中某条文件是同一份物理录音（移动/重命名/路径交换或副本），
    // 直接复用命中成员自身的 TrackUid 与 track_id，防止被其他源占据 base_uid 的无关曲目劫持。
    if let Some(cur_sig) = f.content_sig() {
        for member in &family {
            if member.files.iter().any(|lf| {
                lf.source_id == f.source_id.0
                    && lf.size == f.size as i64
                    && lf.content_sig.as_deref() == Some(cur_sig)
            }) {
                return Ok(ResolvedIdentity {
                    identity: base_identity,
                    uid: TrackUid(member.uid.clone()),
                    existing_track_id: Some(member.id),
                });
            }
        }
    }

    let path_numbers_are_stable = path_numbers_stable_for_file(tx, file_id, &t.title)?;
    let has_album = album_id.is_some() && !album_str.trim().is_empty();

    // 3. 检查是否需要按 AlbumSlot 对称消歧。
    // - 有专辑时允许同一专辑跨子目录（如 CD1 / CD2）按规范化 (disc_no, track_no) 消歧；
    // - 无专辑时仍允许同一 (source_id, dir) 内按规范化 (disc_no, track_no) 消歧（如根目录无标签文件）。
    let same_dir_only = !has_album;
    let cur_slot = effective_album_slot(t.disc_no, t.track_no, &f.path, path_numbers_are_stable);
    if let Some(cur_slot) = cur_slot {
        let distinct_other = family.iter().any(|m| {
            member_album_slot(
                m,
                f.source_id.0,
                &f.path,
                path_numbers_are_stable,
                same_dir_only,
            )
            .is_some_and(|other_slot| slots_differ(cur_slot, other_slot))
        });
        if distinct_other {
            // 对称重键：把同家族中仍占着未消歧 base_uid 的曲目也升级到各自的规范化 AlbumSlot，
            // 确保无论谁先被扫描，所有曲目最终落到完全相同的 TrackUid 集合。
            rekey_base_family_members_by_slot(
                tx,
                &family,
                &base_uid,
                artist_line,
                &t.title,
                album_str,
                f.source_id.0,
                &f.path,
                path_numbers_are_stable,
                same_dir_only,
            )?;
            let identity = CatalogIdentity::ScopedFallback {
                artist_line: artist_line.to_string(),
                title: t.title.clone(),
                album: album_str.to_string(),
                duration_ms: t.duration_ms,
                scope: DisambiguationScope::AlbumSlot {
                    disc_no: Some(canonical_disc(cur_slot.0)),
                    track_no: cur_slot.1,
                },
            };
            let uid = identity.to_uid();
            let existing_track_id = find_track_id_by_uid(tx, &uid)?;
            return Ok(ResolvedIdentity {
                identity,
                uid,
                existing_track_id,
            });
        }
    }

    // 4. 任一方时长为 0 且同源同目录下文件名主干不同（兜底文件）：按 SourceDirStem 对称消歧。
    let (cur_dir, cur_stem) = parse_path_dir_and_stem(&f.path);
    let zero_dur_distinct = family.iter().any(|m| {
        (t.duration_ms == 0 || m.duration_ms <= 0)
            && m.files.iter().any(|lf| {
                if lf.source_id != f.source_id.0 || lf.path.is_empty() {
                    return false;
                }
                let (other_dir, other_stem) = parse_path_dir_and_stem(&lf.path);
                other_dir == cur_dir && other_stem != cur_stem
            })
    });
    if zero_dur_distinct {
        rekey_base_family_members_by_stem(
            tx,
            &family,
            &base_uid,
            artist_line,
            &t.title,
            album_str,
            f.source_id,
            &cur_dir,
        )?;
        let identity = CatalogIdentity::ScopedFallback {
            artist_line: artist_line.to_string(),
            title: t.title.clone(),
            album: album_str.to_string(),
            duration_ms: t.duration_ms,
            scope: DisambiguationScope::SourceDirStem {
                source_id: f.source_id,
                dir: cur_dir,
                stem: cur_stem,
            },
        };
        let uid = identity.to_uid();
        let existing_track_id = find_track_id_by_uid(tx, &uid)?;
        return Ok(ResolvedIdentity {
            identity,
            uid,
            existing_track_id,
        });
    }

    // 无冲突：保持标准 CompleteMetadata 身份（完全兼容 HLC 跨设备同步）。
    let existing_track_id = find_track_id_by_uid(tx, &base_uid)?;
    Ok(ResolvedIdentity {
        identity: base_identity,
        uid: base_uid,
        existing_track_id,
    })
}

fn find_track_id_by_uid(tx: &Transaction<'_>, uid: &TrackUid) -> Result<Option<i64>> {
    tx.query_row("SELECT id FROM track WHERE uid = ?1", params![uid.0], |r| {
        r.get(0)
    })
    .optional()
    .db()
}

fn duration_bucket(duration_ms: u64) -> u64 {
    (duration_ms + 1000) / 2000
}

struct CandidateRow {
    id: i64,
    uid: String,
    title: String,
    artist_line: String,
    track_no: Option<u32>,
    disc_no: Option<u32>,
    duration_ms: i64,
}

fn map_candidate_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<CandidateRow> {
    Ok(CandidateRow {
        id: r.get(0)?,
        uid: r.get(1)?,
        title: r.get(2)?,
        artist_line: r.get(3)?,
        track_no: r.get(4)?,
        disc_no: r.get(5)?,
        duration_ms: r.get(6)?,
    })
}

fn load_metadata_family(
    tx: &Transaction<'_>,
    current_file_id: i64,
    album_id: Option<i64>,
    title: &str,
    artist_line: &str,
    duration_ms: u64,
) -> Result<Vec<FamilyTrack>> {
    let want_title = norm_key(title);
    let want_artist = norm_key(artist_line);
    let want_bucket = duration_bucket(duration_ms);

    let candidates: Vec<CandidateRow> = if let Some(aid) = album_id {
        let mut stmt = tx
            .prepare_cached(
                "SELECT id, uid, title, artist_line, track_no, disc_no, duration_ms
                   FROM track
                  WHERE album_id = ?1
                    AND (mbid_recording IS NULL OR TRIM(mbid_recording) = '')",
            )
            .db()?;
        let rows = stmt.query_map(params![aid], map_candidate_row).db()?;
        rows.collect::<rusqlite::Result<Vec<_>>>().db()?
    } else {
        let mut stmt = tx
            .prepare_cached(
                "SELECT id, uid, title, artist_line, track_no, disc_no, duration_ms
                   FROM track
                  WHERE album_id IS NULL
                    AND (mbid_recording IS NULL OR TRIM(mbid_recording) = '')
                    AND lekis_norm(title) = ?1
                    AND lekis_norm(artist_line) = ?2",
            )
            .db()?;
        let rows = stmt
            .query_map(params![want_title, want_artist], map_candidate_row)
            .db()?;
        rows.collect::<rusqlite::Result<Vec<_>>>().db()?
    };

    let mut out = Vec::new();
    let mut file_stmt = tx
        .prepare_cached(
            "SELECT tf.source_id, COALESCE(f.path, ''), COALESCE(f.size, 0), f.content_sig
               FROM track_file tf
               LEFT JOIN file f ON f.id = tf.file_id
              WHERE tf.track_id = ?1
                AND (tf.file_id IS NULL OR tf.file_id != ?2)",
        )
        .db()?;

    for row in candidates {
        if norm_key(&row.title) != want_title || norm_key(&row.artist_line) != want_artist {
            continue;
        }
        let t_dur_u64 = row.duration_ms.max(0) as u64;
        if duration_bucket(t_dur_u64) != want_bucket {
            continue;
        }
        let files: Vec<LinkedFileMeta> = file_stmt
            .query_map(params![row.id, current_file_id], |r| {
                Ok(LinkedFileMeta {
                    source_id: r.get(0)?,
                    path: r.get(1)?,
                    size: r.get(2)?,
                    content_sig: r.get(3)?,
                })
            })
            .db()?
            .collect::<rusqlite::Result<Vec<_>>>()
            .db()?;
        if files.is_empty() {
            continue;
        }
        out.push(FamilyTrack {
            id: row.id,
            uid: row.uid,
            track_no: row.track_no,
            disc_no: row.disc_no,
            duration_ms: row.duration_ms,
            files,
        });
    }
    Ok(out)
}

/// 路径交换守卫：新文件没有旧标题、或者旧标题与当前标题一致时，文件名曲号才是稳定信息；
/// 若文件原绑定的是另一首不同标题的曲目（例如 `000.flac` 与 `501.flac` 互换），
/// 文件名曲号只是扫描顺序中的临时信息，不能据此分裂曲目。
fn path_numbers_stable_for_file(
    tx: &Transaction<'_>,
    current_file_id: i64,
    current_title: &str,
) -> Result<bool> {
    let mut stmt = tx
        .prepare_cached(
            "SELECT t.title
               FROM track_file tf
               JOIN track t ON t.id = tf.track_id
              WHERE tf.file_id = ?1",
        )
        .db()?;
    let old_titles: Vec<String> = stmt
        .query_map(params![current_file_id], |r| r.get::<_, String>(0))
        .db()?
        .collect::<rusqlite::Result<Vec<_>>>()
        .db()?;
    Ok(old_titles.is_empty()
        || old_titles
            .iter()
            .any(|old| norm_key(old) == norm_key(current_title)))
}

fn canonical_disc(disc_no: Option<u32>) -> u32 {
    disc_no.filter(|&d| d > 0).unwrap_or(1)
}

fn canonical_slot(slot: (Option<u32>, u32)) -> (u32, u32) {
    (canonical_disc(slot.0), slot.1)
}

fn effective_album_slot(
    tag_disc: Option<u32>,
    tag_track: Option<u32>,
    path: &str,
    allow_path_numbers: bool,
) -> Option<(Option<u32>, u32)> {
    if let Some(track) = tag_track {
        let disc = tag_disc.filter(|&d| d > 0).or_else(|| {
            if allow_path_numbers {
                parse_path_numbers(path).and_then(|(d, _)| d.filter(|&n| n > 0))
            } else {
                None
            }
        });
        return Some((disc, track));
    }
    if allow_path_numbers {
        return parse_path_numbers(path);
    }
    None
}

fn member_album_slot(
    member: &FamilyTrack,
    cur_source_id: i64,
    cur_path: &str,
    allow_path_numbers: bool,
    same_dir_only: bool,
) -> Option<(Option<u32>, u32)> {
    let (cur_dir, _) = parse_path_dir_and_numbers(cur_path);
    if same_dir_only {
        let shares_dir = member.files.iter().any(|lf| {
            if lf.source_id != cur_source_id || lf.path.is_empty() {
                return false;
            }
            let (other_dir, _) = parse_path_dir_and_numbers(&lf.path);
            other_dir == cur_dir
        });
        if !shares_dir {
            return None;
        }
    }
    if let Some(track) = member.track_no {
        let disc = member.disc_no.filter(|&d| d > 0).or_else(|| {
            if !allow_path_numbers {
                return None;
            }
            member.files.iter().find_map(|lf| {
                if (same_dir_only && lf.source_id != cur_source_id) || lf.path.is_empty() {
                    return None;
                }
                let (other_dir, numbers) = parse_path_dir_and_numbers(&lf.path);
                if same_dir_only && other_dir != cur_dir {
                    return None;
                }
                numbers.and_then(|(d, _)| d.filter(|&n| n > 0))
            })
        });
        return Some((disc, track));
    }
    if !allow_path_numbers {
        return None;
    }
    for lf in &member.files {
        if (same_dir_only && lf.source_id != cur_source_id) || lf.path.is_empty() {
            continue;
        }
        let (other_dir, numbers) = parse_path_dir_and_numbers(&lf.path);
        if (!same_dir_only || other_dir == cur_dir) && numbers.is_some() {
            return numbers;
        }
    }
    None
}

fn slots_differ(a: (Option<u32>, u32), b: (Option<u32>, u32)) -> bool {
    canonical_slot(a) != canonical_slot(b)
}

#[allow(clippy::too_many_arguments)]
fn rekey_base_family_members_by_slot(
    tx: &Transaction<'_>,
    family: &[FamilyTrack],
    base_uid: &TrackUid,
    artist_line: &str,
    title: &str,
    album_str: &str,
    cur_source_id: i64,
    cur_path: &str,
    allow_path_numbers: bool,
    same_dir_only: bool,
) -> Result<()> {
    for member in family {
        if member.uid != base_uid.0 {
            continue;
        }
        let Some((disc_no, track_no)) = member_album_slot(
            member,
            cur_source_id,
            cur_path,
            allow_path_numbers,
            same_dir_only,
        ) else {
            continue;
        };
        let scoped = CatalogIdentity::ScopedFallback {
            artist_line: artist_line.to_string(),
            title: title.to_string(),
            album: album_str.to_string(),
            duration_ms: member.duration_ms.max(0) as u64,
            scope: DisambiguationScope::AlbumSlot {
                disc_no: Some(canonical_disc(disc_no)),
                track_no,
            },
        };
        UserDataMigrator::rekey_track_uid(tx, member.id, &scoped.to_uid())?;
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn rekey_base_family_members_by_stem(
    tx: &Transaction<'_>,
    family: &[FamilyTrack],
    base_uid: &TrackUid,
    artist_line: &str,
    title: &str,
    album_str: &str,
    source_id: SourceId,
    cur_dir: &str,
) -> Result<()> {
    for member in family {
        if member.uid != base_uid.0 {
            continue;
        }
        let Some(other_stem) = member.files.iter().find_map(|lf| {
            if lf.source_id != source_id.0 || lf.path.is_empty() {
                return None;
            }
            let (other_dir, stem) = parse_path_dir_and_stem(&lf.path);
            (other_dir == cur_dir).then_some(stem)
        }) else {
            continue;
        };
        let scoped = CatalogIdentity::ScopedFallback {
            artist_line: artist_line.to_string(),
            title: title.to_string(),
            album: album_str.to_string(),
            duration_ms: member.duration_ms.max(0) as u64,
            scope: DisambiguationScope::SourceDirStem {
                source_id,
                dir: cur_dir.to_string(),
                stem: other_stem,
            },
        };
        UserDataMigrator::rekey_track_uid(tx, member.id, &scoped.to_uid())?;
    }
    Ok(())
}
