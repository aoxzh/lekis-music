//! HTTP 资源长度探测（HEAD / Range: bytes=0-0）与请求发送封装。

use super::transport::{block_on_http_io, AsyncResponseReader, HttpClientBackend, SendAsyncError};
use super::validation::{
    accepts_byte_ranges, content_range_total, header_u64, is_fatal_request_error, is_fatal_status,
    is_non_audio_content_type, map_status, normalized_content_type, redact_url,
};
use super::{HttpRangeSource, REQUEST_TIMEOUT};
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, Result};
use reqwest::header::{CONTENT_LENGTH, RANGE};
use reqwest::{Method, StatusCode};
use std::io::ErrorKind;
use std::sync::Mutex;
use std::time::Duration;

impl HttpRangeSource {
    /// - 鉴权失败 / 404 / 网络不通 → `Err`，这种源根本没救，早点报错。
    pub(super) fn probe_len(&mut self) -> Result<Option<u64>> {
        let safe_url = redact_url(&self.url).to_string();
        match &self.backend {
            HttpClientBackend::Async { .. } => self.probe_len_async(&safe_url),
            HttpClientBackend::Blocking { .. } => self.probe_len_blocking(&safe_url),
        }
    }

    fn inspect_head_response(
        &mut self,
        status: StatusCode,
        headers: &reqwest::header::HeaderMap,
        safe_url: &str,
    ) -> Result<Option<u64>> {
        if status.is_success() {
            if let Some(ct) = normalized_content_type(headers) {
                if is_non_audio_content_type(&ct) {
                    return Err(LekisError::new(
                        ErrorCode::Decode,
                        format!("server returned non-audio content-type '{ct}'"),
                    ));
                }
                self.content_type = Some(ct);
            }
            if header_u64(headers, CONTENT_LENGTH) == Some(0) {
                return Err(LekisError::new(
                    ErrorCode::Decode,
                    "server returned empty audio response (content-length: 0)",
                ));
            }
            // 按 RFC 9110 §14.3，仅当服务端显式声明 `Accept-Ranges: bytes` 时才直接信任
            // HEAD 的 `Content-Length` 作为可 seek 长度；否则继续走 `GET Range: bytes=0-0`
            // 探测（若服务端无视 Range 返回 200 OK，可直接复用该流顺序播放而非硬失败）。
            if accepts_byte_ranges(headers) {
                if let Some(len) = header_u64(headers, CONTENT_LENGTH).filter(|&n| n > 0) {
                    return Ok(Some(len));
                }
            }
        } else {
            // 有些服务器（CDN、签名直链）不允许 HEAD：别当错误，改用 Range 探测。
            tracing::debug!(
                target: "playback::decode",
                url = %safe_url,
                %status,
                "http HEAD rejected, probing length with a ranged GET"
            );
        }
        Ok(None)
    }

    fn probe_len_async(&mut self, safe_url: &str) -> Result<Option<u64>> {
        match self.send_async(Method::HEAD, None) {
            Ok(resp) => {
                if let Some(len) =
                    self.inspect_head_response(resp.status(), resp.headers(), safe_url)?
                {
                    return Ok(Some(len));
                }
            }
            Err(SendAsyncError::Cancelled) => {
                return Err(LekisError::new(
                    ErrorCode::Network,
                    format!("HEAD {safe_url} cancelled"),
                ));
            }
            Err(SendAsyncError::TimedOut(timeout)) => {
                tracing::debug!(
                    target: "playback::decode",
                    url = %safe_url,
                    timeout = ?timeout,
                    "http HEAD timed out, probing length with a ranged GET"
                );
            }
            Err(SendAsyncError::Reqwest(e)) => {
                if is_fatal_request_error(&e) {
                    return Err(LekisError::new(
                        ErrorCode::Network,
                        format!("GET {safe_url}: {}", e.without_url()),
                    ));
                }
                tracing::debug!(
                    target: "playback::decode",
                    url = %safe_url,
                    error = %e.without_url(),
                    "http HEAD failed, probing length with a ranged GET"
                );
            }
        }

        let resp = self
            .send_async(Method::GET, Some("bytes=0-0"))
            .map_err(|e| e.into_lekis_error("GET", safe_url))?;
        let status = resp.status();
        if status.is_success() {
            if let Some(ct) = normalized_content_type(resp.headers()) {
                if is_non_audio_content_type(&ct) {
                    return Err(LekisError::new(
                        ErrorCode::Decode,
                        format!("server returned non-audio content-type '{ct}'"),
                    ));
                }
                self.content_type = Some(ct);
            }
        }
        if status == StatusCode::PARTIAL_CONTENT {
            return Ok(content_range_total(resp.headers()).filter(|&n| n > 0));
        }
        if is_fatal_status(status) {
            return Err(map_status(status, safe_url));
        }
        if status == StatusCode::OK {
            tracing::debug!(
                target: "playback::decode",
                url = %safe_url,
                content_type = ?self.content_type,
                "server returned 200 for probe range; reusing async response as non-seekable stream"
            );
            let HttpClientBackend::Async {
                handle,
                read_timeout,
                cancel,
                ..
            } = &self.backend
            else {
                unreachable!("probe_len_async only called on Async backend");
            };
            self.stream = Some(Box::new(AsyncResponseReader {
                handle: handle.clone(),
                response: Mutex::new(resp),
                buffered: Bytes::new(),
                read_timeout: *read_timeout,
                cancel: cancel.clone(),
                safe_url: safe_url.to_string(),
            }));
            return Ok(None);
        }
        tracing::debug!(
            target: "playback::decode",
            url = %safe_url,
            %status,
            "server did not honour the probe range, treating stream as non-seekable"
        );
        Ok(None)
    }

    fn probe_len_blocking(&mut self, safe_url: &str) -> Result<Option<u64>> {
        match self.send_blocking(Method::HEAD, None, Some(REQUEST_TIMEOUT)) {
            Ok(resp) => {
                if let Some(len) =
                    self.inspect_head_response(resp.status(), resp.headers(), safe_url)?
                {
                    return Ok(Some(len));
                }
            }
            Err(e) => {
                if is_fatal_request_error(&e) {
                    return Err(LekisError::new(
                        ErrorCode::Network,
                        format!("GET {safe_url}: {}", e.without_url()),
                    ));
                }
                tracing::debug!(
                    target: "playback::decode",
                    url = %safe_url,
                    error = %e.without_url(),
                    "http HEAD failed, probing length with a ranged GET"
                );
            }
        }

        // 不给此次 GET 设总时长 timeout：若服务器返回 200 OK（如实时转码流/电台），
        // 响应体会直接复用到 self.stream 持续播放整首歌。
        let resp = self
            .send_blocking(Method::GET, Some("bytes=0-0".to_string()), None)
            .map_err(|e| {
                LekisError::new(
                    ErrorCode::Network,
                    format!("GET {safe_url}: {}", e.without_url()),
                )
            })?;
        let status = resp.status();
        if status.is_success() {
            if let Some(ct) = normalized_content_type(resp.headers()) {
                if is_non_audio_content_type(&ct) {
                    return Err(LekisError::new(
                        ErrorCode::Decode,
                        format!("server returned non-audio content-type '{ct}'"),
                    ));
                }
                self.content_type = Some(ct);
            }
        }
        if status == StatusCode::PARTIAL_CONTENT {
            return Ok(content_range_total(resp.headers()).filter(|&n| n > 0));
        }
        if is_fatal_status(status) {
            return Err(map_status(status, safe_url));
        }
        // 服务器忽略了 Range 直接返回 200 OK（例如 Jellyfin/Plex 实时转码流或网络电台）：
        // 直接复用这条响应体顺序读取，避免再发一次 GET 导致服务端重复拉起 FFmpeg 转码。
        if status == StatusCode::OK {
            tracing::debug!(
                target: "playback::decode",
                url = %safe_url,
                content_type = ?self.content_type,
                "server returned 200 for probe range; reusing response as non-seekable stream"
            );
            self.stream = Some(Box::new(resp));
            return Ok(None);
        }
        // 其它非 2xx 响应：退化成不可 seek 的顺序流，后续首次 read 再做一次普通 GET。
        tracing::debug!(
            target: "playback::decode",
            url = %safe_url,
            %status,
            "server did not honour the probe range, treating stream as non-seekable"
        );
        Ok(None)
    }

    pub(super) fn send_async(
        &mut self,
        method: Method,
        range: Option<&str>,
    ) -> std::result::Result<reqwest::Response, SendAsyncError> {
        let HttpClientBackend::Async {
            client,
            handle,
            read_timeout,
            cancel,
        } = &self.backend
        else {
            unreachable!("send_async only called on Async backend");
        };
        let build = |m: Method| {
            let mut req = client.request(m, &self.url);
            if let Some(r) = range {
                req = req.header(RANGE, r);
            }
            for (name, value) in &self.headers {
                req = req.header(name.as_str(), value.as_str());
            }
            req
        };

        self.requests += 1;
        let req1 = build(method.clone());
        let first = match block_on_http_io(handle, *read_timeout, cancel.as_ref(), async move {
            req1.send().await
        }) {
            Ok(res) => res,
            Err(io_err) if io_err.kind() == ErrorKind::Interrupted => {
                return Err(SendAsyncError::Cancelled);
            }
            Err(_) => return Err(SendAsyncError::TimedOut(*read_timeout)),
        };

        if first.as_ref().err().is_some_and(|error| {
            error.is_request() && !error.is_connect() && !error.is_timeout() && !error.is_builder()
        }) {
            self.requests += 1;
            let req2 = build(method);
            let second =
                match block_on_http_io(handle, *read_timeout, cancel.as_ref(), async move {
                    req2.send().await
                }) {
                    Ok(res) => res,
                    Err(io_err) if io_err.kind() == ErrorKind::Interrupted => {
                        return Err(SendAsyncError::Cancelled);
                    }
                    Err(_) => return Err(SendAsyncError::TimedOut(*read_timeout)),
                };
            return second.map_err(SendAsyncError::Reqwest);
        }
        first.map_err(SendAsyncError::Reqwest)
    }

    /// 发一个请求（blocking 路径），带上固定的 header 组。`range` 是 `Range` 头的值。
    pub(super) fn send_blocking(
        &mut self,
        method: Method,
        range: Option<String>,
        timeout: Option<Duration>,
    ) -> reqwest::Result<reqwest::blocking::Response> {
        self.requests += 1;
        let result = self
            .build_blocking_request(method.clone(), range.as_deref(), timeout)
            .send();
        // Some signed-media CDNs close a pooled TLS connection after HEAD without
        // close_notify. A fresh connection can serve the same idempotent GET.
        // Retry transport failures once; never retry HTTP errors or timeouts here.
        if result.as_ref().err().is_some_and(|error| {
            error.is_request() && !error.is_connect() && !error.is_timeout() && !error.is_builder()
        }) {
            self.requests += 1;
            return self
                .build_blocking_request(method, range.as_deref(), timeout)
                .send();
        }
        result
    }

    fn build_blocking_request(
        &self,
        method: Method,
        range: Option<&str>,
        timeout: Option<Duration>,
    ) -> reqwest::blocking::RequestBuilder {
        let HttpClientBackend::Blocking { client } = &self.backend else {
            unreachable!("build_blocking_request only called on Blocking backend");
        };
        let mut req = client.request(method, &self.url);
        if let Some(timeout) = timeout {
            req = req.timeout(timeout);
        }
        if let Some(range) = range {
            req = req.header(RANGE, range);
        }
        for (name, value) in &self.headers {
            req = req.header(name.as_str(), value.as_str());
        }
        req
    }
}
