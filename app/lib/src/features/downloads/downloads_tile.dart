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
      child: SettingsGroup(
        children: [
          SettingsTile(
            icon: Icons.offline_pin_outlined,
            title: l10n.pick(
              '已下载 ${state.readyCount} 首',
              '${state.readyCount} Downloaded',
            ),
            subtitle: Text(
              l10n.pick(
                '共 ${formatBytes(state.totalBytes)}'
                    '${active > 0 ? ' · $active 首正在下载' : ''}',
                '${formatBytes(state.totalBytes)} total'
                    '${active > 0 ? ' · $active downloading' : ''}',
              ),
            ),
          ),
        ],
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
        title: l10n.pick('删除下载？', 'Remove Download?'),
        body: Text(
          l10n.pick(
            '“${entry.title}”的缓存文件会被删除，之后需要重新下载。',
            'The cached file for "${entry.title}" will be deleted and will need to be downloaded again.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.pick('删除', 'Remove')),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    if (!await _confirmRemove(context)) return;
    try {
      await ref.read(downloadsProvider.notifier).removeDownload(entry.trackId);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.pick(
                  '删除下载失败：${describeCoreError(e)}',
                  'Failed to remove download: ${describeCoreError(e)}',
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
          SnackBar(
            content: Text(context.l10n.pick('已复制文件路径', 'File path copied')),
          ),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.pick('复制路径失败：$e', 'Failed to copy path: $e'),
            ),
          ),
        );
    }
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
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
            l10n.pick('复制文件路径', 'Copy File Path'),
          ),
        if (entry.download.cachePath.isNotEmpty && canRevealFiles)
          LekisMenuAction(
            'reveal',
            Icons.folder_open_rounded,
            l10n.pick('在文件夹中显示', 'Show in Folder'),
          ),
        if (entry.download.cachePath.isNotEmpty && canRevealFiles)
          LekisMenuAction(
            'open-file',
            Icons.open_in_new_rounded,
            l10n.pick('用其他应用打开', 'Open with Default App'),
          ),
        if (track?.albumId != null)
          LekisMenuAction(
            'album',
            Icons.album_outlined,
            l10n.pick('查看专辑', 'View Album'),
          ),
        if (track != null && track.artists.isNotEmpty)
          LekisMenuAction(
            'artist',
            Icons.person_outline_rounded,
            l10n.pick('查看艺人', 'View Artist'),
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
              SnackBar(
                content: Text(
                  l10n.pick('无法打开文件夹', 'Could not open the folder'),
                ),
              ),
            );
        }
      case 'open-file':
        final opened = await openFile(entry.download.cachePath);
        if (!opened && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(l10n.pick('无法打开文件', 'Could not open the file')),
              ),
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
        final id = await ref.read(artistIdForNameProvider(name).future);
        if (id == null) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  l10n.pick('资料库里没有这位艺人', 'Artist not found in library'),
                ),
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
              ? l10n.pick('取消下载', 'Cancel Download')
              : l10n.pick('播放已下载', 'Play Downloaded'),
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
              ? l10n.pick('开始下载', 'Start Download')
              : l10n.pick('重试', 'Retry'),
          onPressed: () =>
              ref.read(downloadsProvider.notifier).retry(entry.trackId),
          icon: const Icon(Icons.refresh_rounded),
        ),
      if (!entry.isActive)
        IconButton(
          tooltip: l10n.pick('删除下载', 'Remove Download'),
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
