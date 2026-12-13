# Lekis Music v1.2.1 (2026-12-13)

**月兔音乐（Lekis Music）v1.2.1 发布！** 本次小版本在 `v1.2.0` 的基础上进一步升级**黑胶唱机物理光学与实体底座质感**，并将正在播放页 / 歌词页右上角整合为**统一的五样式快捷切换菜单**。

> **平台说明**：Windows、Android（含车机与 Android Auto）、Linux 为正式版；macOS（Apple Silicon）当前随本版本以 **Beta** 形式发布。

---

## 中文更新说明

### 质感升级与交互改进

- **高拟真黑胶唱机二版重构**：
  - **Color-Dodge 双色温蝴蝶高光**：在独立离屏层用 `BlendMode.colorDodge` 将暖钨丝主柔光箱与冷银蓝副光叠合于深邃漆黑 PVC 密纹上，调制音轨泛出液态银丝光泽，3 条静音曲间分轨带保持深黑断层。
  - **阳极氧化底座 + 银铝三排频闪转盘 + 暖橙频闪灯**：新增水平拉丝哑光阳极氧化唱机底座、33⅓ 电源指示灯、左下角暖橙频闪灯（播放时将暖橙反光映照在旋转的三排银铝频闪点上）以及右侧唱臂停放卡扣。
  - **真实 LP 比例与精密唱臂细节**：中央双压痕纸标收紧至 `36.5%` 真实 12" LP 比例，唱臂底座新增防滑调节旋钮，配重锤新增博朗橙标线。
- **统一「切换播放样式」快捷菜单**：
  - 正在播放页、歌词页与 CD 机顶栏右上角统一提供「切换播放样式」菜单，带图标与当前勾选状态，随时一键在 **封面 / 黑胶唱片 / 磁带 / 随身听卡座 / CD 机** 五种样式之间自由切换。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.2.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.2.1-windows-x64-setup.exe` | 每用户安装器，支持应用内更新、任务栏播控与开机自启 |
| Windows x64 | `lekis-1.2.1-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.2.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.2.1-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.2.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.2.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.2.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.2.1-*` / `ghcr.io/aoxzh/lekis-node:1.2.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.2.1** elevates the **Vinyl Turntable** to studio-grade physical realism and introduces a **unified 5-style quick switcher menu** right in the Now Playing / Lyrics top bar.

### Highlights

- **Photorealistic Vinyl Turntable v2**:
  - **Color-Dodge dual-temperature studio sheen**: Composites warm tungsten key and cool silver-blue fill anisotropic reflections with `BlendMode.colorDodge` over jet-black modulated PVC grooves so loud passages glint like liquid silver while silent track bands stay deep black.
  - **Machined anodized plinth & Technics-style strobe platter**: Adds a brushed dark-anodized plinth, 33⅓ status button, warm glowing orange-red strobe pilot lamp reflecting onto rotating 3-row silver-aluminum strobe dots, plus a grounded arm-rest clip, anti-skate dial, and authentic 36.5% LP label proportions.
- **Unified Now Playing Style Switcher Menu**:
  - Replaces separate top-bar deck buttons with one clean style menu in Now Playing, Lyrics, and CD Player views so you can switch directly among **Cover, Vinyl, Cassette, Walkman, and Braun CD Player** at any time.
