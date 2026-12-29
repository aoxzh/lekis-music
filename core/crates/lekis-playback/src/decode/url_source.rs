//! 通过 HTTP Range 分块读取的 symphonia 媒体源（PLY-08）。
//!
//! 播放网络源（服务器源、插件源、网络电台）时 `MediaSource::location` 是
//! [`MediaLocation::Url`](crate::MediaLocation::Url)。symphonia 要的是同步 `Read + Seek`，
//! 这里用 **reqwest 的 blocking 客户端**把 HTTP Range 请求包成一个可 seek 的媒体源：
//!
//! ```text
//! symphonia ──read/seek──► HttpRangeSource ──Range: bytes=a-b──► 服务器
//!                              │
//!                              └── 256 KiB 对齐的块缓存（最多 8 块，顺序读时预取下一块）
//! ```
//!
//! **线程模型**：只在专用解码线程上用。`reqwest::blocking` 内部会起自己的运行时线程，
//! 不能在 tokio worker 上调用（会被 `block_in_place` 的检查拦住），而解码线程本来就不是
//! tokio worker（见 [`crate::session`]）。
//!
//! **请求头**：[`MediaLocation::Url`] 带的那组 header（服务器源的 token 之类）会附加到
//! **每一个**请求上（HEAD / 长度探测 / Range），否则鉴权源会 401。
//!
//! 长度探测（决定能不能 seek）：先 `HEAD` 看 `Content-Length`；拿不到就 `GET` +
//! `Range: bytes=0-0`，从 `Content-Range: bytes 0-0/总长` 里读总长。两条路都失败
//! （例如网络电台不发长度）就退化成**不可 seek 的流式读取**：`is_seekable()` 为 `false`，
//! `byte_len()` 为 `None`，symphonia 会把它当直播流处理，只做顺序读。
//!
//! [`MediaLocation::Url`]: crate::MediaLocation::Url

use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, Result};
use reqwest::header::{ACCEPT_RANGES, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, RANGE};
use reqwest::{Method, StatusCode};
use std::collections::VecDeque;
use std::future::Future;
use std::io::{Error as IoError, ErrorKind, Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, SyncSender};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;
use tokio::runtime::Handle;
use tokio::sync::oneshot;
use tokio::task::AbortHandle;

/// 一块的大小：一次 Range 请求拉 256 KiB。
const CHUNK_BYTES: u64 = 256 * 1024;

/// 块缓存最多保留几块，超出丢最旧的（8 × 256 KiB = 2 MiB 上限）。
const MAX_CACHED_CHUNKS: usize = 8;

/// 当前块剩余不到这个量时，顺手把下一块拉进缓存。
const PREFETCH_MARGIN: u64 = CHUNK_BYTES / 4;

/// 建立 TCP 连接的超时。
const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);

/// 单次分段/探测请求的超时，以及流式读取单次读块的空闲超时。
const REQUEST_TIMEOUT: Duration = Duration::from_secs(30);

/// 协作式取消轮询间隔。
const CANCEL_POLL_INTERVAL: Duration = Duration::from_millis(25);

/// 剥离 URL 里的查询串与片段，避免将 OpenSubsonic 等鉴权参数写入日志或错误信息。
fn redact_url(url: &str) -> &str {
    url.split(['?', '#']).next().unwrap_or(url)
}

/// 请求头里的默认 UA（有些服务器会拒绝没有 UA 的请求）。
const USER_AGENT: &str = "Lekis/0.1 (playback)";

/// 一块缓存数据。
struct CachedChunk {
    /// 这一块在文件里的起始偏移（通常按 `CHUNK_BYTES` 对齐；服务器限长返回时按实际起点存储）。
    start: u64,
    /// 这一块的字节。
    data: Vec<u8>,
}

/// 跨多次短读累积开头字节进行音频魔数校验的最大长度。
const HEADER_VALIDATE_BYTES: usize = 512;

/// 后台预取线程的结果。
struct PrefetchOutput {
    start: u64,
    requests: u64,
    result: std::io::Result<Vec<u8>>,
}

/// 后台非阻塞预取工作线程状态（legacy blocking 客户端路径使用）。
struct PrefetchWorker {
    cmd_tx: SyncSender<u64>,
    res_rx: Receiver<PrefetchOutput>,
    in_flight: Option<u64>,
}

/// 异步后台预取任务槽（tokio 运行时路径使用，Drop/超时时可立即 abort）。
struct AsyncInFlightPrefetch {
    start: u64,
    rx: oneshot::Receiver<PrefetchOutput>,
    abort: AbortHandle,
}

/// 底层 HTTP 传输后端：默认走异步 `reqwest::Client`（具备真实 `read_timeout` 与协作取消），
/// 兼容保留 `with_client(reqwest::blocking::Client)` 入口。
enum HttpClientBackend {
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
fn block_on_http_io<F, T>(
    handle: &Handle,
    timeout: Duration,
    cancel: Option<&Arc<AtomicBool>>,
    fut: F,
) -> std::io::Result<T>
where
    F: Future<Output = T>,
{
    if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
        return Err(IoError::new(ErrorKind::Interrupted, "http read cancelled"));
    }
    let cancel = cancel.cloned();
    handle.block_on(async move {
        let fut = tokio::time::timeout(timeout, fut);
        let Some(cancel) = cancel else {
            return fut.await.map_err(|_| {
                IoError::new(
                    ErrorKind::TimedOut,
                    format!("http read timed out after {timeout:?}"),
                )
            });
        };
        tokio::pin!(fut);
        loop {
            tokio::select! {
                res = &mut fut => {
                    return res.map_err(|_| {
                        IoError::new(
                            ErrorKind::TimedOut,
                            format!("http read timed out after {timeout:?}"),
                        )
                    });
                }
                _ = tokio::time::sleep(CANCEL_POLL_INTERVAL) => {
                    if cancel.load(Ordering::Acquire) {
                        return Err(IoError::new(
                            ErrorKind::Interrupted,
                            "http read cancelled",
                        ));
                    }
                }
            }
        }
    })
}

/// 将异步 `reqwest::Response` 适配为具备逐块空闲超时与协作取消的同步 `Read + Send + Sync`。
struct AsyncResponseReader {
    handle: Handle,
    /// `Mutex` 保证 `Sync`；`Read::read(&mut self)` 通过 `get_mut()` 零锁开销访问。
    response: Mutex<reqwest::Response>,
    buffered: Bytes,
    read_timeout: Duration,
    cancel: Option<Arc<AtomicBool>>,
    safe_url: String,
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
fn shared_http_runtime_handle() -> Result<Handle> {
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
async fn fetch_chunk_async(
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
fn fetch_chunk_with_client(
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

/// 判断响应头是否明确宣告 `Accept-Ranges: bytes`（RFC 9110 §14.3）。
fn accepts_byte_ranges(headers: &reqwest::header::HeaderMap) -> bool {
    headers
        .get_all(ACCEPT_RANGES)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(','))
        .any(|token| token.trim().eq_ignore_ascii_case("bytes"))
}

/// 通过 HTTP Range 分块读取的 symphonia 媒体源。
///
/// 构造时就会做一次长度探测（可能需要一次网络往返）。之后 `read` 只在必要时发
/// Range 请求，`seek` 只改游标不发请求；接近块尾时非阻塞预取下一块。
pub struct HttpRangeSource {
    backend: HttpClientBackend,
    url: String,
    headers: Vec<(String, String)>,
    /// 当前读位置。
    pos: u64,
    /// 总长度；`None` 表示服务器没给长度（直播流），此时不可 seek。
    len: Option<u64>,
    /// 块缓存（最多 [`MAX_CACHED_CHUNKS`] 块，先进先出淘汰）。
    chunks: VecDeque<CachedChunk>,
    /// 非阻塞后台预取工作线程（legacy blocking 客户端路径按需启动）。
    prefetch: Arc<Mutex<Option<PrefetchWorker>>>,
    /// 非阻塞后台预取任务（异步客户端路径，Drop / 超时时可立即 abort）。
    async_prefetch: Mutex<Option<AsyncInFlightPrefetch>>,
    /// 不可 seek 时的流式响应体。
    stream: Option<Box<dyn Read + Send + Sync>>,
    /// 跨多次短读累积的流开头字节（用于 HTML/XML/JSON 错误页检测）。
    header_prefix: Vec<u8>,
    /// 是否已完成流开头音频载荷校验。
    header_validated: bool,
    /// 服务端返回的规范化 MIME 类型（小写、去掉 `; charset=...`），供 symphonia 探测与排障使用。
    content_type: Option<String>,
    /// 累计读到的字节数（诊断用）。
    bytes_read: u64,
    /// 累计发出的 HTTP 请求数（诊断用）。
    requests: u64,
}

impl Drop for HttpRangeSource {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.async_prefetch.lock() {
            if let Some(slot) = guard.take() {
                slot.abort.abort();
            }
        }
    }
}

impl HttpRangeSource {
    /// 打开一个 HTTP(S) 地址（默认复用具备逐读空闲超时的异步连接池）。
    ///
    /// `headers` 会附加到每一个请求上。长度探测失败意味着流不可 seek，但**不算错误**——
    /// 网络电台就是这样，照样能顺序播放。
    ///
    /// **只能在非 tokio worker 线程上调用**。
    pub fn new(url: impl Into<String>, headers: Vec<(String, String)>) -> Result<Self> {
        let handle = shared_http_runtime_handle()?;
        Self::new_with_handle(url, headers, handle)
    }

    /// 复用宿主 tokio 运行时句柄打开一个 HTTP(S) 地址（带逐块空闲超时）。
    pub fn new_with_handle(
        url: impl Into<String>,
        headers: Vec<(String, String)>,
        handle: Handle,
    ) -> Result<Self> {
        let client = shared_async_client()?;
        Self::with_async_options(client, handle, url, headers, REQUEST_TIMEOUT, None)
    }

    /// 用自定义异步 `reqwest::Client`、超时与可选协作取消标志打开地址（测试与高级控制用）。
    pub fn with_async_options(
        client: reqwest::Client,
        handle: Handle,
        url: impl Into<String>,
        headers: Vec<(String, String)>,
        read_timeout: Duration,
        cancel: Option<Arc<AtomicBool>>,
    ) -> Result<Self> {
        let mut source = Self {
            backend: HttpClientBackend::Async {
                client,
                handle,
                read_timeout: read_timeout.max(Duration::from_millis(1)),
                cancel,
            },
            url: url.into(),
            headers,
            pos: 0,
            len: None,
            chunks: VecDeque::new(),
            prefetch: Arc::new(Mutex::new(None)),
            async_prefetch: Mutex::new(None),
            stream: None,
            header_prefix: Vec::new(),
            header_validated: false,
            content_type: None,
            bytes_read: 0,
            requests: 0,
        };
        source.len = source.probe_len()?;
        Ok(source)
    }

    /// 用一个已经配置好的 blocking 客户端打开地址（兼容旧入口与代理/证书测试）。
    pub fn with_client(
        client: reqwest::blocking::Client,
        url: impl Into<String>,
        headers: Vec<(String, String)>,
    ) -> Result<Self> {
        let url = url.into();
        let mut source = Self {
            backend: HttpClientBackend::Blocking { client },
            url,
            headers,
            pos: 0,
            len: None,
            chunks: VecDeque::new(),
            prefetch: Arc::new(Mutex::new(None)),
            async_prefetch: Mutex::new(None),
            stream: None,
            header_prefix: Vec::new(),
            header_validated: false,
            content_type: None,
            bytes_read: 0,
            requests: 0,
        };
        source.len = source.probe_len()?;
        Ok(source)
    }

    /// 服务端响应声明的规范化 `Content-Type`（若有）。
    pub fn content_type(&self) -> Option<&str> {
        self.content_type.as_deref()
    }

    /// 总长度；`None` = 服务器没给（不可 seek）。
    pub fn byte_len(&self) -> Option<u64> {
        self.len
    }

    /// 是否可以 seek（只有在知道总长度时才行）。
    pub fn is_seekable(&self) -> bool {
        self.len.is_some()
    }

    /// 已经从网络读到的字节数。
    pub fn bytes_read(&self) -> u64 {
        self.bytes_read
    }

    /// 累计发出的 HTTP 请求数。
    pub fn requests(&self) -> u64 {
        self.requests
    }

    /// 长度探测：先 HEAD，再 `GET Range: bytes=0-0`。
    ///
    /// - 拿到长度 → `Ok(Some(len))`，可 seek；
    /// - 服务器正常响应但没给长度（网络电台、chunked 流）→ `Ok(None)`，退化成顺序读；
    /// - 鉴权失败 / 404 / 网络不通 → `Err`，这种源根本没救，早点报错。
    fn probe_len(&mut self) -> Result<Option<u64>> {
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

    fn send_async(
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
    fn send_blocking(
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

    /// 用 Range 拉一整块（`start` 必须是 [`CHUNK_BYTES`] 对齐的）。
    fn fetch_chunk(&mut self, start: u64) -> std::io::Result<Vec<u8>> {
        let total_len = self.len.unwrap_or(u64::MAX);
        match &self.backend {
            HttpClientBackend::Async {
                client,
                handle,
                read_timeout,
                cancel,
            } => {
                let (result, attempts) = block_on_http_io(
                    handle,
                    *read_timeout,
                    cancel.as_ref(),
                    fetch_chunk_async(
                        client,
                        &self.url,
                        &self.headers,
                        total_len,
                        start,
                        *read_timeout,
                    ),
                )?;
                self.requests += attempts;
                result
            }
            HttpClientBackend::Blocking { client } => {
                let (result, attempts) =
                    fetch_chunk_with_client(client, &self.url, &self.headers, total_len, start);
                self.requests += attempts;
                result
            }
        }
    }

    /// 收割已完成的后台预取块（完全非阻塞）。
    fn harvest_prefetch(&mut self) {
        let mut completed = Vec::new();
        if let Ok(mut guard) = self.async_prefetch.lock() {
            let ready = match guard.as_mut() {
                Some(slot) => match slot.rx.try_recv() {
                    Ok(out) => {
                        *guard = None;
                        Some(out)
                    }
                    Err(oneshot::error::TryRecvError::Empty) => None,
                    Err(oneshot::error::TryRecvError::Closed) => {
                        *guard = None;
                        None
                    }
                },
                None => None,
            };
            if let Some(out) = ready {
                completed.push(out);
            }
        }
        if let Ok(mut guard) = self.prefetch.lock() {
            if let Some(worker) = guard.as_mut() {
                while let Ok(out) = worker.res_rx.try_recv() {
                    if worker.in_flight == Some(out.start) {
                        worker.in_flight = None;
                    }
                    completed.push(out);
                }
            }
        }
        for out in completed {
            self.requests += out.requests;
            match out.result {
                Ok(data) => {
                    self.bytes_read += data.len() as u64;
                    self.cache_put(out.start, data);
                }
                Err(e) => {
                    tracing::debug!(
                        target: "playback::decode",
                        url = %redact_url(&self.url),
                        offset = out.start,
                        error = %e,
                        "http range background prefetch failed"
                    );
                }
            }
        }
    }

    /// 如果 `start` 正由后台预取拉取中，等待该预取结果以避免重复发起 HTTP 请求。
    fn await_in_flight_prefetch(&mut self, start: u64) -> Option<std::io::Result<Vec<u8>>> {
        if let HttpClientBackend::Async {
            handle,
            read_timeout,
            cancel,
            ..
        } = &self.backend
        {
            let slot = match self.async_prefetch.lock() {
                Ok(mut guard) => {
                    if guard.as_ref().is_some_and(|s| s.start == start) {
                        guard.take()
                    } else {
                        None
                    }
                }
                Err(_) => None,
            }?;
            let AsyncInFlightPrefetch { rx, abort, .. } = slot;
            return match block_on_http_io(handle, *read_timeout, cancel.as_ref(), rx) {
                Ok(Ok(out)) => {
                    self.requests += out.requests;
                    Some(out.result)
                }
                Ok(Err(_closed)) => None,
                Err(io_err) => {
                    abort.abort();
                    Some(Err(io_err))
                }
            };
        }

        let mut ready: Option<PrefetchOutput> = None;
        if let Ok(mut guard) = self.prefetch.lock() {
            if let Some(worker) = guard.as_mut() {
                if worker.in_flight == Some(start) {
                    while let Ok(out) = worker.res_rx.recv_timeout(REQUEST_TIMEOUT) {
                        if worker.in_flight == Some(out.start) {
                            worker.in_flight = None;
                        }
                        if out.start == start {
                            ready = Some(out);
                            break;
                        }
                    }
                }
            }
        }
        ready.map(|out| {
            self.requests += out.requests;
            out.result
        })
    }

    /// 找一块起点恰好是 `start` 的缓存。
    fn chunk_index(&self, start: u64) -> Option<usize> {
        self.chunks.iter().position(|c| c.start == start)
    }

    /// 找任意一块覆盖 `pos` 的缓存块（兼容服务端返回短于 `CHUNK_BYTES` 的非对齐块）。
    fn chunk_covering(&self, pos: u64) -> Option<usize> {
        self.chunks
            .iter()
            .position(|c| pos >= c.start && pos < c.start + c.data.len() as u64)
    }

    /// 放入一块缓存，超出上限丢最旧的。
    fn cache_put(&mut self, start: u64, data: Vec<u8>) {
        if let Some(idx) = self.chunk_index(start) {
            let _ = self.chunks.remove(idx);
        }
        self.chunks.push_back(CachedChunk { start, data });
        while self.chunks.len() > MAX_CACHED_CHUNKS {
            let _ = self.chunks.pop_front();
        }
    }

    /// 跨多次短读累积流开头的最多 [`HEADER_VALIDATE_BYTES`] 字节并校验非音频错误响应体。
    fn validate_stream_prefix(&mut self, chunk: &[u8], at_eof: bool) -> Result<()> {
        if self.header_validated {
            return Ok(());
        }
        if !chunk.is_empty() && self.header_prefix.len() < HEADER_VALIDATE_BYTES {
            let take = (HEADER_VALIDATE_BYTES - self.header_prefix.len()).min(chunk.len());
            self.header_prefix.extend_from_slice(&chunk[..take]);
        }
        let finished = at_eof || self.header_prefix.len() >= HEADER_VALIDATE_BYTES;
        if self.header_prefix.is_empty() {
            if finished {
                self.header_validated = true;
            }
            return Ok(());
        }
        let body = self
            .header_prefix
            .strip_prefix(&[0xEF, 0xBB, 0xBF])
            .unwrap_or(&self.header_prefix);
        let has_non_ws = body.iter().any(|b| !b.is_ascii_whitespace());
        if has_non_ws || finished {
            validate_audio_payload_prefix(&self.header_prefix)?;
        }
        if finished {
            self.header_validated = true;
            self.header_prefix.clear();
            self.header_prefix.shrink_to_fit();
        }
        Ok(())
    }

    /// 可 seek 时的读：按块取数据，块不满就补一次 Range。
    fn read_ranged(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let len = self.len.unwrap_or(0);
        if self.pos >= len {
            return Ok(0);
        }
        self.harvest_prefetch();

        let want = usize::try_from((len - self.pos).min(buf.len() as u64)).unwrap_or(buf.len());
        let aligned_start = self.pos / CHUNK_BYTES * CHUNK_BYTES;

        // 先查任意覆盖当前游标的缓存块；未命中时若对齐起点已有更短的块（说明服务端限制单次 206 大小），
        // 直接从非对齐的 self.pos 请求，避免重复拉同一段短块导致假 EOF。
        let idx = match self.chunk_covering(self.pos) {
            Some(idx) => idx,
            None => {
                let fetch_start = if self.chunk_index(aligned_start).is_some() {
                    self.pos
                } else {
                    aligned_start
                };
                let data = match self.await_in_flight_prefetch(fetch_start) {
                    Some(Ok(data)) => data,
                    Some(Err(e))
                        if matches!(e.kind(), ErrorKind::TimedOut | ErrorKind::Interrupted) =>
                    {
                        return Err(e);
                    }
                    Some(Err(_)) | None => self.fetch_chunk(fetch_start)?,
                };
                self.bytes_read += data.len() as u64;
                if self.pos < fetch_start + data.len() as u64 {
                    self.cache_put(fetch_start, data);
                    self.chunk_index(fetch_start).unwrap_or(0)
                } else if fetch_start != self.pos {
                    // 对齐请求返回的字节数不足以覆盖 self.pos：保留该对齐块，改从 self.pos 直接请求。
                    if !data.is_empty() {
                        self.cache_put(fetch_start, data);
                    }
                    let direct = self.fetch_chunk(self.pos)?;
                    self.bytes_read += direct.len() as u64;
                    if direct.is_empty() {
                        return Ok(0);
                    }
                    self.cache_put(self.pos, direct);
                    self.chunk_index(self.pos).unwrap_or(0)
                } else {
                    return Ok(0);
                }
            }
        };

        let read_start = self.pos;
        let (chunk_end, copied) = {
            let chunk = &self.chunks[idx];
            let offset = usize::try_from(self.pos - chunk.start).unwrap_or(0);
            let available = chunk.data.len().saturating_sub(offset);
            let n = available.min(want);
            buf[..n].copy_from_slice(&chunk.data[offset..offset + n]);
            (chunk.start + chunk.data.len() as u64, n)
        };
        if !self.header_validated && read_start == self.header_prefix.len() as u64 {
            let at_eof = read_start + copied as u64 >= len;
            self.validate_stream_prefix(&buf[..copied], at_eof)
                .map_err(to_io)?;
        }
        self.pos += copied as u64;
        self.maybe_prefetch(chunk_end);
        Ok(copied)
    }

    /// 顺序读时在后台非阻塞预取下一块（绝不阻塞同步 `Read::read`）。
    fn maybe_prefetch(&mut self, chunk_end: u64) {
        let Some(len) = self.len else {
            return;
        };
        if chunk_end >= len || chunk_end.saturating_sub(self.pos) > PREFETCH_MARGIN {
            return;
        }
        let next_start = chunk_end;
        if next_start >= len || self.chunk_covering(next_start).is_some() {
            return;
        }
        match &self.backend {
            HttpClientBackend::Async {
                client,
                handle,
                read_timeout,
                cancel,
            } => {
                if cancel
                    .as_ref()
                    .is_some_and(|flag| flag.load(Ordering::Acquire))
                {
                    return;
                }
                let Ok(mut guard) = self.async_prefetch.lock() else {
                    return;
                };
                if guard.is_some() {
                    return;
                }
                let (tx, rx) = oneshot::channel();
                let client = client.clone();
                let url = self.url.clone();
                let headers = self.headers.clone();
                let timeout = *read_timeout;
                let task = handle.spawn(async move {
                    let (result, requests) =
                        fetch_chunk_async(&client, &url, &headers, len, next_start, timeout).await;
                    let _ = tx.send(PrefetchOutput {
                        start: next_start,
                        requests,
                        result,
                    });
                });
                *guard = Some(AsyncInFlightPrefetch {
                    start: next_start,
                    rx,
                    abort: task.abort_handle(),
                });
            }
            HttpClientBackend::Blocking { client } => {
                let Ok(mut guard) = self.prefetch.lock() else {
                    return;
                };
                if guard.is_none() {
                    let (cmd_tx, cmd_rx) = mpsc::sync_channel::<u64>(1);
                    let (res_tx, res_rx) = mpsc::sync_channel::<PrefetchOutput>(2);
                    let client = client.clone();
                    let url = self.url.clone();
                    let headers = self.headers.clone();
                    let spawned = std::thread::Builder::new()
                        .name("lekis-http-prefetch".to_string())
                        .spawn(move || {
                            while let Ok(start) = cmd_rx.recv() {
                                let (result, requests) =
                                    fetch_chunk_with_client(&client, &url, &headers, len, start);
                                if res_tx
                                    .send(PrefetchOutput {
                                        start,
                                        requests,
                                        result,
                                    })
                                    .is_err()
                                {
                                    break;
                                }
                            }
                        });
                    if spawned.is_err() {
                        return;
                    }
                    *guard = Some(PrefetchWorker {
                        cmd_tx,
                        res_rx,
                        in_flight: None,
                    });
                }
                if let Some(worker) = guard.as_mut() {
                    if worker.in_flight.is_some() {
                        return;
                    }
                    if worker.cmd_tx.try_send(next_start).is_ok() {
                        worker.in_flight = Some(next_start);
                    }
                }
            }
        }
    }

    /// 不可 seek 时的读：第一次读时发起一个普通 GET，之后接着读这个响应体。
    fn read_stream(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let safe_url = redact_url(&self.url).to_string();
        if self.stream.is_none() {
            match &self.backend {
                HttpClientBackend::Async { .. } => {
                    let resp = self
                        .send_async(Method::GET, None)
                        .map_err(|e| e.into_io_error("GET", &safe_url))?;
                    let status = resp.status();
                    if !status.is_success() {
                        return Err(to_io(map_status(status, &safe_url)));
                    }
                    let HttpClientBackend::Async {
                        handle,
                        read_timeout,
                        cancel,
                        ..
                    } = &self.backend
                    else {
                        unreachable!();
                    };
                    self.stream = Some(Box::new(AsyncResponseReader {
                        handle: handle.clone(),
                        response: Mutex::new(resp),
                        buffered: Bytes::new(),
                        read_timeout: *read_timeout,
                        cancel: cancel.clone(),
                        safe_url: safe_url.clone(),
                    }));
                }
                HttpClientBackend::Blocking { .. } => {
                    let resp = self.send_blocking(Method::GET, None, None).map_err(|e| {
                        let kind = if e.is_timeout() {
                            ErrorKind::TimedOut
                        } else {
                            ErrorKind::Other
                        };
                        IoError::new(kind, format!("GET {safe_url}: {}", e.without_url()))
                    })?;
                    let status = resp.status();
                    if !status.is_success() {
                        return Err(to_io(map_status(status, &safe_url)));
                    }
                    self.stream = Some(Box::new(resp));
                }
            }
        }
        let Some(stream) = self.stream.as_mut() else {
            return Ok(0);
        };
        let n = stream.read(buf).map_err(|e| {
            if matches!(e.kind(), ErrorKind::TimedOut | ErrorKind::Interrupted) {
                e
            } else {
                IoError::new(e.kind(), format!("cannot read stream of {safe_url}: {e}"))
            }
        })?;
        self.validate_stream_prefix(&buf[..n], n == 0)
            .map_err(to_io)?;
        self.pos += n as u64;
        self.bytes_read += n as u64;
        Ok(n)
    }
}

enum SendAsyncError {
    Cancelled,
    TimedOut(Duration),
    Reqwest(reqwest::Error),
}

impl SendAsyncError {
    fn into_lekis_error(self, method: &str, safe_url: &str) -> LekisError {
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

    fn into_io_error(self, method: &str, safe_url: &str) -> IoError {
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

impl std::fmt::Debug for HttpRangeSource {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        // 客户端里带着连接池和证书，不打出来；URL 查询串脱敏。
        f.debug_struct("HttpRangeSource")
            .field("url", &redact_url(&self.url))
            .field("pos", &self.pos)
            .field("len", &self.len)
            .field("cached_chunks", &self.chunks.len())
            .field("streaming", &self.stream.is_some())
            .field("bytes_read", &self.bytes_read)
            .field("requests", &self.requests)
            .finish()
    }
}

impl Read for HttpRangeSource {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        if self.len.is_some() {
            self.read_ranged(buf)
        } else {
            self.read_stream(buf)
        }
    }
}

impl Seek for HttpRangeSource {
    fn seek(&mut self, from: SeekFrom) -> std::io::Result<u64> {
        if self.len.is_none() {
            return match from {
                SeekFrom::Current(0) => Ok(self.pos),
                _ => Err(IoError::new(
                    ErrorKind::Unsupported,
                    "cannot seek non-seekable HTTP stream",
                )),
            };
        }
        // 只改游标：真正的数据在 read 时按块拉，所以 seek 不会卡住。
        let new_pos = match from {
            SeekFrom::Start(offset) => offset as i128,
            SeekFrom::Current(delta) => self.pos as i128 + delta as i128,
            SeekFrom::End(delta) => match self.len {
                Some(len) => len as i128 + delta as i128,
                None => {
                    return Err(IoError::new(
                        ErrorKind::Unsupported,
                        "cannot seek from end with unknown length",
                    ))
                }
            },
        };
        if new_pos < 0 {
            return Err(IoError::new(
                ErrorKind::InvalidInput,
                "seek to negative offset",
            ));
        }
        self.pos = new_pos as u64;
        Ok(self.pos)
    }
}

impl symphonia::core::io::MediaSource for HttpRangeSource {
    fn is_seekable(&self) -> bool {
        self.len.is_some()
    }

    fn byte_len(&self) -> Option<u64> {
        self.len
    }
}

/// 编译期确认适配器满足 symphonia 对 `MediaSource` 的线程安全要求。
#[allow(dead_code)]
fn assert_source_traits() {
    fn check<T: symphonia::core::io::MediaSource + Send + Sync>() {}
    check::<HttpRangeSource>();
}

/// 读 `Content-Length` 这类整数头。
///
/// 不用 `Response::content_length()`：它对 HEAD 响应会返回 body 的长度（0），
/// 而我们要的是响应头里声明的资源长度。
fn header_u64(
    headers: &reqwest::header::HeaderMap,
    name: reqwest::header::HeaderName,
) -> Option<u64> {
    headers
        .get(name)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.trim().parse::<u64>().ok())
}

/// 从 `Content-Range: bytes 0-0/12345` 里取 `(start, end, total)`。
fn parse_content_range(headers: &reqwest::header::HeaderMap) -> Option<(u64, u64, u64)> {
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
fn content_range_total(headers: &reqwest::header::HeaderMap) -> Option<u64> {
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
fn map_status(status: StatusCode, url: &str) -> LekisError {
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
fn is_fatal_status(status: StatusCode) -> bool {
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
fn is_fatal_request_error(e: &reqwest::Error) -> bool {
    e.is_connect() || e.is_body() || e.is_decode()
}

/// 把播放错误转成 `std::io::Error`（symphonia 的 `Read`/`Seek` 只能返回 io 错误）。
///
/// 错误类型保留下来，上层诊断时能看出是鉴权问题还是网络问题。
fn to_io(e: LekisError) -> IoError {
    let kind = match e.code {
        ErrorCode::Auth | ErrorCode::PermissionDenied => ErrorKind::PermissionDenied,
        ErrorCode::Decode => ErrorKind::InvalidData,
        ErrorCode::NotFound => ErrorKind::NotFound,
        ErrorCode::InvalidArgument => ErrorKind::InvalidInput,
        _ => ErrorKind::Other,
    };
    IoError::new(kind, e.to_string())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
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
                line.split_once(':').map(|(name, value)| {
                    (name.trim().to_ascii_lowercase(), value.trim().to_string())
                })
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
        behaviour.required_header =
            Some(("authorization".to_string(), "Bearer token-42".to_string()));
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
}
