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

use bytes::Bytes;
use lekis_types::{LekisError, Result};
use lekis_vfs::{Vfs, VfsPath};
use std::collections::VecDeque;
use std::future::Future;
use std::io::{Error as IoError, ErrorKind, Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;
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

/// 协作式取消轮询间隔。
const CANCEL_POLL_INTERVAL: Duration = Duration::from_millis(25);

struct CachedChunk {
    /// 文件内起始偏移（按 `chunk_bytes` 对齐）。
    start: u64,
    data: Bytes,
}

struct InFlightPrefetch {
    start: u64,
    rx: oneshot::Receiver<std::result::Result<Bytes, String>>,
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
        if self.is_cancelled() {
            return Err(IoError::new(ErrorKind::Interrupted, "vfs read cancelled"));
        }
        let timeout = self.io_timeout;
        let cancel = self.cancel.clone();
        self.handle.block_on(async move {
            let fut = tokio::time::timeout(timeout, fut);
            let Some(cancel) = cancel else {
                return fut.await.map_err(|_| {
                    IoError::new(
                        ErrorKind::TimedOut,
                        format!("vfs read timed out after {timeout:?}"),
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
                                format!("vfs read timed out after {timeout:?}"),
                            )
                        });
                    }
                    _ = tokio::time::sleep(CANCEL_POLL_INTERVAL) => {
                        if cancel.load(Ordering::Acquire) {
                            return Err(IoError::new(
                                ErrorKind::Interrupted,
                                "vfs read cancelled",
                            ));
                        }
                    }
                }
            }
        })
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
        IoError::other(e.to_string())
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
                self.bytes_read += data.len() as u64;
                Some(Ok(data))
            }
            Ok(Ok(Err(err))) => Some(Err(IoError::other(err))),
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
            let res = match tokio::time::timeout(io_timeout, vfs.read_range(&path, next_start..end))
                .await
            {
                Ok(Ok(bytes)) => Ok(bytes),
                Ok(Err(e)) => Err(e.to_string()),
                Err(_) => Err(format!("vfs prefetch timed out after {io_timeout:?}")),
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
        self.read_ops += 1;
        let chunk = self
            .block_on_io(self.vfs.read_range(&self.path, start..end))?
            .map_err(Self::io_err)?;
        self.bytes_read += chunk.len() as u64;
        Ok(chunk)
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
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_vfs::local::LocalVfs;

    /// VFS 适配器必须能从任意偏移读出正确的字节（symphonia 的 seek 依赖它）。
    #[test]
    fn vfs_source_reads_and_seeks() {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .expect("build runtime");
        let _guard = rt.enter();

        let dir = std::env::temp_dir().join(format!(
            "lekis-playback-vfs-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&dir).expect("create temp dir");
        let data: Vec<u8> = (0..10_000u32).map(|i| (i % 251) as u8).collect();
        let file_path = dir.join("blob.bin");
        std::fs::write(&file_path, &data).expect("write blob");

        let vfs: Arc<dyn Vfs> =
            Arc::new(LocalVfs::new(&dir).expect("local vfs requires absolute path"));
        let path = VfsPath::parse("blob.bin").expect("valid path");
        let handle = Handle::current();
        let mut src = VfsMediaSource::new(vfs, path, Some(data.len() as u64), handle);

        let mut buf = [0u8; 64];
        let n = src.read(&mut buf).expect("read head");
        assert_eq!(n, 64);
        assert_eq!(&buf[..n], &data[..64]);

        src.seek(SeekFrom::Start(5_000)).expect("seek");
        let n = src.read(&mut buf).expect("read middle");
        assert_eq!(n, 64);
        assert_eq!(&buf[..n], &data[5_000..5_064]);

        src.seek(SeekFrom::End(-16)).expect("seek from end");
        let n = src.read(&mut buf).expect("read tail");
        assert_eq!(n, 16);
        assert_eq!(&buf[..n], &data[data.len() - 16..]);

        // 到尾部之后必须返回 0（EOF），不能无限读。
        let n = src.read(&mut buf).expect("read eof");
        assert_eq!(n, 0);
        // 整个 10 KiB 文件落在一个 256 KiB 对齐块内：所有读 + seek 只触发 1 次 VFS read_range！
        assert_eq!(src.read_ops(), 1);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 大量小尺寸顺序读与回跳 seek 必须命中对齐块缓存，显著减少 VFS 往返次数，
    /// 并且 LRU 淘汰上限有效。
    #[test]
    fn aligned_chunk_cache_coalesces_small_reads_and_respects_lru_bound() {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .expect("build runtime");

        let dir = std::env::temp_dir().join(format!(
            "lekis-playback-vfs-cache-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&dir).expect("create temp dir");
        let total_len = 64 * 1024usize;
        let data: Vec<u8> = (0..total_len).map(|i| ((i * 17) % 251) as u8).collect();
        std::fs::write(dir.join("audio.bin"), &data).expect("write audio");

        let vfs: Arc<dyn Vfs> = Arc::new(LocalVfs::new(&dir).expect("local vfs"));
        let path = VfsPath::parse("audio.bin").expect("path");
        // 用 8 KiB 块 × 最多 4 块测试跨块读取和 LRU 淘汰。
        let mut src = VfsMediaSource::with_cache_config(
            vfs,
            path,
            Some(total_len as u64),
            rt.handle().clone(),
            8 * 1024,
            4,
        );

        let mut read_back = Vec::with_capacity(total_len);
        let mut small = [0u8; 64];
        loop {
            let n = src.read(&mut small).expect("small read");
            if n == 0 {
                break;
            }
            read_back.extend_from_slice(&small[..n]);
        }
        assert_eq!(read_back, data);
        // 64 KiB / 64 B = 1024 次小读，但对齐块缓存将其合并到 8 次 VFS 读取左右。
        assert!(
            src.read_ops() <= 10,
            "1024 small reads should coalesce into ~8 chunk fetches, got {}",
            src.read_ops()
        );
        assert!(src.chunks.len() <= 4, "LRU cache must stay bounded");

        // 回跳到刚刚读过的最后一块，应 0 次新增 VFS 读取直接命中缓存。
        let ops_before = src.read_ops();
        src.seek(SeekFrom::Start((total_len - 512) as u64))
            .expect("seek recent");
        let mut tail = [0u8; 128];
        let n = src.read(&mut tail).expect("read cached tail");
        assert_eq!(&tail[..n], &data[total_len - 512..total_len - 512 + n]);
        assert_eq!(src.read_ops(), ops_before, "recent chunk must hit cache");

        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Bug #30a：底层 VFS 单次 `read_range` 返回长度小于 `chunk_bytes` 时，
    /// 顺序读与跨边界 seek 都不得提前返回 EOF。
    #[test]
    fn short_vfs_range_reads_do_not_trigger_premature_eof() {
        use lekis_types::SourceKind;
        use lekis_vfs::{DirEntry, EntryKind, FileMeta, VfsCapabilities};
        use std::future::Future;
        use std::ops::Range;
        use std::pin::Pin;

        struct CappedVfs {
            data: Vec<u8>,
            max_read: usize,
        }

        impl Vfs for CappedVfs {
            fn kind(&self) -> SourceKind {
                SourceKind::Local
            }

            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: false,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 1,
                }
            }

            fn list_dir<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _dir: &'life1 VfsPath,
            ) -> Pin<Box<dyn Future<Output = Result<Vec<DirEntry>>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(async { Ok(Vec::new()) })
            }

            fn stat<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
            ) -> Pin<Box<dyn Future<Output = Result<FileMeta>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                let size = self.data.len() as u64;
                Box::pin(async move {
                    Ok(FileMeta {
                        kind: EntryKind::File,
                        size,
                        mtime_ms: 0,
                    })
                })
            }

            fn read_range<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
                range: Range<u64>,
            ) -> Pin<Box<dyn Future<Output = Result<Bytes>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                let start = (range.start as usize).min(self.data.len());
                let requested_end = (range.end as usize).min(self.data.len());
                let end = requested_end.min(start.saturating_add(self.max_read));
                let slice = Bytes::copy_from_slice(&self.data[start..end]);
                Box::pin(async move { Ok(slice) })
            }

            fn write_atomic<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
                _data: Bytes,
            ) -> Pin<Box<dyn Future<Output = Result<()>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(async { Err(LekisError::unsupported("read-only")) })
            }

            fn create_dir_all<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
            ) -> Pin<Box<dyn Future<Output = Result<()>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(async { Err(LekisError::unsupported("read-only")) })
            }
        }

        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .expect("build runtime");
        let total = 40 * 1024usize;
        let data: Vec<u8> = (0..total).map(|i| ((i * 31) % 251) as u8).collect();
        let vfs: Arc<dyn Vfs> = Arc::new(CappedVfs {
            data: data.clone(),
            max_read: 4 * 1024,
        });
        let path = VfsPath::parse("capped.bin").unwrap();

        // chunk_bytes = 16 KiB，但底层 VFS 每次最多只返回 4 KiB。
        let mut src = VfsMediaSource::with_cache_config(
            vfs.clone(),
            path.clone(),
            Some(total as u64),
            rt.handle().clone(),
            16 * 1024,
            4,
        );
        let mut got = Vec::with_capacity(total);
        let mut buf = [0u8; 2048];
        loop {
            let n = src.read(&mut buf).expect("read capped vfs");
            if n == 0 {
                break;
            }
            got.extend_from_slice(&buf[..n]);
        }
        assert_eq!(got, data);

        // 冷缓存直接 seek 到 10 KiB（对齐起点 0，单次返回仅 0..4 KiB）。
        let mut cold = VfsMediaSource::with_cache_config(
            vfs,
            path,
            Some(total as u64),
            rt.handle().clone(),
            16 * 1024,
            4,
        );
        cold.seek(SeekFrom::Start(10_000)).expect("seek");
        let mut slice = [0u8; 1024];
        cold.read_exact(&mut slice).expect("read after seek");
        assert_eq!(&slice[..], &data[10_000..11_024]);
    }

    #[test]
    fn stalled_vfs_read_times_out_and_supports_cooperative_cancel() {
        use lekis_types::SourceKind;
        use lekis_vfs::{DirEntry, FileMeta, VfsCapabilities};
        use std::future::Future;
        use std::ops::Range;
        use std::pin::Pin;
        use std::time::Instant;

        struct HangingVfs;

        impl Vfs for HangingVfs {
            fn kind(&self) -> SourceKind {
                SourceKind::Local
            }

            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: false,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 1,
                }
            }

            fn list_dir<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
            ) -> Pin<Box<dyn Future<Output = Result<Vec<DirEntry>>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(async { Ok(Vec::new()) })
            }

            fn stat<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
            ) -> Pin<Box<dyn Future<Output = Result<FileMeta>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(std::future::pending())
            }

            fn read_range<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
                _range: Range<u64>,
            ) -> Pin<Box<dyn Future<Output = Result<Bytes>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(std::future::pending())
            }

            fn write_atomic<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
                _data: Bytes,
            ) -> Pin<Box<dyn Future<Output = Result<()>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(async { Err(LekisError::unsupported("read-only")) })
            }

            fn create_dir_all<'life0, 'life1, 'async_trait>(
                &'life0 self,
                _path: &'life1 VfsPath,
            ) -> Pin<Box<dyn Future<Output = Result<()>> + Send + 'async_trait>>
            where
                'life0: 'async_trait,
                'life1: 'async_trait,
                Self: 'async_trait,
            {
                Box::pin(async { Err(LekisError::unsupported("read-only")) })
            }
        }

        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .expect("build runtime");
        let vfs: Arc<dyn Vfs> = Arc::new(HangingVfs);
        let path = VfsPath::parse("stalled.flac").unwrap();

        // 1) Timeout returns ErrorKind::TimedOut instead of hanging forever.
        let mut src =
            VfsMediaSource::new(vfs.clone(), path.clone(), Some(1024), rt.handle().clone())
                .with_io_timeout(Duration::from_millis(80));
        let start = Instant::now();
        let mut buf = [0u8; 64];
        let err = src.read(&mut buf).expect_err("stalled VFS must time out");
        assert_eq!(err.kind(), ErrorKind::TimedOut);
        assert!(
            start.elapsed() < Duration::from_secs(2),
            "timeout took too long: {:?}",
            start.elapsed()
        );

        // 2) Cooperative cancel aborts immediately with ErrorKind::Interrupted.
        let cancel = Arc::new(AtomicBool::new(false));
        let cancel_trigger = cancel.clone();
        let trigger_thread = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(40));
            cancel_trigger.store(true, Ordering::Release);
        });
        let mut src2 = VfsMediaSource::new(vfs, path, Some(1024), rt.handle().clone())
            .with_io_timeout(Duration::from_secs(10))
            .with_cancel(cancel);
        let start2 = Instant::now();
        let err2 = src2
            .read(&mut buf)
            .expect_err("cancelled VFS must abort promptly");
        let _ = trigger_thread.join();
        assert_eq!(err2.kind(), ErrorKind::Interrupted);
        assert!(
            start2.elapsed() < Duration::from_secs(2),
            "cancel took too long: {:?}",
            start2.elapsed()
        );
    }
}
