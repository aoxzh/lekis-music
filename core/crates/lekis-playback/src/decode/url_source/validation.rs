//! HTTP 音频响应头、载荷魔数、缓存文件与状态码校验。

use lekis_types::{ErrorCode, LekisError, Result};
use reqwest::header::{ACCEPT_RANGES, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE};
use reqwest::StatusCode;
use std::io::{Error as IoError, ErrorKind, Read};

/// 剥离 URL 里的查询串与片段，避免将 OpenSubsonic 等鉴权参数写入日志或错误信息。
pub(super) fn redact_url(url: &str) -> &str {
    url.split(['?', '#']).next().unwrap_or(url)
}

/// 判断响应头是否明确宣告 `Accept-Ranges: bytes`（RFC 9110 §14.3）。
pub(super) fn accepts_byte_ranges(headers: &reqwest::header::HeaderMap) -> bool {
    headers
        .get_all(ACCEPT_RANGES)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(','))
        .any(|token| token.trim().eq_ignore_ascii_case("bytes"))
}

/// 读 `Content-Length` 这类整数头。
///
/// 不用 `Response::content_length()`：它对 HEAD 响应会返回 body 的长度（0），
/// 而我们要的是响应头里声明的资源长度。
pub(super) fn header_u64(
    headers: &reqwest::header::HeaderMap,
    name: reqwest::header::HeaderName,
) -> Option<u64> {
    headers
        .get(name)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.trim().parse::<u64>().ok())
}

/// 从 `Content-Range: bytes 0-0/12345` 里取 `(start, end, total)`。
pub(super) fn parse_content_range(headers: &reqwest::header::HeaderMap) -> Option<(u64, u64, u64)> {
    let raw = headers.get(CONTENT_RANGE)?.to_str().ok()?.trim();
    let rest = raw
        .strip_prefix("bytes ")
        .or_else(|| raw.strip_prefix("BYTES "))?
        .trim();
    let (span, total_str) = rest.split_once('/')?;
    let total = total_str.trim().parse::<u64>().ok()?;
    let (start_str, end_str) = span.trim().split_once('-')?;
    let start = start_str.trim().parse::<u64>().ok()?;
    let end = end_str.trim().parse::<u64>().ok()?;
    Some((start, end, total))
}

/// 从 `Content-Range: bytes 0-0/12345` 里取总长度（`*` 表示未知）。
pub(super) fn content_range_total(headers: &reqwest::header::HeaderMap) -> Option<u64> {
    let raw = headers.get(CONTENT_RANGE)?.to_str().ok()?;
    let total = raw.rsplit('/').next()?.trim();
    total.parse::<u64>().ok()
}

/// 读取并规范化 `Content-Type` 头（仅保留主类型，去掉 `; charset=...` 并转小写）。
pub fn normalized_content_type(headers: &reqwest::header::HeaderMap) -> Option<String> {
    let raw = headers.get(CONTENT_TYPE)?.to_str().ok()?;
    let mime = raw.split(';').next()?.trim().to_ascii_lowercase();
    (!mime.is_empty()).then_some(mime)
}

/// 明确不属于音频流的响应类型（常见于反代登录页、群晖入口页或错误 JSON/XML/纯文本）。
pub fn is_non_audio_content_type(mime: &str) -> bool {
    mime.starts_with("text/")
        || mime.ends_with("+json")
        || mime.ends_with("+xml")
        || matches!(
            mime,
            "application/xhtml+xml"
                | "application/json"
                | "application/xml"
                | "application/javascript"
        )
}

/// 校验 HTTP 音频下载 / 缓存响应头（状态码、Content-Type、空长度、不完整 206 分段）。
///
/// `expect_full_body` 为 `true` 时，遇到 `206 Partial Content` 仅当 `Content-Range` 明确覆盖
/// `0..total` 完整文件时放行，否则视为不完整分段响应拒绝。
/// 返回响应声明的预期总字节数（若有）。
pub fn validate_audio_response_headers(
    status: StatusCode,
    headers: &reqwest::header::HeaderMap,
    expect_full_body: bool,
) -> Result<Option<u64>> {
    if !status.is_success() {
        return Err(map_status(status, "audio stream"));
    }
    if let Some(ct) = normalized_content_type(headers) {
        if is_non_audio_content_type(&ct) {
            return Err(LekisError::new(
                ErrorCode::Decode,
                format!("server returned non-audio content-type '{ct}'"),
            ));
        }
    }
    let content_length = header_u64(headers, CONTENT_LENGTH);
    if content_length == Some(0) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "server returned empty audio response (content-length: 0)",
        ));
    }
    if expect_full_body && status == StatusCode::PARTIAL_CONTENT {
        match parse_content_range(headers) {
            Some((start, end, total))
                if start == 0 && total > 0 && end.saturating_add(1) == total =>
            {
                return Ok(Some(total));
            }
            _ => {
                return Err(LekisError::new(
                    ErrorCode::Decode,
                    "server returned incomplete partial audio response (HTTP 206)",
                ));
            }
        }
    }
    Ok(content_length)
}

/// 检查音频响应开头的字节魔数，拒绝混在 `application/octet-stream` 或无 `Content-Type`
/// 响应里的 HTML / XML / JSON 协议错误体，同时保留真正二进制音频流的格式探测能力。
pub fn validate_audio_payload_prefix(prefix: &[u8]) -> Result<()> {
    if prefix.is_empty() {
        return Err(LekisError::new(ErrorCode::Decode, "empty audio payload"));
    }
    let slice = prefix.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(prefix);
    let trimmed = match slice.iter().position(|b| !b.is_ascii_whitespace()) {
        Some(pos) => &slice[pos..],
        None => {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "whitespace-only non-audio payload",
            ));
        }
    };
    let inspect_len = trimmed.len().min(512);
    let head_lower: Vec<u8> = trimmed[..trimmed.len().min(64)]
        .iter()
        .map(u8::to_ascii_lowercase)
        .collect();

    const HTML_PREFIXES: &[&[u8]] = &[
        b"<!doctype",
        b"<html",
        b"<head",
        b"<body",
        b"<title",
        b"<script",
        b"<meta",
        b"<!--",
    ];
    if HTML_PREFIXES.iter().any(|p| head_lower.starts_with(p)) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "server returned HTML error payload instead of audio",
        ));
    }

    const XML_PREFIXES: &[&[u8]] = &[
        b"<?xml",
        b"<subsonic-response",
        b"<error",
        b"<response",
        b"<rss",
        b"<feed",
    ];
    if XML_PREFIXES.iter().any(|p| head_lower.starts_with(p)) {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "server returned XML error payload instead of audio",
        ));
    }

    if trimmed[0] == b'{' || trimmed[0] == b'[' {
        let sample = &trimmed[..inspect_len];
        let valid_text = match std::str::from_utf8(sample) {
            Ok(text) => Some(text),
            Err(err) if err.error_len().is_none() && inspect_len < trimmed.len() => {
                // 仅在 512 字节截断处切开了多字节 UTF-8 字符时回退到有效前缀。
                std::str::from_utf8(&sample[..err.valid_up_to()]).ok()
            }
            Err(_) => None,
        };
        let looks_text = valid_text.is_some_and(|text| {
            text.bytes()
                .all(|b| b == b'\t' || b == b'\n' || b == b'\r' || b >= 0x20)
        });
        if looks_text {
            let after_open = trimmed[1..]
                .iter()
                .copied()
                .find(|b| !b.is_ascii_whitespace());
            let is_json_container = matches!(
                (trimmed[0], after_open),
                (b'{', Some(b'"' | b'}')) | (b'[', Some(b'{' | b'"' | b']'))
            );
            if is_json_container {
                return Err(LekisError::new(
                    ErrorCode::Decode,
                    "server returned JSON error payload instead of audio",
                ));
            }
        }
    }

    Ok(())
}

/// 校验已写入字节数：拒绝空体和少于声明 `Content-Length` 的截断响应。
pub fn validate_audio_transfer_len(written: u64, expected: Option<u64>) -> Result<()> {
    if written == 0 {
        return Err(LekisError::new(ErrorCode::Decode, "empty audio payload"));
    }
    if let Some(expected) = expected {
        if written != expected {
            return Err(LekisError::new(
                ErrorCode::Decode,
                format!("truncated audio payload: received {written} of {expected} bytes"),
            ));
        }
    }
    Ok(())
}

/// 对磁盘上的缓存 / 离线音频文件做轻量头部校验（空文件或 HTML/XML/JSON 污染即视为失效）。
pub fn validate_cached_audio_file(path: &std::path::Path) -> Result<()> {
    let mut file = std::fs::File::open(path).map_err(|e| {
        LekisError::new(
            ErrorCode::Io,
            format!("cannot open cached audio {}: {e}", path.display()),
        )
    })?;
    let meta = file.metadata().map_err(|e| {
        LekisError::new(
            ErrorCode::Io,
            format!("cannot stat cached audio {}: {e}", path.display()),
        )
    })?;
    if meta.len() == 0 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "cached audio file is empty",
        ));
    }
    let mut buf = [0u8; 512];
    let n = file.read(&mut buf).map_err(|e| {
        LekisError::new(
            ErrorCode::Io,
            format!("cannot read cached audio {}: {e}", path.display()),
        )
    })?;
    validate_audio_payload_prefix(&buf[..n])
}

/// 把 HTTP 状态码映射成播放侧的 [`ErrorCode`]。
pub(super) fn map_status(status: StatusCode, url: &str) -> LekisError {
    let code = match status {
        StatusCode::UNAUTHORIZED
        | StatusCode::FORBIDDEN
        | StatusCode::PROXY_AUTHENTICATION_REQUIRED => ErrorCode::Auth,
        StatusCode::NOT_FOUND | StatusCode::GONE => ErrorCode::NotFound,
        // 416：请求的范围超出资源长度，说明流内容有问题（或者文件不完整）。
        StatusCode::RANGE_NOT_SATISFIABLE => ErrorCode::Decode,
        _ => ErrorCode::Network,
    };
    LekisError::new(code, format!("http {status} for {url}"))
}

/// 这个状态码是不是「这个源根本没救」的（而不是「换个方法还能试」）。
///
/// 401/403/404 这类直接失败，没必要再用 Range GET 探一遍；
/// 405（Method Not Allowed）之类的要放过去走 GET 探测。
pub(super) fn is_fatal_status(status: StatusCode) -> bool {
    matches!(
        status,
        StatusCode::UNAUTHORIZED
            | StatusCode::FORBIDDEN
            | StatusCode::PROXY_AUTHENTICATION_REQUIRED
            | StatusCode::NOT_FOUND
            | StatusCode::GONE
    )
}

/// 这个请求错误是不是连接层面的硬失败（DNS 解析不了、连不上、TLS 握手失败）。
///
/// 请求超时、重定向次数超限这类还有救，不值得让整个源构造失败。
pub(super) fn is_fatal_request_error(e: &reqwest::Error) -> bool {
    e.is_connect() || e.is_body() || e.is_decode()
}

/// 把播放错误转成 `std::io::Error`（symphonia 的 `Read`/`Seek` 只能返回 io 错误）。
///
/// 错误类型保留下来，上层诊断时能看出是鉴权问题还是网络问题。
pub(super) fn to_io(e: LekisError) -> IoError {
    let kind = match e.code {
        ErrorCode::Auth | ErrorCode::PermissionDenied => ErrorKind::PermissionDenied,
        ErrorCode::Decode => ErrorKind::InvalidData,
        ErrorCode::NotFound => ErrorKind::NotFound,
        ErrorCode::InvalidArgument => ErrorKind::InvalidInput,
        ErrorCode::Network | ErrorCode::RateLimited => ErrorKind::ConnectionReset,
        ErrorCode::Cancelled => ErrorKind::Interrupted,
        _ => ErrorKind::Other,
    };
    IoError::new(kind, e)
}
