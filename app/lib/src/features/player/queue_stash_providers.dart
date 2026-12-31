// Riverpod providers, gateway, and user-facing actions for Named Queue
// Sessions / Queue Stash (Issue #33).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show LekisRefX;
import 'package:lekis/src/features/library/widgets/track_tile.dart'
    show formatDuration;
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:material_ui/material_ui.dart';

/// Thin FFI boundary for queue stash operations.
///
/// Overridable via [queueStashGatewayProvider] so widget and unit tests can
/// exercise the full provider/action lifecycle without an initialized core.
class QueueStashGateway {
  const QueueStashGateway();

  int? activeQueueStashId() => core.activeQueueStashId();

  Future<List<QueueStashSummaryDto>> listQueueStashes() =>
      core.listQueueStashes();

  Future<QueueStashSummaryDto> stashCurrentQueue({
    required String name,
    int? overwriteId,
  }) => core.stashCurrentQueue(name: name, overwriteId: overwriteId);

  Future<SwitchQueueStashResultDto> switchQueueStash({
    required int id,
    required bool autoPlay,
    String? stashCurrentAs,
  }) => core.switchQueueStash(
    id: id,
    autoPlay: autoPlay,
    stashCurrentAs: stashCurrentAs,
  );

  Future<QueueStashSummaryDto> stashLastReplacedQueue({required String name}) =>
      core.stashLastReplacedQueue(name: name);

  Future<QueueStashSummaryDto?> startNewQueue({String? stashCurrentAs}) =>
      core.startNewQueue(stashCurrentAs: stashCurrentAs);

  Future<QueueStashSummaryDto> renameQueueStash({
    required int id,
    required String name,
  }) => core.renameQueueStash(id: id, name: name);

  Future<void> deleteQueueStash({required int id}) =>
      core.deleteQueueStash(id: id);
}

final queueStashGatewayProvider = Provider<QueueStashGateway>(
  (_) => const QueueStashGateway(),
);

/// Matches `MAX_QUEUE_STASHES` in `lekis-library`.
const int maxQueueStashes = 100;

/// Matches `MAX_QUEUE_STASH_NAME_CHARS` in `lekis-library`.
const int maxQueueStashNameChars = 120;

/// ID of the queue stash currently being switched to, or `null` when idle.
class QueueStashSwitchingId extends Notifier<int?> {
  @override
  int? build() => null;

  void set(int? id) => state = id;
}

final queueStashSwitchingIdProvider =
    NotifierProvider<QueueStashSwitchingId, int?>(QueueStashSwitchingId.new);

/// Monotonic revision bumped whenever queue stashes are created, switched,
/// updated, renamed, deleted, or explicitly refreshed.
class QueueStashesRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final queueStashesRevisionProvider =
    NotifierProvider<QueueStashesRevision, int>(QueueStashesRevision.new);

/// Saved named queue sessions ordered by most recently used.
///
/// Catches uninitialized-core errors and falls back to `const []` so isolated
/// widget tests for `HomePage`, `QueuePanel`, and `QueueView` never fail.
final queueStashesProvider = FutureProvider<List<QueueStashSummaryDto>>((
  ref,
) async {
  ref.watch(queueStashesRevisionProvider);
  ref.invalidateOnCatalogChange();
  ref.watch(playbackProvider.select((s) => s.queueVersion));
  final gateway = ref.watch(queueStashGatewayProvider);
  try {
    return await gateway.listQueueStashes();
  } catch (e) {
    debugPrint('listQueueStashes failed: $e');
    return const [];
  }
});

/// ID of the queue stash currently bound to active playback, or `null` when
/// the current queue is unsaved / unbound.
final activeQueueStashIdProvider = Provider<int?>((ref) {
  ref.watch(queueStashesRevisionProvider);
  ref.watch(playbackProvider.select((s) => s.queueVersion));
  final gateway = ref.watch(queueStashGatewayProvider);
  try {
    return gateway.activeQueueStashId();
  } catch (_) {
    final stashes = ref.watch(queueStashesProvider).value;
    if (stashes == null) return null;
    for (final stash in stashes) {
      if (stash.isActive) return stash.id;
    }
    return null;
  }
});

/// Summary of the currently active queue stash, if any.
final activeQueueStashProvider = Provider<QueueStashSummaryDto?>((ref) {
  final activeId = ref.watch(activeQueueStashIdProvider);
  if (activeId == null) return null;
  final stashes = ref.watch(queueStashesProvider).value;
  if (stashes == null) return null;
  for (final stash in stashes) {
    if (stash.id == activeId) return stash;
  }
  return null;
});

/// Formats a compact timestamp-based default session name (e.g. `Queue 05-12 21:30`).
String formatTimestampStashName(String prefix, DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '$prefix ${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

/// Smart default name for saving the current queue:
/// current album title -> current track title -> timestamp.
String suggestQueueStashName({
  String? albumTitle,
  String? trackTitle,
  required String fallbackPrefix,
  DateTime? now,
}) {
  final album = albumTitle?.trim() ?? '';
  if (album.isNotEmpty) return album;
  final title = trackTitle?.trim() ?? '';
  if (title.isNotEmpty) return title;
  return formatTimestampStashName(fallbackPrefix, now ?? DateTime.now());
}

/// Normalized track progress `0.0..1.0` for a queue stash summary.
double queueStashProgress(QueueStashSummaryDto stash) {
  final durationMs = stash.currentTrackDurationMs.toInt();
  if (durationMs <= 0) return 0.0;
  return (stash.positionMs.toInt() / durationMs).clamp(0.0, 1.0);
}

/// Compact `#index/total · mm:ss` bookmark summary for a queue stash.
String queueStashMetaLine(QueueStashSummaryDto stash) {
  if (stash.trackCount <= 0) return '';
  final displayIndex = stash.currentIndex.clamp(0, stash.trackCount - 1) + 1;
  final pos = formatDuration(stash.positionMs.toInt());
  return '#$displayIndex/${stash.trackCount} · $pos';
}

/// Micro icon for a stash's shuffle mode (`null` when shuffle is off).
IconData? queueStashShuffleIcon(ShuffleModeDto mode) => switch (mode) {
  ShuffleModeDto.off => null,
  ShuffleModeDto.smart => Icons.auto_awesome_rounded,
  ShuffleModeDto.random => Icons.shuffle_rounded,
};

/// Micro icon for a stash's repeat mode (`null` when repeat is off).
IconData? queueStashRepeatIcon(RepeatModeDto mode) => switch (mode) {
  RepeatModeDto.off => null,
  RepeatModeDto.all => Icons.repeat_rounded,
  RepeatModeDto.one => Icons.repeat_one_rounded,
};

/// Maps a queue stash error into a localized user-facing message without
/// exposing raw backend error strings across locales.
String formatQueueStashError(Object error, AppLocalizations arb) {
  if (error is CoreError) {
    final detail = error.detail;
    final lower = detail.toLowerCase();
    switch (error.kind) {
      case ErrorKind.unsupported:
        return arb.queueStashUnsupportedTracks;
      case ErrorKind.notFound:
        if (detail.contains('上一次') ||
            lower.contains('last_replaced') ||
            lower.contains('previous')) {
          return arb.queueStashErrNoPreviousQueue;
        }
        return arb.queueStashErrNotFound;
      case ErrorKind.invalidArgument:
        if (lower.contains('spatial_member_active')) {
          return arb.queueStashErrSpatialMemberActive;
        }
        if (detail.contains('全部从资料库移除') ||
            detail.contains('无法恢复') ||
            lower.contains('removed from the library')) {
          return arb.queueStashErrAllTracksRemoved;
        }
        if (detail.contains('上限') ||
            detail.contains('MAX_QUEUE_STASHES') ||
            lower.contains('maximum')) {
          return arb.queueStashErrLimitReached(maxQueueStashes);
        }
        if (detail.contains('队列为空') || lower.contains('queue is empty')) {
          return arb.queueStashCurrentQueueEmpty;
        }
        if (detail.contains('不能为空') || lower.contains('name cannot be empty')) {
          return arb.queueStashNameEmpty;
        }
        if (detail.contains('不能超过') || lower.contains('too long')) {
          return arb.queueStashErrNameTooLong(maxQueueStashNameChars);
        }
        return arb.queueStashActionFailed(arb.sourcesErrInvalidArgument);
      case ErrorKind.notImplemented:
        return arb.queueStashActionFailed(arb.sourcesErrNotImplemented);
      case ErrorKind.io:
        return arb.queueStashActionFailed(arb.sourcesErrIo);
      case ErrorKind.network:
        return arb.queueStashActionFailed(arb.sourcesErrNetwork);
      case ErrorKind.auth:
        return arb.queueStashActionFailed(arb.sourcesErrAuth);
      case ErrorKind.database:
        return arb.queueStashActionFailed(arb.sourcesErrDatabase);
      case ErrorKind.decode:
        return arb.queueStashActionFailed(arb.sourcesErrDecode);
      case ErrorKind.plugin:
        return arb.queueStashActionFailed(arb.sourcesErrPlugin);
      case ErrorKind.permissionDenied:
        return arb.queueStashActionFailed(arb.sourcesErrPermissionDenied);
      case ErrorKind.cancelled:
        return arb.queueStashActionFailed(arb.sourcesErrCancelled);
      case ErrorKind.rateLimited:
        return arb.queueStashActionFailed(arb.sourcesErrRateLimited);
      case ErrorKind.internal:
        return arb.queueStashActionFailed(arb.sourcesErrInternal);
    }
  }
  return arb.queueStashActionFailed(arb.sourcesErrUnknown);
}

/// High-level commands for saving, switching, renaming, and deleting queue
/// stashes, handling provider invalidation and SnackBar feedback consistently.
class QueueStashActions {
  QueueStashActions(this._ref);

  final Ref _ref;
  bool _switching = false;

  /// Whether a `switchTo` operation is currently in flight.
  bool get isSwitching => _switching;

  QueueStashGateway get _gateway => _ref.read(queueStashGatewayProvider);

  void _bumpRevision() {
    _ref.read(queueStashesRevisionProvider.notifier).bump();
  }

  void _showSnack(
    ScaffoldMessengerState? messenger,
    String message, {
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 3),
  }) {
    if (messenger == null || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), action: action, duration: duration),
      );
  }

  /// Suggests a smart default name from the currently playing track / album.
  Future<String> suggestDefaultName(
    AppLocalizations arb, {
    DateTime? now,
  }) async {
    var track = _ref.read(currentTrackProvider).value;
    if (track == null && _ref.read(playbackProvider).hasTrack) {
      try {
        track = await _ref.read(currentTrackProvider.future);
      } catch (_) {
        track = null;
      }
    }
    return suggestQueueStashName(
      albumTitle: track?.albumTitle,
      trackTitle: track?.title,
      fallbackPrefix: arb.queueStashDefaultPrefix,
      now: now,
    );
  }

  /// Saves the current playback queue as a new stash or overwrites [overwriteId].
  Future<QueueStashSummaryDto?> saveCurrent(
    BuildContext context, {
    required String name,
    int? overwriteId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    try {
      final saved = await _gateway.stashCurrentQueue(
        name: trimmed,
        overwriteId: overwriteId,
      );
      _bumpRevision();
      _showSnack(
        messenger,
        overwriteId != null
            ? arb.queueStashUpdated(saved.name)
            : arb.queueStashSaved(saved.name),
      );
      return saved;
    } catch (e) {
      debugPrint('stashCurrentQueue failed: $e');
      _showSnack(messenger, formatQueueStashError(e, arb));
      return null;
    }
  }

  /// Switches playback to [stash], preserving the outgoing active stash or
  /// offering a 1-tap `[Save previous]` SnackBar action if the outgoing queue
  /// was unsaved.
  ///
  /// Ignores re-entrant calls while a switch is already in flight so rapid
  /// double-taps cannot fire a second idempotent switch that wipes the
  /// `[Save previous]` undo SnackBar.
  Future<SwitchQueueStashResultDto?> switchTo(
    BuildContext context,
    QueueStashSummaryDto stash, {
    required bool autoPlay,
    String? stashCurrentAs,
  }) async {
    if (_switching || !context.mounted) return null;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    try {
      _switching = true;
      _ref.read(queueStashSwitchingIdProvider.notifier).set(stash.id);
      final result = await _gateway.switchQueueStash(
        id: stash.id,
        autoPlay: autoPlay,
        stashCurrentAs: stashCurrentAs,
      );
      if (_ref.mounted) _bumpRevision();
      final base = autoPlay
          ? arb.queueStashSwitched(result.stash.name)
          : arb.queueStashLoadedPaused(result.stash.name);
      final message = result.droppedMissingTracks > 0
          ? '$base · ${arb.queueStashDroppedMissing(result.droppedMissingTracks)}'
          : base;
      _showSnack(
        messenger,
        message,
        duration: result.hasPreviousUnsaved
            ? const Duration(seconds: 6)
            : const Duration(seconds: 3),
        action: result.hasPreviousUnsaved
            ? SnackBarAction(
                label: arb.queueStashSavePrevious,
                onPressed: () {
                  final fallbackName = formatTimestampStashName(
                    arb.queueStashPreviousDefaultName,
                    DateTime.now(),
                  );
                  unawaited(
                    stashLastReplaced(
                      name: fallbackName,
                      messenger: messenger,
                      arb: arb,
                    ),
                  );
                },
              )
            : null,
      );
      return result;
    } catch (e) {
      debugPrint('switchQueueStash failed: $e');
      _showSnack(messenger, formatQueueStashError(e, arb));
      return null;
    } finally {
      _switching = false;
      if (_ref.mounted) {
        _ref.read(queueStashSwitchingIdProvider.notifier).set(null);
      }
    }
  }

  /// Saves the unsaved queue that was replaced by the most recent switch.
  Future<QueueStashSummaryDto?> stashLastReplaced({
    required String name,
    ScaffoldMessengerState? messenger,
    AppLocalizations? arb,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final l10n = arb ?? L10n.arb;
    try {
      final saved = await _gateway.stashLastReplacedQueue(name: trimmed);
      _bumpRevision();
      _showSnack(messenger, l10n.queueStashSavedPrevious(saved.name));
      return saved;
    } catch (e) {
      debugPrint('stashLastReplacedQueue failed: $e');
      _showSnack(messenger, formatQueueStashError(e, l10n));
      return null;
    }
  }

  /// Starts a new empty playback queue (auto-bookmarking any active stash, or
  /// optionally saving an unsaved queue as [stashCurrentAs] first).
  Future<bool> startNew(BuildContext context, {String? stashCurrentAs}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    final saveName = stashCurrentAs?.trim();
    try {
      final saved = await _gateway.startNewQueue(
        stashCurrentAs: (saveName != null && saveName.isNotEmpty)
            ? saveName
            : null,
      );
      _bumpRevision();
      _showSnack(
        messenger,
        saved != null
            ? arb.queueStashSavedAndStartedNew(saved.name)
            : arb.queueStashStartedNew,
      );
      return true;
    } catch (e) {
      debugPrint('startNewQueue failed: $e');
      _showSnack(messenger, formatQueueStashError(e, arb));
      return false;
    }
  }

  /// Renames an existing queue stash.
  Future<QueueStashSummaryDto?> rename(
    BuildContext context, {
    required int id,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    try {
      final renamed = await _gateway.renameQueueStash(id: id, name: trimmed);
      _bumpRevision();
      _showSnack(messenger, arb.queueStashRenamed(renamed.name));
      return renamed;
    } catch (e) {
      debugPrint('renameQueueStash failed: $e');
      _showSnack(messenger, formatQueueStashError(e, arb));
      return null;
    }
  }

  /// Deletes a saved queue stash without interrupting current playback.
  Future<bool> delete(BuildContext context, QueueStashSummaryDto stash) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    try {
      await _gateway.deleteQueueStash(id: stash.id);
      _bumpRevision();
      _showSnack(messenger, arb.queueStashDeleted(stash.name));
      return true;
    } catch (e) {
      debugPrint('deleteQueueStash failed: $e');
      _showSnack(messenger, formatQueueStashError(e, arb));
      return false;
    }
  }
}

final queueStashActionsProvider = Provider<QueueStashActions>(
  QueueStashActions.new,
);
