# Lekis Music 0.8.12 (2026-12-04)

月兔音乐（Lekis Music）0.8.12 带来 **播放详情页与播控 UI 细节打磨**、**Linux AppImage 完整自包含与 glibc 2.35 兼容性修复**，以及 **Android USB DAC 多端点优先选择**。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### UI 与交互打磨

- **正在播放详情页单行精简排布**：将「倍速 / A-B 复读 / 章节」入口移至喜欢按钮旁的「⋯ 更多操作」菜单（非 1.0× 时菜单项直接显示当前倍速），底部功能栏精简为 6 个核心按钮并保持单行等距，不再挤到第二排。
- **随机与循环按钮状态修正**：区分「智能随机 / 纯随机」图标与提示，修复「列表循环 / 单曲循环」选中态图标错位的问题。
- **倍速与播放工具面板优化**：新增一键「重置 1.0×」、修复章节加载时闪现空态、高亮当前播放章节、超 1 小时时间戳格式化为 `H:MM:SS`，并防止 A-B 区间反向设置。
- **细节补齐**：修正歌单页顶部按钮换行的纵向间距，家庭 Wi-Fi SSID 弹窗自动聚焦输入框。

### 跨平台与打包修复

- **Linux AppImage 自包含与规范修复**：使用 `linuxdeploy` 打包 `libwebkit2gtk-4.1`、`libsoup-3.0`、`libayatana-appindicator3`、GTK3、GSettings schemas 与 `gdk-pixbuf` loaders；切换至 Ubuntu 22.04（glibc 2.35）基线构建；补齐 `dev.lekis.lekis.appdata.xml` 并规范命名为 `lekis-0.8.12-x86_64.AppImage`。
- **Android USB DAC 多端点优先选择（#15 后续）**：多 USB 端点共存时优先选择声明支持 `MIXER_BEHAVIOR_BIT_PERFECT` 的端点，并在诊断日志中补充输出设备原生采样率与编码能力。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.8.12-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.8.12-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.8.12-windows-x64.zip` | 免安装：解压后运行 `lekis.exe`（支持 Scoop） |
| macOS（Apple Silicon） | `lekis-0.8.12-macos-arm64.dmg` | 打开后拖入 Applications（支持 Homebrew Tap） |
| macOS（Apple Silicon） | `lekis-0.8.12-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.8.12-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.8.12-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### UI & Playback Polish

- **Cleaner Single-Row Now Playing Bar**: Moved **Speed, A-B Loop & Chapters** into the `⋯` More menu next to the favorite heart (displaying the active speed when non-1.0×), keeping the bottom action bar to 6 evenly spaced buttons on a single row without wrapping.
- **Fixed Shuffle & Repeat Button States**: Distinct icon/tooltip for Smart Shuffle vs. Random Shuffle, and fixed swapped selected icons between Repeat All and Repeat One.
- **Refined Playback Tools Sheet**: Added one-tap Reset 1.0×, proper loading state and active chapter highlighting for podcast chapters, `H:MM:SS` formatting for long episodes, and A-B loop range guards.
- **Small Layout Fixes**: Added vertical `runSpacing` on the Playlists header button wrap and auto-focus on the Home Wi-Fi SSID dialog input.

### Packaging & Platform Fixes

- **Self-Contained Linux AppImage (glibc 2.35)**: Bundled `libwebkit2gtk-4.1`, `libsoup-3.0`, `libayatana-appindicator3`, GTK3, GSettings schemas, and `gdk-pixbuf` loaders via `linuxdeploy` on Ubuntu 22.04, added `dev.lekis.lekis.appdata.xml`, and renamed the asset to `lekis-0.8.12-x86_64.AppImage` (with native Wayland scaling preserved).
- **Android USB DAC Multi-Endpoint Selection (#15 follow-up)**: Prefers USB output endpoints advertising `MIXER_BEHAVIOR_BIT_PERFECT` when multiple endpoints exist, and logs raw hardware sample rates/encodings in Diagnostic Logs.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
