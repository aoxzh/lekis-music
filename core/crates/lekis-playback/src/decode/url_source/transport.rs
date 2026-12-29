//! HTTP 传输后端、连接池、异步响应流适配与分块拉取。

use super::validation::{map_status, redact_url, to_io, validate_audio_payload_prefix};
use super::{CHUNK_BYTES, CONNECT_TIMEOUT, REQUEST_TIMEOUT, USER_AGENT};
use crate::io_bridge;
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, Result};
use reqwest::header::RANGE;
use reqwest::{Method, StatusCode};
use std::future::Future;
use std::io::{Error as IoError, ErrorKind, Read};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;
use tokio::runtime::Handle;

/// 底层 HTTP 传输后端：默认走异步 `reqwest::Client`（具备真实 `read_timeout` 与协作取消），
/// 兼容保留 `with_client(reqwest::blocking::Client)` 入口。
pub(super) enum HttpClientBackend {
    Async {
        client: reqwest::Client,
        handle: Handle,
        read_timeout: Duration,
        cancel: Option<Arc<AtomicBool>>,
    },
    Blocking {
        client: reqwest::blocking::Client,
    },
}

/// 在给定 tokio 运行时上以有界超时 + 可选协作取消执行异步 HTTP I/O。
pub(super) fn block_on_http_io<F, T>(
    handle: &Handle,
    timeout: Duration,
    cancel: Option<&Arc<AtomicBool>>,
    fut: F,
) -> std::io::Result<T>
where
    F: Future<Output = T>,
{
    io_bridge::block_on_io_with_cancel(handle, timeout, cancel, "http read", fut)
}

/// 将异步 `reqwest::Response` 适配为具备逐块空闲超时与协作取消的同步 `Read + Send + Sync`。
pub(super) struct AsyncResponseReader {
    pub(super) handle: Handle,
    /// `Mutex` 保证 `Sync`；`Read::read(&mut self)` 通过 `get_mut()` 零锁开销访问。
    pub(super) response: Mutex<reqwest::Response>,
    pub(super) buffered: Bytes,
    pub(super) read_timeout: Duration,
    pub(super) cancel: Option<Arc<AtomicBool>>,
    pub(super) safe_url: String,
}

impl Read for AsyncResponseReader {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        if self
            .cancel
            .as_ref()
            .is_some_and(|flag| flag.load(Ordering::Acquire))
        {
            return Err(IoError::new(
                ErrorKind::Interrupted,
                format!("stream read cancelled for {}", self.safe_url),
            ));
        }
        if !self.buffered.is_empty() {
            let n = buf.len().min(self.buffered.len());
            let head = self.buffered.split_to(n);
            buf[..n].copy_from_slice(&head);
            return Ok(n);
        }
        let resp = self.response.get_mut().unwrap_or_else(|p| p.into_inner());
        loop {
            let chunk_res = block_on_http_io(
                &self.handle,
                self.read_timeout,
                self.cancel.as_ref(),
                async { resp.chunk().await },
            )?;
            match chunk_res {
                Ok(Some(mut chunk)) => {
                    if chunk.is_empty() {
                        continue;
                    }
                    let n = buf.len().min(chunk.len());
                    let head = chunk.split_to(n);
                    buf[..n].copy_from_slice(&head);
                    if !chunk.is_empty() {
                        self.buffered = chunk;
                    }
                    return Ok(n);
                }
                Ok(None) => return Ok(0),
                Err(e) => {
                    let kind = if e.is_timeout() {
                        ErrorKind::TimedOut
                    } else {
                        ErrorKind::Other
                    };
                    return Err(IoError::new(
                        kind,
                        format!(
                            "cannot read stream of {}: {}",
                            self.safe_url,
                            e.without_url()
                        ),
                    ));
                }
            }
        }
    }
}

/// 全局复用的异步 HTTP 客户端连接池，带真实 `read_timeout(REQUEST_TIMEOUT)` 逐读空闲超时，
/// 既保证长电台/实时转码流不会因总时长被掐断，又能避免死链永久阻塞解码线程。
pub fn shared_async_client() -> Result<reqwest::Client> {
    static CLIENT: OnceLock<std::result::Result<reqwest::Client, String>> = OnceLock::new();
    match CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .connect_timeout(CONNECT_TIMEOUT)
            .read_timeout(REQUEST_TIMEOUT)
            .tcp_keepalive(REQUEST_TIMEOUT)
            .pool_max_idle_per_host(4)
            .user_agent(USER_AGENT)
            .build()
            .map_err(|e| e.to_string())
    }) {
        Ok(client) => Ok(client.clone()),
        Err(msg) => Err(LekisError::new(
            ErrorCode::Network,
            format!("cannot build async http client: {msg}"),
        )),
    }
}

/// 当调用方使用 `HttpRangeSource::new` 未传入 tokio `Handle` 时复用的轻量级 1 线程运行时。
pub(super) fn shared_http_runtime_handle() -> Result<Handle> {
    static RT: OnceLock<std::result::Result<tokio::runtime::Runtime, String>> = OnceLock::new();
    match RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .thread_name("lekis-http-io")
            .enable_all()
            .build()
            .map_err(|e| e.to_string())
    }) {
        Ok(rt) => Ok(rt.handle().clone()),
        Err(msg) => Err(LekisError::new(
            ErrorCode::Network,
            format!("cannot start http io runtime: {msg}"),
        )),
    }
}

/// 全局复用的 blocking HTTP 客户端连接池，避免每次打开流重建 TLS 会话与 TCP 连接池。
pub fn shared_blocking_client() -> Result<reqwest::blocking::Client> {
    static CLIENT: OnceLock<std::result::Result<reqwest::blocking::Client, String>> =
        OnceLock::new();
    match CLIENT.get_or_init(|| {
        reqwest::blocking::Client::builder()
            .connect_timeout(CONNECT_TIMEOUT)
            // 不在 Client 上设全局总时长 timeout：reqwest::blocking 的 timeout 会限制整个
            // 响应体生命周期，导致超过 30 秒的实时转码流与网络电台被强行掐断；
            // 有界 HEAD / 256 KiB Range 分块请求在单次请求上单独设 REQUEST_TIMEOUT，
            // 长连接通过 tcp_keepalive 探测断链。
            .tcp_keepalive(REQUEST_TIMEOUT)
            .pool_max_idle_per_host(4)
            .user_agent(USER_AGENT)
            .build()
            .map_err(|e| e.to_string())
    }) {
        Ok(client) => Ok(client.clone()),
        Err(msg) => Err(LekisError::new(
            ErrorCode::Network,
            format!("cannot build http client: {msg}"),
        )),
    }
}

/// 异步 Range 分块请求发送器（带逐请求与响应体读超时）。
pub(super) async fn fetch_chunk_async(
    client: &reqwest::Client,
    url: &str,
    headers: &[(String, String)],
    total_len: u64,
    start: u64,
    read_timeout: Duration,
) -> (std::io::Result<Vec<u8>>, u64) {
    let safe_url = redact_url(url).to_string();
    let end = (start + CHUNK_BYTES - 1).min(total_len.saturating_sub(1));
    let range = format!("bytes={start}-{end}");
    let build = || {
        let mut req = client.request(Method::GET, url).timeout(read_timeout);
        req = req.header(RANGE, range.as_str());
        for (name, value) in headers {
            req = req.header(name.as_str(), value.as_str());
        }
        req
    };

    let mut attempts = 1u64;
    let first = build().send().await;
    let resp = if first.as_ref().err().is_some_and(|error| {
        error.is_request() && !error.is_connect() && !error.is_timeout() && !error.is_builder()
    }) {
        attempts += 1;
        build().send().await
    } else {
        first
    };

    let resp = match resp {
        Ok(r) => r,
        Err(e) => {
            let kind = if e.is_timeout() {
                ErrorKind::TimedOut
            } else {
                ErrorKind::Other
            };
            return (
                Err(IoError::new(
                    kind,
                    format!("GET {safe_url}: {}", e.without_url()),
                )),
                attempts,
            );
        }
    };
    let status = resp.status();
    if status == StatusCode::PARTIAL_CONTENT {
        match resp.bytes().await {
            Ok(data) if data.is_empty() => (
                Err(to_io(LekisError::new(
                    ErrorCode::Decode,
                    format!("range {range} of {safe_url} returned no data"),
                ))),
                attempts,
            ),
            Ok(data) => {
                if start == 0 {
                    if let Err(err) = validate_audio_payload_prefix(&data) {
                        return (Err(to_io(err)), attempts);
                    }
                }
                (Ok(data.to_vec()), attempts)
            }
            Err(e) => {
                let kind = if e.is_timeout() {
                    ErrorKind::TimedOut
                } else {
                    ErrorKind::Other
                };
                (
                    Err(IoError::new(
                        kind,
                        format!("cannot read body of {safe_url}: {}", e.without_url()),
                    )),
                    attempts,
                )
            }
        }
    } else if status == StatusCode::OK {
        (
            Err(to_io(LekisError::new(
                ErrorCode::Decode,
                format!("{safe_url} ignored Range {range}, cannot stream it as a seekable source"),
            ))),
            attempts,
        )
    } else {
        (Err(to_io(map_status(status, &safe_url))), attempts)
    }
}

/// 静态 Range 请求发送器（供 legacy blocking 前台读与后台预取线程复用）。
pub(super) fn fetch_chunk_with_client(
    client: &reqwest::blocking::Client,
    url: &str,
    headers: &[(String, String)],
    total_len: u64,
    start: u64,
) -> (std::io::Result<Vec<u8>>, u64) {
    let safe_url = redact_url(url).to_string();
    let end = (start + CHUNK_BYTES - 1).min(total_len.saturating_sub(1));
    let range = format!("bytes={start}-{end}");
    let build = || {
        let mut req = client.request(Method::GET, url).timeout(REQUEST_TIMEOUT);
        req = req.header(RANGE, range.as_str());
        for (name, value) in headers {
            req = req.header(name.as_str(), value.as_str());
        }
        req
    };

    let mut attempts = 1u64;
    let first = build().send();
    let resp = if first.as_ref().err().is_some_and(|error| {
        error.is_request() && !error.is_connect() && !error.is_timeout() && !error.is_builder()
    }) {
        attempts += 1;
        build().send()
    } else {
        first
    };

    let resp = match resp {
        Ok(r) => r,
        Err(e) => {
            let kind = if e.is_timeout() {
                ErrorKind::TimedOut
            } else {
                ErrorKind::Other
            };
            return (
                Err(IoError::new(
                    kind,
                    format!("GET {safe_url}: {}", e.without_url()),
                )),
                attempts,
            );
        }
    };
    let status = resp.status();
    if status == StatusCode::PARTIAL_CONTENT {
        match resp.bytes() {
            Ok(data) if data.is_empty() => (
                Err(to_io(LekisError::new(
                    ErrorCode::Decode,
                    format!("range {range} of {safe_url} returned no data"),
                ))),
                attempts,
            ),
            Ok(data) => {
                if start == 0 {
                    if let Err(err) = validate_audio_payload_prefix(&data) {
                        return (Err(to_io(err)), attempts);
                    }
                }
                (Ok(data.to_vec()), attempts)
            }
            Err(e) => {
                let kind = if e.is_timeout() {
                    ErrorKind::TimedOut
                } else {
                    ErrorKind::Other
                };
                (
                    Err(IoError::new(
                        kind,
                        format!("cannot read body of {safe_url}: {}", e.without_url()),
                    )),
                    attempts,
                )
            }
        }
    } else if status == StatusCode::OK {
        (
            Err(to_io(LekisError::new(
                ErrorCode::Decode,
                format!("{safe_url} ignored Range {range}, cannot stream it as a seekable source"),
            ))),
            attempts,
        )
    } else {
        (Err(to_io(map_status(status, &safe_url))), attempts)
    }
}

pub(super) enum SendAsyncError {
    Cancelled,
    TimedOut(Duration),
    Reqwest(reqwest::Error),
}

impl SendAsyncError {
    pub(super) fn into_lekis_error(self, method: &str, safe_url: &str) -> LekisError {
        match self {
            Self::Cancelled => LekisError::new(
                ErrorCode::Network,
                format!("{method} {safe_url}: cancelled"),
            ),
            Self::TimedOut(timeout) => LekisError::new(
                ErrorCode::Network,
                format!("{method} {safe_url}: timed out after {timeout:?}"),
            ),
            Self::Reqwest(e) => LekisError::new(
                ErrorCode::Network,
                format!("{method} {safe_url}: {}", e.without_url()),
            ),
        }
    }

    pub(super) fn into_io_error(self, method: &str, safe_url: &str) -> IoError {
        match self {
            Self::Cancelled => IoError::new(
                ErrorKind::Interrupted,
                format!("{method} {safe_url}: cancelled"),
            ),
            Self::TimedOut(timeout) => IoError::new(
                ErrorKind::TimedOut,
                format!("{method} {safe_url}: timed out after {timeout:?}"),
            ),
            Self::Reqwest(e) => {
                let kind = if e.is_timeout() {
                    ErrorKind::TimedOut
                } else {
                    ErrorKind::Other
                };
                IoError::new(kind, format!("{method} {safe_url}: {}", e.without_url()))
            }
        }
    }
}
