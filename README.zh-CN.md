<div align="center">

<img src="app/assets/brand/mark.png" alt="月兔音乐 Logo" width="108" height="108" />

# 月兔音乐 · Lekis Music

**开源跨平台本地 / NAS 无损音乐播放器 · 无需部署服务端，开箱即听**

[![最新版本](https://img.shields.io/badge/Release-v2.1.2-6E5BF0.svg)](https://github.com/aoxzh/lekis-music/releases/latest)
[![开源协议: MPL-2.0](https://img.shields.io/badge/License-MPL--2.0-3B82F6.svg)](LICENSE)
[![核心: Rust](https://img.shields.io/badge/Core-Rust-F97316.svg)](core/)
[![界面: Flutter](https://img.shields.io/badge/UI-Flutter-02569B.svg)](app/)
[![支持平台](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%E4%B8%8E%E8%BD%A6%E6%9C%BA%20%7C%20Linux%20%7C%20macOS%20Beta-10B981.svg)](#安装与下载)

**[English](README.md)** · **简体中文** · **[🌐 官网](https://lekis.aoxzh.org)** · **[Releases 下载](https://github.com/aoxzh/lekis-music/releases)** · **[更新日志](CHANGELOG.md)** · **[贡献者](#贡献者)** · **[插件 SDK](plugin-sdk/)**

</div>

> **月兔音乐（Lekis Music）** 是一款隐私优先、开源免费（MPL-2.0）的高解析音乐播放器，由 **Rust 音频与曲库核心** + **Flutter 跨平台界面** 驱动。**无需在 NAS 上部署任何服务端**，支持 **VLC 风格本机音乐主动扫描**、**17 种纯音频格式默认播放器与双击即播** 以及 **SMB / WebDAV / NFS / SFTP 按需浏览直播**；同时也原生接入 **Navidrome / OpenSubsonic、Jellyfin、Emby、Plex** 并支持双向写回与歌单同步。专为 **10 万首级大曲库**（~0.3 秒冷启动）、**样本级无缝播放** 与 **比特完美输出** 打造。如果你也在寻找同源的本地 / NAS 4K HDR 影音播放器与海报墙，欢迎关注姊妹项目 **[焰狮影院（Fira Player）](https://github.com/aoxzh/fira-player)**。

---

## 核心特色

<table>
<tr>
<td width="50%" valign="top">

### 免服务端直连 NAS、多级目录树与 VLC 自动扫描
直连 **本地目录、SMB、WebDAV、NFSv3、SFTP 与 DLNA/UPnP 媒体服务器**；支持 **NAS 实时远程文件浏览与免扫描直播**（可选全盘扫描、仅选定目录或极速索引）、**常驻多级文件夹目录树与子树递归队列**、**自然数字排序**（含发行年份与文件修改时间）、**VLC 风格启动静默探测本机常见音乐目录**、全平台**设为默认音频播放器**（支持 MP3 / FLAC / M4A / WAV / OGG / OPUS / DSD 等 17 种纯音频格式双击即播）、桌面拖拽播放及 **`.lekis/index` 共享索引**。

</td>
<td width="50%" valign="top">

### 媒体服务器、移动网络音质、外部导入与全量同步
原生支持 **OpenSubsonic（Navidrome 等）、Jellyfin、Emby、Plex（4 位 PIN 码网页登录与服务器发现）**；支持自选**移动网络播放音质**（原画直连 / 320 / 192 / 128 kbps）与计费/低电量省流控制、**iTunes XML / Spotify JSON & CSV** 歌单匹配导入、跨设备 **HLC 全量同步**（NAS 目录或 **`lekis-node`** HTTP 中枢）与完整资料库 **JSON 备份恢复**。

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 发烧级 Rust 引擎、Sing 人声衰减与音频信号路径
原生解码 **FLAC、ALAC、WAV、AIFF、Opus、Ogg、MP3、AAC / HE-AAC、APE、TTA、DSD（DSF/DFF/DoP）与 CUE**；样本级无缝播放与**不可播曲目自动跳过**、**Windows WASAPI 独占**、**Linux ALSA 直出**、**macOS CoreAudio（Beta）**、**Android USB DAC 比特完美直出**（Android 14+ HAL + 纯 Rust `usbfs`）、**端到端音频信号路径与演职员检查器**、**实时人声衰减（Sing）**、**EBU R128 响度扫描**、WSOLA 0.5×–3.0× 变速不变调及 10 段 GEQ / PEQ（**9 套音乐风格 + 10 套耳机 AutoEQ 预设**）。

</td>
<td width="50%" valign="top">

### 桌面端精修：可拖拽分栏、Linux 一体化标题栏与歌词滑动定位
支持**可拖拽调整分栏宽度**（侧栏 / 目录树 / 右侧面板）与**启动恢复上次页面/目录**、**Linux 一体化深色自绘标题栏与统一 CJK 无衬线排版**、专辑氛围底色 **Mini 播放器**、**`Ctrl+K` / `⌘+K` 快捷命令面板**、**歌词滑动定位与快捷 `±0.5s` 微调**、**视觉化流派卡片**、**首页最近添加歌曲与批量全选/收藏/下载**、**播放历史单删与清空**、免 Key 多源封面与逐字歌词（**Windows Direct2D / Linux GTK3 / macOS 悬浮歌词**）、**`F11` 全屏舞台**、可选 **AI 歌词翻译**及完整 **四语言界面**。

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 博朗风 CD 机、无限随心听、歌词海报与车机模式
内置四种精细打磨的播放页样式：**博朗工业风便携 CD 机（M-701）**（默认，3D 透视亚克力掀盖 + 暖橡木/深胡桃木桌面）、**阳极氧化拉丝铝 Hi-Fi 随身听双 VU 卡座**、**烟熏聚碳酸酯复古磁带**与**现代封面**；新增**无限随心听（Autoplay `∞`）**、**队列播放历史**与**可分享歌词海报卡片**；搭配抗眩光**车载大屏模式**（小米澎湃 / 比亚迪 DiLink / AAOS）与 **Android Auto**、**Lekis Connect** 局域网遥控、Chromecast/DLNA 投屏及**本机 DLNA 投屏接收端**。

</td>
<td width="50%" valign="top">

### 纯粹本地、内置 Internet Archive 与社区插件生态
采用 **MPL-2.0** 开源协议，**无账号、无广告、无遥测**。默认内置合规开源插件 **Internet Archive 开放音频**（公共领域 / CC 协议 / Live Music Archive / LibriVox）与官方视频页兼容层，同时支持类 Kazumi **声明式 JSON 社区音源规则（Plugin API 1.3）**、**JS** 与 **沙箱 `wasmi` WASM 插件**（域名白名单 + Ed25519 验签，绝不内置侵权第三方音源）。

</td>
</tr>
</table>

---

## 界面截图与官方宣传片

<p align="center">
  <a href="https://lekis.aoxzh.org/assets/video/lekis-60s-16x9.mp4">
    <img src="website/assets/video/lekis-60s-16x9-poster.webp" alt="月兔音乐 60 秒官方宣传片" width="100%" />
  </a>
</p>

<table>
<tr>
<td width="50%" align="center">
<img src="docs/screenshots/hero-showcase.png" alt="月兔音乐桌面资料库与跨端概览" width="100%" />
<br /><sub><strong>桌面资料库与多端概览</strong></sub>
</td>
<td width="50%" align="center">
<img src="docs/screenshots/desktop-now-playing-walkman.png" alt="阳极氧化拉丝铝 Hi-Fi 随身听双 VU 卡座" width="100%" />
<br /><sub><strong>阳极氧化拉丝铝 Hi-Fi 随身听双模拟 VU 卡座</strong></sub>
</td>
</tr>
<tr>
<td width="50%" align="center">
<img src="docs/screenshots/desktop-now-playing-lyrics.png" alt="月兔音乐桌面宽屏双栏逐字歌词" width="100%" />
<br /><sub><strong>宽屏双栏逐字与 AI 翻译歌词</strong></sub>
</td>
<td width="50%" align="center">
<img src="docs/screenshots/car-mode-showcase.png" alt="月兔音乐安卓车机大屏模式" width="100%" />
<br /><sub><strong>安卓车载大屏模式（小米澎湃 / 比亚迪 DiLink / AAOS）</strong></sub>
</td>
</tr>
</table>

---

<a id="安装与下载"></a>

## 安装与下载（v2.1.2 正式版）

所有正式产物均由 GitHub Actions 自动构建并附带 `SHA256SUMS.txt` 校验和。

| 平台 | 当前阶段 | 下载与包管理器 |
|---|---|---|
| **Windows**（10/11 x64） | **v2.1.2 正式版** | [安装器 EXE / 便携 ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **WinGet**（`aoxzh.LekisMusic`） |
| **Android**（8.0+ arm64 · 手机 / 平板 / 车机） | **v2.1.2 正式版** | [正式签名 APK](https://github.com/aoxzh/lekis-music/releases/latest)（含车载大屏、Android Auto 与系统默认音频打开；无需 Google 服务） |
| **Linux**（x86_64） | **v2.1.2 正式版** | [`x86_64.AppImage`](https://github.com/aoxzh/lekis-music/releases/latest) · **`.deb`** · **`.rpm`** · `.tar.gz` |
| **macOS**（Apple Silicon） | **v2.1.2 Beta** | [DMG / ZIP](https://github.com/aoxzh/lekis-music/releases/latest) *(CoreAudio 自动切频与 Carbon 全局热键为 Beta)* |
| **`lekis-node`**（无头 NAS 节点） | **v2.1.2 正式版** | [Linux / macOS / Windows 二进制](https://github.com/aoxzh/lekis-music/releases/latest) · `ghcr.io/aoxzh/lekis-node:latest`（`amd64` / `arm64`） |

```powershell
winget install aoxzh.LekisMusic
```

> WinGet（`aoxzh.LekisMusic`）已正式上架（经 [microsoft/winget-pkgs#496948](https://github.com/microsoft/winget-pkgs/pull/496948) 合并）。新版本同步至 WinGet 时，因微软自动校验流程可能较 GitHub Releases 略有延迟。macOS 和 Linux 请使用上面的 GitHub Release 安装包。不提供自建 Homebrew Tap 或 Scoop bucket。

---

## 技术规格与格式支持

| 类别 | 支持详情 |
|---|---|
| **音频格式** | FLAC、ALAC、WAV、AIFF、Opus、Ogg Vorbis、MP3、AAC / M4A / HE-AAC、APE、TTA、DSD（DSF / DFF）、CUE 分轨；支持将月兔音乐设为 17 种纯音频格式的**全平台默认音频播放器** |
| **本地与 NAS** | 本地文件夹（VLC 风格启动主动扫描、实时监听与桌面拖拽播放）、SMB、WebDAV、NFSv3、SFTP（密码与 OpenSSH 私钥）、NAS 按需远程浏览直播与极速索引模式、DLNA/UPnP 媒体服务器 |
| **媒体服务器** | OpenSubsonic（Navidrome / Gonic / Airsonic）、Jellyfin、Emby、Plex（4 位 PIN 网页登录 + 收藏与歌单双向写回），支持移动网络音质档位与计费/低电量省流策略 |
| **音频输出与 DSP** | 样本级无缝播放、智能静音交叉淡入淡出、Windows WASAPI 独占、Linux ALSA 直出、macOS CoreAudio（Beta）、Android USB DAC 比特完美直出（Android 14+ HAL + 纯 Rust `usbfs`）、EBU R128 响度扫描与防削波 ReplayGain Auto、10 段均衡器、WSOLA 0.5×–3.0× 倍速与跳过静音、A-B 复读、Chromecast / DLNA 投屏与本机 DLNA MediaRenderer 接收端、局域网空间声场（Beta） |
| **播放样式、歌词与桌面** | **博朗风便携 CD 机（M-701）**、**Hi-Fi 随身听双 VU 卡座**、**复古磁带**、**现代封面**；全面重做的**专辑氛围底色桌面 Mini 播放器**；**`Ctrl+K` / `⌘+K` 快捷命令面板**与 `Ctrl+/` 快捷键速查表；多源逐字/双语歌词与自定义 HTTP 元数据 API、Windows Direct2D / Linux GTK3 / macOS 悬浮歌词、`F11` 全屏舞台、Windows 任务栏播控/Jump List/开机自启、Android Auto 与车载大屏模式、可选 AI 歌词翻译（`Hy-MT3 1.8B` / Ollama / OpenAI） |
| **曲库、歌单与同步** | 10 万首 ~0.3 秒冷启动、Composer/Work/Movement 标签、作曲家与年代浏览、专辑艺人筛选、日语假名/罗马音与容错搜索、歌单文件夹/四宫格拼贴/拖拽排序、iTunes XML / Spotify JSON & CSV 匹配导入、M3U/XSPF、全量 HLC 同步（NAS + `lekis-node` HTTP）、完整 JSON 备份恢复、AcoustID 指纹、离线下载转码档位 |
| **插件、多语与隐私** | 内置官方 **Internet Archive 开放音频** 与 **视频播放** 插件 + 声明式社区音源规则引擎（API 1.3）+ JS + 沙箱 `wasmi` WASM 插件（Ed25519 验签，绝不内置侵权规则）；**四语言界面**（简体中文 / 繁體中文 / English / 日本語）；100% 本地 SQLite 与系统钥匙串加密；零账号、零遥测、零广告 |

---

## 技术架构与源码构建

| 层级 | 技术栈 | 目录 |
|---|---|---|
| **音频与业务核心** | Rust 2021、tokio、SQLite、Symphonia、cpal / WASAPI / AAudio / `usbfs` | [`core/`](core/) |
| **FFI 桥接层** | `flutter_rust_bridge` v2 | [`core/crates/lekis-bridge`](core/crates/lekis-bridge) |
| **跨平台界面** | Flutter + Riverpod（标准 ARB 本地化） | [`app/`](app/) |
| **桌面悬浮歌词** | Win32 Direct2D / DirectWrite、Linux GTK3 与 macOS AppKit | [`core/crates/lekis-desktop-lyrics`](core/crates/lekis-desktop-lyrics) |
| **插件运行时与 SDK** | QuickJS + `wasmi` WASM + 声明式规则引擎、JSON Schema、TypeScript、WIT | [`plugin-sdk/`](plugin-sdk/) |
| **无头 NAS 节点** | Axum OpenSubsonic + 同步中枢（`lekis-node`） | [`core/bins/lekis-node`](core/bins/lekis-node) |

<details>
<summary><strong>目录结构与常用构建命令</strong></summary>

```text
core/                 Rust 工作区（lekis-types / vfs / library / scanner / providers /
                      enrich / playback / desktop-lyrics / plugin-host / core / bridge / node）
app/                  Flutter 客户端（Android / Windows / macOS / Linux，Cargokit 自动编 Rust）
packaging/            WinGet / AUR / Flathub / Homebrew / Scoop 分发清单与 Linux 桌面元数据
plugin-sdk/           社区规则 / JS / WASM 插件协议、Schema、测试与示例
design/               跨平台设计 Token（由 Flutter 单元测试自动校验一致性）
docs/                 架构文档、界面截图与更新说明
```

**开发环境**：Rust stable（[`core/rust-toolchain.toml`](core/rust-toolchain.toml)）、Flutter stable（Dart `^3.14.0`）、JDK 17 + NDK `28.2.13676358`（Android）、Visual Studio C++ MSVC（Windows）。

```bash
# Rust 核心：格式化、静态检查、测试
cd core && cargo fmt --all && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace

# 插件 SDK：Node 测试
node --test plugin-sdk/tests/*.test.mjs

# Flutter 客户端：静态分析与测试
cd app && flutter pub get && flutter analyze && flutter test

# 正式构建
cd app && flutter build apk --release --target-platform android-arm64
cd app && flutter build windows --release
cd app && flutter build linux --release
cd app && flutter build macos --release
```

</details>

---

## 常见问题

<details>
<summary><strong>使用月兔音乐必须部署 Navidrome / Jellyfin / Plex 服务端吗？</strong></summary>

**不需要。** 你可以直接通过 **SMB / WebDAV / NFS / SFTP** 播放 NAS 共享目录或本机文件夹，零服务端配置，还支持免全盘扫描的按需远程浏览直播。如果你已经部署了 Navidrome、Jellyfin、Emby 或 Plex，也可以原生接入并与本地曲库统一管理。

</details>

<details>
<summary><strong>支持无损、无缝播放和比特完美输出吗？</strong></summary>

**支持。** Rust 引擎原生解码各类无损与 DSD/CUE 格式，支持样本级无缝过渡（自动去除 MP3/AAC 编码器延迟与填充）；Windows 支持 **WASAPI 独占模式**，Linux 支持 **ALSA 直出**，Android 同时支持 Android 14+ `MIXER_BEHAVIOR_BIT_PERFECT` 与内置的**纯 Rust `usbfs` UAC1/UAC2 USB DAC 比特完美直出驱动**（无需 root 与 `libusb`，可绕过受限的厂商 Audio HAL）。

</details>

<details>
<summary><strong>我的曲库与密码数据存在哪里？</strong></summary>

100% 保存在本机（Windows：`%APPDATA%\dev.lekis\lekis\`；Android：`dev.lekis.music` 私有目录）。所有服务器凭据均使用系统钥匙串加密，不经过任何第三方云服务器。完整隐私说明请参阅 [PRIVACY.md](PRIVACY.md) 或 [lekis.aoxzh.org/privacy.html](https://lekis.aoxzh.org/privacy.html)。

</details>

<details>
<summary><strong>为什么 vivo / iQOO OriginOS 的通知栏媒体控件较简单、不支持原子岛？</strong></summary>

月兔音乐完整实现了 Android 标准的 `MediaSession` + `MediaStyle` 协议，在原生 Android、Pixel、三星 One UI、小米澎湃 OS 与 OPPO ColorOS 上均自动渲染现代媒体卡片。但 vivo / iQOO OriginOS 将原子随身听与原子岛限制在封闭的系统白名单内，对第三方开源播放器会强制降级为传统样式，属于系统策略限制，我们不采用伪装商业包名的绕过方案。

</details>

<details>
<summary><strong>月兔音乐与焰狮影院（Fira Player）是什么关系？</strong></summary>

**[焰狮影院（Fira Player）](https://github.com/aoxzh/fira-player)** 是月兔音乐的影音姊妹项目，专注于本地与 NAS 4K HDR / 杜比视界影音播放与个人海报墙。两者同样采用 Rust + Flutter 架构，共享同一套免服务端 Rust VFS、HLC 跨端同步架构、MPL-2.0 开源理念与零遥测隐私承诺。

</details>

---

## 姊妹项目、文档与开源协议

- **姊妹项目：** **[焰狮影院（Fira Player）](https://github.com/aoxzh/fira-player)** — 开源跨平台免服务端本地 / NAS 4K HDR 影音播放器与个人海报墙
- **参考文档：** [隐私政策](PRIVACY.md) · [架构文档](docs/ARCHITECTURE.md) · [更新日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [插件 SDK](plugin-sdk/README.md) · [软件源分发指南](packaging/README.md) · [第三方许可声明](THIRD_PARTY_NOTICES.md)
- 本项目采用 [Mozilla Public License 2.0 (MPL-2.0)](LICENSE) 开源协议。

---

<a id="contributors"></a>
<a id="贡献者"></a>

## 贡献者

月兔音乐是由每一位反馈问题、提出建议或贡献代码的社区伙伴共同打磨出来的。感谢以下贡献者：

[Andrew Gaydenko](https://github.com/gaydenko) · [hal-pixel](https://github.com/hal-pixel) · [daguodong2024](https://github.com/daguodong2024) · [rbphadke](https://github.com/rbphadke) · [mrlvj](https://github.com/mrlvj) · [kelebaba1024-lang](https://github.com/kelebaba1024-lang) · [choosejin](https://github.com/wjingshan) · [diaomin07](https://github.com/diaomin07) · [Sunray](https://github.com/sunraysun) · [leh-bee](https://github.com/leh-bee) · [DongQing](https://github.com/SysDQ)

**如何成为贡献者：**
- **提交 [Issue](https://github.com/aoxzh/lekis-music/issues/new/choose)** — 反馈 Bug 或提出功能建议，只要被采纳并落地为代码改动，就会加入上面的贡献者名单。
- **提交 Pull Request** — 贡献代码、修复、多语言翻译或文档（详见 [贡献指南](CONTRIBUTING.md)），合并后即会加入名单。

<sub>维护者与机器人不计入；如需修改展示名称或不希望被列出，欢迎<a href="https://github.com/aoxzh/lekis-music/issues/new">提交 Issue</a> 告知。</sub>
