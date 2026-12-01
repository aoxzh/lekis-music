part of 'library_health_page.dart';

// ---------------------------------------------------------------------------
// 重复歌曲
// ---------------------------------------------------------------------------

class _DuplicatesTab extends ConsumerWidget {
  const _DuplicatesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(duplicateGroupListProvider);
    final summary = ref.watch(libraryHealthSummaryProvider).value;
    final header = _DuplicatesHeader(summary: summary);

    return ListenableBuilder(
      listenable: list,
      builder: (context, _) {
        if (list.error != null) {
          return _FlatList(
            header: header,
            itemCount: 1,
            itemBuilder: (_, _) =>
                _InlineError(error: list.error!, onRetry: list.retry),
          );
        }
        if (list.isInitialLoading) {
          return _FlatList(
            header: header,
            itemCount: 1,
            itemBuilder: (_, _) => const _LoadingBlock(),
          );
        }
        if (list.isEmpty) {
          return _FlatList(
            header: header,
            itemCount: 1,
            itemBuilder: (_, _) => const _EmptyDuplicates(),
          );
        }
        return _FlatList(
          header: header,
          itemCount: list.itemCount,
          itemBuilder: (context, index) {
            final group = list.itemAt(index);
            if (group == null) return const _LoadingRow();
            return _DuplicateGroupRow(group: group);
          },
        );
      },
    );
  }
}

class _DuplicatesHeader extends StatelessWidget {
  const _DuplicatesHeader({required this.summary});

  final LibraryHealthSummaryDto? summary;

  @override
  Widget build(BuildContext context) {
    final groups = summary?.duplicateGroups.toInt();
    final tracks = summary?.totalTracks.toInt();
    return Padding(
      padding: const EdgeInsets.only(bottom: LekisSpacing.md),
      child: SettingsTile(
        icon: Icons.content_copy_rounded,
        title: groups == null
            ? L10n.tr('正在统计重复歌曲…', 'Counting duplicates…')
            : L10n.tr(
                '发现 $groups 组重复',
                groups == 1 ? '1 duplicate group' : '$groups duplicate groups',
              ),
        subtitle: Text(
          [
            if (tracks != null)
              L10n.tr(
                '资料库共 $tracks 首曲目。',
                tracks == 1
                    ? '1 track in library.'
                    : '$tracks tracks in library.',
              ),
            L10n.tr(
              '按规范化后的标题、艺人、专辑和 ±2 秒时长匹配；同一组出现多个 '
                  'MusicBrainz 录音 ID 时视为不同录音。',
              'Matched by normalized title, artist, album and duration (±2 s). '
                  'Different MusicBrainz recording IDs in a group count as different recordings.',
            ),
            L10n.tr(
              '建议保留无损、采样率 / 位深 / 比特率更高、文件更大的版本；不会自动删除任何文件。',
              'Keep the lossless version with the higher sample rate, bit depth or bitrate '
                  'and larger file. Nothing is deleted automatically.',
            ),
          ].join('\n'),
        ),
      ),
    );
  }
}

class _DuplicateGroupRow extends ConsumerStatefulWidget {
  const _DuplicateGroupRow({required this.group});

  final DuplicateGroupDto group;

  @override
  ConsumerState<_DuplicateGroupRow> createState() => _DuplicateGroupRowState();
}

class _DuplicateGroupRowState extends ConsumerState<_DuplicateGroupRow> {
  bool _merging = false;
  bool _deleting = false;

  List<int> _absorbableIds(DuplicateGroupDto group) {
    final keepId = group.keepTrackId;
    return {
      for (final t in group.tracks)
        if (t.trackId != keepId) t.trackId,
    }.toList(growable: false);
  }

  List<DuplicateTrackDto> _lowerQualityCopies(DuplicateGroupDto group) => [
    for (final t in group.tracks)
      if (!t.suggestedKeep && t.sourceId != null && t.path.trim().isNotEmpty) t,
  ];

  Future<void> _deleteCopies(
    List<DuplicateTrackDto> targets,
    DuplicateTrackDto? keep,
  ) async {
    if (_deleting || targets.isEmpty) return;
    final totalBytes = targets.fold<int>(
      0,
      (sum, t) => sum + t.sizeBytes.toInt(),
    );
    var deleteDisk = true;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final l10n = context.l10n;
          final colors = context.lekisColors;
          final text = Theme.of(context).textTheme;
          return LekisPanel(
            title: UnifiedStrings.deleteConfirmTitle,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (keep != null) ...[
                  Text(
                    l10n.pick('保留版本：', 'Keeping:'),
                    style: text.labelMedium?.copyWith(
                      color: colors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: LekisSpacing.xxs),
                  Text(
                    '${keep.format ?? ''} · ${_displayPath(keep.path)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: LekisSpacing.md),
                ],
                Text(
                  l10n.pick(
                    '将移除以下 ${targets.length} 个低音质版本（约 ${formatBytes(totalBytes)}）：',
                    'Will remove ${targets.length} lower-quality copies (~${formatBytes(totalBytes)}):',
                  ),
                  style: text.labelMedium?.copyWith(
                    color: colors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: LekisSpacing.xs),
                for (final t in targets)
                  Padding(
                    padding: const EdgeInsets.only(bottom: LekisSpacing.xs),
                    child: Text(
                      '• ${t.format ?? t.codec ?? ''} · ${_displayPath(t.path)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                  ),
                const SizedBox(height: LekisSpacing.sm),
                CheckboxListTile(
                  key: const ValueKey('duplicate.delete-disk-toggle'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: deleteDisk,
                  onChanged: (v) =>
                      setDialogState(() => deleteDisk = v ?? true),
                  title: Text(UnifiedStrings.deleteDiskToggle),
                  subtitle: Text(
                    UnifiedStrings.deleteDiskHint,
                    style: text.bodySmall?.copyWith(
                      color: deleteDisk
                          ? colors.danger
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.pick('取消', 'Cancel')),
              ),
              FilledButton(
                key: const ValueKey('duplicate.delete-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.danger,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(UnifiedStrings.deleteConfirmBtn),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    var deletedCount = 0;
    var freedBytes = 0;
    Object? lastError;
    try {
      final gateway = ref.read(unifiedLibraryGatewayProvider);
      for (final t in targets) {
        final sid = t.sourceId;
        if (sid == null) continue;
        try {
          final ok = await gateway.deleteDuplicateFile(
            sourceId: sid.toInt(),
            path: t.path,
            deleteSourceFile: deleteDisk,
          );
          if (ok) {
            deletedCount++;
            freedBytes += t.sizeBytes.toInt();
          }
        } catch (e) {
          lastError = e;
        }
      }
      ref.invalidate(libraryHealthSummaryProvider);
      ref.invalidate(duplicateGroupListProvider);
      if (mounted) {
        if (deletedCount > 0) {
          showFeatureSnack(
            context,
            UnifiedStrings.deleteDone(
              deletedCount,
              formatBytes(freedBytes),
              disk: deleteDisk,
            ),
          );
        } else if (lastError != null) {
          showFeatureSnack(context, describeCoreError(lastError));
        }
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _mergeGroup() async {
    if (_merging) return;
    final group = widget.group;
    final keepId = group.keepTrackId;
    final absorb = _absorbableIds(group);
    if (absorb.isEmpty) {
      if (mounted) {
        showFeatureSnack(context, UnifiedStrings.alreadyMerged);
      }
      return;
    }
    setState(() => _merging = true);
    try {
      final merged = await ref
          .read(unifiedLibraryGatewayProvider)
          .mergeTracks(keepId, absorb);
      ref.invalidate(libraryHealthSummaryProvider);
      ref.invalidate(duplicateGroupListProvider);
      if (mounted) {
        showFeatureSnack(
          context,
          merged > 0
              ? UnifiedStrings.mergeDone(merged)
              : UnifiedStrings.alreadyMerged,
        );
      }
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _merging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final group = widget.group;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final absorbable = _absorbableIds(group);
    final alreadyUnified = absorbable.isEmpty;
    DuplicateTrackDto? keep;
    for (final track in group.tracks) {
      if (track.suggestedKeep) {
        keep = track;
        break;
      }
    }
    final title = group.title.trim().isEmpty
        ? l10n.pick('未知标题', 'Unknown Title')
        : group.title;
    final artist = group.artistLine.trim().isEmpty
        ? l10n.unknownArtist
        : group.artistLine;
    final album = group.albumTitle?.trim();
    final parts = <String>[
      artist,
      if (album != null && album.isNotEmpty) album,
      l10n.pick('${group.tracks.length} 个版本', '${group.tracks.length} copies'),
      if (alreadyUnified) UnifiedStrings.alreadyMerged,
    ];
    if (keep != null && keep.format != null) {
      parts.add(l10n.pick('建议保留 ${keep.format}', 'Keep ${keep.format}'));
    }
    return ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: settingsRowInset),
      leading: SettingsLeadingIcon(Icons.library_music_outlined),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge,
      ),
      subtitle: Text(
        parts.join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      children: [
        for (final track in group.tracks)
          _DuplicateVersionRow(
            track: track,
            title: title,
            onDelete:
                !track.suggestedKeep &&
                    track.sourceId != null &&
                    track.path.trim().isNotEmpty
                ? () => _deleteCopies([track], keep)
                : null,
          ),
        if (group.tracks.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              settingsTextInset,
              LekisSpacing.xs,
              settingsRowInset,
              LekisSpacing.md,
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                if (alreadyUnified) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: colors.accent,
                      ),
                      const SizedBox(width: LekisSpacing.xs),
                      Text(
                        UnifiedStrings.alreadyMerged,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    key: ValueKey('duplicate.sources.${group.keepTrackId}'),
                    onPressed: () => showTrackSourcesSheet(
                      context,
                      trackId: group.keepTrackId,
                      trackTitle: title,
                    ),
                    icon: const Icon(Icons.layers_outlined, size: 18),
                    label: Text(UnifiedStrings.menuTitle),
                  ),
                ] else
                  FilledButton.tonalIcon(
                    key: ValueKey('duplicate.merge.${group.keepTrackId}'),
                    onPressed: _merging || _deleting ? null : _mergeGroup,
                    icon: _merging
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.merge_rounded, size: 18),
                    label: Text(UnifiedStrings.mergeAction),
                  ),
                if (_lowerQualityCopies(group).isNotEmpty)
                  OutlinedButton.icon(
                    key: ValueKey(
                      'duplicate.delete-lower.${group.keepTrackId}',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.danger,
                      side: BorderSide(
                        color: colors.danger.withValues(alpha: 0.45),
                      ),
                    ),
                    onPressed: _deleting || _merging
                        ? null
                        : () => _deleteCopies(_lowerQualityCopies(group), keep),
                    icon: _deleting
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(UnifiedStrings.deleteLowerQuality),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DuplicateVersionRow extends ConsumerWidget {
  const _DuplicateVersionRow({
    required this.track,
    required this.title,
    this.onDelete,
  });

  final DuplicateTrackDto track;
  final String title;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final keep = track.suggestedKeep;
    final tech = _trackTech(
      format: track.format,
      codec: track.codec,
      bitrateKbps: track.bitrateKbps,
      bitDepth: track.bitDepth,
      sampleRate: track.sampleRate,
      sizeBytes: track.sizeBytes.toInt(),
      durationMs: track.durationMs.toInt(),
    );
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return InkWell(
      onTap: track.albumId == null
          ? null
          : () =>
                Navigator.of(context)
                    .push(AlbumDetailPage.route(track.albumId!.toInt())),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          settingsTextInset,
          LekisSpacing.sm,
          LekisSpacing.sm,
          LekisSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                keep
                    ? Icons.check_circle_rounded
                    : Icons.delete_outline_rounded,
                size: 18,
                color: keep ? colors.accent : colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: LekisSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: LekisSpacing.xs,
                    runSpacing: LekisSpacing.xs,
                    children: [
                      Text(
                        keep
                            ? L10n.tr('建议保留', 'Keep')
                            : L10n.tr('建议删除', 'Remove'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: keep ? colors.accent : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (track.title.trim().isNotEmpty &&
                          track.title.trim() != title)
                        Text(
                          track.title,
                          style: meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                  const SizedBox(height: LekisSpacing.xxs),
                  Text(
                    _displayPath(track.path),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: meta,
                  ),
                  if (tech.isNotEmpty) ...[
                    const SizedBox(height: LekisSpacing.xxs),
                    Text(tech, style: meta),
                  ],
                ],
              ),
            ),
            if (onDelete != null)
              IconButton(
                tooltip: UnifiedStrings.deleteThisCopy,
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
              ),
            IconButton(
              tooltip: context.l10n.pick('播放这个版本', 'Play this copy'),
              onPressed: () => ref.read(playerActionsProvider).playTracks([
                track.trackId.toInt(),
              ]),
              icon: const Icon(Icons.play_arrow_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDuplicates extends StatelessWidget {
  const _EmptyDuplicates();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 380,
      child: LekisEmptyState(
        mascot: LekisMascotPose.thumbsUp,
        mascotSize: 112,
        eyebrow: L10n.tr('重复歌曲', 'Duplicates'),
        title: L10n.tr('没有发现重复歌曲', 'No Duplicates Found'),
        message: L10n.tr(
          '标签越完整，检测越准确。修改标签后回到这里按刷新重新统计；不会读取或修改音频文件。',
          'Better tags mean better matches. After editing tags, come back and refresh to recount. Audio files are never read or changed.',
        ),
      ),
    );
  }
}

