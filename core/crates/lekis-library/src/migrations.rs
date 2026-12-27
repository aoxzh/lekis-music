//! 迁移执行器。新增迁移：在 `migrations/` 下加文件，并在 [`MIGRATIONS`] 末尾追加一行。

use crate::db::DbResultExt;
use lekis_types::{now_ms, Result};
use rusqlite::Connection;

/// 所有迁移（版本号严格递增，已合入的不能修改）。
const MIGRATIONS: &[(i64, &str)] = &[
    (1, include_str!("../migrations/0001_init.sql")),
    (
        2,
        include_str!("../migrations/0002_remote_track_unique.sql"),
    ),
    (3, include_str!("../migrations/0003_source_scan_error.sql")),
    (4, include_str!("../migrations/0004_search_index_rowid.sql")),
    (
        5,
        include_str!("../migrations/0005_local_track_file_unique.sql"),
    ),
    (6, include_str!("../migrations/0006_playback_state.sql")),
    (7, include_str!("../migrations/0007_offline_download.sql")),
    (8, include_str!("../migrations/0008_library_health.sql")),
    (
        9,
        include_str!("../migrations/0009_track_tag_overrides.sql"),
    ),
    (10, include_str!("../migrations/0010_radio_station.sql")),
    (11, include_str!("../migrations/0011_podcast.sql")),
    (12, include_str!("../migrations/0012_remote_albums.sql")),
    (13, include_str!("../migrations/0013_perf_indexes.sql")),
    (14, include_str!("../migrations/0014_source_indexes.sql")),
    (15, include_str!("../migrations/0015_lyric_search.sql")),
    (16, include_str!("../migrations/0016_cue_cache_unified.sql")),
    (
        17,
        include_str!("../migrations/0017_lyrics_translation_cache.sql"),
    ),
    (
        18,
        include_str!("../migrations/0018_v1_library_and_folders.sql"),
    ),
    (19, include_str!("../migrations/0019_natural_sort_keys.sql")),
];

pub(crate) fn run(conn: &mut Connection) -> Result<bool> {
    crate::db::register_functions(conn)?;
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS schema_migrations (
           version    INTEGER PRIMARY KEY,
           applied_at INTEGER NOT NULL
         );",
    )
    .db()?;

    let current: i64 = conn
        .query_row(
            "SELECT COALESCE(MAX(version), 0) FROM schema_migrations",
            [],
            |r| r.get(0),
        )
        .db()?;

    let mut applied = false;
    for (version, sql) in MIGRATIONS.iter().filter(|(v, _)| *v > current) {
        tracing::info!(target: "library", version, "applying migration");
        let tx = conn.transaction().db()?;
        tx.execute_batch(sql).db()?;
        tx.execute(
            "INSERT INTO schema_migrations (version, applied_at) VALUES (?1, ?2)",
            (version, now_ms()),
        )
        .db()?;
        tx.commit().db()?;
        applied = true;
    }
    Ok(applied)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lyric_search_schema_upgrades_v14_and_preserves_selection() -> Result<()> {
        let mut conn = Connection::open_in_memory().db()?;
        conn.execute_batch("CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)").db()?;
        for &(version, sql) in MIGRATIONS.iter().take_while(|(v, _)| *v <= 14) {
            conn.execute_batch(sql).db()?;
            conn.execute("INSERT INTO schema_migrations VALUES(?1,0)", [version])
                .db()?;
        }
        conn.execute_batch(
            "INSERT INTO track(uid,title,created_at,updated_at) VALUES('test','test',0,0);
            INSERT INTO lyrics(track_id,format,content,source,is_active,created_at) VALUES
            (1,'plain','chosen','manual',1,0),(1,'plain','previous','embedded',0,0);",
        )
        .db()?;
        assert!(run(&mut conn)?);
        assert!(!run(&mut conn)?);
        let version: i64 = conn
            .query_row("SELECT MAX(version) FROM schema_migrations", [], |row| {
                row.get(0)
            })
            .db()?;
        assert_eq!(version, 19);
        let has_translation_cache: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='lyrics_translation_cache'",
                [],
                |r| r.get(0),
            )
            .db()?;
        assert_eq!(has_translation_cache, 1);
        let selected: i64 = conn
            .query_row("SELECT id FROM lyrics WHERE selected_by_user=1", [], |r| {
                r.get(0)
            })
            .db()?;
        assert_eq!(selected, 1);
        conn.execute(
            "INSERT INTO lyric_recording(lyrics_id,artists) VALUES(1,'[]')",
            [],
        )
        .db()?;
        let has_stream_cache: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='stream_cache'",
                [],
                |r| r.get(0),
            )
            .db()?;
        assert_eq!(has_stream_cache, 1);
        Ok(())
    }

    #[test]
    fn natural_sort_migration_refreshes_existing_numeric_keys() -> Result<()> {
        let mut conn = Connection::open_in_memory().db()?;
        conn.execute_batch("CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)").db()?;
        for &(version, sql) in MIGRATIONS.iter().take_while(|(v, _)| *v <= 18) {
            conn.execute_batch(sql).db()?;
            conn.execute("INSERT INTO schema_migrations VALUES(?1,0)", [version])
                .db()?;
        }
        conn.execute_batch(
            "INSERT INTO album(id,title,sort_title,title_norm,artist_line,artist_norm,created_at) VALUES
               (1,'CD 10','cd 10','cd 10','A','a',0),
               (2,'CD 2','cd 2','cd 2','A','a',0);
             INSERT INTO track(uid,title,title_sort_key,created_at,updated_at) VALUES
               ('u1','Track 10','track 10',0,0),
               ('u2','Track 2','track 2',0,0);",
        )
        .db()?;

        assert!(run(&mut conn)?);
        let tracks: Vec<String> = {
            let mut stmt = conn
                .prepare("SELECT title FROM track ORDER BY title_sort_key, id")
                .db()?;
            let rows = stmt
                .query_map([], |r| r.get(0))
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;
            rows
        };
        assert_eq!(tracks, vec!["Track 2", "Track 10"]);

        let albums: Vec<String> = {
            let mut stmt = conn
                .prepare("SELECT title FROM album ORDER BY sort_title, id")
                .db()?;
            let rows = stmt
                .query_map([], |r| r.get(0))
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;
            rows
        };
        assert_eq!(albums, vec!["CD 2", "CD 10"]);
        Ok(())
    }
}
