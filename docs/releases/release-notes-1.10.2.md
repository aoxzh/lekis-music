# Lekis Music v1.10.2 (2026-12-28)

**月兔音乐（Lekis Music）v1.10.2** 为稳定性与社区问题修订版（Patch），集中修复 **#23（本地音源根路径报错、桌面限定磁盘删除、歌单 `itemUid` 补全与 Win32 `ShellExecuteW`）**、**#25（移动端队列窗口重复/拖拽回弹/自动翻页与车载 80 首上限）**、**#26（只读 WebDAV `MKCOL`/`501`/点文件 `403`/Digest 并发与同步 UI 防护）**、**#27（100% 字号切换保活、首帧预水合与 200% 布局溢出）**，以及智能随机恢复、曲目逐出竞态与移动端网络切换等核心稳定性修复（#18、#20）。

---

## 中文更新说明

### 社区反馈修复（#23、#25、#26、#27）

- **本地音源路径与文件操作加固（#23）**：
  - 修复通过界面新增本地音源后触发 `local source root must be an absolute path` 报错：写入配置时自动规范化 `rootPath`，并在本地文件信息、删除、文件监听、标签编辑、资料库健康检查与歌单读写全链路为既有数据库补充读取时根路径回退。
  - 将本地磁盘删除操作限定为桌面端，避免 Android Scoped Storage 报错与意外触发播放逐出；对插件曲目隐藏定位入口。
  - 补全歌单条目的 `itemUid` 迁移；Windows 端 `openFile` 升级为直接调用 Win32 `ShellExecuteW`，加固路径与特殊字符处理。
- **移动端播放队列与车载模式修复（#25）**：
  - 修复移动端 `QueueList` 窗口陈旧引发的重复行与索引漂移、超过 30 首拖拽重排回弹、队尾自动翻页失效以及 Android 惯性/越界上拉加载问题。
  - 移除车载模式（Car Mode）的 80 首播放队列上限；防止空文件夹提示吐司掩盖真实播放报错。
- **只读 WebDAV 同步与 UI 防护（#26）**：
  - 加固只读 WebDAV 同步：`MKCOL 405` 改由 `stat` 核验路径存在性避免 `409 Conflict`；将 HTTP `501` 映射为 `Unsupported`；点文件被拒返回 `403` 时保障同步拉取安全执行；修复 Digest 认证 `nc` 计数并发原子性。
  - 补强「立即同步（Sync Now）」UI 忙碌态与状态切换防重入保护。
- **自定义字体缩放与 200% 排版修复（#27）**：
  - 字体缩放跨越 `100%` 边界时保留宿主组件树与 Windows 任务栏播控处理器，不再意外重建丢失回调。
  - 启动阶段预水合 `fontScale` 与 `listDensity`，消除首帧字号闪烁；修复 200% 字号下桌面迷你播放器与窄窗全屏舞台溢出，并按比例对齐 `100%` 刻度线。

### 稳定性与核心修复（#18、#20）

- **播放引擎与状态恢复**：启动恢复完整保留 `ShuffleMode::Smart` 队列顺序与播放游标；修复暂停状态下 `EvictTrack` 对无关曲目引发满缓冲超时/误卸载的问题，并修复 `EvictNext` `prepare_rx`、EOF 刷出与边界竞态。
- **客户端异步与网络健壮性**：修复设置备份与歌词偏移在 `await` 后访问 `WidgetRef` 的生命周期隐患；修复移动端网络上下文切换竞态与纯 VPN 连接状态识别；快捷设置备份纳入 `autoPlayOnStartup`。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.10.2-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.10.2-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.10.2-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.10.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.10.2-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.10.2-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.10.2-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.10.2-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.10.2-*` / `ghcr.io/aoxzh/lekis-node:1.10.2` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.10.2** is a stability and community-fix patch release addressing **#23 (UI-added local source absolute root-path errors, desktop-only disk deletion, playlist `itemUid` completion & Win32 `ShellExecuteW`)**, **#25 (mobile queue stale-window duplicates, >30 drag-reorder snapback, tail/upward auto-paging & Car Mode 80-track cap)**, **#26 (read-only WebDAV `MKCOL`/501/dotfile-403/Digest hardening & Sync UI guards)**, **#27 (host widget & taskbar preservation across 100% font scale, startup pre-hydration & 200% layout fixes)**, and core playback/network stability (**#18, #20**).

### Community Fixes (#23, #25, #26, #27)

- **Local Sources, Safe Deletion & Playlists (#23)**:
  - Fixed `local source root must be an absolute path` on UI-added local sources via write-time `rootPath` normalization plus read-time fallback for existing databases across local file info, deletion, file watcher, tag editing, library health, and playlist I/O.
  - Gated local disk deletion to desktop platforms (preventing Android Scoped Storage errors and accidental playback eviction) and hid Locate actions for plugin tracks.
  - Completed playlist `itemUid` migration and hardened Windows `openFile` by invoking Win32 `ShellExecuteW` directly.
- **Mobile Queue & Car Mode (#25)**:
  - Fixed mobile `QueueList` stale-window duplicate rows and index drift, drag-reorder snapback past 30 tracks, tail-of-queue auto-paging, and Android overscroll/ballistic upward loading.
  - Removed the 80-track Car Mode queue cap and prevented empty-folder toasts from masking real playback errors.
- **Read-Only WebDAV & Sync UI Hardening (#26)**:
  - Hardened read-only WebDAV sync: verify `MKCOL 405` via `stat` to avoid `409 Conflict`, map HTTP `501` to `Unsupported`, keep sync pulls safe when dotfiles return `403`, and made Digest auth `nc` counter updates atomic under concurrency.
  - Added `Sync Now` UI busy and state guards against re-entrant actions.
- **Font Scaling Lifecycle & 200% Layout (#27)**:
  - Preserved host widgets and the Windows taskbar handler when crossing the `100%` font scale threshold.
  - Pre-hydrated `fontScale` and `listDensity` on startup (eliminating frame-1 flash), fixed 200% font-scale overflow in Desktop Mini Player and narrow Fullscreen Stage, and aligned the `100%` slider tick proportionally.

### Stability & Core Fixes (#18, #20)

- **Playback Engine & Restore**: Preserved `ShuffleMode::Smart` queue order and cursor on startup restore; prevented `EvictTrack` paused full-buffer timeout/teardown on unrelated tracks and closed `EvictNext` `prepare_rx`, EOF-flush, and boundary races.
- **Client Async, Network & Backup**: Fixed `WidgetRef` use after `await` in settings backup and lyrics offset; fixed mobile network context handoff races and VPN-only detection; included `autoPlayOnStartup` in quick settings backup.
