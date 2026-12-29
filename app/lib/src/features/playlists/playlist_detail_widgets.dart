part of 'playlist_detail_page.dart';

class _PlaylistHeader extends ConsumerWidget {
  const _PlaylistHeader({
    required this.playlist,
    required this.subtitle,
    required this.onPlay,
    this.onShuffle,
    this.onEditRules,
    this.onDownload,
    this.onExport,
    this.onSort,
    this.onCopy,
    this.onDedupe,
    this.onCleanMissing,
    this.onMerge,
    this.onPushToServer,
    this.onSelect,
    this.queueTrackIds = const [],
  });

  final PlaylistDto playlist;
  final String subtitle;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final VoidCallback? onEditRules;
  final VoidCallback? onDownload;
  final VoidCallback? onExport;
  final VoidCallback? onSort;
  final VoidCallback? onCopy;
  final VoidCallback? onDedupe;
  final VoidCallback? onCleanMissing;
  final VoidCallback? onMerge;
  final VoidCallback? onPushToServer;
  final VoidCallback? onSelect;

  /// 歌单里能播放的曲目，给"下一首播放 / 加入播放队列"用。
  final List<int> queueTrackIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;

    Future<void> delete() async {
      final deleted = await deletePlaylistFlow(context, ref, playlist);
      if (deleted && context.mounted) Navigator.of(context).maybePop();
    }

    Future<void> rename() async {
      await renamePlaylistFlow(context, ref, playlist);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 560;
        final artSize = wide ? 136.0 : 108.0;
        final artRadius = BorderRadius.circular(LekisRadius.artworkGrid);
        final art = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: artRadius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 18,
                spreadRadius: -4,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: artRadius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: 0.8,
              ),
            ),
            child: PlaylistCover(
              playlist: playlist,
              size: artSize,
              radius: LekisRadius.artworkGrid,
              iconSize: wide ? 52 : 42,
            ),
          ),
        );

        final info = Column(
          crossAxisAlignment: wide
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Wrap(
              alignment: wide ? WrapAlignment.start : WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    playlist.name,
                    textAlign: wide ? TextAlign.start : TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                PlaylistKindChip(playlist: playlist),
              ],
            ),
            const SizedBox(height: LekisSpacing.xs),
            Text(
              subtitle,
              textAlign: wide ? TextAlign.start : TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
            const SizedBox(height: LekisSpacing.lg),
            Wrap(
              alignment: wide ? WrapAlignment.start : WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.sm,
              children: [
                FilledButton.icon(
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(PlaylistStrings.play),
                ),
                if (onShuffle != null)
                  OutlinedButton.icon(
                    onPressed: onShuffle,
                    icon: const Icon(Icons.shuffle_rounded),
                    label: Text(PlaylistStrings.shufflePlay),
                  ),
                if (onEditRules != null)
                  OutlinedButton.icon(
                    onPressed: onEditRules,
                    icon: const Icon(Icons.tune_rounded),
                    label: Text(PlaylistStrings.editRules),
                  ),
                if (onDownload != null)
                  OutlinedButton.icon(
                    onPressed: onDownload,
                    icon: const Icon(Icons.download_for_offline_outlined),
                    label: Text(PlaylistStrings.downloadPlaylist),
                  ),
                if (onExport != null)
                  OutlinedButton.icon(
                    onPressed: onExport,
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(PlaylistStrings.exportPlaylist),
                  ),
                LekisActionMenuButton<String>(
                  title: playlist.name,
                  tooltip: PlaylistStrings.playlistActions,
                  onSelected: (value) {
                    switch (value) {
                      case 'next':
                        queueTracks(
                          context,
                          queueTrackIds,
                          where: QueuePlacement.next,
                        );
                      case 'queue':
                        queueTracks(
                          context,
                          queueTrackIds,
                          where: QueuePlacement.end,
                        );
                      case 'cover':
                        changePlaylistCoverFlow(
                          context,
                          playlistId: playlist.id.toInt(),
                          previousArtworkId: playlist.artworkId?.toInt(),
                        );
                      case 'cover-remove':
                        changePlaylistCoverFlow(
                          context,
                          playlistId: playlist.id.toInt(),
                          previousArtworkId: playlist.artworkId?.toInt(),
                          pick: false,
                        );
                      case 'rename':
                        rename();
                      case 'duplicate':
                        unawaited(
                          duplicatePlaylistFlow(context, ref, playlist),
                        );
                      case 'sort':
                        onSort?.call();
                      case 'copy':
                        onCopy?.call();
                      case 'dedupe':
                        onDedupe?.call();
                      case 'missing':
                        onCleanMissing?.call();
                      case 'merge':
                        onMerge?.call();
                      case 'push-server':
                        onPushToServer?.call();
                      case 'select':
                        onSelect?.call();
                      case 'delete':
                        delete();
                    }
                  },
                  actions: () => [
                    if (queueTrackIds.isNotEmpty) ...[
                      LekisMenuAction(
                        'next',
                        Icons.queue_play_next_rounded,
                        QueueStrings.playNext,
                      ),
                      LekisMenuAction(
                        'queue',
                        Icons.add_to_queue_rounded,
                        QueueStrings.addToQueue,
                      ),
                    ],
                    LekisMenuAction(
                      'cover',
                      Icons.image_outlined,
                      ArtworkActionStrings.change,
                      startsGroup: true,
                    ),
                    if (playlist.artworkId != null)
                      LekisMenuAction(
                        'cover-remove',
                        Icons.hide_image_outlined,
                        ArtworkActionStrings.remove,
                      ),
                    LekisMenuAction(
                      'rename',
                      Icons.edit_outlined,
                      PlaylistStrings.rename,
                    ),
                    LekisMenuAction(
                      'duplicate',
                      Icons.content_copy_rounded,
                      PlaylistStrings.duplicate,
                    ),
                    if (onSort != null)
                      LekisMenuAction(
                        'sort',
                        Icons.sort_rounded,
                        PlaylistStrings.sortPlaylist,
                        startsGroup: true,
                      ),
                    if (onCopy != null)
                      LekisMenuAction(
                        'copy',
                        Icons.playlist_add_rounded,
                        PlaylistStrings.copyPlaylist,
                      ),
                    if (onDedupe != null)
                      LekisMenuAction(
                        'dedupe',
                        Icons.filter_list_rounded,
                        PlaylistStrings.removeDuplicates,
                      ),
                    if (onCleanMissing != null)
                      LekisMenuAction(
                        'missing',
                        Icons.playlist_remove_rounded,
                        PlaylistStrings.removeMissing,
                      ),
                    if (onMerge != null)
                      LekisMenuAction(
                        'merge',
                        Icons.merge_rounded,
                        PlaylistStrings.mergePlaylist,
                      ),
                    if (onPushToServer != null)
                      LekisMenuAction(
                        'push-server',
                        Icons.cloud_upload_outlined,
                        PlaylistStrings.pushToServer,
                      ),
                    if (onSelect != null)
                      LekisMenuAction(
                        'select',
                        Icons.checklist_rounded,
                        PlaylistStrings.selectEntries,
                      ),
                    LekisMenuAction(
                      'delete',
                      Icons.delete_outline_rounded,
                      PlaylistStrings.deletePlaylist,
                      startsGroup: true,
                      destructive: true,
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        final headerBody = !wide
            ? Column(
                children: [
                  art,
                  const SizedBox(height: LekisSpacing.lg),
                  info,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  art,
                  const SizedBox(width: LekisSpacing.xl),
                  Expanded(child: info),
                ],
              );

        return Container(
          key: const ValueKey('playlist.detail.hero-card'),
          padding: EdgeInsets.all(wide ? LekisSpacing.xl : LekisSpacing.lg),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(
                  colors.accentSoft.withValues(alpha: 0.36),
                  colors.surfaceElevated,
                ),
                colors.surfaceElevated,
              ],
            ),
            borderRadius: BorderRadius.circular(LekisRadius.lg),
            border: Border.all(
              color: colors.outline.withValues(alpha: 0.65),
            ),
          ),
          child: headerBody,
        );
      },
    );
  }
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.visibleCount,
    required this.allVisibleSelected,
    required this.onToggleVisible,
    required this.onCancel,
    required this.onRemove,
  });

  final int count;
  final int visibleCount;
  final bool allVisibleSelected;
  final VoidCallback? onToggleVisible;
  final VoidCallback onCancel;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Material(
      elevation: 8,
      color: colors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LekisRadius.lg),
        side: BorderSide(color: colors.outline.withValues(alpha: 0.85)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.md,
          vertical: LekisSpacing.sm,
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: LekisSpacing.sm,
          runSpacing: LekisSpacing.xs,
          children: [
            Text(
              context.l10n.arb.playlistSelected(count),
              style: theme.textTheme.bodyMedium,
            ),
            IconButton(
              tooltip: allVisibleSelected
                  ? context.l10n.arb.playlistDeselectListedEntries(visibleCount)
                  : context.l10n.arb.playlistSelectAllListedEntries(
                      visibleCount,
                    ),
              icon: Icon(
                allVisibleSelected
                    ? Icons.deselect_rounded
                    : Icons.select_all_rounded,
              ),
              onPressed: onToggleVisible,
            ),
            TextButton(
              onPressed: onCancel,
              child: Text(PlaylistStrings.cancel),
            ),
            FilledButton.icon(
              onPressed: onRemove,
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(PlaylistStrings.removeSelected),
            ),
          ],
        ),
      ),
    );
  }
}

/// Entries of a static playlist. Moves slide the two rows past each other,
/// removals collapse the row before the core is asked, and rows that the
/// refreshed list adds fade in.
class _PlaylistEntryList extends StatefulWidget {
  const _PlaylistEntryList({
    required this.playlist,
    required this.rows,
    required this.busy,
    required this.selecting,
    required this.selectedKeys,
    required this.onToggleSelect,
    required this.onMove,
    required this.onReorder,
    required this.onRemove,
    required this.onMoveToTop,
    required this.onMoveToBottom,
    this.onPlayIndex,
  });

  final PlaylistDto playlist;
  final List<PlaylistEntryDto> rows;
  final bool busy;
  final bool selecting;
  final Set<String> selectedKeys;
  final ValueChanged<PlaylistEntryDto> onToggleSelect;
  final Future<void> Function(
    List<PlaylistEntryDto> entries,
    int index,
    bool up,
  )
  onMove;
  final Future<void> Function(
    List<PlaylistEntryDto> entries,
    int oldIndex,
    int newIndex,
  )
  onReorder;
  final Future<void> Function(PlaylistEntryDto entry) onRemove;
  final Future<void> Function(PlaylistEntryDto entry) onMoveToTop;
  final Future<void> Function(PlaylistEntryDto entry) onMoveToBottom;
  final void Function(int index)? onPlayIndex;

  @override
  State<_PlaylistEntryList> createState() => _PlaylistEntryListState();
}

class _PlaylistEntryListState extends State<_PlaylistEntryList>
    with SingleTickerProviderStateMixin {
  late final ListMotion _motion = ListMotion(vsync: this);
  late List<Object> _keys = _keysOf(widget.rows);
  final Set<Object> _removing = <Object>{};
  Timer? _removeFallback;

  // Position keys change on every move; the track uid (plus occurrence for
  // repeats) is what stays put.
  static List<Object> _keysOf(List<PlaylistEntryDto> rows) =>
      occurrenceKeys(rows, (entry) => entry.trackUid);

  @override
  void didUpdateWidget(_PlaylistEntryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.rows, widget.rows)) return;
    final keys = _keysOf(widget.rows);
    // Collapsed rows already left the screen; diff without them.
    final shown = [
      for (final k in _keys)
        if (!_removing.contains(k)) k,
    ];
    _motion.listChanged(
      old: (i) => shown[i],
      oldLength: shown.length,
      now: (i) => keys[i],
      nowLength: keys.length,
      animate: !lekisReduceMotion(context),
    );
    final present = keys.toSet();
    _removing.removeWhere((k) => !present.contains(k));
    _keys = keys;
  }

  @override
  void dispose() {
    _removeFallback?.cancel();
    _motion.dispose();
    super.dispose();
  }

  Future<void> _remove(Object key, PlaylistEntryDto entry) async {
    if (_removing.contains(key)) return;
    setState(() => _removing.add(key));
    if (!lekisReduceMotion(context)) {
      await Future<void>.delayed(ListRowCollapse.duration);
    }
    if (!mounted) return;
    await widget.onRemove(entry);
    // Failed (the error was already shown): the row is still listed once
    // the refresh lands, so open it back up.
    _removeFallback?.cancel();
    _removeFallback = Timer(const Duration(seconds: 2), () {
      if (mounted && _removing.contains(key) && _keys.contains(key)) {
        setState(() => _removing.remove(key));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final busy = widget.busy;
    final canReorder = !busy && !widget.selecting && rows.length > 1;
    final colors = context.lekisColors;
    return SliverReorderableList(
      itemCount: rows.length,
      onReorderItem: (oldIndex, newIndex) {
        if (!canReorder) return;
        unawaited(widget.onReorder(rows, oldIndex, newIndex));
      },
      proxyDecorator: (child, index, animation) => Material(
        elevation: 6,
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(LekisRadius.sm),
        child: child,
      ),
      itemBuilder: (context, i) {
        final key = _keys[i];
        return ListMotionRow(
          key: ValueKey(key),
          motion: _motion,
          index: i,
          child: ListRowCollapse(
            collapsed: _removing.contains(key),
            child: rows[i].track == null
                ? PlaylistMissingTrackTile(
                    playlistId: widget.playlist.id.toInt(),
                    entry: rows[i],
                    index: i,
                    selecting: widget.selecting,
                    selected: widget.selectedKeys.contains(rows[i].itemUid),
                    canReorder: canReorder,
                    onToggleSelect: () => widget.onToggleSelect(rows[i]),
                    canMoveUp: !busy && i > 0,
                    canMoveDown: !busy && i < rows.length - 1,
                    canMoveToTop: !busy && i > 0,
                    canMoveToBottom: !busy && i < rows.length - 1,
                    onMoveUp: () => widget.onMove(rows, i, true),
                    onMoveDown: () => widget.onMove(rows, i, false),
                    onMoveToTop: () => widget.onMoveToTop(rows[i]),
                    onMoveToBottom: () => widget.onMoveToBottom(rows[i]),
                    onRemove: () => _remove(key, rows[i]),
                  )
                : _PlaylistEntryTile(
                    entry: rows[i],
                    index: i,
                    selecting: widget.selecting,
                    selected: widget.selectedKeys.contains(rows[i].itemUid),
                    canReorder: canReorder,
                    onToggleSelect: () => widget.onToggleSelect(rows[i]),
                    canMoveUp: !busy && i > 0,
                    canMoveDown: !busy && i < rows.length - 1,
                    canMoveToTop: !busy && i > 0,
                    canMoveToBottom: !busy && i < rows.length - 1,
                    onPlay: widget.onPlayIndex != null
                        ? () => widget.onPlayIndex!(i)
                        : () => playPlaylistContext(
                            context,
                            widget.playlist,
                            startIndex: i,
                          ),
                    onMoveUp: () => widget.onMove(rows, i, true),
                    onMoveDown: () => widget.onMove(rows, i, false),
                    onMoveToTop: () => widget.onMoveToTop(rows[i]),
                    onMoveToBottom: () => widget.onMoveToBottom(rows[i]),
                    onRemove: () => _remove(key, rows[i]),
                  ),
          ),
        );
      },
    );
  }
}

class _PlaylistEntryTile extends StatelessWidget {
  const _PlaylistEntryTile({
    required this.entry,
    required this.index,
    required this.selecting,
    required this.selected,
    required this.canReorder,
    required this.onToggleSelect,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.canMoveToTop,
    required this.canMoveToBottom,
    required this.onPlay,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onMoveToTop,
    required this.onMoveToBottom,
    required this.onRemove,
  });

  final PlaylistEntryDto entry;
  final int index;
  final bool selecting;
  final bool selected;
  final bool canReorder;
  final VoidCallback onToggleSelect;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool canMoveToTop;
  final bool canMoveToBottom;
  final VoidCallback? onPlay;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onMoveToTop;
  final VoidCallback onMoveToBottom;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final track = entry.track!;
    return InkWell(
      onTap: selecting ? onToggleSelect : onPlay,
      onLongPress: onToggleSelect,
      borderRadius: BorderRadius.circular(LekisRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.sm,
          vertical: LekisSpacing.xs,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 560;
            return Row(
              children: [
                if (selecting)
                  SizedBox(
                    width: 32,
                    child: Checkbox(
                      value: selected,
                      onChanged: (_) => onToggleSelect(),
                    ),
                  )
                else if (canReorder)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.only(right: LekisSpacing.xs),
                      child: Tooltip(
                        message: context.l10n.pick(
                          '拖拽排序',
                          'Drag to reorder',
                          zhTw: '拖曳排序',
                          ja: 'ドラッグして並べ替え',
                        ),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 18,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ),
                SizedBox.square(
                  dimension: LekisSizes.listArtwork,
                  child: TrackArtwork(
                    trackId: track.id,
                    hasArtwork: track.artworkId != null || !track.isLocal,
                    placeholderLabel: track.title,
                  ),
                ),
                const SizedBox(width: LekisSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                      if (track.artistLine.isNotEmpty)
                        Text(
                          track.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                LovedButton(
                  trackId: track.id,
                  initialLoved: track.loved,
                  size: LekisSpacing.lg,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.xs,
                  ),
                  child: Text(
                    formatDuration(track.durationMs.toInt()),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (!compact) ...[
                  PlaylistMiniIconButton(
                    tooltip: PlaylistStrings.moveUp,
                    icon: Icons.keyboard_arrow_up_rounded,
                    onPressed: canMoveUp ? onMoveUp : null,
                  ),
                  PlaylistMiniIconButton(
                    tooltip: PlaylistStrings.moveDown,
                    icon: Icons.keyboard_arrow_down_rounded,
                    onPressed: canMoveDown ? onMoveDown : null,
                  ),
                ],
                LekisActionMenuButton<String>(
                  tooltip: PlaylistStrings.entryActions,
                  compact: true,
                  title: track.title,
                  onSelected: (value) {
                    switch (value) {
                      case 'up':
                        onMoveUp();
                      case 'down':
                        onMoveDown();
                      case 'top':
                        onMoveToTop();
                      case 'bottom':
                        onMoveToBottom();
                      case 'remove':
                        onRemove();
                    }
                  },
                  actions: () => [
                    LekisMenuAction(
                      'up',
                      Icons.arrow_upward_rounded,
                      PlaylistStrings.moveUp,
                      enabled: canMoveUp,
                    ),
                    LekisMenuAction(
                      'down',
                      Icons.arrow_downward_rounded,
                      PlaylistStrings.moveDown,
                      enabled: canMoveDown,
                    ),
                    LekisMenuAction(
                      'top',
                      Icons.vertical_align_top_rounded,
                      PlaylistStrings.moveToTop,
                      enabled: canMoveToTop,
                    ),
                    LekisMenuAction(
                      'bottom',
                      Icons.vertical_align_bottom_rounded,
                      PlaylistStrings.moveToBottom,
                      enabled: canMoveToBottom,
                    ),
                    LekisMenuAction(
                      'remove',
                      Icons.playlist_remove_rounded,
                      PlaylistStrings.removeFromPlaylist,
                      startsGroup: true,
                      destructive: true,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
