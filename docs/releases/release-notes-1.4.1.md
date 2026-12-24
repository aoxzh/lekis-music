# Lekis Music v1.4.1 (2026-12-24)

**月兔音乐（Lekis Music）v1.4.1 发布！** 本版本彻底修复**移动网络下 Jellyfin / Emby 无法播放**（#20），新增**移动网络播放音质**选项（支持原画直连或自选转码码率），并精修**便携 CD 机**亚克力上盖 3D 透视与交互体验、精简移除黑胶样式。

---

## 中文更新说明

### 关键修复

- **修复移动网络下 Jellyfin / Emby 无法播放（#20）**：
  - 将移动网络触发 `/Audio/{id}/universal` 转码时的目标容器由 `symphonia` 不支持的 MPEG-TS（`ts`）改为渐进式 `mp3`，并从声明支持的容器列表中移除未内置解码器的 `opus`，解决 FLAC 等高码率曲目在移动数据下报 `probe failed: no suitable format reader found` 的问题。
  - 优化 `HttpRangeSource`：服务端忽略 `Range` 返回 `200 OK` 时直接复用同一条响应流读取，避免对转码端点重复发起 `GET` 拉起多次 FFmpeg；同时将 HTTP `Content-Type` 透传给 `symphonia` 辅助格式探测，并在反代/门户返回 HTML 等非音频页面时给出明确诊断信息。
  - 移动网络下停止后台重复写入流媒体自动缓存，避免双倍流量消耗与有损转码文件覆盖无损缓存；同步修正服务端转码离线下载的文件扩展名。
- **便携 CD 机 UI 精修与掀盖 Bug 修复**：
  - 亚克力上盖重写为高度归一化 3D 透视的单一连贯盖体：修复掀开时上盖巨大畸变、与合盖质感割裂以及点击掀开盖缘无响应的命中测试问题，并使左圆角与右分模缝严丝合缝。
  - 桌面底栏新增轻蚀刻细线进度条（支持点按与拖动定位），7 段 LCD 切换剩余时间时显示负号提示，未装载曲目时露出光学拾音托盘与激光头。
- **修复设置分类搜索关键词大小写敏感的问题**。

### 新增与调整

- **新增「移动网络播放音质」设置**：在「设置 › 播放」可为 Jellyfin / Emby / OpenSubsonic / Plex 自由切换移动网络下的播放档位：**原画直连（不转码）**、**320 kbps（推荐）**、**192 kbps** 或 **128 kbps**。
- **精简正在播放页样式**：移除黑胶唱片 UI，专注打磨「封面 / 磁带 / 随身听卡座 / 便携 CD 机」四种样式（旧配置自动回退为封面）。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.4.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.4.1-windows-x64-setup.exe` | 每用户安装器，支持原子应用内更新、单实例唤醒与任务栏播控 |
| Windows x64 | `lekis-1.4.1-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.4.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.4.1-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.4.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.4.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.4.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.4.1-*` / `ghcr.io/aoxzh/lekis-node:1.4.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.4.1** fixes **Jellyfin / Emby playback failures on mobile data (#20)**, adds a **Cellular Streaming Quality** setting (Direct Play Original / 320 / 192 / 128 kbps), refines the **Portable CD Player** acrylic lid physics and desk scrubber, and streamlines Now Playing styles by removing the Vinyl turntable UI.

### Fixes

- **Fixed Jellyfin / Emby Playback on Mobile Data (#20)**:
  - Switched `/Audio/{id}/universal` transcoding target from `ts` (MPEG-TS, unsupported by `symphonia`) to progressive `mp3`, and removed unsupported `opus` declarations from the direct-play `Container` list — fixing `probe failed: no suitable format reader found` on FLAC / high-bitrate tracks over cellular networks.
  - `HttpRangeSource` now reuses `200 OK` streaming responses directly (avoiding duplicate FFmpeg transcode launches), passes HTTP `Content-Type` hints to `symphonia`, and surfaces clear diagnostics if a reverse proxy or captive portal returns HTML/JSON.
  - Disabled background stream-cache writes while on mobile/away networks so cellular playback neither doubles data usage nor overwrites lossless Wi-Fi cache entries with transcoded audio.
- **Refined Portable CD Player Lid & Controls**:
  - Replaced the fixed-pixel perspective matrix and detached open-lid trapezoid with a single unified height-normalized 3D acrylic lid (`~95.5°` rest angle) that matches the left chassis corners, keeps proportions consistent across phone and desktop sizes, and includes proper hit-test headroom so tapping the open lid edge smoothly closes it.
  - Added an etched hairline progress scrubber on the wood desk, a minus sign on the 7-segment LCD in remaining-time mode, and an empty optical tray with laser pickup when no track is loaded.
- **Fixed case-sensitive category keyword matching in Settings search**.

### Changes

- **Cellular Streaming Quality Setting**: Configure **Original (Direct Play)**, **320 kbps (Recommended)**, **192 kbps**, or **128 kbps** for Jellyfin / Emby / OpenSubsonic / Plex on mobile data under *Settings › Playback*.
- **Streamlined Now Playing Styles**: Removed the Vinyl turntable UI in favor of Cover, Cassette, Walkman Deck, and Portable CD Player (existing `'vinyl'` preferences fall back cleanly to Cover).
