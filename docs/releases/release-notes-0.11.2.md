# Lekis Music 0.11.2 (2026-12-09)

月兔音乐（Lekis Music）0.11.2 重点修复 **AI 歌词翻译本地 `Hy-MT3 1.8B` 无法启动与 `Instance of 'CoreError'` 报错显示问题**：桌面端缺失 `llama-server` 时将自动按需下载官方 `llama.cpp` 预编译运行时，真正做到「下载模型即可一键启动」；同时重构 **`lekis-node` GHCR 多架构镜像发布流程**，直接打包前置原生编译的二进制，消除 QEMU 编译约 3 小时的 CI 耗时。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 修复与改进

- **AI 歌词翻译本地 `Hy-MT3 1.8B` 开箱即用启动**：
  - **桌面端自动按需安装 `llama-server`**：Windows（x64 / arm64）、macOS（arm64 / x64）与 Linux（x64 / arm64）未检测到本地 `llama-server` 时，自动下载官方 MIT 协议的 `ggml-org/llama.cpp b13084` 预编译 CPU 运行时（约 12–25 MB）并原子解压至模型目录 `llama-runtime/`，启动时自动配置动态库搜索路径；无需用户手工编译或配置 `llama.cpp`。
  - **启动日志捕获**：将 `llama-server` 的 `stderr` 写入 `llama-server.log`（不阻塞管道），若启动提前退出或超时自动附带日志尾部方便排障；Android 端（受 SELinux 限制）给出改用局域网 Ollama 或 OpenAI 兼容接口的清晰引导。
- **修复 `Instance of 'CoreError'` 报错展示**：
  - 新增 `describeCoreErrorDetail` 提取 Rust 核心具体错误详情，覆盖歌词视图 AI 翻译按钮、AI 歌词设置页（下载/启动/停止）与歌词偏移微调提示，不再打印 `Instance of 'CoreError'`。
  - 翻译 HTTP 客户端兼容可空 `message.content`，并在接口返回非 2xx 时附带响应体片段。
- **CI 发布提速（`lekis-node` GHCR 多架构镜像）**：
  - 新增 `core/bins/lekis-node/Dockerfile.release`（基于 `ubuntu:24.04`，保留 UID/GID 1000 `lekis` 用户与原有卷/健康检查兼容），`release.yml` 直接打包前置原生 runner 产出的 `linux-x64` / `linux-arm64` 二进制，消除 QEMU 内编译 Rust 约 3 小时的等待时间。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.11.2-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.11.2-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.11.2-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.11.2-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.11.2-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.11.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.11.2-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |
| `lekis-node`（Linux / macOS / Windows） | `lekis-node-0.11.2-*.{tar.gz,zip}` | 无头 NAS 服务端（OpenSubsonic + 同步中枢），另提供 `ghcr.io/aoxzh/lekis-node:0.11.2` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### Fixes & Improvements

- **Out-of-the-Box Local `Hy-MT3 1.8B` Startup on Desktop**:
  - **Automatic On-Demand `llama-server` Runtime Download**: When no local `llama-server` binary is detected on Windows (x64/arm64), macOS (arm64/x64), or Linux (x64/arm64), Lekis automatically downloads the official MIT-licensed `ggml-org/llama.cpp b13084` prebuilt CPU runtime (~12–25 MB), atomically extracts it to `<models_dir>/llama-runtime/`, and configures library search paths automatically.
  - **Startup Stderr Diagnostics**: Redirects `llama-server` stderr to `llama-server.log` (preventing pipe deadlocks) and appends the tail to error messages if launch exits early or times out. On Android (where SELinux prevents executing binaries from app data), displays clear guidance to use LAN Ollama or an OpenAI-compatible endpoint.
- **Fixed `Instance of 'CoreError'` Error Display**:
  - Added `describeCoreErrorDetail` so AI lyrics translation, model download/server controls, and lyrics offset controls always show actionable Rust `CoreError.detail` messages instead of `Instance of 'CoreError'`.
  - Hardened OpenAI-compatible response parsing for nullable `message.content` and included HTTP error body snippets on non-2xx responses.
- **Faster `lekis-node` Multi-Arch GHCR Docker Builds**:
  - Added `core/bins/lekis-node/Dockerfile.release` (`ubuntu:24.04` with UID/GID 1000 `lekis` user compatibility) and updated `release.yml` so `lekis-node-docker` packages the prebuilt native `linux-x64` and `linux-arm64` binaries from the preceding matrix job instead of compiling Rust under QEMU (~3 hours → ~1 minute).

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz; `lekis-node` binaries (`linux-x64`, `linux-arm64`, `macos-arm64`, `windows-x64`) & `ghcr.io/aoxzh/lekis-node`. Checksums are in `SHA256SUMS.txt`.
