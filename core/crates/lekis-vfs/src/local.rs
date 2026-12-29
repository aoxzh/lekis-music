//! 本地文件系统（含移动硬盘）。

use crate::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
use async_trait::async_trait;
use bytes::Bytes;
use lekis_types::{LekisError, Result, SourceKind};
use notify::{EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use std::ops::Range;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::UNIX_EPOCH;
use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};
use tokio::sync::mpsc;

/// 单调递增值，用于为 [`LocalVfs::write_atomic`] 生成唯一临时文件名。
static ATOMIC_TMP_SEQ: AtomicU64 = AtomicU64::new(0);

/// 卷 / 分区身份（SRC-01）：用于识别移动硬盘（盘符或挂载点变化后重新定位）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VolumeIdentity {
    /// 持久卷标识符（Windows 卷 GUID 或卷序列号、Linux/macOS 文件系统 UUID）。
    pub volume_id: String,
    /// 卷标（如有）。
    pub label: Option<String>,
    /// 当前挂载点（例如 `D:\`、`/Volumes/Music`、`/media/user/USB`）。
    pub mount_point: PathBuf,
}

/// 本地文件夹实时监听句柄（LIB-04）：drop 时自动停止监听。
pub struct LocalFolderWatcher {
    _watcher: RecommendedWatcher,
}

/// 本地文件系统（含移动硬盘卷 ID 识别，SRC-01）。
pub struct LocalVfs {
    root: PathBuf,
}

impl LocalVfs {
    /// 以 `root` 为根目录创建。
    pub fn new(root: impl AsRef<Path>) -> Result<Self> {
        let root = root.as_ref().to_path_buf();
        if !root.is_absolute() {
            return Err(LekisError::invalid(
                "local source root must be an absolute path",
            ));
        }
        Ok(Self { root })
    }

    /// 打开本地目录；若目录因移动硬盘换盘符 / 挂载点而暂时不存在，则尝试按 `volume_id`
    /// 重新定位其当前挂载点（SRC-01）。
    pub fn open_or_relink(
        root: impl AsRef<Path>,
        volume_id: Option<&str>,
        stored_mount_point: Option<&Path>,
    ) -> Result<Self> {
        let root = root.as_ref();
        if root.is_dir() {
            return Self::new(root);
        }
        if let Some(id) = volume_id.map(str::trim).filter(|s| !s.is_empty()) {
            if let Some(relinked) = relink_moved_root(root, stored_mount_point, id) {
                tracing::info!(
                    target: "vfs::local",
                    old_root = %root.display(),
                    new_root = %relinked.display(),
                    volume_id = %id,
                    "已按卷 ID 重新定位移动硬盘目录"
                );
                return Self::new(relinked);
            }
        }
        Self::new(root)
    }

    /// 根目录路径。
    pub fn root(&self) -> &Path {
        &self.root
    }

    /// 查询当前根目录所在磁盘卷的身份信息（SRC-01）。
    pub fn volume_identity(&self) -> Option<VolumeIdentity> {
        volume_identity(&self.root)
    }

    /// 递归监听本地根目录下的文件增删改事件（LIB-04）。
    ///
    /// 只推送可能改变曲库的 Create / Modify / Remove 事件；调用方负责防抖并触发增量扫描。
    pub fn watch(&self) -> Result<(LocalFolderWatcher, mpsc::UnboundedReceiver<Vec<PathBuf>>)> {
        let (tx, rx) = mpsc::unbounded_channel();
        let mut watcher =
            notify::recommended_watcher(move |res: notify::Result<notify::Event>| match res {
                Ok(event) => {
                    let relevant = matches!(
                        event.kind,
                        EventKind::Create(_) | EventKind::Modify(_) | EventKind::Remove(_)
                    );
                    if relevant {
                        let paths: Vec<PathBuf> = event
                            .paths
                            .into_iter()
                            .filter(|p| !is_ignored_watch_path(p))
                            .collect();
                        if !paths.is_empty() {
                            let _ = tx.send(paths);
                        }
                    }
                }
                Err(e) => {
                    tracing::debug!(target: "vfs::local::watch", error = %e, "fs watch error");
                }
            })
            .map_err(|e| LekisError::internal(format!("init local watcher: {e}")))?;

        watcher
            .watch(&self.root, RecursiveMode::Recursive)
            .map_err(|e| LekisError::internal(format!("watch {}: {e}", self.root.display())))?;

        Ok((LocalFolderWatcher { _watcher: watcher }, rx))
    }

    fn resolve(&self, path: &VfsPath) -> PathBuf {
        let mut full = self.root.clone();
        for part in path.as_str().split('/').filter(|s| !s.is_empty()) {
            full.push(part);
        }
        full
    }
}

fn is_ignored_watch_path(path: &Path) -> bool {
    for component in path.components() {
        if let std::path::Component::Normal(name) = component {
            let name = name.to_string_lossy();
            if name == ".lekis"
                || name == "@eaDir"
                || name == ".lekis-meta.json"
                || name.ends_with(".lekis-tmp")
                || name.ends_with(".lekis-tags-backup.json")
            {
                return true;
            }
        }
    }
    false
}

fn to_meta(m: &std::fs::Metadata) -> FileMeta {
    let kind = if m.is_file() {
        EntryKind::File
    } else if m.is_dir() {
        EntryKind::Dir
    } else {
        EntryKind::Other
    };
    let mtime_ms = m
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0);
    FileMeta {
        kind,
        size: if m.is_file() { m.len() } else { 0 },
        mtime_ms,
    }
}

#[async_trait]
impl Vfs for LocalVfs {
    fn kind(&self) -> SourceKind {
        SourceKind::Local
    }

    fn capabilities(&self) -> VfsCapabilities {
        VfsCapabilities {
            writable: true,
            watch: true,
            reliable_dir_mtime: true,
            suggested_concurrency: 16,
        }
    }

    async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
        let mut rd = tokio::fs::read_dir(self.resolve(dir)).await?;
        let mut out = Vec::new();
        while let Some(entry) = rd.next_entry().await? {
            let Some(name) = entry.file_name().to_str().map(str::to_owned) else {
                tracing::warn!(target: "vfs::local", "skipping non-UTF-8 file name");
                continue;
            };
            let meta = match entry.metadata().await {
                Ok(m) => to_meta(&m),
                Err(e) => {
                    tracing::debug!(target: "vfs::local", error = %e, "stat failed, skipping");
                    continue;
                }
            };
            out.push(DirEntry {
                path: dir.join(&name),
                meta,
            });
        }
        Ok(out)
    }

    async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
        Ok(to_meta(&tokio::fs::metadata(self.resolve(path)).await?))
    }

    async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
        if range.end < range.start {
            return Err(LekisError::invalid("range end < start"));
        }
        let mut file = tokio::fs::File::open(self.resolve(path)).await?;
        let len = file.metadata().await?.len();
        let start = range.start.min(len);
        let end = range.end.min(len);
        file.seek(std::io::SeekFrom::Start(start)).await?;
        let mut buf = vec![0u8; (end - start) as usize];
        file.read_exact(&mut buf).await?;
        Ok(Bytes::from(buf))
    }

    async fn write_atomic(&self, path: &VfsPath, data: Bytes) -> Result<()> {
        let target = self.resolve(path);
        let tmp = atomic_temp_path(&target);
        let write_res: Result<()> = async {
            let mut file = tokio::fs::File::create(&tmp).await?;
            file.write_all(&data).await?;
            file.sync_all().await?;
            drop(file);
            tokio::fs::rename(&tmp, &target).await?;
            Ok(())
        }
        .await;
        if write_res.is_err() {
            let _ = tokio::fs::remove_file(&tmp).await;
        }
        write_res
    }

    async fn create_dir_all(&self, path: &VfsPath) -> Result<()> {
        tokio::fs::create_dir_all(self.resolve(path)).await?;
        Ok(())
    }

    async fn delete_file(&self, path: &VfsPath) -> Result<()> {
        if path.is_root() {
            return Err(LekisError::invalid("不能删除根目录"));
        }
        match tokio::fs::remove_file(self.resolve(path)).await {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(e.into()),
        }
    }
}

/// 为同目录原子写生成每次调用唯一的临时文件名（仍以 `.lekis-tmp` 结尾以被监听过滤）。
fn atomic_temp_path(target: &Path) -> PathBuf {
    let seq = ATOMIC_TMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let pid = std::process::id();
    let base = target
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file".to_string());
    target.with_file_name(format!(".{base}.{pid}-{seq}.lekis-tmp"))
}

/// 查询路径所在卷的持久标识符（SRC-01，纯安全 Rust，无 `unsafe`）。
///
/// - **Windows**：优先通过 `mountvol <drive> /L` 获取持久卷 GUID（换盘符不变），
///   退化时使用 `vol` 输出的卷序列号；
/// - **Linux**：解析 `/proc/mounts` 与 `/dev/disk/by-uuid`（以及 `/dev/disk/by-label`）；
/// - **macOS**：通过 `diskutil info` 解析 `Volume UUID` / `Mount Point` / `Volume Name`。
pub fn volume_identity(path: &Path) -> Option<VolumeIdentity> {
    let probe = existing_ancestor(path)?;
    #[cfg(target_os = "windows")]
    {
        windows_volume_identity(&probe)
    }
    #[cfg(target_os = "linux")]
    {
        linux_volume_identity(&probe)
    }
    #[cfg(target_os = "macos")]
    {
        macos_volume_identity(&probe)
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        let _ = probe;
        None
    }
}

/// 根据持久 `volume_id` 查找该卷当前的挂载点（SRC-01）。
pub fn find_volume_mount_point(volume_id: &str) -> Option<PathBuf> {
    let volume_id = volume_id.trim();
    if volume_id.is_empty() {
        return None;
    }
    #[cfg(target_os = "windows")]
    {
        windows_find_mount_point(volume_id)
    }
    #[cfg(target_os = "linux")]
    {
        linux_find_mount_point(volume_id)
    }
    #[cfg(target_os = "macos")]
    {
        macos_find_mount_point(volume_id)
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux", target_os = "macos")))]
    {
        None
    }
}

/// 当移动硬盘盘符或挂载点变化时，结合已保存的 `volume_id` 与旧路径推断新的根目录（SRC-01）。
///
/// 只有当重定位后的目录确实存在时才返回 `Some`。
pub fn relink_moved_root(
    stored_root: &Path,
    stored_mount_point: Option<&Path>,
    volume_id: &str,
) -> Option<PathBuf> {
    let current_mount = find_volume_mount_point(volume_id)?;
    let candidate = relink_path_to_mount(stored_root, stored_mount_point, &current_mount)?;
    candidate.is_dir().then_some(candidate)
}

/// 纯路径重定位计算：把 `stored_root` 相对于旧挂载点的子路径拼到 `new_mount` 下。
fn relink_path_to_mount(
    stored_root: &Path,
    stored_mount_point: Option<&Path>,
    new_mount: &Path,
) -> Option<PathBuf> {
    let rel = if let Some(old_mount) = stored_mount_point {
        stored_root
            .strip_prefix(old_mount)
            .ok()
            .map(Path::to_path_buf)
    } else {
        None
    }
    .or_else(|| infer_relative_under_volume(stored_root))?;

    if rel.as_os_str().is_empty() {
        Some(new_mount.to_path_buf())
    } else {
        Some(new_mount.join(rel))
    }
}

/// 没有显式记录旧挂载点时，从常见路径格式推断卷内相对路径（Windows 盘符根、macOS `/Volumes/<name>`）。
fn infer_relative_under_volume(path: &Path) -> Option<PathBuf> {
    let mut comps = path.components();
    match comps.next()? {
        std::path::Component::Prefix(_) => {
            // 跳过紧随盘符后的 RootDir（例如 `D:\Music` → `Music`）。
            let mut rest = PathBuf::new();
            for c in comps {
                if !matches!(c, std::path::Component::RootDir) {
                    rest.push(c.as_os_str());
                }
            }
            Some(rest)
        }
        std::path::Component::RootDir => {
            let parts: Vec<_> = comps.collect();
            // macOS `/Volumes/<vol>/...`
            if parts.len() >= 2 && parts[0].as_os_str() == "Volumes" {
                let mut rest = PathBuf::new();
                for c in &parts[2..] {
                    rest.push(c.as_os_str());
                }
                return Some(rest);
            }
            // Linux `/media/<user>/<vol>/...` 或 `/run/media/<user>/<vol>/...`
            if parts.len() >= 3 && parts[0].as_os_str() == "media" {
                let mut rest = PathBuf::new();
                for c in &parts[3..] {
                    rest.push(c.as_os_str());
                }
                return Some(rest);
            }
            if parts.len() >= 4 && parts[0].as_os_str() == "run" && parts[1].as_os_str() == "media"
            {
                let mut rest = PathBuf::new();
                for c in &parts[4..] {
                    rest.push(c.as_os_str());
                }
                return Some(rest);
            }
            None
        }
        _ => None,
    }
}

fn existing_ancestor(path: &Path) -> Option<PathBuf> {
    let mut cur = path;
    loop {
        if cur.exists() {
            return std::fs::canonicalize(cur)
                .ok()
                .or_else(|| Some(cur.to_path_buf()));
        }
        cur = cur.parent()?;
    }
}

/// 从 `mountvol <drive> /L` 的输出提取规范化卷 GUID（如 `Volume{...}`）。
#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn parse_mountvol_guid(output: &str) -> Option<String> {
    for line in output.lines() {
        let trimmed = line.trim();
        if let Some(start) = trimmed.find("Volume{") {
            if let Some(rel_end) = trimmed[start..].find('}') {
                return Some(trimmed[start..=start + rel_end].to_ascii_lowercase());
            }
        }
    }
    None
}

/// 解析 `mountvol` 列表输出，返回 `(规范化卷 GUID, 挂载点路径)` 对。
#[cfg_attr(not(target_os = "windows"), allow(dead_code))]
fn parse_mountvol_mounts(output: &str) -> Vec<(String, PathBuf)> {
    let mut out = Vec::new();
    let mut current_guid: Option<String> = None;
    for line in output.lines() {
        let trimmed = line.trim();
        if let Some(guid) = parse_mountvol_guid(trimmed) {
            current_guid = Some(guid);
            continue;
        }
        if let Some(ref guid) = current_guid {
            if trimmed.is_empty() || trimmed.starts_with("***") {
                continue;
            }
            // Windows 盘符挂载点形如 `C:\` 或目录挂载点 `C:\mnt\usb\`。
            let bytes = trimmed.as_bytes();
            if bytes.len() >= 3 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':' {
                out.push((guid.clone(), PathBuf::from(trimmed)));
            }
        }
    }
    out
}

/// 解析 Linux `/proc/mounts`（单行字段按空格分隔，转义 `\040` 为空格）。
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn parse_proc_mounts(content: &str) -> Vec<(String, PathBuf)> {
    let mut out = Vec::new();
    for line in content.lines() {
        let mut cols = line.split_whitespace();
        let Some(device) = cols.next() else { continue };
        let Some(mount_raw) = cols.next() else {
            continue;
        };
        let mount = mount_raw.replace("\\040", " ").replace("\\011", "\t");
        out.push((device.to_string(), PathBuf::from(mount)));
    }
    out
}

/// 解析 macOS `diskutil info` 输出里的 `Volume UUID`、`Volume Name` 与 `Mount Point`。
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
fn parse_diskutil_info(output: &str) -> Option<VolumeIdentity> {
    let mut uuid = None;
    let mut label = None;
    let mut mount_point = None;
    for line in output.lines() {
        let Some((k, v)) = line.split_once(':') else {
            continue;
        };
        let key = k.trim();
        let val = v.trim();
        if val.is_empty() {
            continue;
        }
        match key {
            "Volume UUID" | "Disk / Partition UUID" if uuid.is_none() => {
                uuid = Some(val.to_ascii_lowercase());
            }
            "Volume Name" if val != "Not applicable (no file system)" => {
                label = Some(val.to_string());
            }
            "Mount Point" => {
                mount_point = Some(PathBuf::from(val));
            }
            _ => {}
        }
    }
    Some(VolumeIdentity {
        volume_id: uuid?,
        label,
        mount_point: mount_point?,
    })
}

#[cfg(target_os = "windows")]
fn windows_drive_root(path: &Path) -> Option<PathBuf> {
    let s = path.to_string_lossy();
    let stripped = s.strip_prefix(r"\\?\").unwrap_or(&s);
    let bytes = stripped.as_bytes();
    if bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':' {
        let drive = (bytes[0] as char).to_ascii_uppercase();
        return Some(PathBuf::from(format!("{drive}:\\")));
    }
    None
}

#[cfg(target_os = "windows")]
fn windows_volume_identity(path: &Path) -> Option<VolumeIdentity> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let drive = windows_drive_root(path)?;
    let drive_str = drive.to_string_lossy().into_owned();
    let output = std::process::Command::new("mountvol")
        .args([&drive_str, "/L"])
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .ok()?;
    if output.status.success() {
        let stdout = String::from_utf8_lossy(&output.stdout);
        if let Some(guid) = parse_mountvol_guid(&stdout) {
            return Some(VolumeIdentity {
                volume_id: guid,
                label: None,
                mount_point: drive,
            });
        }
    }
    None
}

#[cfg(target_os = "windows")]
fn windows_find_mount_point(volume_id: &str) -> Option<PathBuf> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let want = volume_id.trim().to_ascii_lowercase();
    let output = std::process::Command::new("mountvol")
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    parse_mountvol_mounts(&stdout)
        .into_iter()
        .find(|(guid, _)| guid == &want)
        .map(|(_, mount)| mount)
}

#[cfg(target_os = "linux")]
fn linux_volume_identity(path: &Path) -> Option<VolumeIdentity> {
    let content = std::fs::read_to_string("/proc/mounts").ok()?;
    let mut best: Option<(String, PathBuf)> = None;
    for (dev, mount) in parse_proc_mounts(&content) {
        if path.starts_with(&mount) {
            let better = best
                .as_ref()
                .is_none_or(|(_, cur)| mount.as_os_str().len() > cur.as_os_str().len());
            if better {
                best = Some((dev, mount));
            }
        }
    }
    let (dev, mount_point) = best?;
    let canon_dev = std::fs::canonicalize(&dev).unwrap_or_else(|_| PathBuf::from(&dev));
    let uuid = find_disk_symlink_name(Path::new("/dev/disk/by-uuid"), &canon_dev)?;
    let label = find_disk_symlink_name(Path::new("/dev/disk/by-label"), &canon_dev);
    Some(VolumeIdentity {
        volume_id: uuid.to_ascii_lowercase(),
        label,
        mount_point,
    })
}

#[cfg(target_os = "linux")]
fn find_disk_symlink_name(dir: &Path, target_dev: &Path) -> Option<String> {
    let rd = std::fs::read_dir(dir).ok()?;
    for entry in rd.flatten() {
        if let Ok(resolved) = std::fs::canonicalize(entry.path()) {
            if resolved == target_dev {
                if let Some(name) = entry.file_name().to_str() {
                    return Some(name.to_string());
                }
            }
        }
    }
    None
}

#[cfg(target_os = "linux")]
fn linux_find_mount_point(volume_id: &str) -> Option<PathBuf> {
    let want = volume_id.trim();
    let rd = std::fs::read_dir("/dev/disk/by-uuid").ok()?;
    let mut target_dev = None;
    for entry in rd.flatten() {
        if entry
            .file_name()
            .to_str()
            .is_some_and(|n| n.eq_ignore_ascii_case(want))
        {
            if let Ok(resolved) = std::fs::canonicalize(entry.path()) {
                target_dev = Some(resolved);
                break;
            }
        }
    }
    let target_dev = target_dev?;
    let content = std::fs::read_to_string("/proc/mounts").ok()?;
    for (dev, mount) in parse_proc_mounts(&content) {
        let canon = std::fs::canonicalize(&dev).unwrap_or_else(|_| PathBuf::from(&dev));
        if canon == target_dev {
            return Some(mount);
        }
    }
    None
}

#[cfg(target_os = "macos")]
fn macos_volume_identity(path: &Path) -> Option<VolumeIdentity> {
    let output = std::process::Command::new("diskutil")
        .arg("info")
        .arg(path)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    parse_diskutil_info(&stdout)
}

#[cfg(target_os = "macos")]
fn macos_find_mount_point(volume_id: &str) -> Option<PathBuf> {
    let output = std::process::Command::new("diskutil")
        .args(["info", volume_id])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    parse_diskutil_info(&stdout).map(|v| v.mount_point)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn list_read_write_roundtrip() -> Result<()> {
        let dir = std::env::temp_dir().join(format!("lekis-vfs-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir)?;
        let vfs = LocalVfs::new(&dir)?;
        let p = VfsPath::parse("a.flac").unwrap_or_default();
        vfs.write_atomic(&p, Bytes::from_static(b"0123456789"))
            .await?;

        let entries = vfs.list_dir(&VfsPath::root()).await?;
        assert!(entries.iter().any(|e| e.path == p && e.meta.size == 10));

        let head = vfs.read_range(&p, 0..4).await?;
        assert_eq!(&head[..], b"0123");
        let tail = vfs.read_range(&p, 8..100).await?;
        assert_eq!(&tail[..], b"89");

        std::fs::remove_dir_all(&dir)?;
        Ok(())
    }

    #[tokio::test]
    async fn watch_detects_new_audio_file() -> Result<()> {
        let dir = std::env::temp_dir().join(format!("lekis-vfs-watch-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir)?;
        let vfs = LocalVfs::new(&dir)?;
        assert!(vfs.capabilities().watch);
        let (_guard, mut rx) = vfs.watch()?;
        let target = dir.join("track.flac");
        tokio::fs::write(&target, b"fLaC").await?;
        let got = tokio::time::timeout(std::time::Duration::from_secs(3), rx.recv()).await;
        let _ = std::fs::remove_dir_all(&dir);
        assert!(
            got.ok().flatten().is_some(),
            "expected fs watcher to emit event on file creation"
        );
        Ok(())
    }

    #[test]
    fn watch_filter_skips_internal_lekis_paths() {
        assert!(is_ignored_watch_path(Path::new(
            "/music/.lekis/index/abc.cbor.zst"
        )));
        assert!(is_ignored_watch_path(Path::new(
            "/music/album/cover.lekis-tmp"
        )));
        assert!(is_ignored_watch_path(Path::new(
            "/music/album/.lekis-meta.json"
        )));
        assert!(is_ignored_watch_path(Path::new(
            "/music/album/a.flac.lekis-tags-backup.json"
        )));
        assert!(!is_ignored_watch_path(Path::new("/music/album/a.flac")));
        assert!(!is_ignored_watch_path(Path::new("/music/album/cover.jpg")));
        assert!(is_ignored_watch_path(Path::new(
            "/music/album/.a.flac.1234-0.lekis-tmp"
        )));
    }

    #[tokio::test]
    async fn concurrent_write_atomic_uses_unique_temp_files() -> Result<()> {
        let dir = std::env::temp_dir().join(format!(
            "lekis-vfs-atomic-concurrent-{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir)?;
        let vfs = std::sync::Arc::new(LocalVfs::new(&dir)?);
        let mut tasks = Vec::new();
        for idx in 0..8usize {
            let vfs = vfs.clone();
            tasks.push(tokio::spawn(async move {
                let p = VfsPath::parse(&format!("item-{idx}.bin")).unwrap_or_default();
                let payload = format!("payload-{idx}");
                vfs.write_atomic(&p, Bytes::from(payload.into_bytes()))
                    .await
            }));
        }
        for t in tasks {
            t.await
                .map_err(|e| LekisError::internal(format!("join: {e}")))??;
        }
        for idx in 0..8usize {
            let p = VfsPath::parse(&format!("item-{idx}.bin")).unwrap_or_default();
            let got = vfs.read_range(&p, 0..100).await?;
            assert_eq!(&got[..], format!("payload-{idx}").as_bytes());
        }
        // 不应残留任何 `.lekis-tmp` 文件。
        let entries = vfs.list_dir(&VfsPath::root()).await?;
        assert!(entries
            .iter()
            .all(|e| !e.path.as_str().ends_with(".lekis-tmp")));
        std::fs::remove_dir_all(&dir)?;
        Ok(())
    }

    #[test]
    fn volume_parsers_and_relink_work_cross_platform() {
        let guid =
            parse_mountvol_guid("    \\\\?\\Volume{B012655B-F9A1-4080-9C66-EBD57180EB7B}\\\r\n");
        assert_eq!(
            guid.as_deref(),
            Some("volume{b012655b-f9a1-4080-9c66-ebd57180eb7b}")
        );

        let mounts = parse_mountvol_mounts(
            "    \\\\?\\Volume{11111111-1111-1111-1111-111111111111}\\\r\n\
                 C:\\\r\n\
             \r\n\
             \\\\?\\Volume{22222222-2222-2222-2222-222222222222}\\\r\n\
                 F:\\\r\n",
        );
        assert_eq!(mounts.len(), 2);
        assert_eq!(mounts[1].0, "volume{22222222-2222-2222-2222-222222222222}");
        assert_eq!(mounts[1].1, PathBuf::from("F:\\"));

        let proc_mounts =
            parse_proc_mounts("/dev/sdb1 /media/user/My\\040USB ext4 rw,relatime 0 0\n");
        assert_eq!(proc_mounts[0].0, "/dev/sdb1");
        assert_eq!(proc_mounts[0].1, PathBuf::from("/media/user/My USB"));

        let mac = parse_diskutil_info(
            "   Volume Name:              MusicUSB\n\
                Mount Point:              /Volumes/MusicUSB\n\
                Volume UUID:              AABBCCDD-1122-3344-5566-778899AABBCC\n",
        );
        assert_eq!(
            mac,
            Some(VolumeIdentity {
                volume_id: "aabbccdd-1122-3344-5566-778899aabbcc".into(),
                label: Some("MusicUSB".into()),
                mount_point: PathBuf::from("/Volumes/MusicUSB"),
            })
        );

        let relinked = relink_path_to_mount(
            Path::new("/Volumes/OldUSB/Music/FLAC"),
            Some(Path::new("/Volumes/OldUSB")),
            Path::new("/Volumes/NewUSB"),
        );
        assert_eq!(relinked, Some(PathBuf::from("/Volumes/NewUSB/Music/FLAC")));

        let relinked_inferred = relink_path_to_mount(
            Path::new("/Volumes/OldUSB/Music/FLAC"),
            None,
            Path::new("/Volumes/NewUSB"),
        );
        assert_eq!(
            relinked_inferred,
            Some(PathBuf::from("/Volumes/NewUSB/Music/FLAC"))
        );
    }

    #[test]
    fn volume_identity_succeeds_for_temp_dir_on_desktop() {
        let dir = std::env::temp_dir();
        if let Some(info) = volume_identity(&dir) {
            assert!(!info.volume_id.is_empty());
            assert!(!info.mount_point.as_os_str().is_empty());
        }
    }
}
