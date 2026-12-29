//! 扫描结果入库。
//!
//! 扫描器把一批 [`ScannedFile`] 交给 [`Library::upsert_scanned`]，这里负责：
//! 写 `file` 表 → 按规范化名称合并艺人和专辑 → 生成或复用曲目 → 关联 `track_file` → 更新搜索索引。

use crate::db::DbResultExt;
use crate::normalize::{norm_key, sort_key};
use crate::Library;
use lekis_types::{now_ms, AudioProps, ReplayGain, Result, SourceId, TrackUid};
use rusqlite::{params, OptionalExtension, Transaction};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};

/// 音质打分（SRC-13）。同一个曲目有多个文件时，`lekis-core` 按这个分数选源。
///
/// 分数只有相对意义：无损 > 有损，位深 / 采样率 / 码率越高越好。范围 0..=1000。
pub fn quality_score(audio: Option<&AudioProps>) -> i64 {
    let Some(a) = audio else {
        // 没有音频属性（例如服务器源只给了标题）：比任何已知的有损文件都低。
        return 10;
    };
    let mut score: i64 = if a.codec.is_lossless() { 600 } else { 200 };
    score += match a.bit_depth {
        Some(b) if b >= 32 => 120,
        Some(b) if b >= 24 => 100,
        Some(b) if b >= 16 => 60,
        Some(_) => 20,
        None => 0,
    };
    score += match a.sample_rate {
        sr if sr >= 192_000 => 180,
        sr if sr >= 96_000 => 140,
        sr if sr >= 88_200 => 120,
        sr if sr >= 48_000 => 80,
        sr if sr > 0 => 40,
        _ => 0,
    };
    if !a.codec.is_lossless() {
        // 有损格式的码率最多再补 200 分（1600kbps 封顶）。
        score += (i64::from(a.bitrate_kbps.unwrap_or(0)) / 8).min(200);
    }
    score.min(1000)
}

/// 从文件标签里读出来的信息（扫描器填充）。
///
/// 可以序列化，这样能原样写进 NAS 共享索引（`lekis-scanner::shared_index` 的
/// `ShardEntry::tags_blob` 就是它的 CBOR 编码）。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ScannedTags {
    /// 标题（没有标签时由扫描器用文件名代替）。
    pub title: String,
    /// 曲目艺人（多值标签已经拆分好）。
    pub artists: Vec<String>,
    /// 专辑。
    pub album: Option<String>,
    /// 专辑艺人。
    pub album_artists: Vec<String>,
    /// 曲目号。
    pub track_no: Option<u32>,
    /// 碟片号。
    pub disc_no: Option<u32>,
    /// 年份。
    pub year: Option<i32>,
    /// 流派。
    pub genres: Vec<String>,
    /// 作曲家（LIB-02 / 古典与原声）。
    #[serde(default)]
    pub composer: Option<String>,
    /// 作品名（古典音乐 Work / ContentGroup）。
    #[serde(default)]
    pub work: Option<String>,
    /// 乐章名（古典音乐 Movement）。
    #[serde(default)]
    pub movement: Option<String>,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// MusicBrainz 录音 ID。
    pub mbid_recording: Option<String>,
    /// 音频属性。
    pub audio: Option<AudioProps>,
    /// ReplayGain。
    pub replaygain: ReplayGain,
}

/// 扫描到的一个文件。
#[derive(Debug, Clone)]
pub struct ScannedFile {
    /// 音源。
    pub source_id: SourceId,
    /// 相对路径（`VfsPath` 的字符串形式）。
    pub path: String,
    /// 大小。
    pub size: u64,
    /// 修改时间。
    pub mtime_ms: i64,
    /// 标签。
    pub tags: ScannedTags,
}

/// 入库统计。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct UpsertStats {
    /// 新增文件。
    pub added: u64,
    /// 更新文件。
    pub updated: u64,
}

/// 扫描后侧车歌词 / `.lekis-meta.json` 回填目标。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidecarHydrateTarget {
    /// 曲目 ID。
    pub track_id: lekis_types::TrackId,
    /// 相对音源根目录的文件路径。
    pub path: String,
    /// 是否已有生效歌词。
    pub has_active_lyrics: bool,
    /// 当前生效歌词的偏移（毫秒）。
    pub lyrics_offset_ms: i32,
    /// 是否已有补全覆盖层。
    pub has_overlay: bool,
    /// 是否已有手工标签覆盖层。
    pub has_tag_overrides: bool,
}

/// 一张 CUE 分轨表拆出来的单首分轨。
#[derive(Debug, Clone)]
pub struct CueTrackSlice {
    /// 分轨起始毫秒（`INDEX 01`）。
    pub start_ms: u64,
    /// 分轨结束毫秒（最后一首为 `None`，播放到整轨文件末尾）。
    pub end_ms: Option<u64>,
    /// 该分轨的元数据标签（已带分轨时长和整轨音频属性）。
    pub tags: ScannedTags,
}

impl Library {
    /// 批量写入扫描结果（一个事务），并在本批发生文件换绑时立即清扫孤儿曲目。
    pub async fn upsert_scanned(&self, batch: Vec<ScannedFile>) -> Result<UpsertStats> {
        self.upsert_scanned_batch(batch, true).await
    }

    /// 批量写入扫描结果（一个事务）；当 `sweep == false` 时延迟孤儿清扫，
    /// 由扫描器在全部批次写入完成后统一调用 [`Self::sweep_orphan_records`]，
    /// 避免跨批次路径交换（如 `000.flac` ↔ `501.flac`）在第一批结束时误删尚待第二批重连的曲目。
    pub async fn upsert_scanned_batch(
        &self,
        batch: Vec<ScannedFile>,
        sweep: bool,
    ) -> Result<UpsertStats> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let mut stats = UpsertStats::default();
            let mut relinked = false;
            let mut newly_created_tracks: HashSet<i64> = HashSet::new();
            let mut relink_candidates: Vec<RelinkCandidate> = Vec::new();
            for file in &batch {
                let outcome = upsert_one(&tx, file, &mut newly_created_tracks)?;
                relinked |= outcome.relinked;
                relink_candidates.extend(outcome.relink_candidates);
                if outcome.is_new {
                    stats.added += 1;
                } else {
                    stats.updated += 1;
                }
            }
            // 将用户数据迁移延迟到整批路径全部更新完毕后再判定，避免路径交换（顺序/反向/跨批）
            // 时把暂时失联曲目的收藏、评分和歌单引用误迁给另一首曲目。
            if !relink_candidates.is_empty() {
                apply_deferred_relink_carry_over(&tx, &relink_candidates)?;
            }
            // 有文件换了曲目（标签改了、或者之前只用文件名兜底），原来的曲目可能成了孤儿。
            if sweep && relinked {
                sweep_orphans(&tx)?;
            }
            tx.commit().db()?;
            Ok(stats)
        })
        .await
    }

    /// 统一清扫没有任何 `track_file` 关联的孤儿曲目、空专辑、空艺人及其 FTS5 索引行。
    pub async fn sweep_orphan_records(&self) -> Result<()> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            sweep_orphans(&tx)?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 将一个整轨音频文件按 `.cue` 拆成多首曲目写入（原子事务）。
    ///
    /// - 同一个底层 `file` 行会被所有分轨共享；
    /// - 之前挂在这个 `file_id` 下的旧整轨行或旧分轨行会被清理，孤儿曲目自动清扫；
    /// - 每条 `track_file` 写入 `start_ms` / `end_ms` / `cue_path`，播放时由 `BoundedDecoder` 精准裁剪。
    #[allow(clippy::too_many_arguments)]
    pub async fn upsert_cue_file(
        &self,
        source_id: SourceId,
        audio_path: String,
        size: u64,
        mtime_ms: i64,
        audio: Option<AudioProps>,
        cue_path: String,
        slices: Vec<CueTrackSlice>,
    ) -> Result<UpsertStats> {
        if slices.is_empty() {
            return Ok(UpsertStats::default());
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let audio_json = audio
                .as_ref()
                .map(serde_json::to_string)
                .transpose()
                .map_err(json_err)?;

            let existing: Option<i64> = tx
                .query_row(
                    "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
                    params![source_id.0, audio_path],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            let is_new = existing.is_none();

            let file_id: i64 = tx
                .query_row(
                    "INSERT INTO file (source_id, path, size, mtime_ms, scan_state, audio_json, last_seen_at)
                     VALUES (?1, ?2, ?3, ?4, 'tagged', ?5, ?6)
                     ON CONFLICT (source_id, path) DO UPDATE SET
                       size = excluded.size, mtime_ms = excluded.mtime_ms, scan_state = 'tagged',
                       scan_error = NULL, audio_json = excluded.audio_json, last_seen_at = excluded.last_seen_at
                     RETURNING id",
                    params![source_id.0, audio_path, size as i64, mtime_ms, audio_json, now],
                    |r| r.get(0),
                )
                .db()?;

            // 记录当前文件上原有 CUE 分轨（按 start_ms / track_no），以便在 .cue 元数据变更导致新 UID 时迁移用户数据。
            let old_slices: Vec<(i64, Option<i64>, Option<u32>)> = {
                let mut stmt = tx
                    .prepare_cached(
                        "SELECT tf.track_id, tf.start_ms, t.track_no
                         FROM track_file tf
                         JOIN track t ON t.id = tf.track_id
                         WHERE tf.file_id = ?1",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![file_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
                    .db()?;
                rows.collect::<std::result::Result<Vec<_>, _>>().db()?
            };

            // 先清掉该底层文件先前的关联（无论是旧的未拆分整轨还是旧版 CUE 分轨）。
            tx.execute(
                "DELETE FROM track_file WHERE file_id = ?1",
                params![file_id],
            )
            .db()?;

            let mut stats = UpsertStats::default();
            let mut matched_old_ids: HashSet<i64> = HashSet::new();
            let mut carry_over_pairs: Vec<(i64, i64)> = Vec::new();

            for slice in &slices {
                let t = &slice.tags;
                let artist_line = t.artists.join(" / ");
                let album_artist_line = if t.album_artists.is_empty() {
                    artist_line.clone()
                } else {
                    t.album_artists.join(" / ")
                };
                let album_id = match &t.album {
                    Some(title) if !title.trim().is_empty() => {
                        Some(upsert_album(&tx, title, &album_artist_line, t.year, now)?)
                    }
                    _ => None,
                };
                let uid = match &t.mbid_recording {
                    Some(mbid) => TrackUid::from_mbid(mbid),
                    None => TrackUid::from_metadata(
                        &artist_line,
                        &t.title,
                        t.album.as_deref().unwrap_or(""),
                        t.duration_ms,
                    ),
                };
                let replaygain_json = serde_json::to_string(&t.replaygain).map_err(json_err)?;
                let quality_badge = t
                    .audio
                    .as_ref()
                    .or(audio.as_ref())
                    .map(AudioProps::quality_badge);

                let track_id: i64 = tx
                    .query_row(
                        "INSERT INTO track (uid, title, title_sort_key, artist_line, album_id, track_no, disc_no,
                                            year, duration_ms, mbid_recording, replaygain_json, quality_badge,
                                            composer, work, movement, created_at, updated_at)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?16)
                         ON CONFLICT (uid) DO UPDATE SET
                           title = excluded.title, title_sort_key = excluded.title_sort_key,
                           artist_line = excluded.artist_line, album_id = excluded.album_id,
                           track_no = excluded.track_no, disc_no = excluded.disc_no, year = excluded.year,
                           duration_ms = excluded.duration_ms, replaygain_json = excluded.replaygain_json,
                           quality_badge = excluded.quality_badge,
                           composer = COALESCE(excluded.composer, track.composer),
                           work = COALESCE(excluded.work, track.work),
                           movement = COALESCE(excluded.movement, track.movement),
                           updated_at = excluded.updated_at
                         RETURNING id",
                        params![
                            uid.0,
                            t.title,
                            sort_key(&t.title),
                            artist_line,
                            album_id,
                            t.track_no,
                            t.disc_no,
                            t.year,
                            t.duration_ms as i64,
                            t.mbid_recording,
                            replaygain_json,
                            quality_badge,
                            t.composer,
                            t.work,
                            t.movement,
                            now
                        ],
                        |r| r.get(0),
                    )
                    .db()?;

                let matched_old = old_slices
                    .iter()
                    .find(|(oid, start_ms, _)| {
                        !matched_old_ids.contains(oid) && *start_ms == Some(slice.start_ms as i64)
                    })
                    .or_else(|| {
                        t.track_no.and_then(|tno| {
                            old_slices.iter().find(|(oid, _, old_tno)| {
                                !matched_old_ids.contains(oid) && *old_tno == Some(tno)
                            })
                        })
                    })
                    .map(|(oid, _, _)| *oid);
                if let Some(old_id) = matched_old {
                    matched_old_ids.insert(old_id);
                    if old_id != track_id {
                        carry_over_pairs.push((old_id, track_id));
                    }
                }

                let score = quality_score(t.audio.as_ref().or(audio.as_ref()));
                tx.execute(
                    "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score, start_ms, end_ms, cue_path)
                     VALUES (?1, ?2, ?3, '', ?4, ?5, ?6, ?7)
                     ON CONFLICT (track_id, source_id, file_id, external_id)
                     DO UPDATE SET quality_score = excluded.quality_score,
                                   start_ms = excluded.start_ms,
                                   end_ms = excluded.end_ms,
                                   cue_path = excluded.cue_path",
                    params![
                        track_id,
                        file_id,
                        source_id.0,
                        score,
                        slice.start_ms as i64,
                        slice.end_ms.map(|v| v as i64),
                        cue_path,
                    ],
                )
                .db()?;

                tx.execute(
                    "DELETE FROM track_artist WHERE track_id = ?1",
                    params![track_id],
                )
                .db()?;
                for (pos, name) in t.artists.iter().enumerate() {
                    let artist_id = upsert_artist(&tx, name)?;
                    tx.execute(
                        "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
                         VALUES (?1, ?2, 'main', ?3)",
                        params![track_id, artist_id, pos as i64],
                    )
                    .db()?;
                    crate::browse::ensure_artist_index(&tx, artist_id)?;
                }
                if let Some(aid) = album_id {
                    let aa_list = if t.album_artists.is_empty() {
                        &t.artists
                    } else {
                        &t.album_artists
                    };
                    for (pos, name) in aa_list.iter().enumerate() {
                        let artist_id = upsert_artist(&tx, name)?;
                        tx.execute(
                            "INSERT OR IGNORE INTO album_artist (album_id, artist_id, position)
                             VALUES (?1, ?2, ?3)",
                            params![aid, artist_id, pos as i64],
                        )
                        .db()?;
                        crate::browse::ensure_artist_index(&tx, artist_id)?;
                    }
                }
                crate::browse::ensure_album_index(&tx, album_id)?;
                tx.execute(
                    "DELETE FROM track_genre WHERE track_id = ?1",
                    params![track_id],
                )
                .db()?;
                for name in &t.genres {
                    let name = name.trim();
                    if name.is_empty() {
                        continue;
                    }
                    let genre_id: i64 = tx
                        .query_row(
                            "INSERT INTO genre (name) VALUES (?1)
                             ON CONFLICT (name) DO UPDATE SET name = genre.name
                             RETURNING id",
                            params![name],
                            |r| r.get(0),
                        )
                        .db()?;
                    tx.execute(
                        "INSERT OR IGNORE INTO track_genre (track_id, genre_id) VALUES (?1, ?2)",
                        params![track_id, genre_id],
                    )
                    .db()?;
                }
                crate::browse::refresh_track_index(&tx, track_id)?;
                if is_new {
                    stats.added += 1;
                } else {
                    stats.updated += 1;
                }
            }

            // 在清扫孤儿前把编辑 .cue 变更 UID 的分轨用户数据（收藏、评分、歌单、歌词、封面、覆盖层）迁到新曲目。
            for (old_id, new_id) in carry_over_pairs {
                let still_linked: i64 = tx
                    .query_row(
                        "SELECT EXISTS(SELECT 1 FROM track_file WHERE track_id = ?1)",
                        params![old_id],
                        |r| r.get(0),
                    )
                    .db()?;
                if still_linked == 0 {
                    carry_over_user_data(&tx, old_id, new_id)?;
                    crate::browse::refresh_track_index(&tx, new_id)?;
                }
            }

            sweep_orphans(&tx)?;
            tx.commit().db()?;
            Ok(stats)
        })
        .await
    }

    /// 增量扫描复用：若 `.cue` 的 `(size, mtime_ms)` 与上次记录一致，且关联的所有整轨音频文件
    /// `(size, mtime_ms)` 也未变更，则仅刷新 `file.last_seen_at` 并返回已被覆盖的音频路径列表，
    /// 避免在未变更时重复读取 `.cue` 与整轨音频标签。
    pub async fn touch_cue_sheet_if_unchanged(
        &self,
        source_id: SourceId,
        cue_path: String,
        cue_size: u64,
        cue_mtime_ms: i64,
        dir_audio: Vec<(String, u64, i64)>,
    ) -> Result<Option<Vec<String>>> {
        let fp_key = format!("cue.fp.{}.{cue_path}", source_id.0);
        let expected_fp = format!("{cue_size}:{cue_mtime_ms}");
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let stored_fp: Option<String> = tx
                .query_row(
                    "SELECT value FROM kv WHERE key = ?1",
                    params![fp_key],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if stored_fp.as_deref() != Some(expected_fp.as_str()) {
                return Ok(None);
            }
            let linked: Vec<(i64, String, u64, i64)> = {
                let mut stmt = tx
                    .prepare_cached(
                        "SELECT DISTINCT f.id, f.path, f.size, f.mtime_ms
                         FROM track_file tf
                         JOIN file f ON f.id = tf.file_id
                         WHERE tf.source_id = ?1 AND tf.cue_path = ?2",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0, cue_path], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, i64>(2)?.max(0) as u64,
                            r.get::<_, i64>(3)?,
                        ))
                    })
                    .db()?;
                rows.collect::<std::result::Result<Vec<_>, _>>().db()?
            };
            if linked.is_empty() {
                return Ok(None);
            }
            let audio_map: HashMap<&str, (u64, i64)> = dir_audio
                .iter()
                .map(|(p, sz, mt)| (p.as_str(), (*sz, *mt)))
                .collect();
            for (_, path, size, mtime_ms) in &linked {
                if audio_map.get(path.as_str()) != Some(&(*size, *mtime_ms)) {
                    return Ok(None);
                }
            }
            let now = now_ms();
            let mut covered = Vec::with_capacity(linked.len());
            {
                let mut update = tx
                    .prepare_cached("UPDATE file SET last_seen_at = ?2 WHERE id = ?1")
                    .db()?;
                for (file_id, path, _, _) in linked {
                    update.execute(params![file_id, now]).db()?;
                    covered.push(path);
                }
            }
            tx.commit().db()?;
            Ok(Some(covered))
        })
        .await
    }

    /// 记录成功解析入库的 `.cue` 文件 `(size, mtime_ms)` 指纹供后续增量扫描复用。
    pub async fn record_cue_fingerprint(
        &self,
        source_id: SourceId,
        cue_path: String,
        cue_size: u64,
        cue_mtime_ms: i64,
    ) -> Result<()> {
        let fp_key = format!("cue.fp.{}.{cue_path}", source_id.0);
        let fp_val = format!("{cue_size}:{cue_mtime_ms}");
        self.set_setting(&fp_key, &fp_val).await
    }

    /// 刷新已匹配 `(source_id, path, size, mtime_ms)` 的 `last_seen_at`，返回本地库里
    /// 缺失或版本不一致的路径列表（供扫描器按需从共享索引导入或重新读标签）。
    pub async fn touch_files_missing(
        &self,
        source_id: SourceId,
        files: Vec<(String, u64, i64)>,
    ) -> Result<Vec<String>> {
        if files.is_empty() {
            return Ok(Vec::new());
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut missing = Vec::new();
            {
                let mut stmt = tx
                    .prepare_cached(
                        "UPDATE file SET last_seen_at = ?5
                         WHERE source_id = ?1 AND path = ?2 AND size = ?3 AND mtime_ms = ?4",
                    )
                    .db()?;
                for (path, size, mtime_ms) in files {
                    let updated = stmt
                        .execute(params![source_id.0, &path, size as i64, mtime_ms, now])
                        .db()?;
                    if updated == 0 {
                        missing.push(path);
                    }
                }
            }
            tx.commit().db()?;
            Ok(missing)
        })
        .await
    }

    /// 列出某个音源在本地库中已记录的 `(path, size, mtime_ms)`（增量扫描兜底用，
    /// 即使共享目录只读或关闭了共享索引，同设备重复扫描也无需重读标签）。
    pub async fn source_file_index(&self, source_id: SourceId) -> Result<Vec<(String, u64, i64)>> {
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached("SELECT path, size, mtime_ms FROM file WHERE source_id = ?1")
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, i64>(1)?.max(0) as u64,
                        r.get::<_, i64>(2)?,
                    ))
                })
                .db()?;
            rows.collect::<std::result::Result<Vec<_>, _>>().db()
        })
        .await
    }

    /// 列出某个音源下 `dir` 目录（不含更深子目录）中已入库文件的相对路径集合，
    /// 以及 `dir` 下已包含任意已入库文件的直属子文件夹名集合（用于远端浏览展示“已入库”标记）。
    pub async fn imported_in_dir(
        &self,
        source_id: SourceId,
        dir: &str,
    ) -> Result<(
        std::collections::HashSet<String>,
        std::collections::HashSet<String>,
    )> {
        let dir = dir.trim_matches('/').to_string();
        let (prefix, lo, hi) = if dir.is_empty() {
            (String::new(), String::new(), char::MAX.to_string())
        } else {
            let p = format!("{dir}/");
            (p.clone(), p, format!("{dir}0"))
        };
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT f.path
                       FROM file f
                       JOIN track_file tf ON tf.file_id = f.id
                      WHERE f.source_id = ?1 AND f.path > ?2 AND f.path < ?3",
                )
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0, lo, hi], |r| r.get::<_, String>(0))
                .db()?;
            let mut files = std::collections::HashSet::new();
            let mut folders = std::collections::HashSet::new();
            for row in rows {
                let path = row.db()?;
                let Some(rest) = path.strip_prefix(&prefix) else {
                    continue;
                };
                match rest.split_once('/') {
                    Some((child, _)) if !child.is_empty() => {
                        folders.insert(child.to_string());
                    }
                    Some(_) => {}
                    None => {
                        files.insert(path);
                    }
                }
            }
            Ok((files, folders))
        })
        .await
    }

    /// 按 `(source_id, path)` 批量查询已入库文件对应的首个 `TrackId`（远端直连点播时优先复用库内曲目）。
    pub async fn find_track_ids_by_paths(
        &self,
        source_id: SourceId,
        paths: Vec<String>,
    ) -> Result<HashMap<String, lekis_types::TrackId>> {
        if paths.is_empty() {
            return Ok(HashMap::new());
        }
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT tf.track_id
                       FROM file f
                       JOIN track_file tf ON tf.file_id = f.id
                      WHERE f.source_id = ?1 AND f.path = ?2
                      ORDER BY tf.track_id
                      LIMIT 1",
                )
                .db()?;
            let mut found = HashMap::new();
            for path in paths {
                if let Some(tid) = stmt
                    .query_row(params![source_id.0, &path], |r| r.get::<_, i64>(0))
                    .optional()
                    .db()?
                {
                    found.insert(path, lekis_types::TrackId(tid));
                }
            }
            Ok(found)
        })
        .await
    }

    /// 检查 `source_id` 的 `dir` 目录（不含子目录）中是否存在不属于 `album_id` 的曲目。
    ///
    /// 用于避免把某首歌的专辑封面写成 `cover.jpg` 污染混合单曲/下载目录。
    pub async fn dir_has_other_album(
        &self,
        source_id: SourceId,
        dir: &str,
        album_id: lekis_types::AlbumId,
    ) -> Result<bool> {
        let dir = dir.trim_matches('/').to_string();
        self.read(move |conn| {
            let exists: bool = if dir.is_empty() {
                conn.query_row(
                    "SELECT EXISTS(
                       SELECT 1
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track t ON t.id = tf.track_id
                        WHERE f.source_id = ?1
                          AND instr(f.path, '/') = 0
                          AND (t.album_id IS NULL OR t.album_id != ?2)
                     )",
                    params![source_id.0, album_id.0],
                    |r| r.get(0),
                )
                .db()?
            } else {
                // 使用 `'dir/' < f.path < 'dir0'` 走 `UNIQUE(source_id, path)` 范围索引扫描。
                let lo = format!("{dir}/");
                let hi = format!("{dir}0");
                conn.query_row(
                    "SELECT EXISTS(
                       SELECT 1
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track t ON t.id = tf.track_id
                        WHERE f.source_id = ?1
                          AND f.path > ?2
                          AND f.path < ?3
                          AND instr(substr(f.path, length(?2) + 1), '/') = 0
                          AND (t.album_id IS NULL OR t.album_id != ?4)
                     )",
                    params![source_id.0, lo, hi, album_id.0],
                    |r| r.get(0),
                )
                .db()?
            };
            Ok(exists)
        })
        .await
    }

    /// 列出某文件系统源下需要检查侧车歌词 / `.lekis-meta.json` 的普通曲目文件（排除 CUE 分轨）。
    pub async fn sidecar_hydrate_targets(
        &self,
        source_id: SourceId,
        limit: Option<usize>,
    ) -> Result<Vec<SidecarHydrateTarget>> {
        self.read(move |conn| {
            let map_row = |r: &rusqlite::Row<'_>| {
                Ok(SidecarHydrateTarget {
                    track_id: lekis_types::TrackId(r.get(0)?),
                    path: r.get(1)?,
                    has_active_lyrics: r.get(2)?,
                    lyrics_offset_ms: r.get::<_, i64>(3)? as i32,
                    has_overlay: r.get(4)?,
                    has_tag_overrides: r.get(5)?,
                })
            };
            if let Some(limit) = limit {
                let mut stmt = conn
                    .prepare_cached(
                        "SELECT t.id,
                                f.path,
                                EXISTS(
                                  SELECT 1 FROM lyrics l
                                   WHERE l.track_id = t.id AND l.is_active = 1
                                ) AS has_lyrics,
                                COALESCE(
                                  (SELECT l.offset_ms FROM lyrics l
                                    WHERE l.track_id = t.id AND l.is_active = 1
                                    ORDER BY l.created_at DESC, l.id DESC LIMIT 1),
                                  0
                                ) AS lyrics_offset_ms,
                                (t.overlay_json IS NOT NULL AND t.overlay_json != '') AS has_overlay,
                                (t.tag_overrides_json IS NOT NULL AND t.tag_overrides_json != '') AS has_tag_overrides
                           FROM file f
                           JOIN track_file tf ON tf.file_id = f.id
                           JOIN track t ON t.id = tf.track_id
                          WHERE tf.source_id = ?1
                            AND (tf.cue_path IS NULL OR tf.cue_path = '')
                            AND f.path != ''
                          ORDER BY f.path, t.id
                          LIMIT ?2",
                    )
                    .db()?;
                let out = stmt
                    .query_map(params![source_id.0, limit as i64], map_row)
                    .db()?
                    .collect::<std::result::Result<Vec<_>, _>>()
                    .db()?;
                Ok(out)
            } else {
                let mut stmt = conn
                    .prepare_cached(
                        "SELECT t.id,
                                f.path,
                                EXISTS(
                                  SELECT 1 FROM lyrics l
                                   WHERE l.track_id = t.id AND l.is_active = 1
                                ) AS has_lyrics,
                                COALESCE(
                                  (SELECT l.offset_ms FROM lyrics l
                                    WHERE l.track_id = t.id AND l.is_active = 1
                                    ORDER BY l.created_at DESC, l.id DESC LIMIT 1),
                                  0
                                ) AS lyrics_offset_ms,
                                (t.overlay_json IS NOT NULL AND t.overlay_json != '') AS has_overlay,
                                (t.tag_overrides_json IS NOT NULL AND t.tag_overrides_json != '') AS has_tag_overrides
                           FROM file f
                           JOIN track_file tf ON tf.file_id = f.id
                           JOIN track t ON t.id = tf.track_id
                          WHERE tf.source_id = ?1
                            AND (tf.cue_path IS NULL OR tf.cue_path = '')
                            AND f.path != ''
                          ORDER BY f.path, t.id",
                    )
                    .db()?;
                let out = stmt
                    .query_map(params![source_id.0], map_row)
                    .db()?
                    .collect::<std::result::Result<Vec<_>, _>>()
                    .db()?;
                Ok(out)
            }
        })
        .await
    }

    /// 刷新一批文件的 `last_seen_at`，不动标签（增量扫描用，LIB-04）。
    ///
    /// `files` 是 `(path, size, mtime_ms)`；`size` / `mtime_ms` 只用于日志和将来的校验，
    /// 这里只更新 `last_seen_at`——因为调用方已经确认这三者都没变。
    ///
    /// 返回真正命中的行数。命中数小于传入条数说明这些文件在库里并没有行
    /// （摘要来自别的设备写的共享索引，或者本地库被重建过）；调用方据此决定要不要真读标签。
    pub async fn touch_files(
        &self,
        source_id: SourceId,
        files: Vec<(String, u64, i64)>,
    ) -> Result<u64> {
        if files.is_empty() {
            return Ok(0);
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut touched = 0u64;
            {
                let mut stmt = tx
                    .prepare_cached(
                        "UPDATE file SET last_seen_at = ?3 WHERE source_id = ?1 AND path = ?2",
                    )
                    .db()?;
                for (path, _size, _mtime_ms) in &files {
                    touched += stmt.execute(params![source_id.0, path, now]).db()? as u64;
                }
            }
            tx.commit().db()?;
            Ok(touched)
        })
        .await
    }

    /// 把 `dirs` 这些目录下（含子目录）的文件都标成"这次见过"，返回刷新的行数。
    ///
    /// 扫描时某些目录没能完整列出（读取失败、条目太多）：里面的文件不能被
    /// [`Self::remove_unseen_files`] 当成已删除。
    pub async fn touch_files_under(&self, source_id: SourceId, dirs: Vec<String>) -> Result<u64> {
        if dirs.is_empty() {
            return Ok(0);
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut touched = 0u64;
            {
                // 使用 `'dir/' < path < 'dir0'` 走 `UNIQUE(source_id, path)` 范围索引，
                // 避免 `substr(...)` 退化成全表扫描，且文件名里的 `%`/`_` 不会被当通配符。
                let mut stmt = tx
                    .prepare_cached(
                        "UPDATE file SET last_seen_at = ?4
                         WHERE source_id = ?1
                           AND path > ?2
                           AND path < ?3",
                    )
                    .db()?;
                for dir in &dirs {
                    let trimmed = dir.trim_matches('/');
                    if trimmed.is_empty() {
                        // 根目录 `""` 覆盖整个音源下所有文件。
                        touched += tx
                            .execute(
                                "UPDATE file SET last_seen_at = ?2 WHERE source_id = ?1",
                                params![source_id.0, now],
                            )
                            .db()? as u64;
                        break;
                    }
                    let lo = format!("{trimmed}/");
                    let hi = format!("{trimmed}0");
                    touched += stmt.execute(params![source_id.0, lo, hi, now]).db()? as u64;
                }
            }
            tx.commit().db()?;
            Ok(touched)
        })
        .await
    }

    /// 这个音源里曲目时长为 0 或标题为空的文件路径。
    ///
    /// 时长 0 基本就是标签没读出来、只用文件名兜底的文件（旧版扫描器读不了
    /// 内嵌大封面的文件）；标题为空常见于旧版对纯数字文件名剥离过度导致空标题误合并的曲目。
    /// 扫描器对这些文件不走"没变就复用"，而是重读一次以便自动修复。
    pub async fn zero_duration_paths(&self, source_id: SourceId) -> Result<Vec<String>> {
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT DISTINCT f.path FROM file f
                     JOIN track_file tf ON tf.file_id = f.id
                     JOIN track t ON t.id = tf.track_id
                     WHERE f.source_id = ?1
                       AND (t.duration_ms <= 0 OR TRIM(t.title) = '')",
                )
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0], |r| r.get::<_, String>(0))
                .db()?;
            rows.collect::<std::result::Result<Vec<_>, _>>().db()
        })
        .await
    }

    /// 读出一个音源下所有已入库文件及其标签（写 NAS 共享索引用，LIB-05）。
    ///
    /// 标签要从 `track` / `artist` / `album` / `genre` 几张表拼回来，所以这里一次读全量。
    pub async fn scannable_files(&self, source_id: SourceId) -> Result<Vec<ScannedFile>> {
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT f.id, f.path, f.size, f.mtime_ms, f.audio_json,
                            t.title, a.title, t.track_no, t.disc_no, t.year,
                            t.duration_ms, t.mbid_recording, t.replaygain_json
                     FROM file f
                     LEFT JOIN track_file tf ON tf.file_id = f.id
                     LEFT JOIN track t ON t.id = tf.track_id
                     LEFT JOIN album a ON a.id = t.album_id
                     WHERE f.source_id = ?1
                       AND (tf.cue_path IS NULL OR tf.cue_path = '')
                     ORDER BY f.path",
                )
                .db()?;
            let mut files: Vec<ScannedFile> = stmt
                .query_map(params![source_id.0], |r| {
                    let audio_json: Option<String> = r.get(4)?;
                    let replaygain_json: Option<String> = r.get(12)?;
                    let audio: Option<AudioProps> = audio_json
                        .as_deref()
                        .and_then(|s| serde_json::from_str(s).ok());
                    let replaygain: ReplayGain = replaygain_json
                        .as_deref()
                        .and_then(|s| serde_json::from_str(s).ok())
                        .unwrap_or_default();
                    let duration_ms = r.get::<_, Option<i64>>(10)?.unwrap_or(0).max(0) as u64;
                    Ok(ScannedFile {
                        source_id,
                        path: r.get(1)?,
                        size: r.get::<_, i64>(2)?.max(0) as u64,
                        mtime_ms: r.get(3)?,
                        tags: ScannedTags {
                            title: r.get::<_, Option<String>>(5)?.unwrap_or_default(),
                            artists: Vec::new(),
                            album: r.get(6)?,
                            album_artists: Vec::new(),
                            track_no: r.get(7)?,
                            disc_no: r.get(8)?,
                            year: r.get(9)?,
                            genres: Vec::new(),
                            duration_ms,
                            mbid_recording: r.get(11)?,
                            audio,
                            replaygain,
                            ..Default::default()
                        },
                    })
                })
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;

            // 一个文件可能挂在多首曲目上（同一文件被多个曲目引用），按路径去重即可。
            files.sort_by(|a, b| a.path.cmp(&b.path));
            files.dedup_by(|a, b| a.path == b.path);
            if files.is_empty() {
                return Ok(files);
            }

            // 曲目艺人（`role = 'main'`，按 position 排）。
            let mut artists: HashMap<String, Vec<String>> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT f.path, ar.name
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track_artist ta ON ta.track_id = tf.track_id
                         JOIN artist ar ON ar.id = ta.artist_id
                         WHERE f.source_id = ?1 AND ta.role = 'main'
                         ORDER BY f.path, ta.position",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?;
                for row in rows {
                    let (path, name) = row.db()?;
                    artists.entry(path).or_default().push(name);
                }
            }

            // 专辑艺人。
            let mut album_artists: HashMap<String, Vec<String>> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT f.path, ar.name
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track t ON t.id = tf.track_id
                         JOIN album_artist aa ON aa.album_id = t.album_id
                         JOIN artist ar ON ar.id = aa.artist_id
                         WHERE f.source_id = ?1
                         ORDER BY f.path, aa.position",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?;
                for row in rows {
                    let (path, name) = row.db()?;
                    album_artists.entry(path).or_default().push(name);
                }
            }

            // 流派。
            let mut genres: HashMap<String, Vec<String>> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT f.path, g.name
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track_genre tg ON tg.track_id = tf.track_id
                         JOIN genre g ON g.id = tg.genre_id
                         WHERE f.source_id = ?1
                         ORDER BY f.path, g.name",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?;
                for row in rows {
                    let (path, name) = row.db()?;
                    genres.entry(path).or_default().push(name);
                }
            }

            for file in &mut files {
                if let Some(list) = artists.remove(&file.path) {
                    file.tags.artists = list;
                }
                if let Some(list) = album_artists.remove(&file.path) {
                    file.tags.album_artists = list;
                }
                if let Some(list) = genres.remove(&file.path) {
                    file.tags.genres = list;
                }
            }
            Ok(files)
        })
        .await
    }

    /// 原地补全已入库曲目（如快速入库阶段仅按文件名生成的曲目）的真实音频标签，
    /// 不改变当前 `track.id`，避免打断正在播放的队列或 UI 引用。
    pub async fn hydrate_track_tags_in_place(
        &self,
        track_id: lekis_types::TrackId,
        source_id: SourceId,
        path: String,
        tags: ScannedTags,
    ) -> Result<bool> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let exists: Option<i64> = tx
                .query_row(
                    "SELECT id FROM track WHERE id = ?1",
                    params![track_id.0],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if exists.is_none() {
                return Ok(false);
            }
            let now = now_ms();
            let audio_json = tags
                .audio
                .as_ref()
                .map(serde_json::to_string)
                .transpose()
                .map_err(json_err)?;
            let replaygain_json = serde_json::to_string(&tags.replaygain).map_err(json_err)?;
            let quality_badge = tags.audio.as_ref().map(AudioProps::quality_badge);
            let artist_line = tags.artists.join(" / ");
            let album_artist_line = if tags.album_artists.is_empty() {
                artist_line.clone()
            } else {
                tags.album_artists.join(" / ")
            };
            let album_id = match &tags.album {
                Some(title) if !title.trim().is_empty() => {
                    Some(upsert_album(&tx, title, &album_artist_line, tags.year, now)?)
                }
                _ => None,
            };

            tx.execute(
                "UPDATE track
                    SET title = ?2, title_sort_key = ?3, artist_line = ?4, album_id = ?5,
                        track_no = ?6, disc_no = ?7, year = ?8, duration_ms = ?9,
                        mbid_recording = COALESCE(?10, mbid_recording),
                        replaygain_json = ?11, quality_badge = ?12,
                        composer = COALESCE(?13, composer),
                        work = COALESCE(?14, work),
                        movement = COALESCE(?15, movement),
                        updated_at = ?16
                  WHERE id = ?1",
                params![
                    track_id.0,
                    tags.title,
                    sort_key(&tags.title),
                    artist_line,
                    album_id,
                    tags.track_no,
                    tags.disc_no,
                    tags.year,
                    tags.duration_ms as i64,
                    tags.mbid_recording,
                    replaygain_json,
                    quality_badge,
                    tags.composer,
                    tags.work,
                    tags.movement,
                    now,
                ],
            )
            .db()?;

            let score = quality_score(tags.audio.as_ref());
            if let Some(file_id) = tx
                .query_row(
                    "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
                    params![source_id.0, path],
                    |r| r.get::<_, i64>(0),
                )
                .optional()
                .db()?
            {
                tx.execute(
                    "UPDATE file SET audio_json = ?2, scan_state = 'tagged', scan_error = NULL WHERE id = ?1",
                    params![file_id, audio_json],
                )
                .db()?;
                tx.execute(
                    "UPDATE track_file SET quality_score = ?3 WHERE track_id = ?1 AND file_id = ?2",
                    params![track_id.0, file_id, score],
                )
                .db()?;
            }

            tx.execute(
                "DELETE FROM track_artist WHERE track_id = ?1 AND role = 'main'",
                params![track_id.0],
            )
            .db()?;
            for (pos, name) in tags.artists.iter().enumerate() {
                if name.trim().is_empty() {
                    continue;
                }
                let artist_id = upsert_artist(&tx, name)?;
                tx.execute(
                    "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
                     VALUES (?1, ?2, 'main', ?3)",
                    params![track_id.0, artist_id, pos as i64],
                )
                .db()?;
                crate::browse::ensure_artist_index(&tx, artist_id)?;
            }
            if let Some(aid) = album_id {
                for (pos, name) in tags.album_artists.iter().enumerate() {
                    if name.trim().is_empty() {
                        continue;
                    }
                    let artist_id = upsert_artist(&tx, name)?;
                    tx.execute(
                        "INSERT OR IGNORE INTO album_artist (album_id, artist_id, position)
                         VALUES (?1, ?2, ?3)",
                        params![aid, artist_id, pos as i64],
                    )
                    .db()?;
                    crate::browse::ensure_artist_index(&tx, artist_id)?;
                }
            }
            crate::browse::ensure_album_index(&tx, album_id)?;
            tx.execute(
                "DELETE FROM track_genre WHERE track_id = ?1",
                params![track_id.0],
            )
            .db()?;
            for name in &tags.genres {
                let name = name.trim();
                if name.is_empty() {
                    continue;
                }
                let genre_id: i64 = tx
                    .query_row(
                        "INSERT INTO genre (name) VALUES (?1)
                         ON CONFLICT (name) DO UPDATE SET name = genre.name
                         RETURNING id",
                        params![name],
                        |r| r.get(0),
                    )
                    .db()?;
                tx.execute(
                    "INSERT OR IGNORE INTO track_genre (track_id, genre_id) VALUES (?1, ?2)",
                    params![track_id.0, genre_id],
                )
                .db()?;
            }
            crate::browse::refresh_track_index(&tx, track_id.0)?;
            sweep_orphans(&tx)?;
            tx.commit().db()?;
            Ok(true)
        })
        .await
    }

    /// 删除某个音源下 `last_seen_at < before` 的文件（扫描结束后调用，清理已经不存在的文件）。
    ///
    /// 文件删掉后，可能有曲目 / 专辑 / 艺人变成孤儿，所以紧接着清理空壳并重建搜索索引（LIB-04）。
    pub async fn remove_unseen_files(&self, source_id: SourceId, before: i64) -> Result<u64> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let n = tx
                .execute(
                    "DELETE FROM file WHERE source_id = ?1 AND last_seen_at < ?2",
                    params![source_id.0, before],
                )
                .db()?;
            if n > 0 {
                sweep_orphans(&tx)?;
            }
            tx.commit().db()?;
            Ok(n as u64)
        })
        .await
    }
}

/// 清理孤儿行（LIB-04）：没有任何文件的曲目、没有曲目的专辑、没有曲目 / 专辑的艺人。
///
/// `track_file` / `track_artist` / `album_artist` / `track_genre` 都是 `ON DELETE CASCADE`，
/// 所以删掉 `track` / `album` / `artist` 时关联表会自动收缩；搜索索引是 fts5 虚表，
/// 需要手动按 `ref_id` 删，否则会留下指向不存在的行、搜索时 JOIN 掉但 `MATCH` 仍然命中。
/// 曲目身份变了（同一个文件，标签改了，uid 跟着变）时，把旧曲目上的用户数据
/// 挪到新曲目：喜欢 / 评分 / 播放次数、播放记录、歌单条目（按 uid 引用），
/// 以及挂在本机曲目 ID 上的手工标签、覆盖层、钉的封面、歌词、离线下载。
/// 新曲目已经有的数据优先，旧的只补空缺。
pub(crate) fn carry_over_user_data(tx: &Transaction<'_>, old_id: i64, new_id: i64) -> Result<()> {
    let uid_of = |id: i64| -> Result<String> {
        tx.query_row("SELECT uid FROM track WHERE id = ?1", params![id], |r| {
            r.get(0)
        })
        .db()
    };
    let old_uid = uid_of(old_id)?;
    let new_uid = uid_of(new_id)?;

    if old_uid != new_uid {
        // user_state：新 uid 没有记录就整行改名，有就合并。
        tx.execute(
            "INSERT INTO user_state (track_uid, loved, rating, play_count, last_played, updated_hlc)
             SELECT ?2, loved, rating, play_count, last_played, updated_hlc
               FROM user_state WHERE track_uid = ?1
             ON CONFLICT (track_uid) DO UPDATE SET
               loved = MAX(user_state.loved, excluded.loved),
               rating = COALESCE(user_state.rating, excluded.rating),
               play_count = user_state.play_count + excluded.play_count,
               last_played = NULLIF(
                   MAX(COALESCE(user_state.last_played, 0),
                       COALESCE(excluded.last_played, 0)),
                   0
               )",
            params![old_uid, new_uid],
        )
        .db()?;
        tx.execute(
            "DELETE FROM user_state WHERE track_uid = ?1",
            params![old_uid],
        )
        .db()?;
        tx.execute(
            "UPDATE play_event SET track_uid = ?2 WHERE track_uid = ?1",
            params![old_uid, new_uid],
        )
        .db()?;
        tx.execute(
            "UPDATE playlist_item SET track_uid = ?2 WHERE track_uid = ?1",
            params![old_uid, new_uid],
        )
        .db()?;
    }

    tx.execute(
        "UPDATE track SET
           overlay_json = COALESCE(overlay_json,
             (SELECT overlay_json FROM track WHERE id = ?1)),
           tag_overrides_json = COALESCE(tag_overrides_json,
             (SELECT tag_overrides_json FROM track WHERE id = ?1)),
           artwork_id = COALESCE(artwork_id,
             (SELECT artwork_id FROM track WHERE id = ?1))
         WHERE id = ?2",
        params![old_id, new_id],
    )
    .db()?;
    tx.execute(
        "UPDATE lyrics SET track_id = ?2
          WHERE track_id = ?1
            AND NOT EXISTS (SELECT 1 FROM lyrics WHERE track_id = ?2)",
        params![old_id, new_id],
    )
    .db()?;
    tx.execute(
        "UPDATE OR IGNORE offline_download SET track_id = ?2 WHERE track_id = ?1",
        params![old_id, new_id],
    )
    .db()?;
    Ok(())
}

pub(crate) fn sweep_orphans(tx: &Transaction<'_>) -> Result<()> {
    // 顺序很重要：先删实体，再清索引，否则索引里还会指向刚被删掉的行。
    tx.execute(
        "DELETE FROM track WHERE id NOT IN (SELECT track_id FROM track_file)",
        [],
    )
    .db()?;
    // playlist_item 按 track_uid 引用、没有外键；被删掉的曲目在歌单里要显示占位（PL-05），
    // 所以这里故意不动 playlist_item。
    tx.execute(
        "DELETE FROM album
         WHERE id NOT IN (SELECT album_id FROM track WHERE album_id IS NOT NULL)",
        [],
    )
    .db()?;
    tx.execute(
        "DELETE FROM artist
         WHERE id NOT IN (SELECT artist_id FROM track_artist)
           AND id NOT IN (SELECT artist_id FROM album_artist)",
        [],
    )
    .db()?;
    // 按 rowid 编码（ref_id * 4 + 类型码）判断，不读 UNINDEXED 列；整表只扫一遍 rowid。
    tx.execute(
        "DELETE FROM search_index
         WHERE (rowid % 4 = 1 AND rowid / 4 NOT IN (SELECT id FROM track))
            OR (rowid % 4 = 2 AND rowid / 4 NOT IN (SELECT id FROM album))
            OR (rowid % 4 = 3 AND rowid / 4 NOT IN (SELECT id FROM artist))",
        [],
    )
    .db()?;
    Ok(())
}

/// 返回 `true` 表示新增，`false` 表示更新。
/// 单条文件换绑后待延迟评估的用户数据迁移候选。
struct RelinkCandidate {
    old_track_id: i64,
    new_track_id: i64,
    /// 目标曲目在本次批次前是否已作为另一首独立曲目存在并关联着其他文件。
    target_was_preexisting: bool,
}

/// [`upsert_one`] 的结果。
struct UpsertOutcome {
    /// 这个文件第一次入库。
    is_new: bool,
    /// 文件原来挂在另一首曲目上（标签变了，曲目身份跟着变），已经解开旧的关联。
    relinked: bool,
    /// 本文件解绑旧曲目后产生的迁移候选，延迟到整批扫描落库后再判断是否真正可迁移。
    relink_candidates: Vec<RelinkCandidate>,
}

fn has_conflicting_mbid(tx: &Transaction<'_>, old_id: i64, new_id: i64) -> Result<bool> {
    let fetch_mbid = |id: i64| -> Result<Option<String>> {
        let raw: Option<String> = tx
            .query_row(
                "SELECT mbid_recording FROM track WHERE id = ?1",
                params![id],
                |r| r.get(0),
            )
            .optional()
            .db()?
            .flatten();
        Ok(raw
            .map(|s| s.trim().to_ascii_lowercase())
            .filter(|s| !s.is_empty()))
    };
    Ok(matches!(
        (fetch_mbid(old_id)?, fetch_mbid(new_id)?),
        (Some(a), Some(b)) if a != b
    ))
}

fn apply_deferred_relink_carry_over(
    tx: &Transaction<'_>,
    candidates: &[RelinkCandidate],
) -> Result<()> {
    let mut by_old: BTreeMap<i64, (HashSet<i64>, bool)> = BTreeMap::new();
    for cand in candidates {
        if cand.old_track_id == cand.new_track_id {
            continue;
        }
        let entry = by_old
            .entry(cand.old_track_id)
            .or_insert_with(|| (HashSet::new(), false));
        entry.0.insert(cand.new_track_id);
        entry.1 |= cand.target_was_preexisting;
    }

    for (old_id, (targets, target_was_preexisting)) in by_old {
        // 目标曲目原本就作为另一首已关联文件的曲目存在（例如跨 500 条批次的文件路径对调，
        // 或路径被另一首已存在曲目覆盖），禁止把旧曲目的收藏/评分/歌单迁移过去。
        if target_was_preexisting {
            continue;
        }
        // 旧曲目若被拆向多个不同新曲目，归属不明确，不自动迁移。
        if targets.len() != 1 {
            continue;
        }
        let Some(&new_id) = targets.iter().next() else {
            continue;
        };
        let still_linked: bool = tx
            .query_row(
                "SELECT EXISTS (SELECT 1 FROM track_file WHERE track_id = ?1)",
                params![old_id],
                |r| r.get(0),
            )
            .db()?;
        // 整批更新后旧曲目仍挂着其他文件（如同批次路径对调后另一文件重新挂回该曲目），
        // 说明它并未消失，绝对不能迁移其用户数据。
        if still_linked {
            continue;
        }
        // 两条曲目都有明确的 MusicBrainz 录音 ID 且互不相同，证明是两首不同录音，禁止自动继承用户数据。
        if has_conflicting_mbid(tx, old_id, new_id)? {
            continue;
        }
        carry_over_user_data(tx, old_id, new_id)?;
    }
    Ok(())
}

fn upsert_one(
    tx: &Transaction<'_>,
    f: &ScannedFile,
    newly_created_tracks: &mut HashSet<i64>,
) -> Result<UpsertOutcome> {
    let now = now_ms();
    let t = &f.tags;
    let audio_json = t
        .audio
        .as_ref()
        .map(serde_json::to_string)
        .transpose()
        .map_err(json_err)?;

    let existing: Option<i64> = tx
        .query_row(
            "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
            params![f.source_id.0, f.path],
            |r| r.get(0),
        )
        .optional()
        .db()?;
    let is_new = existing.is_none();

    let file_id: i64 = tx
        .query_row(
            "INSERT INTO file (source_id, path, size, mtime_ms, scan_state, audio_json, last_seen_at)
             VALUES (?1, ?2, ?3, ?4, 'tagged', ?5, ?6)
             ON CONFLICT (source_id, path) DO UPDATE SET
               size = excluded.size, mtime_ms = excluded.mtime_ms, scan_state = 'tagged',
               scan_error = NULL, audio_json = excluded.audio_json, last_seen_at = excluded.last_seen_at
             RETURNING id",
            params![f.source_id.0, f.path, f.size as i64, f.mtime_ms, audio_json, now],
            |r| r.get(0),
        )
        .db()?;

    let artist_line = t.artists.join(" / ");
    let album_artist_line = if t.album_artists.is_empty() {
        artist_line.clone()
    } else {
        t.album_artists.join(" / ")
    };

    let album_id = match &t.album {
        Some(title) if !title.trim().is_empty() => {
            Some(upsert_album(tx, title, &album_artist_line, t.year, now)?)
        }
        _ => None,
    };

    let mut uid = match &t.mbid_recording {
        Some(mbid) => TrackUid::from_mbid(mbid),
        None if t.title.trim().is_empty() => TrackUid::from_metadata(
            &artist_line,
            &format!("\x1fsrc:{}:path:{}", f.source_id.0, f.path),
            t.album.as_deref().unwrap_or(""),
            t.duration_ms,
        ),
        None => TrackUid::from_metadata(
            &artist_line,
            &t.title,
            t.album.as_deref().unwrap_or(""),
            t.duration_ms,
        ),
    };
    let replaygain_json = serde_json::to_string(&t.replaygain).map_err(json_err)?;
    let quality_badge = t.audio.as_ref().map(AudioProps::quality_badge);

    let mut existing_track_id: Option<i64> = tx
        .query_row("SELECT id FROM track WHERE uid = ?1", params![uid.0], |r| {
            r.get(0)
        })
        .optional()
        .db()?;

    // Issue #31：没有 MBID 时，若元数据哈希与已关联其它文件的另一首明显不同曲目撞车
    // （如同一专辑不同曲号/碟号，或同目录不同文件名曲号的兜底文件），
    // 按 (source_id, path) 消歧生成独立 UID，避免把不同歌曲折叠成同一条 track_id。
    if t.mbid_recording.is_none() && !t.title.trim().is_empty() {
        if let Some(existing_id) = existing_track_id {
            if uid_collides_with_distinct_track(tx, existing_id, file_id, f)? {
                uid = TrackUid::from_metadata(
                    &artist_line,
                    &format!("{}\x1fsrc:{}:path:{}", t.title, f.source_id.0, f.path),
                    t.album.as_deref().unwrap_or(""),
                    t.duration_ms,
                );
                existing_track_id = tx
                    .query_row("SELECT id FROM track WHERE uid = ?1", params![uid.0], |r| {
                        r.get(0)
                    })
                    .optional()
                    .db()?;
            }
        }
    }

    let track_id: i64 = tx
        .query_row(
            "INSERT INTO track (uid, title, title_sort_key, artist_line, album_id, track_no, disc_no,
                                year, duration_ms, mbid_recording, replaygain_json, quality_badge,
                                composer, work, movement, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?16)
             ON CONFLICT (uid) DO UPDATE SET
               title = excluded.title, title_sort_key = excluded.title_sort_key,
               artist_line = excluded.artist_line, album_id = excluded.album_id,
               track_no = excluded.track_no, disc_no = excluded.disc_no, year = excluded.year,
               duration_ms = excluded.duration_ms, replaygain_json = excluded.replaygain_json,
               quality_badge = excluded.quality_badge,
               composer = COALESCE(excluded.composer, track.composer),
               work = COALESCE(excluded.work, track.work),
               movement = COALESCE(excluded.movement, track.movement),
               updated_at = excluded.updated_at
             RETURNING id",
            params![
                uid.0,
                t.title,
                sort_key(&t.title),
                artist_line,
                album_id,
                t.track_no,
                t.disc_no,
                t.year,
                t.duration_ms as i64,
                t.mbid_recording,
                replaygain_json,
                quality_badge,
                t.composer,
                t.work,
                t.movement,
                now
            ],
            |r| r.get(0),
        )
        .db()?;
    if existing_track_id.is_none() {
        newly_created_tracks.insert(track_id);
    }

    // 在写入新 track_file 之前判断目标曲目是否原本就已存在且关联着其他文件。
    // 跨批次路径交换中（例如 000.flac 与 501.flac 对调，跨越 500 条批次边界），
    // 第 1 批处理 000.flac 指向曲目 B 时，B 仍关联着尚未处理的 501.flac，
    // 据此可立即识别出 B 是既有独立曲目，阻止把曲目 A 的用户数据误迁给 B。
    let target_was_preexisting = !newly_created_tracks.contains(&track_id)
        && tx
            .query_row(
                "SELECT EXISTS (
                     SELECT 1 FROM track_file
                      WHERE track_id = ?1 AND (file_id IS NULL OR file_id != ?2)
                 )",
                params![track_id, file_id],
                |r| r.get::<_, bool>(0),
            )
            .db()?;

    // SRC-13：quality_score 按编码 / 位深 / 采样率 / 码率打分，统一资料库选源时按它排序。
    // 同一首歌在同一源上换了文件（file_id 变了）时会新增一行，旧行随 file 级联删除。
    let score = quality_score(t.audio.as_ref());
    tx.execute(
        "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score)
         VALUES (?1, ?2, ?3, '', ?4)
         ON CONFLICT (track_id, source_id, file_id, external_id)
         DO UPDATE SET quality_score = excluded.quality_score",
        params![track_id, file_id, f.source_id.0, score],
    )
    .db()?;
    // 一个文件只对应一首曲目：标签变了（曲目身份跟着变）时解开旧曲目，
    // 否则旧曲目会和新曲目一起留在列表里。
    let previous: Vec<i64> = {
        let mut stmt = tx
            .prepare("SELECT track_id FROM track_file WHERE file_id = ?1 AND track_id != ?2")
            .db()?;
        let rows = stmt
            .query_map(params![file_id, track_id], |r| r.get(0))
            .db()?;
        rows.collect::<rusqlite::Result<_>>().db()?
    };
    let relinked = tx
        .execute(
            "DELETE FROM track_file WHERE file_id = ?1 AND track_id != ?2",
            params![file_id, track_id],
        )
        .db()?
        > 0;
    let relink_candidates = previous
        .into_iter()
        .map(|old_track_id| RelinkCandidate {
            old_track_id,
            new_track_id: track_id,
            target_was_preexisting,
        })
        .collect();

    for (pos, name) in t.artists.iter().enumerate() {
        let artist_id = upsert_artist(tx, name)?;
        tx.execute(
            "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
             VALUES (?1, ?2, 'main', ?3)",
            params![track_id, artist_id, pos as i64],
        )
        .db()?;
        // 艺人是刚建的话，搜索索引里也要有一行（LIB-07 按艺人搜）。
        crate::browse::ensure_artist_index(tx, artist_id)?;
    }

    // 写入专辑艺人关联（LIB-06：区分专辑艺人 / 参与艺人）。
    if let Some(aid) = album_id {
        let album_artist_names = if t.album_artists.is_empty() {
            &t.artists
        } else {
            &t.album_artists
        };
        for (pos, name) in album_artist_names.iter().enumerate() {
            let artist_id = upsert_artist(tx, name)?;
            tx.execute(
                "INSERT OR IGNORE INTO album_artist (album_id, artist_id, position)
                 VALUES (?1, ?2, ?3)",
                params![aid, artist_id, pos as i64],
            )
            .db()?;
            crate::browse::ensure_artist_index(tx, artist_id)?;
        }
    }

    // 专辑是刚建的话补上索引行（专辑行只含标题 + 艺人，入库不会改它们）。
    crate::browse::ensure_album_index(tx, album_id)?;

    // 流派（LIB-06：按流派浏览）。
    tx.execute(
        "DELETE FROM track_genre WHERE track_id = ?1",
        params![track_id],
    )
    .db()?;
    for name in &t.genres {
        let name = name.trim();
        if name.is_empty() {
            continue;
        }
        let genre_id: i64 = tx
            .query_row(
                "INSERT INTO genre (name) VALUES (?1)
                 ON CONFLICT (name) DO UPDATE SET name = genre.name
                 RETURNING id",
                params![name],
                |r| r.get(0),
            )
            .db()?;
        tx.execute(
            "INSERT OR IGNORE INTO track_genre (track_id, genre_id) VALUES (?1, ?2)",
            params![track_id, genre_id],
        )
        .db()?;
    }

    // 重新扫描会覆盖原始标签，但用户的手工覆盖层仍然优先：统一走
    // `refresh_track_index`，它会读取 overlay / tag_overrides。
    crate::browse::refresh_track_index(tx, track_id)?;

    Ok(UpsertOutcome {
        is_new,
        relinked,
        relink_candidates,
    })
}

fn path_dir_and_stem(path: &str) -> (&str, String) {
    let norm = path.trim_matches('/');
    let (dir, name) = match norm.rsplit_once('/') {
        Some((d, n)) => (d, n),
        None => ("", norm),
    };
    let stem = name
        .rsplit_once('.')
        .map(|(s, _)| s)
        .unwrap_or(name)
        .trim()
        .to_ascii_lowercase();
    (dir, stem)
}

fn path_dir_and_numbers(path: &str) -> (&str, Option<(Option<u32>, u32)>) {
    let norm = path.trim_matches('/');
    let (dir, name) = match norm.rsplit_once('/') {
        Some((d, n)) => (d, n),
        None => ("", norm),
    };
    let stem = name.rsplit_once('.').map(|(s, _)| s).unwrap_or(name).trim();
    (dir, leading_path_numbers(stem))
}

fn leading_path_numbers(value: &str) -> Option<(Option<u32>, u32)> {
    let end = value
        .char_indices()
        .take_while(|(_, c)| c.is_ascii_digit())
        .last()
        .map(|(idx, c)| idx + c.len_utf8())?;
    let first = value[..end].parse().ok()?;
    let rest = value[end..].trim_start();
    let has_disc_separator = rest.starts_with(['-', '_']);
    let after_separator = rest.trim_start_matches(['.', ' ', '-', '_']);
    if has_disc_separator {
        if let Some((second_end, _)) = after_separator
            .char_indices()
            .take_while(|(_, c)| c.is_ascii_digit())
            .last()
            .map(|(idx, c)| (idx + c.len_utf8(), c))
        {
            if let Ok(track) = after_separator[..second_end].parse() {
                return Some((Some(first), track));
            }
        }
    }
    Some((None, first))
}

/// 当两条没有 MBID 的文件算出了相同的元数据 `TrackUid` 时，判断是否属于明显不同的曲目：
/// 1. 同一专辑下 `track_no` 或 `disc_no` 均已知且互不相同；
/// 2. 同一音源、同一目录下的文件名带有互不相同的曲号或碟号；
/// 3. 任一方时长为 0 且同一目录下的文件名主干不同（旧版兜底行）。
fn uid_collides_with_distinct_track(
    tx: &Transaction<'_>,
    existing_track_id: i64,
    current_file_id: i64,
    f: &ScannedFile,
) -> Result<bool> {
    let t = &f.tags;
    let other_files: Vec<(i64, String)> = {
        let mut stmt = tx
            .prepare_cached(
                "SELECT tf.source_id, COALESCE(f.path, '')
                 FROM track_file tf
                 LEFT JOIN file f ON f.id = tf.file_id
                 WHERE tf.track_id = ?1
                   AND (tf.file_id IS NULL OR tf.file_id != ?2)",
            )
            .db()?;
        let rows = stmt
            .query_map(params![existing_track_id, current_file_id], |r| {
                Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?))
            })
            .db()?;
        rows.collect::<std::result::Result<Vec<_>, _>>().db()?
    };
    if other_files.is_empty() {
        return Ok(false);
    }

    let (existing_track_no, existing_disc_no, existing_duration_ms): (
        Option<u32>,
        Option<u32>,
        i64,
    ) = tx
        .query_row(
            "SELECT track_no, disc_no, duration_ms FROM track WHERE id = ?1",
            params![existing_track_id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .db()?;

    let has_album = t.album.as_deref().is_some_and(|a| !a.trim().is_empty());
    if has_album {
        if let (Some(a), Some(b)) = (existing_track_no, t.track_no) {
            if a != b {
                return Ok(true);
            }
        }
        if let (Some(a), Some(b)) = (existing_disc_no, t.disc_no) {
            if a != b {
                return Ok(true);
            }
        }

        // 文件路径交换时，当前文件的标签可能暂时属于另一首歌。例如 000.flac 与
        // 501.flac 互换后，标签标题会从 TrackA 变成 TrackB，此时文件名曲号只是
        // 扫描顺序中的临时信息，不能据此生成新的 UID。新文件没有旧标题，或者旧
        // 标题和当前标题一致时，文件名曲号才可用于识别同专辑同标题的不同曲目。
        let old_titles: Vec<String> = {
            let mut stmt = tx
                .prepare_cached(
                    "SELECT t.title
                       FROM track_file tf
                       JOIN track t ON t.id = tf.track_id
                      WHERE tf.file_id = ?1",
                )
                .db()?;
            let rows = stmt
                .query_map(params![current_file_id], |r| r.get::<_, String>(0))
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()?
        };
        let path_numbers_are_stable = old_titles.is_empty()
            || old_titles
                .iter()
                .any(|old_title| norm_key(old_title) == norm_key(&t.title));

        if path_numbers_are_stable {
            let (cur_dir, cur_numbers) = path_dir_and_numbers(&f.path);
            if let Some((cur_disc, cur_track)) = cur_numbers {
                for (other_src, other_path) in &other_files {
                    if *other_src != f.source_id.0 || other_path.is_empty() {
                        continue;
                    }
                    let (other_dir, Some((other_disc, other_track))) =
                        path_dir_and_numbers(other_path)
                    else {
                        continue;
                    };
                    if cur_dir == other_dir
                        && (cur_track != other_track
                            || cur_disc.zip(other_disc).is_some_and(|(a, b)| a != b))
                    {
                        return Ok(true);
                    }
                }
            }
        }
    }

    if t.duration_ms == 0 || existing_duration_ms <= 0 {
        let (cur_dir, cur_stem) = path_dir_and_stem(&f.path);
        for (other_src, other_path) in &other_files {
            if *other_src == f.source_id.0 && !other_path.is_empty() {
                let (other_dir, other_stem) = path_dir_and_stem(other_path);
                if cur_dir == other_dir && cur_stem != other_stem {
                    return Ok(true);
                }
            }
        }
    }

    Ok(false)
}

pub(crate) fn upsert_artist(tx: &Transaction<'_>, name: &str) -> Result<i64> {
    tx.query_row(
        "INSERT INTO artist (name, sort_name, name_norm) VALUES (?1, ?2, ?3)
         ON CONFLICT (name_norm) DO UPDATE SET name = artist.name
         RETURNING id",
        params![name, sort_key(name), norm_key(name)],
        |r| r.get(0),
    )
    .db()
}

pub(crate) fn upsert_album(
    tx: &Transaction<'_>,
    title: &str,
    artist_line: &str,
    year: Option<i32>,
    now: i64,
) -> Result<i64> {
    tx.query_row(
        "INSERT INTO album (title, sort_title, title_norm, artist_line, artist_norm, year, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT (title_norm, artist_norm) DO UPDATE SET year = COALESCE(album.year, excluded.year)
         RETURNING id",
        params![title, sort_key(title), norm_key(title), artist_line, norm_key(artist_line), year, now],
        |r| r.get(0),
    )
    .db()
}

fn json_err(e: serde_json::Error) -> lekis_types::LekisError {
    lekis_types::LekisError::internal(format!("json: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use lekis_types::{SourceConfig, SourceKind, TrackQuery, TrackSort};
    use std::collections::BTreeMap;

    fn sample(source_id: SourceId, path: &str, title: &str) -> ScannedFile {
        ScannedFile {
            source_id,
            path: path.into(),
            size: 1000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: title.into(),
                artists: vec!["周杰伦".into()],
                album: Some("叶惠美".into()),
                duration_ms: 269_000,
                ..Default::default()
            },
        }
    }

    #[test]
    fn parses_track_numbers_from_file_names_without_confusing_same_track_copies() {
        assert_eq!(
            path_dir_and_numbers("Album/03.99%.mp3"),
            ("Album", Some((None, 3)))
        );
        assert_eq!(
            path_dir_and_numbers("Album/1-02.flac"),
            ("Album", Some((Some(1), 2)))
        );
        assert_eq!(
            path_dir_and_numbers("Album/01 - 02.ape"),
            ("Album", Some((Some(1), 2)))
        );
        assert_eq!(
            path_dir_and_numbers("Album/03.flac"),
            path_dir_and_numbers("Album/03.mp3")
        );
    }

    #[tokio::test]
    async fn upsert_then_list_and_search() -> Result<()> {
        let lib = temp_library("upsert")?;
        let source_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec!["/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;

        let stats = lib
            .upsert_scanned(vec![
                sample(source_id, "a/晴天.flac", "晴天"),
                sample(source_id, "a/以父之名.flac", "以父之名"),
            ])
            .await?;
        assert_eq!(
            stats,
            UpsertStats {
                added: 2,
                updated: 0
            }
        );

        let again = lib
            .upsert_scanned(vec![sample(source_id, "a/晴天.flac", "晴天")])
            .await?;
        assert_eq!(
            again,
            UpsertStats {
                added: 0,
                updated: 1
            }
        );

        let rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 50,
            })
            .await?;
        assert_eq!(rows.len(), 2);
        assert!(rows.iter().all(|r| r.artist_line == "周杰伦"));

        let found = lib.search("晴天", 10).await?;
        assert_eq!(found.tracks.len(), 1);
        Ok(())
    }

    /// 同一个文件换了标签（uid 变了）：喜欢、播放次数和歌单条目跟着新曲目走，
    /// 不会因为旧曲目被清理而丢掉。
    #[tokio::test]
    async fn retagged_file_keeps_user_data() -> Result<()> {
        let lib = temp_library("retag")?;
        let source_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec!["/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;

        // 第一次扫描只拿到文件名兜底的标题。
        let mut fallback = sample(source_id, "a/01 qing tian.flac", "01 qing tian");
        fallback.tags.album = None;
        fallback.tags.duration_ms = 0;
        lib.upsert_scanned(vec![fallback]).await?;
        let old = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        let old_uid = lib.get_track(old[0].id).await?.uid;
        lib.set_loved(old_uid.clone(), true).await?;
        let playlist = lib.create_playlist("mix", None).await?;
        lib.add_to_playlist(playlist, old_uid.clone(), None, None)
            .await?;

        // 重扫读到了真标签：同一个文件，新的 uid。
        lib.upsert_scanned(vec![sample(source_id, "a/01 qing tian.flac", "晴天")])
            .await?;
        let rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].title, "晴天");
        let new_uid = lib.get_track(rows[0].id).await?.uid;
        assert_ne!(new_uid, old_uid);

        assert!(lib.user_state(new_uid.clone()).await?.loved);
        let items = lib.playlist_items(playlist, 0, 10).await?;
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].item.track_uid, new_uid.0);
        assert_eq!(items[0].track.as_ref().map(|t| t.id), Some(rows[0].id));
        Ok(())
    }

    /// 同一首歌的两个文件（同一源）都能入库：track 合并成一行，track_file 各留一行。
    /// 回归：0002 的部分唯一索引曾把本地行的空 external_id 也算进去，第二次插入就会
    /// 撞上 `UNIQUE constraint failed: track_file.track_id, track_file.source_id,
    /// track_file.external_id` 并让整次扫描回滚。
    #[tokio::test]
    async fn same_track_from_two_files_is_allowed() -> Result<()> {
        let lib = temp_library("two-files")?;
        let source_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec!["/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;

        lib.upsert_scanned(vec![
            sample(source_id, "a/晴天.flac", "晴天"),
            sample(source_id, "b/晴天.flac", "晴天"),
        ])
        .await?;

        let rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 50,
            })
            .await?;
        assert_eq!(rows.len(), 1, "同一首歌只应有一条 track");
        Ok(())
    }

    /// `touch_files` 只刷新 `last_seen_at`：命中的行数正确，标签不变，空批次是 0。
    #[tokio::test]
    async fn touch_files_only_refreshes_last_seen() -> Result<()> {
        let lib = temp_library("touch")?;
        let source_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec!["/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        lib.upsert_scanned(vec![
            sample(source_id, "a/one.flac", "一"),
            sample(source_id, "a/two.flac", "二"),
        ])
        .await?;

        assert_eq!(lib.touch_files(source_id, Vec::new()).await?, 0);

        let touched = lib
            .touch_files(
                source_id,
                vec![
                    ("a/one.flac".into(), 1000, 1),
                    ("a/two.flac".into(), 1000, 1),
                    ("a/missing.flac".into(), 1, 1),
                ],
            )
            .await?;
        assert_eq!(touched, 2, "缺失的文件不算命中");

        // 标签没被动过：列表里还是原来的两个标题。
        let rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 50,
            })
            .await?;
        assert_eq!(rows.len(), 2);
        assert!(rows.iter().any(|r| r.title == "一"));
        assert!(rows.iter().any(|r| r.title == "二"));

        // touch 之后立刻 remove_unseen_files(旧时间戳) 不会删掉它们。
        assert_eq!(lib.remove_unseen_files(source_id, 0).await?, 0);
        Ok(())
    }

    /// `scannable_files` 把曲目标签拼回 `ScannedFile`（写共享索引用）。
    #[tokio::test]
    async fn scannable_files_roundtrips_tags() -> Result<()> {
        let lib = temp_library("scannable")?;
        let source_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec!["/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        lib.upsert_scanned(vec![
            sample(source_id, "a/晴天.flac", "晴天"),
            sample(source_id, "b/以父之名.flac", "以父之名"),
        ])
        .await?;

        let files = lib.scannable_files(source_id).await?;
        assert_eq!(files.len(), 2);
        assert_eq!(files[0].path, "a/晴天.flac");
        assert_eq!(files[0].source_id, source_id);
        assert_eq!(files[0].size, 1000);
        assert_eq!(files[0].mtime_ms, 1);
        assert_eq!(files[0].tags.title, "晴天");
        assert_eq!(files[0].tags.artists, vec!["周杰伦".to_string()]);
        assert_eq!(files[0].tags.album.as_deref(), Some("叶惠美"));
        assert_eq!(files[0].tags.duration_ms, 269_000);
        assert_eq!(files[1].path, "b/以父之名.flac");

        // 别的音源的文件不会混进来。
        let other = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Other".into(),
                addresses: vec!["/other".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        assert!(lib.scannable_files(other).await?.is_empty());
        Ok(())
    }

    /// `touch_files_under` 传入根目录 `""` 时必须刷新该源下全部文件（含根级文件），
    /// 防止 `remove_unseen_files` 误删根目录下的所有曲目。
    #[tokio::test]
    async fn touch_files_under_root_preserves_all_files_against_remove_unseen() -> Result<()> {
        let lib = temp_library("touch-root")?;
        let source_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec!["/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        lib.upsert_scanned(vec![
            sample(source_id, "root_song.flac", "根曲目"),
            sample(source_id, "sub/nested.flac", "嵌套曲目"),
        ])
        .await?;

        let cutoff = now_ms() + 1;
        tokio::time::sleep(std::time::Duration::from_millis(5)).await;
        let touched = lib
            .touch_files_under(source_id, vec![String::new()])
            .await?;
        assert_eq!(touched, 2);

        let removed = lib.remove_unseen_files(source_id, cutoff).await?;
        assert_eq!(
            removed, 0,
            "root touch must prevent remove_unseen_files wipe"
        );
        assert_eq!(lib.scannable_files(source_id).await?.len(), 2);
        Ok(())
    }
}
