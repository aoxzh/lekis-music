//! 多端状态同步桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

/// 用某个文件系统音源指向的共享目录跑一轮同步（SYN-01/02）。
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

/// 连接自托管 `lekis-node` HTTP 同步中枢跑一轮同步（SYN-04）。
pub async fn sync_http(
    base_url: String,
    token: Option<String>,
) -> Result<SyncReportDto, CoreError> {
    Ok(core().sync().sync_http(base_url, token).await?.into())
}
