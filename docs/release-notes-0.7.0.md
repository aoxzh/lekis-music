月兔音乐（Lekis Music）0.7.0 架构分层里程碑版：完成 Rust 核心领域服务化拆分、桥接层按域解耦、前端超千行大文件拆分与多源面板统一，同时清理全部过时文档，为后续向跨平台全能影音播放器演进打下干净地基。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 重点改进

- **核心领域服务化与清晰分层**：将原本集中在一个巨型门面里的核心能力拆分为共享基础设施层（`SourceService`、`SyncService`、`CastService`、`PluginService`）、音乐领域（`LibraryService`、`PlaybackService`）和播客领域（`PodcastService`）。
- **桥接层按业务域拆分**：`lekis-bridge` 的 DTO 与核心 API 全面按领域拆分，减少跨层耦合。
- **正在播放页统一曲目来源面板**：正在播放页与资料库共享同一套曲目多源详情面板，现在在播放页也能直接管理多源副本与拆分来源。
- **前端 UI 尺寸与复用守卫**：拆分全部 8 个超 1,000 行的界面文件，并内置自动化守卫测试，长期保持界面代码整洁可维护。
- **权威架构文档**：清理历史过时文档，新增 `docs/ARCHITECTURE.md` 作为统一分层规范。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.7.0-android-arm64.apk` | 64 位 ARM 手机 / 平板 |
| Windows x64 | `lekis-0.7.0-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.7.0-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.7.0-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.7.0-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.7.0-linux-x64.AppImage` | 单文件，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.7.0-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English

Lekis Music 0.7.0 is an architecture milestone release that splits the Rust core into isolated domain services, modularizes the FFI bridge, unifies the track sources sheet across Now Playing and Library, refactors oversized Flutter UI files with automated guard tests, and cleans up outdated documentation. Please [open an issue](https://github.com/aoxzh/lekis-music/issues) for problems.

**Highlights**

- **Layered domain services in `lekis-core`**: separated shared infrastructure (`SourceService`, `SyncService`, `CastService`, `PluginService`), Music domain (`LibraryService`, `PlaybackService`), and Podcast domain (`PodcastService`) behind a slim `LekisCore` runtime assembler.
- **Domain-split FFI bridge**: split `lekis-bridge` DTOs and core APIs by domain with regenerated Dart bindings.
- **Unified Track Sources sheet**: Now Playing and Library now share a single canonical track sources sheet with full multi-source management.
- **Flutter UI size & reuse guardrails**: split all 8 UI files over 1,000 lines into focused modules and added automated architecture guard tests.
- **Clean documentation**: removed outdated historical docs and added `docs/ARCHITECTURE.md` as the single architectural reference.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
