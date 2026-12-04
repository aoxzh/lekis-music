# Lekis Music 0.8.1 (2026-12-04)

月兔音乐（Lekis Music）0.8.1 重点修复 **Linux AppImage 缺少共享库无法启动与 glibc 兼容性问题**（通过 AppImageHub 规范与自包含校验），并改进 **Android USB DAC 多端点识别与诊断信息**。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 重要修复与改进

- **Linux AppImage 完整自包含打包与兼容性修复**：
  - 使用 `linuxdeploy` 按官方 AppImage excludelist 打包 `libwebkit2gtk-4.1`、`libsoup-3.0`、`libayatana-appindicator3`、GTK3、GSettings schemas 与 `gdk-pixbuf` loaders，彻底解决在未预装 WebKitGTK / AppIndicator 的系统或 AppImageHub 沙箱中报 `libwebkit2gtk-4.1.so.0: cannot open shared object file` 启动失败的问题；
  - 改用 Ubuntu 22.04（glibc 2.35）基线构建 Linux 产物，兼顾 Ubuntu 22.04+ / Debian 12+ / Fedora / Arch 等主流发行版，同时保留原生 Wayland 混合 DPI 缩放修复；
  - 新增标准 AppStream 元数据（`dev.lekis.lekis.appdata.xml`），AppImage 文件名调整为符合 AppImageHub 规范的 `lekis-0.8.1-x86_64.AppImage`。
- **Android USB DAC 多端点选择与诊断增强（#15 后续）**：
  - 多 USB 音频端点共存时优先选择声明支持 `MIXER_BEHAVIOR_BIT_PERFECT` 的端点；
  - 诊断日志补充输出设备原生采样率与编码列表，便于定位不同厂商 Audio HAL 的支持情况。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.8.1-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.8.1-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.8.1-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.8.1-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.8.1-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.8.1-x86_64.AppImage` | 单文件自包含，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.8.1-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### Fixes & Improvements

- **Self-Contained Linux AppImage & Broad Distro Compatibility**:
  - Bundled all non-base shared libraries (`libwebkit2gtk-4.1`, `libsoup-3.0`, `libayatana-appindicator3`, GTK3, GSettings schemas, and relocatable `gdk-pixbuf` loaders) via `linuxdeploy` following the official AppImage excludelist, fixing startup failures (`libwebkit2gtk-4.1.so.0: cannot open shared object file`) on minimal Linux systems and AppImageHub sandboxes.
  - Switched the Linux release build baseline to Ubuntu 22.04 (**glibc 2.35**) for wider compatibility across Ubuntu 22.04+, Debian 12+, Fedora, and Arch while preserving native Wayland scaling (#14).
  - Added AppStream metadata (`dev.lekis.lekis.appdata.xml`) and renamed the AppImage asset to `lekis-0.8.1-x86_64.AppImage` to follow AppImage naming guidelines.
- **Android USB DAC Multi-Endpoint Selection & Diagnostics (#15 follow-up)**:
  - When multiple USB audio output endpoints are present, Lekis now prefers the endpoint that advertises `MIXER_BEHAVIOR_BIT_PERFECT` instead of blindly selecting the first device.
  - Added raw device sample rates and encodings to the `USB audio probe` diagnostic log entry to aid OEM HAL troubleshooting.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
