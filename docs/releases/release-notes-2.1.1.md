# Lekis Music v2.1.1 (2027-01-01)

**月兔音乐（Lekis Music）v2.1.1** 聚焦深度修复 **Issue #37（Emby 4.8 / 4.9 完整协议兼容、新增用户名密码登录以及桌面端首次添加远程音源闪退/闪烁修复）**，同时落地上线了针对 **Issue #33 与 v2.1.0 深度审查** 发现的播放队列、Lekis Connect、队列暂存交互与桌面端崩溃日志诊断等一系列稳定性加固。

---

## 中文更新说明

### Emby 4.8 / 4.9 完整协议兼容与首次添加闪退修复（#37）

- **全面重写并模块化 Emby / Jellyfin Provider**：将原单体实现拆分为 `jellyfin/{mod,parse,playlists,tests}.rs` 并正式移出 `LEGACY_RATCHET`；支持 `/emby` 路径前缀自动探测缓存、`X-Emby-Token` + `X-Emby-Authorization` 双认证头、Emby `/Users` 与 `/Users/Query` 用户 ID 自动解析、宽松容错的 JSON `null`/负整数/整型 ID 解析（彻底修复扫描中途报「出现了意外错误」）、移除未解析的 `MediaSources` 重负载字段并优化分页稳定性、补齐转码 `PlaySessionId` / `UserId`、`PlayedItems` 空体播放上报以及 Emby 专属歌单创建/删除接口。
- **新增 Emby / Jellyfin 用户名密码登录**：在添加与编辑表单中新增「API 密钥 / 用户名密码」认证切换选项，通过 `POST /emby/Users/AuthenticateByName` 一次性换取访问令牌直接写入 Rust 系统凭证库（不保存明文密码），与原有 API 密钥方式并列支持。
- **修复桌面端首次添加 Emby / 远程音源闪退与界面异常**：提交表单前自动释放焦点并仅在移动端启用 `AutofillGroup`，修复 `dispose()` / 异步返回后操作 `TextEditingController` 引发的崩溃；缓存 `SourceDetail` 凭证状态，避免每次扫描进度在 UI 线程同步加解密；修复新建音源瞬间闪现「未找到音源」并补齐备用地址逐行校验。
- **优化 HTTP 错误与故障转移分类**：400/405/3xx 响应不再吞没为不透明的 `Internal` 错误，支持同主机安全的 `http -> https` 升级；`resolve_user_id` 保留网络错误以便正常故障转移；对 API Key 进行首尾空白裁剪与换行校验。

### 播放队列、Connect 与稳定性回归修复（#33 及 v2.1.0 深度审查）

- **修复自动播放、Connect 与队列暂存竞态**：修复自动播放监听器（`run_autoplay_watcher`）的 TOCTOU 竞态，改为引擎内原子校验的 `AutoplayAppend` 命令；修复 Lekis Connect `PlayIndex` 跳曲导致活跃队列暂存意外脱离与重新洗牌的问题（改用 `JumpToQueueIndex`）；修复自动续播（`auto_continue_watcher`）在校验前误清在途队列暂存绑定，以及恢复超时提前标记 `applied=true` 导致误脱离的竞态。
- **修复队列暂存切换死锁与交互体验打磨**：修复队列暂存切换在菜单关闭/组件卸载时可能锁死切换状态的死锁风险，以及连续双击清除「保存上一个」撤销提示的问题；补齐 4 语言队列暂存错误本地化；保存/重命名弹窗默认全选建议名称（回应 #33 建议）。
- **桌面端崩溃诊断与日志脱敏加固**：新增桌面端 Rust panic hook（带防重入保护与安全 stderr 写入）及 Flutter 未捕获异常日志记录，并修复日志脱敏器（`logs::redact`）在多凭证与 Unicode 行上的越界切片问题。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.1.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.1.1-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-2.1.1-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.1.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.1.1-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.1.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.1.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.1.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.1.1-*` / `ghcr.io/aoxzh/lekis-node:2.1.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.1.1** focuses on full **Issue #37 (Emby 4.8 / 4.9 protocol compatibility, Username & Password login, and desktop first-time Add Source crash & UI fixes)** alongside playback queue, Lekis Connect, Queue Stash, and desktop crash diagnostics hardening from **Issue #33 and a deep v2.1.0 audit**.

### Full Emby 4.8 / 4.9 Compatibility & Desktop Add Source Crash Fix (#37)

- **Rewritten & Modularized Emby / Jellyfin Provider**: Split into `jellyfin/{mod,parse,playlists,tests}.rs` and removed from `LEGACY_RATCHET`. Adds automatic `/emby` path prefix probing & caching, dual `X-Emby-Token` + `X-Emby-Authorization` headers, Emby `/Users` & `/Users/Query` user ID resolution, tolerant JSON parsing for `null`/negative/integer IDs (fixing mid-scan "An unexpected error occurred" failures), removal of heavy unparsed `MediaSources` payloads for stable pagination, transcoded `PlaySessionId` / `UserId`, empty-body `PlayedItems` playback reporting, and Emby-specific playlist create/delete endpoints.
- **Emby / Jellyfin Username & Password Login**: Added an **API Key / Username & Password** authentication toggle in the source form—exchanging credentials once via `POST /emby/Users/AuthenticateByName` for an access token stored directly in the Rust OS keystore (no plaintext password persisted), alongside existing API Key auth.
- **Desktop Add Source Crash & UI Hardening**: Unfocuses fields before submission and restricts `AutofillGroup` to mobile to prevent desktop focus crashes; fixes `TextEditingController` crashes after `dispose()` / async completion; caches `SourceDetail` credential status to eliminate synchronous UI-thread crypto on every scan progress tick; fixes the transient "Source not found" flash on newly created sources; and adds line-by-line fallback URL validation.
- **HTTP Error & Failover Classification**: Stops swallowing HTTP 400/405/3xx responses as opaque `Internal` errors, supports safe same-host `http -> https` upgrades, preserves network errors in `resolve_user_id` so fallback endpoints trigger cleanly, and trims/validates API keys against embedded newlines.

### Playback Queue, Connect & Stability Hardening (#33 & v2.1.0 Audit)

- **Autoplay, Connect & Queue Stash Race Fixes**: Eliminated the `run_autoplay_watcher` TOCTOU race with an engine-atomic `AutoplayAppend` command; switched Lekis Connect `PlayIndex` track jumps to `JumpToQueueIndex` so active Queue Stash sessions no longer detach or reshuffle; and fixed `auto_continue_watcher` clearing in-flight stash bindings before validation as well as restore timeouts prematurely marking `applied=true`.
- **Queue Stash UX, Deadlock Fix & 4-Locale Errors**: Fixed a deadlock that could lock the Queue Stash switching state if the menu closed or widget unmounted, and fixed double-taps clearing the **"Save previous"** undo prompt; localized Queue Stash errors across all 4 languages; and pre-selected suggested names in the Save/Rename stash dialogs (per #33 feedback).
- **Desktop Crash Diagnostics & Log Redaction**: Added a desktop Rust panic hook (with re-entrancy guard and safe stderr output) plus Flutter uncaught exception logging, and fixed out-of-bounds slicing in `logs::redact` on multi-credential and Unicode log lines.
