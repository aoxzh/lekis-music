# Lekis Music v1.6.0 (2026-12-25)

**月兔音乐（Lekis Music）v1.6.0 正式发布！** 本次大版本从底层 Rust 音频引擎、NAS/同步内核、跨平台原生层到 Flutter 界面进行了全栈升级，带来**纯 Rust Opus 解码、PEQ 参数均衡器与发烧级 DSP/DoP/实时 FFT 频谱、NAS 自动重连、HLC 同步端到端加密（E2EE）、6 项桌面与播放新功能、`lekis-node` 仪表盘与 Plugin API 1.3，以及全量四语言界面对齐**。

---

## 中文更新说明

### 音频引擎、Opus 解码与发烧级 DSP / 频谱

- **纯 Rust Opus 与流式缓存**：新增纯 Rust 原生 Opus 解码器与分片流式缓存，改善 NAS 与远程媒体服务器播放首包起播与拖拽响应。
- **参数均衡器（PEQ）与发烧 DSP 管线**：新增自定义频点/增益/Q 值 **PEQ 参数均衡器**、**Crossfeed 交叉馈送**、**真峰值限制器（True-Peak Limiter）**、**DoP（DSD over PCM）** 透传输出与 **实时 FFT 频谱可视化**。
- **平台音频输出与投屏增强**：优化 Linux ALSA、macOS CoreAudio（Beta）底层输出切换，补强 Chromecast / DLNA 投屏实时转码能力。

### 6 项全新界面与效率功能

- **全新交互与视图**：新增 **古典作品视图（Classical Works View）**、**实时 FFT 频谱可视化**、**歌词时间轴同步编辑器**、**PEQ 可视化曲线编辑器**、**桌面快捷键自定义编辑器** 以及 **歌单缺失曲目检测/定位卡片**。
- **性能与无障碍精修**：优化高频列表渲染热点、清理旧版界面兼容层、完善键盘焦点与读屏无障碍语义。

### NAS 稳健重连、同步端到端加密（E2EE）与资料库体检

- **VFS 协议与重连升级**：SMB / WebDAV / NFS / SFTP 增加自动重连与连接池复用，显著减少睡眠唤醒或网络波动后的断连。
- **跨设备同步压缩与加密**：HLC 同步新增历史日志压缩（Compaction）与**端到端加密（E2EE）**，跨设备同步更小、更私密。
- **曲库与元数据升级**：优化文件监听、搜索排序、智能歌单、批量标签编辑及资料库健康体检（同步修正 ReplayGain SQL 边界问题）。

### 跨平台原生对齐、`lekis-node`、Plugin API 1.3 与四语言收口

- **Windows / macOS / Linux / Android 原生一致性**：补齐四大平台原生能力，打磨 Linux GTK3 悬浮歌词与跨平台全局热键绑定。
- **`lekis-node` 与 Plugin SDK 1.3**：无头 NAS 中枢 `lekis-node` 新增 Web 管理仪表盘与凭据模块；插件宿主与 JS / `wasmi` WASM SDK 全面对齐 **Plugin API 1.3** 能力权限模型。
- **全量四语言 ARB 本地化**：完成全部界面文案至 `English`、`简体中文`、`繁體中文`、`日本語` ARB 的收口，并将当前界面语言实时同步至 Rust 核心。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.6.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.6.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.6.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.6.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.6.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.6.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.6.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.6.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.6.0-*` / `ghcr.io/aoxzh/lekis-node:1.6.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.6.0** delivers a major full-stack upgrade across the Rust audio/VFS/sync engine, native platform layers (Windows, Linux, Android, macOS Beta), `lekis-node`, Plugin SDK 1.3, and Flutter UI.

### Audio Engine, Pure-Rust Opus & Audiophile DSP

- **Pure-Rust Opus & Streaming Cache**: Added native pure-Rust Opus decoding and chunked streaming cache for smoother NAS and remote playback startup and seeking.
- **Parametric EQ (PEQ), DSP & Real-Time FFT**: Introduced multi-band **PEQ**, adjustable **Crossfeed**, **True-Peak Limiter**, **DoP (DSD over PCM)** passthrough, and a **real-time FFT Spectrum Visualizer**.
- **Output & Casting Upgrades**: Hardened Linux ALSA / macOS CoreAudio (Beta) output pipelines and added on-the-fly transcoding support for Chromecast / DLNA casting.

### Six New UI & Library Productivity Features

- Added **Classical Works View**, **Real-Time FFT Spectrum Visualizer**, **Lyrics Sync Editor**, **Visual PEQ Editor**, **Custom Desktop Shortcuts Dialog**, and **Playlist Missing-Track Indicator & Recovery**.
- Improved scroll/render performance, accessibility semantics, and keyboard navigation while cleaning up legacy UI shims.

### NAS Reconnect, E2EE Sync & Library Health

- **VFS Resilience**: Added automatic reconnect and connection pooling for SMB, WebDAV, NFS, and SFTP shares.
- **Sync Compaction & E2EE**: Added HLC log compaction and optional **end-to-end encryption (E2EE)** for multi-device sync, alongside watcher, search, smart playlist, tag editing, and library health upgrades.

### Cross-Platform Parity, `lekis-node`, Plugin API 1.3 & 4-Language L10n

- Unified native platform capabilities across Windows, Linux, Android, and macOS (Beta), including hardened Linux GTK3 desktop lyrics and cross-platform global hotkeys.
- Upgraded **`lekis-node`** with a built-in Web Dashboard and credential management, and aligned the plugin host + JS / `wasmi` WASM SDK to **Plugin API 1.3**.
- Completed full 4-language ARB consolidation (`English`, `简体中文`, `繁體中文`, `日本語`) with live UI locale syncing to the Rust core.
