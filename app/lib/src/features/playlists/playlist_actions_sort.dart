part of 'playlist_actions.dart';

enum PlaylistSortMode {
  title,
  artist,
  album,
  added,
  duration,
  reverse,
  shuffle,
}

String _sortLabel(PlaylistSortMode mode) => switch (mode) {
  PlaylistSortMode.title => PlaylistStrings.sortByTitle,
  PlaylistSortMode.artist => PlaylistStrings.sortByArtist,
  PlaylistSortMode.album => PlaylistStrings.sortByAlbum,
  PlaylistSortMode.added => PlaylistStrings.sortByAdded,
  PlaylistSortMode.duration => PlaylistStrings.sortByDuration,
  PlaylistSortMode.reverse => PlaylistStrings.reverseOrder,
  PlaylistSortMode.shuffle => PlaylistStrings.shuffleOrder,
};

int _compareEntry(
  PlaylistEntryDto a,
  PlaylistEntryDto b,
  PlaylistSortMode mode,
) {
  final ta = a.track;
  final tb = b.track;
  int text(String? x, String? y) =>
      (x ?? '').toLowerCase().compareTo((y ?? '').toLowerCase());
  final result = switch (mode) {
    PlaylistSortMode.title => text(ta?.title, tb?.title),
    PlaylistSortMode.artist => text(ta?.artistLine, tb?.artistLine),
    PlaylistSortMode.album => text(ta?.albumTitle, tb?.albumTitle),
    PlaylistSortMode.added => a.addedAt.toInt().compareTo(b.addedAt.toInt()),
    PlaylistSortMode.duration => (ta?.durationMs.toInt() ?? 0).compareTo(
      tb?.durationMs.toInt() ?? 0,
    ),
    PlaylistSortMode.reverse || PlaylistSortMode.shuffle => 0,
  };
  return result != 0 ? result : a.trackUid.compareTo(b.trackUid);
}

/// Pick a sort order for a static playlist and apply it.
///
/// The core only exposes "move this item"; moving every item to the end in
/// the target order sorts the whole list without re-reading position keys
/// after each call.
Future<void> showPlaylistSortSheet(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
  List<PlaylistEntryDto> rows,
) async {
  final mode = await showLekisActionList<PlaylistSortMode>(
    context,
    title: PlaylistStrings.sortPlaylist,
    subtitle: playlist.name,
    actions: [
      LekisMenuAction(
        PlaylistSortMode.title,
        Icons.sort_by_alpha_rounded,
        PlaylistStrings.sortByTitle,
      ),
      LekisMenuAction(
        PlaylistSortMode.artist,
        Icons.person_outline_rounded,
        PlaylistStrings.sortByArtist,
      ),
      LekisMenuAction(
        PlaylistSortMode.album,
        Icons.album_outlined,
        PlaylistStrings.sortByAlbum,
      ),
      LekisMenuAction(
        PlaylistSortMode.added,
        Icons.schedule_rounded,
        PlaylistStrings.sortByAdded,
      ),
      LekisMenuAction(
        PlaylistSortMode.duration,
        Icons.timer_outlined,
        PlaylistStrings.sortByDuration,
      ),
      LekisMenuAction(
        PlaylistSortMode.reverse,
        Icons.swap_vert_rounded,
        PlaylistStrings.reverseOrder,
      ),
      LekisMenuAction(
        PlaylistSortMode.shuffle,
        Icons.shuffle_rounded,
        PlaylistStrings.shuffleOrder,
      ),
    ],
  );
  if (mode == null || !context.mounted) return;
  await sortPlaylistFlow(context, ref, playlist, rows, mode);
}

Future<void> sortPlaylistFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
  List<PlaylistEntryDto> rows,
  PlaylistSortMode mode,
) async {
  if (rows.length < 2) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.nothingToSort)));
    return;
  }
  final target = switch (mode) {
    PlaylistSortMode.title ||
    PlaylistSortMode.artist ||
    PlaylistSortMode.album ||
    PlaylistSortMode.added ||
    PlaylistSortMode.duration => [
      ...rows,
    ]..sort((a, b) => _compareEntry(a, b, mode)),
    PlaylistSortMode.reverse => rows.reversed.toList(),
    PlaylistSortMode.shuffle => [...rows]..shuffle(),
  };
  var same = true;
  for (var i = 0; i < rows.length; i++) {
    if (rows[i].positionKey != target[i].positionKey) {
      same = false;
      break;
    }
  }
  if (same) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.alreadySorted)));
    return;
  }

  final label = _sortLabel(mode);
  final confirmed = await showLekisPanel<bool>(
    context,
    builder: (dialog) => LekisPanel(
      title: PlaylistStrings.sortConfirmTitle,
      body: Text(PlaylistStrings.sortConfirmBody(label)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(PlaylistStrings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(PlaylistStrings.sortPlaylist),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: PlaylistStrings.sortingPlaylist,
    progress: progress,
    builder: (done) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinearProgressIndicator(
          value: target.isEmpty ? 0 : done / target.length,
        ),
        const SizedBox(height: LekisSpacing.md),
        Text('$done / ${target.length}'),
      ],
    ),
  );

  var failed = 0;
  try {
    for (final entry in target) {
      try {
        await core.movePlaylistItem(
          playlistId: playlist.id,
          positionKey: entry.positionKey,
        );
      } catch (_) {
        failed++;
      }
      progress.value++;
    }
    if (context.mounted) {
      ref.invalidate(playlistEntriesProvider(playlist.id));
      ref.invalidate(playlistsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              failed == 0
                  ? PlaylistStrings.sortedPlaylist
                  : PlaylistStrings.sortPartial(failed),
            ),
          ),
        );
    }
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  } finally {
    await closeProgress();
  }
}

Future<void> _copyLines(
  BuildContext context,
  List<String> lines, {
  required String emptyMessage,
  required String Function(int count) copiedMessage,
  required String Function(Object error) failedMessage,
}) async {
  if (lines.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(emptyMessage)));
    return;
  }
  try {
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(copiedMessage(lines.length))));
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(failedMessage(e))));
  }
}

Future<void> copyPlaylistAsText(
  BuildContext context,
  List<PlaylistEntryDto> rows,
) {
  return _copyLines(
    context,
    [
      for (var i = 0; i < rows.length; i++)
        '${i + 1}. ${rows[i].track?.title ?? PlaylistStrings.trackUnavailable}'
            '${(rows[i].track?.artistLine ?? '').isEmpty ? '' : ' — ${rows[i].track!.artistLine}'}',
    ],
    emptyMessage: PlaylistStrings.nothingToCopy,
    copiedMessage: PlaylistStrings.copiedPlaylist,
    failedMessage: (e) => PlaylistStrings.copyPlaylistFailed('$e'),
  );
}

Future<void> copyPlaylistTracksAsText(
  BuildContext context,
  List<TrackRowDto> tracks,
) {
  return _copyLines(
    context,
    [
      for (var i = 0; i < tracks.length; i++)
        '${i + 1}. ${tracks[i].title}'
            '${tracks[i].artistLine.isEmpty ? '' : ' — ${tracks[i].artistLine}'}',
    ],
    emptyMessage: PlaylistStrings.nothingToCopy,
    copiedMessage: PlaylistStrings.copiedPlaylist,
    failedMessage: (e) => PlaylistStrings.copyPlaylistFailed('$e'),
  );
}

Future<void> copyTrackListAsText(
  BuildContext context,
  List<TrackRowDto> tracks,
) {
  return _copyLines(
    context,
    [
      for (var i = 0; i < tracks.length; i++)
        '${i + 1}. ${tracks[i].title}'
            '${tracks[i].artistLine.isEmpty ? '' : ' — ${tracks[i].artistLine}'}',
    ],
    emptyMessage: PlaylistStrings.noTracksToCopy,
    copiedMessage: PlaylistStrings.copiedTrackList,
    failedMessage: (e) => PlaylistStrings.copyTracksFailed('$e'),
  );
}

Future<void> removePlaylistDuplicatesFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
  List<PlaylistEntryDto> rows,
) async {
  final seen = <String>{};
  final duplicates = <PlaylistEntryDto>[];
  for (final row in rows) {
    if (!seen.add(row.trackUid)) duplicates.add(row);
  }
  if (duplicates.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.noDuplicates)));
    return;
  }
  final confirmed = await showLekisPanel<bool>(
    context,
    builder: (dialog) => LekisPanel(
      title: PlaylistStrings.removeDuplicatesTitle,
      body: Text(PlaylistStrings.removeDuplicatesBody(duplicates.length)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(PlaylistStrings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(PlaylistStrings.removeDuplicates),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: PlaylistStrings.removingDuplicates,
    progress: progress,
    builder: (done) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinearProgressIndicator(
          value: duplicates.isEmpty ? 0 : done / duplicates.length,
        ),
        const SizedBox(height: LekisSpacing.md),
        Text('$done / ${duplicates.length}'),
      ],
    ),
  );

  var removed = 0;
  var failed = 0;
  try {
    for (final entry in duplicates) {
      try {
        await core.removeFromPlaylist(
          playlistId: playlist.id,
          positionKey: entry.positionKey,
          expectedTrackUid: entry.trackUid,
        );
        removed++;
      } catch (_) {
        failed++;
      }
      progress.value++;
    }
    if (context.mounted) {
      ref.invalidate(playlistEntriesProvider(playlist.id));
      ref.invalidate(playlistsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(PlaylistStrings.duplicatesRemoved(removed, failed)),
          ),
        );
    }
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  } finally {
    await closeProgress();
  }
}

Future<void> removeMissingPlaylistEntriesFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
  List<PlaylistEntryDto> rows,
) async {
  final missing = [
    for (final row in rows)
      if (row.track == null) row,
  ];
  if (missing.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.noMissing)));
    return;
  }
  final confirmed = await showLekisPanel<bool>(
    context,
    builder: (dialog) => LekisPanel(
      title: PlaylistStrings.removeMissingTitle,
      body: Text(PlaylistStrings.removeMissingBody(missing.length)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(PlaylistStrings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(PlaylistStrings.removeMissing),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: PlaylistStrings.removingMissing,
    progress: progress,
    builder: (done) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinearProgressIndicator(
          value: missing.isEmpty ? 0 : done / missing.length,
        ),
        const SizedBox(height: LekisSpacing.md),
        Text('$done / ${missing.length}'),
      ],
    ),
  );

  var removed = 0;
  var failed = 0;
  try {
    for (final entry in missing) {
      try {
        await core.removeFromPlaylist(
          playlistId: playlist.id,
          positionKey: entry.positionKey,
          expectedTrackUid: entry.trackUid,
        );
        removed++;
      } catch (_) {
        failed++;
      }
      progress.value++;
    }
    if (context.mounted) {
      ref.invalidate(playlistEntriesProvider(playlist.id));
      ref.invalidate(playlistsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(PlaylistStrings.missingRemoved(removed, failed)),
          ),
        );
    }
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  } finally {
    await closeProgress();
  }
}

/// 长按 / 菜单里用的小标签样式。
class PlaylistKindChip extends StatelessWidget {
  const PlaylistKindChip({super.key, required this.playlist});

  final PlaylistDto playlist;

  @override
  Widget build(BuildContext context) {
    final smart = playlist.kind == PlaylistKindDto.smart;
    final colors = context.lekisColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: smart
            ? colors.accentSoft
            : colors.surfaceVariant.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(LekisRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.sm,
          vertical: LekisSpacing.xxs,
        ),
        child: Text(
          smart ? PlaylistStrings.kindSmart : PlaylistStrings.kindPlaylist,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: smart ? colors.accent : colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
