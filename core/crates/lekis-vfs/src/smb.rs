//! SMB 2/3（SRC-02）。
//!
//! 基于纯 Rust 的 `smb2` crate（`#![forbid(unsafe_code)]`，不依赖 libsmb2 / Samba 的 C 库），
//! 支持 NTLMv2、SMB3 签名与加密（协商成功时自动加密）、访客会话。
//!
//! 设计要点：
//! - **连接是惰性的**：[`open()`](crate::open) 的签名是同步的，真正握手推迟到第一次
//!   操作。第一次调用如果连不上，错误会被记住并缓存吗？——**不会**，失败就丢弃会话，
//!   下次操作重新连（NAS 重启后无需重启整个音源）。
//! - **`smb2` 的句柄模型**：读文件返回 [`smb2::FileReader`]，它是 `'static` 的预读句柄，
//!   `read_at(offset, len)` 是 pread 语义，且**超过服务器协商的 MaxReadSize 会自动分块**
//!   （`smb2` 内部按 `fundable_chunk(max_read)` 拆包并重组），所以这里不用自己分块。
//! - **路径**：`VfsPath` 用 `/` 分隔，`smb2` 也**只**用 `/` 分隔（`\` 是普通名字字符，
//!   crate 内部映射到 Unicode 私用区），所以两边可以直接对应；share 根的路径是空串。
//! - **凭据**：密码只交给 `smb2` 的 `ClientConfig`，**不出现在日志、错误消息或 URL 里**
//!   （`SmbTarget` 保存的地址已经剥掉 userinfo）。

use crate::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
use async_trait::async_trait;
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, Result, SourceKind};
use std::ops::Range;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::UNIX_EPOCH;
use tokio::sync::{mpsc, Mutex};

/// 默认 SMB 端口。
const DEFAULT_PORT: u16 = 445;

/// 顺序读取复用的 `FileReader` 句柄缓存上限。
const READER_CACHE_CAPACITY: usize = 8;

/// 单调递增计数器，用于为 `write_atomic` 生成唯一临时名。
static SMB_TMP_SEQ: AtomicU64 = AtomicU64::new(0);

/// SMB2 `CHANGE_NOTIFY` 目录监听句柄：drop 时自动中止监听任务并关闭远端句柄。
pub struct SmbFolderWatcher {
    task: tokio::task::JoinHandle<()>,
}

impl Drop for SmbFolderWatcher {
    fn drop(&mut self) {
        self.task.abort();
    }
}

/// `smb://[user[:pass@]host[:port]/share/path` 解析结果。
///
/// 刻意不实现 `Debug`：里面带密码，避免哪天被 `?target` 打进日志
/// （和 `SftpTarget` / `NfsTarget` 保持一致）。
#[derive(Clone, PartialEq, Eq)]
struct SmbTarget {
    /// `host:port`（已剥掉 userinfo）。
    addr: String,
    /// 用户名（percent 解码后）。
    user: String,
    /// URL userinfo 里的密码（percent 解码后）。
    password: Option<String>,
    /// 共享名（第一段路径）。
    share: String,
    /// 共享内的根路径（`/` 分隔、无首尾 `/`，可能是空串）。
    root: String,
}

/// 已建立的 SMB 会话。
///
/// `Tree` 包在 `Arc` 中、`Connection` 本身是 `Arc` 支撑的轻量多路复用句柄，
/// 拿到 `Arc<SmbSession>` 后即可立即释放互斥锁，并发执行目录列举 / `stat` / 读取，
/// 消除单锁队头阻塞。
struct SmbSession {
    /// 保活客户端（含底层自动重连 reviver）。
    _client: smb2::SmbClient,
    /// 共享树句柄。
    tree: Arc<smb2::Tree>,
    /// 多路复用连接句柄（克隆廉价）。
    conn: smb2::client::Connection,
    /// 会话代次，用于安全失效（避免误清已被其它并发任务重建的新会话）。
    generation: u64,
}

/// 缓存的顺序读文件句柄。
struct CachedReader {
    /// 远端路径（share 内）。
    path: String,
    /// 归属会话代次。
    generation: u64,
    /// 可并发 `read_at` 的读句柄。
    reader: Arc<smb2::FileReader>,
}

/// SMB 文件系统。
pub struct SmbVfs {
    /// 解析后的目标（不含凭据的 URL 部分 + 用户名 + 密码）。
    target: SmbTarget,
    /// 密码（来自 `open()` 参数优先）。
    password: String,
    /// 懒惰建立的共享会话（仅在连接 / 失效时短时加锁，网络 I/O 全在锁外并发执行）。
    session: Mutex<Option<Arc<SmbSession>>>,
    /// 会话代次生成器。
    next_gen: AtomicU64,
    /// 顺序读句柄 LRU 缓存（减少连续 `read_range` 反复 CREATE/CLOSE 往返）。
    readers: Mutex<Vec<CachedReader>>,
}

impl SmbVfs {
    /// 连接 `smb://[user[:pass@]host[:port]/share[/path]`。
    ///
    /// 只做参数解析，不发网络请求（真正连接推迟到第一次读写）。
    pub fn connect(url: &str, password: Option<String>) -> Result<Self> {
        let target = parse_smb_url(url)?;
        let password = password
            .filter(|p| !p.is_empty())
            .or_else(|| target.password.clone())
            .unwrap_or_default();
        tracing::debug!(
            target: "vfs::smb",
            addr = %target.addr,
            share = %target.share,
            root = %target.root,
            user = %target.user,
            "SMB 源已配置（密码不记录）"
        );
        Ok(Self {
            target,
            password,
            session: Mutex::new(None),
            next_gen: AtomicU64::new(1),
            readers: Mutex::new(Vec::new()),
        })
    }

    /// 远端绝对路径（share 内、`/` 分隔）。根目录是 `""`。
    fn remote_path(&self, path: &VfsPath) -> Result<String> {
        if self.target.root.is_empty() {
            return Ok(path.as_str().to_string());
        }
        if path.is_root() {
            Ok(self.target.root.clone())
        } else {
            Ok(format!("{}/{}", self.target.root, path.as_str()))
        }
    }

    /// 取得当前会话，没有则建立新会话。拿到 `Arc<SmbSession>` 后即刻释放锁。
    async fn get_or_connect(&self) -> Result<Arc<SmbSession>> {
        let mut guard = self.session.lock().await;
        if let Some(existing) = guard.as_ref() {
            return Ok(Arc::clone(existing));
        }
        tracing::debug!(target: "vfs::smb", addr = %self.target.addr, "建立 SMB 会话");
        let config = smb2::ClientConfig {
            addr: self.target.addr.clone(),
            username: self.target.user.clone(),
            password: self.password.clone(),
            auto_reconnect: true,
            ..smb2::ClientConfig::default()
        };
        let mut client = smb2::SmbClient::connect(config)
            .await
            .map_err(smb_auth_err)?;
        let tree = client
            .connect_share(&self.target.share)
            .await
            .map_err(smb_auth_err)?;
        let conn = client.connection_for(&tree).map_err(smb_auth_err)?;
        let generation = self.next_gen.fetch_add(1, Ordering::Relaxed);
        let session = Arc::new(SmbSession {
            _client: client,
            tree: Arc::new(tree),
            conn,
            generation,
        });
        *guard = Some(Arc::clone(&session));
        Ok(session)
    }

    /// 传输/会话异常时清空死会话与关联读句柄（仅在代次匹配时清理，避免误清已重建的新会话）。
    async fn invalidate_session(&self, generation: u64) {
        {
            let mut guard = self.session.lock().await;
            if guard.as_ref().is_some_and(|s| s.generation == generation) {
                *guard = None;
            }
        }
        let mut readers = self.readers.lock().await;
        readers.retain(|entry| entry.generation != generation);
    }

    /// 淘汰指定路径的缓存读句柄（写/删前调用，避免触发 `STATUS_SHARING_VIOLATION`）。
    async fn evict_reader(&self, remote: &str) {
        let removed: Vec<Arc<smb2::FileReader>> = {
            let mut readers = self.readers.lock().await;
            let mut evicted = Vec::new();
            let mut idx = 0;
            while idx < readers.len() {
                if readers[idx].path == remote {
                    evicted.push(readers.remove(idx).reader);
                } else {
                    idx += 1;
                }
            }
            evicted
        };
        // 若没有其它并发读在使用，句柄会在 drop 时关闭。
        drop(removed);
    }

    /// 获取或打开缓存的 `FileReader`（打开和读取都在会话锁外执行）。
    async fn get_or_open_reader(
        &self,
        session: &Arc<SmbSession>,
        remote: &str,
    ) -> smb2::Result<Arc<smb2::FileReader>> {
        {
            let mut readers = self.readers.lock().await;
            if let Some(pos) = readers
                .iter()
                .position(|r| r.path == remote && r.generation == session.generation)
            {
                let entry = readers.remove(pos);
                if entry.reader.is_current() {
                    let reader = Arc::clone(&entry.reader);
                    readers.push(entry);
                    return Ok(reader);
                }
            }
        }

        let reader = Arc::new(
            session
                .tree
                .open_file_reader(session.conn.clone(), remote)
                .await?,
        );
        {
            let mut readers = self.readers.lock().await;
            // 替换旧条目（若有）并按 LRU 保持容量上限。
            readers.retain(|r| !(r.path == remote && r.generation == session.generation));
            if readers.len() >= READER_CACHE_CAPACITY {
                readers.remove(0);
            }
            readers.push(CachedReader {
                path: remote.to_string(),
                generation: session.generation,
                reader: Arc::clone(&reader),
            });
        }
        Ok(reader)
    }

    /// 在锁外并发执行 SMB 操作；遇到传输 / 会话失效时自动清理死会话。
    ///
    /// 当 `idempotent` 为真时，会干净地重连一次并重试；非幂等写操作只清理死会话不盲目重放。
    async fn with_session<T, F>(&self, idempotent: bool, mut f: F) -> Result<T>
    where
        F: FnMut(Arc<SmbSession>) -> futures_util::future::BoxFuture<'static, smb2::Result<T>>,
    {
        let session = self.get_or_connect().await?;
        match f(Arc::clone(&session)).await {
            Ok(value) => Ok(value),
            Err(err) if is_smb_transport_error(&err) => {
                tracing::debug!(
                    target: "vfs::smb",
                    addr = %self.target.addr,
                    kind = ?err.kind(),
                    idempotent,
                    "SMB 会话异常，清理死会话"
                );
                self.invalidate_session(session.generation).await;
                if !idempotent {
                    return Err(smb_err(err));
                }
                let fresh = self.get_or_connect().await?;
                match f(Arc::clone(&fresh)).await {
                    Ok(value) => Ok(value),
                    Err(retry_err) => {
                        if is_smb_transport_error(&retry_err) {
                            self.invalidate_session(fresh.generation).await;
                        }
                        Err(smb_err(retry_err))
                    }
                }
            }
            Err(err) => Err(smb_err(err)),
        }
    }

    /// 通过 SMB2 `CHANGE_NOTIFY` 递归监听共享根目录下的文件变更。
    ///
    /// 返回的 [`SmbFolderWatcher`] 在 drop 时自动取消监听；当服务器上报缓冲区溢出
    /// (`STATUS_NOTIFY_ENUM_DIR`) 时会推送根目录路径，提示上层执行一次增量扫描。
    pub async fn watch(&self) -> Result<(SmbFolderWatcher, mpsc::UnboundedReceiver<Vec<VfsPath>>)> {
        let session = self.get_or_connect().await?;
        let mut conn = session.conn.clone();
        let watch_root = self.target.root.clone();
        let mut watcher = session
            .tree
            .watch(&mut conn, &watch_root, true)
            .await
            .map_err(smb_err)?;
        let (tx, rx) = mpsc::unbounded_channel();
        let addr = self.target.addr.clone();
        let task = tokio::spawn(async move {
            loop {
                match watcher.next_events().await {
                    Ok(events) => {
                        let paths: Vec<VfsPath> = events
                            .into_iter()
                            .filter_map(|ev| VfsPath::parse(&ev.filename))
                            .filter(|p| !is_ignored_smb_watch_path(p))
                            .collect();
                        if !paths.is_empty() && tx.send(paths).is_err() {
                            break;
                        }
                    }
                    Err(smb2::Error::Protocol { status, .. })
                        if status == smb2::types::status::NtStatus::NOTIFY_ENUM_DIR =>
                    {
                        // 变更数量超过单次缓冲区上限：发根目录通知上层全量比对。
                        if tx.send(vec![VfsPath::root()]).is_err() {
                            break;
                        }
                    }
                    Err(err) => {
                        tracing::debug!(
                            target: "vfs::smb::watch",
                            addr = %addr,
                            error = %err,
                            "SMB CHANGE_NOTIFY 监听结束"
                        );
                        break;
                    }
                }
            }
            let _ = watcher.close().await;
        });
        Ok((SmbFolderWatcher { task }, rx))
    }
}

/// 忽略 SMB 监听里的内部临时路径（与本地监听保持一致）。
fn is_ignored_smb_watch_path(path: &VfsPath) -> bool {
    for seg in path.as_str().split('/') {
        if seg == ".lekis"
            || seg == "@eaDir"
            || seg == ".lekis-meta.json"
            || seg.ends_with(".lekis-tmp")
            || seg.ends_with(".lekis-tags-backup.json")
        {
            return true;
        }
    }
    false
}

/// 判断一个 `smb2::Error` 是否属于连接/会话失效（需要清理死会话并可触发幂等重试）。
fn is_smb_transport_error(err: &smb2::Error) -> bool {
    matches!(
        err.kind(),
        smb2::ErrorKind::ConnectionLost
            | smb2::ErrorKind::TimedOut
            | smb2::ErrorKind::SessionExpired
            | smb2::ErrorKind::Io
    ) || matches!(
        err,
        smb2::Error::Protocol { status, .. }
            if matches!(
                *status,
                smb2::types::status::NtStatus::USER_SESSION_DELETED
                    | smb2::types::status::NtStatus::NETWORK_SESSION_EXPIRED
                    | smb2::types::status::NtStatus::NETWORK_NAME_DELETED
                    | smb2::types::status::NtStatus::FILE_CLOSED
            )
    )
}

#[async_trait]
impl Vfs for SmbVfs {
    fn kind(&self) -> SourceKind {
        SourceKind::Smb
    }

    fn capabilities(&self) -> VfsCapabilities {
        VfsCapabilities {
            writable: true,
            watch: true,
            // NTFS / Samba 的目录 mtime 在增删条目时会更新，可以用于增量扫描剪枝。
            reliable_dir_mtime: true,
            suggested_concurrency: 8,
        }
    }

    async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
        let remote = self.remote_path(dir)?;
        let entries = self
            .with_session(true, move |session| {
                let remote = remote.clone();
                Box::pin(async move {
                    let mut conn = session.conn.clone();
                    session.tree.list_directory(&mut conn, &remote).await
                })
            })
            .await?;
        let mut out = Vec::with_capacity(entries.len());
        for entry in entries {
            // 跳过 `.` / `..` / 空名或包含路径分隔符的异常远程条目。
            let Some(path) = dir.try_join(&entry.name) else {
                continue;
            };
            out.push(DirEntry {
                path,
                meta: FileMeta {
                    kind: if entry.is_directory {
                        EntryKind::Dir
                    } else {
                        EntryKind::File
                    },
                    size: if entry.is_directory { 0 } else { entry.size },
                    mtime_ms: filetime_ms(entry.modified),
                },
            });
        }
        Ok(out)
    }

    async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
        let remote = self.remote_path(path)?;
        let info = self
            .with_session(true, move |session| {
                let remote = remote.clone();
                Box::pin(async move {
                    let mut conn = session.conn.clone();
                    session.tree.stat(&mut conn, &remote).await
                })
            })
            .await?;
        Ok(FileMeta {
            kind: if info.is_directory {
                EntryKind::Dir
            } else {
                EntryKind::File
            },
            size: if info.is_directory { 0 } else { info.size },
            mtime_ms: filetime_ms(info.modified),
        })
    }

    async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
        if range.end < range.start {
            return Err(LekisError::invalid("smb: 读取范围 end < start"));
        }
        let want = range.end - range.start;
        if want == 0 {
            return Ok(Bytes::new());
        }
        let remote = self.remote_path(path)?;
        let session = self.get_or_connect().await?;
        let first_attempt: smb2::Result<Vec<u8>> = async {
            let reader = self.get_or_open_reader(&session, &remote).await?;
            reader.read_at(range.start, want).await
        }
        .await;

        match first_attempt {
            Ok(data) => Ok(Bytes::from(data)),
            Err(err) => {
                // 任何读取错误先清掉缓存句柄（句柄失效 / 文件被替换）。
                self.evict_reader(&remote).await;
                let stale_or_transport = is_smb_transport_error(&err)
                    || matches!(err.kind(), smb2::ErrorKind::FileChanged);
                if !stale_or_transport {
                    return Err(smb_err(err));
                }
                if is_smb_transport_error(&err) {
                    self.invalidate_session(session.generation).await;
                }
                let fresh = self.get_or_connect().await?;
                let reader = match self.get_or_open_reader(&fresh, &remote).await {
                    Ok(r) => r,
                    Err(e) => {
                        if is_smb_transport_error(&e) {
                            self.invalidate_session(fresh.generation).await;
                        }
                        return Err(smb_err(e));
                    }
                };
                match reader.read_at(range.start, want).await {
                    Ok(data) => Ok(Bytes::from(data)),
                    Err(retry_err) => {
                        self.evict_reader(&remote).await;
                        if is_smb_transport_error(&retry_err) {
                            self.invalidate_session(fresh.generation).await;
                        }
                        Err(smb_err(retry_err))
                    }
                }
            }
        }
    }

    async fn write_atomic(&self, path: &VfsPath, data: Bytes) -> Result<()> {
        if path.is_root() {
            return Err(LekisError::invalid("smb: 不能把文件写到共享根目录"));
        }
        let seq = SMB_TMP_SEQ.fetch_add(1, Ordering::Relaxed);
        let tmp_path = VfsPath::parse(&format!(
            "{}.{}-{seq}.lekis-tmp",
            path.as_str(),
            std::process::id()
        ))
        .ok_or_else(|| LekisError::invalid("smb: 临时文件路径非法"))?;
        let remote = self.remote_path(path)?;
        let tmp_remote = self.remote_path(&tmp_path)?;
        // 写入前释放该路径可能残留的缓存读句柄，避免重命名遇到共享冲突。
        self.evict_reader(&remote).await;
        let payload = Arc::new(data.to_vec());

        self.with_session(false, move |session| {
            let remote = remote.clone();
            let tmp_remote = tmp_remote.clone();
            let payload = Arc::clone(&payload);
            Box::pin(async move {
                let mut conn = session.conn.clone();
                // 先整块写临时文件（crate 内部按 MaxWriteSize 自动分包），再原子改名覆盖。
                if let Err(e) = session
                    .tree
                    .write_file(&mut conn, &tmp_remote, &payload)
                    .await
                {
                    let _ = session.tree.delete_file(&mut conn, &tmp_remote).await;
                    return Err(e);
                }
                if let Err(e) = session
                    .tree
                    .rename_with(
                        &mut conn,
                        &tmp_remote,
                        &remote,
                        smb2::RenameOptions::new().replace_if_exists(true),
                    )
                    .await
                {
                    let _ = session.tree.delete_file(&mut conn, &tmp_remote).await;
                    return Err(e);
                }
                Ok(())
            })
        })
        .await
    }

    async fn delete_file(&self, path: &VfsPath) -> Result<()> {
        if path.is_root() {
            return Err(LekisError::invalid("smb: 不能删除共享根目录"));
        }
        let remote = self.remote_path(path)?;
        self.evict_reader(&remote).await;
        self.with_session(false, move |session| {
            let remote = remote.clone();
            Box::pin(async move {
                let mut conn = session.conn.clone();
                match session.tree.delete_file(&mut conn, &remote).await {
                    Ok(()) => Ok(()),
                    Err(e) if e.kind() == smb2::ErrorKind::NotFound => Ok(()),
                    Err(e) => Err(e),
                }
            })
        })
        .await
    }

    async fn create_dir_all(&self, dir: &VfsPath) -> Result<()> {
        if dir.is_root() {
            return Ok(());
        }
        let mut prefix = VfsPath::root();
        let mut remotes = Vec::new();
        for part in dir.as_str().split('/') {
            prefix = prefix.join(part);
            remotes.push(self.remote_path(&prefix)?);
        }
        let remotes = Arc::new(remotes);
        self.with_session(true, move |session| {
            let remotes = Arc::clone(&remotes);
            Box::pin(async move {
                let mut conn = session.conn.clone();
                for remote in remotes.iter() {
                    match session.tree.create_directory(&mut conn, remote).await {
                        Ok(()) => {}
                        // 已存在：MKCOL 语义，当成功。
                        Err(e) if e.kind() == smb2::ErrorKind::AlreadyExists => {}
                        Err(e) => return Err(e),
                    }
                }
                Ok(())
            })
        })
        .await
    }
}

/// `FileTime`（100ns since 1601）→ Unix 毫秒。
fn filetime_ms(time: smb2::pack::FileTime) -> i64 {
    time.to_system_time()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| i64::try_from(d.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0)
}

/// `smb2::Error` → [`LekisError`]。
///
/// `smb2` 的错误消息只含 `addr`/路径/状态码，不含密码，可以安全带出。
fn smb_err(err: smb2::Error) -> LekisError {
    /// NTSTATUS `STATUS_MEDIA_WRITE_PROTECTED`（只读 SMB 共享常返回此状态，smb2 将其归为 `Other`）。
    const STATUS_MEDIA_WRITE_PROTECTED: u32 = 0xC000_00A2;
    let code = if err
        .status()
        .is_some_and(|s| s.0 == STATUS_MEDIA_WRITE_PROTECTED)
    {
        ErrorCode::PermissionDenied
    } else {
        match err.kind() {
            smb2::ErrorKind::NotFound => ErrorCode::NotFound,
            smb2::ErrorKind::AccessDenied => ErrorCode::PermissionDenied,
            smb2::ErrorKind::AuthRequired
            | smb2::ErrorKind::SigningRequired
            | smb2::ErrorKind::GuestSessionRefused => ErrorCode::Auth,
            smb2::ErrorKind::Unsupported => ErrorCode::Unsupported,
            smb2::ErrorKind::TimedOut
            | smb2::ErrorKind::ConnectionLost
            | smb2::ErrorKind::SessionExpired => ErrorCode::Network,
            smb2::ErrorKind::Cancelled => ErrorCode::Cancelled,
            smb2::ErrorKind::AlreadyExists
            | smb2::ErrorKind::IsADirectory
            | smb2::ErrorKind::NotADirectory
            | smb2::ErrorKind::InvalidName
            | smb2::ErrorKind::InvalidData => ErrorCode::InvalidArgument,
            smb2::ErrorKind::TooLarge => ErrorCode::InvalidArgument,
            smb2::ErrorKind::DiskFull | smb2::ErrorKind::SharingViolation => ErrorCode::Io,
            _ => ErrorCode::Io,
        }
    };
    LekisError::new(code, format!("smb: {err}"))
}

/// 连接阶段的错误：`smb2` 把认证失败也报成普通错误，这里按「连接 / 认证」区分。
fn smb_auth_err(err: smb2::Error) -> LekisError {
    let mut mapped = smb_err(err);
    if mapped.code == ErrorCode::Io {
        // 连不上或共享不存在时统一按网络错误处理，便于上层提示「检查地址」。
        mapped.code = ErrorCode::Network;
    }
    mapped
}

/// `smb://[user[:pass@]host[:port][/...]` 里和服务器有关的部分。
/// 同上：带密码，不实现 `Debug`。
#[derive(Clone, PartialEq, Eq)]
struct SmbServer {
    /// `host:port`（已剥掉 userinfo）。
    addr: String,
    /// 用户名（percent 解码后）。
    user: String,
    /// URL userinfo 里的密码（percent 解码后）。
    password: Option<String>,
    /// percent 解码后的路径（去掉首尾 `/`），可能是空串。
    path: String,
}

/// 解析主机 / 端口 / userinfo，不要求带共享名。
fn parse_smb_server(url: &str) -> Result<SmbServer> {
    if !url.starts_with("smb://") {
        return Err(LekisError::invalid("SMB address must start with smb://"));
    }
    let parsed =
        url::Url::parse(url).map_err(|e| LekisError::invalid(format!("SMB 地址不合法: {e}")))?;
    let host = parsed
        .host_str()
        .filter(|h| !h.is_empty())
        .ok_or_else(|| LekisError::invalid("SMB 地址缺少主机名"))?;
    let host = match parsed.host() {
        // IPv6 字面量要带方括号才能拼成 host:port。
        Some(url::Host::Ipv6(v6)) => format!("[{v6}]"),
        _ => host.to_string(),
    };
    let port = parsed.port().unwrap_or(DEFAULT_PORT);

    // `url::Url` 会把 `..` 规范化掉，所以要在**原始字符串**上先拒绝它。
    if raw_path_segments(url).any(|seg| seg == "..") {
        return Err(LekisError::invalid("SMB 地址里的路径包含 ..，已拒绝"));
    }

    // `Url::path()` 返回的是未解码的 path，中文 / 空格要先 percent 解码。
    let path = percent_decode(parsed.path());
    Ok(SmbServer {
        addr: format!("{host}:{port}"),
        user: percent_decode(parsed.username()),
        password: parsed.password().map(percent_decode),
        path: path.trim_matches('/').to_string(),
    })
}

/// 解析 `smb://[user[:pass@]host[:port]/share[/path]`。
///
/// 凭据（userinfo）会被单独摘出来，**不留在地址字符串里**，避免被日志打出去。
fn parse_smb_url(url: &str) -> Result<SmbTarget> {
    let server = parse_smb_server(url)?;
    let (share, root) = match server.path.split_once('/') {
        Some((share, rest)) => (share, rest.trim_matches('/').to_string()),
        None => (server.path.as_str(), String::new()),
    };
    if share.is_empty() {
        return Err(LekisError::invalid(
            "SMB 地址必须带共享名：smb://host/share",
        ));
    }
    // 规范化 root：去掉 `.` 和空段。
    let root = if root.is_empty() {
        String::new()
    } else {
        VfsPath::parse(&root)
            .ok_or_else(|| LekisError::invalid("SMB 地址里的路径不合法"))?
            .as_str()
            .to_string()
    };

    Ok(SmbTarget {
        share: share.to_string(),
        root,
        addr: server.addr,
        user: server.user,
        password: server.password,
    })
}

/// 列出服务器上的磁盘共享（srvsvc `NetShareEnumAll`，经 `IPC$` 命名管道）。
///
/// `url` 只用主机、端口和 userinfo（`smb://nas` 即可）；`password` 优先于 URL 里的密码。
/// 用户名为空时按访客登录。管理共享（`C$`、`IPC$` 这类以 `$` 结尾的）不返回。
pub async fn list_shares(url: &str, password: Option<String>) -> Result<Vec<crate::ShareInfo>> {
    let server = parse_smb_server(url)?;
    let password = password
        .filter(|p| !p.is_empty())
        .or(server.password)
        .unwrap_or_default();
    tracing::debug!(target: "vfs::smb", addr = %server.addr, "枚举 SMB 共享");
    let mut client = smb2::connect(&server.addr, &server.user, &password)
        .await
        .map_err(smb_auth_err)?;
    let shares = client.list_shares().await.map_err(smb_err)?;
    Ok(shares
        .into_iter()
        .filter(|s| !s.name.is_empty() && !s.name.ends_with('$'))
        .map(|s| crate::ShareInfo {
            name: s.name,
            comment: s.comment,
        })
        .collect())
}

/// 取原始 URL 字符串里 path 部分的各段（**不经过 `url::Url` 规范化**）。
///
/// `url::Url` 会把 `a/../b` 折叠成 `b`，这样 `..` 就被吃掉了；这里在原始
/// 字符串上先看一遍，越界路径才能被拒。
fn raw_path_segments(url: &str) -> impl Iterator<Item = &str> {
    let after_scheme = url.split_once("://").map_or(url, |(_, rest)| rest);
    let path = match after_scheme.find('/') {
        Some(idx) => &after_scheme[idx..],
        None => "",
    };
    path.split('/').filter(|seg| !seg.is_empty())
}

/// percent 解码（失败时原样返回，不丢字符）。
fn percent_decode(input: &str) -> String {
    percent_encoding::percent_decode_str(input)
        .decode_utf8()
        .map(|c| c.into_owned())
        .unwrap_or_else(|_| input.to_string())
}

#[cfg(test)]
mod tests {
    // 测试里允许 unwrap/expect/panic：失败信息比返回 Result 更直观。
    #![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

    use super::*;

    #[test]
    fn parses_minimal_url() {
        let target = parse_smb_url("smb://nas/music").expect("应能解析");
        assert_eq!(target.addr, "nas:445");
        assert_eq!(target.share, "music");
        assert_eq!(target.root, "");
        assert_eq!(target.user, "");
        assert!(target.password.is_none());
    }

    #[test]
    fn parses_user_port_and_path() {
        let target =
            parse_smb_url("smb://david:pw@nas.local:1445/music/FLAC/SACD").expect("应能解析");
        assert_eq!(target.addr, "nas.local:1445");
        assert_eq!(target.user, "david");
        assert_eq!(target.password.as_deref(), Some("pw"));
        assert_eq!(target.share, "music");
        assert_eq!(target.root, "FLAC/SACD");
    }

    #[test]
    fn parses_percent_encoded_user_and_path() {
        let target =
            parse_smb_url("smb://a%40b:p%20w@nas/share/%E9%9F%B3%E4%B9%90").expect("应能解析");
        assert_eq!(target.user, "a@b");
        assert_eq!(target.password.as_deref(), Some("p w"));
        assert_eq!(target.root, "音乐");
    }

    #[test]
    fn parses_ipv6_host() {
        let target = parse_smb_url("smb://[fe80::1]:445/share/a").expect("应能解析");
        assert_eq!(target.addr, "[fe80::1]:445");
        assert_eq!(target.share, "share");
        assert_eq!(target.root, "a");
    }

    #[test]
    fn rejects_bad_urls() {
        assert!(parse_smb_url("http://nas/share").is_err());
        assert!(parse_smb_url("smb://nas").is_err(), "缺少共享名要报错");
        assert!(parse_smb_url("smb://nas/").is_err());
        assert!(parse_smb_url("smb:///share").is_err(), "缺少主机名要报错");
        assert!(parse_smb_url("smb://nas/share/../etc").is_err());
    }

    #[test]
    fn server_part_parses_without_share() {
        let server = parse_smb_server("smb://bob@nas.local:1445").expect("应能解析");
        assert_eq!(server.addr, "nas.local:1445");
        assert_eq!(server.user, "bob");
        assert_eq!(server.path, "");
        let server = parse_smb_server("smb://nas/").expect("应能解析");
        assert_eq!(server.addr, "nas:445");
        assert!(parse_smb_server("smb://nas/a/../b").is_err());
        assert!(parse_smb_server("http://nas").is_err());
    }

    #[test]
    fn root_path_is_normalized() {
        let target = parse_smb_url("smb://nas/share//Music/./Rock/").expect("应能解析");
        assert_eq!(target.root, "Music/Rock");
    }

    #[test]
    fn addr_never_contains_credentials() {
        let target = parse_smb_url("smb://bob:hunter2@nas/share").expect("应能解析");
        assert!(!target.addr.contains("bob"));
        assert!(!target.addr.contains("hunter2"));
        // 但用户名/密码确实被解析出来了（供连接使用）。
        assert_eq!(target.user, "bob");
        assert_eq!(target.password.as_deref(), Some("hunter2"));
    }

    /// 构造一个只用来测路径映射的实例（不发网络请求）。
    fn vfs_for(url: &str) -> SmbVfs {
        SmbVfs::connect(url, None).expect("应能构造")
    }

    #[test]
    fn vfs_path_maps_to_share_relative_path() {
        let vfs = vfs_for("smb://nas/music");
        let root = VfsPath::root();
        assert_eq!(vfs.remote_path(&root).expect("应能映射"), "");
        let p = VfsPath::parse("周杰伦/晴天.flac").expect("路径非法");
        assert_eq!(vfs.remote_path(&p).expect("应能映射"), "周杰伦/晴天.flac");
    }

    #[test]
    fn vfs_path_maps_with_sub_root() {
        let vfs = vfs_for("smb://nas/music/FLAC");
        assert_eq!(vfs.remote_path(&VfsPath::root()).expect("应能映射"), "FLAC");
        let p = VfsPath::parse("a/b.mp3").expect("路径非法");
        assert_eq!(vfs.remote_path(&p).expect("应能映射"), "FLAC/a/b.mp3");
    }

    #[test]
    fn roundtrip_vfs_path_through_remote() {
        // 远端路径去掉子根前缀后应当还原成 VfsPath。
        let vfs = vfs_for("smb://nas/music/根");
        let original = VfsPath::parse("专辑/曲目 1.flac").expect("路径非法");
        let remote = vfs.remote_path(&original).expect("应能映射");
        assert_eq!(remote, "根/专辑/曲目 1.flac");
        let back = VfsPath::parse(remote.strip_prefix("根/").unwrap_or(&remote)).expect("还原失败");
        assert_eq!(back, original);
    }

    #[test]
    fn password_argument_overrides_url() {
        let vfs = SmbVfs::connect("smb://nas/share", Some("from_keychain".to_string()))
            .expect("应能构造");
        assert_eq!(vfs.password, "from_keychain");
    }

    #[test]
    fn error_kinds_map_to_project_codes() {
        let not_found = smb_err(smb2::Error::Protocol {
            status: smb2::types::status::NtStatus::OBJECT_NAME_NOT_FOUND,
            command: smb2::types::Command::QueryInfo,
        });
        assert_eq!(not_found.code, ErrorCode::NotFound);
        assert!(!is_smb_transport_error(&smb2::Error::Protocol {
            status: smb2::types::status::NtStatus::OBJECT_NAME_NOT_FOUND,
            command: smb2::types::Command::QueryInfo,
        }));
        assert!(is_smb_transport_error(&smb2::Error::Protocol {
            status: smb2::types::status::NtStatus::USER_SESSION_DELETED,
            command: smb2::types::Command::Read,
        }));
        assert!(vfs_for("smb://nas/music").capabilities().watch);
        assert!(is_ignored_smb_watch_path(
            &VfsPath::parse(".lekis/sync/dev/1.log.zst").unwrap()
        ));
        assert!(!is_ignored_smb_watch_path(
            &VfsPath::parse("Album/01.flac").unwrap()
        ));
    }
}
