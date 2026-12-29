// Track-level library actions: loved / rating, with optimistic overrides.
//
// The core emits a `LibraryChanged` event after a successful write, but the
// round-trip through the event stream is fast enough that a row would visibly
// lag behind the tap. These providers keep the pressed state locally and roll
// it back if the bridge call fails.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/api/error.dart';

bool _hasCoreEventSource(Ref ref) {
  try {
    ref.read(coreEventSourceProvider);
    return true;
  } catch (_) {
    return false;
  }
}

class LovedOverridesController extends Notifier<Map<int, bool>> {
  final Map<int, int> _inFlightTokens = <int, int>{};
  int _nextToken = 0;

  @override
  Map<int, bool> build() {
    _inFlightTokens.clear();
    if (_hasCoreEventSource(ref)) {
      ref.listen<AsyncValue<CoreEventDto>>(coreEventsProvider, (_, next) {
        final event = next.value;
        // Do NOT prune on `userState`: `core.setLoved` itself emits `userState`,
        // while views like Player Bar / Songs / Queue deliberately keep stale
        // `initialLoved` until a catalog refresh or external sync applies updates.
        if (event is CoreEventDto_LibraryChanged &&
            event.scope == LibraryScopeDto.catalog) {
          pruneSettled();
        }
      });
    }
    return const {};
  }

  /// Drops settled overrides while preserving any in-flight mutations.
  void pruneSettled() {
    if (state.isEmpty) return;
    final next = <int, bool>{
      for (final entry in state.entries)
        if (_inFlightTokens.containsKey(entry.key)) entry.key: entry.value,
    };
    if (next.length != state.length) {
      state = next;
    }
  }

  /// 先改 UI，桥接调用失败时仅回滚该曲目，避免并发批量写入互相覆盖。返回是否成功。
  Future<bool> set(int trackId, bool loved) async {
    final hadBefore = state.containsKey(trackId);
    final beforeValue = state[trackId];
    final token = ++_nextToken;
    _inFlightTokens[trackId] = token;
    state = {...state, trackId: loved};
    try {
      await core.setLoved(trackId: trackId, loved: loved);
      if (_inFlightTokens[trackId] == token) {
        _inFlightTokens.remove(trackId);
      }
      return true;
    } catch (e) {
      if (_inFlightTokens[trackId] == token) {
        _inFlightTokens.remove(trackId);
        if (ref.mounted) {
          final reverted = Map<int, bool>.of(state);
          if (hadBefore) {
            reverted[trackId] = beforeValue!;
          } else {
            reverted.remove(trackId);
          }
          state = reverted;
        }
      }
      debugPrint('setLoved($trackId, $loved) failed: $e');
      return false;
    }
  }
}

final lovedOverridesProvider =
    NotifierProvider<LovedOverridesController, Map<int, bool>>(
      LovedOverridesController.new,
    );

class RatingOverridesController extends Notifier<Map<int, int?>> {
  final Map<int, int> _inFlightTokens = <int, int>{};
  int _nextToken = 0;

  @override
  Map<int, int?> build() {
    _inFlightTokens.clear();
    if (_hasCoreEventSource(ref)) {
      ref.listen<AsyncValue<CoreEventDto>>(coreEventsProvider, (_, next) {
        final event = next.value;
        // Do NOT prune on `userState`: `core.setRating` itself emits `userState`,
        // while views keep cached `track.rating` until a catalog reload or sync.
        if (event is CoreEventDto_LibraryChanged &&
            event.scope == LibraryScopeDto.catalog) {
          pruneSettled();
        }
      });
    }
    return const {};
  }

  /// Drops settled overrides while preserving any in-flight mutations.
  void pruneSettled() {
    if (state.isEmpty) return;
    final next = <int, int?>{
      for (final entry in state.entries)
        if (_inFlightTokens.containsKey(entry.key)) entry.key: entry.value,
    };
    if (next.length != state.length) {
      state = next;
    }
  }

  /// 0 / null 表示清除评分。失败时仅回滚该曲目，避免并发写入互相覆盖。
  Future<bool> set(int trackId, int? rating) async {
    final hadBefore = state.containsKey(trackId);
    final beforeValue = state[trackId];
    final token = ++_nextToken;
    _inFlightTokens[trackId] = token;
    state = {...state, trackId: rating};
    try {
      await core.setRating(trackId: trackId, rating: rating ?? 0);
      if (_inFlightTokens[trackId] == token) {
        _inFlightTokens.remove(trackId);
      }
      return true;
    } catch (e) {
      if (_inFlightTokens[trackId] == token) {
        _inFlightTokens.remove(trackId);
        if (ref.mounted) {
          final reverted = Map<int, int?>.of(state);
          if (hadBefore) {
            reverted[trackId] = beforeValue;
          } else {
            reverted.remove(trackId);
          }
          state = reverted;
        }
      }
      debugPrint('setRating($trackId, $rating) failed: $e');
      return false;
    }
  }
}

final ratingOverridesProvider =
    NotifierProvider<RatingOverridesController, Map<int, int?>>(
      RatingOverridesController.new,
    );

/// 评分：本地乐观值优先，否则用服务端返回的 `TrackDto.rating`。
int? ratingOf(WidgetRef ref, int trackId, int? serverRating) {
  final overrides = ref.watch(ratingOverridesProvider);
  return overrides.containsKey(trackId) ? overrides[trackId] : serverRating;
}

/// Commands used by row / Now Playing widgets.
class LibraryActions {
  LibraryActions(this._ref);
  final Ref _ref;

  Future<bool> setLoved(int trackId, bool loved) =>
      _ref.read(lovedOverridesProvider.notifier).set(trackId, loved);

  Future<bool> setRating(int trackId, int? rating) =>
      _ref.read(ratingOverridesProvider.notifier).set(trackId, rating);
}

final libraryActionsProvider = Provider<LibraryActions>(LibraryActions.new);

/// 把桥接层的错误转成一句能给用户看的短提示。
String describeCoreError(Object error) {
  if (error is CoreError) return error.detail;
  return '$error';
}
