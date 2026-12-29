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

mod probe;
mod transport;
mod validation;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests;

pub use transport::{shared_async_client, shared_blocking_client};
pub use validation::{
    validate_audio_payload_prefix, validate_audio_response_headers, validate_audio_transfer_len,
    validate_cached_audio_file,
};

use bytes::Bytes;
use lekis_types::Result;
use reqwest::Method;
use std::collections::VecDeque;
use std::io::{Error as IoError, ErrorKind, Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, SyncSender};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::runtime::Handle;
use tokio::sync::oneshot;
use tokio::task::AbortHandle;
use transport::{
    block_on_http_io, fetch_chunk_async, fetch_chunk_with_client, shared_http_runtime_handle,
    AsyncResponseReader, HttpClientBackend,
};
use validation::{map_status, redact_url, to_io};

/// 一块的大小：一次 Range 请求拉 256 KiB。
pub(super) const CHUNK_BYTES: u64 = 256 * 1024;

/// 块缓存最多保留几块，超出丢最旧的（8 × 256 KiB = 2 MiB 上限）。
const MAX_CACHED_CHUNKS: usize = 8;

/// 当前块剩余不到这个量时，顺手把下一块拉进缓存。
const PREFETCH_MARGIN: u64 = CHUNK_BYTES / 4;

/// 建立 TCP 连接的超时。
pub(super) const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);

/// 单次分段/探测请求的超时，以及流式读取单次读块的空闲超时。
pub(super) const REQUEST_TIMEOUT: Duration = Duration::from_secs(30);

/// 请求头里的默认 UA（有些服务器会拒绝没有 UA 的请求）。
pub(super) const USER_AGENT: &str = "Lekis/0.1 (playback)";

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
