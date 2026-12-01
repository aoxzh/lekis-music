# Lekis Music 架构与分层规范

本文档是当前代码结构的唯一权威架构说明，用于约束核心分层、桥接模块划分以及前端 UI 尺寸与复用规则，支持项目从高保真音乐播放器稳健演进为跨平台全能影音播放器。

## 1. 总体分层

```text
┌─────────────────────────────────────────────────────────────────────────┐
│ Flutter UI (app/lib/src/)                                               │
│  · 负责展示、交互、路由、主题与平台外壳（系统托盘 / 媒体会话 / 桌面小组件） │
│  · 不包含持久化、扫描、解码、选源或网络同步等核心业务逻辑                   │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │ flutter_rust_bridge v2
┌────────────────────────────────────▼────────────────────────────────────┐
│ FFI 桥接层 (core/crates/lekis-bridge/src/api/)                          │
│  · dto/  按领域拆分的传输模型（source / library / playback / playlist /   │
│          enrich / events / connect / plugin / radio）                   │
│  · core/ 按领域拆分的桥接入口（sources / library / playlists / enrich /   │
│          playback / plugins / sync）+ 独立模块（cast / connect / podcast  │
│          / desktop_lyrics / storage / usb_output / music_export 等）     │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │ Domain Services
┌────────────────────────────────────▼────────────────────────────────────┐
│ Rust 核心层 (core/crates/lekis-core/)                                   │
│  LekisCore：仅负责 tokio 运行时、内部依赖装配与生命周期，暴露领域 Service  │
│                                                                         │
│  [共享基础设施层 — 与媒体形态无关]                                       │
│    · SourceService   音源 CRUD / VFS / 凭据 / 扫描 / 局域网发现 / 选源   │
│    · SyncService     HLC 操作日志与多端状态同步                          │
│    · CastService     Lekis Connect 局域网遥控与 Chromecast / DLNA 投放   │
│    · PluginService   插件生命周期、权限、设置与扩展能力                   │
│    · 基础支撑        config / platform / events / storage / stream_cache │
│                                                                         │
│  [音乐领域]                                                             │
│    · LibraryService  曲目/专辑/艺人/歌单/智能歌单/补全/标签/离线/统计     │
│    · PlaybackService 纯 Rust 音频引擎 / 队列 / EQ / 交叉淡变 / 电台 /    │
│                      听歌上报 / 会话恢复                                 │
│                                                                         │
│  [播客 / 有声领域]                                                      │
│    · PodcastService  播客目录 / RSS / OPML / 订阅与单集进度              │
│                      （独立领域边界，后续逐步与音乐 TrackId 解耦）        │
│                                                                         │
│  [影视领域（规划）]                                                      │
│    · 复用共享基础设施层（VFS / Jellyfin / Plex / 同步 / 投屏）            │
│    · 独立影视库模型（Movie / Series / Season / Episode + NFO / TMDB）    │
│    · 独立视频播放后端（libmpv / 平台硬解），不污染纯 Rust 音频管线        │
└─────────────────────────────────────────────────────────────────────────┘
```

## 2. Workspace Crate 职责边界

| Crate | 层级 | 职责 |
|---|---|---|
| `lekis-types` | 共享模型 | 零 IO 的基础类型、ID、错误码、事件定义 |
| `lekis-vfs` | 共享基础设施 | 统一虚拟文件系统（Local / SMB / WebDAV / NFSv3 / SFTP / Failover） |
| `lekis-providers` | 共享基础设施 | 媒体服务器客户端（OpenSubsonic / Jellyfin / Emby / Plex） |
| `lekis-sync` | 共享基础设施 | HLC 时钟、LWW 合并、操作日志通道 |
| `lekis-plugin-host` | 共享基础设施 | 插件清单校验、权限模型、QuickJS 运行时与受控原生扩展入口 |
| `lekis-library` | 领域存储 | SQLite 连接池、增量迁移、FTS5 检索、智能歌单与标签读写 |
| `lekis-scanner` | 音乐领域 | 目录并发遍历、音频标签解析、CUE 分轨展开、NAS 共享索引 |
| `lekis-enrich` | 音乐领域 | 免 Key 封面/歌词/艺人头像补全、日语假名注音、Scrobble 客户端 |
| `lekis-playback` | 音乐领域 | 纯 Rust 解码（Symphonia / APE / TTA / DSD / CUE）、DSP、独占/直出输出 |
| `lekis-desktop-lyrics` | 桌面表现 | Windows Win32/D2D 与 macOS AppKit 原生悬浮歌词及菜单栏歌词 |
| `lekis-core` | 核心装配与服务 | 装配上述 crate，以按域隔离的 `services::*` 对外提供能力 |
| `lekis-bridge` | FFI 适配 | 面向 Flutter 的 DTO 转换、系统媒体控制、平台凭据加密与 USB DAC 桥接 |

## 3. 前端 UI 尺寸与复用约束

为避免前端页面再次演变为难以维护的巨型文件或出现平行重复实现，所有 `app/lib/src/features/` 下的代码必须遵守以下约束（并由 `app/test/architecture_guard_test.dart` 自动守卫）：

1. **单文件规模上限**：
   - 单个功能 UI 文件（不含自动生成的 `src/rust/` 代码）推荐控制在 **800 行以内**，硬上限 **1,000 行**；
   - 超过阈值时，按职责拆分为同目录 `part` 子文件（保持私有 widget 封装）或独立子模块，禁止把列表项、弹窗、设置分组与页面状态全部堆在同一个文件里。
2. **复用优先、禁止平行重复**：
   - 跨功能域共用的基础控件（面板、菜单、玻璃材质、滑块、骨架屏、空状态等）统一放入 `app/lib/src/widgets/`；
   - 同一业务概念的弹窗/Sheet 只保留**唯一实现**（例如曲目多源详情统一使用 `features/library/track_sources_sheet.dart`，不再在多个 feature 下维护同名近似组件）。
3. **新增媒体域隔离原则**：
   - 后续接入影视等新媒体域时，按独立 feature 目录组织，并通过顶部/侧边“媒体空间”开关隔离入口与设置项，保证纯音乐用户界面保持简洁。
