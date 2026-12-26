//! Autoplay / 无限电台（`∞`）：队列快播完时，按当前曲目推荐接下来播什么。
//!
//! 完全离线，一条 SQLite 打分查询 + 一点内存里的打散：
//!
//! | 信号 | 分值 |
//! |---|---|
//! | 和种子曲目同一位主艺人（或艺人显示文字完全相同） | +4.0 |
//! | 至少一个相同流派 | +3.0 |
//! | 相同作曲者（忽略大小写） | +2.0 |
//! | 年份相差 10 年以内（越近越高） | +1.0..=+1.5 |
//! | 已收藏 | +1.0 |
//! | 评分 ≥ 4 / 评分 1~2 | +0.5 / −1.5 |
//! | 从没播放过（发现新歌） | +0.5 |
//!
//! 排除：种子本身、调用方给的 `exclude_ids`（通常是整个队列），以及最近 [`AUTOPLAY_RECENT_PLAYS`]
//! 次播放记录里的曲目。元数据稀疏时所有信号都是 0，结果自然退化成"没听过的歌优先"。
//!
//! 最后加一点确定性的抖动（同一个 `jitter_seed` 结果完全一样），再按"优先不同艺人、不同专辑"
//! 挑选，避免一口气塞进同一张专辑。

use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{LekisError, Result, TrackId};
use rusqlite::{params, OptionalExtension};
use std::collections::{HashMap, HashSet};

/// 单次最多推荐多少首。
pub const AUTOPLAY_MAX_LIMIT: usize = 200;

/// 排除最近多少次播放记录里的曲目。
pub const AUTOPLAY_RECENT_PLAYS: u32 = 20;

/// 抖动幅度上限（必须小于最小的打分档差，只在分数接近的候选之间换顺序）。
const JITTER_MAX: f64 = 0.45;

/// 打分查询。外层由 `catalog::query` 包上 `catalog_track` 视图（隐藏仅插件源的曲目）。
///
/// 参数：?1 种子 ID，?2 排除 ID 的 JSON 数组，?3 种子年份，?4 种子作曲者，?5 种子艺人文字，
/// ?6 最近播放条数，?7 排序盐，?8 候选池大小。
const CANDIDATE_SQL: &str = "SELECT t.id,
       COALESCE(
         (SELECT CAST(ta.artist_id AS TEXT) FROM track_artist ta
           WHERE ta.track_id = t.id AND ta.role = 'main'
           ORDER BY ta.position LIMIT 1),
         lower(t.artist_line)) AS artist_key,
       t.album_id,
       ( CASE WHEN EXISTS (
             SELECT 1 FROM track_artist ca
             JOIN track_artist sa ON sa.artist_id = ca.artist_id
             WHERE ca.track_id = t.id AND ca.role = 'main'
               AND sa.track_id = ?1 AND sa.role = 'main')
           OR (?5 <> '' AND t.artist_line = ?5)
         THEN 4.0 ELSE 0.0 END
       + CASE WHEN EXISTS (
             SELECT 1 FROM track_genre cg
             JOIN track_genre sg ON sg.genre_id = cg.genre_id
             WHERE cg.track_id = t.id AND sg.track_id = ?1)
         THEN 3.0 ELSE 0.0 END
       + CASE WHEN ?4 IS NOT NULL AND t.composer IS NOT NULL
               AND t.composer = ?4 COLLATE NOCASE
         THEN 2.0 ELSE 0.0 END
       + CASE WHEN ?3 IS NOT NULL AND COALESCE(t.year, a.year) IS NOT NULL
               AND abs(COALESCE(t.year, a.year) - ?3) <= 10
         THEN 1.5 - abs(COALESCE(t.year, a.year) - ?3) * 0.05 ELSE 0.0 END
       + CASE WHEN COALESCE(u.loved, 0) <> 0 THEN 1.0 ELSE 0.0 END
       + CASE WHEN u.rating >= 4 THEN 0.5
              WHEN u.rating BETWEEN 1 AND 2 THEN -1.5
              ELSE 0.0 END
       + CASE WHEN COALESCE(u.play_count, 0) = 0 THEN 0.5 ELSE 0.0 END
       ) AS score
FROM catalog_track t
LEFT JOIN album a ON a.id = t.album_id
LEFT JOIN user_state u ON u.track_uid = t.uid
WHERE t.id <> ?1
  AND t.id NOT IN (SELECT value FROM json_each(?2))
  AND t.uid NOT IN (
      SELECT pe.track_uid FROM play_event pe
      ORDER BY pe.started_at DESC, pe.id DESC LIMIT ?6)
ORDER BY score DESC, ((t.id * 2654435761 + ?7) % 1000003), t.id
LIMIT ?8";

/// 一个打过分的候选。
#[derive(Debug, Clone, PartialEq)]
struct Candidate {
    id: TrackId,
    /// 主艺人 ID（没有时退回小写的艺人显示文字；空串表示未知）。
    artist_key: String,
    album_id: Option<i64>,
    score: f64,
}

impl Library {
    /// 以 `seed_track_id` 为种子推荐最多 `limit` 首接着播放的曲目（Autoplay / 无限电台）。
    ///
    /// 结果对同样的输入是确定的；需要每次都有些变化时用 [`Self::autoplay_candidates_seeded`]。
    pub async fn autoplay_candidates(
        &self,
        seed_track_id: TrackId,
        exclude_ids: &[TrackId],
        limit: usize,
    ) -> Result<Vec<TrackId>> {
        let salt = (seed_track_id.0 as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
            ^ (exclude_ids.len() as u64);
        self.autoplay_candidates_seeded(seed_track_id, exclude_ids, limit, salt)
            .await
    }

    /// 同 [`Self::autoplay_candidates`]，但由调用方提供抖动种子（相同种子 → 相同结果）。
    pub async fn autoplay_candidates_seeded(
        &self,
        seed_track_id: TrackId,
        exclude_ids: &[TrackId],
        limit: usize,
        jitter_seed: u64,
    ) -> Result<Vec<TrackId>> {
        if limit == 0 {
            return Ok(Vec::new());
        }
        let limit = limit.min(AUTOPLAY_MAX_LIMIT);
        let pool = (limit * 20).max(200) as i64;
        let exclude_json =
            serde_json::to_string(&exclude_ids.iter().map(|t| t.0).collect::<Vec<_>>())
                .map_err(|e| LekisError::internal(format!("serialize autoplay exclusions: {e}")))?;
        let order_salt = (jitter_seed % 1_000_003) as i64;
        let sql = crate::catalog::query(CANDIDATE_SQL);
        let seed = seed_track_id;
        let candidates = self
            .read(move |c| {
                // 种子曲目不在库里（电台 / 播客 / 已删除）时按"没有元数据"处理，退化成发现模式。
                let (year, composer, artist_line) = c
                    .query_row(
                        "SELECT COALESCE(t.year, a.year), t.composer, t.artist_line
                         FROM track t LEFT JOIN album a ON a.id = t.album_id
                         WHERE t.id = ?1",
                        params![seed.0],
                        |r| {
                            Ok((
                                r.get::<_, Option<i64>>(0)?,
                                r.get::<_, Option<String>>(1)?,
                                r.get::<_, String>(2)?,
                            ))
                        },
                    )
                    .optional()
                    .db()?
                    .unwrap_or((None, None, String::new()));
                let composer = composer
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty());
                let artist_line = artist_line.trim().to_string();
                let mut stmt = c.prepare_cached(&sql).db()?;
                let rows = stmt
                    .query_map(
                        params![
                            seed.0,
                            exclude_json,
                            year,
                            composer,
                            artist_line,
                            AUTOPLAY_RECENT_PLAYS,
                            order_salt,
                            pool
                        ],
                        |r| {
                            Ok(Candidate {
                                id: TrackId(r.get(0)?),
                                artist_key: r.get::<_, Option<String>>(1)?.unwrap_or_default(),
                                album_id: r.get(2)?,
                                score: r.get(3)?,
                            })
                        },
                    )
                    .db()?;
                rows.collect::<rusqlite::Result<Vec<_>>>().db()
            })
            .await?;
        Ok(pick_varied(candidates, limit, jitter_seed))
    }
}

/// splitmix64：给每个候选一个稳定的伪随机数。
fn mix(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9E37_79B9_7F4A_7C15);
    x = (x ^ (x >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    x ^ (x >> 31)
}

fn jitter(id: TrackId, seed: u64) -> f64 {
    let r = mix((id.0 as u64) ^ mix(seed));
    (r >> 11) as f64 / (1u64 << 53) as f64 * JITTER_MAX
}

/// 抖动后按分数排序，再分三轮挑：
/// 1. 艺人、专辑都没出现过；2. 同一艺人最多两首；3. 剩下的按分数补满。
fn pick_varied(mut candidates: Vec<Candidate>, limit: usize, seed: u64) -> Vec<TrackId> {
    for c in &mut candidates {
        c.score += jitter(c.id, seed);
    }
    candidates.sort_by(|a, b| {
        b.score
            .partial_cmp(&a.score)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.id.0.cmp(&b.id.0))
    });

    let mut out: Vec<TrackId> = Vec::with_capacity(limit);
    let mut taken: HashSet<TrackId> = HashSet::new();
    let mut per_artist: HashMap<String, usize> = HashMap::new();
    let mut albums: HashSet<i64> = HashSet::new();

    for round in 0..3 {
        for c in &candidates {
            if out.len() >= limit {
                return out;
            }
            if taken.contains(&c.id) {
                continue;
            }
            let artist_count = if c.artist_key.is_empty() {
                0
            } else {
                per_artist.get(&c.artist_key).copied().unwrap_or(0)
            };
            let album_seen = c.album_id.is_some_and(|a| albums.contains(&a));
            let ok = match round {
                0 => artist_count == 0 && !album_seen,
                1 => artist_count < 2,
                _ => true,
            };
            if !ok {
                continue;
            }
            taken.insert(c.id);
            out.push(c.id);
            if !c.artist_key.is_empty() {
                *per_artist.entry(c.artist_key.clone()).or_default() += 1;
            }
            if let Some(a) = c.album_id {
                albums.insert(a);
            }
        }
    }
    out
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use crate::scanned::{ScannedFile, ScannedTags};
    use lekis_types::{SourceConfig, SourceId, SourceKind};
    use std::collections::BTreeMap;

    async fn source(lib: &Library) -> Result<SourceId> {
        lib.add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "music".into(),
            addresses: vec![],
            root_path: "/music".into(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
    }

    #[derive(Default)]
    struct Spec<'a> {
        artist: &'a str,
        album: &'a str,
        genre: Option<&'a str>,
        year: Option<i32>,
        composer: Option<&'a str>,
    }

    fn file(source: SourceId, title: &str, spec: Spec<'_>) -> ScannedFile {
        ScannedFile {
            source_id: source,
            path: format!("{}/{}/{title}.flac", spec.artist, spec.album),
            size: 1_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: title.into(),
                artists: vec![spec.artist.into()],
                album: Some(spec.album.into()),
                album_artists: vec![spec.artist.into()],
                year: spec.year,
                genres: spec.genre.map(|g| vec![g.to_string()]).unwrap_or_default(),
                composer: spec.composer.map(str::to_string),
                duration_ms: 200_000,
                ..Default::default()
            },
        }
    }

    async fn id_of(lib: &Library, title: &str) -> TrackId {
        let rows = lib
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 500,
            })
            .await
            .unwrap();
        rows.into_iter()
            .find(|r| r.title == title)
            .unwrap_or_else(|| panic!("no track {title}"))
            .id
    }

    async fn titles(lib: &Library, ids: &[TrackId]) -> Vec<String> {
        let mut out = Vec::new();
        for id in ids {
            out.push(lib.track_row(*id).await.unwrap().title);
        }
        out
    }

    #[tokio::test]
    async fn scores_artist_genre_composer_and_decade_affinity() -> Result<()> {
        let lib = temp_library("autoplay-score")?;
        let src = source(&lib).await?;
        lib.upsert_scanned(vec![
            file(
                src,
                "Seed",
                Spec {
                    artist: "Alpha",
                    album: "A1",
                    genre: Some("Rock"),
                    year: Some(1995),
                    composer: Some("Clara"),
                },
            ),
            file(
                src,
                "SameArtist",
                Spec {
                    artist: "Alpha",
                    album: "A2",
                    ..Default::default()
                },
            ),
            file(
                src,
                "SameGenre",
                Spec {
                    artist: "Beta",
                    album: "B1",
                    genre: Some("Rock"),
                    ..Default::default()
                },
            ),
            file(
                src,
                "SameComposer",
                Spec {
                    artist: "Gamma",
                    album: "G1",
                    composer: Some("clara"),
                    ..Default::default()
                },
            ),
            file(
                src,
                "SameDecade",
                Spec {
                    artist: "Delta",
                    album: "D1",
                    year: Some(1999),
                    ..Default::default()
                },
            ),
            file(
                src,
                "Unrelated",
                Spec {
                    artist: "Epsilon",
                    album: "E1",
                    genre: Some("Jazz"),
                    year: Some(1960),
                    ..Default::default()
                },
            ),
        ])
        .await?;
        let seed = id_of(&lib, "Seed").await;
        for salt in [0u64, 1, 42, u64::MAX] {
            let got = lib.autoplay_candidates_seeded(seed, &[], 10, salt).await?;
            assert_eq!(
                titles(&lib, &got).await,
                [
                    "SameArtist",
                    "SameGenre",
                    "SameComposer",
                    "SameDecade",
                    "Unrelated"
                ],
                "salt {salt}"
            );
        }
        // Deterministic default variant, never returns the seed, respects limit.
        let a = lib.autoplay_candidates(seed, &[], 3).await?;
        let b = lib.autoplay_candidates(seed, &[], 3).await?;
        assert_eq!(a, b);
        assert_eq!(a.len(), 3);
        assert!(!a.contains(&seed));
        assert!(lib.autoplay_candidates(seed, &[], 0).await?.is_empty());
        Ok(())
    }

    #[tokio::test]
    async fn excludes_queue_seed_and_recent_plays_and_uses_ratings() -> Result<()> {
        let lib = temp_library("autoplay-exclude")?;
        let src = source(&lib).await?;
        let mut files = vec![file(
            src,
            "Seed",
            Spec {
                artist: "Solo",
                album: "S",
                ..Default::default()
            },
        )];
        for name in ["Queued", "Recent", "Loved", "Plain", "Disliked"] {
            files.push(file(
                src,
                name,
                Spec {
                    artist: name,
                    album: name,
                    ..Default::default()
                },
            ));
        }
        lib.upsert_scanned(files).await?;
        let seed = id_of(&lib, "Seed").await;
        let queued = id_of(&lib, "Queued").await;
        let recent = id_of(&lib, "Recent").await;
        let loved = id_of(&lib, "Loved").await;
        let disliked = id_of(&lib, "Disliked").await;

        let recent_uid = lib.get_track(recent).await?.uid;
        lib.record_play(recent_uid, "dev".into(), 120_000, 1_000)
            .await?;
        lib.set_loved(lib.get_track(loved).await?.uid, true).await?;
        lib.set_rating(lib.get_track(disliked).await?.uid, 1)
            .await?;

        let got = lib.autoplay_candidates(seed, &[queued], 10).await?;
        assert_eq!(titles(&lib, &got).await, ["Loved", "Plain", "Disliked"]);
        assert!(!got.contains(&queued));
        assert!(!got.contains(&recent));
        assert!(!got.contains(&seed));
        Ok(())
    }

    #[tokio::test]
    async fn sparse_metadata_falls_back_to_unplayed_tracks() -> Result<()> {
        let lib = temp_library("autoplay-sparse")?;
        let src = source(&lib).await?;
        lib.upsert_scanned(vec![
            file(
                src,
                "Seed",
                Spec {
                    artist: "Lonely",
                    album: "L",
                    ..Default::default()
                },
            ),
            file(
                src,
                "OldFavourite",
                Spec {
                    artist: "P",
                    album: "P",
                    ..Default::default()
                },
            ),
            file(
                src,
                "Fresh1",
                Spec {
                    artist: "F1",
                    album: "F1",
                    ..Default::default()
                },
            ),
            file(
                src,
                "Fresh2",
                Spec {
                    artist: "F2",
                    album: "F2",
                    ..Default::default()
                },
            ),
        ])
        .await?;
        // Played long ago (play_count without a recent play_event row).
        let old_uid = lib.get_track(id_of(&lib, "OldFavourite").await).await?.uid;
        lib.write(move |c| {
            c.execute(
                "INSERT INTO user_state (track_uid, play_count, last_played) VALUES (?1, 7, 1)",
                params![old_uid.0],
            )
            .db()?;
            Ok(())
        })
        .await?;

        let seed = id_of(&lib, "Seed").await;
        for salt in [3u64, 99, 12345] {
            let got = lib.autoplay_candidates_seeded(seed, &[], 10, salt).await?;
            let names = titles(&lib, &got).await;
            assert_eq!(names.len(), 3);
            assert_eq!(names[2], "OldFavourite", "unplayed tracks come first");
        }
        // Unknown seed (e.g. a radio station) still yields discovery picks.
        let got = lib.autoplay_candidates(TrackId(-42), &[], 10).await?;
        assert_eq!(got.len(), 4);
        Ok(())
    }

    #[tokio::test]
    async fn prefers_distinct_artists_over_one_album() -> Result<()> {
        let lib = temp_library("autoplay-variety")?;
        let src = source(&lib).await?;
        let mut files = vec![file(
            src,
            "Seed",
            Spec {
                artist: "Alpha",
                album: "Seed Album",
                genre: Some("Rock"),
                ..Default::default()
            },
        )];
        for i in 0..6 {
            files.push(file(
                src,
                &format!("AlphaDeep{i}"),
                Spec {
                    artist: "Alpha",
                    album: "Big Album",
                    genre: Some("Rock"),
                    ..Default::default()
                },
            ));
        }
        for name in ["Beta", "Gamma", "Delta"] {
            files.push(file(
                src,
                &format!("{name}Song"),
                Spec {
                    artist: name,
                    album: name,
                    genre: Some("Rock"),
                    ..Default::default()
                },
            ));
        }
        lib.upsert_scanned(files).await?;
        let seed = id_of(&lib, "Seed").await;
        let got = lib.autoplay_candidates(seed, &[], 4).await?;
        let names = titles(&lib, &got).await;
        assert_eq!(names.len(), 4);
        let alpha = names.iter().filter(|n| n.starts_with("AlphaDeep")).count();
        assert_eq!(
            alpha, 1,
            "only one track from the same artist/album: {names:?}"
        );
        assert!(
            names[0].starts_with("AlphaDeep"),
            "best match first: {names:?}"
        );

        // With a bigger limit the same artist fills remaining slots (max 2 per artist first).
        let more = lib.autoplay_candidates(seed, &[], 6).await?;
        let names = titles(&lib, &more).await;
        assert_eq!(names.len(), 6);
        assert_eq!(
            names.iter().filter(|n| n.starts_with("AlphaDeep")).count(),
            3
        );
        Ok(())
    }

    #[test]
    fn pick_varied_rounds() {
        let c = |id: i64, artist: &str, album: Option<i64>, score: f64| Candidate {
            id: TrackId(id),
            artist_key: artist.into(),
            album_id: album,
            score,
        };
        let picked = pick_varied(
            vec![
                c(1, "a", Some(1), 10.0),
                c(2, "a", Some(1), 9.0),
                c(3, "a", Some(1), 8.0),
                c(4, "b", Some(2), 5.0),
                c(5, "", None, 1.0),
            ],
            5,
            7,
        );
        assert_eq!(
            picked,
            [TrackId(1), TrackId(4), TrackId(5), TrackId(2), TrackId(3)]
        );
        assert!(jitter(TrackId(1), 1) < JITTER_MAX);
        assert_eq!(jitter(TrackId(9), 5), jitter(TrackId(9), 5));
    }
}
