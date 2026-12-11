//! Tests for lyrics cascade behavior with original, deterministic providers.
use super::*;
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc,
};

struct Provider {
    result: Result<Vec<Candidate<LyricsPayload>>>,
    calls: Arc<AtomicUsize>,
}
#[async_trait::async_trait]
impl LyricsProvider for Provider {
    fn name(&self) -> &str {
        "test"
    }
    async fn find_lyrics(&self, _: &TrackHint) -> Result<Vec<Candidate<LyricsPayload>>> {
        self.calls.fetch_add(1, Ordering::SeqCst);
        self.result.clone()
    }
}
fn candidate(format: LyricsFormat, confidence: f32) -> Candidate<LyricsPayload> {
    Candidate {
        payload: LyricsPayload {
            format,
            content: format!("{format:?} original fixture"),
        },
        source: "lrclib".into(),
        matched: TrackHint {
            title: "勇者".into(),
            artists: vec!["YOASOBI".into()],
            duration_ms: 196_000,
            ..Default::default()
        },
        provider_confidence: confidence,
    }
}
pub(super) fn pipeline(
    results: Vec<Result<Vec<Candidate<LyricsPayload>>>>,
) -> (EnrichPipeline, Vec<Arc<AtomicUsize>>) {
    let mut calls = Vec::new();
    let lyrics_providers = results
        .into_iter()
        .map(|result| {
            let count = Arc::new(AtomicUsize::new(0));
            calls.push(count.clone());
            Box::new(Provider {
                result,
                calls: count,
            }) as Box<dyn LyricsProvider>
        })
        .collect();
    (
        EnrichPipeline {
            lyrics_providers,
            artwork_providers: vec![],
            registry: None,
            credentials: Arc::new(crate::platform::MemoryCredentialStore::default()),
            cache_dir: std::env::temp_dir(),
            artist_images: None,
            artist_lock: Default::default(),
            artist_tried: Default::default(),
        },
        calls,
    )
}
#[tokio::test]
async fn lyrics_cascade_prefers_strong_synced_without_double_scoring_and_stops() {
    let (pipeline, calls) = pipeline(vec![
        Ok(vec![candidate(LyricsFormat::Plain, 0.99)]),
        Ok(vec![candidate(LyricsFormat::Lrc, 0.87)]),
        Err(LekisError::internal("must not run")),
    ]);
    let found = pipeline
        .query_lyrics_cascade(&TrackHint::default())
        .await
        .unwrap();
    assert_eq!(found[0].payload.format, LyricsFormat::Lrc);
    assert_eq!(found[0].provider_confidence, 0.87);
    assert_eq!(
        calls
            .iter()
            .map(|n| n.load(Ordering::SeqCst))
            .collect::<Vec<_>>(),
        vec![1, 1, 0]
    );
    let (pipeline, _) = self::pipeline(vec![
        Ok(vec![candidate(LyricsFormat::Lrc, 0.70)]),
        Ok(vec![candidate(LyricsFormat::Plain, 0.90)]),
    ]);
    assert_eq!(
        pipeline
            .query_lyrics_cascade(&TrackHint::default())
            .await
            .unwrap()[0]
            .payload
            .format,
        LyricsFormat::Plain
    );
}
#[tokio::test]
async fn lyrics_cascade_distinguishes_no_result_errors_and_usable_fallback() {
    let (pipeline, _) = pipeline(vec![Ok(vec![]), Ok(vec![])]);
    assert!(pipeline
        .query_lyrics_cascade(&TrackHint::default())
        .await
        .unwrap()
        .is_empty());
    let (pipeline, _) = self::pipeline(vec![
        Err(LekisError::new(ErrorCode::Network, "offline")),
        Ok(vec![]),
    ]);
    assert_eq!(
        pipeline
            .query_lyrics_cascade(&TrackHint::default())
            .await
            .unwrap_err()
            .code,
        ErrorCode::Network
    );
    let (pipeline, _) = self::pipeline(vec![
        Ok(vec![candidate(LyricsFormat::Plain, 0.90)]),
        Err(LekisError::new(ErrorCode::Network, "offline")),
    ]);
    assert_eq!(
        pipeline
            .query_lyrics_cascade(&TrackHint::default())
            .await
            .unwrap()
            .len(),
        1
    );
}
pub(super) async fn library(name: &str) -> (std::path::PathBuf, Library, TrackId) {
    library_with_kind(name, SourceKind::Local).await
}
pub(super) async fn library_with_kind(
    name: &str,
    kind: SourceKind,
) -> (std::path::PathBuf, Library, TrackId) {
    let root = std::env::temp_dir().join(format!("lekis-lyrics-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).unwrap();
    let library = Library::open(&root.join("library.sqlite")).unwrap();
    let source = library
        .add_source(SourceConfig {
            id: None,
            kind,
            name: "test".into(),
            addresses: vec![],
            root_path: "/music".into(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await
        .unwrap();
    library
        .upsert_scanned(vec![lekis_library::ScannedFile {
            source_id: source,
            path: "a.flac".into(),
            size: 1,
            mtime_ms: 1,
            tags: lekis_library::ScannedTags {
                title: "勇者".into(),
                artists: vec!["YOASOBI".into()],
                duration_ms: 196_000,
                ..Default::default()
            },
        }])
        .await
        .unwrap();
    let id = library
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap()[0]
        .id;
    (root, library, id)
}
#[tokio::test]
async fn manual_search_keeps_metadata_and_binding_across_reopen() {
    let (root, library, id) = library("manual-search").await;
    let mut first = candidate(LyricsFormat::Lrc, 0.92);
    first.matched.title = "舞台 (Live)".into();
    first.matched.album = Some("Live at dawn".into());
    let mut second = first.clone();
    second.matched.title = "舞台 (Remix)".into();
    second.matched.duration_ms = 199000;
    let (pipeline, calls) = pipeline(vec![Ok(vec![first]), Ok(vec![second])]);
    let previous = library
        .save_lyrics(
            id,
            Lyrics {
                source: "manual".into(),
                content: "existing".into(),
                format: LyricsFormat::Plain,
                confidence: 1.0,
                offset_ms: 350,
            },
        )
        .await
        .unwrap();
    library.activate_lyrics(id, previous).await.unwrap();
    let hits = pipeline
        .manual_lyric_search(&library, id, "舞台".into(), "艺人".into())
        .await
        .unwrap();
    assert_eq!(hits.len(), 2);
    assert_ne!(hits[0].row.id, hits[1].row.id);
    assert_eq!(hits[1].title.as_deref(), Some("舞台 (Remix)"));
    assert_eq!(hits[1].artists, ["YOASOBI"]);
    assert_eq!(hits[1].duration_ms, Some(199000));
    assert_eq!(
        library.active_lyrics(id).await.unwrap().unwrap().offset_ms,
        350
    );
    assert!(calls
        .iter()
        .all(|counter| counter.load(Ordering::SeqCst) == 1));
    library.activate_lyrics(id, hits[1].row.id).await.unwrap();
    let repeated = pipeline
        .manual_lyric_search(&library, id, "舞台".into(), "艺人".into())
        .await
        .unwrap();
    assert_eq!(repeated[1].row.id, hits[1].row.id);
    library
        .activate_lyrics_if_empty(id, previous)
        .await
        .unwrap();
    library
        .save_lyrics(
            id,
            Lyrics {
                source: "embedded".into(),
                content: "late result".into(),
                ..hits[0].row.lyrics.clone()
            },
        )
        .await
        .unwrap();
    drop(library);
    let reopened = Library::open(&root.join("library.sqlite")).unwrap();
    let versions = reopened.stored_lyric_versions(id).await.unwrap();
    assert_eq!(versions.len(), 4);
    assert!(versions[0].row.is_active);
    assert_eq!(versions[0].row.id, hits[1].row.id);
    assert_eq!(versions[0].album.as_deref(), Some("Live at dawn"));
    drop(reopened);
    let _ = std::fs::remove_dir_all(root);
}

#[tokio::test]
async fn lyrics_fetch_force_preserves_selection_and_candidates_are_selectable() {
    let (root, library, id) = library("force").await;
    let (pipeline, calls) = pipeline(vec![Ok(vec![
        candidate(LyricsFormat::Lrc, 0.87),
        candidate(LyricsFormat::Lrc, 0.87),
        candidate(LyricsFormat::Plain, 0.65),
    ])]);
    assert!(pipeline.fetch_lyrics(&library, id, false).await.unwrap());
    assert_eq!(
        library.active_lyrics(id).await.unwrap().unwrap().format,
        LyricsFormat::Lrc
    );
    assert_eq!(
        library.list_lyrics(id).await.unwrap().len(),
        2,
        "review candidate available for manual selection"
    );
    let plain = library
        .list_lyrics(id)
        .await
        .unwrap()
        .into_iter()
        .find(|row| row.lyrics.format == LyricsFormat::Plain)
        .unwrap();
    library.activate_lyrics(id, plain.id).await.unwrap();
    assert!(!pipeline.fetch_lyrics(&library, id, false).await.unwrap());
    assert_eq!(calls[0].load(Ordering::SeqCst), 1);
    assert!(pipeline.fetch_lyrics(&library, id, true).await.unwrap());
    assert_eq!(calls[0].load(Ordering::SeqCst), 2);
    assert_eq!(
        library.active_lyrics(id).await.unwrap().unwrap().format,
        LyricsFormat::Plain,
        "explicit retry respects selected version"
    );
    assert_eq!(
        library.list_lyrics(id).await.unwrap().len(),
        2,
        "retry does not duplicate versions"
    );
    drop(library);
    let _ = std::fs::remove_dir_all(root);
}

#[tokio::test]
async fn on_demand_lookup_shows_strong_review_candidate() {
    let (root, library, id) = library("on-demand-review").await;
    let (pipeline, _) = pipeline(vec![Ok(vec![candidate(LyricsFormat::Lrc, 0.84)])]);
    assert!(pipeline.fetch_lyrics(&library, id, false).await.unwrap());
    let active = library.active_lyrics(id).await.unwrap().unwrap();
    assert_eq!(active.format, LyricsFormat::Lrc);
    assert!(
        library
            .list_pending_candidates(10)
            .await
            .unwrap()
            .is_empty(),
        "the displayed candidate must not stay in the review queue"
    );
    drop(library);
    let _ = std::fs::remove_dir_all(root);
}

#[tokio::test]
async fn on_demand_lookup_shows_strong_plain_candidate() {
    let (root, library, id) = library("on-demand-plain").await;
    let (pipeline, _) = pipeline(vec![Ok(vec![candidate(LyricsFormat::Plain, 0.84)])]);
    assert!(pipeline.fetch_lyrics(&library, id, false).await.unwrap());
    assert_eq!(
        library.active_lyrics(id).await.unwrap().unwrap().format,
        LyricsFormat::Plain
    );
    drop(library);
    let _ = std::fs::remove_dir_all(root);
}

#[tokio::test]
async fn batch_enrichment_keeps_strong_review_candidate_inactive() {
    let (root, library, id) = library("batch-review").await;
    let (pipeline, _) = pipeline(vec![]);
    pipeline
        .apply_lyrics(
            &library,
            id,
            &TrackHint::default(),
            vec![candidate(LyricsFormat::Lrc, 0.84)],
            false,
        )
        .await
        .unwrap();
    assert!(library.active_lyrics(id).await.unwrap().is_none());
    assert_eq!(library.list_pending_candidates(10).await.unwrap().len(), 1);
    drop(library);
    let _ = std::fs::remove_dir_all(root);
}

#[tokio::test]
async fn builtin_qq_reuses_the_selected_plugin_version_and_pending_review() {
    let (root, library, id) = library("qq-upgrade").await;
    let mut qq = candidate(LyricsFormat::Lrc, 0.72);
    qq.source = format!("plugin:{QQ_EXAMPLE_ID}");
    let hint = qq.matched.clone();
    let (pipeline, _) = pipeline(vec![]);
    pipeline
        .apply_lyrics(&library, id, &hint, vec![qq.clone()], false)
        .await
        .unwrap();
    let selected = library.list_lyrics(id).await.unwrap()[0].id;
    library.activate_lyrics(id, selected).await.unwrap();

    qq.source = QqLyrics::NAME.into();
    pipeline
        .apply_lyrics(&library, id, &hint, vec![qq], false)
        .await
        .unwrap();
    let versions = library.list_lyrics(id).await.unwrap();
    assert_eq!(versions.len(), 1);
    assert_eq!(versions[0].id, selected);
    assert!(versions[0].is_active);
    assert_eq!(library.list_pending_candidates(10).await.unwrap().len(), 1);
    drop(library);
    let mut retries_left = 40;
    loop {
        match std::fs::remove_dir_all(&root) {
            Ok(()) => break,
            Err(error) if cfg!(windows) && error.raw_os_error() == Some(32) && retries_left > 0 => {
                retries_left -= 1;
                tokio::time::sleep(std::time::Duration::from_millis(50)).await;
            }
            Err(error) => panic!("failed to remove {}: {error}", root.display()),
        }
    }
}
