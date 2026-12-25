//! 部分读取：扫描网络共享时只读文件的头部和尾部（NFR-03）。
//!
//! - 头部：ID3v2、FLAC metadata block、MP4 `moov`（大多数情况下在前面）、Vorbis comment。
//! - 尾部：ID3v1（128 字节）、APEv2、Lyrics3。
//!
//! 大多数文件 1~2 次请求就能拿到全部标签。如果标签解析器需要的数据超出了已读取的范围
//! （比如 MP4 的 `moov` 在文件末尾、或者内嵌了超大封面），扫描器再按需补读。

use crate::{Vfs, VfsPath};
use bytes::Bytes;
use lekis_types::Result;

/// 默认读取的头部大小。内嵌大封面的文件会超过它，此时由扫描器按需补读。
pub const DEFAULT_HEAD: u64 = 256 * 1024;
/// 默认读取的尾部大小。
pub const DEFAULT_TAIL: u64 = 128 * 1024;

/// 文件的头尾两段数据。
#[derive(Debug, Clone)]
pub struct PartialFile {
    /// 文件总大小。
    pub size: u64,
    /// 头部数据（从偏移 0 开始）。
    pub head: Bytes,
    /// 尾部数据（到文件末尾结束）。如果文件很小，头部已经覆盖全文件，这里为空。
    pub tail: Bytes,
}

impl PartialFile {
    /// 是否已经拿到了完整文件。
    pub fn is_complete(&self) -> bool {
        self.head.len() as u64 >= self.size
    }

    /// 尾部数据在文件中的起始偏移。
    pub fn tail_offset(&self) -> u64 {
        self.size - self.tail.len() as u64
    }
}

/// 读取文件的头部和尾部。小文件只发一次请求。
pub async fn read_head_tail(
    vfs: &dyn Vfs,
    path: &VfsPath,
    size: u64,
    head_len: u64,
    tail_len: u64,
) -> Result<PartialFile> {
    if size <= head_len + tail_len {
        let all = vfs.read_range(path, 0..size).await?;
        return Ok(PartialFile {
            size,
            head: all,
            tail: Bytes::new(),
        });
    }
    // 两个请求可以并发，对高延迟的 WebDAV 尤其有用。
    let (head, tail) = tokio::try_join!(
        vfs.read_range(path, 0..head_len),
        vfs.read_range(path, size - tail_len..size),
    )?;
    Ok(PartialFile { size, head, tail })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{DirEntry, EntryKind, FileMeta, LocalVfs, VfsCapabilities};
    use async_trait::async_trait;
    use lekis_types::{ErrorCode, LekisError, SourceKind};
    use std::ops::Range;
    use std::sync::Mutex;

    struct MockVfs {
        data: Vec<u8>,
        ranges: Mutex<Vec<Range<u64>>>,
        fail_if_start: Option<u64>,
        max_chunk: Option<usize>,
    }

    impl MockVfs {
        fn new(data: Vec<u8>) -> Self {
            Self {
                data,
                ranges: Mutex::new(Vec::new()),
                fail_if_start: None,
                max_chunk: None,
            }
        }

        fn recorded_ranges(&self) -> Vec<Range<u64>> {
            self.ranges.lock().unwrap().clone()
        }
    }

    #[async_trait]
    impl Vfs for MockVfs {
        fn kind(&self) -> SourceKind {
            SourceKind::WebDav
        }

        fn capabilities(&self) -> VfsCapabilities {
            VfsCapabilities {
                writable: false,
                watch: false,
                reliable_dir_mtime: false,
                suggested_concurrency: 2,
            }
        }

        async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
            Ok(Vec::new())
        }

        async fn stat(&self, _path: &VfsPath) -> Result<FileMeta> {
            Ok(FileMeta {
                kind: EntryKind::File,
                size: self.data.len() as u64,
                mtime_ms: 0,
            })
        }

        async fn read_range(&self, _path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
            self.ranges.lock().unwrap().push(range.clone());
            if self.fail_if_start == Some(range.start) {
                return Err(LekisError::new(
                    ErrorCode::Network,
                    format!("injected read error at offset {}", range.start),
                ));
            }
            let len = self.data.len() as u64;
            let start = range.start.min(len) as usize;
            let mut end = range.end.min(len) as usize;
            if let Some(cap) = self.max_chunk {
                end = end.min(start.saturating_add(cap));
            }
            Ok(Bytes::copy_from_slice(&self.data[start..end]))
        }

        async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
            Err(LekisError::unsupported("read-only mock"))
        }

        async fn create_dir_all(&self, _path: &VfsPath) -> Result<()> {
            Err(LekisError::unsupported("read-only mock"))
        }
    }

    fn pattern_bytes(len: usize) -> Vec<u8> {
        (0..len).map(|i| ((i * 31 + 7) % 251) as u8).collect()
    }

    #[tokio::test]
    async fn short_file_issues_single_full_read_and_is_complete() {
        let data = pattern_bytes(100);
        let vfs = MockVfs::new(data.clone());
        let path = VfsPath::parse("album/track.flac").unwrap();

        let partial = read_head_tail(&vfs, &path, 100, 64, 64).await.unwrap();
        assert_eq!(vfs.recorded_ranges(), vec![0..100]);
        assert!(partial.is_complete());
        assert_eq!(partial.size, 100);
        assert_eq!(partial.head.as_ref(), data.as_slice());
        assert!(partial.tail.is_empty());
        assert_eq!(partial.tail_offset(), 100);
    }

    #[tokio::test]
    async fn exact_boundary_head_plus_tail_takes_single_request_path() {
        let data = pattern_bytes(128);
        let vfs = MockVfs::new(data.clone());
        let path = VfsPath::parse("exact.mp3").unwrap();

        let partial = read_head_tail(&vfs, &path, 128, 80, 48).await.unwrap();
        assert_eq!(vfs.recorded_ranges(), vec![0..128]);
        assert!(partial.is_complete());
        assert_eq!(partial.head.as_ref(), data.as_slice());
        assert!(partial.tail.is_empty());
        assert_eq!(partial.tail_offset(), 128);
    }

    #[tokio::test]
    async fn one_byte_over_boundary_performs_sparse_head_and_tail_reads() {
        let data = pattern_bytes(129);
        let vfs = MockVfs::new(data.clone());
        let path = VfsPath::parse("sparse.flac").unwrap();

        let partial = read_head_tail(&vfs, &path, 129, 80, 48).await.unwrap();
        let mut ranges = vfs.recorded_ranges();
        ranges.sort_by_key(|r| r.start);
        assert_eq!(ranges, vec![0..80, 81..129]);
        assert!(!partial.is_complete());
        assert_eq!(partial.head.as_ref(), &data[..80]);
        assert_eq!(partial.tail.as_ref(), &data[81..]);
        assert_eq!(partial.tail_offset(), 81);
    }

    #[tokio::test]
    async fn empty_file_and_zero_head_or_tail_edge_cases() {
        let path = VfsPath::parse("edge.bin").unwrap();

        // Zero-byte file.
        let empty_vfs = MockVfs::new(Vec::new());
        let empty = read_head_tail(&empty_vfs, &path, 0, DEFAULT_HEAD, DEFAULT_TAIL)
            .await
            .unwrap();
        assert!(empty.is_complete());
        assert!(empty.head.is_empty());
        assert!(empty.tail.is_empty());
        assert_eq!(empty.tail_offset(), 0);
        assert_eq!(empty_vfs.recorded_ranges(), vec![0..0]);

        // Zero head_len on a non-empty file -> only tail populated.
        let data = pattern_bytes(500);
        let vfs_no_head = MockVfs::new(data.clone());
        let tail_only = read_head_tail(&vfs_no_head, &path, 500, 0, 128)
            .await
            .unwrap();
        assert!(!tail_only.is_complete());
        assert!(tail_only.head.is_empty());
        assert_eq!(tail_only.tail.as_ref(), &data[372..]);
        assert_eq!(tail_only.tail_offset(), 372);

        // Zero tail_len on a non-empty file -> only head populated.
        let vfs_no_tail = MockVfs::new(data.clone());
        let head_only = read_head_tail(&vfs_no_tail, &path, 500, 200, 0)
            .await
            .unwrap();
        assert!(!head_only.is_complete());
        assert_eq!(head_only.head.as_ref(), &data[..200]);
        assert!(head_only.tail.is_empty());
        assert_eq!(head_only.tail_offset(), 500);
    }

    #[tokio::test]
    async fn truncated_backend_reads_update_is_complete_and_tail_offset() {
        let data = pattern_bytes(200);
        let mut vfs = MockVfs::new(data.clone());
        vfs.max_chunk = Some(50);
        let path = VfsPath::parse("short-read.mp3").unwrap();

        // Single-read path returns only 50 of 100 bytes -> not complete.
        let short_single = read_head_tail(&vfs, &path, 100, 80, 40).await.unwrap();
        assert!(!short_single.is_complete());
        assert_eq!(short_single.head.len(), 50);
        assert_eq!(short_single.tail_offset(), 100);

        // Sparse path returns 50 of 80 requested tail bytes -> tail_offset reflects actual tail len.
        let short_sparse = read_head_tail(&vfs, &path, 200, 60, 80).await.unwrap();
        assert!(!short_sparse.is_complete());
        assert_eq!(short_sparse.head.len(), 50);
        assert_eq!(short_sparse.tail.len(), 50);
        assert_eq!(short_sparse.tail_offset(), 150);
    }

    #[tokio::test]
    async fn propagates_head_and_tail_read_errors() {
        let data = pattern_bytes(1_000);
        let path = VfsPath::parse("err.flac").unwrap();

        let mut fail_head = MockVfs::new(data.clone());
        fail_head.fail_if_start = Some(0);
        let err_h = read_head_tail(&fail_head, &path, 1_000, 200, 100)
            .await
            .unwrap_err();
        assert_eq!(err_h.code, ErrorCode::Network);

        let mut fail_tail = MockVfs::new(data);
        fail_tail.fail_if_start = Some(900);
        let err_t = read_head_tail(&fail_tail, &path, 1_000, 200, 100)
            .await
            .unwrap_err();
        assert_eq!(err_t.code, ErrorCode::Network);
    }

    #[tokio::test]
    async fn local_vfs_sparse_head_tail_reads_real_file_with_default_windows() {
        let root = std::env::temp_dir().join(format!(
            "lekis-partial-test-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();

        let total_size = (DEFAULT_HEAD + DEFAULT_TAIL + 65_536) as usize;
        let mut payload = vec![0x5Au8; total_size];
        payload[..4].copy_from_slice(b"fLaC");
        let tail_start = total_size - 128;
        payload[tail_start..tail_start + 3].copy_from_slice(b"TAG");
        std::fs::write(root.join("big.flac"), &payload).unwrap();

        let vfs = LocalVfs::new(&root).unwrap();
        let path = VfsPath::parse("big.flac").unwrap();
        let partial = read_head_tail(&vfs, &path, total_size as u64, DEFAULT_HEAD, DEFAULT_TAIL)
            .await
            .unwrap();

        assert!(!partial.is_complete());
        assert_eq!(partial.head.len() as u64, DEFAULT_HEAD);
        assert_eq!(partial.tail.len() as u64, DEFAULT_TAIL);
        assert_eq!(partial.tail_offset(), total_size as u64 - DEFAULT_TAIL);
        assert_eq!(&partial.head[..4], b"fLaC");
        assert_eq!(
            &partial.tail[partial.tail.len() - 128..partial.tail.len() - 125],
            b"TAG"
        );

        let _ = std::fs::remove_dir_all(&root);
    }
}
