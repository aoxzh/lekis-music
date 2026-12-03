月兔音乐（Lekis Music）0.7.2 重点升级 **液态玻璃（Liquid Glass）真实光学质感** 与 **月升紫随身听卡座双向切换体验**，让「液态玻璃」与「扁平」样式呈现一眼可辨的材质差异。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 重点更新

- **液态玻璃光学全面强化**：
  - **正确滤镜合成顺序**：改为先做轻度柔焦与高饱和提色，再由外层 Impeller `ImageFilter.shader` 执行清晰光学折射，不再被模糊抹平边缘折射细节。
  - **真实光学着色器**：新增 3.5% 玻璃凸面微放大、弯曲棱缘 RGB 棱镜色散（Chromatic Dispersion）以及左上主光 + 右下反光定向菲涅尔高光。
  - **更高透光率与液滴滑行胶囊**：表面遮罩降至 18%（暗色）/ 24%（亮色），搭配双层 45° 镜面高光边与柔和外投影；液态玻璃模式下的底部导航栏选中态升级为带弹性形变滑行的「晶莹液滴胶囊」，与「扁平」样式形成鲜明区隔。
  - **设置页直观预览**：显示样式预览条加入彩色背景底带，一键对比「透光液态玻璃」与「实心扁平」。
- **月升紫随身听卡座 + 一键双向切换**：
  - 卡座机身烤漆升级为与月兔图标呼应的**月升紫**主题色；
  - 常规播放页顶栏右上角新增一键进入卡座的按钮，卡座三形态（Cover / Tabletop / Unfolded）均支持一键返回进入前的封面 / 黑胶 / 磁带界面。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.7.2-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.7.2-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.7.2-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.7.2-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.7.2-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.7.2-linux-x64.AppImage` | 单文件，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.7.2-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English

Lekis Music 0.7.2 significantly upgrades the **Liquid Glass** optical rendering—clearly distinguishing it from the Flat style—and refines the **Walkman Deck** with the signature Moonrise purple enamel finish and one-tap two-way switching. Please [open an issue](https://github.com/aoxzh/lekis-music/issues) for problems.

**Highlights**

- **Upgraded Liquid Glass optics**:
  - Fixed `ImageFilter.compose` ordering so Impeller's optical `ImageFilter.shader` runs sharply *outside* the light saturation + blur pass.
  - Added subtle 3.5% convex magnification, RGB chromatic dispersion along the curved bevel, and directional Fresnel specular highlights in `liquid_glass_lens.frag`.
  - Lowered surface tint opacity (18% dark / 24% light), enhanced dual-layer 45° specular rim lighting and floating depth shadow, and upgraded the liquid tab bar selection indicator into a gliding, stretch-morphing crystal droplet pill.
- **Moonrise purple Walkman Deck & two-way toggle**:
  - Rethemed the Walkman enamel body to match Lekis Music's signature Moonrise purple icon palette.
  - Added a one-tap Walkman entry button to the standard Now Playing top bar and a matching return button across all three foldable Walkman postures that restores your previous Cover / Vinyl / Cassette style.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
