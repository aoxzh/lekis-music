// 歌单详情：普通歌单可增删 / 上下移动；智能歌单展示实时规则结果。

import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/progress_dialog.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/library/artwork_actions.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/features/playlists/playlist_cover.dart';
import 'package:lekis/src/features/playlists/playlist_m3u.dart';
import 'package:lekis/src/features/playlists/playlist_missing_tile.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/playlists/playlist_server_sync.dart';
import 'package:lekis/src/features/playlists/smart_playlist_editor_page.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/list_motion.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lekis/src/features/playlists/playlist_strings.dart';

part 'playlist_detail_widgets.dart';

class PlaylistDetailPage extends StatelessWidget {
  const PlaylistDetailPage({super.key, required this.playlistId, this.scope});

  final int playlistId;
  final LibraryScope? scope;

  static Route<void> route(int playlistId, {LibraryScope? scope}) =>
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/playlist/$playlistId'),
        builder: (_) =>
            PlaylistDetailPage(playlistId: playlistId, scope: scope),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: PlaylistDetailView(playlistId: playlistId, scope: scope),
  );
}

class PlaylistDetailView extends ConsumerStatefulWidget {
  const PlaylistDetailView({super.key, required this.playlistId, this.scope});

  final int playlistId;
  final LibraryScope? scope;

  @override
  ConsumerState<PlaylistDetailView> createState() => _PlaylistDetailViewState();
}

class _PlaylistDetailViewState extends ConsumerState<PlaylistDetailView> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showPlaylistError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _invalidatePlaylist(ProviderContainer container, int playlistId) {
    container.invalidate(playlistProvider(playlistId));
    container.invalidate(playlistEntriesProvider(playlistId));
    container.invalidate(smartPlaylistTracksProvider(playlistId));
    container.invalidate(playlistRulesProvider(playlistId));
    container.invalidate(playlistsProvider);
  }

  Future<void> _move(
    PlaylistDto playlist,
    List<PlaylistEntryDto> entries,
    int index, {
    required bool up,
  }) async {
    if (up && index == 0) return;
    if (!up && index >= entries.length - 1) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final playlistId = widget.playlistId;
    final entry = entries[index];
    final before = up
        ? (index >= 2 ? entries[index - 2].positionKey : null)
        : entries[index + 1].positionKey;
    final after = up
        ? entries[index - 1].positionKey
        : (index + 2 < entries.length ? entries[index + 2].positionKey : null);
    await _run(() async {
      await core.movePlaylistItem(
        playlistId: playlist.id,
        positionKey: entry.itemUid,
        beforeKey: before,
        afterKey: after,
      );
      _invalidatePlaylist(container, playlistId);
    });
  }

  Future<void> _reorder(
    PlaylistDto playlist,
    List<PlaylistEntryDto> entries,
    int oldIndex,
    int newIndex,
  ) async {
    if (oldIndex < 0 || oldIndex >= entries.length) return;
    if (newIndex == oldIndex || newIndex < 0 || newIndex >= entries.length) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final playlistId = widget.playlistId;
    final moved = entries[oldIndex];
    final remaining = [
      for (var i = 0; i < entries.length; i++)
        if (i != oldIndex) entries[i],
    ];
    final before = newIndex > 0 ? remaining[newIndex - 1].positionKey : null;
    final after = newIndex < remaining.length
        ? remaining[newIndex].positionKey
        : null;
    await _run(() async {
      await core.movePlaylistItem(
        playlistId: playlist.id,
        positionKey: moved.itemUid,
        beforeKey: before,
        afterKey: after,
      );
      _invalidatePlaylist(container, playlistId);
    });
  }

  Future<void> _remove(PlaylistDto playlist, PlaylistEntryDto entry) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final playlistId = widget.playlistId;
    await _run(() async {
      await core.removeFromPlaylist(
        playlistId: playlist.id,
        positionKey: entry.itemUid,
        expectedTrackUid: entry.trackUid,
      );
      _invalidatePlaylist(container, playlistId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(playlistProvider(widget.playlistId));
    if (loaded.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(LekisSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                PlaylistStrings.playlistLoadFailed(
                  describeCoreError(loaded.error!),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: LekisSpacing.md),
              OutlinedButton.icon(
                key: const ValueKey('playlist.detail.retry'),
                onPressed: () =>
                    ref.invalidate(playlistProvider(widget.playlistId)),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(context.l10n.arb.actionRetry),
              ),
            ],
          ),
        ),
      );
    }
    final playlist = loaded.value;
    if (playlist == null) {
      return const LekisDelayedSkeleton(
        child: SkeletonTrackListView(top: LekisSpacing.lg),
      );
    }
    final scope = widget.scope;
    if (scope != null) {
      final provider = scopedPlaylistTracksProvider((
        scope: scope,
        playlistId: playlist.id,
      ));
      final active = ref.watch(librarySourceProvider);
      final tracks = active == scope
          ? ref.watch(provider)
          : const AsyncData(<TrackRowDto>[]);
      return tracks.when(
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(LekisSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  PlaylistStrings.entriesLoadFailed(describeCoreError(error)),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: LekisSpacing.md),
                OutlinedButton.icon(
                  key: const ValueKey('playlist.scoped-entries.retry'),
                  onPressed: () => ref.invalidate(provider),
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(context.l10n.arb.actionRetry),
                ),
              ],
            ),
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        data: (rows) {
          final actions = ref.read(playerActionsProvider);
          final gutter = pageGutterOf(context);
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              gutter,
              LekisSpacing.md,
              gutter,
              scrollEndPadding(context),
            ),
            itemCount: rows.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _PlaylistHeader(
                      playlist: playlist,
                      subtitle: PlaylistStrings.detailSubtitle(rows.length),
                      queueTrackIds: [for (final row in rows) row.id],
                      onPlay: rows.isEmpty
                          ? null
                          : () => actions.playRows(rows),
                      onShuffle: rows.isEmpty
                          ? null
                          : () => actions.playRows(rows, shuffle: true),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(context.l10n.arb.playlistEditFullPlaylist),
                      onPressed: () =>
                          Navigator.of(context)
                              .push(PlaylistDetailPage.route(playlist.id)),
                    ),
                  ],
                );
              }
              return TrackTile(
                track: rows[index - 1],
                onlinePlugin: scope.kind == LibraryScopeKind.plugin,
                pluginId: scope.pluginId,
                onTap: () => actions.playRows(rows, start: index - 1),
              );
            },
          );
        },
      );
    }
    return playlist.kind == PlaylistKindDto.smart
        ? _SmartPlaylistBody(playlist: playlist)
        : _StaticPlaylistBody(
            playlist: playlist,
            busy: _busy,
            onMove: (entries, index, up) =>
                _move(playlist, entries, index, up: up),
            onReorder: (entries, oldIndex, newIndex) =>
                _reorder(playlist, entries, oldIndex, newIndex),
            onRemove: (entry) => _remove(playlist, entry),
          );
  }
}

class _StaticPlaylistBody extends ConsumerStatefulWidget {
  const _StaticPlaylistBody({
    required this.playlist,
    required this.busy,
    required this.onMove,
    required this.onReorder,
    required this.onRemove,
  });

  final PlaylistDto playlist;
  final bool busy;
  final Future<void> Function(
    List<PlaylistEntryDto> entries,
    int index,
    bool up,
  )
  onMove;
  final Future<void> Function(
    List<PlaylistEntryDto> entries,
    int oldIndex,
    int newIndex,
  )
  onReorder;
  final Future<void> Function(PlaylistEntryDto entry) onRemove;

  @override
  ConsumerState<_StaticPlaylistBody> createState() =>
      _StaticPlaylistBodyState();
}

class _StaticPlaylistBodyState extends ConsumerState<_StaticPlaylistBody> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _selecting = false;
  final Map<String, String> _selectedKeys = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(playlistEntriesProvider(widget.playlist.id));
    ref.invalidate(playlistsProvider);
  }

  void _toggleSelected(PlaylistEntryDto entry) {
    setState(() {
      if (_selectedKeys[entry.itemUid] == entry.trackUid) {
        _selectedKeys.remove(entry.itemUid);
      } else {
        _selectedKeys[entry.itemUid] = entry.trackUid;
      }
      _selecting = _selectedKeys.isNotEmpty;
    });
  }

  void _clearSelection() {
    if (!_selecting && _selectedKeys.isEmpty) return;
    setState(() {
      _selecting = false;
      _selectedKeys.clear();
    });
  }

  Future<void> _removeSelected(
    PlaylistDto playlist,
    List<PlaylistEntryDto> rows,
    Set<String> selectedKeys,
  ) async {
    final entries = [
      for (final entry in rows)
        if (selectedKeys.contains(entry.itemUid)) entry,
    ];
    if (entries.isEmpty) {
      // Position keys can change under the selection (sort, merge, a move from
      // another surface); never leave the bar pointing at rows that are gone.
      if (mounted) {
        setState(() {
          _selecting = false;
          _selectedKeys.clear();
        });
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(PlaylistStrings.selectionExpired)),
          );
      }
      return;
    }
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: PlaylistStrings.removeSelectedTitle(entries.length),
        body: Text(PlaylistStrings.removeSelectedBody(entries.length)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(PlaylistStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(PlaylistStrings.removeSelected),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final progress = ValueNotifier<int>(0);
    final closeProgress = showProgressPanel(
      context,
      title: PlaylistStrings.removingSelected,
      progress: progress,
      builder: (done) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(
            value: entries.isEmpty
                ? 0
                : (done / entries.length).clamp(0.0, 1.0),
          ),
          const SizedBox(height: LekisSpacing.md),
          Text('$done / ${entries.length}'),
        ],
      ),
    );

    var removed = 0;
    var failed = 0;
    try {
      for (final entry in entries) {
        try {
          await core.removeFromPlaylist(
            playlistId: playlist.id,
            positionKey: entry.itemUid,
            expectedTrackUid: entry.trackUid,
          );
          removed++;
        } catch (_) {
          failed++;
        }
        progress.value++;
      }
      if (mounted) _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(PlaylistStrings.removedSelected(removed, failed)),
            ),
          );
      }
    } catch (e) {
      if (mounted) showPlaylistError(context, e);
    } finally {
      await closeProgress();
      progress.dispose();
      if (mounted) {
        setState(() {
          _selecting = false;
          _selectedKeys.clear();
        });
      }
    }
  }

  Future<void> _moveToTop(PlaylistEntryDto entry) async {
    if (widget.busy) return;
    try {
      final first = await core.playlistItems(
        playlistId: widget.playlist.id,
        offset: 0,
        limit: 1,
      );
      if (first.isEmpty || first.first.itemUid == entry.itemUid) return;
      await core.movePlaylistItem(
        playlistId: widget.playlist.id,
        positionKey: entry.itemUid,
        afterKey: first.first.positionKey,
      );
      if (!mounted) return;
      ref.invalidate(playlistEntriesProvider(widget.playlist.id));
      ref.invalidate(playlistsProvider);
    } catch (e) {
      if (mounted) showPlaylistError(context, e);
    }
  }

  Future<void> _moveToBottom(PlaylistEntryDto entry) async {
    if (widget.busy) return;
    try {
      await core.movePlaylistItem(
        playlistId: widget.playlist.id,
        positionKey: entry.itemUid,
      );
      if (!mounted) return;
      ref.invalidate(playlistEntriesProvider(widget.playlist.id));
      ref.invalidate(playlistsProvider);
    } catch (e) {
      if (mounted) showPlaylistError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playlist = widget.playlist;
    final entries = ref.watch(playlistEntriesProvider(playlist.id));
    final playlists =
        ref.watch(playlistsProvider).value ?? const <PlaylistDto>[];
    final mediaServers = ref.watch(mediaServerSourcesProvider);
    final gutter = pageGutterOf(context);
    final rows = entries.value ?? const <PlaylistEntryDto>[];
    final totalDuration = ref.watch(playlistTotalDurationProvider(playlist.id));
    final playableIds = rows
        .where((entry) => entry.track != null)
        .map((entry) => entry.track!.id)
        .toList(growable: false);
    final downloadIds = rows
        .where((entry) => entry.track != null && !entry.track!.isLocal)
        .map((entry) => entry.track!.id)
        .toList(growable: false);
    final query = _query.trim().toLowerCase();
    final visible = query.isEmpty
        ? rows
        : [
            for (final entry in rows)
              if (entry.track != null &&
                  (entry.track!.title.toLowerCase().contains(query) ||
                      entry.track!.artistLine.toLowerCase().contains(query) ||
                      (entry.track!.albumTitle?.toLowerCase().contains(query) ??
                          false)))
                entry,
          ];
    // Item UIDs uniquely identify each row even when two entries collide on
    // positionKey (e.g. after multi-device sync). Only show and act on entries
    // that are still in the current list.
    final selectedKeys = {
      for (final entry in rows)
        if (_selectedKeys[entry.itemUid] == entry.trackUid) entry.itemUid,
    };

    final content = CustomScrollView(
      key: PageStorageKey('playlist-${playlist.id}'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            LekisSpacing.md,
            gutter,
            LekisSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: _PlaylistHeader(
              playlist: playlist,
              subtitle: PlaylistStrings.detailSubtitle(
                rows.isEmpty ? playlist.trackCount : rows.length,
                total: totalDuration,
              ),
              onPlay: rows.any((e) => e.track != null)
                  ? () => playPlaylistContext(context, playlist)
                  : null,
              onShuffle: rows.any((e) => e.track != null)
                  ? () => playPlaylistContext(context, playlist, shuffle: true)
                  : null,
              onDownload: downloadIds.isEmpty
                  ? null
                  : () => startDownloads(context, ref, downloadIds),
              onExport: () => exportPlaylistM3uFlow(context, playlist),
              onSort: rows.length < 2
                  ? null
                  : () => showPlaylistSortSheet(context, ref, playlist, rows),
              onCopy: rows.isEmpty
                  ? null
                  : () => copyPlaylistAsText(context, rows),
              onDedupe: rows.length < 2
                  ? null
                  : () => removePlaylistDuplicatesFlow(
                      context,
                      ref,
                      playlist,
                      rows,
                    ),
              onCleanMissing: rows.any((e) => e.track == null)
                  ? () => removeMissingPlaylistEntriesFlow(
                      context,
                      ref,
                      playlist,
                      rows,
                    )
                  : null,
              onMerge: playlist.kind == PlaylistKindDto.static_
                  ? () => mergePlaylistFlow(context, ref, playlist, playlists)
                  : null,
              onPushToServer:
                  playlist.kind == PlaylistKindDto.static_ &&
                      mediaServers.isNotEmpty
                  ? () => pushPlaylistToServerFlow(context, ref, playlist)
                  : null,
              onSelect: rows.isEmpty
                  ? null
                  : () {
                      setState(() {
                        _selecting = true;
                        _selectedKeys.clear();
                      });
                    },
              queueTrackIds: playableIds,
            ),
          ),
        ),
        if (rows.length >= 8)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, LekisSpacing.sm),
              child: TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: context.lekisColors.surfaceElevated,
                  hintText: PlaylistStrings.searchPlaylist,
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: context.lekisColors.onSurfaceVariant,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: PlaylistStrings.clearSearch,
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(LekisRadius.md),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(LekisRadius.md),
                    borderSide: BorderSide(
                      color: context.lekisColors.outline.withValues(alpha: 0.7),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(LekisRadius.md),
                    borderSide: BorderSide(
                      color: context.lekisColors.accent,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (entries.hasError)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(gutter),
              child: Text(
                PlaylistStrings.entriesLoadFailed(
                  describeCoreError(entries.error!),
                ),
              ),
            ),
          )
        else if (entries.isLoading && rows.isEmpty)
          SliverToBoxAdapter(
            child: LekisDelayedSkeleton(
              child: SkeletonTrackList(
                padding: EdgeInsets.symmetric(
                  horizontal: gutter - LekisSpacing.sm,
                ),
              ),
            ),
          )
        else if (rows.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: PlaylistEmptyBody(isSmart: false),
          )
        else if (visible.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                PlaylistStrings.noMatchingTracks,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: gutter - LekisSpacing.sm),
            sliver: _PlaylistEntryList(
              playlist: playlist,
              rows: visible,
              busy: widget.busy || query.isNotEmpty || _selecting,
              selecting: _selecting,
              selectedKeys: selectedKeys,
              onToggleSelect: _toggleSelected,
              onMove: widget.onMove,
              onReorder: widget.onReorder,
              onRemove: widget.onRemove,
              onMoveToTop: _moveToTop,
              onMoveToBottom: _moveToBottom,
              onPlayIndex: query.isEmpty
                  ? null
                  : (i) => ref.read(playerActionsProvider).playRows([
                      for (final entry in visible) entry.track!,
                    ], start: i),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom:
                scrollEndPadding(context) +
                (_selecting ? LekisSizes.touchTargetMin + LekisSpacing.xl : 0),
          ),
        ),
      ],
    );

    if (!_selecting) return content;
    final allVisibleSelected =
        visible.isNotEmpty &&
        visible.every((entry) => selectedKeys.contains(entry.itemUid));
    return Stack(
      children: [
        Positioned.fill(child: content),
        Positioned(
          left: gutter,
          right: gutter,
          bottom: LekisSpacing.lg,
          child: SafeArea(
            top: false,
            child: _SelectionBar(
              count: selectedKeys.length,
              visibleCount: visible.length,
              allVisibleSelected: allVisibleSelected,
              onToggleVisible: visible.isEmpty
                  ? null
                  : () => setState(() {
                      for (final entry in visible) {
                        if (allVisibleSelected) {
                          _selectedKeys.remove(entry.itemUid);
                        } else {
                          _selectedKeys[entry.itemUid] = entry.trackUid;
                        }
                      }
                    }),
              onCancel: _clearSelection,
              onRemove: selectedKeys.isEmpty
                  ? null
                  : () => _removeSelected(playlist, rows, selectedKeys),
            ),
          ),
        ),
      ],
    );
  }
}

class _SmartPlaylistBody extends ConsumerWidget {
  const _SmartPlaylistBody({required this.playlist});

  final PlaylistDto playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(smartPlaylistTracksProvider(playlist.id));
    final rules = ref.watch(playlistRulesProvider(playlist.id));
    final gutter = pageGutterOf(context);
    final rows = tracks.value ?? const <TrackRowDto>[];
    final density = ref.watch(listDensityProvider);
    final tileExtent = TrackTile.extentFor(context, density: density);

    return CustomScrollView(
      key: PageStorageKey('smart-playlist-${playlist.id}'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            LekisSpacing.md,
            gutter,
            LekisSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: _PlaylistHeader(
              playlist: playlist,
              subtitle: rules.value == null
                  ? PlaylistStrings.smartSubtitle
                  : PlaylistStrings.smartMatched(
                      rows.length,
                      rows.length >= 5000,
                    ),
              onPlay: rows.isEmpty
                  ? null
                  : () => playPlaylistContext(context, playlist),
              onEditRules: () => Navigator.of(context).push(
                SmartPlaylistEditorPage.route(playlist.id, name: playlist.name),
              ),
              onCopy: rows.isEmpty
                  ? null
                  : () => copyPlaylistTracksAsText(context, rows),
              queueTrackIds: [for (final r in rows) r.id],
            ),
          ),
        ),
        if (tracks.hasError)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(gutter),
              child: Text(
                PlaylistStrings.rulesEvalFailed(
                  describeCoreError(tracks.error!),
                ),
              ),
            ),
          )
        else if (tracks.isLoading && rows.isEmpty)
          SliverToBoxAdapter(
            child: LekisDelayedSkeleton(
              child: SkeletonTrackList(
                padding: EdgeInsets.symmetric(
                  horizontal: gutter - LekisSpacing.sm,
                ),
              ),
            ),
          )
        else if (rows.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: PlaylistEmptyBody(isSmart: true),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: gutter - LekisSpacing.sm),
            sliver: SliverFixedExtentList.builder(
              itemExtent: tileExtent,
              itemCount: rows.length,
              itemBuilder: (context, i) => TrackTile(
                track: rows[i],
                density: density,
                extentOverride: tileExtent,
                onTap: () =>
                    playPlaylistContext(context, playlist, startIndex: i),
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.only(bottom: scrollEndPadding(context)),
        ),
      ],
    );
  }
}
