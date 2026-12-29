//! 零额外 VFS IO 的物理文件内容签名（`file.content_sig`）计算与可取消标签读取辅助。

use crate::tags::{self, TagReader};
use crate::{run_cancellable_io, FoundFile, SCAN_IO_TIMEOUT};
use lekis_library::ScannedTags;
use lekis_types::Result;
use lekis_vfs::partial::{self, PartialFile};
use lekis_vfs::Vfs;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;

/// 物理内容签名采样窗口（64 KiB 头 + 64 KiB 尾，远小于 `DEFAULT_HEAD` / `DEFAULT_TAIL`，
/// 确保即使因大封面触发补读扩大窗口，算出的签名仍 100% 稳定一致）。
const CONTENT_SIG_SAMPLE_LEN: usize = 64 * 1024;

/// 基于已经读入内存的 [`PartialFile`] 计算确定性 128 位内容签名（32 位小写十六进制），零额外 VFS IO。
///
/// 签名由 `(file_size, first_64KiB, last_64KiB)` 组成，对全文件读取（`tail` 为空）与
/// 头尾分段读取产生完全相同的字节序列，因此对 `wanted_window` 补读次数不敏感。
pub fn compute_content_sig(data: &PartialFile) -> String {
    const FNV1A_128_OFFSET: u128 = 0x6c62_272e_07bb_0142_62b8_2175_6295_c58d;
    const FNV1A_128_PRIME: u128 = 0x0000_0000_0100_0000_0000_0000_0000_013b;

    fn feed(hash: &mut u128, bytes: &[u8]) {
        for &b in bytes {
            *hash ^= u128::from(b);
            *hash = hash.wrapping_mul(FNV1A_128_PRIME);
        }
    }

    let head_slice = &data.head[..data.head.len().min(CONTENT_SIG_SAMPLE_LEN)];
    let tail_slice = if data.tail.len() >= CONTENT_SIG_SAMPLE_LEN {
        &data.tail[data.tail.len() - CONTENT_SIG_SAMPLE_LEN..]
    } else if data.is_complete() {
        let start = data.head.len().saturating_sub(CONTENT_SIG_SAMPLE_LEN);
        &data.head[start..]
    } else {
        data.tail.as_ref()
    };

    let mut hash = FNV1A_128_OFFSET;
    feed(&mut hash, b"lekis-file-sig-v1\0");
    feed(&mut hash, &data.size.to_le_bytes());
    feed(&mut hash, &(head_slice.len() as u64).to_le_bytes());
    feed(&mut hash, head_slice);
    feed(&mut hash, &(tail_slice.len() as u64).to_le_bytes());
    feed(&mut hash, tail_slice);
    format!("{hash:032x}")
}

/// 读取头尾数据并在同一次 `spawn_blocking` 中完成标签解析与 `content_sig` 计算（零额外 VFS IO）。
pub(crate) async fn read_tags_with_sig_cancellable(
    tag_reader: &Arc<dyn TagReader>,
    vfs: &dyn Vfs,
    found: &FoundFile,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
) -> (Result<ScannedTags>, Option<String>) {
    let mut head = partial::DEFAULT_HEAD;
    let mut tail = partial::DEFAULT_TAIL;
    let mut last_sig: Option<String> = None;
    for attempt in 0..3 {
        let data = match run_cancellable_io(
            partial::read_head_tail(vfs, &found.path, found.size, head, tail),
            cancel,
            cancel_notify,
            SCAN_IO_TIMEOUT,
        )
        .await
        {
            Ok(data) => data,
            Err(e) => return (Err(e), last_sig),
        };
        let reader = Arc::clone(tag_reader);
        let path = found.path.clone();
        let joined = tokio::task::spawn_blocking(move || {
            let sig = compute_content_sig(&data);
            let result = reader.read(&path, &data);
            (result, sig, data)
        })
        .await;
        let (result, sig, data) = match joined {
            Ok(triple) => triple,
            Err(e) => {
                return (
                    Err(lekis_types::LekisError::internal(format!("tag task: {e}"))),
                    last_sig,
                )
            }
        };
        last_sig = Some(sig);
        match result {
            Ok(mut tags) => {
                tags.content_sig = last_sig.clone();
                return (Ok(tags), last_sig);
            }
            Err(e) => match tags::wanted_window(&data) {
                Some(wanted) if attempt < 2 => {
                    tracing::debug!(
                        target: "scanner",
                        path = %found.path,
                        head = wanted.head,
                        tail = wanted.tail,
                        "metadata larger than the read window, reading more"
                    );
                    head = wanted.head;
                    tail = wanted.tail;
                }
                _ => return (Err(e), last_sig),
            },
        }
    }
    (
        Err(lekis_types::LekisError::internal("unreachable tag retry")),
        last_sig,
    )
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::test_support::{FailingTagReader, FakeVfs};
    use crate::Scanner;
    use bytes::Bytes;
    use lekis_library::Library;
    use lekis_types::{CoreEvent, SourceConfig, SourceId, SourceKind};
    use std::collections::BTreeMap;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU64, Ordering};

    static COUNTER: AtomicU64 = AtomicU64::new(0);

    struct TempLib {
        dir: PathBuf,
        library: Library,
    }

    impl TempLib {
        fn new(name: &str) -> Self {
            let n = COUNTER.fetch_add(1, Ordering::Relaxed);
            let dir = std::env::temp_dir().join(format!(
                "lekis-scanner-sig-{name}-{}-{n}",
                std::process::id()
            ));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir).unwrap();
            let library = Library::open(&dir.join("library.db")).unwrap();
            Self { dir, library }
        }

        async fn add_source(&self) -> SourceId {
            self.library
                .add_source(SourceConfig {
                    id: None,
                    kind: SourceKind::Local,
                    name: "Music".into(),
                    addresses: vec!["/music".into()],
                    root_path: String::new(),
                    credential_ref: None,
                    options: BTreeMap::new(),
                    enabled: true,
                })
                .await
                .unwrap()
        }
    }

    impl Drop for TempLib {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.dir);
        }
    }

    fn noop_progress() -> crate::ProgressFn {
        Arc::new(|_: CoreEvent| {})
    }

    #[test]
    fn content_sig_is_deterministic_and_window_size_invariant() {
        let raw: Vec<u8> = (0..500_000usize)
            .map(|i| ((i * 31 + 7) % 251) as u8)
            .collect();
        let complete = PartialFile {
            size: raw.len() as u64,
            head: Bytes::from(raw.clone()),
            tail: Bytes::new(),
        };
        let split_small = PartialFile {
            size: raw.len() as u64,
            head: Bytes::copy_from_slice(&raw[..256 * 1024]),
            tail: Bytes::copy_from_slice(&raw[raw.len() - 128 * 1024..]),
        };
        let split_larger = PartialFile {
            size: raw.len() as u64,
            head: Bytes::copy_from_slice(&raw[..300 * 1024]),
            tail: Bytes::copy_from_slice(&raw[raw.len() - 150 * 1024..]),
        };
        let sig_complete = compute_content_sig(&complete);
        let sig_small = compute_content_sig(&split_small);
        let sig_larger = compute_content_sig(&split_larger);
        assert_eq!(sig_complete.len(), 32);
        assert_eq!(sig_complete, sig_small);
        assert_eq!(sig_complete, sig_larger);

        let mut modified = raw;
        modified[1024] ^= 0x55;
        let diff = PartialFile {
            size: modified.len() as u64,
            head: Bytes::from(modified),
            tail: Bytes::new(),
        };
        assert_ne!(sig_complete, compute_content_sig(&diff));
    }

    /// 扫描器零额外 IO 计算 `content_sig`：无标签兜底文件在磁盘移动并重命名后，
    /// 重扫自动迁移 `loved` 状态与歌单条目。
    #[tokio::test]
    async fn scanner_content_sig_preserves_user_data_on_fallback_rename() {
        let tmp = TempLib::new("rename");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(FailingTagReader));

        let vfs = FakeVfs::local_like();
        vfs.add_file("inbox/01.flac", 26, 100);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();

        let scannable = tmp.library.scannable_files(source_id).await.unwrap();
        assert_eq!(scannable.len(), 1);
        assert!(
            scannable[0].content_sig().is_some_and(|s| s.len() == 32),
            "fallback file must still carry a 32-hex content_sig"
        );

        let initial_rows = tmp
            .library
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        assert_eq!(initial_rows.len(), 1);
        let old_uid = tmp.library.get_track(initial_rows[0].id).await.unwrap().uid;
        tmp.library.set_loved(old_uid.clone(), true).await.unwrap();
        let pl = tmp.library.create_playlist("Pinned", None).await.unwrap();
        tmp.library
            .add_to_playlist(pl, old_uid.clone(), None, None)
            .await
            .unwrap();

        vfs.remove_file("inbox/01.flac");
        vfs.add_file("favorites/Renamed Song.flac", 26, 100);
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        scanner
            .scan(source_id, Arc::new(vfs), noop_progress())
            .await
            .unwrap();

        let after_rows = tmp
            .library
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        assert_eq!(after_rows.len(), 1);
        assert_eq!(after_rows[0].title, "Renamed Song");
        let new_uid = tmp.library.get_track(after_rows[0].id).await.unwrap().uid;
        assert_ne!(new_uid, old_uid);
        assert!(tmp.library.user_state(new_uid.clone()).await.unwrap().loved);
        let items = tmp.library.playlist_items(pl, 0, 10).await.unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].item.track_uid, new_uid.0);
    }
}
