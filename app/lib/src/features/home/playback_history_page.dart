// Playback history: the most recent tracks, newest first.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show LekisRefX;
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';

class PlaybackHistoryPage extends ConsumerStatefulWidget {
  const PlaybackHistoryPage({super.key});

  @override
  ConsumerState<PlaybackHistoryPage> createState() =>
      _PlaybackHistoryPageState();
}

class _PlaybackHistoryPageState extends ConsumerState<PlaybackHistoryPage> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<TrackRowDto> _visibleTracks(List<TrackRowDto> tracks) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return tracks;
    return [
      for (final track in tracks)
        if (track.title.toLowerCase().contains(query) ||
            track.artistLine.toLowerCase().contains(query))
          track,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final history = ref.watch(_historyProvider);
    final loadedTracks = history.value ?? const <TrackRowDto>[];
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
        ],
      ),
      body: history.whenSkeleton(
        skeleton: const SkeletonTrackListView(top: LekisSpacing.sm),
        error: (e, _) => Center(child: Text(l10n.arb.homeFailedToLoad(e))),
        data: (tracks) {
          if (tracks.isEmpty) {
            return Center(child: Text(l10n.arb.downloadsNoPlaybackHistoryYet));
          }
          final gutter = pageGutterOf(context);
          final actions = ref.read(playerActionsProvider);
          final visible = _visibleTracks(tracks);
          final activeQuery = _query.trim().isNotEmpty;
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
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    0,
                    gutter,
                    LekisSpacing.sm,
                  ),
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
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(LekisRadius.pill),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              if (visible.isEmpty)
                Expanded(
                  child: Center(child: Text(l10n.arb.homeNoMatchingHistory)),
                )
              else
                Expanded(
                  child: ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      gutter - LekisSpacing.sm,
                      0,
                      gutter - LekisSpacing.sm,
                      scrollEndPadding(context),
                    ),
                    itemExtent: TrackTile.extent,
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final track = visible[i];
                      return TrackTile(
                        track: track,
                        onTap: () => actions.playRows(visible, start: i),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

final _historyProvider = FutureProvider.autoDispose<List<TrackRowDto>>((ref) {
  ref.cacheFor(const Duration(seconds: 30));
  ref.listen<int>(playbackProvider.select((s) => s.trackId ?? -1), (_, _) {
    ref.invalidateSelf();
  });
  return core.recentlyPlayed(limit: 500);
});
