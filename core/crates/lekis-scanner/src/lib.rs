//! 扫描流水线（LIB-01~13）。
//!
//! ```text
//! walk（遍历目录，收集音频文件）
//!   → read_head_tail（每个文件只读头尾）
//!   → TagReader（解析标签；失败时用文件名兜底）
//!   → Library::upsert_scanned（每 BATCH_SIZE 条一个事务）
//!   → remove_unseen_files（清理已经删除的文件）
//!   → shared_index（写 NAS 共享索引，可选）
//! ```
//!
//! - **LIB-03**：遍历按 `VfsCapabilities::suggested_concurrency` 并发列目录（见 `walk`）。
//! - **LIB-04**：增量扫描 [`Scanner::scan_incremental`]——目录 mtime 没变就跳过整个子树；
//!   文件 `size` + `mtime` 没变就跳过读标签，只 touch 一下 `last_seen_at`。
//! - **LIB-05**：NAS 共享索引读写（见 [`shared_index`]），由 [`Scanner::write_shared_index`] 落盘；
//!   扫描前可用 [`shared_index::load_previous_scan`] 得出一份 [`PreviousScan`]。

pub mod cue;
pub mod shared_index;
pub mod tags;
#[cfg(test)]
mod test_support;
mod walk;

use futures_util::StreamExt;
use lekis_library::{CueTrackSlice, Library, ScannedFile, ScannedTags};
use lekis_types::{now_ms, CoreEvent, ErrorCode, LekisError, Result, ScanPhase, SourceId};
use lekis_vfs::{partial, Vfs, VfsPath};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tags::TagReader;

pub use walk::{
    walk_audio_files, walk_source, walk_source_with_options, walk_source_with_options_cancellable,
    FoundFile, ScanScope, SidecarEntry, WalkOutcome,
};

/// 单次扫描期 VFS IO 请求（列目录、stat、头尾读取、共享索引写入）的保护性超时，
/// 防止 WebDAV / NAS 单次挂起把整个扫描任务永久卡死。
pub const SCAN_IO_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(30);

/// 执行一个可立即取消且带超时上限的异步 IO 操作。
///
/// 先同步注册 `Notify` 等待者再二次检查 `AtomicBool`，避免 `cancel()` 在检查与等待之间丢失唤醒。
pub async fn run_cancellable_io<F, T>(
    fut: F,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
    timeout: std::time::Duration,
) -> Result<T>
where
    F: std::future::Future<Output = Result<T>>,
{
    if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }
    let Some(notify) = cancel_notify else {
        let val = tokio::time::timeout(timeout, fut)
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, "scan I/O timed out"))??;
        if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
            return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
        }
        return Ok(val);
    };
    let notified = notify.notified();
    tokio::pin!(notified);
    notified.as_mut().enable();
    if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
    }
    tokio::select! {
        biased;
        _ = notified => Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled")),
        res = tokio::time::timeout(timeout, fut) => {
            let val = res
                .map_err(|_| LekisError::new(ErrorCode::Network, "scan I/O timed out"))??;
            if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
                return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
            }
            Ok(val)
        }
    }
}

/// 每个事务写入的文件数。
pub const BATCH_SIZE: usize = 500;

/// 扫描进度回调。会在扫描任务的线程上调用，实现方不能阻塞。
pub type ProgressFn = Arc<dyn Fn(CoreEvent) + Send + Sync>;

/// 扫描结果统计。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct ScanReport {
    /// 新增。
    pub added: u64,
    /// 更新。
    pub updated: u64,
    /// 删除。
    pub removed: u64,
    /// 标签解析失败、用文件名兜底的文件数。
    pub fallback: u64,
}

/// 单次扫描的精细选项。
#[derive(Debug, Clone, Default)]
pub struct ScanOptions {
    /// 扫描范围（全量或用户选定的子目录与单个音频文件）。
    pub scope: ScanScope,
    /// 仅追加导入：不清理未在本次扫描中见到的已有文件（远端浏览器勾选单曲/目录追加导入用）。
    pub additive: bool,
    /// 快速入库模式：跳过音频文件头尾 Range 读取，直接按文件名与目录结构生成初始元数据（播放时按需补读标签）。
    pub fast_mode: bool,
    /// 取消标记：置 `true` 后在安全点中止扫描，已解析批次保留且不触发误删。
    pub cancel: Option<Arc<AtomicBool>>,
    /// 取消唤醒通知：配合 `cancel` 立即打断在途 VFS 网络请求。
    pub cancel_notify: Option<Arc<tokio::sync::Notify>>,
    /// 延迟发送 `CoreEvent::ScanFinished`：为 `true` 时由上层（如 `lekis-core`）在扫后封面与侧车回填
    /// 全部完成后再发送终态事件，避免终态事件早于 `ScanPhase::Artwork` 进度事件发出。
    pub defer_finished_event: bool,
}

/// 带目录侧车缓存的完整扫描返回。
#[derive(Debug, Default)]
pub struct ScanResult {
    /// 增删改统计。
    pub report: ScanReport,
    /// 遍历阶段顺带缓存的各目录非音频侧车文件（供扫后封面/歌词/元数据回填复用，避免二次 `list_dir`）。
    pub dir_files: HashMap<String, Vec<SidecarEntry>>,
    /// 遍历阶段记录的目录 mtime（供共享索引复用，避免重复 `stat`）。
    pub dirs: HashMap<String, i64>,
    /// 本次未能完整列出的子目录（供扫后侧车回填跳过重复请求）。
    pub incomplete: Vec<VfsPath>,
}

/// 上一次扫描的摘要（来自本地库或 NAS 共享索引）。
///
/// 键是 [`lekis_vfs::VfsPath::as_str`]（不带开头的 `/`，和 `file.path` 存的一致）。
#[derive(Debug, Clone, Default)]
pub struct PreviousScan {
    /// 路径 → (size, mtime_ms)。
    pub files: HashMap<String, (u64, i64)>,
    /// 目录 → 目录 mtime（只对 `reliable_dir_mtime` 的 Vfs 有效）。
    pub dirs: HashMap<String, i64>,
    /// 路径 → 共享索引里缓存好的解析标签（其它设备首次扫库时直接入库，不再重读音频头尾）。
    pub tags: HashMap<String, ScannedTags>,
}

impl PreviousScan {
    /// 空摘要。
    pub fn new() -> Self {
        Self::default()
    }

    /// 记录一个文件。
    pub fn insert_file(&mut self, path: impl Into<String>, size: u64, mtime_ms: i64) {
        self.files.insert(path.into(), (size, mtime_ms));
    }

    /// 记录一个文件及其解析好的标签。
    pub fn insert_file_with_tags(
        &mut self,
        path: impl Into<String>,
        size: u64,
        mtime_ms: i64,
        tags: ScannedTags,
    ) {
        let path = path.into();
        self.files.insert(path.clone(), (size, mtime_ms));
        self.tags.insert(path, tags);
    }

    /// 记录一个目录的 mtime。
    pub fn insert_dir(&mut self, path: impl Into<String>, mtime_ms: i64) {
        self.dirs.insert(path.into(), mtime_ms);
    }

    /// 记录了多少个文件。
    pub fn len(&self) -> usize {
        self.files.len()
    }

    /// 是不是没有任何文件记录。
    pub fn is_empty(&self) -> bool {
        self.files.is_empty()
    }
}

/// 扫描器。
pub struct Scanner {
    library: Library,
    tag_reader: Arc<dyn TagReader>,
    device_id: String,
}

impl Scanner {
    /// 创建扫描器。
    pub fn new(library: Library, tag_reader: Arc<dyn TagReader>) -> Self {
        Self {
            library,
            tag_reader,
            device_id: "unknown".into(),
        }
    }

    /// 设置写共享索引时记录的本机设备 ID（`ShardHeader::written_by`）。
    pub fn with_device_id(mut self, device_id: impl Into<String>) -> Self {
        self.device_id = device_id.into();
        self
    }

    /// 资料库句柄。
    pub fn library(&self) -> &Library {
        &self.library
    }

    /// 完整扫描一个音源（等价于 `previous = None` 的增量扫描）。
    pub async fn scan(
        &self,
        source_id: SourceId,
        vfs: Arc<dyn Vfs>,
        progress: ProgressFn,
    ) -> Result<ScanReport> {
        self.scan_incremental(source_id, vfs, progress, None).await
    }

    /// 增量扫描一个音源（LIB-04）。
    ///
    /// `previous` 给出上一次扫描的摘要时：
    /// - 目录 mtime 没变的子树完全不 `list_dir`；
    /// - `size` + `mtime` 都没变的文件不读标签，只把 `last_seen_at` 刷新到当前时间
    ///   （否则会被 [`Library::remove_unseen_files`] 当成已删除）。
    ///
    /// 如果这些"没变"的文件在本地库里并没有对应行（例如摘要来自别的设备写的共享索引），
    /// 会退回成读标签，保证文件能真正入库。
    pub async fn scan_incremental(
        &self,
        source_id: SourceId,
        vfs: Arc<dyn Vfs>,
        progress: ProgressFn,
        previous: Option<&PreviousScan>,
    ) -> Result<ScanReport> {
        self.scan_with_options(source_id, vfs, progress, previous, ScanOptions::default())
            .await
            .map(|r| r.report)
    }

    /// 带范围、快速模式、追加导入与取消支持的扫描入口。
    pub async fn scan_with_options(
        &self,
        source_id: SourceId,
        vfs: Arc<dyn Vfs>,
        progress: ProgressFn,
        previous: Option<&PreviousScan>,
        options: ScanOptions,
    ) -> Result<ScanResult> {
        let cancel_ref = options.cancel.as_deref();
        let cancel_notify_ref = options.cancel_notify.as_deref();
        let is_cancelled = || cancel_ref.is_some_and(|c| c.load(Ordering::Acquire));

        let started_at = now_ms();
        progress(CoreEvent::ScanProgress {
            source_id,
            phase: ScanPhase::Walking,
            done: 0,
            total: None,
        });

        let outcome = walk::walk_source_with_options_cancellable(
            vfs.as_ref(),
            previous,
            &options.scope,
            cancel_ref,
            cancel_notify_ref,
        )
        .await?;
        let total = outcome.len() as u64;
        let dir_files = outcome.dir_files;
        let outcome_dirs = outcome.dirs;
        tracing::info!(
            target: "scanner",
            %source_id,
            total,
            changed = outcome.changed.len(),
            unchanged = outcome.unchanged.len(),
            fast_mode = options.fast_mode,
            additive = options.additive,
            "walk finished"
        );

        let mut report = ScanReport::default();
        let mut files = outcome.changed;
        let mut outcome_unchanged = outcome.unchanged;
        let cues = outcome.cues;
        let incomplete = outcome.incomplete;

        if is_cancelled() {
            return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
        }

        // CUE 整轨展开：快速入库模式不做音频 Range 读取，跳过 CUE 展开；常规模式正常展开。
        if !cues.is_empty() && !options.fast_mode {
            let covered = self
                .process_cue_sheets(
                    source_id,
                    vfs.as_ref(),
                    &cues,
                    &files,
                    &outcome_unchanged,
                    &mut report,
                    cancel_ref,
                    cancel_notify_ref,
                )
                .await?;
            if !covered.is_empty() {
                files.retain(|f| !covered.contains(f.path.as_str()));
                outcome_unchanged.retain(|f| !covered.contains(f.path.as_str()));
            }
        }

        // 上次只用文件名兜底的文件（时长 0）不复用，再读一次标签（快速入库与追加导入跳过全局重试）。
        if !options.fast_mode && !options.additive {
            match self.library.zero_duration_paths(source_id).await {
                Ok(paths) if !paths.is_empty() => {
                    let suspects: std::collections::HashSet<String> = paths.into_iter().collect();
                    let (retry, keep): (Vec<_>, Vec<_>) = outcome_unchanged
                        .into_iter()
                        .partition(|f| suspects.contains(f.path.as_str()));
                    if !retry.is_empty() {
                        tracing::info!(target: "scanner", %source_id, count = retry.len(), "re-reading files that only had file-name tags");
                        files.extend(retry);
                        files.sort_by(|a, b| a.path.cmp(&b.path));
                    }
                    outcome_unchanged = keep;
                }
                Ok(_) => {}
                Err(e) => {
                    tracing::warn!(target: "scanner", %source_id, error = %e, "zero-duration lookup failed");
                }
            }
        }

        // 复用上一次的标签：
        // 1. 本地库已有同 size + mtime 行 → 只 refresh last_seen_at；
        // 2. 本地库缺失但共享索引携带有效标签 → 直接批量入库，零音频头尾 IO；
        // 3. 两者都没有 → 退回读取音频标签（快速模式按文件名生成）。
        let mut batch = Vec::with_capacity(BATCH_SIZE);
        let mut hydrated_from_index = 0u64;
        if !outcome_unchanged.is_empty() {
            let reuse: Vec<(String, u64, i64)> = outcome_unchanged
                .iter()
                .map(|f| (f.path.as_str().to_string(), f.size, f.mtime_ms))
                .collect();
            let expected = reuse.len() as u64;
            let missing_paths = self.library.touch_files_missing(source_id, reuse).await?;
            let touched = expected.saturating_sub(missing_paths.len() as u64);
            if missing_paths.is_empty() {
                tracing::debug!(
                    target: "scanner",
                    %source_id,
                    reused = touched,
                    "reused tags for unchanged files"
                );
            } else {
                let missing_set: std::collections::HashSet<String> =
                    missing_paths.into_iter().collect();
                let mut need_read = 0u64;
                for found in outcome_unchanged {
                    if is_cancelled() {
                        self.flush(&mut batch, &mut report).await?;
                        return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
                    }
                    let key = found.path.as_str();
                    if !missing_set.contains(key) {
                        continue;
                    }
                    if let Some(tags) = previous
                        .and_then(|p| p.tags.get(key))
                        .filter(|t| t.duration_ms > 0 && !t.title.trim().is_empty())
                        .cloned()
                    {
                        batch.push(ScannedFile {
                            source_id,
                            path: key.to_string(),
                            size: found.size,
                            mtime_ms: found.mtime_ms,
                            tags,
                        });
                        hydrated_from_index += 1;
                        if batch.len() >= BATCH_SIZE {
                            self.flush(&mut batch, &mut report).await?;
                            progress(CoreEvent::ScanProgress {
                                source_id,
                                phase: ScanPhase::ReadingTags,
                                done: touched + hydrated_from_index,
                                total: Some(total),
                            });
                        }
                    } else {
                        files.push(found);
                        need_read += 1;
                    }
                }
                if !batch.is_empty() {
                    self.flush(&mut batch, &mut report).await?;
                    progress(CoreEvent::ScanProgress {
                        source_id,
                        phase: ScanPhase::ReadingTags,
                        done: touched + hydrated_from_index,
                        total: Some(total),
                    });
                }
                if need_read > 0 {
                    files.sort_by(|a, b| a.path.cmp(&b.path));
                }
                tracing::info!(
                    target: "scanner",
                    %source_id,
                    touched,
                    hydrated_from_index,
                    need_read,
                    "resolved unchanged files against local library and shared index"
                );
            }
        }

        let progress_base = total.saturating_sub(files.len() as u64);
        if options.fast_mode {
            tracing::debug!(target: "scanner", %source_id, files = files.len(), "fast-indexing by filename");
            for (i, found) in files.into_iter().enumerate() {
                if is_cancelled() {
                    self.flush(&mut batch, &mut report).await?;
                    return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
                }
                let tags = tags::tags_from_file_name(&found.path);
                batch.push(ScannedFile {
                    source_id,
                    path: found.path.as_str().to_string(),
                    size: found.size,
                    mtime_ms: found.mtime_ms,
                    tags,
                });
                if batch.len() >= BATCH_SIZE {
                    self.flush(&mut batch, &mut report).await?;
                    progress(CoreEvent::ScanProgress {
                        source_id,
                        phase: ScanPhase::ReadingTags,
                        done: (progress_base + i as u64 + 1).min(total),
                        total: Some(total),
                    });
                }
            }
        } else {
            let concurrency = {
                // Same clue the directory walk uses: local disks stay modest,
                // NAS boxes that advertise more parallel listings get more reads.
                let suggested = vfs.capabilities().suggested_concurrency;
                if suggested == 0 {
                    8
                } else {
                    suggested.clamp(1, 16)
                }
            };
            tracing::debug!(target: "scanner", %source_id, concurrency, "reading tags");
            // `buffered` keeps the input order (progress stays monotonic and
            // batches are deterministic) while allowing several head/tail reads
            // and tag parses to overlap. This is the slow part of a NAS scan.
            let mut stream = futures_util::stream::iter(files.into_iter().enumerate())
                .map(|(i, found)| {
                    let vfs = Arc::clone(&vfs);
                    let cancel = options.cancel.clone();
                    let cancel_notify = options.cancel_notify.clone();
                    async move {
                        if cancel.as_ref().is_some_and(|c| c.load(Ordering::Acquire)) {
                            return (
                                i,
                                found,
                                Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled")),
                                None,
                            );
                        }
                        let (result, content_sig) = self
                            .read_tags_with_sig_cancellable(
                                vfs.as_ref(),
                                &found,
                                cancel.as_deref(),
                                cancel_notify.as_deref(),
                            )
                            .await;
                        (i, found, result, content_sig)
                    }
                })
                .buffered(concurrency);
            while let Some((i, found, result, content_sig)) = stream.next().await {
                if is_cancelled() {
                    drop(stream);
                    self.flush(&mut batch, &mut report).await?;
                    return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
                }
                let tags = match result {
                    Ok(mut t) => {
                        if t.content_sig.is_none() {
                            t.content_sig = content_sig;
                        }
                        t
                    }
                    Err(e) if e.code == ErrorCode::Cancelled => {
                        drop(stream);
                        self.flush(&mut batch, &mut report).await?;
                        return Err(e);
                    }
                    // 明确不是音频（AppleDouble 资源分叉之类）：不入库，也不拿文件名兜底，
                    // 否则列表里会多出一首时长 0 的"同名歌"。旧的兜底行扫描结束时按未见清掉。
                    Err(e) if e.code == lekis_types::ErrorCode::Unsupported => {
                        tracing::debug!(target: "scanner", path = %found.path, error = %e, "not audio, skipped");
                        continue;
                    }
                    Err(e) => {
                        tracing::debug!(target: "scanner", path = %found.path, error = %e, "tag read failed, using file name");
                        report.fallback += 1;
                        let mut fallback = tags::tags_from_file_name(&found.path);
                        fallback.content_sig = content_sig;
                        fallback
                    }
                };
                batch.push(ScannedFile {
                    source_id,
                    path: found.path.as_str().to_string(),
                    size: found.size,
                    mtime_ms: found.mtime_ms,
                    tags,
                });
                if batch.len() >= BATCH_SIZE {
                    self.flush(&mut batch, &mut report).await?;
                    progress(CoreEvent::ScanProgress {
                        source_id,
                        phase: ScanPhase::ReadingTags,
                        done: (progress_base + i as u64 + 1).min(total),
                        total: Some(total),
                    });
                }
            }
            drop(stream);
        }
        self.flush(&mut batch, &mut report).await?;

        if is_cancelled() {
            return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
        }

        if !options.additive {
            // 列不全的目录（网络抖动、条目太多）：里面已入库的文件这次没看到，
            // 但不能当成已删除，否则一次读取失败就会清空整个文件夹的歌（连同播放记录）。
            if !incomplete.is_empty() {
                let kept = self
                    .library
                    .touch_files_under(
                        source_id,
                        incomplete.iter().map(|d| d.as_str().to_string()).collect(),
                    )
                    .await?;
                tracing::warn!(target: "scanner", %source_id, dirs = incomplete.len(), kept, "kept files under directories that could not be listed");
            }

            report.removed = self
                .library
                .remove_unseen_files(source_id, started_at)
                .await?;
        }
        // 所有 500 条批次与未见文件都处理完毕后再统一清扫孤儿曲目，避免跨批次路径交换在批间误删曲目。
        self.library.sweep_orphan_records().await?;
        self.library.mark_scanned(source_id).await?;
        if !options.defer_finished_event {
            progress(CoreEvent::ScanFinished {
                source_id,
                added: report.added,
                updated: report.updated,
                removed: report.removed,
            });
        }
        Ok(ScanResult {
            report,
            dir_files,
            dirs: outcome_dirs,
            incomplete,
        })
    }

    /// 单独读取 VFS 中某一个音频文件的元数据标签（供快速入库曲目播放时按需补读或直播单曲时解析标签）。
    pub async fn read_file_tags(
        &self,
        vfs: &dyn Vfs,
        path: &VfsPath,
        size: u64,
    ) -> Result<ScannedTags> {
        let found = FoundFile {
            path: path.clone(),
            size,
            mtime_ms: 0,
        };
        self.read_tags(vfs, &found).await
    }

    /// 把库里该音源的文件按目录分组写成 NAS 共享索引分片（LIB-05），返回写成功的分片数。
    ///
    /// 共享只读时返回 0（索引是可选加速手段，不是错误）。`scan()` 不会自动调用它——
    /// 由 `lekis-core` 按设置项决定写不写，避免每次扫描都动共享目录。
    pub async fn write_shared_index(&self, source_id: SourceId, vfs: Arc<dyn Vfs>) -> Result<u64> {
        self.write_shared_index_with_options(source_id, vfs, None, None, None)
            .await
    }

    /// 带取消支持与目录 mtime 缓存的共享索引写入：先探测 `.lekis/index` 是否可写，
    /// 只读 WebDAV / NAS 直接返回 `Ok(0)`，完全跳过全库 SQLite 查询与 CBOR 序列化。
    pub async fn write_shared_index_with_options(
        &self,
        source_id: SourceId,
        vfs: Arc<dyn Vfs>,
        known_dir_mtimes: Option<&HashMap<String, i64>>,
        cancel: Option<&AtomicBool>,
        cancel_notify: Option<&tokio::sync::Notify>,
    ) -> Result<u64> {
        if !shared_index::probe_index_writable(vfs.as_ref(), cancel, cancel_notify).await? {
            tracing::debug!(
                target: "scanner",
                %source_id,
                "shared index is read-only, skipping"
            );
            return Ok(0);
        }
        let files = self.library.scannable_files(source_id).await?;
        shared_index::write_source_index_prepared(
            vfs.as_ref(),
            &self.device_id,
            &files,
            known_dir_mtimes,
            cancel,
            cancel_notify,
        )
        .await
    }

    async fn read_tags(&self, vfs: &dyn Vfs, found: &FoundFile) -> Result<ScannedTags> {
        let (result, content_sig) = self
            .read_tags_with_sig_cancellable(vfs, found, None, None)
            .await;
        result.map(|mut t| {
            if t.content_sig.is_none() {
                t.content_sig = content_sig;
            }
            t
        })
    }

    async fn read_tags_with_sig_cancellable(
        &self,
        vfs: &dyn Vfs,
        found: &FoundFile,
        cancel: Option<&AtomicBool>,
        cancel_notify: Option<&tokio::sync::Notify>,
    ) -> (Result<ScannedTags>, Option<String>) {
        let mut head = partial::DEFAULT_HEAD;
        let mut tail = partial::DEFAULT_TAIL;
        let mut last_sig: Option<String> = None;
        // 第一次只读头尾；元数据比窗口大（内嵌大封面）时按容器结构补读，
        // 最多再来两轮（块头可能要读到才知道下一块多长）。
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
            let reader = self.tag_reader.clone();
            let path = found.path.clone();
            // 标签解析和内容签名都是 CPU 密集的同步代码，在一次 spawn_blocking 里完成，零额外 VFS IO。
            let joined = tokio::task::spawn_blocking(move || {
                let sig = tags::compute_content_sig(&data);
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

    async fn flush(&self, batch: &mut Vec<ScannedFile>, report: &mut ScanReport) -> Result<()> {
        if batch.is_empty() {
            return Ok(());
        }
        // 扫描循环内延迟清扫孤儿，直到整次扫描收尾再统一 sweep，保护跨批次路径交换的曲目 ID 与附属数据。
        let stats = self
            .library
            .upsert_scanned_batch(std::mem::take(batch), false)
            .await?;
        report.added += stats.added;
        report.updated += stats.updated;
        Ok(())
    }

    /// 扫描并展开所有 `.cue` 分轨表，返回已被 CUE 拆分覆盖的音频文件相对路径集合。
    #[allow(clippy::too_many_arguments)]
    async fn process_cue_sheets(
        &self,
        source_id: SourceId,
        vfs: &dyn Vfs,
        cues: &[FoundFile],
        changed_audio: &[FoundFile],
        unchanged_audio: &[FoundFile],
        report: &mut ScanReport,
        cancel: Option<&AtomicBool>,
        cancel_notify: Option<&tokio::sync::Notify>,
    ) -> Result<std::collections::HashSet<String>> {
        let mut covered = std::collections::HashSet::new();
        // 按父目录索引所有音频文件，便于 O(1) 查找同目录候选文件。
        let mut by_dir: HashMap<String, Vec<&FoundFile>> = HashMap::new();
        for f in changed_audio.iter().chain(unchanged_audio.iter()) {
            let dir = parent_dir(f.path.as_str()).to_string();
            by_dir.entry(dir).or_default().push(f);
        }

        for cue_file in cues {
            if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
                return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
            }
            if cue_file.size == 0 || cue_file.size > cue::MAX_CUE_BYTES {
                continue;
            }
            let dir = parent_dir(cue_file.path.as_str());
            let Some(candidates) = by_dir.get(dir) else {
                continue;
            };
            // 增量复用：若 .cue 与关联音频文件的 (size, mtime_ms) 均未变化，跳过 VFS 读取与重入库。
            let dir_audio: Vec<(String, u64, i64)> = candidates
                .iter()
                .map(|f| (f.path.as_str().to_string(), f.size, f.mtime_ms))
                .collect();
            if let Ok(Some(reused_audio_paths)) = self
                .library
                .touch_cue_sheet_if_unchanged(
                    source_id,
                    cue_file.path.as_str().to_string(),
                    cue_file.size,
                    cue_file.mtime_ms,
                    dir_audio,
                )
                .await
            {
                for audio_path in reused_audio_paths {
                    covered.insert(audio_path);
                }
                continue;
            }

            let raw = match run_cancellable_io(
                vfs.read_range(&cue_file.path, 0..cue_file.size),
                cancel,
                cancel_notify,
                SCAN_IO_TIMEOUT,
            )
            .await
            {
                Ok(bytes) => bytes,
                Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
                Err(e) => {
                    tracing::warn!(target: "scanner::cue", path = %cue_file.path, error = %e, "cannot read cue file");
                    continue;
                }
            };
            let parsed = match cue::parse_cue_bytes(&raw) {
                Ok(p) if !p.tracks.is_empty() => p,
                Ok(_) => continue,
                Err(e) => {
                    tracing::debug!(target: "scanner::cue", path = %cue_file.path, error = %e, "skipping invalid cue sheet");
                    continue;
                }
            };

            let candidate_paths: Vec<lekis_vfs::VfsPath> =
                candidates.iter().map(|f| f.path.clone()).collect();
            let unique_refs: std::collections::HashSet<&str> = parsed
                .tracks
                .iter()
                .map(|t| t.audio_file_ref.as_str())
                .collect();
            let cue_file_count = unique_refs.len();

            // 按解析出的实际音频文件分组
            let mut grouped: HashMap<String, (&FoundFile, Vec<&cue::CueTrackEntry>)> =
                HashMap::new();
            for entry in &parsed.tracks {
                let Some(resolved) = cue::resolve_cue_audio_path(
                    &cue_file.path,
                    &entry.audio_file_ref,
                    &candidate_paths,
                    cue_file_count,
                ) else {
                    continue;
                };
                if let Some(&found) = candidates.iter().find(|f| f.path == *resolved) {
                    grouped
                        .entry(found.path.as_str().to_string())
                        .or_insert_with(|| (found, Vec::new()))
                        .1
                        .push(entry);
                }
            }

            let mut cue_upserted_any = false;
            let mut cue_had_error = false;
            for (audio_path_str, (audio_file, entries)) in grouped {
                // 只有该音频文件被拆成多首（或明确由 CUE 声明），才覆盖原整轨。
                let (base_tags_res, _) = self
                    .read_tags_with_sig_cancellable(vfs, audio_file, cancel, cancel_notify)
                    .await;
                let base_tags = match base_tags_res {
                    Ok(t) => Some(t),
                    Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
                    Err(_) => None,
                };
                let total_duration_ms = base_tags.as_ref().map(|t| t.duration_ms).unwrap_or(0);
                let audio_props = base_tags.as_ref().and_then(|t| t.audio.clone());
                let replaygain = base_tags.as_ref().map(|t| t.replaygain).unwrap_or_default();

                let mut slices = Vec::with_capacity(entries.len());
                for entry in entries {
                    let duration_ms = match entry.end_ms {
                        Some(end) => end.saturating_sub(entry.start_ms),
                        None if total_duration_ms > entry.start_ms => {
                            total_duration_ms - entry.start_ms
                        }
                        None => 0,
                    };
                    let artists = entry
                        .artist
                        .as_ref()
                        .map(|a| vec![a.clone()])
                        .or_else(|| {
                            base_tags
                                .as_ref()
                                .filter(|t| !t.artists.is_empty())
                                .map(|t| t.artists.clone())
                        })
                        .unwrap_or_default();
                    let album_artists = entry
                        .album_artist
                        .as_ref()
                        .map(|a| vec![a.clone()])
                        .unwrap_or_default();
                    let genres = entry
                        .genre
                        .as_ref()
                        .map(|g| vec![g.clone()])
                        .unwrap_or_default();
                    slices.push(CueTrackSlice {
                        start_ms: entry.start_ms,
                        end_ms: entry.end_ms,
                        tags: ScannedTags {
                            title: entry.title.clone(),
                            artists,
                            album: entry
                                .album
                                .clone()
                                .or_else(|| base_tags.as_ref().and_then(|t| t.album.clone())),
                            album_artists,
                            track_no: Some(entry.track_no),
                            disc_no: entry.disc_no,
                            year: entry
                                .year
                                .or_else(|| base_tags.as_ref().and_then(|t| t.year)),
                            genres,
                            duration_ms,
                            mbid_recording: None,
                            audio: audio_props.clone(),
                            replaygain,
                            composer: base_tags.as_ref().and_then(|t| t.composer.clone()),
                            work: base_tags.as_ref().and_then(|t| t.work.clone()),
                            movement: base_tags.as_ref().and_then(|t| t.movement.clone()),
                            content_sig: base_tags.as_ref().and_then(|t| t.content_sig.clone()),
                        },
                    });
                }

                match self
                    .library
                    .upsert_cue_file(
                        source_id,
                        audio_path_str.clone(),
                        audio_file.size,
                        audio_file.mtime_ms,
                        audio_props,
                        cue_file.path.as_str().to_string(),
                        slices,
                    )
                    .await
                {
                    Ok(stats) => {
                        report.added += stats.added;
                        report.updated += stats.updated;
                        covered.insert(audio_path_str);
                        cue_upserted_any = true;
                    }
                    Err(e) => {
                        cue_had_error = true;
                        tracing::warn!(
                            target: "scanner::cue",
                            cue = %cue_file.path,
                            audio = %audio_path_str,
                            error = %e,
                            "failed to upsert cue tracks"
                        );
                    }
                }
            }
            if cue_upserted_any && !cue_had_error {
                let _ = self
                    .library
                    .record_cue_fingerprint(
                        source_id,
                        cue_file.path.as_str().to_string(),
                        cue_file.size,
                        cue_file.mtime_ms,
                    )
                    .await;
            }
        }
        Ok(covered)
    }
}

fn parent_dir(path: &str) -> &str {
    match path.rsplit_once('/') {
        Some((dir, _)) => dir,
        None => "",
    }
}

#[cfg(test)]
mod tests {
    #![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

    use super::*;
    use crate::test_support::{CountingTagReader, FailingTagReader, FakeVfs};
    use lekis_types::{CoreEvent, SourceConfig, SourceKind};
    use std::collections::BTreeMap;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;

    /// 临时库目录，`Drop` 时删掉。
    struct TempLibrary {
        dir: PathBuf,
        library: Library,
    }

    impl TempLibrary {
        fn new(tag: &str) -> Self {
            let dir = std::env::temp_dir().join(format!(
                "lekis-scanner-{tag}-{}-{}",
                std::process::id(),
                now_ms()
            ));
            std::fs::create_dir_all(&dir).unwrap();
            let library = Library::open(&dir.join("library.sqlite")).unwrap();
            Self { dir, library }
        }

        async fn add_source(&self) -> SourceId {
            self.library
                .add_source(SourceConfig {
                    id: None,
                    kind: SourceKind::Local,
                    name: "Music".into(),
                    addresses: vec![],
                    root_path: String::new(),
                    credential_ref: None,
                    options: BTreeMap::new(),
                    enabled: true,
                })
                .await
                .unwrap()
        }
    }

    impl Drop for TempLibrary {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.dir);
        }
    }

    fn noop_progress() -> ProgressFn {
        Arc::new(|_e: CoreEvent| {})
    }

    /// 全量扫描：两个文件，都调用了一次标签读取，`added == 2`。
    #[tokio::test]
    async fn full_scan_reads_every_file() {
        let tmp = TempLibrary::new("full");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.flac", 10, 100);
        vfs.add_file("a/two.flac", 20, 200);

        let report = scanner
            .scan(source_id, Arc::new(vfs), noop_progress())
            .await
            .unwrap();
        assert_eq!(
            report,
            ScanReport {
                added: 2,
                updated: 0,
                removed: 0,
                fallback: 0,
            }
        );
        assert_eq!(reader.calls(), 2);
        assert_eq!(tmp.library.track_count().await.unwrap(), 2);
    }

    /// 什么都没变：不读标签（0 次），不新增/更新/删除。
    #[tokio::test]
    async fn incremental_scan_without_changes_reads_no_tags() {
        let tmp = TempLibrary::new("incremental");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.flac", 10, 100);
        vfs.add_file("a/two.flac", 20, 200);
        let first = scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(first.added, 2);
        assert_eq!(reader.calls(), 2);

        // 第二次带上前一次的摘要
        let mut previous = PreviousScan::new();
        previous.insert_file("a/one.flac", 10, 100);
        previous.insert_file("a/two.flac", 20, 200);
        let second = scanner
            .scan_incremental(
                source_id,
                Arc::new(vfs.clone()),
                noop_progress(),
                Some(&previous),
            )
            .await
            .unwrap();
        assert_eq!(
            second,
            ScanReport {
                added: 0,
                updated: 0,
                removed: 0,
                fallback: 0,
            }
        );
        assert_eq!(reader.calls(), 2, "unchanged files must not be re-read");
        // 目录级复用：目录 mtime 没记录时仍会列目录，但文件级复用生效
        assert_eq!(tmp.library.track_count().await.unwrap(), 2);
    }

    /// 上次只能用文件名兜底的文件（时长 0）：文件没变也要重读，而且重读后
    /// 不能留下旧的兜底曲目（同一个文件不能挂两首歌）。
    #[tokio::test]
    async fn file_name_fallbacks_are_reread_and_replaced() {
        let tmp = TempLibrary::new("fallback-heal");
        let source_id = tmp.add_source().await;
        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.mp3", 10, 100);
        vfs.add_file("a/two.mp3", 20, 200);

        let broken = Scanner::new(tmp.library.clone(), Arc::new(FailingTagReader));
        let first = broken
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(first.fallback, 2);
        assert_eq!(tmp.library.track_count().await.unwrap(), 2);

        let reader = Arc::new(CountingTagReader::new());
        let fixed = Scanner::new(tmp.library.clone(), reader.clone());
        let mut previous = PreviousScan::new();
        previous.insert_file("a/one.mp3", 10, 100);
        previous.insert_file("a/two.mp3", 20, 200);
        fixed
            .scan_incremental(
                source_id,
                Arc::new(vfs.clone()),
                noop_progress(),
                Some(&previous),
            )
            .await
            .unwrap();
        assert_eq!(reader.calls(), 2, "fallback files must be re-read");
        assert_eq!(
            tmp.library.track_count().await.unwrap(),
            2,
            "the old file-name tracks must not linger next to the real ones"
        );
        assert!(tmp
            .library
            .zero_duration_paths(source_id)
            .await
            .unwrap()
            .is_empty());

        // 读好了之后就回到正常的增量复用。
        fixed
            .scan_incremental(source_id, Arc::new(vfs), noop_progress(), Some(&previous))
            .await
            .unwrap();
        assert_eq!(reader.calls(), 2);
    }

    /// 只改一个文件的 mtime：只重读那一个，`updated == 1`。
    #[tokio::test]
    async fn incremental_scan_rereads_only_changed_file() {
        let tmp = TempLibrary::new("changed");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.flac", 10, 100);
        vfs.add_file("a/two.flac", 20, 200);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(reader.calls(), 2);

        let mut previous = PreviousScan::new();
        previous.insert_file("a/one.flac", 10, 100);
        previous.insert_file("a/two.flac", 20, 200);
        vfs.set_file_mtime("a/two.flac", 999);

        let report = scanner
            .scan_incremental(source_id, Arc::new(vfs), noop_progress(), Some(&previous))
            .await
            .unwrap();
        assert_eq!(report.updated, 1);
        assert_eq!(report.added, 0);
        assert_eq!(report.removed, 0);
        assert_eq!(reader.calls(), 3, "only the changed file is re-read");
    }

    /// 文件被删掉：`removed == 1`，曲目也跟着清理。
    #[tokio::test]
    async fn deleted_file_is_removed() {
        let tmp = TempLibrary::new("removed");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(CountingTagReader::new()));

        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.flac", 10, 100);
        vfs.add_file("a/two.flac", 20, 200);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(tmp.library.track_count().await.unwrap(), 2);

        vfs.remove_file("a/two.flac");
        // 等一下，确保 started_at 比上一次的 last_seen_at 大
        tokio::time::sleep(std::time::Duration::from_millis(5)).await;
        let report = scanner
            .scan_incremental(source_id, Arc::new(vfs), noop_progress(), None)
            .await
            .unwrap();
        assert_eq!(report.removed, 1);
        assert_eq!(tmp.library.track_count().await.unwrap(), 1);
    }

    /// 标签读取失败 → 用文件名兜底，`fallback` 计数 +1。
    #[tokio::test]
    async fn tag_failure_falls_back_to_file_name() {
        let tmp = TempLibrary::new("fallback");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(FailingTagReader));

        let vfs = FakeVfs::local_like();
        vfs.add_file("a/晴天.flac", 10, 100);
        let report = scanner
            .scan(source_id, Arc::new(vfs), noop_progress())
            .await
            .unwrap();
        assert_eq!(report.fallback, 1);
        assert_eq!(report.added, 1);
        let rows = tmp
            .library
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].title, "晴天");
        // 即使标签解析失败回退文件名，扫描器也零额外 IO 写入了物理 content_sig，
        // 后续移动/重命名文件时可凭 content_sig 迁移收藏等用户数据。
        let scannable = tmp.library.scannable_files(source_id).await.unwrap();
        assert_eq!(scannable.len(), 1);
        assert!(
            scannable[0].content_sig().is_some_and(|s| s.len() == 32),
            "fallback file must still carry a 32-hex content_sig"
        );
    }

    /// 扫描器零额外 IO 计算 `content_sig`：无标签兜底文件在磁盘移动并重命名后，
    /// 重扫自动迁移 `loved` 状态与歌单条目。
    #[tokio::test]
    async fn scanner_content_sig_preserves_user_data_on_fallback_rename() {
        let tmp = TempLibrary::new("scanner-sig-rename");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(FailingTagReader));

        let vfs = FakeVfs::local_like();
        vfs.add_file("inbox/01.flac", 26, 100);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();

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

        // 模拟移动并改名（字节内容与大小完全一致）。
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

    /// 摘要里有、本地库里没有的文件（例如来自别的设备的共享索引）必须真读标签入库。
    #[tokio::test]
    async fn previous_scan_without_local_rows_falls_back_to_reading_tags() {
        let tmp = TempLibrary::new("shared-fallback");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.flac", 10, 100);
        let mut previous = PreviousScan::new();
        previous.insert_file("a/one.flac", 10, 100);

        let report = scanner
            .scan_incremental(source_id, Arc::new(vfs), noop_progress(), Some(&previous))
            .await
            .unwrap();
        assert_eq!(report.added, 1);
        assert_eq!(reader.calls(), 1);
    }

    /// B 设备拿着 A 设备写的共享索引首次扫库：直接复用分片里的标签，零次音频标签读取。
    #[tokio::test]
    async fn second_device_hydrates_tags_from_shared_index_without_reading_audio() {
        let tmp_a = TempLibrary::new("shared-device-a");
        let source_a = tmp_a.add_source().await;
        let reader_a = Arc::new(CountingTagReader::new());
        let scanner_a =
            Scanner::new(tmp_a.library.clone(), reader_a.clone()).with_device_id("device-a");

        let vfs = FakeVfs::local_like();
        vfs.add_file("Music/A/one.flac", 10, 100);
        vfs.add_file("Music/A/two.flac", 20, 200);
        vfs.add_file("Music/B/three.flac", 30, 300);
        scanner_a
            .scan(source_a, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(reader_a.calls(), 3);

        let share_dir = tmp_a.dir.join("share");
        std::fs::create_dir_all(&share_dir).unwrap();
        let share = Arc::new(lekis_vfs::local::LocalVfs::new(&share_dir).unwrap());
        let shards = scanner_a
            .write_shared_index(source_a, share.clone())
            .await
            .unwrap();
        assert_eq!(shards, 2);

        // B 设备：全新空库，只加载共享索引。
        let previous = shared_index::load_previous_scan(share.as_ref())
            .await
            .unwrap()
            .unwrap();
        assert_eq!(previous.tags.len(), 3);

        let tmp_b = TempLibrary::new("shared-device-b");
        let source_b = tmp_b.add_source().await;
        let reader_b = Arc::new(CountingTagReader::new());
        let scanner_b =
            Scanner::new(tmp_b.library.clone(), reader_b.clone()).with_device_id("device-b");

        let report_b = scanner_b
            .scan_incremental(
                source_b,
                Arc::new(vfs.clone()),
                noop_progress(),
                Some(&previous),
            )
            .await
            .unwrap();
        assert_eq!(report_b.added, 3);
        assert_eq!(
            reader_b.calls(),
            0,
            "second device should reuse tags_blob from shared index without reading audio"
        );
        assert_eq!(tmp_b.library.track_count().await.unwrap(), 3);

        // 新增一首歌时只读那一首，已有三首不重读。
        vfs.add_file("Music/B/four.flac", 40, 400);
        let report_b2 = scanner_b
            .scan_incremental(source_b, Arc::new(vfs), noop_progress(), Some(&previous))
            .await
            .unwrap();
        assert_eq!(report_b2.added, 1);
        assert_eq!(reader_b.calls(), 1);
    }

    /// 进度事件顺序：先 Walking，最后 ScanFinished。
    #[tokio::test]
    async fn progress_events_are_emitted_in_order() {
        let tmp = TempLibrary::new("progress");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(CountingTagReader::new()));
        let vfs = FakeVfs::local_like();
        vfs.add_file("a/one.flac", 10, 100);

        let seen = Arc::new(std::sync::Mutex::new(Vec::new()));
        let sink = seen.clone();
        let progress: ProgressFn = Arc::new(move |e: CoreEvent| {
            let label = match e {
                CoreEvent::ScanProgress { phase, .. } => format!("{phase:?}"),
                CoreEvent::ScanFinished { removed, .. } => format!("finished:{removed}"),
                other => format!("{other:?}"),
            };
            sink.lock().unwrap().push(label);
        });
        scanner
            .scan(source_id, Arc::new(vfs), progress)
            .await
            .unwrap();

        let events = seen.lock().unwrap().clone();
        assert_eq!(events.first().map(String::as_str), Some("Walking"));
        assert_eq!(events.last().map(String::as_str), Some("finished:0"));
    }

    /// 写共享索引：分片数 > 0，读回来能重建一份 PreviousScan；只读源返回 0。
    #[tokio::test]
    async fn write_shared_index_then_load_it_back() {
        let tmp = TempLibrary::new("shared");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(CountingTagReader::new()))
            .with_device_id("device-test");

        let source_vfs = FakeVfs::local_like();
        source_vfs.add_file("Music/A/one.flac", 10, 100);
        source_vfs.add_file("Music/A/two.flac", 20, 200);
        source_vfs.add_file("Music/B/three.flac", 30, 300);
        scanner
            .scan(source_id, Arc::new(source_vfs), noop_progress())
            .await
            .unwrap();

        // 共享目录用真实的 LocalVfs
        let share_dir = tmp.dir.join("share");
        std::fs::create_dir_all(&share_dir).unwrap();
        let share = Arc::new(lekis_vfs::local::LocalVfs::new(&share_dir).unwrap());

        let shards = scanner
            .write_shared_index(source_id, share.clone())
            .await
            .unwrap();
        assert_eq!(
            shards, 2,
            "Music/A 和 Music/B 各一个分片（Music 自己没文件）"
        );

        let previous = shared_index::load_previous_scan(share.as_ref())
            .await
            .unwrap()
            .unwrap();
        assert_eq!(previous.files.len(), 3);
        assert_eq!(previous.files.get("Music/A/one.flac"), Some(&(10, 100)));
        assert_eq!(previous.files.get("Music/B/three.flac"), Some(&(30, 300)));

        // 分片里带着标签，别的设备不用再读文件
        let dir = lekis_vfs::VfsPath::parse("Music/A").unwrap();
        let (_header, entries) = shared_index::read_shard(share.as_ref(), &dir)
            .await
            .unwrap()
            .unwrap();
        assert_eq!(entries.len(), 2);
        let tags = shared_index::tags_from_blob(&entries[0].tags_blob).unwrap();
        assert!(!tags.title.is_empty());

        // 只读共享：返回 0，不报错
        let ro = FakeVfs::read_only();
        assert_eq!(
            scanner
                .write_shared_index(source_id, Arc::new(ro))
                .await
                .unwrap(),
            0
        );
    }

    /// 增量扫描会把目录 mtime 也用上：`reliable_dir_mtime` + 摘要里有目录 mtime 时，
    /// 不再列出没变的子树。
    #[tokio::test]
    async fn incremental_scan_prunes_unchanged_directories() {
        let tmp = TempLibrary::new("prune");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_dir("keep");
        vfs.add_file("keep/a.flac", 1, 10);
        vfs.add_file("other/b.flac", 2, 20);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        let reads_after_first = reader.calls();

        let mut previous = PreviousScan::new();
        previous.insert_file("keep/a.flac", 1, 10);
        previous.insert_file("other/b.flac", 2, 20);
        previous.insert_dir("keep", vfs.dir_mtime("keep"));
        // keep 子树要是被列了就会报错，从而让测试失败
        vfs.set_list_error("keep");

        let report = scanner
            .scan_incremental(source_id, Arc::new(vfs), noop_progress(), Some(&previous))
            .await
            .unwrap();
        assert_eq!(report.added + report.updated + report.removed, 0);
        assert_eq!(reader.calls(), reads_after_first, "整个子树被剪掉");
    }

    /// 子目录这次列不出来（NAS 抖了一下、条目超限）：里面已入库的歌不能被当成已删除。
    #[tokio::test]
    async fn unlistable_subdirectory_keeps_its_tracks() {
        let tmp = TempLibrary::new("unlistable");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(CountingTagReader::new()));

        let vfs = FakeVfs::local_like();
        vfs.add_file("flaky/a.flac", 1, 10);
        vfs.add_file("flaky/deeper/b.flac", 2, 20);
        vfs.add_file("flaky_sibling/c.flac", 3, 30);
        vfs.add_file("ok/d.flac", 4, 40);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(tmp.library.track_count().await.unwrap(), 4);

        // 被删掉的兄弟目录（名字恰好是 flaky 的前缀扩展）不能被误保留。
        vfs.remove_file("flaky_sibling/c.flac");
        vfs.set_list_error("flaky");
        let report = scanner
            .scan(source_id, Arc::new(vfs), noop_progress())
            .await
            .unwrap();
        assert_eq!(report.removed, 1, "only the really deleted file goes");
        assert_eq!(tmp.library.track_count().await.unwrap(), 3);
    }

    /// 测试用的计数进度回调用不到 `AtomicUsize`，这里保留一个编译期占位：
    /// 保证 `ScanReport` 仍然是 `Copy + Default`，root 侧可以直接构造常量。
    #[test]
    fn scan_report_is_copy_and_default() {
        let counter = AtomicUsize::new(0);
        counter.fetch_add(1, Ordering::SeqCst);
        let r = ScanReport::default();
        let s = r;
        assert_eq!(r, s);
        assert_eq!(counter.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn selected_scope_scans_only_picked_folders_and_files_and_caches_sidecars() {
        let tmp = TempLibrary::new("selected-scope");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_file("picked/a.flac", 10, 100);
        vfs.add_file("picked/sub/b.flac", 20, 200);
        vfs.add_file("picked/cover.jpg", 300, 100);
        vfs.add_file("ignored/x.flac", 30, 300);
        vfs.add_file("singles/only_this.mp3", 40, 400);
        vfs.add_file("singles/not_this.mp3", 50, 500);
        vfs.add_file("singles/only_this.lrc", 60, 400);

        let options = ScanOptions {
            scope: ScanScope::Selected {
                folders: vec![
                    VfsPath::parse("picked").unwrap(),
                    // 子目录应自动去重，不重复遍历
                    VfsPath::parse("picked/sub").unwrap(),
                ],
                files: vec![
                    VfsPath::parse("singles/only_this.mp3").unwrap(),
                    // 已被 picked 目录包含的文件应去重
                    VfsPath::parse("picked/a.flac").unwrap(),
                ],
            },
            ..Default::default()
        };

        let result = scanner
            .scan_with_options(
                source_id,
                Arc::new(vfs.clone()),
                noop_progress(),
                None,
                options,
            )
            .await
            .unwrap();
        assert_eq!(result.report.added, 3);
        assert_eq!(tmp.library.track_count().await.unwrap(), 3);
        assert!(!vfs.list_calls().iter().any(|d| d == "ignored"));
        assert!(result
            .dir_files
            .get("picked")
            .is_some_and(|list| list.iter().any(|f| f.name == "cover.jpg")));
        assert!(result
            .dir_files
            .get("singles")
            .is_some_and(|list| list.iter().any(|f| f.name == "only_this.lrc")));
    }

    #[tokio::test]
    async fn fast_mode_skips_tag_reads_and_additive_import_keeps_existing_tracks() {
        let tmp = TempLibrary::new("fast-additive");
        let source_id = tmp.add_source().await;
        let reader = Arc::new(CountingTagReader::new());
        let scanner = Scanner::new(tmp.library.clone(), reader.clone());

        let vfs = FakeVfs::local_like();
        vfs.add_file("album1/01. 晴天.flac", 10, 100);
        vfs.add_file("album2/02. 夜曲.flac", 20, 200);

        // 先用快速模式只导入 album1
        let first = scanner
            .scan_with_options(
                source_id,
                Arc::new(vfs.clone()),
                noop_progress(),
                None,
                ScanOptions {
                    scope: ScanScope::Selected {
                        folders: vec![VfsPath::parse("album1").unwrap()],
                        files: vec![],
                    },
                    fast_mode: true,
                    ..Default::default()
                },
            )
            .await
            .unwrap();
        assert_eq!(first.report.added, 1);
        assert_eq!(reader.calls(), 0, "fast_mode must not read audio headers");
        assert_eq!(tmp.library.track_count().await.unwrap(), 1);

        // 追加导入 album2 的单曲，不得删掉 album1 已有曲目
        let second = scanner
            .scan_with_options(
                source_id,
                Arc::new(vfs),
                noop_progress(),
                None,
                ScanOptions {
                    scope: ScanScope::Selected {
                        folders: vec![],
                        files: vec![VfsPath::parse("album2/02. 夜曲.flac").unwrap()],
                    },
                    additive: true,
                    fast_mode: true,
                    ..Default::default()
                },
            )
            .await
            .unwrap();
        assert_eq!(second.report.added, 1);
        assert_eq!(second.report.removed, 0);
        assert_eq!(reader.calls(), 0);
        assert_eq!(tmp.library.track_count().await.unwrap(), 2);
    }

    #[tokio::test]
    async fn cancelled_scan_stops_cleanly_without_deleting_existing_tracks() {
        let tmp = TempLibrary::new("cancel-scan");
        let source_id = tmp.add_source().await;
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(CountingTagReader::new()));

        let vfs = FakeVfs::local_like();
        vfs.add_file("keep.flac", 10, 100);
        scanner
            .scan(source_id, Arc::new(vfs.clone()), noop_progress())
            .await
            .unwrap();
        assert_eq!(tmp.library.track_count().await.unwrap(), 1);

        let cancel = Arc::new(AtomicBool::new(true));
        let err = scanner
            .scan_with_options(
                source_id,
                Arc::new(vfs),
                noop_progress(),
                None,
                ScanOptions {
                    cancel: Some(cancel),
                    ..Default::default()
                },
            )
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Cancelled);
        assert_eq!(tmp.library.track_count().await.unwrap(), 1);
    }

    /// Issue #28 回归测试：`run_cancellable_io` 在收到 `Notify` 取消通知时必须立即中断挂起 IO，
    /// 且在无取消但 IO 挂死时按超时上限返回 `ErrorCode::Network`。
    #[tokio::test]
    async fn run_cancellable_io_aborts_immediately_on_cancel_and_enforces_timeout() {
        let cancel = Arc::new(AtomicBool::new(false));
        let notify = Arc::new(tokio::sync::Notify::new());
        let cancel_clone = cancel.clone();
        let notify_clone = notify.clone();

        let started = std::time::Instant::now();
        let task = tokio::spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(25)).await;
            cancel_clone.store(true, Ordering::Release);
            notify_clone.notify_waiters();
        });
        let err = run_cancellable_io(
            async {
                tokio::time::sleep(std::time::Duration::from_secs(30)).await;
                Ok::<(), LekisError>(())
            },
            Some(cancel.as_ref()),
            Some(notify.as_ref()),
            std::time::Duration::from_secs(10),
        )
        .await
        .unwrap_err();
        task.await.unwrap();
        assert_eq!(err.code, ErrorCode::Cancelled);
        assert!(
            started.elapsed() < std::time::Duration::from_secs(2),
            "in-flight I/O must abort promptly on cancel"
        );

        let timeout_err = run_cancellable_io(
            async {
                tokio::time::sleep(std::time::Duration::from_secs(10)).await;
                Ok::<(), LekisError>(())
            },
            None,
            None,
            std::time::Duration::from_millis(30),
        )
        .await
        .unwrap_err();
        assert_eq!(timeout_err.code, ErrorCode::Network);
    }

    /// Issue #26 回归测试：只读 WebDAV（初始 `writable == true`，`create_dir_all` 返回 403/PermissionDenied）
    /// 必须在查库与序列化前即短路返回 `Ok(0)`，不得发出任何分片 `stat`/`write_atomic`。
    #[tokio::test]
    async fn write_shared_index_preprobes_readonly_before_writing_shards() {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_vfs::{DirEntry, FileMeta, VfsCapabilities};
        use std::sync::atomic::AtomicUsize;

        struct ReadOnlyWebDavMock {
            stat_calls: AtomicUsize,
            write_calls: AtomicUsize,
            mkdir_calls: AtomicUsize,
        }

        #[async_trait]
        impl Vfs for ReadOnlyWebDavMock {
            fn kind(&self) -> SourceKind {
                SourceKind::WebDav
            }
            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: true,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 4,
                }
            }
            async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
                Ok(Vec::new())
            }
            async fn stat(&self, _path: &VfsPath) -> Result<FileMeta> {
                self.stat_calls.fetch_add(1, Ordering::Relaxed);
                Err(LekisError::not_found("unexpected stat"))
            }
            async fn read_range(
                &self,
                _path: &VfsPath,
                _range: std::ops::Range<u64>,
            ) -> Result<Bytes> {
                Ok(Bytes::new())
            }
            async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
                self.write_calls.fetch_add(1, Ordering::Relaxed);
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }
            async fn create_dir_all(&self, _path: &VfsPath) -> Result<()> {
                self.mkdir_calls.fetch_add(1, Ordering::Relaxed);
                Err(LekisError::new(
                    ErrorCode::PermissionDenied,
                    "403 Forbidden",
                ))
            }
        }

        let tmp = TempLibrary::new("ro-webdav-index");
        let source_id = tmp.add_source().await;
        let vfs = FakeVfs::local_like();
        vfs.add_file("album1/a.flac", 10, 100);
        let scanner = Scanner::new(tmp.library.clone(), Arc::new(CountingTagReader::new()));
        scanner
            .scan(source_id, Arc::new(vfs), noop_progress())
            .await
            .unwrap();

        let ro_dav = Arc::new(ReadOnlyWebDavMock {
            stat_calls: AtomicUsize::new(0),
            write_calls: AtomicUsize::new(0),
            mkdir_calls: AtomicUsize::new(0),
        });
        let written = scanner
            .write_shared_index_with_options(source_id, ro_dav.clone(), None, None, None)
            .await
            .unwrap();
        assert_eq!(written, 0);
        assert_eq!(ro_dav.mkdir_calls.load(Ordering::Relaxed), 1);
        assert_eq!(ro_dav.stat_calls.load(Ordering::Relaxed), 0);
        assert_eq!(ro_dav.write_calls.load(Ordering::Relaxed), 0);
    }
}
