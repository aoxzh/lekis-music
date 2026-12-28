//! Regression & boundary integration tests for Playlist Sync, Pagination & Backup Deduplication
//! (Review Cases #4, #5, #6, #7, #11).

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use axum::{
    extract::{Query, State},
    routing::get,
    Json, Router,
};
use lekis_core::{CoreConfig, LekisCore, PlatformServices};
use lekis_library::{Library, RemoteTrackRow, ScannedFile, ScannedTags};
use lekis_types::{
    AudioProps, Codec, PlaylistId, Result, SourceConfig, SourceId, SourceKind, TrackId, TrackQuery,
    TrackRow, TrackSort,
};
use serde_json::json;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use tokio::time::{sleep, Duration};

struct Sandbox(PathBuf);

impl Sandbox {
    fn new() -> Self {
        static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let id = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let root = std::env::temp_dir().join(format!(
            "lekis-reg-sync-{}-{}-{id}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir(&root).unwrap();
        Self(root)
    }

    fn core(&self, name: &str) -> Result<LekisCore> {
        LekisCore::new(
            CoreConfig::for_tests(&self.0.join(name)),
            PlatformServices::in_memory(),
        )
    }

    fn library_of(&self, name: &str) -> Result<Library> {
        Library::open(&self.0.join(name).join("data").join("library.sqlite"))
    }

    async fn local(&self, core: &LekisCore, name: &str) -> Result<SourceId> {
        let dir = self.0.join(name);
        std::fs::create_dir_all(&dir)?;
        core.add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: name.into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await
    }

    fn share(&self) -> Result<Arc<dyn lekis_vfs::Vfs>> {
        let dir = self.0.join("shared");
        std::fs::create_dir_all(&dir)?;
        Ok(Arc::new(lekis_vfs::LocalVfs::new(&dir)?))
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

const FIRST: &str = "11111111-1111-4111-8111-111111111111";

fn file(source_id: SourceId, path: &str, title: &str, mbid: Option<&str>) -> ScannedFile {
    ScannedFile {
        source_id,
        path: path.to_string(),
        size: if title == "A" { 5000 } else { 7000 },
        mtime_ms: 12345,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["Artist".into()],
            album: Some("Album".into()),
            duration_ms: 180_000,
            mbid_recording: mbid.map(String::from),
            audio: Some(AudioProps {
                codec: Codec::Flac,
                sample_rate: 44100,
                bit_depth: Some(16),
                channels: 2,
                bitrate_kbps: Some(900),
            }),
            ..Default::default()
        },
    }
}

async fn rows(core: &LekisCore) -> Result<Vec<TrackRow>> {
    core.list_tracks(TrackQuery {
        sort: TrackSort::Title,
        offset: 0,
        limit: 50,
    })
    .await
}

async fn all_entries(core: &LekisCore, list: PlaylistId) -> Result<Vec<String>> {
    let mut out = Vec::new();
    let mut offset = 0u32;
    loop {
        let page = core.playlist_items(list, offset, 500).await?;
        let got = page.len() as u32;
        out.extend(page.into_iter().map(|e| e.item.track_uid));
        if got < 500 {
            break;
        }
        offset += got;
    }
    Ok(out)
}

#[derive(Clone, Default)]
struct MockSubsonicState {
    remote_playlist_ids: Arc<Vec<String>>,
    pushed_playlist_ids: Arc<Mutex<Vec<String>>>,
    create_calls: Arc<Mutex<usize>>,
    update_calls: Arc<Mutex<usize>>,
}

async fn spawn_mock_subsonic(
    sandbox: &Sandbox,
    core_name: &str,
    core: &LekisCore,
    remote_playlist_track_ids: Vec<String>,
    library_track_ids: Vec<String>,
) -> Result<(SourceId, Vec<TrackId>, MockSubsonicState)> {
    let state = MockSubsonicState {
        remote_playlist_ids: Arc::new(remote_playlist_track_ids),
        pushed_playlist_ids: Arc::new(Mutex::new(Vec::new())),
        create_calls: Arc::new(Mutex::new(0)),
        update_calls: Arc::new(Mutex::new(0)),
    };

    let app = Router::new()
        .route(
            "/rest/getPlaylists.view",
            get(|| async {
                Json(json!({"subsonic-response": {
                    "status": "ok",
                    "playlists": {"playlist": [{"id": "road", "name": "Road"}]}
                }}))
            }),
        )
        .route(
            "/rest/getPlaylist.view",
            get(|State(st): State<MockSubsonicState>| async move {
                let entries: Vec<_> = st
                    .remote_playlist_ids
                    .iter()
                    .map(|id| json!({"id": id, "title": format!("Track {id}")}))
                    .collect();
                Json(json!({"subsonic-response": {
                    "status": "ok",
                    "playlist": {"id": "road", "name": "Road", "entry": entries}
                }}))
            }),
        )
        .route(
            "/rest/createPlaylist.view",
            get(
                |State(st): State<MockSubsonicState>,
                 Query(params): Query<Vec<(String, String)>>| async move {
                    *st.create_calls.lock().unwrap() += 1;
                    let mut pushed = st.pushed_playlist_ids.lock().unwrap();
                    for (k, v) in params {
                        if k == "songId" {
                            pushed.push(v);
                        }
                    }
                    Json(json!({"subsonic-response": {
                        "status": "ok",
                        "playlist": {"id": "new", "name": "Created"}
                    }}))
                },
            ),
        )
        .route(
            "/rest/updatePlaylist.view",
            get(
                |State(st): State<MockSubsonicState>,
                 Query(params): Query<Vec<(String, String)>>| async move {
                    *st.update_calls.lock().unwrap() += 1;
                    let mut pushed = st.pushed_playlist_ids.lock().unwrap();
                    for (k, v) in params {
                        if k == "songIdToAdd" {
                            pushed.push(v);
                        }
                    }
                    Json(json!({"subsonic-response": {"status": "ok"}}))
                },
            ),
        )
        .with_state(state.clone());

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
    let addr = listener.local_addr()?;
    tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });

    let src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::OpenSubsonic,
            name: "Mock".into(),
            addresses: vec![format!("http://{addr}")],
            root_path: String::new(),
            credential_ref: None,
            options: [("username".into(), "test".into())].into(),
            enabled: true,
        })
        .await?;

    let lib = sandbox.library_of(core_name)?;
    let remote_rows: Vec<RemoteTrackRow> = library_track_ids
        .iter()
        .enumerate()
        .map(|(idx, ext_id)| RemoteTrackRow {
            external_id: ext_id.clone(),
            title: format!("Track-{idx:04}"),
            artists: vec!["Artist".into()],
            album: None,
            external_album_id: None,
            album_artists: vec![],
            disc_no: None,
            track_no: None,
            duration_ms: 180_000 + idx as u64,
            mbid_recording: None,
            quality_score: 150,
        })
        .collect();
    lib.upsert_remote_tracks(src, remote_rows).await?;

    let mut track_ids = Vec::with_capacity(library_track_ids.len());
    for ext_id in &library_track_ids {
        let tid = lib
            .find_track_by_external(src, ext_id)
            .await?
            .expect("inserted remote track");
        track_ids.push(tid);
    }

    Ok((src, track_ids, state))
}

// =========================================================================
// Case #4 (P1): Concurrent offline playlist additions collide on position key
// =========================================================================

#[tokio::test]
async fn concurrent_additions_survive_sync() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;
    let first = a.create_playlist("Road".into()).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    let second = b.list_playlists().await?[0].id;
    let key_a = a.add_to_playlist(first, "X".into(), None, None).await?;
    let key_b = b.add_to_playlist(second, "Y".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared).await?;
    let left = all_entries(&a, first).await?;
    let right = all_entries(&b, second).await?;
    assert_eq!(
        key_a, key_b,
        "both offline peers generated the same position key"
    );
    assert_eq!(left, right);
    assert!(left.len() == 2 && left.contains(&"X".into()) && left.contains(&"Y".into()));
    Ok(())
}

#[tokio::test]
async fn concurrent_additions_survive_reverse_sync_order_and_compaction() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let c = sandbox.core("c")?;
    let shared = sandbox.share()?;

    let first = a.create_playlist("Road".into()).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    let second = b.list_playlists().await?[0].id;

    // Offline additions at identical position_key "i".
    let _ = a.add_to_playlist(first, "X".into(), None, None).await?;
    let _ = b.add_to_playlist(second, "Y".into(), None, None).await?;

    // Reverse sync order: B pushes first, then A, then B, then A.
    b.sync_now(shared.clone()).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    a.sync_now(shared.clone()).await?;

    let left = all_entries(&a, first).await?;
    let right = all_entries(&b, second).await?;
    assert_eq!(left, right);
    assert_eq!(left.len(), 2);
    assert!(left.contains(&"X".into()) && left.contains(&"Y".into()));

    // Compact both A and B sync logs into snapshots, then sync a fresh device C.
    let comp_a = a.sync().compact_sync_share(shared.clone()).await?;
    let comp_b = b.sync().compact_sync_share(shared.clone()).await?;
    assert!(comp_a.retained_ops > 0 && comp_b.retained_ops > 0);

    c.sync_now(shared).await?;
    let third = c.list_playlists().await?[0].id;
    let compacted = all_entries(&c, third).await?;
    assert_eq!(compacted, left);
    Ok(())
}

// =========================================================================
// Case #5 (P1): Reordering playlist item then appending drops track on peer
// =========================================================================

#[tokio::test]
async fn reorder_then_append_survives_sync() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;
    let first = a.create_playlist("Road".into()).await?;
    let x = a.add_to_playlist(first, "X".into(), None, None).await?;
    let y = a.add_to_playlist(first, "Y".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    let second = b.list_playlists().await?[0].id;
    assert_eq!(all_entries(&b, second).await?, ["X", "Y"]);
    a.move_playlist_item(first, y, None, Some(x)).await?;
    let report = a.sync_now(shared.clone()).await?;
    assert_eq!(report.pushed, 1, "reorder must emit a sync op");
    b.sync_now(shared.clone()).await?;
    assert_eq!(all_entries(&a, first).await?, ["Y", "X"]);
    assert_eq!(all_entries(&b, second).await?, ["Y", "X"]);
    a.add_to_playlist(first, "Z".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared).await?;
    assert_eq!(all_entries(&a, first).await?, ["Y", "X", "Z"]);
    assert_eq!(all_entries(&b, second).await?, ["Y", "X", "Z"]);
    Ok(())
}

#[tokio::test]
async fn reorder_duplicate_tracks_and_over_500_items_survives_sync() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;

    let pl_a = a.create_playlist("Dupes".into()).await?;
    let x1 = a.add_to_playlist(pl_a, "X".into(), None, None).await?;
    let y = a.add_to_playlist(pl_a, "Y".into(), None, None).await?;
    let x2 = a.add_to_playlist(pl_a, "X".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    let pl_b = b.list_playlists().await?[0].id;
    assert_eq!(all_entries(&b, pl_b).await?, ["X", "Y", "X"]);

    // Move the second occurrence of X to the very top (before the first X).
    a.move_playlist_item(pl_a, x2, None, Some(x1)).await?;
    let pushed = a.sync_now(shared.clone()).await?.pushed;
    assert_eq!(pushed, 1);
    b.sync_now(shared.clone()).await?;
    assert_eq!(all_entries(&a, pl_a).await?, ["X", "X", "Y"]);
    assert_eq!(all_entries(&b, pl_b).await?, ["X", "X", "Y"]);

    // Remove Y and append Z to verify no interference with duplicate X entries.
    a.remove_from_playlist(pl_a, y, Some("Y".into())).await?;
    a.add_to_playlist(pl_a, "Z".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    assert_eq!(all_entries(&a, pl_a).await?, ["X", "X", "Z"]);
    assert_eq!(all_entries(&b, pl_b).await?, ["X", "X", "Z"]);

    // Also verify moving the 505th item to the top in a >500-item playlist emits a sync op cleanly.
    let big_a = a.create_playlist("Big".into()).await?;
    let big_uids: Vec<lekis_types::TrackUid> = (0..505)
        .map(|i| lekis_types::TrackUid(format!("track-{i:04}")))
        .collect();
    let lib_a = sandbox.library_of("a")?;
    let added = lib_a.append_to_playlist(big_a, big_uids).await?;
    let first_key = added[0].position_key.clone();
    let last_key = added[504].position_key.clone();
    a.move_playlist_item(big_a, last_key, None, Some(first_key))
        .await?;
    let moved_report = a.sync_now(shared).await?;
    assert!(
        moved_report.pushed >= 1,
        "moving item #505 must emit sync op"
    );
    let ordered = all_entries(&a, big_a).await?;
    assert_eq!(ordered.len(), 505);
    assert_eq!(ordered[0], "track-0504");
    assert_eq!(ordered[1], "track-0000");
    Ok(())
}

// =========================================================================
// Case #6 (P1): Repeatedly pulling same server playlist duplicates items
// =========================================================================

#[tokio::test]
async fn remote_pull_is_idempotent() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (src, _, _) = spawn_mock_subsonic(
        &sandbox,
        "device",
        &core,
        vec!["x".into()],
        vec!["x".into()],
    )
    .await?;
    let mut lengths = Vec::new();
    for _ in 0..3 {
        assert_eq!(core.sync_source_playlists(src).await?, 1);
        let pl = core.list_playlists().await?[0].id;
        lengths.push(all_entries(&core, pl).await?.len());
    }
    assert_eq!(lengths, [1, 1, 1]);
    Ok(())
}

#[tokio::test]
async fn remote_pull_idempotent_at_500_501_1001_and_preserves_intentional_duplicates() -> Result<()>
{
    for size in [1usize, 500, 501, 1001] {
        let sandbox = Sandbox::new();
        let core = sandbox.core("device")?;
        let ids: Vec<String> = (0..size).map(|i| format!("t{i}")).collect();
        let (src, _, _) =
            spawn_mock_subsonic(&sandbox, "device", &core, ids.clone(), ids.clone()).await?;

        let mut expected_order: Option<Vec<String>> = None;
        for pull_no in 0..3 {
            assert_eq!(core.sync_source_playlists(src).await?, 1);
            let pl = core.list_playlists().await?[0].id;
            let current = all_entries(&core, pl).await?;
            assert_eq!(
                current.len(),
                size,
                "size={size} pull={pull_no} must stay exact"
            );
            if let Some(ref first_order) = expected_order {
                assert_eq!(&current, first_order, "size={size} order must stay stable");
            } else {
                expected_order = Some(current);
            }
        }
    }

    // Intentional duplicate tracks on the server ([t0, t1, t0]) AND user-added local duplicate.
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (src, track_ids, _) = spawn_mock_subsonic(
        &sandbox,
        "device",
        &core,
        vec!["t0".into(), "t1".into(), "t0".into()],
        vec!["t0".into(), "t1".into()],
    )
    .await?;

    let uid0 = core.get_track(track_ids[0]).await?.uid.0;
    let uid1 = core.get_track(track_ids[1]).await?.uid.0;

    for _ in 0..3 {
        assert_eq!(core.sync_source_playlists(src).await?, 1);
        let pl = core.list_playlists().await?[0].id;
        assert_eq!(
            all_entries(&core, pl).await?,
            vec![uid0.clone(), uid1.clone(), uid0.clone()]
        );
    }

    // User intentionally adds another copy of t1 locally; subsequent pull must neither duplicate
    // nor strip the user's extra copy.
    let pl = core.list_playlists().await?[0].id;
    core.add_to_playlist(pl, uid1.clone(), None, None).await?;
    assert_eq!(core.sync_source_playlists(src).await?, 1);
    assert_eq!(
        all_entries(&core, pl).await?,
        vec![uid0.clone(), uid1.clone(), uid0, uid1]
    );
    Ok(())
}

// =========================================================================
// Case #7 (P1): Pushing local playlist to server fails with limit 1..=500
// =========================================================================

#[tokio::test]
async fn push_one_track_to_server() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (src, track_ids, state) = spawn_mock_subsonic(
        &sandbox,
        "device",
        &core,
        vec!["x".into()],
        vec!["x".into()],
    )
    .await?;
    let list = core.create_playlist("Created".into()).await?;
    core.add_to_playlist(list, core.get_track(track_ids[0]).await?.uid.0, None, None)
        .await?;
    assert_eq!(core.push_playlist_to_source(list, src).await?, "new");
    assert_eq!(*state.pushed_playlist_ids.lock().unwrap(), vec!["x"]);
    assert_eq!(*state.create_calls.lock().unwrap(), 1);
    assert_eq!(*state.update_calls.lock().unwrap(), 0);
    Ok(())
}

#[tokio::test]
async fn push_playlist_to_server_across_boundaries_and_unmatched_tracks() -> Result<()> {
    for size in [1usize, 500, 501, 1001] {
        let sandbox = Sandbox::new();
        let core = sandbox.core("device")?;
        let ids: Vec<String> = (0..size).map(|i| format!("s{i}")).collect();
        let (src, track_ids, state) =
            spawn_mock_subsonic(&sandbox, "device", &core, vec![], ids.clone()).await?;

        let list = core.create_playlist(format!("Push-{size}")).await?;
        let lib = sandbox.library_of("device")?;
        let mut uids = Vec::with_capacity(size + 1);
        for tid in track_ids {
            uids.push(core.get_track(tid).await?.uid);
        }
        // Append one unmatched local-only track to verify clean skipping without breaking order.
        uids.push(lekis_types::TrackUid("local-unmatched-track".into()));
        lib.append_to_playlist(list, uids).await?;

        let remote_id = core.push_playlist_to_source(list, src).await?;
        assert_eq!(remote_id, "new");
        let received = state.pushed_playlist_ids.lock().unwrap().clone();
        assert_eq!(
            received, ids,
            "size={size}: pushed IDs and order must match exactly"
        );
    }
    Ok(())
}

// =========================================================================
// Case #11 (P2): Restoring backup then syncing double-counts play count
// =========================================================================

#[tokio::test]
async fn backup_then_sync_counts_a_play_once() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;
    for (core, name, dir) in [(&a, "a", "first"), (&b, "b", "second")] {
        let src = sandbox.local(core, dir).await?;
        sandbox
            .library_of(name)?
            .upsert_scanned(vec![file(src, "a.flac", "A", Some(FIRST))])
            .await?;
    }
    let first = rows(&a).await?[0].id;
    let second = rows(&b).await?[0].id;
    a.record_play(first, 180_000).await?;
    a.sync_now(shared.clone()).await?;
    b.import_full_backup(a.export_full_backup().await?).await?;
    assert_eq!(b.get_track_with_state(second).await?.1.play_count, 1);
    b.sync_now(shared.clone()).await?;
    assert_eq!(b.get_track_with_state(second).await?.1.play_count, 1);

    // Repeated syncs keep count at 1.
    b.sync_now(shared.clone()).await?;
    assert_eq!(b.get_track_with_state(second).await?.1.play_count, 1);

    // Subsequent real play on A must increment B's play count from 1 to 2.
    sleep(Duration::from_millis(5)).await;
    a.record_play(first, 180_000).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared).await?;
    assert_eq!(b.get_track_with_state(second).await?.1.play_count, 2);
    Ok(())
}
