part of 'queue_stash_sheet.dart';

/// Shared slim switcher bar placed directly above `QueueTabSwitcher` in both
/// desktop [QueuePanel] and mobile [QueueView].
///
/// Uses full panel width so `_QueueHeader`'s icon buttons are never crowded,
/// and grows naturally with [TextScaler] up to 200%+.
class QueueStashBar extends ConsumerWidget {
  const QueueStashBar({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(
      LekisSpacing.md,
      0,
      LekisSpacing.md,
      LekisSpacing.xs,
    ),
  });

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stashes = ref.watch(queueStashesProvider).value ?? const [];
    final activeStash = ref.watch(activeQueueStashProvider);
    final queueLength = ref.watch(
      playbackProvider.select((s) => s.queueLength),
    );
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final arb = context.l10n.arb;

    final hasActive = activeStash != null;
    final label = hasActive
        ? activeStash.name
        : stashes.isNotEmpty
        ? arb.queueStashUnsavedCount(stashes.length)
        : arb.queueStashSaveCurrent;

    final fillColor = hasActive
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.16 : 0.10),
            colors.accentSoft,
          )
        : colors.surfaceVariant.withValues(alpha: isDark ? 0.65 : 0.85);
    final borderColor = hasActive
        ? colors.accent.withValues(alpha: isDark ? 0.42 : 0.30)
        : colors.outline.withValues(alpha: 0.65);
    final minHeight = UiProfile.current.isMobile ? 40.0 : 34.0;

    return Padding(
      padding: padding,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(LekisRadius.sm),
          border: Border.all(color: borderColor),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(LekisRadius.sm),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: arb.queueStashBarTooltip,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: const ValueKey('queue-stash.bar'),
                        onTap: () => showQueueStashSheet(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.sm + 2,
                            vertical: LekisSpacing.xs,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                hasActive
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmarks_outlined,
                                size: 16,
                                color: hasActive
                                    ? colors.accent
                                    : colors.onSurfaceVariant,
                              ),
                              const SizedBox(width: LekisSpacing.xs + 2),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: hasActive
                                        ? lekisNavForeground(context)
                                        : theme.colorScheme.onSurface,
                                    fontWeight: hasActive
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: LekisSpacing.xxs),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: colors.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  height: 18,
                  color: colors.outline.withValues(alpha: 0.55),
                ),
                IconButton(
                  key: const ValueKey('queue-stash.bar-save'),
                  tooltip: !hasActive && queueLength > 0
                      ? arb.queueStashQuickSaveTooltip
                      : arb.queueStashBarTooltip,
                  style: LekisButtonStyles.compactIcon(context),
                  color: hasActive ? colors.accent : colors.onSurfaceVariant,
                  onPressed: () {
                    if (!hasActive && queueLength > 0) {
                      unawaited(showSaveQueueStashDialog(context, ref));
                    } else {
                      unawaited(showQueueStashSheet(context));
                    }
                  },
                  icon: Icon(
                    hasActive
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    size: 18,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _StashItemAction { resume, loadPaused, overwrite, rename, delete }

class _QueueStashListItem extends StatelessWidget {
  const _QueueStashListItem({
    super.key,
    required this.stash,
    required this.isActive,
    required this.isSwitching,
    this.isSwitchingThis = false,
    required this.canOverwrite,
    required this.onSwitch,
    required this.onOverwrite,
    required this.onRename,
    required this.onDelete,
  });

  final QueueStashSummaryDto stash;
  final bool isActive;
  final bool isSwitching;
  final bool isSwitchingThis;
  final bool canOverwrite;
  final Future<void> Function(bool autoPlay) onSwitch;
  final VoidCallback onOverwrite;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  List<LekisMenuAction<_StashItemAction>> _menuActions(BuildContext context) {
    final arb = context.l10n.arb;
    return [
      LekisMenuAction(
        _StashItemAction.resume,
        Icons.play_arrow_rounded,
        arb.queueStashResume,
        enabled: !isSwitching,
      ),
      LekisMenuAction(
        _StashItemAction.loadPaused,
        Icons.pause_circle_outline_rounded,
        arb.queueStashLoadPaused,
        enabled: !isSwitching,
      ),
      LekisMenuAction(
        _StashItemAction.overwrite,
        Icons.save_as_rounded,
        arb.queueStashOverwriteWithCurrent,
        enabled: canOverwrite,
        startsGroup: true,
      ),
      LekisMenuAction(
        _StashItemAction.rename,
        Icons.edit_outlined,
        arb.queueStashRename,
      ),
      LekisMenuAction(
        _StashItemAction.delete,
        Icons.delete_outline_rounded,
        arb.playlistDelete,
        destructive: true,
        startsGroup: true,
      ),
    ];
  }

  void _handleAction(_StashItemAction action) {
    switch (action) {
      case _StashItemAction.resume:
        unawaited(onSwitch(true));
      case _StashItemAction.loadPaused:
        unawaited(onSwitch(false));
      case _StashItemAction.overwrite:
        onOverwrite();
      case _StashItemAction.rename:
        onRename();
      case _StashItemAction.delete:
        onDelete();
    }
  }

  Future<void> _openContextMenu(BuildContext context, Offset? pointer) async {
    final actions = _menuActions(context);
    final chosen = pointer != null
        ? await showLekisPointerMenu<_StashItemAction>(
            context,
            pointer,
            actions,
          )
        : await showLekisActionList<_StashItemAction>(
            context,
            title: stash.name,
            subtitle: _trackLine(),
            actions: actions,
          );
    if (!context.mounted) return;
    if (chosen != null) _handleAction(chosen);
  }

  String _trackLine() {
    final title = stash.currentTrackTitle?.trim() ?? '';
    final artist = stash.currentTrackArtist?.trim() ?? '';
    if (title.isEmpty) return artist.isEmpty ? '—' : artist;
    if (artist.isEmpty) return title;
    return '$title · $artist';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final isDark = theme.brightness == Brightness.dark;
    final arb = context.l10n.arb;
    final shuffleIcon = queueStashShuffleIcon(stash.shuffle);
    final repeatIcon = queueStashRepeatIcon(stash.repeat);
    final progress = queueStashProgress(stash);
    final meta = queueStashMetaLine(stash);
    final radius = BorderRadius.circular(LekisRadius.md);

    final bgColor = isActive
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.18 : 0.10),
            colors.accentSoft,
          )
        : colors.surfaceVariant.withValues(alpha: isDark ? 0.50 : 0.70);
    final borderColor = isActive
        ? colors.accent.withValues(alpha: isDark ? 0.50 : 0.36)
        : colors.outline.withValues(alpha: 0.65);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: radius,
        border: Border.all(color: borderColor),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: isSwitching ? null : () => unawaited(onSwitch(true)),
            onLongPress: () => unawaited(_openContextMenu(context, null)),
            onSecondaryTapUp: (e) =>
                unawaited(_openContextMenu(context, e.globalPosition)),
            child: Padding(
              padding: const EdgeInsets.all(LekisSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  QueueStashArtwork(stash: stash, size: LekisSizes.listArtwork),
                  const SizedBox(width: LekisSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          stash.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: isActive
                                ? lekisNavForeground(context)
                                : null,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: LekisSpacing.xxs),
                        Text(
                          _trackLine(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: LekisSpacing.xs + 2),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(LekisRadius.pill),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 3,
                            color: colors.accent,
                            backgroundColor: colors.outline.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),
                        if (isActive ||
                            meta.isNotEmpty ||
                            shuffleIcon != null ||
                            repeatIcon != null) ...[
                          const SizedBox(height: LekisSpacing.xs),
                          Wrap(
                            spacing: LekisSpacing.xs,
                            runSpacing: LekisSpacing.xxs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (isActive)
                                _ActiveSessionBadge(
                                  label: arb.queueStashActiveBadge,
                                ),
                              if (meta.isNotEmpty)
                                Text(
                                  meta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontFeatures: LekisText.tabularFigures,
                                  ),
                                ),
                              if (shuffleIcon != null)
                                Icon(
                                  shuffleIcon,
                                  size: 14,
                                  color: colors.onSurfaceVariant,
                                ),
                              if (repeatIcon != null)
                                Icon(
                                  repeatIcon,
                                  size: 14,
                                  color: colors.onSurfaceVariant,
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: LekisSpacing.xs),
                  IconButton(
                    key: ValueKey('queue-stash.sheet.play-${stash.id}'),
                    tooltip: arb.queueStashResume,
                    style: LekisButtonStyles.compactIcon(context),
                    color: colors.accent,
                    onPressed: isSwitching
                        ? null
                        : () => unawaited(onSwitch(true)),
                    icon: isSwitchingThis
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            isActive
                                ? Icons.graphic_eq_rounded
                                : Icons.play_arrow_rounded,
                          ),
                  ),
                  LekisActionMenuButton<_StashItemAction>(
                    key: ValueKey('queue-stash.sheet.more-${stash.id}'),
                    title: stash.name,
                    subtitle: _trackLine(),
                    compact: true,
                    tooltip: arb.queueStashMoreActions,
                    onSelected: _handleAction,
                    actions: () => _menuActions(context),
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

/// Shared artwork thumbnail for a queue stash summary (reused by both
/// [QueueStashSheet] and Home's `QueueStashShelf`).
class QueueStashArtwork extends StatelessWidget {
  const QueueStashArtwork({
    super.key,
    required this.stash,
    this.size = LekisSizes.listArtwork,
    this.radius = LekisRadius.artworkList,
  });

  final QueueStashSummaryDto stash;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final trackId = stash.currentTrackId;
    if (trackId == null) {
      return SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: ArtworkPlaceholder(
            icon: Icons.queue_music_rounded,
            seed: stash.id,
            label: stash.name,
            size: size,
          ),
        ),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: TrackArtwork(
        trackId: trackId,
        artworkId: stash.currentArtworkId,
        hasArtwork:
            stash.currentArtworkId != null || !stash.currentTrackIsLocal,
        size: size,
        radius: radius,
        placeholderLabel: stash.currentTrackTitle ?? stash.name,
      ),
    );
  }
}

class _ActiveSessionBadge extends StatelessWidget {
  const _ActiveSessionBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.xs + 2,
          vertical: 1,
        ),
        decoration: BoxDecoration(
          color: colors.accent.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(LekisRadius.pill),
          border: Border.all(color: colors.accent.withValues(alpha: 0.42)),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: LekisText.microBadge.copyWith(
            color: lekisNavForeground(context),
          ),
        ),
      ),
    );
  }
}

class _StashEmptyState extends StatelessWidget {
  const _StashEmptyState({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      key: const ValueKey('queue-stash.sheet.empty'),
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.lg,
        vertical: LekisSpacing.xxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bookmarks_outlined,
            size: LekisSpacing.xxl + 4,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: LekisSpacing.sm),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: LekisSpacing.xs),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}
