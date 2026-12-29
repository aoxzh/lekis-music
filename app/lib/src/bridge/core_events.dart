// Core event stream exposed to the widget tree via Riverpod.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lekis/src/bridge/core_api.dart';
import 'package:lekis/src/bridge/dto.dart';

/// The one subscription to the core's event stream for this process.
/// Created lazily on first access and never cancelled, so late listeners
/// share it instead of opening a second Rust sink.
final Stream<CoreEventDto> coreEventStream = coreEvents().asBroadcastStream();

/// Where [coreEventsProvider] reads events from. Tests override this with
/// `const Stream.empty()` (or a controller) so they never touch the core.
final coreEventSourceProvider = Provider<Stream<CoreEventDto>>(
  (ref) => coreEventStream,
);

/// Latest core event (playback, progress, scans, library changes, ...).
///
/// Widgets usually `ref.listen` to this and react to the variants they care
/// about, e.g. `CoreEventDto_LibraryChanged`.
///
/// Every event notifies listeners, even one equal to the previous event:
/// events are things that happened, not state. (Riverpod would otherwise drop
/// the second of two identical `LibraryChanged(catalog)` events, e.g. changing
/// a cover and then undoing it, and the UI would show stale data.)
final coreEventsProvider =
    StreamNotifierProvider<CoreEventsNotifier, CoreEventDto>(
      CoreEventsNotifier.new,
    );

class CoreEventsNotifier extends StreamNotifier<CoreEventDto> {
  @override
  Stream<CoreEventDto> build() => ref.watch(coreEventSourceProvider);

  @override
  bool updateShouldNotify(
    AsyncValue<CoreEventDto> previous,
    AsyncValue<CoreEventDto> next,
  ) => true;
}

/// Monotonic revision counter for a single [LibraryScopeDto].
///
/// Isolates hundreds of cached library / artwork / playlist / source providers
/// from high-frequency [CoreEventDto_PositionTick] events while guaranteeing
/// back-to-back identical `LibraryChanged` events still notify listeners.
class _LibraryScopeRevisionNotifier extends Notifier<int> {
  _LibraryScopeRevisionNotifier(this._scope);

  final LibraryScopeDto _scope;

  @override
  int build() {
    ref.listen<AsyncValue<CoreEventDto>>(coreEventsProvider, (_, next) {
      final event = next.value;
      if (event is CoreEventDto_LibraryChanged && event.scope == _scope) {
        state++;
      }
    });
    return 0;
  }
}

final catalogRevisionProvider = NotifierProvider<Notifier<int>, int>(
  () => _LibraryScopeRevisionNotifier(LibraryScopeDto.catalog),
);

/// Leading + trailing throttled catalog revision for cached artwork / browse
/// providers.
///
/// Single edits (e.g. changing a cover) fire immediately on the leading edge,
/// while rapid scan/enrichment bursts (`LibraryChanged(Catalog)` every few
/// covers) coalesce to at most one invalidation per [_window] to prevent
/// provider thundering herds.
class _ThrottledCatalogRevisionNotifier extends Notifier<int> {
  static const Duration _window = Duration(milliseconds: 250);

  Timer? _cooldown;
  bool _pendingTrailing = false;

  @override
  int build() {
    ref.onDispose(() {
      _cooldown?.cancel();
      _cooldown = null;
      _pendingTrailing = false;
    });
    ref.listen<int>(catalogRevisionProvider, (_, _) {
      if (_cooldown == null) {
        state++;
        _cooldown = Timer(_window, _onCooldownDone);
      } else {
        _pendingTrailing = true;
      }
    });
    return 0;
  }

  void _onCooldownDone() {
    _cooldown = null;
    if (!ref.mounted) return;
    if (_pendingTrailing) {
      _pendingTrailing = false;
      state++;
      _cooldown = Timer(_window, _onCooldownDone);
    }
  }
}

final debouncedCatalogRevisionProvider = NotifierProvider<Notifier<int>, int>(
  _ThrottledCatalogRevisionNotifier.new,
);

final userStateRevisionProvider = NotifierProvider<Notifier<int>, int>(
  () => _LibraryScopeRevisionNotifier(LibraryScopeDto.userState),
);

final sourcesRevisionProvider = NotifierProvider<Notifier<int>, int>(
  () => _LibraryScopeRevisionNotifier(LibraryScopeDto.sources),
);

final playlistsRevisionProvider = NotifierProvider<Notifier<int>, int>(
  () => _LibraryScopeRevisionNotifier(LibraryScopeDto.playlists),
);

/// Event paired with a monotonic sequence number so listeners never miss
/// identical consecutive events and never wake on unrelated event variants.
typedef SequencedCoreEvent = ({int seq, CoreEventDto? event});

class _FilteredCoreEventNotifier extends Notifier<SequencedCoreEvent> {
  _FilteredCoreEventNotifier(this._matches);

  final bool Function(CoreEventDto event) _matches;

  @override
  SequencedCoreEvent build() {
    ref.listen<AsyncValue<CoreEventDto>>(coreEventsProvider, (_, next) {
      final event = next.value;
      if (event != null && _matches(event)) {
        state = (seq: state.seq + 1, event: event);
      }
    });
    return (seq: 0, event: null);
  }
}

bool _isScanOrSourceEvent(CoreEventDto event) => switch (event) {
  CoreEventDto_ScanProgress() ||
  CoreEventDto_ScanFinished() ||
  CoreEventDto_ScanFailed() ||
  CoreEventDto_SourceReachability() => true,
  CoreEventDto_LibraryChanged(:final scope) => scope == LibraryScopeDto.sources,
  _ => false,
};

bool _isPlaybackControlEvent(CoreEventDto event) => switch (event) {
  CoreEventDto_PlaybackChanged() ||
  CoreEventDto_QueueChanged() ||
  CoreEventDto_PlaybackOptionsChanged() ||
  CoreEventDto_TrackSkipped() => true,
  _ => false,
};

bool _isOfflineDownloadEvent(CoreEventDto event) => switch (event) {
  CoreEventDto_OfflineProgress() ||
  CoreEventDto_OfflineChanged() ||
  CoreEventDto_OfflineRemoved() => true,
  _ => false,
};

/// Scan & source lifecycle events only (ignores high-frequency position ticks).
final scanCoreEventProvider =
    NotifierProvider<Notifier<SequencedCoreEvent>, SequencedCoreEvent>(
      () => _FilteredCoreEventNotifier(_isScanOrSourceEvent),
    );

/// Coarse playback/queue events only (ignores high-frequency position ticks).
final playbackCoreEventProvider =
    NotifierProvider<Notifier<SequencedCoreEvent>, SequencedCoreEvent>(
      () => _FilteredCoreEventNotifier(_isPlaybackControlEvent),
    );

/// Offline download events only (ignores high-frequency position ticks).
final offlineCoreEventProvider =
    NotifierProvider<Notifier<SequencedCoreEvent>, SequencedCoreEvent>(
      () => _FilteredCoreEventNotifier(_isOfflineDownloadEvent),
    );
