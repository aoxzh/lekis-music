use crate::migrations;
use crate::normalize::{norm_key, sort_key};
use lekis_types::{ErrorCode, LekisError, Result};
use rusqlite::functions::FunctionFlags;
use rusqlite::{Connection, OpenFlags};
use std::path::Path;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc;
use std::sync::{Arc, Mutex};

/// 只读连接数量（桌面/移动端并发读 2 个连接已足够，避免多连接各自持有重复页缓存）。
const READER_COUNT: usize = 2;

type WriteJob = Box<dyn FnOnce(&mut Connection) + Send>;

/// 把 rusqlite 的错误转成 [`LekisError`]。
///
/// （孤儿规则不允许在这里给 `LekisError` 实现 `From<rusqlite::Error>`，所以用扩展 trait。）
pub trait DbResultExt<T> {
    /// 转换错误。
    fn db(self) -> Result<T>;
}

impl<T> DbResultExt<T> for rusqlite::Result<T> {
    fn db(self) -> Result<T> {
        self.map_err(|e| match e {
            rusqlite::Error::QueryReturnedNoRows => LekisError::not_found("row not found"),
            other => LekisError::new(ErrorCode::Database, other.to_string()),
        })
    }
}

/// 资料库句柄。可以廉价地克隆，在多个任务之间共享。
#[derive(Clone)]
pub struct Library {
    inner: Arc<Inner>,
}

struct Inner {
    writer: mpsc::Sender<WriteJob>,
    readers: Vec<Mutex<Connection>>,
    next_reader: AtomicUsize,
}

fn configure(conn: &Connection) -> Result<()> {
    conn.execute_batch(
        "PRAGMA busy_timeout = 5000;
         PRAGMA journal_mode = WAL;
         PRAGMA synchronous = NORMAL;
         PRAGMA foreign_keys = ON;
         PRAGMA temp_store = MEMORY;
         -- Large scans write in 500-track transactions. Fewer, larger WAL
         -- checkpoints and a bounded WAL keep fsync work down without letting
         -- the sidecar files grow without limit.
         PRAGMA wal_autocheckpoint = 2000;
         PRAGMA journal_size_limit = 33554432;
         -- Bounded page cache and mmap keep hot B-tree pages fast without
         -- inflating steady-state private memory across the connection pool.
         PRAGMA cache_size = -4096;
         PRAGMA mmap_size = 16777216;",
    )
    .db()?;
    register_functions(conn)
}

/// 注册只在 SQL 里用到的 Rust 函数。
///
/// 去重 / 健康报告在 SQL 里按规范化标题、艺人、专辑聚合。SQLite 本身不认简繁和
/// Unicode 大小写，所以把 [`norm_key`] 注册成标量函数，避免把十万行拉到内存里。
/// 只读连接也要注册，否则同一个查询在写线程上能跑、在查询线程上报 "no such function"。
pub(crate) fn register_functions(conn: &Connection) -> Result<()> {
    conn.create_scalar_function(
        "lekis_norm",
        1,
        FunctionFlags::SQLITE_UTF8 | FunctionFlags::SQLITE_DETERMINISTIC,
        |ctx| {
            let value: Option<String> = ctx.get(0)?;
            Ok(value.map(|s| norm_key(&s)).unwrap_or_default())
        },
    )
    .db()?;
    conn.create_scalar_function(
        "lekis_sort_key",
        1,
        FunctionFlags::SQLITE_UTF8 | FunctionFlags::SQLITE_DETERMINISTIC,
        |ctx| {
            let value: Option<String> = ctx.get(0)?;
            Ok(value.map(|s| sort_key(&s)).unwrap_or_default())
        },
    )
    .db()?;
    conn.create_scalar_function(
        "lekis_path_track_no",
        1,
        FunctionFlags::SQLITE_UTF8 | FunctionFlags::SQLITE_DETERMINISTIC,
        |ctx| {
            let value: Option<String> = ctx.get(0)?;
            Ok(value
                .as_deref()
                .and_then(path_track_numbers)
                .map(|(_, track)| track))
        },
    )
    .db()?;
    conn.create_scalar_function(
        "lekis_path_disc_no",
        1,
        FunctionFlags::SQLITE_UTF8 | FunctionFlags::SQLITE_DETERMINISTIC,
        |ctx| {
            let value: Option<String> = ctx.get(0)?;
            Ok(value
                .as_deref()
                .and_then(path_track_numbers)
                .and_then(|(disc, _)| disc))
        },
    )
    .db()
}

/// 从文件名开头提取碟号与曲号。
///
/// `03. Song.flac` 视为曲号 3，`1-03 Song.flac` 和 `1 - 03 Song.flac`
/// 视为碟号 1、曲号 3。目录部分和扩展名不会参与判断。
fn path_track_numbers(path: &str) -> Option<(Option<i64>, i64)> {
    let name = path.rsplit(['/', '\\']).next()?.trim();
    let stem = name.rsplit_once('.').map_or(name, |(stem, _)| stem).trim();
    let (first, rest) = leading_number(stem)?;
    let separator = rest.trim_start();
    let has_disc_separator = separator.starts_with(['-', '_']);
    let after_separator = separator.trim_start_matches(['.', ' ', '-', '_']);
    if has_disc_separator {
        if let Some((track, _)) = leading_number(after_separator) {
            return Some((Some(first), track));
        }
    }
    Some((None, first))
}

fn leading_number(value: &str) -> Option<(i64, &str)> {
    let end = value
        .char_indices()
        .take_while(|(_, c)| c.is_ascii_digit())
        .last()
        .map(|(idx, c)| idx + c.len_utf8())?;
    let number = value[..end].parse().ok()?;
    Some((number, &value[end..]))
}

impl Library {
    /// 打开（不存在就创建）数据库，并执行迁移。
    pub fn open(path: &Path) -> Result<Self> {
        let mut writer = Connection::open(path).db()?;
        configure(&writer)?;
        let migrated = migrations::run(&mut writer)?;
        if migrated {
            // Refresh planner statistics only after this launch actually changed
            // the schema. Running ANALYZE on every open added startup work even
            // when the database was already up to date.
            writer.execute_batch("PRAGMA optimize;").db()?;
        }

        let readers = (0..READER_COUNT)
            .map(|_| {
                let conn = Connection::open_with_flags(
                    path,
                    OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
                )
                .db()?;
                conn.execute_batch(
                    "PRAGMA busy_timeout = 5000;
                     PRAGMA query_only = ON;
                     PRAGMA cache_size = -2048;
                     PRAGMA mmap_size = 16777216;",
                )
                .db()?;
                register_functions(&conn)?;
                Ok(Mutex::new(conn))
            })
            .collect::<Result<Vec<_>>>()?;

        let (tx, rx) = mpsc::channel::<WriteJob>();
        std::thread::Builder::new()
            .name("lekis-db-writer".into())
            .spawn(move || {
                let mut conn = writer;
                for job in rx {
                    job(&mut conn);
                }
                tracing::debug!(target: "library", "writer thread exiting");
            })?;

        Ok(Self {
            inner: Arc::new(Inner {
                writer: tx,
                readers,
                next_reader: AtomicUsize::new(0),
            }),
        })
    }

    /// 在写线程上执行 `f`。需要事务时在 `f` 里自己开 `conn.transaction()`。
    pub async fn write<F, R>(&self, f: F) -> Result<R>
    where
        F: FnOnce(&mut Connection) -> Result<R> + Send + 'static,
        R: Send + 'static,
    {
        let (tx, rx) = tokio::sync::oneshot::channel();
        let job: WriteJob = Box::new(move |conn| {
            let _ = tx.send(f(conn));
        });
        self.inner
            .writer
            .send(job)
            .map_err(|_| LekisError::new(ErrorCode::Database, "database writer has stopped"))?;
        rx.await
            .map_err(|_| LekisError::new(ErrorCode::Database, "database writer dropped the job"))?
    }

    /// 在只读连接上执行查询。
    ///
    /// 先以轮转起点逐个尝试 `try_lock`，避开正在跑慢查询（如 FTS / 健康统计）的连接，
    /// 消除固定轮转导致的队头阻塞；仅在全部只读连接都繁忙时回退到阻塞锁。
    pub async fn read<F, R>(&self, f: F) -> Result<R>
    where
        F: FnOnce(&Connection) -> Result<R> + Send + 'static,
        R: Send + 'static,
    {
        let inner = self.inner.clone();
        tokio::task::spawn_blocking(move || {
            let count = inner.readers.len();
            let start = inner.next_reader.fetch_add(1, Ordering::Relaxed) % count;
            for offset in 0..count {
                let idx = (start + offset) % count;
                match inner.readers[idx].try_lock() {
                    Ok(conn) => return f(&conn),
                    Err(std::sync::TryLockError::WouldBlock) => continue,
                    Err(std::sync::TryLockError::Poisoned(_)) => {
                        return Err(LekisError::internal("reader connection mutex poisoned"));
                    }
                }
            }
            let conn = inner.readers[start]
                .lock()
                .map_err(|_| LekisError::internal("reader connection mutex poisoned"))?;
            f(&conn)
        })
        .await
        .map_err(|e| LekisError::internal(format!("reader task failed: {e}")))?
    }
}

#[cfg(test)]
pub(crate) mod test_util {
    use super::*;

    /// 在临时目录创建一个新数据库。
    pub fn temp_library(name: &str) -> Result<Library> {
        let dir =
            std::env::temp_dir().join(format!("lekis-library-test-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir)?;
        Library::open(&dir.join("library.sqlite"))
    }
}

#[cfg(test)]
mod tests {
    use super::test_util::temp_library;
    use super::*;

    #[tokio::test]
    async fn migrations_apply_and_reads_work() -> Result<()> {
        let lib = temp_library("migrate")?;
        let n: i64 = lib
            .read(|c| {
                c.query_row("SELECT COUNT(*) FROM track", [], |r| r.get(0))
                    .db()
            })
            .await?;
        assert_eq!(n, 0);
        Ok(())
    }

    #[tokio::test]
    async fn try_lock_avoids_head_of_line_blocking_behind_busy_reader() -> Result<()> {
        let lib = temp_library("reader-try-lock")?;
        // 在后台阻塞线程里占住 0 号只读连接，验证后续多次并发读（即使轮转命中 0 号）都能立刻绕行 1 号连接。
        let (locked_tx, locked_rx) = std::sync::mpsc::channel();
        let (release_tx, release_rx) = std::sync::mpsc::channel();
        let inner = lib.inner.clone();
        let holder = std::thread::spawn(move || {
            if let Ok(_guard) = inner.readers[0].lock() {
                let _ = locked_tx.send(());
                let _ = release_rx.recv();
            }
        });
        locked_rx
            .recv()
            .map_err(|_| LekisError::internal("holder failed to lock reader 0"))?;

        for _ in 0..6 {
            let fut = lib.read(|c| c.query_row("SELECT 42", [], |r| r.get::<_, i64>(0)).db());
            let got = tokio::time::timeout(std::time::Duration::from_millis(500), fut)
                .await
                .map_err(|_| LekisError::internal("reader blocked on busy connection"))??;
            assert_eq!(got, 42);
        }
        let _ = release_tx.send(());
        let _ = holder.join();
        Ok(())
    }
}
