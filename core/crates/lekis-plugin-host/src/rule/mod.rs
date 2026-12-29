//! 声明式社区音源规则引擎（API 1.3，`runtime: "rule"`）。
//!
//! 借鉴开源规则化播放器的声明式理念，完全独立以纯 Rust 实现：
//! - **零任意代码执行**：规则仅为纯 JSON 数据（请求模板 + JSONPath-lite / 线性时间正则提取 + 字段变换），
//!   无 JS / WASM 代码执行、无文件读写、无子进程权限；
//! - **最小权限沙箱**：所有 HTTP 请求（含重定向每一跳）与最终解析出的音频流 / 封面 / 视频地址，
//!   均通过与 JS / WASM 相同的 [`crate::HostBridge`] 与 [`crate::Permissions`] 域名白名单校验；
//! - **开箱共享**：支持单文件 `.json`、批量规则数组、社区 `index.json` 仓库与 `lekis://rule/<base64url>` 分享码。

mod eval;
mod runtime;
mod share;
mod spec;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests;

pub use runtime::RuleRuntime;
pub use share::{decode_rule_import_bundle, encode_rule_share_code};
pub use spec::{
    BrowseFetchRule, BrowseRouteRule, BrowseRule, DetailedExtractor, FieldExtractor,
    FolderFieldsRule, HttpStepSpec, LyricsRule, PageParamRule, RequestSpec, RuleSpec, SearchRule,
    StaticBrowseItem, StreamRule, TrackFieldsRule, TransformOp, VideoRule,
};

use percent_encoding::{AsciiSet, NON_ALPHANUMERIC};

/// RFC 3986 未保留字符集（与 `encodeURIComponent` 一致：保留 `-` `_` `.` `~`）。
pub(super) const URL_ENCODE_SET: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'_')
    .remove(b'.')
    .remove(b'~');

/// 社区规则分享链接前缀（Base64URL 无填充编码的规范化规则 JSON）。
pub const RULE_SHARE_PREFIX: &str = "lekis://rule/";

/// 单次规则调用允许执行的最大链式 HTTP 请求步数。
pub(super) const MAX_HTTP_STEPS: usize = 4;

/// 单次搜索或浏览返回的最大条目数上限。
pub(super) const MAX_EXTRACTED_ITEMS: usize = 200;

/// 单个正则编译后的状态机内存上限（1 MiB，防恶意超大正则）。
pub(super) const MAX_REGEX_SIZE: usize = 1024 * 1024;

/// 模板展开后的最大输出长度（64 KiB）。
pub(super) const MAX_TEMPLATE_BYTES: usize = 64 * 1024;

/// 单条导入规则 JSON 的最大体积（512 KiB）。
pub(super) const MAX_SINGLE_RULE_BYTES: usize = 512 * 1024;

/// 批量导入时单次允许的最大规则条数。
pub(super) const MAX_IMPORT_BATCH: usize = 64;
