# Lekis Music 0.8.0 (2026-12-04)

月兔音乐（Lekis Music）0.8.0 带来 **媒体服务器双向写回与歌单同步 UI、播客倍速/跳过静音/章节/离线下载、本地文件夹实时监听、智能随机、A-B 复读、Windows 全局热键与家庭 Wi-Fi SSID 识别**，并重点修复 **Android USB DAC 直出闪退（#15）** 与 **Linux Wayland 外接显示器 1/4 缩放异常（#14）**。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 新增功能

- **媒体服务器双向写回与歌单同步（OpenSubsonic / Jellyfin / Emby / Plex）**：
  - 收藏（红心）与歌单增删改自动异步写回媒体服务器，扫描服务器源时自动拉取关联远端歌单；
  - 歌单列表页新增「同步服务器歌单」按钮，歌单详情页菜单新增「推送到媒体服务器」入口，随时主动拉取或把本地歌单推送到服务器并建立双向绑定。
- **播客完整体验（倍速 / 跳过静音 / 章节 / 离线下载）**：
  - 内置纯 Rust WSOLA 变速不变调（0.5× – 3.0×）与智能跳过静音，1.0× 默认状态完全旁路零音质/性能损耗；
  - 支持 Podlove 与 Podcast 2.0 JSON 章节跳转、单集离线下载与听完自动清理，并在正在播放页「播放工具」面板集中管理。
- **本地文件夹实时监听**：本机曲库新增或修改音乐文件后自动防抖增量扫描入库。
- **智能随机、自动漫游续播与 A-B 复读**：随机播放升级为「关 → 智能随机（艺人打散 + 偏好加权）→ 纯随机 → 关」；新增队列播完自动漫游续播开关与 A-B 区间复读。
- **Windows 系统级全局热键 & 家庭 Wi-Fi SSID 识别**：Windows 后台/托盘最小化支持全局播放控制热键（`Ctrl+Alt+P / ← / → / L / D / K`）；设置页支持配置家庭 Wi-Fi SSID，精准区分在家与外出网络环境。

### 重要修复

- **修复 Android 点击「USB DAC 比特完美直出」闪退（#15）**：补齐 `UsbAudioBridge` 的 R8/ProGuard 保留规则，并修复 Rust JNI 在异常分支短路漏清挂起异常导致 `DetachCurrentThread` 触发 ART 崩溃的问题。
- **修复 Linux Wayland 外接显示器界面缩放到窗口 1/4（#14）**：在 GTK runner 中监听 `FlView` 的 `notify::scale-factor` 并在缩放变化时重建 Wayland 子表面，解决 Hyprland / KDE 等混合 DPI 多屏环境启动或跨屏移动时内容只占窗口 1/4 的问题。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.8.0-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.8.0-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.8.0-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.8.0-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.8.0-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.8.0-linux-x64.AppImage` | 单文件，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.8.0-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### New Features

- **Media Server Two-Way Write-Back & Playlist Sync UI (OpenSubsonic / Jellyfin / Emby / Plex)**:
  - Favorites and playlist edits automatically write back to your media server, and server scans pull remote playlists automatically.
  - Added an explicit **Sync Server Playlists** button in the Playlists view and **Push to Media Server** in static playlist detail menus to link local playlists for two-way sync.
- **Podcast Playback Speed, Silence Skipping, Chapters & Offline Downloads**:
  - Pure-Rust WSOLA pitch-preserving playback speed (0.5×–3.0×) and silence skipping (zero-overhead bypass at 1.0× with silence skip off).
  - Supports Podlove `psc:chapters` and Podcast 2.0 JSON chapters, per-episode offline downloads with auto-delete after playback, and a unified Playback Tools sheet on Now Playing.
- **Local Folder Live Watcher**: Automatically triggers debounced incremental scans when files change in local music folders.
- **Smart Shuffle, Auto-Continue Radio & A-B Loop**: Shuffle cycles `Off → Smart Shuffle (artist de-clumping + preference weighting) → Random → Off`, alongside optional queue Auto-Continue and A-B loop controls.
- **Windows Global Hotkeys & Home Wi-Fi SSID Awareness**: Background/tray media shortcuts on Windows (`Ctrl+Alt+P / Left / Right / L / D / K`) and configurable Home Wi-Fi SSIDs for accurate home vs. away network routing.

### Bug Fixes

- **Fixed Android crash when toggling "USB DAC bit-perfect output" (#15)**: Added missing ProGuard/R8 keep rules for `UsbAudioBridge` and fixed a short-circuit JNI exception-clearing bug before `DetachCurrentThread` that caused an ART abort in release APKs.
- **Fixed Linux Wayland 1/4 window scaling on external monitors (#14)**: Added a `notify::scale-factor` subsurface re-realization handler in the Linux GTK runner to work around Flutter 3.50's mixed-DPI Wayland subsurface scaling regression (`flutter/flutter#196476`).

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
