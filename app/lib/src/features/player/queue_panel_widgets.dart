part of 'queue_panel.dart';

class _QueueInfoSheet extends StatefulWidget {
  const _QueueInfoSheet({required this.length, required this.currentIndex});

  final int length;
  final int? currentIndex;

  @override
  State<_QueueInfoSheet> createState() => _QueueInfoSheetState();
}

class _QueueInfo {
  const _QueueInfo({
    required this.total,
    required this.totalMs,
    required this.upcoming,
    required this.upcomingMs,
  });

  final int total;
  final int totalMs;
  final int upcoming;
  final int upcomingMs;
}

class _QueueInfoSheetState extends State<_QueueInfoSheet> {
  late Future<_QueueInfo> _future = _load();

  Future<_QueueInfo> _load() async {
    var total = 0;
    var totalMs = 0;
    var upcoming = 0;
    var upcomingMs = 0;
    final current = widget.currentIndex;
    var offset = 0;
    while (offset < widget.length) {
      final page = await core.queueItems(
        offset: offset,
        limit: math.min(500, widget.length - offset),
      );
      if (page.isEmpty) break;
      for (var i = 0; i < page.length; i++) {
        final index = offset + i;
        final ms = page[i].durationMs.toInt();
        total++;
        totalMs += ms;
        if (current != null && index > current) {
          upcoming++;
          upcomingMs += ms;
        }
      }
      offset += page.length;
      if (page.length < 500) break;
    }
    return _QueueInfo(
      total: total,
      totalMs: totalMs,
      upcoming: upcoming,
      upcomingMs: upcomingMs,
    );
  }

  void _retry() {
    setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          LekisSpacing.xl,
          0,
          LekisSpacing.xl,
          LekisSpacing.xl,
        ),
        child: FutureBuilder<_QueueInfo>(
          future: _future,
          builder: (context, snapshot) {
            final info = snapshot.data;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.l10n.arb.playerQueueInfo,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: LekisSpacing.md),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: LekisSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (snapshot.hasError)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.l10n.arb.playerFailedToReadQueue(
                          '${snapshot.error}',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: LekisSpacing.sm),
                      TextButton(
                        onPressed: _retry,
                        child: Text(context.l10n.arb.actionRetry),
                      ),
                    ],
                  )
                else if (info != null) ...[
                  _QueueInfoRow(
                    icon: Icons.queue_music_rounded,
                    label: context.l10n.arb.playerTotalTracks,
                    value: context.l10n.arb.playerTracks(info.total),
                  ),
                  _QueueInfoRow(
                    icon: Icons.timer_outlined,
                    label: context.l10n.arb.playerTotalTime,
                    value: formatTotalDuration(
                      Duration(milliseconds: info.totalMs),
                    ),
                  ),
                  if (widget.currentIndex != null) ...[
                    const Divider(height: 1),
                    _QueueInfoRow(
                      icon: Icons.playlist_play_rounded,
                      label: context.l10n.arb.playerAfterCurrent,
                      value: context.l10n.arb.playerTracks2(
                        info.upcoming,
                        formatTotalDuration(
                          Duration(milliseconds: info.upcomingMs),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _QueueInfoRow extends StatelessWidget {
  const _QueueInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: LekisSpacing.md),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: LekisText.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

enum _QueueRowAction {
  next,
  album,
  artist,
  love,
  playlist,
  download,
  locateInLibraryFolder,
  revealInFolder,
  up,
  down,
  top,
  bottom,
  remove,
  deleteFromDisk,
}

enum _QueueHeaderAction {
  info,
  find,
  copy,
  saveAsPlaylist,
  saveQueueSession,
  shuffleUpcoming,
  clearUpcoming,
  dedupe,
  clear,
}

/// Compact `∞` Autoplay / Infinite Radio toggle button shared by desktop
/// [QueuePanel] and mobile [QueueView] headers.
class AutoplayToggleButton extends ConsumerWidget {
  const AutoplayToggleButton({super.key, this.style});

  /// Optional base button style; defaults to [LekisButtonStyles.compactIcon].
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(autoplayEnabledProvider);
    final colors = context.lekisColors;
    final arb = context.l10n.arb;
    final baseStyle = style ?? LekisButtonStyles.compactIcon(context);
    final effectiveStyle = enabled
        ? baseStyle.copyWith(
            foregroundColor: WidgetStatePropertyAll(
              lekisNavForeground(context),
            ),
            backgroundColor: WidgetStatePropertyAll(colors.accentSoft),
          )
        : baseStyle.copyWith(
            foregroundColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
          );

    return Semantics(
      toggled: enabled,
      child: IconButton(
        isSelected: enabled,
        tooltip: arb.playerAutoplay,
        style: effectiveStyle,
        onPressed: () async {
          bool next;
          try {
            next = await ref.read(autoplayEnabledProvider.notifier).toggle();
          } catch (_) {
            return;
          }
          if (!context.mounted) return;
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  next ? arb.playerAutoplayEnabled : arb.playerAutoplayDisabled,
                ),
                duration: const Duration(seconds: 2),
              ),
            );
        },
        icon: const Icon(Icons.all_inclusive_rounded),
      ),
    );
  }
}

class _QueueHeader extends StatelessWidget {
  const _QueueHeader({
    required this.tab,
    required this.length,
    this.onCopy,
    this.onSaveAsPlaylist,
    this.onSaveQueueSession,
    this.onClear,
    this.onClearUpcoming,
    this.onShuffleUpcoming,
    this.onDedupe,
    this.onInfo,
    this.onFind,
    this.onJumpToCurrent,
    this.onClose,
  });

  final QueueTab tab;
  final int length;
  final VoidCallback? onCopy;
  final VoidCallback? onSaveAsPlaylist;
  final VoidCallback? onSaveQueueSession;
  final VoidCallback? onClear;
  final VoidCallback? onClearUpcoming;
  final VoidCallback? onShuffleUpcoming;
  final VoidCallback? onDedupe;
  final VoidCallback? onInfo;
  final VoidCallback? onFind;
  final VoidCallback? onJumpToCurrent;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        0,
        onClose == null ? LekisSpacing.lg : LekisSpacing.sm,
        LekisSpacing.xs,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: LekisSizes.touchTargetMin),
        child: Row(
          children: [
            Icon(
              tab == QueueTab.history
                  ? Icons.history_rounded
                  : Icons.queue_music_rounded,
              size: LekisSpacing.xl,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: LekisSpacing.sm),
            // The title shrinks (ellipsised) before the actions do, so the
            // header still fits narrow panels at large text sizes.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      tab == QueueTab.history
                          ? context.l10n.arb.playerQueueHistory
                          : context.l10n.queue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (tab == QueueTab.upNext) ...[
                    const SizedBox(width: LekisSpacing.xs),
                    _CountBadge(count: length),
                  ],
                ],
              ),
            ),
            if (tab == QueueTab.upNext)
              const AutoplayToggleButton(key: ValueKey('queue-panel.autoplay')),
            if (onInfo != null ||
                onFind != null ||
                onCopy != null ||
                onSaveAsPlaylist != null ||
                onSaveQueueSession != null ||
                onShuffleUpcoming != null ||
                onClearUpcoming != null ||
                onDedupe != null ||
                onClear != null)
              LekisActionMenuButton<_QueueHeaderAction>(
                title: context.l10n.queue,
                key: const ValueKey('queue-panel.more'),
                tooltip: context.l10n.arb.playerQueueActions,
                compact: true,

                onSelected: (action) {
                  switch (action) {
                    case _QueueHeaderAction.info:
                      onInfo?.call();
                    case _QueueHeaderAction.find:
                      onFind?.call();
                    case _QueueHeaderAction.copy:
                      onCopy?.call();
                    case _QueueHeaderAction.saveAsPlaylist:
                      onSaveAsPlaylist?.call();
                    case _QueueHeaderAction.saveQueueSession:
                      onSaveQueueSession?.call();
                    case _QueueHeaderAction.shuffleUpcoming:
                      onShuffleUpcoming?.call();
                    case _QueueHeaderAction.clearUpcoming:
                      onClearUpcoming?.call();
                    case _QueueHeaderAction.dedupe:
                      onDedupe?.call();
                    case _QueueHeaderAction.clear:
                      onClear?.call();
                  }
                },
                actions: () => [
                  if (onInfo != null)
                    LekisMenuAction(
                      _QueueHeaderAction.info,
                      Icons.info_outline_rounded,
                      context.l10n.arb.playerQueueInfo,
                    ),
                  if (onFind != null)
                    LekisMenuAction(
                      _QueueHeaderAction.find,
                      Icons.search_rounded,
                      context.l10n.arb.playerFindInQueue,
                    ),
                  if (onCopy != null)
                    LekisMenuAction(
                      _QueueHeaderAction.copy,
                      Icons.content_copy_rounded,
                      context.l10n.arb.playerCopyQueue,
                      startsGroup: true,
                    ),
                  if (onSaveAsPlaylist != null)
                    LekisMenuAction(
                      _QueueHeaderAction.saveAsPlaylist,
                      Icons.playlist_add_rounded,
                      context.l10n.arb.playlistSaveAsPlaylist,
                    ),
                  if (onSaveQueueSession != null)
                    LekisMenuAction(
                      _QueueHeaderAction.saveQueueSession,
                      Icons.bookmark_add_outlined,
                      context.l10n.arb.queueStashSaveCurrent,
                    ),
                  if (onShuffleUpcoming != null)
                    LekisMenuAction(
                      _QueueHeaderAction.shuffleUpcoming,
                      Icons.shuffle_rounded,
                      context.l10n.arb.playerShuffleUpcoming,
                      startsGroup: true,
                    ),
                  if (onClearUpcoming != null)
                    LekisMenuAction(
                      _QueueHeaderAction.clearUpcoming,
                      Icons.playlist_remove_rounded,
                      context.l10n.arb.playerClearUpcoming,
                      destructive: true,
                    ),
                  if (onDedupe != null)
                    LekisMenuAction(
                      _QueueHeaderAction.dedupe,
                      Icons.filter_alt_off_rounded,
                      context.l10n.arb.playlistRemoveDuplicates,
                      destructive: true,
                    ),
                  if (onClear != null)
                    LekisMenuAction(
                      _QueueHeaderAction.clear,
                      Icons.delete_sweep_outlined,
                      context.l10n.arb.playerClearQueue,
                      destructive: true,
                      startsGroup: true,
                    ),
                ],
              ),
            if (onJumpToCurrent != null)
              IconButton(
                key: const ValueKey('queue-panel.jump-current'),
                tooltip: context.l10n.arb.playerJumpToNowPlaying,
                style: LekisButtonStyles.compactIcon(context),
                onPressed: onJumpToCurrent,
                icon: const Icon(Icons.my_location_rounded),
              ),
            if (onClose != null)
              IconButton(
                tooltip: context.l10n.hideQueue,
                style: LekisButtonStyles.compactIcon(context),
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    // Material's badge follows the theme (accent pill, tabular label), so the
    // header count matches the queue toggle on the artwork.
    return Badge(
      key: const ValueKey('queue-panel.count'),
      label: Text('$count'),
    );
  }
}

class _QueueRow extends StatefulWidget {
  const _QueueRow({
    super.key,
    required this.index,
    required this.row,
    required this.current,
    required this.density,
    required this.showDivider,
    required this.onPlay,
    required this.onMenu,
    required this.onRemove,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final int index;
  final TrackRowDto row;
  final bool current;
  final ListDensity density;
  final bool showDivider;
  final VoidCallback onPlay;
  final ValueChanged<Offset?> onMenu;
  final VoidCallback onRemove;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  final _moreKey = GlobalKey();
  bool _hovered = false;
  bool _focused = false;

  bool get _showQuickActions => _hovered || _focused;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
  }

  void _openMoreMenu() {
    final box = _moreKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && UiProfile.current.isDesktop) {
      final anchor = box.localToGlobal(Offset(box.size.width, box.size.height));
      widget.onMenu(anchor);
      return;
    }
    widget.onMenu(null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final isDark = theme.brightness == Brightness.dark;
    final row = widget.row;
    final current = widget.current;
    final isCompact = widget.density == ListDensity.compact;
    final artSize = isCompact ? 32.0 : LekisSizes.listArtwork - LekisSpacing.md;
    final verticalMargin = isCompact ? 1.0 : LekisSpacing.xxs;
    final lineGap = isCompact ? 0.0 : LekisSpacing.xxs;
    final currentBg = Color.alphaBlend(
      colors.accent.withValues(alpha: isDark ? 0.22 : 0.14),
      colors.accentSoft,
    );
    final currentBorder = Border.all(
      color: colors.accent.withValues(alpha: isDark ? 0.48 : 0.34),
    );
    final dividerColor = colors.outline.withValues(alpha: isDark ? 0.26 : 0.34);

    return Semantics(
      button: true,
      selected: current,
      label:
          '${row.title.isEmpty ? context.l10n.arb.playerDeletedTrack : row.title}'
          '${row.artistLine.isEmpty ? '' : ', ${row.artistLine}'}',
      child: Focus(
        skipTraversal: true,
        onFocusChange: _setFocused,
        child: MouseRegion(
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onPlay,
              onLongPress: () => widget.onMenu(null),
              onSecondaryTapUp: (event) => widget.onMenu(event.globalPosition),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: widget.showDivider
                      ? Border(
                          bottom: BorderSide(color: dividerColor, width: 0.5),
                        )
                      : null,
                ),
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : LekisMotion.fast,
                  margin: EdgeInsets.symmetric(
                    horizontal: LekisSpacing.sm,
                    vertical: verticalMargin,
                  ),
                  padding: const EdgeInsets.only(
                    left: LekisSpacing.sm,
                    right: LekisSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: current ? currentBg : null,
                    borderRadius: BorderRadius.circular(LekisRadius.sm),
                    border: current ? currentBorder : null,
                  ),
                  child: Row(
                    children: [
                      if (current) ...[
                        Container(
                          width: 3,
                          height: artSize * 0.65,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(
                              LekisRadius.pill,
                            ),
                          ),
                        ),
                        const SizedBox(width: LekisSpacing.xs + 2),
                      ],
                      SizedBox.square(
                        dimension: artSize,
                        child: TrackArtwork(
                          trackId: row.id,
                          artworkId: row.artworkId,
                          hasArtwork: row.artworkId != null || !row.isLocal,
                          size: artSize,
                          radius: LekisRadius.artworkList,
                          placeholderLabel: row.title,
                        ),
                      ),
                      const SizedBox(width: LekisSpacing.sm),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row.title.isEmpty
                                  ? context.l10n.arb.playerDeleted
                                  : row.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: current
                                    ? lekisNavForeground(context)
                                    : null,
                                fontWeight: current ? FontWeight.w600 : null,
                              ),
                            ),
                            if (lineGap > 0) SizedBox(height: lineGap),
                            Text(
                              row.artistLine.isEmpty ? '—' : row.artistLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (current)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.xxs,
                          ),
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            size: 18,
                            color: colors.accent,
                          ),
                        ),
                      if (_showQuickActions) ...[
                        _QueueAction(
                          icon: Icons.keyboard_arrow_up_rounded,
                          tooltip: context.l10n.arb.playerMoveUp,
                          onPressed: widget.onMoveUp,
                        ),
                        _QueueAction(
                          icon: Icons.keyboard_arrow_down_rounded,
                          tooltip: context.l10n.arb.playerMoveDown,
                          onPressed: widget.onMoveDown,
                        ),
                        _QueueAction(
                          icon: Icons.close_rounded,
                          tooltip: context.l10n.arb.playerRemoveFromQueue,
                          onPressed: widget.onRemove,
                          destructive: true,
                        ),
                      ],
                      _QueueAction(
                        key: _moreKey,
                        buttonKey: ValueKey(
                          'queue-panel.row-more-${widget.index}',
                        ),
                        icon: Icons.more_horiz_rounded,
                        tooltip: context.l10n.arb.libraryMoreActions,
                        onPressed: _openMoreMenu,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueAction extends StatelessWidget {
  const _QueueAction({
    super.key,
    this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.destructive = false,
  });

  final Key? buttonKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      onPressed: onPressed,
      style: LekisButtonStyles.compactIcon(context),
      color: destructive ? colors.danger : colors.onSurfaceVariant,
      disabledColor: colors.outline,
      icon: Icon(icon),
    );
  }
}

class _QueueRowPlaceholder extends StatelessWidget {
  const _QueueRowPlaceholder({required this.colors});

  final LekisColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.md,
        vertical: LekisSpacing.sm,
      ),
      child: Row(
        children: [
          Container(
            width: LekisSizes.listArtwork - LekisSpacing.md,
            height: LekisSizes.listArtwork - LekisSpacing.md,
            decoration: BoxDecoration(
              color: colors.surfaceVariant,
              borderRadius: BorderRadius.circular(LekisRadius.artworkList),
            ),
          ),
          const SizedBox(width: LekisSpacing.sm),
          Expanded(
            child: Container(
              height: LekisSpacing.md,
              decoration: BoxDecoration(
                color: colors.surfaceVariant,
                borderRadius: BorderRadius.circular(LekisRadius.pill),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueEmpty extends StatelessWidget {
  const _QueueEmpty({
    required this.message,
    required this.colors,
    required this.theme,
  });

  final String message;
  final LekisColors colors;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.queue_music_rounded,
            size: LekisSpacing.xxl,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: LekisSpacing.sm),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
