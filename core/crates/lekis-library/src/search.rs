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
use std::collections::HashSet;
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

            // LIB-07 容错补全：FTS 命中稀少且输入长度 >= 3 时，按编辑距离扫描热门/近期候选。
            if fuzzy_needle.chars().count() >= 3
                && tracks.len() + albums.len() + artists.len() < 3
            {
                let max_extra = (limit as usize).min(20);
                let seen_artists: HashSet<i64> = artists.iter().map(|a| a.id.0).collect();
                let mut stmt = c
                    .prepare_cached(&crate::catalog::query(
                        "SELECT ar.id, ar.name, ar.sort_name, ar.aliases_json, ar.artwork_id, ar.mbid
                         FROM catalog_artist ar LIMIT ?1",
                    ))
                    .db()?;
                let mut scored_artists = Vec::new();
                for row in stmt
                    .query_map(params![FUZZY_SCAN_CAP], crate::browse::map_artist_row)
                    .db()?
                {
                    let artist = row.db()?;
                    if seen_artists.contains(&artist.id.0) {
                        continue;
                    }
                    let score = fuzzy_best_score(&fuzzy_needle, &artist.name);
                    if score >= FUZZY_MIN_SCORE {
                        scored_artists.push((score, artist));
                    }
                }
                scored_artists.sort_by(|a, b| b.0.total_cmp(&a.0));
                for (_, a) in scored_artists.into_iter().take(max_extra) {
                    artists.push(a);
                }

                let seen_albums: HashSet<i64> = albums.iter().map(|a| a.id.0).collect();
                let mut stmt = c
                    .prepare_cached(&crate::catalog::query(
                        "SELECT al.id, al.title, al.artist_line, al.year,
                                (SELECT COUNT(*) FROM catalog_track t WHERE t.album_id = al.id),
                                al.artwork_id, al.mbid_release,
                                (SELECT ar.hash FROM artwork ar WHERE ar.id = COALESCE(al.artwork_id,
                                   (SELECT t2.artwork_id FROM catalog_track t2
                                     WHERE t2.album_id = al.id AND t2.artwork_id IS NOT NULL
                                     ORDER BY t2.disc_no, t2.track_no LIMIT 1)))
                         FROM catalog_album al LIMIT ?1",
                    ))
                    .db()?;
                let mut scored_albums = Vec::new();
                for row in stmt
                    .query_map(params![FUZZY_SCAN_CAP], map_album_row)
                    .db()?
                {
                    let album = row.db()?;
                    if seen_albums.contains(&album.id.0) {
                        continue;
                    }
                    let score = fuzzy_best_score(&fuzzy_needle, &album.title)
                        .max(fuzzy_best_score(&fuzzy_needle, &album.artist_line));
                    if score >= FUZZY_MIN_SCORE {
                        scored_albums.push((score, album));
                    }
                }
                scored_albums.sort_by(|a, b| b.0.total_cmp(&a.0));
                for (_, a) in scored_albums.into_iter().take(max_extra) {
                    albums.push(a);
                }

                let seen_tracks: HashSet<i64> = tracks.iter().map(|t| t.id.0).collect();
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
                         ORDER BY COALESCE(u.play_count, 0) DESC, t.created_at DESC
                         LIMIT ?1",
                    ))
                    .db()?;
                let mut scored_tracks = Vec::new();
                for row in stmt
                    .query_map(params![FUZZY_SCAN_CAP], map_track_row)
                    .db()?
                {
                    let track = row.db()?;
                    if seen_tracks.contains(&track.id.0) {
                        continue;
                    }
                    let score = fuzzy_best_score(&fuzzy_needle, &track.title)
                        .max(fuzzy_best_score(&fuzzy_needle, &track.artist_line));
                    if score >= FUZZY_MIN_SCORE {
                        scored_tracks.push((score, track));
                    }
                }
                scored_tracks.sort_by(|a, b| b.0.total_cmp(&a.0));
                for (_, t) in scored_tracks.into_iter().take(max_extra) {
                    tracks.push(t);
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
}
