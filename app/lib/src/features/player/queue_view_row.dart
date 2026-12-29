part of 'queue_view.dart';

class _QueueRowTile extends StatelessWidget {
  const _QueueRowTile({
    super.key,
    required this.row,
    required this.displayIndex,
    required this.actualIndex,
    required this.removalIndex,
    required this.shownVersion,
    required this.isCurrent,
    required this.removing,
    required this.compact,
    required this.narrow,
    required this.moveToNext,
    required this.onPlay,
    required this.onRemove,
    required this.ref,
  });

  final TrackRowDto row;
  final int displayIndex;
  final int actualIndex;
  final int removalIndex;
  final int shownVersion;
  final bool isCurrent;
  final bool removing;
  final bool compact;
  final bool narrow;
  final VoidCallback? moveToNext;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final WidgetRef ref;

  List<LekisMenuAction<String>> _buildMenuActions(BuildContext context) {
    final fileGateway = ref.read(localFileGatewayProvider);
    final currentTrack = ref.read(currentTrackProvider).value;
    final rowUid = currentTrack?.id == row.id ? currentTrack?.uid : null;
    final canLocate = canLocateTrackInFolder(row, trackUid: rowUid);
    final canReveal = canLocate && row.isLocal && fileGateway.canReveal;
    final canDeleteFile = canDeleteLocalFile(row, gateway: fileGateway);
    final arb = context.l10n.arb;
    return [
      if (moveToNext != null)
        LekisMenuAction(
          'next',
          Icons.queue_play_next_rounded,
          moveToNextLabel(context),
        ),
      LekisMenuAction(
        'playlist',
        Icons.playlist_add_rounded,
        arb.playlistAddToPlaylist,
      ),
      if (canLocate)
        LekisMenuAction(
          'locate',
          Icons.drive_file_move_outlined,
          arb.localFileLocateInLibraryFolder,
          startsGroup: true,
        ),
      if (canReveal)
        LekisMenuAction(
          'reveal',
          Icons.folder_open_rounded,
          revealFileMenuLabel(context, gateway: fileGateway),
        ),
      LekisMenuAction(
        'remove',
        Icons.close_rounded,
        arb.playerRemoveFromQueue,
        destructive: true,
        startsGroup: true,
      ),
      if (canDeleteFile)
        LekisMenuAction(
          'delete',
          Icons.delete_forever_outlined,
          arb.localFileDeleteFromDisk,
          destructive: true,
        ),
    ];
  }

  void _handleAction(BuildContext context, String value) {
    switch (value) {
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
        unawaited(locateTrackInLibraryFolder(context, ref, row));
      case 'reveal':
        unawaited(revealLocalTrack(context, ref, row.id));
      case 'remove':
        onRemove();
      case 'delete':
        unawaited(deleteLocalTrackFileFlow(context, ref, row));
    }
  }

  Future<void> _onSecondaryTap(
    BuildContext context,
    TapUpDetails details,
  ) async {
    final chosen = await showLekisPointerMenu<String>(
      context,
      details.globalPosition,
      _buildMenuActions(context),
    );
    if (!context.mounted || chosen == null) return;
    _handleAction(context, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final artSize = compact ? 36.0 : 44.0;
    final navFg = lekisNavForeground(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final animDuration = disableAnimations ? Duration.zero : LekisMotion.fast;

    return AnimatedSlide(
      offset: removing ? const Offset(0.15, 0) : Offset.zero,
      duration: animDuration,
      child: AnimatedOpacity(
        opacity: removing ? 0 : 1,
        duration: animDuration,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: LekisSpacing.xxs / 2),
          child: GestureDetector(
            onSecondaryTapUp: (details) => _onSecondaryTap(context, details),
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
              onTap: onPlay,
              leading: SizedBox.square(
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
                      padding: const EdgeInsets.only(right: LekisSpacing.xs),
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
                    tooltip: l10n.arb.playerQueueActions,
                    onSelected: (value) => _handleAction(context, value),
                    actions: () => _buildMenuActions(context),
                  ),
                  ReorderableDragStartListener(
                    index: displayIndex,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LekisSpacing.xs,
                        vertical: LekisSpacing.sm,
                      ),
                      child: Icon(
                        Icons.drag_handle_rounded,
                        size: 20,
                        color: colors.onSurfaceVariant,
                        semanticLabel: l10n.arb.playerDragToReorder,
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
  }
}

/// Fixed-height placeholder shown briefly while an off-screen queue page loads.
/// Intentionally omits menu buttons and drag handles so unloaded slots stay
/// inert and never confuse semantics or drag gestures.
class _QueuePlaceholderRow extends StatelessWidget {
  const _QueuePlaceholderRow({
    super.key,
    required this.compact,
    required this.narrow,
  });

  final bool compact;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final artSize = compact ? 36.0 : 44.0;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: narrow ? LekisSpacing.sm : LekisSpacing.lg,
        vertical: LekisSpacing.xs,
      ),
      child: Row(
        children: [
          Container(
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              color: colors.surfaceVariant,
              borderRadius: BorderRadius.circular(LekisRadius.artworkList),
            ),
          ),
          const SizedBox(width: LekisSpacing.md),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 12,
                  width: 150,
                  decoration: BoxDecoration(
                    color: colors.surfaceVariant,
                    borderRadius: BorderRadius.circular(LekisRadius.pill),
                  ),
                ),
                const SizedBox(height: LekisSpacing.xs),
                Container(
                  height: 10,
                  width: 96,
                  decoration: BoxDecoration(
                    color: colors.surfaceVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(LekisRadius.pill),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
