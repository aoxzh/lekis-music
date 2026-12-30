//! 待确认补全候选队列的查询、单项确认与批量接受状态机（ENR-06）。
//!
//! 统一封装 `pending_candidates` / `pending_candidate_count` / `accept_candidate` /
//! `reject_candidate` / `accept_all_candidates`：
//! - 所有数据库读写均经由 `lekis_library` 仓储接口执行，不在核心层手写表字段 SQL；
//! - 按强类型 [`CandidateTarget`] 分组并跨页全局按置信度排序，同目标高分项失败时自动回退至下一候选；
//! - 先落盘内容并将胜出候选标记为 `accepted`，再清理同目标其余候选与过期封面候选，
//!   避免把已接受候选误标为 `rejected` 或在每条候选上触发全表 SQLite 扫描。

use super::LibraryService;
use crate::sidecars;
use futures_util::{stream, StreamExt};
use lekis_library::EnrichCandidateRow;
use lekis_types::{
    AlbumId, CoreEvent, ErrorCode, LekisError, LibraryScope, Result, TrackId, TrackQuery,
};
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

/// 批量接受时的逻辑去重目标。
///
/// 封面候选与 `enrich_tracks` / `dismiss_stale_artwork_candidates` 保持严格一致：
/// 挂有 `album_id` 时按专辑维度去重（整张专辑共享封面），无专辑时按曲目维度去重；
/// 未知或残缺类型按候选自身主键隔离，避免未来扩展类型被误合并。
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
enum CandidateTarget {
    ArtworkAlbum(AlbumId),
    ArtworkTrack(TrackId),
    Lyrics(TrackId),
    Tags(TrackId),
    Other(i64),
}

impl CandidateTarget {
    fn for_row(row: &EnrichCandidateRow) -> Self {
        match row.kind.as_str() {
            "artwork" => {
                if let Some(album_id) = row.album_id {
                    Self::ArtworkAlbum(album_id)
                } else if let Some(track_id) = row.track_id {
                    Self::ArtworkTrack(track_id)
                } else {
                    Self::Other(row.id)
                }
            }
            "lyrics" => row.track_id.map_or(Self::Other(row.id), Self::Lyrics),
            "tags" => row.track_id.map_or(Self::Other(row.id), Self::Tags),
            _ => Self::Other(row.id),
        }
    }
}

/// 按主键游标拉取全部待确认候选，按 [`CandidateTarget`] 分组并在全局范围内按分数降序排列。
fn group_and_rank_candidates(rows: Vec<EnrichCandidateRow>) -> Vec<Vec<EnrichCandidateRow>> {
    let mut by_target: HashMap<CandidateTarget, Vec<EnrichCandidateRow>> = HashMap::new();
    for row in rows {
        by_target
            .entry(CandidateTarget::for_row(&row))
            .or_default()
            .push(row);
    }
    let mut groups: Vec<Vec<EnrichCandidateRow>> = by_target.into_values().collect();
    for group in &mut groups {
        group.sort_by(|a, b| b.score.total_cmp(&a.score).then_with(|| a.id.cmp(&b.id)));
    }
    groups.sort_by(|a, b| {
        let a_top = a.first().map_or(0.0, |r| r.score);
        let b_top = b.first().map_or(0.0, |r| r.score);
        let a_id = a.first().map_or(i64::MAX, |r| r.id);
        let b_id = b.first().map_or(i64::MAX, |r| r.id);
        b_top.total_cmp(&a_top).then_with(|| a_id.cmp(&b_id))
    });
    groups
}

impl LibraryService {
    /// 待确认队列里的一页候选（拉取前先自动清理已有封面的过期封面候选）。
    pub async fn pending_candidates(&self, limit: u32) -> Result<Vec<EnrichCandidateRow>> {
        let s = self.services.clone();
        self.run(async move {
            let _ = s.library.dismiss_stale_artwork_candidates().await;
            s.library.list_pending_candidates(limit).await
        })
        .await
    }

    /// 待确认候选总数（"待确认 (N)" 角标用）。
    pub async fn pending_candidate_count(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move {
            let _ = s.library.dismiss_stale_artwork_candidates().await;
            s.library.pending_candidate_count().await
        })
        .await
    }

    /// 接受一条候选：把内容真正写进库（封面 / 歌词 / 标签覆盖层），再标记 `accepted` 并清理过期封面候选。
    pub async fn accept_candidate(&self, id: i64) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let row = s
                .library
                .get_pending_candidate(id)
                .await?
                .ok_or_else(|| LekisError::not_found(format!("enrich candidate {id}")))?;
            s.enrich.apply_candidate(&s.library, &row).await?;
            // 先把本条候选标为 accepted，再清理同曲目/专辑下其余 pending 封面候选，
            // 保证本条在审计记录中准确处于 accepted 状态而非被误标为 rejected。
            if let Err(e) = s.library.accept_candidate(id).await {
                if e.code != ErrorCode::NotFound {
                    return Err(e);
                }
            }
            if row.kind == "artwork" {
                let _ = s.library.dismiss_stale_artwork_candidates().await;
            }
            if let Err(error) = sidecars::persist_for_candidate(&s, &row).await {
                tracing::debug!(
                    target: "lekis_core::enrich",
                    code = %error.code.as_str(),
                    "persisting accepted candidate sidecars failed"
                );
            }
            let pending = s.library.pending_candidate_count().await? as u32;
            s.events.emit(CoreEvent::EnrichQueueChanged { pending });
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog,
            });
            Ok(())
        })
        .await
    }

    /// 拒绝一条候选。
    pub async fn reject_candidate(&self, id: i64) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            s.library.reject_candidate(id).await?;
            let pending = s.library.pending_candidate_count().await? as u32;
            s.events.emit(CoreEvent::EnrichQueueChanged { pending });
            Ok(())
        })
        .await
    }

    /// 全部接受待确认队列中的候选：
    /// 1. 串行化并发调用，并先清理已有封面或非文件系统音源的过期封面候选；
    /// 2. 经由主键游标拉取全部待确认候选并按 `CandidateTarget` 全局按分数降序分组；
    /// 3. 对相互独立的目标 4 路并发执行（HTTP 下载与侧车写盘期间不持有任何 SQLite 锁）；
    /// 4. 同一目标内优先应用最高分候选，若下载/解码失败则自动回退至同目标下一候选，
    ///    成功后将胜出候选标为 `accepted`、批量拒绝同目标其余候选，最后统一执行一次过期清理。
    pub async fn accept_all_candidates(&self) -> Result<u64> {
        let s = self.services.clone();
        let (applied, remaining) = self
            .run(async move {
                let _accept_guard = s.enrich_accept_lock.lock().await;
                let _ = s.library.dismiss_stale_artwork_candidates().await;

                let mut all_pending = Vec::new();
                let mut cursor = i64::MIN;
                loop {
                    let page = s
                        .library
                        .list_pending_candidates_after(cursor, TrackQuery::MAX_LIMIT)
                        .await?;
                    let page_len = page.len() as u32;
                    if let Some(last) = page.last() {
                        cursor = last.id;
                    }
                    all_pending.extend(page);
                    if page_len < TrackQuery::MAX_LIMIT {
                        break;
                    }
                }

                let groups = group_and_rank_candidates(all_pending);
                if groups.is_empty() {
                    let remaining = s.library.pending_candidate_count().await? as u32;
                    return Ok::<(u64, u32), LekisError>((0, remaining));
                }

                let applied = Arc::new(AtomicU64::new(0));
                let last_emit = Arc::new(std::sync::Mutex::new(
                    Instant::now() - Duration::from_secs(10),
                ));
                let s_ref = &s;
                let applied_ref = &applied;
                let emit_ref = &last_emit;

                stream::iter(groups)
                    .map(|group| async move {
                        for row in &group {
                            match s_ref.library.get_pending_candidate(row.id).await {
                                Ok(Some(_)) => {}
                                Ok(None) => continue,
                                Err(e) => {
                                    tracing::warn!(
                                        target: "lekis_core::enrich",
                                        candidate_id = row.id,
                                        code = %e.code.as_str(),
                                        "读取待确认候选状态失败，跳过"
                                    );
                                    continue;
                                }
                            }
                            match s_ref.enrich.apply_candidate(&s_ref.library, row).await {
                                Ok(()) => {
                                    if let Err(e) = s_ref.library.accept_candidate(row.id).await {
                                        if e.code != ErrorCode::NotFound {
                                            tracing::warn!(
                                                target: "lekis_core::enrich",
                                                candidate_id = row.id,
                                                code = %e.code.as_str(),
                                                "更新候选 accepted 状态失败"
                                            );
                                        }
                                    }
                                    let losers: Vec<i64> = group
                                        .iter()
                                        .filter(|other| other.id != row.id)
                                        .map(|other| other.id)
                                        .collect();
                                    if !losers.is_empty() {
                                        if let Err(e) =
                                            s_ref.library.reject_candidates(losers).await
                                        {
                                            tracing::debug!(
                                                target: "lekis_core::enrich",
                                                code = %e.code.as_str(),
                                                "批量清理同目标次优候选失败"
                                            );
                                        }
                                    }
                                    if let Err(error) =
                                        sidecars::persist_for_candidate(s_ref, row).await
                                    {
                                        tracing::debug!(
                                            target: "lekis_core::enrich",
                                            code = %error.code.as_str(),
                                            "persisting accepted candidate sidecars failed"
                                        );
                                    }
                                    applied_ref.fetch_add(1, Ordering::Relaxed);
                                    let should_emit = emit_ref
                                        .lock()
                                        .map(|mut last| {
                                            if last.elapsed() >= Duration::from_millis(1500) {
                                                *last = Instant::now();
                                                true
                                            } else {
                                                false
                                            }
                                        })
                                        .unwrap_or(false);
                                    if should_emit {
                                        if let Ok(pending) =
                                            s_ref.library.pending_candidate_count().await
                                        {
                                            s_ref.events.emit(CoreEvent::EnrichQueueChanged {
                                                pending: pending as u32,
                                            });
                                        }
                                        s_ref.events.emit(CoreEvent::LibraryChanged {
                                            scope: LibraryScope::Catalog,
                                        });
                                    }
                                    break;
                                }
                                Err(e) => {
                                    tracing::warn!(
                                        target: "lekis_core::enrich",
                                        candidate_id = row.id,
                                        kind = %row.kind,
                                        source = %row.source,
                                        code = %e.code.as_str(),
                                        "接受补全候选失败，尝试同目标下一候选"
                                    );
                                }
                            }
                        }
                    })
                    .buffer_unordered(4)
                    .collect::<Vec<()>>()
                    .await;

                // 整批完成后统一执行一次过期封面候选清理，覆盖无 album_id 的历史曲目级候选。
                let _ = s.library.dismiss_stale_artwork_candidates().await;
                let remaining = s.library.pending_candidate_count().await? as u32;
                Ok::<(u64, u32), LekisError>((applied.load(Ordering::Relaxed), remaining))
            })
            .await?;
        self.services
            .events
            .emit(CoreEvent::EnrichQueueChanged { pending: remaining });
        self.services.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
        Ok(applied)
    }
}
