# Lekis Music v1.2.0 (2026-12-13)

**月兔音乐（Lekis Music）v1.2.0 发布！** 本次版本是一次专注**播放界面实体质感与工业设计美学**的专项升级，全新带来**全屏博朗工业风便携 CD 机模式（M-701）**，并对**黑胶唱片唱盘**进行光学材质、S 型唱臂与电机物理惯性的全面重做。

> **平台说明**：Windows、Android（含车机与 Android Auto）、Linux 为正式版；macOS（Apple Silicon）当前随本版本以 **Beta** 形式发布。

---

## 中文更新说明

### 核心新特性与质感升级

- **全新全屏博朗工业风便携 CD 机（M-701）**：
  - **两套物理桌面材质一键切换**：经典浅橡木 + 暖奶油白哑光机身，以及夜间深胡桃木 + 石墨炭灰机身，配合左上方向窗光与柔和桌面暗角。
  - **世界空间固定光学 CD 碟面**：仅丝印封面层随电机惯性旋转，上方叠加世界空间静止的双对称彩虹衍射高光、聚碳酸酯透明夹持环与 120° 三爪博朗橙卡扣中轴；底部还原带蓝紫镀膜激光头透镜的光学拾音托盘。
  - **3D 亚克力开合上盖与拟真机械交互**：茶色半透明亚克力上盖支持 3D 透视翻开/合上；右侧垂直控键条提供 5 枚凹槽药丸按键（含博朗信号橙播停键）、实时滚动滚花纹路的纵置音量轮以及 7 段斜体背光 LCD（轻点切换已播/剩余时间），联动 Rust 核心合成机械按键音与触觉反馈。
  - **一键进出与多屏适配**：正在播放页右上角新增快捷碟片按钮一键进入 CD 机模式并一键返回原样式，适配桌面宽屏、折叠屏与小屏手机。
- **黑胶唱片播放质感全面重做**：
  - **静止光源与真实密纹**：拆分静止铝制频闪唱盘（96 颗频闪点 + 三层方向阴影）、极细同心密纹与 3 条光滑曲间分轨带（track bands）、lead-in / dead-wax 锁槽，以及世界空间固定双对称“蝴蝶高光”与外圈倒角。
  - **纸标压痕、拉丝中轴与 S 型唱臂**：为中央封面加入冲压双压痕纸标与带投影拉丝不锈钢中轴；重绘带静止转塔底座、配重锤、金属管高光与抬针拨杆的 S 型唱臂，随播放进度从外圈平滑内移寻道，暂停抬针时阴影随之偏移扩散。
  - **真实电机启停惯性**：约 750ms 平滑加速起转、1050ms 惯性滑行停转，停稳后自动释放渲染 Ticker；取消暂停时整盘缩小动画，保持沉稳的物理锚定感。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.2.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.2.0-windows-x64-setup.exe` | 每用户安装器，支持应用内更新、任务栏播控与开机自启 |
| Windows x64 | `lekis-1.2.0-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.2.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.2.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.2.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.2.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.2.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.2.0-*` / `ghcr.io/aoxzh/lekis-node:1.2.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.2.0** is a dedicated **tactile UI & industrial-design craft update**, introducing a brand-new full-screen **Braun-style Portable CD Player (M-701)** alongside a ground-up optical, mechanical, and physics overhaul of the **Vinyl Turntable** mode.

### Highlights

- **New Full-Screen Braun-Style Portable CD Player (`NowPlayingStyle.cdPlayer` / M-701)**:
  - **Two physical desk finishes**: Switch with one tap between Warm Oak + matte cream-ivory chassis and Dark Walnut + graphite night chassis, lit by directional studio window lighting.
  - **World-space stationary CD optics**: Only the silk-screened cover print spins under motor inertia, beneath stationary dual-lobe butterfly rainbow diffraction sheen, polycarbonate clamping ring, 3-claw Braun-orange spindle hub, and a recessed optical pickup tray with coated laser lens.
  - **3D hinged smoky acrylic lid & tactile hardware**: Tap to swing the 3D-perspective smoky acrylic lid open or closed; right control rail features 5 recessed pill keys (including the signature signal-orange Play/Pause key), a scrolling knurled volume roller, and a skewed 7-segment backlit LCD with elapsed/remaining toggle, wired to Rust mechanical click SFX and haptics.
  - **One-tap switching**: Enter directly from the Now Playing top bar and return seamlessly to your previous style, with adaptive layouts from compact 320dp phones to widescreen desktops.
- **Overhauled Vinyl Turntable Realism (`NowPlayingStyle.vinyl`)**:
  - **World-space fixed lighting & micro-grooves**: Separates the stationary stroboscopic aluminum platter and multi-layer directional shadows from the rotating record, adding fine micro-grooves, glossy track-separator bands, lead-in / dead-wax lock grooves, and fixed dual-lobe anisotropic butterfly sheen.
  - **Pressing-ring paper label, brushed steel spindle & S-shaped tonearm**: Realistic label pressing rings, cast-shadow steel spindle, and a redesigned S-shaped metal tonearm with stationary gimbal base, counterweight, finger lift, live groove-tracking progress sweep, and elevated lift shadows when paused.
  - **Motor spin-up & coast-down physics**: Smooth ~750ms spin-up and ~1050ms weighted coast-down with zero idle ticker overhead once settled.
