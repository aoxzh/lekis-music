//! 权限检查（PLG-05、PLG-06）。默认零权限，每次宿主 API 调用都要检查。

use crate::manifest::DeclaredPermissions;

/// 一个插件实际拥有的权限（= 清单声明的 ∩ 用户授予的）。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Permissions {
    hosts: Vec<String>,
    processes: Vec<String>,
    /// 是否允许网页登录。
    pub web_sign_in: bool,
    /// 存储配额（字节）。
    pub storage_bytes: u64,
}

impl Permissions {
    /// 由清单声明和用户授予的进程列表生成。网络权限在安装时一次性确认，所以直接取声明值。
    pub fn new(declared: &DeclaredPermissions, user_allowed_processes: &[String]) -> Self {
        Self {
            hosts: declared
                .network
                .iter()
                .map(|h| h.trim().to_ascii_lowercase())
                .filter(|h| is_valid_network_host_pattern(h))
                .collect(),
            processes: declared
                .process
                .iter()
                .filter(|p| user_allowed_processes.contains(p))
                .cloned()
                .collect(),
            web_sign_in: declared.web_sign_in,
            storage_bytes: u64::from(declared.storage_kb.unwrap_or(1024)) * 1024,
        }
    }

    /// 是否允许访问这个 URL。只允许 https（以及 http://localhost 方便调试）。
    ///
    /// 使用 WHATWG `url::Url::parse` 解析，并拒绝 authority 中的反斜杠（防止
    /// `https://attacker.com\@allowed.com/` 这类解析分歧）以及空/无效通配符。
    pub fn allows_url(&self, url: &str) -> bool {
        let trimmed = url.trim();
        if has_backslash_in_authority(trimmed) {
            return false;
        }
        let Ok(parsed) = url::Url::parse(trimmed) else {
            return false;
        };
        let scheme = parsed.scheme();
        if scheme != "https" && scheme != "http" {
            return false;
        }
        let Some(raw_host) = parsed.host_str() else {
            return false;
        };
        let host = raw_host.trim_end_matches('.').to_ascii_lowercase();
        if host.is_empty() {
            return false;
        }
        if scheme == "http" && host != "localhost" && host != "127.0.0.1" {
            return false;
        }
        self.hosts
            .iter()
            .any(|pattern| host_matches_pattern(&host, pattern))
    }

    /// 是否允许启动这个程序（只在桌面端调用）。
    pub fn allows_process(&self, program: &str) -> bool {
        self.processes.iter().any(|p| p == program)
    }
}

/// 检查原始 URL 的 authority 部分（`scheme://` 后到 `/`, `?`, `#` 之前）是否包含反斜杠 `\`。
///
/// WHATWG URL 解析器会把 `\` 规范化为 `/`，若任何调用方用基于 `/` 的解析器与 WHATWG 混用，
/// 会导致 `https://attacker.com\@allowed.com/` 绕过域名白名单。
pub fn has_backslash_in_authority(raw_url: &str) -> bool {
    let trimmed = raw_url.trim();
    let Some((_, after_scheme)) = trimmed.split_once("://") else {
        return false;
    };
    let authority = after_scheme.split(['/', '?', '#']).next().unwrap_or("");
    authority.contains('\\')
}

/// 校验清单中的网络域名模式是否合法（拒绝 `*`、`*.`、首尾点、内部通配符或路径/凭据字符）。
pub fn is_valid_network_host_pattern(pattern: &str) -> bool {
    let trimmed = pattern.trim();
    if trimmed.is_empty()
        || trimmed == "*"
        || trimmed.chars().any(char::is_whitespace)
        || trimmed.contains(['/', '\\', '?', '#', '@', ':'])
    {
        return false;
    }
    let host_part = match trimmed.strip_prefix("*.") {
        Some(suffix) => suffix,
        None => trimmed,
    };
    if host_part.is_empty()
        || host_part.starts_with('.')
        || host_part.ends_with('.')
        || host_part.contains('*')
        || host_part.contains("..")
    {
        return false;
    }
    true
}

/// 判断规范化后的主机名是否匹配清单里的域名模式（精确匹配或 `*.suffix`）。
pub fn host_matches_pattern(host: &str, pattern: &str) -> bool {
    if !is_valid_network_host_pattern(pattern) {
        return false;
    }
    let host = host.trim().trim_end_matches('.').to_ascii_lowercase();
    if host.is_empty() {
        return false;
    }
    let pattern = pattern.trim().to_ascii_lowercase();
    match pattern.strip_prefix("*.") {
        Some(suffix) => host == suffix || host.ends_with(&format!(".{suffix}")),
        None => host == pattern,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn perms(hosts: &[&str]) -> Permissions {
        let declared = DeclaredPermissions {
            network: hosts.iter().map(|s| s.to_string()).collect(),
            ..Default::default()
        };
        Permissions::new(&declared, &[])
    }

    #[test]
    fn url_checks() {
        let p = perms(&["lrclib.net", "*.example.com"]);
        assert!(p.allows_url("https://lrclib.net/api/get?x=1"));
        assert!(p.allows_url("https://LRCLIB.net:443/"));
        assert!(p.allows_url("https://cdn.example.com/a.jpg"));
        assert!(p.allows_url("https://example.com/"));
        assert!(!p.allows_url("http://localhost:8080/test"));
        assert!(!p.allows_url("https://evil-lrclib.net/"));
        assert!(!p.allows_url("https://lrclib.net.evil.com/"));
        assert!(!p.allows_url("http://lrclib.net/")); // 不允许明文 http
        assert!(!p.allows_url("https://user@evil.com/"));

        let local = perms(&["localhost", "127.0.0.1"]);
        assert!(local.allows_url("http://localhost:8080/test"));
        assert!(local.allows_url("http://127.0.0.1:8080/test"));
    }

    #[test]
    fn rejects_backslash_authority_confusion_and_invalid_wildcards() {
        let p = perms(&["allowed.com", "*.example.com"]);
        // WHATWG vs RFC 3986 authority confusion via backslash must be rejected.
        assert!(!p.allows_url("https://attacker.com\\@allowed.com/x"));
        assert!(!p.allows_url("https://allowed.com\\@attacker.com/x"));
        assert!(!p.allows_url("https://allowed.com\\evil.com/x"));
        assert!(!p.allows_url("https://attacker.com\\@cdn.example.com/x"));
        // Backslash in query or fragment is outside authority and parsed safely by Url.
        assert!(p.allows_url("https://allowed.com/path?q=a\\b"));

        // Bare "*" and "*." patterns must never allow arbitrary hosts (including trailing-dot FQDNs).
        let wildcard_all = perms(&["*", "*.", "*..com", "*.example.com.", ""]);
        assert!(!wildcard_all.allows_url("https://evil.com/"));
        assert!(!wildcard_all.allows_url("https://evil.com./"));
        assert!(!wildcard_all.allows_url("https://example.com/"));
        assert!(!wildcard_all.allows_url("https://sub.example.com./"));

        assert!(!is_valid_network_host_pattern("*"));
        assert!(!is_valid_network_host_pattern("*."));
        assert!(!is_valid_network_host_pattern("*..com"));
        assert!(!is_valid_network_host_pattern("*.example.com."));
        assert!(!is_valid_network_host_pattern("a.*.com"));
        assert!(is_valid_network_host_pattern("*.example.com"));
        assert!(is_valid_network_host_pattern("lrclib.net"));
    }
}
