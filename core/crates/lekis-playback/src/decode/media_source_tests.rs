#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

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
    let mut src = VfsMediaSource::new(vfs.clone(), path.clone(), Some(1024), rt.handle().clone())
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

/// Issue #40 regression: transient VFS errors, unexpected empty chunks before known EOF,
/// and failed background prefetches must transparently retry/fall back instead of surfacing
/// premature errors or fake EOF to APE/CUE decoders.
#[test]
fn transient_vfs_errors_empty_reads_and_failed_prefetch_recover_transparently() {
    use lekis_types::SourceKind;
    use lekis_vfs::{DirEntry, EntryKind, FileMeta, VfsCapabilities};
    use std::future::Future;
    use std::ops::Range;
    use std::pin::Pin;
    use std::sync::atomic::AtomicUsize;

    struct FlakyVfs {
        data: Vec<u8>,
        /// Fail the first read of chunk 1 (`8 KiB`) with `Network`, then return an
        /// unexpected empty chunk once, then succeed.
        chunk1_calls: AtomicUsize,
        /// Fail the first read of chunk 2 (`16 KiB`, triggered via background prefetch)
        /// with `Network`, then succeed on foreground fallback.
        chunk2_calls: AtomicUsize,
        /// Count calls for a missing path to prove definite `NotFound` never retries.
        missing_calls: AtomicUsize,
    }

    impl Vfs for FlakyVfs {
        fn kind(&self) -> SourceKind {
            SourceKind::WebDav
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
            path: &'life1 VfsPath,
            range: Range<u64>,
        ) -> Pin<Box<dyn Future<Output = Result<Bytes>> + Send + 'async_trait>>
        where
            'life0: 'async_trait,
            'life1: 'async_trait,
            Self: 'async_trait,
        {
            if path.as_str() == "missing.ape" {
                self.missing_calls.fetch_add(1, Ordering::SeqCst);
                return Box::pin(async { Err(LekisError::not_found("missing")) });
            }
            if range.start == 8 * 1024 {
                let n = self.chunk1_calls.fetch_add(1, Ordering::SeqCst);
                if n == 0 {
                    return Box::pin(async {
                        Err(LekisError::new(
                            ErrorCode::Network,
                            "simulated keep-alive reset",
                        ))
                    });
                }
                if n == 1 {
                    return Box::pin(async { Ok(Bytes::new()) });
                }
            }
            if range.start == 16 * 1024 {
                let n = self.chunk2_calls.fetch_add(1, Ordering::SeqCst);
                if n == 0 {
                    return Box::pin(async {
                        Err(LekisError::new(
                            ErrorCode::Network,
                            "simulated prefetch failure",
                        ))
                    });
                }
            }
            let start = (range.start as usize).min(self.data.len());
            let end = (range.end as usize).min(self.data.len());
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
    let total = 32 * 1024usize;
    let data: Vec<u8> = (0..total).map(|i| ((i * 29 + 7) % 251) as u8).collect();
    let flaky = Arc::new(FlakyVfs {
        data: data.clone(),
        chunk1_calls: AtomicUsize::new(0),
        chunk2_calls: AtomicUsize::new(0),
        missing_calls: AtomicUsize::new(0),
    });
    let vfs: Arc<dyn Vfs> = flaky.clone();

    let mut src = VfsMediaSource::with_cache_config(
        vfs.clone(),
        VfsPath::parse("album.ape").unwrap(),
        Some(total as u64),
        rt.handle().clone(),
        8 * 1024,
        4,
    )
    .with_retry_backoff(Duration::from_millis(2));

    let mut got = Vec::with_capacity(total);
    let mut buf = [0u8; 2048];
    loop {
        let n = src.read(&mut buf).expect("flaky VFS must recover cleanly");
        if n == 0 {
            break;
        }
        got.extend_from_slice(&buf[..n]);
    }
    assert_eq!(got, data);
    assert!(flaky.chunk1_calls.load(Ordering::SeqCst) >= 3);
    assert!(flaky.chunk2_calls.load(Ordering::SeqCst) >= 2);

    // Definite NotFound fails immediately without retry.
    let mut missing = VfsMediaSource::with_cache_config(
        vfs,
        VfsPath::parse("missing.ape").unwrap(),
        Some(1024),
        rt.handle().clone(),
        8 * 1024,
        2,
    )
    .with_retry_backoff(Duration::from_millis(2));
    let err = missing.read(&mut buf).expect_err("NotFound must fail");
    assert_eq!(err.kind(), ErrorKind::NotFound);
    assert_eq!(flaky.missing_calls.load(Ordering::SeqCst), 1);
}
