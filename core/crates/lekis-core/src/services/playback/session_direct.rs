//! 会话持久化恢复、播放历史、听歌上报（Scrobble）与本地/远端文件直接起播。

use super::PlaybackService;
use crate::{
    podcast, radio,
    runtime::op_json,
    scrobble::{ScrobbleSettings, ScrobbleSettingsInput, ScrobbleStatus},
    sync_engine,
};
use lekis_library::PlaybackStateRow;
use lekis_playback::{EngineCommand, VfsProvider as _};
use lekis_types::*;

impl PlaybackService {
    /// 保存当前播放会话：队列、游标、进度、随机 / 循环模式和音量。
    ///
    /// 队列为空时清除旧记录。这是给 App 在暂停、跳转、队列变化和退到后台时调用的；
    /// 播放中由 App 节流调用，不要每个进度 tick 都写库。
    pub async fn save_playback_state(&self) -> Result<()> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let snap = self.services.engine.snapshot();
        // SRC-12：正在播的是播客单集时顺带记住进度（失败不影响会话保存）。
        if let Err(e) = podcast::save_progress(&self.handle, &self.services, &snap).await {
            tracing::debug!(target: "core::podcast", error = %e.message, "save podcast progress failed");
        }
        let s = self.services.clone();
        if snap.queue.is_empty() {
            if !self.services.detach_active_stash_on_empty_save(&snap) {
                return Ok(());
            }
            return self
                .run(async move { s.library.clear_playback_state().await })
                .await;
        }
        let active_stash_id = self.services.matching_active_stash_id(&snap);
        let state = PlaybackStateRow {
            queue: snap.queue.to_vec(),
            current_index: snap.queue_index.unwrap_or(0),
            position_ms: snap.position_ms,
            shuffle: snap.shuffle,
            repeat: snap.repeat,
            volume: snap.volume,
            updated_at: now_ms(),
            active_stash_id,
        };
        self.run(async move { s.library.save_playback_state_and_sync_stash(state).await })
            .await
    }

    /// 上次保存的播放会话（不恢复、不自动播放）。
    pub async fn playback_state(&self) -> Result<Option<PlaybackStateRow>> {
        let s = self.services.clone();
        self.run(async move { s.library.load_playback_state().await })
            .await
    }

    /// 清除保存的播放会话。
    pub async fn clear_playback_state(&self) -> Result<()> {
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        self.services.set_active_stash(None, 0, false);
        let s = self.services.clone();
        self.run(async move { s.library.clear_playback_state().await })
            .await
    }

    /// 恢复上次的播放会话：队列、游标、进度、模式和音量。
    ///
    /// 默认暂停在保存的位置；若开启了 [`crate::settings::AUTO_PLAY_ON_STARTUP`]，
    /// 则在定位到保存进度并还原音量后自动继续播放。
    /// 返回是否恢复出了队列。曲目已被删除时由资料库过滤并修正游标；
    /// 队列全部失效时返回 `false`，不会自动开始播放。
    pub async fn restore_playback_state(&self) -> Result<bool> {
        // 先确保启动期核心播放设置（ReplayGain / DoP / Gapless / Crossfade / EQ）已应用完毕，再恢复队列。
        let s_ready = self.services.clone();
        self.run(async move {
            s_ready.wait_playback_settings_ready().await;
            Ok(())
        })
        .await?;
        let _op_guard = self.services.stash_op_lock.lock().await;
        self.services.drain_pending_stash_flushes().await;
        let s = self.services.clone();
        let (state, auto_play) = self
            .run(async move {
                let state = s.library.load_playback_state().await?;
                let auto_play = s
                    .library
                    .get_setting(crate::settings::AUTO_PLAY_ON_STARTUP)
                    .await
                    .ok()
                    .flatten()
                    .is_some_and(|v| {
                        let trimmed = v.trim();
                        trimmed.eq_ignore_ascii_case("true") || trimmed == "1"
                    });
                Ok::<_, LekisError>((state, auto_play))
            })
            .await?;
        let Some(state) = state else {
            return Ok(false);
        };
        let engine = &self.services.engine;
        let mut snap_rx = engine.subscribe();
        let prev_version = snap_rx.borrow().queue_version;
        let target_session_id = engine.alloc_queue_session_id();
        let normalized_stash_id = state.active_stash_id.filter(|&v| v > 0);
        let bound_session_id = if normalized_stash_id.is_some() {
            target_session_id
        } else {
            0
        };
        let prev_binding =
            self.services
                .set_active_stash(normalized_stash_id, bound_session_id, false);
        let gen = self
            .services
            .smart_shuffle_gen
            .fetch_add(1, std::sync::atomic::Ordering::AcqRel)
            + 1;
        let smart_ids = if state.shuffle == ShuffleMode::Smart && !state.queue.is_empty() {
            Some(state.queue.clone())
        } else {
            None
        };
        // 先还原目标音量，再以 `start_paused` / `initial_position_ms` 原子恢复队列：
        // 解码器会在输出流启动前完成预定位，且 `auto_play == false` 时在推入任何样本前暂停输出流，
        // 彻底杜绝 0:00 满音量漏声（含独占比特完美模式）。
        if let Err(err) = engine.send(EngineCommand::SetVolume(state.volume)) {
            self.services.rollback_active_stash_if(
                normalized_stash_id,
                bound_session_id,
                prev_binding,
            );
            return Err(err);
        }
        if let Err(err) = engine.send(EngineCommand::RestoreQueue {
            tracks: state.queue,
            start: state.current_index as usize,
            shuffle: Some(state.shuffle),
            repeat: Some(state.repeat),
            start_paused: !auto_play,
            initial_position_ms: (state.position_ms > 0).then_some(state.position_ms),
            preserve_current_if_same: false,
            queue_session_id: Some(target_session_id),
        }) {
            self.services.rollback_active_stash_if(
                normalized_stash_id,
                bound_session_id,
                prev_binding,
            );
            return Err(err);
        }
        // 等待引擎在进入音频解析前发布本次恢复的 `queue_session_id`，
        // 确保返回后 `active_queue_stash_id()` 与 `playback_snapshot()` 立即一致。
        let s_wait = self.services.clone();
        self.run(async move {
            let _ = tokio::time::timeout(
                std::time::Duration::from_secs(2),
                snap_rx.wait_for(|s| {
                    s.queue_session_id == target_session_id
                        || (s.queue_version > prev_version
                            && normalized_stash_id.is_none_or(|id| {
                                !s_wait.is_active_stash_target(id, target_session_id)
                            }))
                }),
            )
            .await;
            Ok(())
        })
        .await?;
        if let Some(stash_id) = normalized_stash_id {
            let _ = self
                .services
                .mark_active_stash_applied(stash_id, target_session_id);
        }
        if let Some(ids) = smart_ids {
            // 仅缓存智能随机提示供后续切歌/重新洗牌使用，绝不重排刚恢复的队列顺序与游标。
            let (ver_tx, ver_rx) = tokio::sync::oneshot::channel();
            let _ = engine.send(EngineCommand::QueryQueueVersion(ver_tx));
            self.refresh_smart_shuffle_hints_for(ids, false, gen, ver_rx);
        }
        Ok(true)
    }

    /// 记一次播放（DIS-06；scrobble 判定也用这条记录）。
    ///
    /// 电台只更新最近播放时间，不写曲目播放统计，也不产生 scrobble。
    pub async fn record_play(&self, id: TrackId, ms_played: u64) -> Result<()> {
        // 播客单集的进度由 save_playback_state 写回，不进曲目播放统计；
        // 远端曲目的播放记在控制端。
        if PodcastEpisodeId::from_track_id(id).is_some()
            || ConnectMediaId::from_track_id(id).is_some()
        {
            return Ok(());
        }
        if let Some(station_id) = RadioStationId::from_track_id(id) {
            let s = self.services.clone();
            self.run(async move {
                s.library
                    .radio_mark_played(station_id, radio::played_at_now())
                    .await
            })
            .await?;
            self.services.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            return Ok(());
        }
        let s = self.services.clone();
        self.run(async move {
            let track = s.library.get_track(id).await?;
            let started_at = now_ms();
            s.library
                .record_play(
                    track.uid.clone(),
                    s.device_id.0.clone(),
                    ms_played,
                    started_at,
                )
                .await?;
            let op = sync_engine::play_event_op(
                &s.clock,
                &track.uid.0,
                &s.device_id.0,
                started_at,
                ms_played as i64,
                true,
            );
            let _ = s
                .library
                .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                .await;
            Ok(())
        })
        .await
    }

    /// 从播放历史（最近播放与播放记录）中移除单首曲目，不影响收藏与评分。
    pub async fn remove_play_history_track(&self, id: TrackId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let _ = s.library.remove_play_history_track(id).await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            Ok(())
        })
        .await
    }

    /// 清空全部播放历史（最近播放与播放记录），不影响收藏、评分与歌单。
    pub async fn clear_play_history(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let _ = s.library.clear_play_history().await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::UserState,
            });
            Ok(())
        })
        .await
    }

    /// 当前上报设置（不含明文凭据）。
    pub fn scrobble_settings(&self) -> ScrobbleSettings {
        self.services.scrobble.settings()
    }

    /// 已保存的上报设置：`None` 字段保留原凭据，`Some("")` 删除，`Some(v)` 覆盖。
    pub async fn set_scrobble_settings(
        &self,
        input: ScrobbleSettingsInput,
    ) -> Result<ScrobbleSettings> {
        let s = self.services.clone();
        self.run(async move { s.scrobble.update(input).await })
            .await
    }

    /// 上报状态：是否配置完整、队列条数、最近错误 / 成功时间。
    pub fn scrobble_status(&self) -> ScrobbleStatus {
        self.services.scrobble.status()
    }

    /// 测试连接（只读接口，不会产生 scrobble / now-playing）。
    pub async fn test_scrobble(&self) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.scrobble.test().await }).await
    }

    /// 桌面端直接拖入本地音频文件或文件夹立即播放（不强制入库），返回成功加入队列的曲目数。
    pub async fn play_local_files(&self, paths: Vec<String>) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let audio_files = collect_dropped_audio_files(&paths);
            if audio_files.is_empty() {
                return Err(LekisError::invalid("未在拖入内容中找到可播放的音频文件"));
            }
            let mut track_ids = Vec::with_capacity(audio_files.len());
            for path in audio_files {
                let path_str = path.to_string_lossy().into_owned();
                let fallback_title = path
                    .file_stem()
                    .and_then(|s| s.to_str())
                    .unwrap_or("Local Audio")
                    .to_string();
                let (title, artist, album, duration_ms) =
                    match lekis_scanner::tags::read_tags_from_path(&path) {
                        Ok(tags) => (
                            if tags.title.trim().is_empty() {
                                fallback_title
                            } else {
                                tags.title
                            },
                            if tags.artists.is_empty() {
                                "Local File".to_string()
                            } else {
                                tags.artists.join(" / ")
                            },
                            tags.album,
                            tags.duration_ms,
                        ),
                        Err(_) => (fallback_title, "Local File".to_string(), None, 0),
                    };
                let tid = s.resolver.connect().insert_with_kind(
                    crate::connect::media::RemoteMedia {
                        location: crate::connect::media::RemoteLocation::CachedFile {
                            path: path_str.clone(),
                        },
                        via: crate::connect::protocol::MediaVia::Library,
                        track: crate::connect::protocol::TrackRef {
                            uid: format!("drop:{path_str}"),
                            mbid: None,
                            title,
                            artist,
                            album,
                            duration_ms,
                            files: Vec::new(),
                            stream_url: None,
                        },
                    },
                    lekis_types::EphemeralMediaKind::DroppedFile,
                );
                track_ids.push(tid);
            }
            let count = track_ids.len() as u32;
            s.replace_queue(track_ids, 0)?;
            Ok(count)
        })
        .await
    }

    /// 直接流式播放文件系统音源（WebDAV / SMB / NFS / SFTP / 本地）中的指定相对路径列表，
    /// 无需先全量扫描入库；已入库文件优先复用库内曲目 ID，其余按 VFS Range 直接起播。
    pub async fn play_source_files(
        &self,
        source_id: SourceId,
        paths: Vec<String>,
        start_index: u32,
    ) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let source = s.library.get_source(source_id).await?;
            if !source.kind.is_filesystem() {
                return Err(LekisError::unsupported("当前音源不支持按路径直接播放"));
            }
            if !source.enabled {
                return Err(LekisError::unsupported(format!(
                    "音源「{}」已停用",
                    source.name
                )));
            }
            // 预热实例注入的 VFS（即使跳过此步，解码线程也会经 `CoreVfsProvider` 自动懒打开）。
            let _ = s.vfs_provider.get_vfs(source_id).await?;

            let mut valid_paths: Vec<lekis_vfs::VfsPath> = Vec::with_capacity(paths.len());
            let mut mapped_start: usize = 0;
            for (idx, raw) in paths.into_iter().enumerate() {
                let trimmed = raw.trim().replace('\\', "/");
                let trimmed = trimmed.trim_matches('/');
                let Some(vfs_path) = lekis_vfs::VfsPath::parse(trimmed) else {
                    continue;
                };
                if vfs_path.is_root() || !lekis_vfs::is_audio_file(&vfs_path) {
                    continue;
                }
                if idx == start_index as usize {
                    mapped_start = valid_paths.len();
                }
                valid_paths.push(vfs_path);
            }
            if valid_paths.is_empty() {
                return Err(LekisError::invalid("未找到可播放的音频文件"));
            }

            let path_strings: Vec<String> =
                valid_paths.iter().map(|p| p.as_str().to_string()).collect();
            let existing = s
                .library
                .find_track_ids_by_paths(source_id, path_strings)
                .await
                .unwrap_or_default();

            let mut track_ids = Vec::with_capacity(valid_paths.len());
            for vfs_path in valid_paths {
                let path_str = vfs_path.as_str().to_string();
                if let Some(&tid) = existing.get(&path_str) {
                    track_ids.push(tid);
                    continue;
                }
                let fallback = lekis_scanner::tags::tags_from_file_name(&vfs_path);
                let title = if fallback.title.trim().is_empty() {
                    vfs_path.file_name().unwrap_or("Audio").to_string()
                } else {
                    fallback.title
                };
                let artist = if fallback.artists.is_empty() {
                    source.name.clone()
                } else {
                    fallback.artists.join(" / ")
                };
                let tid = s.resolver.connect().insert_with_kind(
                    crate::connect::media::RemoteMedia {
                        location: crate::connect::media::RemoteLocation::Vfs {
                            source_id,
                            path: path_str.clone(),
                        },
                        via: crate::connect::protocol::MediaVia::SameSource,
                        track: crate::connect::protocol::TrackRef {
                            uid: format!("vfs:{}:{path_str}", source_id.0),
                            mbid: None,
                            title,
                            artist,
                            album: fallback.album,
                            duration_ms: 0,
                            files: Vec::new(),
                            stream_url: None,
                        },
                    },
                    lekis_types::EphemeralMediaKind::UnindexedVfs,
                );
                track_ids.push(tid);
            }

            let count = track_ids.len() as u32;
            let start = mapped_start.min(track_ids.len().saturating_sub(1));
            s.replace_queue(track_ids, start)?;
            Ok(count)
        })
        .await
    }

    /// 直接试听曲目在指定音源与路径下的具体文件副本（用于「重复歌曲」页核对不同副本的真实音频）。
    ///
    /// 绕过统一资料库的自动选源与离线/流媒体缓存，直接按 VFS 读取 `(source_id, path)`；
    /// 非文件系统音源或缺少路径时回退为按 `track_id` 常规播放。
    pub async fn play_track_copy(
        &self,
        track_id: TrackId,
        source_id: Option<SourceId>,
        path: String,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let trimmed = path.trim().replace('\\', "/");
            let trimmed = trimmed.trim_matches('/').to_string();

            if let (Some(sid), false) = (source_id, trimmed.is_empty()) {
                if let Ok(source) = s.library.get_source(sid).await {
                    if source.kind.is_filesystem() {
                        if !source.enabled {
                            return Err(LekisError::unsupported(format!(
                                "音源「{}」已停用",
                                source.name
                            )));
                        }
                        // 预热实例注入的 VFS（即使绕过 Resolver::media_source，解码线程也会通过 CoreVfsProvider 获取）。
                        let _ = s.vfs_provider.get_vfs(sid).await?;
                        let vfs_path = lekis_vfs::VfsPath::parse(&trimmed).ok_or_else(|| {
                            LekisError::invalid(format!("无效的音频文件路径：{trimmed}"))
                        })?;
                        if vfs_path.is_root() {
                            return Err(LekisError::invalid("音频文件路径不能为空"));
                        }

                        let meta = s.library.get_track(track_id).await.ok();
                        let fallback = lekis_scanner::tags::tags_from_file_name(&vfs_path);
                        let file_name = vfs_path.file_name().unwrap_or("Audio").to_string();
                        let title = meta
                            .as_ref()
                            .map(|t| t.title.trim())
                            .filter(|t| !t.is_empty())
                            .map(str::to_string)
                            .or_else(|| {
                                let t = fallback.title.trim();
                                (!t.is_empty()).then(|| t.to_string())
                            })
                            .unwrap_or_else(|| file_name.clone());
                        let artist = meta
                            .as_ref()
                            .map(|t| {
                                t.artists
                                    .iter()
                                    .map(|a| a.name.trim())
                                    .filter(|a| !a.is_empty())
                                    .collect::<Vec<_>>()
                                    .join(" / ")
                            })
                            .filter(|a| !a.is_empty())
                            .or_else(|| {
                                (!fallback.artists.is_empty()).then(|| fallback.artists.join(" / "))
                            })
                            .unwrap_or_else(|| source.name.clone());
                        let album = meta
                            .as_ref()
                            .and_then(|t| t.album_title.clone())
                            .filter(|a| !a.trim().is_empty())
                            .or(fallback.album);
                        let duration_ms = meta.as_ref().map(|t| t.duration_ms).unwrap_or(0);

                        let copy_tid = s.resolver.connect().insert_with_kind(
                            crate::connect::media::RemoteMedia {
                                location: crate::connect::media::RemoteLocation::Vfs {
                                    source_id: sid,
                                    path: vfs_path.as_str().to_string(),
                                },
                                via: crate::connect::protocol::MediaVia::SameSource,
                                track: crate::connect::protocol::TrackRef {
                                    uid: format!(
                                        "copy:{}:{}:{}",
                                        track_id.0,
                                        sid.0,
                                        vfs_path.as_str()
                                    ),
                                    mbid: None,
                                    title,
                                    artist,
                                    album,
                                    duration_ms,
                                    files: Vec::new(),
                                    stream_url: None,
                                },
                            },
                            lekis_types::EphemeralMediaKind::TrackCopy,
                        );
                        s.replace_queue(vec![copy_tid], 0)?;
                        return Ok(());
                    }
                }
            }

            s.replace_queue(vec![track_id], 0)?;
            Ok(())
        })
        .await
    }
}

fn collect_dropped_audio_files(paths: &[String]) -> Vec<std::path::PathBuf> {
    const EXTS: &[&str] = &[
        "flac", "mp3", "m4a", "aac", "alac", "ogg", "oga", "opus", "wav", "aiff", "aif", "ape",
        "wv", "tta", "dsf", "dff", "wma", "mka",
    ];
    fn walk(dir: &std::path::Path, depth: u8, out: &mut Vec<std::path::PathBuf>) {
        if depth > 6 || out.len() >= 1000 {
            return;
        }
        let Ok(entries) = std::fs::read_dir(dir) else {
            return;
        };
        let mut children: Vec<std::path::PathBuf> =
            entries.filter_map(|e| e.ok().map(|e| e.path())).collect();
        children.sort();
        for child in children {
            if out.len() >= 1000 {
                break;
            }
            if child.is_dir() {
                walk(&child, depth + 1, out);
            } else if child.is_file() {
                let is_audio = child
                    .extension()
                    .and_then(|e| e.to_str())
                    .is_some_and(|ext| EXTS.contains(&ext.to_ascii_lowercase().as_str()));
                if is_audio {
                    out.push(child);
                }
            }
        }
    }
    let mut out = Vec::new();
    for raw in paths {
        let p = std::path::PathBuf::from(raw.trim());
        if p.is_dir() {
            walk(&p, 0, &mut out);
        } else if p.is_file() {
            let is_audio = p
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|ext| EXTS.contains(&ext.to_ascii_lowercase().as_str()));
            if is_audio {
                out.push(p);
            }
        }
    }
    out
}
