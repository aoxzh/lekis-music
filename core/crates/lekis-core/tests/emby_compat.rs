//! End-to-end Emby 4.8 / 4.9 compatibility integration tests.
//!
//! Verifies real-world Emby server behavior through `LekisCore`:
//! - Auto `/emby` prefix probing & caching (never `/emby/emby`)
//! - `X-Emby-Token` + `X-Emby-Authorization` headers on every call
//! - API key auth where `/Users/Me` returns 404 and `/Users` returns user list
//! - Multi-page catalog scan (600+ tracks across 2 pages of `PAGE_SIZE = 500`)
//!   with explicit JSON `null` fields, negative ints, integer IDs, and no `MediaSources`
//! - Failover from unreachable Primary URL to working Fallback URL, AND
//!   preserving Primary's `Auth`/`InvalidArgument` error without broken Fallback masking it
//! - Authenticated album artwork fetch + local caching
//! - Favorite write-back (`set_loved`) using resolved `user_id`
//! - Remote playlist sync + create (query params) + delete (`DELETE /emby/Items?Ids=...`)
//! - `login_media_server` storing `AccessToken` directly into `CredentialStore`

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use axum::{
    extract::{Path, Query, State},
    http::{HeaderMap, StatusCode},
    routing::{delete, get, post},
    Json, Router,
};
use lekis_core::{
    CoreConfig, CredentialStore, EventListener, LekisCore, MemoryCredentialStore, PlatformServices,
};
use lekis_types::{CoreEvent, ErrorCode, SourceConfig, SourceKind, TrackSort};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, HashMap},
    sync::{Arc, Mutex},
};
use tokio::sync::mpsc;

struct Listener(mpsc::UnboundedSender<CoreEvent>);
impl EventListener for Listener {
    fn on_event(&self, event: CoreEvent) {
        let _ = self.0.send(event);
    }
}

#[derive(Default)]
struct EmbyMockState {
    expected_token: String,
    png_bytes: Vec<u8>,
    loved_calls: Mutex<Vec<(String, bool)>>,
    created_playlists: Mutex<Vec<(String, Vec<String>)>>,
    deleted_playlists: Mutex<Vec<String>>,
    items_queries: Mutex<Vec<HashMap<String, String>>>,
    users_me_hits: Mutex<u32>,
}

fn check_emby_headers(headers: &HeaderMap, expected_token: &str) -> Result<(), StatusCode> {
    let tok = headers
        .get("x-emby-token")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default();
    if tok != expected_token {
        return Err(StatusCode::UNAUTHORIZED);
    }
    let auth = headers
        .get("x-emby-authorization")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default();
    if !auth.starts_with("Emby Client=\"Lekis Music\"") || !auth.contains("Token=\"") {
        return Err(StatusCode::BAD_REQUEST);
    }
    Ok(())
}

async fn spawn_emby_49_server(expected_token: &str) -> (String, Arc<EmbyMockState>) {
    let mut png_bytes = Vec::new();
    image::RgbImage::from_pixel(8, 8, image::Rgb([30, 120, 200]))
        .write_to(
            &mut std::io::Cursor::new(&mut png_bytes),
            image::ImageFormat::Png,
        )
        .unwrap();

    let state = Arc::new(EmbyMockState {
        expected_token: expected_token.to_string(),
        png_bytes,
        ..Default::default()
    });

    let app = Router::new()
        .route(
            "/emby/System/Info",
            get(
                |State(st): State<Arc<EmbyMockState>>, headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return (code, Json(json!({})));
                    }
                    (
                        StatusCode::OK,
                        Json(json!({
                            "Id": 100,
                            "ServerName": "Studio Emby 4.9",
                            "Version": "4.9.0.32",
                            "ProductName": "Emby Server"
                        })),
                    )
                },
            ),
        )
        .route(
            "/emby/Users/Me",
            get(|State(st): State<Arc<EmbyMockState>>| async move {
                *st.users_me_hits.lock().unwrap() += 1;
                StatusCode::NOT_FOUND
            }),
        )
        .route(
            "/emby/Users",
            get(
                |State(st): State<Arc<EmbyMockState>>, headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return (code, Json(json!([])));
                    }
                    (
                        StatusCode::OK,
                        Json(json!([
                            {
                                "Id": "u-disabled",
                                "Name": "OldAdmin",
                                "Policy": { "IsAdministrator": true, "IsDisabled": true }
                            },
                            {
                                "Id": "u-emby-1",
                                "Name": "MusicAdmin",
                                "Policy": { "IsAdministrator": true, "IsDisabled": false }
                            }
                        ])),
                    )
                },
            ),
        )
        .route(
            "/emby/Users/AuthenticateByName",
            post(
                |State(st): State<Arc<EmbyMockState>>,
                 headers: HeaderMap,
                 Json(body): Json<Value>| async move {
                    let auth = headers
                        .get("x-emby-authorization")
                        .and_then(|v| v.to_str().ok())
                        .unwrap_or_default();
                    if !auth.starts_with("Emby Client=\"Lekis Music\"") {
                        return (StatusCode::BAD_REQUEST, Json(json!({})));
                    }
                    let user = body["Username"].as_str().unwrap_or_default();
                    let pw = body["Pw"].as_str().unwrap_or_default();
                    if user == "alice" && pw == "pass123" {
                        (
                            StatusCode::OK,
                            Json(json!({
                                "AccessToken": st.expected_token,
                                "User": { "Id": "u-emby-1", "Name": "alice" }
                            })),
                        )
                    } else {
                        (StatusCode::UNAUTHORIZED, Json(json!({})))
                    }
                },
            ),
        )
        .route(
            "/emby/Users/{uid}/Items",
            get(
                |State(st): State<Arc<EmbyMockState>>,
                 Path(uid): Path<String>,
                 Query(params): Query<HashMap<String, String>>,
                 headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return (code, Json(json!({})));
                    }
                    assert_eq!(uid, "u-emby-1");
                    let item_type = params
                        .get("IncludeItemTypes")
                        .map(String::as_str)
                        .unwrap_or_default();
                    if item_type == "Playlist" {
                        return (
                            StatusCode::OK,
                            Json(json!({
                                "Items": [
                                    { "Id": "pl-emby-1", "Name": "Emby Favs", "ChildCount": 2 }
                                ],
                                "TotalRecordCount": 1
                            })),
                        );
                    }

                    st.items_queries.lock().unwrap().push(params.clone());
                    let fields = params.get("Fields").map(String::as_str).unwrap_or_default();
                    assert!(
                        !fields.contains("MediaSources"),
                        "Emby list_tracks must not request MediaSources: {fields}"
                    );
                    assert!(
                        !fields.contains("DateCreated"),
                        "Emby list_tracks must not request DateCreated: {fields}"
                    );

                    let start: usize = params
                        .get("StartIndex")
                        .and_then(|s| s.parse().ok())
                        .unwrap_or(0);
                    let limit: usize = params
                        .get("Limit")
                        .and_then(|s| s.parse().ok())
                        .unwrap_or(500);
                    const TOTAL: usize = 510;
                    if start >= TOTAL {
                        return (
                            StatusCode::OK,
                            Json(json!({ "Items": [], "TotalRecordCount": TOTAL })),
                        );
                    }
                    let end = (start + limit).min(TOTAL);
                    let items: Vec<Value> = (start..end)
                        .map(|i| {
                            if i == 505 {
                                // Page 2 dirty Emby 4.8/4.9 item: nulls, negative ints, int IDs.
                                json!({
                                    "Id": 900505,
                                    "Name": "Dirty Emby Track",
                                    "Album": "Emby Essentials",
                                    "AlbumId": 777,
                                    "ParentIndexNumber": -1,
                                    "IndexNumber": -2,
                                    "RunTimeTicks": -50000,
                                    "Artists": null,
                                    "ArtistItems": [null, { "Id": 42, "Name": "Null Safe Artist" }],
                                    "AlbumArtists": null,
                                    "AlbumArtist": "Emby Collective",
                                    "ImageTags": { "Primary": null },
                                    "AlbumPrimaryImageTag": "alb-777-tag",
                                    "ProviderIds": {
                                        "MusicBrainzRecording": "mbid-dirty-505",
                                        "MusicBrainzTrack": null
                                    }
                                })
                            } else {
                                json!({
                                    "Id": format!("emby-tr-{i:04}"),
                                    "Name": format!("Track {i:04}"),
                                    "Album": "Emby Essentials",
                                    "AlbumId": 777,
                                    "ParentIndexNumber": 1,
                                    "IndexNumber": (i + 1) as i32,
                                    "RunTimeTicks": 2_000_000_000_i64,
                                    "Artists": ["Emby Artist"],
                                    "AlbumArtists": [{ "Id": "ar-1", "Name": "Emby Collective" }],
                                    "ImageTags": { "Primary": format!("img-{i}") },
                                    "ProviderIds": { "MusicBrainzTrack": format!("mbid-{i:04}") }
                                })
                            }
                        })
                        .collect();
                    (
                        StatusCode::OK,
                        Json(json!({ "Items": items, "TotalRecordCount": TOTAL })),
                    )
                },
            ),
        )
        .route(
            "/emby/Playlists/{pid}/Items",
            get(
                |State(st): State<Arc<EmbyMockState>>,
                 Path(pid): Path<String>,
                 headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return (code, Json(json!({})));
                    }
                    assert_eq!(pid, "pl-emby-1");
                    (
                        StatusCode::OK,
                        Json(json!({
                            "Items": [
                                { "Id": "emby-tr-0000", "PlaylistItemId": "entry-0" },
                                { "Id": "900505", "PlaylistItemId": "entry-1" }
                            ],
                            "TotalRecordCount": 2
                        })),
                    )
                },
            ),
        )
        .route(
            "/emby/Playlists",
            post(
                |State(st): State<Arc<EmbyMockState>>,
                 Query(params): Query<HashMap<String, String>>,
                 headers: HeaderMap,
                 body: String| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return (code, Json(json!({})));
                    }
                    assert!(body.is_empty(), "Emby POST /Playlists must have empty body");
                    assert_eq!(params.get("MediaType").map(String::as_str), Some("Audio"));
                    assert_eq!(params.get("UserId").map(String::as_str), Some("u-emby-1"));
                    let name = params.get("Name").cloned().unwrap_or_default();
                    let ids: Vec<String> = params
                        .get("Ids")
                        .map(|s| s.split(',').map(str::to_string).collect())
                        .unwrap_or_default();
                    st.created_playlists.lock().unwrap().push((name, ids));
                    (StatusCode::OK, Json(json!({ "Id": "pl-created-1" })))
                },
            ),
        )
        .route(
            "/emby/Items",
            delete(
                |State(st): State<Arc<EmbyMockState>>,
                 Query(params): Query<HashMap<String, String>>,
                 headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return code;
                    }
                    let ids = params.get("Ids").cloned().unwrap_or_default();
                    st.deleted_playlists.lock().unwrap().push(ids);
                    StatusCode::NO_CONTENT
                },
            ),
        )
        .route(
            "/emby/Items/{id}/Images/Primary",
            get(
                |State(st): State<Arc<EmbyMockState>>,
                 Path(_id): Path<String>,
                 headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return (code, Vec::new());
                    }
                    (StatusCode::OK, st.png_bytes.clone())
                },
            ),
        )
        .route(
            "/emby/Users/{uid}/FavoriteItems/{id}",
            post(
                |State(st): State<Arc<EmbyMockState>>,
                 Path((uid, id)): Path<(String, String)>,
                 headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return code;
                    }
                    assert_eq!(uid, "u-emby-1");
                    st.loved_calls.lock().unwrap().push((id, true));
                    StatusCode::OK
                },
            )
            .delete(
                |State(st): State<Arc<EmbyMockState>>,
                 Path((uid, id)): Path<(String, String)>,
                 headers: HeaderMap| async move {
                    if let Err(code) = check_emby_headers(&headers, &st.expected_token) {
                        return code;
                    }
                    assert_eq!(uid, "u-emby-1");
                    st.loved_calls.lock().unwrap().push((id, false));
                    StatusCode::OK
                },
            ),
        )
        .with_state(state.clone());

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });
    (format!("http://{addr}"), state)
}

#[tokio::test]
async fn emby_49_e2e_login_failover_multipage_scan_artwork_loved_and_playlists() {
    let (emby_url, state) = spawn_emby_49_server("emby-api-secret").await;
    let tmp = std::env::temp_dir().join(format!(
        "lekis-emby-compat-{}-{}",
        std::process::id(),
        lekis_types::now_ms()
    ));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();

    let creds = Arc::new(MemoryCredentialStore::default());
    let core = LekisCore::with_runtime(
        CoreConfig::for_tests(&tmp),
        PlatformServices {
            credentials: creds.clone(),
        },
        tokio::runtime::Handle::current(),
    )
    .unwrap();

    // 1. Password login stores AccessToken in CredentialStore and returns resolved_base_url + user_id.
    let bad_kind = core
        .login_media_server(
            SourceKind::Plex,
            emby_url.clone(),
            "alice".into(),
            "pass123".into(),
            "cred:emby".into(),
        )
        .await
        .unwrap_err();
    assert_eq!(bad_kind.code, ErrorCode::InvalidArgument);

    let wrong_pw = core
        .login_media_server(
            SourceKind::Emby,
            emby_url.clone(),
            "alice".into(),
            "wrong".into(),
            "cred:emby".into(),
        )
        .await
        .unwrap_err();
    assert_eq!(wrong_pw.code, ErrorCode::Auth);
    assert!(creds.get("cred:emby").is_none());

    let login = core
        .login_media_server(
            SourceKind::Emby,
            emby_url.clone(),
            "alice".into(),
            "pass123".into(),
            "cred:emby".into(),
        )
        .await
        .unwrap();
    assert_eq!(login.user_id, "u-emby-1");
    assert_eq!(login.server_name.as_deref(), Some("Studio Emby 4.9"));
    assert_eq!(login.resolved_base_url, format!("{emby_url}/emby"));
    assert_eq!(creds.get("cred:emby").as_deref(), Some("emby-api-secret"));

    // 2. Failover error preservation: Primary returns Auth (401), dead Fallback must NOT mask it!
    creds.set("cred:bad", "wrong-key").unwrap();
    let bad_auth_err = core
        .test_source(SourceConfig {
            id: None,
            kind: SourceKind::Emby,
            name: "Bad Auth".into(),
            addresses: vec![emby_url.clone(), "http://127.0.0.1:1".into()],
            root_path: String::new(),
            credential_ref: Some("cred:bad".into()),
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap_err();
    assert_eq!(
        bad_auth_err.code,
        ErrorCode::Auth,
        "dead fallback URL must NOT overwrite Primary Auth error: {bad_auth_err}"
    );

    // 3. Add Emby source with unreachable Primary + real Fallback URL (AND without pre-set user_id
    //    to exercise API-key /Users discovery without hitting /Users/Me), plus malformed 3rd URL.
    let (tx, mut rx) = mpsc::unbounded_channel();
    core.add_listener(Arc::new(Listener(tx)));

    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Emby,
            name: "Home Emby".into(),
            addresses: vec![
                "http://127.0.0.1:1".into(), // unreachable primary -> failover!
                emby_url.clone(),            // real Emby without /emby -> auto-probed!
                "not a valid url".into(),    // malformed fallback skipped cleanly at build time
            ],
            root_path: String::new(),
            credential_ref: Some("cred:emby".into()),
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();

    // 4. Full multi-page scan (510 tracks across 2 pages of 500, including null-field dirty item #505)
    core.start_scan(source_id).await.unwrap();
    loop {
        match tokio::time::timeout(std::time::Duration::from_secs(15), rx.recv())
            .await
            .expect("scan timed out")
            .unwrap()
        {
            CoreEvent::ScanFinished {
                source_id: sid,
                added,
                ..
            } if sid == source_id => {
                assert_eq!(
                    added, 510,
                    "all 510 Emby tracks including dirty page-2 item"
                );
                break;
            }
            CoreEvent::ScanFailed { detail, .. } => panic!("Emby scan failed: {detail}"),
            _ => {}
        }
    }
    assert_eq!(
        *state.users_me_hits.lock().unwrap(),
        0,
        "Emby must never call /Users/Me"
    );
    assert!(
        state.items_queries.lock().unwrap().len() >= 2,
        "must paginate across multiple pages"
    );

    // 5. Verify album artwork fetch + cache
    let albums = core.list_albums(TrackSort::Title, 0, 10).await.unwrap();
    assert_eq!(albums.len(), 1);
    assert_eq!(albums[0].title, "Emby Essentials");
    assert_eq!(albums[0].artist_line, "Emby Collective");
    let art = core.album_artwork(albums[0].id).await.unwrap().unwrap();
    assert_eq!(art.source, "server");

    // 6. Verify dirty page-2 track made it into library cleanly and favorite write-back hits Emby
    let mut tracks = core.album_tracks(albums[0].id, 0, 500).await.unwrap();
    tracks.extend(core.album_tracks(albums[0].id, 500, 500).await.unwrap());
    assert_eq!(tracks.len(), 510);
    let dirty = tracks
        .iter()
        .find(|t| t.title == "Dirty Emby Track")
        .expect("dirty page-2 track must be imported");
    assert_eq!(dirty.duration_ms, 0);

    core.set_loved(dirty.id, true).await.unwrap();
    // Favorite write-back is dispatched asynchronously by LibraryService; wait briefly for mock call.
    let mut observed_love = false;
    for _ in 0..40 {
        if state
            .loved_calls
            .lock()
            .unwrap()
            .iter()
            .any(|(id, loved)| id == "900505" && *loved)
        {
            observed_love = true;
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(
        observed_love,
        "set_loved must write back to Emby FavoriteItems endpoint for 900505"
    );

    // 7. Verify remote playlist synced during scan + Emby create/delete playlist protocol
    let playlists = core.list_playlists().await.unwrap();
    let synced = playlists
        .iter()
        .find(|p| p.name == "Emby Favs")
        .expect("Emby playlist must sync during scan");
    let synced_items = core.playlist_items(synced.id, 0, 20).await.unwrap();
    assert_eq!(synced_items.len(), 2);

    // Exercise direct Emby provider create_playlist (query params) + delete_playlist (`DELETE /Items?Ids=`)
    use lekis_providers::MediaServer;
    let emby_client = lekis_providers::jellyfin::Jellyfin::new(
        SourceKind::Emby,
        &emby_url,
        "emby-api-secret".into(),
    )
    .unwrap();
    let created = emby_client
        .create_playlist("New Mix", &["emby-tr-0000".into(), "900505".into()])
        .await
        .unwrap();
    assert_eq!(created.external_id, "pl-created-1");
    emby_client
        .delete_playlist(&created.external_id)
        .await
        .unwrap();
    assert_eq!(
        state.created_playlists.lock().unwrap().as_slice(),
        &[(
            "New Mix".to_string(),
            vec!["emby-tr-0000".into(), "900505".into()]
        )]
    );
    assert_eq!(
        state.deleted_playlists.lock().unwrap().as_slice(),
        &["pl-created-1".to_string()]
    );

    drop(core);
    let _ = std::fs::remove_dir_all(&tmp);
}

#[tokio::test]
async fn emby_prefilled_emby_primary_unreachable_fails_over_on_scan_and_set_loved() {
    let (emby_url, state) = spawn_emby_49_server("emby-failover-key").await;
    // Dropping TCP listener simulates an unreachable Primary without waiting on OS SYN timeout.
    let dead_listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let dead_addr = dead_listener.local_addr().unwrap();
    tokio::spawn(async move {
        while let Ok((stream, _)) = dead_listener.accept().await {
            drop(stream);
        }
    });
    let dead_emby = format!("http://{dead_addr}/emby");
    let live_emby = format!("{emby_url}/emby");

    let tmp = std::env::temp_dir().join(format!(
        "lekis-emby-failover-{}-{}",
        std::process::id(),
        lekis_types::now_ms()
    ));
    let _ = std::fs::remove_dir_all(&tmp);
    std::fs::create_dir_all(&tmp).unwrap();

    let creds = Arc::new(MemoryCredentialStore::default());
    creds.set("cred:emby-fo", "emby-failover-key").unwrap();
    let core = LekisCore::with_runtime(
        CoreConfig::for_tests(&tmp),
        PlatformServices { credentials: creds },
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let (tx, mut rx) = mpsc::unbounded_channel();
    core.add_listener(Arc::new(Listener(tx)));

    let cfg = SourceConfig {
        id: None,
        kind: SourceKind::Emby,
        name: "Prefilled Emby Failover".into(),
        addresses: vec![dead_emby.clone(), live_emby.clone()],
        root_path: String::new(),
        credential_ref: Some("cred:emby-fo".into()),
        options: BTreeMap::new(), // no user_id -> triggers /Users probe on first call
        enabled: true,
    };
    let source_id = core.add_source(cfg.clone()).await.unwrap();

    // 1. Fresh FailoverServer (step 0 = dead /emby) must fail over on list_tracks + list_playlists.
    core.start_scan(source_id).await.unwrap();
    loop {
        match tokio::time::timeout(std::time::Duration::from_secs(15), rx.recv())
            .await
            .expect("scan timed out")
            .unwrap()
        {
            CoreEvent::ScanFinished {
                source_id: sid,
                added,
                ..
            } if sid == source_id => {
                assert_eq!(added, 510);
                break;
            }
            CoreEvent::ScanFailed { detail, .. } => panic!("failover scan failed: {detail}"),
            _ => {}
        }
    }
    let playlists = core.list_playlists().await.unwrap();
    assert!(
        playlists.iter().any(|p| p.name == "Emby Favs"),
        "list_playlists must fail over to working Fallback"
    );

    // 2. Recreate fresh unverified FailoverServer (via update_source) so `set_loved` is the VERY
    //    FIRST call hitting dead Primary `/emby` without cached user_id. Must get Network -> fail over!
    let mut updated = cfg;
    updated.id = Some(source_id);
    core.update_source(updated).await.unwrap();

    let albums = core.list_albums(TrackSort::Title, 0, 10).await.unwrap();
    let tracks = core.album_tracks(albums[0].id, 0, 10).await.unwrap();
    core.set_loved(tracks[0].id, true).await.unwrap();

    let mut observed = false;
    for _ in 0..40 {
        if !state.loved_calls.lock().unwrap().is_empty() {
            observed = true;
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(
        observed,
        "set_loved on fresh FailoverServer with dead /emby Primary must fail over to Fallback"
    );

    drop(core);
    let _ = std::fs::remove_dir_all(&tmp);
}
