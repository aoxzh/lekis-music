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

> **月兔音乐（Lekis Music）** 是一款隐私优先、开源免费（MPL-2.0）的高解析音乐播放器，由 **Rust 音频与曲库核心** + **Flutter 跨平台界面** 驱动。**无需在 NAS 上部署任何服务端**，直接局域网自动发现并播放本机和 **SMB / WebDAV / NFS / SFTP** 无损曲库；同时也原生接入 **Navidrome / OpenSubsonic、Jellyfin、Emby、Plex** 并支持双向写回与歌单同步。专为 **10 万首级大曲库**（~0.3 秒冷启动）、**样本级无缝播放** 与 **比特完美输出** 打造。

---

## 核心特色

<table>
<tr>
<td width="50%" valign="top">

### 免服务端直连 NAS 与跨设备共享侧车
直接扫描并无损串流 **本地目录、SMB、WebDAV、NFSv3、SFTP**；支持局域网自动发现（mDNS / WS-Discovery / SSDP）、本地文件夹实时监听、**家庭 Wi-Fi SSID** 内外网自动切换，以及类 Jellyfin 的 **`.lekis/index` 共享扫描索引与 `.lekis-meta.json` 侧车**，多设备共享标签/封面/歌词，免重复读音频。

</td>
<td width="50%" valign="top">

### 媒体服务器双向同步与可选 `lekis-node`
完整支持 **OpenSubsonic（Navidrome 等）、Jellyfin、Emby、Plex**；红心收藏与歌单编辑自动双向写回，并与本地曲库自动合并去重。如需无头 NAS 中枢，亦可选配 **`lekis-node`**（`ghcr.io/aoxzh/lekis-node`，`amd64`/`arm64`）提供 OpenSubsonic 串流与多设备同步。

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 发烧级 Rust 引擎与 USB DAC 比特完美直出
原生解码 **FLAC、ALAC、WAV、AIFF、Opus、Ogg、MP3、AAC、APE、TTA、DSD（DSF/DFF）与 CUE**；样本级无缝播放、**Windows WASAPI 独占**、**Android USB DAC 比特完美直出**（Android 14+ HAL 与免 root / 免 `libusb` 纯 Rust `usbfs` UAC1/UAC2 驱动）、ReplayGain、10 段均衡器与耳机预设。

</td>
<td width="50%" valign="top">

### 免 Key 封面歌词、AI 翻译与原生桌面歌词
内置多源级联补全封面与**逐字卡拉 OK 双语歌词**（AMLL / LRCLIB / 网易云 / QQ 音乐 / 酷狗 / VocaDB 等），支持 **Windows Direct2D / macOS 原生悬浮歌词**，并在高级设置中可选开启 **AI 歌词翻译**（桌面端一键离线 `Hy-MT3 1.8B` 自动装 `llama-server`、Ollama 或 OpenAI 兼容接口 + SQLite 永久缓存）。

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 播客、黑胶、随身听与局域网接力
纯 Rust **WSOLA 变速不变调**（0.5×–3.0×）、智能跳过静音、Podlove/JSON 章节、A-B 复读、离线单集；内置**黑胶唱盘**与**月升紫双 VU 表随身听卡座**，支持 **Lekis Connect** 局域网遥控与队列串流。

</td>
<td width="50%" valign="top">

### 纯粹本地、零遥测与 JS / WASM 沙箱插件
采用 **MPL-2.0** 开源协议，**无账号、无广告、无统计追踪、无 Google 服务依赖**。数据留在本机，凭据经系统钥匙串 / AES-256-GCM 加密保存；支持显式权限约束与 Ed25519 验签的 **JS + 沙箱 `wasmi` WebAssembly 插件**。

</td>
</tr>
</table>

---

## 宣传片

<p align="center">
  <a href="https://lekis.aoxzh.org/assets/video/lekis-60s-16x9.mp4">
    <img src="website/assets/video/lekis-60s-16x9-poster.webp" alt="月兔音乐 60 秒宣传片" width="100%" />
  </a>
</p>

---

<a id="安装与下载"></a>

## 安装与下载

所有正式产物均由 GitHub Actions 自动构建并附带 `SHA256SUMS.txt` 校验和。

| 平台 | 当前阶段 | 下载与包管理器 |
|---|---|---|
| **Windows**（10/11 x64） | Alpha 预览版 | [安装器 EXE / 便携 ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **WinGet**（`aoxzh.LekisMusic`） |
| **macOS**（Apple Silicon） | 实验性预览版 | [DMG / ZIP](https://github.com/aoxzh/lekis-music/releases/latest) |
| **Linux**（x86_64） | 实验性预览版 | [自包含 `x86_64.AppImage`](https://github.com/aoxzh/lekis-music/releases/latest)（glibc 2.35+）· `.tar.gz` |
| **Android**（8.0+ arm64） | Alpha 预览版 | [正式签名 APK](https://github.com/aoxzh/lekis-music/releases/latest)（无需 Google Play 服务） |
| **`lekis-node`**（无头 NAS 节点） | 可选服务端 | [Linux / macOS / Windows 二进制](https://github.com/aoxzh/lekis-music/releases/latest) · `ghcr.io/aoxzh/lekis-node:latest`（`amd64` / `arm64`） |

```powershell
winget install aoxzh.LekisMusic
```

> WinGet 正在审核：[microsoft/winget-pkgs#496948](https://github.com/microsoft/winget-pkgs/pull/496948)。合并之后上面的命令才能用。macOS 和 Linux 先用上面的 GitHub Release 安装包。不提供自建 Homebrew Tap 或 Scoop bucket。

---

## 技术规格与格式支持

| 类别 | 支持详情 |
|---|---|
| **音频格式** | FLAC、ALAC、WAV、AIFF、Opus、Ogg Vorbis、MP3、AAC / M4A、APE、TTA、DSD（DSF / DFF）、CUE 分轨 |
| **本地与 NAS** | 本地文件夹（实时监听变更）、SMB、WebDAV、NFSv3、SFTP（密码与 OpenSSH 私钥） |
| **媒体服务器** | OpenSubsonic（Navidrome / Gonic / Airsonic）、Jellyfin、Emby、Plex（收藏与歌单双向写回） |
| **音频输出与 DSP** | 样本级无缝播放、智能静音交叉淡入淡出、Windows WASAPI 独占、Android USB DAC 比特完美直出（Android 14+ HAL + 纯 Rust `usbfs` UAC1/UAC2）、ReplayGain、10 段均衡器、WSOLA 0.5×–3.0× 倍速与跳过静音、A-B 复读、Chromecast / DLNA、局域网空间声场（Beta） |
| **歌词与 AI 翻译** | 多源逐字/双语歌词、中日韩注音、Windows Direct2D 与 macOS 原生悬浮歌词、可选 AI 歌词翻译（本地离线 `Hy-MT3 1.8B` / Ollama / OpenAI 兼容）+ SQLite 永久离线缓存 |
| **曲库与管理** | 10 万首 ~0.3 秒冷启动、`.lekis/index` 共享索引与 `.lekis-meta.json` 侧车、SQLite FTS + 拼音/简繁搜索、智能歌单、M3U/XSPF 导入导出、1–5 星评分、标签编辑、统一曲库低音质去重、Last.fm / ListenBrainz / Libre.fm 上报 |
| **插件与隐私安全** | 本地 JS + 沙箱 `wasmi` WASM 插件（Ed25519 验签与 SemVer 更新）；100% 本地 SQLite 与系统钥匙串加密；零账号、零遥测、零广告 |

---

## 技术架构与源码构建

| 层级 | 技术栈 | 目录 |
|---|---|---|
| **音频与业务核心** | Rust 2021、tokio、SQLite、Symphonia、cpal / WASAPI / AAudio / `usbfs` | [`core/`](core/) |
| **FFI 桥接层** | `flutter_rust_bridge` v2 | [`core/crates/lekis-bridge`](core/crates/lekis-bridge) |
| **跨平台界面** | Flutter + Riverpod（标准 ARB 本地化） | [`app/`](app/) |
| **桌面悬浮歌词** | Win32 Direct2D / DirectWrite 与 macOS 原生 | [`core/crates/lekis-desktop-lyrics`](core/crates/lekis-desktop-lyrics) |
| **插件运行时与 SDK** | QuickJS + `wasmi` WASM、JSON Schema、TypeScript、WIT | [`plugin-sdk/`](plugin-sdk/) |
| **无头 NAS 节点** | Axum OpenSubsonic + 同步中枢（`lekis-node`） | [`core/bins/lekis-node`](core/bins/lekis-node) |

<details>
<summary><strong>目录结构与常用构建命令</strong></summary>

```text
core/                 Rust 工作区（lekis-types / vfs / library / scanner / providers /
                      enrich / playback / desktop-lyrics / plugin-host / core / bridge / node）
app/                  Flutter 客户端（Android / Windows / macOS / Linux，Cargokit 自动编 Rust）
packaging/            WinGet 官方源分发清单
plugin-sdk/           社区 JS / WASM 插件协议、Schema 与示例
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

**支持。** Rust 引擎原生解码各类无损与 DSD/CUE 格式，支持样本级无缝过渡（自动去除 MP3/AAC 编码器延迟与填充）；Windows 支持 **WASAPI 独占模式**，Android 同时支持 Android 14+ `MIXER_BEHAVIOR_BIT_PERFECT` 与内置的**纯 Rust `usbfs` UAC1/UAC2 USB DAC 比特完美直出驱动**（无需 root 与 `libusb`，可绕过受限的厂商 Audio HAL）。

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
