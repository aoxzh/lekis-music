//! Safe Tokio runtime IO bridge for dedicated OS decoder threads.
//!
//! Audio decoders (`symphonia`, `VfsMediaSource`, `HttpRangeSource`) run on dedicated OS
//! `std::thread`s outside any Tokio worker context. Calling `tokio::time::timeout(...)` or
//! `tokio::time::sleep(...)` directly on such a thread before entering `Handle::block_on` panics
//! with *"there is no reactor running"* (Issue #31).
//!
//! Every blocking bridge from a decoder OS thread into Tokio MUST go through this module so
//! timers and async combinators are always constructed *inside* `handle.block_on(async move { ... })`.

use std::future::Future;
use std::io::{Error as IoError, ErrorKind};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;
use tokio::runtime::Handle;
use tokio::time::error::Elapsed;

/// Polling cadence for cooperative cancellation while awaiting blocking I/O.
const CANCEL_POLL_INTERVAL: Duration = Duration::from_millis(25);

/// Async timeout wrapper scoped inside `io_bridge` so non-test `tokio::time::timeout` usage
/// across `lekis-playback` stays centralized and audited in a single module.
pub async fn with_timeout<F, T>(timeout: Duration, fut: F) -> std::result::Result<T, Elapsed>
where
    F: Future<Output = T>,
{
    tokio::time::timeout(timeout, fut).await
}

/// Runs `fut` on `handle` with a bounded `timeout`, ensuring `tokio::time::timeout` is always
/// instantiated *inside* the Tokio runtime context.
pub fn block_on_timeout<F, T>(
    handle: &Handle,
    timeout: Duration,
    fut: F,
) -> std::result::Result<T, Elapsed>
where
    F: Future<Output = T>,
{
    handle.block_on(async move { with_timeout(timeout, fut).await })
}

/// Runs `fut` on `handle` with a bounded `timeout` and optional cooperative cancellation flag,
/// returning `std::io::ErrorKind::TimedOut` on timeout and `ErrorKind::Interrupted` on cancel.
pub fn block_on_io_with_cancel<F, T>(
    handle: &Handle,
    timeout: Duration,
    cancel: Option<&Arc<AtomicBool>>,
    op_name: &str,
    fut: F,
) -> std::io::Result<T>
where
    F: Future<Output = T>,
{
    if cancel.is_some_and(|flag| flag.load(Ordering::Acquire)) {
        return Err(IoError::new(
            ErrorKind::Interrupted,
            format!("{op_name} cancelled"),
        ));
    }
    let cancel = cancel.cloned();
    let op = op_name.to_owned();
    handle.block_on(async move {
        let timed = tokio::time::timeout(timeout, fut);
        let Some(cancel) = cancel else {
            return timed.await.map_err(|_| {
                IoError::new(
                    ErrorKind::TimedOut,
                    format!("{op} timed out after {timeout:?}"),
                )
            });
        };
        tokio::pin!(timed);
        loop {
            tokio::select! {
                res = &mut timed => {
                    return res.map_err(|_| {
                        IoError::new(
                            ErrorKind::TimedOut,
                            format!("{op} timed out after {timeout:?}"),
                        )
                    });
                }
                _ = tokio::time::sleep(CANCEL_POLL_INTERVAL) => {
                    if cancel.load(Ordering::Acquire) {
                        return Err(IoError::new(
                            ErrorKind::Interrupted,
                            format!("{op} cancelled"),
                        ));
                    }
                }
            }
        }
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn block_on_timeout_runs_safely_on_plain_os_thread() {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .unwrap();
        let handle = rt.handle().clone();

        // Spawn a plain OS thread with NO entered Tokio runtime context (Issue #31 regression).
        let (ok_val, timed_out_err) = std::thread::spawn(move || {
            assert!(tokio::runtime::Handle::try_current().is_err());
            let ok = block_on_timeout(&handle, Duration::from_secs(1), async { 42u32 }).unwrap();
            let err = block_on_timeout(&handle, Duration::from_millis(30), async {
                tokio::time::sleep(Duration::from_secs(5)).await;
                1u32
            });
            (ok, err)
        })
        .join()
        .expect("OS thread must not panic with missing Tokio reactor");

        assert_eq!(ok_val, 42);
        assert!(timed_out_err.is_err());
    }

    #[test]
    fn block_on_io_with_cancel_exits_promptly_on_os_thread() {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .enable_all()
            .build()
            .unwrap();
        let handle = rt.handle().clone();
        let cancel = Arc::new(AtomicBool::new(false));
        let cancel_bg = cancel.clone();

        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(40));
            cancel_bg.store(true, Ordering::Release);
        });

        let err = std::thread::spawn(move || {
            assert!(tokio::runtime::Handle::try_current().is_err());
            block_on_io_with_cancel(
                &handle,
                Duration::from_secs(10),
                Some(&cancel),
                "test read",
                async {
                    tokio::time::sleep(Duration::from_secs(30)).await;
                },
            )
        })
        .join()
        .expect("OS thread must not panic")
        .expect_err("expected cooperative cancellation");

        assert_eq!(err.kind(), ErrorKind::Interrupted);
    }
}
