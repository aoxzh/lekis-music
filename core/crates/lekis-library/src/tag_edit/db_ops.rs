//! 标签覆盖层数据库操作、本地文件解析与写回后基础曲目表同步。

use super::file_io::{read_file_tags, restore_tags_with_backup, write_tags_with_backup};
use super::{
    set_tag_backup_dir, BatchTagWriteItem, LocalTagTarget, TagWriteResult, FIELDS, MAX_FIELD_CHARS,
};
use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{now_ms, LekisError, Result, TrackId, TrackTagOverrides};
use rusqlite::{params, OptionalExtension};
use std::path::{Component, Path, PathBuf};

impl Library {
    /// 设置标签写回备份存放目录（转发给 [`set_tag_backup_dir`]，供核心初始化使用）。
    pub fn set_tag_backup_dir(dir: PathBuf) {
        set_tag_backup_dir(dir);
    }

    /// 读取数据库里的手工标签覆盖层；没有覆盖层时返回 `None`。
    pub async fn track_tag_overrides(&self, id: TrackId) -> Result<Option<TrackTagOverrides>> {
        self.read(move |c| {
            let row: Option<Option<String>> = c
                .query_row(
                    "SELECT tag_overrides_json FROM track WHERE id = ?1",
                    params![id.0],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            let Some(json) = row else {
                return Err(LekisError::not_found(format!("track {id}")));
            };
            match json {
                Some(json) => serde_json::from_str(&json)
                    .map(Some)
                    .map_err(|e| LekisError::internal(format!("parse tag overrides: {e}"))),
                None => Ok(None),
            }
        })
        .await
    }

    /// 保存手工标签覆盖层（只改数据库，不碰文件）。
    pub async fn set_track_tag_overrides(
        &self,
        id: TrackId,
        fields: TrackTagOverrides,
    ) -> Result<()> {
        let fields = normalize_overrides(fields)?;
        self.local_tag_target(id, false).await?;
        let json = if fields.is_empty() {
            None
        } else {
            Some(
                serde_json::to_string(&fields)
                    .map_err(|e| LekisError::internal(format!("serialize tag overrides: {e}")))?,
            )
        };
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let n = tx
                .execute(
                    "UPDATE track SET tag_overrides_json = ?2, updated_at = ?3 WHERE id = ?1",
                    params![id.0, json, now_ms()],
                )
                .db()?;
            if n == 0 {
                return Err(LekisError::not_found(format!("track {id}")));
            }
            crate::browse::refresh_track_index(&tx, id.0)?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 从目录侧车（`.lekis-meta.json`）恢复手工标签覆盖层，不要求本地磁盘文件。
    pub async fn apply_sidecar_tag_overrides(
        &self,
        id: TrackId,
        fields: TrackTagOverrides,
    ) -> Result<()> {
        let fields = normalize_overrides(fields)?;
        let json = if fields.is_empty() {
            None
        } else {
            Some(
                serde_json::to_string(&fields)
                    .map_err(|e| LekisError::internal(format!("serialize tag overrides: {e}")))?,
            )
        };
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let n = tx
                .execute(
                    "UPDATE track SET tag_overrides_json = ?2, updated_at = ?3 WHERE id = ?1",
                    params![id.0, json, now_ms()],
                )
                .db()?;
            if n == 0 {
                return Err(LekisError::not_found(format!("track {id}")));
            }
            crate::browse::refresh_track_index(&tx, id.0)?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 清除手工标签覆盖层。文件本身不变。
    pub async fn clear_track_tag_overrides(&self, id: TrackId) -> Result<()> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let n = tx
                .execute(
                    "UPDATE track SET tag_overrides_json = NULL, updated_at = ?2 WHERE id = ?1",
                    params![id.0, now_ms()],
                )
                .db()?;
            if n == 0 {
                return Err(LekisError::not_found(format!("track {id}")));
            }
            crate::browse::refresh_track_index(&tx, id.0)?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 读取本地音频文件里现有的标签（不读覆盖层）。
    pub async fn read_track_file_tags(&self, id: TrackId) -> Result<TrackTagOverrides> {
        let target = self.local_tag_target(id, false).await?;
        tokio::task::spawn_blocking(move || read_file_tags(&target.path))
            .await
            .map_err(|e| LekisError::internal(format!("tag read task failed: {e}")))?
    }

    /// 把当前覆盖层写回本地音频文件。
    pub async fn write_track_tags(&self, id: TrackId) -> Result<TagWriteResult> {
        let target = self.local_tag_target(id, true).await?;
        let overrides = self
            .track_tag_overrides(id)
            .await?
            .ok_or_else(|| LekisError::invalid("这首歌还没有标签覆盖，请先保存到资料库"))?;
        if overrides.is_empty() {
            return Err(LekisError::invalid(
                "这首歌还没有标签覆盖，请先保存到资料库",
            ));
        }
        let path = target.path.clone();
        let file_path = path.to_string_lossy().into_owned();
        let fields: Vec<String> = FIELDS
            .iter()
            .filter(|field| field.is_set(&overrides))
            .map(|field| field.key().to_owned())
            .collect();
        let written =
            tokio::task::spawn_blocking(move || write_tags_with_backup(&path, &overrides))
                .await
                .map_err(|e| LekisError::internal(format!("tag write task failed: {e}")))??;
        self.sync_written_file_and_base_tags(
            id,
            target.file_id,
            written.file_size,
            written.file_mtime_ms,
            written.current_tags,
        )
        .await;
        Ok(TagWriteResult {
            track_id: id,
            file_path,
            backup_path: written.backup_path,
            fields,
        })
    }

    /// 从标签备份恢复上一份原标签。
    pub async fn restore_track_tags(&self, id: TrackId) -> Result<TagWriteResult> {
        let target = self.local_tag_target(id, true).await?;
        let path = target.path.clone();
        let file_path = path.to_string_lossy().into_owned();
        let fields: Vec<String> = FIELDS.iter().map(|field| field.key().to_owned()).collect();
        let restored = tokio::task::spawn_blocking(move || restore_tags_with_backup(&path))
            .await
            .map_err(|e| LekisError::internal(format!("tag restore task failed: {e}")))??;
        self.sync_written_file_and_base_tags(
            id,
            target.file_id,
            restored.file_size,
            restored.file_mtime_ms,
            restored.current_tags,
        )
        .await;
        self.clear_track_tag_overrides(id).await?;
        Ok(TagWriteResult {
            track_id: id,
            file_path,
            backup_path: restored.backup_path,
            fields,
        })
    }

    /// 批量写回。逐项返回结果，一首失败不会中断后面的曲目。
    pub async fn batch_write_track_tags(
        &self,
        ids: Vec<TrackId>,
    ) -> Result<Vec<BatchTagWriteItem>> {
        let mut out = Vec::with_capacity(ids.len());
        for id in ids {
            match self.write_track_tags(id).await {
                Ok(result) => out.push(BatchTagWriteItem {
                    track_id: id,
                    result: Some(result),
                    error_code: None,
                    error: None,
                }),
                Err(error) => out.push(BatchTagWriteItem {
                    track_id: id,
                    result: None,
                    error_code: Some(error.code),
                    error: Some(error.message),
                }),
            }
        }
        Ok(out)
    }

    async fn local_tag_target(
        &self,
        id: TrackId,
        require_unshared_non_cue: bool,
    ) -> Result<LocalTagTarget> {
        self.read(move |c| {
            let exists: Option<i64> = c
                .query_row("SELECT id FROM track WHERE id = ?1", params![id.0], |r| {
                    r.get(0)
                })
                .optional()
                .db()?;
            if exists.is_none() {
                return Err(LekisError::not_found(format!("track {id}")));
            }

            let row: Option<(String, String, i64, String)> = c
                .query_row(
                    "SELECT s.kind,
                            COALESCE(NULLIF(TRIM(s.root_path), ''), json_extract(s.addresses_json, '$[0]'), ''),
                            f.id, f.path
                     FROM track_file tf
                     JOIN source s ON s.id = tf.source_id
                     JOIN file f ON f.id = tf.file_id
                     WHERE tf.track_id = ?1 AND f.id IS NOT NULL AND s.kind = 'local'
                     ORDER BY tf.quality_score DESC, f.id
                     LIMIT 1",
                    params![id.0],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                )
                .optional()
                .db()?;

            let Some((_kind, root, file_id, relative)) = row else {
                return Err(LekisError::unsupported(
                    "只有本地文件源里的曲目才能编辑标签",
                ));
            };
            if require_unshared_non_cue {
                let (track_count, has_cue): (i64, bool) = c
                    .query_row(
                        "SELECT COUNT(DISTINCT track_id),
                                COALESCE(MAX(CASE WHEN (cue_path IS NOT NULL AND TRIM(cue_path) <> '')
                                                       OR start_ms > 0
                                                       OR end_ms IS NOT NULL
                                                  THEN 1 ELSE 0 END), 0)
                           FROM track_file
                          WHERE file_id = ?1",
                        params![file_id],
                        |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)? != 0)),
                    )
                    .db()?;
                if has_cue {
                    return Err(LekisError::unsupported(format!(
                        "该文件属于 CUE 整轨分轨文件（关联 {track_count} 首曲目），为保护同整轨的其他曲目，不支持直接写回或恢复整轨文件标签（可仅保存资料库覆盖）"
                    )));
                }
                if track_count > 1 {
                    return Err(LekisError::unsupported(format!(
                        "该文件被 {track_count} 首曲目共同引用，为保护其他曲目，不支持直接写回或恢复文件标签（可仅保存资料库覆盖）"
                    )));
                }
            }
            let joined = join_source_path(&root, &relative)?;
            if !joined.exists() {
                return Err(LekisError::not_found(format!(
                    "音频文件不存在：{}",
                    joined.to_string_lossy()
                )));
            }
            Ok(LocalTagTarget {
                file_id,
                path: joined,
            })
        })
        .await
    }

    async fn sync_written_file_and_base_tags(
        &self,
        track_id: TrackId,
        file_id: i64,
        size: u64,
        mtime_ms: i64,
        tags: TrackTagOverrides,
    ) {
        let result = self
            .write(move |c| {
                let tx = c.transaction().db()?;
                let now = now_ms();
                tx.execute(
                    "UPDATE file SET size = ?2, mtime_ms = ?3, content_sig = NULL, last_seen_at = ?4 WHERE id = ?1",
                    params![file_id, size as i64, mtime_ms, now],
                )
                .db()?;

                let existing_title: Option<String> = tx
                    .query_row(
                        "SELECT title FROM track WHERE id = ?1",
                        params![track_id.0],
                        |r| r.get(0),
                    )
                    .optional()
                    .db()?;
                let Some(existing_title) = existing_title else {
                    tx.commit().db()?;
                    return Ok(());
                };

                let title = tags
                    .title
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned)
                    .unwrap_or(existing_title);
                let title_sort = crate::normalize::sort_key(&title);

                let artists: Vec<String> = tags
                    .artist
                    .as_deref()
                    .map(|raw| {
                        raw.split(" / ")
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                            .map(str::to_owned)
                            .collect()
                    })
                    .unwrap_or_default();
                let artist_line = artists.join(" / ");

                let album_artists: Vec<String> = tags
                    .album_artist
                    .as_deref()
                    .map(|raw| {
                        raw.split(" / ")
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                            .map(str::to_owned)
                            .collect()
                    })
                    .unwrap_or_default();
                let album_artist_line = if album_artists.is_empty() {
                    artist_line.clone()
                } else {
                    album_artists.join(" / ")
                };

                let album_id = match tags
                    .album
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    Some(album_title) => {
                        let aid = crate::scanned::upsert_album(
                            &tx,
                            album_title,
                            &album_artist_line,
                            tags.year,
                            now,
                        )?;
                        let aa_list = if album_artists.is_empty() {
                            &artists
                        } else {
                            &album_artists
                        };
                        for (pos, name) in aa_list.iter().enumerate() {
                            let artist_id = crate::scanned::upsert_artist(&tx, name)?;
                            tx.execute(
                                "INSERT OR IGNORE INTO album_artist (album_id, artist_id, position)
                                 VALUES (?1, ?2, ?3)",
                                params![aid, artist_id, pos as i64],
                            )
                            .db()?;
                            crate::browse::ensure_artist_index(&tx, artist_id)?;
                        }
                        crate::browse::ensure_album_index(&tx, Some(aid))?;
                        Some(aid)
                    }
                    None => None,
                };

                tx.execute(
                    "UPDATE track
                     SET title = ?2,
                         title_sort_key = ?3,
                         artist_line = ?4,
                         album_id = ?5,
                         track_no = ?6,
                         disc_no = ?7,
                         year = ?8,
                         composer = ?9,
                         mbid_recording = ?10,
                         updated_at = ?11
                     WHERE id = ?1",
                    params![
                        track_id.0,
                        title,
                        title_sort,
                        artist_line,
                        album_id,
                        tags.track_no,
                        tags.disc_no,
                        tags.year,
                        tags.composer,
                        tags.musicbrainz_track_id,
                        now,
                    ],
                )
                .db()?;

                tx.execute(
                    "DELETE FROM track_artist WHERE track_id = ?1",
                    params![track_id.0],
                )
                .db()?;
                for (pos, name) in artists.iter().enumerate() {
                    let artist_id = crate::scanned::upsert_artist(&tx, name)?;
                    tx.execute(
                        "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
                         VALUES (?1, ?2, 'main', ?3)",
                        params![track_id.0, artist_id, pos as i64],
                    )
                    .db()?;
                    crate::browse::ensure_artist_index(&tx, artist_id)?;
                }

                tx.execute(
                    "DELETE FROM track_genre WHERE track_id = ?1",
                    params![track_id.0],
                )
                .db()?;
                if let Some(raw_genre) = tags.genre.as_deref() {
                    for name in raw_genre
                        .split(';')
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    {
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
                }

                crate::browse::refresh_track_index(&tx, track_id.0)?;
                crate::scanned::sweep_orphans(&tx)?;
                tx.commit().db()?;
                Ok(())
            })
            .await;
        if let Err(error) = result {
            tracing::warn!(
                target: "library",
                file_id,
                error = %error,
                "tag write succeeded but base DB sync failed"
            );
        }
    }
}

/// 规范化用户输入：去空白、空串当 `None`、校验长度 / 数字范围 / NUL。
fn normalize_overrides(mut fields: TrackTagOverrides) -> Result<TrackTagOverrides> {
    fn clean(value: Option<String>) -> Result<Option<String>> {
        let Some(value) = value else { return Ok(None) };
        if value.contains('\0') {
            return Err(LekisError::invalid("标签不能包含 NUL 字符"));
        }
        let value = value.trim().to_owned();
        if value.is_empty() {
            return Ok(None);
        }
        if value.chars().count() > MAX_FIELD_CHARS {
            return Err(LekisError::invalid(format!(
                "标签字段过长（最多 {MAX_FIELD_CHARS} 个字符）"
            )));
        }
        Ok(Some(value))
    }

    fields.title = clean(fields.title)?;
    fields.artist = clean(fields.artist)?;
    fields.album = clean(fields.album)?;
    fields.album_artist = clean(fields.album_artist)?;
    fields.genre = clean(fields.genre)?;
    fields.comment = clean(fields.comment)?;
    fields.composer = clean(fields.composer)?;
    fields.lyricist = clean(fields.lyricist)?;
    fields.musicbrainz_track_id = clean(fields.musicbrainz_track_id)?;
    fields.musicbrainz_album_id = clean(fields.musicbrainz_album_id)?;

    fields.track_no = fields.track_no.filter(|value| *value > 0);
    fields.disc_no = fields.disc_no.filter(|value| *value > 0);
    if let Some(value) = fields.track_no {
        if value > 9999 {
            return Err(LekisError::invalid("曲目号超出范围（1~9999）"));
        }
    }
    if let Some(value) = fields.disc_no {
        if value > 9999 {
            return Err(LekisError::invalid("碟片号超出范围（1~9999）"));
        }
    }
    if let Some(year) = fields.year {
        if !(1000..=9999).contains(&year) {
            return Err(LekisError::invalid("年份必须是 1000~9999"));
        }
    }
    Ok(fields)
}

/// 把源根目录和 VfsPath 拼成真实路径，并拒绝 `..` / 绝对路径。
fn join_source_path(root: &str, relative: &str) -> Result<PathBuf> {
    if root.trim().is_empty() {
        return Err(LekisError::unsupported("本地音源根目录为空"));
    }
    let relative_path = Path::new(relative);
    if relative_path.is_absolute()
        || relative_path.components().any(|part| {
            matches!(
                part,
                Component::ParentDir | Component::RootDir | Component::Prefix(_)
            )
        })
    {
        return Err(LekisError::invalid(format!("音频路径不合法：{relative}")));
    }
    Ok(Path::new(root).join(relative_path))
}
