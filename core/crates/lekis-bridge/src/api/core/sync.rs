//! 多端状态同步桥接接口（含端到端加密口令管理与手动快照压缩）。

use flutter_rust_bridge::frb;

use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

/// 查询是否已配置同步端到端加密口令（SYN-07；仅返回开关状态，绝不回传明文口令）。
#[frb(sync)]
pub fn sync_e2ee_enabled() -> bool {
    core().sync().has_sync_passphrase()
}

/// 设置或清除同步端到端加密口令（SYN-07）。
///
/// 口令保存在操作系统安全凭据存储中，不会写入数据库或明文 JSON 备份。
/// 传入 `None` 或空白字符串将清除口令并停用端到端加密。
#[frb(sync)]
pub fn set_sync_e2ee_passphrase(passphrase: Option<String>) -> Result<(), CoreError> {
    Ok(core().sync().set_sync_passphrase(passphrase)?)
}

/// 用某个文件系统音源指向的共享目录跑一轮同步（SYN-01/02/07）。
///
/// 返回推上去 / 拉下来 / 应用的操作数。`source_id` 必须是可写的文件系统音源
/// （本地目录、SMB 共享、WebDAV 等），核心会在它下面建 `.lekis/sync/`。
pub async fn sync_now(source_id: i64) -> Result<SyncReportDto, CoreError> {
    Ok(core()
        .sync()
        .sync_source(lekis_types::SourceId(source_id))
        .await?
        .into())
}

/// 手动压缩某个文件系统音源中的本机同步日志分片为快照并清理旧分片（SYN-05）。
pub async fn compact_sync(source_id: i64) -> Result<SyncCompactionReportDto, CoreError> {
    Ok(core()
        .sync()
        .compact_sync_source(lekis_types::SourceId(source_id))
        .await?
        .into())
}

/// 连接自托管 `lekis-node` HTTP 同步中枢跑一轮同步（SYN-04）。
pub async fn sync_http(
    base_url: String,
    token: Option<String>,
) -> Result<SyncReportDto, CoreError> {
    Ok(core().sync().sync_http(base_url, token).await?.into())
}
