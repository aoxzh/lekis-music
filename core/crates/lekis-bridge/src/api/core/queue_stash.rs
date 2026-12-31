//! 命名播放队列暂存（Issue #33：多队列 / 可恢复队列会话快照）桥接接口。

use flutter_rust_bridge::frb;

use crate::api::dto::{QueueStashSummaryDto, SwitchQueueStashResultDto};
use crate::api::error::CoreError;
use crate::internal::core;

/// 查询当前播放队列绑定的命名暂存 ID（未绑定返回 `None`）。
#[frb(sync)]
pub fn active_queue_stash_id() -> Option<i64> {
    core().playback().active_queue_stash_id()
}

/// 列出全部命名队列暂存（按最近使用 / 更新时间倒序）。
pub async fn list_queue_stashes() -> Result<Vec<QueueStashSummaryDto>, CoreError> {
    Ok(core()
        .playback()
        .list_queue_stashes()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 将当前播放队列保存为命名暂存（或覆写 `overwrite_id` 指定的既有暂存）并绑定为活跃暂存。
pub async fn stash_current_queue(
    name: String,
    overwrite_id: Option<i64>,
) -> Result<QueueStashSummaryDto, CoreError> {
    Ok(core()
        .playback()
        .stash_current_queue(name, overwrite_id)
        .await?
        .into())
}

/// 切换至目标命名队列暂存：自动保存旧活跃暂存书签（或按 `stash_current_as` 暂存当前未命名队列），
/// 并原样恢复目标暂存的播放顺序、游标、进度、随机与循环模式。
pub async fn switch_queue_stash(
    id: i64,
    auto_play: bool,
    stash_current_as: Option<String>,
) -> Result<SwitchQueueStashResultDto, CoreError> {
    Ok(core()
        .playback()
        .switch_queue_stash(id, auto_play, stash_current_as)
        .await?
        .into())
}

/// 将上一次切换暂存时被替换的非空未保存队列补存为一条命名暂存（不改变当前正在播放的队列）。
pub async fn stash_last_replaced_queue(name: String) -> Result<QueueStashSummaryDto, CoreError> {
    Ok(core()
        .playback()
        .stash_last_replaced_queue(name)
        .await?
        .into())
}

/// 开启一条全新的空白队列：若当前绑定了活跃暂存则先自动保存其书签；否则若提供 `stash_current_as`
/// 则先另存当前队列，随后解绑并清空当前播放队列。
pub async fn start_new_queue(
    stash_current_as: Option<String>,
) -> Result<Option<QueueStashSummaryDto>, CoreError> {
    Ok(core()
        .playback()
        .start_new_queue(stash_current_as)
        .await?
        .map(Into::into))
}

/// 重命名指定的命名队列暂存。
pub async fn rename_queue_stash(id: i64, name: String) -> Result<QueueStashSummaryDto, CoreError> {
    Ok(core().playback().rename_queue_stash(id, name).await?.into())
}

/// 删除指定的命名队列暂存（若当前正绑定该暂存则解除绑定而不中断当前播放）。
pub async fn delete_queue_stash(id: i64) -> Result<(), CoreError> {
    Ok(core().playback().delete_queue_stash(id).await?)
}
