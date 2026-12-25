//! 全文搜索（LIB-07）。目标：10 万首曲目、每次按键 ≤ 50ms。
//!
//! `search_index` 里有三类行（track / album / artist），`keys` 列在入库时已经展开成
//! "原文 / 简体 / 全拼 / 首字母"，所以这里只要把用户输入做同样展开再 MATCH 即可。

use crate::browse::map_album_row;
use crate::db::DbResultExt;
use crate::normalize::{fts_query, norm_key, pinyin_of};
use crate::tracks::map_track_row;
use crate::Library;
use lekis_types::{Result, SearchResults};
use rusqlite::params;
use std::collections::{HashMap, HashSet};
use strsim::normalized_levenshtein;

/// 分页上限，和 `TrackQuery::MAX_LIMIT` 保持一致。
const MAX_LIMIT: u32 = 500;

/// 容错模糊匹配最低相似度（编辑距离归一化得分，LIB-07）。
const FUZZY_MIN_SCORE: f64 = 0.72;

/// 容错扫描上限，保证 10 万曲库仍维持亚 50ms 响应。
const FUZZY_SCAN_CAP: i64 = 2500;

impl Library {
    /// 搜索。结果按类型分组，每组最多 `limit` 条。
    ///
    /// 先走 FTS5（含简繁、拼音全拼/首字母、日文假名/罗马字）；若命中较少且输入不少于 3 字符，
    /// 再做有界编辑距离容错补全（例如 `beetles` → `Beatles`、`zhojelun` → `周杰伦`）。
    pub async fn search(&self, text: &str, limit: u32) -> Result<SearchResults> {
        let Some(query) = fts_query(text) else {
            return Ok(SearchResults::default());
        };
        let norm_input = norm_key(text);
        let fuzzy_needle = pinyin_of(&norm_input).to_lowercase();
        let limit = limit.clamp(1, MAX_LIMIT);
        self.read(move |c| {
            // 曲目。
            let mut stmt = c
                .prepare_cached(
                    &crate::catalog::query("SELECT t.id, t.title, t.artist_line, a.title, t.duration_ms,
                            COALESCE(t.artwork_id, a.artwork_id), t.quality_badge,
                            COALESCE(u.loved, 0), t.overlay_json, t.tag_overrides_json,
                            EXISTS(SELECT 1 FROM track_file tf JOIN source src ON src.id = tf.source_id
                                   WHERE tf.track_id = t.id AND src.kind = 'local')
                     FROM search_index s
                     JOIN catalog_track t ON t.id = s.ref_id
                     LEFT JOIN album a ON a.id = t.album_id
                     LEFT JOIN user_state u ON u.track_uid = t.uid
                     WHERE s.kind = 'track' AND search_index MATCH ?1
                     ORDER BY bm25(search_index)
                     LIMIT ?2"),
                )
                .db()?;
            let mut tracks = stmt
                .query_map(params![query, limit], map_track_row)
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;

            // 专辑。
            let mut stmt = c
                .prepare_cached(
                    &crate::catalog::query("SELECT al.id, al.title, al.artist_line, al.year,
                            (SELECT COUNT(*) FROM catalog_track t WHERE t.album_id = al.id),
                            al.artwork_id, al.mbid_release,
                            (SELECT ar.hash FROM artwork ar WHERE ar.id = COALESCE(al.artwork_id,
                               (SELECT t2.artwork_id FROM catalog_track t2
                                 WHERE t2.album_id = al.id AND t2.artwork_id IS NOT NULL
                                 ORDER BY t2.disc_no, t2.track_no LIMIT 1)))
                     FROM search_index s
                     JOIN catalog_album al ON al.id = s.ref_id
                     WHERE s.kind = 'album' AND search_index MATCH ?1
                     ORDER BY bm25(search_index)
                     LIMIT ?2"),
                )
                .db()?;
            let mut albums = stmt
                .query_map(params![query, limit], map_album_row)
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;

            // 艺人。
            let mut stmt = c
                .prepare_cached(
                    &crate::catalog::query("SELECT ar.id, ar.name, ar.sort_name, ar.aliases_json, ar.artwork_id, ar.mbid
                     FROM search_index s
                     JOIN catalog_artist ar ON ar.id = s.ref_id
                     WHERE s.kind = 'artist' AND search_index MATCH ?1
                     ORDER BY bm25(search_index)
                     LIMIT ?2"),
                )
                .db()?;
            let mut artists = stmt
                .query_map(params![query, limit], crate::browse::map_artist_row)
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;

            // LIB-07 容错补全（两阶段）：FTS 命中稀少且输入长度 >= 3 时，
            // 第一阶段只取轻量 `(id, title/name, artist_line)` 在 Rust 打分，
            // 第二阶段只为胜出的前 `max_extra` 条 ID 回表补齐完整字段与子查询。
            if fuzzy_needle.chars().count() >= 3
                && tracks.len() + albums.len() + artists.len() < 3
            {
                let max_extra = (limit as usize).min(20);

                // --- 1) 艺人两阶段模糊补全 ---
                let seen_artists: HashSet<i64> = artists.iter().map(|a| a.id.0).collect();
                let mut stmt = c
                    .prepare_cached(&crate::catalog::query(
                        "SELECT ar.id, ar.name FROM catalog_artist ar LIMIT ?1",
                    ))
                    .db()?;
                let mut scored_artist_ids: Vec<(f64, i64)> = Vec::new();
                for row in stmt
                    .query_map(params![FUZZY_SCAN_CAP], |r| {
                        Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?
                {
                    let (id, name) = row.db()?;
                    if seen_artists.contains(&id) {
                        continue;
                    }
                    let score = fuzzy_best_score(&fuzzy_needle, &name);
                    if score >= FUZZY_MIN_SCORE {
                        scored_artist_ids.push((score, id));
                    }
                }
                scored_artist_ids.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
                let winning_artist_ids: Vec<i64> = scored_artist_ids
                    .into_iter()
                    .take(max_extra)
                    .map(|(_, id)| id)
                    .collect();
                if !winning_artist_ids.is_empty() {
                    let ids_json = serde_json::to_string(&winning_artist_ids).map_err(|e| {
                        lekis_types::LekisError::internal(format!("serialize artist ids: {e}"))
                    })?;
                    let mut stmt = c
                        .prepare_cached(
                            "SELECT ar.id, ar.name, ar.sort_name, ar.aliases_json, ar.artwork_id, ar.mbid
                             FROM artist ar
                             WHERE ar.id IN (SELECT value FROM json_each(?1))",
                        )
                        .db()?;
                    let mut by_id: HashMap<i64, lekis_types::Artist> = stmt
                        .query_map(params![ids_json], crate::browse::map_artist_row)
                        .db()?
                        .collect::<rusqlite::Result<Vec<_>>>()
                        .db()?
                        .into_iter()
                        .map(|a| (a.id.0, a))
                        .collect();
                    for id in winning_artist_ids {
                        if let Some(artist) = by_id.remove(&id) {
                            artists.push(artist);
                        }
                    }
                }

                // --- 2) 专辑两阶段模糊补全 ---
                let seen_albums: HashSet<i64> = albums.iter().map(|a| a.id.0).collect();
                let mut stmt = c
                    .prepare_cached(&crate::catalog::query(
                        "SELECT al.id, al.title, al.artist_line FROM catalog_album al LIMIT ?1",
                    ))
                    .db()?;
                let mut scored_album_ids: Vec<(f64, i64)> = Vec::new();
                for row in stmt
                    .query_map(params![FUZZY_SCAN_CAP], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                        ))
                    })
                    .db()?
                {
                    let (id, title, artist_line) = row.db()?;
                    if seen_albums.contains(&id) {
                        continue;
                    }
                    let score = fuzzy_best_score(&fuzzy_needle, &title)
                        .max(fuzzy_best_score(&fuzzy_needle, &artist_line));
                    if score >= FUZZY_MIN_SCORE {
                        scored_album_ids.push((score, id));
                    }
                }
                scored_album_ids.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
                let winning_album_ids: Vec<i64> = scored_album_ids
                    .into_iter()
                    .take(max_extra)
                    .map(|(_, id)| id)
                    .collect();
                if !winning_album_ids.is_empty() {
                    let ids_json = serde_json::to_string(&winning_album_ids).map_err(|e| {
                        lekis_types::LekisError::internal(format!("serialize album ids: {e}"))
                    })?;
                    let mut stmt = c
                        .prepare_cached(&crate::catalog::query(
                            "SELECT al.id, al.title, al.artist_line, al.year,
                                    (SELECT COUNT(*) FROM catalog_track t WHERE t.album_id = al.id),
                                    al.artwork_id, al.mbid_release,
                                    (SELECT ar.hash FROM artwork ar WHERE ar.id = COALESCE(al.artwork_id,
                                       (SELECT t2.artwork_id FROM catalog_track t2
                                         WHERE t2.album_id = al.id AND t2.artwork_id IS NOT NULL
                                         ORDER BY t2.disc_no, t2.track_no LIMIT 1)))
                             FROM catalog_album al
                             WHERE al.id IN (SELECT value FROM json_each(?1))",
                        ))
                        .db()?;
                    let mut by_id: HashMap<i64, lekis_types::Album> = stmt
                        .query_map(params![ids_json], map_album_row)
                        .db()?
                        .collect::<rusqlite::Result<Vec<_>>>()
                        .db()?
                        .into_iter()
                        .map(|a| (a.id.0, a))
                        .collect();
                    for id in winning_album_ids {
                        if let Some(album) = by_id.remove(&id) {
                            albums.push(album);
                        }
                    }
                }

                // --- 3) 曲目两阶段模糊补全 ---
                let seen_tracks: HashSet<i64> = tracks.iter().map(|t| t.id.0).collect();
                let mut stmt = c
                    .prepare_cached(&crate::catalog::query(
                        "SELECT t.id, t.title, t.artist_line, t.overlay_json, t.tag_overrides_json
                         FROM catalog_track t
                         LEFT JOIN user_state u ON u.track_uid = t.uid
                         ORDER BY COALESCE(u.play_count, 0) DESC, t.created_at DESC
                         LIMIT ?1",
                    ))
                    .db()?;
                let mut scored_track_ids: Vec<(f64, i64)> = Vec::new();
                for row in stmt
                    .query_map(params![FUZZY_SCAN_CAP], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                            r.get::<_, Option<String>>(3)?,
                            r.get::<_, Option<String>>(4)?,
                        ))
                    })
                    .db()?
                {
                    let (id, base_title, base_artist, overlay_json, tag_overrides_json) = row.db()?;
                    if seen_tracks.contains(&id) {
                        continue;
                    }
                    let (title, artist_line) = if overlay_json.is_some()
                        || tag_overrides_json.is_some()
                    {
                        let overlay = overlay_json
                            .as_deref()
                            .and_then(|s| serde_json::from_str::<lekis_types::TrackOverlay>(s).ok());
                        let tag_overrides = tag_overrides_json.as_deref().and_then(|s| {
                            serde_json::from_str::<lekis_types::TrackTagOverrides>(s).ok()
                        });
                        let (t, a, _) = crate::tracks::merged_display_values(
                            base_title,
                            base_artist,
                            None,
                            overlay.as_ref(),
                            tag_overrides.as_ref(),
                        );
                        (t, a)
                    } else {
                        (base_title, base_artist)
                    };
                    let score = fuzzy_best_score(&fuzzy_needle, &title)
                        .max(fuzzy_best_score(&fuzzy_needle, &artist_line));
                    if score >= FUZZY_MIN_SCORE {
                        scored_track_ids.push((score, id));
                    }
                }
                scored_track_ids.sort_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
                let winning_track_ids: Vec<i64> = scored_track_ids
                    .into_iter()
                    .take(max_extra)
                    .map(|(_, id)| id)
                    .collect();
                if !winning_track_ids.is_empty() {
                    let ids_json = serde_json::to_string(&winning_track_ids).map_err(|e| {
                        lekis_types::LekisError::internal(format!("serialize track ids: {e}"))
                    })?;
                    let mut stmt = c
                        .prepare_cached(&crate::catalog::query(
                            "SELECT t.id, t.title, t.artist_line, a.title, t.duration_ms,
                                    COALESCE(t.artwork_id, a.artwork_id), t.quality_badge,
                                    COALESCE(u.loved, 0), t.overlay_json, t.tag_overrides_json,
                                    EXISTS(SELECT 1 FROM track_file tf JOIN source src ON src.id = tf.source_id
                                           WHERE tf.track_id = t.id AND src.kind = 'local')
                             FROM catalog_track t
                             LEFT JOIN album a ON a.id = t.album_id
                             LEFT JOIN user_state u ON u.track_uid = t.uid
                             WHERE t.id IN (SELECT value FROM json_each(?1))",
                        ))
                        .db()?;
                    let mut by_id: HashMap<i64, lekis_types::TrackRow> = stmt
                        .query_map(params![ids_json], map_track_row)
                        .db()?
                        .collect::<rusqlite::Result<Vec<_>>>()
                        .db()?
                        .into_iter()
                        .map(|t| (t.id.0, t))
                        .collect();
                    for id in winning_track_ids {
                        if let Some(track) = by_id.remove(&id) {
                            tracks.push(track);
                        }
                    }
                }
            }

            Ok(SearchResults {
                tracks,
                albums,
                artists,
            })
        })
        .await
    }
}

fn fuzzy_best_score(needle: &str, candidate: &str) -> f64 {
    let norm = norm_key(candidate);
    if norm.is_empty() {
        return 0.0;
    }
    let py = pinyin_of(&norm).to_lowercase();
    let mut best = normalized_levenshtein(needle, &norm).max(normalized_levenshtein(needle, &py));
    for word in norm.split_whitespace().chain(py.split_whitespace()) {
        if word.chars().count() >= 3 {
            best = best.max(normalized_levenshtein(needle, word));
        }
    }
    best
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use crate::scanned::{ScannedFile, ScannedTags};
    use lekis_types::{SourceConfig, SourceKind};
    use std::collections::BTreeMap;

    #[tokio::test]
    async fn search_groups_tracks_albums_artists() -> Result<()> {
        let lib = temp_library("search-groups")?;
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
        lib.upsert_scanned(vec![ScannedFile {
            source_id: source,
            path: "a/1.flac".into(),
            size: 1,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "晴天".into(),
                artists: vec!["周杰伦".into()],
                album: Some("叶惠美".into()),
                ..Default::default()
            },
        }])
        .await?;

        let hits = lib.search("周杰伦", 10).await?;
        assert_eq!(hits.tracks.len(), 1);
        assert_eq!(hits.albums.len(), 1, "专辑按艺人行也进了索引");
        assert_eq!(hits.artists.len(), 1);
        assert_eq!(hits.artists[0].name, "周杰伦");

        let hits = lib.search("zjl", 10).await?;
        assert_eq!(hits.artists.len(), 1, "拼音首字母能搜到艺人");

        // 空查询返回空结果，不是报错。
        let none = lib.search("   ", 10).await?;
        assert!(none.tracks.is_empty() && none.albums.is_empty() && none.artists.is_empty());
        Ok(())
    }

    #[tokio::test]
    async fn fuzzy_fallback_matches_typos_with_two_phase_hydration() -> Result<()> {
        let lib = temp_library("search-fuzzy-two-phase")?;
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
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: source,
                path: "b/1.flac".into(),
                size: 1,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Come Together".into(),
                    artists: vec!["Beatles".into()],
                    album: Some("Abbey Road".into()),
                    duration_ms: 259_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: source,
                path: "j/1.flac".into(),
                size: 1,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "晴天".into(),
                    artists: vec!["周杰伦".into()],
                    album: Some("叶惠美".into()),
                    duration_ms: 269_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

        // 英文拼写容错：beetles -> Beatles（FTS 无直接命中，走两阶段模糊回表）
        let hits = lib.search("beetles", 10).await?;
        assert_eq!(hits.artists.len(), 1);
        assert_eq!(hits.artists[0].name, "Beatles");
        assert_eq!(hits.albums.len(), 1);
        assert_eq!(hits.albums[0].title, "Abbey Road");
        assert_eq!(hits.albums[0].track_count, 1);
        assert_eq!(hits.tracks.len(), 1);
        assert_eq!(hits.tracks[0].album_title.as_deref(), Some("Abbey Road"));
        assert!(hits.tracks[0].is_local);

        // 拼音容错：zhojelun -> 周杰伦
        let py_hits = lib.search("zhojelun", 10).await?;
        assert_eq!(py_hits.artists.len(), 1);
        assert_eq!(py_hits.artists[0].name, "周杰伦");
        Ok(())
    }
}
