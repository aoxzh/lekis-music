# Lekis Music 0.11.1 (2026-12-09)

月兔音乐（Lekis Music）0.11.1 重点彻底解决 **Android USB DAC 比特完美直出问题（#15）**：补齐缺失的 `MODIFY_AUDIO_SETTINGS` 权限以修复 Android 14+ `setPreferredMixerAttributes()` 静默被拒，并新增 **纯 Rust `usbfs` UAC1 / UAC2 底层直出驱动** 绕过缺失 `BIT_PERFECT` 或隐藏 44.1 / 48 kHz 的厂商 Audio HAL（如 OnePlus / ColorOS）；同时升级 **AI 歌词翻译** 离线推荐模型至 `Hy-MT3 1.8B` 并优化开关与设置入口。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 新增与改进

- **Android 纯 Rust `usbfs` USB DAC 比特完美直出驱动（UAC1 / UAC2，#15）**：
  - **混合路由策略**：Android 14+ 且 HAL 原生声明 `MIXER_BEHAVIOR_BIT_PERFECT` 时优先走官方 API（免弹窗）；否则（Android < 14 或 ColorOS 等厂商 ROM 缺少 `BIT_PERFECT` / 44.1 / 48 kHz）自动请求 `UsbManager` 授权并直通 Linux `usbdevfs` 等时 URB，直接按文件原始采样率与位深驱动 DAC 硬件时钟（无需 root 与 `libusb`）；等待授权或拒绝时平滑回退到已修复的系统锁频输出。
  - **协议与稳定性**：支持 UAC1/UAC2 描述符解析（严格过滤原生 DSD raw alt、支持 `Clock Source` / `Clock Selector` / `Clock Multiplier`、追踪播放通路 `Feature Unit`）、无爆音切频（`alt 0 → SET_CUR → CLOCK_VALID → alt N`）、精确有理数节拍 + 连续显式异步反馈跟踪（High-Speed Q16.16 / Full-Speed Q10.14，±2% 护栏与移位自校准）、ARM64 MTE 标签安全 URB 索引环与异常泄漏防 UAF、退出时通过 `USBDEVFS_CONNECT` 归还 `snd-usb-audio`。
  - **听力安全与诊断**：仅在明确静音（`mute == 1`）时解除静音，绝不改写 DAC 硬件音量；新增 `usb-permission` 状态提示，并对重复相同的 `USB audio probe` 诊断日志去重。
- **AI 歌词翻译优化**：
  - 离线推荐模型更新为 `Hy-MT3 1.8B (Q4_K_M · 2026-11)`（Apache-2.0，附 SHA-256 校验）。
  - 新增 `lyrics.translator.enabled` 总开关（默认关闭，关闭时隐藏歌词页翻译快捷按钮），入口移至「设置 → 高级 → 服务」并显示实时状态。
  - 支持检测本地 `llama-server` 可用性及一键立即启动加载模型。

### 修复

- **修复 Android 14+ `setPreferredMixerAttributes()` 静默被拒（#15）**：在 `AndroidManifest.xml` 中补齐 `android.permission.MODIFY_AUDIO_SETTINGS`（缺失时 AOSP `AudioService` 静默返回 `PERMISSION_DENIED` → `false`，不抛异常），并增强候选 `channelMask` / `AudioAttributes` 回退与权限诊断日志。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.11.1-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.11.1-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.11.1-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.11.1-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.11.1-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.11.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.11.1-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |
| `lekis-node`（Linux / macOS / Windows） | `lekis-node-0.11.1-*.{tar.gz,zip}` | 无头 NAS 服务端（OpenSubsonic + 同步中枢），另提供 `ghcr.io/aoxzh/lekis-node:0.11.1` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### New & Improved

- **Pure-Rust Android `usbfs` USB DAC Bit-Perfect Driver (UAC1 / UAC2, #15)**:
  - **Hybrid Routing**: Uses Android 14+'s official `MIXER_BEHAVIOR_BIT_PERFECT` when natively advertised by the HAL (no prompt). On Android < 14 or OEM ROMs whose Audio HAL omits `MIXER_BEHAVIOR_BIT_PERFECT` or `44.1 / 48 kHz` (such as OnePlus / ColorOS 17), requests Android `UsbManager` permission and streams lossless PCM directly over Linux `usbdevfs` isochronous URBs — zero root, zero `libusb`. Falls back smoothly to rate-locked `AudioMixerAttributes` while awaiting permission or if declined.
  - **Protocol & Reliability**: Full UAC1/UAC2 descriptor parsing (strictly filters raw DSD alternate settings, traverses `Clock Source` / `Clock Selector` / `Clock Multiplier`, targets the playback-path `Feature Unit`), pop-free UAC2 rate switching (`alt 0 → SET_CUR → CLOCK_VALID → alt N`), exact rational pacing + continuous explicit async feedback tracking (High-Speed Q16.16 / Full-Speed Q10.14 with ±2% bounds and shift auto-calibration), ARM64 MTE tag-safe URB index ring with leak-on-unreaped teardown safety, and automatic `snd-usb-audio` re-attachment (`USBDEVFS_CONNECT`) on release.
  - **Hearing Safety & Diagnostics**: Never overwrites the DAC's hardware volume register (only clears mute if `GET_CUR MUTE == 1`); adds a clear `usb-permission` status hint and deduplicates repeated identical `USB audio probe` diagnostic log lines.
- **AI Lyrics Translation Polish**:
  - Updated the curated offline GGUF recommendation to `Hy-MT3 1.8B (Q4_K_M · 2026-11)` (Apache-2.0, SHA-256 verified).
  - Added a master `lyrics.translator.enabled` toggle (off by default, hiding the quick translate button in the lyrics view when disabled) and moved the entry to **Settings → Advanced → Services** with a live backend status subtitle.
  - Added local `llama-server` availability detection and an explicit start button (`start_hymt_server`).

### Fixes

- **Fixed Android 14+ `setPreferredMixerAttributes()` Always Being Silently Rejected (#15)**: Added the missing `android.permission.MODIFY_AUDIO_SETTINGS` permission to `AndroidManifest.xml` (AOSP `AudioService` returns `PERMISSION_DENIED` → `false` without throwing when missing), plus explicit permission diagnostics and fallback across `mask=0` / plain `USAGE_MEDIA` attributes.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz; `lekis-node` binaries (`linux-x64`, `linux-arm64`, `macos-arm64`, `windows-x64`) & `ghcr.io/aoxzh/lekis-node`. Checksums are in `SHA256SUMS.txt`.
