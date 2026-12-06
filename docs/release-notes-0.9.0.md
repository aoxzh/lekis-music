# Lekis Music 0.9.0 (2026-12-06)

月兔音乐（Lekis Music）0.9.0 带来全新 **多设备空间声场编组（Lekis Connect Spatial Audio）**——把局域网里多台运行 Lekis 的设备组合成真无线立体声、2.1 / 3.0 / 4.0 / 5.1 环绕或自由 2D 空间音箱阵，同时完善 **Android USB DAC 采样率锁定与状态说明** 及 **Linux 无 D-Bus 环境兼容性**。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 新增功能

- **多设备空间声场编组（无线多声道 / 模拟空间音频）**：
  - 在「在其他设备上播放」面板直接进入 **多设备空间声场**，勾选局域网内多台 Lekis 设备（支持 Windows / macOS / Linux / Android / iOS 跨平台混编，主机自身也可参演）；
  - 内置 **立体声 2.0、2.1 低音、3.0 声场、4.0 环绕、5.1 空间、全屋同步、自由摆位** 七种声场模式：原生多声道音源直接映射对应声道，普通 2.0 音乐经纯 Rust DSP 实时上混（中置人声提取、120 Hz 低通低音炮、去相关微延迟后环绕与 2D VBAP 连续方位渲染）；
  - 毫秒级时钟同步与抗漂移：主从周期最小 RTT 测距 + 无损 `s16le` PCM 实时分声道推流 + 从设备 PI 微速重采样抗晶振漂移，Wi-Fi 抖动卡顿后自动平滑追赶；
  - 交互式 2D 房间雷达画布：拖动设备节点实时调整声场方位，点击节点触发单设备定位提示音；提供全员同步校准节拍音、单设备音量增益与毫秒级延迟微调（自动记忆每台设备偏移）。

### 修复与改进

- **Android USB DAC 采样率锁定与状态细化**：当手机 HAL 未声明真比特完美混音器时，仍可将 USB DAC 锁定到曲目原生采样率或整数倍，并在设置页准确区分「比特完美直出」「混音器采样率锁定」「整数倍重采样锁定」。
- **Linux 无 D-Bus 会话总线兼容**：在缺少 D-Bus session bus 的极简桌面或沙箱环境下自动跳过 MPRIS 媒体会话注册，启动更稳定。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.9.0-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.9.0-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.9.0-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.9.0-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.9.0-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.9.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.9.0-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### New Features

- **Multi-Device Spatial Soundfield (Lekis Connect Spatial Audio)**:
  - Combine multiple Lekis devices on your LAN (Windows, macOS, Linux, Android, iOS — optionally including the host device itself) into **Stereo 2.0, 2.1 Subwoofer, 3.0 Stage, 4.0 Quad, 5.1 Virtual Surround, Full-House Sync, or Custom 2D Placement** directly from the Connect device picker.
  - Pure Rust spatial DSP router: native multi-channel passthrough plus real-time 2.0 stereo upmixing (correlation-gated Center vocal extraction, 120 Hz Butterworth LFE low-pass, decorrelated Haas-delayed rear surrounds, and continuous 2D VBAP panning).
  - Millisecond clock sync & drift control: periodic min-RTT clock offset estimation, lossless per-channel `s16le` PCM streaming over `GET /spatial/<token>`, and a PI micro-resampling drift controller (±0.4%, pitch-imperceptible) with smooth catch-up after Wi-Fi stalls.
  - Interactive 2D room soundfield stage: drag speaker nodes to reposition in real time, tap any node for a locate chime, trigger a synchronized calibration click across all speakers, and persist per-device millisecond delay offsets & gains.

### Fixes & Improvements

- **Android USB DAC Sample-Rate Locking & Status Clarity**: Locks USB DAC output to native track rate or an integer multiple even when the device HAL does not advertise `MIXER_BEHAVIOR_BIT_PERFECT`, and clearly distinguishes bit-perfect passthrough vs. rate-locked mixer vs. integer-multiple resampled states in Settings.
- **Linux Headless / No-D-Bus Compatibility**: Gracefully skips MPRIS registration when the D-Bus session bus is unavailable.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
