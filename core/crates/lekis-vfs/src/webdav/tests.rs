// 测试里允许 unwrap/expect/panic：失败信息比返回 Result 更直观。
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::*;

/// 四种命名空间前缀混排 + 中文文件名 + percent 编码 + 绝对 URL / 绝对路径两种 href。
const SAMPLE: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:" xmlns:lp1="DAV:">
  <d:response>
<d:href>/dav/Music/</d:href>
<d:propstat>
  <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
  <d:status>HTTP/1.1 200 OK</d:status>
</d:propstat>
  </d:response>
  <D:response xmlns:D="DAV:">
<D:href>/dav/Music/%E5%91%A8%E6%9D%B0%E4%BC%A6/%E6%99%B4%E5%A4%A9.flac</D:href>
<D:propstat>
  <D:prop>
    <D:resourcetype/>
    <D:getcontentlength>12345678</D:getcontentlength>
    <D:getlastmodified>Wed, 21 Oct 2015 07:28:00 GMT</D:getlastmodified>
  </D:prop>
  <D:status>HTTP/1.1 200 OK</D:status>
</D:propstat>
  </D:response>
  <response xmlns="DAV:">
<href>https://example.com/dav/readme.txt</href>
<propstat><prop><resourcetype/><getcontentlength>42</getcontentlength></prop></propstat>
  </response>
  <lp1:response xmlns:lp1="DAV:">
<lp1:href>https://example.com/dav/Album%20A/track%201.mp3</lp1:href>
<lp1:propstat>
  <lp1:prop>
    <lp1:resourcetype/>
    <lp1:getcontentlength>7</lp1:getcontentlength>
    <lp1:getlastmodified>Wed, 21 Oct 2015 07:28:00 GMT</lp1:getlastmodified>
  </lp1:prop>
</lp1:propstat>
  </lp1:response>
</d:multistatus>"#;

#[test]
fn parses_propfind_with_any_namespace_prefix() {
    let entries = parse_propfind(SAMPLE).expect("解析失败");
    assert_eq!(entries.len(), 4, "四个 response 都要解析出来: {entries:?}");
    assert_eq!(entries[0].href, "/dav/Music/");
    assert!(entries[0].is_dir);
    assert_eq!(entries[1].size, 12_345_678);
    assert!(!entries[1].is_dir);
    // 2015-10-21T07:28:00Z
    assert_eq!(entries[1].mtime_ms, 1_445_412_480_000);
    assert_eq!(entries[2].size, 42);
    assert_eq!(entries[3].size, 7);
    assert_eq!(entries[3].mtime_ms, 1_445_412_480_000);
}

#[test]
fn href_absolute_url_and_path_both_work() {
    let base = "/dav";
    let cases = [
        ("/dav/Music/a.flac", "Music/a.flac"),
        ("https://example.com/dav/Music/a.flac", "Music/a.flac"),
        ("//example.com/dav/Music/a.flac", "Music/a.flac"),
        (
            "/dav/Music/%E5%91%A8%E6%9D%B0%E4%BC%A6/%E6%99%B4%E5%A4%A9.flac",
            "Music/周杰伦/晴天.flac",
        ),
        (
            "https://example.com/dav/Album%20A/track%201.mp3",
            "Album A/track 1.mp3",
        ),
        ("/dav/Music/", "Music"),
        ("/dav/", ""),
        ("/dav", ""),
    ];
    for (href, expected) in cases {
        let path = href_to_path(base, href).unwrap_or_else(|| panic!("{href} 解析失败"));
        assert_eq!(path.as_str(), expected, "href={href}");
    }
}

#[test]
fn href_outside_base_is_rejected() {
    assert!(href_to_path("/dav", "/davos/x.mp3").is_none());
    assert!(href_to_path("/dav", "/other/x.mp3").is_none());
    assert!(href_to_path("/dav", "").is_none());
}

#[test]
fn root_base_path_keeps_everything() {
    let path = href_to_path("", "/Music/周杰伦/晴天.flac").expect("应能解析");
    assert_eq!(path.as_str(), "Music/周杰伦/晴天.flac");
}

#[test]
fn url_encodes_chinese_and_spaces() {
    let path = VfsPath::parse("Music/周杰伦/晴天 1.flac").expect("路径非法");
    let url = url_for_base("https://example.com/dav", &path);
    assert_eq!(
        url,
        "https://example.com/dav/Music/%E5%91%A8%E6%9D%B0%E4%BC%A6/%E6%99%B4%E5%A4%A9%201.flac"
    );
    // 能反解回 VfsPath。
    let back = href_to_path("/dav", &url).expect("应能反解");
    assert_eq!(back, path);
}

#[test]
fn root_path_url_has_trailing_slash() {
    assert_eq!(
        url_for_base("https://example.com/dav", &VfsPath::root()),
        "https://example.com/dav/"
    );
}

#[test]
fn base_url_strips_credentials() {
    let parsed = parse_base_url("https://bob:s3cret@example.com/dav/Music/").expect("应能解析");
    assert_eq!(parsed.base_url, "https://example.com/dav/Music");
    assert_eq!(parsed.base_path, "/dav/Music");
    assert_eq!(parsed.user, "bob");
    assert_eq!(parsed.password.as_deref(), Some("s3cret"));
    assert!(parsed.has_credentials);
    // 凭据绝不能留在 base_url 里被日志打出去。
    assert!(!parsed.base_url.contains("s3cret"));
    assert!(!parsed.base_url.contains("bob"));
}

#[test]
fn base_url_decodes_userinfo() {
    let parsed = parse_base_url("http://a%40b:p%20w@host:8080/dav").expect("应能解析");
    assert_eq!(parsed.user, "a@b");
    assert_eq!(parsed.password.as_deref(), Some("p w"));
    assert_eq!(parsed.base_url, "http://host:8080/dav");
    assert_eq!(parsed.base_path, "/dav");
}

#[test]
fn bad_base_url_is_invalid() {
    assert!(parse_base_url("ftp://example.com/dav").is_err());
    assert!(parse_base_url("not a url").is_err());
}

#[test]
fn digest_challenge_is_parsed() {
    let challenge = parse_digest_challenge(
        r#"Digest realm="NAS", qop="auth,auth-int", nonce="abc123", opaque="xyz", algorithm=MD5"#,
    )
    .expect("应能解析");
    assert_eq!(challenge.realm, "NAS");
    assert_eq!(challenge.nonce, "abc123");
    assert_eq!(challenge.qop.as_deref(), Some("auth,auth-int"));
    assert_eq!(challenge.opaque.as_deref(), Some("xyz"));
    assert_eq!(challenge.algorithm.as_deref(), Some("MD5"));
    assert!(parse_digest_challenge(r#"Basic realm="NAS""#).is_none());
    assert!(parse_digest_challenge("Digest realm=\"x\"").is_none());
}

#[test]
fn digest_authorization_matches_rfc2617_example() {
    // RFC 7616 / RFC 2617 的经典例子。
    let challenge = DigestChallenge {
        realm: "testrealm@host.com".to_string(),
        nonce: "dcd98b7102dd2f0e8b11d0f600bfb0c093".to_string(),
        qop: Some("auth".to_string()),
        opaque: Some("5ccc069c403ebaf9f0171e9517f40e41".to_string()),
        algorithm: Some("MD5".to_string()),
        stale: false,
    };
    let header = digest_authorization(
        "Mufasa",
        "Circle Of Life",
        &challenge,
        "GET",
        "/dir/index.html",
        1,
        "0a4f113b",
    );
    assert!(
        header.contains(r#"response="6629fae49393a05397450978507c4ef1""#),
        "实际: {header}"
    );
    assert!(header.contains("qop=auth"));
    assert!(header.contains("nc=00000001"));
}

#[test]
fn request_uri_keeps_query() {
    assert_eq!(
        request_uri("https://example.com/dav/a.mp3?x=1"),
        "/dav/a.mp3?x=1"
    );
    assert_eq!(request_uri("https://example.com/dav/a.mp3"), "/dav/a.mp3");
}

#[test]
fn entity_refs_resolve() {
    assert_eq!(resolve_entity("amp"), Some('&'));
    assert_eq!(resolve_entity("#65"), Some('A'));
    assert_eq!(resolve_entity("#x4E2D"), Some('中'));
    assert_eq!(resolve_entity("nope"), None);
}

#[test]
fn status_codes_map_to_error_codes() {
    assert_eq!(
        status_err(StatusCode::NOT_FOUND, "GET").code,
        ErrorCode::NotFound
    );
    assert_eq!(
        status_err(StatusCode::UNAUTHORIZED, "GET").code,
        ErrorCode::Auth
    );
    assert_eq!(
        status_err(StatusCode::FORBIDDEN, "GET").code,
        ErrorCode::PermissionDenied
    );
    for write_method in ["PUT", "MOVE", "DELETE", "MKCOL"] {
        assert_eq!(
            status_err(StatusCode::METHOD_NOT_ALLOWED, write_method).code,
            ErrorCode::PermissionDenied,
            "405 on {write_method} should map to PermissionDenied"
        );
    }
    assert_eq!(
        status_err(StatusCode::METHOD_NOT_ALLOWED, "PROPFIND").code,
        ErrorCode::InvalidArgument
    );
    assert_eq!(
        status_err(StatusCode::TOO_MANY_REQUESTS, "GET").code,
        ErrorCode::RateLimited
    );
    assert_eq!(
        status_err(StatusCode::NOT_IMPLEMENTED, "MKCOL").code,
        ErrorCode::Unsupported
    );
    assert_eq!(
        status_err(StatusCode::NOT_IMPLEMENTED, "PUT").code,
        ErrorCode::Unsupported
    );
    assert_eq!(
        status_err(StatusCode::BAD_GATEWAY, "GET").code,
        ErrorCode::Network
    );
}

#[test]
fn digest_challenge_parses_stale_flag() {
    let ch = parse_digest_challenge(r#"Digest realm="NAS", nonce="n2", qop="auth", stale=true"#)
        .expect("parse stale challenge");
    assert_eq!(ch.nonce, "n2");
    assert!(ch.stale);
}

#[tokio::test]
async fn digest_rotates_nonce_on_stale_401() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        for step in 1..=2 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).await.unwrap();
            let req = String::from_utf8_lossy(&buf[..n]);
            let resp = if step == 1 {
                assert!(req.contains("nonce=\"nonce1\""), "req1={req}");
                "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Digest realm=\"NAS\", nonce=\"nonce2\", qop=\"auth\", stale=true\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            } else {
                assert!(req.contains("nonce=\"nonce2\""), "req2={req}");
                assert!(req.contains("nc=00000001"), "req2 must reset nc=1: {req}");
                "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
            };
            stream.write_all(resp.as_bytes()).await.unwrap();
        }
    });

    let vfs = WebDavVfs::new(&format!("http://alice:pw@{addr}/dav"), None).unwrap();
    *vfs.digest.lock().await = Some(DigestState {
        challenge: DigestChallenge {
            realm: "NAS".to_string(),
            nonce: "nonce1".to_string(),
            qop: Some("auth".to_string()),
            opaque: None,
            algorithm: Some("MD5".to_string()),
            stale: false,
        },
        next_nc: 9,
    });
    let resp = vfs
        .send("GET", &format!("http://{addr}/dav/a.flac"), |u| {
            vfs.client.get(u)
        })
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let state = vfs.digest.lock().await;
    assert_eq!(
        state.as_ref().map(|d| d.challenge.nonce.as_str()),
        Some("nonce2")
    );
    assert_eq!(state.as_ref().map(|d| d.next_nc), Some(2));
    server.await.unwrap();
}

/// Issue #26：只读 WebDAV 在目录不存在时对 MKCOL 返回 405，再通过 PROPFIND Depth: 0
/// 探测返回 404 时，`create_dir_all` 必须立即返回 `PermissionDenied`（不能放行导致后续 409）。
#[tokio::test]
async fn create_dir_all_405_with_missing_dir_returns_permission_denied() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        let mut methods = Vec::new();
        for _ in 0..2 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).await.unwrap();
            let req = String::from_utf8_lossy(&buf[..n]);
            let first_line = req.lines().next().unwrap_or("").to_string();
            methods.push(first_line.clone());
            let resp = if first_line.starts_with("MKCOL ") {
                "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            } else {
                assert!(
                    first_line.starts_with("PROPFIND "),
                    "expected PROPFIND verification after MKCOL 405, got: {first_line}"
                );
                "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            };
            stream.write_all(resp.as_bytes()).await.unwrap();
        }
        methods
    });

    let vfs = WebDavVfs::new(&format!("http://{addr}/dav"), None).unwrap();
    let dir = VfsPath::parse(".lekis/sync/dev-a").unwrap();
    let err = vfs.create_dir_all(&dir).await.unwrap_err();
    assert_eq!(err.code, ErrorCode::PermissionDenied);

    let methods = server.await.unwrap();
    assert_eq!(
        methods.len(),
        2,
        "must stop at first missing segment: {methods:?}"
    );
    assert!(methods[0].starts_with("MKCOL /dav/.lekis"));
    assert!(methods[1].starts_with("PROPFIND /dav/.lekis"));
}

/// RFC 4918：当目录确实已存在且 MKCOL 返回 405 时，PROPFIND Depth: 0 返回 collection 应视为成功。
#[tokio::test]
async fn create_dir_all_405_with_existing_dir_succeeds() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        for _ in 0..2 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).await.unwrap();
            let req = String::from_utf8_lossy(&buf[..n]);
            let first_line = req.lines().next().unwrap_or("");
            let resp = if first_line.starts_with("MKCOL ") {
                "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    .to_string()
            } else {
                let body = r#"<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
<d:href>/dav/.lekis/</d:href>
<d:propstat>
  <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
  <d:status>HTTP/1.1 200 OK</d:status>
</d:propstat>
  </d:response>
</d:multistatus>"#;
                format!(
                    "HTTP/1.1 207 Multi-Status\r\nContent-Type: application/xml\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                )
            };
            stream.write_all(resp.as_bytes()).await.unwrap();
        }
    });

    let vfs = WebDavVfs::new(&format!("http://{addr}/dav"), None).unwrap();
    let dir = VfsPath::parse(".lekis").unwrap();
    vfs.create_dir_all(&dir).await.unwrap();
    server.await.unwrap();
}

/// 并发请求同时遭遇 Digest `stale=true` nonce 轮换时，必须通过单锁原子递增分配唯一 `nc`，
/// 绝不发出重复的 `nc=00000001`。
#[tokio::test]
async fn digest_concurrent_stale_rotation_uses_unique_nc() {
    use std::collections::BTreeSet;
    use std::sync::Arc;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let seen_ncs = Arc::new(tokio::sync::Mutex::new(Vec::<String>::new()));
    let seen_ncs_srv = seen_ncs.clone();
    let server = tokio::spawn(async move {
        // 4 个并发初始请求（持 nonce1 -> 401 stale=true nonce2）+ 4 个重试请求（持 nonce2 -> 200）。
        for _ in 0..8 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let seen = seen_ncs_srv.clone();
            tokio::spawn(async move {
                let mut buf = [0u8; 4096];
                let n = stream.read(&mut buf).await.unwrap();
                let req = String::from_utf8_lossy(&buf[..n]).to_string();
                let resp = if req.contains("nonce=\"nonce2\"") {
                    let nc = req
                        .split("nc=")
                        .nth(1)
                        .and_then(|s| s.split([',', '\r', '\n', ' ']).next())
                        .unwrap_or("")
                        .to_string();
                    seen.lock().await.push(nc);
                    "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"
                } else {
                    "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Digest realm=\"NAS\", nonce=\"nonce2\", qop=\"auth\", stale=true\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                };
                stream.write_all(resp.as_bytes()).await.unwrap();
            });
        }
    });

    let vfs = Arc::new(WebDavVfs::new(&format!("http://alice:pw@{addr}/dav"), None).unwrap());
    *vfs.digest.lock().await = Some(DigestState {
        challenge: DigestChallenge {
            realm: "NAS".to_string(),
            nonce: "nonce1".to_string(),
            qop: Some("auth".to_string()),
            opaque: None,
            algorithm: Some("MD5".to_string()),
            stale: false,
        },
        next_nc: 5,
    });

    let mut handles = Vec::new();
    for i in 0..4 {
        let vfs = vfs.clone();
        let url = format!("http://{addr}/dav/t{i}.flac");
        handles.push(tokio::spawn(async move {
            let resp = vfs.send("GET", &url, |u| vfs.client.get(u)).await.unwrap();
            assert_eq!(resp.status(), StatusCode::OK);
        }));
    }
    for h in handles {
        h.await.unwrap();
    }
    server.await.unwrap();

    let ncs = seen_ncs.lock().await.clone();
    assert_eq!(ncs.len(), 4, "all 4 retries must use nonce2: {ncs:?}");
    let unique: BTreeSet<String> = ncs.iter().cloned().collect();
    assert_eq!(
        unique.len(),
        4,
        "concurrent retries must never reuse the same nc: {ncs:?}"
    );
    assert_eq!(
        unique,
        ["00000001", "00000002", "00000003", "00000004"]
            .into_iter()
            .map(str::to_string)
            .collect()
    );
}

#[test]
fn sha256_matches_nist_vectors_and_multi_challenge_www_authenticate() {
    assert_eq!(
        sha256_hex(""),
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    );
    assert_eq!(
        sha256_hex("abc"),
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );

    let mut headers = reqwest::header::HeaderMap::new();
    headers.append(
        "www-authenticate",
        reqwest::header::HeaderValue::from_static(
            r#"Basic realm="NAS", Digest realm="NAS", nonce="n1", algorithm=MD5, qop="auth""#,
        ),
    );
    headers.append(
        "www-authenticate",
        reqwest::header::HeaderValue::from_static(
            r#"Digest realm="NAS", nonce="n2", algorithm=SHA-256, qop="auth""#,
        ),
    );
    let parsed = parse_www_authenticate(&headers);
    assert!(parsed.basic);
    let digest = parsed.digest.expect("digest challenge");
    assert_eq!(digest.nonce, "n2");
    assert_eq!(digest.algorithm.as_deref(), Some("SHA-256"));
    let auth = digest_authorization("alice", "pw", &digest, "PROPFIND", "/dav/", 1, "cn1");
    assert!(auth.contains("algorithm=SHA-256"));
    // SHA-256 digest response is 64 hex chars (not 32-char MD5).
    let resp_hex = auth
        .split("response=\"")
        .nth(1)
        .and_then(|s| s.split('"').next())
        .unwrap();
    assert_eq!(resp_hex.len(), 64);
}

#[test]
fn dav_parser_ignores_trailing_404_propstat_and_nested_href() {
    let xml = r#"<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">
  <d:response>
<d:href>/dav/song.flac</d:href>
<d:propstat>
  <d:prop>
    <d:getcontentlength>987654</d:getcontentlength>
    <d:getlastmodified>Mon, 01 Jan 2024 00:00:00 GMT</d:getlastmodified>
    <d:resourcetype/>
  </d:prop>
  <d:status>HTTP/1.1 200 OK</d:status>
</d:propstat>
<d:propstat>
  <d:prop>
    <d:getcontentlength/>
    <d:getlastmodified/>
    <d:owner><d:href>/users/admin</d:href></d:owner>
  </d:prop>
  <d:status>HTTP/1.1 404 Not Found</d:status>
</d:propstat>
  </d:response>
</d:multistatus>"#;
    let entries = parse_propfind(xml).unwrap();
    assert_eq!(entries.len(), 1);
    assert_eq!(entries[0].href, "/dav/song.flac");
    assert_eq!(entries[0].size, 987654);
    assert!(entries[0].mtime_ms > 0);
}

#[tokio::test]
async fn webdav_blocks_cross_origin_redirect_and_avoids_preemptive_basic_over_http() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    // 1) Over http:// against Digest server, initial request must NOT send Basic auth.
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        let mut saw_requests = Vec::new();
        for i in 0..2 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).await.unwrap();
            let req = String::from_utf8_lossy(&buf[..n]).to_string();
            saw_requests.push(req);
            let resp = if i == 0 {
                "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Digest realm=\"NAS\", nonce=\"abc\", algorithm=SHA-256, qop=\"auth\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            } else {
                "HTTP/1.1 302 Found\r\nLocation: http://evil.example.com/steal\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            };
            stream.write_all(resp.as_bytes()).await.unwrap();
        }
        saw_requests
    });

    let vfs = WebDavVfs::new(&format!("http://alice:secret@{addr}/dav"), None).unwrap();
    let err = vfs
        .read_range(&VfsPath::parse("track.flac").unwrap(), 0..16)
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::Network);
    let reqs = server.await.unwrap();
    assert!(
        !reqs[0]
            .to_ascii_lowercase()
            .contains("authorization: basic"),
        "must not send preemptive Basic credentials over http://"
    );
    assert!(
        reqs[1]
            .to_ascii_lowercase()
            .contains("authorization: digest"),
        "retry request must carry Digest header: {}",
        reqs[1]
    );
}

#[tokio::test]
async fn webdav_caches_read_only_capability_after_403_mkcol() {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        let (mut stream, _) = listener.accept().await.unwrap();
        let mut buf = [0u8; 4096];
        let _ = stream.read(&mut buf).await.unwrap();
        let resp = "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
        stream.write_all(resp.as_bytes()).await.unwrap();
    });

    let vfs = WebDavVfs::new(&format!("http://{addr}/dav"), None).unwrap();
    assert!(vfs.capabilities().writable);
    let err = vfs
        .create_dir_all(&VfsPath::parse(".lekis/index").unwrap())
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::PermissionDenied);
    assert!(
        !vfs.capabilities().writable,
        "read-only WebDAV must cache writable=false after 403 MKCOL"
    );
    server.await.unwrap();
}

#[tokio::test]
async fn webdav_read_range_retries_stale_socket_and_503_then_succeeds() {
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let attempts = Arc::new(AtomicUsize::new(0));
    let attempts_bg = attempts.clone();

    let server = tokio::spawn(async move {
        // Attempt 0: drop TCP socket immediately (simulating stale keep-alive reset)
        // Attempt 1: return HTTP 503 transient failure
        // Attempt 2: return valid 206 Partial Content
        for step in 0..3 {
            let (mut stream, _) = listener.accept().await.unwrap();
            attempts_bg.fetch_add(1, Ordering::SeqCst);
            let mut buf = [0u8; 4096];
            let _ = stream.read(&mut buf).await;
            match step {
                0 => drop(stream),
                1 => {
                    let resp = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    let _ = stream.write_all(resp.as_bytes()).await;
                }
                _ => {
                    let body = b"0123456789abcdef";
                    let resp = format!(
                        "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes 0-15/16\r\nConnection: close\r\n\r\n",
                        body.len()
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                    let _ = stream.write_all(body).await;
                }
            }
        }
    });

    let vfs = WebDavVfs::new(&format!("http://{addr}/dav"), None).unwrap();
    let data = vfs
        .read_range(&VfsPath::parse("album.ape").unwrap(), 0..16)
        .await
        .expect("read_range must recover from stale reset + 503");
    assert_eq!(&data[..], b"0123456789abcdef");
    assert_eq!(attempts.load(Ordering::SeqCst), 3);
    server.await.unwrap();
}

#[tokio::test]
async fn webdav_read_range_retries_truncated_206_body_and_never_retries_404() {
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    // 1) Truncated 206 body (Content-Length: 16, closes after 4 bytes) -> retries and succeeds.
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        for step in 0..2 {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let _ = stream.read(&mut buf).await;
            let header = "HTTP/1.1 206 Partial Content\r\nContent-Length: 16\r\nContent-Range: bytes 0-15/16\r\nConnection: close\r\n\r\n";
            let _ = stream.write_all(header.as_bytes()).await;
            if step == 0 {
                let _ = stream.write_all(b"0123").await;
                drop(stream);
            } else {
                let _ = stream.write_all(b"0123456789abcdef").await;
            }
        }
    });
    let vfs = WebDavVfs::new(&format!("http://{addr}/dav"), None).unwrap();
    let data = vfs
        .read_range(&VfsPath::parse("album.ape").unwrap(), 0..16)
        .await
        .expect("truncated 206 must retry and recover");
    assert_eq!(&data[..], b"0123456789abcdef");
    server.await.unwrap();

    // 2) Definite 404 must fail immediately without retrying.
    let listener404 = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr404 = listener404.local_addr().unwrap();
    let hits = Arc::new(AtomicUsize::new(0));
    let hits_bg = hits.clone();
    let server404 = tokio::spawn(async move {
        let (mut stream, _) = listener404.accept().await.unwrap();
        hits_bg.fetch_add(1, Ordering::SeqCst);
        let mut buf = [0u8; 4096];
        let _ = stream.read(&mut buf).await;
        let _ = stream
            .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            .await;
    });
    let vfs404 = WebDavVfs::new(&format!("http://{addr404}/dav"), None).unwrap();
    let err = vfs404
        .read_range(&VfsPath::parse("missing.ape").unwrap(), 0..16)
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::NotFound);
    assert_eq!(hits.load(Ordering::SeqCst), 1);
    server404.await.unwrap();
}
