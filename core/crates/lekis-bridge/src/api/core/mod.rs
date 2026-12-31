//! 核心生命周期、事件流、诊断日志与按领域拆分的桥接入口。
//!
//! 业务函数分别放在同目录的子模块中，并在本模块统一重导出。

pub mod enrich;
pub mod library;
pub mod playback;
pub mod playlists;
pub mod plugins;
pub mod queue_stash;
pub mod sources;
pub mod sync;

pub use enrich::*;
pub use library::*;
pub use playback::*;
pub use playlists::*;
pub use plugins::*;
pub use queue_stash::*;
pub use sources::*;
pub use sync::*;

use std::sync::Arc;

use flutter_rust_bridge::frb;

use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::frb_generated::StreamSink;

use crate::credentials::FileCredentials;
use crate::internal::{core, SinkListener, CORE};

#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();

    #[cfg(target_os = "android")]
    {
        use std::sync::Once;
        static INIT: Once = Once::new();
        INIT.call_once(|| {
            android_logger::init_once(
                android_logger::Config::default()
                    .with_max_level(log::LevelFilter::Debug)
                    // mdns-sd 与 mio 在 debug/trace 级别会把 logcat 刷满。
                    .with_filter(
                        android_logger::FilterBuilder::new()
                            .parse("debug,mdns_sd=warn,mio=warn,polling=warn")
                            .build(),
                    )
                    .with_tag("lekis"),
            );
            lekis_core::logs::set_mirror(Arc::new(|line| {
                log::info!(target: "lekis", "{line}");
            }));
            let prev = std::panic::take_hook();
            std::panic::set_hook(Box::new(move |info| {
                log::error!("RUST PANIC: {info}");
                prev(info);
            }));
        });
    }

    #[cfg(not(target_os = "android"))]
    {
        use std::sync::Once;
        static DESKTOP_PANIC_INIT: Once = Once::new();
        DESKTOP_PANIC_INIT.call_once(|| {
            lekis_core::logs::init();
            let prev = std::panic::take_hook();
            std::panic::set_hook(Box::new(move |info| {
                let location = info
                    .location()
                    .map(|loc| format!("{}:{}:{}", loc.file(), loc.line(), loc.column()))
                    .unwrap_or_else(|| "<unknown>".to_string());
                let thread = std::thread::current();
                let thread_name = thread.name().unwrap_or("<unnamed>");
                let payload = if let Some(s) = info.payload().downcast_ref::<&str>() {
                    (*s).to_string()
                } else if let Some(s) = info.payload().downcast_ref::<String>() {
                    s.clone()
                } else {
                    "<non-string panic payload>".to_string()
                };
                let backtrace = std::backtrace::Backtrace::capture();
                tracing::error!(
                    target: "lekis_bridge::panic",
                    thread = thread_name,
                    location = %location,
                    backtrace = %backtrace,
                    "RUST PANIC: {payload}"
                );
                eprintln!("RUST PANIC on thread '{thread_name}' at {location}: {payload}");
                prev(info);
            }));
        });
    }
}

/// 创建核心（打开数据库、启动后台运行时）。重复调用直接返回。
pub fn init_core(config: CoreConfigDto) -> Result<(), CoreError> {
    if CORE.get().is_some() {
        return Ok(());
    }
    // 凭据按引用存在数据目录的 credentials.json 里（Windows 用 DPAPI 加密，见 credentials.rs）。
    let platform = lekis_core::PlatformServices {
        credentials: Arc::new(FileCredentials::open(std::path::Path::new(
            &config.data_dir,
        ))),
    };
    let inner = lekis_core::LekisCore::new(config.into(), platform)?;
    let _ = CORE.set(inner);
    // PLY-05：Android USB DAC 直出的平台层 + 恢复上次的开关。
    #[cfg(target_os = "android")]
    crate::usb_audio::init_after_core();
    Ok(())
}

/// 核心事件流（播放状态、进度、扫描进度、资料库变化……）。
pub fn core_events(sink: StreamSink<CoreEventDto>) {
    core().add_listener(Arc::new(SinkListener(sink)));
}

#[frb(sync)]
pub fn device_id() -> String {
    core().device_id().0
}

#[frb(sync)]
pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

/// 同步界面语言到核心，让核心返回给界面的默认名称与提示跟随切换（旧版双语开关，向后兼容）。
#[frb(sync)]
pub fn set_ui_language(english: bool) {
    lekis_types::i18n::set_english(english);
}

/// 同步完整 4 语种界面区域标签到核心（支持 `zh-CN` / `zh-TW` / `en` / `ja`）。
#[frb(sync)]
pub fn set_ui_locale(locale: String) {
    lekis_types::i18n::set_locale_tag(&locale);
}

/// 查询核心当前生效的规范化界面语种标签（`"zh-CN"` / `"zh-TW"` / `"en"` / `"ja"`）。
#[frb(sync)]
pub fn ui_locale() -> String {
    lekis_types::i18n::current_locale().as_tag().to_string()
}

// ---- 诊断日志（SET-03）----

/// 最近的核心日志（最多 2000 行，已做简单脱敏）。
#[frb(sync)]
pub fn recent_logs(limit: u32) -> Vec<String> {
    lekis_core::logs::recent(limit as usize)
}

/// 清空诊断日志缓冲。
#[frb(sync)]
pub fn clear_logs() {
    lekis_core::logs::clear();
}

// ---- Windows 开机自启（PTF-01）----

/// 查询是否已开启 Windows 开机自动启动。
#[frb(sync)]
pub fn is_launch_at_startup_enabled() -> bool {
    crate::windows_startup::is_launch_at_startup_enabled()
}

/// 开关 Windows 开机自动启动。
#[frb(sync)]
pub fn set_launch_at_startup(enabled: bool) -> Result<(), CoreError> {
    crate::windows_startup::set_launch_at_startup(enabled)
        .map_err(|msg| lekis_types::LekisError::new(lekis_types::ErrorCode::Io, msg).into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    static LOCALE_LOCK: Mutex<()> = Mutex::new(());

    #[test]
    fn core_version_and_four_locale_bridge_api() {
        let _guard = LOCALE_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        assert!(!core_version().is_empty());

        set_ui_locale("zh-TW".into());
        assert_eq!(ui_locale(), "zh-TW");
        assert!(!lekis_types::i18n::is_english());

        set_ui_locale("ja-JP".into());
        assert_eq!(ui_locale(), "ja");
        assert!(lekis_types::i18n::is_english());

        set_ui_locale("en-US".into());
        assert_eq!(ui_locale(), "en");
        assert!(lekis_types::i18n::is_english());

        set_ui_language(false);
        assert_eq!(ui_locale(), "zh-CN");
        assert!(!lekis_types::i18n::is_english());

        set_ui_language(true);
        assert_eq!(ui_locale(), "en");

        set_ui_locale("zh-CN".into());
        clear_logs();
        assert!(recent_logs(10).is_empty());
    }
}
