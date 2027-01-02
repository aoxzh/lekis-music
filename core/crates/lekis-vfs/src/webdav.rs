//! WebDAV（SRC-03）：覆盖 Alist/OpenList、Nextcloud、群晖 WebDAV。
//!
//! 实现方式：基于 reqwest 自己实现，只需要 `PROPFIND`（Depth: 1 / 0）、`GET` + `Range`、
//! `PUT`、`MKCOL`、`MOVE`。
//!
//! 注意：
//! - 有些服务（Alist 的部分存储驱动）会 302 跳转到网盘直链，Range 请求要跟随跳转；
//!   reqwest 的默认跳转策略会保留 `Range` 头（只在跨主机的跳转上丢弃 `Authorization`），
//!   所以直链场景下拿到的仍然是 206 分片。
//! - 有些服务不返回 `getlastmodified`，此时 [`VfsCapabilities::reliable_dir_mtime`] 为 `false`，
//!   增量扫描退化。这里用「实际见过 getlastmodified」作为开关。
//! - XML 命名空间前缀不可信：Alist 用 `d:`、Nextcloud 用 `d:`、群晖有的版本用 `D:` 或 `lp1:`、
//!   还有不带前缀的。**解析只按本地名（local name）匹配**，见 `parse_propfind`。
//! - 认证：Basic（URL userinfo 或 `open()` 传入的密码）+ Digest（收到 401 挑战后自动切换）。
//!   凭据只放在请求头里，**不会**出现在 URL、`tracing` 输出或错误消息中。

use crate::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
use async_trait::async_trait;
use bytes::Bytes;
use futures_util::StreamExt;
use lekis_types::{ErrorCode, LekisError, Result, SourceKind};
use percent_encoding::{percent_decode_str, utf8_percent_encode, AsciiSet, NON_ALPHANUMERIC};
use quick_xml::events::{BytesStart, Event};
use quick_xml::Reader;
use reqwest::header::AUTHORIZATION;
use reqwest::{Method, RequestBuilder, Response, StatusCode};
use std::ops::Range;
use std::sync::atomic::{AtomicBool, Ordering};

/// PROPFIND 请求体：只问三个属性，尽量小。
const PROPFIND_BODY: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:">
  <d:prop>
    <d:resourcetype/>
    <d:getcontentlength/>
    <d:getlastmodified/>
  </d:prop>
</d:propfind>"#;

/// 单次 PROPFIND 最多接受多少个条目（防御性上限，避免被超大目录拖死）。
const MAX_ENTRIES: usize = 200_000;

/// 路径分段编码集合：`/` 分段后每段只放行 RFC 3986 unreserved 字符。
const PATH_SEGMENT: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'.')
    .remove(b'_')
    .remove(b'~');

/// Digest 认证挑战（`WWW-Authenticate: Digest ...`）。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
struct DigestChallenge {
    realm: String,
    nonce: String,
    qop: Option<String>,
    opaque: Option<String>,
    algorithm: Option<String>,
    stale: bool,
}

/// Digest 认证状态：挑战参数与单调 `nc` 计数同锁保护，防止并发请求重复发送 `nc=00000001`。
#[derive(Debug, Clone)]
struct DigestState {
    challenge: DigestChallenge,
    next_nc: u32,
}

/// WebDAV 文件系统。
pub struct WebDavVfs {
    /// 源根 URL（已去掉结尾 `/`，**已剥掉 userinfo**）。
    base_url: String,
    /// 源根在服务器上的绝对路径（percent 解码后，无结尾 `/`）。
    base_path: String,
    /// 用户名（来自 URL userinfo）。
    user: String,
    /// 密码（来自 `open()` 的参数，其次 URL userinfo）。
    password: String,
    /// 是否有可用凭据。
    has_credentials: bool,
    /// HTTP 客户端（连接池 + 手动同源跳转校验）。
    client: reqwest::Client,
    /// 服务器给的 Digest 挑战与 `nc` 计数；有值后所有请求都走 Digest。
    digest: tokio::sync::Mutex<Option<DigestState>>,
    /// 是否允许发送 Basic 认证头（HTTPS 默认允许；明文 HTTP 须收到 401 Basic 挑战才开启，避免把明文密码发给 Digest 服务器）。
    basic_allowed: AtomicBool,
    /// Digest 的 cnonce（每个实例固定，够用）。
    cnonce: String,
    /// 是否真的从服务器拿到过 `getlastmodified`。
    saw_mtime: AtomicBool,
    /// 服务器明确拒绝写入（403/405）后记住只读状态，避免后续反复试写产生冗余请求。
    read_only: AtomicBool,
}

impl WebDavVfs {
    /// 以 `http(s)://[user[:pass]@]host[:port]/path` 为根创建。
    ///
    /// 构造是同步且不发网络请求的：能力、路径解析都在本地完成。
    pub fn new(base_url: &str, password: Option<String>) -> Result<Self> {
        let parsed = parse_base_url(base_url)?;
        let client = reqwest::Client::builder()
            .user_agent(concat!("lekis/", env!("CARGO_PKG_VERSION")))
            .connect_timeout(std::time::Duration::from_secs(15))
            .read_timeout(std::time::Duration::from_secs(45))
            .tcp_keepalive(Some(std::time::Duration::from_secs(15)))
            .pool_idle_timeout(Some(std::time::Duration::from_secs(20)))
            // 禁止 reqwest 自动重定向：由 `send` 手动校验同源/禁降级并重算 Digest `uri`。
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|e| LekisError::internal(format!("webdav: 创建 HTTP 客户端失败: {e}")))?;
        // 钥匙串里取来的密码也算"有凭据"：地址里不带 userinfo 时同样要发认证。
        let keychain = password.filter(|p| !p.is_empty());
        let has_credentials = parsed.has_credentials || keychain.is_some();
        let is_https = parsed.base_url.starts_with("https://");
        Ok(Self {
            base_url: parsed.base_url,
            base_path: parsed.base_path,
            user: parsed.user,
            password: keychain.or(parsed.password).unwrap_or_default(),
            has_credentials,
            client,
            digest: tokio::sync::Mutex::new(None),
            basic_allowed: AtomicBool::new(is_https),
            cnonce: cnonce(),
            saw_mtime: AtomicBool::new(false),
            read_only: AtomicBool::new(false),
        })
    }

    /// 收到明确的只读拒绝（403/405/501）时记住只读状态，让 `capabilities().writable` 立即收敛为 `false`。
    fn mark_read_only_if_denied(&self, status: StatusCode) {
        if matches!(
            status,
            StatusCode::FORBIDDEN | StatusCode::METHOD_NOT_ALLOWED | StatusCode::NOT_IMPLEMENTED
        ) {
            self.read_only.store(true, Ordering::Relaxed);
        }
    }

    /// 某个 [`VfsPath`] 对应的绝对 URL（已 percent 编码）。
    fn url_for(&self, path: &VfsPath) -> String {
        url_for_base(&self.base_url, path)
    }

    /// 目录请求 URL（确保以 `/` 结尾，避免服务器 301 重定向引发 Digest `uri` 失配）。
    fn url_for_dir(&self, path: &VfsPath) -> String {
        let url = self.url_for(path);
        if url.ends_with('/') {
            url
        } else {
            format!("{url}/")
        }
    }

    /// 发一个请求，必要时自动补认证头、在同源安全范围内跟进重定向并重算 Digest `uri`；
    /// 收到 `401 + Digest/Basic` 挑战时自动协商认证方式重试一次。
    ///
    /// `build` 可能被多次调用（重定向/认证重试），接收当前目标 URL 并返回新的 builder。
    async fn send<F>(&self, method: &str, url: &str, build: F) -> Result<Response>
    where
        F: Fn(&str) -> RequestBuilder,
    {
        const MAX_REDIRECTS: usize = 5;
        let mut current_url = url.to_string();
        for hop in 0..=MAX_REDIRECTS {
            let resp = self
                .send_once_with_auth(method, &current_url, &build)
                .await?;
            let status = resp.status();
            let can_follow = match status {
                StatusCode::TEMPORARY_REDIRECT | StatusCode::PERMANENT_REDIRECT => true,
                StatusCode::MOVED_PERMANENTLY | StatusCode::FOUND => {
                    matches!(method, "GET" | "HEAD" | "PROPFIND" | "OPTIONS")
                }
                StatusCode::SEE_OTHER => matches!(method, "GET" | "HEAD"),
                _ => false,
            };
            if !can_follow {
                return Ok(resp);
            }
            let Some(location) = resp
                .headers()
                .get(reqwest::header::LOCATION)
                .and_then(|v| v.to_str().ok())
            else {
                return Ok(resp);
            };
            if hop == MAX_REDIRECTS {
                return Err(LekisError::new(
                    ErrorCode::Network,
                    "webdav: 重定向次数过多",
                ));
            }
            let cur_parsed = url::Url::parse(&current_url).map_err(|e| {
                LekisError::new(ErrorCode::Network, format!("webdav: 非法当前 URL: {e}"))
            })?;
            let next_parsed = cur_parsed.join(location).map_err(|e| {
                LekisError::new(
                    ErrorCode::Network,
                    format!("webdav: 非法重定向 Location: {e}"),
                )
            })?;
            if !is_safe_same_origin_redirect(&cur_parsed, &next_parsed) {
                return Err(LekisError::new(
                    ErrorCode::Network,
                    "webdav: 拒绝跨源或 HTTPS 降级重定向",
                ));
            }
            current_url = next_parsed.to_string();
        }
        Err(LekisError::new(
            ErrorCode::Network,
            "webdav: 重定向次数过多",
        ))
    }

    async fn next_digest_pair(&self) -> Option<(DigestChallenge, u32)> {
        let mut guard = self.digest.lock().await;
        guard.as_mut().map(|state| {
            let nc = state.next_nc;
            state.next_nc = state.next_nc.wrapping_add(1).max(1);
            (state.challenge.clone(), nc)
        })
    }

    async fn send_once_with_auth<F>(&self, method: &str, url: &str, build: &F) -> Result<Response>
    where
        F: Fn(&str) -> RequestBuilder,
    {
        let mut sent_digest = self.next_digest_pair().await;
        let sent_basic = sent_digest.is_none()
            && self.has_credentials
            && self.basic_allowed.load(Ordering::Relaxed);
        let rb = self.apply_auth(build(url), sent_digest.as_ref(), method, url);
        let first = rb.send().await;
        // 幂等读请求撞上服务器提前关闭的空闲 Keep-Alive 连接或瞬态发送失败时，换新连接立刻重试一次
        // （Digest 认证同步递增 nc，避免 RFC 7616 重放拒登）。
        let resp = match first {
            Ok(r) => r,
            Err(err) if is_idempotent_method(method) && is_retryable_reqwest_send_error(&err) => {
                tracing::debug!(
                    target: "vfs::webdav",
                    method,
                    error = %err,
                    "idempotent webdav request hit transient transport error; retrying once on fresh connection"
                );
                if sent_digest.is_some() {
                    sent_digest = self.next_digest_pair().await;
                }
                let retry_rb = self.apply_auth(build(url), sent_digest.as_ref(), method, url);
                retry_rb.send().await.map_err(net_err)?
            }
            Err(err) => return Err(net_err(err)),
        };

        if resp.status() != StatusCode::UNAUTHORIZED || !self.has_credentials {
            return Ok(resp);
        }
        // 解析全部 `WWW-Authenticate` 头（含多行与逗号拼接的多挑战），优先 Digest（支持 SHA-256 / MD5）。
        let challenges = parse_www_authenticate(resp.headers());
        if let Some(fresh) = challenges.digest {
            let sent_nonce = sent_digest.as_ref().map(|(ch, _)| ch.nonce.as_str());
            let should_retry = match sent_nonce {
                None => true,
                Some(old_nonce) => fresh.stale || old_nonce != fresh.nonce,
            };
            if !should_retry {
                return Ok(resp);
            }
            // 同锁原子轮换挑战并分配严格唯一的 `nc`：并发任务命中同一次 `stale=true` 时，
            // 首位写入新 nonce 并使用 `nc=1`，其余任务顺延 `nc=2, 3, ...`，避免 RFC 7616 重放拒登。
            let (retry_challenge, retry_nc, prev_state_for_rollback) = {
                let mut guard = self.digest.lock().await;
                match guard.as_mut() {
                    Some(state)
                        if state.challenge.nonce == fresh.nonce
                            && sent_nonce != Some(fresh.nonce.as_str()) =>
                    {
                        let nc = state.next_nc;
                        state.next_nc = state.next_nc.wrapping_add(1).max(1);
                        (state.challenge.clone(), nc, None)
                    }
                    Some(state) if sent_nonce.is_some_and(|old| state.challenge.nonce != old) => {
                        let nc = state.next_nc;
                        state.next_nc = state.next_nc.wrapping_add(1).max(1);
                        (state.challenge.clone(), nc, None)
                    }
                    _ => {
                        let prev = guard.replace(DigestState {
                            challenge: fresh.clone(),
                            next_nc: 2,
                        });
                        (fresh.clone(), 1u32, Some(prev))
                    }
                }
            };
            tracing::debug!(
                target: "vfs::webdav",
                realm = %retry_challenge.realm,
                stale = fresh.stale,
                nc = retry_nc,
                "服务器要求 Digest 认证或刷新 nonce，重试请求"
            );
            let retry_pair = (retry_challenge.clone(), retry_nc);
            let rb = self.apply_auth(build(url), Some(&retry_pair), method, url);
            let resp = rb.send().await.map_err(net_err)?;
            if resp.status() == StatusCode::UNAUTHORIZED {
                // 若是本任务率先安装了新 nonce 但重试仍 401（如密码错误），且期间无其他任务推进，则回滚旧状态。
                if let Some(prev) = prev_state_for_rollback {
                    let mut guard = self.digest.lock().await;
                    if guard.as_ref().is_some_and(|s| {
                        s.challenge.nonce == retry_challenge.nonce && s.next_nc == 2
                    }) {
                        *guard = prev;
                    }
                }
            }
            return Ok(resp);
        }

        // 明文 HTTP 首次探测未抢发 Basic；仅在服务器明确要求 Basic（且未提供 Digest）时开启并重试。
        if challenges.basic && !sent_basic && sent_digest.is_none() {
            self.basic_allowed.store(true, Ordering::Relaxed);
            let rb = self.apply_auth(build(url), None, method, url);
            return rb.send().await.map_err(net_err);
        }

        Ok(resp)
    }

    /// 给请求补上认证头（Digest 优先，其次在允许时使用 Basic）。
    fn apply_auth(
        &self,
        rb: RequestBuilder,
        digest: Option<&(DigestChallenge, u32)>,
        method: &str,
        url: &str,
    ) -> RequestBuilder {
        if let Some((ch, nc)) = digest {
            let uri = request_uri(url);
            let header = digest_authorization(
                &self.user,
                &self.password,
                ch,
                method,
                &uri,
                *nc,
                &self.cnonce,
            );
            return rb.header(AUTHORIZATION, header);
        }
        if self.has_credentials && self.basic_allowed.load(Ordering::Relaxed) {
            return rb.basic_auth(&self.user, Some(&self.password));
        }
        rb
    }

    /// 记下「服务器给过 getlastmodified」这件事，供 [`VfsCapabilities`] 使用。
    fn note_mtime(&self, entries: &[DavEntry]) {
        if entries.iter().any(|e| e.mtime_ms != 0) {
            self.saw_mtime.store(true, Ordering::Relaxed);
        }
    }

    /// 发一次 PROPFIND，返回解析后的条目（含自身条目，调用方自己筛）。
    async fn propfind(&self, path: &VfsPath, depth: u8) -> Result<Vec<DavEntry>> {
        let url = if depth > 0 {
            self.url_for_dir(path)
        } else {
            self.url_for(path)
        };
        let method = extension_method("PROPFIND")?;
        let depth = depth.to_string();
        let resp = self
            .send("PROPFIND", &url, |target_url| {
                self.client
                    .request(method.clone(), target_url)
                    .header("Depth", depth.clone())
                    .header("Content-Type", "application/xml; charset=utf-8")
                    .body(PROPFIND_BODY)
            })
            .await?;
        if !resp.status().is_success() {
            return Err(status_err(resp.status(), "PROPFIND"));
        }
        let xml = resp.text().await.map_err(net_err)?;
        let entries = parse_propfind(&xml)?;
        self.note_mtime(&entries);
        Ok(entries)
    }
}

#[async_trait]
impl Vfs for WebDavVfs {
    fn kind(&self) -> SourceKind {
        SourceKind::WebDav
    }

    fn capabilities(&self) -> VfsCapabilities {
        VfsCapabilities {
            writable: !self.read_only.load(Ordering::Relaxed),
            watch: false,
            // 只有真的见过 getlastmodified 才敢说目录 mtime 可靠。
            reliable_dir_mtime: self.saw_mtime.load(Ordering::Relaxed),
            suggested_concurrency: 4,
        }
    }

    async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
        let entries = self.propfind(dir, 1).await?;
        let mut out = Vec::with_capacity(entries.len());
        for entry in &entries {
            // Depth: 1 会把目录自己也算进来，跳过。
            let Some(path) = href_to_path(&self.base_path, &entry.href) else {
                tracing::debug!(target: "vfs::webdav", href = %entry.href, "跳过无法映射到源根的 href");
                continue;
            };
            if &path == dir {
                continue;
            }
            if out.len() >= MAX_ENTRIES {
                return Err(crate::too_many_entries(dir, MAX_ENTRIES));
            }
            out.push(DirEntry {
                meta: entry.meta(),
                path,
            });
        }
        Ok(out)
    }

    async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
        let entries = self.propfind(path, 0).await?;
        // Depth: 0 只应返回一个条目；挑第一个能对上号的。
        for entry in &entries {
            if let Some(found) = href_to_path(&self.base_path, &entry.href) {
                if &found == path {
                    return Ok(entry.meta());
                }
            }
        }
        entries
            .first()
            .map(DavEntry::meta)
            .ok_or_else(|| LekisError::not_found(format!("webdav: 服务器没有返回 {path} 的属性")))
    }

    async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
        const MAX_READ_RANGE_RETRIES: usize = 2;
        const RETRY_BACKOFF_MS: [u64; MAX_READ_RANGE_RETRIES] = [100, 300];

        if range.end < range.start {
            return Err(LekisError::invalid("webdav: 读取范围 end < start"));
        }
        let want = range.end - range.start;
        if want == 0 {
            return Ok(Bytes::new());
        }
        let url = self.url_for(path);
        let method = Method::GET;
        let range_header = format!("bytes={}-{}", range.start, range.end - 1);

        let mut last_err = None;
        for attempt in 0..=MAX_READ_RANGE_RETRIES {
            let attempt_res = async {
                let resp = self
                    .send("GET", &url, |target_url| {
                        self.client
                            .request(method.clone(), target_url)
                            .header("Range", range_header.clone())
                            .header("Accept-Encoding", "identity")
                    })
                    .await?;

                match resp.status() {
                    StatusCode::PARTIAL_CONTENT => {
                        let expected_len = resp.content_length().map(|n| n.min(want));
                        let data = read_body_capped(resp, want, 0).await?;
                        if data.is_empty() {
                            return Err(LekisError::new(
                                ErrorCode::Network,
                                "webdav: GET 206 返回空响应体",
                            ));
                        }
                        if expected_len.is_some_and(|exp| (data.len() as u64) < exp) {
                            return Err(LekisError::new(
                                ErrorCode::Network,
                                format!(
                                    "webdav: GET 206 响应体被提前截断 ({} < {})",
                                    data.len(),
                                    expected_len.unwrap_or(0)
                                ),
                            ));
                        }
                        Ok(data)
                    }
                    // 服务器忽略 Range 直接给了整个文件：自己跳过前 start 字节。
                    StatusCode::OK => read_body_capped(resp, want, range.start).await,
                    // 范围完全在文件末尾之外。
                    StatusCode::RANGE_NOT_SATISFIABLE => Ok(Bytes::new()),
                    status => Err(status_err(status, "GET")),
                }
            }
            .await;

            match attempt_res {
                Ok(bytes) => return Ok(bytes),
                Err(err) if is_retryable_read_range_error(&err) => {
                    let Some(&delay_ms) = RETRY_BACKOFF_MS.get(attempt) else {
                        return Err(err);
                    };
                    tracing::debug!(
                        target: "vfs::webdav",
                        path = %path,
                        attempt = attempt + 1,
                        delay_ms,
                        error = %err,
                        "webdav read_range hit transient error; retrying"
                    );
                    last_err = Some(err);
                    tokio::time::sleep(std::time::Duration::from_millis(delay_ms)).await;
                }
                Err(err) => return Err(err),
            }
        }
        Err(last_err
            .unwrap_or_else(|| LekisError::new(ErrorCode::Network, "webdav: read_range 重试耗尽")))
    }

    async fn write_atomic(&self, path: &VfsPath, data: Bytes) -> Result<()> {
        let target = self.url_for(path);
        let tmp_path = VfsPath::parse(&format!("{}.lekis-tmp", path.as_str()))
            .ok_or_else(|| LekisError::invalid("webdav: 临时文件路径非法"))?;
        let tmp_url = self.url_for(&tmp_path);

        let put = Method::PUT;
        let resp = self
            .send("PUT", &tmp_url, |target_url| {
                self.client
                    .request(put.clone(), target_url)
                    .header("Content-Type", "application/octet-stream")
                    .body(data.clone())
            })
            .await?;
        if !resp.status().is_success() {
            self.mark_read_only_if_denied(resp.status());
            return Err(status_err(resp.status(), "PUT"));
        }

        let mv = extension_method("MOVE")?;
        let resp = self
            .send("MOVE", &tmp_url, |target_url| {
                self.client
                    .request(mv.clone(), target_url)
                    .header("Destination", target.clone())
                    .header("Overwrite", "T")
            })
            .await?;
        if resp.status().is_success() {
            return Ok(());
        }
        self.mark_read_only_if_denied(resp.status());
        let err = status_err(resp.status(), "MOVE");
        // 尽力清理临时文件，失败也不覆盖原始错误。
        let cleanup = self
            .send("DELETE", &tmp_url, |target_url| {
                self.client.request(Method::DELETE, target_url)
            })
            .await;
        match cleanup {
            Ok(r) if r.status().is_success() => {}
            other => tracing::debug!(
                target: "vfs::webdav",
                ok = other.is_ok(),
                "清理 MOVE 失败的临时文件时出错"
            ),
        }
        Err(err)
    }

    async fn delete_file(&self, path: &VfsPath) -> Result<()> {
        if path.is_root() {
            return Err(LekisError::invalid("webdav: 不能删除根目录"));
        }
        let target = self.url_for(path);
        let resp = self
            .send("DELETE", &target, |target_url| {
                self.client.request(Method::DELETE, target_url)
            })
            .await?;
        if resp.status().is_success() || resp.status() == reqwest::StatusCode::NOT_FOUND {
            Ok(())
        } else {
            self.mark_read_only_if_denied(resp.status());
            Err(status_err(resp.status(), "DELETE"))
        }
    }

    async fn create_dir_all(&self, dir: &VfsPath) -> Result<()> {
        if dir.is_root() {
            return Ok(());
        }
        let mkcol = extension_method("MKCOL")?;
        let mut prefix = VfsPath::root();
        for part in dir.as_str().split('/') {
            prefix = prefix.join(part);
            let url = self.url_for(&prefix);
            let resp = self
                .send("MKCOL", &url, |target_url| {
                    self.client.request(mkcol.clone(), target_url)
                })
                .await?;
            let status = resp.status();
            if status.is_success() {
                continue;
            }
            // RFC 4918 中 MKCOL 返回 405 既可能是「目录已存在」，也可能是「只读服务禁止 MKCOL」；
            // 仅在 stat(PROPFIND Depth: 0) 确认目录确实存在时放行，否则按 PermissionDenied 报错并缓存只读状态，
            // 防止后续嵌套 MKCOL/PUT 撞上 409 Conflict 被误报成 InvalidArgument。
            if status == StatusCode::METHOD_NOT_ALLOWED {
                match self.stat(&prefix).await {
                    Ok(meta) if meta.kind == EntryKind::Dir => continue,
                    Ok(_) => {
                        self.mark_read_only_if_denied(status);
                        return Err(status_err(status, "MKCOL"));
                    }
                    Err(e)
                        if matches!(e.code, ErrorCode::NotFound | ErrorCode::PermissionDenied) =>
                    {
                        self.mark_read_only_if_denied(status);
                        return Err(status_err(status, "MKCOL"));
                    }
                    Err(e) => return Err(e),
                }
            }
            self.mark_read_only_if_denied(status);
            return Err(status_err(status, "MKCOL"));
        }
        Ok(())
    }
}

// ---------------------------------------------------------------------------
// PROPFIND 解析
// ---------------------------------------------------------------------------

/// PROPFIND 响应里的一个 `<response>` 条目（还没换算成 [`VfsPath`]）。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
struct DavEntry {
    /// 原始 `href` 文本（未解码）。
    href: String,
    /// 是否目录（`<resourcetype>` 里有 `<collection/>`）。
    is_dir: bool,
    /// `getcontentlength`，拿不到时为 0。
    size: u64,
    /// `getlastmodified` 换算成 Unix 毫秒，拿不到时为 0。
    mtime_ms: i64,
}

impl DavEntry {
    /// 换算成本 crate 的元数据。
    fn meta(&self) -> FileMeta {
        FileMeta {
            kind: if self.is_dir {
                EntryKind::Dir
            } else {
                EntryKind::File
            },
            size: if self.is_dir { 0 } else { self.size },
            mtime_ms: self.mtime_ms,
        }
    }
}

/// 一个 `<propstat>` 块内暂存的属性，待读取 `<status>` 确认 2xx 后才合入当前 `<response>`。
#[derive(Default)]
struct PendingPropstat {
    is_dir: bool,
    size: Option<u64>,
    mtime_ms: Option<i64>,
    status_ok: Option<bool>,
}

/// 解析 `multistatus` 状态机。
#[derive(Default)]
struct DavParser {
    entries: Vec<DavEntry>,
    current: Option<DavEntry>,
    propstat: Option<PendingPropstat>,
    /// 当前 XML 标签路径（本地名小写），用于区分 `<response>/<href>` 与嵌套 `<owner>/<href>`。
    stack: Vec<String>,
    /// 正在收集文本的元素：`(本地名, 深度, 缓冲区)`。
    capture: Option<(String, usize, String)>,
}

impl DavParser {
    /// 遇到开始标签。
    fn on_start(&mut self, name: &str, empty: bool) {
        let parent_is_response = self.stack.last().is_some_and(|p| p == "response");
        let parent_is_propstat = self.stack.last().is_some_and(|p| p == "propstat");
        self.stack.push(name.to_string());
        let depth = self.stack.len();
        match name {
            "response" => {
                self.current = Some(DavEntry::default());
                self.propstat = None;
            }
            "propstat" if self.current.is_some() => {
                self.propstat = Some(PendingPropstat::default());
            }
            "collection" => {
                if let Some(ps) = self.propstat.as_mut() {
                    ps.is_dir = true;
                } else if let Some(cur) = self.current.as_mut() {
                    cur.is_dir = true;
                }
            }
            // 仅捕获 `<response>` 直接子节点 `<href>`，忽略 `<owner><href>` 等嵌套引用。
            "href" if parent_is_response => {
                self.capture = Some((name.to_string(), depth, String::new()));
            }
            "status" if parent_is_propstat => {
                self.capture = Some((name.to_string(), depth, String::new()));
            }
            "getcontentlength" | "getlastmodified" if self.propstat.is_some() => {
                self.capture = Some((name.to_string(), depth, String::new()));
            }
            _ => {}
        }
        // `<collection/>`、`<href/>` 这类自闭合标签不会再有 End 事件。
        if empty {
            self.on_end(name);
        }
    }

    /// 遇到结束标签。
    fn on_end(&mut self, name: &str) {
        let depth = self.stack.len();
        if let Some((captured, cap_depth, text)) = self.capture.take() {
            if captured == name && cap_depth == depth {
                let trimmed = text.trim();
                match name {
                    "href" => {
                        if let Some(cur) = self.current.as_mut() {
                            cur.href = trimmed.to_string();
                        }
                    }
                    "status" => {
                        if let Some(ps) = self.propstat.as_mut() {
                            ps.status_ok = Some(parse_dav_status_ok(trimmed));
                        }
                    }
                    "getcontentlength" => {
                        if let Some(ps) = self.propstat.as_mut() {
                            if let Ok(len) = trimmed.parse::<u64>() {
                                ps.size = Some(len);
                            }
                        }
                    }
                    "getlastmodified" => {
                        if let Some(ps) = self.propstat.as_mut() {
                            let ms = parse_http_date_ms(trimmed);
                            if ms != 0 {
                                ps.mtime_ms = Some(ms);
                            }
                        }
                    }
                    _ => {}
                }
            } else {
                // 不是我们关心的元素，放回去继续收集。
                self.capture = Some((captured, cap_depth, text));
            }
        }
        if name == "propstat" {
            if let Some(ps) = self.propstat.take() {
                if ps.status_ok.unwrap_or(true) {
                    if let Some(cur) = self.current.as_mut() {
                        cur.is_dir |= ps.is_dir;
                        if let Some(size) = ps.size {
                            cur.size = size;
                        }
                        if let Some(mtime_ms) = ps.mtime_ms {
                            cur.mtime_ms = mtime_ms;
                        }
                    }
                }
            }
        } else if name == "response" {
            self.propstat = None;
            if let Some(cur) = self.current.take() {
                // 多留两条（目录自己 + 1），让 list_dir 能发现超限而不是悄悄截断。
                if !cur.href.is_empty() && self.entries.len() < MAX_ENTRIES + 2 {
                    self.entries.push(cur);
                }
            }
        }
        if let Some(pos) = self.stack.iter().rposition(|tag| tag == name) {
            self.stack.truncate(pos);
        }
    }

    /// 遇到文本 / CDATA / 实体引用。
    fn on_text(&mut self, text: &str) {
        if let Some((_, _, buf)) = self.capture.as_mut() {
            buf.push_str(text);
        }
    }
}

/// 判断 `<d:status>HTTP/1.1 200 OK</d:status>` 是否属于 2xx 成功状态。
fn parse_dav_status_ok(status_line: &str) -> bool {
    let code = status_line
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse::<u16>().ok());
    code.is_some_and(|c| (200..300).contains(&c))
}

/// 解析 PROPFIND / multistatus 响应。**只看本地名**，前缀（`d:` / `D:` / `lp1:` / 无）一律忽略。
fn parse_propfind(xml: &str) -> Result<Vec<DavEntry>> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().allow_dangling_amp = true;
    let mut parser = DavParser::default();
    loop {
        let event = reader.read_event().map_err(|e| {
            LekisError::new(
                ErrorCode::Decode,
                format!("webdav: PROPFIND 响应不是合法 XML: {e}"),
            )
        })?;
        match &event {
            Event::Start(start) => {
                let name = local_name(start);
                parser.on_start(&name, false);
            }
            Event::Empty(start) => {
                let name = local_name(start);
                parser.on_start(&name, true);
            }
            Event::End(end) => {
                let name = end.name().local_name().into_inner().to_ascii_lowercase();
                parser.on_end(&name);
            }
            Event::Text(text) => parser.on_text(&text.xml10_content()),
            Event::CData(data) => parser.on_text(data),
            Event::GeneralRef(reference) => {
                // `BytesRef` 解引用即实体名（如 `amp`、`#x4E2D`）。
                let name: &str = reference;
                if let Some(ch) = resolve_entity(name) {
                    let mut buf = [0u8; 4];
                    parser.on_text(ch.encode_utf8(&mut buf));
                }
            }
            Event::Eof => break,
            _ => {}
        }
    }
    if parser.current.is_some() {
        // 服务器故意截断响应时，最后一条也能收下。
        if let Some(cur) = parser.current.take() {
            if !cur.href.is_empty() {
                parser.entries.push(cur);
            }
        }
    }
    Ok(parser.entries)
}

/// 取开始标签的本地名（小写）。XML 名字大小写敏感，但各家服务器的实际写法不统一，统一小写更稳。
fn local_name(start: &BytesStart<'_>) -> String {
    start.name().local_name().into_inner().to_ascii_lowercase()
}

/// 解析 XML 预定义实体和数字字符引用。拿不准就返回 `None`（宁缺勿错）。
fn resolve_entity(name: &str) -> Option<char> {
    match name {
        "amp" => Some('&'),
        "lt" => Some('<'),
        "gt" => Some('>'),
        "quot" => Some('"'),
        "apos" => Some('\''),
        _ => {
            let rest = name.strip_prefix('#')?;
            let code = match rest.strip_prefix(['x', 'X']) {
                Some(hex) => u32::from_str_radix(hex, 16).ok()?,
                None => rest.parse::<u32>().ok()?,
            };
            char::from_u32(code)
        }
    }
}

/// `getlastmodified` 的 HTTP 日期（RFC 1123）换算成 Unix 毫秒。
fn parse_http_date_ms(text: &str) -> i64 {
    if text.is_empty() {
        return 0;
    }
    let Ok(time) = httpdate::parse_http_date(text) else {
        return 0;
    };
    match time.duration_since(std::time::UNIX_EPOCH) {
        Ok(d) => i64::try_from(d.as_millis()).unwrap_or(i64::MAX),
        // 1970 之前的时间不重要，按 0 处理。
        Err(_) => 0,
    }
}

// ---------------------------------------------------------------------------
// URL / 路径互转（纯函数，便于单测）
// ---------------------------------------------------------------------------

/// [`WebDavVfs::new`] 解析出来的东西。
#[derive(Debug, Clone, PartialEq, Eq)]
struct ParsedBase {
    /// 不含 userinfo、不含结尾 `/` 的 URL。
    base_url: String,
    /// percent 解码后、不含结尾 `/` 的绝对路径。
    base_path: String,
    /// URL userinfo 里的用户名（percent 解码后）。
    user: String,
    /// URL userinfo 里的密码（percent 解码后）。
    password: Option<String>,
    /// URL 是否带了 userinfo（带空的也算）。
    has_credentials: bool,
}

/// 解析源地址，顺便把凭据从 URL 里剥干净（凭据不能留在 URL 里被日志打出来）。
fn parse_base_url(base_url: &str) -> Result<ParsedBase> {
    if !(base_url.starts_with("http://") || base_url.starts_with("https://")) {
        return Err(LekisError::invalid(
            "WebDAV address must start with http(s)://",
        ));
    }
    let mut url = url::Url::parse(base_url)
        .map_err(|e| LekisError::invalid(format!("WebDAV 地址不合法: {e}")))?;
    let user = percent_decode_str(url.username())
        .decode_utf8_lossy()
        .to_string();
    let password = url
        .password()
        .map(|p| percent_decode_str(p).decode_utf8_lossy().to_string());
    let has_credentials = !user.is_empty() || password.is_some();
    let base_path = percent_decode_str(url.path())
        .decode_utf8_lossy()
        .trim_end_matches('/')
        .to_string();

    // 剥掉 userinfo。
    let _ = url.set_username("");
    let _ = url.set_password(None);
    let clean = url.as_str().trim_end_matches('/').to_string();

    Ok(ParsedBase {
        base_url: clean,
        base_path,
        user,
        password,
        has_credentials,
    })
}

/// [`VfsPath`] → 绝对 URL。
fn url_for_base(base_url: &str, path: &VfsPath) -> String {
    if path.is_root() {
        format!("{base_url}/")
    } else {
        let encoded: Vec<String> = path
            .as_str()
            .split('/')
            .map(|seg| utf8_percent_encode(seg, PATH_SEGMENT).to_string())
            .collect();
        format!("{base_url}/{}", encoded.join("/"))
    }
}

/// 服务器返回的 `href` → [`VfsPath`]。
///
/// 服务器可能返回绝对 URL（`https://host/dav/a.mp3`）、协议相对 URL（`//host/dav/a.mp3`）、
/// 也可能只给绝对路径（`/dav/a.mp3`），三种都要能处理；路径还要 percent 解码。
fn href_to_path(base_path: &str, href: &str) -> Option<VfsPath> {
    let href = href.trim();
    if href.is_empty() {
        return None;
    }
    let raw_path = if href.starts_with("http://") || href.starts_with("https://") {
        url::Url::parse(href).ok()?.path().to_string()
    } else if let Some(rest) = href.strip_prefix("//") {
        url::Url::parse(&format!("http:{rest}"))
            .ok()?
            .path()
            .to_string()
    } else {
        href.to_string()
    };
    let decoded = percent_decode_str(&raw_path).decode_utf8().ok()?;
    let decoded = decoded.trim_end_matches('/');
    let rest = decoded.strip_prefix(base_path)?;
    if !rest.is_empty() && !rest.starts_with('/') {
        // 只是前缀相同（`/dav` vs `/davos`），不是同一个源。
        return None;
    }
    VfsPath::parse(rest)
}

/// Digest 认证要用请求行里的 `uri`（path + query）。
fn request_uri(url: &str) -> String {
    match url::Url::parse(url) {
        Ok(parsed) => {
            let mut uri = parsed.path().to_string();
            if let Some(query) = parsed.query() {
                uri.push('?');
                uri.push_str(query);
            }
            uri
        }
        Err(_) => url.to_string(),
    }
}

/// 每个实例固定一个 cnonce。
fn cnonce() -> String {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!("{:x}", md5::compute(nanos.to_le_bytes()))
}

/// 判断重定向目标是否严格同源且不发生 `https -> http` 降级。
fn is_safe_same_origin_redirect(from: &url::Url, to: &url::Url) -> bool {
    if from.scheme().eq_ignore_ascii_case("https") && !to.scheme().eq_ignore_ascii_case("https") {
        return false;
    }
    from.scheme().eq_ignore_ascii_case(to.scheme())
        && from
            .host_str()
            .zip(to.host_str())
            .is_some_and(|(a, b)| a.eq_ignore_ascii_case(b))
        && from.port_or_known_default() == to.port_or_known_default()
}

/// 纯 Rust FIPS 180-4 SHA-256（十六进制小写），用于 RFC 7616 Digest `SHA-256` / `SHA-256-sess`。
fn sha256_hex(input: &str) -> String {
    const K: [u32; 64] = [
        0x428a_2f98,
        0x7137_4491,
        0xb5c0_fbcf,
        0xe9b5_dba5,
        0x3956_c25b,
        0x59f1_11f1,
        0x923f_82a4,
        0xab1c_5ed5,
        0xd807_aa98,
        0x1283_5b01,
        0x2431_85be,
        0x550c_7dc3,
        0x72be_5d74,
        0x80de_b1fe,
        0x9bdc_06a7,
        0xc19b_f174,
        0xe49b_69c1,
        0xefbe_4786,
        0x0fc1_9dc6,
        0x240c_a1cc,
        0x2de9_2c6f,
        0x4a74_84aa,
        0x5cb0_a9dc,
        0x76f9_88da,
        0x983e_5152,
        0xa831_c66d,
        0xb003_27c8,
        0xbf59_7fc7,
        0xc6e0_0bf3,
        0xd5a7_9147,
        0x06ca_6351,
        0x1429_2967,
        0x27b7_0a85,
        0x2e1b_2138,
        0x4d2c_6dfc,
        0x5338_0d13,
        0x650a_7354,
        0x766a_0abb,
        0x81c2_c92e,
        0x9272_2c85,
        0xa2bf_e8a1,
        0xa81a_664b,
        0xc24b_8b70,
        0xc76c_51a3,
        0xd192_e819,
        0xd699_0624,
        0xf40e_3585,
        0x106a_a070,
        0x19a4_c116,
        0x1e37_6c08,
        0x2748_774c,
        0x34b0_bcb5,
        0x391c_0cb3,
        0x4ed8_aa4a,
        0x5b9c_ca4f,
        0x682e_6ff3,
        0x748f_82ee,
        0x78a5_636f,
        0x84c8_7814,
        0x8cc7_0208,
        0x90be_fffa,
        0xa450_6ceb,
        0xbef9_a3f7,
        0xc671_78f2,
    ];
    let mut h: [u32; 8] = [
        0x6a09_e667,
        0xbb67_ae85,
        0x3c6e_f372,
        0xa54f_f53a,
        0x510e_527f,
        0x9b05_688c,
        0x1f83_d9ab,
        0x5be0_cd19,
    ];
    let data = input.as_bytes();
    let bit_len = (data.len() as u64).wrapping_mul(8);
    let mut padded = Vec::with_capacity((data.len() + 9 + 63) & !63);
    padded.extend_from_slice(data);
    padded.push(0x80);
    while (padded.len() % 64) != 56 {
        padded.push(0);
    }
    padded.extend_from_slice(&bit_len.to_be_bytes());

    for block in padded.chunks_exact(64) {
        let mut w = [0u32; 64];
        for (i, word) in block.chunks_exact(4).enumerate() {
            w[i] = u32::from_be_bytes([word[0], word[1], word[2], word[3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ ((!e) & g);
            let temp1 = hh
                .wrapping_add(s1)
                .wrapping_add(ch)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & b) ^ (a & c) ^ (b & c);
            let temp2 = s0.wrapping_add(maj);
            hh = g;
            g = f;
            f = e;
            e = d.wrapping_add(temp1);
            d = c;
            c = b;
            b = a;
            a = temp1.wrapping_add(temp2);
        }
        h[0] = h[0].wrapping_add(a);
        h[1] = h[1].wrapping_add(b);
        h[2] = h[2].wrapping_add(c);
        h[3] = h[3].wrapping_add(d);
        h[4] = h[4].wrapping_add(e);
        h[5] = h[5].wrapping_add(f);
        h[6] = h[6].wrapping_add(g);
        h[7] = h[7].wrapping_add(hh);
    }
    let mut out = String::with_capacity(64);
    for word in h {
        use std::fmt::Write;
        let _ = write!(&mut out, "{word:08x}");
    }
    out
}

/// 构造 `Authorization: Digest ...`（支持 `MD5` / `MD5-sess` / `SHA-256` / `SHA-256-sess`）。
fn digest_authorization(
    user: &str,
    password: &str,
    challenge: &DigestChallenge,
    method: &str,
    uri: &str,
    nc: u32,
    cnonce: &str,
) -> String {
    let algorithm = challenge
        .algorithm
        .clone()
        .unwrap_or_else(|| "MD5".to_string());
    let use_sha256 =
        algorithm.eq_ignore_ascii_case("SHA-256") || algorithm.eq_ignore_ascii_case("SHA-256-sess");
    let is_sess = algorithm.eq_ignore_ascii_case("MD5-sess")
        || algorithm.eq_ignore_ascii_case("SHA-256-sess");
    let hash_hex = |input: &str| {
        if use_sha256 {
            sha256_hex(input)
        } else {
            format!("{:x}", md5::compute(input.as_bytes()))
        }
    };
    let mut ha1 = hash_hex(&format!("{user}:{}:{password}", challenge.realm));
    if is_sess {
        ha1 = hash_hex(&format!("{ha1}:{}:{cnonce}", challenge.nonce));
    }
    let ha2 = hash_hex(&format!("{method}:{uri}"));
    let qop = challenge
        .qop
        .as_deref()
        .and_then(|set| set.split(',').map(str::trim).find(|q| *q == "auth"));
    let nc_hex = format!("{nc:08x}");
    let response = match qop {
        Some(_) => hash_hex(&format!(
            "{ha1}:{}:{nc_hex}:{cnonce}:auth:{ha2}",
            challenge.nonce
        )),
        None => hash_hex(&format!("{ha1}:{}:{ha2}", challenge.nonce)),
    };
    let mut header = format!(
        "Digest username=\"{user}\", realm=\"{}\", nonce=\"{}\", uri=\"{uri}\", \
         algorithm={algorithm}, response=\"{response}\"",
        challenge.realm, challenge.nonce
    );
    if qop.is_some() {
        header.push_str(&format!(", qop=auth, nc={nc_hex}, cnonce=\"{cnonce}\""));
    }
    if let Some(opaque) = &challenge.opaque {
        header.push_str(&format!(", opaque=\"{opaque}\""));
    }
    header
}

/// 从一个或多个 `WWW-Authenticate` 头里解析出的可用认证方式。
#[derive(Debug, Default)]
struct WwwAuthenticate {
    digest: Option<DigestChallenge>,
    basic: bool,
}

/// Digest 算法优先级：数值越大越优先，`None` 表示不支持（跳过）。
fn digest_algorithm_priority(algorithm: Option<&str>) -> Option<u8> {
    match algorithm.map(str::trim) {
        None | Some("") => Some(1),
        Some(a) if a.eq_ignore_ascii_case("MD5") => Some(1),
        Some(a) if a.eq_ignore_ascii_case("MD5-sess") => Some(2),
        Some(a) if a.eq_ignore_ascii_case("SHA-256") => Some(3),
        Some(a) if a.eq_ignore_ascii_case("SHA-256-sess") => Some(4),
        Some(_) => None,
    }
}

/// 把单个 `WWW-Authenticate` 头按 RFC 7235 拆成多段独立挑战（兼容逗号拼接的 `Basic ..., Digest ...`）。
fn split_www_authenticate_challenges(raw: &str) -> Vec<&str> {
    let bytes = raw.as_bytes();
    let mut starts = vec![0usize];
    let mut in_quotes = false;
    let mut escaped = false;
    let mut i = 0usize;
    while i < bytes.len() {
        let b = bytes[i];
        if in_quotes {
            if escaped {
                escaped = false;
            } else if b == b'\\' {
                escaped = true;
            } else if b == b'"' {
                in_quotes = false;
            }
            i += 1;
            continue;
        }
        if b == b'"' {
            in_quotes = true;
            i += 1;
            continue;
        }
        if b == b',' {
            // 逗号后若是 `<scheme> <whitespace>`（后面没有 `=`），说明开启了新挑战而非新参数。
            let mut j = i + 1;
            while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            let tok_start = j;
            while j < bytes.len()
                && !bytes[j].is_ascii_whitespace()
                && bytes[j] != b'='
                && bytes[j] != b','
            {
                j += 1;
            }
            if j > tok_start && j < bytes.len() && bytes[j].is_ascii_whitespace() {
                starts.push(tok_start);
                i = j;
                continue;
            }
        }
        i += 1;
    }
    let mut out = Vec::with_capacity(starts.len());
    for idx in 0..starts.len() {
        let s = starts[idx];
        let e = if idx + 1 < starts.len() {
            let mut end = starts[idx + 1];
            while end > s && (bytes[end - 1].is_ascii_whitespace() || bytes[end - 1] == b',') {
                end -= 1;
            }
            end
        } else {
            raw.len()
        };
        let slice = raw[s..e].trim();
        if !slice.is_empty() {
            out.push(slice);
        }
    }
    out
}

fn parse_www_authenticate(headers: &reqwest::header::HeaderMap) -> WwwAuthenticate {
    let mut result = WwwAuthenticate::default();
    let mut best_priority = 0u8;
    for header in headers.get_all("www-authenticate") {
        let Ok(raw) = header.to_str() else {
            continue;
        };
        for chunk in split_www_authenticate_challenges(raw) {
            if chunk
                .as_bytes()
                .get(..5)
                .is_some_and(|p| p.eq_ignore_ascii_case(b"basic"))
                && chunk
                    .as_bytes()
                    .get(5)
                    .is_none_or(|b| b.is_ascii_whitespace())
            {
                result.basic = true;
            } else if let Some(ch) = parse_digest_challenge(chunk) {
                if let Some(prio) = digest_algorithm_priority(ch.algorithm.as_deref()) {
                    if prio > best_priority {
                        best_priority = prio;
                        result.digest = Some(ch);
                    }
                }
            }
        }
    }
    result
}

/// 解析 `WWW-Authenticate: Digest realm="..", nonce="..", qop="auth", ...`。
fn parse_digest_challenge(raw: &str) -> Option<DigestChallenge> {
    let rest = raw.trim();
    // 用字节切片比较，避免在多字节字符边界上切 `&str`（会 panic）。
    let rest = if rest.as_bytes().get(..6)?.eq_ignore_ascii_case(b"digest") {
        rest.get(6..)?
    } else {
        return None;
    };
    let mut challenge = DigestChallenge::default();
    for (key, value) in split_auth_params(rest) {
        match key.to_ascii_lowercase().as_str() {
            "realm" => challenge.realm = value,
            "nonce" => challenge.nonce = value,
            "qop" => challenge.qop = Some(value),
            "opaque" => challenge.opaque = Some(value),
            "algorithm" => challenge.algorithm = Some(value),
            "stale" => challenge.stale = value.eq_ignore_ascii_case("true"),
            _ => {}
        }
    }
    if challenge.nonce.is_empty() {
        return None;
    }
    Some(challenge)
}

/// 把 `k=v, k="v", ...` 拆成键值对（值去掉引号和转义）。
fn split_auth_params(input: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    let mut chars = input.chars().peekable();
    loop {
        // 跳过逗号和空白。
        while matches!(chars.peek(), Some(c) if *c == ',' || c.is_whitespace()) {
            chars.next();
        }
        if chars.peek().is_none() {
            break;
        }
        let mut key = String::new();
        while let Some(c) = chars.peek() {
            if *c == '=' || *c == ',' {
                break;
            }
            key.push(*c);
            chars.next();
        }
        if chars.peek() == Some(&'=') {
            chars.next();
        }
        while matches!(chars.peek(), Some(c) if c.is_whitespace()) {
            chars.next();
        }
        let mut value = String::new();
        if chars.peek() == Some(&'"') {
            chars.next();
            while let Some(c) = chars.next() {
                match c {
                    '"' => break,
                    '\\' => {
                        if let Some(next) = chars.next() {
                            value.push(next);
                        }
                    }
                    _ => value.push(c),
                }
            }
        } else {
            while let Some(c) = chars.peek() {
                if *c == ',' {
                    break;
                }
                value.push(*c);
                chars.next();
            }
        }
        let key = key.trim().to_string();
        if key.is_empty() {
            break;
        }
        out.push((key, value.trim().to_string()));
    }
    out
}

// ---------------------------------------------------------------------------
// 杂项
// ---------------------------------------------------------------------------

/// 构造扩展 HTTP 方法（PROPFIND / MKCOL / MOVE 都不在 `http::Method` 的常量里）。
fn extension_method(name: &str) -> Result<Method> {
    Method::from_bytes(name.as_bytes())
        .map_err(|_| LekisError::internal(format!("webdav: 无法构造 HTTP 方法 {name}")))
}

/// 把 HTTP 状态码翻译成错误。**不要**把 URL 拼进消息（里面虽然已经没有凭据，但没必要外泄）。
fn status_err(status: StatusCode, what: &str) -> LekisError {
    let code = match status.as_u16() {
        401 => ErrorCode::Auth,
        403 => ErrorCode::PermissionDenied,
        404 => ErrorCode::NotFound,
        // 只读 WebDAV 服务对写入方法常返回 405 Method Not Allowed（MKCOL 已在
        // create_dir_all 里按 RFC 4918 将 405 视为目录已存在）。
        405 if matches!(what, "PUT" | "MOVE" | "DELETE" | "MKCOL") => ErrorCode::PermissionDenied,
        409 | 422 | 423 => ErrorCode::InvalidArgument,
        429 => ErrorCode::RateLimited,
        501 => ErrorCode::Unsupported,
        500..=599 => ErrorCode::Network,
        400..=499 => ErrorCode::InvalidArgument,
        _ => ErrorCode::Io,
    };
    LekisError::new(
        code,
        format!("webdav: {what} 失败，HTTP {}", status.as_u16()),
    )
}

fn is_idempotent_method(method: &str) -> bool {
    matches!(method, "GET" | "HEAD" | "PROPFIND" | "OPTIONS")
}

fn is_retryable_reqwest_send_error(err: &reqwest::Error) -> bool {
    !err.is_builder() && (err.is_request() || err.is_connect() || err.is_timeout())
}

fn is_retryable_read_range_error(err: &LekisError) -> bool {
    if err.message.contains("重定向") {
        return false;
    }
    matches!(
        err.code,
        ErrorCode::Network | ErrorCode::Io | ErrorCode::RateLimited
    )
}

/// reqwest 错误 → [`LekisError`]。URL 里不含凭据（构造时已剥掉），可以安全带出来。
///
/// 注意：`WebDavVfs` 读取原始字节流与 PROPFIND 文本，从不做 JSON/音频解包；
/// `reqwest` 在 HTTP 响应体传输中途被对端断链（如 206 截断）时会把 `hyper::Error(Body)`
/// 包装为 `is_decode() == true`（`error decoding response body`），因此必须归类为
/// `ErrorCode::Network`（瞬态传输故障），避免被误判为音频损坏而触发跳歌（Issue #40）。
fn net_err(err: reqwest::Error) -> LekisError {
    let code = if err.is_timeout()
        || err.is_connect()
        || err.is_request()
        || err.is_body()
        || err.is_decode()
    {
        ErrorCode::Network
    } else {
        ErrorCode::Io
    };
    LekisError::new(code, format!("webdav: {err}"))
}

/// 边收边裁：跳过前 `skip` 字节，最多收 `want` 字节。
///
/// 服务器忽略 `Range`（返回 200 + 整个文件）时不必把整首歌读进内存。
async fn read_body_capped(resp: Response, want: u64, skip: u64) -> Result<Bytes> {
    let mut stream = resp.bytes_stream();
    let mut to_skip = skip;
    let mut out: Vec<u8> = Vec::new();
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(net_err)?;
        let mut chunk = chunk.as_ref();
        if to_skip > 0 {
            let len = chunk.len() as u64;
            if to_skip >= len {
                to_skip -= len;
                continue;
            }
            chunk = &chunk[to_skip as usize..];
            to_skip = 0;
        }
        let remaining = want - out.len() as u64;
        let take = (chunk.len() as u64).min(remaining) as usize;
        out.extend_from_slice(&chunk[..take]);
        if out.len() as u64 >= want {
            break;
        }
    }
    Ok(Bytes::from(out))
}

#[cfg(test)]
#[path = "webdav/tests.rs"]
mod tests;
