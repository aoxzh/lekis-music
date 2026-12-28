/**
 * Lekis 插件 SDK —— 插件 API 1.3。
 *
 * 插件可以是：
 * - ES 模块 JS/TS（`runtime: "js"`，打包为单个 JS 文件）：每个能力导出一个同名函数，参数是一个对象，返回 Promise；
 * - 沙箱 WASM 核心模块（`runtime: "wasm"`）：遵循 `lekis` 核心模块 ABI（详见 `plugin-sdk/README.md`）；
 * - 声明式 JSON 社区规则（`runtime: "rule"`，API 1.3）：零任意代码执行，直接描述 HTTP/JSONPath/正则抽取规则。
 *
 * 没导出的能力就是不支持。宿主通过全局对象 `host` 提供受权限约束的能力（见 {@link Host}）。
 *
 * 这个文件只有类型，没有运行时代码；插件不需要打包它。
 */

// ---------------------------------------------------------------------------
// 通用类型
// ---------------------------------------------------------------------------

/** 宿主告诉插件"我要找的是哪首歌"。 */
export interface TrackHint {
  title: string;
  artists: string[];
  album?: string;
  /** 毫秒。 */
  durationMs?: number;
  mbidRecording?: string;
}

/** 插件返回的一首歌。`id` 由插件自己定义，宿主原样保存，之后调用 `stream` 时传回来。 */
export interface PluginTrack {
  id: string;
  title: string;
  artists: string[];
  album?: string;
  durationMs?: number;
  artworkUrl?: string;
  /** 是否需要登录才能播放（界面会显示锁形图标）。 */
  requiresSignIn?: boolean;
}

export interface PluginAlbum {
  id: string;
  title: string;
  artists: string[];
  year?: number;
  artworkUrl?: string;
}

export interface PluginArtist {
  id: string;
  name: string;
  imageUrl?: string;
}

export interface PluginPlaylist {
  id: string;
  title: string;
  description?: string;
  artworkUrl?: string;
  tracks: PluginTrack[];
}

export interface Page<T> {
  items: T[];
  /** 下一页的游标；没有下一页时为空。 */
  next?: string;
}

/** 结构化错误码。App 据此引导用户（去登录、去设置、稍后再试……）。 */
export type PluginErrorCode = "signIn" | "setup" | "unavailable" | "unsupported" | "rateLimited";

/** 插件出错时抛出这个，而不是普通 Error。 */
export class PluginError extends Error {
  constructor(public readonly code: PluginErrorCode, message?: string) {
    super(message ?? code);
  }
}

// ---------------------------------------------------------------------------
// 能力（插件导出的函数）
// ---------------------------------------------------------------------------

export interface SearchParams {
  query: string;
  type: "track" | "album" | "artist" | "playlist";
  cursor?: string;
  /** 宿主请求的最大条目数（API 1.1，可选；宿主仍会截断超出部分）。 */
  limit?: number;
}
export type SearchResult = Page<PluginTrack | PluginAlbum | PluginArtist | PluginPlaylist>;

export interface BrowseParams {
  /** 空字符串表示根目录；之后的路径由插件自己定义。 */
  path: string;
  cursor?: string;
  limit?: number;
}
export interface BrowseEntry {
  kind: "folder" | "track" | "album" | "playlist" | "artist" | "chart";
  id: string;
  title: string;
  subtitle?: string;
  artworkUrl?: string;
}
export type BrowseResult = Page<BrowseEntry>;

export interface StreamParams {
  id: string;
  /** 宿主的音质偏好（由用户设置推导），插件尽量满足。 */
  quality: "lossless" | "high" | "normal" | "low";
}
export interface StreamResult {
  url: string;
  /** 额外请求头（必须是 permissions.requestHeaders 里声明过的域名）。 */
  headers?: Record<string, string>;
  /** 地址的有效期（毫秒时间戳），过期后宿主会重新调用 stream。 */
  expiresAt?: number;
  mimeType?: string;
}

/** 官方视频页。只返回页面地址，宿主不会解析视频流。 */
export interface VideoParams {
  /** 音源插件自带视频能力时传入自身曲目 ID。 */
  id?: string;
  /** 独立视频兼容层插件收到的来源插件 ID。 */
  sourcePluginId?: string;
  /** 独立视频兼容层插件收到的来源曲目外部 ID。 */
  externalId?: string;
  title?: string;
  artists?: string[];
}
export interface VideoResult {
  /** 必须是 HTTPS，且域名在 permissions.network 里声明过。 */
  url: string;
  title?: string;
}

export interface LyricsParams {
  /** 来源插件自带歌词时可收到自己的曲目 ID。 */
  id?: string;
  track: TrackHint;
}
export interface LyricsResult {
  format: "plain" | "lrc" | "enhanced_lrc" | "ttml";
  content: string;
  /** 翻译（同样的格式和时间轴）。 */
  translation?: string;
  /** 插件对匹配结果的把握（0~1）。宿主还会自己再打一次分。 */
  confidence?: number;
}

export interface ArtworkParams {
  track: TrackHint;
  /** 想要的最小边长（像素）。 */
  minSize?: number;
}
export interface ArtworkResult {
  /** 必须是 HTTPS，且域名在 permissions.network 里声明过。 */
  url: string;
  width?: number;
  height?: number;
  confidence?: number;
}

/** 元数据补全能力参数（API 1.3）。 */
export interface MetadataParams {
  track: TrackHint;
}

/** 元数据补全能力结果（API 1.3）。 */
export interface MetadataResult {
  title?: string;
  artists?: string[];
  album?: string;
  albumArtists?: string[];
  year?: number;
  genres?: string[];
  trackNo?: number;
  discNo?: number;
  mbidRecording?: string;
  mbidRelease?: string;
  comment?: string;
  /** 插件对匹配结果的把握（0~1）。 */
  confidence?: number;
}

export interface PlaylistParams {
  id: string;
}

/** 歌单导入能力参数（API 1.3）。 */
export interface ImportPlaylistParams {
  /** 原始输入字符串（URL 或纯文本）。 */
  input: string;
  /** 输入为 HTTP(S) 链接时同时提供。 */
  url?: string;
  /** 输入为纯文本时同时提供。 */
  text?: string;
}

export interface AlbumParams {
  id: string;
}
export interface AlbumDetail extends PluginAlbum {
  tracks: PluginTrack[];
}

export interface ArtistParams {
  id: string;
}
export interface ArtistDetail extends PluginArtist {
  tracks: PluginTrack[];
  albums?: PluginAlbum[];
}

export interface ScrobbleParams {
  track: TrackHint;
  /** 开始播放的时间（毫秒时间戳）。 */
  startedAt: number;
  playedMs: number;
  /** "nowPlaying" 表示刚开始播放，"scrobble" 表示达到了计入播放的条件。 */
  kind: "nowPlaying" | "scrobble";
}

/** 一个插件可以导出的全部能力（全部可选）。 */
export interface PluginModule {
  search?(params: SearchParams): Promise<SearchResult>;
  browse?(params: BrowseParams): Promise<BrowseResult>;
  stream?(params: StreamParams): Promise<StreamResult>;
  /** 打开该曲目对应的官方视频页（MV / 投稿 / Live）。 */
  video?(params: VideoParams): Promise<VideoResult>;
  lyrics?(params: LyricsParams): Promise<LyricsResult | null>;
  artwork?(params: ArtworkParams): Promise<ArtworkResult | null>;
  /** 元数据 / 标签补全（API 1.3）。 */
  metadata?(params: MetadataParams): Promise<MetadataResult | null>;
  playlist?(params: PlaylistParams): Promise<PluginPlaylist>;
  /** 外部歌单导入（API 1.3）。 */
  importPlaylist?(params: ImportPlaylistParams): Promise<PluginPlaylist>;
  album?(params: AlbumParams): Promise<AlbumDetail>;
  artist?(params: ArtistParams): Promise<ArtistDetail>;
  scrobble?(params: ScrobbleParams): Promise<void>;
}

// ---------------------------------------------------------------------------
// 声明式社区规则与清单类型（API 1.3，`runtime: "rule"`）
// ---------------------------------------------------------------------------

export type PluginKind =
  | "source"
  | "lyrics"
  | "artwork"
  | "metadata"
  | "scrobbler"
  | "playlist_importer"
  | "theme"
  | "lyrics_style"
  | "visualizer"
  | "video";

export type RuntimeKind = "js" | "wasm" | "rule" | "none";

export interface RuleRequestSpec {
  method?: "GET" | "POST" | "PUT" | "DELETE" | "PATCH" | "HEAD";
  url: string;
  query?: Record<string, string | number | boolean>;
  headers?: Record<string, string>;
  body?: string;
  timeoutMs?: number;
}

export interface RuleExtractObject {
  path?: string;
  regex?: string;
  group?: number | string;
  all?: boolean;
  template?: string;
  default?: unknown;
  /** 顺序应用的变换管道（宿主同时兼容别名 `transforms`）。 */
  transform?: Array<string | Record<string, unknown>>;
  /** `transform` 的兼容别名。 */
  transforms?: Array<string | Record<string, unknown>>;
}

export type RuleExtractExpr = string | RuleExtractObject;

export interface RuleStepSpec {
  request: RuleRequestSpec;
  extract: Record<string, RuleExtractExpr>;
}

export interface RuleSpec {
  baseUrl?: string;
  headers?: Record<string, string>;
  qualityMap?: Partial<Record<StreamParams["quality"], string>>;
  search?: {
    steps?: RuleStepSpec[];
    request?: RuleRequestSpec;
    list: RuleExtractExpr;
    fields: Record<string, RuleExtractExpr>;
    /** 下一页游标提取器（宿主同时兼容别名 `next`）。 */
    nextCursor?: RuleExtractExpr;
    /** `nextCursor` 的兼容别名。 */
    next?: RuleExtractExpr;
    pageParam?: { start?: number; mode?: "page" | "offset" };
  };
  stream?: {
    steps?: RuleStepSpec[];
    request?: RuleRequestSpec;
    url: RuleExtractExpr;
    headers?: Record<string, string>;
    mimeType?: RuleExtractExpr;
    /** 签名有效期（秒，宿主自动换算为 `expiresAt` 毫秒时间戳）。 */
    ttlSec?: number;
    /** 显式过期时间戳提取器（Unix 毫秒时间戳，优先于 `ttlSec`）。 */
    expiresAt?: RuleExtractExpr;
  };
  browse?: {
    root?: BrowseEntry[];
    routes?: Array<Record<string, unknown>>;
  };
  lyrics?: Record<string, unknown>;
  video?: Record<string, unknown>;
}

export interface PluginManifest {
  $schema?: string;
  id: string;
  name: string;
  version: string;
  apiVersion: string;
  minAppVersion: string;
  runtime: RuntimeKind;
  entry?: string;
  kinds: PluginKind[];
  playback?: "stream" | "remote";
  compatibility?: "mygo";
  permissions?: {
    network?: string[];
    requestHeaders?: Record<string, Record<string, string>>;
    process?: string[];
    webSignIn?: boolean;
    storageKb?: number;
  };
  settings?: Array<{
    key: string;
    type: "string" | "password" | "boolean" | "select";
    label: string;
    help?: string;
    default?: unknown;
    options?: string[];
  }>;
  locales?: string;
  author?: string;
  homepage?: string;
  updateUrl?: string;
  signature?: string;
  publicKey?: string;
  /** 可选入口文件 SHA-256 摘要（64 位十六进制），参与 Ed25519 清单签名校验。 */
  entrySha256?: string;
  /** 可选插件内文件 SHA-256 完整性校验表（相对路径 -> 64 位十六进制）。 */
  integrity?: Record<string, string>;
  rule?: RuleSpec;
}

// ---------------------------------------------------------------------------
// 宿主 API（全局对象 `host`）
// ---------------------------------------------------------------------------

export interface HttpRequestOptions {
  method?: "GET" | "POST" | "PUT" | "DELETE" | "PATCH" | "HEAD";
  query?: Record<string, string | number | boolean | undefined>;
  headers?: Record<string, string>;
  /** 文本或原始二进制请求体（API 1.3：`Uint8Array` / `ArrayBuffer` 经 base64 桥无损送往传输层）。 */
  body?: string | Uint8Array | ArrayBuffer;
  /** 可选显式 base64 二进制请求体（优先级高于 `body`）。 */
  bodyBase64?: string;
  /** 重定向策略，默认 `"follow"`（逐跳检查网络权限并清除跨源头）。 */
  redirect?: "follow" | "manual" | "error";
  /** 默认 15000，上限 60000。 */
  timeoutMs?: number;
}

export interface HttpResponse {
  status: number;
  headers: Record<string, string>;
  text(): Promise<string>;
  json<T = unknown>(): Promise<T>;
  /** 原始响应字节（API 1.3：完整保留二进制数据，不经 UTF-8 lossy 截断）。 */
  bytes(): Promise<Uint8Array>;
}

export interface Host {
  /** API 1.2: optional Android DEX extension. Runs with full app privileges and
   * requires a separate user grant; false on desktop/iOS or absent executor. */
  native: {
    readonly available: boolean;
    /** The manager selects the manifest entry/class. JS cannot select a path. */
    call<T = unknown>(operation: string, params?: unknown): Promise<T>;
  };
  /** HTTP 请求。只能访问 permissions.network 里声明的域名，而且只能用 HTTPS。 */
  http: {
    request(url: string, options?: HttpRequestOptions): Promise<HttpResponse>;
    get(url: string, options?: Omit<HttpRequestOptions, "method">): Promise<HttpResponse>;
  };
  /** 读取（或写入内存态）设置项。 */
  setting<T = unknown>(key: string): T | undefined;
  /** 插件私有存储（有配额，默认 1MB；仅在发生实质变更时落盘）。 */
  storage: {
    get(key: string): Promise<string | undefined>;
    set(key: string, value: string): Promise<void>;
    delete(key: string): Promise<void>;
    keys(): Promise<string[]>;
  };
  /** 多语言文字（从 locales/<语言>.json 读取，支持 `{var}` 与 `{{var}}` 占位符插值）。 */
  t(key: string, vars?: Record<string, string | number>): string;
  /** 哈希、HMAC、安全随机数等常用加密函数（API 1.3，支持字符串或二进制输入）。 */
  crypto: {
    md5(input: string | Uint8Array): string;
    sha256(input: string | Uint8Array): string;
    hmacSha256(key: string | Uint8Array, data: string | Uint8Array): string;
    /** 返回指定字节长度（0..=1024）的密码学安全随机十六进制字符串。 */
    randomHex(bytes: number): string;
  };
  /** 请求宿主打开外部链接：仅允许无凭据且命中 `permissions.network` 的 HTTPS 地址。 */
  openURL(url: string): Promise<void>;
  /**
   * 网页登录：打开登录页，用户登录后返回 Cookie（或者回调地址里的参数）。
   * 需要 permissions.webSignIn = true，且 `url` / `finishUrlPrefix` 均为受允许的 HTTPS 地址。
   * 未接入交互式登录的宿主环境会抛出 `PluginError("unsupported")`。
   */
  webSignIn(options: { url: string; finishUrlPrefix: string }): Promise<{
    cookies: Record<string, string>;
    finishUrl: string;
  }>;
  /**
   * 启动外部程序（只在桌面端可用），程序名必须在 permissions.process 里声明，并且用户在设置里允许过。
   * 不经过 shell；单次超时 45 秒；stdout / stderr 各最多 8 MiB。
   * 外部程序以当前用户身份运行，不受宿主 HTTP 域名白名单约束。
   */
  spawn?(program: string, args: string[]): Promise<{ code: number; stdout: string; stderr: string }>;
  log: {
    debug(...args: unknown[]): void;
    info(...args: unknown[]): void;
    warn(...args: unknown[]): void;
    error(...args: unknown[]): void;
  };
  /** 宿主信息（`locale` 随应用语言切换实时更新）。 */
  readonly app: {
    version: string;
    platform: "android" | "windows" | "linux" | "ios" | "macos";
    locale: string;
  };
}
