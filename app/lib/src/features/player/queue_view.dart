// Compact queue preview used by the mobile bottom sheet. Wide windows use
// the full, paged QueuePanel instead.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_filter.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_move_next.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_removals.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart'
    show lekisNavForeground, lekisReduceMotion;
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/list_motion.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

part 'queue_view_widgets.dart';

class QueueList extends ConsumerStatefulWidget {
  const QueueList({super.key, this.compact = false, this.jumpSignal});

  /// Dense rows for the 320 dp context panel.
  final bool compact;

  /// Optional signal incremented by [QueueView] to jump to the current track.
  final ValueListenable<int>? jumpSignal;

  @override
  ConsumerState<QueueList> createState() => _QueueListState();
}

class _QueueListState extends ConsumerState<QueueList>
    with SingleTickerProviderStateMixin {
  late final ListMotion _motion = ListMotion(vsync: this);
  final _scroll = ScrollController();
  final _filter = TextEditingController();

  /// Last provider data diffed against, and the order on screen (which a
  /// drag may have changed ahead of the core's reply).
  List<TrackRowDto>? _source;
  List<TrackRowDto>? _optimistic;
  List<Object> _shownKeys = const [];

  int _shownVersion = 0;
  int _shownStart = 0;
  bool _initialScrollDone = false;
  Timer? _settleFallback;

  /// Contiguous loaded queue window `[_windowStart .. _windowStart + len)`
  /// seeded from [queuePreviewProvider] and expanded seamlessly in both
  /// directions on scroll without pinned Load earlier / Load more buttons.
  List<TrackRowDto>? _windowRows;
  int _windowStart = 0;
  int _windowVersion = -1;
  List<TrackRowDto>? _lastBaseData;
  int _lastBaseStart = -1;
  int _pageGeneration = 0;
  bool _loadingEarlier = false;
  bool _loadingMore = false;
  bool _refillingWindow = false;
  bool _userExpanded = false;
  int? _pendingRefillVersion;
  List<TrackRowDto>? _pendingRefillBaseData;
  int _pendingRefillBaseStart = -1;
  bool _autoFillScheduled = false;
  int _autoFillFailedVersion = -1;

  static const int _pageChunk = 100;
  static const int _maxPreservedRefillSpan = 500;
  static const double _estimatedRowExtent = 68.0;

  @override
  void initState() {
    super.initState();
    widget.jumpSignal?.addListener(_onJumpSignal);
  }

  @override
  void didUpdateWidget(covariant QueueList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.jumpSignal != widget.jumpSignal) {
      oldWidget.jumpSignal?.removeListener(_onJumpSignal);
      widget.jumpSignal?.addListener(_onJumpSignal);
    }
  }

  @override
  void dispose() {
    widget.jumpSignal?.removeListener(_onJumpSignal);
    _settleFallback?.cancel();
    _scroll.dispose();
    _motion.dispose();
    _filter.dispose();
    super.dispose();
  }

  void _onJumpSignal() {
    if (!mounted) return;
    if (_filter.text.isNotEmpty) {
      _filter.clear();
    }
    final playback = ref.read(playbackProvider);
    final current = playback.queueIndex;
    if (current == null) return;
    final rows = _windowRows;
    if (rows == null || rows.isEmpty) return;
    final localCurrent = current - _windowStart;
    if (localCurrent < 0 || localCurrent >= rows.length) {
      // Current track is outside the loaded window: re-anchor via provider.
      setState(() {
        _windowRows = null;
        _lastBaseData = null;
        _pageGeneration++;
        _loadingEarlier = false;
        _loadingMore = false;
        _refillingWindow = false;
        _userExpanded = false;
        _pendingRefillVersion = null;
        _pendingRefillBaseData = null;
        _pendingRefillBaseStart = -1;
        _initialScrollDone = false;
      });
      ref.invalidate(queuePreviewProvider);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target =
          ((localCurrent - 1).clamp(0, localCurrent) * _estimatedRowExtent)
              .clamp(0.0, _scroll.position.maxScrollExtent)
              .toDouble();
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: LekisMotion.normal,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  /// Merges a freshly resolved [queuePreviewProvider] window into our
  /// contiguous loaded range so track advance, removal, or drag-reorder never
  /// collapses an expanded queue back to 30 rows.
  void _syncPreviewWindow({
    required List<TrackRowDto> data,
    required int previewStart,
    required int version,
    required int queueLength,
    required bool isReloading,
  }) {
    if (_windowRows == null) {
      _windowRows = data;
      _windowStart = previewStart;
      _windowVersion = version;
      _lastBaseData = data;
      _lastBaseStart = previewStart;
      _userExpanded = false;
      _pendingRefillVersion = null;
      _pendingRefillBaseData = null;
      _pendingRefillBaseStart = -1;
      return;
    }
    if (isReloading) return;
    if (identical(data, _lastBaseData) &&
        _windowVersion == version &&
        _lastBaseStart == previewStart) {
      return;
    }
    // Keep an already in-flight refill for the exact same preview slice and
    // queue version alive across intermediate rebuilds (e.g. playback ticks).
    if (_refillingWindow &&
        _pendingRefillVersion == version &&
        _pendingRefillBaseStart == previewStart &&
        identical(data, _pendingRefillBaseData)) {
      return;
    }

    final existing = _windowRows!;
    final existingStart = _windowStart;
    final existingEnd = existingStart + existing.length;
    final previewEnd = previewStart + data.length;
    final overlapsOrTouches =
        previewStart <= existingEnd && previewEnd >= existingStart;

    if (_windowVersion == version) {
      // Same queue version (e.g. playback advanced track N -> N+1): preserve
      // the full loaded window if it overlaps/touches the new preview slice.
      _lastBaseData = data;
      _lastBaseStart = previewStart;
      if (!overlapsOrTouches) {
        _windowRows = data;
        _windowStart = previewStart;
        _userExpanded = false;
        _pageGeneration++;
        _loadingEarlier = false;
        _loadingMore = false;
        _refillingWindow = false;
        _pendingRefillVersion = null;
        _pendingRefillBaseData = null;
        _pendingRefillBaseStart = -1;
        return;
      }
      final needPrefix = previewStart < existingStart
          ? data.sublist(
              0,
              (existingStart - previewStart).clamp(0, data.length),
            )
          : const <TrackRowDto>[];
      final needSuffix = previewEnd > existingEnd
          ? data.sublist(
              (existingEnd - previewStart).clamp(0, data.length),
              data.length,
            )
          : const <TrackRowDto>[];
      if (needPrefix.isNotEmpty || needSuffix.isNotEmpty) {
        _windowRows = [...needPrefix, ...existing, ...needSuffix];
        _windowStart = needPrefix.isNotEmpty ? previewStart : existingStart;
      }
      return;
    }

    // Queue version changed (track advance, remove, reorder, add, or new queue).
    _lastBaseData = data;
    _lastBaseStart = previewStart;
    final shouldRefill =
        _userExpanded &&
        overlapsOrTouches &&
        (existingStart < previewStart || existingEnd > previewEnd) &&
        queueLength > data.length;
    _pageGeneration++;
    _loadingEarlier = false;
    _loadingMore = false;
    if (!shouldRefill) {
      _windowRows = data;
      _windowStart = previewStart;
      _windowVersion = version;
      _userExpanded = false;
      _refillingWindow = false;
      _pendingRefillVersion = null;
      _pendingRefillBaseData = null;
      _pendingRefillBaseStart = -1;
      return;
    }

    // Keep the user's expanded range intact across edits/advances by
    // re-hydrating the surrounding prefix/suffix for the new queue version,
    // bounded to _maxPreservedRefillSpan around the active preview slice.
    var targetStart = existingStart.clamp(0, previewStart);
    var targetEnd = existingEnd.clamp(previewEnd, queueLength);
    if (targetEnd - targetStart > _maxPreservedRefillSpan) {
      final extraBudget = (_maxPreservedRefillSpan - data.length).clamp(
        0,
        _maxPreservedRefillSpan,
      );
      final wantedPrefix = previewStart - targetStart;
      final wantedSuffix = targetEnd - previewEnd;
      final totalWanted = wantedPrefix + wantedSuffix;
      final keptPrefix = totalWanted == 0
          ? 0
          : (extraBudget * wantedPrefix ~/ totalWanted).clamp(0, wantedPrefix);
      final keptSuffix = (extraBudget - keptPrefix).clamp(0, wantedSuffix);
      targetStart = previewStart - keptPrefix;
      targetEnd = previewEnd + keptSuffix;
    }
    final gen = _pageGeneration;
    _refillingWindow = true;
    _pendingRefillVersion = version;
    _pendingRefillBaseData = data;
    _pendingRefillBaseStart = previewStart;
    unawaited(
      _refillExpandedWindow(
        targetStart: targetStart,
        targetEnd: targetEnd,
        baseStart: previewStart,
        baseData: data,
        version: version,
        generation: gen,
      ),
    );
  }

  Future<List<TrackRowDto>> _fetchQueueRange(int offset, int count) async {
    final result = <TrackRowDto>[];
    var cursor = offset;
    var remaining = count;
    while (remaining > 0) {
      final step = remaining > 500 ? 500 : remaining;
      final page = await core.queueItems(offset: cursor, limit: step);
      if (page.isEmpty) break;
      result.addAll(page);
      cursor += page.length;
      remaining -= page.length;
      if (page.length < step) break;
    }
    return result;
  }

  Future<void> _refillExpandedWindow({
    required int targetStart,
    required int targetEnd,
    required int baseStart,
    required List<TrackRowDto> baseData,
    required int version,
    required int generation,
  }) async {
    try {
      final prefixCount = (baseStart - targetStart).clamp(0, baseStart);
      final baseEnd = baseStart + baseData.length;
      final suffixCount = (targetEnd - baseEnd).clamp(0, targetEnd);
      final prefix = prefixCount > 0
          ? await _fetchQueueRange(targetStart, prefixCount)
          : const <TrackRowDto>[];
      final suffix = suffixCount > 0
          ? await _fetchQueueRange(baseEnd, suffixCount)
          : const <TrackRowDto>[];
      if (!mounted || generation != _pageGeneration) return;
      if (ref.read(playbackProvider).queueVersion != version) return;
      setState(() {
        _windowStart = baseStart - prefix.length;
        _windowRows = [...prefix, ...baseData, ...suffix];
        _windowVersion = version;
        _userExpanded = (_windowRows?.length ?? 0) > baseData.length;
        _refillingWindow = false;
        _pendingRefillVersion = null;
        _pendingRefillBaseData = null;
        _pendingRefillBaseStart = -1;
      });
    } catch (_) {
      if (!mounted || generation != _pageGeneration) return;
      setState(() {
        _windowStart = baseStart;
        _windowRows = baseData;
        _windowVersion = version;
        _userExpanded = false;
        _refillingWindow = false;
        _pendingRefillVersion = null;
        _pendingRefillBaseData = null;
        _pendingRefillBaseStart = -1;
      });
    }
  }

  Future<void> _loadEarlier(int version, int generation) async {
    final currentStart = _windowStart;
    if (_loadingEarlier || _refillingWindow || currentStart <= 0) return;
    setState(() => _loadingEarlier = true);
    final fetchStart = (currentStart - _pageChunk).clamp(0, currentStart);
    final count = currentStart - fetchStart;
    try {
      final rows = await core.queueItems(offset: fetchStart, limit: count);
      if (!mounted || generation != _pageGeneration) return;
      if (ref.read(playbackProvider).queueVersion != version) return;
      if (_windowStart != currentStart || rows.isEmpty) return;
      final prevMaxExtent = _scroll.hasClients
          ? _scroll.position.maxScrollExtent
          : 0.0;
      final prevPixels = _scroll.hasClients ? _scroll.position.pixels : 0.0;
      setState(() {
        _windowRows = [...rows, ...?_windowRows];
        _windowStart = (_windowStart - rows.length).clamp(0, currentStart);
        _userExpanded = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final newMaxExtent = _scroll.position.maxScrollExtent;
        final measuredDelta = newMaxExtent - prevMaxExtent;
        final delta = measuredDelta > 0
            ? measuredDelta
            : rows.length * _estimatedRowExtent;
        _scroll.jumpTo((prevPixels + delta).clamp(0.0, newMaxExtent));
      });
    } catch (_) {
      // Keep the existing window interactive on transient load errors.
    } finally {
      if (mounted && generation == _pageGeneration) {
        setState(() => _loadingEarlier = false);
      }
    }
  }

  Future<void> _loadMore(int queueLength, int version, int generation) async {
    final nextOffset = _windowStart + (_windowRows?.length ?? 0);
    if (_loadingMore || _refillingWindow || nextOffset >= queueLength) return;
    setState(() => _loadingMore = true);
    final limit = (queueLength - nextOffset).clamp(1, _pageChunk);
    try {
      final rows = await core.queueItems(offset: nextOffset, limit: limit);
      if (!mounted || generation != _pageGeneration) return;
      if (ref.read(playbackProvider).queueVersion != version) return;
      final liveEnd = _windowStart + (_windowRows?.length ?? 0);
      if (liveEnd != nextOffset) return;
      if (rows.isEmpty) {
        _autoFillFailedVersion = version;
        return;
      }
      setState(() {
        _windowRows = [...?_windowRows, ...rows];
        _userExpanded = true;
      });
    } catch (_) {
      _autoFillFailedVersion = version;
      // Keep the existing window interactive on transient load errors.
    } finally {
      if (mounted && generation == _pageGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _scheduleAutoFillIfViewportShort({
    required bool hasMore,
    required int queueLength,
    required int version,
    required int generation,
  }) {
    if (!hasMore ||
        _loadingMore ||
        _refillingWindow ||
        _autoFillScheduled ||
        _autoFillFailedVersion == version) {
      return;
    }
    _autoFillScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoFillScheduled = false;
      if (!mounted ||
          generation != _pageGeneration ||
          !_scroll.hasClients ||
          _autoFillFailedVersion == version) {
        return;
      }
      if (_scroll.position.maxScrollExtent <= 0) {
        unawaited(_loadMore(queueLength, version, generation));
      }
    });
  }

  void _scheduleInitialScrollToCurrent(int? localCurrent, int itemCount) {
    if (_initialScrollDone || localCurrent == null || itemCount == 0) return;
    _initialScrollDone = true;
    // When queuePreviewStart already places the current track at index 0 or 1,
    // it is already at the top of the viewport; only jump if it is further down.
    if (localCurrent <= 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = ((localCurrent - 1) * _estimatedRowExtent)
          .clamp(0.0, _scroll.position.maxScrollExtent)
          .toDouble();
      if (target > 0) {
        _scroll.jumpTo(target);
      }
    });
  }

  static List<Object> _keysOf(List<TrackRowDto> rows) =>
      occurrenceKeys(rows, (row) => row.id);

  /// Fresh provider data: animate from what is on screen to it.
  List<TrackRowDto> _present(List<TrackRowDto> items, int start, int version) {
    if (!identical(items, _source)) {
      final keys = _keysOf(items);
      final removals = ref.read(queueRemovalsProvider.notifier);
      // Collapsed rows already left the screen; diff without them.
      final old = [
        for (var i = 0; i < _shownKeys.length; i++)
          if (!removals.isRemoving(_shownStart + i, _shownVersion, version))
            _shownKeys[i],
      ];
      _motion.listChanged(
        old: (i) => old[i],
        oldLength: old.length,
        now: (i) => keys[i],
        nowLength: keys.length,
        animate: _source != null && !lekisReduceMotion(context),
      );
      _source = items;
      _optimistic = null;
      _shownVersion = version;
      _shownStart = start;
      _settleFallback?.cancel();
      _shownKeys = keys;
    }
    return _optimistic ?? items;
  }

  /// If the core does not answer an edit, put the rows back as they were.
  void _armFallback() {
    _settleFallback?.cancel();
    _settleFallback = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      final source = _source;
      setState(() {
        if (_optimistic != null && source != null) {
          final from = _shownKeys;
          final keys = _keysOf(source);
          _motion.listChanged(
            old: (i) => from[i],
            oldLength: from.length,
            now: (i) => keys[i],
            nowLength: keys.length,
            animate: !lekisReduceMotion(context),
          );
          _shownKeys = keys;
        }
        _optimistic = null;
      });
    });
  }

  void _reorder(List<TrackRowDto> shown, int start, int from, int to) {
    if (from == to) return;
    // onReorderItem's [to] already accounts for the row leaving [from].
    final moved = List.of(shown);
    moved.insert(to, moved.removeAt(from));
    setState(() {
      _optimistic = moved;
      _shownKeys = _keysOf(moved);
      // The dragged row was dropped in place by the list itself.
      _motion.settle();
    });
    _armFallback();
    ref.read(playerActionsProvider).moveQueueItem(start + from, start + to);
  }

  @override
  Widget build(BuildContext context) =>
      QueueFilter(controller: _filter, child: _preview(context));

  Widget _preview(BuildContext context) {
    ref.watch(queueRemovalsProvider);
    final removals = ref.read(queueRemovalsProvider.notifier);
    final compact = widget.compact;
    final rows = ref.watch(queuePreviewProvider);
    final playback = ref.watch(
      playbackProvider.select(
        (s) => (
          trackId: s.trackId,
          queueIndex: s.queueIndex,
          queueLength: s.queueLength,
          version: s.queueVersion,
        ),
      ),
    );
    final previewStart = queuePreviewStart(
      playback.queueLength,
      playback.queueIndex,
    );
    final actions = ref.read(playerActionsProvider);
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Phone-width sheets: tighter insets so the title keeps its room next to
    // the heart, menu and drag handle.
    final narrow = compact || MediaQuery.sizeOf(context).width < 560;

    return rows.when(
      // Edits re-fetch the window; keep the rows up meanwhile so they can
      // animate to the new order instead of flashing a spinner.
      skipLoadingOnReload: true,
      loading: () => const Center(
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.arb.playerFailedToLoadQueue,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: LekisSpacing.sm),
            TextButton(
              key: const ValueKey('mobile-queue.retry'),
              onPressed: () => ref.invalidate(queuePreviewProvider),
              child: Text(l10n.arb.actionRetry),
            ),
          ],
        ),
      ),
      data: (data) {
        _syncPreviewWindow(
          data: data,
          previewStart: previewStart,
          version: playback.version,
          queueLength: playback.queueLength,
          isReloading: rows.isLoading,
        );
        final activeVersion = _windowVersion;
        final start = _windowStart.clamp(0, playback.queueLength);
        final items = _present(
          _windowRows ?? const <TrackRowDto>[],
          start,
          activeVersion,
        );
        final shownVersion = _shownVersion;
        final shownStart = _shownStart;
        if (items.isEmpty) {
          return Center(
            child: Text(
              l10n.arb.playerQueueIsEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }
        final hasEarlier = start > 0;
        final loadedEnd = start + items.length;
        final hasMore = loadedEnd < playback.queueLength;
        final localCurrent = playback.queueIndex != null
            ? playback.queueIndex! - start
            : items.indexWhere((r) => r.id == playback.trackId);
        if (localCurrent >= 0 && localCurrent < items.length) {
          _scheduleInitialScrollToCurrent(localCurrent, items.length);
        }
        final list = ReorderableListView.builder(
          key: const PageStorageKey<String>('mobile-queue.list'),
          scrollController: _scroll,
          padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
          buildDefaultDragHandles: false,
          proxyDecorator: (child, index, animation) => Material(
            elevation: 6,
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(LekisRadius.sm),
            child: child,
          ),
          onReorderItem: (oldIndex, newIndex) =>
              _reorder(items, start, oldIndex, newIndex),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final row = items[i];
            final actualIndex = start + i;
            final key = _shownKeys[i];
            final removalIndex = shownStart + i;
            final removing = removals.isRemoving(
              removalIndex,
              shownVersion,
              playback.version,
            );
            final moveToNext = rows.isLoading || _optimistic != null || removing
                ? null
                : queueMoveToNext(ref, actualIndex);
            final isCurrent = playback.queueIndex != null
                ? actualIndex == playback.queueIndex
                : row.id == playback.trackId;
            final artSize = compact ? 36.0 : 44.0;
            final navFg = lekisNavForeground(context);
            return ListMotionRow(
              key: ValueKey(key),
              motion: _motion,
              index: i,
              child: ListRowCollapse(
                collapsed: removing,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: LekisSpacing.xxs / 2,
                  ),
                  child: GestureDetector(
                    onSecondaryTapUp: (details) async {
                      final chosen = await showLekisPointerMenu<String>(
                        context,
                        details.globalPosition,
                        _buildQueueTrackMenuActions(
                          context,
                          ref,
                          row,
                          moveToNext: moveToNext,
                        ),
                      );
                      if (!context.mounted || chosen == null) return;
                      switch (chosen) {
                        case 'next':
                          moveToNext?.call();
                        case 'playlist':
                          unawaited(
                            showAddToPlaylistSheet(
                              context,
                              trackId: row.id,
                              trackTitle: row.title,
                            ),
                          );
                        case 'locate':
                          unawaited(
                            locateTrackInLibraryFolder(context, ref, row),
                          );
                        case 'reveal':
                          unawaited(revealLocalTrack(context, ref, row.id));
                        case 'remove':
                          if (mounted) {
                            removals.remove(
                              this.context,
                              removalIndex,
                              shownVersion,
                            );
                          }
                        case 'delete':
                          unawaited(
                            deleteLocalTrackFileFlow(context, ref, row),
                          );
                      }
                    },
                    child: ListTile(
                      dense: compact,
                      visualDensity: compact ? VisualDensity.compact : null,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: narrow ? LekisSpacing.sm : LekisSpacing.lg,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(LekisRadius.sm),
                      ),
                      tileColor: isCurrent ? colors.accentSoft : null,
                      onTap: () => actions.playQueueAt(actualIndex),
                      leading: SizedBox.square(
                        dimension: artSize,
                        child: TrackArtwork(
                          trackId: row.id,
                          hasArtwork: row.artworkId != null || !row.isLocal,
                          radius: LekisRadius.artworkList,
                          placeholderLabel: row.title,
                        ),
                      ),
                      title: Text(
                        row.title.isEmpty ? l10n.arb.playerDeleted : row.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: isCurrent ? navFg : null,
                          fontWeight: isCurrent ? FontWeight.w600 : null,
                        ),
                      ),
                      subtitle: row.artistLine.isEmpty
                          ? null
                          : Text(
                              row.artistLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCurrent)
                            Padding(
                              padding: const EdgeInsets.only(
                                right: LekisSpacing.xs,
                              ),
                              child: Icon(
                                Icons.graphic_eq_rounded,
                                size: 18,
                                color: navFg,
                              ),
                            ),
                          if (!compact)
                            LovedButton(
                              trackId: row.id,
                              initialLoved: row.loved,
                              size: 18,
                            ),
                          LekisActionMenuButton<String>(
                            title: row.title,
                            subtitle: row.artistLine,
                            compact: true,

                            tooltip: context.l10n.arb.playerQueueActions,
                            onSelected: (value) {
                              switch (value) {
                                case 'next':
                                  moveToNext?.call();
                                case 'playlist':
                                  showAddToPlaylistSheet(
                                    context,
                                    trackId: row.id,
                                    trackTitle: row.title,
                                  );
                                case 'locate':
                                  unawaited(
                                    locateTrackInLibraryFolder(
                                      context,
                                      ref,
                                      row,
                                    ),
                                  );
                                case 'reveal':
                                  unawaited(
                                    revealLocalTrack(context, ref, row.id),
                                  );
                                case 'remove':
                                  if (mounted) {
                                    removals.remove(
                                      this.context,
                                      removalIndex,
                                      shownVersion,
                                    );
                                  }
                                case 'delete':
                                  unawaited(
                                    deleteLocalTrackFileFlow(context, ref, row),
                                  );
                              }
                            },
                            actions: () => _buildQueueTrackMenuActions(
                              context,
                              ref,
                              row,
                              moveToNext: moveToNext,
                            ),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: LekisSpacing.xs,
                                vertical: LekisSpacing.sm,
                              ),
                              child: Icon(
                                Icons.drag_handle_rounded,
                                size: 20,
                                color: colors.onSurfaceVariant,
                                semanticLabel:
                                    context.l10n.arb.playerDragToReorder,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
        final generation = _pageGeneration;
        _scheduleAutoFillIfViewportShort(
          hasMore: hasMore,
          queueLength: playback.queueLength,
          version: activeVersion,
          generation: generation,
        );
        final scrollable = Scrollbar(
          controller: _scroll,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (rows.isLoading || _refillingWindow) return false;
              final metrics = notification.metrics;
              if (metrics.axis != Axis.vertical) return false;
              if (notification is ScrollUpdateNotification) {
                if (hasMore && !_loadingMore && metrics.extentAfter < 600) {
                  unawaited(
                    _loadMore(playback.queueLength, activeVersion, generation),
                  );
                } else if (hasEarlier &&
                    !_loadingEarlier &&
                    metrics.pixels <= 300 &&
                    (notification.scrollDelta ?? 0) < 0) {
                  unawaited(_loadEarlier(activeVersion, generation));
                }
              } else if (notification is OverscrollNotification) {
                if (hasEarlier &&
                    !_loadingEarlier &&
                    notification.overscroll < 0) {
                  unawaited(_loadEarlier(activeVersion, generation));
                } else if (hasMore &&
                    !_loadingMore &&
                    notification.overscroll > 0) {
                  unawaited(
                    _loadMore(playback.queueLength, activeVersion, generation),
                  );
                }
              } else if (notification is ScrollEndNotification) {
                if (hasEarlier && !_loadingEarlier && metrics.pixels <= 16) {
                  unawaited(_loadEarlier(activeVersion, generation));
                } else if (hasMore &&
                    !_loadingMore &&
                    metrics.extentAfter < 240) {
                  unawaited(
                    _loadMore(playback.queueLength, activeVersion, generation),
                  );
                }
              }
              return false;
            },
            child: list,
          ),
        );
        // Keep a constant Stack wrapper so toggling loading indicators never
        // unmounts ScrollableState / ReorderableListView mid-scroll.
        return Stack(
          children: [
            scrollable,
            if (_loadingEarlier)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: LinearProgressIndicator(
                    key: ValueKey('mobile-queue.loading-earlier'),
                    minHeight: 2,
                  ),
                ),
              ),
            if (_loadingMore || _refillingWindow)
              const Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: LinearProgressIndicator(
                    key: ValueKey('mobile-queue.loading-more'),
                    minHeight: 2,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
