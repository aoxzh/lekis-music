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
            ? L10n.arb.libraryCountingDuplicates
            : L10n.arb.libraryDuplicateGroupCount(groups),
        subtitle: Text(
          [
            if (tracks != null) L10n.arb.libraryTracksInLibraryPeriod(tracks),
            L10n.arb.libraryMatchedByNormalizedTitleArtist,
            L10n.arb.libraryKeepTheLosslessVersionWith,
          ].join('\n'),
        ),
      ),
    );
  }
}

String _normalizedDuplicatePath(String path) =>
    path.trim().replaceAll('\\', '/');

/// Returns `true` when [track] looks like a CUE sheet slice or shares the same
/// underlying file path with another entry in [group]. Physical single-track
/// deletion must be disabled for such entries so sibling tracks are not lost.
bool isSharedOrCueDuplicate(DuplicateTrackDto track, DuplicateGroupDto group) {
  final normPath = _normalizedDuplicatePath(track.path);
  final lowerPath = normPath.toLowerCase();
  if (lowerPath.endsWith('.cue') ||
      lowerPath.contains('.cue#') ||
      lowerPath.contains('.cue:') ||
      lowerPath.contains('#track')) {
    return true;
  }
  final formatLower = (track.format ?? '').toLowerCase();
  final codecLower = (track.codec ?? '').toLowerCase();
  if (formatLower.contains('cue') || codecLower.contains('cue')) {
    return true;
  }
  if (normPath.isNotEmpty) {
    var sameFileCount = 0;
    for (final other in group.tracks) {
      if (other.sourceId == track.sourceId &&
          _normalizedDuplicatePath(other.path) == normPath) {
        sameFileCount++;
        if (sameFileCount > 1) return true;
      }
    }
  }
  return false;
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
      if (!t.suggestedKeep &&
          t.sourceId != null &&
          t.path.trim().isNotEmpty &&
          !isSharedOrCueDuplicate(t, group))
        t,
  ];

  bool _hasProtectedSharedOrCueCopies(DuplicateGroupDto group) => group.tracks
      .any((t) => !t.suggestedKeep && isSharedOrCueDuplicate(t, group));

  Future<void> _deleteCopies(
    List<DuplicateTrackDto> targets,
    DuplicateTrackDto? keep,
  ) async {
    if (_deleting || targets.isEmpty) return;
    final group = widget.group;
    final hasSharedCue = targets.any((t) => isSharedOrCueDuplicate(t, group));
    final totalBytes = targets.fold<int>(
      0,
      (sum, t) => sum + t.sizeBytes.toInt(),
    );
    var deleteDisk = false;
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
                    l10n.arb.libraryKeeping,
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
                  l10n.arb.libraryWillRemoveLowerQualityCopies(
                    targets.length,
                    formatBytes(totalBytes),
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
                if (hasSharedCue)
                  Padding(
                    padding: const EdgeInsets.only(bottom: LekisSpacing.xs),
                    child: Text(
                      l10n.pick(
                        '包含 CUE 或多曲共享文件，已禁止删除磁盘文件以保护其他曲目。',
                        'Includes CUE or shared multi-track files; disk deletion is disabled to protect sibling tracks.',
                        zhTw: '包含 CUE 或多曲共享檔案，已停用刪除磁碟檔案以保護其他曲目。',
                        ja: 'CUE または複数曲で共有されているファイルを含むため、他の曲を保護するためディスク削除は無効です。',
                      ),
                      key: const ValueKey(
                        'duplicate.shared-cue-dialog-warning',
                      ),
                      style: text.bodySmall?.copyWith(
                        color: colors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                CheckboxListTile(
                  key: const ValueKey('duplicate.delete-disk-toggle'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: hasSharedCue ? false : deleteDisk,
                  onChanged: hasSharedCue
                      ? null
                      : (v) => setDialogState(() => deleteDisk = v ?? false),
                  title: Text(UnifiedStrings.deleteDiskToggle),
                  subtitle: Text(
                    deleteDisk && !hasSharedCue
                        ? UnifiedStrings.deleteDiskHint
                        : l10n.pick(
                            '默认仅从资料库移除记录，保留磁盘原文件',
                            'By default, removes from library only and keeps files on disk',
                            zhTw: '預設僅從媒體庫移除紀錄，保留磁碟原檔案',
                            ja: '既定ではライブラリからのみ削除し、ディスク上のファイルは保持します',
                          ),
                    style: text.bodySmall?.copyWith(
                      color: deleteDisk && !hasSharedCue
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
                child: Text(l10n.arb.actionCancel),
              ),
              FilledButton(
                key: const ValueKey('duplicate.delete-confirm'),
                style: LekisButtonStyles.destructiveFilled(context),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(UnifiedStrings.deleteConfirmBtn),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    final effectiveDeleteDisk = hasSharedCue ? false : deleteDisk;

    setState(() => _deleting = true);
    var deletedCount = 0;
    var freedBytes = 0;
    Object? lastError;
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final gateway = container.read(unifiedLibraryGatewayProvider);
      for (final t in targets) {
        final sid = t.sourceId;
        if (sid == null) continue;
        try {
          final ok = await gateway.deleteDuplicateFile(
            sourceId: sid.toInt(),
            path: t.path,
            deleteSourceFile: effectiveDeleteDisk,
          );
          if (ok) {
            deletedCount++;
            freedBytes += t.sizeBytes.toInt();
          }
        } catch (e) {
          lastError = e;
        }
      }
      container.invalidate(libraryHealthSummaryProvider);
      container.invalidate(duplicateGroupListProvider);
      if (mounted) {
        if (deletedCount > 0 && lastError == null) {
          showFeatureSnack(
            context,
            UnifiedStrings.deleteDone(
              deletedCount,
              formatBytes(freedBytes),
              disk: effectiveDeleteDisk,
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
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _merging = true);
    try {
      final merged = await container
          .read(unifiedLibraryGatewayProvider)
          .mergeTracks(keepId, absorb);
      container.invalidate(libraryHealthSummaryProvider);
      container.invalidate(duplicateGroupListProvider);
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
        ? l10n.arb.libraryUnknownTitle
        : group.title;
    final artist = group.artistLine.trim().isEmpty
        ? l10n.unknownArtist
        : group.artistLine;
    final album = group.albumTitle?.trim();
    final parts = <String>[
      artist,
      if (album != null && album.isNotEmpty) album,
      l10n.arb.libraryCopies(group.tracks.length),
      if (alreadyUnified) UnifiedStrings.alreadyMerged,
    ];
    if (keep != null && keep.format != null) {
      parts.add(l10n.arb.libraryKeep(keep.format!));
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
            isSharedOrCue:
                !track.suggestedKeep && isSharedOrCueDuplicate(track, group),
            onDelete:
                !track.suggestedKeep &&
                    track.sourceId != null &&
                    track.path.trim().isNotEmpty &&
                    !isSharedOrCueDuplicate(track, group)
                ? () => _deleteCopies([track], keep)
                : null,
          ),
        if (_hasProtectedSharedOrCueCopies(group))
          Padding(
            padding: const EdgeInsets.fromLTRB(
              settingsTextInset,
              LekisSpacing.xs,
              settingsRowInset,
              LekisSpacing.xs,
            ),
            child: Row(
              key: ValueKey('duplicate.shared-cue-banner.${group.keepTrackId}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.shield_outlined,
                    size: 16,
                    color: colors.accent,
                  ),
                ),
                const SizedBox(width: LekisSpacing.xs),
                Expanded(
                  child: Text(
                    l10n.pick(
                      '检测到 CUE 分轨或共享文件，已从单曲删除候选中排除以保护同文件下的其他曲目。',
                      'CUE or shared multi-track files are excluded from single-track deletion to protect sibling tracks.',
                      zhTw: '偵測到 CUE 分軌或共享檔案，已從單曲刪除候選中排除以保護同檔案下的其他曲目。',
                      ja: 'CUE トラックまたは共有ファイルは、同じファイル内の他の曲を保護するため単曲削除の対象から除外されています。',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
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
                    style: LekisButtonStyles.destructiveOutlined(context),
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
    this.isSharedOrCue = false,
    this.onDelete,
  });

  final DuplicateTrackDto track;
  final String title;
  final bool isSharedOrCue;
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
                    : isSharedOrCue
                    ? Icons.shield_outlined
                    : Icons.delete_outline_rounded,
                size: 18,
                color: keep
                    ? colors.accent
                    : isSharedOrCue
                    ? colors.accent
                    : colors.onSurfaceVariant,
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
                        keep ? L10n.arb.libraryKeep2 : L10n.arb.libraryRemove,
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
                  if (isSharedOrCue) ...[
                    const SizedBox(height: LekisSpacing.xxs),
                    Text(
                      context.l10n.pick(
                        'CUE / 多曲共享文件 · 已禁止单曲物理删除',
                        'CUE / shared multi-track file · single-track deletion disabled',
                        zhTw: 'CUE / 多曲共享檔案 · 已停用單曲實體刪除',
                        ja: 'CUE / 複数曲共有ファイル · 単曲物理削除は無効',
                      ),
                      key: ValueKey(
                        'duplicate.shared-cue-warning.${track.trackId}',
                      ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (onDelete != null)
              IconButton(
                key: ValueKey('duplicate.delete-row.${track.trackId}'),
                tooltip: UnifiedStrings.deleteThisCopy,
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
              ),
            IconButton(
              key: ValueKey(
                'duplicate.play-row.${track.trackId}.${track.path}',
              ),
              tooltip: context.l10n.arb.libraryPlayThisCopy,
              onPressed: () => ref
                  .read(playerActionsProvider)
                  .playTrackCopy(
                    trackId: track.trackId.toInt(),
                    sourceId: track.sourceId?.toInt(),
                    path: track.path,
                  ),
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
        eyebrow: L10n.arb.libraryDuplicates,
        title: L10n.arb.libraryNoDuplicatesFound,
        message: L10n.arb.libraryBetterTagsMeanBetterMatches,
      ),
    );
  }
}
