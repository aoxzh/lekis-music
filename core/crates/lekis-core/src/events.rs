//! 事件总线：把核心事件分发给所有监听者。

use lekis_library::Library;
use lekis_playback::{PlaybackSnapshot, SkippedTrackNotice};
use lekis_types::CoreEvent;
use std::sync::{Arc, RwLock};
use tokio::sync::{broadcast, watch};

/// 事件监听者。**回调在核心线程上触发**，实现方要自己切回 UI 线程，并且不能阻塞。
pub trait EventListener: Send + Sync {
    /// 收到事件。
    fn on_event(&self, event: CoreEvent);

    /// 投递事件并返回监听者是否仍存活；返回 `false` 时事件总线会自动清理该监听者。
    fn try_on_event(&self, event: CoreEvent) -> bool {
        self.on_event(event);
        true
    }
}

/// 事件总线。
#[derive(Clone, Default)]
pub(crate) struct EventBus {
    listeners: Arc<RwLock<Vec<Arc<dyn EventListener>>>>,
}

impl EventBus {
    pub(crate) fn add(&self, listener: Arc<dyn EventListener>) {
        if let Ok(mut l) = self.listeners.write() {
            l.push(listener);
        }
    }

    pub(crate) fn emit(&self, event: CoreEvent) {
        let listeners = match self.listeners.read() {
            Ok(l) => l.clone(),
            Err(_) => return,
        };
        let mut dead = Vec::new();
        for l in &listeners {
            if !l.try_on_event(event.clone()) {
                dead.push(Arc::clone(l));
            }
        }
        if !dead.is_empty() {
            if let Ok(mut list) = self.listeners.write() {
                list.retain(|existing| !dead.iter().any(|d| Arc::ptr_eq(existing, d)));
            }
        }
    }
}

/// 把播放引擎的快照变化转成事件。
pub(crate) async fn forward_playback(mut rx: watch::Receiver<PlaybackSnapshot>, bus: EventBus) {
    let mut last = rx.borrow().clone();
    while rx.changed().await.is_ok() {
        let snap = rx.borrow_and_update().clone();
        if snap.state != last.state
            || snap.track_id != last.track_id
            || snap.duration_ms != last.duration_ms
        {
            bus.emit(CoreEvent::PlaybackChanged {
                state: snap.state,
                track_id: snap.track_id,
                position_ms: snap.position_ms,
                duration_ms: snap.duration_ms,
            });
        } else if snap.position_ms != last.position_ms {
            bus.emit(CoreEvent::PositionTick {
                position_ms: snap.position_ms,
                buffered_ms: 0,
            });
        }
        if snap.repeat != last.repeat
            || snap.shuffle != last.shuffle
            || snap.volume != last.volume
            || snap.gapless != last.gapless
        {
            bus.emit(CoreEvent::PlaybackOptionsChanged {
                repeat: snap.repeat,
                shuffle: snap.shuffle,
                volume: snap.volume,
                gapless: snap.gapless,
            });
        }
        if snap.queue_len != last.queue_len
            || snap.queue_index != last.queue_index
            || snap.queue_version != last.queue_version
        {
            bus.emit(CoreEvent::QueueChanged {
                length: snap.queue_len,
                current_index: snap.queue_index,
            });
        }
        last = snap;
    }
}

/// 把播放引擎的自动跳过通知补全曲目标题后转成 [`CoreEvent::TrackSkipped`]。
pub(crate) async fn forward_skipped_tracks(
    mut rx: broadcast::Receiver<SkippedTrackNotice>,
    library: Library,
    bus: EventBus,
) {
    loop {
        match rx.recv().await {
            Ok(notice) => {
                let title = library
                    .get_track(notice.track_id)
                    .await
                    .map(|t| t.title)
                    .unwrap_or_default();
                bus.emit(CoreEvent::TrackSkipped {
                    track_id: notice.track_id,
                    title,
                    reason: notice.reason,
                });
            }
            Err(broadcast::error::RecvError::Lagged(skipped)) => {
                tracing::debug!(
                    target: "playback",
                    skipped,
                    "skipped-track event forwarder lagged"
                );
            }
            Err(broadcast::error::RecvError::Closed) => break,
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use lekis_types::{PlaybackState, TrackId};
    use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
    use std::sync::Mutex;

    struct ToggleListener {
        alive: AtomicBool,
        calls: AtomicUsize,
    }

    impl EventListener for ToggleListener {
        fn on_event(&self, _event: CoreEvent) {
            self.calls.fetch_add(1, Ordering::Relaxed);
        }

        fn try_on_event(&self, _event: CoreEvent) -> bool {
            self.calls.fetch_add(1, Ordering::Relaxed);
            self.alive.load(Ordering::Acquire)
        }
    }

    #[test]
    fn event_bus_prunes_closed_listeners_on_emit() {
        let bus = EventBus::default();
        let dead = Arc::new(ToggleListener {
            alive: AtomicBool::new(false),
            calls: AtomicUsize::new(0),
        });
        let live = Arc::new(ToggleListener {
            alive: AtomicBool::new(true),
            calls: AtomicUsize::new(0),
        });
        bus.add(dead.clone());
        bus.add(live.clone());

        bus.emit(CoreEvent::PositionTick {
            position_ms: 100,
            buffered_ms: 0,
        });
        bus.emit(CoreEvent::PositionTick {
            position_ms: 200,
            buffered_ms: 0,
        });

        assert_eq!(dead.calls.load(Ordering::Relaxed), 1);
        assert_eq!(live.calls.load(Ordering::Relaxed), 2);
        assert_eq!(bus.listeners.read().unwrap().len(), 1);
    }

    #[tokio::test]
    async fn forward_playback_emits_playback_changed_on_duration_only_update() {
        let initial = PlaybackSnapshot {
            state: PlaybackState::Playing,
            track_id: Some(TrackId(7)),
            position_ms: 1_000,
            duration_ms: 0,
            ..Default::default()
        };
        let (tx, rx) = watch::channel(initial.clone());
        let bus = EventBus::default();
        let notify = Arc::new(tokio::sync::Notify::new());
        struct NotifyCollector {
            events: Mutex<Vec<CoreEvent>>,
            notify: Arc<tokio::sync::Notify>,
        }
        impl EventListener for NotifyCollector {
            fn on_event(&self, event: CoreEvent) {
                self.events.lock().unwrap().push(event);
                self.notify.notify_one();
            }
        }
        let collector = Arc::new(NotifyCollector {
            events: Mutex::new(Vec::new()),
            notify: notify.clone(),
        });
        bus.add(collector.clone());

        let task = tokio::spawn(forward_playback(rx, bus));
        // 让转发任务先完成初始 `rx.borrow()` 并进入 `rx.changed().await`。
        tokio::task::yield_now().await;

        let mut updated = initial;
        updated.duration_ms = 245_000;
        tx.send(updated).unwrap();
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), notify.notified()).await;
        drop(tx);
        let _ = task.await;

        let events = collector.events.lock().unwrap();
        assert!(
            events.iter().any(|e| matches!(
                e,
                CoreEvent::PlaybackChanged {
                    track_id: Some(TrackId(7)),
                    duration_ms: 245_000,
                    ..
                }
            )),
            "expected PlaybackChanged with updated duration_ms, got: {events:?}"
        );
    }
}
