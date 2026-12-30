//! End-to-end regression tests for metadata enrichment candidate review and batch acceptance (Issue #35).
//!
//! Verifies:
//! 1. `accept_all_candidates` applies artwork, lyrics, and tags candidates and records SQLite `state = 'accepted'`.
//! 2. Queues exceeding `TrackQuery::MAX_LIMIT` (500) paginate cleanly and apply global highest-score winners across pages.
//! 3. Broken image URLs fall back to lower-score valid candidates for the same target and >500 unrecoverable items do not stall pagination.
//! 4. Same-album multi-track artwork deduplication, stale artwork dismissal, and plugin-only guards work together cleanly.
//! 5. Single `accept_candidate` records `state = 'accepted'` on the accepted row and `state = 'rejected'` on sibling artwork candidates.
//! 6. Unknown candidate kinds are keyed per candidate ID (`CandidateTarget::Other(id)`) and never deduplicated against each other.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use lekis_core::{CoreConfig, LekisCore, PlatformServices};
use lekis_library::{Library, NewEnrichCandidate, RemoteTrackRow, ScannedFile, ScannedTags};
use lekis_types::{Result, SourceConfig, SourceId, SourceKind, TrackId, TrackQuery, TrackSort};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};

struct Sandbox(PathBuf);

impl Sandbox {
    fn new(tag: &str) -> Self {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let root = std::env::temp_dir().join(format!(
            "lekis-enrich-cand-{tag}-{}-{}-{id}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&root).unwrap();
        Self(root)
    }

    fn core_and_lib(&self, name: &str) -> Result<(LekisCore, Library)> {
        let dir = self.0.join(name);
        let cfg = CoreConfig::for_tests(&dir);
        let core = LekisCore::new(cfg, PlatformServices::in_memory())?;
        let lib = core.library_handle();
        Ok((core, lib))
    }

    async fn local_source(&self, core: &LekisCore, name: &str) -> Result<SourceId> {
        let dir = self.0.join(name);
        std::fs::create_dir_all(&dir)?;
        let mut options = BTreeMap::new();
        options.insert(
            lekis_core::source_browse::OPT_SCAN_MODE.into(),
            lekis_core::source_browse::SourceScanMode::Manual
                .as_str()
                .into(),
        );
        core.add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: name.into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options,
            enabled: true,
        })
        .await
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn solid_png(rgb: [u8; 3]) -> Vec<u8> {
    let mut buf = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(image::RgbImage::from_pixel(160, 160, image::Rgb(rgb)))
        .write_to(&mut buf, image::ImageFormat::Png)
        .unwrap();
    buf.into_inner()
}

async fn start_image_server(
    routes: Vec<(&'static str, Option<Vec<u8>>)>,
) -> (String, tokio::task::JoinHandle<()>) {
    let mut router = axum::Router::new();
    for (path, payload) in routes {
        router = match payload {
            Some(bytes) => router.route(
                path,
                axum::routing::get(move || {
                    let bytes = bytes.clone();
                    async move { ([("content-type", "image/png")], bytes) }
                }),
            ),
            None => router.route(
                path,
                axum::routing::get(|| async { axum::http::StatusCode::NOT_FOUND }),
            ),
        };
    }
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    let handle = tokio::spawn(async move {
        let _ = axum::serve(listener, router).await;
    });
    (base, handle)
}

async fn seed_tracks(
    lib: &Library,
    source_id: SourceId,
    specs: Vec<(&str, &str, Option<&str>)>,
) -> Result<Vec<TrackId>> {
    let files: Vec<ScannedFile> = specs
        .iter()
        .enumerate()
        .map(|(idx, (path, title, album))| ScannedFile {
            source_id,
            path: (*path).to_string(),
            size: 1000 + idx as u64,
            mtime_ms: 1700000000000 + idx as i64,
            tags: ScannedTags {
                title: (*title).to_string(),
                artists: vec!["Test Artist".into()],
                album: album.map(str::to_string),
                duration_ms: 180_000,
                ..Default::default()
            },
        })
        .collect();
    lib.upsert_scanned(files).await?;

    let mut ids = Vec::with_capacity(specs.len());
    let mut offset = 0u32;
    loop {
        let page = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset,
                limit: TrackQuery::MAX_LIMIT,
            })
            .await?;
        let len = page.len() as u32;
        ids.extend(page.into_iter().map(|r| r.id));
        if len < TrackQuery::MAX_LIMIT {
            break;
        }
        offset += len;
    }
    ids.sort_by_key(|id| id.0);
    Ok(ids)
}

async fn candidate_states(lib: &Library) -> Result<BTreeMap<i64, String>> {
    lib.read(|conn| {
        let mut stmt = conn
            .prepare("SELECT id, state FROM enrich_candidate ORDER BY id")
            .unwrap();
        let rows = stmt
            .query_map([], |r| Ok((r.get::<_, i64>(0)?, r.get::<_, String>(1)?)))
            .unwrap();
        Ok(rows.map(|r| r.unwrap()).collect())
    })
    .await
}

#[tokio::test]
async fn accept_all_candidates_applies_artwork_lyrics_and_tags_and_records_accepted_state(
) -> Result<()> {
    let sb = Sandbox::new("all-kinds");
    let (core, lib) = sb.core_and_lib("core")?;
    let source = sb.local_source(&core, "music").await?;
    let (base, server) =
        start_image_server(vec![("/cover.png", Some(solid_png([210, 40, 60])))]).await;

    let ids = seed_tracks(
        &lib,
        source,
        vec![
            ("01.flac", "Cover Song", Some("Cover Album")),
            ("02.flac", "Lyrics Song", Some("Lyrics Album")),
            ("03.flac", "Tags Song", Some("Tags Album")),
        ],
    )
    .await?;
    let t1 = core.get_track(ids[0]).await?;

    lib.insert_enrich_candidates(vec![
        NewEnrichCandidate {
            track_id: Some(ids[0]),
            album_id: t1.album_id,
            kind: "artwork".into(),
            payload_json: serde_json::json!({
                "url": format!("{base}/cover.png"),
                "width": 160,
                "height": 160
            })
            .to_string(),
            source: "qqmusic".into(),
            score: 0.72,
        },
        NewEnrichCandidate {
            track_id: Some(ids[1]),
            album_id: None,
            kind: "lyrics".into(),
            payload_json: serde_json::json!({
                "format": "lrc",
                "content": "[00:01.00]Hello chorus"
            })
            .to_string(),
            source: "lrclib".into(),
            score: 0.76,
        },
        NewEnrichCandidate {
            track_id: Some(ids[2]),
            album_id: None,
            kind: "tags".into(),
            payload_json: serde_json::json!({
                "title": "Remastered Tags Song",
                "year": 2025
            })
            .to_string(),
            source: "musicbrainz".into(),
            score: 0.78,
        },
    ])
    .await?;
    assert_eq!(core.pending_candidate_count().await?, 3);

    let applied = core.accept_all_candidates().await?;
    assert_eq!(applied, 3, "artwork, lyrics, and tags must all be applied");
    assert_eq!(core.pending_candidate_count().await?, 0);

    let art = core
        .artwork(ids[0])
        .await?
        .expect("track artwork must be applied");
    for w in [128, 256, 512, 1024] {
        assert!(
            std::path::Path::new(&core.artwork_path(art.hash.clone(), w)).exists(),
            "cached artwork tier {w} missing"
        );
    }
    let album = core.get_album(t1.album_id.unwrap()).await?;
    assert_eq!(album.artwork_hash.as_deref(), Some(art.hash.as_str()));

    let lyrics = core.lyrics(ids[1]).await?.expect("lyrics must be applied");
    assert_eq!(lyrics.content, "[00:01.00]Hello chorus");

    let tagged = core.get_track(ids[2]).await?;
    assert_eq!(tagged.title, "Remastered Tags Song");
    assert_eq!(tagged.year, Some(2025));

    let states = candidate_states(&lib).await?;
    assert_eq!(states.len(), 3);
    assert!(
        states.values().all(|s| s == "accepted"),
        "all applied candidates must record state='accepted', got {states:?}"
    );

    server.abort();
    drop(lib);
    drop(core);
    Ok(())
}

#[tokio::test]
async fn accept_all_candidates_handles_over_max_limit_and_global_score_ranking() -> Result<()> {
    let sb = Sandbox::new("over-limit");
    let (core, lib) = sb.core_and_lib("core")?;
    let source = sb.local_source(&core, "music").await?;

    let total_tracks = (TrackQuery::MAX_LIMIT as usize) + 40;
    let specs_owned: Vec<(String, String)> = (0..total_tracks)
        .map(|i| (format!("t{i:04}.flac"), format!("Track {i:04}")))
        .collect();
    let specs: Vec<(&str, &str, Option<&str>)> = specs_owned
        .iter()
        .map(|(p, t)| (p.as_str(), t.as_str(), None))
        .collect();
    let ids = seed_tracks(&lib, source, specs).await?;
    assert_eq!(ids.len(), total_tracks);

    // Insert 540 candidates (first candidate on Track 0 has lower score 0.55), then insert a
    // higher-score candidate (0.83) for Track 0 PAST TrackQuery::MAX_LIMIT (row #541).
    let mut batch: Vec<NewEnrichCandidate> = ids
        .iter()
        .enumerate()
        .map(|(i, &tid)| NewEnrichCandidate {
            track_id: Some(tid),
            album_id: None,
            kind: "lyrics".into(),
            payload_json: serde_json::json!({
                "format": "lrc",
                "content": format!("[00:01.00]Low page lyrics {i}")
            })
            .to_string(),
            source: "lrclib".into(),
            score: 0.55,
        })
        .collect();
    batch.push(NewEnrichCandidate {
        track_id: Some(ids[0]),
        album_id: None,
        kind: "lyrics".into(),
        payload_json: serde_json::json!({
            "format": "lrc",
            "content": "[00:01.00]Winning cross-page lyrics"
        })
        .to_string(),
        source: "netease".into(),
        score: 0.83,
    });
    assert_eq!(
        lib.insert_enrich_candidates(batch).await?,
        (total_tracks + 1) as u64
    );

    let applied = core.accept_all_candidates().await?;
    assert_eq!(applied, total_tracks as u64);
    assert_eq!(core.pending_candidate_count().await?, 0);

    // Track 0 must get the higher-score candidate that lived past page 1 (MAX_LIMIT = 500).
    let first_lyrics = core.lyrics(ids[0]).await?.expect("track 0 lyrics");
    assert_eq!(first_lyrics.content, "[00:01.00]Winning cross-page lyrics");

    // Track past 500 must also have its lyrics applied.
    let last_idx = total_tracks - 1;
    let last_lyrics = core
        .lyrics(ids[last_idx])
        .await?
        .expect("last track lyrics");
    assert_eq!(
        last_lyrics.content,
        format!("[00:01.00]Low page lyrics {last_idx}")
    );

    let states = candidate_states(&lib).await?;
    let accepted_count = states.values().filter(|s| s.as_str() == "accepted").count();
    let rejected_count = states.values().filter(|s| s.as_str() == "rejected").count();
    assert_eq!(accepted_count, total_tracks);
    assert_eq!(rejected_count, 1);

    drop(lib);
    drop(core);
    Ok(())
}

#[tokio::test]
async fn accept_all_candidates_falls_back_on_broken_url_and_does_not_stall_pagination() -> Result<()>
{
    let sb = Sandbox::new("fallback-stall");
    let (core, lib) = sb.core_and_lib("core")?;
    let source = sb.local_source(&core, "music").await?;
    let (base, server) = start_image_server(vec![
        ("/404.png", None),
        ("/good.png", Some(solid_png([30, 180, 90]))),
    ])
    .await;

    // 510 unrecoverable invalid-JSON candidates ahead of valid tracks (> MAX_LIMIT = 500)
    // to prove pagination never stalls on failing rows.
    let fail_count = (TrackQuery::MAX_LIMIT as usize) + 10;
    let mut specs_owned: Vec<(String, String, Option<String>)> = (0..fail_count)
        .map(|i| (format!("bad-{i:04}.flac"), format!("Bad {i:04}"), None))
        .collect();
    specs_owned.push((
        "fallback.flac".into(),
        "Fallback Track".into(),
        Some("Fallback Album".into()),
    ));
    specs_owned.push(("tail.flac".into(), "Tail Track".into(), None));

    let specs: Vec<(&str, &str, Option<&str>)> = specs_owned
        .iter()
        .map(|(p, t, a)| (p.as_str(), t.as_str(), a.as_deref()))
        .collect();
    let ids = seed_tracks(&lib, source, specs).await?;
    let fallback_track = core.get_track(ids[fail_count]).await?;
    let tail_track_id = ids[fail_count + 1];

    let mut batch: Vec<NewEnrichCandidate> = ids[..fail_count]
        .iter()
        .map(|&tid| NewEnrichCandidate {
            track_id: Some(tid),
            album_id: None,
            kind: "lyrics".into(),
            payload_json: "{invalid-json".into(),
            source: "broken".into(),
            score: 0.60,
        })
        .collect();

    // High-score dead URL (0.84) + lower-score valid fallback URL (0.65) on same album.
    batch.push(NewEnrichCandidate {
        track_id: Some(fallback_track.id),
        album_id: fallback_track.album_id,
        kind: "artwork".into(),
        payload_json: serde_json::json!({ "url": format!("{base}/404.png") }).to_string(),
        source: "dead-cdn".into(),
        score: 0.84,
    });
    batch.push(NewEnrichCandidate {
        track_id: Some(fallback_track.id),
        album_id: fallback_track.album_id,
        kind: "artwork".into(),
        payload_json: serde_json::json!({ "url": format!("{base}/good.png") }).to_string(),
        source: "qqmusic".into(),
        score: 0.65,
    });
    // Valid tail candidate past >500 failing rows.
    batch.push(NewEnrichCandidate {
        track_id: Some(tail_track_id),
        album_id: None,
        kind: "lyrics".into(),
        payload_json: serde_json::json!({ "format": "plain", "content": "Tail lyric" }).to_string(),
        source: "lrclib".into(),
        score: 0.70,
    });
    lib.insert_enrich_candidates(batch).await?;

    let applied = core.accept_all_candidates().await?;
    assert_eq!(applied, 2, "fallback artwork + tail lyrics must both apply");
    assert!(core.artwork(fallback_track.id).await?.is_some());
    assert_eq!(
        core.lyrics(tail_track_id).await?.map(|l| l.content),
        Some("Tail lyric".into())
    );
    // Unrecoverable candidates remain pending (for retry/reject), while dead high-score sibling
    // on the fallback album was rejected once the working fallback succeeded.
    assert_eq!(core.pending_candidate_count().await?, fail_count as u64);

    server.abort();
    drop(lib);
    drop(core);
    Ok(())
}

#[tokio::test]
async fn accept_all_candidates_deduplicates_same_album_tracks_and_dismisses_stale() -> Result<()> {
    let sb = Sandbox::new("album-dedup");
    let (core, lib) = sb.core_and_lib("core")?;
    let source = sb.local_source(&core, "music").await?;
    let red = solid_png([220, 20, 20]);
    let blue = solid_png([20, 40, 220]);
    let green = solid_png([20, 200, 40]);
    let red_hash = lekis_enrich::artwork_ingest::hash_bytes(&red);
    let green_hash = lekis_enrich::artwork_ingest::hash_bytes(&green);

    let (base, server) =
        start_image_server(vec![("/red.png", Some(red)), ("/blue.png", Some(blue))]).await;

    let ids = seed_tracks(
        &lib,
        source,
        vec![
            ("a1.flac", "Album A Track 1", Some("Shared Album")),
            ("a2.flac", "Album A Track 2", Some("Shared Album")),
            ("b1.flac", "Already Covered", Some("Covered Album")),
        ],
    )
    .await?;
    let a1 = core.get_track(ids[0]).await?;
    let a2 = core.get_track(ids[1]).await?;
    let b1 = core.get_track(ids[2]).await?;
    assert_eq!(a1.album_id, a2.album_id);

    // Pre-set user artwork on Album B / Track b1.
    core.set_artwork_from_image(green, vec![b1.id], b1.album_id)
        .await?;

    // Add a plugin-only track that must never accept local artwork candidates.
    let plugin_src = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Plugin,
            name: "plugin-src".into(),
            addresses: vec![],
            root_path: "test.plugin".into(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;
    let plugin_tracks = lib
        .append_plugin_tracks(
            plugin_src,
            vec![RemoteTrackRow {
                external_id: "pl-1".into(),
                title: "Online Track".into(),
                ..Default::default()
            }],
        )
        .await?;
    let plugin_track_id = plugin_tracks[0].id;

    lib.insert_enrich_candidates(vec![
        NewEnrichCandidate {
            track_id: Some(a1.id),
            album_id: a1.album_id,
            kind: "artwork".into(),
            payload_json: serde_json::json!({ "url": format!("{base}/red.png") }).to_string(),
            source: "qqmusic".into(),
            score: 0.81,
        },
        NewEnrichCandidate {
            track_id: Some(a2.id),
            album_id: a2.album_id,
            kind: "artwork".into(),
            payload_json: serde_json::json!({ "url": format!("{base}/blue.png") }).to_string(),
            source: "netease".into(),
            score: 0.62,
        },
        NewEnrichCandidate {
            track_id: Some(b1.id),
            album_id: b1.album_id,
            kind: "artwork".into(),
            payload_json: serde_json::json!({ "url": format!("{base}/blue.png") }).to_string(),
            source: "netease".into(),
            score: 0.84,
        },
        NewEnrichCandidate {
            track_id: Some(plugin_track_id),
            album_id: None,
            kind: "artwork".into(),
            payload_json: serde_json::json!({ "url": format!("{base}/blue.png") }).to_string(),
            source: "itunes".into(),
            score: 0.80,
        },
    ])
    .await?;

    let applied = core.accept_all_candidates().await?;
    assert_eq!(applied, 1, "only Shared Album should be applied once");
    assert_eq!(core.pending_candidate_count().await?, 0);

    // Both tracks on Shared Album inherit the winning red cover.
    assert_eq!(
        core.artwork(a1.id).await?.map(|a| a.hash),
        Some(red_hash.clone())
    );
    assert_eq!(core.artwork(a2.id).await?.map(|a| a.hash), Some(red_hash));

    // Already-covered track kept its original green user cover.
    assert_eq!(core.artwork(b1.id).await?.map(|a| a.hash), Some(green_hash));

    // Plugin-only track stayed uncovered.
    assert!(core.artwork(plugin_track_id).await?.is_none());

    let states = candidate_states(&lib).await?;
    let accepted = states.values().filter(|s| s.as_str() == "accepted").count();
    let rejected = states.values().filter(|s| s.as_str() == "rejected").count();
    assert_eq!(accepted, 1);
    assert_eq!(rejected, 3);

    server.abort();
    drop(lib);
    drop(core);
    Ok(())
}

#[tokio::test]
async fn single_accept_candidate_records_accepted_state_and_dismisses_siblings() -> Result<()> {
    let sb = Sandbox::new("single-accept");
    let (core, lib) = sb.core_and_lib("core")?;
    let source = sb.local_source(&core, "music").await?;
    let (base, server) = start_image_server(vec![
        ("/one.png", Some(solid_png([90, 60, 200]))),
        ("/two.png", Some(solid_png([200, 160, 30]))),
    ])
    .await;

    let ids = seed_tracks(&lib, source, vec![("s1.flac", "Solo", Some("Solo Album"))]).await?;
    let track = core.get_track(ids[0]).await?;

    lib.insert_enrich_candidates(vec![
        NewEnrichCandidate {
            track_id: Some(track.id),
            album_id: track.album_id,
            kind: "artwork".into(),
            payload_json: serde_json::json!({ "url": format!("{base}/one.png") }).to_string(),
            source: "qqmusic".into(),
            score: 0.78,
        },
        NewEnrichCandidate {
            track_id: Some(track.id),
            album_id: track.album_id,
            kind: "artwork".into(),
            payload_json: serde_json::json!({ "url": format!("{base}/two.png") }).to_string(),
            source: "netease".into(),
            score: 0.61,
        },
    ])
    .await?;

    let pending = core.pending_candidates(10).await?;
    assert_eq!(pending.len(), 2);
    let chosen_id = pending[0].id;
    let sibling_id = pending[1].id;

    core.accept_candidate(chosen_id).await?;
    assert_eq!(core.pending_candidate_count().await?, 0);
    assert!(core.artwork(track.id).await?.is_some());

    let states = candidate_states(&lib).await?;
    assert_eq!(states.get(&chosen_id).map(String::as_str), Some("accepted"));
    assert_eq!(
        states.get(&sibling_id).map(String::as_str),
        Some("rejected")
    );

    server.abort();
    drop(lib);
    drop(core);
    Ok(())
}

#[tokio::test]
async fn unknown_candidate_kinds_are_not_deduplicated_against_each_other() -> Result<()> {
    let sb = Sandbox::new("unknown-kind");
    let (core, lib) = sb.core_and_lib("core")?;
    let source = sb.local_source(&core, "music").await?;
    let ids = seed_tracks(&lib, source, vec![("u1.flac", "Unknown Kind", None)]).await?;

    lib.insert_enrich_candidates(vec![
        NewEnrichCandidate {
            track_id: Some(ids[0]),
            album_id: None,
            kind: "future_ext".into(),
            payload_json: r#"{"note":"a"}"#.into(),
            source: "src-a".into(),
            score: 0.70,
        },
        NewEnrichCandidate {
            track_id: Some(ids[0]),
            album_id: None,
            kind: "future_ext".into(),
            payload_json: r#"{"note":"b"}"#.into(),
            source: "src-b".into(),
            score: 0.65,
        },
    ])
    .await?;

    let applied = core.accept_all_candidates().await?;
    assert_eq!(applied, 2);
    assert_eq!(core.pending_candidate_count().await?, 0);

    let states = candidate_states(&lib).await?;
    assert!(states.values().all(|s| s == "accepted"));

    drop(lib);
    drop(core);
    Ok(())
}
