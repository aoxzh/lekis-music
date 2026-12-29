//! 同步日志端到端加密（SYN-07）：AES-256-GCM + PBKDF2-HMAC-SHA256 + HKDF-SHA256。
//!
//! # 封装格式（`.cbor.zst.enc`）
//!
//! ```text
//! [0..4]   magic = b"LKSE"
//! [4]      envelope_version = 1
//! [5]      kdf_id = 1 (PBKDF2-HMAC-SHA256 -> HKDF-SHA256 -> AES-256-GCM)
//! [6..10]  pbkdf2_iterations (u32 big-endian, >= 10_000)
//! [10..26] kdf_salt (16 random bytes)
//! [26..38] nonce (12 random bytes)
//! [38..]   AES-256-GCM ciphertext || 16-byte tag
//! ```
//!
//! - 每次加密生成全新随机 96-bit `nonce`，并用 `HKDF-SHA256(salt = nonce, ikm = master_key)`
//!   派生每文件独立的 256-bit AES 密钥，彻底规避同一主密钥下的 nonce 复用风险；
//! - `AAD` 绑定封装头 38 字节 + `device_id` + 文件类型（`"log"` / `"snapshot"`），
//!   防止跨设备、跨类型篡改或降级攻击；
//! - 内存中按 `(kdf_salt, iterations)` 缓存 PBKDF2 派生出的 `master_key`，避免连续读写几十个分片时
//!   重复支付高迭代 KDF 开销。

use lekis_types::{ErrorCode, LekisError, Result};
use ring::aead::{self, Aad, LessSafeKey, Nonce, UnboundKey, AES_256_GCM, NONCE_LEN};
use ring::hkdf;
use ring::pbkdf2;
use ring::rand::{SecureRandom, SystemRandom};
use std::collections::HashMap;
use std::fmt;
use std::num::NonZeroU32;
use std::sync::Mutex;

/// 封装文件魔数。
const ENVELOPE_MAGIC: &[u8; 4] = b"LKSE";
/// 当前封装版本。
const ENVELOPE_VERSION: u8 = 1;
/// KDF 标识：`1 = PBKDF2-HMAC-SHA256 + HKDF-SHA256`。
const KDF_PBKDF2_HKDF_SHA256: u8 = 1;
/// KDF 盐长度（字节）。
const SALT_LEN: usize = 16;
/// 封装头总长度：`4 + 1 + 1 + 4 + 16 + 12 = 38` 字节。
const HEADER_LEN: usize = 4 + 1 + 1 + 4 + SALT_LEN + NONCE_LEN;
/// 默认 PBKDF2-HMAC-SHA256 迭代次数。
pub const DEFAULT_PBKDF2_ITERATIONS: u32 = 100_000;
/// 解密时允许的最低 PBKDF2 迭代次数（防止恶意降级）。
const MIN_PBKDF2_ITERATIONS: u32 = 10_000;
/// 允许的最高 PBKDF2 迭代次数（防止损坏或恶意封装头耗尽 CPU / 挂起工作线程）。
pub const MAX_PBKDF2_ITERATIONS: u32 = 2_000_000;
/// HKDF 域分离信息。
const HKDF_FILE_KEY_INFO: &[u8] = b"lekis-sync-aes256gcm-file-key-v1";

/// 派生主密钥缓存键：`(盐, PBKDF2 迭代次数)`。
type MasterKeyCacheKey = ([u8; SALT_LEN], u32);
/// 派生主密钥缓存表。
type MasterKeyCache = HashMap<MasterKeyCacheKey, [u8; 32]>;

/// 端到端同步加密配置（SYN-07）。
///
/// 刻意不把口令明文打印进 `Debug` 输出。
pub struct SyncEncryptionConfig {
    passphrase: String,
    iterations: u32,
    write_salt: [u8; SALT_LEN],
    master_keys: Mutex<MasterKeyCache>,
}

impl fmt::Debug for SyncEncryptionConfig {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SyncEncryptionConfig")
            .field("passphrase", &"***")
            .field("iterations", &self.iterations)
            .finish()
    }
}

impl SyncEncryptionConfig {
    /// 用用户口令创建默认强度的加密配置（`100_000` 次 PBKDF2-HMAC-SHA256）。
    pub fn from_passphrase(passphrase: impl Into<String>) -> Result<Self> {
        Self::with_iterations(passphrase, DEFAULT_PBKDF2_ITERATIONS)
    }

    /// 用指定 PBKDF2 迭代次数创建加密配置（至少 `10_000` 次）。
    pub fn with_iterations(passphrase: impl Into<String>, iterations: u32) -> Result<Self> {
        let passphrase = passphrase.into();
        if passphrase.is_empty() {
            return Err(LekisError::invalid("同步加密口令不能为空"));
        }
        if iterations < MIN_PBKDF2_ITERATIONS {
            return Err(LekisError::invalid(format!(
                "PBKDF2 迭代次数不能低于 {MIN_PBKDF2_ITERATIONS}"
            )));
        }
        if iterations > MAX_PBKDF2_ITERATIONS {
            return Err(LekisError::invalid(format!(
                "PBKDF2 迭代次数不能高于 {MAX_PBKDF2_ITERATIONS}"
            )));
        }
        let rng = SystemRandom::new();
        let mut write_salt = [0u8; SALT_LEN];
        rng.fill(&mut write_salt)
            .map_err(|_| LekisError::internal("无法生成安全随机盐"))?;
        Ok(Self {
            passphrase,
            iterations,
            write_salt,
            master_keys: Mutex::new(HashMap::new()),
        })
    }

    /// 加密已经过 zstd 压缩的 CBOR 字节流，返回 `.cbor.zst.enc` 封装字节。
    pub fn encrypt(&self, plaintext: &[u8], device_id: &str, kind: &str) -> Result<Vec<u8>> {
        let rng = SystemRandom::new();
        let mut nonce_bytes = [0u8; NONCE_LEN];
        rng.fill(&mut nonce_bytes)
            .map_err(|_| LekisError::internal("无法生成安全随机 nonce"))?;

        let master = self.master_key(self.write_salt, self.iterations)?;
        let file_key = derive_file_key(&master, &nonce_bytes)?;

        let mut header = Vec::with_capacity(HEADER_LEN);
        header.extend_from_slice(ENVELOPE_MAGIC);
        header.push(ENVELOPE_VERSION);
        header.push(KDF_PBKDF2_HKDF_SHA256);
        header.extend_from_slice(&self.iterations.to_be_bytes());
        header.extend_from_slice(&self.write_salt);
        header.extend_from_slice(&nonce_bytes);

        let aad_bytes = build_aad(&header, device_id, kind);
        let mut in_out = plaintext.to_vec();
        let key = LessSafeKey::new(
            UnboundKey::new(&AES_256_GCM, &file_key)
                .map_err(|_| LekisError::internal("初始化 AES-256-GCM 密钥失败"))?,
        );
        let nonce = Nonce::assume_unique_for_key(nonce_bytes);
        key.seal_in_place_append_tag(nonce, Aad::from(&aad_bytes), &mut in_out)
            .map_err(|_| LekisError::internal("AES-256-GCM 加密失败"))?;

        let mut out = Vec::with_capacity(HEADER_LEN + in_out.len());
        out.extend_from_slice(&header);
        out.extend_from_slice(&in_out);
        Ok(out)
    }

    /// 解密 `.cbor.zst.enc` 封装字节，返回内层 zstd 压缩字节流。
    ///
    /// 口令不匹配或密文被篡改时返回 [`ErrorCode::Auth`]；头格式非法返回 [`ErrorCode::Decode`]。
    pub fn decrypt(&self, envelope: &[u8], device_id: &str, kind: &str) -> Result<Vec<u8>> {
        if envelope.len() < HEADER_LEN + aead::AES_256_GCM.tag_len() {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "加密同步文件长度不足，已截断",
            ));
        }
        if &envelope[0..4] != ENVELOPE_MAGIC {
            return Err(LekisError::new(ErrorCode::Decode, "加密同步文件魔数不匹配"));
        }
        let version = envelope[4];
        if version != ENVELOPE_VERSION {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("不支持的加密同步封装版本：{version}"),
            ));
        }
        let kdf_id = envelope[5];
        if kdf_id != KDF_PBKDF2_HKDF_SHA256 {
            return Err(LekisError::new(
                ErrorCode::Unsupported,
                format!("不支持的同步 KDF 算法：{kdf_id}"),
            ));
        }
        let iterations = u32::from_be_bytes([envelope[6], envelope[7], envelope[8], envelope[9]]);
        if iterations < MIN_PBKDF2_ITERATIONS {
            return Err(LekisError::new(
                ErrorCode::Decode,
                format!("同步文件 PBKDF2 迭代次数过低：{iterations}"),
            ));
        }
        if iterations > MAX_PBKDF2_ITERATIONS {
            return Err(LekisError::new(
                ErrorCode::Decode,
                format!(
                    "同步文件 PBKDF2 迭代次数过高：{iterations}（上限 {MAX_PBKDF2_ITERATIONS}）"
                ),
            ));
        }
        let mut salt = [0u8; SALT_LEN];
        salt.copy_from_slice(&envelope[10..26]);
        let mut nonce_bytes = [0u8; NONCE_LEN];
        nonce_bytes.copy_from_slice(&envelope[26..38]);

        let master = self.master_key(salt, iterations)?;
        let file_key = derive_file_key(&master, &nonce_bytes)?;

        let aad_bytes = build_aad(&envelope[..HEADER_LEN], device_id, kind);
        let key = LessSafeKey::new(
            UnboundKey::new(&AES_256_GCM, &file_key)
                .map_err(|_| LekisError::internal("初始化 AES-256-GCM 密钥失败"))?,
        );
        let nonce = Nonce::assume_unique_for_key(nonce_bytes);
        let mut buf = envelope[HEADER_LEN..].to_vec();
        let plain = key
            .open_in_place(nonce, Aad::from(&aad_bytes), &mut buf)
            .map_err(|_| {
                LekisError::new(
                    ErrorCode::Auth,
                    "同步文件解密失败：口令不匹配或数据已被篡改",
                )
            })?;
        Ok(plain.to_vec())
    }

    fn master_key(&self, salt: [u8; SALT_LEN], iterations: u32) -> Result<[u8; 32]> {
        if let Ok(cache) = self.master_keys.lock() {
            if let Some(cached) = cache.get(&(salt, iterations)) {
                return Ok(*cached);
            }
        }
        let iters = NonZeroU32::new(iterations)
            .ok_or_else(|| LekisError::invalid("PBKDF2 迭代次数必须大于 0"))?;
        let mut derived = [0u8; 32];
        pbkdf2::derive(
            pbkdf2::PBKDF2_HMAC_SHA256,
            iters,
            &salt,
            self.passphrase.as_bytes(),
            &mut derived,
        );
        if let Ok(mut cache) = self.master_keys.lock() {
            // 防止异常大量不同盐无限增长内存。
            if cache.len() >= 128 {
                cache.clear();
            }
            cache.insert((salt, iterations), derived);
        }
        Ok(derived)
    }
}

/// 辅助类型：告知 `ring::hkdf` 我们要展开 32 字节密钥材料。
struct KeyLen32;

impl hkdf::KeyType for KeyLen32 {
    fn len(&self) -> usize {
        32
    }
}

fn derive_file_key(master: &[u8; 32], nonce: &[u8; NONCE_LEN]) -> Result<[u8; 32]> {
    let salt = hkdf::Salt::new(hkdf::HKDF_SHA256, nonce);
    let prk = salt.extract(master);
    let info = [HKDF_FILE_KEY_INFO];
    let okm = prk
        .expand(&info, KeyLen32)
        .map_err(|_| LekisError::internal("HKDF 展开同步文件密钥失败"))?;
    let mut key = [0u8; 32];
    okm.fill(&mut key)
        .map_err(|_| LekisError::internal("读取 HKDF 输出失败"))?;
    Ok(key)
}

fn build_aad(header: &[u8], device_id: &str, kind: &str) -> Vec<u8> {
    let mut aad = Vec::with_capacity(header.len() + device_id.len() + kind.len() + 2);
    aad.extend_from_slice(header);
    aad.push(b'|');
    aad.extend_from_slice(device_id.as_bytes());
    aad.push(b'|');
    aad.extend_from_slice(kind.as_bytes());
    aad
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    #[test]
    fn encrypt_decrypt_roundtrip_and_tamper_detection() -> Result<()> {
        let cfg = SyncEncryptionConfig::with_iterations("correct horse battery staple", 10_000)?;
        let debug_text = format!("{cfg:?}");
        assert!(!debug_text.contains("horse"), "Debug 不得泄漏口令");

        let pt = b"hello compressed cbor payload";
        let ct1 = cfg.encrypt(pt, "dev-a", "log")?;
        let ct2 = cfg.encrypt(pt, "dev-a", "log")?;
        assert_ne!(ct1, ct2, "同明文每次随机 nonce 产生不同密文");

        assert_eq!(cfg.decrypt(&ct1, "dev-a", "log")?, pt);
        assert_eq!(cfg.decrypt(&ct2, "dev-a", "log")?, pt);

        // 另一台持有相同口令的设备应能解密。
        let peer = SyncEncryptionConfig::with_iterations("correct horse battery staple", 10_000)?;
        assert_eq!(peer.decrypt(&ct1, "dev-a", "log")?, pt);

        // 错误口令返回 Auth。
        let wrong = SyncEncryptionConfig::with_iterations("wrong passphrase", 10_000)?;
        assert_eq!(
            wrong.decrypt(&ct1, "dev-a", "log").unwrap_err().code,
            ErrorCode::Auth
        );

        // 跨设备或跨类型重放被 AAD 拒绝。
        assert_eq!(
            peer.decrypt(&ct1, "dev-b", "log").unwrap_err().code,
            ErrorCode::Auth
        );
        assert_eq!(
            peer.decrypt(&ct1, "dev-a", "snapshot").unwrap_err().code,
            ErrorCode::Auth
        );

        // 密文篡改 1 bit 被 GCM 拒绝。
        let mut tampered = ct1.clone();
        let last = tampered.len() - 1;
        tampered[last] ^= 0x01;
        assert_eq!(
            peer.decrypt(&tampered, "dev-a", "log").unwrap_err().code,
            ErrorCode::Auth
        );
        Ok(())
    }

    #[test]
    fn rejects_excessive_pbkdf2_iterations() -> Result<()> {
        assert_eq!(
            SyncEncryptionConfig::with_iterations("secret", MAX_PBKDF2_ITERATIONS + 1)
                .unwrap_err()
                .code,
            ErrorCode::InvalidArgument
        );

        let cfg = SyncEncryptionConfig::with_iterations("secret", 10_000)?;
        let mut envelope = cfg.encrypt(b"payload", "dev-a", "log")?;
        envelope[6..10].copy_from_slice(&u32::MAX.to_be_bytes());
        let err = cfg.decrypt(&envelope, "dev-a", "log").unwrap_err();
        assert_eq!(err.code, ErrorCode::Decode);
        Ok(())
    }
}
