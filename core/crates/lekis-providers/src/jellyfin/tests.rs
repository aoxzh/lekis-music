//! Jellyfin & Emby 4.8/4.9 协议单元测试与 Mock HTTP 测试。
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::parse::{
    parse_auth_response, parse_current_user, parse_items, parse_items_for_offset, parse_lyrics,
    parse_system_info, parse_users_response, pick_best_user,
};
use super::{encode_path_segment, escape_auth_param, has_emby_prefix, Jellyfin};
use crate::{MediaServer, StreamQuality};
use lekis_types::{ErrorCode, LyricsFormat, SourceKind};
use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::sync::{Arc, Mutex};

const ITEMS: &str = r#"{"Items":[
  {"Name":"七里香","ServerId":"abc","Id":"a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4","RunTimeTicks":2990000000,"Album":"七里香","AlbumId":"f1e2d3","Artists":["周杰伦"],"AlbumArtists":[{"Name":"周杰伦","Id":"ar-1"}],"ImageTags":{"Primary":"img-tag-1"},"ProviderIds":{"MusicBrainzTrack":"11111111-2222-3333-4444-555555555555"},"Type":"Audio"},
  {"Name":"Clocks","Id":"bbbb","RunTimeTicks":3200000000,"Album":"A Rush of Blood to the Head","AlbumArtists":[{"Name":"Coldplay"}]}
],"TotalRecordCount":2,"StartIndex":0}"#;

fn emby_user_subpath<'a>(target: &'a str, uid: &str) -> Option<&'a str> {
    target.strip_prefix("/emby/Users/")?.strip_prefix(uid)
}

#[derive(Debug, Clone)]
struct RecordedRequest {
    method: String,
    target: String,
    headers: HashMap<String, String>,
    body: String,
}

fn spawn_mock_http<F>(handler: F) -> String
where
    F: Fn(&RecordedRequest) -> (&'static str, String) + Send + Sync + 'static,
{
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let handler = Arc::new(handler);
    std::thread::spawn(move || {
        while let Ok((mut stream, _)) = listener.accept() {
            let mut raw = Vec::new();
            let mut chunk = [0u8; 4096];
            let mut header_end = None;
            let mut content_len = 0usize;
            while let Ok(n) = stream.read(&mut chunk) {
                if n == 0 {
                    break;
                }
                raw.extend_from_slice(&chunk[..n]);
                if header_end.is_none() {
                    if let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n") {
                        header_end = Some(pos + 4);
                        let head_str = String::from_utf8_lossy(&raw[..pos]);
                        for line in head_str.lines().skip(1) {
                            if let Some((k, v)) = line.split_once(':') {
                                if k.trim().eq_ignore_ascii_case("content-length") {
                                    content_len = v.trim().parse().unwrap_or(0);
                                }
                            }
                        }
                    }
                }
                if let Some(end) = header_end {
                    if raw.len() >= end + content_len {
                        break;
                    }
                }
            }
            let Some(end) = header_end else {
                continue;
            };
            let head_str = String::from_utf8_lossy(&raw[..end - 4]);
            let mut lines = head_str.lines();
            let first = lines.next().unwrap_or_default();
            let mut parts = first.split_whitespace();
            let method = parts.next().unwrap_or_default().to_string();
            let target = parts.next().unwrap_or_default().to_string();
            let mut headers = HashMap::new();
            for line in lines {
                if let Some((k, v)) = line.split_once(':') {
                    headers.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
                }
            }
            let body_bytes = &raw[end..(end + content_len).min(raw.len())];
            let req = RecordedRequest {
                method,
                target,
                headers,
                body: String::from_utf8_lossy(body_bytes).to_string(),
            };
            let (status, resp_body) = handler(&req);
            let _ = write!(
                stream,
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{resp_body}",
                resp_body.len()
            );
        }
    });
    format!("http://{addr}")
}

// ---------------------------------------------------------------------------
// 解析器与 Emby 4.8/4.9 脏数据容错测试
// ---------------------------------------------------------------------------

#[test]
fn parses_album_identity_artists_and_disc_positions() {
    let tracks = parse_items(
        r#"{"Items":[{"Id":"song","Name":"Song","Album":"Compilation","AlbumId":"album-1","Artists":["Singer"],"AlbumArtists":[{"Name":"Various Artists"}],"ParentIndexNumber":2,"IndexNumber":3}]}"#,
    )
    .unwrap();
    assert_eq!(tracks[0].external_album_id.as_deref(), Some("album-1"));
    assert_eq!(tracks[0].artists, vec!["Singer"]);
    assert_eq!(tracks[0].album_artists, vec!["Various Artists"]);
    assert_eq!((tracks[0].disc_no, tracks[0].track_no), (Some(2), Some(3)));
}

#[test]
fn parses_items_response() {
    let tracks = parse_items(ITEMS).unwrap();
    assert_eq!(tracks.len(), 2);
    assert_eq!(tracks[0].external_id, "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4");
    assert_eq!(tracks[0].title, "七里香");
    assert_eq!(tracks[0].artists, vec!["周杰伦".to_string()]);
    assert_eq!(tracks[0].album.as_deref(), Some("七里香"));
    assert_eq!(tracks[0].duration_ms, 299_000);
    assert_eq!(
        tracks[0].mbid_recording.as_deref(),
        Some("11111111-2222-3333-4444-555555555555")
    );
    assert_eq!(tracks[0].cover_id.as_deref(), Some("img-tag-1"));

    assert_eq!(tracks[1].artists, vec!["Coldplay".to_string()]);
    assert_eq!(tracks[1].cover_id.as_deref(), Some("bbbb"));
    assert_eq!(tracks[1].duration_ms, 320_000);
}

#[test]
fn emby_48_null_fields_negative_ints_int_ids_and_fallbacks_parse_cleanly() {
    // 1. Items: null & TotalRecordCount: -1
    assert!(parse_items(r#"{"Items":null,"TotalRecordCount":-1}"#)
        .unwrap()
        .is_empty());

    // 2. Full Emby 4.8/4.9 edge-case matrix
    let body = r#"{
      "Items": [
        null,
        {
          "Id": null,
          "Name": "Ghost Without Id"
        },
        {
          "Id": 1001,
          "Name": null,
          "Album": null,
          "AlbumId": 2002,
          "ParentIndexNumber": -1,
          "IndexNumber": -5,
          "RunTimeTicks": -10000,
          "Artists": null,
          "ArtistItems": [null, {"Id": 3003, "Name": "Artist From Items"}, {"Name": null}],
          "AlbumArtists": null,
          "AlbumArtist": "Singular Album Artist",
          "ImageTags": {"Primary": null, "Backdrop": "ignored"},
          "AlbumPrimaryImageTag": "alb-img-tag",
          "ProviderIds": {
            "MusicBrainzRecording": "rec-mbid-1",
            "MusicBrainzTrack": "track-mbid-2",
            "Other": null
          },
          "ChildCount": -3
        },
        {
          "Id": "track-2",
          "Name": "Only Track MBID",
          "Artists": [null, "  ", "Real Singer"],
          "AlbumArtists": [null, {"Name": null}, {"Name": "Album Band"}],
          "ImageTags": null,
          "ProviderIds": {
            "MusicBrainzRecording": null,
            "MusicBrainzTrack": "track-only-mbid"
          }
        }
      ],
      "TotalRecordCount": 4
    }"#;

    let tracks = parse_items(body).unwrap();
    assert_eq!(tracks.len(), 2, "null item and id-less item skipped");

    let t0 = &tracks[0];
    assert_eq!(t0.external_id, "1001");
    assert_eq!(t0.title, "");
    assert_eq!(t0.external_album_id.as_deref(), Some("2002"));
    assert_eq!(t0.disc_no, None, "negative ParentIndexNumber ignored");
    assert_eq!(t0.track_no, None, "negative IndexNumber ignored");
    assert_eq!(t0.duration_ms, 0, "negative RunTimeTicks clamped to 0");
    assert_eq!(t0.artists, vec!["Artist From Items"]);
    assert_eq!(t0.album_artists, vec!["Singular Album Artist"]);
    assert_eq!(t0.cover_id.as_deref(), Some("alb-img-tag"));
    assert_eq!(
        t0.mbid_recording.as_deref(),
        Some("rec-mbid-1"),
        "MusicBrainzRecording takes priority over MusicBrainzTrack"
    );

    let t1 = &tracks[1];
    assert_eq!(t1.external_id, "track-2");
    assert_eq!(t1.artists, vec!["Real Singer"]);
    assert_eq!(t1.album_artists, vec!["Album Band"]);
    assert_eq!(t1.mbid_recording.as_deref(), Some("track-only-mbid"));
    assert_eq!(t1.cover_id.as_deref(), Some("track-2"));
}

#[test]
fn pagination_stops_cleanly_at_total_record_count() {
    let body = r#"{"Items":[{"Id":"t1","Name":"One"}],"TotalRecordCount":1}"#;
    assert_eq!(parse_items_for_offset(body, 0).unwrap().len(), 1);
    assert!(parse_items_for_offset(body, 1).unwrap().is_empty());
    assert!(parse_items_for_offset(body, 5).unwrap().is_empty());
}

#[test]
fn empty_items_list_is_ok_and_html_rejected() {
    assert!(parse_items(r#"{"Items":[],"TotalRecordCount":0}"#)
        .unwrap()
        .is_empty());
    assert!(parse_items(r#"{"TotalRecordCount":0}"#).unwrap().is_empty());
    assert_eq!(
        parse_items("<html>401 Unauthorized</html>")
            .unwrap_err()
            .code,
        ErrorCode::Internal
    );
}

#[test]
fn parses_auth_system_info_and_users() {
    let auth = parse_auth_response(
        r#"{"User":{"Id":99,"Name":"alice"},"AccessToken":"tok","ServerId":"s1"}"#,
    )
    .unwrap();
    assert_eq!(auth.access_token, "tok");
    assert_eq!(auth.user.unwrap().id, "99");
    assert_eq!(
        parse_auth_response(r#"{"User":{"Id":"u"},"AccessToken":null}"#)
            .unwrap_err()
            .code,
        ErrorCode::Auth
    );

    let info = parse_system_info(
        r#"{"Id":1,"ServerName":"Emby NAS","Version":"4.9.0.30","ProductName":"Emby Server"}"#,
    )
    .unwrap();
    assert_eq!(info.server_name.as_deref(), Some("Emby NAS"));
    assert_eq!(info.version.as_deref(), Some("4.9.0.30"));

    assert_eq!(
        parse_current_user(r#"{"Id":123,"Name":"a"}"#).unwrap(),
        "123"
    );
    assert!(parse_current_user(r#"{"Id":null}"#).is_err());

    let users_arr = parse_users_response(
        r#"[
            {"Id":"u-dis","Name":"DisabledAdmin","Policy":{"IsAdministrator":true,"IsDisabled":true}},
            {"Id":"u-user","Name":"Alice","Policy":{"IsAdministrator":false,"IsDisabled":false}},
            {"Id":7,"Name":"Admin","Policy":{"IsAdministrator":true,"IsDisabled":false}}
        ]"#,
    )
    .unwrap();
    assert_eq!(
        pick_best_user(&users_arr, Some("alice")).as_deref(),
        Some("u-user")
    );
    assert_eq!(pick_best_user(&users_arr, None).as_deref(), Some("7"));

    let users_query =
        parse_users_response(r#"{"Items":[null,{"Id":"q-1","Name":"Bob","Policy":null}]}"#)
            .unwrap();
    assert_eq!(pick_best_user(&users_query, None).as_deref(), Some("q-1"));
}

#[test]
fn constructor_validates_urls_and_emby_prefix_helper() {
    for (kind, url, key) in [
        (SourceKind::Plex, "https://x", "k"),
        (SourceKind::Jellyfin, "ftp://x", "k"),
        (SourceKind::Emby, "http://bad host:8096", "k"),
        (SourceKind::Jellyfin, "https://x", "  "),
    ] {
        assert_eq!(
            Jellyfin::new(kind, url, key.into()).unwrap_err().code,
            ErrorCode::InvalidArgument
        );
    }

    assert!(has_emby_prefix("https://nas.local/emby"));
    assert!(has_emby_prefix("https://nas.local/media/EMBY"));
    assert!(!has_emby_prefix("https://nas.local"));
    assert!(!has_emby_prefix("https://nas.local/myemby"));

    assert_eq!(escape_auth_param("a\"b\\c\r\nd"), "a\\\"b\\\\cd");
    assert_eq!(encode_path_segment("a1b2-c3_d4"), "a1b2-c3_d4");
    assert_eq!(encode_path_segment("a/b"), "a%2Fb");

    let client = Jellyfin::new(SourceKind::Emby, "https://x/emby/", "secret-k".into()).unwrap();
    assert_eq!(client.resolved_base_url(), "https://x/emby");
    assert!(!format!("{client:?}").contains("secret-k"));
    let auth_hdr = client.authorization_header(true);
    assert!(auth_hdr.starts_with("Emby Client=\"Lekis Music\""));
    assert!(auth_hdr.contains("Token=\"secret-k\""));
}

#[test]
fn lyrics_parser_handles_nulls_and_ticks() {
    let timed = parse_lyrics(
        r#"{"Lyrics":[{"Start":12345670,"Text":"first"},null,{"Start":610000000,"Text":"second"}]}"#,
    )
    .unwrap()
    .unwrap();
    assert_eq!(timed.format, LyricsFormat::Lrc);
    assert_eq!(timed.content, "[00:01.234]first\n[01:01.000]second");

    let plain = parse_lyrics(r#"{"Lyrics":[{"Start":0,"Text":"first"},{"Text":"second"}]}"#)
        .unwrap()
        .unwrap();
    assert_eq!(plain.format, LyricsFormat::Plain);
    assert_eq!(plain.content, "first\nsecond");

    assert!(parse_lyrics(r#"{"Lyrics":null}"#).unwrap().is_none());
    assert!(parse_lyrics(r#"{"Lyrics":[]}"#).unwrap().is_none());
}

// ---------------------------------------------------------------------------
// Mock HTTP 协议测试（Emby 4.8/4.9 & Jellyfin）
// ---------------------------------------------------------------------------

#[tokio::test]
async fn emby_auto_emby_prefix_headers_users_list_tracks_stream_scrobble_loved_and_playlists() {
    let seen = Arc::new(Mutex::new(Vec::<RecordedRequest>::new()));
    let seen_clone = seen.clone();

    let base = spawn_mock_http(move |req| {
        seen_clone.lock().unwrap().push(req.clone());
        // Assert auth headers on every authenticated request
        assert_eq!(
            req.headers.get("x-emby-token").map(String::as_str),
            Some("emby-secret")
        );
        let auth = req
            .headers
            .get("x-emby-authorization")
            .map(String::as_str)
            .unwrap_or_default();
        assert!(
            auth.starts_with("Emby Client=\"Lekis Music\""),
            "bad auth header: {auth}"
        );
        assert!(auth.contains("Token=\"emby-secret\""));
        assert!(
            !req.target.contains("emby-secret"),
            "token must never appear in URL"
        );

        match (req.method.as_str(), req.target.as_str()) {
            ("GET", "/emby/System/Info") => (
                "200 OK",
                r#"{"ServerName":"Emby 4.9","Version":"4.9.0.30"}"#.into(),
            ),
            ("GET", "/emby/Users") => (
                "200 OK",
                r#"[{"Id":"u-admin","Name":"Admin","Policy":{"IsAdministrator":true,"IsDisabled":false}}]"#
                    .into(),
            ),
            ("GET", t)
                if emby_user_subpath(t, "u-admin")
                    .is_some_and(|p| p.starts_with("/Items?") && p.contains("IncludeItemTypes=Audio")) =>
            {
                assert!(!t.contains("MediaSources") && !t.contains("DateCreated"), "{t}");
                assert!(t.contains("Fields=ProviderIds") && t.contains("SortBy=SortName"), "{t}");
                assert!(t.contains("SortOrder=Ascending") && t.contains("EnableTotalRecordCount=true"), "{t}");
                if t.contains("StartIndex=0") {
                    (
                        "200 OK",
                        r#"{"Items":[{"Id":"tr-1","Name":"Song 1","Artists":null,"AlbumArtist":"Band","RunTimeTicks":1800000000}],"TotalRecordCount":1}"#.into(),
                    )
                } else {
                    ("200 OK", r#"{"Items":[],"TotalRecordCount":1}"#.into())
                }
            }
            ("POST", t)
                if emby_user_subpath(t, "u-admin")
                    .is_some_and(|p| p.starts_with("/PlayedItems/tr-1")) =>
            {
                assert!(t.contains("DatePlayed=2024-05-01T12%3A34%3A56Z"), "{t}");
                assert!(req.body.is_empty() && !req.headers.contains_key("content-type"));
                ("204 No Content", String::new())
            }
            ("POST", t) if emby_user_subpath(t, "u-admin") == Some("/FavoriteItems/tr-1") => ("200 OK", "{}".into()),
            ("DELETE", t) if emby_user_subpath(t, "u-admin") == Some("/FavoriteItems/tr-1") => ("200 OK", "{}".into()),
            ("POST", t) if t.starts_with("/emby/Playlists?") => {
                assert!(t.contains("Name=Road+Trip") || t.contains("Name=Road%20Trip"), "{t}");
                assert!(t.contains("Ids=tr-1%2Ctr-2") || t.contains("Ids=tr-1,tr-2"), "{t}");
                assert!(t.contains("MediaType=Audio") && t.contains("UserId=u-admin"), "{t}");
                assert!(req.body.is_empty(), "Emby create_playlist must use empty body");
                ("200 OK", r#"{"Id": 555}"#.into())
            }
            ("GET", t)
                if emby_user_subpath(t, "u-admin")
                    .is_some_and(|p| p.starts_with("/Items?") && p.contains("IncludeItemTypes=Playlist")) =>
            {
                ("200 OK", r#"{"Items":[{"Id":555,"Name":"Road Trip","ChildCount":2}]}"#.into())
            }
            ("DELETE", "/emby/Items?Ids=555") => ("204 No Content", String::new()),
            ("GET", "/emby/Items/alb-1/Images/Primary") => ("200 OK", "png-bytes".into()),
            _ => ("404 Not Found", String::new()),
        }
    });

    let client = Jellyfin::new(SourceKind::Emby, &base, "emby-secret".into()).unwrap();
    client.ping().await.unwrap();
    assert_eq!(client.resolved_base_url(), format!("{base}/emby"));

    let tracks = client.list_tracks(0, 50, None).await.unwrap();
    assert_eq!(tracks.len(), 1);
    assert_eq!(tracks[0].external_id, "tr-1");
    assert_eq!(tracks[0].artists, vec!["Band"]);
    assert!(client.list_tracks(1, 50, None).await.unwrap().is_empty());

    // Stream URLs include /emby prefix, Static=true / PlaySessionId, UserId, and both auth headers
    let direct = client
        .stream("tr-1", StreamQuality::Original)
        .await
        .unwrap();
    assert!(direct.seekable);
    assert!(direct
        .url
        .starts_with(&format!("{base}/emby/Audio/tr-1/stream?")));
    assert!(direct.url.contains("Static=true"));
    assert!(direct.url.contains("UserId=u-admin"));
    assert!(direct.headers.iter().any(|(k, _)| k == "X-Emby-Token"));
    assert!(direct
        .headers
        .iter()
        .any(|(k, v)| k == "X-Emby-Authorization" && v.starts_with("Emby ")));

    let trans = client
        .stream("tr-1", StreamQuality::Transcode { max_kbps: 256 })
        .await
        .unwrap();
    assert!(!trans.seekable);
    let parsed = reqwest::Url::parse(&trans.url).unwrap();
    assert_eq!(parsed.path(), "/emby/Audio/tr-1/universal");
    let params: HashMap<_, _> = parsed.query_pairs().into_owned().collect();
    assert_eq!(params.get("UserId").map(String::as_str), Some("u-admin"));
    assert_eq!(
        params.get("MaxStreamingBitrate").map(String::as_str),
        Some("256000")
    );
    assert!(params.get("DeviceId").is_some_and(|s| !s.is_empty()));
    assert!(params.get("PlaySessionId").is_some_and(|s| !s.is_empty()));

    // Scrobble, favorites, artwork, lyrics (None for Emby), playlists
    client.scrobble("tr-1", 1_714_566_896_000).await.unwrap();
    client.set_loved("tr-1", true).await.unwrap();
    client.set_loved("tr-1", false).await.unwrap();
    assert_eq!(
        client.album_artwork("alb-1").await.unwrap(),
        Some(b"png-bytes".to_vec())
    );
    assert!(client.lyrics("tr-1").await.unwrap().is_none());

    let pl = client
        .create_playlist("Road Trip", &["tr-1".into(), "tr-2".into()])
        .await
        .unwrap();
    assert_eq!(pl.external_id, "555");
    let pls = client.list_playlists().await.unwrap();
    assert_eq!(pls.len(), 1);
    assert_eq!(pls[0].external_id, "555");
    client.delete_playlist("555").await.unwrap();

    // Verify /Users/Me was NEVER called for Emby
    let log = seen.lock().unwrap();
    assert!(!log.iter().any(|r| r.target.contains("/Users/Me")));
    assert!(!log.iter().any(|r| r.target.contains("/emby/emby")));
}

#[tokio::test]
async fn emby_never_doubles_prefix_and_falls_back_to_users_query_and_delete_by_path() {
    let seen = Arc::new(Mutex::new(Vec::<String>::new()));
    let seen_clone = seen.clone();

    let base = spawn_mock_http(move |req| {
        seen_clone
            .lock()
            .unwrap()
            .push(format!("{} {}", req.method, req.target));
        match (req.method.as_str(), req.target.as_str()) {
            ("GET", "/emby/System/Info") => ("200 OK", r#"{"ServerName":"Subpath"}"#.into()),
            ("GET", "/emby/Users") => ("404 Not Found", String::new()),
            ("GET", "/emby/Users/Query") => (
                "200 OK",
                r#"{"Items":[{"Id":"u-q","Name":"QueryUser","Policy":{"IsAdministrator":false,"IsDisabled":false}}]}"#.into(),
            ),
            ("DELETE", "/emby/Items?Ids=pl-9") => ("405 Method Not Allowed", String::new()),
            ("DELETE", "/emby/Items/pl-9") => ("204 No Content", String::new()),
            _ => ("404 Not Found", String::new()),
        }
    });

    let client = Jellyfin::new(SourceKind::Emby, &format!("{base}/emby"), "tok".into()).unwrap();
    client.ping().await.unwrap();
    assert_eq!(client.user_id().await.unwrap().as_deref(), Some("u-q"));
    client.delete_playlist("pl-9").await.unwrap();

    let log = seen.lock().unwrap();
    assert!(!log.iter().any(|entry| entry.contains("/emby/emby")));
    assert!(log
        .iter()
        .any(|entry| entry == "DELETE /emby/Items?Ids=pl-9"));
    assert!(log.iter().any(|entry| entry == "DELETE /emby/Items/pl-9"));
}

#[tokio::test]
async fn emby_falls_back_to_root_when_emby_prefix_returns_404() {
    let base = spawn_mock_http(|req| match (req.method.as_str(), req.target.as_str()) {
        ("GET", "/emby/System/Info") => ("404 Not Found", String::new()),
        ("GET", "/System/Info") => ("200 OK", r#"{"ServerName":"RootEmby"}"#.into()),
        ("GET", "/Items/album%2Fid/Images/Primary") => ("200 OK", "image".into()),
        _ => ("404 Not Found", String::new()),
    });

    let client = Jellyfin::new(SourceKind::Emby, &base, "tok".into()).unwrap();
    client.ping().await.unwrap();
    assert_eq!(client.resolved_base_url(), base);
    assert_eq!(
        client.album_artwork("album/id").await.unwrap(),
        Some(b"image".to_vec())
    );
}

#[tokio::test]
async fn emby_login_with_password_probes_emby_prefix_and_returns_auth() {
    let base = spawn_mock_http(|req| match (req.method.as_str(), req.target.as_str()) {
        ("POST", "/emby/Users/AuthenticateByName") => {
            let auth = req
                .headers
                .get("x-emby-authorization")
                .map(String::as_str)
                .unwrap_or_default();
            assert!(auth.starts_with("Emby Client=\"Lekis Music\""));
            assert!(!auth.contains("Token="));
            assert!(req.body.contains("\"Username\":\"alice\""));
            assert!(req.body.contains("\"Pw\":\"s3cr3t\""));
            (
                "200 OK",
                r#"{"AccessToken":"fresh-emby-token","User":{"Id":"u-alice","Name":"alice"}}"#
                    .into(),
            )
        }
        ("GET", "/emby/System/Info") => {
            assert_eq!(
                req.headers.get("x-emby-token").map(String::as_str),
                Some("fresh-emby-token")
            );
            ("200 OK", r#"{"ServerName":"Home Emby"}"#.into())
        }
        _ => ("404 Not Found", String::new()),
    });

    let auth = Jellyfin::authenticate_with_password(SourceKind::Emby, &base, "alice", "s3cr3t")
        .await
        .unwrap();
    assert_eq!(auth.access_token, "fresh-emby-token");
    assert_eq!(auth.user_id, "u-alice");
    assert_eq!(auth.server_name.as_deref(), Some("Home Emby"));
    assert_eq!(auth.resolved_base_url, format!("{base}/emby"));
    assert!(!format!("{auth:?}").contains("fresh-emby-token"));
}

#[tokio::test]
async fn jellyfin_keeps_json_playlist_body_lyrics_and_admin_key_users_fallback() {
    let base = spawn_mock_http(|req| {
        match (req.method.as_str(), req.target.as_str()) {
        ("GET", "/Users/Me") => ("400 Bad Request", String::new()),
        ("GET", "/Users") => (
            "200 OK",
            r#"[{"Id":"jf-admin","Name":"Admin","Policy":{"IsAdministrator":true,"IsDisabled":false}}]"#
                .into(),
        ),
        ("POST", "/Playlists") => {
            assert!(req.body.contains("\"Name\":\"Chill\""));
            assert!(req.body.contains("\"UserId\":\"jf-admin\""));
            ("200 OK", r#"{"Id":"pl-jf-1"}"#.into())
        }
        ("GET", "/Audio/item/Lyrics") => (
            "200 OK",
            r#"{"Lyrics":[{"Start":10000000,"Text":"hello"}]}"#.into(),
        ),
        _ => ("404 Not Found", String::new()),
    }
    });

    let client = Jellyfin::new(SourceKind::Jellyfin, &base, "jf-key".into()).unwrap();
    let pl = client
        .create_playlist("Chill", &["t1".into()])
        .await
        .unwrap();
    assert_eq!(pl.external_id, "pl-jf-1");
    assert_eq!(
        client.lyrics("item").await.unwrap().unwrap().content,
        "[00:01.000]hello"
    );
    assert!(client.lyrics("missing").await.unwrap().is_none());
}

#[tokio::test]
async fn transcode_stream_requests_symphonia_compatible_mp3_container() {
    let client = Jellyfin::new(
        SourceKind::Jellyfin,
        "http://127.0.0.1:9",
        "secret-token".into(),
    )
    .unwrap()
    .with_user_id(Some("u-1".into()));

    let original = client
        .stream("item-1", StreamQuality::Original)
        .await
        .unwrap();
    assert!(original.seekable);
    assert!(original.url.contains("/Audio/item-1/stream") && original.url.contains("Static=true"));

    let transcode = client
        .stream("item-1", StreamQuality::Transcode { max_kbps: 320 })
        .await
        .unwrap();
    assert!(!transcode.seekable);
    let parsed = reqwest::Url::parse(&transcode.url).unwrap();
    assert_eq!(parsed.path(), "/Audio/item-1/universal");
    let params: HashMap<_, _> = parsed.query_pairs().into_owned().collect();
    assert_eq!(
        params.get("MaxStreamingBitrate").map(String::as_str),
        Some("320000")
    );
    assert_eq!(params.get("AudioCodec").map(String::as_str), Some("mp3"));
    assert_eq!(
        params.get("TranscodingContainer").map(String::as_str),
        Some("mp3")
    );
    assert_eq!(
        params.get("TranscodingProtocol").map(String::as_str),
        Some("http")
    );
    assert!(params.get("PlaySessionId").is_some_and(|s| !s.is_empty()));
    let container = params
        .get("Container")
        .map(String::as_str)
        .unwrap_or_default();
    assert!(
        !container.contains("opus"),
        "Symphonia 0.6 has no Opus decoder: {container}"
    );
    assert!(container.contains("flac") && container.contains("mp3"));
}

#[tokio::test]
async fn scrobble_falls_back_to_sessions_stopped_with_authorization_and_user_id_retries_transient()
{
    use std::sync::atomic::{AtomicU32, Ordering};
    let users_attempts = Arc::new(AtomicU32::new(0));
    let users_attempts_clone = users_attempts.clone();
    let stopped_called = Arc::new(AtomicU32::new(0));
    let stopped_called_clone = stopped_called.clone();

    let base = spawn_mock_http(
        move |req| match (req.method.as_str(), req.target.as_str()) {
            ("GET", "/emby/System/Info") => ("200 OK", r#"{"ServerName":"Flaky"}"#.into()),
            ("GET", "/emby/Users") => {
                if users_attempts_clone.fetch_add(1, Ordering::Relaxed) == 0 {
                    ("503 Service Unavailable", String::new())
                } else {
                    (
                    "200 OK",
                    r#"[{"Id":"u-bob","Name":"Bob","Policy":{"IsDisabled":false}},{"Id":"u-alice","Name":"Alice","Policy":{"IsDisabled":false}}]"#
                        .into(),
                )
                }
            }
            ("GET", "/emby/Users/Query") => ("503 Service Unavailable", String::new()),
            ("POST", t)
                if emby_user_subpath(t, "u-alice")
                    .is_some_and(|p| p.starts_with("/PlayedItems/tr-9")) =>
            {
                ("500 Internal Server Error", String::new())
            }
            ("POST", "/emby/Sessions/Playing/Stopped") => {
                let auth = req
                    .headers
                    .get("x-emby-authorization")
                    .map(String::as_str)
                    .unwrap_or_default();
                assert!(auth.starts_with("Emby Client=\"Lekis Music\""));
                assert!(req.body.contains("\"ItemId\":\"tr-9\""));
                stopped_called_clone.fetch_add(1, Ordering::Relaxed);
                ("204 No Content", String::new())
            }
            ("POST", "/emby/Playlists/pl-1/Items?Ids=tr-9&UserId=u-alice") => {
                ("204 No Content", String::new())
            }
            ("GET", "/emby/Playlists/pl-1/Items?UserId=u-alice") => (
                "200 OK",
                r#"{"Items":[{"Id":"tr-9","PlaylistItemId":"entry-99"}]}"#.into(),
            ),
            ("DELETE", "/emby/Playlists/pl-1/Items?EntryIds=entry-99") => {
                ("204 No Content", String::new())
            }
            _ => ("404 Not Found", String::new()),
        },
    );

    let client = Jellyfin::new(SourceKind::Emby, &base, "tok".into())
        .unwrap()
        .with_username(Some("ALICE".into()));
    client.ping().await.unwrap();
    assert_eq!(client.user_id().await.unwrap_err().code, ErrorCode::Network);
    assert_eq!(client.user_id().await.unwrap().as_deref(), Some("u-alice"));
    assert_eq!(users_attempts.load(Ordering::Relaxed), 2);
    client.scrobble("tr-9", 0).await.unwrap();
    assert_eq!(stopped_called.load(Ordering::Relaxed), 1);
    client
        .add_to_playlist("pl-1", &["tr-9".into()])
        .await
        .unwrap();
    let got_pl = client.get_playlist("pl-1").await.unwrap();
    assert_eq!(got_pl.track_external_ids, vec!["tr-9"]);
    client
        .remove_from_playlist("pl-1", "tr-9", Some(0))
        .await
        .unwrap();
}

#[tokio::test]
async fn emby_login_falls_back_to_root_on_404_and_stops_on_401() {
    let seen = Arc::new(Mutex::new(Vec::<String>::new()));
    let seen_clone = seen.clone();
    let base = spawn_mock_http(move |req| {
        seen_clone.lock().unwrap().push(req.target.clone());
        match (req.method.as_str(), req.target.as_str()) {
            ("POST", "/emby/Users/AuthenticateByName") => {
                if req.body.contains("badpw") {
                    ("401 Unauthorized", String::new())
                } else {
                    ("404 Not Found", String::new())
                }
            }
            ("POST", "/Users/AuthenticateByName") => (
                "200 OK",
                r#"{"AccessToken":"root-tok","User":{"Id":"u-root"}}"#.into(),
            ),
            ("GET", "/System/Info") => ("200 OK", r#"{"ServerName":"RootSrv"}"#.into()),
            _ => ("404 Not Found", String::new()),
        }
    });

    // 401 on /emby must fail immediately without retrying root.
    let err = Jellyfin::authenticate_with_password(SourceKind::Emby, &base, "u", "badpw")
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::Auth);
    assert_eq!(
        seen.lock().unwrap().as_slice(),
        &["/emby/Users/AuthenticateByName"]
    );

    // 404 on /emby falls back to root /Users/AuthenticateByName.
    let auth = Jellyfin::authenticate_with_password(SourceKind::Emby, &base, "u", "goodpw")
        .await
        .unwrap();
    assert_eq!(auth.access_token, "root-tok");
    assert_eq!(auth.user_id, "u-root");
    assert_eq!(auth.server_name.as_deref(), Some("RootSrv"));
    assert_eq!(auth.resolved_base_url, base);
}

fn spawn_dropping_tcp() -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    std::thread::spawn(move || {
        while let Ok((stream, _)) = listener.accept() {
            drop(stream);
        }
    });
    format!("http://{addr}")
}

#[tokio::test]
async fn api_key_is_trimmed_and_rejects_embedded_newlines_or_invalid_header_bytes() {
    for bad in ["tok\nen", "tok\r\nen", "tok\ren", "tok\x00en", "  \r\n "] {
        assert_eq!(
            Jellyfin::new(SourceKind::Emby, "https://x/emby", bad.into())
                .unwrap_err()
                .code,
            ErrorCode::InvalidArgument,
            "api key {bad:?} must be rejected"
        );
    }

    let base = spawn_mock_http(|req| {
        assert_eq!(
            req.headers.get("x-emby-token").map(String::as_str),
            Some("trimmed-key")
        );
        let auth = req
            .headers
            .get("x-emby-authorization")
            .map(String::as_str)
            .unwrap_or_default();
        assert!(auth.contains("Token=\"trimmed-key\""), "bad auth: {auth}");
        ("200 OK", r#"{"ServerName":"TrimmedOK"}"#.into())
    });

    let client = Jellyfin::new(
        SourceKind::Emby,
        &format!("{base}/emby"),
        "  trimmed-key\r\n ".into(),
    )
    .unwrap();
    client.ping().await.unwrap();
}

#[tokio::test]
async fn parse_system_info_rejects_empty_json_and_does_not_lock_bogus_emby_prefix() {
    for bogus in [
        "{}",
        r#"{"error":"not found"}"#,
        r#"{"Id":"","ServerName":"   ","Version":null,"ProductName":""}"#,
    ] {
        assert_eq!(
            parse_system_info(bogus).unwrap_err().code,
            ErrorCode::Internal,
            "bogus system info {bogus} must be rejected"
        );
    }

    // Reverse proxy returning HTTP 200 `{}` on `/emby/System/Info` must fall back to root.
    let base = spawn_mock_http(|req| match (req.method.as_str(), req.target.as_str()) {
        ("GET", "/emby/System/Info") => ("200 OK", r#"{"error":"not found"}"#.into()),
        ("GET", "/System/Info") => ("200 OK", r#"{"ServerName":"RealRoot"}"#.into()),
        _ => ("404 Not Found", String::new()),
    });
    let client = Jellyfin::new(SourceKind::Emby, &base, "tok".into()).unwrap();
    client.ping().await.unwrap();
    assert_eq!(client.resolved_base_url(), base);
}

#[tokio::test]
async fn unreachable_primary_with_prefilled_base_returns_network_not_auth() {
    let dead = spawn_dropping_tcp();

    for (kind, url) in [
        (SourceKind::Emby, format!("{dead}/emby")),
        (SourceKind::Jellyfin, dead.clone()),
    ] {
        let client = Jellyfin::new(kind, &url, "api-key".into()).unwrap();
        assert_eq!(
            client.set_loved("tr-1", true).await.unwrap_err().code,
            ErrorCode::Network
        );
        assert_eq!(
            client.list_playlists().await.unwrap_err().code,
            ErrorCode::Network
        );
        assert_eq!(
            client.get_playlist("pl-1").await.unwrap_err().code,
            ErrorCode::Network
        );
        assert_eq!(
            client
                .stream("tr-1", StreamQuality::Original)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Network
        );
        assert_eq!(
            client.list_tracks(0, 50, None).await.unwrap_err().code,
            ErrorCode::Network
        );
        assert_eq!(
            client.scrobble("tr-1", 0).await.unwrap_err().code,
            ErrorCode::Network
        );
    }

    // Conversely, when the server responds cleanly with no usable users, require_user_id returns Auth.
    let empty_users_base =
        spawn_mock_http(|req| match (req.method.as_str(), req.target.as_str()) {
            ("GET", "/emby/Users") => ("200 OK", "[]".into()),
            ("GET", "/emby/Users/Query") => ("200 OK", r#"{"Items":[]}"#.into()),
            _ => ("404 Not Found", String::new()),
        });
    let client = Jellyfin::new(
        SourceKind::Emby,
        &format!("{empty_users_base}/emby"),
        "api-key".into(),
    )
    .unwrap();
    assert_eq!(
        client.set_loved("tr-1", true).await.unwrap_err().code,
        ErrorCode::Auth
    );
    assert_eq!(
        client.list_playlists().await.unwrap_err().code,
        ErrorCode::Auth
    );
}
