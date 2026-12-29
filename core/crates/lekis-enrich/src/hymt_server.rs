//! 本地离线 `HY-MT 1.8B`（`llama-server`）子进程生命周期与空闲自动卸载管理（阶段 C1）。
//!
//! 设计要点：
//! - 仅在用户选择本地离线模型并触发翻译时按需拉起 `llama-server`，不常驻后台耗电；
//! - 绑定 `127.0.0.1:<随机空闲端口>`（禁用 Web UI），通过 OpenAI 兼容 `/v1/chat/completions` 调用；
//! - 每次调用刷新最近活跃时间，后台回收任务在空闲超过 `idle_unload_secs`（默认 300 秒）后自动终止进程释放内存；
//! - 读取系统总内存（Linux / Android `/proc/meminfo`），低于 [`LOW_MEMORY_THRESHOLD_MB`]（4 GB）时向 UI 返回低内存预警。

use futures_util::StreamExt;
use lekis_types::{ErrorCode, LekisError, Result};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex as StdMutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::sync::Mutex;

/// 自动下载的官方 `llama.cpp` 预编译运行时版本号（MIT 协议）。
pub const LLAMA_CPP_RELEASE_TAG: &str = "b13084";

/// 存放在模型目录下的本地 `llama-server` 运行时子目录名。
pub const LLAMA_RUNTIME_SUBDIR: &str = "llama-runtime";

/// 安卓 / 低端机低内存提醒阈值（4 GB）。
pub const LOW_MEMORY_THRESHOLD_MB: u64 = 4096;

/// 默认空闲自动卸载时长（5 分钟）。
pub const DEFAULT_IDLE_UNLOAD_SECS: u64 = 300;

/// 本地 `llama-server` 启动参数。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HyMtServerConfig {
    /// 可选自定义 `llama-server` 可执行文件路径；为空时自动查找模型目录、程序同级目录与 `PATH`。
    pub binary_path: Option<PathBuf>,
    /// 已下载的 `.gguf` 模型文件路径。
    pub model_path: PathBuf,
    /// 空闲多少秒后自动卸载进程释放内存；`0` 表示不自动卸载。
    pub idle_unload_secs: u64,
    /// 上下文窗口 token 数（默认 4096，足够整首歌词一次翻译）。
    pub ctx_size: u32,
    /// 可选 CPU 线程数（为空时交由 `llama-server` 自动决定）。
    pub threads: Option<u32>,
}

impl HyMtServerConfig {
    /// 使用推荐默认参数构造配置。
    pub fn new(model_path: impl Into<PathBuf>) -> Self {
        Self {
            binary_path: None,
            model_path: model_path.into(),
            idle_unload_secs: DEFAULT_IDLE_UNLOAD_SECS,
            ctx_size: 4096,
            threads: None,
        }
    }
}

/// 本地 `llama-server` 运行状态快照（供设置页展示）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HyMtServerStatus {
    /// 是否正在运行。
    pub running: bool,
    /// 当前加载的 GGUF 模型路径。
    pub model_path: Option<String>,
    /// 监听的回环端口。
    pub port: Option<u16>,
    /// 距离上次翻译调用的空闲秒数。
    pub idle_secs: Option<u64>,
    /// 探测到的设备总内存（MB；无法读取的平台为 `None`）。
    pub system_ram_mb: Option<u64>,
    /// 是否低于 4 GB 建议内存门槛。
    pub low_memory_warning: bool,
}

struct RunningServer {
    child: tokio::process::Child,
    model_path: PathBuf,
    port: u16,
    last_used_epoch: Arc<AtomicU64>,
    reaper: tokio::task::JoinHandle<()>,
}

struct ActivePidGuard {
    pid: StdMutex<Option<u32>>,
}

impl Drop for ActivePidGuard {
    fn drop(&mut self) {
        if let Ok(mut slot) = self.pid.lock() {
            if let Some(pid) = slot.take() {
                kill_pid_best_effort(pid);
            }
        }
    }
}

/// 管理单个按需拉起、空闲自动卸载的本地 `llama-server` 进程。
#[derive(Clone)]
pub struct HyMtServerManager {
    /// 启动/下载序列化锁：与 `state` 锁分离，避免漫长下载或启动冻结 `status()` / `stop()`。
    startup_lock: Arc<Mutex<()>>,
    state: Arc<Mutex<Option<RunningServer>>>,
    /// 同步侧 PID 记录，最后一个克隆 Drop 或 `stop_best_effort` 时无条件清理残留子进程。
    active_pid: Arc<ActivePidGuard>,
    /// 外部请求停止标志：若在下载/启动期间收到 `stop()`，启动完成后立即回收而非泄漏子进程。
    stop_requested: Arc<AtomicBool>,
}

impl Default for HyMtServerManager {
    fn default() -> Self {
        Self {
            startup_lock: Arc::new(Mutex::new(())),
            state: Arc::new(Mutex::new(None)),
            active_pid: Arc::new(ActivePidGuard {
                pid: StdMutex::new(None),
            }),
            stop_requested: Arc::new(AtomicBool::new(false)),
        }
    }
}

impl std::fmt::Debug for HyMtServerManager {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("HyMtServerManager").finish_non_exhaustive()
    }
}

impl HyMtServerManager {
    /// 创建一个尚未启动子进程的管理器。
    pub fn new() -> Self {
        Self::default()
    }

    /// 确保目标模型对应的 `llama-server` 已就绪，返回 OpenAI 兼容基地址 `http://127.0.0.1:<port>/v1`。
    pub async fn ensure_running(&self, config: &HyMtServerConfig) -> Result<String> {
        if !config.model_path.is_file() {
            return Err(LekisError::not_found(format!(
                "离线翻译模型尚未下载：{}",
                config.model_path.display()
            )));
        }

        // 用独立的 startup_lock 串行化启动与下载流程，绝不在慢 I/O 期间持有 `state` 锁。
        let _startup_guard = self.startup_lock.lock().await;
        self.stop_requested.store(false, Ordering::Release);

        let stale_server = {
            let mut guard = self.state.lock().await;
            if let Some(existing) = guard.as_mut() {
                let alive = existing.child.try_wait().ok().flatten().is_none();
                if alive && existing.model_path == config.model_path {
                    existing
                        .last_used_epoch
                        .store(epoch_secs(), Ordering::Release);
                    return Ok(format!("http://127.0.0.1:{}/v1", existing.port));
                }
                guard.take()
            } else {
                None
            }
        };
        if let Some(old) = stale_server {
            shutdown_running(old, &self.active_pid.pid).await;
        }

        let models_dir = config.model_path.parent();
        let binary = match models_dir {
            Some(dir) => ensure_llama_server_binary(config.binary_path.as_deref(), dir).await?,
            None => resolve_llama_server_binary(config.binary_path.as_deref(), None)?,
        };
        if self.stop_requested.load(Ordering::Acquire) {
            return Err(LekisError::new(
                ErrorCode::Cancelled,
                "llama-server 启动已被取消",
            ));
        }

        let port = pick_loopback_port()?;
        let ctx_size = config.ctx_size.clamp(512, 16_384);
        let log_path = models_dir.map(|d| d.join("llama-server.log"));
        let stderr_stdio = log_path
            .as_deref()
            .and_then(|p| std::fs::File::create(p).ok())
            .map(std::process::Stdio::from)
            .unwrap_or_else(std::process::Stdio::null);

        let mut cmd = tokio::process::Command::new(&binary);
        cmd.arg("-m")
            .arg(&config.model_path)
            .arg("--host")
            .arg("127.0.0.1")
            .arg("--port")
            .arg(port.to_string())
            .arg("-c")
            .arg(ctx_size.to_string())
            .arg("--no-webui")
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(stderr_stdio)
            .kill_on_drop(true);
        if let Some(bin_dir) = binary.parent() {
            cmd.current_dir(bin_dir);
            configure_library_search_path(&mut cmd, bin_dir);
        }
        if let Some(threads) = config.threads.filter(|t| *t > 0) {
            cmd.arg("-t").arg(threads.to_string());
        }

        #[cfg(windows)]
        {
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }

        let mut child = cmd.spawn().map_err(|e| {
            LekisError::new(
                ErrorCode::Io,
                format!("无法启动 llama-server（{}）：{e}", binary.display()),
            )
        })?;
        let pid = child.id();
        if let Ok(mut slot) = self.active_pid.pid.lock() {
            *slot = pid;
        }

        if let Err(err) = wait_for_health(
            &mut child,
            port,
            Duration::from_secs(60),
            log_path.as_deref(),
        )
        .await
        {
            let _ = child.kill().await;
            let _ = child.wait().await;
            if let Ok(mut slot) = self.active_pid.pid.lock() {
                if *slot == pid {
                    *slot = None;
                }
            }
            return Err(err);
        }

        if self.stop_requested.load(Ordering::Acquire) {
            let _ = child.kill().await;
            let _ = child.wait().await;
            if let Ok(mut slot) = self.active_pid.pid.lock() {
                if *slot == pid {
                    *slot = None;
                }
            }
            return Err(LekisError::new(
                ErrorCode::Cancelled,
                "llama-server 启动已被取消",
            ));
        }

        let last_used_epoch = Arc::new(AtomicU64::new(epoch_secs()));
        let idle_ttl = if config.idle_unload_secs == 0 {
            0
        } else {
            config.idle_unload_secs.clamp(30, 3600)
        };
        let state_weak = Arc::downgrade(&self.state);
        let pid_ref = Arc::clone(&self.active_pid);
        let used_ref = Arc::clone(&last_used_epoch);
        let reaper = tokio::spawn(async move {
            if idle_ttl == 0 {
                return;
            }
            let check_interval = Duration::from_secs(15);
            loop {
                tokio::time::sleep(check_interval).await;
                let idle = epoch_secs().saturating_sub(used_ref.load(Ordering::Acquire));
                if idle < idle_ttl {
                    continue;
                }
                let Some(state) = state_weak.upgrade() else {
                    break;
                };
                let mut g = state.lock().await;
                let still_idle = g.as_ref().is_some_and(|srv| {
                    Arc::ptr_eq(&srv.last_used_epoch, &used_ref)
                        && epoch_secs().saturating_sub(srv.last_used_epoch.load(Ordering::Acquire))
                            >= idle_ttl
                });
                if still_idle {
                    if let Some(mut srv) = g.take() {
                        drop(g);
                        tracing::info!(
                            target: "enrich::hymt",
                            port = srv.port,
                            idle_secs = idle,
                            "unloading idle local HY-MT llama-server to reclaim memory"
                        );
                        let _ = srv.child.kill().await;
                        let _ = srv.child.wait().await;
                        if let Ok(mut slot) = pid_ref.pid.lock() {
                            *slot = None;
                        }
                    }
                    break;
                }
            }
        });

        tracing::info!(
            target: "enrich::hymt",
            port,
            model = %config.model_path.display(),
            idle_ttl_secs = idle_ttl,
            "local HY-MT llama-server ready"
        );

        let mut guard = self.state.lock().await;
        *guard = Some(RunningServer {
            child,
            model_path: config.model_path.clone(),
            port,
            last_used_epoch,
            reaper,
        });
        Ok(format!("http://127.0.0.1:{port}/v1"))
    }

    /// 刷新最近活跃时间（翻译完成后调用，重置空闲倒计时）。
    pub async fn touch(&self) {
        let guard = self.state.lock().await;
        if let Some(srv) = guard.as_ref() {
            srv.last_used_epoch.store(epoch_secs(), Ordering::Release);
        }
    }

    /// 主动卸载并终止当前运行的 `llama-server`，返回之前是否在运行。
    pub async fn stop(&self) -> Result<bool> {
        self.stop_requested.store(true, Ordering::Release);
        let old = {
            let mut guard = self.state.lock().await;
            guard.take()
        };
        if let Some(old) = old {
            shutdown_running(old, &self.active_pid.pid).await;
            return Ok(true);
        }
        // 若正在启动阶段（尚未写入 state），通过 active_pid 终止正在初始化的子进程。
        if let Ok(mut slot) = self.active_pid.pid.lock() {
            if let Some(pid) = slot.take() {
                kill_pid_best_effort(pid);
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// 同步尽最大努力关闭（用于 `LekisCore::drop`）。
    pub fn stop_best_effort(&self) {
        self.stop_requested.store(true, Ordering::Release);
        let mut killed_handle = false;
        if let Ok(mut guard) = self.state.try_lock() {
            if let Some(mut old) = guard.take() {
                old.reaper.abort();
                let _ = old.child.start_kill();
                killed_handle = true;
            }
        }
        if let Ok(mut slot) = self.active_pid.pid.lock() {
            if let Some(pid) = slot.take() {
                if !killed_handle {
                    kill_pid_best_effort(pid);
                }
            }
        }
    }

    /// 获取当前运行状态与系统内存预警。
    pub async fn status(&self) -> HyMtServerStatus {
        let system_ram_mb = detect_system_ram_mb();
        let low_memory_warning = system_ram_mb.is_some_and(|mb| mb < LOW_MEMORY_THRESHOLD_MB);
        let mut guard = self.state.lock().await;
        if let Some(srv) = guard.as_mut() {
            let alive = srv.child.try_wait().ok().flatten().is_none();
            if alive {
                let idle = epoch_secs().saturating_sub(srv.last_used_epoch.load(Ordering::Acquire));
                return HyMtServerStatus {
                    running: true,
                    model_path: Some(srv.model_path.to_string_lossy().into_owned()),
                    port: Some(srv.port),
                    idle_secs: Some(idle),
                    system_ram_mb,
                    low_memory_warning,
                };
            }
            if let Some(old) = guard.take() {
                old.reaper.abort();
                if let Ok(mut slot) = self.active_pid.pid.lock() {
                    *slot = None;
                }
            }
        }
        HyMtServerStatus {
            running: false,
            model_path: None,
            port: None,
            idle_secs: None,
            system_ram_mb,
            low_memory_warning,
        }
    }
}

fn kill_pid_best_effort(pid: u32) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        let _ = std::process::Command::new("taskkill")
            .args(["/PID", &pid.to_string(), "/T", "/F"])
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .creation_flags(CREATE_NO_WINDOW)
            .status();
    }
    #[cfg(unix)]
    {
        let _ = std::process::Command::new("kill")
            .args(["-TERM", &pid.to_string()])
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status();
    }
    #[cfg(not(any(windows, unix)))]
    let _ = pid;
}

async fn shutdown_running(mut srv: RunningServer, active_pid: &StdMutex<Option<u32>>) {
    srv.reaper.abort();
    let _ = srv.child.kill().await;
    let _ = srv.child.wait().await;
    if let Ok(mut slot) = active_pid.lock() {
        *slot = None;
    }
}

fn pick_loopback_port() -> Result<u16> {
    let listener = std::net::TcpListener::bind("127.0.0.1:0")
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("分配本地回环端口失败：{e}")))?;
    let port = listener
        .local_addr()
        .map_err(|e| LekisError::new(ErrorCode::Io, format!("读取本地端口失败：{e}")))?
        .port();
    drop(listener);
    Ok(port)
}

fn configure_library_search_path(cmd: &mut tokio::process::Command, bin_dir: &Path) {
    #[cfg(target_os = "linux")]
    {
        let mut paths = vec![bin_dir.to_path_buf()];
        if let Some(existing) = std::env::var_os("LD_LIBRARY_PATH") {
            paths.extend(std::env::split_paths(&existing));
        }
        if let Ok(joined) = std::env::join_paths(paths) {
            cmd.env("LD_LIBRARY_PATH", joined);
        }
    }
    #[cfg(target_os = "macos")]
    {
        let mut paths = vec![bin_dir.to_path_buf()];
        if let Some(existing) = std::env::var_os("DYLD_LIBRARY_PATH") {
            paths.extend(std::env::split_paths(&existing));
        }
        if let Ok(joined) = std::env::join_paths(paths) {
            cmd.env("DYLD_LIBRARY_PATH", joined);
        }
    }
    #[cfg(not(any(target_os = "linux", target_os = "macos")))]
    {
        let _ = (cmd, bin_dir);
    }
}

fn read_log_tail(log_path: Option<&Path>) -> Option<String> {
    let raw = std::fs::read_to_string(log_path?).ok()?;
    let lines: Vec<&str> = raw
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    if lines.is_empty() {
        return None;
    }
    let start = lines.len().saturating_sub(6);
    let snippet = lines[start..].join(" | ");
    let clipped: String = snippet.chars().take(360).collect();
    Some(clipped)
}

async fn wait_for_health(
    child: &mut tokio::process::Child,
    port: u16,
    timeout: Duration,
    log_path: Option<&Path>,
) -> Result<()> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(2))
        .build()
        .map_err(|e| LekisError::internal(format!("创建健康检查客户端失败：{e}")))?;
    let url = format!("http://127.0.0.1:{port}/health");
    let deadline = Instant::now() + timeout;
    loop {
        if let Ok(Some(status)) = child.try_wait() {
            let tail = read_log_tail(log_path)
                .map(|s| format!("；日志：{s}"))
                .unwrap_or_default();
            return Err(LekisError::new(
                ErrorCode::Io,
                format!(
                    "llama-server 启动后提前退出（退出码 {:?}）{tail}",
                    status.code()
                ),
            ));
        }
        if let Ok(resp) = client.get(&url).send().await {
            if resp.status().is_success() {
                return Ok(());
            }
        }
        if Instant::now() >= deadline {
            let tail = read_log_tail(log_path)
                .map(|s| format!("；日志：{s}"))
                .unwrap_or_default();
            return Err(LekisError::new(
                ErrorCode::Network,
                format!(
                    "等待本地 llama-server 就绪超时（{}s）{tail}",
                    timeout.as_secs()
                ),
            ));
        }
        tokio::time::sleep(Duration::from_millis(250)).await;
    }
}

fn find_binary_recursive(dir: &Path, binary_name: &str, max_depth: usize) -> Option<PathBuf> {
    let direct = dir.join(binary_name);
    if direct.is_file() {
        return Some(direct);
    }
    if max_depth == 0 {
        return None;
    }
    let rd = std::fs::read_dir(dir).ok()?;
    for entry in rd.flatten() {
        let path = entry.path();
        if path.is_dir() {
            if let Some(found) = find_binary_recursive(&path, binary_name, max_depth - 1) {
                return Some(found);
            }
        }
    }
    None
}

/// 按顺序定位 `llama-server` 可执行文件：显式配置 → 模型目录及 `llama-runtime/` → 当前程序目录 → `PATH`。
pub fn resolve_llama_server_binary(
    configured: Option<&Path>,
    models_dir: Option<&Path>,
) -> Result<PathBuf> {
    let binary_name = if cfg!(windows) {
        "llama-server.exe"
    } else {
        "llama-server"
    };
    if let Some(path) = configured.filter(|p| !p.as_os_str().is_empty()) {
        if path.is_file() {
            return Ok(path.to_path_buf());
        }
        return Err(LekisError::not_found(format!(
            "未找到配置的 llama-server 可执行文件：{}",
            path.display()
        )));
    }
    if let Some(dir) = models_dir {
        let candidate = dir.join(binary_name);
        if candidate.is_file() {
            return Ok(candidate);
        }
        let runtime_dir = dir.join(LLAMA_RUNTIME_SUBDIR);
        if let Some(found) = find_binary_recursive(&runtime_dir, binary_name, 3) {
            return Ok(found);
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(parent) = exe.parent() {
            let candidate = parent.join(binary_name);
            if candidate.is_file() {
                return Ok(candidate);
            }
        }
    }
    if let Some(path_var) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&path_var) {
            let candidate = dir.join(binary_name);
            if candidate.is_file() {
                return Ok(candidate);
            }
        }
    }
    Err(LekisError::new(
        ErrorCode::Unsupported,
        format!(
            "未检测到本地 {binary_name}。请在设置中指定 llama.cpp 的 {binary_name} 路径，或改用 Ollama / OpenAI 兼容接口。"
        ),
    ))
}

/// 返回当前桌面平台对应的官方 `ggml-org/llama.cpp` 预编译运行时下载地址与格式标志（`is_zip`）。
pub fn default_llama_runtime_archive() -> Option<(&'static str, bool)> {
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    {
        Some((
            "https://github.com/ggml-org/llama.cpp/releases/download/b13084/llama-b13084-bin-win-cpu-x64.zip",
            true,
        ))
    }
    #[cfg(all(target_os = "windows", target_arch = "aarch64"))]
    {
        Some((
            "https://github.com/ggml-org/llama.cpp/releases/download/b13084/llama-b13084-bin-win-cpu-arm64.zip",
            true,
        ))
    }
    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    {
        Some((
            "https://github.com/ggml-org/llama.cpp/releases/download/b13084/llama-b13084-bin-macos-arm64.tar.gz",
            false,
        ))
    }
    #[cfg(all(target_os = "macos", target_arch = "x86_64"))]
    {
        Some((
            "https://github.com/ggml-org/llama.cpp/releases/download/b13084/llama-b13084-bin-macos-x64.tar.gz",
            false,
        ))
    }
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    {
        Some((
            "https://github.com/ggml-org/llama.cpp/releases/download/b13084/llama-b13084-bin-ubuntu-x64.tar.gz",
            false,
        ))
    }
    #[cfg(all(target_os = "linux", target_arch = "aarch64"))]
    {
        Some((
            "https://github.com/ggml-org/llama.cpp/releases/download/b13084/llama-b13084-bin-ubuntu-arm64.tar.gz",
            false,
        ))
    }
    #[cfg(not(any(
        all(target_os = "windows", target_arch = "x86_64"),
        all(target_os = "windows", target_arch = "aarch64"),
        all(target_os = "macos", target_arch = "aarch64"),
        all(target_os = "macos", target_arch = "x86_64"),
        all(target_os = "linux", target_arch = "x86_64"),
        all(target_os = "linux", target_arch = "aarch64"),
    )))]
    {
        None
    }
}

/// 确保本地 `llama-server` 可用：已存在时直接返回；桌面端缺失且未指定自定义路径时自动下载官方预编译运行时。
pub async fn ensure_llama_server_binary(
    configured: Option<&Path>,
    models_dir: &Path,
) -> Result<PathBuf> {
    if let Ok(existing) = resolve_llama_server_binary(configured, Some(models_dir)) {
        return Ok(existing);
    }
    if configured.is_some_and(|p| !p.as_os_str().is_empty()) {
        return resolve_llama_server_binary(configured, Some(models_dir));
    }
    if cfg!(target_os = "android") {
        return Err(LekisError::new(
            ErrorCode::Unsupported,
            "Android 暂不支持在应用数据目录直接运行外部 llama-server 子进程，请改用局域网 Ollama 或 OpenAI 兼容接口。",
        ));
    }
    let Some((url, is_zip)) = default_llama_runtime_archive() else {
        return resolve_llama_server_binary(None, Some(models_dir));
    };

    tracing::info!(
        target: "enrich::hymt",
        tag = LLAMA_CPP_RELEASE_TAG,
        url,
        "llama-server not found locally; downloading official prebuilt llama.cpp runtime"
    );
    download_and_extract_llama_runtime(url, is_zip, models_dir).await?;
    resolve_llama_server_binary(None, Some(models_dir))
}

async fn download_and_extract_llama_runtime(
    url: &str,
    is_zip: bool,
    models_dir: &Path,
) -> Result<()> {
    tokio::fs::create_dir_all(models_dir).await?;
    let archive_path = models_dir.join(if is_zip {
        "llama-runtime.zip.part"
    } else {
        "llama-runtime.tar.gz.part"
    });
    let staging_dir = models_dir.join("llama-runtime.staging");
    let final_dir = models_dir.join(LLAMA_RUNTIME_SUBDIR);

    let _ = tokio::fs::remove_file(&archive_path).await;
    let _ = tokio::fs::remove_dir_all(&staging_dir).await;

    let client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(20))
        .timeout(Duration::from_secs(300))
        .build()
        .map_err(|e| LekisError::internal(format!("创建运行时下载客户端失败：{e}")))?;
    let resp = client.get(url).send().await.map_err(|e| {
        LekisError::new(
            ErrorCode::Network,
            format!(
                "自动下载 llama-server 运行时失败（请检查网络或手动指定 llama-server 路径）：{e}"
            ),
        )
    })?;
    if !resp.status().is_success() {
        return Err(LekisError::new(
            ErrorCode::Network,
            format!(
                "自动下载 llama-server 运行时返回 HTTP {}（可手动指定 llama-server 路径或改用 Ollama）",
                resp.status().as_u16()
            ),
        ));
    }

    let mut file = tokio::fs::File::create(&archive_path).await?;
    let mut stream = resp.bytes_stream();
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|e| {
            LekisError::new(
                ErrorCode::Network,
                format!("下载 llama-server 运行时中断：{e}"),
            )
        })?;
        use tokio::io::AsyncWriteExt;
        file.write_all(&chunk).await?;
    }
    use tokio::io::AsyncWriteExt;
    file.flush().await?;
    drop(file);

    tokio::fs::create_dir_all(&staging_dir).await?;
    let extract_res = if is_zip {
        let src = archive_path.clone();
        let dst = staging_dir.clone();
        tokio::task::spawn_blocking(move || extract_zip_runtime(&src, &dst))
            .await
            .map_err(|e| LekisError::internal(format!("解压任务异常：{e}")))?
    } else {
        extract_tar_gz_runtime(&archive_path, &staging_dir).await
    };
    let _ = tokio::fs::remove_file(&archive_path).await;
    if let Err(err) = extract_res {
        let _ = tokio::fs::remove_dir_all(&staging_dir).await;
        return Err(err);
    }

    let binary_name = if cfg!(windows) {
        "llama-server.exe"
    } else {
        "llama-server"
    };
    let Some(extracted_bin) = find_binary_recursive(&staging_dir, binary_name, 3) else {
        let _ = tokio::fs::remove_dir_all(&staging_dir).await;
        return Err(LekisError::new(
            ErrorCode::Io,
            format!("下载的 llama.cpp 压缩包中未找到 {binary_name}"),
        ));
    };
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        if let Ok(meta) = std::fs::metadata(&extracted_bin) {
            let mut perms = meta.permissions();
            perms.set_mode(perms.mode() | 0o755);
            let _ = std::fs::set_permissions(&extracted_bin, perms);
        }
    }
    #[cfg(not(unix))]
    let _ = extracted_bin;

    let _ = tokio::fs::remove_dir_all(&final_dir).await;
    tokio::fs::rename(&staging_dir, &final_dir).await?;
    Ok(())
}

fn extract_zip_runtime(archive_path: &Path, dst_dir: &Path) -> Result<()> {
    let file = std::fs::File::open(archive_path)?;
    let mut zip = zip::ZipArchive::new(file).map_err(|e| {
        LekisError::new(
            ErrorCode::Decode,
            format!("解压 llama-server zip 失败：{e}"),
        )
    })?;
    for i in 0..zip.len() {
        let mut entry = zip
            .by_index(i)
            .map_err(|e| LekisError::new(ErrorCode::Decode, format!("读取 zip 条目失败：{e}")))?;
        if entry.is_dir() {
            continue;
        }
        let Some(name) = entry
            .enclosed_name()
            .and_then(|p| p.file_name().map(std::ffi::OsStr::to_os_string))
        else {
            continue;
        };
        let lower = name.to_string_lossy().to_ascii_lowercase();
        let needed =
            lower == "llama-server.exe" || lower == "llama-server" || lower.ends_with(".dll");
        if !needed {
            continue;
        }
        let out_path = dst_dir.join(name);
        let mut out = std::fs::File::create(&out_path)?;
        std::io::copy(&mut entry, &mut out)?;
    }
    Ok(())
}

async fn extract_tar_gz_runtime(archive_path: &Path, dst_dir: &Path) -> Result<()> {
    let status = tokio::process::Command::new("tar")
        .arg("-xzf")
        .arg(archive_path)
        .arg("-C")
        .arg(dst_dir)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .status()
        .await
        .map_err(|e| {
            LekisError::new(
                ErrorCode::Io,
                format!("调用 tar 解压 llama-server 失败：{e}"),
            )
        })?;
    if !status.success() {
        return Err(LekisError::new(
            ErrorCode::Io,
            format!(
                "tar 解压 llama-server 运行时失败（退出码 {:?}）",
                status.code()
            ),
        ));
    }
    Ok(())
}

/// 解析 Linux / Android `/proc/meminfo` 中的 `MemTotal` 并换算为 MB。
pub fn parse_proc_meminfo_mb(raw: &str) -> Option<u64> {
    for line in raw.lines() {
        if let Some(rest) = line.strip_prefix("MemTotal:") {
            let kb = rest.split_whitespace().next()?.parse::<u64>().ok()?;
            return Some(kb / 1024);
        }
    }
    None
}

/// 探测本机总内存（MB）。Linux / Android 从 `/proc/meminfo` 读取（零 `unsafe`）。
pub fn detect_system_ram_mb() -> Option<u64> {
    #[cfg(any(target_os = "linux", target_os = "android"))]
    {
        let raw = std::fs::read_to_string("/proc/meminfo").ok()?;
        parse_proc_meminfo_mb(&raw)
    }
    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    {
        None
    }
}

fn epoch_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn parses_proc_meminfo_total_mb() {
        let sample = "MemTotal:        3981312 kB\nMemFree:          512000 kB\n";
        let mb = parse_proc_meminfo_mb(sample).unwrap();
        assert_eq!(mb, 3888);
        assert!(mb < LOW_MEMORY_THRESHOLD_MB);

        let big = "MemTotal:       16384000 kB\n";
        assert_eq!(parse_proc_meminfo_mb(big), Some(16000));
        assert_eq!(parse_proc_meminfo_mb("MemFree: 100 kB\n"), None);
    }

    #[test]
    fn resolve_binary_reports_missing_explicit_path() {
        let missing = Path::new("/definitely/missing/llama-server-bin");
        let err = resolve_llama_server_binary(Some(missing), None).unwrap_err();
        assert_eq!(err.code, ErrorCode::NotFound);
    }

    #[tokio::test]
    async fn manager_starts_stopped_and_rejects_missing_model() {
        let mgr = HyMtServerManager::new();
        let st = mgr.status().await;
        assert!(!st.running);
        assert!(st.port.is_none());
        assert!(!mgr.stop().await.unwrap());

        let cfg = HyMtServerConfig::new("/definitely/missing/model.gguf");
        let err = mgr.ensure_running(&cfg).await.unwrap_err();
        assert_eq!(err.code, ErrorCode::NotFound);
    }

    #[test]
    fn resolves_nested_llama_runtime_binary_and_extracts_zip() {
        let root = std::env::temp_dir().join(format!(
            "lekis-llama-rt-test-{}",
            std::time::SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let zip_path = root.join("runtime.zip");
        let runtime_dir = root.join(LLAMA_RUNTIME_SUBDIR);
        std::fs::create_dir_all(&runtime_dir).unwrap();

        {
            let f = std::fs::File::create(&zip_path).unwrap();
            let mut w = zip::ZipWriter::new(f);
            let opts = zip::write::SimpleFileOptions::default();
            w.start_file("build/bin/llama-server.exe", opts).unwrap();
            std::io::Write::write_all(&mut w, b"bin").unwrap();
            w.start_file("build/bin/ggml.dll", opts).unwrap();
            std::io::Write::write_all(&mut w, b"dll").unwrap();
            w.start_file("build/bin/unrelated.txt", opts).unwrap();
            std::io::Write::write_all(&mut w, b"skip").unwrap();
            w.finish().unwrap();
        }

        extract_zip_runtime(&zip_path, &runtime_dir).unwrap();
        assert!(runtime_dir.join("llama-server.exe").is_file());
        assert!(runtime_dir.join("ggml.dll").is_file());
        assert!(!runtime_dir.join("unrelated.txt").exists());
        if cfg!(windows) {
            let resolved = resolve_llama_server_binary(None, Some(&root)).unwrap();
            assert_eq!(resolved, runtime_dir.join("llama-server.exe"));
        }
        let _ = std::fs::remove_dir_all(&root);
    }
}
