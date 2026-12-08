//! 歌词（ENR-03 / ENR-07）。
//!
//! 一首歌可以有多份歌词（内嵌、sidecar、LRCLIB、插件……），但**同时只有一份生效**：
//! `lyrics.is_active` 标记生效的那份，其余留作备选。写入时优先级高的来源会顶掉低优先级的，
//! 但用户手动调整过的偏移（`offset_ms`）在切换来源时保留。

use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{now_ms, Lyrics, LyricsFormat, Result, TrackId, TrackUid};
use rusqlite::{params, OptionalExtension};

/// 歌词来源的优先级（数值越大越优先）。同优先级按置信度、再按入库时间取新的。
fn source_rank(source: &str) -> i64 {
    let base = source.split(':').next().unwrap_or(source);
    match base {
        "embedded" => 100,
        "sidecar" => 90,
        "manual" => 80,
        "plugin" => 50,
        "lrclib" => 40,
        "server" => 30,
        _ => 10,
    }
}

/// 一条歌词记录（含本机 ID 与生效标记）。
#[derive(Debug, Clone, PartialEq)]
pub struct LyricsRow {
    /// 本机 ID。
    pub id: i64,
    /// 归属曲目。
    pub track_id: TrackId,
    /// 歌词本身。
    pub lyrics: Lyrics,
    /// 是否生效。
    pub is_active: bool,
    /// 入库时间（Unix 毫秒）。
    pub created_at: i64,
}

/// 永久缓存的歌词翻译结果（按 `lyrics_hash + target_lang` 键控）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LyricsTranslationRow {
    /// 原歌词规范化文本的 SHA-256 十六进制摘要。
    pub lyrics_hash: String,
    /// 目标语言代码（如 `zh-CN`、`en`、`ja`）。
    pub target_lang: String,
    /// 翻译后端标识（如 `openai_compatible`、`hy_mt_local`）。
    pub backend: String,
    /// 使用的模型名称。
    pub model: String,
    /// 保留 `[mm:ss.xx]` 时间轴的翻译后 LRC/纯文本。
    pub translated_lrc: String,
    /// 写入时间（Unix 毫秒）。
    pub created_at: i64,
}

/// Stored version with optional provider-supplied recording metadata.
#[derive(Debug, Clone)]
pub struct LyricSearchVersion {
    /// Lyrics and local selection state.
    pub row: LyricsRow,
    /// Provider's recording title, including its version label.
    pub title: Option<String>,
    /// Credited artists in provider order.
    pub artists: Vec<String>,
    /// Album reported by the provider.
    pub album: Option<String>,
    /// Recording duration when available.
    pub duration_ms: Option<i64>,
}

/// 数据库里存的字符串（snake_case）。
fn format_to_db(format: LyricsFormat) -> &'static str {
    match format {
        LyricsFormat::Plain => "plain",
        LyricsFormat::Lrc => "lrc",
        LyricsFormat::EnhancedLrc => "enhanced_lrc",
        LyricsFormat::Ttml => "ttml",
    }
}

/// 未知值按纯文本处理（向前兼容）。
fn format_from_db(value: &str) -> LyricsFormat {
    match value {
        "lrc" => LyricsFormat::Lrc,
        "enhanced_lrc" => LyricsFormat::EnhancedLrc,
        "ttml" => LyricsFormat::Ttml,
        _ => LyricsFormat::Plain,
    }
}

fn map_lyrics_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<LyricsRow> {
    let format: String = r.get(2)?;
    let confidence: f64 = r.get(6)?;
    Ok(LyricsRow {
        id: r.get(0)?,
        track_id: TrackId(r.get(1)?),
        lyrics: Lyrics {
            format: format_from_db(&format),
            content: r.get(3)?,
            source: r.get(4)?,
            offset_ms: r.get::<_, i64>(5)?.clamp(i32::MIN as i64, i32::MAX as i64) as i32,
            confidence: confidence as f32,
        },
        is_active: r.get::<_, i64>(7)? != 0,
        created_at: r.get(8)?,
    })
}

enum Selection {
    Automatic,
    Inactive,
    User,
}

impl Library {
    /// 写入一份歌词，并在它该生效时把同曲目的其它歌词置为非生效。
    ///
    /// 生效规则（ENR-03）：来源优先级高者胜；同优先级比置信度；再相同则保留原有的那一份
    /// （避免重复刮削时反复覆盖用户看到的内容）。返回写入行的 ID。
    pub async fn save_lyrics(&self, track: TrackId, lyrics: Lyrics) -> Result<i64> {
        self.write_lyrics(track, lyrics, Selection::Automatic).await
    }

    /// 保存一个待手动选择的版本，不改变当前生效歌词。
    pub async fn save_lyrics_inactive(&self, track: TrackId, lyrics: Lyrics) -> Result<i64> {
        self.write_lyrics(track, lyrics, Selection::Inactive).await
    }

    /// Save and bind a version explicitly pasted or imported by the user.
    pub async fn save_selected_lyrics(&self, track: TrackId, lyrics: Lyrics) -> Result<i64> {
        self.write_lyrics(track, lyrics, Selection::User).await
    }

    async fn write_lyrics(
        &self,
        track: TrackId,
        lyrics: Lyrics,
        selection: Selection,
    ) -> Result<i64> {
        if lyrics.content.trim().is_empty() {
            return Err(lekis_types::LekisError::invalid(
                "lyrics content must not be empty",
            ));
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            // 当前生效的那份（用于比较优先级）。
            let current: Option<(String, f64, bool)> = tx
                .query_row(
                    "SELECT source, confidence, selected_by_user FROM lyrics
                     WHERE track_id = ?1 AND is_active = 1
                     ORDER BY created_at DESC, id DESC LIMIT 1",
                    params![track.0],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()
                .db()?;

            let explicit = matches!(selection, Selection::User);
            let wins = match selection {
                Selection::User => true,
                Selection::Inactive => false,
                Selection::Automatic => match &current {
                    None => true,
                    Some((_, _, true)) => false,
                    Some((src, conf, false)) => {
                        let new_rank = source_rank(&lyrics.source);
                        let old_rank = source_rank(src);
                        if new_rank != old_rank {
                            new_rank > old_rank
                        } else if (lyrics.confidence as f64 - conf).abs() > f64::EPSILON {
                            lyrics.confidence as f64 > *conf
                        } else {
                            false
                        }
                    }
                },
            };

            if wins {
                tx.execute(
                    "UPDATE lyrics SET is_active = 0, selected_by_user = 0 WHERE track_id = ?1 AND is_active = 1",
                    params![track.0],
                )
                .db()?;
            }
            tx.execute(
                "INSERT INTO lyrics (track_id, format, content, source, offset_ms, confidence,
                                     is_active, created_at, selected_by_user)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    track.0,
                    format_to_db(lyrics.format),
                    lyrics.content,
                    lyrics.source,
                    lyrics.offset_ms as i64,
                    lyrics.confidence as f64,
                    if wins { 1 } else { 0 },
                    now,
                    explicit
                ],
            )
            .db()?;
            let id = tx.last_insert_rowid();
            tx.commit().db()?;
            Ok(id)
        })
        .await
    }

    /// 取一首歌当前生效的歌词；没有返回 `None`。
    pub async fn active_lyrics(&self, track: TrackId) -> Result<Option<Lyrics>> {
        self.read(move |c| {
            c.query_row(
                "SELECT id, track_id, format, content, source, offset_ms, confidence, is_active, created_at
                 FROM lyrics WHERE track_id = ?1 AND is_active = 1
                 ORDER BY created_at DESC, id DESC LIMIT 1",
                params![track.0],
                map_lyrics_row,
            )
            .optional()
            .db()
            .map(|v| v.map(|r| r.lyrics))
        })
        .await
    }

    /// 列出一首歌所有歌词（含未生效的备选），按来源优先级从高到低。
    pub async fn list_lyrics(&self, track: TrackId) -> Result<Vec<LyricsRow>> {
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT id, track_id, format, content, source, offset_ms, confidence, is_active,
                            created_at
                     FROM lyrics WHERE track_id = ?1",
                )
                .db()?;
            let rows = stmt.query_map(params![track.0], map_lyrics_row).db()?;
            let mut out = rows.collect::<rusqlite::Result<Vec<_>>>().db()?;
            out.sort_by(|a, b| {
                source_rank(&b.lyrics.source)
                    .cmp(&source_rank(&a.lyrics.source))
                    .then(b.lyrics.confidence.total_cmp(&a.lyrics.confidence))
                    .then(b.id.cmp(&a.id))
            });
            Ok(out)
        })
        .await
    }

    /// 指定某一份歌词为生效（用户在"手动选择歌词"里切换）。
    pub async fn activate_lyrics(&self, track: TrackId, lyrics_id: i64) -> Result<()> {
        self.select_lyrics(track, lyrics_id, true).await
    }

    /// Apply an automatic match only if no version was selected during lookup.
    pub async fn activate_lyrics_if_empty(&self, track: TrackId, lyrics_id: i64) -> Result<()> {
        self.select_lyrics(track, lyrics_id, false).await
    }

    async fn select_lyrics(&self, track: TrackId, lyrics_id: i64, explicit: bool) -> Result<()> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let exists: Option<i64> = tx
                .query_row(
                    "SELECT id FROM lyrics WHERE id = ?1 AND track_id = ?2",
                    params![lyrics_id, track.0],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if exists.is_none() {
                return Err(lekis_types::LekisError::not_found(format!(
                    "lyrics {lyrics_id} of track {track}"
                )));
            }
            if !explicit && tx.query_row("SELECT EXISTS(SELECT 1 FROM lyrics WHERE track_id=?1 AND is_active=1)", [track.0], |r| r.get::<_,bool>(0)).db()? {
                return Ok(());
            }
            tx.execute(
                "UPDATE lyrics SET is_active = 0, selected_by_user=0 WHERE track_id = ?1 AND is_active = 1",
                params![track.0],
            )
            .db()?;
            tx.execute(
                "UPDATE lyrics SET is_active = 1, selected_by_user=?2 WHERE id = ?1",
                params![lyrics_id, explicit],
            )
            .db()?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// Store search results atomically without changing the active version.
    pub async fn store_lyric_search(
        &self,
        track: TrackId,
        versions: Vec<LyricSearchVersion>,
    ) -> Result<Vec<LyricSearchVersion>> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let mut rows = Vec::new();
            for mut version in versions {
                let lyrics = &version.row.lyrics;
                let artists = serde_json::to_string(&version.artists).map_err(|e| lekis_types::LekisError::internal(e.to_string()))?;
                let format = format_to_db(lyrics.format);
                let existing: Option<LyricsRow> = tx.query_row(
                    "SELECT l.id,l.track_id,l.format,l.content,l.source,l.offset_ms,l.confidence,l.is_active,l.created_at
                     FROM lyrics l LEFT JOIN lyric_recording m ON m.lyrics_id=l.id
                     WHERE l.track_id=?1 AND l.format=?2 AND l.source=?3 AND l.content=?4
                     AND (m.lyrics_id IS NULL OR (m.title IS ?5 AND m.artists=?6 AND m.album IS ?7 AND m.duration_ms IS ?8))
                     ORDER BY m.lyrics_id IS NULL, l.is_active DESC,l.id LIMIT 1",
                    params![track.0,format,lyrics.source,lyrics.content,version.title,artists,version.album,version.duration_ms],
                    map_lyrics_row).optional().db()?;
                if let Some(row) = existing {
                    version.row = row;
                } else {
                    let created = now_ms();
                    tx.execute("INSERT INTO lyrics(track_id,format,content,source,offset_ms,confidence,is_active,created_at)
                        VALUES(?1,?2,?3,?4,0,?5,0,?6)", params![track.0,format,lyrics.content,lyrics.source,lyrics.confidence,created]).db()?;
                    version.row = LyricsRow {id: tx.last_insert_rowid(), track_id:track, lyrics:lyrics.clone(), is_active:false, created_at:created};
                }
                tx.execute("INSERT OR IGNORE INTO lyric_recording(lyrics_id,title,artists,album,duration_ms) VALUES(?1,?2,?3,?4,?5)",
                    params![version.row.id,version.title,artists,version.album,version.duration_ms]).db()?;
                if !rows.iter().any(|r: &LyricSearchVersion| r.row.id == version.row.id) {
                    rows.push(version);
                }
            }
            tx.commit().db()?;
            Ok(rows)
        }).await
    }

    /// List the active version first, including versions that predate recording metadata.
    pub async fn stored_lyric_versions(&self, track: TrackId) -> Result<Vec<LyricSearchVersion>> {
        self.read(move |conn| {
            let mut query = conn.prepare_cached("SELECT l.id,l.track_id,l.format,l.content,l.source,l.offset_ms,l.confidence,l.is_active,l.created_at,
                m.title,m.artists,m.album,m.duration_ms FROM lyrics l LEFT JOIN lyric_recording m ON l.id=m.lyrics_id
                WHERE l.track_id=?1 ORDER BY l.is_active DESC,l.id DESC").db()?;
            let rows = query.query_map([track.0], |r| {
                let json: Option<String> = r.get(10)?;
                Ok(LyricSearchVersion { row:map_lyrics_row(r)?, title:r.get(9)?,
                    artists:json.map(|text| serde_json::from_str(&text)).transpose().map_err(|e| rusqlite::Error::FromSqlConversionFailure(10, rusqlite::types::Type::Text, Box::new(e)))?.unwrap_or_default(),
                    album:r.get(11)?,duration_ms:r.get(12)? })
            }).db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        }).await
    }

    /// 调整生效歌词的整体偏移（ENR-07，正数表示歌词延后）。
    pub async fn set_lyrics_offset(&self, track: TrackId, offset_ms: i32) -> Result<()> {
        self.write(move |c| {
            let n = c
                .execute(
                    "UPDATE lyrics SET offset_ms = ?2 WHERE track_id = ?1 AND is_active = 1",
                    params![track.0, offset_ms as i64],
                )
                .db()?;
            if n == 0 {
                return Err(lekis_types::LekisError::not_found(format!(
                    "active lyrics of track {track}"
                )));
            }
            Ok(())
        })
        .await
    }

    /// 删除一首歌的全部歌词（重新刮削前清理）。
    pub async fn clear_lyrics(&self, track: TrackId) -> Result<u64> {
        self.write(move |c| {
            let n = c
                .execute("DELETE FROM lyrics WHERE track_id = ?1", params![track.0])
                .db()?;
            Ok(n as u64)
        })
        .await
    }

    /// 查询永久缓存的歌词翻译（命中直接离线复用）。
    pub async fn get_lyrics_translation(
        &self,
        lyrics_hash: &str,
        target_lang: &str,
    ) -> Result<Option<LyricsTranslationRow>> {
        let lyrics_hash = lyrics_hash.to_string();
        let target_lang = target_lang.trim().to_ascii_lowercase();
        self.read(move |c| {
            c.query_row(
                "SELECT lyrics_hash, target_lang, backend, model, translated_lrc, created_at
                   FROM lyrics_translation_cache
                  WHERE lyrics_hash = ?1 AND target_lang = ?2",
                params![lyrics_hash, target_lang],
                |r| {
                    Ok(LyricsTranslationRow {
                        lyrics_hash: r.get(0)?,
                        target_lang: r.get(1)?,
                        backend: r.get(2)?,
                        model: r.get(3)?,
                        translated_lrc: r.get(4)?,
                        created_at: r.get(5)?,
                    })
                },
            )
            .optional()
            .db()
        })
        .await
    }

    /// 写入或覆盖一条永久歌词翻译缓存。
    pub async fn save_lyrics_translation(
        &self,
        lyrics_hash: &str,
        target_lang: &str,
        backend: &str,
        model: &str,
        translated_lrc: &str,
    ) -> Result<()> {
        if lyrics_hash.trim().is_empty() || target_lang.trim().is_empty() {
            return Err(lekis_types::LekisError::invalid(
                "lyrics_hash and target_lang must not be empty",
            ));
        }
        let lyrics_hash = lyrics_hash.to_string();
        let target_lang = target_lang.trim().to_ascii_lowercase();
        let backend = backend.to_string();
        let model = model.to_string();
        let translated_lrc = translated_lrc.to_string();
        self.write(move |c| {
            c.execute(
                "INSERT INTO lyrics_translation_cache
                   (lyrics_hash, target_lang, backend, model, translated_lrc, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                 ON CONFLICT (lyrics_hash, target_lang) DO UPDATE SET
                   backend = excluded.backend,
                   model = excluded.model,
                   translated_lrc = excluded.translated_lrc,
                   created_at = excluded.created_at",
                params![
                    lyrics_hash,
                    target_lang,
                    backend,
                    model,
                    translated_lrc,
                    now_ms()
                ],
            )
            .db()?;
            Ok(())
        })
        .await
    }

    /// 清空全部已缓存的 AI 歌词翻译，返回删除条数。
    pub async fn clear_lyrics_translations(&self) -> Result<u64> {
        self.write(move |c| {
            let n = c.execute("DELETE FROM lyrics_translation_cache", []).db()?;
            Ok(n as u64)
        })
        .await
    }

    /// 已缓存的 AI 歌词翻译总条数。
    pub async fn lyrics_translation_cache_count(&self) -> Result<u64> {
        self.read(move |c| {
            c.query_row("SELECT COUNT(*) FROM lyrics_translation_cache", [], |r| {
                r.get::<_, i64>(0)
            })
            .db()
            .map(|n| n.max(0) as u64)
        })
        .await
    }

    /// 按曲目 UID 取生效歌词（同步 / FFI 用，避免先查一次 ID）。
    pub async fn active_lyrics_by_uid(&self, uid: TrackUid) -> Result<Option<Lyrics>> {
        let id = self
            .read(move |c| {
                c.query_row("SELECT id FROM track WHERE uid = ?1", params![uid.0], |r| {
                    r.get::<_, i64>(0)
                })
                .optional()
                .db()
            })
            .await?;
        match id {
            Some(id) => self.active_lyrics(TrackId(id)).await,
            None => Ok(None),
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use crate::ScannedFile;
    use lekis_types::{SourceConfig, SourceId, SourceKind};
    use std::collections::BTreeMap;

    async fn seed(lib: &Library) -> Result<TrackId> {
        let source = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "local".into(),
                addresses: vec![],
                root_path: "/music".into(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        seed_file(lib, source).await
    }

    async fn seed_file(lib: &Library, source: SourceId) -> Result<TrackId> {
        lib.upsert_scanned(vec![ScannedFile {
            source_id: source,
            path: "a.flac".into(),
            size: 1,
            mtime_ms: 1,
            tags: crate::ScannedTags {
                title: "晴天".into(),
                artists: vec!["周杰伦".into()],
                album: Some("叶惠美".into()),
                duration_ms: 1000,
                ..Default::default()
            },
        }])
        .await?;
        Ok(lib
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id)
    }

    fn lyrics(source: &str, format: LyricsFormat, content: &str, confidence: f32) -> Lyrics {
        Lyrics {
            format,
            content: content.into(),
            source: source.into(),
            offset_ms: 0,
            confidence,
        }
    }

    #[tokio::test]
    async fn higher_priority_source_wins_and_keeps_history() -> Result<()> {
        let lib = temp_library("lyrics")?;
        let track = seed(&lib).await?;

        let low = lib
            .save_lyrics(
                track,
                lyrics("lrclib", LyricsFormat::Lrc, "[00:01.00]晴天", 0.9),
            )
            .await?;
        assert!(lib.active_lyrics(track).await?.is_some());

        // sidecar 优先级更高 → 顶掉 lrclib。
        let high = lib
            .save_lyrics(
                track,
                lyrics("sidecar", LyricsFormat::Lrc, "[00:01.00]同目录歌词", 0.5),
            )
            .await?;
        let active = lib.active_lyrics(track).await?.expect("有生效歌词");
        assert_eq!(active.source, "sidecar");
        assert_eq!(lib.list_lyrics(track).await?.len(), 2, "旧歌词保留作备选");

        // 同优先级但置信度更低 → 不顶掉。
        lib.save_lyrics(
            track,
            lyrics("sidecar", LyricsFormat::Plain, "更低置信度", 0.2),
        )
        .await?;
        assert_eq!(
            lib.active_lyrics(track).await?.map(|l| l.content),
            Some("[00:01.00]同目录歌词".to_string())
        );

        // 用户手动切回 lrclib。
        lib.activate_lyrics(track, low).await?;
        assert_eq!(
            lib.active_lyrics(track).await?.map(|l| l.source),
            Some("lrclib".to_string())
        );

        // 偏移只改生效的那份。
        lib.set_lyrics_offset(track, -500).await?;
        assert_eq!(
            lib.active_lyrics(track).await?.map(|l| l.offset_ms),
            Some(-500)
        );
        let rows = lib.list_lyrics(track).await?;
        assert_eq!(rows.len(), 3, "三份都留作备选");
        // sidecar(90) 的两份排在 lrclib(40) 前面，同来源按置信度从高到低。
        assert_eq!(rows[0].id, high, "sidecar 0.5 置信度排第一");
        assert!(rows[1].lyrics.source == "sidecar" && rows[1].lyrics.confidence < 0.5);
        assert_eq!(rows[2].id, low, "lrclib 优先级最低，排最后");
        assert!(rows[2].is_active, "用户手动切回的这份是生效的");
        assert_eq!(rows[2].lyrics.offset_ms, -500);
        assert!(!rows[0].is_active && !rows[1].is_active);
        assert_eq!(rows[0].lyrics.offset_ms, 0);

        // 空内容拒绝，切到不存在的行报 not_found，清理后为空。
        assert_eq!(
            lib.save_lyrics(track, lyrics("lrclib", LyricsFormat::Plain, "  ", 1.0))
                .await
                .unwrap_err()
                .code,
            lekis_types::ErrorCode::InvalidArgument
        );
        assert_eq!(
            lib.activate_lyrics(track, 9_999).await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );
        assert_eq!(lib.clear_lyrics(track).await?, 3);
        assert!(lib.active_lyrics(track).await?.is_none());
        assert_eq!(
            lib.set_lyrics_offset(track, 0).await.unwrap_err().code,
            lekis_types::ErrorCode::NotFound
        );
        Ok(())
    }

    #[tokio::test]
    async fn lyrics_lookup_by_uid() -> Result<()> {
        let lib = temp_library("lyrics-uid")?;
        let track = seed(&lib).await?;
        let uid = lib.get_track(track).await?;
        lib.save_lyrics(
            track,
            lyrics("embedded", LyricsFormat::Plain, "内嵌歌词", 1.0),
        )
        .await?;
        assert_eq!(
            lib.active_lyrics_by_uid(uid.uid.clone())
                .await?
                .map(|l| l.content),
            Some("内嵌歌词".to_string())
        );
        assert!(lib
            .active_lyrics_by_uid(lekis_types::TrackUid("nope".into()))
            .await?
            .is_none());
        Ok(())
    }
}
