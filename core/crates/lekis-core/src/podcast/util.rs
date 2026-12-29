//! 播客时长、日期、HTML 清洗与 URL 规范化工具函数。

use super::{MAX_DESCRIPTION_CHARS, MAX_DURATION_MS};
use lekis_types::{LekisError, Result};
use url::Url;

// ---------------------------------------------------------------------------
// 小工具：时长、日期、HTML、URL
// ---------------------------------------------------------------------------

/// `itunes:duration`：`HH:MM:SS`、`MM:SS`、纯秒数（可带小数）。
pub fn parse_duration_ms(raw: &str) -> Option<u64> {
    let raw = raw.trim();
    if raw.is_empty() {
        return None;
    }
    let parts: Vec<&str> = raw.split(':').collect();
    if parts.len() > 3 {
        return None;
    }
    let mut total = 0f64;
    for part in &parts {
        let value: f64 = part.trim().parse().ok()?;
        if !value.is_finite() || value < 0.0 {
            return None;
        }
        total = total * 60.0 + value;
        if !total.is_finite() {
            return None;
        }
    }
    let ms = (total * 1000.0).round();
    if !ms.is_finite() || ms < 0.0 || ms > MAX_DURATION_MS as f64 {
        return None;
    }
    Some(ms as u64)
}

/// RSS `pubDate`（RFC 822 / 2822，宽松）或 ISO 8601 / RFC 3339。返回 Unix 毫秒。
pub fn parse_date_ms(raw: &str) -> Option<i64> {
    let raw = raw.trim();
    if raw.is_empty() {
        return None;
    }
    if raw.as_bytes()[0].is_ascii_digit() && raw.len() >= 10 && raw.as_bytes()[4] == b'-' {
        return parse_iso8601(raw);
    }
    parse_rfc2822(raw)
}

fn parse_rfc2822(raw: &str) -> Option<i64> {
    // 去掉可选的星期：`Tue, 10 Jun 2003 04:00:00 GMT`。
    let s = raw.split_once(',').map_or(raw, |(_, rest)| rest).trim();
    let mut it = s.split_whitespace();
    let day: u32 = it.next()?.parse().ok()?;
    let month = month_index(it.next()?)?;
    let mut year: i64 = it.next()?.parse().ok()?;
    if year < 100 {
        year += if year < 50 { 2000 } else { 1900 };
    }
    let time = it.next().unwrap_or("00:00:00");
    let mut t = time.split(':');
    let hour: u32 = t.next()?.parse().ok()?;
    let minute: u32 = t.next().unwrap_or("0").parse().ok()?;
    let second: u32 = t.next().unwrap_or("0").split('.').next()?.parse().ok()?;
    let offset_min = it.next().map(zone_offset_minutes).unwrap_or(Some(0))?;
    to_unix_ms(year, month, day, hour, minute, second, offset_min)
}

fn parse_iso8601(raw: &str) -> Option<i64> {
    let year: i64 = raw.get(0..4)?.parse().ok()?;
    let month: u32 = raw.get(5..7)?.parse().ok()?;
    let day: u32 = raw.get(8..10)?.parse().ok()?;
    let rest = raw.get(10..).unwrap_or("");
    if rest.is_empty() {
        return to_unix_ms(year, month, day, 0, 0, 0, 0);
    }
    let rest = rest.trim_start_matches(['T', 't', ' ']);
    let hour: u32 = rest.get(0..2)?.parse().ok()?;
    let minute: u32 = rest.get(3..5)?.parse().ok()?;
    let mut idx = 5;
    let mut second = 0;
    if rest.as_bytes().get(5) == Some(&b':') {
        second = rest.get(6..8)?.parse().ok()?;
        idx = 8;
    }
    let mut tail = &rest[idx..];
    if tail.starts_with('.') {
        let frac_len = tail[1..].chars().take_while(char::is_ascii_digit).count();
        tail = &tail[1 + frac_len..];
    }
    let offset = match tail {
        "" | "Z" | "z" => 0,
        tz => zone_offset_minutes(tz)?,
    };
    to_unix_ms(year, month, day, hour, minute, second, offset)
}

fn month_index(name: &str) -> Option<u32> {
    const MONTHS: [&str; 12] = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ];
    let lower = name.to_ascii_lowercase();
    MONTHS
        .iter()
        .position(|m| lower.starts_with(m))
        .map(|i| i as u32 + 1)
}

fn zone_offset_minutes(zone: &str) -> Option<i32> {
    let zone = zone.trim();
    match zone.to_ascii_uppercase().as_str() {
        "GMT" | "UT" | "UTC" | "Z" => return Some(0),
        "EST" => return Some(-5 * 60),
        "EDT" => return Some(-4 * 60),
        "CST" => return Some(-6 * 60),
        "CDT" => return Some(-5 * 60),
        "MST" => return Some(-7 * 60),
        "MDT" => return Some(-6 * 60),
        "PST" => return Some(-8 * 60),
        "PDT" => return Some(-7 * 60),
        _ => {}
    }
    let (sign, digits) = match zone.as_bytes().first()? {
        b'+' => (1, &zone[1..]),
        b'-' => (-1, &zone[1..]),
        // 不认识的时区缩写按 UTC 处理，总比整条丢掉强。
        _ => return Some(0),
    };
    let digits: String = digits.chars().filter(char::is_ascii_digit).collect();
    if digits.len() != 4 {
        return Some(0);
    }
    let hours: i32 = digits[0..2].parse().ok()?;
    let minutes: i32 = digits[2..4].parse().ok()?;
    Some(sign * (hours * 60 + minutes))
}

fn to_unix_ms(
    year: i64,
    month: u32,
    day: u32,
    hour: u32,
    minute: u32,
    second: u32,
    offset_min: i32,
) -> Option<i64> {
    if !(1..=12).contains(&month)
        || !(1..=31).contains(&day)
        || hour > 24
        || minute > 59
        || second > 60
    {
        return None;
    }
    // Howard Hinnant 的 days_from_civil。
    let y = if month <= 2 { year - 1 } else { year };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let m = month as i64;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + day as i64 - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    let secs = days * 86_400 + hour as i64 * 3600 + minute as i64 * 60 + second as i64
        - offset_min as i64 * 60;
    Some(secs * 1000)
}

/// 毫秒时间戳 → `YYYY-MM-DD`（UTC）。
pub(super) fn format_date(ms: i64) -> String {
    let days = ms.div_euclid(86_400_000);
    // civil_from_days
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    format!("{y:04}-{m:02}-{d:02}")
}

/// 简介里的 HTML → 纯文本：块级标签换行，其余标签去掉，常见实体解码，空白折叠。
///
/// 仅当 `<` 后紧跟合法 HTML 标签/注释起始字符且存在配对 `>` 时才当作标签剥离，
/// 避免把标题或文案中的 `"A < B"`、`"C++ <3"` 误截断。
pub fn html_to_text(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut chars = html.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '<' {
            let looks_like_tag_start = chars
                .peek()
                .is_some_and(|next| next.is_ascii_alphabetic() || matches!(next, '/' | '!' | '?'));
            if looks_like_tag_start {
                let mut probe = chars.clone();
                let mut tag = String::new();
                let mut found_close = false;
                for t in probe.by_ref() {
                    if t == '>' {
                        found_close = true;
                        break;
                    }
                    // 非注释标签内再次出现 `<` 说明前面的 `<` 并非标签。
                    if t == '<' && !tag.starts_with("!--") {
                        break;
                    }
                    tag.push(t);
                    if tag.len() > 4096 {
                        break;
                    }
                }
                if found_close {
                    chars = probe;
                    let name = tag
                        .trim_start_matches('/')
                        .split(|ch: char| ch.is_whitespace() || ch == '/')
                        .next()
                        .unwrap_or("")
                        .to_ascii_lowercase();
                    if matches!(
                        name.as_str(),
                        "br" | "p" | "div" | "li" | "ul" | "ol" | "h1" | "h2" | "h3" | "h4" | "tr"
                    ) {
                        out.push('\n');
                    }
                    continue;
                }
            }
            out.push('<');
            continue;
        }
        if c == '&' {
            let mut entity = String::new();
            while let Some(&n) = chars.peek() {
                if n == ';' || entity.len() > 10 || n.is_whitespace() || n == '&' {
                    break;
                }
                entity.push(n);
                chars.next();
            }
            if chars.peek() == Some(&';') {
                chars.next();
                if let Some(decoded) = decode_entity(&entity) {
                    out.push(decoded);
                    continue;
                }
                out.push('&');
                out.push_str(&entity);
                out.push(';');
            } else {
                out.push('&');
                out.push_str(&entity);
            }
            continue;
        }
        out.push(c);
    }
    // 折叠空白：行内多个空格并成一个，连续空行最多保留一个。
    let mut result = String::with_capacity(out.len());
    let mut blank_run = 0;
    for line in out.lines() {
        let line = line.split_whitespace().collect::<Vec<_>>().join(" ");
        if line.is_empty() {
            blank_run += 1;
            if blank_run > 1 || result.is_empty() {
                continue;
            }
        } else {
            blank_run = 0;
        }
        if !result.is_empty() {
            result.push('\n');
        }
        result.push_str(&line);
    }
    result.trim().to_string()
}

fn decode_entity(entity: &str) -> Option<char> {
    if let Some(num) = entity.strip_prefix('#') {
        let code = if let Some(hex) = num.strip_prefix(['x', 'X']) {
            u32::from_str_radix(hex, 16).ok()?
        } else {
            num.parse().ok()?
        };
        return char::from_u32(code);
    }
    Some(match entity {
        "amp" => '&',
        "lt" => '<',
        "gt" => '>',
        "quot" => '"',
        "apos" => '\'',
        "nbsp" => ' ',
        "hellip" => '…',
        "mdash" => '—',
        "ndash" => '–',
        "ldquo" => '“',
        "rdquo" => '”',
        "lsquo" => '‘',
        "rsquo" => '’',
        "middot" => '·',
        "copy" => '©',
        _ => return None,
    })
}

pub(super) fn truncate(text: String) -> String {
    if text.chars().count() <= MAX_DESCRIPTION_CHARS {
        return text;
    }
    let mut cut: String = text.chars().take(MAX_DESCRIPTION_CHARS).collect();
    cut.push('…');
    cut
}

pub(super) fn nonempty(value: Option<String>) -> Option<String> {
    value
        .map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

pub(super) fn host_of(url: &str) -> String {
    Url::parse(url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .unwrap_or_else(|| lekis_types::tr!("播客", "Podcast"))
}

/// 校验 http/https 地址并规范化。
pub fn validate_http_url(raw: &str) -> Result<String> {
    let raw = raw.trim();
    let url = Url::parse(raw).map_err(|e| LekisError::invalid(format!("invalid address: {e}")))?;
    match url.scheme() {
        "http" | "https" => {}
        scheme => {
            return Err(LekisError::invalid(format!(
                "unsupported scheme `{scheme}`; only http and https are allowed"
            )))
        }
    }
    if url.host_str().is_none() {
        return Err(LekisError::invalid("address has no host"));
    }
    Ok(url.to_string())
}

/// 用户输入的订阅地址：支持 `feed://`、`itpc://`、`pcast://` 和省略协议。
pub fn normalize_feed_input(raw: &str) -> Result<String> {
    let raw = raw.trim();
    let lower = raw.to_ascii_lowercase();
    for prefix in ["feed://", "itpc://", "pcast://", "podcast://"] {
        if lower.starts_with(prefix) {
            return validate_http_url(&format!("https://{}", &raw[prefix.len()..]));
        }
    }
    if lower.starts_with("feed:http") {
        return validate_http_url(&raw[5..]);
    }
    if !lower.contains("://") {
        return validate_http_url(&format!("https://{raw}"));
    }
    validate_http_url(raw)
}

/// 从 Apple Podcasts 网页地址里取目录 ID（`.../id1234567890`）。
pub fn apple_podcast_id(raw: &str) -> Option<i64> {
    let url = Url::parse(raw.trim()).ok()?;
    let host = url.host_str()?;
    if !(host.ends_with("podcasts.apple.com") || host.ends_with("itunes.apple.com")) {
        return None;
    }
    url.path_segments()?
        .filter_map(|seg| seg.strip_prefix("id"))
        .find_map(|id| id.parse().ok())
}

pub(super) fn resolve_url(base: Option<&Url>, raw: &str) -> Option<String> {
    let raw = raw.trim();
    if raw.is_empty() {
        return None;
    }
    let joined = match base {
        Some(base) => base.join(raw).ok()?,
        None => Url::parse(raw).ok()?,
    };
    matches!(joined.scheme(), "http" | "https").then(|| joined.to_string())
}
