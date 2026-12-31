// Desktop playback queue: a 320 dp right-hand panel with the whole queue.
//
// It replaces the compact bottom sheet on expanded / wide windows and is also
// embedded as the third Now Playing pane (cover | controls | queue).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show PagedList, artistIdForNameProvider;
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/autoplay_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_filter.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_move_next.dart';
import 'package:lekis/src/features/player/queue_removals.dart';
import 'package:lekis/src/features/player/queue_stash_sheet.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show ListDensity, listDensityProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/duration_text.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart'
    show lekisNavForeground, lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/list_motion.dart';
import 'package:lekis/src/widgets/progress_dialog.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

part 'queue_panel_actions.dart';
part 'queue_panel_widgets.dart';

/// Paged queue list with current-item highlight and explicit row actions.
class QueuePanel extends ConsumerStatefulWidget {
  const QueuePanel({
    super.key,
    this.onClose,
    this.embedded = true,
    this.showHeader = true,
  });

  /// Width of the desktop queue panel.
  static const double width = LekisSizes.desktopQueuePanelWidth;

  /// Header close button (embedded pane / modal side panel). `null` hides it.
  final VoidCallback? onClose;

  /// Embedded panels paint a side border; modal panels rely on the dialog.
  final bool embedded;

  /// `false` nests the list under an existing tab header.
  final bool showHeader;

  /// Baseline row height at 100% text scale and comfortable density (64 dp).
  static const double rowExtent = LekisSizes.listArtwork + LekisSpacing.sm * 2;

  static (ListDensity, TextDirection, TextScaler, TextStyle?, TextStyle?)?
  _lastRowExtentKey;
  static double? _lastRowExtentValue;

  /// Computes the queue row height from actual font metrics, active
  /// [TextScaler], and [density]. Shared between `ListView.itemExtent` and
  /// "Locate Current Track" scroll offset calculation so jumping lands
  /// accurately in view across 100%–200%+ text scaling.
  static double rowExtentFor(
    BuildContext context, {
    ListDensity density = ListDensity.comfortable,
  }) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final bodyMedium = theme.textTheme.bodyMedium;
    final bodySmall = theme.textTheme.bodySmall;
    final cacheKey = (density, direction, scaler, bodyMedium, bodySmall);
    if (_lastRowExtentKey == cacheKey && _lastRowExtentValue != null) {
      return _lastRowExtentValue!;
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
    final isCompact = density == ListDensity.compact;
    final lineGap = isCompact ? 0.0 : LekisSpacing.xxs;
    final verticalChrome = isCompact ? 14.0 : 24.0;
    final minHeight = isCompact ? 52.0 : rowExtent;
    final extent = math.max(
      minHeight,
      (titleH + artistH + lineGap + verticalChrome).ceilToDouble(),
    );
    _lastRowExtentKey = cacheKey;
    _lastRowExtentValue = extent;
    return extent;
  }

  @override
  ConsumerState<QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends ConsumerState<QueuePanel>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _filter = TextEditingController();
  final _filterFocus = FocusNode();
  late final ListMotion _motion = ListMotion(vsync: this);

  /// The list on screen. Each queue edit rebuilds [queueListProvider]; the
  /// previous rows stay up until the new list has its first page, then the
  /// rows slide / fade to their new places instead of flashing a spinner.
  PagedList<TrackRowDto>? _shown;
  int _shownVersion = 0;
  bool _jumpedToCurrent = false;
  double _rowExtent = QueuePanel.rowExtent;
  QueueTab _tab = QueueTab.upNext;

  @override
  void dispose() {
    _scroll.dispose();
    _filter.dispose();
    _filterFocus.dispose();
    _motion.dispose();
    super.dispose();
  }

  PagedList<TrackRowDto> _present(PagedList<TrackRowDto> latest, int version) {
    final shown = _shown;
    if (identical(latest, shown)) return latest;
    if (shown != null && latest.isInitialLoading) return shown;
    if (shown != null && latest.error == null) {
      _motion.listChanged(
        old: (i) => shown.peekAt(i)?.id,
        oldLength: shown.itemCount,
        now: (i) => latest.peekAt(i)?.id,
        nowLength: latest.itemCount,
        animate: !lekisReduceMotion(context),
      );
    }
    _shownVersion = version;
    return _shown = latest;
  }

  double _targetOffsetFor(int currentIndex, double rowExtent) {
    final viewport = _scroll.position.viewportDimension;
    final contextLead = math.min(
      rowExtent * 2,
      math.max(0.0, (viewport - rowExtent) / 2),
    );
    final raw = math.max(0.0, currentIndex * rowExtent - contextLead);
    return raw.clamp(0.0, _scroll.position.maxScrollExtent).toDouble();
  }

  void _scheduleJump(int? currentIndex, int rowCount, double rowExtent) {
    if (_jumpedToCurrent || currentIndex == null || rowCount == 0) return;
    _jumpedToCurrent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_targetOffsetFor(currentIndex, _rowExtent));
    });
  }

  void _jumpToCurrent(int? currentIndex) {
    if (_filter.text.isNotEmpty) {
      _jumpedToCurrent = false;
      _filter.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || currentIndex == null || !_scroll.hasClients) return;
        _scroll.jumpTo(_targetOffsetFor(currentIndex, _rowExtent));
      });
      return;
    }
    if (currentIndex == null || !_scroll.hasClients) return;
    final clamped = _targetOffsetFor(currentIndex, _rowExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(clamped);
    } else {
      _scroll.animateTo(
        clamped,
        duration: LekisMotion.normal,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(queueRemovalsProvider);
    final removals = ref.read(queueRemovalsProvider.notifier);
    final version = ref.watch(playbackProvider.select((s) => s.queueVersion));

    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final density = ref.watch(listDensityProvider);
    final rowExtent = QueuePanel.rowExtentFor(context, density: density);
    _rowExtent = rowExtent;
    final queueLength = ref.watch(
      playbackProvider.select((s) => s.queueLength),
    );
    final currentIndex = ref.watch(
      playbackProvider.select((s) => s.queueIndex),
    );
    final latest = ref.watch(queueListProvider);
    // Over artwork the page behind is already blurred: the panel is the
    // theme's translucent glass fill with its rim, not an opaque sheet.
    final surface = context.lekisSurface;
    final panelColor = surface.onMedia
        ? surface.panel
        : Color.alphaBlend(
            colors.surfaceElevated.withValues(alpha: 0.92),
            theme.colorScheme.surface,
          );
    final rim = surface.onMedia ? surface.panelBorder : colors.outline;
    // Embedded panes only need the seam to the content on their left; the
    // modal side panel separates from the artwork on every edge it has.
    final Border? border;
    if (widget.embedded) {
      border = Border(left: BorderSide(color: rim));
    } else if (surface.onMedia) {
      border = Border.fromBorderSide(BorderSide(color: rim));
    } else {
      border = null;
    }

    return Material(
      key: const ValueKey('queue-panel'),
      color: panelColor,
      child: DecoratedBox(
        decoration: BoxDecoration(border: border),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHeader) ...[
              _QueueHeader(
                tab: _tab,
                length: queueLength,
                onCopy: _tab == QueueTab.upNext && queueLength > 0
                    ? () => _copyQueue(context)
                    : null,
                onSaveAsPlaylist: _tab == QueueTab.upNext && queueLength > 0
                    ? () => _saveQueueAsPlaylist(context)
                    : null,
                onSaveQueueSession: _tab == QueueTab.upNext && queueLength > 0
                    ? () => _saveQueueSession(context)
                    : null,
                onClear: _tab == QueueTab.upNext && queueLength > 0
                    ? () => _confirmClear(context)
                    : null,
                onShuffleUpcoming:
                    _tab != QueueTab.upNext ||
                        currentIndex == null ||
                        currentIndex + 2 >= queueLength
                    ? null
                    : () => _shuffleUpcoming(context),
                onClearUpcoming:
                    _tab != QueueTab.upNext ||
                        currentIndex == null ||
                        currentIndex + 1 >= queueLength
                    ? null
                    : () => _clearUpcoming(context),
                onDedupe: _tab == QueueTab.upNext && queueLength >= 2
                    ? () => _dedupeQueue(context)
                    : null,
                onInfo: _tab == QueueTab.upNext && queueLength > 0
                    ? () => _showQueueInfo(context)
                    : null,
                onFind: _tab == QueueTab.upNext && queueLength > 0
                    ? _filterFocus.requestFocus
                    : null,
                onJumpToCurrent: _tab == QueueTab.upNext && currentIndex != null
                    ? () => _jumpToCurrent(currentIndex)
                    : null,
                onClose: widget.onClose,
              ),
              const QueueStashBar(),
              QueueTabSwitcher(
                selected: _tab,
                onSelected: (next) => setState(() => _tab = next),
              ),
              Divider(height: 1, color: colors.outline.withValues(alpha: 0.5)),
            ],
            Expanded(
              child: _tab == QueueTab.history
                  ? const QueueHistoryList(compact: true)
                  : QueueFilter(
                      controller: _filter,
                      focusNode: _filterFocus,
                      child: ListenableBuilder(
                        listenable: latest,
                        builder: (context, _) {
                          final list = _present(latest, version);
                          final shownVersion = _shownVersion;
                          if (queueLength == 0) {
                            return _QueueEmpty(
                              message: context.l10n.arb.playerQueueIsEmpty,
                              colors: colors,
                              theme: theme,
                            );
                          }
                          if (list.error != null &&
                              (list.itemCount == 0 || !list.hasAnyPage)) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    context.l10n.arb.playerFailedToLoadQueue,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: LekisSpacing.sm),
                                  TextButton(
                                    onPressed: list.retry,
                                    child: Text(context.l10n.arb.actionRetry),
                                  ),
                                ],
                              ),
                            );
                          }
                          if (list.isInitialLoading) {
                            return const Center(
                              child: SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            );
                          }

                          final rowCount = list.itemCount;
                          _scheduleJump(currentIndex, rowCount, rowExtent);

                          return Scrollbar(
                            controller: _scroll,
                            interactive: true,
                            child: ListView.builder(
                              key: const ValueKey('queue-panel.list'),
                              controller: _scroll,
                              itemExtent: rowExtent,
                              scrollCacheExtent: ScrollCacheExtent.pixels(
                                rowExtent * 10,
                              ),
                              itemCount: rowCount,
                              itemBuilder: (context, index) {
                                final row = list.itemAt(index);
                                if (row == null) {
                                  return _QueueRowPlaceholder(colors: colors);
                                }
                                final removing = removals.isRemoving(
                                  index,
                                  shownVersion,
                                  version,
                                );
                                void remove() {
                                  if (mounted) {
                                    removals.remove(
                                      this.context,
                                      index,
                                      shownVersion,
                                    );
                                  }
                                }

                                final moveToNext =
                                    identical(list, latest) && !removing
                                    ? queueMoveToNext(ref, index)
                                    : null;
                                return ListMotionRow(
                                  key: ValueKey(
                                    'queue-panel.entry-$index-${row.id}',
                                  ),
                                  motion: _motion,
                                  index: index,
                                  child: AnimatedSlide(
                                    offset: removing
                                        ? const Offset(0.15, 0)
                                        : Offset.zero,
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : LekisMotion.fast,
                                    child: AnimatedOpacity(
                                      opacity: removing ? 0 : 1,
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : LekisMotion.fast,
                                      child: _QueueRow(
                                        key: ValueKey('queue-panel.row-$index'),
                                        index: index,
                                        row: row,
                                        current: index == currentIndex,
                                        density: density,
                                        showDivider:
                                            index != currentIndex &&
                                            index + 1 != currentIndex &&
                                            index + 1 < rowCount,
                                        onPlay: () => ref
                                            .read(playerActionsProvider)
                                            .playQueueAt(index),
                                        onMenu: (pointer) => _showRowMenu(
                                          context,
                                          row,
                                          index,
                                          moveToNext,
                                          remove,
                                          shownVersion,
                                          pointer,
                                        ),
                                        onRemove: remove,
                                        onMoveUp: index > 0
                                            ? () => ref
                                                  .read(playerActionsProvider)
                                                  .moveQueueItem(
                                                    index,
                                                    index - 1,
                                                  )
                                            : null,
                                        onMoveDown: index + 1 < rowCount
                                            ? () => ref
                                                  .read(playerActionsProvider)
                                                  .moveQueueItem(
                                                    index,
                                                    index + 1,
                                                  )
                                            : null,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Slide-in right-hand queue for wide windows (player bar, long press, ...).
Future<void> showQueueSidePanel(BuildContext context) {
  final reduceMotion = lekisReduceMotion(context);
  // `showGeneralDialog` does not capture inherited themes, so the panel would
  // fall back to the app's opaque palette over the Now Playing artwork. Keep
  // the caller's theme (on-media glass over artwork) around the page.
  final theme = Theme.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.l10n.arb.playerCloseQueue,
    barrierColor: context.lekisColors.scrim,
    transitionDuration: reduceMotion ? Duration.zero : LekisMotion.normal,
    pageBuilder: (context, _, _) => Theme(
      data: theme,
      child: Align(
        alignment: Alignment.centerRight,
        child: SafeArea(
          left: false,
          child: SizedBox(
            width: QueuePanel.width,
            height: double.infinity,
            child: QueuePanel(
              embedded: false,
              onClose: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.12, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// True on expanded / wide windows and on desktop (which has no bottom
/// sheets), where the queue is a side panel.
bool usesQueueSidePanel(BuildContext context) =>
    !UiProfile.current.prefersSheets ||
    context.widthClass >= WindowWidthClass.expanded;
