//! 由平台实现、注入核心的能力。
//!
//! 新增平台能力的步骤：在这里加 trait → 在 lekis-bridge 的 `src/api/` 里导出对应的接口和适配器 →
//! Dart 侧（`app/lib/src/platform/`）实现它。

use lekis_types::Result;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};

/// 凭据存储（系统钥匙串）。
///
/// - Android：Android Keystore + EncryptedSharedPreferences（或 DataStore + Tink）；
/// - Windows：Credential Manager（`Windows.Security.Credentials.PasswordVault`）；
/// - Linux：libsecret；
/// - lekis-node：加密的本地文件。
pub trait CredentialStore: Send + Sync {
    /// 读取。
    fn get(&self, key: &str) -> Option<String>;
    /// 写入。
    fn set(&self, key: &str, secret: &str) -> Result<()>;
    /// 删除。
    fn delete(&self, key: &str) -> Result<()>;
}

/// 内存实现（测试用）。
#[derive(Default)]
pub struct MemoryCredentialStore(Mutex<HashMap<String, String>>);

impl CredentialStore for MemoryCredentialStore {
    fn get(&self, key: &str) -> Option<String> {
        self.0.lock().ok()?.get(key).cloned()
    }

    fn set(&self, key: &str, secret: &str) -> Result<()> {
        if let Ok(mut m) = self.0.lock() {
            m.insert(key.to_string(), secret.to_string());
        }
        Ok(())
    }

    fn delete(&self, key: &str) -> Result<()> {
        if let Ok(mut m) = self.0.lock() {
            m.remove(key);
        }
        Ok(())
    }
}

/// 平台注入的精细网络与电量状态（SRC-14）。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct NetworkEnvironment {
    /// 基础连接是否处于移动网络 / 在外。
    pub away: bool,
    /// 当前是否计费网络（蜂窝或热点）。
    pub metered: bool,
    /// 设备是否处于低电量且未充电状态。
    pub low_battery: bool,
    /// 当前连接的 Wi-Fi SSID（拿不到或非 Wi-Fi 时为 `None`）。
    pub current_ssid: Option<String>,
}

impl NetworkEnvironment {
    /// 当前是否应暂停重型后台任务（扫描 / 自动下载）。
    pub fn should_throttle_background(&self, pause_on_metered: bool) -> bool {
        self.low_battery || (pause_on_metered && self.metered)
    }
}

/// 结合用户配置的家庭 SSID 列表，综合判定当前是否属于「在外」网络。
///
/// - 移动网络（`env.away == true`）直接判定为在外；
/// - 若用户配置了非空 `home_ssids` 且当前能拿到 `current_ssid`，则仅当 SSID 命中列表（不区分大小写、去首尾引号）才视作在家；
/// - 其余情况（未配置 SSID 列表或有线/无 SSID）沿用 `env.away`。
pub fn evaluate_network_away(env: &NetworkEnvironment, home_ssids_raw: Option<&str>) -> bool {
    if env.away {
        return true;
    }
    let Some(raw) = home_ssids_raw else {
        return false;
    };
    let configured: Vec<String> = raw
        .split([',', ';', '\n', '\r'])
        .map(|s| s.trim().trim_matches('"').to_lowercase())
        .filter(|s| !s.is_empty())
        .collect();
    if configured.is_empty() {
        return false;
    }
    let Some(ssid) = env
        .current_ssid
        .as_deref()
        .map(|s| s.trim().trim_matches('"').to_lowercase())
        .filter(|s| !s.is_empty() && s != "<unknown ssid>")
    else {
        return false;
    };
    !configured.iter().any(|home| home == &ssid)
}

/// 平台注入的全部能力。
#[derive(Clone)]
pub struct PlatformServices {
    /// 凭据存储。
    pub credentials: Arc<dyn CredentialStore>,
}

impl PlatformServices {
    /// 全部用内存实现（测试和 lekis-node 早期版本用）。
    pub fn in_memory() -> Self {
        Self {
            credentials: Arc::new(MemoryCredentialStore::default()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn evaluate_network_away_respects_home_ssids() {
        let cafe = NetworkEnvironment {
            away: false,
            metered: false,
            low_battery: false,
            current_ssid: Some("\"Starbucks-WiFi\"".into()),
        };
        assert!(!evaluate_network_away(&cafe, None));
        assert!(evaluate_network_away(&cafe, Some("Home5G, Home2.4G")));

        let home = NetworkEnvironment {
            current_ssid: Some("home5g".into()),
            ..cafe
        };
        assert!(!evaluate_network_away(&home, Some("Home5G, Home2.4G")));
    }
}
