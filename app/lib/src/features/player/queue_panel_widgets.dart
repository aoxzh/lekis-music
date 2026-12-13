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
                  context.l10n.pick('队列信息', 'Queue Info'),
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
                        context.l10n.pick(
                          '读取队列失败：${snapshot.error}',
                          'Failed to read queue: ${snapshot.error}',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: LekisSpacing.sm),
                      TextButton(
                        onPressed: _retry,
                        child: Text(context.l10n.pick('重试', 'Retry')),
                      ),
                    ],
                  )
                else if (info != null) ...[
                  _QueueInfoRow(
                    icon: Icons.queue_music_rounded,
                    label: context.l10n.pick('总曲目', 'Total Tracks'),
                    value: context.l10n.pick(
                      '${info.total} 首',
                      '${info.total} tracks',
                    ),
                  ),
                  _QueueInfoRow(
                    icon: Icons.timer_outlined,
                    label: context.l10n.pick('总时长', 'Total Time'),
                    value: formatTotalDuration(
                      Duration(milliseconds: info.totalMs),
                    ),
                  ),
                  if (widget.currentIndex != null) ...[
                    const Divider(height: 1),
                    _QueueInfoRow(
                      icon: Icons.playlist_play_rounded,
                      label: context.l10n.pick('当前之后', 'After Current'),
                      value: context.l10n.pick(
                        '${info.upcoming} 首 · '
                            '${formatTotalDuration(Duration(milliseconds: info.upcomingMs))}',
                        '${info.upcoming} tracks · '
                            '${formatTotalDuration(Duration(milliseconds: info.upcomingMs))}',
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
  up,
  down,
  top,
  bottom,
  remove,
}

enum _QueueHeaderAction {
  info,
  find,
  copy,
  saveAsPlaylist,
  shuffleUpcoming,
  clearUpcoming,
  dedupe,
  clear,
}

class _QueueHeader extends StatelessWidget {
  const _QueueHeader({
    required this.length,
    this.onCopy,
    this.onSaveAsPlaylist,
    this.onClear,
    this.onClearUpcoming,
    this.onShuffleUpcoming,
    this.onDedupe,
    this.onInfo,
    this.onFind,
    this.onJumpToCurrent,
    this.onClose,
  });

  final int length;
  final VoidCallback? onCopy;
  final VoidCallback? onSaveAsPlaylist;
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
      child: SizedBox(
        height: LekisSizes.touchTargetMin,
        child: Row(
          children: [
            Icon(
              Icons.queue_music_rounded,
              size: LekisSpacing.xl,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: LekisSpacing.sm),
            // The title shrinks (ellipsised) before the actions do, so the
            // header still fits a phone at the largest text sizes.
            Flexible(
              child: Text(
                context.l10n.queue,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(width: LekisSpacing.sm),
            _CountBadge(count: length),
            const Spacer(),
            if (onInfo != null ||
                onFind != null ||
                onCopy != null ||
                onSaveAsPlaylist != null ||
                onShuffleUpcoming != null ||
                onClearUpcoming != null ||
                onDedupe != null ||
                onClear != null)
              LekisActionMenuButton<_QueueHeaderAction>(
                title: context.l10n.queue,
                key: const ValueKey('queue-panel.more'),
                tooltip: context.l10n.pick('队列操作', 'Queue actions'),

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
                      context.l10n.pick('队列信息', 'Queue Info'),
                    ),
                  if (onFind != null)
                    LekisMenuAction(
                      _QueueHeaderAction.find,
                      Icons.search_rounded,
                      context.l10n.pick('在队列中查找', 'Find in Queue'),
                    ),
                  if (onCopy != null)
                    LekisMenuAction(
                      _QueueHeaderAction.copy,
                      Icons.content_copy_rounded,
                      context.l10n.pick('复制队列', 'Copy Queue'),
                      startsGroup: true,
                    ),
                  if (onSaveAsPlaylist != null)
                    LekisMenuAction(
                      _QueueHeaderAction.saveAsPlaylist,
                      Icons.playlist_add_rounded,
                      context.l10n.pick('保存为歌单', 'Save as Playlist'),
                    ),
                  if (onShuffleUpcoming != null)
                    LekisMenuAction(
                      _QueueHeaderAction.shuffleUpcoming,
                      Icons.shuffle_rounded,
                      context.l10n.pick('打乱未播放曲目', 'Shuffle Upcoming'),
                      startsGroup: true,
                    ),
                  if (onClearUpcoming != null)
                    LekisMenuAction(
                      _QueueHeaderAction.clearUpcoming,
                      Icons.playlist_remove_rounded,
                      context.l10n.pick('清除未播放曲目', 'Clear Upcoming'),
                      destructive: true,
                    ),
                  if (onDedupe != null)
                    LekisMenuAction(
                      _QueueHeaderAction.dedupe,
                      Icons.filter_alt_off_rounded,
                      context.l10n.pick('移除重复曲目', 'Remove Duplicates'),
                      destructive: true,
                    ),
                  if (onClear != null)
                    LekisMenuAction(
                      _QueueHeaderAction.clear,
                      Icons.delete_sweep_outlined,
                      context.l10n.pick('清空队列', 'Clear Queue'),
                      destructive: true,
                      startsGroup: true,
                    ),
                ],
              ),
            if (onJumpToCurrent != null)
              IconButton(
                key: const ValueKey('queue-panel.jump-current'),
                tooltip: context.l10n.pick('定位到正在播放', 'Jump to Now Playing'),
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: onJumpToCurrent,
                icon: const Icon(Icons.my_location_rounded, size: 20),
              ),
            if (onClose != null)
              IconButton(
                tooltip: context.l10n.hideQueue,
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 20),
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

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.row,
    required this.current,
    required this.onPlay,
    required this.onMenu,
    required this.onRemove,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final TrackRowDto row;
  final bool current;
  final VoidCallback onPlay;
  final ValueChanged<Offset?> onMenu;
  final VoidCallback onRemove;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Semantics(
      button: true,
      selected: current,
      label:
          '${row.title.isEmpty ? context.l10n.pick('已删除的曲目', 'Deleted track') : row.title}'
          '${row.artistLine.isEmpty ? '' : ', ${row.artistLine}'}',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPlay,
          onLongPress: () => onMenu(null),
          onSecondaryTapUp: (event) => onMenu(event.globalPosition),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : LekisMotion.fast,
            margin: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.sm,
              vertical: LekisSpacing.xxs,
            ),
            padding: const EdgeInsets.only(
              left: LekisSpacing.sm,
              right: LekisSpacing.xxs,
            ),
            decoration: BoxDecoration(
              color: current ? colors.accentSoft : null,
              borderRadius: BorderRadius.circular(LekisRadius.sm),
            ),
            // Fixed 64 dp rows (the list's itemExtent): cap the system text
            // scale so the two single-line labels never clip the row.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: LekisSizes.listArtwork - LekisSpacing.md,
                    child: TrackArtwork(
                      trackId: row.id,
                      hasArtwork: row.artworkId != null || !row.isLocal,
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
                              ? context.l10n.pick('（已删除）', '(Deleted)')
                              : row.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: current ? lekisNavForeground(context) : null,
                            fontWeight: current ? FontWeight.w600 : null,
                          ),
                        ),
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
                        color: lekisNavForeground(context),
                      ),
                    ),
                  _QueueAction(
                    icon: Icons.keyboard_arrow_up_rounded,
                    tooltip: context.l10n.pick('上移', 'Move up'),
                    onPressed: onMoveUp,
                  ),
                  _QueueAction(
                    icon: Icons.keyboard_arrow_down_rounded,
                    tooltip: context.l10n.pick('下移', 'Move down'),
                    onPressed: onMoveDown,
                  ),
                  _QueueAction(
                    icon: Icons.close_rounded,
                    tooltip: context.l10n.pick('从队列移除', 'Remove from Queue'),
                    onPressed: onRemove,
                    destructive: true,
                  ),
                ],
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
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 16,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(
        minWidth: LekisSpacing.xxl,
        minHeight: LekisSpacing.xxl,
      ),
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

