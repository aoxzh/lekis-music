# Lekis Music 0.11.0 (2026-12-08)

月兔音乐（Lekis Music）0.11.0 完整打通 **AI 歌词翻译界面与本地 `HY-MT 1.8B` `llama-server` 按需拉起/空闲卸载**、**沙箱 `wasmi` WebAssembly 插件运行时**、**插件 SemVer 更新检查与 Ed25519 验签 UI**、**`lekis-node` 四平台二进制与 GHCR 多架构镜像发布**，批量迁移 **1,061 条**文案至标准 ARB，并加固 **Android USB DAC 采样率锁定（#15）** 与 `serde_json` 安全依赖。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 新增

- **AI 歌词翻译与本地离线 `HY-MT 1.8B` 进程管理**：
  - **按需拉起与空闲卸载**：新增 `HyMtServerManager`，本地 `llama-server` 仅在触发翻译时绑定 `127.0.0.1` 随机端口启动，支持 `/health` 就绪探测、可配置空闲自动卸载（默认 5 分钟）、退出清理及 Linux / Android `/proc/meminfo` ≤ 4 GB 低内存预警；
  - **设置页完整配置**：在「设置 → 外观 → AI 歌词翻译」支持切换 Ollama、OpenAI 兼容接口或本地混元 `HY-MT 1.8B` GGUF（按需下载、自定义镜像地址、实时进度条、一键删除）；API Key 仅加密写入系统钥匙串，绝不回传明文；支持查看与清空 SQLite 永久翻译缓存；
  - **播放页快捷翻译**：歌词视图右下角新增翻译按钮，命中永久缓存自动离线显示双语交错 LRC；单击翻译或切换原/译文，长按/右键支持强制重译、切换目标语言与直达设置。
- **WebAssembly 插件运行时与签名/更新界面**：
  - **沙箱 WASM 引擎（`wasmi 2.0`）**：纯 Rust 解释器（`portable-dispatch`），支持 fuel 指令配额防死循环、64 MiB 线性内存硬上限、每调用独立 `Store` 隔离、`__lekis_error` 结构化错误映射及受权限白名单约束的 `lekis.*` 宿主导入；
  - **更新与验签**：插件管理页新增「检查插件更新」（按 SemVer 对比默认及自定义插件目录并复用 HTTPS + SHA-256 校验一键更新）；插件详情页显示 Ed25519 签名状态徽标并提供「使用受信公钥验签」入口。
- **`lekis-node` 正式发布产物**：新增 `linux-x64` / `linux-arm64` / `macos-arm64` / `windows-x64` 二进制压缩包，并自动推送多架构 Docker 镜像至 `ghcr.io/aoxzh/lekis-node`（`linux/amd64`, `linux/arm64`）。
- **标准 ARB 本地化迁移**：全部 10 个核心模块 `*strings*.dart` 共 **1,061 条**文案迁入 `app_{en,zh}.arb`（总计 **1,073 个** ARB 键）。

### 修复与安全

- **Android USB DAC 采样率锁定加固（#15）**：`setPreferred()` 优先精确 `channelMask` 并回读日志；`probe()` 增补 `audioProfiles`（API 31+）、`directProfiles`（API 33+）与当前 `preferred`（API 34+）；AAudio 拒绝最宽容器时在同一锁定采样率上顺次重试更窄容器，避免回退至 384 kHz；独占 / 锁率模式下禁用无缝拼接，避免切歌锁死旧采样率。
- **依赖安全更新**：升级 `serde_json` 至 `1.0.157`（修复 `RUSTSEC-2026-0649` / `0650` / `0659`）。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.11.0-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.11.0-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.11.0-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.11.0-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.11.0-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.11.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.11.0-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |
| `lekis-node`（Linux / macOS / Windows） | `lekis-node-0.11.0-*.{tar.gz,zip}` | 无头 NAS 服务端（OpenSubsonic + 同步中枢），另提供 `ghcr.io/aoxzh/lekis-node:0.11.0` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### New Features

- **AI Lyrics Translation UI & Local `HY-MT 1.8B` Process Lifecycle**:
  - **On-Demand `llama-server` with Idle Auto-Unload**: `HyMtServerManager` spawns `llama-server` on an ephemeral `127.0.0.1` port when needed, polls `/health`, automatically unloads after configurable inactivity (default 5 min), cleans up on exit, and detects ≤ 4 GB low-memory Android/Linux devices via `/proc/meminfo`.
  - **Settings & Secure API Keys**: Added **Settings → Appearance → AI Lyrics Translation** supporting Ollama, OpenAI-compatible APIs, and on-demand `HY-MT 1.8B` GGUF downloads (with custom mirror URL, live progress, delete, and cache management). API keys are write-only in the OS encrypted credential store and never returned to Dart.
  - **Now Playing Quick Translate**: Added a compact translate toggle/menu to the lyrics view that automatically shows cached bilingual LRC offline, triggers on-demand translation, and supports re-translate / language switching on long-press or right-click.
- **Sandboxed WASM Plugin Runtime (`wasmi 2.0`) & Updates/Signing UI**:
  - Pure-Rust `wasmi 2.0` (`portable-dispatch`) runtime implementing `RuntimeKind::Wasm` with fuel metering, 64 MiB linear memory hard cap, fresh per-call `Store` isolation, structured `__lekis_error` mapping, and permission-checked `lekis.*` host imports.
  - Added **Check for Updates** (SemVer diff across built-in and custom catalogs with HTTPS + SHA-256 verified install) in Plugins settings, plus Ed25519 manifest signature status badges and trusted public-key verification dialog in Plugin Details.
- **`lekis-node` Multi-Platform Release & GHCR Image**: Release pipeline now ships `lekis-node` binaries for `linux-x64`, `linux-arm64`, `macos-arm64`, and `windows-x64`, plus multi-arch container images at `ghcr.io/aoxzh/lekis-node` (`linux/amd64`, `linux/arm64`).
- **Standard ARB Localization Migration**: Migrated **1,061** strings across all 10 feature `*strings*.dart` modules into `app_{en,zh}.arb` (**1,073** ARB keys total) via zero-`BuildContext` `L10n.arb`.

### Fixes & Security

- **Android USB DAC Sample-Rate Locking Hardening (#15)**: Prefer exact `channelMask` over `mask=0` in `UsbAudioBridge.setPreferred()` and read back active preferred mixer attributes; enrich USB probe JSON with `audioProfiles` (API 31+), `directProfiles` (API 33+), and current `preferred` mixer (API 34+); retry narrower PCM containers at the same locked sample rate if AAudio rejects the widest format instead of falling back to 384 kHz; disable gapless splicing in `OutputMode::Exclusive` so track transitions always re-negotiate the DAC sample rate.
- **Security Dependency Update**: Bumped `serde_json` to `1.0.157` (`RUSTSEC-2026-0649`, `RUSTSEC-2026-0650`, `RUSTSEC-2026-0659`).

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz; `lekis-node` binaries (`linux-x64`, `linux-arm64`, `macos-arm64`, `windows-x64`) & `ghcr.io/aoxzh/lekis-node`. Checksums are in `SHA256SUMS.txt`.
