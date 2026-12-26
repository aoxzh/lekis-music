part of 'folders_view.dart';

/// 目录头部：面包屑 + 目录名 + 播放按钮 + 计数 +（窄窗口的）子文件夹列表。
class _FolderHeader extends ConsumerWidget {
  const _FolderHeader({required this.location, this.onBackTo, this.onOpen});

  final FolderLocation location;
  final ValueChanged<String?>? onBackTo;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = folderKeyOf(location);
    final listing = ref.watch(folderListingProvider(key));
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final gutter = pageGutterOf(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, LekisSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onBackTo != null)
            FolderBreadcrumb(
              location: location,
              onRoots: () => onBackTo!(null),
              onSourceRoot: () => onBackTo!(''),
              onPath: onBackTo!,
            ),
          const SizedBox(height: LekisSpacing.xs),
          Row(
            children: [
              if (onOpen == null) ...[
                Expanded(
                  child: Text(
                    location.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: LekisSpacing.sm),
              ],
              listing.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (listing) =>
                    _FolderHeaderActions(location: location, listing: listing),
              ),
            ],
          ),
          const SizedBox(height: LekisSpacing.xxs),
          listing.when(
            loading: () => Text(
              context.l10n.arb.libraryLoadingFolder,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            error: (_, _) => _InlineError(
              onRetry: () => ref.invalidate(folderListingProvider(key)),
            ),
            data: (listing) {
              final folders = onOpen != null ? listing.folders : const [];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    onOpen != null
                        ? context.l10n.arb.libraryFoldersSongsHere(
                            listing.folders.length,
                            listing.trackCount,
                          )
                        : context.l10n.arb.librarySongsHere(listing.trackCount),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                  if (onOpen != null && folders.isNotEmpty) ...[
                    const SizedBox(height: LekisSpacing.sm),
                    for (final entry in folders)
                      _FolderRow(
                        icon: Icons.folder_outlined,
                        name: entry.name,
                        count: entry.trackCount,
                        sourceId: location.sourceId,
                        path: entry.path,
                        onTap: () => onOpen!(entry.path),
                      ),
                    const Divider(height: LekisSpacing.xl),
                  ] else if (onOpen != null) ...[
                    const SizedBox(height: LekisSpacing.xs),
                    Text(
                      context.l10n.arb.libraryNoSubfolders,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

bool _hasSubtreeTracks(core.FolderListingDto listing) =>
    listing.trackCount > 0 || listing.folders.any((f) => f.trackCount > 0);

enum _FolderHeaderAction {
  playSubtree,
  playDirect,
  playNextSubtree,
  addDirectToQueue,
  addSubtreeToQueue,
}

enum _FolderRowAction {
  open,
  playSubtree,
  playDirect,
  playNextSubtree,
  addDirectToQueue,
  addSubtreeToQueue,
}

class _FolderHeaderActions extends ConsumerWidget {
  const _FolderHeaderActions({required this.location, required this.listing});

  final FolderLocation location;
  final core.FolderListingDto listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final hasDirectTracks = listing.trackCount > 0;
    final hasSubfolders = listing.folders.isNotEmpty;
    final hasSubtreeTracks = _hasSubtreeTracks(listing);
    final subtreeContext = PlayContextDto.folderSubtree(
      sourceId: location.sourceId,
      path: location.path,
    );
    final directContext = PlayContextDto.folder(
      sourceId: location.sourceId,
      path: location.path,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.tonalIcon(
          key: const ValueKey('folder-header.play'),
          onPressed: !hasSubtreeTracks
              ? null
              : () => hasSubfolders
                    ? _playFolderSubtree(
                        context,
                        ref,
                        location.sourceId,
                        location.path,
                      )
                    : _playFolder(
                        context,
                        ref,
                        location.sourceId,
                        location.path,
                      ),
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(
            hasSubfolders
                ? arb.folderPlayWithSubfolders
                : arb.libraryPlayFolder,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: LekisSpacing.xxs),
        LekisActionMenuButton<_FolderHeaderAction>(
          key: const ValueKey('folder-header.more'),
          title: location.name,
          subtitle: arb.libraryFoldersSongsHere(
            listing.folders.length,
            listing.trackCount,
          ),
          tooltip: arb.libraryMoreActionsFor(location.name),
          compact: true,
          actions: () => [
            LekisMenuAction(
              _FolderHeaderAction.playSubtree,
              Icons.play_arrow_rounded,
              arb.folderPlayWithSubfolders,
              enabled: hasSubtreeTracks,
            ),
            if (hasDirectTracks && hasSubfolders)
              LekisMenuAction(
                _FolderHeaderAction.playDirect,
                Icons.playlist_play_rounded,
                arb.folderPlayFolderOnly,
              ),
            LekisMenuAction(
              _FolderHeaderAction.playNextSubtree,
              Icons.queue_play_next_rounded,
              arb.folderPlayNextWithSubfolders,
              startsGroup: true,
              enabled: hasSubtreeTracks,
            ),
            if (hasDirectTracks)
              LekisMenuAction(
                _FolderHeaderAction.addDirectToQueue,
                Icons.add_to_queue_rounded,
                arb.folderAddToQueue,
              ),
            LekisMenuAction(
              _FolderHeaderAction.addSubtreeToQueue,
              Icons.playlist_add_rounded,
              arb.folderAddWithSubfoldersToQueue,
              enabled: hasSubtreeTracks,
            ),
          ],
          onSelected: (action) {
            switch (action) {
              case _FolderHeaderAction.playSubtree:
                _playFolderSubtree(
                  context,
                  ref,
                  location.sourceId,
                  location.path,
                );
              case _FolderHeaderAction.playDirect:
                _playFolder(context, ref, location.sourceId, location.path);
              case _FolderHeaderAction.playNextSubtree:
                queueContext(
                  context,
                  ref,
                  subtreeContext,
                  where: QueuePlacement.next,
                );
              case _FolderHeaderAction.addDirectToQueue:
                queueContext(
                  context,
                  ref,
                  directContext,
                  where: QueuePlacement.end,
                );
              case _FolderHeaderAction.addSubtreeToQueue:
                queueContext(
                  context,
                  ref,
                  subtreeContext,
                  where: QueuePlacement.end,
                );
            }
          },
        ),
      ],
    );
  }
}

Future<void> _playFolderSubtree(
  BuildContext context,
  WidgetRef ref,
  int sourceId,
  String path,
) async {
  final ok = await ref
      .read(playerActionsProvider)
      .playFolderSubtree(sourceId, path);
  if (!ok && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.arb.folderNoTracksInSubtree)),
    );
  }
}

Future<void> _playFolder(
  BuildContext context,
  WidgetRef ref,
  int sourceId,
  String path, {
  bool checkContents = false,
}) async {
  // Row counts include descendants. Folder playback only includes direct tracks.
  if (checkContents) {
    try {
      final listing = await ref.read(
        folderListingProvider((sourceId: sourceId, path: path)).future,
      );
      if (!context.mounted) return;
      if (listing.trackCount == 0) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.libraryNoSongsDirectlyInThis),
          ),
        );
        return;
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }
  }
  if (!context.mounted) return;
  final ok = await ref.read(playerActionsProvider).playFolder(sourceId, path);
  if (!ok && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.arb.libraryCannotPlayThisFolder)),
    );
  }
}

class _FolderRow extends ConsumerWidget {
  const _FolderRow({
    required this.icon,
    required this.sourceId,
    required this.path,
    required this.name,
    required this.count,
    required this.onTap,
    this.onBrowseRemote,
  });

  final IconData icon;
  final int sourceId;
  final String path;
  final String name;
  final int count;
  final VoidCallback onTap;
  final VoidCallback? onBrowseRemote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return PressFeedback(
      child: InkWell(
        borderRadius: BorderRadius.circular(LekisRadius.sm),
        onTap: onTap,
        child: SizedBox(
          height: LekisSizes.touchTargetMin + LekisSpacing.sm,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
            child: Row(
              children: [
                Icon(icon, color: colors.accent),
                const SizedBox(width: LekisSpacing.md),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                Text(
                  count == 0 && onBrowseRemote != null
                      ? SourcesStrings.scanModeManual
                      : context.l10n.arb.librarySongs4(count),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: LekisText.tabularFigures,
                  ),
                ),
                if (onBrowseRemote != null)
                  IconButton(
                    tooltip: SourcesStrings.browseFiles,
                    onPressed: onBrowseRemote,
                    icon: const Icon(Icons.cloud_queue_rounded, size: 20),
                  ),
                LekisActionMenuButton<_FolderRowAction>(
                  title: name,
                  subtitle: context.l10n.arb.librarySongs5(count),
                  tooltip: context.l10n.arb.libraryMoreActionsFor(name),
                  actions: () {
                    final arb = context.l10n.arb;
                    final hasTracks = count > 0;
                    return [
                      LekisMenuAction(
                        _FolderRowAction.open,
                        Icons.folder_open_rounded,
                        arb.libraryOpenFolder,
                      ),
                      LekisMenuAction(
                        _FolderRowAction.playSubtree,
                        Icons.play_arrow_rounded,
                        arb.folderPlayWithSubfolders,
                        startsGroup: true,
                        enabled: hasTracks,
                      ),
                      LekisMenuAction(
                        _FolderRowAction.playDirect,
                        Icons.playlist_play_rounded,
                        arb.folderPlayFolderOnly,
                        enabled: hasTracks,
                      ),
                      LekisMenuAction(
                        _FolderRowAction.playNextSubtree,
                        Icons.queue_play_next_rounded,
                        arb.folderPlayNextWithSubfolders,
                        startsGroup: true,
                        enabled: hasTracks,
                      ),
                      LekisMenuAction(
                        _FolderRowAction.addDirectToQueue,
                        Icons.add_to_queue_rounded,
                        arb.folderAddToQueue,
                        enabled: hasTracks,
                      ),
                      LekisMenuAction(
                        _FolderRowAction.addSubtreeToQueue,
                        Icons.playlist_add_rounded,
                        arb.folderAddWithSubfoldersToQueue,
                        enabled: hasTracks,
                      ),
                    ];
                  },
                  onSelected: (action) {
                    final subtreeContext = PlayContextDto.folderSubtree(
                      sourceId: sourceId,
                      path: path,
                    );
                    final directContext = PlayContextDto.folder(
                      sourceId: sourceId,
                      path: path,
                    );
                    switch (action) {
                      case _FolderRowAction.open:
                        onTap();
                      case _FolderRowAction.playSubtree:
                        _playFolderSubtree(context, ref, sourceId, path);
                      case _FolderRowAction.playDirect:
                        _playFolder(
                          context,
                          ref,
                          sourceId,
                          path,
                          checkContents: true,
                        );
                      case _FolderRowAction.playNextSubtree:
                        queueContext(
                          context,
                          ref,
                          subtreeContext,
                          where: QueuePlacement.next,
                        );
                      case _FolderRowAction.addDirectToQueue:
                        queueContext(
                          context,
                          ref,
                          directContext,
                          where: QueuePlacement.end,
                        );
                      case _FolderRowAction.addSubtreeToQueue:
                        queueContext(
                          context,
                          ref,
                          subtreeContext,
                          where: QueuePlacement.end,
                        );
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoDirectTracks extends StatelessWidget {
  const _NoDirectTracks();

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.xl,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      child: Column(
        children: [
          Icon(
            Icons.music_off_outlined,
            size: LekisSpacing.xxxl,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: LekisSpacing.sm),
          Text(
            context.l10n.arb.libraryNoSongsDirectlyInThis,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return Row(
      children: [
        Expanded(
          child: Text(
            context.l10n.arb.sourcesBrowseFailed,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.danger),
          ),
        ),
        TextButton(
          onPressed: onRetry,
          child: Text(context.l10n.arb.actionRetry),
        ),
      ],
    );
  }
}

class _PickPrompt extends StatelessWidget {
  const _PickPrompt();

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.folder_open_outlined,
            size: LekisSpacing.xxxl,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: LekisSpacing.sm),
          Text(
            context.l10n.arb.librarySelectASourceToBrowse,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
