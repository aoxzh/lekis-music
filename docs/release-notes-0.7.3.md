月兔音乐（Lekis Music）0.7.3 引入 **`liquid_glass_widgets`**（Apple iOS 27 校准光学预设），将底部/侧边导航栏与悬浮迷你播放器统一为同一套真实、克制、透亮的 **液态玻璃（Liquid Glass）** 材质语言，彻底消除视觉割裂感。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 重点更新

- **统一 Apple iOS 27 液态玻璃材质**：
  - 接入 `liquid_glass_widgets`（MIT 许可，启动预热着色器并跟随应用深浅色主题），以 `AdaptiveGlass` + `LiquidRoundedSuperellipse` 超椭圆几何取代旧版手写着色器与厚重白边；
  - 底部导航栏、侧边悬浮导航栏、悬浮迷你播放器与远程播放控制条共用完全一致的 `ios27Light` / `ios27Dark` 光学参数，画风彻底统一。
- **自然克制的 iOS 27 交互透镜指示器**：
  - 导航栏选中态升级为 `AnimatedGlassIndicator` 双层渲染：静止态保持柔和通透的半透明药丸，切换 Tab 时抬升为实时折射下方图标的晶莹玻璃透镜并平滑回落。
- **真实透底折射（移除厚重底栏遮罩）**：
  - 液态玻璃模式下大幅调轻底部背景渐变遮罩，让滚动中的专辑封面、列表与色彩直接穿过悬浮迷你播放器与导航栏底部形成清晰折射，与实心「扁平」样式呈现一眼可辨的材质差异。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.7.3-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.7.3-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.7.3-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.7.3-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.7.3-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.7.3-linux-x64.AppImage` | 单文件，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.7.3-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English

Lekis Music 0.7.3 adopts **`liquid_glass_widgets`** with Apple iOS 27 calibrated optics so the floating bottom/side tab bar and floating mini player share one cohesive, restrained, authentic **Liquid Glass** material. Please [open an issue](https://github.com/aoxzh/lekis-music/issues) for problems.

**Highlights**

- **Unified Apple iOS 27 Liquid Glass**:
  - Replaced the hand-rolled shader and heavy white borders with `liquid_glass_widgets` (`AdaptiveGlass` + `LiquidRoundedSuperellipse` using `ios27Light` / `ios27Dark` presets, shader pre-warming at startup, and Material `ThemeMode` sync).
  - Floating tab bar (bottom & side), floating mini player, and remote playback bar now render with the exact same optical glass material.
- **Refined iOS 27 tab lens indicator**:
  - Upgraded the liquid tab selection indicator to `AnimatedGlassIndicator`: a calm translucent resting pill that lifts into a live refractive crystal lens over the icons during tab transitions.
- **Vivid backdrop refraction**:
  - Lightened the bottom chrome scrim in liquid mode so scrolling artwork and colors pass cleanly behind both the mini player and tab bar, creating an unmistakable contrast against the opaque Flat style.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
