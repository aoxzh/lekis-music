//! 日期与时间的极小工具（只用标准库）。
//!
//! 服务器 API 里两种格式都有：Subsonic / Plex 用 ISO-8601 字符串，
//! Jellyfin 的过滤参数也要 ISO-8601。`chrono` / `time` 都没进 workspace 依赖，
//! 而这里只需要"Unix 毫秒 ↔ UTC 日历"这一件事，所以手写（算法见
//! Howard Hinnant 的 `days_from_civil` / `civil_from_days`）。

/// Unix 毫秒 → `(年, 月, 日, 时, 分, 秒)`（UTC）。
pub(crate) fn civil_from_ms(ms: i64) -> (i64, u32, u32, u32, u32, u32) {
    let secs = ms.div_euclid(1000);
    let days = secs.div_euclid(86_400);
    let rem = secs.rem_euclid(86_400);
    let (y, m, d) = civil_from_days(days);
    (
        y,
        m,
        d,
        (rem / 3600) as u32,
        ((rem % 3600) / 60) as u32,
        (rem % 60) as u32,
    )
}

/// Unix 毫秒 → `YYYY-MM-DDTHH:MM:SSZ`（UTC，秒级精度）。
pub(crate) fn format_iso8601_ms(ms: i64) -> String {
    let (y, m, d, hh, mm, ss) = civil_from_ms(ms);
    format!("{y:04}-{m:02}-{d:02}T{hh:02}:{mm:02}:{ss:02}Z")
}

/// 解析 ISO-8601 时间字符串（支持 `Z` / `z` 及 `±HH:MM` / `±HHMM` / `±HH` 时区偏移与可选小数秒）。
///
/// 解析失败返回 `None`（调用方据此退化为"不过滤"，而不是让整次同步失败）。
pub(crate) fn parse_iso8601_ms(text: &str) -> Option<i64> {
    let text = text.trim();
    let (date, time_with_tz) = text.split_once('T')?;

    let mut date_parts = date.splitn(3, '-');
    let year: i64 = date_parts.next()?.parse().ok()?;
    let month: u32 = date_parts.next()?.parse().ok()?;
    let day: u32 = date_parts.next()?.parse().ok()?;
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) {
        return None;
    }

    // 先剥离末尾时区（`Z` / `z` 或 `+HH:MM` / `-HH:MM` / `+HHMM` / `+HH`），
    // 再解析时分秒与小数毫秒，防止 `.789+08:00` 被错当成 UTC。
    let (time, tz_offset_ms) = split_timezone(time_with_tz)?;

    let mut time_parts = time.splitn(3, ':');
    let hour: i64 = time_parts.next()?.parse().ok()?;
    let minute: i64 = time_parts.next()?.parse().ok()?;
    let second_part = time_parts.next()?;
    if !(0..=23).contains(&hour) || !(0..=59).contains(&minute) {
        return None;
    }
    let (second, millis) = match second_part.split_once('.') {
        Some((sec, frac)) => {
            let sec: i64 = sec.parse().ok()?;
            if frac.is_empty() || !frac.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            // 小数部分按毫秒截断（"5" → 500ms，"05" → 50ms，"005" → 5ms，"5678" → 567ms）。
            let prefix: &str = &frac[..frac.len().min(3)];
            let digits = prefix.len() as u32;
            let val: u32 = prefix.parse().ok()?;
            let scale = 10u32.pow(3 - digits);
            (sec, val * scale)
        }
        None => (second_part.parse().ok()?, 0),
    };
    if !(0..=60).contains(&second) {
        return None;
    }

    let days = days_from_civil(year, month, day);
    let local_ms =
        days * 86_400_000 + hour * 3_600_000 + minute * 60_000 + second * 1000 + i64::from(millis);
    Some(local_ms - tz_offset_ms)
}

/// 拆分时间串末尾的可选时区，返回 `(纯时间串, 相对 UTC 的毫秒偏移)`。
fn split_timezone(time_with_tz: &str) -> Option<(&str, i64)> {
    if let Some(stripped) = time_with_tz
        .strip_suffix('Z')
        .or_else(|| time_with_tz.strip_suffix('z'))
    {
        return Some((stripped, 0));
    }
    if let Some(pos) = time_with_tz.rfind(['+', '-']) {
        let sign: i64 = if time_with_tz.as_bytes()[pos] == b'-' {
            -1
        } else {
            1
        };
        let tz = &time_with_tz[pos + 1..];
        let (off_h, off_m): (i64, i64) = if let Some((h, m)) = tz.split_once(':') {
            if h.len() != 2
                || m.len() != 2
                || !h.bytes().all(|b| b.is_ascii_digit())
                || !m.bytes().all(|b| b.is_ascii_digit())
            {
                return None;
            }
            (h.parse().ok()?, m.parse().ok()?)
        } else if tz.len() == 4 {
            if !tz.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            (tz[..2].parse().ok()?, tz[2..].parse().ok()?)
        } else if tz.len() == 2 {
            if !tz.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            (tz.parse().ok()?, 0)
        } else {
            return None;
        };
        if !(0..=23).contains(&off_h) || !(0..=59).contains(&off_m) {
            return None;
        }
        let offset_ms = sign * (off_h * 3_600_000 + off_m * 60_000);
        return Some((&time_with_tz[..pos], offset_ms));
    }
    Some((time_with_tz, 0))
}

/// 公历日期 → 距 1970-01-01 的天数（可为负）。
fn days_from_civil(year: i64, month: u32, day: u32) -> i64 {
    let y = if month <= 2 { year - 1 } else { year };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400; // [0, 399]
    let mp = (i64::from(month) + 9) % 12; // [0, 11]
    let doy = (153 * mp + 2) / 5 + i64::from(day) - 1; // [0, 365]
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy; // [0, 146096]
    era * 146_097 + doe - 719_468
}

/// 距 1970-01-01 的天数 → 公历日期。
fn civil_from_days(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097; // [0, 146096]
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365; // [0, 399]
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]
    let d = doy - (153 * mp + 2) / 5 + 1; // [1, 31]
    let m = if mp < 10 { mp + 3 } else { mp - 9 }; // [1, 12]
    (if m <= 2 { y + 1 } else { y }, m as u32, d as u32)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn epoch_and_known_dates() {
        assert_eq!(days_from_civil(1970, 1, 1), 0);
        assert_eq!(days_from_civil(2000, 3, 1), 11_017);
        assert_eq!(parse_iso8601_ms("1970-01-01T00:00:00Z"), Some(0));
        // Navidrome 返回的就是这种带毫秒的格式。
        assert_eq!(
            parse_iso8601_ms("2024-05-01T12:34:56.789Z"),
            Some(1_714_566_896_789)
        );
        assert_eq!(
            parse_iso8601_ms("2024-05-01T12:34:56Z"),
            Some(1_714_566_896_000)
        );
        // 带前导零的小数毫秒（".005Z" = 5ms，而不是 500ms）
        assert_eq!(parse_iso8601_ms("1970-01-01T00:00:00.5Z"), Some(500));
        assert_eq!(parse_iso8601_ms("1970-01-01T00:00:00.05Z"), Some(50));
        assert_eq!(parse_iso8601_ms("1970-01-01T00:00:00.005Z"), Some(5));
        assert_eq!(parse_iso8601_ms("1970-01-01T00:00:00.0059Z"), Some(5));
        assert_eq!(parse_iso8601_ms("1970-01-01T00:00:00.000Z"), Some(0));
    }

    #[test]
    fn roundtrip_through_format() {
        for ms in [0, 1_714_566_896_000, 1_600_000_000_000, 2_000_000_000_000] {
            let text = format_iso8601_ms(ms);
            assert_eq!(parse_iso8601_ms(&text), Some(ms), "ms = {ms}");
        }
    }

    #[test]
    fn parses_timezone_offsets() {
        assert_eq!(parse_iso8601_ms("1970-01-01T08:00:00+08:00"), Some(0));
        assert_eq!(parse_iso8601_ms("1970-01-01T08:00:00.789+08:00"), Some(789));
        assert_eq!(parse_iso8601_ms("1970-01-01T08:00:00+0800"), Some(0));
        assert_eq!(parse_iso8601_ms("1969-12-31T19:00:00-05:00"), Some(0));
        assert_eq!(
            parse_iso8601_ms("2024-05-01T20:34:56.789+08:00"),
            parse_iso8601_ms("2024-05-01T12:34:56.789Z")
        );
        assert_eq!(parse_iso8601_ms("2024-05-01T12:34:56+25:00"), None);
        assert_eq!(parse_iso8601_ms("2024-05-01T12:34:56+08:99"), None);
        // Non-ASCII multi-byte UTF-8 timezone suffixes must return None cleanly without slicing panics.
        assert_eq!(parse_iso8601_ms("2024-05-01T12:34:56+1中"), None);
        assert_eq!(parse_iso8601_ms("2024-05-01T12:34:56+😀"), None);
        assert_eq!(parse_iso8601_ms("2024-05-01T12:34:56+08:-5"), None);
    }

    #[test]
    fn rejects_garbage() {
        assert_eq!(parse_iso8601_ms(""), None);
        assert_eq!(parse_iso8601_ms("not-a-date"), None);
        assert_eq!(parse_iso8601_ms("2024-13-01T00:00:00Z"), None);
        assert_eq!(parse_iso8601_ms("2024-05-01 12:34:56"), None);
    }
}
