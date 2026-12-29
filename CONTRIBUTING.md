# 贡献指南

## 1. 开始之前

1. 先阅读 [架构与分层规范（v2.0）](docs/ARCHITECTURE.md)、[架构治理规则](.agents/rules/architecture-governance.md) 与 [README](README.md)，确认改动所属产品范围与层级：
   - **产品范围**：Lekis Music（月兔音乐）专注**高保真音乐、播客/有声书与网络电台**（纯 Rust 音频管线）；本地/NAS 4K HDR 影视播放、NFO/TMDB 刮削与海报墙需求请移步姊妹项目 **[Fira Player（焰狮影院）](https://github.com/aoxzh/fira-player)**，不在此仓库提交影视功能或视频解码器 PR。非标准第三方数据源/刮削请以沙箱插件实现，禁止硬编码进 `lekis-providers`。
   - **分层职责**：业务逻辑与状态管理统一放在 Rust 核心（`core/`）对应领域 Service（`lekis-core/src/services/`）中；FFI 桥接层（`lekis-bridge/src/api/`）只做 DTO 转换与薄转发；Flutter 端（`app/`）只负责界面展示、交互与平台外壳。
2. 遵循双端架构与可维护性守卫（CI 自动校验）：
   - **单文件上限**：Rust（`core/crates/**/*.rs`）与 Flutter UI（`app/lib/src/{features,theme,shell}/`）手写文件均推荐控制在 **800 行以内**，硬上限 **1,000 行**；Rust 历史超限文件受 `LEGACY_RATCHET` 只降不升棘轮约束（禁止新增条目或抬高上限）；
   - **Rust 守卫（`core/crates/lekis-core/tests/architecture_guard.rs`）**：校验文件行数与棘轮、禁止在 `lekis-playback` 新增 `OnceLock<Mutex<...>>` 全局可变服务注册表（须使用显式注入 `Arc<dyn VfsProvider>`）、强制跨线程异步超时收口至 `lekis_playback::io_bridge::block_on_timeout`；
   - **Flutter 守卫（`app/test/architecture_guard_test.dart`）**：校验文件行数、复用 `app/lib/src/widgets/` 与已有业务 Sheet，禁止在多个 feature 中复制同名 `*_sheet.dart` / `*_dialog.dart`；
   - **反面条原则**：跨 crate 纯解析逻辑保持单一真相来源（如 `lekis_types::filename_meta`），避免在身份识别、扫描、VFS 或播放队列状态机上堆叠第 3 个启发式补丁（Rule of Two Patches）。

## 2. 分支与提交

- `main` 随时可编译、CI 全绿。
- 提交信息使用 [Conventional Commits](https://www.conventionalcommits.org/zh-hans/)：

```text
feat(scanner): 支持 NAS 共享索引的增量校验
fix(playback): 修复 AAC 无缝播放时编码器延迟未裁切的问题
refactor(core): 按领域拆分为独立 Service
```

常用 scope：
- 核心：`types` `vfs` `library` `scanner` `providers` `enrich` `playback` `sync` `plugin` `core` `bridge` `node`
- 客户端：`app` `shell` `library` `now-playing` `lyrics` `player` `playlists` `sources` `settings` `plugins` `downloads` `podcasts` `ui`
- 其他：`android` `windows` `macos` `linux` `plugin-sdk` `design` `tools` `ci` `docs`

## 3. Pull Request 检查清单

- 一次 PR 聚焦一件事。
- 必须通过全部检查：
  - Rust：`cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace`（含 `cargo test -p lekis-core --test architecture_guard` 架构守卫）、`RUSTDOCFLAGS=-D warnings cargo doc --workspace --no-deps`、`cargo deny check`；
  - Flutter：`flutter analyze`、`flutter test`（含 `app/test/architecture_guard_test.dart`）。
- 涉及扫描器、身份识别（`content_sig` / `CatalogIdentity` / `TrackUid`）或 `UserDataMigrator` 的改动，必须附带并通过**置换不变性测试**（正序 / 逆序 / 乱序 / 单条分批扫描结果一致）。
- 修改了 `lekis-bridge/src/api/` 时，必须在同一提交中运行 `cd app && flutter_rust_bridge_codegen generate` 并提交生成的绑定。
- 修改数据库表结构时，**只能新增迁移文件**，不得修改已发布的迁移文件。
- 修改设计 Token 时，同步更新 `design/tokens.json` 与 `app/lib/src/theme/tokens.dart`。

## 4. 复用与许可证

项目许可证为 **MPL-2.0**：
- ✅ MIT、Apache-2.0、BSD、ISC、Zlib、MPL-2.0、CC0：可作为依赖或按许可条款复用；
- 🟡 LGPL：仅限动态链接或可替换组件；
- 🔒 GPL / AGPL：仅可学习思路或实现公开协议，不得拷贝代码；
- ❌ 非商用或专有许可：不得引入；
- `cargo deny check licenses` 必须通过。

## 5. 版本号与发版规范

本项目遵循严格的语义化版本（`MAJOR.MINOR.PATCH+BUILD`，每次发版均递增 Android `+BUILD` 整数），详细发版清单见 [`.agents/rules/versioning-and-release.md`](.agents/rules/versioning-and-release.md)：

- **修订号 Patch（`x.y.Z`，日常迭代默认）**：缺陷修复、1–3 个社区 Issue 响应、单项聚焦设置或交互调整、稳定性/安全加固、多语言与排版打磨。
- **次版本号 Minor（`x.Y.0`）**：仅用于里程碑功能、新子系统/音源/协议、数据库或同步 Schema 升级，或每周/双周多特性汇总发布（目标不超过约 1 次/周）。
- **主版本号 Major（`X.0.0`）**：架构级重构、不兼容的存储/协议变更或代际重设计。
- **合并发布**：非阻塞修复优先在 `main` 上攒批，避免一天内多次打 Tag（除非修复 P0 阻塞问题）。

标准发版流程：
1. 同步更新全部 **23 个发版文件**（含 `app/pubspec.yaml`、`app_updater.dart`、`core/Cargo.toml`/`Cargo.lock`、`CHANGELOG.md`、`docs/releases/release-notes-<ver>.md`、`fastlane` ≤500 字日志、`README*.md`、`llms.txt`、`website/index.html` 与 `packaging/` 全套 11 个清单及 AUR `appdata.xml` SHA-256）；
2. 通过本地隐私、Rust（fmt/clippy/test/doc/locked metadata）与 Flutter（format/analyze/test）全量校验；
3. 推送 `main` 并确认 CI 全绿后打 `v<ver>` Tag 推送，盯守 `release.yml`（如 macOS Runner 超时则通过 `gh workflow run release.yml -f macos_only_tag=v<ver>` 补传），核验 14/14 产物与 `SHA256SUMS.txt`；
4. 产物上线后回复本次修复的社区 Issue 并附上版本链接（保留开启状态等待反馈确认）。

## 6. 法律红线

- **不要**往仓库提交任何第三方受版权保护流媒体的音源插件或破解代码。

## 7. 隐私自检

本仓库完全公开，提交前必须运行 [`tools/check-privacy.sh`](tools/check-privacy.sh)（Windows 下为 [`tools/check-privacy.ps1`](tools/check-privacy.ps1)），拦截本机绝对路径、个人邮箱、Token、私钥与凭据文件：

```bash
./tools/check-privacy.sh            # 检查暂存区
./tools/check-privacy.sh --tree     # 检查整个仓库
```

示例路径请使用 `~/Music`、`/volume1/music` 等通用写法。
