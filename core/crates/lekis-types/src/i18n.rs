//! 核心返回给界面的文字的语种（简体中文默认，支持 `zh-CN` / `zh-TW` / `en` / `ja` 四语）。
//!
//! 错误详情、状态原因、默认名称这类会被 App 原样显示的文字都通过 [`tr!`](crate::tr)
//! 生成：平台层在界面语言变化时调用 [`set_locale_tag`]（或向后兼容的 [`set_english`]），
//! 核心之后产生的文字就跟着切换。日志（`tracing`）不走这里。

use std::sync::atomic::{AtomicU8, Ordering};

/// 核心界面文案支持的 4 种语种。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum UiLocale {
    /// 简体中文（`zh-CN`，默认）。
    ZhCn = 0,
    /// 繁體中文（`zh-TW` / `zh-Hant` / `zh-HK` / `zh-MO`）。
    ZhTw = 1,
    /// 英文（`en`）。
    En = 2,
    /// 日文（`ja`）。
    Ja = 3,
}

impl UiLocale {
    /// 从 BCP-47 / 常见区域标签解析语种（支持 `zh-CN`、`zh_TW`、`zh-Hant`、`en-US`、`ja-JP` 等）。
    ///
    /// 空字符串回落为默认的 [`UiLocale::ZhCn`]；其余未识别的非中文标签回落为 [`UiLocale::En`]。
    pub fn from_tag(tag: &str) -> Self {
        let normalized = tag.trim().replace('_', "-").to_ascii_lowercase();
        if normalized.is_empty() {
            return Self::ZhCn;
        }
        if normalized == "ja" || normalized.starts_with("ja-") {
            return Self::Ja;
        }
        if normalized == "en" || normalized.starts_with("en-") {
            return Self::En;
        }
        if normalized == "zh" || normalized.starts_with("zh-") {
            let traditional = normalized
                .split('-')
                .skip(1)
                .any(|sub| matches!(sub, "tw" | "hk" | "mo" | "hant"));
            return if traditional { Self::ZhTw } else { Self::ZhCn };
        }
        Self::En
    }

    /// 规范化 BCP-47 标签字符串。
    pub const fn as_tag(self) -> &'static str {
        match self {
            Self::ZhCn => "zh-CN",
            Self::ZhTw => "zh-TW",
            Self::En => "en",
            Self::Ja => "ja",
        }
    }

    /// 在仅提供中/英双语文案的旧 `tr!("中文", "English")` 宏中是否应选择英文分支。
    pub const fn is_english(self) -> bool {
        matches!(self, Self::En | Self::Ja)
    }

    const fn from_u8(raw: u8) -> Self {
        match raw {
            1 => Self::ZhTw,
            2 => Self::En,
            3 => Self::Ja,
            _ => Self::ZhCn,
        }
    }
}

static LOCALE: AtomicU8 = AtomicU8::new(UiLocale::ZhCn as u8);

/// 界面语言切换时由平台层调用（4 语种枚举入口）。
pub fn set_locale(locale: UiLocale) {
    LOCALE.store(locale as u8, Ordering::Relaxed);
}

/// 界面语言切换时由平台层调用（按 BCP-47 标签解析并生效，返回解析后的语种）。
pub fn set_locale_tag(tag: &str) -> UiLocale {
    let locale = UiLocale::from_tag(tag);
    set_locale(locale);
    locale
}

/// 读取当前界面语种。
pub fn current_locale() -> UiLocale {
    UiLocale::from_u8(LOCALE.load(Ordering::Relaxed))
}

/// 界面语言切换时由平台层调用（旧版双语开关，向后兼容）。
pub fn set_english(english: bool) {
    set_locale(if english {
        UiLocale::En
    } else {
        UiLocale::ZhCn
    });
}

/// 当前界面语言在双语文案下是否走英文分支。
pub fn is_english() -> bool {
    current_locale().is_english()
}

/// 按界面语言选一句话：
/// - 经典双语形式：`tr!("中文", "English")` 或带参数 `tr!("文件 {} 不存在", "File {} not found", path)`
/// - 完整四语形式：`tr!(zh: "简体", zh_tw: "繁體", en: "English", ja: "日本語")`（同样支持格式化参数）
///
/// 结果总是 `String`。
#[macro_export]
macro_rules! tr {
    (zh: $zh:tt, zh_tw: $zh_tw:tt, en: $en:tt, ja: $ja:tt $(,)?) => {
        match $crate::i18n::current_locale() {
            $crate::i18n::UiLocale::ZhCn => ::std::format!($zh),
            $crate::i18n::UiLocale::ZhTw => ::std::format!($zh_tw),
            $crate::i18n::UiLocale::En => ::std::format!($en),
            $crate::i18n::UiLocale::Ja => ::std::format!($ja),
        }
    };
    (zh: $zh:tt, zh_tw: $zh_tw:tt, en: $en:tt, ja: $ja:tt, $($arg:tt)+) => {
        match $crate::i18n::current_locale() {
            $crate::i18n::UiLocale::ZhCn => ::std::format!($zh, $($arg)+),
            $crate::i18n::UiLocale::ZhTw => ::std::format!($zh_tw, $($arg)+),
            $crate::i18n::UiLocale::En => ::std::format!($en, $($arg)+),
            $crate::i18n::UiLocale::Ja => ::std::format!($ja, $($arg)+),
        }
    };
    ($zh:tt, $en:tt $(,)?) => {
        if $crate::i18n::is_english() {
            ::std::format!($en)
        } else {
            ::std::format!($zh)
        }
    };
    ($zh:tt, $en:tt, $($arg:tt)+) => {
        if $crate::i18n::is_english() {
            ::std::format!($en, $($arg)+)
        } else {
            ::std::format!($zh, $($arg)+)
        }
    };
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    static TEST_LOCK: Mutex<()> = Mutex::new(());

    #[test]
    fn picks_language_and_formats() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let n = 3;
        let path = "a.flac";
        set_english(false);
        assert_eq!(current_locale(), UiLocale::ZhCn);
        assert_eq!(crate::tr!("共 {n} 首", "{n} tracks"), "共 3 首");
        assert_eq!(
            crate::tr!("文件 {} 不存在", "File {} not found", path),
            "文件 a.flac 不存在"
        );
        set_english(true);
        assert_eq!(current_locale(), UiLocale::En);
        assert_eq!(crate::tr!("共 {n} 首", "{n} tracks"), "3 tracks");
        assert_eq!(
            crate::tr!("文件 {} 不存在", "File {} not found", path),
            "File a.flac not found"
        );
        set_english(false);
    }

    #[test]
    fn parses_four_locales_and_tr_macro() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());

        assert_eq!(UiLocale::from_tag(""), UiLocale::ZhCn);
        assert_eq!(UiLocale::from_tag("zh"), UiLocale::ZhCn);
        assert_eq!(UiLocale::from_tag("zh-CN"), UiLocale::ZhCn);
        assert_eq!(UiLocale::from_tag("zh_Hans_CN"), UiLocale::ZhCn);
        assert_eq!(UiLocale::from_tag("zh-TW"), UiLocale::ZhTw);
        assert_eq!(UiLocale::from_tag("zh_TW"), UiLocale::ZhTw);
        assert_eq!(UiLocale::from_tag("zh-Hant"), UiLocale::ZhTw);
        assert_eq!(UiLocale::from_tag("zh-HK"), UiLocale::ZhTw);
        assert_eq!(UiLocale::from_tag("en"), UiLocale::En);
        assert_eq!(UiLocale::from_tag("en-US"), UiLocale::En);
        assert_eq!(UiLocale::from_tag("ja"), UiLocale::Ja);
        assert_eq!(UiLocale::from_tag("ja_JP"), UiLocale::Ja);
        assert_eq!(UiLocale::from_tag("fr-FR"), UiLocale::En);

        let count = 5;
        assert_eq!(set_locale_tag("zh-CN"), UiLocale::ZhCn);
        assert_eq!(current_locale().as_tag(), "zh-CN");
        assert!(!is_english());
        assert_eq!(
            crate::tr!(
                zh: "共 {} 首",
                zh_tw: "共 {} 首歌曲",
                en: "{} tracks",
                ja: "{} 曲",
                count
            ),
            "共 5 首"
        );

        assert_eq!(set_locale_tag("zh-TW"), UiLocale::ZhTw);
        assert_eq!(current_locale().as_tag(), "zh-TW");
        assert!(!is_english());
        assert_eq!(
            crate::tr!(
                zh: "共 {} 首",
                zh_tw: "共 {} 首歌曲",
                en: "{} tracks",
                ja: "{} 曲",
                count
            ),
            "共 5 首歌曲"
        );
        // 2-arg legacy macro stays Chinese for zh-TW.
        assert_eq!(crate::tr!("默认", "Default"), "默认");

        assert_eq!(set_locale_tag("en"), UiLocale::En);
        assert_eq!(current_locale().as_tag(), "en");
        assert!(is_english());
        assert_eq!(crate::tr!(zh: "简", zh_tw: "繁", en: "EN", ja: "JA"), "EN");

        assert_eq!(set_locale_tag("ja"), UiLocale::Ja);
        assert_eq!(current_locale().as_tag(), "ja");
        assert!(is_english());
        assert_eq!(
            crate::tr!(
                zh: "共 {} 首",
                zh_tw: "共 {} 首歌曲",
                en: "{} tracks",
                ja: "{} 曲",
                count
            ),
            "5 曲"
        );
        // 2-arg legacy macro falls back to English for ja.
        assert_eq!(crate::tr!("默认", "Default"), "Default");

        set_locale(UiLocale::ZhCn);
    }
}
