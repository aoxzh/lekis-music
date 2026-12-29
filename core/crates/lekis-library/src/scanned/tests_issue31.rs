#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::*;
use crate::db::{test_util::temp_library, DbResultExt};
use crate::Library;
use lekis_types::{Result, SourceConfig, SourceKind, TrackUid};
use rusqlite::params;
use std::collections::{BTreeMap, BTreeSet};

async fn add_local_source(lib: &Library) -> Result<SourceId> {
    lib.add_source(SourceConfig {
        id: None,
        kind: SourceKind::Local,
        name: "Music".into(),
        addresses: vec!["/music".into()],
        root_path: String::new(),
        credential_ref: None,
        options: BTreeMap::new(),
        enabled: true,
    })
    .await
}

fn sample(source_id: SourceId, path: &str, title: &str) -> ScannedFile {
    ScannedFile {
        source_id,
        path: path.into(),
        size: 1000,
        mtime_ms: 1,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["周杰伦".into()],
            album: Some("叶惠美".into()),
            duration_ms: 269_000,
            ..Default::default()
        },
    }
}

async fn snapshot_uid_to_paths(lib: &Library) -> Result<BTreeMap<String, BTreeSet<String>>> {
    lib.read(|c| {
        let mut stmt = c
            .prepare(
                "SELECT t.uid, f.path
                   FROM track t
                   JOIN track_file tf ON tf.track_id = t.id
                   JOIN file f ON f.id = tf.file_id",
            )
            .db()?;
        let mut map: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
        let rows = stmt
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
            .db()?;
        for row in rows {
            let (uid, path) = row.db()?;
            map.entry(uid).or_default().insert(path);
        }
        Ok(map)
    })
    .await
}

/// Issue #31 / Governance §4: 验证规范化碟号（`None` 与 `Some(1)` 统一映射为 `slot:1:{track}`）、
/// 无专辑同目录碰撞、以及多碟子目录（`CD1/` vs `CD2/`）在正序、逆序、乱序及单条分批入库下
/// 均产出完全一致的 `TrackUid` 集合并完整保留 `user_state`。
#[tokio::test]
async fn catalog_identity_canonical_disc_and_albumless_permutation_invariant() -> Result<()> {
    let mk_file = |source_id,
                   path: &str,
                   album: Option<&str>,
                   disc: Option<u32>,
                   track: Option<u32>,
                   dur: u64| {
        ScannedFile {
            source_id,
            path: path.into(),
            size: 10_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Intro".into(),
                artists: vec!["Artist".into()],
                album: album.map(str::to_string),
                disc_no: disc,
                track_no: track,
                duration_ms: dur,
                ..Default::default()
            },
        }
    };

    // Case 1: Proof 1 (Some(1),1 FLAC + None,1 MP3 + Some(1),2 FLAC) -> always 2 tracks.
    let mut proof1_sets = Vec::new();
    for (label, order) in [
        ("fwd", [0usize, 1, 2]),
        ("rev", [2, 1, 0]),
        ("zxy", [1, 0, 2]),
        ("xyz", [0, 2, 1]),
    ] {
        let lib = temp_library(&format!("perm-proof1-{label}"))?;
        let src = add_local_source(&lib).await?;
        let items = [
            mk_file(src, "Alb/01.flac", Some("Alb"), Some(1), Some(1), 180_000),
            mk_file(src, "Alb/01.mp3", Some("Alb"), None, Some(1), 180_000),
            mk_file(src, "Alb/02.flac", Some("Alb"), Some(1), Some(2), 180_000),
        ];
        for idx in order {
            lib.upsert_scanned_batch(vec![items[idx].clone()], false)
                .await?;
        }
        lib.sweep_orphan_records().await?;
        let snap = snapshot_uid_to_paths(&lib).await?;
        assert_eq!(snap.len(), 2, "proof1 {label} must produce 2 tracks");
        proof1_sets.push(snap);
    }
    for s in &proof1_sets[1..] {
        assert_eq!(
            *s, proof1_sets[0],
            "proof1 UID sets must be order-invariant"
        );
    }

    // Case 2: Proof 2 (None,1 + Some(1),1 + Some(2),1) -> always 2 tracks (slot:1:1 & slot:2:1).
    let mut proof2_sets = Vec::new();
    for (label, order) in [
        ("abc", [0usize, 1, 2]),
        ("acb", [0, 2, 1]),
        ("bca", [1, 2, 0]),
        ("cba", [2, 1, 0]),
        ("cab", [2, 0, 1]),
        ("bac", [1, 0, 2]),
    ] {
        let lib = temp_library(&format!("perm-proof2-{label}"))?;
        let src = add_local_source(&lib).await?;
        let items = [
            mk_file(src, "Alb/a.flac", Some("Alb"), None, Some(1), 180_000),
            mk_file(src, "Alb/b.flac", Some("Alb"), Some(1), Some(1), 180_000),
            mk_file(src, "Alb/c.flac", Some("Alb"), Some(2), Some(1), 180_000),
        ];
        for idx in order {
            lib.upsert_scanned_batch(vec![items[idx].clone()], false)
                .await?;
        }
        lib.sweep_orphan_records().await?;
        let snap = snapshot_uid_to_paths(&lib).await?;
        assert_eq!(snap.len(), 2, "proof2 {label} must produce 2 tracks");
        proof2_sets.push(snap);
    }
    for s in &proof2_sets[1..] {
        assert_eq!(
            *s, proof2_sets[0],
            "proof2 UID sets must be order-invariant"
        );
    }

    // Case 3: Albumless same-dir collision + multi-disc subfolders (CD1/CD2) + user_state preservation.
    let mut mixed_sets = Vec::new();
    for (label, one_by_one, order) in [
        ("batch-fwd", false, vec![0usize, 1, 2, 3]),
        ("single-rev", true, vec![3, 2, 1, 0]),
        ("single-shuf", true, vec![2, 0, 3, 1]),
    ] {
        let lib = temp_library(&format!("perm-mixed-{label}"))?;
        let src = add_local_source(&lib).await?;
        let items = [
            mk_file(src, "01 - 无题.mp3", None, None, Some(1), 150_000),
            mk_file(src, "02 - 无题.mp3", None, None, Some(2), 150_000),
            mk_file(
                src,
                "Box/CD1/01. Intro.flac",
                Some("Box"),
                None,
                None,
                150_000,
            ),
            mk_file(
                src,
                "Box/CD2/01. Intro.flac",
                Some("Box"),
                None,
                None,
                150_000,
            ),
        ];
        if one_by_one {
            for idx in order {
                lib.upsert_scanned_batch(vec![items[idx].clone()], false)
                    .await?;
            }
        } else {
            let batch: Vec<_> = order.into_iter().map(|i| items[i].clone()).collect();
            lib.upsert_scanned_batch(batch, false).await?;
        }
        lib.sweep_orphan_records().await?;
        let snap = snapshot_uid_to_paths(&lib).await?;
        assert_eq!(
            snap.len(),
            4,
            "mixed {label} must keep all 4 distinct tracks"
        );

        // Verify user_state survives subsequent re-ingest of the colliding first item.
        let target_uid = TrackUid(
            snap.iter()
                .find_map(|(uid, paths)| paths.contains("01 - 无题.mp3").then(|| uid.clone()))
                .unwrap(),
        );
        lib.set_loved(target_uid.clone(), true).await?;
        lib.set_rating(target_uid.clone(), 5).await?;
        let pl = lib.create_playlist("Keep", None).await?;
        lib.add_to_playlist(pl, target_uid.clone(), None, None)
            .await?;

        lib.upsert_scanned_batch(vec![items[0].clone()], false)
            .await?;
        let state = lib.user_state(target_uid.clone()).await?;
        assert!(state.loved);
        assert_eq!(state.rating, Some(5));
        assert_eq!(lib.playlist_items(pl, 0, 10).await?.len(), 1);
        mixed_sets.push(snap);
    }
    for s in &mixed_sets[1..] {
        assert_eq!(*s, mixed_sets[0], "mixed UID sets must be order-invariant");
    }
    Ok(())
}

/// Issue #31 Bug 2: 升级自旧版本时，同一音源下共享 `track_id` 的多个非 CUE 文件
/// 即使 `duration_ms > 0` 且标题非空，也必须被 `zero_duration_paths` 检出以便重扫拆分。
#[tokio::test]
async fn zero_duration_paths_flags_same_source_shared_track_for_upgrade_rescan() -> Result<()> {
    let lib = temp_library("upgrade-rescan-shared-track")?;
    let src = add_local_source(&lib).await?;
    lib.upsert_scanned(vec![
        sample(src, "Alb/01.flac", "SameTitle"),
        sample(src, "Alb/02.flac", "SameTitle"),
    ])
    .await?;

    // Force-merge them back onto one track_id to simulate a pre-v2.0 database row.
    let ids: Vec<i64> = lib
        .read(|c| {
            let mut stmt = c.prepare("SELECT id FROM track ORDER BY id").db()?;
            let rows = stmt.query_map([], |r| r.get(0)).db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await?;
    assert_eq!(ids.len(), 2);
    let keep = ids[0];
    let drop_id = ids[1];
    lib.write(move |c| {
        c.execute(
            "UPDATE track_file SET track_id = ?1 WHERE track_id = ?2",
            params![keep, drop_id],
        )
        .db()?;
        c.execute("DELETE FROM track WHERE id = ?1", params![drop_id])
            .db()?;
        Ok(())
    })
    .await?;

    let flagged = lib.zero_duration_paths(src).await?;
    assert!(flagged.contains(&"Alb/01.flac".to_string()));
    assert!(flagged.contains(&"Alb/02.flac".to_string()));
    Ok(())
}
