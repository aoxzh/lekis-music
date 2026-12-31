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
    (20, include_str!("../migrations/0020_playlist_item_uid.sql")),
    (21, include_str!("../migrations/0021_hot_query_indexes.sql")),
    (
        22,
        include_str!("../migrations/0022_v2_file_sig_and_tombstone.sql"),
    ),
    (23, include_str!("../migrations/0023_queue_stash.sql")),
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
        assert_eq!(version, 23);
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

    #[test]
    fn playlist_item_uid_migration_backfills_and_allows_shared_position_keys() -> Result<()> {
        let mut conn = Connection::open_in_memory().db()?;
        crate::db::register_functions(&conn)?;
        conn.execute_batch(
            "CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)",
        )
        .db()?;
        for &(version, sql) in MIGRATIONS.iter().take_while(|(v, _)| *v <= 19) {
            conn.execute_batch(sql).db()?;
            conn.execute("INSERT INTO schema_migrations VALUES(?1,0)", [version])
                .db()?;
        }
        conn.execute_batch(
            "INSERT INTO playlist(id, uid, name, kind, created_at, updated_at, deleted)
               VALUES(1, 'pl-1', 'Road', 'static', 0, 0, 0);
             INSERT INTO playlist_item(playlist_id, position_key, track_uid, added_at) VALUES
               (1, 'i', 'track-a', 100),
               (1, 'r', 'track-b', 200);",
        )
        .db()?;

        assert!(run(&mut conn)?);

        // 既有条目保留顺序并回填 item_uid = position_key。
        let migrated: Vec<(String, String, String)> = {
            let mut stmt = conn
                .prepare(
                    "SELECT item_uid, position_key, track_uid FROM playlist_item
                     WHERE playlist_id = 1 ORDER BY position_key, item_uid",
                )
                .db()?;
            let rows = stmt
                .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;
            rows
        };
        assert_eq!(
            migrated,
            vec![
                ("i".into(), "i".into(), "track-a".into()),
                ("r".into(), "r".into(), "track-b".into()),
            ]
        );

        // 新表允许同 position_key 的不同 item_uid 共存，且省略 item_uid 时自动生成唯一默认值。
        conn.execute(
            "INSERT INTO playlist_item(playlist_id, item_uid, position_key, track_uid, added_at)
             VALUES(1, 'item-concurrent', 'i', 'track-c', 300)",
            [],
        )
        .db()?;
        conn.execute(
            "INSERT INTO playlist_item(playlist_id, position_key, track_uid, added_at)
             VALUES(1, 'i', 'track-d', 400)",
            [],
        )
        .db()?;
        let count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM playlist_item WHERE playlist_id = 1 AND position_key = 'i'",
                [],
                |r| r.get(0),
            )
            .db()?;
        assert_eq!(count, 3);

        // 迁移 21 的热路径索引全部就位。
        for index_name in [
            "idx_album_sort_title",
            "idx_album_artist_sort",
            "idx_album_created",
            "idx_artist_sort",
            "idx_artist_display_sort",
            "idx_track_album_artwork",
            "idx_user_state_loved",
            "idx_user_state_last_played",
            "idx_track_file_source_quality",
            "idx_enrich_candidate_pending_artwork",
        ] {
            let exists: i64 = conn
                .query_row(
                    "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name=?1",
                    [index_name],
                    |r| r.get(0),
                )
                .db()?;
            assert_eq!(exists, 1, "missing v21 index {index_name}");
        }
        // 迁移 22 的 content_sig / missing_since 列与索引就位。
        conn.execute(
            "INSERT INTO source(id, kind, name, created_at) VALUES(1, 'local', 'Music', 0)",
            [],
        )
        .db()?;
        conn.execute(
            "INSERT INTO file(source_id, path, size, mtime_ms, last_seen_at, content_sig)
             VALUES(1, 'a.flac', 1234, 1, 1, '0123456789abcdef0123456789abcdef')",
            [],
        )
        .db()?;
        conn.execute(
            "INSERT INTO track(uid, title, missing_since, created_at, updated_at)
             VALUES('u-tombstone', 'Missing', 1700000000000, 0, 0)",
            [],
        )
        .db()?;
        for index_name in [
            "idx_file_source_size_sig",
            "idx_track_missing_since",
            "idx_queue_stash_updated",
        ] {
            let exists: i64 = conn
                .query_row(
                    "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name=?1",
                    [index_name],
                    |r| r.get(0),
                )
                .db()?;
            assert_eq!(exists, 1, "missing index {index_name}");
        }
        // 迁移 23 的 queue_stash 表与 playback_state.active_stash_id 列就位。
        conn.execute(
            "INSERT INTO queue_stash(name, queue_json, queue_index, position_ms, shuffle, repeat_mode, current_track_id, track_count, created_at, updated_at)
             VALUES('Classical', '[1]', 0, 12000, 'off', 'off', 1, 1, 100, 100)",
            [],
        )
        .db()?;
        conn.execute(
            "INSERT INTO playback_state(id, queue_json, queue_index, position_ms, shuffle, repeat_mode, volume, updated_at, active_stash_id)
             VALUES(1, '[1]', 0, 12000, 'off', 'off', 1.0, 100, 1)",
            [],
        )
        .db()?;
        Ok(())
    }
}
