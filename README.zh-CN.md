<div align="center">

<img src="app/assets/brand/mark.png" alt="月兔音乐 Logo" width="108" height="108" />

# 月兔音乐 · Lekis Music

**开源跨平台本地 / NAS 无损音乐播放器 · 无需部署服务端，开箱即听**

[![最新版本](https://img.shields.io/github/v/release/aoxzh/lekis-music?color=6E5BF0&label=Release)](https://github.com/aoxzh/lekis-music/releases/latest)
[![开源协议: MPL-2.0](https://img.shields.io/badge/License-MPL--2.0-3B82F6.svg)](LICENSE)
[![核心: Rust](https://img.shields.io/badge/Core-Rust-F97316.svg)](core/)
[![界面: Flutter](https://img.shields.io/badge/UI-Flutter-02569B.svg)](app/)
[![支持平台](https://img.shields.io/badge/Platforms-Android%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux-10B981.svg)](#安装与下载)

**[English](README.md)** · **简体中文** · **[🌐 官网](https://lekis.aoxzh.org)** · **[Releases 下载](https://github.com/aoxzh/lekis-music/releases)** · **[更新日志](CHANGELOG.md)** · **[插件 SDK](plugin-sdk/)**

</div>

<p align="center">
  <img src="docs/screenshots/hero-showcase.png" alt="月兔音乐桌面端与移动端总览" width="100%" />
</p>

> **月兔音乐（Lekis Music）** 是一款隐私优先、开源免费（MPL-2.0）的高解析音乐播放器，由 **Rust 音频与曲库核心** + **Flutter 跨平台界面** 驱动。**无需在 NAS 上部署任何服务端**，直接局域网自动发现并播放本机和 **SMB / WebDAV / NFS / SFTP** 无损曲库；同时也原生接入 **Navidrome / OpenSubsonic、Jellyfin、Emby、Plex** 并支持双向写回与歌单同步。专为 **10 万首级大曲库**（~0.3 秒冷启动）、**样本级无缝播放** 与 **比特完美输出** 打造。

---

## 核心特色

<table>
<tr>
<td width="50%" valign="top">

### 免服务端直连 NAS
直接扫描并无损串流 **本地目录、SMB、WebDAV、NFSv3、SFTP**；支持局域网自动发现（mDNS / WS-Discovery / SSDP）、本地文件夹实时监听，以及基于 **家庭 Wi-Fi SSID** 的内外网自动切换。

</td>
<td width="50%" valign="top">

### 媒体服务器原生双向同步
完整支持 **OpenSubsonic（Navidrome 等）、Jellyfin、Emby、Plex**；红心收藏与歌单编辑自动异步写回服务器，支持一键同步/推送歌单，并与本地曲库自动合并去重、一键清理低音质副本。

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 发烧级 Rust 播放引擎
原生解码 **FLAC、ALAC、WAV、AIFF、Opus、Ogg、MP3、AAC、APE、TTA、DSD（DSF/DFF）与 CUE**；样本级无缝播放、**Windows WASAPI 独占** 与 **Android 14+ USB DAC 比特完美直出**、ReplayGain、10 段均衡器与耳机预设。

</td>
<td width="50%" valign="top">

### 免 Key 封面歌词与原生桌面歌词
内置多源级联补全封面与**逐字卡拉 OK 双语歌词**（AMLL / LRCLIB / 网易云 / QQ 音乐 / 酷狗 / VocaDB 等），支持中日韩分语种字体回退、自动写回曲目目录与 **Windows Direct2D 原生悬浮桌面歌词**。

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 播客、黑胶、随身听与局域网接力
纯 Rust **WSOLA 变速不变调**（0.5×–3.0×）、智能跳过静音、Podlove/JSON 章节、A-B 复读、离线单集；内置**黑胶唱盘**与**月升紫双 VU 表随身听卡座**，支持 **Lekis Connect** 局域网遥控与队列串流。

</td>
<td width="50%" valign="top">

### 纯粹本地、零遥测与插件生态
采用 **MPL-2.0** 开源协议，**无账号、无广告、无统计追踪、无 Google 服务依赖**。所有数据留在本机，凭据由系统钥匙串加密保存，并支持基于显式权限的本地 JS 社区插件扩展。

</td>
</tr>
</table>

---

## 界面一览

### 宽屏双栏逐字歌词与 Windows 原生桌面悬浮歌词
<p align="center">
  <img src="docs/screenshots/desktop-now-playing-lyrics.png" alt="双栏逐字歌词与桌面歌词" width="100%" />
</p>

### 黑胶唱盘与月升紫随身听卡座（实时立体声双 VU 表）
<p align="center">
  <img src="docs/screenshots/desktop-now-playing-vinyl.png" alt="黑胶唱盘与随身听卡座" width="100%" />
</p>

### 移动端：多音源统一曲库、USB DAC 比特完美、10 段均衡器、播客与局域网接力
<p align="center">
  <img src="docs/screenshots/mobile-showcase.png" alt="移动端核心功能一览" width="100%" />
</p>

<details>
<summary><strong>▶ 观看 60 秒 16:9 宣传片</strong></summary>
<p align="center">
  <a href="https://lekis.aoxzh.org/assets/video/lekis-60s-16x9.mp4">
    <img src="website/assets/video/lekis-60s-16x9-poster.webp" alt="月兔音乐 60 秒宣传片" width="100%" />
  </a>
</p>
</details>

---

<a id="安装与下载"></a>

## 安装与下载

所有正式产物均由 GitHub Actions 自动构建并附带 `SHA256SUMS.txt` 校验和。

| 平台 | 当前阶段 | 下载与包管理器 |
|---|---|---|
| **Windows**（10/11 x64） | Alpha 预览版 | [安装器 EXE / 便携 ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **Scoop**（`aoxzh/scoop-bucket`） |
| **macOS**（Apple Silicon） | 实验性预览版 | [DMG / ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **Homebrew Tap**（`aoxzh/tap/lekis`） |
| **Linux**（x86_64） | 实验性预览版 | [自包含 `x86_64.AppImage`](https://github.com/aoxzh/lekis-music/releases/latest)（glibc 2.35+）· `.tar.gz` · [AUR / Flathub 清单](packaging/README.md) |
| **Android**（8.0+ arm64） | Alpha 预览版 | [正式签名 APK](https://github.com/aoxzh/lekis-music/releases/latest)（无需 Google Play 服务） |

```bash
# macOS（Apple Silicon）通过 Homebrew 安装
brew install --cask aoxzh/tap/lekis

# Windows（x64）通过 Scoop 安装
scoop bucket add aoxzh https://github.com/aoxzh/scoop-bucket
scoop install aoxzh/lekis
```

> 更多软件源清单（AUR `lekis-bin`、Flathub、WinGet、AppImageHub）见 [`packaging/README.md`](packaging/README.md)。

---

## 技术规格与格式支持

| 类别 | 支持详情 |
|---|---|
| **音频格式** | FLAC、ALAC、WAV、AIFF、Opus、Ogg Vorbis、MP3、AAC / M4A、APE、TTA、DSD（DSF / DFF）、CUE 分轨 |
| **本地与 NAS** | 本地文件夹（实时监听变更）、SMB、WebDAV、NFSv3、SFTP（密码与 OpenSSH 私钥） |
| **媒体服务器** | OpenSubsonic（Navidrome / Gonic / Airsonic）、Jellyfin、Emby、Plex（收藏与歌单双向写回） |
| **音频输出与 DSP** | 样本级无缝播放、智能静音交叉淡入淡出、Windows WASAPI 独占、Android 14+ USB DAC 直出、ReplayGain、10 段均衡器、WSOLA 0.5×–3.0× 倍速与跳过静音、A-B 复读、Chromecast / DLNA |
| **曲库与管理** | 10 万首 ~0.3 秒冷启动、SQLite FTS + 拼音/简繁搜索、智能歌单、M3U/XSPF 导入导出、1–5 星评分、标签编辑、统一曲库低音质去重、Last.fm / ListenBrainz / Libre.fm 上报 |
| **隐私安全** | 100% 本地 SQLite 与系统钥匙串加密；零账号、零遥测、零广告 |

---

## 技术架构与源码构建

| 层级 | 技术栈 | 目录 |
|---|---|---|
| **音频与业务核心** | Rust 2021、tokio、SQLite、Symphonia、cpal / WASAPI / AAudio | [`core/`](core/) |
| **FFI 桥接层** | `flutter_rust_bridge` v2 | [`core/crates/lekis-bridge`](core/crates/lekis-bridge) |
| **跨平台界面** | Flutter + Riverpod | [`app/`](app/) |
| **桌面悬浮歌词** | Win32 Direct2D / DirectWrite 与 macOS 原生 | [`core/crates/lekis-desktop-lyrics`](core/crates/lekis-desktop-lyrics) |
| **插件 SDK** | JSON Schema、TypeScript、WIT | [`plugin-sdk/`](plugin-sdk/) |

<details>
<summary><strong>目录结构与常用构建命令</strong></summary>

```text
core/                 Rust 工作区（lekis-types / vfs / library / scanner / providers /
                      enrich / playback / desktop-lyrics / plugin-host / core / bridge / node）
app/                  Flutter 客户端（Android / Windows / macOS / Linux，Cargokit 自动编 Rust）
packaging/            Homebrew、Scoop、WinGet、AUR 与 Flathub 分发清单
plugin-sdk/           社区 JS 插件协议、Schema 与示例
design/               跨平台设计 Token
docs/                 架构文档、界面截图与更新说明
```

**开发环境**：Rust stable（[`core/rust-toolchain.toml`](core/rust-toolchain.toml)）、Flutter stable（Dart `^3.14.0`）、JDK 17 + NDK `28.2.13676358`（Android）、Visual Studio C++ MSVC（Windows）。

```bash
# Rust 核心：格式化、静态检查、测试
cd core && cargo fmt --all && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace

# Flutter 客户端：静态分析与测试
cd app && flutter pub get && flutter analyze && flutter test

# 正式构建
cd app && flutter build apk --release --target-platform android-arm64
cd app && flutter build windows --release
cd app && flutter build linux --release
```

</details>

---

## 常见问题

<details>
<summary><strong>使用月兔音乐必须部署 Navidrome / Jellyfin / Plex 服务端吗？</strong></summary>

**不需要。** 你可以直接通过 **SMB / WebDAV / NFS / SFTP** 播放 NAS 共享目录或本机文件夹，零服务端配置。如果你已经部署了 Navidrome、Jellyfin、Emby 或 Plex，也可以原生接入并与本地曲库统一管理。

</details>

<details>
<summary><strong>支持无损、无缝播放和比特完美输出吗？</strong></summary>

**支持。** Rust 引擎原生解码各类无损与 DSD/CUE 格式，支持样本级无缝过渡（自动去除 MP3/AAC 编码器延迟与填充）；Windows 支持 **WASAPI 独占模式**，Android 14+ 在系统 Audio HAL 支持 `MIXER_BEHAVIOR_BIT_PERFECT` 时支持 **USB DAC 比特完美直出**。

</details>

<details>
<summary><strong>我的曲库与密码数据存在哪里？</strong></summary>

100% 保存在本机（Windows：`%APPDATA%\dev.lekis\lekis\`；Android：`dev.lekis.music` 私有目录）。所有服务器凭据均使用系统钥匙串加密，不经过任何第三方云服务器。

</details>

<details>
<summary><strong>为什么 vivo / iQOO OriginOS 的通知栏媒体控件较简单、不支持原子岛？</strong></summary>

月兔音乐完整实现了 Android 标准的 `MediaSession` + `MediaStyle` 协议，在原生 Android、Pixel、三星 One UI、小米澎湃 OS 与 OPPO ColorOS 上均自动渲染现代媒体卡片。但 vivo / iQOO OriginOS 将原子随身听与原子岛限制在封闭的系统白名单内，对第三方开源播放器会强制降级为传统样式，属于系统策略限制，我们不采用伪装商业包名的绕过方案。

</details>

---

## 文档与开源协议

- [架构文档](docs/ARCHITECTURE.md) · [更新日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [插件 SDK](plugin-sdk/README.md) · [软件源分发指南](packaging/README.md)
- 本项目采用 [Mozilla Public License 2.0 (MPL-2.0)](LICENSE) 开源协议。
