use super::validation::{
    validate_audio_payload_prefix, validate_audio_response_headers, validate_audio_transfer_len,
};
use super::*;
use lekis_types::ErrorCode;
use reqwest::header::{CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE};
use reqwest::StatusCode;
use std::io::Write as _;
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration as StdDuration;

/// 测试用的假 HTTP 服务行为。
#[derive(Clone)]
struct Behaviour {
    /// 资源内容。
    body: Vec<u8>,
    /// 是否在响应里发 `Content-Length`。
    send_length: bool,
    /// 是否支持 Range（支持就回 206 + `Content-Range`）。
    support_range: bool,
    /// 是否在 HEAD 响应里发 `Accept-Ranges: bytes`。
    send_accept_ranges: bool,
    /// 非 0 时直接把所有请求打成这个状态码。
    forced_status: u16,
    head_status: u16,
    /// 请求必须带这个头，否则 401。
    required_header: Option<(String, String)>,
    drop_get_requests: usize,
    content_type: Option<String>,
    /// 若为 `Some(max)`，每个 HTTP 206 Range 响应最多返回 `max` 字节（模拟限流代理/CDN）。
    max_range_bytes: Option<usize>,
}

impl Behaviour {
    fn new(body: Vec<u8>) -> Self {
        Self {
            body,
            send_length: true,
            support_range: true,
            send_accept_ranges: true,
            forced_status: 0,
            head_status: 200,
            required_header: None,
            drop_get_requests: 0,
            content_type: None,
            max_range_bytes: None,
        }
    }
}

/// 记录下来的一个请求（方法 + 小写头名）。
#[derive(Clone, Debug)]
struct Recorded {
    method: String,
    headers: Vec<(String, String)>,
}

/// 本地假 HTTP 服务：返回固定字节、可选地支持 Range / 校验 header。
struct FakeServer {
    addr: SocketAddr,
    log: Arc<Mutex<Vec<Recorded>>>,
    stop: Arc<AtomicBool>,
    join: Option<std::thread::JoinHandle<()>>,
}

impl FakeServer {
    fn start(behaviour: Behaviour) -> Self {
        let listener = TcpListener::bind(("127.0.0.1", 0)).expect("bind fake server");
        let addr = listener.local_addr().expect("local addr");
        let log = Arc::new(Mutex::new(Vec::new()));
        let stop = Arc::new(AtomicBool::new(false));
        let thread_log = log.clone();
        let thread_stop = stop.clone();
        let join = std::thread::spawn(move || {
            for incoming in listener.incoming() {
                if thread_stop.load(Ordering::Acquire) {
                    return;
                }
                let Ok(mut stream) = incoming else { continue };
                let _ = stream.set_read_timeout(Some(StdDuration::from_secs(5)));
                let _ = handle_connection(&mut stream, &behaviour, &thread_log);
            }
        });
        Self {
            addr,
            log,
            stop,
            join: Some(join),
        }
    }

    fn url(&self, path: &str) -> String {
        format!("http://{}{path}", self.addr)
    }

    fn recorded(&self) -> Vec<Recorded> {
        self.log.lock().expect("log mutex").clone()
    }
}

impl Drop for FakeServer {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        // 唤醒阻塞在 accept 上的线程。
        let _ = TcpStream::connect(self.addr);
        if let Some(join) = self.join.take() {
            let _ = join.join();
        }
    }
}

#[test]
fn retries_closed_connections_once_and_keeps_range_and_headers() -> Result<()> {
    let mut behaviour = Behaviour::new(vec![42; 100]);
    behaviour.drop_get_requests = 1;
    behaviour.required_header = Some(("x-test".into(), "token".into()));
    let server = FakeServer::start(behaviour);
    let mut source = HttpRangeSource::new(
        server.url("/audio"),
        vec![("x-test".into(), "token".into())],
    )?;
    let mut buf = [0u8; 100];
    source.read_exact(&mut buf)?;
    assert_eq!(buf, [42; 100]);
    let requests = server.recorded();
    assert_eq!(requests.iter().filter(|r| r.method == "GET").count(), 2);
    for request in requests.iter().filter(|r| r.method == "GET") {
        assert!(request
            .headers
            .contains(&("range".into(), "bytes=0-99".into())));
        assert!(request.headers.contains(&("x-test".into(), "token".into())));
    }
    Ok(())
}

#[test]
fn repeated_transport_failure_is_bounded() -> Result<()> {
    let mut behaviour = Behaviour::new(vec![42; 100]);
    behaviour.drop_get_requests = usize::MAX;
    let server = FakeServer::start(behaviour);
    let mut source = HttpRangeSource::new(server.url("/audio"), vec![])?;
    assert!(source.read(&mut [0u8; 100]).is_err());
    assert_eq!(
        server
            .recorded()
            .iter()
            .filter(|r| r.method == "GET")
            .count(),
        2
    );
    Ok(())
}

/// 读一个请求、按行为回响应。
fn handle_connection(
    stream: &mut TcpStream,
    behaviour: &Behaviour,
    log: &Mutex<Vec<Recorded>>,
) -> std::io::Result<()> {
    let mut raw = Vec::new();
    let mut buf = [0u8; 2048];
    let head_end = loop {
        let n = stream.read(&mut buf)?;
        if n == 0 {
            return Ok(());
        }
        raw.extend_from_slice(&buf[..n]);
        if let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n") {
            break pos;
        }
        if raw.len() > 32 * 1024 {
            return Ok(());
        }
    };
    let head = String::from_utf8_lossy(&raw[..head_end]).to_string();
    let mut lines = head.split("\r\n");
    let request_line = lines.next().unwrap_or_default();
    let mut parts = request_line.split_whitespace();
    let method = parts.next().unwrap_or_default().to_ascii_uppercase();
    let headers: Vec<(String, String)> = lines
        .filter_map(|line| {
            line.split_once(':')
                .map(|(name, value)| (name.trim().to_ascii_lowercase(), value.trim().to_string()))
        })
        .collect();
    log.lock().expect("log mutex").push(Recorded {
        method: method.clone(),
        headers: headers.clone(),
    });
    if method == "GET"
        && log
            .lock()
            .expect("log mutex")
            .iter()
            .filter(|r| r.method == "GET")
            .count()
            <= behaviour.drop_get_requests
    {
        return Ok(());
    }

    let missing_auth = behaviour
        .required_header
        .as_ref()
        .is_some_and(|(name, value)| !headers.iter().any(|(k, v)| k == name && v == value));
    if behaviour.forced_status != 0 || missing_auth {
        let status = if behaviour.forced_status != 0 {
            behaviour.forced_status
        } else {
            401
        };
        write!(
            stream,
            "HTTP/1.1 {status} Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        )?;
        return Ok(());
    }

    if method == "HEAD" {
        write!(stream, "HTTP/1.1 {} HEAD\r\n", behaviour.head_status)?;
        if let Some(ct) = &behaviour.content_type {
            write!(stream, "Content-Type: {ct}\r\n")?;
        }
        if behaviour.send_length {
            write!(stream, "Content-Length: {}\r\n", behaviour.body.len())?;
        }
        if behaviour.send_accept_ranges {
            write!(stream, "Accept-Ranges: bytes\r\n")?;
        }
        write!(stream, "Connection: close\r\n\r\n")?;
        return Ok(());
    }

    let range = headers
        .iter()
        .find(|(name, _)| name == "range")
        .and_then(|(_, value)| parse_range(value));
    if behaviour.support_range {
        if let Some((first, last)) = range {
            let total = behaviour.body.len() as u64;
            if first >= total {
                write!(
                        stream,
                        "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{total}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    )?;
                return Ok(());
            }
            let mut end = last.min(total - 1) as usize;
            if let Some(cap) = behaviour.max_range_bytes {
                end = end.min(first as usize + cap.saturating_sub(1));
            }
            let slice = &behaviour.body[first as usize..=end];
            write!(
                    stream,
                    "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {first}-{end}/{total}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    slice.len()
                )?;
            stream.write_all(slice)?;
            return Ok(());
        }
    }

    write!(stream, "HTTP/1.1 200 OK\r\n")?;
    if let Some(ct) = &behaviour.content_type {
        write!(stream, "Content-Type: {ct}\r\n")?;
    }
    if behaviour.send_length {
        write!(stream, "Content-Length: {}\r\n", behaviour.body.len())?;
    }
    write!(stream, "Connection: close\r\n\r\n")?;
    stream.write_all(&behaviour.body)?;
    Ok(())
}

/// 解析 `bytes=a-b` / `bytes=a-`。
fn parse_range(raw: &str) -> Option<(u64, u64)> {
    let spec = raw.trim().strip_prefix("bytes=")?;
    let (first, last) = spec.split_once('-')?;
    let first = first.trim().parse::<u64>().ok()?;
    let last = if last.trim().is_empty() {
        u64::MAX
    } else {
        last.trim().parse::<u64>().ok()?
    };
    Some((first, last))
}

/// 测试里用的确定性内容。
fn pattern(len: usize) -> Vec<u8> {
    (0..len).map(|i| (i * 31 % 251) as u8).collect()
}

/// 测试用的客户端：`no_proxy` 保证本地回环请求不会被环境里的代理拦走。
fn test_client() -> reqwest::blocking::Client {
    reqwest::blocking::Client::builder()
        .no_proxy()
        .timeout(StdDuration::from_secs(10))
        .build()
        .expect("build test client")
}

fn open(server: &FakeServer, headers: Vec<(String, String)>) -> HttpRangeSource {
    HttpRangeSource::with_client(test_client(), server.url("/track.flac"), headers)
        .expect("open http source")
}

/// 顺序读要能跨块拼回完整内容，且请求数被块缓存压住（不是每次 read 都发请求）。
#[test]
fn reads_sequentially_across_chunks() {
    let body = pattern(CHUNK_BYTES as usize * 3 + 12_345);
    let server = FakeServer::start(Behaviour::new(body.clone()));
    let mut source = open(&server, Vec::new());
    assert_eq!(source.byte_len(), Some(body.len() as u64));
    assert!(source.is_seekable());

    let mut got = Vec::new();
    let mut buf = [0u8; 8 * 1024];
    loop {
        let n = source.read(&mut buf).expect("read");
        if n == 0 {
            break;
        }
        got.extend_from_slice(&buf[..n]);
    }
    assert_eq!(got.len(), body.len(), "读到的字节数必须等于资源长度");
    assert_eq!(got, body);
    assert_eq!(source.bytes_read(), body.len() as u64);
    // 4 块 → 探测 1 次 + 4 次 Range（+ 预取也在其中），绝不该一次 read 一个请求。
    assert!(
        source.requests() <= 6,
        "请求数应该接近块数，实际 {}",
        source.requests()
    );
}

/// seek 之后读到的必须是那一块的正确字节（随机定位，跨越块边界）。
#[test]
fn seeks_then_reads_correct_bytes() {
    let body = pattern(CHUNK_BYTES as usize * 2 + 5_000);
    let server = FakeServer::start(Behaviour::new(body.clone()));
    let mut source = open(&server, Vec::new());

    let targets = [
        300_000u64,
        0,
        (CHUNK_BYTES * 2) - 100,
        body.len() as u64 - 10,
    ];
    for target in targets {
        // seek 只挪游标，不该发请求；读才发。
        let requests_before_seek = source.requests();
        let pos = source
            .seek(SeekFrom::Start(target))
            .expect("seek should only move the cursor");
        assert_eq!(pos, target);
        assert_eq!(
            source.requests(),
            requests_before_seek,
            "seek 到 {target} 不应该发 http 请求"
        );

        let mut buf = [0u8; 256];
        let n = source.read(&mut buf).expect("read after seek");
        let expected = &body[target as usize..(target as usize + n).min(body.len())];
        assert_eq!(&buf[..n], expected, "seek 到 {target} 后数据不对");
    }
}

/// `MediaLocation::Url` 里的 header 必须出现在每一个请求上（服务器源的 token）。
#[test]
fn forwards_location_headers_on_every_request() {
    let body = pattern(CHUNK_BYTES as usize + 4_096);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.required_header = Some(("authorization".to_string(), "Bearer token-42".to_string()));
    let server = FakeServer::start(behaviour);

    let mut source = open(
        &server,
        vec![("Authorization".to_string(), "Bearer token-42".to_string())],
    );
    let mut got = Vec::new();
    let mut buf = [0u8; 16 * 1024];
    loop {
        let n = source.read(&mut buf).expect("read with auth header");
        if n == 0 {
            break;
        }
        got.extend_from_slice(&buf[..n]);
    }
    assert_eq!(got, body);

    let recorded = server.recorded();
    assert!(recorded.len() >= 2, "至少要有探测 + 读取两类请求");
    for request in &recorded {
        assert!(
            request
                .headers
                .iter()
                .any(|(k, v)| k == "authorization" && v == "Bearer token-42"),
            "{} 请求漏带了鉴权头",
            request.method
        );
    }
}

/// 服务器不发 `Content-Length`、也不支持 Range：不可 seek，复用探测响应顺序读完，只发一次 GET。
#[test]
fn without_length_is_not_seekable_but_still_reads() {
    let body = pattern(9_000);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.send_length = false;
    behaviour.support_range = false;
    behaviour.content_type = Some("audio/mpeg; charset=binary".to_string());
    let server = FakeServer::start(behaviour);

    let mut source = open(&server, Vec::new());
    assert_eq!(source.byte_len(), None);
    assert!(!source.is_seekable(), "没有长度时必须报不可 seek");
    assert_eq!(source.content_type(), Some("audio/mpeg"));

    let mut got = Vec::new();
    let mut buf = [0u8; 1_024];
    loop {
        let n = source.read(&mut buf).expect("stream read");
        if n == 0 {
            break;
        }
        got.extend_from_slice(&buf[..n]);
    }
    assert_eq!(got, body);
    let get_count = server
        .recorded()
        .iter()
        .filter(|r| r.method == "GET")
        .count();
    assert_eq!(get_count, 1, "200 OK 流式响应应直接复用，不应重复发 GET");
}

/// 外网反代或门户返回 HTML 页时，明确报 Decode 并携带 Content-Type。
#[test]
fn rejects_html_content_type_with_clear_error() {
    let mut behaviour = Behaviour::new(b"<html>login</html>".to_vec());
    behaviour.content_type = Some("text/html; charset=utf-8".to_string());
    let server = FakeServer::start(behaviour);

    let err = HttpRangeSource::with_client(test_client(), server.url("/stream"), Vec::new())
        .expect_err("HTML 响应必须报错");
    assert_eq!(err.code, ErrorCode::Decode);
    assert!(err.message.contains("text/html"), "unexpected error: {err}");
}

/// HEAD 不给长度但 Range 探测能拿到：变成可 seek。
#[test]
fn learns_length_from_content_range() {
    let body = pattern(4_000);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.send_length = false;
    let server = FakeServer::start(behaviour);

    let mut source = open(&server, Vec::new());
    assert_eq!(source.byte_len(), Some(body.len() as u64));
    assert!(source.is_seekable());
    source.seek(SeekFrom::Start(3_990)).expect("seek");
    let mut buf = [0u8; 32];
    let n = source.read(&mut buf).expect("read tail");
    assert_eq!(&buf[..n], &body[3_990..]);
}

/// A GET-signed URL can reject HEAD while still permitting bounded reads.
#[test]
fn forbidden_head_falls_back_to_ranged_get() {
    let body = pattern(4_000);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.head_status = 403;
    let server = FakeServer::start(behaviour);
    let mut source = open(&server, Vec::new());
    assert_eq!(source.byte_len(), Some(4_000));
    source.seek(SeekFrom::Start(3_990)).expect("seek");
    let mut buf = [0u8; 32];
    let n = source.read(&mut buf).expect("read signed URL");
    assert_eq!(&buf[..n], &body[3_990..]);
}

/// 401 / 403 必须映射成 Auth，而不是笼统的网络错误。
#[test]
fn auth_failure_maps_to_auth_error() {
    let mut behaviour = Behaviour::new(pattern(128));
    behaviour.forced_status = 403;
    let server = FakeServer::start(behaviour);
    let err = HttpRangeSource::with_client(test_client(), server.url("/denied"), Vec::new())
        .expect_err("403 必须让构造失败");
    assert_eq!(err.code, ErrorCode::Auth, "403 应该是 Auth: {err}");
}

/// 服务器无视 Range：明确报 Decode（不能悄悄返回错位的数据）。
#[test]
fn ignored_range_is_a_decode_error() {
    let body = pattern(6_000);
    let mut behaviour = Behaviour::new(body);
    // HEAD 给长度 → 走可 seek 路径；但 GET 不支持 Range → 回 200。
    behaviour.support_range = false;
    let server = FakeServer::start(behaviour);

    let mut source = open(&server, Vec::new());
    assert!(source.is_seekable());
    let mut buf = [0u8; 64];
    let err = source.read(&mut buf).expect_err("无视 Range 时必须报错");
    assert_eq!(err.kind(), ErrorKind::InvalidData);
}

/// 不可 seek 的实时流（如转码流/电台）必须拒绝随机 seek，仅允许 Current(0) 查询位置。
#[test]
fn non_seekable_stream_rejects_seek_and_tracks_position() {
    let body = pattern(2_048);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.send_length = false;
    behaviour.support_range = false;
    let server = FakeServer::start(behaviour);

    let mut source = open(&server, Vec::new());
    assert!(!source.is_seekable());
    assert_eq!(source.stream_position().unwrap(), 0);
    let err = source
        .seek(SeekFrom::Start(512))
        .expect_err("不可 seek 流必须拒绝 Start seek");
    assert_eq!(err.kind(), ErrorKind::Unsupported);

    let mut buf = [0u8; 256];
    let n = source.read(&mut buf).unwrap();
    assert_eq!(n, 256);
    assert_eq!(source.stream_position().unwrap(), 256);
}

/// 错误信息与 Debug 输出不得泄露 URL 查询串中的鉴权凭据。
#[test]
fn url_query_credentials_are_redacted_in_errors() {
    let mut behaviour = Behaviour::new(pattern(64));
    behaviour.forced_status = 403;
    let server = FakeServer::start(behaviour);
    let secret_url = format!("{}/rest/stream.view?u=alice&p=enc:deadbeef", server.url(""));
    let err = HttpRangeSource::with_client(test_client(), secret_url, Vec::new())
        .expect_err("403 必须失败");
    assert!(
        !err.message.contains("deadbeef") && !err.message.contains("alice"),
        "error leaked query credentials: {err}"
    );
}

#[test]
fn shared_audio_validation_rejects_error_payloads_and_allows_binary_audio() {
    use reqwest::header::{HeaderMap, HeaderValue};

    // Explicit non-audio content types are rejected.
    for ct in [
        "application/json; charset=utf-8",
        "text/html",
        "application/xml",
        "text/xml",
        "text/plain",
        "application/problem+json",
    ] {
        let mut h = HeaderMap::new();
        h.insert(CONTENT_TYPE, HeaderValue::from_str(ct).unwrap());
        let err = validate_audio_response_headers(StatusCode::OK, &h, true).unwrap_err();
        assert_eq!(err.code, ErrorCode::Decode, "ct={ct}");
    }

    // Empty Content-Length and incomplete 206 responses are rejected.
    let mut h_empty = HeaderMap::new();
    h_empty.insert(CONTENT_LENGTH, HeaderValue::from_static("0"));
    assert_eq!(
        validate_audio_response_headers(StatusCode::OK, &h_empty, true)
            .unwrap_err()
            .code,
        ErrorCode::Decode
    );

    let mut h_partial = HeaderMap::new();
    h_partial.insert(CONTENT_RANGE, HeaderValue::from_static("bytes 0-99/1000"));
    assert_eq!(
        validate_audio_response_headers(StatusCode::PARTIAL_CONTENT, &h_partial, true)
            .unwrap_err()
            .code,
        ErrorCode::Decode
    );

    // Full 206 covering the entire file is accepted.
    let mut h_full_partial = HeaderMap::new();
    h_full_partial.insert(CONTENT_RANGE, HeaderValue::from_static("bytes 0-999/1000"));
    assert_eq!(
        validate_audio_response_headers(StatusCode::PARTIAL_CONTENT, &h_full_partial, true)
            .unwrap(),
        Some(1000)
    );

    // Generic application/octet-stream headers pass header check so format probing works.
    let mut h_octet = HeaderMap::new();
    h_octet.insert(
        CONTENT_TYPE,
        HeaderValue::from_static("application/octet-stream"),
    );
    h_octet.insert(CONTENT_LENGTH, HeaderValue::from_static("4096"));
    assert_eq!(
        validate_audio_response_headers(StatusCode::OK, &h_octet, true).unwrap(),
        Some(4096)
    );

    // Magic sniffing rejects HTML/XML/JSON error bodies even with generic headers.
    for bad in [
        br#"{"subsonic-response":{"status":"failed","error":{"code":40}}}"#.as_slice(),
        b"  \n<!DOCTYPE html><html><body>Login</body></html>".as_slice(),
        b"<?xml version=\"1.0\"?><subsonic-response status=\"failed\"/>".as_slice(),
        b"<html lang=\"en\"></html>".as_slice(),
        b"".as_slice(),
        b"   \r\n\t ".as_slice(),
    ] {
        assert_eq!(
            validate_audio_payload_prefix(bad).unwrap_err().code,
            ErrorCode::Decode
        );
    }

    // Real audio headers (FLAC, WAV, MP3, Ogg) pass magic sniffing.
    for good in [
        b"fLaC\x00\x00\x00\x22\x10\x00".as_slice(),
        b"RIFF\x24\x00\x00\x00WAVEfmt ".as_slice(),
        b"ID3\x03\x00\x00\x00\x00\x00\x10".as_slice(),
        b"OggS\x00\x02\x00\x00\x00\x00".as_slice(),
    ] {
        assert!(validate_audio_payload_prefix(good).is_ok());
    }

    // Truncated transfer length is rejected.
    assert_eq!(
        validate_audio_transfer_len(50, Some(100)).unwrap_err().code,
        ErrorCode::Decode
    );
    assert_eq!(
        validate_audio_transfer_len(0, None).unwrap_err().code,
        ErrorCode::Decode
    );
    assert!(validate_audio_transfer_len(100, Some(100)).is_ok());
}

/// Bug #28a：JSON 错误响应体的非 ASCII 多字节 UTF-8 字符恰好跨过 512 字节边界时，
/// 切片不能触发无效 UTF-8 而绕过非音频校验。
#[test]
fn json_payload_with_multibyte_utf8_crossing_512_byte_boundary_is_rejected() {
    let prefix = br#"{"error":"msg","#;
    // 填 ASCII 到 511 字节，再放一个 3 字节中文字符跨过 512 字节边界。
    let mut payload = Vec::from(&prefix[..]);
    payload.extend_from_slice(br#""pad":""#);
    while payload.len() < 511 {
        payload.push(b'a');
    }
    payload.extend_from_slice("乐".as_bytes()); // bytes 511..514
    payload.extend_from_slice(br#""}"#);
    assert!(payload.len() > 512);
    let err = validate_audio_payload_prefix(&payload).expect_err("UTF-8 JSON must be rejected");
    assert_eq!(err.code, ErrorCode::Decode);
}

/// Bug #28a：不可 seek 流式响应被拆成多次 < 9 字节短读时，HTML 错误体仍必须在累积足够前缀后被拒绝。
#[test]
fn streaming_small_reads_still_reject_html_error_body() {
    let mut behaviour =
        Behaviour::new(b"<!DOCTYPE html><html><body>502 Bad Gateway</body></html>".to_vec());
    behaviour.send_length = false;
    behaviour.support_range = false;
    let server = FakeServer::start(behaviour);

    let mut source = open(&server, Vec::new());
    assert!(!source.is_seekable());
    let mut tiny = [0u8; 4];
    let mut saw_err = None;
    for _ in 0..8 {
        match source.read(&mut tiny) {
            Ok(0) => break,
            Ok(_) => {}
            Err(e) => {
                saw_err = Some(e);
                break;
            }
        }
    }
    let err = saw_err.expect("HTML error payload across 4-byte reads must fail");
    assert_eq!(err.kind(), ErrorKind::InvalidData);
}

/// Bug #30a：服务器将单次 206 Range 响应上限压到 64 KiB（< 256 KiB CHUNK_BYTES）时，
/// 顺序读完整文件及随机 seek 都不得在 64 KiB 处假 EOF。
#[test]
fn short_range_206_responses_do_not_trigger_premature_eof() {
    let total = 200 * 1024usize;
    let body = pattern(total);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.max_range_bytes = Some(64 * 1024);
    let server = FakeServer::start(behaviour);

    // 1) 顺序完整读取 200 KiB。
    let mut source = open(&server, Vec::new());
    let mut got = Vec::with_capacity(total);
    let mut chunk = [0u8; 8 * 1024];
    loop {
        let n = source.read(&mut chunk).expect("ranged read");
        if n == 0 {
            break;
        }
        got.extend_from_slice(&chunk[..n]);
    }
    assert_eq!(got.len(), total);
    assert_eq!(got, body);

    // 2) 冷缓存直接 seek 到第一个 256 KiB 块内但超过 64 KiB 上限的位置。
    let mut cold = open(&server, Vec::new());
    cold.seek(SeekFrom::Start(100_000))
        .expect("seek past 64 KiB cap");
    let mut slice = [0u8; 4096];
    cold.read_exact(&mut slice).expect("read after seek");
    assert_eq!(&slice[..], &body[100_000..104_096]);
}

/// HEAD 返回 Content-Length 但未声明 `Accept-Ranges: bytes` 时，必须回退到 `GET Range: bytes=0-0`；
/// 若服务端无视 Range 返回 200 OK，则直接复用该响应体顺序播放而非硬报 Decode 错误。
#[test]
fn head_without_accept_ranges_falls_back_to_stream_on_200() {
    let body = pattern(12_000);
    let mut behaviour = Behaviour::new(body.clone());
    behaviour.send_length = true;
    behaviour.send_accept_ranges = false;
    behaviour.support_range = false;
    let server = FakeServer::start(behaviour);

    let mut source = open(&server, Vec::new());
    assert!(
        !source.is_seekable(),
        "server ignores Range so stream must be non-seekable"
    );
    assert_eq!(source.byte_len(), None);

    let mut got = Vec::new();
    let mut buf = [0u8; 2_048];
    loop {
        let n = source.read(&mut buf).expect("stream fallback read");
        if n == 0 {
            break;
        }
        got.extend_from_slice(&buf[..n]);
    }
    assert_eq!(got, body);
    let get_count = server
        .recorded()
        .iter()
        .filter(|r| r.method == "GET")
        .count();
    assert_eq!(
        get_count, 1,
        "200 OK from probe GET must be reused directly"
    );
}

/// 流式 HTTP 响应在保持 TCP 连接存活但不吐字节时，必须在 `read_timeout` 内返回 `TimedOut`，
/// 并且协作式 `cancel` 标志可以立即打断阻塞读。
#[test]
fn stalled_http_stream_times_out_and_obeys_cancel() {
    use std::time::Instant;

    let listener = TcpListener::bind(("127.0.0.1", 0)).expect("bind stall server");
    let addr = listener.local_addr().expect("stall addr");
    let done = Arc::new(AtomicBool::new(false));
    let server_done = done.clone();
    let server_thread = std::thread::spawn(move || {
        for incoming in listener.incoming() {
            if server_done.load(Ordering::Acquire) {
                break;
            }
            let Ok(mut stream) = incoming else { continue };
            let done_flag = server_done.clone();
            std::thread::spawn(move || {
                let _ = stream.set_read_timeout(Some(StdDuration::from_secs(2)));
                let mut req_buf = [0u8; 2048];
                let Ok(n) = stream.read(&mut req_buf) else {
                    return;
                };
                let head = String::from_utf8_lossy(&req_buf[..n]);
                if head.starts_with("HEAD ") {
                    let _ = write!(
                        stream,
                        "HTTP/1.1 200 OK\r\nContent-Type: audio/mpeg\r\nConnection: close\r\n\r\n"
                    );
                    return;
                }
                // GET: send 200 OK headers + a few audio bytes, then hold socket open silently.
                let _ = write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Type: audio/mpeg\r\nConnection: close\r\n\r\n"
                );
                let _ = stream.write_all(&[0xFF, 0xFB, 0x90, 0x00]);
                let _ = stream.flush();
                while !done_flag.load(Ordering::Acquire) {
                    std::thread::sleep(StdDuration::from_millis(20));
                }
            });
        }
    });

    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(1)
        .enable_all()
        .build()
        .expect("rt");
    let client = reqwest::Client::builder()
        .no_proxy()
        .build()
        .expect("async client");
    let url = format!("http://{addr}/live");

    // 1) Stalled stream hits per-read timeout cleanly.
    let mut src = HttpRangeSource::with_async_options(
        client.clone(),
        rt.handle().clone(),
        url.clone(),
        Vec::new(),
        StdDuration::from_millis(120),
        None,
    )
    .expect("open live stream");
    let mut buf = [0u8; 64];
    let first = src.read(&mut buf).expect("initial bytes");
    assert_eq!(first, 4);
    let t0 = Instant::now();
    let err = src
        .read(&mut buf)
        .expect_err("stalled stream must time out");
    assert_eq!(err.kind(), ErrorKind::TimedOut);
    assert!(t0.elapsed() < StdDuration::from_secs(2));

    // 2) Cooperative cancel aborts immediately with ErrorKind::Interrupted.
    let cancel = Arc::new(AtomicBool::new(false));
    let cancel_trigger = cancel.clone();
    let mut src2 = HttpRangeSource::with_async_options(
        client,
        rt.handle().clone(),
        url,
        Vec::new(),
        StdDuration::from_secs(10),
        Some(cancel),
    )
    .expect("open live stream 2");
    assert_eq!(src2.read(&mut buf).expect("initial bytes 2"), 4);
    let trigger = std::thread::spawn(move || {
        std::thread::sleep(StdDuration::from_millis(40));
        cancel_trigger.store(true, Ordering::Release);
    });
    let t1 = Instant::now();
    let err2 = src2
        .read(&mut buf)
        .expect_err("cancelled stream must interrupt");
    let _ = trigger.join();
    assert_eq!(err2.kind(), ErrorKind::Interrupted);
    assert!(t1.elapsed() < StdDuration::from_secs(2));

    done.store(true, Ordering::Release);
    let _ = TcpStream::connect(addr);
    let _ = server_thread.join();
}
