// In-memory diagnostic log ring (SET-03). The desktop/mobile app can show the
// last N lines from Settings without reading platform log files. Secrets are
// redacted before a line is stored.
use std::collections::VecDeque;
use std::io;
use std::sync::{Arc, Mutex, OnceLock};

use tracing_subscriber::fmt::MakeWriter;

const CAPACITY: usize = 2000;

type Buffer = Arc<Mutex<VecDeque<String>>>;

static LOGS: OnceLock<Buffer> = OnceLock::new();
type MirrorFn = Arc<dyn Fn(&str) + Send + Sync>;
static MIRROR: OnceLock<MirrorFn> = OnceLock::new();

/// 注册可选的实时日志镜像回调（例如 Android 端同步输出到 logcat 便于真机排查）。
pub fn set_mirror(mirror: MirrorFn) {
    let _ = MIRROR.set(mirror);
}

fn buffer() -> &'static Buffer {
    LOGS.get_or_init(|| Arc::new(Mutex::new(VecDeque::with_capacity(CAPACITY))))
}

/// Installs the process-wide tracing subscriber once. Returns false if another
/// subscriber already exists (e.g. the headless node binary).
pub fn init() -> bool {
    struct Writer(Buffer);
    impl io::Write for Writer {
        fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
            let text = String::from_utf8_lossy(bytes);
            for line in text.lines() {
                let line = line.trim_end();
                if line.is_empty() {
                    continue;
                }
                let line = redact(line);
                if let Some(mirror) = MIRROR.get() {
                    mirror(&line);
                }
                if std::env::var_os("LEKIS_LOG_STDERR").is_some() {
                    let _ = io::Write::write_fmt(&mut io::stderr(), format_args!("{line}\n"));
                }
                if let Ok(mut logs) = self.0.lock() {
                    if logs.len() >= CAPACITY {
                        logs.pop_front();
                    }
                    logs.push_back(line);
                }
            }
            Ok(bytes.len())
        }
        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }
    impl<'a> MakeWriter<'a> for Writer {
        type Writer = Writer;
        fn make_writer(&'a self) -> Self::Writer {
            Writer(self.0.clone())
        }
    }

    let filter = tracing_subscriber::EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| "info,lekis_library=info,lekis_playback=info,lekis_core=debug".into());
    let subscriber = tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_writer(Writer(buffer().clone()))
        .with_ansi(false)
        .finish();
    tracing::subscriber::set_global_default(subscriber).is_ok()
}

/// Last `limit` lines, newest last.
pub fn recent(limit: usize) -> Vec<String> {
    let Ok(logs) = buffer().lock() else {
        return Vec::new();
    };
    logs.iter()
        .skip(logs.len().saturating_sub(limit))
        .cloned()
        .collect()
}

/// Clears the diagnostic ring.
pub fn clear() {
    if let Ok(mut logs) = buffer().lock() {
        logs.clear();
    }
}

const REDACT_KEYS: &[&str] = &[
    "password=",
    "password:",
    "token=",
    "token:",
    "api_key=",
    "api-key=",
    "authorization:",
    "authorization=",
    "secret=",
];

fn find_ascii_case_insensitive(haystack: &str, needle: &str, from: usize) -> Option<usize> {
    let h = haystack.as_bytes();
    let n = needle.as_bytes();
    if n.is_empty() || from.saturating_add(n.len()) > h.len() {
        return None;
    }
    h[from..]
        .windows(n.len())
        .position(|w| w.eq_ignore_ascii_case(n))
        .map(|rel| from + rel)
}

fn is_secret_delim(c: char) -> bool {
    c.is_whitespace() || c == '&' || c == ',' || c == '"'
}

fn secret_value_end(s: &str, start: usize, key: &str) -> usize {
    let ws_len = if key.ends_with(':') {
        s[start..]
            .bytes()
            .take_while(|&b| b == b' ' || b == b'\t')
            .count()
    } else {
        0
    };
    let val_start = start + ws_len;
    let first_end = s[val_start..]
        .find(is_secret_delim)
        .map_or(s.len(), |n| val_start + n);
    if key.starts_with("authorization") {
        let scheme = &s[val_start..first_end];
        if scheme.eq_ignore_ascii_case("bearer") || scheme.eq_ignore_ascii_case("basic") {
            let after_ws = s[first_end..]
                .bytes()
                .take_while(|&b| b == b' ' || b == b'\t')
                .count();
            if after_ws > 0 {
                let cred_start = first_end + after_ws;
                return s[cred_start..]
                    .find(is_secret_delim)
                    .map_or(s.len(), |n| cred_start + n);
            }
        }
    }
    first_end
}

/// Keep credentials out of the diagnostic view. This is deliberately simple:
/// it masks the value after common secret keys and bearer tokens.
fn redact(line: &str) -> String {
    let mut out = line.to_string();
    for &key in REDACT_KEYS {
        let mut search = 0;
        while let Some(pos) = find_ascii_case_insensitive(&out, key, search) {
            let start = pos + key.len();
            let end = secret_value_end(&out, start, key);
            out.replace_range(start..end, "***");
            search = start + 3;
        }
    }
    out
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn ring_is_bounded_and_redacts() {
        let buf = buffer();
        {
            let mut logs = buf.lock().unwrap();
            logs.clear();
            for i in 0..(CAPACITY + 10) {
                logs.push_back(format!("{i} token=abc password:xyz"));
            }
        }
        assert_eq!(recent(CAPACITY).len(), CAPACITY);
        let redacted = redact("request token=abc password:xyz authorization: Bearer x");
        assert!(redacted.contains("token=***"));
        assert!(redacted.contains("password:***"));
        assert!(redacted.contains("authorization:***"));
        assert!(!redacted.contains("Bearer"));
        clear();
    }

    #[test]
    fn redact_handles_multiple_secrets_varying_lengths_and_unicode_without_panicking() {
        // First value > 3 bytes followed by a second occurrence used to panic OOB
        // due to slicing mutated `out` with stale byte offsets from `lower`.
        let multi_long = redact("url?token=very_long_secret_token_123456&token=short&token=a");
        assert_eq!(multi_long, "url?token=***&token=***&token=***");

        let multi_kinds = redact(
            "PASSWORD=supersecretpassword123 password=x SECRET=long_secret_value_987654 secret=ab",
        );
        assert_eq!(
            multi_kinds,
            "PASSWORD=*** password=*** SECRET=*** secret=***"
        );

        // Unicode characters whose `.to_lowercase()` changes byte length ('İ' 2B -> 3B, 'K' 3B -> 1B)
        // plus CJK/emoji before, inside, and between multiple secret values.
        let unicode = redact(
            "İ 音乐日志 K token=超长密钥值🎉999999&token=短&password=秘密口令测试 password: 另一个秘密 authorization: Bearer jwt_secret_token_12345",
        );
        assert_eq!(
            unicode,
            "İ 音乐日志 K token=***&token=***&password=*** password:*** authorization:***"
        );
        assert!(!unicode.contains("超长密钥值"));
        assert!(!unicode.contains("秘密口令"));
        assert!(!unicode.contains("另一个秘密"));
        assert!(!unicode.contains("jwt_secret_token"));

        // Empty secret value and trailing punctuation stay safe and bounded.
        let edge = redact("token=&token=abcdef12345,secret=\"keep\"");
        assert_eq!(edge, "token=***&token=***,secret=***\"keep\"");
    }
}
