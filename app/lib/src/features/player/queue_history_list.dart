// Recently played tracks shown in the Queue panel / sheet History tab.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show LekisRefX;
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show listDensityProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisNavForeground;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

/// Tabs in the playback queue surface (desktop panel and mobile sheet).
enum QueueTab { upNext, history }

/// Maximum number of recently played tracks shown in the queue history tab.
const int queueHistoryLimit = 100;

/// Recently played tracks, newest first, refreshed whenever playback history
/// or the catalog changes.
final queueHistoryProvider = FutureProvider.autoDispose<List<TrackRowDto>>((
  ref,
) async {
  ref.invalidateOnCatalogChange();
  ref.watch(playHistoryRevisionProvider);
  ref.listen<int>(playbackProvider.select((s) => s.trackId ?? -1), (_, _) {
    ref.invalidateSelf();
  });
  ref.cacheFor(const Duration(seconds: 30));
  return core.recentlyPlayed(limit: queueHistoryLimit);
});

typedef QueueHistoryEnqueue = void Function(
  BuildContext context,
  int trackId,
  QueuePlacement where,
);

/// Command used by [QueueHistoryList] to insert a history track into the queue.
/// Overridable in widget tests without touching the Rust core.
final queueHistoryEnqueueProvider = Provider<QueueHistoryEnqueue>(
  (ref) =>
      (context, trackId, where) =>
          queueTracks(context, [trackId], where: where),
);

/// Compact `Up Next | History` segmented switcher shared by [QueuePanel] and
/// the mobile queue sheet.
class QueueTabSwitcher extends StatelessWidget {
  const QueueTabSwitcher({
    super.key,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.fromLTRB(
      LekisSpacing.md,
      0,
      LekisSpacing.md,
      LekisSpacing.sm,
    ),
  });

  final QueueTab selected;
  final ValueChanged<QueueTab> onSelected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n.arb;
    return Padding(
      padding: padding,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: SizedBox(
          width: double.infinity,
          child: LekisSegmentedControl<QueueTab>(
            key: const ValueKey('queue-tab.switcher'),
            height: 32,
            segments: [
              LekisSegmentItem(
                value: QueueTab.upNext,
                label: l10n.playerQueueUpNext,
              ),
              LekisSegmentItem(
                value: QueueTab.history,
                label: l10n.playerQueueHistory,
              ),
            ],
            selected: selected,
            onSelected: onSelected,
          ),
        ),
      ),
    );
  }
}

enum _HistoryRowAction {
  playNext,
  addToQueue,
  addToPlaylist,
  locateInLibraryFolder,
  revealInFolder,
  deleteFromDisk,
}

/// Scrollable list of recently played tracks with tap-to-play and queue
/// actions (`Play Next`, `Add to Queue`, `Add to Playlist`).
class QueueHistoryList extends ConsumerWidget {
  const QueueHistoryList({super.key, this.compact = false});

  /// Dense rows matching the 320 dp desktop [QueuePanel].
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(queueHistoryProvider);
    final currentTrackId = ref.watch(playbackProvider.select((s) => s.trackId));
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final l10n = context.l10n.arb;

    return history.when(
      skipLoadingOnReload: true,
      loading: () => const Center(
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(LekisSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.playerQueueHistoryFailed,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: LekisSpacing.sm),
              TextButton(
                onPressed: () => ref.invalidate(queueHistoryProvider),
                child: Text(l10n.actionRetry),
              ),
            ],
          ),
        ),
      ),
      data: (tracks) {
        if (tracks.isEmpty) {
          return _HistoryEmpty(
            title: l10n.playerQueueHistoryEmpty,
            detail: l10n.playerQueueHistoryEmptyDetail,
          );
        }
        final actions = ref.read(playerActionsProvider);
        final enqueue = ref.read(queueHistoryEnqueueProvider);
        final density = ref.watch(listDensityProvider);
        final compactExtent = compact
            ? QueuePanel.rowExtentFor(context, density: density)
            : null;
        return ListView.builder(
          key: const ValueKey('queue-history.list'),
          padding: EdgeInsets.symmetric(
            vertical: compact ? LekisSpacing.xs : LekisSpacing.sm,
          ),
          itemExtent: compactExtent,
          itemCount: tracks.length,
          itemBuilder: (context, index) {
            final row = tracks[index];
            final current = currentTrackId != null && row.id == currentTrackId;
            return _HistoryRow(
              key: ValueKey('queue-history.row-$index'),
              row: row,
              compact: compact,
              current: current,
              onPlay: () => actions.playRows(tracks, start: index),
              onPlayNext: () => enqueue(context, row.id, QueuePlacement.next),
              onAddToQueue: () => enqueue(context, row.id, QueuePlacement.end),
              onAddToPlaylist: () => showAddToPlaylistSheet(
                context,
                trackId: row.id,
                trackTitle: row.title,
              ),
              onLocateInFolder: () =>
                  unawaited(locateTrackInLibraryFolder(context, ref, row)),
              onRevealInFolder: () =>
                  unawaited(revealLocalTrack(context, ref, row.id)),
              onDeleteFromDisk: () =>
                  unawaited(deleteLocalTrackFileFlow(context, ref, row)),
            );
          },
        );
      },
    );
  }
}

class _HistoryRow extends ConsumerWidget {
  const _HistoryRow({
    super.key,
    required this.row,
    required this.compact,
    required this.current,
    required this.onPlay,
    required this.onPlayNext,
    required this.onAddToQueue,
    required this.onAddToPlaylist,
    required this.onLocateInFolder,
    required this.onRevealInFolder,
    required this.onDeleteFromDisk,
  });

  final TrackRowDto row;
  final bool compact;
  final bool current;
  final VoidCallback onPlay;
  final VoidCallback onPlayNext;
  final VoidCallback onAddToQueue;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onLocateInFolder;
  final VoidCallback onRevealInFolder;
  final VoidCallback onDeleteFromDisk;

  List<LekisMenuAction<_HistoryRowAction>> _menuActions(
    BuildContext context,
    LocalFileGateway fileGateway, {
    String? rowUid,
  }) {
    final arb = context.l10n.arb;
    final canLocate = canLocateTrackInFolder(row, trackUid: rowUid);
    final canReveal = canLocate && row.isLocal && fileGateway.canReveal;
    final canDeleteFile = canDeleteLocalFile(row, gateway: fileGateway);
    return [
      LekisMenuAction(
        _HistoryRowAction.playNext,
        Icons.queue_play_next_rounded,
        QueueStrings.playNext,
      ),
      LekisMenuAction(
        _HistoryRowAction.addToQueue,
        Icons.add_to_queue_rounded,
        QueueStrings.addToQueue,
      ),
      LekisMenuAction(
        _HistoryRowAction.addToPlaylist,
        Icons.playlist_add_rounded,
        arb.playlistAddToPlaylist,
        startsGroup: true,
      ),
      if (canLocate)
        LekisMenuAction(
          _HistoryRowAction.locateInLibraryFolder,
          Icons.drive_file_move_outlined,
          arb.localFileLocateInLibraryFolder,
          startsGroup: true,
        ),
      if (canReveal)
        LekisMenuAction(
          _HistoryRowAction.revealInFolder,
          Icons.folder_open_rounded,
          revealFileMenuLabel(context, gateway: fileGateway),
        ),
      if (canDeleteFile)
        LekisMenuAction(
          _HistoryRowAction.deleteFromDisk,
          Icons.delete_forever_outlined,
          arb.localFileDeleteFromDisk,
          destructive: true,
          startsGroup: true,
        ),
    ];
  }

  void _dispatch(_HistoryRowAction action) {
    switch (action) {
      case _HistoryRowAction.playNext:
        onPlayNext();
      case _HistoryRowAction.addToQueue:
        onAddToQueue();
      case _HistoryRowAction.addToPlaylist:
        onAddToPlaylist();
      case _HistoryRowAction.locateInLibraryFolder:
        onLocateInFolder();
      case _HistoryRowAction.revealInFolder:
        onRevealInFolder();
      case _HistoryRowAction.deleteFromDisk:
        onDeleteFromDisk();
    }
  }

  Future<void> _openContextMenu(
    BuildContext context,
    WidgetRef ref,
    Offset? pointer,
  ) async {
    final currentTrack = ref.read(currentTrackProvider).value;
    final rowUid = currentTrack?.id == row.id ? currentTrack?.uid : null;
    final actions = _menuActions(
      context,
      ref.read(localFileGatewayProvider),
      rowUid: rowUid,
    );
    final chosen = pointer != null
        ? await showLekisPointerMenu<_HistoryRowAction>(
            context,
            pointer,
            actions,
          )
        : await showLekisActionList<_HistoryRowAction>(
            context,
            title: row.title.isEmpty
                ? context.l10n.arb.playerDeleted
                : row.title,
            subtitle: row.artistLine,
            artwork: TrackArtwork(
              trackId: row.id,
              hasArtwork: row.artworkId != null || !row.isLocal,
              placeholderLabel: row.title,
            ),
            actions: actions,
          );
    if (!context.mounted) return;
    if (chosen != null) _dispatch(chosen);
  }

  String _subtitle(BuildContext context) {
    final artist = row.artistLine.trim();
    final duration = _formatTrackDuration(row.durationMs.toInt());
    if (artist.isEmpty) return duration ?? '—';
    return duration == null ? artist : '$artist · $duration';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final title = row.title.isEmpty
        ? context.l10n.arb.playerDeleted
        : row.title;
    final artSize = compact ? LekisSizes.listArtwork - LekisSpacing.md : 44.0;

    return Semantics(
      button: true,
      selected: current,
      label: row.artistLine.isEmpty ? title : '$title, ${row.artistLine}',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPlay,
          onLongPress: () => unawaited(_openContextMenu(context, ref, null)),
          onSecondaryTapUp: (event) =>
              unawaited(_openContextMenu(context, ref, event.globalPosition)),
          child: Container(
            margin: EdgeInsets.symmetric(
              horizontal: compact ? LekisSpacing.sm : LekisSpacing.sm,
              vertical: compact ? LekisSpacing.xxs : LekisSpacing.xxs / 2,
            ),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? LekisSpacing.sm : LekisSpacing.md,
              vertical: compact ? 0 : LekisSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: current ? colors.accentSoft : null,
              borderRadius: BorderRadius.circular(LekisRadius.sm),
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: artSize,
                  child: TrackArtwork(
                    trackId: row.id,
                    hasArtwork: row.artworkId != null || !row.isLocal,
                    radius: LekisRadius.artworkList,
                    placeholderLabel: row.title,
                  ),
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: current ? lekisNavForeground(context) : null,
                          fontWeight: current ? FontWeight.w600 : null,
                        ),
                      ),
                      Text(
                        _subtitle(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: LekisText.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: QueueStrings.playNext,
                  style: LekisButtonStyles.compactIcon(context),
                  color: colors.onSurfaceVariant,
                  onPressed: onPlayNext,
                  icon: const Icon(Icons.queue_play_next_rounded, size: 18),
                ),
                LekisActionMenuButton<_HistoryRowAction>(
                  title: title,
                  subtitle: row.artistLine,
                  artwork: TrackArtwork(
                    trackId: row.id,
                    hasArtwork: row.artworkId != null || !row.isLocal,
                    placeholderLabel: row.title,
                  ),
                  compact: true,
                  tooltip: context.l10n.arb.playerQueueHistoryActions,
                  onSelected: _dispatch,
                  actions: () {
                    final currentTrack = ref.read(currentTrackProvider).value;
                    final rowUid = currentTrack?.id == row.id
                        ? currentTrack?.uid
                        : null;
                    return _menuActions(
                      context,
                      ref.read(localFileGatewayProvider),
                      rowUid: rowUid,
                    );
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

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Center(
      key: const ValueKey('queue-history.empty'),
      child: Padding(
        padding: const EdgeInsets.all(LekisSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.history_rounded,
              size: LekisSpacing.xxl,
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
                color: colors.onSurfaceVariant.withValues(alpha: 0.78),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String? _formatTrackDuration(int ms) {
  if (ms <= 0) return null;
  final totalSeconds = ms ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final mm = minutes.toString().padLeft(2, '0');
    return '$hours:$mm:$ss';
  }
  return '$minutes:$ss';
}
