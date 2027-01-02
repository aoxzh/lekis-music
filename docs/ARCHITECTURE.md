# Lekis Music v2.0 架构与分层规范

本文档是 Lekis Music（月兔音乐）当前代码结构的唯一权威架构说明，用于约束产品领域边界、核心分层、v2.0 身份与数据契约、跨运行时安全以及 Rust / Flutter 代码规模与耦合守卫。

## 0. 产品领域边界（与 Fira Player 的职责分离）

- **Lekis Music（月兔音乐）** 严格聚焦于 **高保真音乐（High-Fidelity Music）、播客 / 有声书（Podcasts & Audiobooks）与网络电台（Radio）**，全链路采用纯 Rust 音频解码与 DSP 管线。
- **视频与影视领域明确划出本仓库**：本地 / NAS 4K HDR 视频播放、蓝光 BDMV/ISO、NFO / TMDB 刮削、个人海报墙与视频播放引擎，由独立姊妹项目 **[Fira Player（焰狮影院）](https://github.com/aoxzh/fira-player)** 承接。
- 严禁在 Lekis Music 中引入视频库模型或视频解码器依赖；非标准第三方站点刮削与扩展数据源一律通过沙箱插件（`lekis-plugin-host`）承接，不硬编码进 `lekis-providers`。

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
│          queue_stash / enrich / events / connect / plugin / radio）     │
│  · core/ 按领域拆分的桥接入口（sources / library / playlists / enrich /   │
│          playback / queue_stash / plugins / sync）+ 独立模块（cast /     │
│          connect / podcast / desktop_lyrics / storage / usb_output /    │
│          music_export 等）                                              │
└────────────────────────────────────┬────────────────────────────────────┘
                                     │ Domain Services
┌────────────────────────────────────▼────────────────────────────────────┐
│ Rust 核心层 (core/crates/lekis-core/)                                   │
│  LekisCore：仅负责 tokio 运行时、显式依赖装配（含 CoreVfsProvider）与      │
│             生命周期管理，暴露按域隔离的 Service                          │
│                                                                         │
│  [共享基础设施层 — 音频域共用]                                           │
│    · SourceService   音源 CRUD / VFS / 凭据 / 扫描 / 局域网发现 / 选源   │
│    · SyncService     HLC 操作日志与多端状态同步                          │
│    · CastService     Lekis Connect 局域网遥控与 Chromecast / DLNA 投放   │
│    · PluginService   插件生命周期、权限、设置与沙箱扩展能力               │
│    · 基础支撑        config / platform / events / storage / stream_cache │
│                                                                         │
│  [音乐领域]                                                             │
│    · LibraryService  曲目/专辑/艺人/歌单/智能歌单/补全/标签/离线/统计     │
│    · PlaybackService 纯 Rust 音频引擎 / 队列 / 命名队列暂存（queue_stash）│
│                      / EQ / 交叉淡变 / 听歌上报 / 会话恢复 / 网络电台     │
│                      （radio_eq.rs，无独立 RadioService；经由显式注入的   │
│                      VfsProvider 读取远端流）                            │
│                                                                         │
│  [播客 / 有声与电台领域]                                                 │
│    · PodcastService  播客目录 / RSS / OPML / 订阅与单集进度              │
│    · 网络电台目录 / 收藏 / ICY 元数据流挂在 PlaybackService 下           │
│    · 通过强类型 PlayableId / EphemeralMediaKind 与曲库 LibraryTrackId    │
│      彻底隔离，杜绝非曲库项渗入歌单/评分/歌词持久化路径                   │
└─────────────────────────────────────────────────────────────────────────┘
```

## 2. Workspace Crate 职责边界

| Crate | 层级 | 职责 |
|---|---|---|
| `lekis-types` | 共享模型 | 零 IO 的基础类型、强类型身份（`LibraryTrackId` / `PlayableId` / `EphemeralMediaKind` / `TrackUid`）、跨 crate 单一真相纯解析器（如 `filename_meta`）、错误码与事件定义 |
| `lekis-vfs` | 共享基础设施 | 统一虚拟文件系统（Local / SMB / WebDAV / NFSv3 / SFTP / Failover）与部分读取 `PartialFile` |
| `lekis-providers` | 共享基础设施 | 标准媒体服务器客户端（OpenSubsonic / Jellyfin / Emby / Plex / DLNA/UPnP MediaServer `dlna.rs`） |
| `lekis-sync` | 共享基础设施 | HLC 时钟、LWW 合并、操作日志通道 |
| `lekis-plugin-host` | 共享基础设施 | 插件清单校验、权限模型、QuickJS / WASM 沙箱运行时与受控扩展入口 |
| `lekis-library` | 领域存储 | SQLite 连接池、增量迁移、FTS5 检索、两阶段入库（`file_ingest` / `UserDataMigrator` / `orphan_gc`）、智能歌单与标签读写 |
| `lekis-scanner` | 音乐领域 | 目录并发遍历、音频标签解析、零额外 I/O 文件内容摘要（`content_sig`）、CUE 分轨展开、NAS 共享索引 |
| `lekis-enrich` | 音乐领域 | 免 Key 封面/歌词/艺人头像补全、日语假名注音、Scrobble 客户端 |
| `lekis-playback` | 音乐领域 | 纯 Rust 解码（Symphonia / APE / TTA / DSD / CUE）、`VfsProvider` 抽象、`io_bridge` 跨运行时桥接、DSP、独占/直出输出 |
| `lekis-desktop-lyrics` | 桌面表现 | Windows Win32/D2D、macOS AppKit 与 Linux 原生悬浮歌词及菜单栏歌词 |
| `lekis-core` | 核心装配与服务 | 装配上述 crate、`CoreVfsProvider` 按源 singleflight 懒打开，以按域隔离的 `services::*` 对外提供能力 |
| `lekis-bridge` | FFI 适配 | 面向 Flutter 的 DTO 转换、系统媒体控制、平台凭据加密与 USB DAC 桥接 |
| `lekis-node`（`core/bins/lekis-node`） | 无头 NAS 节点 | 独立可执行服务（Axum OpenSubsonic 服务端、Web 仪表盘与多端 HTTP HLC 同步中枢） |

## 3. v2.0 核心架构契约（Core Architectural Contracts）

所有核心重构与新特性开发必须严格遵守以下五项架构契约（配套 AI 与维护者治理细则见 [`.agents/rules/architecture-governance.md`](../.agents/rules/architecture-governance.md)）：

### 3.1 四层身份模型隔离（4-Layer Identity Separation）

严禁把物理文件、曲库实体、跨设备同步键与运行时播放目标混用为一个裸 `TrackId(i64)` 或隐式字符串前缀：

1. **物理文件身份（Physical File Identity）**：
   - 由 `(source_id, path)` 与零额外 I/O 的 `file.content_sig` 共同描述；
   - `lekis-scanner` 复用标签扫描阶段已读入内存的 `lekis_vfs::partial::PartialFile { size, head, tail }` 计算确定性摘要写入 `file.content_sig`，配合 `(source_id, size, content_sig)` 索引实现目录重命名、文件移动乃至跨批次路径对调（如 `000.flac <-> 501.flac`）的 O(1) 确定性物理追踪，无需额外网络读取。
2. **曲库实体身份（Catalog Track Entity）**：
   - 以强类型 `LibraryTrackId`（严格 `> 0`）标识持久化曲库实体；
   - 采用**保守入库（Conservative Ingest）**：通过显式类型化的 `CatalogIdentity`（`ExactMbid` / `CompleteMetadata` / `ScopedFallback`）替代隐式控制字符拼接 hack；当音频标签残缺或仅含数字文件名时，**禁止跨文件启发式折叠合并**，确保不同曲目绝不会因空标签/重名被误合为同一条记录。
3. **跨设备同步键（Cross-Device Sync Key）**：
   - `TrackUid` 为不可变元数据哈希或 MBID，服务于 HLC 多端操作日志同步与歌单持久引用，必须保持 `TrackUid::from_metadata` 哈希算法向后兼容；
   - 跨音源同曲聚合（多源合一）只在扫描结束后的显式 `Unification` 阶段执行，禁止与扫描入库耦合。
4. **运行时播放目标（Runtime Playback Target）**：
   - 通过 `PlayableId`（`LibraryTrack(LibraryTrackId)` / `RadioStation(RadioStationId)` / `PodcastEpisode(PodcastEpisodeId)` / `ConnectMedia(ConnectMediaId)` / `Invalid(i64)`）与 `EphemeralMediaKind`（`TrackCopy` / `UnindexedVfs` / `DroppedFile` / `DlnaCast` / `ConnectPeer`）在类型层面区分曲库持久化曲目与临时副本、未索引 VFS 文件、拖放文件、电台、播客单集和投屏流；
   - `lekis-core` 各 Service 的曲库写操作（加歌单、评分、红心、标签编辑、歌词持久化等）统一经由 `TrackId::classify` / `TrackId::require_library_track` 与 `EphemeralMediaKind` 守卫校验（保留有明确语义的电台收藏），对非曲库目标返回清晰的 `Unsupported` 错误，禁止业务层散落负数魔数或 `"copy:"` / `"vfs:"` 字符串前缀判断。

### 3.2 两阶段扫描器与数据迁移解耦（Two-Phase Scanner & Migration Decoupling）

- **Phase A（物理文件与绑定更新 / `file_ingest`）**：
  - 仅负责更新 `file` 与 `track_file` 绑定关系，优先依据 `(source_id, size, content_sig)` 确定性追踪移动/对调，再进入延迟重链分析；
  - 对暂时失联的曲目记录 `track.missing_since` 软删除墓碑（tombstone），**禁止在扫描批次中途执行破坏性 `DELETE FROM track` 或散落的手写用户数据迁移 SQL**。
- **Phase B（迁移与回收 / `UserDataMigrator` & `orphan_gc`）**：
  - 独立的 `UserDataMigrator` 统一迁移 `user_state`、`play_event`、`playlist_item`、`lyrics`、`offline_download` 与元数据覆盖项，并强制执行 MBID 与已存在目标曲目的冲突守卫；
  - 整轮扫描完成后，由 `orphan_gc` 统一回收仍无有效文件引用的孤儿曲目记录。
- **置换不变性测试强制要求（Permutation-Invariant Testing）**：
  - 所有扫描器与身份识别变更必须通过置换不变性测试：对同一混合语料（残缺标签、纯数字文件名、同专辑同名不同前缀、多格式副本以及跨批次路径对调）按正序、逆序、随机乱序与单条分批扫描，最终产出的 `TrackUid` 集合及收藏/评分/歌单用户数据必须完全一致。

### 3.3 显式依赖注入与跨运行时安全（Explicit Dependency Injection & Cross-Runtime Safety）

- **实例注入 `Arc<dyn VfsProvider>`**：
  - 废除进程全局可变注册表 `lekis_playback::vfs_access`（`OnceLock<Mutex<Registry>>`），改由 `lekis-playback` 定义 `pub trait VfsProvider: Send + Sync`（及单测用 `NoopVfsProvider`），通过构造函数显式注入 `PlaybackEngine` 与解码器入口；
  - `lekis-core` 的 `CoreVfsProvider` 持有 `Weak<Services>`，采用按 `SourceId` 粒度的 **singleflight 懒打开**（并发打开同一远端音源自动合并，绝不在全局锁内执行 VFS 建连或数据库查询），任何播放路径（包括未经过 `Resolver::media_source` 的副本试听、文件夹直播、串流缓存、Connect 转发）均能自动按需建连。
- **网络瞬断与单文件损坏错误分级**：
  - 播放管线必须区分**瞬时音源/网络/超时/取消错误**与**单个音频文件损坏或格式不支持**：遇到瞬时远端 VFS/网络抖动时进行有界退避重试；若音源本身不可达或超时，应上报单条错误并暂停/停止，严禁触发 `auto_skip` 在整队可播放曲目上连续级联跳过并刷屏报错。
- **跨线程 Tokio 运行时桥接（`io_bridge::block_on_timeout`）**：
  - 专用 OS 解码线程与异步 VFS / HTTP I/O 交互时，严禁在未进入 Tokio 运行时上下文的同步线程中裸调 `tokio::time::timeout`；所有带超时的阻塞异步调用必须统一经由 `lekis_playback::io_bridge::block_on_timeout`（在 `handle.block_on(async move { ... })` 内部构造超时）执行。

### 3.4 单一真相来源原则（Single Source of Truth）

- 跨 crate 与 SQLite 共用的纯解析与规范化逻辑必须在底层共享 crate 中保留**唯一实现**：
  - 例如文件名曲号 / 碟号 / 标题回退解析统一收口至 `lekis_types::filename_meta`，同时驱动 `lekis-scanner` 标签回退、`lekis-library` 入库消歧与 SQLite 标量 UDF（`lekis_path_track_no` / `lekis_path_disc_no`），统一兼容 `'/'` 与 `'\\'` 路径分隔符及纯数字文件名；
  - 严禁在多个 crate、Rust 与 SQLite 之间复制语义微妙分叉的平行解析器。

### 3.5 代码规模、耦合与自动化守卫（Rust & Flutter Size & Coupling Guards）

为防止核心模块或 UI 页面演变为巨型面条文件，仓库通过双端自动化测试持续守卫架构边界：

1. **Rust Workspace 架构守卫（`core/crates/lekis-core/tests/architecture_guard.rs`）**：
   - 扫描 `core/crates/**/*.rs`（仅豁免自动生成的 `frb_generated.rs` 与静态日语读音词典 `ruby_ja_data.rs`）：
     - 所有新增与常规 `.rs` 文件推荐控制在 **800 行以内**，硬上限 **1,000 行**；
     - 历史遗留超限文件登记于 `LEGACY_RATCHET` 实施**只降不升棘轮约束**（任何提交均不得增加其行数；拆分降至 ≤ 1,000 行后须立即移出棘轮）；
   - 耦合与运行时安全守卫：
     - 禁止在 `core/crates/lekis-playback/src/` 与 `core/crates/lekis-core/src/` 中新增 `OnceLock<Mutex<...>>` / `LazyLock<Mutex<...>>` 进程全局可变注册表；
     - 强制 `core/crates/lekis-playback/src/` 非测试代码中的 `tokio::time::timeout` 收口至 `lekis_playback::io_bridge`。
2. **Flutter 前端架构守卫（`app/test/architecture_guard_test.dart`）**：
   - `app/lib/src/features/`、`app/lib/src/theme/`、`app/lib/src/shell/` 下的手写 Dart 文件（不含自动生成的 `src/rust/`）推荐控制在 **800 行以内**，硬上限 **1,000 行**；超过阈值时按职责拆分为同目录 `part` 子文件或独立子组件；
   - 跨功能域基础控件统一沉淀至 `app/lib/src/widgets/`；同一业务概念的 `*_sheet.dart` / `*_dialog.dart` 仅允许保留唯一规范实现，禁止在不同 feature 目录下复制近似组件；
   - 音频子域（播客 / 有声书 / 电台）按独立 feature 目录组织，不污染纯音乐主路径；视频与影视能力归属姊妹项目 **[Fira Player](https://github.com/aoxzh/fira-player)**。
