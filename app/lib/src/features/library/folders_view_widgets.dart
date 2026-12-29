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
    final trackList = ref.watch(folderTracksListProvider(key));
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final gutter = pageGutterOf(context);
    final arb = context.l10n.arb;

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
          LayoutBuilder(
            builder: (context, constraints) {
              final listingData = listing.value;
              final actionsWidget = listing.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (data) =>
                    _FolderHeaderActions(location: location, listing: data),
              );

              if (onOpen != null) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: actionsWidget,
                );
              }

              final titleStyle = theme.textTheme.titleLarge ?? LekisText.title2;
              final textScaler = MediaQuery.textScalerOf(context);
              final textDirection =
                  Directionality.maybeOf(context) ?? TextDirection.ltr;

              double measureTextWidth(String value, TextStyle style) {
                final painter = TextPainter(
                  text: TextSpan(text: value, style: style),
                  maxLines: 1,
                  textDirection: textDirection,
                  textScaler: textScaler,
                )..layout();
                final w = painter.width;
                painter.dispose();
                return w;
              }

              final titleWidth = measureTextWidth(location.name, titleStyle);
              var actionsWidth = 0.0;
              if (listingData != null) {
                final playLabel = listingData.folders.isNotEmpty
                    ? arb.folderPlayWithSubfolders
                    : arb.libraryPlayFolder;
                final buttonTextStyle =
                    theme.textTheme.labelLarge ?? LekisText.callout;
                final labelWidth = measureTextWidth(playLabel, buttonTextStyle);
                final moreButtonWidth = UiProfile.current.isDesktop
                    ? 36.0
                    : LekisSizes.touchTargetMin;
                // Icon (20) + icon/label gap (8) + horizontal button padding (40)
                // + safety margin (12) + gap + more menu button.
                actionsWidth =
                    labelWidth + 80.0 + LekisSpacing.xs + moreButtonWidth;
              }

              final fitsSingleRow =
                  listingData == null ||
                  (titleWidth + LekisSpacing.sm + actionsWidth) <=
                      constraints.maxWidth;

              if (fitsSingleRow) {
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        location.name,
                        key: const ValueKey('folder-header.title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                    ),
                    if (listingData != null) ...[
                      const SizedBox(width: LekisSpacing.sm),
                      actionsWidget,
                    ],
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    location.name,
                    key: const ValueKey('folder-header.title'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                  const SizedBox(height: LekisSpacing.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: actionsWidget,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: LekisSpacing.xxs),
          listing.when(
            loading: () => Text(
              arb.libraryLoadingFolder,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            error: (_, _) => _InlineError(
              onRetry: () => ref.invalidate(folderListingProvider(key)),
            ),
            data: (listing) {
              final folders = onOpen != null ? listing.folders : const [];
              final countLabel = onOpen != null
                  ? arb.libraryFoldersSongsHere(
                      listing.folders.length,
                      listing.trackCount,
                    )
                  : arb.librarySongsHere(listing.trackCount);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListenableBuilder(
                    listenable: trackList,
                    builder: (context, _) {
                      final shared = SharedTrackMetadata.detectFromPagedList(
                        trackList,
                      );
                      final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: LekisText.tabularFigures,
                      );
                      if (shared.isEmpty) {
                        return Text(countLabel, style: subtitleStyle);
                      }
                      return Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: LekisSpacing.sm,
                        runSpacing: LekisSpacing.xs,
                        children: [
                          Text(countLabel, style: subtitleStyle),
                          if (shared.albumTitle != null)
                            Text(
                              '·  ${shared.albumTitle!}',
                              key: const ValueKey('folder-header.shared-album'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          if (shared.qualityBadge != null)
                            TrackQualityBadge(
                              key: const ValueKey(
                                'folder-header.shared-quality',
                              ),
                              label: shared.qualityBadge!,
                            ),
                        ],
                      );
                    },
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
                      arb.libraryNoSubfolders,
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
  revealFolder,
  rescanSource,
}

enum _FolderRowAction {
  open,
  revealFolder,
  playSubtree,
  playDirect,
  playNextSubtree,
  addDirectToQueue,
  addSubtreeToQueue,
  rescanSource,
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

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: LekisSpacing.xs,
      runSpacing: LekisSpacing.xs,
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
        LekisActionMenuButton<_FolderHeaderAction>(
          key: const ValueKey('folder-header.more'),
          title: location.name,
          subtitle: arb.libraryFoldersSongsHere(
            listing.folders.length,
            listing.trackCount,
          ),
          tooltip: arb.libraryMoreActionsFor(location.name),
          compact: true,
          actions: () {
            final fileGateway = ref.read(localFileGatewayProvider);
            final sources =
                ref.read(sourcesProvider).value ?? const <SourceConfigDto>[];
            SourceConfigDto? source;
            for (final s in sources) {
              if (s.id?.toInt() == location.sourceId) {
                source = s;
                break;
              }
            }
            final canReveal =
                fileGateway.canReveal && source?.kind == SourceKindDto.local;
            return [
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
              if (canReveal)
                LekisMenuAction(
                  _FolderHeaderAction.revealFolder,
                  Icons.folder_open_outlined,
                  revealFolderMenuLabel(context, gateway: fileGateway),
                  startsGroup: true,
                ),
              LekisMenuAction(
                _FolderHeaderAction.rescanSource,
                Icons.refresh_rounded,
                arb.localFileRescanSource,
                startsGroup: !canReveal,
              ),
            ];
          },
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
              case _FolderHeaderAction.revealFolder:
                unawaited(
                  revealLocalFolder(
                    context,
                    ref,
                    location.sourceId,
                    location.path,
                  ),
                );
              case _FolderHeaderAction.rescanSource:
                unawaited(
                  rescanFolderSource(
                    context,
                    ref,
                    location.sourceId,
                    location.sourceName,
                  ),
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
  final actions = ref.read(playerActionsProvider);
  final errorBefore = actions.contextErrorSeq;
  final ok = await actions.playFolderSubtree(sourceId, path);
  if (!ok && context.mounted && actions.contextErrorSeq == errorBefore) {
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
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(SharedTrackMetadata.describeError(error))),
        );
      }
      return;
    }
  }
  if (!context.mounted) return;
  final actions = ref.read(playerActionsProvider);
  final errorBefore = actions.contextErrorSeq;
  final ok = await actions.playFolder(sourceId, path);
  if (!ok && context.mounted && actions.contextErrorSeq == errorBefore) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.arb.libraryCannotPlayThisFolder)),
    );
  }
}

SourceConfigDto? _sourceById(WidgetRef ref, int sourceId) {
  final sources = ref.read(sourcesProvider).value ?? const <SourceConfigDto>[];
  for (final s in sources) {
    if (s.id?.toInt() == sourceId) return s;
  }
  return null;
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
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final minHeight = math.max(
      LekisSizes.touchTargetMin + LekisSpacing.sm,
      20.0 + 21.0 * textScale,
    );
    return PressFeedback(
      child: InkWell(
        borderRadius: BorderRadius.circular(LekisRadius.sm),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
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
                    final fileGateway = ref.read(localFileGatewayProvider);
                    final source = _sourceById(ref, sourceId);
                    final canReveal =
                        fileGateway.canReveal &&
                        source?.kind == SourceKindDto.local;
                    return [
                      LekisMenuAction(
                        _FolderRowAction.open,
                        Icons.folder_open_rounded,
                        arb.libraryOpenFolder,
                      ),
                      if (canReveal)
                        LekisMenuAction(
                          _FolderRowAction.revealFolder,
                          Icons.folder_open_outlined,
                          revealFolderMenuLabel(context, gateway: fileGateway),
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
                      LekisMenuAction(
                        _FolderRowAction.rescanSource,
                        Icons.refresh_rounded,
                        arb.localFileRescanSource,
                        startsGroup: true,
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
                      case _FolderRowAction.revealFolder:
                        unawaited(
                          revealLocalFolder(context, ref, sourceId, path),
                        );
                      case _FolderRowAction.rescanSource:
                        final source = _sourceById(ref, sourceId);
                        final sourceName =
                            (source != null && source.name.isNotEmpty)
                            ? source.name
                            : name;
                        unawaited(
                          rescanFolderSource(
                            context,
                            ref,
                            sourceId,
                            sourceName,
                          ),
                        );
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
