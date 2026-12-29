// Playback history: the most recent tracks, newest first.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/library/library_actions.dart'
    show describeCoreError;
import 'package:lekis/src/features/library/library_providers.dart'
    show LekisRefX;
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// Repository seam for playback history operations (overridable in tests).
class PlaybackHistoryRepository {
  const PlaybackHistoryRepository();

  Future<List<TrackRowDto>> load({int limit = 500}) =>
      core.recentlyPlayed(limit: limit);

  Future<void> removeTrack(int trackId) =>
      core.removePlayHistoryTrack(trackId: trackId);

  Future<void> clearAll() => core.clearPlayHistory();
}

final playbackHistoryRepositoryProvider = Provider<PlaybackHistoryRepository>(
  (ref) => const PlaybackHistoryRepository(),
);

class PlaybackHistoryPage extends ConsumerStatefulWidget {
  const PlaybackHistoryPage({super.key});

  @override
  ConsumerState<PlaybackHistoryPage> createState() =>
      _PlaybackHistoryPageState();
}

class _PlaybackHistoryPageState extends ConsumerState<PlaybackHistoryPage> {
  final TextEditingController _search = TextEditingController();
  final Set<int> _removedIds = <int>{};
  String _query = '';
  bool _clearing = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<TrackRowDto> _activeTracks(List<TrackRowDto> tracks) {
    if (_removedIds.isEmpty) return tracks;
    return [
      for (final track in tracks)
        if (!_removedIds.contains(track.id)) track,
    ];
  }

  List<TrackRowDto> _visibleTracks(List<TrackRowDto> tracks) {
    final active = _activeTracks(tracks);
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return active;
    return [
      for (final track in active)
        if (track.title.toLowerCase().contains(query) ||
            track.artistLine.toLowerCase().contains(query))
          track,
    ];
  }

  Future<void> _removeTrack(TrackRowDto track) async {
    if (_removedIds.contains(track.id)) return;
    setState(() => _removedIds.add(track.id));
    final repo = ref.read(playbackHistoryRepositoryProvider);
    try {
      await repo.removeTrack(track.id);
      if (!mounted) return;
      ref.read(playHistoryRevisionProvider.notifier).bump();
      var refreshed = false;
      try {
        final _ = await ref.refresh(_historyProvider.future);
        refreshed = true;
      } catch (_) {}
      if (!mounted) return;
      if (refreshed) {
        setState(() => _removedIds.remove(track.id));
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.historyRemovedTrack)),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _removedIds.remove(track.id));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(describeCoreError(e))));
    }
  }

  Future<void> _confirmAndClearAll() async {
    if (_clearing) return;
    final l10n = context.l10n.arb;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialogContext) => LekisPanel(
        title: l10n.historyClearAll,
        body: Text(l10n.historyClearAllConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('history.clear-all.confirm'),
            style: LekisButtonStyles.destructiveFilled(dialogContext),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.historyClearAll),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    final repo = ref.read(playbackHistoryRepositoryProvider);
    try {
      await repo.clearAll();
      if (!mounted) return;
      setState(() {
        _removedIds.clear();
        _clearing = false;
      });
      ref.read(playHistoryRevisionProvider.notifier).bump();
      ref.invalidate(_historyProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.historyCleared)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _clearing = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(describeCoreError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final history = ref.watch(_historyProvider);
    final loadedTracks = _activeTracks(history.value ?? const <TrackRowDto>[]);
    final appBarTracks = _visibleTracks(loadedTracks);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.arb.homePlaybackHistory),
        actions: [
          IconButton(
            tooltip: l10n.arb.homeAddToPlaylist,
            onPressed: appBarTracks.isEmpty
                ? null
                : () => showAddTracksToPlaylistSheet(
                    context,
                    ref,
                    trackIds: [for (final track in appBarTracks) track.id],
                  ),
            icon: const Icon(Icons.playlist_add_rounded),
          ),
          IconButton(
            tooltip: l10n.arb.downloadsDownloadAll,
            onPressed: appBarTracks.any((track) => !track.isLocal)
                ? () => unawaited(
                    startDownloads(context, ref, [
                      for (final track in appBarTracks)
                        if (!track.isLocal) track.id,
                    ]),
                  )
                : null,
            icon: const Icon(Icons.download_for_offline_outlined),
          ),
          IconButton(
            tooltip: l10n.arb.playlistSaveAsPlaylist,
            onPressed: appBarTracks.isEmpty
                ? null
                : () => saveTracksAsPlaylistFlow(
                    context,
                    ref,
                    appBarTracks,
                    suggestedName:
                        '${l10n.arb.homePlaybackHistory} '
                        '${DateTime.now().toString().substring(0, 16).replaceAll('T', ' ')}',
                  ),
            icon: const Icon(Icons.playlist_add_check_rounded),
          ),
          IconButton(
            tooltip: l10n.arb.homeCopyList,
            onPressed: appBarTracks.isEmpty
                ? null
                : () => copyTrackListAsText(context, appBarTracks),
            icon: const Icon(Icons.content_copy_rounded),
          ),
          IconButton(
            key: const ValueKey('history.clear-all'),
            tooltip: l10n.arb.historyClearAll,
            onPressed: loadedTracks.isEmpty || _clearing
                ? null
                : _confirmAndClearAll,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: history.hasValue
          ? _buildHistoryBody(context, history.value!)
          : history.whenSkeleton(
              skeleton: const SkeletonTrackListView(top: LekisSpacing.sm),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(LekisSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.arb.homeFailedToLoad(describeCoreError(e)),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: LekisSpacing.md),
                      OutlinedButton.icon(
                        key: const ValueKey('history.retry'),
                        onPressed: () => ref.invalidate(_historyProvider),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(l10n.arb.actionRetry),
                      ),
                    ],
                  ),
                ),
              ),
              data: (rawTracks) => _buildHistoryBody(context, rawTracks),
            ),
    );
  }

  Widget _buildHistoryBody(BuildContext context, List<TrackRowDto> rawTracks) {
    final l10n = context.l10n;
    final tracks = _activeTracks(rawTracks);
    if (tracks.isEmpty) {
      return Center(child: Text(l10n.arb.downloadsNoPlaybackHistoryYet));
    }
    final gutter = pageGutterOf(context);
    final actions = ref.read(playerActionsProvider);
    final visible = _visibleTracks(tracks);
    final activeQuery = _query.trim().isNotEmpty;
    final density = ref.watch(listDensityProvider);
    final tileExtent = TrackTile.extentFor(context, density: density);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            LekisSpacing.sm,
            gutter,
            LekisSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.arb.homeRecentTracks(tracks.length),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: l10n.arb.homePlayAll,
                onPressed: () => actions.playRows(tracks),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
              IconButton(
                tooltip: l10n.arb.playlistShufflePlay,
                onPressed: () => actions.playRows(tracks, shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
              ),
            ],
          ),
        ),
        if (tracks.length >= 8)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, LekisSpacing.sm),
            child: TextField(
              controller: _search,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: l10n.arb.homeSearchHistory,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: activeQuery
                    ? IconButton(
                        tooltip: l10n.arb.playlistClearSearch,
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
                isDense: true,
              ),
            ),
          ),
        if (visible.isEmpty)
          Expanded(child: Center(child: Text(l10n.arb.homeNoMatchingHistory)))
        else
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                gutter - LekisSpacing.sm,
                0,
                gutter - LekisSpacing.sm,
                scrollEndPadding(context),
              ),
              itemExtent: tileExtent,
              itemCount: visible.length,
              itemBuilder: (context, i) {
                final track = visible[i];
                return _HistoryTrackRow(
                  track: track,
                  density: density,
                  extentOverride: tileExtent,
                  onTap: () => actions.playRows(visible, start: i),
                  onRemove: () => unawaited(_removeTrack(track)),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _HistoryTrackRow extends StatelessWidget {
  const _HistoryTrackRow({
    required this.track,
    required this.density,
    required this.extentOverride,
    required this.onTap,
    required this.onRemove,
  });

  final TrackRowDto track;
  final ListDensity density;
  final double extentOverride;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final removeLabel = context.l10n.arb.historyRemoveFromHistory;
    return Dismissible(
      key: ValueKey('history-dismiss-${track.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.lg),
        decoration: BoxDecoration(
          color: colors.danger.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(LekisRadius.sm),
        ),
        child: Icon(Icons.delete_outline_rounded, color: colors.danger),
      ),
      onDismissed: (_) => onRemove(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On narrow phones (< 420 dp), keep full row width for TrackTile and
          // expose remove via swipe-left and the track's overflow menu so
          // titles/badges never overflow at 320 dp / 1.5x–2.0x text scale.
          final showInlineRemove = constraints.maxWidth >= 420;
          return Row(
            children: [
              Expanded(
                child: TrackTile(
                  track: track,
                  density: density,
                  extentOverride: extentOverride,
                  onTap: onTap,
                  onRemove: onRemove,
                  removeLabel: removeLabel,
                ),
              ),
              if (showInlineRemove)
                IconButton(
                  key: ValueKey('history-remove-${track.id}'),
                  tooltip: removeLabel,
                  style: LekisButtonStyles.compactIcon(context),
                  color: colors.onSurfaceVariant,
                  onPressed: onRemove,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          );
        },
      ),
    );
  }
}

final _historyProvider = FutureProvider.autoDispose<List<TrackRowDto>>((ref) {
  ref.invalidateOnCatalogChange();
  ref.invalidateOnUserStateChange();
  ref.watch(playHistoryRevisionProvider);
  ref.cacheFor(const Duration(seconds: 30));
  ref.listen<int>(playbackProvider.select((s) => s.trackId ?? -1), (_, _) {
    ref.invalidateSelf();
  });
  return ref.watch(playbackHistoryRepositoryProvider).load(limit: 500);
});
