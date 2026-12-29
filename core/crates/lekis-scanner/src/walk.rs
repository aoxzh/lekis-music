//! 目录遍历（LIB-03 / LIB-04）。
//!
//! 按层（breadth）并发列目录：先把一层所有待列目录用一个 `buffer_unordered` 流并发列出来，
//! 收集下一层，再进入下一层。同一层里互不依赖，所以不需要 `Arc<dyn Vfs>` —— 所有 future
//! 都借用同一个 `&dyn Vfs`，在同一个任务里并发推进。
//!
//! 增量扫描（[`walk_source`] 传 `previous`）按文件级复用：
//! `(size, mtime_ms)` 和上一次完全一致的文件直接复用，不用再读标签；
//! 目录树仍按层遍历，避免操作系统目录 mtime 不反映嵌套子目录变更或遗漏 `.cue` 文件。

use crate::PreviousScan;
use futures_util::stream::{self, StreamExt};
use lekis_types::{ErrorCode, LekisError, Result};
use lekis_vfs::{is_audio_file, DirEntry, EntryKind, Vfs, VfsPath};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};

/// `suggested_concurrency` 为 0（未知）时使用的并发度。
pub const DEFAULT_CONCURRENCY: usize = 8;
/// 并发度上限。再高对 SMB / WebDAV 只会排队，反而拖慢小目录。
pub const MAX_CONCURRENCY: usize = 32;

/// 遍历时找到的音频文件。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FoundFile {
    /// 路径。
    pub path: VfsPath,
    /// 大小。
    pub size: u64,
    /// 修改时间。
    pub mtime_ms: i64,
}

/// 遍历目录时顺带收集的非音频侧车文件（封面图、歌词、`.lekis-meta.json` 等）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidecarEntry {
    /// 原始文件名（保留大小写）。
    pub name: String,
    /// 文件大小（字节）。
    pub size: u64,
}

/// 扫描范围：全量扫描源根目录，或仅扫描用户选定的子目录与单个音频文件。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub enum ScanScope {
    /// 递归遍历源根目录下的全部子目录（默认行为）。
    #[default]
    All,
    /// 仅遍历选定的子目录（递归）和显式勾选的单个音频文件。
    Selected {
        /// 要递归扫描的子目录相对路径（包含根路径 `""` 时等价于 [`ScanScope::All`]）。
        folders: Vec<VfsPath>,
        /// 要扫描的单个音频文件相对路径。
        files: Vec<VfsPath>,
    },
}

/// 一次遍历的结果。
#[derive(Debug, Default)]
pub struct WalkOutcome {
    /// 需要（重新）读标签的文件：新增的，或者 `size` / `mtime_ms` 变了的。
    pub changed: Vec<FoundFile>,
    /// 和上一次扫描完全一致、可以直接复用的文件。
    pub unchanged: Vec<FoundFile>,
    /// 发现的 `.cue` 分轨表文件（与音频文件分开处理，用于拆分整轨专辑）。
    pub cues: Vec<FoundFile>,
    /// 这次遍历看到的目录 mtime（键是 [`VfsPath::as_str`]），下一轮增量扫描用。
    ///
    /// 只在 `VfsCapabilities::reliable_dir_mtime` 为真时收集，否则为空。
    pub dirs: HashMap<String, i64>,
    /// 本次列出的各目录下的非音频文件缓存（键为目录相对路径），供扫后侧车回填直接复用。
    pub dir_files: HashMap<String, Vec<SidecarEntry>>,
    /// 没能完整列出的子目录（读取失败、条目太多）。这些目录下已经入库的文件
    /// 这次看不见，但不能当成已删除。
    pub incomplete: Vec<VfsPath>,
}

impl WalkOutcome {
    /// 全部文件数（`changed + unchanged`）。
    pub fn len(&self) -> usize {
        self.changed.len() + self.unchanged.len()
    }

    /// 是不是一个文件都没找到。
    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}

/// 广度优先遍历整个源，返回所有音频文件。
///
/// - 跳过以 `.` 开头的目录（包括我们自己的 `.lekis/`）和群晖的 `@eaDir` 缩略图目录；
/// - 单个子目录读取失败只记日志，不中断整个扫描；根目录读取失败返回错误；
/// - 内部按 `capabilities().suggested_concurrency` 并发列目录，输出按路径排序（确定性）。
pub async fn walk_audio_files(vfs: &dyn Vfs) -> Result<Vec<FoundFile>> {
    let outcome = walk_source(vfs, None).await?;
    let mut files = outcome.changed;
    files.extend(outcome.unchanged);
    files.sort_by(|a, b| a.path.cmp(&b.path));
    Ok(files)
}

/// 遍历一个源，按 [`PreviousScan`] 做增量复用。
///
/// `previous` 为 `None` 时等价于全量扫描（所有文件都进 `changed`）。
pub async fn walk_source(vfs: &dyn Vfs, previous: Option<&PreviousScan>) -> Result<WalkOutcome> {
    walk_source_with_options(vfs, previous, &ScanScope::All, None).await
}

/// 按指定 [`ScanScope`] 与可选取消标记遍历音源，同时收集非音频侧车目录缓存。
pub async fn walk_source_with_options(
    vfs: &dyn Vfs,
    previous: Option<&PreviousScan>,
    scope: &ScanScope,
    cancel: Option<&AtomicBool>,
) -> Result<WalkOutcome> {
    walk_source_with_options_cancellable(vfs, previous, scope, cancel, None).await
}

/// 按指定 [`ScanScope`]、取消标记与即时唤醒通知遍历音源（支持立即中断在途 VFS 请求）。
pub async fn walk_source_with_options_cancellable(
    vfs: &dyn Vfs,
    previous: Option<&PreviousScan>,
    scope: &ScanScope,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
) -> Result<WalkOutcome> {
    let caps = vfs.capabilities();
    let concurrency = clamp_concurrency(caps.suggested_concurrency);
    // 记录目录 mtime 仅作元数据保留（要求 mtime > 0），不做目录子树剪枝：
    // 操作系统目录 mtime 不会在深层子目录修改时更新，且 CUE 整轨文件不在共享索引分片中，
    // 剪枝子树会导致漏扫子目录改动或误删 CUE 专辑。
    let record_dirs = caps.reliable_dir_mtime;

    let (seed_folders, explicit_files): (Vec<VfsPath>, Vec<VfsPath>) = match scope {
        ScanScope::All => (vec![VfsPath::root()], Vec::new()),
        ScanScope::Selected { folders, files } => {
            let norm_folders = normalize_selected_folders(folders);
            if norm_folders.iter().any(VfsPath::is_root) {
                (vec![VfsPath::root()], Vec::new())
            } else {
                let mut seen_files = HashSet::new();
                let mut remaining_files = Vec::new();
                for f in files {
                    if !is_audio_file(f) {
                        continue;
                    }
                    if norm_folders
                        .iter()
                        .any(|dir| is_under(dir.as_str(), f.as_str()))
                    {
                        continue;
                    }
                    if seen_files.insert(f.as_str().to_string()) {
                        remaining_files.push(f.clone());
                    }
                }
                (norm_folders, remaining_files)
            }
        }
    };

    let mut outcome = WalkOutcome::default();
    if seed_folders.is_empty() && explicit_files.is_empty() {
        return Ok(outcome);
    }

    let root_set: HashSet<String> = seed_folders
        .iter()
        .map(|d| d.as_str().to_string())
        .collect();
    let mut root_succeeded = 0usize;
    let mut first_root_error: Option<LekisError> = None;

    // 携带父目录 `list_dir` 已经拿到的子目录 `mtime_ms`，消除子目录上多余的 `vfs.stat`（WebDAV PROPFIND Depth:0）。
    let mut level: Vec<(VfsPath, Option<i64>)> = seed_folders
        .into_iter()
        .map(|dir| (dir, None))
        .collect();
    let mut is_first_level = true;
    while !level.is_empty() {
        if is_cancelled(cancel) {
            return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
        }
        let outcomes: Vec<DirOutcome> = stream::iter(std::mem::take(&mut level))
            .map(|(dir, known_mtime)| {
                inspect_dir(vfs, dir, known_mtime, record_dirs, cancel, cancel_notify)
            })
            .buffer_unordered(concurrency)
            .collect()
            .await;

        let mut next_level: Vec<(VfsPath, Option<i64>)> = Vec::new();
        for item in outcomes {
            match item {
                DirOutcome::Cancelled => {
                    return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
                }
                DirOutcome::Failed { dir, error } => {
                    if dir.is_root() {
                        return Err(error);
                    }
                    if is_first_level
                        && root_set.contains(dir.as_str())
                        && first_root_error.is_none()
                    {
                        first_root_error = Some(error.clone());
                    }
                    tracing::warn!(
                        target: "scanner",
                        %dir,
                        error = %error,
                        "cannot list directory, skipping"
                    );
                    outcome.incomplete.push(dir);
                }
                DirOutcome::Listed {
                    dir,
                    mtime_ms,
                    entries,
                } => {
                    if is_first_level && root_set.contains(dir.as_str()) {
                        root_succeeded += 1;
                    }
                    if record_dirs && mtime_ms > 0 {
                        outcome.dirs.insert(dir.as_str().to_string(), mtime_ms);
                    }
                    let mut sidecars = Vec::new();
                    for entry in entries {
                        let name = entry.path.file_name().unwrap_or_default();
                        match entry.meta.kind {
                            EntryKind::Dir if !should_skip_dir(name) => {
                                next_level.push((entry.path, Some(entry.meta.mtime_ms)));
                            }
                            EntryKind::File if is_cue_file(&entry.path) => {
                                outcome.cues.push(FoundFile {
                                    path: entry.path,
                                    size: entry.meta.size,
                                    mtime_ms: entry.meta.mtime_ms,
                                });
                            }
                            EntryKind::File if is_audio_file(&entry.path) => {
                                let found = FoundFile {
                                    path: entry.path,
                                    size: entry.meta.size,
                                    mtime_ms: entry.meta.mtime_ms,
                                };
                                if is_unchanged(previous, &found) {
                                    outcome.unchanged.push(found);
                                } else {
                                    outcome.changed.push(found);
                                }
                            }
                            EntryKind::File if !name.is_empty() => {
                                sidecars.push(SidecarEntry {
                                    name: name.to_string(),
                                    size: entry.meta.size,
                                });
                            }
                            _ => {}
                        }
                    }
                    outcome.dir_files.insert(dir.as_str().to_string(), sidecars);
                }
            }
        }
        is_first_level = false;
        level = next_level;
    }

    // 处理显式勾选的单个音频文件：按父目录分组，每个父目录仅发一次 `list_dir` 拿齐元数据与侧车缓存。
    let mut explicit_succeeded = 0usize;
    let mut first_file_error: Option<LekisError> = None;
    if !explicit_files.is_empty() {
        let mut by_parent: BTreeMap<VfsPath, Vec<VfsPath>> = BTreeMap::new();
        for f in explicit_files {
            let parent = f.parent().unwrap_or_else(VfsPath::root);
            by_parent.entry(parent).or_default().push(f);
        }
        for (parent, wanted) in by_parent {
            if is_cancelled(cancel) {
                return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
            }
            let wanted_set: HashSet<String> =
                wanted.iter().map(|p| p.as_str().to_string()).collect();
            match crate::run_cancellable_io(
                vfs.list_dir(&parent),
                cancel,
                cancel_notify,
                crate::SCAN_IO_TIMEOUT,
            )
            .await
            {
                Ok(entries) => {
                    explicit_succeeded += 1;
                    let mut sidecars = Vec::new();
                    for entry in entries {
                        let name = entry.path.file_name().unwrap_or_default();
                        if !matches!(entry.meta.kind, EntryKind::File) {
                            continue;
                        }
                        if wanted_set.contains(entry.path.as_str()) {
                            let found = FoundFile {
                                path: entry.path,
                                size: entry.meta.size,
                                mtime_ms: entry.meta.mtime_ms,
                            };
                            if is_unchanged(previous, &found) {
                                outcome.unchanged.push(found);
                            } else {
                                outcome.changed.push(found);
                            }
                        } else if !is_audio_file(&entry.path) && !name.is_empty() {
                            sidecars.push(SidecarEntry {
                                name: name.to_string(),
                                size: entry.meta.size,
                            });
                        }
                    }
                    outcome
                        .dir_files
                        .entry(parent.as_str().to_string())
                        .or_insert(sidecars);
                }
                Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
                Err(list_err) => {
                    // 某些 WebDAV 服务器禁止列父目录但允许直接访问子文件：退回逐文件 `stat`。
                    let mut any_stat_ok = false;
                    for file_path in wanted {
                        if is_cancelled(cancel) {
                            return Err(LekisError::new(ErrorCode::Cancelled, "scan cancelled"));
                        }
                        match crate::run_cancellable_io(
                            vfs.stat(&file_path),
                            cancel,
                            cancel_notify,
                            crate::SCAN_IO_TIMEOUT,
                        )
                        .await
                        {
                            Ok(meta) if matches!(meta.kind, EntryKind::File) => {
                                any_stat_ok = true;
                                explicit_succeeded += 1;
                                let found = FoundFile {
                                    path: file_path,
                                    size: meta.size,
                                    mtime_ms: meta.mtime_ms,
                                };
                                if is_unchanged(previous, &found) {
                                    outcome.unchanged.push(found);
                                } else {
                                    outcome.changed.push(found);
                                }
                            }
                            Ok(_) => {}
                            Err(e) if e.code == ErrorCode::Cancelled => return Err(e),
                            Err(e) if e.code == ErrorCode::NotFound => {}
                            Err(e) => {
                                if first_file_error.is_none() {
                                    first_file_error = Some(e);
                                }
                            }
                        }
                    }
                    if !any_stat_ok {
                        if first_file_error.is_none() {
                            first_file_error = Some(list_err);
                        }
                        outcome.incomplete.push(parent);
                    }
                }
            }
        }
    }

    // 所有选定根全部不可达时直接报错，防止空结果把已入库曲目误清。
    if root_succeeded == 0 && explicit_succeeded == 0 {
        if let Some(err) = first_root_error.or(first_file_error) {
            return Err(err);
        }
    }

    // 并发完成顺序不确定，排序并去重保证行为可复现（也便于测试和日志比对）。
    outcome.changed.sort_by(|a, b| a.path.cmp(&b.path));
    outcome.changed.dedup_by(|a, b| a.path == b.path);
    outcome.unchanged.sort_by(|a, b| a.path.cmp(&b.path));
    outcome.unchanged.dedup_by(|a, b| a.path == b.path);
    outcome.cues.sort_by(|a, b| a.path.cmp(&b.path));
    outcome.cues.dedup_by(|a, b| a.path == b.path);
    Ok(outcome)
}

fn is_cancelled(cancel: Option<&AtomicBool>) -> bool {
    cancel.is_some_and(|c| c.load(Ordering::Relaxed))
}

/// 归并选定的目录列表：去重并剔除已被父目录包含的子目录。
fn normalize_selected_folders(folders: &[VfsPath]) -> Vec<VfsPath> {
    if folders.iter().any(VfsPath::is_root) {
        return vec![VfsPath::root()];
    }
    let mut sorted: Vec<VfsPath> = folders.to_vec();
    sorted.sort();
    sorted.dedup();
    let mut kept: Vec<VfsPath> = Vec::with_capacity(sorted.len());
    for dir in sorted {
        if kept
            .iter()
            .any(|ancestor| is_under(ancestor.as_str(), dir.as_str()))
        {
            continue;
        }
        kept.push(dir);
    }
    kept
}

/// 一个目录的处理结果。
enum DirOutcome {
    /// 列出来了。
    Listed {
        /// 目录。
        dir: VfsPath,
        /// 目录 mtime（未收集时为 0）。
        mtime_ms: i64,
        /// 目录项。
        entries: Vec<DirEntry>,
    },
    /// `list_dir` / 根目录 `stat` 失败。
    Failed {
        /// 目录。
        dir: VfsPath,
        /// 错误。
        error: LekisError,
    },
    /// 扫描被用户取消。
    Cancelled,
}

/// 处理单个目录：子目录直接复用父目录 `list_dir` 拿到的 `mtime_ms`（零额外 `stat` / `PROPFIND`），
/// 仅在根级且 `record_dirs` 为真时按需 `stat` 一次，并始终 `list_dir` 以发现子目录变更与 `.cue`。
async fn inspect_dir(
    vfs: &dyn Vfs,
    dir: VfsPath,
    known_mtime: Option<i64>,
    record_dirs: bool,
    cancel: Option<&AtomicBool>,
    cancel_notify: Option<&tokio::sync::Notify>,
) -> DirOutcome {
    if is_cancelled(cancel) {
        return DirOutcome::Cancelled;
    }
    let mut mtime_ms = known_mtime.unwrap_or(0);
    if record_dirs && known_mtime.is_none() {
        match crate::run_cancellable_io(
            vfs.stat(&dir),
            cancel,
            cancel_notify,
            crate::SCAN_IO_TIMEOUT,
        )
        .await
        {
            Ok(meta) if meta.mtime_ms > 0 => {
                mtime_ms = meta.mtime_ms;
            }
            Ok(_) => {}
            Err(e) if e.code == ErrorCode::Cancelled => return DirOutcome::Cancelled,
            Err(e) => {
                tracing::debug!(
                    target: "scanner",
                    %dir,
                    error = %e,
                    "cannot stat directory, listing it instead"
                );
            }
        }
    }
    if is_cancelled(cancel) {
        return DirOutcome::Cancelled;
    }
    match crate::run_cancellable_io(
        vfs.list_dir(&dir),
        cancel,
        cancel_notify,
        crate::SCAN_IO_TIMEOUT,
    )
    .await
    {
        Ok(entries) => DirOutcome::Listed {
            dir,
            mtime_ms,
            entries,
        },
        Err(e) if e.code == ErrorCode::Cancelled => DirOutcome::Cancelled,
        Err(error) => DirOutcome::Failed { dir, error },
    }
}

/// `path` 是否在 `prefix` 目录（含所有后代）之下。`prefix` 为空表示根目录。
fn is_under(prefix: &str, path: &str) -> bool {
    if prefix.is_empty() {
        return true;
    }
    path.len() > prefix.len() + 1
        && path.starts_with(prefix)
        && path.as_bytes().get(prefix.len()) == Some(&b'/')
}

/// 文件是否和上一次扫描完全一致（大小 + mtime）。
fn is_unchanged(previous: Option<&PreviousScan>, found: &FoundFile) -> bool {
    previous
        .and_then(|p| p.files.get(found.path.as_str()))
        .is_some_and(|(size, mtime_ms)| *size == found.size && *mtime_ms == found.mtime_ms)
}

/// 并发度：0 当作默认值，其余 clamp 到 `1..=MAX_CONCURRENCY`。
fn clamp_concurrency(suggested: usize) -> usize {
    let n = if suggested == 0 {
        DEFAULT_CONCURRENCY
    } else {
        suggested
    };
    n.clamp(1, MAX_CONCURRENCY)
}

fn is_cue_file(path: &VfsPath) -> bool {
    path.extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("cue"))
}

fn should_skip_dir(name: &str) -> bool {
    name.starts_with('.') || name.eq_ignore_ascii_case("@eaDir") || name == "#recycle"
}

#[cfg(test)]
mod tests {
    // 测试里用 unwrap 断言前提成立，这是仓库约定（库代码才禁用）。
    #![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

    use super::*;
    use crate::test_support::FakeVfs;
    use lekis_vfs::VfsCapabilities;

    fn caps(reliable_dir_mtime: bool, concurrency: usize) -> VfsCapabilities {
        VfsCapabilities {
            writable: true,
            watch: false,
            reliable_dir_mtime,
            suggested_concurrency: concurrency,
        }
    }

    fn names(files: &[FoundFile]) -> Vec<String> {
        files.iter().map(|f| f.path.as_str().to_string()).collect()
    }

    /// 多层目录 + 并发列目录：路径集合正确。
    #[tokio::test]
    async fn walks_nested_tree_concurrently() {
        let vfs = FakeVfs::new(caps(false, 8));
        vfs.add_dir("a");
        vfs.add_dir("a/b");
        vfs.add_dir("c");
        vfs.add_file("root.flac", 10, 100);
        vfs.add_file("a/one.flac", 11, 101);
        vfs.add_file("a/b/two.mp3", 12, 102);
        vfs.add_file("c/three.ogg", 13, 103);

        let files = walk_audio_files(&vfs).await.unwrap();
        assert_eq!(
            names(&files),
            vec![
                "a/b/two.mp3".to_string(),
                "a/one.flac".to_string(),
                "c/three.ogg".to_string(),
                "root.flac".to_string(),
            ]
        );
        // 输出必须是确定性的（排序后），哪怕并发完成顺序不同。
        let again = walk_audio_files(&vfs).await.unwrap();
        assert_eq!(names(&again), names(&files));
    }

    /// 跳过规则：点开头目录、`@eaDir`、`#recycle`；非音频文件不返回。
    #[tokio::test]
    async fn skips_hidden_and_synology_dirs() {
        let vfs = FakeVfs::new(caps(false, 4));
        vfs.add_dir(".lekis");
        vfs.add_dir(".git");
        vfs.add_dir("@eaDir");
        vfs.add_dir("#recycle");
        vfs.add_dir("Music");
        vfs.add_file(".lekis/index/0000000000000000.cbor.zst", 5, 1);
        vfs.add_file("@eaDir/thumb.jpg", 5, 1);
        vfs.add_file("Music/song.flac", 5, 1);
        vfs.add_file("Music/cover.jpg", 5, 1);
        vfs.add_file("Music/notes.txt", 5, 1);

        let files = walk_audio_files(&vfs).await.unwrap();
        assert_eq!(names(&files), vec!["Music/song.flac".to_string()]);
    }

    /// 子目录读取失败不影响其它目录；根目录失败必须是错误。
    #[tokio::test]
    async fn subdirectory_error_is_skipped_but_root_error_fails() {
        let vfs = FakeVfs::new(caps(false, 3));
        vfs.add_dir("good");
        vfs.add_dir("bad");
        vfs.add_dir("good/deep");
        vfs.add_file("good/a.flac", 1, 1);
        vfs.add_file("good/deep/b.flac", 1, 2);
        vfs.add_file("bad/c.flac", 1, 3);
        vfs.set_list_error("bad");

        let files = walk_audio_files(&vfs).await.unwrap();
        assert_eq!(
            names(&files),
            vec!["good/a.flac".to_string(), "good/deep/b.flac".to_string()]
        );

        vfs.set_list_error("");
        assert!(walk_audio_files(&vfs).await.is_err());
    }

    /// 并发度会被 clamp；0 用默认值。
    #[test]
    fn concurrency_is_clamped() {
        assert_eq!(clamp_concurrency(0), DEFAULT_CONCURRENCY);
        assert_eq!(clamp_concurrency(1), 1);
        assert_eq!(clamp_concurrency(8), 8);
        assert_eq!(clamp_concurrency(1000), MAX_CONCURRENCY);
    }

    /// 文件级复用：size + mtime 都没变的文件进 `unchanged`。
    #[tokio::test]
    async fn file_level_reuse_marks_unchanged_files() {
        let vfs = FakeVfs::new(caps(false, 2));
        vfs.add_file("keep.flac", 10, 100);
        vfs.add_file("changed.flac", 10, 100);

        let mut previous = PreviousScan::default();
        previous.files.insert("keep.flac".into(), (10, 100));
        previous.files.insert("changed.flac".into(), (10, 100));
        // 让 changed.flac 变大
        vfs.set_file_size("changed.flac", 11);

        let outcome = walk_source(&vfs, Some(&previous)).await.unwrap();
        assert_eq!(names(&outcome.unchanged), vec!["keep.flac".to_string()]);
        assert_eq!(names(&outcome.changed), vec!["changed.flac".to_string()]);
        assert_eq!(outcome.len(), 2);
        assert!(!outcome.is_empty());
        // reliable_dir_mtime = false：不收集目录 mtime
        assert!(outcome.dirs.is_empty());
    }

    /// 父目录 mtime 没变时仍必须遍历子目录：能捕获嵌套子目录的编辑/新增，以及同树下的 `.cue` 专辑，
    /// 同时未改动文件仍按 `(size, mtime_ms)` 复用。
    #[tokio::test]
    async fn unchanged_parent_dir_mtime_still_detects_nested_edit_and_cue() {
        let vfs = FakeVfs::new(caps(true, 2));
        vfs.add_dir("keep");
        vfs.add_dir("keep/sub");
        vfs.add_dir("keep/cue_album");
        vfs.add_file("keep/a.flac", 1, 10);
        vfs.add_file("keep/sub/b.flac", 2, 20);
        vfs.add_file("keep/cue_album/disc.flac", 300, 30);
        vfs.add_file("keep/cue_album/disc.cue", 40, 30);
        vfs.set_dir_mtime("keep", 1_000);
        vfs.set_dir_mtime("keep/sub", 2_000);
        vfs.set_dir_mtime("keep/cue_album", 3_000);

        let mut previous = PreviousScan::default();
        previous.files.insert("keep/a.flac".into(), (1, 10));
        previous.files.insert("keep/sub/b.flac".into(), (2, 20));
        previous.dirs.insert("keep".into(), 1_000);
        previous.dirs.insert("keep/sub".into(), 2_000);
        previous.dirs.insert("keep/cue_album".into(), 3_000);

        // 模拟深层子目录里的文件被修改，且父目录 `keep` 的 mtime 保持不变（OS 正常行为）。
        vfs.set_file_size("keep/sub/b.flac", 99);
        vfs.set_dir_mtime("keep/sub", 2_500);

        let outcome = walk_source(&vfs, Some(&previous)).await.unwrap();
        assert_eq!(names(&outcome.unchanged), vec!["keep/a.flac".to_string()]);
        assert_eq!(
            names(&outcome.changed),
            vec![
                "keep/cue_album/disc.flac".to_string(),
                "keep/sub/b.flac".to_string(),
            ]
        );
        assert_eq!(
            names(&outcome.cues),
            vec!["keep/cue_album/disc.cue".to_string()]
        );
    }

    /// 目录 mtime 变了就正常往下列。
    #[tokio::test]
    async fn changed_directory_mtime_forces_listing() {
        let vfs = FakeVfs::new(caps(true, 2));
        vfs.add_dir("album");
        vfs.add_file("album/a.flac", 1, 10);

        let mut previous = PreviousScan::default();
        previous.files.insert("album/a.flac".into(), (1, 10));
        previous
            .dirs
            .insert("album".into(), vfs.dir_mtime("album") - 1);

        let outcome = walk_source(&vfs, Some(&previous)).await.unwrap();
        // 列出来了，但文件本身没变 → unchanged
        assert_eq!(names(&outcome.unchanged), vec!["album/a.flac".to_string()]);
        assert!(outcome.changed.is_empty());
    }

    /// `is_under` 的边界：前缀相同但不在子树里的路径不能误判。
    #[test]
    fn subtree_prefix_check_is_segment_aware() {
        assert!(is_under("", "a/b.flac"));
        assert!(is_under("a", "a/b.flac"));
        assert!(is_under("a", "a/b/c.flac"));
        assert!(!is_under("a", "ab/c.flac"));
        assert!(!is_under("a", "a"));
        assert!(!is_under("a", "b/a.flac"));
    }

    /// 根目录 `stat` 失败不算错误（有些协议不给目录 mtime）：退回 `list_dir` 继续走。
    #[tokio::test]
    async fn root_stat_failure_falls_back_to_listing() {
        let vfs = FakeVfs::new(caps(true, 2));
        vfs.add_file("a.flac", 1, 10);
        vfs.set_stat_error("");
        let files = walk_audio_files(&vfs).await.unwrap();
        assert_eq!(names(&files), vec!["a.flac".to_string()]);
        vfs.clear_errors();
        assert_eq!(names(&walk_audio_files(&vfs).await.unwrap()), names(&files));
    }

    /// 目录 mtime 被记录下来（下一轮增量扫描要用）。
    #[tokio::test]
    async fn directory_mtime_is_recorded() {
        let vfs = FakeVfs::new(caps(true, 2));
        vfs.add_dir("album/sub");
        vfs.add_file("album/sub/a.flac", 1, 10);
        vfs.set_dir_mtime("album", 55_555);

        let outcome = walk_source(&vfs, None).await.unwrap();
        assert_eq!(outcome.dirs.get("album"), Some(&55_555));
        assert!(outcome.dirs.contains_key("album/sub"));
    }

    /// 根目录 mtime 没变或为 0（未知）时仍会遍历子目录，并在文件未变时走文件级复用。
    #[tokio::test]
    async fn unchanged_root_still_walks_subdirectories_and_skips_zero_mtime_record() {
        let vfs = FakeVfs::new(caps(true, 2));
        vfs.add_dir("album");
        vfs.add_file("album/a.flac", 1, 10);
        vfs.set_dir_mtime("", 0);
        vfs.set_dir_mtime("album", 0);

        let mut previous = PreviousScan::new();
        previous.insert_file("album/a.flac", 1, 10);
        previous.insert_dir("", 0);
        previous.insert_dir("album", 0);

        let outcome = walk_source(&vfs, Some(&previous)).await.unwrap();
        assert_eq!(names(&outcome.unchanged), vec!["album/a.flac".to_string()]);
        assert!(outcome.changed.is_empty());
        assert!(
            !outcome.dirs.contains_key(""),
            "mtime == 0 must not be recorded"
        );
        assert!(
            !outcome.dirs.contains_key("album"),
            "mtime == 0 must not be recorded"
        );
    }

    /// `suggested_concurrency == 0` 时按默认并发跑，仍然能遍历完。
    #[tokio::test]
    async fn zero_concurrency_still_walks() {
        let vfs = FakeVfs::new(caps(false, 0));
        vfs.add_dir("d");
        vfs.add_file("d/a.flac", 1, 1);
        let files = walk_audio_files(&vfs).await.unwrap();
        assert_eq!(names(&files), vec!["d/a.flac".to_string()]);
    }

    /// Issue #26 性能回归测试：`reliable_dir_mtime == true` 时，子目录直接复用父目录 `list_dir`
    /// 返回的 `mtime_ms`，绝不对每个子目录额外发出 `vfs.stat`（WebDAV PROPFIND Depth:0）。
    #[tokio::test]
    async fn walk_reuses_child_dir_mtimes_without_extra_stat_calls() {
        let vfs = FakeVfs::new(caps(true, 4));
        vfs.add_file("a/b/c/track1.flac", 10, 100);
        vfs.add_file("d/e/track2.flac", 20, 200);
        vfs.set_dir_mtime("a", 10_000);
        vfs.set_dir_mtime("a/b", 20_000);
        vfs.set_dir_mtime("a/b/c", 30_000);
        vfs.set_dir_mtime("d", 40_000);
        vfs.set_dir_mtime("d/e", 50_000);

        let outcome = walk_source(&vfs, None).await.unwrap();
        assert_eq!(outcome.len(), 2);
        assert_eq!(outcome.dirs.get("a"), Some(&10_000));
        assert_eq!(outcome.dirs.get("a/b"), Some(&20_000));
        assert_eq!(outcome.dirs.get("a/b/c"), Some(&30_000));
        assert_eq!(outcome.dirs.get("d"), Some(&40_000));
        assert_eq!(outcome.dirs.get("d/e"), Some(&50_000));
        assert_eq!(
            vfs.stat_calls(),
            vec![String::new()],
            "only root should ever invoke stat; nested subdirs must reuse parent list_dir mtime"
        );
    }
}
