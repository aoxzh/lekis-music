//! 文本规范化：去重键、排序键、搜索键（LIB-08、LIB-07）。
//!
//! 三层转换，逐层叠加：
//! 1. **简繁归一**：繁体转简体，这样"周杰倫"和"周杰伦"是同一个键（`ferrous-opencc`）；
//! 2. **拼音**：汉字转全拼和首字母，`zhoujielun`、`zjl` 都能搜到"周杰伦"（`pinyin`）；
//! 3. **折叠**：小写、折叠空白、去首尾空白。
//!
//! 索引时把"原文 / 简体 / 全拼 / 首字母"都写进 `search_index.keys`，查询时对用户输入做
//! 同样的转换，再按前缀匹配——这样中英文混排、简繁混用、拼音缩写都能命中。
//!
//! 日文假名 / 罗马字（LIB-07 的剩余部分）尚未实现，接口不用改。

use std::sync::OnceLock;

use ferrous_opencc::config::BuiltinConfig;
use ferrous_opencc::OpenCC;
use pinyin::ToPinyin;
use wana_kana::ConvertJapanese;

/// OpenCC 的词典初始化不便宜，进程内只建一次。
fn converter() -> Option<&'static OpenCC> {
    static CONVERTER: OnceLock<Option<OpenCC>> = OnceLock::new();
    CONVERTER
        .get_or_init(|| OpenCC::from_config(BuiltinConfig::T2s).ok())
        .as_ref()
}

/// 把繁体中文转成简体。非中文原样返回。
fn to_simplified(s: &str) -> String {
    // 纯 ASCII 不需要走转换表。
    if s.is_ascii() {
        return s.to_string();
    }
    match converter() {
        Some(opencc) => opencc.convert(s),
        None => s.to_string(),
    }
}

/// 去重用的规范化名称：简繁归一、小写、折叠空白、去掉首尾空白。
pub fn norm_key(s: &str) -> String {
    to_simplified(s)
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase()
}

/// 自然数字排序的零填充宽度（覆盖 16 位十进制整数，避免 `"Track 10"` 排在 `"Track 2"` 前面）。
const NATURAL_NUMBER_WIDTH: usize = 16;

/// 把字符串中的连续数字片段（含全角数字 `０..９`）左补零，使 SQLite 字典序等同于自然数字排序。
fn pad_numeric_runs(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut digits = String::new();
    let flush_digits = |digits: &mut String, out: &mut String| {
        if digits.is_empty() {
            return;
        }
        let trimmed = digits.trim_start_matches('0');
        let significant = if trimmed.is_empty() { "0" } else { trimmed };
        if significant.len() < NATURAL_NUMBER_WIDTH {
            for _ in 0..(NATURAL_NUMBER_WIDTH - significant.len()) {
                out.push('0');
            }
        }
        out.push_str(significant);
        digits.clear();
    };

    for c in s.chars() {
        if c.is_ascii_digit() {
            digits.push(c);
        } else if ('\u{FF10}'..='\u{FF19}').contains(&c) {
            let ascii = (b'0' + (c as u32 - 0xFF10) as u8) as char;
            digits.push(ascii);
        } else {
            flush_digits(&mut digits, &mut out);
            out.push(c);
        }
    }
    flush_digits(&mut digits, &mut out);
    out
}

/// 排序键：去英文冠词、中文转拼音、连续数字自然零填充（`Track 2` < `Track 10`）。
pub fn sort_key(s: &str) -> String {
    let lower = norm_key(s);
    // 去掉英文的冠词前缀，和其他播放器保持一致。
    let stripped = ["the ", "a ", "an "]
        .into_iter()
        .find_map(|prefix| lower.strip_prefix(prefix))
        .unwrap_or(&lower);
    let pinyin = pinyin_of(stripped).to_lowercase();
    pad_numeric_runs(&pinyin)
}

/// 汉字转全拼，非汉字原样保留。`周杰伦 - 晴天` → `zhoujielun - qingtian`。
pub fn pinyin_of(s: &str) -> String {
    let mut out = String::with_capacity(s.len() * 2);
    for c in s.chars() {
        match c.to_pinyin() {
            Some(p) => out.push_str(p.plain()),
            None => out.push(c),
        }
    }
    out
}

/// 汉字转拼音首字母，非汉字原样保留。`周杰伦` → `zjl`。
pub fn initials_of(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c.to_pinyin() {
            Some(p) => out.push_str(p.first_letter()),
            None => out.push(c),
        }
    }
    out
}

/// 日文假名转罗马字（Hepburn），以及片假名/平假名归一。非日文字符原样保留（LIB-07）。
pub fn kana_romaji_of(s: &str) -> String {
    if !contains_kana(s) {
        return String::new();
    }
    s.to_romaji().to_lowercase()
}

/// 日文片假名统一转为平假名，方便平片假名互查。
pub fn to_hiragana_norm(s: &str) -> String {
    if !contains_kana(s) {
        return String::new();
    }
    s.to_hiragana().to_lowercase()
}

fn contains_kana(s: &str) -> bool {
    s.chars()
        .any(|c| ('\u{3040}'..='\u{309F}').contains(&c) || ('\u{30A0}'..='\u{30FF}').contains(&c))
}

/// 写进全文索引 `keys` 列的搜索键（多个键用空格拼接）。
///
/// 每个部分都会贡献：原文（简体化后）、拼音全拼、拼音首字母、日文平假名与罗马字。空串被丢弃，
/// 重复的键只保留一次（例如纯英文标题的原文和全拼是一样的）。
pub fn search_keys(parts: &[&str]) -> String {
    let mut keys: Vec<String> = Vec::with_capacity(parts.len() * 4);
    for part in parts {
        let text = norm_key(part);
        if text.is_empty() {
            continue;
        }
        let full = pinyin_of(&text).to_lowercase();
        let initials = initials_of(&text).to_lowercase();
        let hira = to_hiragana_norm(&text);
        let romaji = kana_romaji_of(&text);
        for key in [text, full, initials, hira, romaji] {
            if !key.is_empty() && !keys.iter().any(|k| k == &key) {
                keys.push(key);
            }
        }
    }
    keys.join(" ")
}

/// 把用户输入展开成若干 FTS5 查询词。
///
/// 用户输入原文、简繁归一后的文字、全拼、首字母、日文平假名与罗马字都会成为候选——任一命中即可，
/// 所以最后用 `OR` 连接。每个词做前缀匹配并转义引号。
///
/// 返回 `None` 表示输入里没有可搜索的字符（例如只有空白或标点）。
pub fn fts_query(input: &str) -> Option<String> {
    let text = norm_key(input);
    let mut groups: Vec<String> = Vec::new();
    let mut seen: Vec<String> = Vec::new();
    let hira = to_hiragana_norm(&text);
    let romaji = kana_romaji_of(&text);
    for variant in [
        text.clone(),
        pinyin_of(&text).to_lowercase(),
        initials_of(&text).to_lowercase(),
        hira,
        romaji,
    ] {
        if variant.is_empty() || seen.iter().any(|v| v == &variant) {
            continue;
        }
        seen.push(variant.clone());
        let terms: Vec<String> = variant
            .split(' ')
            .filter(|t| !t.is_empty() && t.chars().any(|c| c.is_alphanumeric()))
            .map(|t| format!("\"{}\"*", t.replace('"', "\"\"")))
            .collect();
        if !terms.is_empty() {
            groups.push(terms.join(" "));
        }
    }
    if groups.is_empty() {
        None
    } else if groups.len() == 1 {
        Some(groups.remove(0))
    } else {
        // 多个变体之间是"或"的关系，各自包一层括号再 OR 起来。
        Some(
            groups
                .into_iter()
                .map(|g| format!("({g})"))
                .collect::<Vec<_>>()
                .join(" OR "),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys() {
        assert_eq!(norm_key("  Jay   Chou "), "jay chou");
        assert_eq!(sort_key("The Beatles"), "beatles");
        assert_eq!(sort_key("周杰伦"), "zhoujielun");
        // 纯 ASCII 输入没有拼音变体，只展开成一组。
        assert_eq!(
            fts_query("jay \"chou"),
            Some("\"jay\"* \"\"\"chou\"*".to_string())
        );
        assert_eq!(fts_query("   "), None);
    }

    #[test]
    fn traditional_and_simplified_share_a_key() {
        assert_eq!(norm_key("周杰倫"), norm_key("周杰伦"));
        assert_eq!(norm_key("陳奕迅"), norm_key("陈奕迅"));
    }

    #[test]
    fn pinyin_variants_are_searchable() {
        let keys = search_keys(&["周杰伦", "晴天"]);
        // 原文、全拼、首字母都在里面。
        for expect in ["周杰伦", "zhoujielun", "zjl", "晴天", "qingtian", "qt"] {
            assert!(
                keys.split(' ').any(|k| k == expect),
                "缺少 {expect}: {keys}"
            );
        }
        // 纯英文只贡献一次，不重复。
        let keys = search_keys(&["Jay Chou"]);
        assert_eq!(keys.matches("jay chou").count(), 1);
    }

    #[test]
    fn query_expands_to_all_variants() {
        let q = fts_query("zjl").unwrap_or_default();
        assert!(q.contains("\"zjl\"*"), "{q}");
        // 简繁混着输入也能展开。
        let q = fts_query("周杰倫").unwrap_or_default();
        assert!(q.contains("周杰伦"), "{q}");
        assert!(q.contains("zhoujielun"), "{q}");
    }

    #[test]
    fn punctuation_only_input_yields_no_query() {
        assert_eq!(fts_query("..."), None);
        assert_eq!(fts_query("  ，。 "), None);
    }

    #[test]
    fn japanese_kana_and_romaji_are_searchable() {
        let keys = search_keys(&["ヨアソビ", "アイドル"]);
        assert!(keys.contains("よあそび"), "{keys}");
        assert!(keys.contains("yoasobi"), "{keys}");
        assert!(keys.contains("aidoru"), "{keys}");
        let q = fts_query("アイドル").unwrap_or_default();
        assert!(q.contains("あいどる") || q.contains("aidoru"), "{q}");
    }

    #[test]
    fn sort_key_uses_natural_numeric_ordering() {
        assert!(sort_key("Track 2") < sort_key("Track 10"));
        assert!(sort_key("CD 2") < sort_key("CD 10"));
        assert!(sort_key("Symphony No. 9") < sort_key("Symphony No. 40"));
        assert!(sort_key("第2章") < sort_key("第10章"));
        assert!(sort_key("第２章") < sort_key("第１０章"));
        assert_eq!(sort_key("Track 02"), sort_key("Track 2"));
        assert!(sort_key("21 Guns") < sort_key("100 Years"));
        // Pinyin + article stripping still work identically for non-numeric strings.
        assert!(sort_key("阿信") < sort_key("Bob"));
        assert_eq!(sort_key("The Beatles"), "beatles");
        assert_eq!(sort_key("周杰伦"), "zhoujielun");
    }
}
