月兔音乐（Lekis Music）0.7.1 带来全新 **「随身听卡座（Walkman）」** 播放页样式（折叠屏三形态专属优化），同时在 Rust 播放引擎加入无锁实时立体声双 VU 电平输出与可选过程式机械按键音效。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 重点更新

- **随身听卡座（Walkman）播放页样式**：在「设置 → 外观 → 播放页样式」中可选（原有极简「磁带」样式完整保留），自动适配折叠屏与宽屏三形态：
  - **折叠外屏 / 竖屏（Cover）**：经典烤漆蓝立式便携随身听，磁带竖置旋转 90° + 右侧拉丝银立式琴键与音量推子；
  - **悬停半开（Tabletop / Flex）**：严格避开水平折痕，上半屏抬头展示双 L/R 独立 VU 表、3 位里程表与磁带视窗，下半屏放置机械琴键、进度与歌词/队列；
  - **展开态 / 书本折痕 / 平板桌面（Unfolded）**：完整横置立体声卡座主机 + 右侧拉丝银端盖（`CLICK` / `HAPTIC` 开关与音量推子），开启歌词时自动沿竖向折痕或宽屏分栏。
- **真实立体声双 VU 电平表**：Rust `lekis-playback` 实时输出回调无锁观测左右声道 RMS 电平，支持本地、NAS、Jellyfin / Plex / Subsonic、插件、播客与电台全部音源，并保持比特完美独占链路样本逐位不变。
- **可选过程式机械按键音效**：纯代码合成琴键锁止、回弹与停带弹仓机械声，可在设置页或卡座面板拨动开关自由开关（独占模式下自动静音）。
- **开源致谢**：随身听卡座物理卷轴模型、仪表设计理念与机械音合成参数致敬并改编自 [Foldman](https://github.com/deveshrai/Foldman)（Apache-2.0，Copyright 2026 Devesh Rai）。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.7.1-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.7.1-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.7.1-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.7.1-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.7.1-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.7.1-linux-x64.AppImage` | 单文件，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.7.1-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English

Lekis Music 0.7.1 introduces the new **Walkman Deck** Now Playing style—crafted for foldable devices across Cover, Tabletop (Flex), and Unfolded postures—backed by real-time lock-free stereo VU metering in Rust (`lekis-playback`) and optional synthesized mechanical key sounds. Please [open an issue](https://github.com/aoxzh/lekis-music/issues) for problems.

**Highlights**

- **Foldable-first Walkman Deck style** (Settings → Appearance → Now Playing Style; keeps the existing minimal Cassette style intact):
  - **Cover**: upright blue-enamel portable player with quarter-turned cassette window and vertical brushed-silver key strip.
  - **Tabletop (Flex half-open)**: cleanly split across horizontal hinges—dual L/R VU meters, 3-digit odometer counter, and tape window on the upper half; latching piano transport keys and lyrics/queue below.
  - **Unfolded / Desktop**: full horizontal stereo deck with `CLICK` / `HAPTIC` switches, volume fader, and vertical-hinge-aware lyrics layout.
- **True stereo VU metering in Rust**: lock-free, read-only L/R RMS metering in `lekis-playback` works across every audio source while preserving bit-perfect exclusive streams bit-for-bit.
- **Optional procedural mechanical key SFX**: synthesized latch/release/auto-stop sounds toggleable on the deck or in Settings (automatically skipped in exclusive bit-perfect mode).
- **Attribution**: Walkman deck physics, gauges, and mechanical sound synthesis parameters are adapted from [Foldman](https://github.com/deveshrai/Foldman) (Apache-2.0, Copyright 2026 Devesh Rai).

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
