# Lekis Music v1.10.1 (2026-12-28)

**月兔音乐（Lekis Music）v1.10.1** 为聚焦社区反馈的修订版（Patch），修复并落地 **#25（移动端队列突破 30 首连续自动翻页）**、**#26（只读 WebDAV 同步与共享索引优雅降级）** 和 **#27（70%–200% 全局字体缩放与精修正在播放排版）**，并确立严格的 SemVer 版本与发版规范。

---

## 中文更新说明

### 社区反馈修复与交互优化（#25、#26、#27）

- **移动端播放队列连续自动翻页（#25）**：Rust 播放核心在「播放文件夹及子文件夹」时始终完整入队全部曲目（无 30 首或 500 首限制）；原 30 首限制来自移动端队列渲染窗口。现在滚动接近队列底部或上拉至顶部时将自动连续加载更多/更早曲目，同时保留兜底按钮、顶栏完整曲目总数与「定位当前歌曲」。
- **只读 WebDAV 共享同步优雅降级（#26）**：将 WebDAV 写请求（`PUT` / `MOVE` / `DELETE` / `MKCOL`）返回的 HTTP `405 Method Not Allowed` 正确归类为 `PermissionDenied`；在只读共享上执行「立即同步」时自动跳过推送、保留本地 `sync_outbox` 并继续拉取（不再卡在 `Syncing`），遇到其他错误时明确显示 `Unavailable`；共享索引写入在首次遇到只读拒绝时安全停止。
- **自定义全局字体缩放与正在播放排版优化（#27）**：**设置 → 外观 → 字体大小** 新增 **70%–200%** 缩放滑块（5% 步进、实时预览、`100%` 一键重置，支持四语言、设置搜索与设置备份/恢复）；在 `100%` 时保持系统原生 `TextScaler` 不变。移动端/DAP 正在播放页标题由 `22sp` 粗体调整为 `18sp` 半粗体（桌面端 `20sp` 半粗体）并收紧间距，释放更多专辑封面高度。

### 工程规范

- 固化严格的 SemVer 版本与发版规范至 [`.agents/rules/versioning-and-release.md`](../../.agents/rules/versioning-and-release.md) 与 [`CONTRIBUTING.md`](../../CONTRIBUTING.md)。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.10.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.10.1-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.10.1-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.10.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.10.1-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.10.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.10.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.10.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.10.1-*` / `ghcr.io/aoxzh/lekis-node:1.10.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.10.1** is a focused patch release resolving community reports **#25 (continuous mobile queue auto-paging past 30 tracks)**, **#26 (graceful read-only WebDAV sync & shared-index writes)**, and **#27 (70%–200% custom font scaling & compact Now Playing title proportions)**, while codifying our strict SemVer versioning and release policy.

### Fixes & Improvements (#25, #26, #27)

- **Continuous Mobile Queue Auto-Paging (#25)**: Confirmed the Rust core queues every track across nested subfolders with no 30-track (or 500-track) cap; the 30-item limit was the mobile `QueueView` rendered window. Scrolling near the end (or dragging near the top) now automatically loads subsequent/earlier chunks continuously while keeping fallback buttons, the full total track count in the header, and Jump to Current Track.
- **Read-Only WebDAV Sync & Shared-Index Safety (#26)**: HTTP `405 Method Not Allowed` on WebDAV write methods (`PUT`, `MOVE`, `DELETE`, `MKCOL`) now maps to `ErrorCode::PermissionDenied`. `Sync Now` on read-only shares gracefully skips pushing (preserving pending local `sync_outbox` ops), continues pulling cleanly without getting stuck on `Syncing`, and reports `Unavailable` on non-permission errors. Shared-index writes stop cleanly on the first read-only rejection.
- **Custom Font Scaling & Compact Now Playing Proportions (#27)**: Added **Settings → Appearance → Font Size** with a **70%–200%** slider (5% steps, live preview card, one-tap reset to 100%, full 4-locale support, settings search, and backup/restore), preserving exact system `TextScaler` identity at 100%. Refined the mobile/DAP Now Playing track title from `22sp` bold to `18sp` semi-bold (`20sp` semi-bold on wide desktop) with tighter vertical spacing to give more room to album artwork.

### Policy

- Documented strict SemVer versioning rules and the 23-file release checklist in [`.agents/rules/versioning-and-release.md`](../../.agents/rules/versioning-and-release.md) and [`CONTRIBUTING.md`](../../CONTRIBUTING.md).
