//! 曲目覆盖层与音频文件标签写回领域服务。

use super::LibraryService;
use crate::{runtime::op_json, sidecars, sync_engine, LekisCore};
use lekis_library::{BatchTagWriteItem, TagWriteResult};
use lekis_types::*;

impl LibraryService {
    /// 给曲目写覆盖层（补全结果 / 手动修正，不改原文件）。
    pub async fn set_track_overlay(
        &self,
        id: TrackId,
        overlay: Option<TrackOverlay>,
    ) -> Result<()> {
        let id = id.require_library_track("编辑曲目元数据覆盖层")?.track_id();
        let s = self.services.clone();
        self.run(async move {
            let sync_val = overlay
                .as_ref()
                .and_then(|o| serde_json::to_string(o).ok())
                .map(|j| serde_json::json!(j));
            s.library.set_track_overlay(id, overlay).await?;
            if let Ok(track) = s.library.get_track(id).await {
                let op =
                    sync_engine::track_overlay_op(&s.clock, &track.uid.0, "overlay_json", sync_val);
                let _ = s
                    .library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await;
            }
            if let Err(error) = sidecars::persist_metadata_for_track(&s, id).await {
                tracing::debug!(
                    target: "core::sidecars",
                    code = %error.code.as_str(),
                    "persisting track overlay sidecar failed"
                );
            }
            Ok(())
        })
        .await?;
        self.emit_library_changed();
        Ok(())
    }

    /// 读手工标签覆盖层（LIB-13）。没有覆盖层返回 `None`。
    pub async fn track_tag_overrides(&self, id: TrackId) -> Result<Option<TrackTagOverrides>> {
        let Some(lib_id) = id.as_library_track() else {
            return Ok(None);
        };
        let s = self.services.clone();
        self.run(async move { s.library.track_tag_overrides(lib_id.track_id()).await })
            .await
    }

    /// 读本地文件里的现有标签（编辑对话框预填用，不读覆盖层）。
    pub async fn read_track_file_tags(&self, id: TrackId) -> Result<TrackTagOverrides> {
        let id = id.require_library_track("读取音频文件标签")?.track_id();
        let s = self.services.clone();
        self.run(async move { s.library.read_track_file_tags(id).await })
            .await
    }

    /// 保存手工标签覆盖层（只改资料库与目录 `.lekis-meta.json`，不碰原音频文件）。
    pub async fn set_track_tag_overrides(
        &self,
        id: TrackId,
        fields: TrackTagOverrides,
    ) -> Result<()> {
        let id = id.require_library_track("编辑标签覆盖层")?.track_id();
        let s = self.services.clone();
        self.run(async move {
            let sync_val = serde_json::to_string(&fields)
                .ok()
                .map(|j| serde_json::json!(j));
            s.library.set_track_tag_overrides(id, fields).await?;
            if let Ok(track) = s.library.get_track(id).await {
                let op = sync_engine::track_overlay_op(
                    &s.clock,
                    &track.uid.0,
                    "tag_overrides_json",
                    sync_val,
                );
                let _ = s
                    .library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await;
            }
            if let Err(error) = sidecars::persist_metadata_for_track(&s, id).await {
                tracing::debug!(
                    target: "core::sidecars",
                    code = %error.code.as_str(),
                    "persisting tag overrides sidecar failed"
                );
            }
            Ok(())
        })
        .await?;
        self.emit_library_changed();
        Ok(())
    }

    /// 清除手工标签覆盖层。
    pub async fn clear_track_tag_overrides(&self, id: TrackId) -> Result<()> {
        let id = id.require_library_track("清除标签覆盖层")?.track_id();
        let s = self.services.clone();
        self.run(async move {
            s.library.clear_track_tag_overrides(id).await?;
            if let Ok(track) = s.library.get_track(id).await {
                let op = sync_engine::track_overlay_op(
                    &s.clock,
                    &track.uid.0,
                    "tag_overrides_json",
                    None,
                );
                let _ = s
                    .library
                    .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                    .await;
            }
            if let Err(error) = sidecars::persist_metadata_for_track(&s, id).await {
                tracing::debug!(
                    target: "core::sidecars",
                    code = %error.code.as_str(),
                    "clearing tag overrides sidecar failed"
                );
            }
            Ok(())
        })
        .await?;
        self.emit_library_changed();
        Ok(())
    }

    /// 把当前覆盖层写回音频文件（先备份，失败时尝试自动恢复）。
    pub async fn write_track_tags(&self, id: TrackId) -> Result<TagWriteResult> {
        let id = id.require_library_track("写回音频文件标签")?.track_id();
        let s = self.services.clone();
        let result = self
            .run(async move { s.library.write_track_tags(id).await })
            .await?;
        self.emit_library_changed();
        Ok(result)
    }

    /// 从备份恢复上一份原标签；成功后清除覆盖层并写入同步操作与侧车元数据。
    pub async fn restore_track_tags(&self, id: TrackId) -> Result<TagWriteResult> {
        let id = id.require_library_track("恢复音频文件标签")?.track_id();
        let s = self.services.clone();
        let result = self
            .run(async move {
                let result = s.library.restore_track_tags(id).await?;
                if let Ok(track) = s.library.get_track(id).await {
                    let op = sync_engine::track_overlay_op(
                        &s.clock,
                        &track.uid.0,
                        "tag_overrides_json",
                        None,
                    );
                    let _ = s
                        .library
                        .enqueue_sync_op(op.hlc.to_string(), op_json(&op)?)
                        .await;
                }
                if let Err(error) = sidecars::persist_metadata_for_track(&s, id).await {
                    tracing::debug!(
                        target: "core::sidecars",
                        code = %error.code.as_str(),
                        "updating sidecar after tag restore failed"
                    );
                }
                Ok(result)
            })
            .await?;
        self.emit_library_changed();
        Ok(result)
    }

    /// 批量写回，逐项返回；单首失败或非资料库合成 ID 不影响其余曲目。
    pub async fn batch_write_track_tags(
        &self,
        ids: Vec<TrackId>,
    ) -> Result<Vec<BatchTagWriteItem>> {
        let mut valid_ids = Vec::with_capacity(ids.len());
        let mut rejected: Vec<(usize, BatchTagWriteItem)> = Vec::new();
        for (idx, id) in ids.iter().copied().enumerate() {
            match id.require_library_track("写回音频文件标签") {
                Ok(lib_id) => valid_ids.push(lib_id.track_id()),
                Err(err) => rejected.push((
                    idx,
                    BatchTagWriteItem {
                        track_id: id,
                        result: None,
                        error_code: Some(err.code),
                        error: Some(err.message),
                    },
                )),
            }
        }
        let s = self.services.clone();
        let mut written = if valid_ids.is_empty() {
            Vec::new()
        } else {
            self.run(async move { s.library.batch_write_track_tags(valid_ids).await })
                .await?
        };
        let results = if rejected.is_empty() {
            written
        } else {
            let mut merged = Vec::with_capacity(ids.len());
            let mut written_iter = written.drain(..);
            let mut rejected_iter = rejected.into_iter().peekable();
            for idx in 0..ids.len() {
                if rejected_iter.peek().is_some_and(|(r_idx, _)| *r_idx == idx) {
                    if let Some((_, item)) = rejected_iter.next() {
                        merged.push(item);
                    }
                } else if let Some(item) = written_iter.next() {
                    merged.push(item);
                }
            }
            merged
        };
        if results.iter().any(|item| item.result.is_some()) {
            self.emit_library_changed();
        }
        Ok(results)
    }
}

impl LekisCore {
    /// 给曲目写覆盖层（补全结果 / 手动修正，不改原文件）。
    pub async fn set_track_overlay(
        &self,
        id: TrackId,
        overlay: Option<TrackOverlay>,
    ) -> Result<()> {
        self.library().set_track_overlay(id, overlay).await
    }

    /// 读手工标签覆盖层（LIB-13）。没有覆盖层返回 `None`。
    pub async fn track_tag_overrides(&self, id: TrackId) -> Result<Option<TrackTagOverrides>> {
        self.library().track_tag_overrides(id).await
    }

    /// 读本地文件里的现有标签（编辑对话框预填用，不读覆盖层）。
    pub async fn read_track_file_tags(&self, id: TrackId) -> Result<TrackTagOverrides> {
        self.library().read_track_file_tags(id).await
    }

    /// 保存手工标签覆盖层（只改资料库，不碰文件）。
    pub async fn set_track_tag_overrides(
        &self,
        id: TrackId,
        fields: TrackTagOverrides,
    ) -> Result<()> {
        self.library().set_track_tag_overrides(id, fields).await
    }

    /// 清除手工标签覆盖层。
    pub async fn clear_track_tag_overrides(&self, id: TrackId) -> Result<()> {
        self.library().clear_track_tag_overrides(id).await
    }

    /// 把当前覆盖层写回音频文件（先备份，失败时尝试自动恢复）。
    pub async fn write_track_tags(&self, id: TrackId) -> Result<TagWriteResult> {
        self.library().write_track_tags(id).await
    }

    /// 从备份恢复上一份原标签；成功后清除覆盖层。
    pub async fn restore_track_tags(&self, id: TrackId) -> Result<TagWriteResult> {
        self.library().restore_track_tags(id).await
    }

    /// 批量写回，逐项返回；单首失败不影响其余曲目。
    pub async fn batch_write_track_tags(
        &self,
        ids: Vec<TrackId>,
    ) -> Result<Vec<BatchTagWriteItem>> {
        self.library().batch_write_track_tags(ids).await
    }
}
