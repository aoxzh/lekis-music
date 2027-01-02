//! 把 [`lekis_vfs::Vfs`] 的按范围读取适配成 symphonia 的同步 [`MediaSource`]。
//!
//! symphonia 的 `MediaSource` 是同步的 `Read + Seek`，而 [`Vfs::read_range`] 是异步的。
//! 适配器跑在**专用解码线程**上（不是 tokio worker），所以可以用 `Handle::block_on`
//! 同步等待。
//!
//! 为避免解码器/容器探测阶段大量小尺寸 `read` 造成 SMB/WebDAV/NFS/SFTP 逐次往返，
//! 这里维护一个 **256 KiB 对齐、最多 8 块（2 MiB）的 LRU 块缓存**，并在顺序读取接近块尾时
//! 通过 tokio 后台任务非阻塞预取下一块（PLY-08）。
//!
//! [`Vfs::read_range`]: lekis_vfs::Vfs::read_range
//! [`MediaSource`]: symphonia::core::io::MediaSource

use crate::io_bridge;
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, Result};
use lekis_vfs::{Vfs, VfsPath};
use std::collections::VecDeque;
use std::future::Future;
use std::io::{Error as IoError, ErrorKind, Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::runtime::Handle;
use tokio::sync::oneshot;
use tokio::task::AbortHandle;

/// 默认分块大小：256 KiB 对齐读取，兼顾吞吐量与随机 seek 延迟。
const DEFAULT_CHUNK_BYTES: u64 = 256 * 1024;

/// 块缓存上限：最多保留 8 块（8 × 256 KiB = 2 MiB），按 LRU 淘汰。
const DEFAULT_MAX_CACHED_CHUNKS: usize = 8;

/// 当前块剩余不足 1/4 时，在后台异步预取下一块。
const PREFETCH_DIVISOR: u64 = 4;

/// 单次 VFS 分块读/预取等待上限，避免 SMB/NFS 断链或休眠时永久卡死 `Session::stop()`。
const DEFAULT_IO_TIMEOUT: Duration = Duration::from_secs(30);

/// 分块读取遇到瞬态网络/连接重置错误时的最大自动重试次数（受单次 `io_timeout` 总预算约束）。
const MAX_CHUNK_RETRIES: usize = 3;

/// 分块瞬态重试的初始退避基准（指数退避：150 ms / 300 ms / 600 ms）。
const DEFAULT_RETRY_BACKOFF_BASE: Duration = Duration::from_millis(150);

fn is_transient_vfs_error(err: &LekisError) -> bool {
    matches!(
        err.code,
        ErrorCode::Network | ErrorCode::RateLimited | ErrorCode::Io
    )
}

fn is_transient_io_error(err: &IoError) -> bool {
    if let Some(inner) = err.get_ref().and_then(|e| e.downcast_ref::<LekisError>()) {
        return is_transient_vfs_error(inner);
    }
    matches!(
        err.kind(),
        ErrorKind::ConnectionReset
            | ErrorKind::ConnectionAborted
            | ErrorKind::BrokenPipe
            | ErrorKind::UnexpectedEof
            | ErrorKind::TimedOut
            | ErrorKind::Other
    )
}

struct CachedChunk {
    /// 文件内起始偏移（按 `chunk_bytes` 对齐）。
    start: u64,
    data: Bytes,
}

struct InFlightPrefetch {
    start: u64,
    rx: oneshot::Receiver<Result<Bytes>>,
    abort: AbortHandle,
}

/// 通过 VFS 分块读取的 symphonia 媒体源。
///
/// 线程安全性：`read_range` 是 `&self` 的异步方法，内部实现都是线程安全的
/// （`Arc<dyn Vfs>` 本身 `Send + Sync`），预取槽通过 `Mutex` 同步封装，
/// 因此满足 `Send + Sync`。
pub struct VfsMediaSource {
    vfs: Arc<dyn Vfs>,
    path: VfsPath,
    /// 当前读位置。
    pos: u64,
    /// 文件总长度（未知时为 `None`，此时 `byte_len` 返回 `None`，symphonia 会退化成不可 seek 的估算）。
    len: Option<u64>,
    handle: Handle,
    /// 单次 VFS I/O 等待超时。
    io_timeout: Duration,
    /// 分块读取瞬态重试的退避基准（可在测试中缩短）。
    retry_backoff_base: Duration,
    /// 可选协作式取消标志（置 `true` 时尽快以 `ErrorKind::Interrupted` 退出阻塞读）。
    cancel: Option<Arc<AtomicBool>>,
    /// 对齐读取的块大小（字节）。
    chunk_bytes: u64,
    /// 缓存槽上限（LRU）。
    max_chunks: usize,
    /// 对齐块缓存（队尾最新、队头最久未使用）。
    chunks: VecDeque<CachedChunk>,
    /// 后台非阻塞预取槽（同一时刻最多 1 个在途块，读取命中该块时直接等待以避免重复请求）。
    prefetch: std::sync::Mutex<Option<InFlightPrefetch>>,
    /// 累计从 VFS 实际读取的字节数（诊断用）。
    bytes_read: u64,
    /// 累计发出的 VFS `read_range` 次数（诊断用）。
    read_ops: u64,
}

impl VfsMediaSource {
    /// 创建一个新的 VFS 媒体源（默认 256 KiB 块 × 8 块 LRU 缓存）。
    ///
    /// `len` 是文件大小（来自 `stat`）；拿不到就传 `None`。
    /// `handle` 是宿主 tokio 运行时的句柄，用来把异步 `read_range` 变成同步读与后台预取。
    pub fn new(vfs: Arc<dyn Vfs>, path: VfsPath, len: Option<u64>, handle: Handle) -> Self {
        Self::with_cache_config(
            vfs,
            path,
            len,
            handle,
            DEFAULT_CHUNK_BYTES,
            DEFAULT_MAX_CACHED_CHUNKS,
        )
    }

    /// 以自定义分块大小与缓存块数创建 VFS 媒体源（测试与调优用）。
    pub fn with_cache_config(
        vfs: Arc<dyn Vfs>,
        path: VfsPath,
        len: Option<u64>,
        handle: Handle,
        chunk_bytes: u64,
        max_chunks: usize,
    ) -> Self {
        Self {
            vfs,
            path,
            pos: 0,
            len,
            handle,
            io_timeout: DEFAULT_IO_TIMEOUT,
            retry_backoff_base: DEFAULT_RETRY_BACKOFF_BASE,
            cancel: None,
            chunk_bytes: chunk_bytes.max(4 * 1024),
            max_chunks: max_chunks.max(2),
            chunks: VecDeque::new(),
            prefetch: std::sync::Mutex::new(None),
            bytes_read: 0,
            read_ops: 0,
        }
    }

    /// 覆盖单次 VFS 分块读取/预取超时（默认 30 秒）。
    pub fn with_io_timeout(mut self, timeout: Duration) -> Self {
        self.io_timeout = timeout.max(Duration::from_millis(1));
        self
    }

    /// 覆盖分块读取瞬态重试退避基准（默认 150 ms；主要用于测试加速）。
    pub fn with_retry_backoff(mut self, base: Duration) -> Self {
        self.retry_backoff_base = base;
        self
    }

    /// 绑定协作式取消标志：当该标志变为 `true` 时，在途 VFS 读取会尽快以 `Interrupted` 退出。
    pub fn with_cancel(mut self, cancel: Arc<AtomicBool>) -> Self {
        self.cancel = Some(cancel);
        self
    }

    fn is_cancelled(&self) -> bool {
        self.cancel
            .as_ref()
            .is_some_and(|flag| flag.load(Ordering::Acquire))
    }

    /// 在宿主 tokio 运行时上以有界超时 + 可选协作取消运行异步 VFS I/O。
    fn block_on_io<F, T>(&self, fut: F) -> std::io::Result<T>
    where
        F: Future<Output = T>,
    {
        io_bridge::block_on_io_with_cancel(
            &self.handle,
            self.io_timeout,
            self.cancel.as_ref(),
            "vfs read",
            fut,
        )
    }

    /// 已经从底层 VFS 读取的字节数。
    pub fn bytes_read(&self) -> u64 {
        self.bytes_read
    }

    /// 已经向底层 VFS 发出的 `read_range` 调用次数。
    pub fn read_ops(&self) -> u64 {
        self.read_ops
    }

    fn io_err(e: LekisError) -> IoError {
        let kind = match e.code {
            ErrorCode::NotFound => ErrorKind::NotFound,
            ErrorCode::PermissionDenied => ErrorKind::PermissionDenied,
            ErrorCode::Network | ErrorCode::RateLimited => ErrorKind::ConnectionReset,
            ErrorCode::Cancelled => ErrorKind::Interrupted,
            ErrorCode::InvalidArgument => ErrorKind::InvalidInput,
            _ => ErrorKind::Other,
        };
        IoError::new(kind, e)
    }

    /// 查找任意覆盖 `pos` 的缓存块，命中后提升至 LRU 队尾。
    fn lookup_lru(&mut self, pos: u64) -> Option<usize> {
        let idx = self
            .chunks
            .iter()
            .position(|c| pos >= c.start && pos < c.start + c.data.len() as u64)?;
        if idx + 1 < self.chunks.len() {
            if let Some(chunk) = self.chunks.remove(idx) {
                self.chunks.push_back(chunk);
            }
            Some(self.chunks.len() - 1)
        } else {
            Some(idx)
        }
    }

    fn has_chunk(&self, start: u64) -> bool {
        self.chunks.iter().any(|c| c.start == start)
    }

    fn has_chunk_covering(&self, pos: u64) -> bool {
        self.chunks
            .iter()
            .any(|c| pos >= c.start && pos < c.start + c.data.len() as u64)
    }

    fn cache_put(&mut self, start: u64, data: Bytes) {
        if let Some(idx) = self.chunks.iter().position(|c| c.start == start) {
            let _ = self.chunks.remove(idx);
        }
        self.chunks.push_back(CachedChunk { start, data });
        while self.chunks.len() > self.max_chunks {
            let _ = self.chunks.pop_front();
        }
    }

    /// 收割已完成的后台预取块，绝不阻塞。
    fn harvest_prefetch(&mut self) {
        let ready = match self.prefetch.lock() {
            Ok(mut guard) => match guard.as_mut() {
                Some(slot) => match slot.rx.try_recv() {
                    Ok(res) => {
                        let start = slot.start;
                        *guard = None;
                        Some((start, res))
                    }
                    Err(oneshot::error::TryRecvError::Empty) => None,
                    Err(oneshot::error::TryRecvError::Closed) => {
                        *guard = None;
                        None
                    }
                },
                None => None,
            },
            Err(_) => None,
        };
        if let Some((start, outcome)) = ready {
            match outcome {
                Ok(data) if !data.is_empty() => {
                    self.bytes_read += data.len() as u64;
                    self.read_ops += 1;
                    self.cache_put(start, data);
                }
                Ok(_) => {}
                Err(err) => {
                    tracing::debug!(
                        target: "playback::decode",
                        path = %self.path,
                        offset = start,
                        error = %err,
                        "vfs background prefetch failed"
                    );
                }
            }
        }
    }

    /// 如果 `start` 正由后台预取任务拉取中，直接等待它完成，避免发出重复的 VFS 请求。
    fn await_in_flight_prefetch(&mut self, start: u64) -> Option<std::io::Result<Bytes>> {
        let slot = match self.prefetch.lock() {
            Ok(mut guard) => {
                if guard.as_ref().is_some_and(|slot| slot.start == start) {
                    guard.take()
                } else {
                    None
                }
            }
            Err(_) => None,
        }?;
        self.read_ops += 1;
        let InFlightPrefetch { rx, abort, .. } = slot;
        match self.block_on_io(rx) {
            Ok(Ok(Ok(data))) => {
                if data.is_empty() && self.len.is_some_and(|len| start < len) {
                    tracing::debug!(
                        target: "playback::decode",
                        path = %self.path,
                        offset = start,
                        "vfs background prefetch returned empty chunk before EOF; falling back to foreground fetch"
                    );
                    return None;
                }
                self.bytes_read += data.len() as u64;
                Some(Ok(data))
            }
            Ok(Ok(Err(err))) => {
                if is_transient_vfs_error(&err) {
                    tracing::debug!(
                        target: "playback::decode",
                        path = %self.path,
                        offset = start,
                        error = %err,
                        "vfs background prefetch hit transient error; falling back to foreground fetch with retry"
                    );
                    None
                } else {
                    Some(Err(Self::io_err(err)))
                }
            }
            Ok(Err(_closed)) => {
                if self.is_cancelled() {
                    Some(Err(IoError::new(
                        ErrorKind::Interrupted,
                        "vfs prefetch cancelled",
                    )))
                } else {
                    None
                }
            }
            Err(io_err) => {
                abort.abort();
                Some(Err(io_err))
            }
        }
    }

    /// 当前块读到后 1/4 时，在 tokio 运行时上非阻塞预取下一对齐块。
    fn maybe_prefetch(&mut self, chunk_end: u64) {
        if self.is_cancelled() {
            return;
        }
        let Some(len) = self.len else {
            return;
        };
        let margin = self.chunk_bytes / PREFETCH_DIVISOR;
        if chunk_end >= len || chunk_end.saturating_sub(self.pos) > margin {
            return;
        }
        let next_start = chunk_end;
        if next_start >= len || self.has_chunk_covering(next_start) {
            return;
        }
        let Ok(mut guard) = self.prefetch.lock() else {
            return;
        };
        if guard.is_some() {
            return;
        }
        let (tx, rx) = oneshot::channel();
        let end = (next_start + self.chunk_bytes).min(len);
        let vfs = self.vfs.clone();
        let path = self.path.clone();
        let io_timeout = self.io_timeout;
        let task = self.handle.spawn(async move {
            let res =
                match io_bridge::with_timeout(io_timeout, vfs.read_range(&path, next_start..end))
                    .await
                {
                    Ok(Ok(bytes)) => Ok(bytes),
                    Ok(Err(e)) => Err(e),
                    Err(_) => Err(LekisError::new(
                        ErrorCode::Network,
                        format!("vfs prefetch timed out after {io_timeout:?}"),
                    )),
                };
            let _ = tx.send(res);
        });
        *guard = Some(InFlightPrefetch {
            start: next_start,
            rx,
            abort: task.abort_handle(),
        });
    }

    fn fetch_chunk(&mut self, start: u64) -> std::io::Result<Bytes> {
        let end = match self.len {
            Some(len) => (start + self.chunk_bytes).min(len),
            None => start + self.chunk_bytes,
        };
        if end <= start {
            return Ok(Bytes::new());
        }
        let deadline = Instant::now() + self.io_timeout;
        let expect_non_empty = self.len.is_some_and(|len| start < len);

        for attempt in 0..=MAX_CHUNK_RETRIES {
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining.is_zero() {
                return Err(IoError::new(
                    ErrorKind::TimedOut,
                    format!("vfs read timed out after {:?}", self.io_timeout),
                ));
            }
            self.read_ops += 1;
            let attempt_res = io_bridge::block_on_io_with_cancel(
                &self.handle,
                remaining,
                self.cancel.as_ref(),
                "vfs read",
                self.vfs.read_range(&self.path, start..end),
            )
            .and_then(|res| res.map_err(Self::io_err));

            match attempt_res {
                Ok(chunk) if !chunk.is_empty() || !expect_non_empty => {
                    self.bytes_read += chunk.len() as u64;
                    return Ok(chunk);
                }
                Ok(_) => {
                    // 已知文件总长且尚未到达末尾，却收到空块：按瞬态网络截断处理，禁止伪造 EOF 或误标 Decode。
                    let err = Self::io_err(LekisError::new(
                        ErrorCode::Network,
                        format!("vfs read returned empty chunk at {start}..{end} before known EOF"),
                    ));
                    if attempt < MAX_CHUNK_RETRIES && self.sleep_retry_backoff(attempt, deadline)? {
                        tracing::debug!(
                            target: "playback::decode",
                            path = %self.path,
                            offset = start,
                            attempt = attempt + 1,
                            "vfs chunk read returned unexpected empty body before EOF; retrying"
                        );
                        continue;
                    }
                    return Err(err);
                }
                Err(err) => {
                    if attempt < MAX_CHUNK_RETRIES
                        && !self.is_cancelled()
                        && is_transient_io_error(&err)
                        && self.sleep_retry_backoff(attempt, deadline)?
                    {
                        tracing::debug!(
                            target: "playback::decode",
                            path = %self.path,
                            offset = start,
                            attempt = attempt + 1,
                            error = %err,
                            "vfs chunk read hit transient error; retrying"
                        );
                        continue;
                    }
                    return Err(err);
                }
            }
        }
        Err(IoError::new(
            ErrorKind::ConnectionReset,
            "vfs chunk read retries exhausted",
        ))
    }

    /// 按指数退避等待一次瞬态重试；若剩余总超时不足则返回 `Ok(false)` 放弃继续重试，
    /// 若期间触发协作取消则立刻返回 `Err(Interrupted)`。
    fn sleep_retry_backoff(&self, attempt: usize, deadline: Instant) -> std::io::Result<bool> {
        let shift = u32::try_from(attempt).unwrap_or(4).min(4);
        let delay = self.retry_backoff_base.saturating_mul(1u32 << shift);
        let remaining = deadline.saturating_duration_since(Instant::now());
        // 至少留出少量时间给下一次真实请求；如果预算已耗尽（如真超时），直接停止重试。
        if remaining <= delay.saturating_add(Duration::from_millis(10)) {
            return Ok(false);
        }
        if delay.is_zero() {
            return Ok(true);
        }
        let sleep_until = Instant::now() + delay;
        while Instant::now() < sleep_until {
            if self.is_cancelled() {
                return Err(IoError::new(
                    ErrorKind::Interrupted,
                    "vfs retry backoff cancelled",
                ));
            }
            let step = sleep_until
                .saturating_duration_since(Instant::now())
                .min(Duration::from_millis(20));
            if !step.is_zero() {
                std::thread::sleep(step);
            }
        }
        if self.is_cancelled() {
            return Err(IoError::new(
                ErrorKind::Interrupted,
                "vfs retry backoff cancelled",
            ));
        }
        Ok(true)
    }
}

impl Drop for VfsMediaSource {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.prefetch.lock() {
            if let Some(slot) = guard.take() {
                slot.abort.abort();
            }
        }
    }
}

impl Read for VfsMediaSource {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        if let Some(len) = self.len {
            if self.pos >= len {
                return Ok(0);
            }
        }
        self.harvest_prefetch();

        let aligned_start = (self.pos / self.chunk_bytes) * self.chunk_bytes;
        let idx = match self.lookup_lru(self.pos) {
            Some(idx) => idx,
            None => {
                // 缓存未命中：若对齐块已存在但长度不足以覆盖 self.pos（说明底层 VFS 限制单次返回长度），
                // 直接从非对齐的 self.pos 读取，避免重复拉取同一短块导致假 EOF。
                let fetch_start = if self.has_chunk(aligned_start) {
                    self.pos
                } else {
                    aligned_start
                };
                let data = match self.await_in_flight_prefetch(fetch_start) {
                    Some(res) => res?,
                    None => self.fetch_chunk(fetch_start)?,
                };
                if !data.is_empty() && self.pos < fetch_start + data.len() as u64 {
                    self.cache_put(fetch_start, data);
                    self.chunks.len() - 1
                } else if fetch_start != self.pos && !data.is_empty() {
                    self.cache_put(fetch_start, data);
                    let direct = self.fetch_chunk(self.pos)?;
                    if direct.is_empty() {
                        return Ok(0);
                    }
                    self.cache_put(self.pos, direct);
                    self.chunks.len() - 1
                } else {
                    // 长度未知或文件已被截断：到达 EOF。
                    return Ok(0);
                }
            }
        };

        let (chunk_end, copied) = {
            let chunk = &self.chunks[idx];
            let offset = usize::try_from(self.pos - chunk.start).unwrap_or(0);
            let available = chunk.data.len().saturating_sub(offset);
            let max_want = match self.len {
                Some(len) => {
                    usize::try_from((len - self.pos).min(buf.len() as u64)).unwrap_or(buf.len())
                }
                None => buf.len(),
            };
            let n = available.min(max_want);
            buf[..n].copy_from_slice(&chunk.data[offset..offset + n]);
            (chunk.start + chunk.data.len() as u64, n)
        };
        self.pos += copied as u64;
        self.maybe_prefetch(chunk_end);
        Ok(copied)
    }
}

impl Seek for VfsMediaSource {
    fn seek(&mut self, from: SeekFrom) -> std::io::Result<u64> {
        let new_pos = match from {
            SeekFrom::Start(off) => off as i128,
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
        // 块缓存按绝对文件偏移索引，seek 不需要清空缓存（往返探测文件头和尾标签可直接命中）。
        self.pos = new_pos as u64;
        Ok(self.pos)
    }
}

impl symphonia::core::io::MediaSource for VfsMediaSource {
    fn is_seekable(&self) -> bool {
        self.len.is_some()
    }

    fn byte_len(&self) -> Option<u64> {
        self.len
    }
}

/// 一种"读取器"抽象：给定 `MediaLocation` 拿到可 seek 的源。
///
/// 目前只有 VFS 需要这层间接，保留成 trait object 是为了以后接 HTTP Range 流（PLY-08）。
pub type RemoteSource = Box<dyn symphonia::core::io::MediaSource + Send + Sync>;

/// 一次性读整个文件的便捷实现（给 `CachedFile` 用；本地文件其实直接用 `File` 更好）。
///
/// 注意：这只是给测试和小的缓存文件用，别拿它读大文件。
pub fn whole_file_source(path: &str) -> Result<Box<dyn Read + Send + Sync>> {
    let file = std::fs::File::open(path)
        .map_err(|e| LekisError::new(lekis_types::ErrorCode::Io, format!("open {path}: {e}")))?;
    Ok(Box::new(file))
}

#[cfg(test)]
#[path = "media_source_tests.rs"]
mod tests;
