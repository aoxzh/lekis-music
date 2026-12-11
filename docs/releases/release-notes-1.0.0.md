# Lekis Music v1.0.0 (2026-12-11)

**月兔音乐（Lekis Music）首个正式版本 v1.0.0 发布！** 历经数十个预览版打磨，涵盖免服务端 NAS 直连、媒体服务器双向同步、发烧级 Rust 无损解码与比特完美直出、声明式社区音源规则引擎、桌面拖拽与全屏舞台、DLNA 服务端浏览与本机投屏接收端、Android 车载大屏模式以及完整四语本地化。

> **平台说明**：Windows、Android（含车机与 Android Auto）、Linux 已达到 v1.0.0 正式版标准；macOS 版本（含 CoreAudio 采样率切换与 Carbon 全局热键）当前以 **Beta** 形式随 v1.0.0 一同发布；本版本不包含 iOS。

---

## 中文更新说明

### v1.0.0 核心亮点

- **声明式社区音源规则引擎（Plugin API 1.3，`runtime: "rule"`）**：社区可通过纯声明式 JSON 规则接入第三方音频源（受域名白名单与协议权限约束，本体不内置任何侵权规则，完全由用户按需导入）。
- **桌面拖拽播放 & 独立全屏舞台（`F11`）**：Windows / Linux / macOS 支持直接将本地音乐文件拖入窗口立即播放，拖入文件夹可选立即播放或添加为本地音源；新增无边框全屏正在播放舞台。
- **Android 车载大屏模式 & Android Auto**：专为小米澎湃车机、比亚迪 DiLink、AAOS 等横屏车机打造的防眩光大按钮界面 + Android Auto 完整浏览树与语音搜索。
- **DLNA / UPnP 双向能力 + Plex PIN 快捷登录 + 外部歌单导入**：
  - 局域网自动发现并浏览播放 **DLNA / UPnP 媒体服务器**（`ContentDirectory:1`）；
  - 可将本机开启为 **DLNA MediaRenderer 接收端**，接受手机等局域网设备的投屏音频；
  - 支持 **Plex 4 位 PIN 码网页授权登录**与服务器自动发现；
  - 支持 **iTunes XML / Spotify JSON & Exportify CSV** 歌单按元数据智能匹配导入。
- **多设备全量 HLC 同步 & 完整备份恢复**：补齐歌单、顺序、播放历史与标签覆盖层的增量同步，新增 `lekis-node` HTTP 同步中枢配置；支持完整非敏感资料库 `.json` 备份恢复与全部歌单批量 `.m3u8` 导出。
- **原生桌面与音频引擎进化**：
  - **Windows**：任务栏缩略图播控（`ITaskbarList3`）、Jump List 与开机自启；
  - **Linux**：ALSA `hw:` 直出探测、GTK3 悬浮桌面歌词、X11 全局热键，新增 `.deb` 与 `.rpm` 原生安装包；
  - **macOS（Beta）**：CoreAudio 自动切频与 Carbon 全局热键（Beta）；
  - **EBU R128 响度扫描** + `ReplayGain Auto` 防削波保护、**AcoustID 声学指纹**与中日英艺人别名等价匹配、离线下载转码档位（Original / Opus 128k / 192k / AAC 256k）。
- **歌单与曲库深度打磨**：歌单文件夹分组、2×2 四宫格自动封面拼贴、拖拽排序、作曲家与年代浏览、专辑艺人筛选、日语假名/罗马音搜索归一化与拼写容错。
- **完整四语支持**：简体中文、繁體中文、English、日本語。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.0.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.0.0-windows-x64-setup.exe` | 每用户安装器，支持应用内更新、任务栏播控与开机自启 |
| Windows x64 | `lekis-1.0.0-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.0.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.0.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.0.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.0.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.0.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.0.0-*` / `ghcr.io/aoxzh/lekis-node:1.0.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.0.0** is our first formal release — an open-source (MPL-2.0), privacy-first local & NAS Hi-Fi music player built with a Rust core and Flutter UI.

> **Platform Status**: Windows, Android (including Car Head-Units & Android Auto), and Linux are full v1.0.0 releases. macOS (including CoreAudio auto sample-rate switching and Carbon global hotkeys) ships as **Beta**. iOS is not included.

### Highlights in v1.0.0

- **Declarative Community Audio Source Rules (Plugin API 1.3, `runtime: "rule"`)**: Import pure JSON community source rules (strictly domain-allowlisted; zero third-party rules bundled) with built-in test & management UI alongside JS and sandboxed `wasmi` WASM plugins.
- **Desktop Drag-and-Drop & Fullscreen Stage (`F11`)**: Drop audio files on Windows, Linux, or macOS to play immediately, or drop folders to play now / add as a watched local library source. Press `F11` for a borderless fullscreen Now Playing stage with synced lyrics and auto-hiding controls.
- **Android Auto & Car Head-Unit Mode**: High-contrast, anti-glare widescreen Car Mode with oversized 72–84 dp transport controls tailored for Android car head-units (Xiaomi HyperOS Car, BYD DiLink, AAOS), plus full Android Auto `MediaBrowserService` browse tree and voice search.
- **DLNA MediaServer Client, Local DLNA Receiver & Plex PIN Login**: Browse LAN UPnP/DLNA MediaServers (`ContentDirectory:1`), turn your desktop into a LAN DLNA MediaRenderer receiver, sign in to Plex via 4-digit PIN + auto server discovery, and import **iTunes XML / Spotify JSON & CSV** playlists with metadata matching reports.
- **Full HLC Multi-Device Sync & Complete Library Backup**: Sync playlists, ordering, play events, ratings, and tag/lyrics overlays over NAS shares or self-hosted **`lekis-node` HTTP Sync**. Export/restore full non-secret `.json` library backups and batch-export all playlists as `.m3u8`.
- **Desktop Polish & Audio Engine Upgrades**: Windows taskbar thumbnail transport (`ITaskbarList3`), Jump List, and Launch-at-Startup; Linux ALSA `hw:` direct probing, runtime GTK3 floating lyrics, X11 global hotkeys, and native `.deb` / `.rpm` packages; macOS CoreAudio & Carbon hotkeys (**Beta**); background **EBU R128 loudness scanner** + `ReplayGain Auto` anti-clipping; **AcoustID** fingerprinting + CN/EN/JP artist alias matching; offline transcode quality profiles (`Original`, `Opus 128k/192k`, `AAC 256k`).
- **Playlists, Classical Tags & 4 Languages**: Playlist folders, 2×2 4-cover auto collages, drag-and-drop track reordering, Composer/Work/Movement tags, Composers & Decades browser, Album Artist filter, Japanese kana/romaji & typo-tolerant search, and full 4-language UI (**English, Simplified Chinese, Traditional Chinese, Japanese**).
