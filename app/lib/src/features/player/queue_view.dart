// Full-queue virtualized view used by the mobile bottom sheet (and compact
// context embeds). Wide windows use QueuePanel instead.

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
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
import 'package:lekis/src/shell/nav_icon.dart' show lekisNavForeground;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

part 'queue_view_row.dart';

/// Memoized cache key for [QueueList.rowExtentFor].
typedef _QueueExtentCacheKey = (
  bool compact,
  TextDirection direction,
  TextScaler scaler,
  TextStyle? bodyMedium,
  TextStyle? bodySmall,
);

_QueueExtentCacheKey? _lastQueueExtentKey;
double? _lastQueueExtentValue;

class QueueList extends ConsumerStatefulWidget {
  const QueueList({super.key, this.compact = false, this.jumpSignal});

  /// Dense rows for the 320 dp context panel.
  final bool compact;

  /// Optional signal incremented by [QueueView] to jump to the current track.
  final ValueListenable<int>? jumpSignal;

  /// Computes a fixed row height from active font metrics and [TextScaler] so
  /// `ReorderableListView.builder` can use an exact `itemExtent` across the
  /// entire `0..queueLength` virtualized range (zero prepend jumps, Issue #30).
  static double rowExtentFor(BuildContext context, {bool compact = false}) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final bodyMedium = theme.textTheme.bodyMedium;
    final bodySmall = theme.textTheme.bodySmall;
    final cacheKey = (compact, direction, scaler, bodyMedium, bodySmall);
    if (_lastQueueExtentKey == cacheKey && _lastQueueExtentValue != null) {
      return _lastQueueExtentValue!;
    }

    double measure(TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: 'Ag中文', style: style),
        maxLines: 1,
        textDirection: direction,
        textScaler: scaler,
      )..layout();
      final h = painter.height;
      painter.dispose();
      return h;
    }

    final titleH = measure(bodyMedium ?? LekisText.callout);
    final subtitleH = measure(bodySmall ?? LekisText.caption);
    final minHeight = compact ? 56.0 : 68.0;
    final verticalChrome = compact ? 18.0 : 26.0;
    final extent = math.max(
      minHeight,
      (titleH + subtitleH + verticalChrome).ceilToDouble(),
    );
    _lastQueueExtentKey = cacheKey;
    _lastQueueExtentValue = extent;
    return extent;
  }

  @override
  ConsumerState<QueueList> createState() => _QueueListState();
}

class _QueueListState extends ConsumerState<QueueList> {
  static const PageStorageKey<String> _listStorageKey = PageStorageKey<String>(
    'mobile-queue.list',
  );
  static const int _pageSize = 100;
  static const int _maxCachedPages = 20;
  static const int _prefetchThreshold = 24;

  ScrollController? _scroll;
  final _filter = TextEditingController();

  // Sparse LRU page cache over the full `0..queueLength` range.
  // ignore: prefer_collection_literals
  final LinkedHashMap<int, List<TrackRowDto>> _pages =
      LinkedHashMap<int, List<TrackRowDto>>();
  final Set<int> _inFlight = <int>{};
  final Set<int> _failedPages = <int>{};

  // Immediate preview slice seeded from [queuePreviewProvider] so opening the
  // queue renders the current track on frame 0 with zero extra FFI wait.
  List<TrackRowDto> _seedRows = const [];
  int _seedStart = 0;
  List<TrackRowDto>? _lastPreviewData;
  int _lastPreviewStart = -1;

  int _shownVersion = -1;
  int _shownLength = 0;
  int _cacheGeneration = 0;
  double _rowExtent = 68.0;

  // O(1) optimistic drag-reorder overlay (avoids copying a large queue list).
  ({int from, int to})? _optimisticMove;
  Timer? _settleFallback;

  ScrollController _ensureScrollController({
    required int? currentIndex,
    required int itemCount,
    required double rowExtent,
  }) {
    final existing = _scroll;
    if (existing != null) return existing;
    final initialOffset = (currentIndex != null && itemCount > 0)
        ? math.max(0.0, (currentIndex.clamp(0, itemCount - 1) - 1) * rowExtent)
        : 0.0;
    return _scroll = ScrollController(initialScrollOffset: initialOffset);
  }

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
    _scroll?.dispose();
    _filter.dispose();
    super.dispose();
  }

  double _targetOffsetFor(int currentIndex, double rowExtent) {
    final raw = math.max(0.0, (currentIndex - 1) * rowExtent);
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return raw;
    return raw.clamp(0.0, scroll.position.maxScrollExtent).toDouble();
  }

  void _onJumpSignal() {
    if (!mounted) return;
    if (_filter.text.isNotEmpty) {
      _filter.clear();
    }
    final playback = ref.read(playbackProvider);
    final current = playback.queueIndex;
    if (current == null || playback.queueLength <= 0) return;
    final clamped = current.clamp(0, playback.queueLength - 1);
    _prefetchAround(clamped, playback.queueLength);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final scroll = _scroll;
      if (!mounted || scroll == null || !scroll.hasClients) return;
      final target = _targetOffsetFor(clamped, _rowExtent);
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(target);
      } else {
        scroll.animateTo(
          target,
          duration: LekisMotion.normal,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _syncQueueSnapshot({
    required List<TrackRowDto> data,
    required int previewStart,
    required int version,
    required int queueLength,
    required bool isReloading,
    required int? currentIndex,
  }) {
    if (_shownVersion == -1) {
      _shownVersion = version;
      _shownLength = queueLength;
      _seedRows = data;
      _seedStart = previewStart;
      _lastPreviewData = data;
      _lastPreviewStart = previewStart;
      if (currentIndex != null && queueLength > data.length) {
        _prefetchAround(currentIndex, queueLength);
      }
      return;
    }

    // While a queue edit is reloading [queuePreviewProvider], keep the
    // previous rows & version stable so rapid removals / drag animations do
    // not jump or resolve against mismatched indices.
    if (isReloading) return;

    if (identical(data, _lastPreviewData) &&
        _shownVersion == version &&
        _shownLength == queueLength &&
        _lastPreviewStart == previewStart) {
      return;
    }

    _lastPreviewData = data;
    _lastPreviewStart = previewStart;
    final versionChanged = _shownVersion != version || _shownLength != queueLength;
    _seedRows = data;
    _seedStart = previewStart;

    if (!versionChanged) {
      // Same queue version (e.g. playback advanced N -> N+1): preserve the
      // entire page cache and never jump the user's scroll position.
      return;
    }

    // Queue version changed (remove, reorder, add, or new queue): drop stale
    // cached pages and quietly re-fetch around the visible viewport so scroll
    // position remains intact without collapsing back to 30 rows.
    _shownVersion = version;
    _shownLength = queueLength;
    _optimisticMove = null;
    _settleFallback?.cancel();
    _pages.clear();
    _inFlight.clear();
    _failedPages.clear();
    _cacheGeneration++;

    final scroll = _scroll;
    if (scroll != null && scroll.hasClients && queueLength > 0) {
      final visibleStart = (scroll.position.pixels / _rowExtent)
          .floor()
          .clamp(0, queueLength - 1);
      _prefetchAround(visibleStart, queueLength);
    } else if (currentIndex != null && queueLength > 0) {
      _prefetchAround(currentIndex, queueLength);
    }
  }

  void _prefetchAround(int index, int queueLength) {
    if (queueLength <= 0) return;
    final clamped = index.clamp(0, queueLength - 1);
    final page = clamped ~/ _pageSize;
    _schedulePageFetch(page, queueLength);
    if (page > 0) _schedulePageFetch(page - 1, queueLength);
    if ((page + 1) * _pageSize < queueLength) {
      _schedulePageFetch(page + 1, queueLength);
    }
  }

  void _schedulePageFetch(int page, int queueLength) {
    if (page < 0 ||
        page * _pageSize >= queueLength ||
        _pages.containsKey(page) ||
        _inFlight.contains(page) ||
        _failedPages.contains(page)) {
      return;
    }
    _inFlight.add(page);
    final gen = _cacheGeneration;
    final version = _shownVersion;
    final offset = page * _pageSize;
    final limit = math.min(_pageSize, queueLength - offset);
    unawaited(
      _fetchPage(
        page: page,
        offset: offset,
        limit: limit,
        generation: gen,
        version: version,
      ),
    );
  }

  Future<void> _fetchPage({
    required int page,
    required int offset,
    required int limit,
    required int generation,
    required int version,
  }) async {
    try {
      final rows = await core.queueItems(offset: offset, limit: limit);
      if (!mounted || generation != _cacheGeneration) return;
      _inFlight.remove(page);
      if (ref.read(playbackProvider).queueVersion != version &&
          _shownVersion != version) {
        return;
      }
      if (rows.isEmpty) {
        _failedPages.add(page);
        return;
      }
      setState(() {
        _pages.remove(page);
        _pages[page] = rows;
        while (_pages.length > _maxCachedPages) {
          _pages.remove(_pages.keys.first);
        }
      });
    } catch (_) {
      if (!mounted || generation != _cacheGeneration) return;
      _inFlight.remove(page);
      // Avoid retrying endlessly when running in widget tests without a core
      // mock or when a transient read fails for this queue version.
      _failedPages.add(page);
    }
  }

  int _mapOptimisticIndex(int displayIndex) {
    final move = _optimisticMove;
    if (move == null) return displayIndex;
    final (:from, :to) = move;
    if (displayIndex == to) return from;
    if (from < to && displayIndex >= from && displayIndex < to) {
      return displayIndex + 1;
    }
    if (to < from && displayIndex > to && displayIndex <= from) {
      return displayIndex - 1;
    }
    return displayIndex;
  }

  TrackRowDto? _itemAt(int sourceIndex, int queueLength) {
    if (sourceIndex < 0 || sourceIndex >= queueLength) return null;
    final seedEnd = _seedStart + _seedRows.length;
    if (sourceIndex >= _seedStart && sourceIndex < seedEnd) {
      // Opportunistically warm adjacent pages while the user views the seeded
      // window so swiping up toward index 0 or down past +30 is instant.
      if (queueLength > _seedRows.length) {
        final page = sourceIndex ~/ _pageSize;
        if (sourceIndex == _seedStart && _seedStart > 0) {
          _schedulePageFetch((_seedStart - 1) ~/ _pageSize, queueLength);
        }
        if (sourceIndex == seedEnd - 1 && seedEnd < queueLength) {
          _schedulePageFetch(seedEnd ~/ _pageSize, queueLength);
        }
        _schedulePageFetch(page, queueLength);
      }
      return _seedRows[sourceIndex - _seedStart];
    }

    final page = sourceIndex ~/ _pageSize;
    final cached = _pages.remove(page);
    if (cached == null) {
      _schedulePageFetch(page, queueLength);
      return null;
    }
    _pages[page] = cached; // touch LRU
    final offsetInPage = sourceIndex - page * _pageSize;
    if (offsetInPage >= cached.length - _prefetchThreshold) {
      _schedulePageFetch(page + 1, queueLength);
    }
    if (offsetInPage < _prefetchThreshold) {
      _schedulePageFetch(page - 1, queueLength);
    }
    return offsetInPage < cached.length ? cached[offsetInPage] : null;
  }

  /// If the core does not answer an edit, revert the optimistic move.
  void _armFallback() {
    _settleFallback?.cancel();
    _settleFallback = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      if (_optimisticMove != null) {
        setState(() => _optimisticMove = null);
      }
    });
  }

  void _reorder(int from, int to) {
    if (from == to) return;
    setState(() {
      _optimisticMove = (from: from, to: to);
    });
    _armFallback();
    ref.read(playerActionsProvider).moveQueueItem(from, to);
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
    final narrow = compact || MediaQuery.sizeOf(context).width < 560;
    final rowExtent = QueueList.rowExtentFor(context, compact: compact);
    _rowExtent = rowExtent;

    return rows.when(
      // Edits re-fetch the window; keep rows visible meanwhile instead of
      // flashing a spinner.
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
        final effectiveQueueLength = playback.queueLength > 0 || data.isEmpty
            ? playback.queueLength
            : previewStart + data.length;
        _syncQueueSnapshot(
          data: data,
          previewStart: previewStart,
          version: playback.version,
          queueLength: effectiveQueueLength,
          isReloading: rows.isLoading,
          currentIndex: playback.queueIndex,
        );
        final itemCount = _shownLength;
        final shownVersion = _shownVersion;
        if (itemCount == 0 || (_seedRows.isEmpty && _pages.isEmpty)) {
          return Center(
            child: Text(
              l10n.arb.playerQueueIsEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }

        final scroll = _ensureScrollController(
          currentIndex: playback.queueIndex,
          itemCount: itemCount,
          rowExtent: rowExtent,
        );

        return Scrollbar(
          controller: scroll,
          child: ReorderableListView.builder(
            key: _listStorageKey,
            scrollController: scroll,
            itemExtent: rowExtent,
            scrollCacheExtent: ScrollCacheExtent.pixels(rowExtent * 12),
            padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
            buildDefaultDragHandles: false,
            proxyDecorator: (child, index, animation) => Material(
              elevation: 6,
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(LekisRadius.sm),
              child: child,
            ),
            onReorderItem: (oldIndex, newIndex) => _reorder(oldIndex, newIndex),
            itemCount: itemCount,
            itemBuilder: (context, displayIndex) {
              final sourceIndex = _mapOptimisticIndex(displayIndex);
              final row = _itemAt(sourceIndex, itemCount);
              if (row == null) {
                return _QueuePlaceholderRow(
                  key: ValueKey('mobile-queue.placeholder-$sourceIndex'),
                  compact: compact,
                  narrow: narrow,
                );
              }
              final removing = removals.isRemoving(
                displayIndex,
                shownVersion,
                playback.version,
              );
              final moveToNext =
                  rows.isLoading || _optimisticMove != null || removing
                  ? null
                  : queueMoveToNext(ref, displayIndex);
              final isCurrent = playback.queueIndex != null
                  ? displayIndex == playback.queueIndex
                  : row.id == playback.trackId;
              return _QueueRowTile(
                key: ValueKey('mobile-queue.row-$sourceIndex-${row.id}'),
                row: row,
                displayIndex: displayIndex,
                actualIndex: displayIndex,
                removalIndex: displayIndex,
                shownVersion: shownVersion,
                isCurrent: isCurrent,
                removing: removing,
                compact: compact,
                narrow: narrow,
                moveToNext: moveToNext,
                onPlay: () => actions.playQueueAt(displayIndex),
                onRemove: () {
                  if (mounted) {
                    removals.remove(this.context, displayIndex, shownVersion);
                  }
                },
                ref: ref,
              );
            },
          ),
        );
      },
    );
  }
}

/// Mobile queue sheet body with an `Up Next | History` switcher.
class QueueView extends StatefulWidget {
  const QueueView({super.key, this.onClose});

  /// Optional close callback shown in the sheet header when non-null.
  final VoidCallback? onClose;

  @override
  State<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends State<QueueView> {
  QueueTab _tab = QueueTab.upNext;
  final _jumpSignal = ValueNotifier<int>(0);

  @override
  void dispose() {
    _jumpSignal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final horizontalInset = MediaQuery.sizeOf(context).width >= 600
        ? LekisSpacing.lg
        : LekisSpacing.xl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalInset,
            0,
            horizontalInset,
            LekisSpacing.sm,
          ),
          child: Consumer(
            builder: (context, ref, _) {
              final queue = ref.watch(
                playbackProvider.select(
                  (s) => (length: s.queueLength, index: s.queueIndex),
                ),
              );
              return Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            _tab == QueueTab.history
                                ? l10n.arb.playerQueueHistory
                                : l10n.queue,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (_tab == QueueTab.upNext) ...[
                          const SizedBox(width: LekisSpacing.sm),
                          Text(
                            l10n.arb.playerTracks3(queue.length),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: context.lekisColors.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_tab == QueueTab.upNext && queue.index != null)
                    IconButton(
                      key: const ValueKey('queue-view.jump-to-current'),
                      tooltip: l10n.arb.playerJumpToNowPlaying,
                      onPressed: () => _jumpSignal.value++,
                      icon: const Icon(Icons.my_location_rounded),
                    ),
                  if (_tab == QueueTab.upNext)
                    const AutoplayToggleButton(
                      key: ValueKey('queue-view.autoplay'),
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      key: const ValueKey('queue-view.close'),
                      tooltip: l10n.arb.playerCloseQueue,
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              );
            },
          ),
        ),
        QueueTabSwitcher(
          selected: _tab,
          onSelected: (next) => setState(() => _tab = next),
          padding: EdgeInsets.fromLTRB(
            horizontalInset,
            0,
            horizontalInset,
            LekisSpacing.sm,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _tab == QueueTab.history
              ? const QueueHistoryList()
              : QueueList(jumpSignal: _jumpSignal),
        ),
      ],
    );
  }
}

/// Opens the queue: a right-hand side panel on expanded / wide windows and
/// on every desktop window, the familiar bottom sheet on medium / compact
/// phones and tablets.
Future<void> showQueueSheet(BuildContext context) {
  if (usesQueueSidePanel(context)) return showQueueSidePanel(context);
  return _showQueueBottomSheet(context);
}

Future<void> _showQueueBottomSheet(BuildContext context) {
  return showLekisSheet<void>(
    context,
    heightFactor: null,
    builder: (context) => Padding(
      // Keep the queue still while a covering editor raises its keyboard.
      padding: EdgeInsets.only(
        bottom: ModalRoute.isCurrentOf(context) == true
            ? MediaQuery.viewInsetsOf(context).bottom
            : 0,
      ),
      child: FractionallySizedBox(
        heightFactor: 1.0,
        child: QueueView(onClose: () => Navigator.of(context).maybePop()),
      ),
    ),
  );
}
