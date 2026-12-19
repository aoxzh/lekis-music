# Lekis Music v1.4.0 (2026-12-19)

**月兔音乐（Lekis Music）v1.4.0 发布！** 本版本彻底修复播客倍速失真（#19）与章节加载问题，新增用户呼声很高的**启动时自动播放**（#18），并带来**播客专属快退/快进与倍速状态胶囊**、**桌面端 `Ctrl+K` / `⌘+K` 快捷命令面板与键盘快捷键速查表**以及**1–480 分钟自定义睡眠定时**。

---

## 中文更新说明

### 关键修复

- **修复播客（HE-AAC / 喜马拉雅等 `.m4a`）倍速播放与变调失真问题（#19）**：
  - `SymphoniaDecoder` 初始化时改为优先采用解码器根据 `AudioSpecificConfig`（`esds`）修正后的真实采样率与声道数，解决喜马拉雅等 HE-AAC 播客 MP4 容器声明 44.1 kHz 而核心解码实际输出 22.05 kHz 导致的 2× 倍速与芯片音失真。
  - 新增显式层级信令 HE-AAC（`AOT=5 SBR` / `AOT=29 PS`）的 AAC-LC 核心回退解码支持。
  - 解码循环与交叉淡入淡出路径支持运行时检测 `PcmFormat` 变化并自动重建重采样 / 声道映射转换级。
- **修复播客单集章节无法加载的问题**：修正播放工具面板从合成 `TrackId` 还原 `PodcastEpisodeId` 时的偏移量计算，恢复单集章节列表与跳转功能。

### 新增功能

- **启动时自动播放（#18）**：
  - 「设置 › 播放」新增「启动时自动播放」开关（默认关闭）；开启后每次启动应用并恢复上次播放队列与进度时自动继续播放，无需再手动点击播放按钮。
- **播客专属播控与倍速状态胶囊**：
  - 播放播客单集时，正在播放页播控栏自动呈现「快退 10 秒」与「快进 30 秒」快捷按钮。
  - 正在播放页音频规格栏在播放播客或调节倍速 / 开启跳过静音时展示可点击的倍速胶囊（如 `1.0×` / `1.25× · 跳静音`），一键直达倍速、跳过静音、A-B 复读与章节面板。
- **桌面端快捷命令面板（`Ctrl+K` / `⌘+K`）与键盘快捷键速查表（`Ctrl+/` / `?`）**：
  - 按下 `Ctrl+K`（macOS 为 `⌘+K`）呼出悬浮快捷命令面板，支持实时搜索曲库（歌曲 / 专辑 / 艺人）并纯键盘快速触发播放控制、切换黑胶 / CD 机 / 随身听卡座样式、打开均衡器、睡眠定时、全屏舞台与车载模式。
  - 新增 `M` 键一键静音 / 取消静音，以及 `Ctrl+/`（或 `?`）快捷键速查表（设置 › 系统中同步提供入口）。
- **睡眠定时支持自定义时长（1–480 分钟）与快速延长**：
  - 睡眠定时菜单与设置页新增「自定义时长…」（支持任意输入 1–480 分钟与快捷时长标签），定时激活后支持「再延长 5 分钟」与「再延长 15 分钟」。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.4.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.4.0-windows-x64-setup.exe` | 每用户安装器，支持原子应用内更新、单实例唤醒与任务栏播控 |
| Windows x64 | `lekis-1.4.0-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.4.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.4.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.4.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.4.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.4.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.4.0-*` / `ghcr.io/aoxzh/lekis-node:1.4.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.4.0** fixes podcast HE-AAC speed/pitch distortion (#19) and episode chapter loading, introduces optional **Auto-Play on Startup** (#18), and adds **podcast-aware transport & speed controls**, a **Desktop Quick Command Palette (`Ctrl+K` / `⌘+K`) & Keyboard Shortcuts Cheat Sheet**, and **custom sleep timer durations (1–480 min)**.

### Fixes

- **Fixed HE-AAC Podcast 2× Speed & Pitch Distortion (#19)**:
  - `SymphoniaDecoder` now reads decoder-amended `codec_params` (derived from `AudioSpecificConfig` / `esds`) instead of trusting container `mp4a` headers alone — fixing Ximalaya and other HE-AAC `.m4a` podcasts whose 22.05 kHz AAC-LC core was resampled as 44.1 kHz (playing at 2× speed with chipmunk pitch).
  - Added AAC-LC core fallback for explicit hierarchical HE-AAC (`AOT=5 SBR` / `AOT=29 PS`) streams.
  - Both the main decode loop and crossfade path now detect runtime `PcmFormat` updates and rebuild `FormatConverter` dynamically.
- **Fixed Podcast Chapter Loading**: Corrected synthetic `TrackId` decoding in the Playback Tools sheet (`1 << 40` offset) so episode chapters load and seek properly.

### New Features

- **Auto-Play on Startup (#18)**: Added an opt-in **Auto-play on startup** toggle in *Settings › Playback* to automatically resume playback after restoring your last queue and position on launch.
- **Podcast Transport & Quick Speed Pill**: Now Playing automatically swaps Shuffle/Repeat for `-10s` / `+30s` skip buttons during podcasts, and surfaces a one-tap speed / skip-silence pill in the audio quality row whenever playing a podcast or using non-1.0× speed.
- **Desktop Quick Command Palette (`Ctrl+K` / `⌘+K`) & Keyboard Shortcuts (`Ctrl+/` / `?`)**: Instant keyboard-driven launcher for searching tracks, albums, and artists alongside quick actions (playback controls, Vinyl / CD Player / Walkman style switches, Equalizer, Sleep Timer, Fullscreen Stage, Car Mode), plus `M` mute toggle and a full shortcuts cheat sheet.
- **Custom Sleep Timer Duration**: Pick any countdown from 1 to 480 minutes (with quick presets and `+5 min` / `+15 min` extend actions).
