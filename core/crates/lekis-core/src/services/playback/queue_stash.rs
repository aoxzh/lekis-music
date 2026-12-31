//! 命名播放队列暂存（Issue #33：多队列 / 可恢复队列会话快照）领域服务。

use super::PlaybackService;
use lekis_library::{PlaybackStateRow, QueueStashSummary, QueueStashWriteInput};
use lekis_playback::EngineCommand;
use lekis_types::*;

/// 面向 UI / FFI 的命名队列暂存摘要（附带当前活跃标记）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QueueStashItem {
    /// 资料库侧汇总元数据（标题、封面、游标、进度、随机/循环模式）。
    pub summary: QueueStashSummary,
    /// 是否为当前正在播放队列所绑定的活跃暂存。
    pub is_active: bool,
}

/// 切换至目标队列暂存后的返回结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SwitchQueueStashResult {
    /// 切换后激活的暂存最新摘要。
    pub stash: QueueStashItem,
    /// 目标暂存中因曲目已从资料库删除而被自动剔除的条数。
    pub dropped_missing_tracks: u32,
    /// 切走前原本在播的队列是否为非空未保存队列（已保底存入单槽内存缓冲，支持一键补存）。
    pub has_previous_unsaved: bool,
}

fn has_persistable_playable(queue: &[TrackId]) -> bool {
    queue.iter().any(|id| {
        matches!(
            id.classify(),
            PlayableId::LibraryTrack(_)
                | PlayableId::RadioStation(_)
                | PlayableId::PodcastEpisode(_)
        )
    })
}

impl PlaybackService {
    /// 等待引擎发布 `target_session_id`（若期间被并发 `play_tracks` 抢先解绑则提前退出），
    /// 仅当真正观测到 `s.queue_session_id == target_session_id` 时推进 `applied = true`；
    /// 若等待超时仍未落地，保持 `applied = false`（待引擎首次发布匹配快照时自动晋升），
    /// 避免慢 `close_session()` 超过超时阈值时误把在途暂存当成已失配而提前解绑。
    /// 返回当前绑定是否仍指向 `(stash_id, target_session_id)`（`stash_id == None` 时返回 `false`）。
    pub(crate) async fn wait_and_finalize_restored_stash(
        &self,
        mut snap_rx: tokio::sync::watch::Receiver<lekis_playback::PlaybackSnapshot>,
        prev_version: u64,
        stash_id: Option<i64>,
        target_session_id: u64,
        wait_timeout: std::time::Duration,
    ) -> Result<bool> {
        let s_wait = self.services.clone();
        let observed_target = self
            .run(async move {
                let matched = matches!(
                    tokio::time::timeout(
                        wait_timeout,
                        snap_rx.wait_for(|s| {
                            s.queue_session_id == target_session_id
                                || (s.queue_version > prev_version
                                    && stash_id.is_none_or(|id| {
                                        !s_wait.is_active_stash_target(id, target_session_id)
                                    }))
                        }),
                    )
                    .await,
                    Ok(Ok(ref s)) if s.queue_session_id == target_session_id
                );
                Ok(matched)
            })
            .await?;

        let Some(id) = stash_id else {
            return Ok(false);
        };
        if observed_target || self.services.engine.snapshot().queue_session_id == target_session_id
        {
            Ok(self
                .services
                .mark_active_stash_applied(id, target_session_id))
        } else {
            Ok(self.services.is_active_stash_target(id, target_session_id))
        }
    }

    /// 查询当前播放队列绑定的命名暂存 ID（O(1) 内存读取；未绑定返回 `None`）。
    pub fn active_queue_stash_id(&self) -> Option<i64> {
        self.services.active_stash_id()
    }

    /// 列出全部命名队列暂存（按最近使用 / 更新时间倒序）。
    pub async fn list_queue_stashes(&self) -> Result<Vec<QueueStashItem>> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let active_id = self.services.active_stash_id();
        let s = self.services.clone();
        let rows = self
            .run(async move { s.library.list_queue_stashes().await })
            .await?;
        Ok(rows
            .into_iter()
            .map(|summary| QueueStashItem {
                is_active: Some(summary.id) == active_id,
                summary,
            })
            .collect())
    }

    /// 将当前播放队列保存为一条命名暂存（或覆写 `overwrite_id` 指定的既有暂存）并绑定为活跃暂存。
    pub async fn stash_current_queue(
        &self,
        name: String,
        overwrite_id: Option<i64>,
    ) -> Result<QueueStashItem> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let snap = self.services.engine.snapshot();
        let ts = now_ms();
        let input = QueueStashWriteInput {
            queue: snap.queue.to_vec(),
            current_index: snap.queue_index.unwrap_or(0),
            position_ms: snap.position_ms,
            shuffle: snap.shuffle,
            repeat: snap.repeat,
            now_ms: ts,
        };
        let s = self.services.clone();
        let summary = self
            .run(async move {
                match overwrite_id {
                    Some(id) => s.library.overwrite_queue_stash(id, Some(name), input).await,
                    None => s.library.create_queue_stash(name, input).await,
                }
            })
            .await?;

        let latest_snap = self.services.engine.snapshot();
        let still_same_queue = snap.queue_session_id != 0
            && latest_snap.queue_session_id == snap.queue_session_id
            && latest_snap.queue_version == snap.queue_version;
        if still_same_queue {
            self.services
                .set_active_stash(Some(summary.id), snap.queue_session_id, true);
            if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
                *slot = None;
            }
            let state = PlaybackStateRow {
                queue: snap.queue.to_vec(),
                current_index: snap.queue_index.unwrap_or(0),
                position_ms: snap.position_ms,
                shuffle: snap.shuffle,
                repeat: snap.repeat,
                volume: snap.volume,
                updated_at: ts,
                active_stash_id: Some(summary.id),
            };
            let s = self.services.clone();
            self.run(async move { s.library.save_playback_state(state).await })
                .await?;
        }
        Ok(QueueStashItem {
            summary,
            is_active: still_same_queue,
        })
    }

    /// 切换至指定的命名队列暂存：
    /// 1. 先加载并校验目标暂存（若不存在或曲目已全部失效则报错且绝不破坏当前队列）；
    /// 2. 切走前自动回写旧活跃暂存书签，或按 `stash_current_as` 保存当前未命名队列，
    ///    否则将非空未保存队列放入单槽内存缓冲以支持一键补存；
    /// 3. 通过 `EngineCommand::RestoreQueue` 原样恢复精确播放顺序、游标、进度、随机与循环模式。
    pub async fn switch_queue_stash(
        &self,
        id: i64,
        auto_play: bool,
        stash_current_as: Option<String>,
    ) -> Result<SwitchQueueStashResult> {
        self.ensure_not_spatial_member()?;
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;

        let s = self.services.clone();
        let target = self
            .run(async move { s.library.get_queue_stash(id).await })
            .await?
            .ok_or_else(|| LekisError::not_found(format!("queue stash {id} not found")))?;
        if target.queue.is_empty() {
            return Err(LekisError::invalid(
                "该队列暂存中的曲目已全部从资料库移除，无法恢复",
            ));
        }

        let snap = self.services.engine.snapshot();
        let prev_active_id = self.services.matching_active_stash_id(&snap);

        // 幂等快路径：目标已是当前活跃暂存且队列非空，同步书签并按需续播。
        if prev_active_id == Some(id) && !snap.queue.is_empty() {
            let ts = now_ms();
            let state = PlaybackStateRow {
                queue: snap.queue.to_vec(),
                current_index: snap.queue_index.unwrap_or(0),
                position_ms: snap.position_ms,
                shuffle: snap.shuffle,
                repeat: snap.repeat,
                volume: snap.volume,
                updated_at: ts,
                active_stash_id: Some(id),
            };
            let s = self.services.clone();
            let summary = self
                .run(async move {
                    s.library.save_playback_state_and_sync_stash(state).await?;
                    s.library.get_queue_stash_summary(id).await
                })
                .await?
                .ok_or_else(|| LekisError::not_found(format!("queue stash {id} not found")))?;
            if auto_play && snap.state != PlaybackState::Playing {
                self.services.engine.send(EngineCommand::Play)?;
            }
            return Ok(SwitchQueueStashResult {
                stash: QueueStashItem {
                    summary,
                    is_active: true,
                },
                dropped_missing_tracks: 0,
                has_previous_unsaved: false,
            });
        }

        // 切走前保护旧队列（活跃暂存自动回写书签；未保存队列按需落盘或进单槽缓冲）。
        let flush_ts = now_ms();
        let mut has_previous_unsaved = false;
        if !snap.queue.is_empty() {
            if let Some(prev_id) = prev_active_id {
                let prev_input = QueueStashWriteInput {
                    queue: snap.queue.to_vec(),
                    current_index: snap.queue_index.unwrap_or(0),
                    position_ms: snap.position_ms,
                    shuffle: snap.shuffle,
                    repeat: snap.repeat,
                    now_ms: flush_ts,
                };
                let s = self.services.clone();
                let _ = self
                    .run(async move {
                        s.library
                            .update_queue_stash_state(prev_id, prev_input)
                            .await
                    })
                    .await?;
                if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
                    *slot = None;
                }
            } else if let Some(stash_name) = stash_current_as
                .as_deref()
                .map(str::trim)
                .filter(|n| !n.is_empty())
                .map(str::to_string)
            {
                let prev_input = QueueStashWriteInput {
                    queue: snap.queue.to_vec(),
                    current_index: snap.queue_index.unwrap_or(0),
                    position_ms: snap.position_ms,
                    shuffle: snap.shuffle,
                    repeat: snap.repeat,
                    now_ms: flush_ts,
                };
                let s = self.services.clone();
                self.run(async move { s.library.create_queue_stash(stash_name, prev_input).await })
                    .await?;
                if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
                    *slot = None;
                }
            } else if has_persistable_playable(&snap.queue) {
                let outgoing = PlaybackStateRow {
                    queue: snap.queue.to_vec(),
                    current_index: snap.queue_index.unwrap_or(0),
                    position_ms: snap.position_ms,
                    shuffle: snap.shuffle,
                    repeat: snap.repeat,
                    volume: snap.volume,
                    updated_at: flush_ts,
                    active_stash_id: None,
                };
                if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
                    *slot = Some(outgoing);
                    has_previous_unsaved = true;
                }
            } else if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
                *slot = None;
            }
        } else if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
            *slot = None;
        }

        // 原样恢复目标队列与精确毫秒进度（不重新洗牌，独占模式下无 0:00 漏声）。
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        let smart_ids = if target.shuffle == ShuffleMode::Smart {
            Some(target.queue.clone())
        } else {
            None
        };
        let engine = &self.services.engine;
        let snap_rx = engine.subscribe();
        let prev_version = snap_rx.borrow().queue_version;
        let target_session_id = engine.alloc_queue_session_id();
        // 必须在发送 `RestoreQueue` 前将绑定切到目标暂存及唯一预分配 `queue_session_id`，
        // 即使收件箱中已有并发 `SetQueue` 先一步落地，其 `queue_session_id` 也绝不会命中 `target_session_id`。
        let binding_before_send =
            self.services
                .set_active_stash(Some(id), target_session_id, false);
        if let Err(err) = engine.send(EngineCommand::RestoreQueue {
            tracks: target.queue.clone(),
            start: target.current_index as usize,
            shuffle: Some(target.shuffle),
            repeat: Some(target.repeat),
            start_paused: !auto_play,
            initial_position_ms: (target.position_ms > 0).then_some(target.position_ms),
            preserve_current_if_same: false,
            queue_session_id: Some(target_session_id),
        }) {
            self.services.rollback_active_stash_if(
                Some(id),
                target_session_id,
                binding_before_send,
            );
            return Err(err);
        }
        // 引擎会在进入音频解析前立即发布新队列快照，等待目标 `queue_session_id` 落地；
        // 仅在真正观测到 `target_session_id` 时推进 `applied = true`，超时则保持 `applied = false`
        //（待首次匹配快照自动晋升），避免慢 `close_session()` 超出 2s 时把在途暂存误解绑。
        let still_bound = self
            .wait_and_finalize_restored_stash(
                snap_rx,
                prev_version,
                Some(id),
                target_session_id,
                std::time::Duration::from_secs(2),
            )
            .await?;
        if let Some(ids) = smart_ids {
            let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
            let _ = engine.send(EngineCommand::QueryQueueVersion(ver_tx));
            self.refresh_smart_shuffle_hints_for(ids, false, gen, ver_rx);
        }
        // 确保切换后的目标暂存时间戳严格晚于刚回写的旧暂存，在同毫秒内也能排到首位。
        let touch_ts = now_ms().max(flush_ts.saturating_add(1));
        let s = self.services.clone();
        let summary = if still_bound {
            let state = PlaybackStateRow {
                queue: target.queue,
                current_index: target.current_index,
                position_ms: target.position_ms,
                shuffle: target.shuffle,
                repeat: target.repeat,
                volume: snap.volume,
                updated_at: touch_ts,
                active_stash_id: Some(id),
            };
            self.run(async move {
                s.library.save_playback_state_and_sync_stash(state).await?;
                s.library.get_queue_stash_summary(id).await
            })
            .await?
            .ok_or_else(|| LekisError::not_found(format!("queue stash {id} not found")))?
        } else {
            self.run(async move { s.library.get_queue_stash_summary(id).await })
                .await?
                .ok_or_else(|| LekisError::not_found(format!("queue stash {id} not found")))?
        };

        Ok(SwitchQueueStashResult {
            stash: QueueStashItem {
                summary,
                is_active: still_bound,
            },
            dropped_missing_tracks: target.dropped_missing_tracks,
            has_previous_unsaved,
        })
    }

    /// 将上一次切换暂存时被替换的未保存队列补存为一条命名暂存（不改变当前正在播放的队列）。
    pub async fn stash_last_replaced_queue(&self, name: String) -> Result<QueueStashItem> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        let saved = self
            .services
            .last_unsaved_queue
            .lock()
            .ok()
            .and_then(|slot| slot.clone())
            .ok_or_else(|| LekisError::not_found("没有可补存的上一次临时队列"))?;
        let input = QueueStashWriteInput {
            queue: saved.queue,
            current_index: saved.current_index,
            position_ms: saved.position_ms,
            shuffle: saved.shuffle,
            repeat: saved.repeat,
            now_ms: now_ms(),
        };
        let s = self.services.clone();
        let summary = self
            .run(async move { s.library.create_queue_stash(name, input).await })
            .await?;
        if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
            *slot = None;
        }
        Ok(QueueStashItem {
            summary,
            is_active: false,
        })
    }

    /// 开启一条全新的空白队列：若当前绑定了活跃暂存则先回写书签；否则若提供 `stash_current_as`
    /// 则先将当前队列另存为新暂存；随后解绑并清空当前播放队列。
    pub async fn start_new_queue(
        &self,
        stash_current_as: Option<String>,
    ) -> Result<Option<QueueStashItem>> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let snap = self.services.engine.snapshot();
        let prev_active_id = self.services.matching_active_stash_id(&snap);
        let ts = now_ms();
        let mut created = None;

        if !snap.queue.is_empty() {
            if let Some(prev_id) = prev_active_id {
                let prev_input = QueueStashWriteInput {
                    queue: snap.queue.to_vec(),
                    current_index: snap.queue_index.unwrap_or(0),
                    position_ms: snap.position_ms,
                    shuffle: snap.shuffle,
                    repeat: snap.repeat,
                    now_ms: ts,
                };
                let s = self.services.clone();
                let _ = self
                    .run(async move {
                        s.library
                            .update_queue_stash_state(prev_id, prev_input)
                            .await
                    })
                    .await?;
            } else if let Some(stash_name) = stash_current_as
                .as_deref()
                .map(str::trim)
                .filter(|n| !n.is_empty())
                .map(str::to_string)
            {
                let prev_input = QueueStashWriteInput {
                    queue: snap.queue.to_vec(),
                    current_index: snap.queue_index.unwrap_or(0),
                    position_ms: snap.position_ms,
                    shuffle: snap.shuffle,
                    repeat: snap.repeat,
                    now_ms: ts,
                };
                let s = self.services.clone();
                let summary = self
                    .run(async move { s.library.create_queue_stash(stash_name, prev_input).await })
                    .await?;
                created = Some(QueueStashItem {
                    summary,
                    is_active: false,
                });
            }
        }

        self.services.set_active_stash(None, 0, false);
        if let Ok(mut slot) = self.services.last_unsaved_queue.lock() {
            *slot = None;
        }
        let mut snap_rx = self.services.engine.subscribe();
        let prev_version = snap_rx.borrow().queue_version;
        self.services.engine.send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })?;
        if !snap.queue.is_empty() {
            let _ = self
                .run(async move {
                    let _ = tokio::time::timeout(
                        std::time::Duration::from_secs(2),
                        snap_rx.wait_for(|s| s.queue_len == 0 && s.queue_version > prev_version),
                    )
                    .await;
                    Ok(())
                })
                .await;
        }
        let s = self.services.clone();
        self.run(async move { s.library.clear_playback_state().await })
            .await?;
        Ok(created)
    }

    /// 重命名指定的队列暂存。
    pub async fn rename_queue_stash(&self, id: i64, name: String) -> Result<QueueStashItem> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let ts = now_ms();
        let s = self.services.clone();
        let summary = self
            .run(async move { s.library.rename_queue_stash(id, name, ts).await })
            .await?;
        let is_active = self.services.active_stash_id() == Some(id);
        Ok(QueueStashItem { summary, is_active })
    }

    /// 删除指定的队列暂存；若删除的是当前活跃暂存则解除绑定而不中断当前播放。
    pub async fn delete_queue_stash(&self, id: i64) -> Result<()> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let s = self.services.clone();
        self.run(async move { s.library.delete_queue_stash(id).await })
            .await?;
        self.services.clear_active_stash_if(id);
        Ok(())
    }
}
