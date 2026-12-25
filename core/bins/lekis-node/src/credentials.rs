//! 持久化加密凭据存储（NOD-01）：使用 `ring` AES-256-GCM 加密保存在本地文件，
//! 密钥优先来自 `LEKIS_CREDENTIAL_KEY` 环境变量，未配置时自动在 `<data_dir>/credentials.key`
//! 生成 256 位随机密钥（Unix `0600` 权限）。
//!
//! 绝不向日志输出密钥或凭据明文。

use base64::Engine as _;
use lekis_core::CredentialStore;
use lekis_types::{ErrorCode, LekisError, Result};
use ring::aead::{Aad, LessSafeKey, Nonce, UnboundKey, AES_256_GCM, NONCE_LEN};
use ring::rand::{SecureRandom, SystemRandom};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// 可选环境变量：显式提供加密主密钥（64 位十六进制、32 字节 Base64 或任意口令）。
const CREDENTIAL_KEY_ENV: &str = "LEKIS_CREDENTIAL_KEY";

/// 密钥文件名（仅当未通过环境变量提供时自动创建）。
const KEY_FILE_NAME: &str = "credentials.key";

/// 加密凭据文件名。
const STORE_FILE_NAME: &str = "credentials.enc";

/// AES-256-GCM 关联认证数据（防跨用途重放）。
const AAD_LABEL: &[u8] = b"lekis-node-credentials-v1";

/// 落盘 JSON 信封格式。
#[derive(Debug, Serialize, Deserialize)]
struct EncryptedEnvelope {
    version: u8,
    nonce: String,
    ciphertext: String,
}

/// 基于 AES-256-GCM 的本地加密凭据库，实现 [`CredentialStore`]。
pub(crate) struct FileCredentialStore {
    key: LessSafeKey,
    store_path: PathBuf,
    entries: Mutex<BTreeMap<String, String>>,
    rng: SystemRandom,
}

impl FileCredentialStore {
    /// 打开或初始化 `<data_dir>/credentials.enc`。
    pub(crate) fn open(data_dir: &Path) -> Result<Self> {
        fs::create_dir_all(data_dir)?;
        set_dir_permissions(data_dir)?;
        let key_bytes = load_or_create_key(data_dir)?;
        Self::open_with_key_bytes(data_dir, key_bytes)
    }

    /// 使用指定 32 字节密钥打开加密凭据库（方便单元测试隔离环境变量）。
    pub(crate) fn open_with_key_bytes(data_dir: &Path, key_bytes: [u8; 32]) -> Result<Self> {
        fs::create_dir_all(data_dir)?;
        set_dir_permissions(data_dir)?;
        let unbound = UnboundKey::new(&AES_256_GCM, &key_bytes)
            .map_err(|_| LekisError::internal("failed to initialize AES-256-GCM key"))?;
        let key = LessSafeKey::new(unbound);
        let store_path = data_dir.join(STORE_FILE_NAME);
        let entries = if store_path.exists() {
            read_and_decrypt(&store_path, &key)?
        } else {
            BTreeMap::new()
        };
        Ok(Self {
            key,
            store_path,
            entries: Mutex::new(entries),
            rng: SystemRandom::new(),
        })
    }

    /// 将当前凭据表以全新随机 nonce 加密并原子替换落盘。
    fn persist_locked(&self, entries: &BTreeMap<String, String>) -> Result<()> {
        let mut plaintext = serde_json::to_vec(entries)
            .map_err(|e| LekisError::internal(format!("serialize credentials failed: {e}")))?;

        let mut nonce_bytes = [0u8; NONCE_LEN];
        self.rng
            .fill(&mut nonce_bytes)
            .map_err(|_| LekisError::internal("CSPRNG failed while generating nonce"))?;
        let nonce = Nonce::assume_unique_for_key(nonce_bytes);

        self.key
            .seal_in_place_append_tag(nonce, Aad::from(AAD_LABEL), &mut plaintext)
            .map_err(|_| LekisError::internal("failed to encrypt credentials store"))?;

        let envelope = EncryptedEnvelope {
            version: 1,
            nonce: base64::engine::general_purpose::STANDARD.encode(nonce_bytes),
            ciphertext: base64::engine::general_purpose::STANDARD.encode(&plaintext),
        };
        let encoded = serde_json::to_vec_pretty(&envelope).map_err(|e| {
            LekisError::internal(format!("encode credentials envelope failed: {e}"))
        })?;

        write_atomic_secret_file(&self.store_path, &encoded)
    }
}

impl CredentialStore for FileCredentialStore {
    fn get(&self, key: &str) -> Option<String> {
        self.entries.lock().ok()?.get(key).cloned()
    }

    fn set(&self, key: &str, secret: &str) -> Result<()> {
        let mut entries = self
            .entries
            .lock()
            .map_err(|_| LekisError::internal("credential store lock poisoned"))?;
        let mut next = entries.clone();
        next.insert(key.to_string(), secret.to_string());
        self.persist_locked(&next)?;
        *entries = next;
        Ok(())
    }

    fn delete(&self, key: &str) -> Result<()> {
        let mut entries = self
            .entries
            .lock()
            .map_err(|_| LekisError::internal("credential store lock poisoned"))?;
        if !entries.contains_key(key) {
            return Ok(());
        }
        let mut next = entries.clone();
        next.remove(key);
        self.persist_locked(&next)?;
        *entries = next;
        Ok(())
    }
}

/// 将环境变量字符串解析或派生为 32 字节主密钥。
pub(crate) fn derive_key_from_env_str(raw: &str) -> [u8; 32] {
    let trimmed = raw.trim();
    if trimmed.len() == 64 {
        if let Ok(bytes) = hex::decode(trimmed) {
            if let Ok(arr) = <[u8; 32]>::try_from(bytes) {
                return arr;
            }
        }
    }
    if let Ok(bytes) = base64::engine::general_purpose::STANDARD.decode(trimmed) {
        if let Ok(arr) = <[u8; 32]>::try_from(bytes) {
            return arr;
        }
    }
    let mut ctx = ring::digest::Context::new(&ring::digest::SHA256);
    ctx.update(b"lekis-node-cred-key-v1:");
    ctx.update(trimmed.as_bytes());
    let digest = ctx.finish();
    let mut out = [0u8; 32];
    out.copy_from_slice(digest.as_ref());
    out
}

fn load_or_create_key(data_dir: &Path) -> Result<[u8; 32]> {
    if let Ok(env_key) = std::env::var(CREDENTIAL_KEY_ENV) {
        if !env_key.trim().is_empty() {
            return Ok(derive_key_from_env_str(&env_key));
        }
    }

    let key_path = data_dir.join(KEY_FILE_NAME);
    if key_path.exists() {
        let raw = fs::read_to_string(&key_path)?;
        let decoded = hex::decode(raw.trim()).map_err(|_| {
            LekisError::new(
                ErrorCode::InvalidArgument,
                "credentials.key is corrupted (expected 64 hex chars)",
            )
        })?;
        return <[u8; 32]>::try_from(decoded).map_err(|_| {
            LekisError::new(
                ErrorCode::InvalidArgument,
                "credentials.key must contain exactly 32 bytes",
            )
        });
    }

    let mut key = [0u8; 32];
    SystemRandom::new()
        .fill(&mut key)
        .map_err(|_| LekisError::internal("CSPRNG failed while creating credentials.key"))?;
    let encoded = hex::encode(key);
    write_atomic_secret_file(&key_path, encoded.as_bytes())?;
    tracing::info!(
        target: "node",
        path = %key_path.display(),
        "created local encrypted credential keyfile"
    );
    Ok(key)
}

fn read_and_decrypt(path: &Path, key: &LessSafeKey) -> Result<BTreeMap<String, String>> {
    let raw = fs::read(path)?;
    let envelope: EncryptedEnvelope = serde_json::from_slice(&raw).map_err(|e| {
        LekisError::new(
            ErrorCode::Auth,
            format!("credentials.enc format invalid: {e}"),
        )
    })?;
    if envelope.version != 1 {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            format!("unsupported credentials.enc version: {}", envelope.version),
        ));
    }
    let nonce_vec = base64::engine::general_purpose::STANDARD
        .decode(envelope.nonce.trim())
        .map_err(|_| LekisError::new(ErrorCode::Auth, "credentials.enc nonce is invalid"))?;
    let nonce_arr: [u8; NONCE_LEN] = nonce_vec
        .try_into()
        .map_err(|_| LekisError::new(ErrorCode::Auth, "credentials.enc nonce length invalid"))?;
    let mut ciphertext = base64::engine::general_purpose::STANDARD
        .decode(envelope.ciphertext.trim())
        .map_err(|_| LekisError::new(ErrorCode::Auth, "credentials.enc ciphertext is invalid"))?;
    let nonce = Nonce::assume_unique_for_key(nonce_arr);
    let plaintext = key
        .open_in_place(nonce, Aad::from(AAD_LABEL), &mut ciphertext)
        .map_err(|_| {
            LekisError::new(
                ErrorCode::Auth,
                "failed to decrypt credentials.enc (wrong key or tampered file)",
            )
        })?;
    serde_json::from_slice(plaintext).map_err(|e| {
        LekisError::new(
            ErrorCode::Database,
            format!("decrypted credentials payload is invalid JSON: {e}"),
        )
    })
}

fn set_dir_permissions(dir: &Path) -> Result<()> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(dir, fs::Permissions::from_mode(0o700))?;
    }
    #[cfg(not(unix))]
    {
        let _ = dir;
    }
    Ok(())
}

fn write_atomic_secret_file(path: &Path, bytes: &[u8]) -> Result<()> {
    let parent = path
        .parent()
        .ok_or_else(|| LekisError::internal("secret file has no parent directory"))?;
    fs::create_dir_all(parent)?;
    let tmp_name = format!(
        ".{}.{}.tmp",
        path.file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("secret"),
        std::process::id()
    );
    let tmp_path = parent.join(tmp_name);
    #[cfg(unix)]
    {
        use std::io::Write;
        use std::os::unix::fs::OpenOptionsExt;
        let mut file = fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .mode(0o600)
            .open(&tmp_path)?;
        file.write_all(bytes)?;
        file.sync_all()?;
    }
    #[cfg(not(unix))]
    {
        use std::io::Write;
        let mut file = fs::OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(&tmp_path)?;
        file.write_all(bytes)?;
        file.sync_all()?;
    }
    fs::rename(&tmp_path, path)?;
    Ok(())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    static SEQ: AtomicU32 = AtomicU32::new(0);

    fn temp_dir(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "lekis-node-creds-{tag}-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, Ordering::SeqCst)
        ));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn credentials_persist_encrypted_across_restarts_and_reject_tampering() {
        let dir = temp_dir("roundtrip");
        let key = [0x42u8; 32];

        {
            let store = FileCredentialStore::open_with_key_bytes(&dir, key).unwrap();
            assert_eq!(store.get("smb:nas"), None);
            store.set("smb:nas", "super-secret-password").unwrap();
            store.set("subsonic:main", "api-token-999").unwrap();
            assert_eq!(
                store.get("smb:nas").as_deref(),
                Some("super-secret-password")
            );
        }

        // Ciphertext on disk must not expose plaintext secrets.
        let disk_raw = fs::read_to_string(dir.join(STORE_FILE_NAME)).unwrap();
        assert!(!disk_raw.contains("super-secret-password"));
        assert!(!disk_raw.contains("api-token-999"));

        // Reopen with same key recovers all entries.
        {
            let reopened = FileCredentialStore::open_with_key_bytes(&dir, key).unwrap();
            assert_eq!(
                reopened.get("smb:nas").as_deref(),
                Some("super-secret-password")
            );
            assert_eq!(
                reopened.get("subsonic:main").as_deref(),
                Some("api-token-999")
            );
            reopened.delete("smb:nas").unwrap();
            assert_eq!(reopened.get("smb:nas"), None);
        }

        // Deletion persists across restart.
        {
            let reopened = FileCredentialStore::open_with_key_bytes(&dir, key).unwrap();
            assert_eq!(reopened.get("smb:nas"), None);
            assert_eq!(
                reopened.get("subsonic:main").as_deref(),
                Some("api-token-999")
            );
        }

        // Wrong key fails loudly instead of silently resetting.
        let wrong = FileCredentialStore::open_with_key_bytes(&dir, [0x99u8; 32]);
        assert!(wrong.is_err());

        // Tampered ciphertext fails authentication tag check.
        let mut parsed: serde_json::Value = serde_json::from_str(&disk_raw).unwrap();
        let ct = parsed["ciphertext"].as_str().unwrap();
        let mut bytes = base64::engine::general_purpose::STANDARD
            .decode(ct)
            .unwrap();
        bytes[0] ^= 0x01;
        parsed["ciphertext"] =
            serde_json::Value::String(base64::engine::general_purpose::STANDARD.encode(bytes));
        let tampered = serde_json::to_string(&parsed).unwrap();
        fs::write(dir.join(STORE_FILE_NAME), tampered).unwrap();
        assert!(FileCredentialStore::open_with_key_bytes(&dir, key).is_err());

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn key_derivation_handles_hex_base64_and_passphrase() {
        let hex_key = "0123456789abcdef".repeat(4);
        assert_eq!(hex::encode(derive_key_from_env_str(&hex_key)), hex_key);

        let raw_bytes = [7u8; 32];
        let b64 = base64::engine::general_purpose::STANDARD.encode(raw_bytes);
        assert_eq!(derive_key_from_env_str(&b64), raw_bytes);

        let pass_a = derive_key_from_env_str("my-nas-passphrase");
        let pass_b = derive_key_from_env_str("my-nas-passphrase");
        let pass_c = derive_key_from_env_str("other-passphrase");
        assert_eq!(pass_a, pass_b);
        assert_ne!(pass_a, pass_c);
    }

    #[test]
    fn auto_generated_keyfile_roundtrips() {
        let dir = temp_dir("keyfile");
        let key1 = load_or_create_key(&dir).unwrap();
        let key2 = load_or_create_key(&dir).unwrap();
        assert_eq!(key1, key2);
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = fs::metadata(dir.join(KEY_FILE_NAME))
                .unwrap()
                .permissions()
                .mode()
                & 0o777;
            assert_eq!(mode, 0o600);
        }
        let _ = fs::remove_dir_all(&dir);
    }
}
