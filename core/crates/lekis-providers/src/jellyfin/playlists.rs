//! Jellyfin / Emby 歌单同步实现。
//!
//! 关键差异：
//! - `create_playlist`：Emby 4.8/4.9 要求 `POST /Playlists` 通过 query 参数（`Name`, `Ids`,
//!   `MediaType=Audio`, `UserId`）+ 空请求体创建；Jellyfin 使用 JSON 请求体。
//! - `delete_playlist`：Emby 规范路由为 `DELETE /Items?Ids={id}`（404/405 时回退 `DELETE /Items/{id}`）；
//!   Jellyfin 使用 `DELETE /Items/{id}`。

use super::parse::{parse_create_playlist_response, parse_items_response};
use super::{encode_path_segment, Jellyfin, ServerFlavor};
use crate::http;
use crate::RemotePlaylist;
use lekis_types::{ErrorCode, LekisError, Result};

impl Jellyfin {
    pub(super) async fn list_playlists_impl(&self) -> Result<Vec<RemotePlaylist>> {
        let base = self.resolve_base_url().await?;
        let user_id = self
            .user_id()
            .await
            .ok_or_else(|| LekisError::new(ErrorCode::Auth, "jellyfin user id unavailable"))?;
        let url = self.url_at(
            base,
            &format!("/Users/{}/Items", encode_path_segment(&user_id)),
            &[
                ("IncludeItemTypes", "Playlist".to_string()),
                ("Recursive", "true".to_string()),
                ("Fields", "ChildCount,Overview".to_string()),
            ],
        )?;
        let body = self.get_text(url, "jellyfin list playlists").await?;
        let parsed = parse_items_response(&body, "jellyfin list playlists")?;
        Ok(parsed
            .items
            .into_iter()
            .filter(|item| !item.id.trim().is_empty())
            .map(|item| RemotePlaylist {
                external_id: item.id.trim().to_string(),
                name: item.name,
                comment: item.overview.filter(|s| !s.trim().is_empty()),
                track_count: item.child_count.unwrap_or(0),
                track_external_ids: Vec::new(),
            })
            .collect())
    }

    pub(super) async fn get_playlist_impl(&self, playlist_id: &str) -> Result<RemotePlaylist> {
        if playlist_id.trim().is_empty() {
            return Err(LekisError::invalid("empty playlist ID"));
        }
        let base = self.resolve_base_url().await?;
        let user_id = self
            .user_id()
            .await
            .ok_or_else(|| LekisError::new(ErrorCode::Auth, "jellyfin user id unavailable"))?;
        let url = self.url_at(
            base,
            &format!("/Playlists/{}/Items", encode_path_segment(playlist_id)),
            &[
                ("UserId", user_id),
                ("Fields", "PlaylistItemId".to_string()),
            ],
        )?;
        let body = self.get_text(url, "jellyfin get playlist").await?;
        let parsed = parse_items_response(&body, "jellyfin get playlist")?;
        let track_external_ids: Vec<String> = parsed
            .items
            .into_iter()
            .map(|i| i.id.trim().to_string())
            .filter(|id| !id.is_empty())
            .collect();
        Ok(RemotePlaylist {
            external_id: playlist_id.to_string(),
            name: String::new(),
            comment: None,
            track_count: track_external_ids.len() as u32,
            track_external_ids,
        })
    }

    pub(super) async fn create_playlist_impl(
        &self,
        name: &str,
        track_external_ids: &[String],
    ) -> Result<RemotePlaylist> {
        let name = name.trim();
        if name.is_empty() {
            return Err(LekisError::invalid("empty playlist name"));
        }
        let base = self.resolve_base_url().await?;
        let user_id = self
            .user_id()
            .await
            .ok_or_else(|| LekisError::new(ErrorCode::Auth, "jellyfin user id unavailable"))?;

        let response = match self.flavor {
            ServerFlavor::Emby => {
                let mut query = vec![
                    ("Name", name.to_string()),
                    ("MediaType", "Audio".to_string()),
                    ("UserId", user_id),
                ];
                if !track_external_ids.is_empty() {
                    query.push(("Ids", track_external_ids.join(",")));
                }
                let url = self.url_at(base, "/Playlists", &query)?;
                self.with_auth(self.client.post(url))
                    .send()
                    .await
                    .map_err(http::network)?
            }
            ServerFlavor::Jellyfin => {
                let url = self.url_at(base, "/Playlists", &[])?;
                let body = serde_json::json!({
                    "Name": name,
                    "Ids": track_external_ids,
                    "UserId": user_id,
                    "MediaType": "Audio",
                });
                self.with_auth(self.client.post(url))
                    .json(&body)
                    .send()
                    .await
                    .map_err(http::network)?
            }
        };

        http::ensure_status(&response, "jellyfin create playlist")?;
        let text = response.text().await.map_err(http::network)?;
        let created = parse_create_playlist_response(&text);
        Ok(RemotePlaylist {
            external_id: created.id,
            name: name.to_string(),
            comment: None,
            track_count: track_external_ids.len() as u32,
            track_external_ids: track_external_ids.to_vec(),
        })
    }

    pub(super) async fn add_to_playlist_impl(
        &self,
        playlist_id: &str,
        track_external_ids: &[String],
    ) -> Result<()> {
        if playlist_id.trim().is_empty() || track_external_ids.is_empty() {
            return Ok(());
        }
        let base = self.resolve_base_url().await?;
        let user_id = self
            .user_id()
            .await
            .ok_or_else(|| LekisError::new(ErrorCode::Auth, "jellyfin user id unavailable"))?;
        let url = self.url_at(
            base,
            &format!("/Playlists/{}/Items", encode_path_segment(playlist_id)),
            &[("Ids", track_external_ids.join(",")), ("UserId", user_id)],
        )?;
        let response = self
            .with_auth(self.client.post(url))
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&response, "jellyfin add to playlist")
    }

    pub(super) async fn remove_from_playlist_impl(
        &self,
        playlist_id: &str,
        track_external_id: &str,
        index: Option<usize>,
    ) -> Result<()> {
        if playlist_id.trim().is_empty() {
            return Err(LekisError::invalid("empty playlist ID"));
        }
        let base = self.resolve_base_url().await?;
        let user_id = self
            .user_id()
            .await
            .ok_or_else(|| LekisError::new(ErrorCode::Auth, "jellyfin user id unavailable"))?;
        let list_url = self.url_at(
            base,
            &format!("/Playlists/{}/Items", encode_path_segment(playlist_id)),
            &[
                ("UserId", user_id),
                ("Fields", "PlaylistItemId".to_string()),
            ],
        )?;
        let body = self.get_text(list_url, "jellyfin playlist entries").await?;
        let parsed = parse_items_response(&body, "jellyfin playlist entries")?;
        let entry_id = index
            .and_then(|idx| parsed.items.get(idx))
            .filter(|item| item.id == track_external_id)
            .or_else(|| {
                parsed
                    .items
                    .iter()
                    .find(|item| item.id == track_external_id)
            })
            .and_then(|item| {
                item.playlist_item_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string)
                    .or_else(|| (!item.id.trim().is_empty()).then(|| item.id.trim().to_string()))
            });
        let Some(entry_id) = entry_id else {
            return Ok(());
        };
        let url = self.url_at(
            base,
            &format!("/Playlists/{}/Items", encode_path_segment(playlist_id)),
            &[("EntryIds", entry_id)],
        )?;
        let response = self
            .with_auth(self.client.delete(url))
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&response, "jellyfin remove from playlist")
    }

    pub(super) async fn delete_playlist_impl(&self, playlist_id: &str) -> Result<()> {
        if playlist_id.trim().is_empty() {
            return Err(LekisError::invalid("empty playlist ID"));
        }
        let base = self.resolve_base_url().await?;
        if self.flavor == ServerFlavor::Emby {
            let query_url = self.url_at(base, "/Items", &[("Ids", playlist_id.to_string())])?;
            let response = self
                .with_auth(self.client.delete(query_url))
                .send()
                .await
                .map_err(http::network)?;
            if response.status() != reqwest::StatusCode::NOT_FOUND
                && response.status() != reqwest::StatusCode::METHOD_NOT_ALLOWED
            {
                return http::ensure_status(&response, "emby delete playlist");
            }
        }
        let url = self.url_at(
            base,
            &format!("/Items/{}", encode_path_segment(playlist_id)),
            &[],
        )?;
        let response = self
            .with_auth(self.client.delete(url))
            .send()
            .await
            .map_err(http::network)?;
        http::ensure_status(&response, "jellyfin delete playlist")
    }
}
