// Mobile playback queue bottom sheet, backed by the full paged queue list.
// Wide windows use the right-hand QueuePanel instead.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show PagedList;
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_filter.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_move_next.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_removals.dart';
import 'package:lekis/src/features/player/queue_stash_providers.dart';
import 'package:lekis/src/features/player/queue_stash_sheet.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show ListDensity, listDensityProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/shell/nav_icon.dart'
    show lekisNavForeground, lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/list_motion.dart';
import 'package:material_ui/material_ui.dart';

part 'queue_view_row.dart';

typedef _QueueExtentCacheKey = (
  bool compact,
  ListDensity density,
  TextDirection direction,
  TextScaler scaler,
  TextStyle? bodyMedium,
  TextStyle? bodySmall,
);

_QueueExtentCacheKey? _lastQueueExtentKey;
double? _lastQueueExtentValue;

class QueueList extends ConsumerStatefulWidget {
  const QueueList({
    super.key,
    this.compact = false,
    this.jumpSignal,
    this.filterController,
    this.filterFocusNode,
    this.showFilterInput = true,
    this.onCloseFilter,
    this.filterPadding = const EdgeInsets.symmetric(
      horizontal: LekisSpacing.sm,
    ),
    this.denseFilterInput = false,
  });

  /// Dense rows for narrow / compact panels.
  final bool compact;

  /// Optional signal incremented by [QueueView] to jump to the current track.
  final ValueListenable<int>? jumpSignal;

  /// Optional external filter controller owned by [QueueView].
  final TextEditingController? filterController;

  /// Optional focus node for the inline filter input.
  final FocusNode? filterFocusNode;

  /// Whether [QueueFilter]'s text input row is currently expanded.
  final bool showFilterInput;

  /// Called when the user closes a collapsible inline filter input.
  final VoidCallback? onCloseFilter;

  final EdgeInsetsGeometry filterPadding;
  final bool denseFilterInput;

  /// Baseline row height at 100% text scale.
  static const double defaultRowExtent = 68.0;

  /// Computes a fixed row height from active font metrics, [TextScaler], and
  /// density so `ReorderableListView.builder(itemExtent: ...)` scrolls
  /// accurately across 70%–200%+ font scaling without height estimation jitter.
  static double rowExtentFor(
    BuildContext context, {
    required bool compact,
    ListDensity density = ListDensity.comfortable,
  }) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final bodyMedium = theme.textTheme.bodyMedium;
    final bodySmall = theme.textTheme.bodySmall;
    final cacheKey = (
      compact,
      density,
      direction,
      scaler,
      bodyMedium,
      bodySmall,
    );
    if (_lastQueueExtentKey == cacheKey && _lastQueueExtentValue != null) {
      return _lastQueueExtentValue!;
    }

    double measureLine(TextStyle style) {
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

    final titleH = measureLine(bodyMedium ?? LekisText.callout);
    final artistH = measureLine(bodySmall ?? LekisText.caption);
    final dense = compact || density == ListDensity.compact;
    final verticalChrome = dense ? 22.0 : 30.0;
    final minHeight = dense ? 56.0 : defaultRowExtent;
    final extent = math.max(
      minHeight,
      (titleH + artistH + verticalChrome).ceilToDouble(),
    );
    _lastQueueExtentKey = cacheKey;
    _lastQueueExtentValue = extent;
    return extent;
  }

  @override
  ConsumerState<QueueList> createState() => _QueueListState();
}

class _QueueListState extends ConsumerState<QueueList>
    with SingleTickerProviderStateMixin {
  late final ListMotion _motion = ListMotion(vsync: this);
  ScrollController? _scroll;
  TextEditingController? _ownFilter;

  TextEditingController get _filter =>
      widget.filterController ?? (_ownFilter ??= TextEditingController());

  /// The list currently on screen. Each queue edit rebuilds [queueListProvider];
  /// keeping [_shown] visible while the new list loads its initial page avoids
  /// flashing a spinner and lets rows animate smoothly to their new positions.
  PagedList<TrackRowDto>? _shown;
  int _shownVersion = 0;

  /// O(1) optimistic drag-reorder overlay while waiting for the core reply.
  ({int from, int to, int version})? _optimisticMove;
  Timer? _settleFallback;

  double _rowExtent = QueueList.defaultRowExtent;

  ScrollController _ensureScrollController({
    required int? currentIndex,
    required int rowCount,
    required double rowExtent,
  }) {
    final existing = _scroll;
    if (existing != null) return existing;
    final initialOffset = currentIndex != null && rowCount > 0
        ? math.max(
            0.0,
            currentIndex.clamp(0, rowCount - 1) * rowExtent - rowExtent * 1.5,
          )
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
    _motion.dispose();
    _ownFilter?.dispose();
    super.dispose();
  }

  double _targetOffsetFor(
    ScrollController scroll,
    int currentIndex,
    double rowExtent,
  ) {
    final viewport = scroll.position.viewportDimension;
    final contextLead = math.min(
      rowExtent * 1.5,
      math.max(0.0, (viewport - rowExtent) / 2),
    );
    final raw = math.max(0.0, currentIndex * rowExtent - contextLead);
    return raw.clamp(0.0, scroll.position.maxScrollExtent).toDouble();
  }

  void _onJumpSignal() {
    if (!mounted) return;
    if (_filter.text.isNotEmpty) {
      _filter.clear();
    }
    final playback = ref.read(playbackProvider);
    final current = playback.queueIndex;
    if (current == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final scroll = _scroll;
      if (!mounted || scroll == null || !scroll.hasClients) return;
      final target = _targetOffsetFor(scroll, current, _rowExtent);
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

  int _sourceIndexFor(int displayedIndex, int activeVersion) {
    final move = _optimisticMove;
    if (move == null || move.version != activeVersion) return displayedIndex;
    final from = move.from;
    final to = move.to;
    if (displayedIndex == to) return from;
    if (from < to && displayedIndex >= from && displayedIndex < to) {
      return displayedIndex + 1;
    }
    if (from > to && displayedIndex > to && displayedIndex <= from) {
      return displayedIndex - 1;
    }
    return displayedIndex;
  }

  PagedList<TrackRowDto> _present(PagedList<TrackRowDto> latest, int version) {
    final shown = _shown;
    if (identical(latest, shown)) return latest;
    if (shown != null && latest.isInitialLoading) return shown;
    if (shown != null && latest.error == null) {
      _motion.listChanged(
        old: (i) => shown.peekAt(_sourceIndexFor(i, _shownVersion))?.id,
        oldLength: shown.itemCount,
        now: (i) => latest.peekAt(i)?.id,
        nowLength: latest.itemCount,
        animate: !lekisReduceMotion(context),
      );
    }
    _shownVersion = version;
    _optimisticMove = null;
    _settleFallback?.cancel();
    return _shown = latest;
  }

  /// If the core does not answer a drag reorder, restore the server order.
  void _armFallback() {
    _settleFallback?.cancel();
    _settleFallback = Timer(const Duration(seconds: 2), () {
      if (!mounted || _optimisticMove == null) return;
      setState(() {
        _optimisticMove = null;
      });
    });
  }

  void _reorder(int activeVersion, int from, int to) {
    if (from == to) return;
    // onReorderItem's [to] already accounts for the row leaving [from].
    setState(() {
      _optimisticMove = (from: from, to: to, version: activeVersion);
      // The dragged row was dropped in place by the list itself.
      _motion.settle();
    });
    _armFallback();
    ref.read(playerActionsProvider).moveQueueItem(from, to);
  }

  @override
  Widget build(BuildContext context) => QueueFilter(
    controller: _filter,
    focusNode: widget.filterFocusNode,
    showInput: widget.showFilterInput,
    onCloseInput: widget.onCloseFilter,
    inputPadding: widget.filterPadding,
    denseInput: widget.denseFilterInput,
    child: _body(context),
  );

  Widget _body(BuildContext context) {
    ref.watch(queueRemovalsProvider);
    final removals = ref.read(queueRemovalsProvider.notifier);
    final compact = widget.compact;
    final density = ref.watch(listDensityProvider);
    final rowExtent = QueueList.rowExtentFor(
      context,
      compact: compact,
      density: density,
    );
    _rowExtent = rowExtent;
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
    final latest = ref.watch(queueListProvider);
    final actions = ref.read(playerActionsProvider);
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Phone-width sheets: tighter insets so the title keeps its room next to
    // the heart, menu and drag handle.
    final narrow = compact || MediaQuery.sizeOf(context).width < 560;

    return ListenableBuilder(
      listenable: latest,
      builder: (context, _) {
        final list = _present(latest, playback.version);
        final shownVersion = _shownVersion;
        if (playback.queueLength == 0 || list.isEmpty) {
          return Center(
            child: Text(
              l10n.arb.playerQueueIsEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }
        if (list.error != null && (list.itemCount == 0 || !list.hasAnyPage)) {
          return Center(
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
                  onPressed: list.retry,
                  child: Text(l10n.arb.actionRetry),
                ),
              ],
            ),
          );
        }
        if (list.isInitialLoading) {
          return const Center(
            child: SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }

        final rowCount = list.itemCount;
        final isReloading = !identical(list, latest);
        final hasOptimisticMove =
            _optimisticMove != null && _optimisticMove!.version == shownVersion;
        final scroll = _ensureScrollController(
          currentIndex: playback.queueIndex,
          rowCount: rowCount,
          rowExtent: rowExtent,
        );

        return Scrollbar(
          controller: scroll,
          interactive: true,
          child: ReorderableListView.builder(
            key: const PageStorageKey<String>('mobile-queue.list'),
            scrollController: scroll,
            itemExtent: rowExtent,
            padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
            buildDefaultDragHandles: false,
            proxyDecorator: (child, index, animation) => Material(
              elevation: 6,
              color: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(LekisRadius.sm),
              child: child,
            ),
            onReorderItem: (oldIndex, newIndex) =>
                _reorder(shownVersion, oldIndex, newIndex),
            itemCount: rowCount,
            itemBuilder: (context, i) {
              final sourceIndex = _sourceIndexFor(i, shownVersion);
              final row = list.itemAt(sourceIndex);
              if (row == null) {
                return _QueuePlaceholderRow(
                  key: ValueKey('mobile-queue.placeholder-$sourceIndex'),
                  compact: compact,
                  narrow: narrow,
                );
              }
              final removing = removals.isRemoving(
                sourceIndex,
                shownVersion,
                playback.version,
              );
              final moveToNext = isReloading || hasOptimisticMove || removing
                  ? null
                  : queueMoveToNext(ref, i);
              final isCurrent = playback.queueIndex != null
                  ? sourceIndex == playback.queueIndex
                  : row.id == playback.trackId;
              return ListMotionRow(
                key: ValueKey('mobile-queue.row-$sourceIndex-${row.id}'),
                motion: _motion,
                index: i,
                child: _QueueRowTile(
                  row: row,
                  displayIndex: i,
                  actualIndex: sourceIndex,
                  removalIndex: sourceIndex,
                  shownVersion: shownVersion,
                  isCurrent: isCurrent,
                  removing: removing,
                  compact: compact,
                  narrow: narrow,
                  moveToNext: moveToNext,
                  onPlay: () => actions.playQueueAt(i),
                  onRemove: () {
                    if (mounted) {
                      removals.remove(this.context, sourceIndex, shownVersion);
                    }
                  },
                  ref: ref,
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Mobile / DAP queue sheet body with a single compact header bar:
/// Saved Queues, History toggle, collapsible Search filter, Jump to Current,
/// Autoplay, and Close — reclaiming ~150 dp of vertical list space.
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
  final _filter = TextEditingController();
  final _filterFocus = FocusNode();
  bool _filterOpen = false;
  bool _hasFilterQuery = false;

  @override
  void initState() {
    super.initState();
    _filter.addListener(_syncFilterQuery);
  }

  void _syncFilterQuery() {
    final hasQuery = _filter.text.trim().isNotEmpty;
    if (hasQuery != _hasFilterQuery && mounted) {
      setState(() => _hasFilterQuery = hasQuery);
    }
  }

  void _toggleFilter() {
    if (_filterOpen) {
      _filterFocus.unfocus();
      setState(() => _filterOpen = false);
      return;
    }
    setState(() {
      _tab = QueueTab.upNext;
      _filterOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _filterOpen) {
        _filterFocus.requestFocus();
      }
    });
  }

  void _closeFilter() {
    _filterFocus.unfocus();
    if (_filterOpen && mounted) {
      setState(() => _filterOpen = false);
    }
  }

  void _toggleHistory() {
    _filterFocus.unfocus();
    setState(() {
      _tab = _tab == QueueTab.history ? QueueTab.upNext : QueueTab.history;
    });
  }

  void _jumpToCurrent() {
    if (_filterOpen) {
      _filterFocus.unfocus();
      setState(() => _filterOpen = false);
    }
    _jumpSignal.value++;
  }

  @override
  void dispose() {
    _filter.removeListener(_syncFilterQuery);
    _filter.dispose();
    _filterFocus.dispose();
    _jumpSignal.dispose();
    super.dispose();
  }

  ButtonStyle _headerIconStyle(
    BuildContext context, {
    required double width,
    required bool selected,
  }) {
    final colors = context.lekisColors;
    final buttonWidth = width < 360
        ? 34.0
        : width < 420
        ? 38.0
        : 42.0;
    final buttonHeight = width < 420 ? 40.0 : 44.0;
    final iconSize = width < 360 ? 19.0 : 20.0;
    final base = IconButton.styleFrom(
      iconSize: iconSize,
      padding: EdgeInsets.zero,
      minimumSize: Size(buttonWidth, buttonHeight),
      fixedSize: Size(buttonWidth, buttonHeight),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
    return selected
        ? base.copyWith(
            foregroundColor: WidgetStatePropertyAll(
              lekisNavForeground(context),
            ),
            backgroundColor: WidgetStatePropertyAll(colors.accentSoft),
          )
        : base.copyWith(
            foregroundColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
          );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arb = l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final leftInset = screenWidth < 360 ? LekisSpacing.md : LekisSpacing.lg;
    final rightInset = screenWidth < 360 ? LekisSpacing.xs : LekisSpacing.sm;
    final baseIconStyle = _headerIconStyle(
      context,
      width: screenWidth,
      selected: false,
    );
    final selectedIconStyle = _headerIconStyle(
      context,
      width: screenWidth,
      selected: true,
    );
    final isHistory = _tab == QueueTab.history;
    final filterActive = _filterOpen || _hasFilterQuery;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            leftInset,
            0,
            rightInset,
            LekisSpacing.xs,
          ),
          child: Consumer(
            builder: (context, ref, _) {
              final queue = ref.watch(
                playbackProvider.select(
                  (s) => (length: s.queueLength, index: s.queueIndex),
                ),
              );
              final activeStash = ref.watch(activeQueueStashProvider);
              final stashCount = ref.watch(
                queueStashesProvider.select((a) => a.value?.length ?? 0),
              );
              final hasActiveStash = activeStash != null;
              final stashTooltip = hasActiveStash
                  ? '${activeStash.name} · ${arb.queueStashBarTooltip}'
                  : stashCount > 0
                  ? '${arb.queueStashUnsavedCount(stashCount)} · ${arb.queueStashBarTooltip}'
                  : arb.queueStashBarTooltip;

              return Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isHistory ? arb.playerQueueHistory : l10n.queue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!isHistory)
                          Text(
                            arb.playerTracks3(queue.length),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Semantics(
                    selected: hasActiveStash,
                    child: IconButton(
                      key: const ValueKey('queue-view.stash'),
                      isSelected: hasActiveStash,
                      tooltip: stashTooltip,
                      style: hasActiveStash ? selectedIconStyle : baseIconStyle,
                      onPressed: () => showQueueStashSheet(context),
                      icon: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            hasActiveStash
                                ? Icons.bookmark_rounded
                                : Icons.bookmarks_outlined,
                          ),
                          if (hasActiveStash)
                            Positioned(
                              top: -1,
                              right: -2,
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: colors.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Semantics(
                    toggled: isHistory,
                    child: IconButton(
                      key: const ValueKey('queue-view.history-toggle'),
                      isSelected: isHistory,
                      tooltip: isHistory
                          ? arb.playerQueueUpNext
                          : arb.playerQueueHistory,
                      style: isHistory ? selectedIconStyle : baseIconStyle,
                      onPressed: _toggleHistory,
                      icon: const Icon(Icons.history_rounded),
                    ),
                  ),
                  if (!isHistory)
                    Semantics(
                      toggled: filterActive,
                      child: IconButton(
                        key: const ValueKey('queue-view.filter-toggle'),
                        isSelected: filterActive,
                        tooltip: arb.playerFilterQueue,
                        style: filterActive ? selectedIconStyle : baseIconStyle,
                        onPressed: _toggleFilter,
                        icon: const Icon(Icons.search_rounded),
                      ),
                    ),
                  if (!isHistory && queue.index != null)
                    IconButton(
                      key: const ValueKey('queue-view.jump-to-current'),
                      tooltip: arb.playerJumpToNowPlaying,
                      style: baseIconStyle,
                      onPressed: _jumpToCurrent,
                      icon: const Icon(Icons.my_location_rounded),
                    ),
                  if (!isHistory)
                    AutoplayToggleButton(
                      key: const ValueKey('queue-view.autoplay'),
                      style: baseIconStyle,
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      key: const ValueKey('queue-view.close'),
                      tooltip: arb.playerCloseQueue,
                      style: baseIconStyle,
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              );
            },
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: isHistory
              ? const QueueHistoryList()
              : QueueList(
                  jumpSignal: _jumpSignal,
                  filterController: _filter,
                  filterFocusNode: _filterFocus,
                  showFilterInput: _filterOpen,
                  onCloseFilter: _closeFilter,
                  filterPadding: EdgeInsets.fromLTRB(
                    leftInset,
                    LekisSpacing.xs,
                    leftInset,
                    LekisSpacing.xs,
                  ),
                  denseFilterInput: true,
                ),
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
