part of 'downloads_page.dart';

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.state});

  final DownloadsState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final active = state.active.where((e) => e.isActive).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: LekisSpacing.xl),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFeatures: LekisText.tabularFigures),
        child: SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.offline_pin_outlined,
              title: l10n.arb.downloadsDownloaded2(state.readyCount),
              subtitle: Text(
                active > 0
                    ? l10n.arb.downloadsTotalWithActive(
                        formatBytes(state.totalBytes),
                        active,
                      )
                    : l10n.arb.downloadsTotalOnly(
                        formatBytes(state.totalBytes),
                      ),
                style: const TextStyle(fontFeatures: LekisText.tabularFigures),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadTile extends ConsumerWidget {
  const _DownloadTile({super.key, required this.entry});

  final DownloadEntry entry;

  Future<bool> _confirmRemove(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (context) => LekisPanel(
        title: l10n.arb.downloadsRemoveDownload2,
        body: Text(l10n.arb.downloadsTheCachedFileForWill(entry.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            style: LekisButtonStyles.destructiveFilled(context),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.arb.downloadsRemove),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await _confirmRemove(context)) return;
    try {
      await container
          .read(downloadsProvider.notifier)
          .removeDownload(entry.trackId);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.arb.downloadsFailedToRemoveDownload(
                  describeCoreError(e),
                ),
              ),
            ),
          );
      }
    }
  }

  Future<void> _copyPath(BuildContext context) async {
    final path = entry.download.cachePath;
    if (path.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: path));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.downloadsFilePathCopied)),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.arb.downloadsFailedToCopyPath(describeCoreError(e)),
            ),
          ),
        );
    }
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final l10n = context.l10n;
    final track = entry.track;
    final action = await showLekisActionList(
      context,
      title: entry.title,
      subtitle: entry.subtitle,
      actions: [
        if (entry.download.cachePath.isNotEmpty)
          LekisMenuAction(
            'copy-path',
            Icons.copy_rounded,
            l10n.arb.downloadsCopyFilePath,
          ),
        if (entry.download.cachePath.isNotEmpty && canRevealFiles)
          LekisMenuAction(
            'reveal',
            Icons.folder_open_rounded,
            l10n.arb.downloadsShowInFolder,
          ),
        if (entry.download.cachePath.isNotEmpty && canRevealFiles)
          LekisMenuAction(
            'open-file',
            Icons.open_in_new_rounded,
            l10n.arb.downloadsOpenWithDefaultApp,
          ),
        if (track?.albumId != null)
          LekisMenuAction(
            'album',
            Icons.album_outlined,
            l10n.arb.downloadsViewAlbum,
          ),
        if (track != null && track.artists.isNotEmpty)
          LekisMenuAction(
            'artist',
            Icons.person_outline_rounded,
            l10n.arb.downloadsViewArtist,
          ),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'copy-path':
        await _copyPath(context);
      case 'reveal':
        final ok = await revealFile(entry.download.cachePath);
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(l10n.arb.downloadsCouldNotOpenTheFolder)),
            );
        }
      case 'open-file':
        final opened = await openFile(entry.download.cachePath);
        if (!opened && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(l10n.arb.downloadsCouldNotOpenTheFile)),
            );
        }
      case 'album':
        final albumId = track?.albumId;
        if (albumId == null || !context.mounted) return;
        await Navigator.of(context)
            .push(AlbumDetailPage.route(albumId.toInt()));
      case 'artist':
        final name = track?.artists.first.trim();
        if (name == null || name.isEmpty) return;
        final id = await container.read(artistIdForNameProvider(name).future);
        if (id == null) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(l10n.arb.downloadsArtistNotFoundInLibrary),
              ),
            );
          return;
        }
        if (!context.mounted) return;
        await Navigator.of(context).push(ArtistDetailPage.route(id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final track = entry.track;
    final actions = <Widget>[
      if (entry.isReady || entry.isActive)
        IconButton(
          tooltip: entry.isActive
              ? l10n.arb.downloadsCancelDownload
              : l10n.arb.downloadsPlayDownloaded,
          onPressed: entry.isActive
              ? () => ref
                    .read(downloadsProvider.notifier)
                    .removeDownload(entry.trackId)
              : () => ref
                    .read(downloadsProvider.notifier)
                    .playDownloaded(entry.trackId),
          icon: Icon(
            entry.isActive ? Icons.close_rounded : Icons.play_arrow_rounded,
          ),
        ),
      if (entry.isFailed || entry.isQueued)
        IconButton(
          tooltip: entry.isQueued
              ? l10n.arb.downloadsStartDownload
              : l10n.arb.actionRetry,
          onPressed: () =>
              ref.read(downloadsProvider.notifier).retry(entry.trackId),
          icon: const Icon(Icons.refresh_rounded),
        ),
      if (!entry.isActive)
        IconButton(
          tooltip: l10n.arb.downloadsRemoveDownload,
          onPressed: () => _remove(context, ref),
          icon: const Icon(Icons.delete_outline_rounded),
        ),
    ];
    return InkWell(
      onTap: entry.isReady
          ? () => ref
                .read(downloadsProvider.notifier)
                .playDownloaded(entry.trackId)
          : null,
      onLongPress: () => _showActions(context, ref),
      onSecondaryTap: () => _showActions(context, ref),
      borderRadius: BorderRadius.circular(LekisRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.lg,
          vertical: LekisSpacing.sm,
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: LekisSizes.listArtwork,
              child: track == null
                  ? Icon(
                      Icons.music_note_rounded,
                      color: colors.onSurfaceVariant,
                    )
                  : TrackArtwork(
                      trackId: track.id,
                      hasArtwork: track.artworkId != null || !track.isLocal,
                      placeholderLabel: track.title,
                    ),
            ),
            const SizedBox(width: LekisSpacing.md),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: entry.isReady
                          ? FontWeight.w500
                          : FontWeight.w600,
                    ),
                  ),
                  if (entry.subtitle.isNotEmpty)
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  Text(
                    entry.statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: entry.isFailed
                          ? colors.danger
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  if (entry.isFailed &&
                      entry.error != null &&
                      entry.error!.trim().isNotEmpty)
                    Text(
                      entry.error!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.danger,
                      ),
                    ),
                  if (entry.isActive) ...[
                    const SizedBox(height: LekisSpacing.xs),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(LekisRadius.pill),
                      child: LinearProgressIndicator(
                        value: entry.progress,
                        minHeight: LekisSpacing.xxs,
                        color: colors.accent,
                        backgroundColor: colors.outline,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(width: LekisSpacing.sm),
              // 最后一个按钮的图标与面板右侧的文字边距对齐。
              Transform.translate(
                offset: const Offset(LekisSpacing.md, 0),
                child: IconButtonTheme(
                  data: IconButtonThemeData(
                    style: IconButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant,
                    ),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
