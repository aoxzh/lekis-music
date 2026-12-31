//! 媒体服务器（Jellyfin / Emby）用户名密码登录与安全令牌落盘。
//!
//! 令牌在 Rust 侧通过 [`lekis_providers::jellyfin::Jellyfin::authenticate_with_password`] 换取后，
//! 直接写入平台加密凭据库（`CredentialStore`），绝不通过 FFI 回传给 Dart 层。

use super::{forget_sources_using, SourceService, TEST_SOURCE_TIMEOUT};
use crate::{resolver, runtime::Services, LekisCore};
use lekis_types::{ErrorCode, LekisError, Result, SourceConfig, SourceKind};
use std::sync::Arc;

/// 取（或构造）某个服务器源的客户端并写入核心缓存（需在核心 tokio 运行时内调用）。
pub(super) fn server_for_services(
    s: &Services,
    source: &SourceConfig,
) -> Result<Arc<dyn lekis_providers::MediaServer>> {
    if let Ok(map) = s.servers.lock() {
        if let Some(id) = source.id {
            if let Some(server) = map.get(&id) {
                return Ok(server.clone());
            }
        }
    }
    let server: Arc<dyn lekis_providers::MediaServer> = Arc::from(resolver::build_server(
        source,
        s.platform.credentials.as_ref(),
    )?);
    if let (Ok(mut map), Some(id)) = (s.servers.lock(), source.id) {
        map.insert(id, server.clone());
    }
    Ok(server)
}

/// Jellyfin / Emby 用户名密码登录结果（不含 AccessToken）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MediaServerLoginResult {
    /// 解析到的服务器用户 ID（供保存至 `options["user_id"]`）。
    pub user_id: String,
    /// 服务器展示名称（可选，从 `/System/Info` 尽力获取）。
    pub server_name: Option<String>,
    /// 探测并规范化后的基地址（例如带 `/emby` 前缀）。
    pub resolved_base_url: String,
}

impl SourceService {
    /// 使用用户名和密码登录 Jellyfin / Emby 服务器，并将 AccessToken 直接写入 `credential_ref`。
    ///
    /// - 仅接受 [`SourceKind::Jellyfin`] 与 [`SourceKind::Emby`]；
    /// - Emby 会自动探测 `/emby/Users/AuthenticateByName` 并回退根路径；
    /// - 成功后会清掉引用同一 `credential_ref` 的旧服务器连接缓存。
    pub async fn login_media_server(
        &self,
        kind: SourceKind,
        base_url: String,
        username: String,
        password: String,
        credential_ref: String,
    ) -> Result<MediaServerLoginResult> {
        if !matches!(kind, SourceKind::Jellyfin | SourceKind::Emby) {
            return Err(LekisError::invalid(format!(
                "only Jellyfin and Emby support username/password login: {kind:?}"
            )));
        }
        let credential_ref = credential_ref.trim().to_string();
        if credential_ref.is_empty() {
            return Err(LekisError::invalid("credential_ref must not be empty"));
        }
        if base_url.trim().is_empty() {
            return Err(LekisError::invalid("base_url must not be empty"));
        }
        if username.trim().is_empty() {
            return Err(LekisError::invalid("username must not be empty"));
        }

        let s = self.services.clone();
        self.run(async move {
            let auth = tokio::time::timeout(
                TEST_SOURCE_TIMEOUT,
                lekis_providers::jellyfin::Jellyfin::authenticate_with_password(
                    kind, &base_url, &username, &password,
                ),
            )
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, "media server login timed out"))??;

            s.platform
                .credentials
                .set(&credential_ref, &auth.access_token)?;
            forget_sources_using(&s, &credential_ref).await;

            Ok(MediaServerLoginResult {
                user_id: auth.user_id,
                server_name: auth.server_name,
                resolved_base_url: auth.resolved_base_url,
            })
        })
        .await
    }
}

impl LekisCore {
    /// 使用用户名和密码登录 Jellyfin / Emby 服务器，并将 AccessToken 直接写入 `credential_ref`。
    pub async fn login_media_server(
        &self,
        kind: SourceKind,
        base_url: String,
        username: String,
        password: String,
        credential_ref: String,
    ) -> Result<MediaServerLoginResult> {
        self.sources()
            .login_media_server(kind, base_url, username, password, credential_ref)
            .await
    }
}
