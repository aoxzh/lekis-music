// Compact queue preview used by the mobile bottom sheet. Wide windows use
// the full, paged QueuePanel instead.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/list_motion.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

class QueueList extends ConsumerStatefulWidget {
  const QueueList({super.key, this.compact = false});

  /// Dense rows for the 320 dp context panel.
  final bool compact;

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

  static const double _estimatedRowExtent = 68.0;

  @override
  void dispose() {
    _settleFallback?.cancel();
    _scroll.dispose();
    _motion.dispose();
    _filter.dispose();
    super.dispose();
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
    final start = queuePreviewStart(playback.queueLength, playback.queueIndex);
    final actions = ref.read(playerActionsProvider);
    final colors = context.lekisColors;
    final theme = Theme.of(context);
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
        child: Text(
          context.l10n.arb.playerFailedToLoadQueue,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
      data: (data) {
        final items = _present(data, start, playback.version);
        final shownVersion = _shownVersion;
        final shownStart = _shownStart;
        if (items.isEmpty) {
          return Center(
            child: Text(
              context.l10n.arb.playerQueueIsEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }
        final localCurrent = playback.queueIndex != null
            ? playback.queueIndex! - start
            : items.indexWhere((r) => r.id == playback.trackId);
        if (localCurrent >= 0 && localCurrent < items.length) {
          _scheduleInitialScrollToCurrent(localCurrent, items.length);
        }
        return ReorderableListView.builder(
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
                      row.title.isEmpty
                          ? context.l10n.arb.playerDeleted
                          : row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: isCurrent ? colors.accent : null,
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
                              color: colors.accent,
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
                              case 'remove':
                                if (mounted) {
                                  removals.remove(
                                    this.context,
                                    removalIndex,
                                    shownVersion,
                                  );
                                }
                            }
                          },
                          actions: () => [
                            if (moveToNext != null)
                              LekisMenuAction(
                                'next',
                                Icons.queue_play_next_rounded,
                                moveToNextLabel(context),
                              ),
                            LekisMenuAction(
                              'playlist',
                              Icons.playlist_add_rounded,
                              context.l10n.arb.playlistAddToPlaylist,
                            ),
                            LekisMenuAction(
                              'remove',
                              Icons.close_rounded,
                              context.l10n.arb.playerRemoveFromQueue,
                              destructive: true,
                              startsGroup: true,
                            ),
                          ],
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
            );
          },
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.xl,
            0,
            LekisSpacing.xl,
            LekisSpacing.sm,
          ),
          child: Consumer(
            builder: (context, ref, _) {
              final length = ref.watch(
                playbackProvider.select((s) => s.queueLength),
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
                            l10n.arb.playerTracks3(length),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: context.lekisColors.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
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
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.xl,
            0,
            LekisSpacing.xl,
            LekisSpacing.sm,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _tab == QueueTab.history
              ? const QueueHistoryList()
              : const QueueList(),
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
        child: QueueView(
          onClose: () => Navigator.of(context).maybePop(),
        ),
      ),
    ),
  );
}
