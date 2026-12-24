# Lekis Music v1.5.0 (2026-12-25)

**月兔音乐（Lekis Music）v1.5.0 发布！** 本版本全面重做了**桌面端 Mini 播放器**的视觉与交互体验，新增 **VLC 风格本机音乐主动扫描**，并在 Windows / Android / macOS / Linux 全平台支持**设为默认音频播放器与双击外部音频即开即播**。

---

## 中文更新说明

### 桌面端 Mini 播放器全面重做

- **动态专辑氛围底色与高对比度**：根据当前播放曲目的专辑封面自动融合浅色与深色柔和底色，彻底消除旧版僵硬白底卡片与底部 24px 空白槽。
- **无遮挡封面与平滑全景模式**：移除盖在专辑封面左下角的白色圆形徽标，将封面/全景切换按钮移至右上角工具区；升级圆角封面柔和阴影与 5 段指数平滑全景渐隐。
- **完整播控与交互精修**：新增红心收藏、静音/音量键、带实时时间读数与悬停加粗发光手柄的拖拽进度条（拖拽进度与拖动窗口互不干扰），鼠标滚轮调音量时弹出半透明音量 HUD 提示。

### VLC 风格主动本机音乐扫描

- **常见音乐目录自动发现**：自动识别 Windows（`Music`、`OneDrive\Music`、`Downloads`）、macOS（`~/Music`、`~/Downloads`）、Linux（`XDG_MUSIC_DIR`、`~/Downloads`）以及 Android（`Music`、`Audio`、`Download` 与网易云、QQ、酷狗、酷我、小米、华为本地音乐目录），后台 isolate 浅层探查音频并自动跳过已有父目录与空目录。
- **启动静默增量扫描**：默认开启「启动时自动扫描本机音乐」，打开应用后自动同步新歌；Android 未授权时不打扰弹窗。
- **一键扫描入口**：在空资料库、音源页与「设置 › 整理资料库」均提供一键「自动扫描本机音乐」入口与开关控制。

### 设为默认音频播放器 & 外部打开 MP3 / FLAC 等音频

- **支持 17 种纯音频格式**：`.mp3`、`.flac`、`.m4a`、`.aac`、`.wav`、`.ogg`、`.opus`、`.aiff`、`.aif`、`.ape`、`.wv`、`.tta`、`.dsf`、`.dff`、`.wma`、`.mka`、`.caf`（不误抢 `.mp4` 视频）。
- **Windows**：安装器与便携版均支持免管理员 HKCU 文件关联与 Windows「默认应用」注册；在「设置 › 播放 › 设为默认音频播放器」一键注册并直达系统默认应用页；支持冷启动参数与单实例 `WM_COPYDATA` 转发（运行中双击音频立即播放，兼容 Mini 模式与托盘唤醒）。
- **Android / macOS / Linux**：
  - Android 声明 `ACTION_VIEW` 音频意图并支持 `content://` 与 `file://` 冷/热启动直播，支持一键直达应用「默认打开」设置。
  - macOS 注册 `CFBundleDocumentTypes` 与 `application(_:open:)` 回调，并提供访达默认打开引导。
  - Linux 补全 `.desktop` `MimeType`，应用内一键调用 `xdg-mime default` 设为系统默认播放器。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.5.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.5.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.5.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.5.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.5.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.5.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.5.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.5.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.5.0-*` / `ghcr.io/aoxzh/lekis-node:1.5.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.5.0** introduces a **ground-up redesign of the Desktop Mini Player**, **VLC-style proactive local music auto-scanning**, and **cross-platform Default Audio Player / Open-With support** for MP3, FLAC, M4A, WAV, OGG, OPUS, DSD, and more.

### Redesigned Desktop Mini Player

- **Dynamic Album-Tinted Surface**: Harmonizes with the active track's artwork palette across Light and Dark themes, replacing the flat white card and eliminating the empty bottom gap.
- **Unobstructed Artwork & Panorama Mode**: Moved the backdrop toggle into the top-right utility strip for clean rounded cover art with album-tinted shadow and a smooth 5-stop panorama fade.
- **Richer Controls & Polish**: Added Love toggle, Mute/Volume control, a hover-thickening scrub bar with tabular timestamps isolated from window dragging, and a translucent floating Volume HUD on mouse wheel.

### VLC-Style Proactive Local Music Auto-Scan

- **Cross-Platform Folder Discovery**: Automatically detects standard OS music folders (Windows `Music` / `OneDrive\Music` / `Downloads`, macOS `~/Music` / `~/Downloads`, Linux `XDG_MUSIC_DIR` / `~/Downloads`, Android `Music` / `Audio` / `Download` & popular local music download folders) in a background isolate while deduplicating covered roots.
- **Startup Auto-Scan & One-Tap Scan**: Enabled by default (`scan.auto_scan_local_music`, without unprompted Android permission dialogs), with one-tap **Auto-Scan Local Music** actions in the Empty State, Sources page, and **Settings › Organize**.

### Default Audio Player & External Open-With (17 Audio Formats)

- Registers and plays `.mp3`, `.flac`, `.m4a`, `.aac`, `.wav`, `.ogg`, `.opus`, `.aiff`, `.aif`, `.ape`, `.wv`, `.tta`, `.dsf`, `.dff`, `.wma`, `.mka`, and `.caf` without claiming video `.mp4` files.
- **Windows**: Per-user HKCU registration in both the Inno Setup installer and portable builds (no UAC required), single-instance `WM_COPYDATA` forwarding for Explorer Open-With (works even in Mini Mode or tray), and one-click Windows Default Apps launch in **Settings › Playback**.
- **Android / macOS / Linux**: Android `ACTION_VIEW` intent handling with safe `content://` caching, macOS `CFBundleDocumentTypes` + `application(_:open:)`, and Linux `.desktop` `MimeType` + `xdg-mime default`.
