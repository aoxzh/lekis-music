//! 本地离线 `HY-MT 1.8B`（`llama-server`）子进程生命周期与空闲自动卸载管理（阶段 C1）。
//!
//! 设计要点：
//! - 仅在用户选择本地离线模型并触发翻译时按需拉起 `llama-server`，不常驻后台耗电；
//! - 绑定 `127.0.0.1:<随机空闲端口>`（禁用 Web UI），通过 OpenAI 兼容 `/v1/chat/completions` 调用；
//! - 每次调用刷新最近活跃时间，后台回收任务在空闲超过 `idle_unload_secs`（默认 300 秒）后自动终止进程释放内存；
//! - 读取系统总内存（Linux / Android `/proc/meminfo`），低于 [`LOW_MEMORY_THRESHOLD_MB`]（4 GB）时向 UI 返回低内存预警。

use lekis_types::{ErrorCode, LekisError, Result};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex as StdMutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::sync::Mutex;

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

/// 管理单个按需拉起、空闲自动卸载的本地 `llama-server` 进程。
#[derive(Clone, Default)]
pub struct HyMtServerManager {
    state: Arc<Mutex<Option<RunningServer>>>,
    /// 同步侧 PID 记录，供非 async `Drop` 尽最大努力中止子进程。
    active_pid: Arc<StdMutex<Option<u32>>>,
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

        let mut guard = self.state.lock().await;
        if let Some(existing) = guard.as_mut() {
            let alive = existing.child.try_wait().ok().flatten().is_none();
            if alive && existing.model_path == config.model_path {
                existing
                    .last_used_epoch
                    .store(epoch_secs(), Ordering::Release);
                return Ok(format!("http://127.0.0.1:{}/v1", existing.port));
            }
            if let Some(old) = guard.take() {
                shutdown_running(old, &self.active_pid).await;
            }
        }

        let models_dir = config.model_path.parent();
        let binary = resolve_llama_server_binary(config.binary_path.as_deref(), models_dir)?;
        let port = pick_loopback_port()?;
        let ctx_size = config.ctx_size.clamp(512, 16_384);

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
            .stderr(std::process::Stdio::null())
            .kill_on_drop(true);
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
        if let Ok(mut slot) = self.active_pid.lock() {
            *slot = pid;
        }

        if let Err(err) = wait_for_health(&mut child, port, Duration::from_secs(45)).await {
            let _ = child.kill().await;
            let _ = child.wait().await;
            if let Ok(mut slot) = self.active_pid.lock() {
                *slot = None;
            }
            return Err(err);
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
                        tracing::info!(
                            target: "enrich::hymt",
                            port = srv.port,
                            idle_secs = idle,
                            "unloading idle local HY-MT llama-server to reclaim memory"
                        );
                        let _ = srv.child.kill().await;
                        let _ = srv.child.wait().await;
                        if let Ok(mut slot) = pid_ref.lock() {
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
        let mut guard = self.state.lock().await;
        let Some(old) = guard.take() else {
            return Ok(false);
        };
        shutdown_running(old, &self.active_pid).await;
        Ok(true)
    }

    /// 同步尽最大努力关闭（用于 `LekisCore::drop`）。
    pub fn stop_best_effort(&self) {
        if let Ok(mut guard) = self.state.try_lock() {
            if let Some(mut old) = guard.take() {
                old.reaper.abort();
                let _ = old.child.start_kill();
            }
        }
        if let Ok(mut slot) = self.active_pid.lock() {
            *slot = None;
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
                if let Ok(mut slot) = self.active_pid.lock() {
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

async fn wait_for_health(
    child: &mut tokio::process::Child,
    port: u16,
    timeout: Duration,
) -> Result<()> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(2))
        .build()
        .map_err(|e| LekisError::internal(format!("创建健康检查客户端失败：{e}")))?;
    let url = format!("http://127.0.0.1:{port}/health");
    let deadline = Instant::now() + timeout;
    loop {
        if let Ok(Some(status)) = child.try_wait() {
            return Err(LekisError::new(
                ErrorCode::Io,
                format!("llama-server 启动后提前退出（退出码 {:?}）", status.code()),
            ));
        }
        if let Ok(resp) = client.get(&url).send().await {
            if resp.status().is_success() {
                return Ok(());
            }
        }
        if Instant::now() >= deadline {
            return Err(LekisError::new(
                ErrorCode::Network,
                format!("等待本地 llama-server 就绪超时（{}s）", timeout.as_secs()),
            ));
        }
        tokio::time::sleep(Duration::from_millis(250)).await;
    }
}

/// 按顺序定位 `llama-server` 可执行文件：显式配置 → 模型目录 → 当前程序目录 → `PATH`。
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
}
