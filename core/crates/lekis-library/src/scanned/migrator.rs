//! Phase B：用户数据迁移器（[`UserDataMigrator`]）。
//!
//! 统一负责：
//! - 曲目重标（retag）或物理文件移动/重命名后的 `user_state` / `play_event` / `playlist_item` /
//!   `lyrics` / `offline_download` / `overlay_json` / `tag_overrides_json` / `artwork_id` 迁移；
//! - 对称碰撞消歧触发的同曲 `TrackUid` 原地重键（[`UserDataMigrator::rekey_track_uid`]）；
//! - 严格的 MBID 冲突守卫、既有独立曲目守卫与多目标歧义守卫，确保路径交换（含跨 500 条批次）
//!   绝不会把曲目 A 的收藏/评分/歌单误迁给曲目 B。

use crate::db::DbResultExt;
use lekis_types::{Result, TrackUid};
use rusqlite::{params, OptionalExtension, Transaction};
use std::collections::{BTreeMap, HashSet};

/// 单条文件换绑后待延迟评估的用户数据迁移候选。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct RelinkCandidate {
    pub(super) old_track_id: i64,
    pub(super) new_track_id: i64,
    /// 目标曲目在本次批次前是否已作为另一首独立曲目存在并关联着其他文件。
    pub(super) target_was_preexisting: bool,
    /// 该文件在物理内容签名上直接命中了另一条已存在的曲目（典型的跨文件交换/移动）。
    pub(super) matched_physical_target: bool,
}

/// 通过 `(source_id, size, content_sig)` 识别出的物理文件移动/重命名候选。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct MoveCandidate {
    pub(super) old_track_id: i64,
    pub(super) new_track_id: i64,
}

/// 专职处理 Phase B 用户数据迁移的协调器。
pub(super) struct UserDataMigrator;

impl UserDataMigrator {
    /// 对整批 Phase A 文件换绑产生的候选执行保守迁移。
    pub(super) fn reconcile_relinks(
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
            entry.1 |= cand.target_was_preexisting || cand.matched_physical_target;
        }

        for (old_id, (targets, blocked_by_target)) in by_old {
            // 目标曲目原本就作为另一首已关联文件的曲目存在（例如跨 500 条批次的文件路径对调，
            // 或内容签名直接命中既有独立曲目），禁止把旧曲目的收藏/评分/歌单迁移过去。
            if blocked_by_target {
                continue;
            }
            // 旧曲目若被拆向多个不同新曲目，归属不明确，不自动迁移。
            if targets.len() != 1 {
                continue;
            }
            let Some(&new_id) = targets.iter().next() else {
                continue;
            };
            if Self::is_track_still_linked(tx, old_id)? {
                continue;
            }
            if Self::has_conflicting_mbid(tx, old_id, new_id)? {
                continue;
            }
            carry_over_user_data(tx, old_id, new_id)?;
            crate::browse::refresh_track_index(tx, new_id)?;
        }
        Ok(())
    }

    /// 对 `remove_unseen_files` 阶段按 `(source_id, size, content_sig)` 匹配到的物理移动/重命名
    /// 执行保守迁移：只有当旧曲目在删除未见文件后确实失去全部 `track_file`（成为孤儿）且
    /// 目标曲目清晰唯一、无 MBID 冲突时才迁移用户数据。
    pub(super) fn reconcile_moved_files(
        tx: &Transaction<'_>,
        candidates: &[MoveCandidate],
    ) -> Result<()> {
        let mut by_old: BTreeMap<i64, HashSet<i64>> = BTreeMap::new();
        for cand in candidates {
            if cand.old_track_id == cand.new_track_id {
                continue;
            }
            by_old
                .entry(cand.old_track_id)
                .or_default()
                .insert(cand.new_track_id);
        }

        for (old_id, targets) in by_old {
            if targets.len() != 1 {
                continue;
            }
            let Some(&new_id) = targets.iter().next() else {
                continue;
            };
            // 若旧曲目仍关联其他文件（说明是文件复制而非移动），绝对不能迁走旧曲目的用户数据。
            if Self::is_track_still_linked(tx, old_id)? {
                continue;
            }
            // 目标曲目必须仍处于有效关联状态。
            if !Self::is_track_still_linked(tx, new_id)? {
                continue;
            }
            if Self::has_conflicting_mbid(tx, old_id, new_id)? {
                continue;
            }
            carry_over_user_data(tx, old_id, new_id)?;
            crate::browse::refresh_track_index(tx, new_id)?;
        }
        Ok(())
    }

    /// 将既有曲目的 `uid` 原地更新为 `new_uid`（对称碰撞消歧用），并同步迁移所有按 `track_uid`
    /// 引用的用户数据；若 `new_uid` 已存在则将旧曲目的文件与用户数据合并过去。
    pub(super) fn rekey_track_uid(
        tx: &Transaction<'_>,
        track_id: i64,
        new_uid: &TrackUid,
    ) -> Result<i64> {
        let old_uid: String = tx
            .query_row(
                "SELECT uid FROM track WHERE id = ?1",
                params![track_id],
                |r| r.get(0),
            )
            .db()?;
        if old_uid == new_uid.0 {
            return Ok(track_id);
        }

        let existing_target: Option<i64> = tx
            .query_row(
                "SELECT id FROM track WHERE uid = ?1",
                params![new_uid.0],
                |r| r.get(0),
            )
            .optional()
            .db()?;

        if let Some(target_id) = existing_target {
            if target_id != track_id {
                tx.execute(
                    "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score, start_ms, end_ms, cue_path)
                     SELECT ?2, file_id, source_id, external_id, quality_score, start_ms, end_ms, cue_path
                       FROM track_file WHERE track_id = ?1
                     ON CONFLICT (track_id, source_id, file_id, external_id)
                     DO UPDATE SET quality_score = MAX(track_file.quality_score, excluded.quality_score)",
                    params![track_id, target_id],
                )
                .db()?;
                tx.execute(
                    "DELETE FROM track_file WHERE track_id = ?1",
                    params![track_id],
                )
                .db()?;
                if !Self::has_conflicting_mbid(tx, track_id, target_id)? {
                    carry_over_user_data(tx, track_id, target_id)?;
                }
                tx.execute(
                    "UPDATE track SET missing_since = NULL WHERE id = ?1",
                    params![target_id],
                )
                .db()?;
                crate::browse::refresh_track_index(tx, target_id)?;
            }
            return Ok(target_id);
        }

        tx.execute(
            "UPDATE track SET uid = ?2 WHERE id = ?1",
            params![track_id, new_uid.0],
        )
        .db()?;
        migrate_uid_references(tx, &old_uid, &new_uid.0)?;
        Ok(track_id)
    }

    fn is_track_still_linked(tx: &Transaction<'_>, track_id: i64) -> Result<bool> {
        tx.query_row(
            "SELECT EXISTS (SELECT 1 FROM track_file WHERE track_id = ?1)",
            params![track_id],
            |r| r.get(0),
        )
        .db()
    }

    pub(super) fn has_conflicting_mbid(
        tx: &Transaction<'_>,
        old_id: i64,
        new_id: i64,
    ) -> Result<bool> {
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
}

/// 迁移按 `track_uid` 引用的表（`user_state` / `play_event` / `playlist_item`）。
fn migrate_uid_references(tx: &Transaction<'_>, old_uid: &str, new_uid: &str) -> Result<()> {
    if old_uid == new_uid {
        return Ok(());
    }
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
    Ok(())
}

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

    migrate_uid_references(tx, &old_uid, &new_uid)?;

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
    migrate_queue_references(tx, old_id, new_id)?;
    Ok(())
}

/// 将本机持久化队列（`queue_stash` 与 `playback_state`）中指向 `old_id` 的曲目引用原子重映射到
/// `new_id`，避免文件改标签、移动重命名或曲目合并后既有队列暂存因孤儿清理被静默清空。
fn migrate_queue_references(tx: &Transaction<'_>, old_id: i64, new_id: i64) -> Result<()> {
    if old_id == new_id || old_id <= 0 || new_id <= 0 {
        return Ok(());
    }
    let stash_rows: Vec<(i64, String, Option<i64>)> = {
        let mut stmt = tx
            .prepare_cached("SELECT id, queue_json, current_track_id FROM queue_stash")
            .db()?;
        let rows = stmt
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .db()?;
        rows.collect::<rusqlite::Result<Vec<_>>>().db()?
    };
    if !stash_rows.is_empty() {
        let mut update_stmt = tx
            .prepare_cached(
                "UPDATE queue_stash SET queue_json = ?2, current_track_id = ?3 WHERE id = ?1",
            )
            .db()?;
        for (stash_id, queue_json, current_track_id) in stash_rows {
            let Ok(mut ids) = serde_json::from_str::<Vec<i64>>(&queue_json) else {
                continue;
            };
            let mut changed = false;
            for id in &mut ids {
                if *id == old_id {
                    *id = new_id;
                    changed = true;
                }
            }
            let next_current = if current_track_id == Some(old_id) {
                changed = true;
                Some(new_id)
            } else {
                current_track_id
            };
            if changed {
                let next_json = serde_json::to_string(&ids).map_err(|e| {
                    lekis_types::LekisError::internal(format!(
                        "serialize migrated queue_stash {stash_id}: {e}"
                    ))
                })?;
                update_stmt
                    .execute(params![stash_id, next_json, next_current])
                    .db()?;
            }
        }
    }

    let state_json: Option<String> = tx
        .query_row(
            "SELECT queue_json FROM playback_state WHERE id = 1",
            [],
            |r| r.get(0),
        )
        .optional()
        .db()?;
    if let Some(queue_json) = state_json {
        if let Ok(mut ids) = serde_json::from_str::<Vec<i64>>(&queue_json) {
            let mut changed = false;
            for id in &mut ids {
                if *id == old_id {
                    *id = new_id;
                    changed = true;
                }
            }
            if changed {
                let next_json = serde_json::to_string(&ids).map_err(|e| {
                    lekis_types::LekisError::internal(format!(
                        "serialize migrated playback_state: {e}"
                    ))
                })?;
                tx.execute(
                    "UPDATE playback_state SET queue_json = ?1 WHERE id = 1",
                    params![next_json],
                )
                .db()?;
            }
        }
    }
    Ok(())
}
