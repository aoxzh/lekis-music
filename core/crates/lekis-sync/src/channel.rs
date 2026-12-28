//! 同步通道（SYN-02~07）。
//!
//! | 通道 | 说明 | 阶段 |
//! |---|---|---|
//! | NAS 同步目录 | `.lekis/sync/<device_id>/` 分段日志 + 定期快照压缩 + 可选 E2EE | 1.5 |
//! | 局域网 P2P | mDNS 发现 + 扫码配对 + 端到端加密 | 1.x |
//! | Headless 节点 | 节点作为同步中枢 | 1.0 |
//! | 用户云盘 | iCloud / OneDrive / Google Drive 上的文件夹 | 1.x |
//!
//! # NAS 同步目录通道
//!
//! 所有设备共享一个目录（NAS、移动硬盘、云盘同步文件夹都行），每台设备**只往自己的目录写**，
//! 所以不存在写冲突：谁的时间线谁负责。读取方扫所有设备目录，按 HLC 过滤出没见过的操作。
//!
//! ## 文件布局（SYN-05 分段日志 + 快照压缩）
//!
//! ```text
//! <共享根目录>/
//!   .lekis/
//!     sync/
//!       <device_id>/
//!         snapshot.cbor.zst                                       # 压缩快照（或 .cbor.zst.enc）
//!         20260101-0000001767225600000-00000000-0001.log.zst      # 不可变追加分片（O(k) 写）
//!         20260101-0000001767225700000-00000002-0002.log.zst      # 加密时后缀为 .cbor.zst.enc
//! ```
//!
//! - **O(k) 分段追加**：每次 `push` 写出一个新的不可变分片，不再重读重写当天整份日志，
//!   彻底消除 `O(n²)` 写放大；同时完整向后兼容旧版 `<YYYYMMDD>.log.zst` 文件；
//! - **周期快照压缩（SYN-05）**：当分片数、累计字节数或最早分片年龄超过 [`CompactionConfig`] 阈值时，
//!   先原子写入物化合并后的快照文件，再安全清理已被折入快照的旧分片；
//! - **可选端到端加密（SYN-07）**：配置口令（[`NasFolderChannel::with_passphrase`]）后，
//!   按 `CBOR → zstd → AES-256-GCM (PBKDF2-HMAC-SHA256 + HKDF-SHA256)` 封装为 `.cbor.zst.enc`；
//!   未配置口令的设备会自然跳过加密文件。

use crate::crypto::SyncEncryptionConfig;
use crate::{merge, EntityKind, Hlc, SyncOp};
use async_trait::async_trait;
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, Result, SourceId};
use lekis_vfs::{EntryKind, Vfs, VfsPath};
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

/// `.lekis` 共享目录名（和共享索引用的是同一个，见 `lekis_scanner::shared_index`）。
pub const SHARED_DIR: &str = ".lekis";
/// 同步日志子目录。
pub const SYNC_DIR: &str = "sync";
/// 日志格式版本。格式不兼容地变化时 +1；读到更高版本的文件就忽略。
pub const FORMAT_VERSION: u16 = 1;
/// 明文日志分片文件的后缀。
pub const LOG_SUFFIX: &str = ".log.zst";
/// 端到端加密封装文件的后缀（SYN-07）。
pub const ENCRYPTED_LOG_SUFFIX: &str = ".cbor.zst.enc";
/// 明文快照文件名（SYN-05）。
pub const SNAPSHOT_FILE: &str = "snapshot.cbor.zst";
/// 加密快照文件名（SYN-05 + SYN-07）。
pub const ENCRYPTED_SNAPSHOT_FILE: &str = "snapshot.cbor.zst.enc";
/// zstd 压缩级别。日志是文本型 CBOR，级别 3 已经能压到很小，再高不值得多花 CPU。
pub const COMPRESSION_LEVEL: i32 = 3;

/// 日志分片压缩与快照归档策略（SYN-05）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CompactionConfig {
    /// 当本机分片数达到或超过该值时触发快照压缩。
    pub max_segments: usize,
    /// 当本机分片总字节数达到或超过该值时触发快照压缩。
    pub max_total_bytes: u64,
    /// 当最早分片距今超过该毫秒数时触发快照压缩。
    pub max_age_ms: i64,
}

impl Default for CompactionConfig {
    fn default() -> Self {
        Self {
            max_segments: 64,
            max_total_bytes: 2 * 1024 * 1024,
            max_age_ms: 30 * 86_400_000,
        }
    }
}

/// 一次快照压缩的结果统计（SYN-05）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CompactionReport {
    /// 被折入快照的日志分片数。
    pub compacted_segments: usize,
    /// 合并后写入快照的字段/事件操作总数。
    pub retained_ops: usize,
    /// 成功清理的旧分片数（不支持删文件的 VFS 会优雅保留）。
    pub deleted_segments: usize,
}

/// 同步通道。
#[async_trait]
pub trait SyncChannel: Send + Sync {
    /// 通道名称（同时用作 `sync_cursor` 表的键）。
    fn name(&self) -> &str;

    /// 推送本机的操作。
    async fn push(&self, ops: &[SyncOp]) -> Result<()>;

    /// 拉取其他设备在 `since`（按设备分别记录）之后的操作。
    async fn pull(&self, since: &[(String, Hlc)]) -> Result<Vec<SyncOp>>;

    /// 列出这个通道上出现过的设备 ID（含本机）。
    ///
    /// 调用方用它来查"每个远端设备读到哪了"，所以在实现不了的时候返回空是允许的 ——
    /// 那只是意味着每次都从头读，不丢数据。
    async fn devices(&self) -> Result<Vec<String>> {
        Ok(Vec::new())
    }
}

/// 日志文件头（每个 `*.log.zst` 的第一个 CBOR 对象）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SyncLogHeader {
    /// 格式版本，见 [`FORMAT_VERSION`]。
    pub format_version: u16,
    /// 写这个日志的设备 ID。
    pub device_id: String,
    /// 文件创建时间（Unix 毫秒）。后续追加时保持不变。
    pub created_at_ms: i64,
}

/// 某个设备的日志目录（`.lekis/sync/<device_id>`）。
///
/// `device_id` 会直接变成目录名，所以要挡住跳出 `.lekis/sync/` 的写法：为空、以 `.` 开头
/// （点开头的目录在 [`NasFolderChannel::pull`] 里被当作预留目录跳过）、含路径分隔符、
/// 含 `..`，或者会被 [`VfsPath::parse`] 规范化成别的样子时返回 `None`。
pub fn device_log_dir(device_id: &str) -> Option<VfsPath> {
    if device_id.is_empty()
        || device_id.starts_with('.')
        || device_id.contains('/')
        || device_id.contains('\\')
    {
        return None;
    }
    let parsed = VfsPath::parse(device_id)?;
    if parsed.is_root() || parsed.as_str() != device_id {
        return None;
    }
    Some(
        VfsPath::root()
            .join(SHARED_DIR)
            .join(SYNC_DIR)
            .join(device_id),
    )
}

/// 同步日志根目录（`.lekis/sync`）。
fn sync_root() -> VfsPath {
    VfsPath::root().join(SHARED_DIR).join(SYNC_DIR)
}

/// 快照文件载荷（`snapshot.cbor.zst` / `snapshot.cbor.zst.enc`）。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SyncSnapshot {
    /// 文件头（含格式版本、设备 ID、快照生成时间）。
    pub header: SyncLogHeader,
    /// 已折入本快照的最高 HLC。
    pub compacted_through: Hlc,
    /// 合并后的全量状态与追加型事件。
    pub ops: Vec<SyncOp>,
}

/// NAS 同步目录通道。
///
/// 只通过 [`Vfs`] 访问文件，所以本地目录、SMB、WebDAV、NFS 上的 `.lekis/sync/` 都能用。
pub struct NasFolderChannel {
    /// 共享根目录所在的文件系统。
    root: Arc<dyn Vfs>,
    /// 本机设备 ID，同时也是本机日志目录名。
    device_id: String,
    /// 通道名（用作 `sync_cursor` 表的键；默认 `"nas-folder"`，可通过 `with_name`/`for_source` 按源隔离）。
    channel_name: String,
    /// 可选端到端加密配置（SYN-07）。
    encryption: Option<Arc<SyncEncryptionConfig>>,
    /// 分片压缩与快照归档策略（SYN-05）。
    compaction: CompactionConfig,
    /// 本进程内分段单调序列号，避免同毫秒多次 push 重名。
    seq: AtomicU64,
}

impl NasFolderChannel {
    /// 在共享根目录 `root` 上创建通道，本机以 `device_id` 身份写入。
    pub fn new(root: Arc<dyn Vfs>, device_id: impl Into<String>) -> Self {
        Self {
            root,
            device_id: device_id.into(),
            channel_name: "nas-folder".to_string(),
            encryption: None,
            compaction: CompactionConfig::default(),
            seq: AtomicU64::new(0),
        }
    }

    /// 为指定音源创建独立命名空间的 NAS 同步通道，避免多个共享目录共用同一个 `sync_cursor`。
    pub fn for_source(
        root: Arc<dyn Vfs>,
        device_id: impl Into<String>,
        source_id: SourceId,
    ) -> Self {
        Self::new(root, device_id).with_name(format!("nas-folder:{}", source_id.0))
    }

    /// 自定义通道名（用作 `sync_cursor` 键）；空串回落为默认 `"nas-folder"`。
    pub fn with_name(mut self, name: impl Into<String>) -> Self {
        let name = name.into();
        if !name.trim().is_empty() {
            self.channel_name = name;
        }
        self
    }

    /// 启用端到端加密（SYN-07）：使用口令派生 AES-256-GCM 密钥并以 `.cbor.zst.enc` 写入。
    pub fn with_passphrase(mut self, passphrase: impl Into<String>) -> Result<Self> {
        let cfg = SyncEncryptionConfig::from_passphrase(passphrase)?;
        self.encryption = Some(Arc::new(cfg));
        Ok(self)
    }

    /// 配置可选的自定义端到端加密实例（SYN-07）。
    pub fn with_encryption(mut self, encryption: Option<SyncEncryptionConfig>) -> Self {
        self.encryption = encryption.map(Arc::new);
        self
    }

    /// 自定义快照压缩阈值（SYN-05）。
    pub fn with_compaction(mut self, compaction: CompactionConfig) -> Self {
        self.compaction = compaction;
        self
    }

    /// 当前通道是否开启了端到端加密。
    pub fn is_encrypted(&self) -> bool {
        self.encryption.is_some()
    }

    /// 本机设备 ID。
    pub fn device_id(&self) -> &str {
        &self.device_id
    }

    /// 本机的日志目录。
    fn own_dir(&self) -> Result<VfsPath> {
        device_log_dir(&self.device_id).ok_or_else(|| {
            LekisError::invalid(format!("invalid sync device id: {:?}", self.device_id))
        })
    }

    /// 列出 `.lekis/sync` 下的设备目录。
    ///
    /// - 目录不存在（`NotFound`）：返回空；
    /// - 仅隐藏目录 `.lekis/sync` 被拒（`PermissionDenied`，如只读 WebDAV 的 dotfile 屏蔽规则）
    ///   且共享根目录本身可读时，视为暂无可读同步日志返回空；若整个共享无权访问或 401 鉴权失败则原样报错。
    async fn list_sync_root(&self) -> Result<Vec<lekis_vfs::DirEntry>> {
        let root = sync_root();
        match self.root.list_dir(&root).await {
            Ok(entries) => Ok(entries),
            Err(e) if e.code == ErrorCode::NotFound => Ok(Vec::new()),
            Err(e) if e.code == ErrorCode::PermissionDenied => {
                if self.root.stat(&VfsPath::root()).await.is_ok() {
                    tracing::warn!(
                        target: "sync",
                        error = %e,
                        "sync directory .lekis/sync returned PermissionDenied while share root is readable; treating as no remote sync logs"
                    );
                    Ok(Vec::new())
                } else {
                    Err(e)
                }
            }
            Err(e) => Err(e),
        }
    }

    /// 手动执行一次本机日志目录的快照压缩与旧分片清理（SYN-05）。
    ///
    /// 先原子写入合并后的快照文件，再尽力删除已折入快照的旧分片（若底层 VFS 不支持删文件则优雅保留）。
    pub async fn compact(&self) -> Result<CompactionReport> {
        if !self.root.capabilities().writable {
            return Err(LekisError::new(
                ErrorCode::PermissionDenied,
                "sync channel is read-only; cannot compact",
            ));
        }
        let dir = self.own_dir()?;
        let entries = match self.root.list_dir(&dir).await {
            Ok(entries) => entries,
            Err(e) if e.code == ErrorCode::NotFound => return Ok(CompactionReport::default()),
            Err(e) => return Err(e),
        };

        let mut segment_entries: Vec<_> = entries
            .iter()
            .filter(|e| e.meta.kind == EntryKind::File && is_segment_file(&e.path))
            .cloned()
            .collect();
        // 开启 E2EE 后，遗留的明文快照也要折进加密快照并删除（即使没有任何分片）。
        let legacy_plain_snapshot = self.encryption.is_some()
            && entries.iter().any(|e| {
                e.meta.kind == EntryKind::File && e.path.file_name() == Some(SNAPSHOT_FILE)
            });
        if segment_entries.is_empty() && !legacy_plain_snapshot {
            return Ok(CompactionReport::default());
        }
        segment_entries.sort_by(|a, b| a.path.as_str().cmp(b.path.as_str()));

        let mut all_ops: Vec<SyncOp> = Vec::new();
        let mut compacted_through: Option<Hlc> = None;

        // 1) 读入已有快照（明文与加密均兼容，优先本机当前模式）。
        for &snap_name in snapshot_candidates(self.encryption.is_some()) {
            let snap_path = dir.join(snap_name);
            let is_enc = snap_name == ENCRYPTED_SNAPSHOT_FILE;
            if let Some(snap) = load_snapshot(
                self.root.as_ref(),
                &snap_path,
                &self.device_id,
                is_enc,
                self.encryption.as_deref(),
            )
            .await?
            {
                if snap.header.format_version > FORMAT_VERSION {
                    return Err(LekisError::new(
                        ErrorCode::Unsupported,
                        format!(
                            "snapshot {snap_path} uses newer format version {}",
                            snap.header.format_version
                        ),
                    ));
                }
                advance_hlc(&mut compacted_through, &snap.compacted_through);
                all_ops.extend(snap.ops);
            }
        }

        // 2) 读入所有可识别分片。
        let mut compacted_paths = Vec::new();
        for seg in &segment_entries {
            let is_enc = is_encrypted_segment(&seg.path);
            if is_enc && self.encryption.is_none() {
                continue;
            }
            match load_log(
                self.root.as_ref(),
                &seg.path,
                &self.device_id,
                is_enc,
                self.encryption.as_deref(),
            )
            .await
            {
                Ok(Some(loaded)) => {
                    if loaded.header.format_version > FORMAT_VERSION {
                        return Err(LekisError::new(
                            ErrorCode::Unsupported,
                            format!(
                                "sync log {} uses format version {} (supported {}); 拒绝压缩覆盖",
                                seg.path, loaded.header.format_version, FORMAT_VERSION
                            ),
                        ));
                    }
                    for op in &loaded.ops {
                        advance_hlc(&mut compacted_through, &op.hlc);
                    }
                    all_ops.extend(loaded.ops);
                    compacted_paths.push(seg.path.clone());
                }
                Ok(None) => {}
                Err(e) if e.code == ErrorCode::Auth => return Err(e),
                Err(e) => {
                    tracing::warn!(
                        path = %seg.path,
                        error = %e,
                        "压缩时跳过损坏的分片文件",
                    );
                }
            }
        }

        let Some(through) = compacted_through else {
            return Ok(CompactionReport::default());
        };

        let retained = compact_ops(&all_ops);
        let now = now_ms();
        let snapshot = SyncSnapshot {
            header: new_header(&self.device_id, now),
            compacted_through: through,
            ops: retained,
        };
        let encoded = encode_snapshot(&snapshot, &self.device_id, self.encryption.as_deref())?;
        let snap_name = if self.encryption.is_some() {
            ENCRYPTED_SNAPSHOT_FILE
        } else {
            SNAPSHOT_FILE
        };
        let snap_path = dir.join(snap_name);
        // 先原子落盘快照，再清理旧分片，确保崩溃时永不丢数据。
        self.root
            .write_atomic(&snap_path, Bytes::from(encoded))
            .await?;

        // SYN-07 迁移：加密快照已经包含旧明文快照的全部内容，明文副本不能留在 NAS 上。
        if self.encryption.is_some() {
            match self.root.delete_file(&dir.join(SNAPSHOT_FILE)).await {
                Ok(()) => {
                    tracing::info!(
                        target: "sync",
                        device = %self.device_id,
                        "已删除迁移到加密快照的旧明文同步快照"
                    );
                }
                Err(e) if e.code == ErrorCode::NotFound => {}
                Err(e) => {
                    tracing::warn!(
                        target: "sync",
                        device = %self.device_id,
                        error = %e,
                        "删除旧明文同步快照失败"
                    );
                }
            }
        }

        let mut deleted = 0usize;
        for path in &compacted_paths {
            match self.root.delete_file(path).await {
                Ok(()) => deleted += 1,
                Err(e) if e.code == ErrorCode::Unsupported => {
                    tracing::debug!(
                        target: "sync",
                        path = %path,
                        "当前 VFS 不支持删除旧同步分片，已保留分片"
                    );
                    break;
                }
                Err(e) => {
                    tracing::warn!(
                        target: "sync",
                        path = %path,
                        error = %e,
                        "清理已压缩旧分片失败，保留分片"
                    );
                }
            }
        }

        Ok(CompactionReport {
            compacted_segments: compacted_paths.len(),
            retained_ops: snapshot.ops.len(),
            deleted_segments: deleted,
        })
    }

    async fn maybe_compact(&self, dir: &VfsPath, now: i64) {
        let entries = match self.root.list_dir(dir).await {
            Ok(entries) => entries,
            Err(_) => return,
        };
        let mut count = 0usize;
        let mut total_bytes = 0u64;
        let mut oldest_ms: Option<i64> = None;
        // 开启 E2EE 后本机目录里还有明文文件：立即压缩迁移（加密对端不再读明文）。
        let mut legacy_plaintext = false;
        for entry in entries {
            if entry.meta.kind != EntryKind::File {
                continue;
            }
            if self.encryption.is_some()
                && (entry.path.file_name() == Some(SNAPSHOT_FILE)
                    || (is_segment_file(&entry.path) && !is_encrypted_segment(&entry.path)))
            {
                legacy_plaintext = true;
            }
            if !is_segment_file(&entry.path) {
                continue;
            }
            if is_encrypted_segment(&entry.path) && self.encryption.is_none() {
                continue;
            }
            count += 1;
            total_bytes = total_bytes.saturating_add(entry.meta.size);
            if entry.meta.mtime_ms > 0 {
                oldest_ms = Some(match oldest_ms {
                    Some(prev) => prev.min(entry.meta.mtime_ms),
                    None => entry.meta.mtime_ms,
                });
            }
        }
        let too_many = self.compaction.max_segments > 0 && count >= self.compaction.max_segments;
        let too_big =
            self.compaction.max_total_bytes > 0 && total_bytes >= self.compaction.max_total_bytes;
        let too_old = self.compaction.max_age_ms > 0
            && oldest_ms
                .is_some_and(|oldest| now.saturating_sub(oldest) >= self.compaction.max_age_ms);

        if too_many || too_big || too_old || legacy_plaintext {
            match self.compact().await {
                Ok(report) => {
                    tracing::info!(
                        target: "sync",
                        device = %self.device_id,
                        compacted = report.compacted_segments,
                        retained = report.retained_ops,
                        deleted = report.deleted_segments,
                        "同步日志周期快照压缩完成"
                    );
                }
                Err(e) => {
                    tracing::warn!(
                        target: "sync",
                        device = %self.device_id,
                        error = %e,
                        "同步日志周期快照压缩失败（不影响已推送数据）"
                    );
                }
            }
        }
    }
}

#[async_trait]
impl SyncChannel for NasFolderChannel {
    fn name(&self) -> &str {
        &self.channel_name
    }

    async fn push(&self, ops: &[SyncOp]) -> Result<()> {
        if !self.root.capabilities().writable {
            return Err(LekisError::new(
                ErrorCode::PermissionDenied,
                format!(
                    "sync channel is read-only (device {}): 共享目录不可写，跳过同步日志写入",
                    self.device_id
                ),
            ));
        }
        if ops.is_empty() {
            return Ok(());
        }

        let dir = self.own_dir()?;
        self.root.create_dir_all(&dir).await?;

        let now = now_ms();
        let max_hlc = ops.iter().map(|o| &o.hlc).max().cloned().unwrap_or(Hlc {
            wall_ms: now,
            counter: 0,
            device: self.device_id.clone(),
        });
        let seq = self.seq.fetch_add(1, Ordering::Relaxed);
        let file_name = segment_log_name(now, &max_hlc, seq, self.encryption.is_some());
        let path = dir.join(&file_name);

        let header = new_header(&self.device_id, now);
        let mut encoded = encode_log(&header, ops)?;
        if let Some(crypto) = self.encryption.as_deref() {
            encoded = crypto.encrypt(&encoded, &self.device_id, "log")?;
        }
        self.root.write_atomic(&path, Bytes::from(encoded)).await?;

        tracing::debug!(
            path = %path,
            appended = ops.len(),
            encrypted = self.encryption.is_some(),
            "同步日志新分片已写入",
        );

        // 达到阈值时自动执行快照压缩（SYN-05）。
        self.maybe_compact(&dir, now).await;
        Ok(())
    }

    async fn devices(&self) -> Result<Vec<String>> {
        let entries = self.list_sync_root().await?;
        Ok(entries
            .into_iter()
            .filter(|e| e.meta.kind == EntryKind::Dir)
            .filter_map(|e| e.path.file_name().map(str::to_string))
            .filter(|name| !name.starts_with('.'))
            .collect())
    }

    async fn pull(&self, since: &[(String, Hlc)]) -> Result<Vec<SyncOp>> {
        let devices = self.list_sync_root().await?;

        let mut out = Vec::new();
        for entry in devices {
            if entry.meta.kind != EntryKind::Dir {
                continue;
            }
            let Some(name) = entry.path.file_name() else {
                continue;
            };
            let device = name.to_string();
            // 只读别人的目录：自己的操作本地数据库里已经有了。
            if device == self.device_id {
                continue;
            }
            // 跳过隐藏目录（将来放锁文件/快照索引之类）。
            if device.starts_with('.') {
                continue;
            }
            let cursor = since.iter().find(|(d, _)| d == &device).map(|(_, hlc)| hlc);

            let files = match self.root.list_dir(&entry.path).await {
                Ok(files) => files,
                Err(e) if e.code == ErrorCode::NotFound => continue,
                Err(e) => return Err(e),
            };

            // 1) 先检查快照文件（SYN-05）。开启 E2EE 时只认加密快照：明文快照没有认证，不可信。
            for &snap_name in pull_snapshot_candidates(self.encryption.is_some()) {
                let is_enc = snap_name == ENCRYPTED_SNAPSHOT_FILE;
                let has_snap = files.iter().any(|f| {
                    f.meta.kind == EntryKind::File && f.path.file_name() == Some(snap_name)
                });
                if !has_snap {
                    continue;
                }
                let snap_path = entry.path.join(snap_name);
                match load_snapshot(
                    self.root.as_ref(),
                    &snap_path,
                    &device,
                    is_enc,
                    self.encryption.as_deref(),
                )
                .await
                {
                    Ok(Some(snap)) => {
                        if snap.header.format_version > FORMAT_VERSION {
                            tracing::debug!(
                                path = %snap_path,
                                version = snap.header.format_version,
                                "跳过更高格式版本的同步快照",
                            );
                            continue;
                        }
                        if cursor.is_none_or(|c| snap.compacted_through > *c) {
                            out.extend(snap.ops.into_iter().filter(|op| match cursor {
                                Some(c) => op.hlc > *c,
                                None => true,
                            }));
                        }
                    }
                    Ok(None) => {}
                    Err(e) if matches!(e.code, ErrorCode::Decode | ErrorCode::Unsupported) => {
                        tracing::warn!(path = %snap_path, error = %e, "同步快照损坏或版本不支持，跳过");
                    }
                    Err(e) => return Err(e),
                }
            }

            // 2) 再读取所有日志分片（兼容旧按天文件与新版分段文件、明文与加密文件）。
            let mut logs: Vec<_> = files
                .into_iter()
                .filter(|f| f.meta.kind == EntryKind::File && is_segment_file(&f.path))
                .collect();
            logs.sort_by(|a, b| a.path.as_str().cmp(b.path.as_str()));

            for log in logs {
                let is_enc = is_encrypted_segment(&log.path);
                if is_enc && self.encryption.is_none() {
                    tracing::debug!(
                        path = %log.path,
                        "跳过加密同步日志（当前设备未配置加密口令）"
                    );
                    continue;
                }
                if !is_enc && self.encryption.is_some() {
                    // 开启 E2EE 后不接受未认证的明文操作；对端开启 E2EE 后会把它们压缩进加密快照。
                    tracing::debug!(
                        path = %log.path,
                        "跳过明文同步日志（当前设备已启用端到端加密）"
                    );
                    continue;
                }
                // 文件名携带了分片最高 HLC 时，可跳过已完全被 cursor 覆盖的旧分片。
                if let (Some(c), Some(name)) = (cursor, log.path.file_name()) {
                    if segment_max_is_at_or_before(name, &device, c) {
                        continue;
                    }
                }
                let loaded = match load_log(
                    self.root.as_ref(),
                    &log.path,
                    &device,
                    is_enc,
                    self.encryption.as_deref(),
                )
                .await
                {
                    Ok(Some(loaded)) => loaded,
                    Ok(None) => continue,
                    Err(e) if matches!(e.code, ErrorCode::Decode | ErrorCode::Unsupported) => {
                        // 单个文件损坏或版本不支持时跳过，不阻塞其余分片。
                        tracing::warn!(
                            path = %log.path,
                            error = %e,
                            "同步日志损坏或版本不支持，跳过",
                        );
                        continue;
                    }
                    Err(e) => return Err(e),
                };
                if loaded.header.format_version > FORMAT_VERSION {
                    tracing::debug!(
                        path = %log.path,
                        version = loaded.header.format_version,
                        "跳过更高格式版本的同步日志",
                    );
                    continue;
                }
                if loaded.truncated {
                    tracing::warn!(
                        path = %log.path,
                        kept = loaded.ops.len(),
                        "同步日志末尾损坏，只采用已解析的部分",
                    );
                }
                out.extend(loaded.ops.into_iter().filter(|op| match cursor {
                    Some(cursor) => op.hlc > *cursor,
                    None => true,
                }));
            }
        }

        // 调用方按顺序应用到数据库；按 HLC 排序并去重（防止未删掉的已压缩分片与快照重复返回）。
        out.sort_by(|a, b| {
            a.hlc
                .cmp(&b.hlc)
                .then_with(|| a.entity.cmp(&b.entity))
                .then_with(|| a.entity_id.cmp(&b.entity_id))
                .then_with(|| a.field.cmp(&b.field))
        });
        out.dedup_by(|a, b| {
            a.hlc == b.hlc
                && a.entity == b.entity
                && a.entity_id == b.entity_id
                && a.field == b.field
        });
        Ok(out)
    }
}

/// 一个解析好的日志文件。
struct LoadedLog {
    /// 文件头。
    header: SyncLogHeader,
    /// 解析出来的操作（可能因为末尾损坏而少于文件中实际写入的条数）。
    ops: Vec<SyncOp>,
    /// 末尾是否有损坏/截断，导致有操作被丢弃。
    truncated: bool,
}

/// 读并解析一个日志文件（支持明文 `.log.zst` 与加密 `.cbor.zst.enc`）。文件不存在返回 `Ok(None)`。
async fn load_log(
    root: &dyn Vfs,
    path: &VfsPath,
    device_id: &str,
    encrypted: bool,
    crypto: Option<&SyncEncryptionConfig>,
) -> Result<Option<LoadedLog>> {
    let size = match root.stat(path).await {
        Ok(meta) => meta.size,
        Err(e) if e.code == ErrorCode::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    if size == 0 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("empty sync log: {path}"),
        ));
    }
    let raw = root.read_range(path, 0..size).await?;
    let zstd_bytes = if encrypted {
        let Some(cfg) = crypto else {
            return Ok(None);
        };
        cfg.decrypt(&raw, device_id, "log")?
    } else {
        raw.to_vec()
    };
    let plain = zstd::stream::decode_all(&zstd_bytes[..]).map_err(|e| {
        LekisError::new(
            ErrorCode::Decode,
            format!("zstd decode failed ({path}): {e}"),
        )
    })?;
    let (header, ops, truncated) = parse_log(&plain)?;
    Ok(Some(LoadedLog {
        header,
        ops,
        truncated,
    }))
}

/// 读并解析一个快照文件。文件不存在返回 `Ok(None)`。
async fn load_snapshot(
    root: &dyn Vfs,
    path: &VfsPath,
    device_id: &str,
    encrypted: bool,
    crypto: Option<&SyncEncryptionConfig>,
) -> Result<Option<SyncSnapshot>> {
    let size = match root.stat(path).await {
        Ok(meta) => meta.size,
        Err(e) if e.code == ErrorCode::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    if size == 0 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            format!("empty sync snapshot: {path}"),
        ));
    }
    let raw = root.read_range(path, 0..size).await?;
    let zstd_bytes = if encrypted {
        let Some(cfg) = crypto else {
            return Ok(None);
        };
        cfg.decrypt(&raw, device_id, "snapshot")?
    } else {
        raw.to_vec()
    };
    let plain = zstd::stream::decode_all(&zstd_bytes[..]).map_err(|e| {
        LekisError::new(
            ErrorCode::Decode,
            format!("zstd decode snapshot failed ({path}): {e}"),
        )
    })?;
    let snapshot: SyncSnapshot = ciborium::de::from_reader(&plain[..]).map_err(|e| {
        LekisError::new(
            ErrorCode::Decode,
            format!("同步快照 CBOR 损坏 ({path}): {e}"),
        )
    })?;
    Ok(Some(snapshot))
}

/// 序列化、压缩并（可选）加密一个快照文件。
fn encode_snapshot(
    snapshot: &SyncSnapshot,
    device_id: &str,
    crypto: Option<&SyncEncryptionConfig>,
) -> Result<Vec<u8>> {
    let mut plain = Vec::new();
    ciborium::ser::into_writer(snapshot, &mut plain)
        .map_err(|e| LekisError::new(ErrorCode::Internal, format!("序列化同步快照失败: {e}")))?;
    let compressed = zstd::stream::encode_all(&plain[..], COMPRESSION_LEVEL)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("压缩同步快照失败: {e}")))?;
    match crypto {
        Some(cfg) => cfg.encrypt(&compressed, device_id, "snapshot"),
        None => Ok(compressed),
    }
}

/// 合并待压缩操作：LWW 实体按字段折叠为最新一条，`PlayEvent` 按 `(entity_id, hlc)` 去重保留。
fn compact_ops(ops: &[SyncOp]) -> Vec<SyncOp> {
    let mut lww_inputs = Vec::new();
    let mut play_events = Vec::new();
    let mut seen_events: BTreeSet<(String, String)> = BTreeSet::new();

    for op in ops {
        if op.entity == EntityKind::PlayEvent {
            if seen_events.insert((op.entity_id.clone(), op.hlc.to_string())) {
                play_events.push(op.clone());
            }
        } else {
            lww_inputs.push(op);
        }
    }

    let merged = merge(lww_inputs);
    let mut out = Vec::with_capacity(merged.len() + play_events.len());
    for ((entity, entity_id, field), state) in merged {
        out.push(SyncOp {
            hlc: state.hlc,
            entity,
            entity_id,
            field,
            value: state.value,
        });
    }
    out.extend(play_events);
    out.sort_by(|a, b| a.hlc.cmp(&b.hlc));
    out
}

fn advance_hlc(slot: &mut Option<Hlc>, candidate: &Hlc) {
    match slot {
        Some(cur) if *candidate > *cur => *cur = candidate.clone(),
        None => *slot = Some(candidate.clone()),
        _ => {}
    }
}

fn snapshot_candidates(encrypted_enabled: bool) -> &'static [&'static str] {
    if encrypted_enabled {
        &[ENCRYPTED_SNAPSHOT_FILE, SNAPSHOT_FILE]
    } else {
        &[SNAPSHOT_FILE]
    }
}

/// 拉取其他设备时认哪些快照：开启 E2EE 后只认加密快照（明文快照未经认证）。
///
/// 压缩本机目录时仍用 [`snapshot_candidates`]：自己的旧明文快照要折进加密快照再删除。
fn pull_snapshot_candidates(encrypted_enabled: bool) -> &'static [&'static str] {
    if encrypted_enabled {
        &[ENCRYPTED_SNAPSHOT_FILE]
    } else {
        &[SNAPSHOT_FILE]
    }
}

fn is_segment_file(path: &VfsPath) -> bool {
    let Some(name) = path.file_name() else {
        return false;
    };
    if name == SNAPSHOT_FILE || name == ENCRYPTED_SNAPSHOT_FILE {
        return false;
    }
    name.ends_with(LOG_SUFFIX) || name.ends_with(ENCRYPTED_LOG_SUFFIX)
}

fn is_encrypted_segment(path: &VfsPath) -> bool {
    path.file_name()
        .is_some_and(|name| name != ENCRYPTED_SNAPSHOT_FILE && name.ends_with(ENCRYPTED_LOG_SUFFIX))
}

/// 分段日志文件名：`<YYYYMMDD>-<max_wall_ms:019>-<max_counter:08x>-<seq:04x>{suffix}`。
fn segment_log_name(at_ms: i64, max_hlc: &Hlc, seq: u64, encrypted: bool) -> String {
    let (year, month, day) = civil_from_days(at_ms.div_euclid(86_400_000));
    let suffix = if encrypted {
        ENCRYPTED_LOG_SUFFIX
    } else {
        LOG_SUFFIX
    };
    format!(
        "{year:04}{month:02}{day:02}-{:019}-{:08x}-{:04x}{suffix}",
        max_hlc.wall_ms.max(0),
        max_hlc.counter,
        seq & 0xffff
    )
}

/// 若分段文件名带有最高 HLC，并且整个分片不晚于 `cursor`，可跳过下载与解压。
fn segment_max_is_at_or_before(file_name: &str, device_id: &str, cursor: &Hlc) -> bool {
    let stem = file_name
        .strip_suffix(ENCRYPTED_LOG_SUFFIX)
        .or_else(|| file_name.strip_suffix(LOG_SUFFIX));
    let Some(stem) = stem else {
        return false;
    };
    let mut parts = stem.split('-');
    let Some(day) = parts.next() else {
        return false;
    };
    if day.len() != 8 || !day.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    let Some(wall_str) = parts.next() else {
        return false;
    };
    let Some(counter_str) = parts.next() else {
        return false;
    };
    let Ok(wall_ms) = wall_str.parse::<i64>() else {
        return false;
    };
    let Ok(counter) = u32::from_str_radix(counter_str, 16) else {
        return false;
    };
    let seg_max = Hlc {
        wall_ms,
        counter,
        device: device_id.to_string(),
    };
    seg_max <= *cursor
}

/// 解析解压后的 CBOR 字节流：先文件头，再连续的操作。
///
/// 文件头坏了是硬错误（没法判断格式版本）；操作部分在末尾坏掉时只保留已经解出来的部分，
/// 并通过返回值告诉调用方（同步要能容错，不能因为一条半截记录丢掉整个文件）。
fn parse_log(plain: &[u8]) -> Result<(SyncLogHeader, Vec<SyncOp>, bool)> {
    let mut rest = plain;
    let header: SyncLogHeader = ciborium::de::from_reader(&mut rest)
        .map_err(|e| LekisError::new(ErrorCode::Decode, format!("同步日志文件头损坏: {e}")))?;

    let mut ops = Vec::new();
    let mut truncated = false;
    while !rest.is_empty() {
        match ciborium::de::from_reader::<SyncOp, _>(&mut rest) {
            Ok(op) => ops.push(op),
            Err(e) => {
                truncated = true;
                tracing::warn!(error = %e, remaining = rest.len(), "同步日志操作部分损坏");
                break;
            }
        }
    }
    Ok((header, ops, truncated))
}

/// 序列化并压缩一个完整日志文件。
fn encode_log(header: &SyncLogHeader, ops: &[SyncOp]) -> Result<Vec<u8>> {
    let mut plain = Vec::new();
    // ciborium 的 `into_writer` 支持连续写多个对象（每次调用写一个完整 CBOR 项），
    // 这里靠它拼出「文件头 + 若干操作」的流，不需要自己做长度前缀。
    ciborium::ser::into_writer(header, &mut plain).map_err(|e| {
        LekisError::new(
            ErrorCode::Internal,
            format!("序列化同步日志文件头失败: {e}"),
        )
    })?;
    for op in ops {
        ciborium::ser::into_writer(op, &mut plain).map_err(|e| {
            LekisError::new(ErrorCode::Internal, format!("序列化同步操作失败: {e}"))
        })?;
    }
    zstd::stream::encode_all(&plain[..], COMPRESSION_LEVEL)
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("压缩同步日志失败: {e}")))
}

/// 新的文件头。
fn new_header(device_id: &str, now: i64) -> SyncLogHeader {
    SyncLogHeader {
        format_version: FORMAT_VERSION,
        device_id: device_id.to_string(),
        created_at_ms: now,
    }
}

/// 当天旧版日志文件名：`<YYYYMMDD>.log.zst`（UTC 日期，保留给测试与向后兼容）。
#[cfg(test)]
fn day_log_name(at_ms: i64) -> String {
    let (year, month, day) = civil_from_days(at_ms.div_euclid(86_400_000));
    format!("{year:04}{month:02}{day:02}{LOG_SUFFIX}")
}

/// Unix 天序号 → (年, 月, 日)。Howard Hinnant 的 `civil_from_days`。
///
/// 自己算而不是引入 `chrono`/`time`：只为了一个日期字符串不值得多一个依赖，
/// 而且这个算法是纯整数运算、没有时区概念（同步日志统一用 UTC 日期切分）。
fn civil_from_days(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097; // [0, 146096]
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365; // [0, 399]
    let year = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]，3 月为 0
    let day = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let month = if mp < 10 {
        (mp + 3) as u32
    } else {
        (mp - 9) as u32
    };
    let year = if month <= 2 { year + 1 } else { year };
    (year, month, day)
}

/// 当前 Unix 毫秒。
fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::EntityKind;
    use lekis_types::SourceKind;
    use lekis_vfs::{local::LocalVfs, DirEntry, FileMeta, VfsCapabilities};
    use std::ops::Range;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU64, Ordering};

    /// 测试用临时目录，析构时删掉。
    struct TempDir(PathBuf);

    impl TempDir {
        fn new(tag: &str) -> Result<Self> {
            static COUNTER: AtomicU64 = AtomicU64::new(0);
            let n = COUNTER.fetch_add(1, Ordering::Relaxed);
            let dir =
                std::env::temp_dir().join(format!("lekis-sync-{tag}-{}-{n}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir)?;
            Ok(Self(dir))
        }

        fn path(&self) -> &PathBuf {
            &self.0
        }

        fn local_vfs(&self) -> Result<Arc<dyn Vfs>> {
            Ok(Arc::new(LocalVfs::new(&self.0)?))
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn op(wall_ms: i64, counter: u32, device: &str, field: &str) -> SyncOp {
        SyncOp {
            hlc: Hlc {
                wall_ms,
                counter,
                device: device.into(),
            },
            entity: EntityKind::TrackState,
            entity_id: "mb:0123456789abcdef".into(),
            field: field.into(),
            value: Some(serde_json::json!(true)),
        }
    }

    #[test]
    fn day_name_matches_utc_date() {
        assert_eq!(day_log_name(0), "19700101.log.zst");
        assert_eq!(day_log_name(1_700_000_000_000), "20231114.log.zst");
        // 2024-02-29T00:00:00Z，闰日
        assert_eq!(day_log_name(1_709_164_800_000), "20240229.log.zst");
        // 当天内的任意时刻都是同一个文件
        let day_start = 1_709_164_800_000;
        assert_eq!(day_log_name(day_start + 1), "20240229.log.zst");
        assert_eq!(day_log_name(day_start + 86_399_999), "20240229.log.zst");
    }

    #[test]
    fn device_dir_rejects_escaping_ids() {
        assert_eq!(
            device_log_dir("dev-a").map(|p| p.as_str().to_string()),
            Some(".lekis/sync/dev-a".to_string())
        );
        assert!(device_log_dir("").is_none());
        assert!(device_log_dir("a/b").is_none());
        assert!(device_log_dir("a\\b").is_none());
        assert!(device_log_dir("..").is_none());
        assert!(device_log_dir(".").is_none());
        // 点开头的名字在 pull 里被当作预留目录跳过，自己写进去别人就永远看不到。
        assert!(device_log_dir(".hidden").is_none());
    }

    #[test]
    fn log_bytes_roundtrip_through_cbor_stream() -> Result<()> {
        let header = new_header("dev-a", 1_700_000_000_000);
        let ops = vec![op(1, 0, "dev-a", "loved"), op(2, 5, "dev-a", "rating")];
        let encoded = encode_log(&header, &ops)?;
        // 确实是 zstd 帧，而不是明文
        assert_eq!(&encoded[..4], &[0x28, 0xb5, 0x2f, 0xfd]);
        let plain = zstd::stream::decode_all(&encoded[..])
            .map_err(|e| LekisError::new(ErrorCode::Decode, e.to_string()))?;
        let (got_header, got_ops, truncated) = parse_log(&plain)?;
        assert_eq!(got_header, header);
        assert_eq!(got_ops, ops);
        assert!(!truncated);
        Ok(())
    }

    /// 真实 roundtrip：push 3 条，另一个设备拉回来 3 条且顺序正确。
    ///
    /// 注意：`pull` 按设计只读**别人**的目录（自己的操作本地已有），
    /// 所以读的一方用另一个 device_id，和生产里的行为一致。
    #[tokio::test]
    async fn push_then_pull_roundtrip_in_order() -> Result<()> {
        let dir = TempDir::new("roundtrip")?;
        let vfs = dir.local_vfs()?;

        let writer = NasFolderChannel::new(vfs.clone(), "dev-a");
        let ops = vec![
            op(1_000, 0, "dev-a", "loved"),
            op(1_500, 0, "dev-a", "rating"),
            op(1_500, 3, "dev-a", "play_count"),
        ];
        writer.push(&ops).await?;

        // 文件确实落在 .lekis/sync/dev-a/<分段>.log.zst 上
        let dev_dir = dir.path().join(".lekis").join("sync").join("dev-a");
        let segments: Vec<_> = std::fs::read_dir(&dev_dir)?
            .filter_map(|e| e.ok())
            .filter(|e| e.file_name().to_string_lossy().ends_with(LOG_SUFFIX))
            .collect();
        assert_eq!(segments.len(), 1, "expected 1 immutable log segment");

        let reader = NasFolderChannel::new(vfs, "dev-b");
        let got = reader.pull(&[]).await?;
        assert_eq!(got, ops);
        assert_eq!(reader.name(), "nas-folder");
        Ok(())
    }

    /// 增量：给了游标就只拿到游标之后的操作。
    #[tokio::test]
    async fn pull_since_cursor_only_returns_newer_ops() -> Result<()> {
        let dir = TempDir::new("cursor")?;
        let vfs = dir.local_vfs()?;
        let writer = NasFolderChannel::new(vfs.clone(), "dev-a");
        let ops = vec![
            op(1_000, 0, "dev-a", "a"),
            op(2_000, 0, "dev-a", "b"),
            op(3_000, 0, "dev-a", "c"),
        ];
        writer.push(&ops).await?;

        let reader = NasFolderChannel::new(vfs, "dev-b");
        let all = reader.pull(&[]).await?;
        assert_eq!(all.len(), 3);

        let since = vec![("dev-a".to_string(), ops[1].hlc.clone())];
        let incremental = reader.pull(&since).await?;
        assert_eq!(incremental.len(), 1);
        assert_eq!(incremental[0], ops[2]);

        // 游标是最新的：什么都不多拿
        let latest = vec![("dev-a".to_string(), ops[2].hlc.clone())];
        assert!(reader.pull(&latest).await?.is_empty());
        Ok(())
    }

    /// 两个设备往同一个共享目录写，各自只看到对方的操作。
    #[tokio::test]
    async fn two_devices_see_each_other_but_not_themselves() -> Result<()> {
        let dir = TempDir::new("two-devices")?;
        let vfs = dir.local_vfs()?;
        let dev_a = NasFolderChannel::new(vfs.clone(), "dev-a");
        let dev_b = NasFolderChannel::new(vfs.clone(), "dev-b");

        dev_a.push(&[op(1_000, 0, "dev-a", "loved")]).await?;
        dev_b.push(&[op(2_000, 0, "dev-b", "loved")]).await?;

        let a_sees = dev_a.pull(&[]).await?;
        assert_eq!(a_sees.len(), 1);
        assert_eq!(a_sees[0].hlc.device, "dev-b");

        let b_sees = dev_b.pull(&[]).await?;
        assert_eq!(b_sees.len(), 1);
        assert_eq!(b_sees[0].hlc.device, "dev-a");

        // 再来一轮：追加进 dev-a 的同一个当天文件，dev-b 用游标只拿到新增那条
        dev_a.push(&[op(3_000, 0, "dev-a", "rating")]).await?;
        let b_all = dev_b.pull(&[]).await?;
        assert_eq!(b_all.len(), 2, "dev-b 现在能看到 dev-a 的两条操作");
        assert_eq!(b_all[0].hlc.wall_ms, 1_000);
        assert_eq!(b_all[1].hlc.wall_ms, 3_000, "结果必须按 HLC 排序");

        let b_incremental = dev_b
            .pull(&[("dev-a".to_string(), b_all[0].hlc.clone())])
            .await?;
        assert_eq!(b_incremental.len(), 1);
        assert_eq!(b_incremental[0].hlc.wall_ms, 3_000);

        // 自己的目录永远不读回来，即使 pull 的 since 里根本没有自己
        assert!(a_sees.iter().all(|o| o.hlc.device != "dev-a"));
        Ok(())
    }

    /// 损坏的文件被跳过，不影响其它设备；更高格式版本的文件被忽略。
    #[tokio::test]
    async fn corrupt_and_future_logs_are_skipped() -> Result<()> {
        let dir = TempDir::new("corrupt")?;
        let vfs = dir.local_vfs()?;

        let good = NasFolderChannel::new(vfs.clone(), "dev-a");
        good.push(&[op(1_000, 0, "dev-a", "loved")]).await?;

        // dev-c: 完全不是 zstd 的垃圾字节
        let c_dir = VfsPath::root().join(".lekis").join("sync").join("dev-c");
        vfs.create_dir_all(&c_dir).await?;
        vfs.write_atomic(
            &c_dir.join("20260101.log.zst"),
            Bytes::from_static(b"definitely not a zstd frame"),
        )
        .await?;

        // dev-z: 合法 CBOR + zstd，但 format_version 是未来版本
        let mut plain = Vec::new();
        ciborium::ser::into_writer(
            &SyncLogHeader {
                format_version: FORMAT_VERSION + 7,
                device_id: "dev-z".into(),
                created_at_ms: 0,
            },
            &mut plain,
        )
        .map_err(|e| LekisError::internal(e.to_string()))?;
        ciborium::ser::into_writer(&op(9_000, 0, "dev-z", "loved"), &mut plain)
            .map_err(|e| LekisError::internal(e.to_string()))?;
        let z_bytes = zstd::stream::encode_all(&plain[..], COMPRESSION_LEVEL)
            .map_err(|e| LekisError::internal(e.to_string()))?;
        let z_dir = VfsPath::root().join(".lekis").join("sync").join("dev-z");
        vfs.create_dir_all(&z_dir).await?;
        vfs.write_atomic(&z_dir.join("20990101.log.zst"), Bytes::from(z_bytes))
            .await?;

        let reader = NasFolderChannel::new(vfs, "dev-b");
        let got = reader.pull(&[]).await?;
        assert_eq!(got.len(), 1, "只应拿到 dev-a 的正常操作");
        assert_eq!(got[0].hlc.device, "dev-a");
        Ok(())
    }

    /// 只读共享：push 返回 PermissionDenied，不 panic。
    #[tokio::test]
    async fn push_on_read_only_share_is_permission_denied() -> Result<()> {
        let channel = NasFolderChannel::new(Arc::new(ReadOnlyVfs), "dev-a");
        let err = match channel.push(&[op(1, 0, "dev-a", "loved")]).await {
            Ok(()) => {
                return Err(LekisError::internal("read-only push should have failed"));
            }
            Err(e) => e,
        };
        assert_eq!(err.code, ErrorCode::PermissionDenied);
        Ok(())
    }

    /// 空的 `ops` 直接成功（不需要建目录、不需要读写）。
    #[tokio::test]
    async fn push_empty_ops_is_noop() -> Result<()> {
        let dir = TempDir::new("empty")?;
        let vfs = dir.local_vfs()?;
        let channel = NasFolderChannel::new(vfs, "dev-a");
        channel.push(&[]).await?;
        assert!(!dir.path().join(".lekis").exists());
        Ok(())
    }

    /// SYN-05：每次 push 写出独立不可变分片，达到阈值后自动生成快照并清理旧分片。
    #[tokio::test]
    async fn segmented_push_and_snapshot_compaction() -> Result<()> {
        let dir = TempDir::new("compaction")?;
        let vfs = dir.local_vfs()?;
        let writer =
            NasFolderChannel::new(vfs.clone(), "dev-a").with_compaction(CompactionConfig {
                max_segments: 4,
                max_total_bytes: 0,
                max_age_ms: 0,
            });
        let dev_dir = dir.path().join(".lekis").join("sync").join("dev-a");

        // 连续 push 3 次：应产生 3 个独立分片，无重写。
        writer.push(&[op(1_000, 0, "dev-a", "loved")]).await?;
        let mut op2 = op(2_000, 0, "dev-a", "loved");
        op2.value = Some(serde_json::json!(false));
        writer.push(std::slice::from_ref(&op2)).await?;
        writer.push(&[op(3_000, 0, "dev-a", "rating")]).await?;

        let before_compact: Vec<_> = std::fs::read_dir(&dev_dir)?
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .collect();
        assert_eq!(
            before_compact.len(),
            3,
            "3 pushes must write 3 immutable segments"
        );
        assert!(!dev_dir.join(SNAPSHOT_FILE).exists());

        // 第 4 次 push 触发自动快照压缩：旧分片被清理，快照保留折叠后的 2 个字段（loved=false, rating=true）+ play_event。
        let play_ev = SyncOp {
            hlc: Hlc {
                wall_ms: 4_000,
                counter: 0,
                device: "dev-a".into(),
            },
            entity: EntityKind::PlayEvent,
            entity_id: "dev-a:4000:mb:1".into(),
            field: "event".into(),
            value: Some(serde_json::json!({"trackUid": "mb:1"})),
        };
        writer.push(std::slice::from_ref(&play_ev)).await?;

        assert!(
            dev_dir.join(SNAPSHOT_FILE).is_file(),
            "snapshot must be written"
        );
        let remaining_segments: Vec<_> = std::fs::read_dir(&dev_dir)?
            .filter_map(|e| e.ok())
            .filter(|e| e.file_name().to_string_lossy().ends_with(LOG_SUFFIX))
            .collect();
        assert!(
            remaining_segments.is_empty(),
            "old compacted segments must be cleaned up"
        );

        // 新设备拉取应从快照拿到合并后的 3 条操作（loved 已被折叠成最新的 false）。
        let reader = NasFolderChannel::new(vfs.clone(), "dev-b");
        let pulled = reader.pull(&[]).await?;
        assert_eq!(pulled.len(), 3);
        let loved = pulled.iter().find(|o| o.field == "loved");
        assert_eq!(
            loved.and_then(|o| o.value.as_ref()),
            Some(&serde_json::json!(false))
        );

        // 快照之后再 push 新分片，已有游标的设备应只拿到新分片。
        let cursor = vec![("dev-a".to_string(), play_ev.hlc.clone())];
        let after_op = op(5_000, 0, "dev-a", "loved");
        writer.push(std::slice::from_ref(&after_op)).await?;
        let inc = reader.pull(&cursor).await?;
        assert_eq!(inc, vec![after_op]);
        Ok(())
    }

    /// SYN-07：端到端加密分片与快照使用 `.cbor.zst.enc`，口令正确可解密，错误口令返回 Auth，
    /// 未配口令设备自然跳过加密文件。
    #[tokio::test]
    async fn e2ee_push_compact_and_pull() -> Result<()> {
        let dir = TempDir::new("e2ee")?;
        let vfs = dir.local_vfs()?;
        let enc_writer = SyncEncryptionConfig::with_iterations("my-secret-passphrase", 10_000)?;
        let enc_reader = SyncEncryptionConfig::with_iterations("my-secret-passphrase", 10_000)?;
        let enc_wrong = SyncEncryptionConfig::with_iterations("wrong-passphrase", 10_000)?;

        let writer = NasFolderChannel::new(vfs.clone(), "dev-a")
            .with_encryption(Some(enc_writer))
            .with_compaction(CompactionConfig {
                max_segments: 2,
                max_total_bytes: 0,
                max_age_ms: 0,
            });
        assert!(writer.is_encrypted());

        let op1 = op(1_000, 0, "dev-a", "loved");
        writer.push(std::slice::from_ref(&op1)).await?;

        let dev_dir = dir.path().join(".lekis").join("sync").join("dev-a");
        let enc_files: Vec<_> = std::fs::read_dir(&dev_dir)?
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .collect();
        assert_eq!(enc_files.len(), 1);
        assert!(
            enc_files[0].ends_with(ENCRYPTED_LOG_SUFFIX),
            "expected .cbor.zst.enc segment, got {}",
            enc_files[0]
        );
        // 磁盘上不是明文 zstd 帧。
        let raw_disk = std::fs::read(dev_dir.join(&enc_files[0]))?;
        assert_eq!(&raw_disk[..4], b"LKSE");

        // 未配置口令的设备跳过加密文件（不报错也不崩溃）。
        let plain_reader = NasFolderChannel::new(vfs.clone(), "dev-c");
        assert!(plain_reader.pull(&[]).await?.is_empty());

        // 错误口令明确返回 Auth 错误。
        let wrong_reader =
            NasFolderChannel::new(vfs.clone(), "dev-d").with_encryption(Some(enc_wrong));
        let err = wrong_reader
            .pull(&[])
            .await
            .err()
            .ok_or_else(|| LekisError::internal("wrong passphrase should fail"))?;
        assert_eq!(err.code, ErrorCode::Auth);

        // 正确口令成功解密。
        let good_reader =
            NasFolderChannel::new(vfs.clone(), "dev-b").with_encryption(Some(enc_reader));
        assert_eq!(good_reader.pull(&[]).await?, vec![op1.clone()]);

        // 第 2 次 push 触发加密快照压缩。
        let op2 = op(2_000, 0, "dev-a", "rating");
        writer.push(std::slice::from_ref(&op2)).await?;
        assert!(dev_dir.join(ENCRYPTED_SNAPSHOT_FILE).is_file());
        assert_eq!(good_reader.pull(&[]).await?, vec![op1, op2]);
        Ok(())
    }

    /// Bug #9：从明文迁移到 E2EE 后，压缩必须删除旧的明文 `snapshot.cbor.zst`，
    /// 且开启 E2EE 的对端在 `pull` 时不得静默采纳未认证的明文快照或分片。
    #[tokio::test]
    async fn e2ee_migration_removes_legacy_plaintext_snapshot_and_rejects_unauthenticated_plaintext(
    ) -> Result<()> {
        let dir = TempDir::new("e2ee-migration")?;
        let vfs = dir.local_vfs()?;
        let dev_dir = dir.path().join(".lekis").join("sync").join("dev-a");

        // 1) 先用明文通道写入并压缩，生成明文 snapshot.cbor.zst。
        let plain_writer = NasFolderChannel::new(vfs.clone(), "dev-a");
        let legacy_op = op(1_000, 0, "dev-a", "loved");
        plain_writer.push(std::slice::from_ref(&legacy_op)).await?;
        plain_writer.compact().await?;
        assert!(dev_dir.join(SNAPSHOT_FILE).is_file());

        // 未压缩前，开启 E2EE 的对端绝不采纳未认证的明文快照或明文分片。
        let enc_reader = NasFolderChannel::new(vfs.clone(), "dev-b").with_encryption(Some(
            SyncEncryptionConfig::with_iterations("migration-key", 10_000)?,
        ));
        let plain_seg_op = op(1_500, 0, "dev-a", "rating");
        plain_writer
            .push(std::slice::from_ref(&plain_seg_op))
            .await?;
        assert!(
            enc_reader.pull(&[]).await?.is_empty(),
            "E2EE peer must ignore unauthenticated plaintext snapshot and segments"
        );

        // 2) dev-a 开启 E2EE 并执行压缩（即使没有新分片也能迁移旧明文快照）。
        let enc_writer = NasFolderChannel::new(vfs.clone(), "dev-a").with_encryption(Some(
            SyncEncryptionConfig::with_iterations("migration-key", 10_000)?,
        ));
        enc_writer.compact().await?;

        assert!(
            dev_dir.join(ENCRYPTED_SNAPSHOT_FILE).is_file(),
            "encrypted snapshot must be created"
        );
        assert!(
            !dev_dir.join(SNAPSHOT_FILE).exists(),
            "legacy plaintext snapshot.cbor.zst must be deleted after E2EE compaction"
        );
        let remaining_plain_logs: Vec<_> = std::fs::read_dir(&dev_dir)?
            .filter_map(|e| e.ok())
            .filter(|e| e.file_name().to_string_lossy().ends_with(LOG_SUFFIX))
            .collect();
        assert!(
            remaining_plain_logs.is_empty(),
            "legacy plaintext segments must be deleted after E2EE compaction"
        );

        // 3) 迁移完成后，E2EE 对端可以从加密快照完整拉取历史操作。
        let pulled = enc_reader.pull(&[]).await?;
        assert_eq!(pulled, vec![legacy_op.clone(), plain_seg_op.clone()]);

        // 4) 即使恶意写入一个伪造的明文快照或分片，E2EE 对端也绝不采纳。
        let spoofed_op = op(9_000, 0, "dev-a", "spoofed");
        let spoof_writer = NasFolderChannel::new(vfs.clone(), "dev-a");
        spoof_writer.push(std::slice::from_ref(&spoofed_op)).await?;
        let pulled_again = enc_reader.pull(&[]).await?;
        assert_eq!(
            pulled_again,
            vec![legacy_op, plain_seg_op],
            "spoofed plaintext segment must be ignored when E2EE is enabled"
        );

        Ok(())
    }

    /// 只读的假 VFS：能力位 `writable == false`，其它方法一律报错。
    struct ReadOnlyVfs;

    #[async_trait]
    impl Vfs for ReadOnlyVfs {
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

        async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
            Err(LekisError::unsupported("read-only test vfs"))
        }

        async fn stat(&self, _path: &VfsPath) -> Result<FileMeta> {
            Err(LekisError::unsupported("read-only test vfs"))
        }

        async fn read_range(&self, _path: &VfsPath, _range: Range<u64>) -> Result<Bytes> {
            Err(LekisError::unsupported("read-only test vfs"))
        }

        async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
            Err(LekisError::unsupported("read-only test vfs"))
        }

        async fn create_dir_all(&self, _dir: &VfsPath) -> Result<()> {
            Err(LekisError::unsupported("read-only test vfs"))
        }
    }

    /// Issue #26：只读 WebDAV 服务阻止访问 `.lekis/sync`（返回 403 PermissionDenied），
    /// 但共享根目录本身可读（`stat("")` 成功）时，`devices()` / `pull()` 视为无远端同步日志；
    /// 若整个共享无权访问或 401 鉴权失败，则必须原样向上报错。
    #[tokio::test]
    async fn dotfile_permission_denied_is_ignored_only_when_share_root_is_readable() -> Result<()> {
        struct ConfigurableSyncVfs {
            list_err: ErrorCode,
            root_readable: bool,
        }

        #[async_trait]
        impl Vfs for ConfigurableSyncVfs {
            fn kind(&self) -> SourceKind {
                SourceKind::WebDav
            }

            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: true,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 1,
                }
            }

            async fn list_dir(&self, _dir: &VfsPath) -> Result<Vec<DirEntry>> {
                Err(LekisError::new(self.list_err, "blocked .lekis/sync"))
            }

            async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
                if path.is_root() && self.root_readable {
                    Ok(FileMeta {
                        kind: EntryKind::Dir,
                        size: 0,
                        mtime_ms: 0,
                    })
                } else {
                    Err(LekisError::new(self.list_err, "root inaccessible"))
                }
            }

            async fn read_range(&self, _path: &VfsPath, _range: Range<u64>) -> Result<Bytes> {
                Ok(Bytes::new())
            }

            async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }

            async fn create_dir_all(&self, _dir: &VfsPath) -> Result<()> {
                Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
            }
        }

        // 1) 共享根目录可读，但 .lekis/sync 被 nginx/WebDAV 屏蔽（403）-> 优雅返回空。
        let dotfile_blocked = NasFolderChannel::new(
            Arc::new(ConfigurableSyncVfs {
                list_err: ErrorCode::PermissionDenied,
                root_readable: true,
            }),
            "dev-b",
        );
        assert!(dotfile_blocked.devices().await?.is_empty());
        assert!(dotfile_blocked.pull(&[]).await?.is_empty());

        // 2) 整个共享目录都无权访问（403）-> 必须报错。
        let share_forbidden = NasFolderChannel::new(
            Arc::new(ConfigurableSyncVfs {
                list_err: ErrorCode::PermissionDenied,
                root_readable: false,
            }),
            "dev-b",
        );
        match share_forbidden.devices().await {
            Err(e) => assert_eq!(e.code, ErrorCode::PermissionDenied),
            Ok(_) => return Err(LekisError::internal("expected PermissionDenied on devices")),
        }
        match share_forbidden.pull(&[]).await {
            Err(e) => assert_eq!(e.code, ErrorCode::PermissionDenied),
            Ok(_) => return Err(LekisError::internal("expected PermissionDenied on pull")),
        }

        // 3) 401 Auth 失败 -> 即使假设根返回其它错误也绝不能吞掉鉴权错误。
        let auth_failed = NasFolderChannel::new(
            Arc::new(ConfigurableSyncVfs {
                list_err: ErrorCode::Auth,
                root_readable: true,
            }),
            "dev-b",
        );
        match auth_failed.pull(&[]).await {
            Err(e) => assert_eq!(e.code, ErrorCode::Auth),
            Ok(_) => return Err(LekisError::internal("expected Auth error on pull")),
        }
        Ok(())
    }

    #[tokio::test]
    async fn pull_propagates_transient_read_errors_and_supports_scoped_names() -> Result<()> {
        let dir = TempDir::new("transient-pull")?;
        let local = dir.local_vfs()?;

        let writer = NasFolderChannel::for_source(local.clone(), "dev-a", SourceId(7));
        assert_eq!(writer.name(), "nas-folder:7");
        assert_eq!(
            NasFolderChannel::new(local.clone(), "dev-a")
                .with_name("custom-share")
                .name(),
            "custom-share"
        );
        writer.push(&[op(1_000, 0, "dev-a", "loved")]).await?;
        writer.push(&[op(2_000, 0, "dev-a", "rating")]).await?;

        struct FailFirstSegmentVfs {
            inner: Arc<dyn Vfs>,
            err_code: ErrorCode,
        }

        #[async_trait]
        impl Vfs for FailFirstSegmentVfs {
            fn kind(&self) -> SourceKind {
                self.inner.kind()
            }

            fn capabilities(&self) -> VfsCapabilities {
                self.inner.capabilities()
            }

            async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
                self.inner.list_dir(dir).await
            }

            async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
                self.inner.stat(path).await
            }

            async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
                if path.as_str().contains("0000000001000") {
                    return Err(LekisError::new(self.err_code, "transient read error"));
                }
                self.inner.read_range(path, range).await
            }

            async fn write_atomic(&self, path: &VfsPath, data: Bytes) -> Result<()> {
                self.inner.write_atomic(path, data).await
            }

            async fn create_dir_all(&self, dir: &VfsPath) -> Result<()> {
                self.inner.create_dir_all(dir).await
            }
        }

        for code in [ErrorCode::Network, ErrorCode::Io, ErrorCode::RateLimited] {
            let flaky = NasFolderChannel::new(
                Arc::new(FailFirstSegmentVfs {
                    inner: local.clone(),
                    err_code: code,
                }),
                "dev-b",
            );
            match flaky.pull(&[]).await {
                Err(err) => assert_eq!(
                    err.code, code,
                    "transient error {code:?} must abort pull instead of advancing cursor past missing ops"
                ),
                Ok(_) => {
                    return Err(LekisError::internal(format!(
                        "expected transient error {code:?} to abort pull"
                    )));
                }
            }
        }

        // Decode error on one segment must still be skipped so later healthy segments apply.
        let corrupt = NasFolderChannel::new(
            Arc::new(FailFirstSegmentVfs {
                inner: local.clone(),
                err_code: ErrorCode::Decode,
            }),
            "dev-b",
        );
        let ops = corrupt.pull(&[]).await?;
        assert_eq!(ops.len(), 1);
        assert_eq!(ops[0].field, "rating");
        Ok(())
    }
}
