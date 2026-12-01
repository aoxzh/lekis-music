# 贡献指南

## 1. 开始之前

1. 先阅读 [架构与分层规范](docs/ARCHITECTURE.md) 与 [README](README.md)，确认改动所属层级：
   - 业务逻辑与状态管理统一放在 Rust 核心（`core/`）对应领域 Service（`lekis-core/src/services/`）中；
   - FFI 桥接层（`lekis-bridge/src/api/`）只做 DTO 转换与薄转发，禁止堆砌业务逻辑；
   - Flutter 端（`app/`）只负责界面展示、交互与平台外壳。
2. 遵循前端 UI 尺寸与复用约束：单文件推荐控制在 **800 行以内**（硬上限 **1,000 行**），复用 `app/lib/src/widgets/` 与已有业务 Sheet，避免在多个 feature 中复制近似组件（`app/test/architecture_guard_test.dart` 会自动校验）。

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
  - Rust：`cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace`、`RUSTDOCFLAGS=-D warnings cargo doc --workspace --no-deps`、`cargo deny check`；
  - Flutter：`flutter analyze`、`flutter test`。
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

## 5. 法律红线

- **不要**往仓库提交任何第三方受版权保护流媒体的音源插件或破解代码。

## 6. 隐私自检

本仓库完全公开，提交前必须运行 [`tools/check-privacy.sh`](tools/check-privacy.sh)（Windows 下为 [`tools/check-privacy.ps1`](tools/check-privacy.ps1)），拦截本机绝对路径、个人邮箱、Token、私钥与凭据文件：

```bash
./tools/check-privacy.sh            # 检查暂存区
./tools/check-privacy.sh --tree     # 检查整个仓库
```

示例路径请使用 `~/Music`、`/volume1/music` 等通用写法。
