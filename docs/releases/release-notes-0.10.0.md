# Lekis Music 0.10.0 (2026-12-08)

月兔音乐（Lekis Music）0.10.0 带来 **跨设备本地 / NAS 共享索引与类 Jellyfin 目录侧车闭环**、**macOS / Linux 系统钥匙串 AES-256-GCM 凭据加密**，以及 **AI 歌词翻译核心、QuickJS 插件池与 Ed25519 验签、`lekis-node` 流媒体与同步中枢** 等核心能力升级。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 新增

- **跨设备本地 / NAS 共享索引与目录侧车（A 设备扫完、B 设备免重扫）**：
  - **共享扫描索引真正复用标签**：复用 `.lekis/index/*.cbor.zst` 中的 `tags_blob`，另一台设备挂载同一共享目录时按 `(source_id, path, size, mtime_ms)` 精确命中并直接批量入库，无需再次读取音频文件头尾；自动合并本机库索引并排除 CUE 虚拟分轨重复入片；
  - **目录级 `.lekis-meta.json` 侧车**：持久化曲目元信息覆盖层、标签覆盖（支持 NAS 源导入恢复）、歌词时间偏移与 30 天在线补全无匹配负缓存（version 1，前向兼容高版本不覆盖、空文件自动清理）；
  - **高速目录缓存与防串封面**：引入 `DirListingCache`（每目录仅列一次，替代单曲数十次 `stat` 往返），支持大小写不敏感匹配与 `.webp` 封面；扫描后自动复用 `cover.jpg` / 同名 `.lrc` / `.lekis-meta.json`；混合多专辑目录改写 `<歌曲>.jpg` 避免串封面；在线与插件歌词自动写回 `.lrc`；离线 NAS 写回失败不再永久标为完成；本地文件监听自动忽略侧车与临时文件；
  - **设置页入口**：新增「写入共享扫描索引」开关与「立即写回已有封面与歌词到目录」按钮。
- **核心引擎与无头服务端（`lekis-node`）升级**：
  - **离线 AI 歌词翻译核心与缓存**：新增 SQLite 永久缓存（迁移 `0017`）、严格保留时间戳的双语 LRC 模板、OpenAI / Ollama 兼容翻译器与混元 `HY-MT 1.8B` GGUF 按需下载与 SHA-256 校验管理（界面入口将在后续版本接入）；
  - **插件宿主升级**：`JsRuntime` 升级为带调用上限、空闲回收与出错重建的懒启动 QuickJS 工作线程复用池（保持单次 `Context` 全局隔离），新增基于 `ring` 的 Ed25519 规范化清单验签与 SemVer 目录更新检测；
  - **`lekis-node` 服务端补齐**：实现分块流式 `stream` / `download`（HTTP `Range` `200`/`206`/`416`）、`getAlbumList2`（`starred` / `highest` / `byYear` / `byGenre`）、`getStarred2` 与 `POST` 表单参数合并；新增 `/api/sync/v1/{status,push,pull}` 无 NAS 同步中枢与 `HttpSyncChannel`；完善 `Dockerfile` 与健康检查。
- **多语言 ARB 底座与 CI 烟雾测试**：接入 Flutter 标准 `gen-l10n`（`app_en.arb` / `app_zh.arb`）并新增 CI 启动烟雾测试。

### 安全与改进

- **macOS / Linux 凭据加密（SRC-15）**：改用 `ring` AES-256-GCM 信封加密，主密钥经 stdin 管道存入 macOS Keychain（`/usr/bin/security -i`）或 Linux Secret Service（`secret-tool` / `kwallet-query`），headless 环境回退 `0600` + HKDF 本机绑定密钥文件；自动无缝迁移旧版 `plain` / `keyfile` 凭据，钥匙串锁定时保护原密文不降级。
- **仓库与发布归档**：历史 `release-notes-*.md` 统一归档至 `docs/releases/`，同步拆分多个超大 Dart / Rust 源码与测试模块。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.10.0-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.10.0-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.10.0-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.10.0-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.10.0-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.10.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.10.0-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### New Features

- **Cross-Device Local & NAS Shared Index and Jellyfin-Style Sidecars**:
  - **Zero-Audio-I/O Shared Scan Index Reuse**: Decodes and reuses `tags_blob` from `.lekis/index/*.cbor.zst` when `(source_id, path, size, mtime_ms)` matches so secondary devices hydrate tracks directly without re-reading audio files; merges local library indexes on incremental scans and excludes CUE virtual tracks from shard duplication.
  - **Per-Directory `.lekis-meta.json` Sidecars**: Persists track overlays, tag overrides (including NAS restore), lyrics timing offsets, and 30-day online-enrichment miss caches (version 1, forward-compatible, auto-pruned when empty).
  - **Fast Directory Cache & Mixed-Album Protection**: Shared `DirListingCache` replaces dozens of per-track `stat` RPCs with a single directory listing, supports case-insensitive lookups and `.webp` covers, hydrates `cover.jpg` / `.lrc` / `.lekis-meta.json` after scans on both local and NAS sources, writes `<track>.jpg` inside mixed-album folders, saves fetched online/plugin lyrics to `.lrc`, avoids permanently marking offline NAS backfills as done, and filters sidecar/temp paths in local folder watchers.
  - **Settings Controls**: Added a toggle for writing shared scan indexes (`scan.write_shared_index`) and a one-click action to backfill existing covers & lyrics to folders.
- **Core Engine & `lekis-node` Headless Server Upgrades**:
  - **Offline AI Lyrics Translation Core & Cache**: Added SQLite permanent cache (migration `0017`), strict timestamp-preserving bilingual `LrcTemplate`, OpenAI/Ollama-compatible translator, and `HyMtModelManager` with streaming downloads & SHA-256 verification for HY-MT 1.8B GGUF (UI wiring to follow).
  - **Plugin Host Upgrades**: Added a lazy bounded QuickJS worker pool with call limits, idle TTL, GC, and auto-recycle on error (preserving strict per-call `Context` isolation), plus canonical Ed25519 manifest signature verification (`ring`) and SemVer catalog update detection.
  - **`lekis-node` Streaming & Sync Hub**: Added chunked `stream` / `download` with HTTP `Range` (`200`/`206`/`416`), `getAlbumList2` (`starred` / `highest` / `byYear` / `byGenre`), `getStarred2`, and `POST` form parameter merging; added `/api/sync/v1/{status,push,pull}` sync hub with `lekis-sync::HttpSyncChannel`; hardened `Dockerfile` with health check.
- **ARB Localization Foundation & Smoke Test**: Added Flutter `gen-l10n` (`app_en.arb` / `app_zh.arb`) alongside existing `L10n.tr`, plus headless & integration smoke tests in CI.

### Security & Maintenance

- **Encrypted Credentials on macOS & Linux (SRC-15)**: Replaced legacy plaintext base64 with `ring` AES-256-GCM envelope encryption backed by macOS Keychain (`/usr/bin/security -i` via stdin) or Linux Secret Service (`secret-tool` / `kwallet-query` via stdin), falling back to a `0600` HKDF machine-bound keyfile in headless environments; automatically migrates legacy `plain` and `keyfile` stores while preserving existing ciphertext when the OS keyring is locked.
- **Repository Hygiene**: Archived historical release notes under `docs/releases/` and split oversized Dart/Rust source and test modules.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
