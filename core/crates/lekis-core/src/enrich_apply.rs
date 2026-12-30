//! 将已入库的待确认补全候选实际应用到资料库（歌词 / 标签覆盖层 / 封面）。
//!
//! 本模块仅负责内容落盘与资料库关联，不修改 `enrich_candidate.state`，
//! 也不提前调用 `dismiss_stale_artwork_candidates()`；候选状态流转（`accepted` /
//! `rejected`）与过期候选清理统一由 `services::library::enrich_candidates` 掌控，
//! 确保被接受的封面候选准确记为 `accepted` 而非被误标为 `rejected`。

use crate::enrich::{
    format_from_str, hint_for, plugin_only_track, store_artwork_batch_item,
    store_artwork_bytes_batch_item, ArtworkTarget,
};
use crate::platform::CredentialStore;
use lekis_enrich::TrackHint;
use lekis_library::{EnrichCandidateRow, Library};
use lekis_types::{LekisError, Lyrics, LyricsFormat, Result, TrackOverlay};
use std::path::Path;

/// 应用一条已经入库的待确认候选（用户点"接受"或"全部接受"时调用）。
///
/// 支持 `lyrics`（直接入库）、`tags`（写覆盖层）和 `artwork`（下载 → 缩略图 → 设成曲目 /
/// 专辑封面）；其余类型保持只改状态的向前兼容语义。
pub(crate) async fn apply_candidate_with_credentials(
    cache_dir: &Path,
    library: &Library,
    credentials: Option<&dyn CredentialStore>,
    row: &EnrichCandidateRow,
) -> Result<()> {
    match row.kind.as_str() {
        "lyrics" => {
            let value: serde_json::Value = serde_json::from_str(&row.payload_json)
                .map_err(|e| LekisError::invalid(format!("候选内容不是合法 JSON：{e}")))?;
            let content = value
                .get("content")
                .and_then(|v| v.as_str())
                .ok_or_else(|| LekisError::invalid("歌词候选缺少 content"))?;
            let format = value
                .get("format")
                .and_then(|v| v.as_str())
                .map(format_from_str)
                .unwrap_or(LyricsFormat::Lrc);
            let Some(track_id) = row.track_id else {
                return Err(LekisError::invalid("歌词候选缺少曲目"));
            };
            let track_id = track_id.require_library_track("应用歌词候选")?.track_id();
            library
                .save_selected_lyrics(
                    track_id,
                    Lyrics {
                        format,
                        content: content.to_string(),
                        source: row.source.clone(),
                        offset_ms: 0,
                        confidence: row.score,
                    },
                )
                .await?;
            Ok(())
        }
        "tags" => {
            let overlay: TrackOverlay = serde_json::from_str(&row.payload_json)
                .map_err(|e| LekisError::invalid(format!("覆盖层候选格式不对：{e}")))?;
            let Some(track_id) = row.track_id else {
                return Err(LekisError::invalid("覆盖层候选缺少曲目"));
            };
            let track_id = track_id.require_library_track("应用标签候选")?.track_id();
            library.set_track_overlay(track_id, Some(overlay)).await
        }
        "artwork" => {
            let validated_track_id = match row.track_id {
                Some(id) => Some(id.require_library_track("应用封面候选")?.track_id()),
                None => None,
            };
            if let Some(id) = validated_track_id {
                if plugin_only_track(library, id).await? {
                    return Err(LekisError::unsupported(
                        "在线音源使用网站封面，不应用本地专辑封面候选",
                    ));
                }
            }
            let value: serde_json::Value = serde_json::from_str(&row.payload_json)
                .map_err(|e| LekisError::invalid(format!("候选内容不是合法 JSON：{e}")))?;
            let url = value
                .get("url")
                .and_then(|v| v.as_str())
                .filter(|u| !u.is_empty())
                .ok_or_else(|| LekisError::invalid("封面候选缺少 url"))?;
            if validated_track_id.is_none() && row.album_id.is_none() {
                return Err(LekisError::invalid("封面候选既没有曲目也没有专辑"));
            }
            // 用户亲手确认的：曲目封面总是替换；只针对专辑的候选替换专辑封面，
            // 针对曲目的候选只在专辑还没有封面时顺便补上。
            let target = ArtworkTarget {
                track_id: validated_track_id,
                album_id: row.album_id,
                replace_album: validated_track_id.is_none(),
            };
            // 若该候选来自自定义 DirectImage 源，使用完整鉴权客户端（Bearer/Header/Query/{api_key}）拉图。
            if let Some(custom_id) = row.source.strip_prefix("custom:") {
                let custom_apis = crate::enrich_providers::load_custom_apis(library).await;
                if let Some(cfg) = custom_apis.iter().find(|c| {
                    c.id == custom_id
                        && c.kind == lekis_enrich::custom_api::CustomApiKind::Artwork
                        && c.response_mode
                            == lekis_enrich::custom_api::CustomApiResponseMode::DirectImage
                }) {
                    let hint = if let Some(tid) = validated_track_id {
                        let track = library.get_track(tid).await?;
                        hint_for(&track, library).await?
                    } else if let Some(aid) = row.album_id {
                        let album = library.get_album(aid).await?;
                        let artists = album
                            .artist_line
                            .split(" / ")
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                            .map(str::to_string)
                            .collect();
                        TrackHint {
                            title: String::new(),
                            artists,
                            album: Some(album.title),
                            duration_ms: 0,
                            mbid_recording: None,
                            mbid_release: album.mbid_release,
                        }
                    } else {
                        TrackHint::default()
                    };
                    let secret = credentials.and_then(|c| c.get(&cfg.credential_ref()));
                    let raw = lekis_enrich::custom_api::fetch_custom_direct_image(
                        cfg,
                        secret.as_deref(),
                        &hint,
                    )
                    .await?;
                    // 不在此处提前 dismiss_stale：调用方先将当前候选标为 accepted，再清理同目标其余候选。
                    store_artwork_bytes_batch_item(cache_dir, library, target, raw, "user").await?;
                    return Ok(());
                }
            }
            // Accepted artwork is an explicit user choice, protected from automatic replacement.
            store_artwork_batch_item(cache_dir, library, target, url, "user").await?;
            Ok(())
        }
        _ => Ok(()),
    }
}
