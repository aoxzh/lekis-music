import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/enrich/enrich_actions.dart';
import 'package:lekis/src/features/library/artwork_actions.dart';
import 'package:lekis/src/features/library/album_detail_page.dart'
    show PlayShuffleButtons;
import 'package:lekis/src/features/library/albums_view.dart' show AlbumGrid;
import 'package:lekis/src/features/library/folders_view.dart';
import 'package:lekis/src/features/library/genres_view.dart'
    show GenreCardsGrid, PagedGenreCardsGrid;
import 'package:lekis/src/features/library/library_actions.dart'
    show describeCoreError;
import 'package:lekis/src/features/library/library_providers.dart';
export 'package:lekis/src/features/library/library_providers.dart'
    show
        ScopedAlbumQuery,
        scopedAlbumPageProvider,
        scopedAlbumsListProvider,
        scopedAlbumTrackPageProvider;
import 'package:lekis/src/features/library/music_export_dialog.dart';
import 'package:lekis/src/features/library/scoped_album_panes.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/library_browse_menu.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/paged_track_list.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/playlists/playlists_view.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart'
    show copyTrackListAsText, saveTracksAsPlaylistFlow;
import 'package:lekis/src/features/search/search_page.dart';
import 'package:lekis/src/features/sources/widgets/add_source.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/frb_generated.dart' show RustLib;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

Future<List<T>> _drainPages<T>(Ref ref, PageFetcher<T> fetch) async {
  final out = <T>[];
  const limit = 500;
  for (var offset = 0; ref.mounted; offset += limit) {
    final page = await fetch(offset, limit);
    out.addAll(page);
    if (page.length < limit) break;
  }
  return out;
}

final scopedOrderedTracksProvider = FutureProvider.autoDispose
    .family<List<TrackRowDto>, ScopedSongQuery>((ref, query) async {
      ref.invalidateOnCatalogChange();
      ref.invalidateOnUserStateChange();
      final pages = await _drainPages(
        ref,
        ref.watch(libraryScopedTrackPageProvider(query)),
      );
      return {for (final t in pages) t.id: t}.values.toList(growable: false);
    });

final scopedLibraryTracksProvider = FutureProvider.autoDispose
    .family<List<TrackRowDto>, LibraryScope>(
      (ref, scope) => ref.watch(
        scopedOrderedTracksProvider((scope, ref.watch(songSortProvider)))
            .future,
      ),
    );

typedef ScopedTrackMetadataFetcher =
    Future<List<ScopedTrackMetadataDto>> Function(List<int> ids);

final scopedTrackMetadataFetcherProvider = Provider.autoDispose
    .family<ScopedTrackMetadataFetcher, LibraryScope>(
      (ref, scope) =>
          (ids) => core.trackMetadataBySource(
            scope: scope.toDto(),
            trackIds: Int64List.fromList(ids),
          ),
    );

typedef ScopedGenreTracksLoader =
    Future<({List<TrackRowDto> tracks, List<AlbumDto> albums})> Function(
      String genreName,
    );

final scopedGenreTracksLoaderProvider = Provider.autoDispose
    .family<ScopedGenreTracksLoader, LibraryScope>(
      (ref, scope) =>
          (genreName) => loadScopedGenreTracks(scope, genreName),
    );

final _catalogProvider = FutureProvider.autoDispose
    .family<_Catalog, LibraryScope>((ref, scope) async {
      final fetch = ref.watch(scopedTrackMetadataFetcherProvider(scope));
      final rows = await ref.watch(scopedLibraryTracksProvider(scope).future);
      final metadata = <int, ScopedTrackMetadataDto>{};
      for (var start = 0; start < rows.length && ref.mounted; start += 500) {
        final slice = rows.getRange(start, math.min(start + 500, rows.length));
        for (final d in await fetch([for (final row in slice) row.id])) {
          metadata[d.trackId] = d;
        }
      }
      return (rows: rows, metadata: metadata);
    });

typedef _Catalog = ({
  List<TrackRowDto> rows,
  Map<int, ScopedTrackMetadataDto> metadata,
});

final _albumTracksProvider = FutureProvider.autoDispose
    .family<List<TrackRowDto>, ScopedAlbumQuery>((ref, query) {
      ref.invalidateOnCatalogChange();
      ref.invalidateOnUserStateChange();
      return _drainPages(ref, ref.watch(scopedAlbumTrackPageProvider(query)));
    });

List<AlbumDto> _artistAlbums(
  List<TrackRowDto> rows,
  Map<int, ScopedTrackMetadataDto> metadata,
) {
  final groups = <int, List<TrackRowDto>>{};
  for (final row in rows) {
    final id = metadata[row.id]?.albumId;
    if (id != null) (groups[id] ??= []).add(row);
  }
  return [
    for (final e in groups.entries)
      AlbumDto(
        id: e.key,
        title: e.value.first.albumTitle ?? '',
        artistLine: metadata[e.value.first.id]?.albumArtist ?? '',
        trackCount: e.value.length,
      ),
  ]..sort((a, b) => a.title.compareTo(b.title));
}

/// 是否启用 Rust SQL 分页版按源艺人查询（实际运行始终开启；仅未初始化 FFI 的旧测试回退）。
final scopedUsePagedArtistsProvider = Provider<bool>(
  (ref) => RustLib.instance.initialized,
);

class ScopedLibraryView extends ConsumerWidget {
  const ScopedLibraryView({
    super.key,
    required this.scope,
    required this.segment,
  });
  final LibraryScope scope;
  final LibrarySegment segment;

  Widget _trackList(
    BuildContext context,
    PagedList<TrackRowDto> list,
    VoidCallback onPlay,
    VoidCallback onShuffle, {
    PlayContextDto? playContext,
  }) => PagedTrackList(
    key: ObjectKey(list),
    list: list,
    playContext: playContext,
    pluginId: scope.pluginId,
    empty: _Empty(scope: scope, segment: segment),
    header: Padding(
      padding: EdgeInsets.fromLTRB(
        pageGutterOf(context),
        LekisSpacing.md,
        pageGutterOf(context),
        LekisSpacing.sm,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: PlayShuffleButtons(onPlay: onPlay, onShuffle: onShuffle),
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (segment) {
    LibrarySegment.folders => FoldersView(scope: scope),
    LibrarySegment.playlists => PlaylistsView(scope: scope),
    LibrarySegment.songs => () {
      final sort = ref.watch(songSortProvider);
      final playback = PlayContextDto.sourceLibrary(
        scope: scope.toDto(),
        sort: sort,
      );
      return _trackList(
        context,
        ref.watch(scopedSongsListProvider((scope, sort))),
        () => ref.read(playerActionsProvider).playContext(playback),
        () => ref
            .read(playerActionsProvider)
            .playContext(playback, shuffle: true),
        playContext: playback,
      );
    }(),
    LibrarySegment.albums => ScopedAlbumPanes(
      key: ValueKey(scope),
      albums: ref.watch(
        scopedAlbumsListProvider((scope, ref.watch(albumSortProvider))),
      ),
      empty: _Empty(scope: scope, segment: segment),
      menuBuilder: (_, a, open) =>
          _AlbumMenu(scope: scope, album: a, open: open),
      openRoute: (a) => ScopedLibraryAlbumPage.route(scope: scope, album: a),
      detailBuilder: (a, close) =>
          ScopedLibraryAlbumPage(scope: scope, album: a, onClose: close),
    ),
    LibrarySegment.liked => () {
      final list = ref.watch(scopedLovedTracksListProvider(scope));
      void playLoaded({bool shuffle = false}) {
        final (rows, _) = list.loadedWindow(0);
        if (rows.isNotEmpty) {
          ref.read(playerActionsProvider).playRows(rows, shuffle: shuffle);
        }
      }

      return _trackList(
        context,
        list,
        playLoaded,
        () => playLoaded(shuffle: true),
      );
    }(),
    LibrarySegment.artists => _ScopedArtists(
      key: ValueKey(scope),
      scope: scope,
    ),
    LibrarySegment.genres => PagedGenreCardsGrid(
      key: ValueKey(scope),
      list: ref.watch(scopedGenresListProvider(scope)),
      empty: _Empty(scope: scope, segment: LibrarySegment.genres),
      onTap: (genre) {
        final loadTracks = ref.read(scopedGenreTracksLoaderProvider(scope));
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _ScopedFutureSongsPage(
              scope: scope,
              title: genre.name,
              loader: () => loadTracks(genre.name),
            ),
          ),
        );
      },
    ),
  };
}

void retryScopedCatalog(
  WidgetRef ref,
  LibraryScope scope, [
  VoidCallback? retry,
]) {
  ref.invalidate(
    scopedOrderedTracksProvider((scope, ref.read(songSortProvider))),
  );
  ref.invalidate(_catalogProvider(scope));
  retry?.call();
}

Widget _loading() => const Center(child: CircularProgressIndicator());

class _AlbumMenu extends ConsumerWidget {
  const _AlbumMenu({
    required this.scope,
    required this.album,
    required this.open,
  });
  final LibraryScope scope;
  final AlbumDto album;
  final VoidCallback open;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LibraryBrowseMenu(
    title: album.title,
    subtitle: _songCount(context, album.trackCount),
    openLabel: context.l10n.pick(
      '查看专辑',
      'View album',
      zhTw: '檢視專輯',
      ja: 'アルバムを見る',
    ),
    icon: Icons.album_outlined,
    onOpen: open,
    onPlay: album.trackCount == 0
        ? null
        : () async {
            final provider = _albumTracksProvider((scope, album.id));
            final sub = ref.listenManual(provider, (_, _) {});
            try {
              final rows = await ref.read(provider.future);
              if (context.mounted && rows.isNotEmpty) {
                ref.read(playerActionsProvider).playRows(rows);
              }
            } catch (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(describeCoreError(error))),
                );
              }
            } finally {
              sub.close();
            }
          },
  );
}

typedef _LibraryGroup = ({Object id, String name});

Iterable<_LibraryGroup> _artistCredits(ScopedTrackMetadataDto? metadata) sync* {
  for (final artist in metadata?.artists ?? const <ScopedArtistCreditDto>[]) {
    if (artist.name.trim().isNotEmpty) {
      yield (id: artist.artistId ?? artist.name, name: artist.name);
    }
  }
}

List<TrackRowDto> _artistRows(_Catalog catalog, Object id) => [
  for (final row in catalog.rows)
    if (_artistCredits(catalog.metadata[row.id])
        .any((credit) => credit.id == id))
      row,
];

class _ScopedArtists extends ConsumerStatefulWidget {
  const _ScopedArtists({super.key, required this.scope});
  final LibraryScope scope;

  @override
  ConsumerState<_ScopedArtists> createState() => _ScopedArtistsState();
}

class _ScopedArtistsState extends ConsumerState<_ScopedArtists> {
  Route<void>? _detail;

  @override
  void dispose() {
    final route = _detail;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  Future<void> _pushDetail(Widget page) async {
    if (_detail?.isActive == true) return;
    final route = MaterialPageRoute<void>(builder: (_) => page);
    _detail = route;
    await Navigator.of(context).push(route);
    if (_detail == route) _detail = null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    if (ref.watch(scopedUsePagedArtistsProvider)) {
      return _ScopedPagedBrowseList<ArtistDto>(
        list: ref.watch(scopedArtistsListProvider(scope)),
        empty: _Empty(scope: scope, segment: LibrarySegment.artists),
        itemBuilder: (context, artist) => ListTile(
          leading: ArtistAvatar(name: artist.name),
          title: Text(artist.name),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _pushDetail(
            _ScopedFutureSongsPage(
              scope: scope,
              title: artist.name,
              loader: () => loadScopedArtistDetail(scope, artist.id),
            ),
          ),
        ),
      );
    }
    return ref
        .watch(_catalogProvider(scope))
        .when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: _loading,
          error: (e, _) => LoadErrorView(
            error: e,
            onRetry: () => retryScopedCatalog(ref, scope),
          ),
          data: (catalog) => ScopedLibraryRowsView(
            scope: scope,
            segment: LibrarySegment.artists,
            rows: catalog.rows,
            metadata: catalog.metadata,
            onOpenArtist: (artist) => _pushDetail(
              Scaffold(
                appBar: AppBar(title: Text(artist.name)),
                body: Consumer(
                  builder: (_, ref, _) => ref
                      .watch(_catalogProvider(scope))
                      .when(
                        skipLoadingOnReload: true,
                        skipLoadingOnRefresh: true,
                        loading: _loading,
                        error: (e, _) => LoadErrorView(
                          error: e,
                          onRetry: () => retryScopedCatalog(ref, scope),
                        ),
                        data: (c) {
                          final rows = _artistRows(c, artist.id);
                          return _Songs(
                            scope: scope,
                            rows: rows,
                            albums: _artistAlbums(rows, c.metadata),
                            menuTitle: artist.name,
                          );
                        },
                      ),
                ),
              ),
            ),
          ),
        );
  }
}

class _ScopedPagedBrowseList<T> extends StatelessWidget {
  const _ScopedPagedBrowseList({
    super.key,
    required this.list,
    required this.empty,
    required this.itemBuilder,
  });
  final PagedList<T> list;
  final Widget empty;
  final Widget Function(BuildContext, T) itemBuilder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: list,
    builder: (context, _) {
      if (list.isInitialLoading) return _loading();
      if (list.error != null) {
        return LoadErrorView(error: list.error!, onRetry: list.retry);
      }
      if (list.isEmpty) return empty;
      return ListView.builder(
        padding: EdgeInsets.symmetric(horizontal: pageGutterOf(context)),
        itemCount: list.itemCount,
        itemBuilder: (context, i) => switch (list.itemAt(i)) {
          final item? => itemBuilder(context, item),
          null => const SizedBox(height: 56),
        },
      );
    },
  );
}

typedef _ScopedDetailLoader =
    Future<({List<TrackRowDto> tracks, List<AlbumDto> albums})> Function();

class _ScopedFutureSongsPage extends StatefulWidget {
  const _ScopedFutureSongsPage({
    required this.scope,
    required this.title,
    required this.loader,
  });
  final LibraryScope scope;
  final String title;
  final _ScopedDetailLoader loader;

  @override
  State<_ScopedFutureSongsPage> createState() => _ScopedFutureSongsPageState();
}

class _ScopedFutureSongsPageState extends State<_ScopedFutureSongsPage> {
  late var _future = widget.loader();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: FutureBuilder(
      future: _future,
      builder: (context, snap) => snap.hasError
          ? LoadErrorView(
              error: snap.error!,
              onRetry: () => setState(() => _future = widget.loader()),
            )
          : snap.data == null
          ? _loading()
          : _Songs(
              scope: widget.scope,
              rows: snap.data!.tracks,
              albums: snap.data!.albums,
              menuTitle: widget.title,
            ),
    ),
  );
}

class ScopedLibraryAlbumPage extends ConsumerWidget {
  const ScopedLibraryAlbumPage({
    super.key,
    required this.scope,
    required this.album,
    this.onClose,
  });

  final LibraryScope scope;
  final AlbumDto album;
  final VoidCallback? onClose;

  static Route<void> route({
    required LibraryScope scope,
    required AlbumDto album,
  }) => MaterialPageRoute<void>(
    builder: (_) => ScopedLibraryAlbumPage(scope: scope, album: album),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _albumTracksProvider((scope, album.id));
    return Scaffold(
      appBar: AppBar(
        title: Text(album.title),
        automaticallyImplyLeading: onClose == null,
        actions: [if (onClose != null) CloseButton(onPressed: onClose)],
      ),
      body: ref
          .watch(provider)
          .when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            data: (rows) => _Songs(
              scope: scope,
              rows: rows,
              albumDetail: true,
              menuTitle: album.title,
            ),
            error: (error, _) => LoadErrorView(
              error: error,
              onRetry: () => ref.invalidate(provider),
            ),
            loading: _loading,
          ),
    );
  }
}

class ScopedLibraryRowsView extends ConsumerStatefulWidget {
  const ScopedLibraryRowsView({
    super.key,
    required this.scope,
    required this.segment,
    required this.rows,
    this.metadata = const {},
    this.onOpenArtist,
  });

  final LibraryScope scope;
  final LibrarySegment segment;
  final List<TrackRowDto> rows;
  final Map<int, ScopedTrackMetadataDto> metadata;
  final ValueChanged<({Object id, String name})>? onOpenArtist;

  @override
  ConsumerState<ScopedLibraryRowsView> createState() =>
      _ScopedLibraryRowsViewState();
}

class _ScopedLibraryRowsViewState extends ConsumerState<ScopedLibraryRowsView> {
  ({Object id, String name})? _group;

  @override
  void didUpdateWidget(ScopedLibraryRowsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scope != oldWidget.scope ||
        widget.segment != oldWidget.segment) {
      _group = null;
    }
  }

  void _back() => setState(() => _group = null);

  Iterable<({Object id, String name})> _labels(TrackRowDto row) =>
      switch (widget.segment) {
        LibrarySegment.artists => _artistCredits(widget.metadata[row.id]),
        LibrarySegment.genres => [
          for (final label
              in widget.metadata[row.id]?.genres ?? const <String>[])
            if (label.trim().isNotEmpty) (id: label.trim(), name: label.trim()),
        ],
        _ => const [],
      };

  @override
  Widget build(BuildContext context) {
    final segment = widget.segment;
    final group = _group;
    final scoped = widget.rows;
    if (segment == LibrarySegment.folders) {
      return FoldersView(scope: widget.scope);
    }
    if (segment == LibrarySegment.playlists) {
      return PlaylistsView(scope: widget.scope);
    }
    if (segment == LibrarySegment.songs || segment == LibrarySegment.liked) {
      return _Songs(
        scope: widget.scope,
        liked: segment == LibrarySegment.liked,
        rows: segment == LibrarySegment.songs
            ? scoped
            : scoped.where((r) => r.loved).toList(),
      );
    }
    if (group == null && segment != LibrarySegment.albums) {
      final counts = <_LibraryGroup, int>{};
      for (final row in scoped) {
        for (final name in _labels(row).toSet()) {
          counts.update(name, (c) => c + 1, ifAbsent: () => 1);
        }
      }
      final names = counts.keys.toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      if (names.isEmpty) return const _Empty();
      if (segment == LibrarySegment.genres) {
        return GenreCardsGrid(
          itemCount: names.length,
          itemAt: (i) =>
              GenreCountDto(name: names[i].name, trackCount: counts[names[i]]!),
          onTap: (genre) => setState(
            () => _group = names.firstWhere((n) => n.name == genre.name),
          ),
        );
      }
      final artist = segment == LibrarySegment.artists;
      return ListView.builder(
        padding: EdgeInsets.symmetric(horizontal: pageGutterOf(context)),
        itemCount: names.length,
        itemBuilder: (context, index) {
          final name = names[index];
          final count = _songCount(context, counts[name]!);
          void open() => artist && widget.onOpenArtist != null
              ? widget.onOpenArtist!(name)
              : setState(() => _group = name);
          return ListTile(
            leading: artist ? ArtistAvatar(name: name.name) : null,
            title: Text(
              name.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(count, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: artist
                ? LibraryBrowseMenu(
                    title: name.name,
                    subtitle: count,
                    openLabel: context.l10n.pick(
                      '查看艺人',
                      'View artist',
                      zhTw: '檢視藝人',
                      ja: 'アーティストを見る',
                    ),
                    icon: Icons.person_outline_rounded,
                    onOpen: open,
                    onPlay: () => ref
                        .read(playerActionsProvider)
                        .playRows(
                          _artistRows((
                            rows: scoped,
                            metadata: widget.metadata,
                          ), name.id),
                        ),
                  )
                : const Icon(Icons.chevron_right_rounded),
            onTap: open,
          );
        },
      );
    }
    final members = group == null
        ? scoped
        : [
            for (final r in scoped)
              if (_labels(r).any((l) => l.id == group.id)) r,
          ];
    final albums = segment != LibrarySegment.genres
        ? _artistAlbums(members, widget.metadata)
        : const <AlbumDto>[];
    if (group == null) {
      return AlbumGrid(
        list: ref.watch(_groupAlbumsProvider(albums)),
        empty: _Empty(scope: widget.scope, segment: segment),
        onOpen: (a) => Navigator.of(context)
            .push(ScopedLibraryAlbumPage.route(scope: widget.scope, album: a)),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Column(
        children: [
          Row(
            children: [
              BackButton(onPressed: _back),
              Expanded(
                child: Text(
                  group.name,
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          Expanded(
            child: _Songs(scope: widget.scope, rows: members, albums: albums),
          ),
        ],
      ),
    );
  }
}

String _songCount(BuildContext context, int count) => context.l10n.pick(
  '$count 首歌曲',
  '$count ${count == 1 ? 'song' : 'songs'}',
  zhTw: '$count 首歌曲',
  ja: '$count 曲',
);

class _Empty extends StatelessWidget {
  const _Empty({this.scope, this.segment});
  final LibraryScope? scope;
  final LibrarySegment? segment;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final albums = segment == LibrarySegment.albums;
    final kind = scope?.kind;
    final (message, action) = switch (kind) {
      LibraryScopeKind.local => (
        albums
            ? l10n.pick(
                '本地曲库暂无专辑',
                'No local albums yet',
                zhTw: '本機媒體庫尚無專輯',
                ja: 'ローカルにアルバムがありません',
              )
            : l10n.pick(
                '本地曲库暂无歌曲',
                'No local songs yet',
                zhTw: '本機媒體庫尚無歌曲',
                ja: 'ローカルに曲がありません',
              ),
        l10n.pick('添加文件夹', 'Add folder', zhTw: '新增資料夾', ja: 'フォルダを追加'),
      ),
      LibraryScopeKind.nas => (
        albums
            ? l10n.pick(
                'NAS 曲库暂无专辑',
                'No NAS albums yet',
                zhTw: 'NAS 媒體庫尚無專輯',
                ja: 'NAS にアルバムがありません',
              )
            : l10n.pick(
                'NAS 曲库暂无歌曲',
                'No NAS songs yet',
                zhTw: 'NAS 媒體庫尚無歌曲',
                ja: 'NAS に曲がありません',
              ),
        l10n.pick(
          '添加网络音源',
          'Add network source',
          zhTw: '新增網路音源',
          ja: 'ネットワーク音源を追加',
        ),
      ),
      LibraryScopeKind.plugin => (
        albums
            ? l10n.pick(
                '此音源暂无已入库的专辑',
                'No saved albums from this source',
                zhTw: '此音源尚無已入庫專輯',
                ja: 'この音源に保存済みアルバムがありません',
              )
            : l10n.pick(
                '此音源暂无已入库的歌曲',
                'No saved songs from this source',
                zhTw: '此音源尚無已入庫歌曲',
                ja: 'この音源に保存済みの曲がありません',
              ),
        l10n.pick('搜索此音源', 'Search this source', zhTw: '搜尋此音源', ja: 'この音源を検索'),
      ),
      null => (
        l10n.pick(
          '此来源暂无相关内容',
          'No matching items in this source',
          zhTw: '此來源尚無相關內容',
          ja: '該当する項目がありません',
        ),
        null,
      ),
    };
    void open() => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => switch (kind) {
          LibraryScopeKind.nas => const AddSourcePage(),
          LibraryScopeKind.local => const SourceFormPage(
            kind: SourceKindDto.local,
          ),
          _ => Scaffold(
            appBar: AppBar(title: Text(action!)),
            body: SearchPage(pluginId: scope!.pluginId),
          ),
        },
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(LekisSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (action != null) ...[
              const SizedBox(height: LekisSpacing.sm),
              OutlinedButton(onPressed: open, child: Text(action)),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupList<T> extends PagedList<T> {
  _GroupList(this.rows)
    : super(
        count: () async => rows.length,
        fetch: (offset, limit) async => rows.skip(offset).take(limit).toList(),
      );
  final List<T> rows;

  @override
  (List<T>, int) loadedWindow(int index) => (rows, index);
}

_GroupList<T> _fromRows<T>(Ref ref, List<T> rows) {
  final list = _GroupList(rows);
  ref.onDispose(list.dispose);
  return list;
}

final _groupListProvider = Provider.autoDispose
    .family<_GroupList<TrackRowDto>, List<TrackRowDto>>(_fromRows);
final _groupAlbumsProvider = Provider.autoDispose
    .family<_GroupList<AlbumDto>, List<AlbumDto>>(_fromRows);

class _Songs extends ConsumerWidget {
  const _Songs({
    required this.scope,
    required this.rows,
    this.albums = const [],
    this.albumDetail = false,
    this.menuTitle,
    this.liked = false,
  });
  final LibraryScope scope;
  final List<TrackRowDto> rows;
  final List<AlbumDto> albums;
  final bool albumDetail;
  final String? menuTitle;
  final bool liked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (rows.isEmpty) return const _Empty();
    void play({bool shuffle = false}) =>
        ref.read(playerActionsProvider).playRows(rows, shuffle: shuffle);
    final ids = rows.map((r) => r.id).toList();
    final downloadable = rows
        .where((r) => !r.isLocal)
        .map((r) => r.id)
        .toList();
    void openAlbum(AlbumDto a) =>
        Navigator.of(context)
            .push(ScopedLibraryAlbumPage.route(scope: scope, album: a));
    return PagedTrackList(
      key: ValueKey((scope, menuTitle, albumDetail, liked)),
      list: ref.watch(_groupListProvider(rows)),
      pluginId: scope.pluginId,
      header: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: pageGutterOf(context),
          vertical: LekisSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlayShuffleButtons(
              alignment: WrapAlignment.start,
              onPlay: play,
              onShuffle: () => play(shuffle: true),
              queueTrackIds: ids,
              onEnrich: albumDetail
                  ? () => enrichTracksFlow(
                      context,
                      ids,
                      scope: scope.kind == LibraryScopeKind.plugin
                          ? EnrichScope.lyrics
                          : null,
                    )
                  : null,
              onChangeArtwork:
                  albumDetail && scope.kind != LibraryScopeKind.plugin
                  ? () => changeArtworkFlow(context, trackIds: ids)
                  : null,
              menuTitle: menuTitle,
              menuSubtitle: menuTitle == null
                  ? null
                  : _songCount(context, rows.length),
              moreActions: [
                if (albumDetail && scope.kind != LibraryScopeKind.plugin)
                  LekisMenuAction(
                    () => showMusicExport(context, albumTrackIds: ids),
                    Icons.drive_file_move_outline,
                    context.l10n.pick(
                      '导出整张专辑',
                      'Export album',
                      zhTw: '匯出整張專輯',
                      ja: 'アルバムを書き出す',
                    ),
                    startsGroup: true,
                  ),
                if (albumDetail)
                  LekisMenuAction(
                    () => copyTrackListAsText(context, rows),
                    Icons.content_copy_rounded,
                    context.l10n.pick(
                      '复制曲目列表',
                      'Copy Track List',
                      zhTw: '複製曲目清單',
                      ja: 'トラック一覧をコピー',
                    ),
                    startsGroup: scope.kind == LibraryScopeKind.plugin,
                  ),
              ],
              trailing: [
                if (liked)
                  IconButton(
                    tooltip: context.l10n.pick(
                      '保存为歌单',
                      'Save as Playlist',
                      zhTw: '儲存為播放清單',
                      ja: 'プレイリストに保存',
                    ),
                    icon: const Icon(Icons.playlist_add_rounded),
                    onPressed: () => saveTracksAsPlaylistFlow(
                      context,
                      ref,
                      rows,
                      suggestedName: context.l10n.pick(
                        '喜欢的歌曲',
                        'Liked Songs',
                        zhTw: '喜歡的歌曲',
                        ja: 'お気に入りの曲',
                      ),
                    ),
                  ),
                if (downloadable.isNotEmpty)
                  BatchDownloadButton(trackIds: downloadable),
              ],
            ),
            for (final album in albums)
              ListTile(
                leading: const Icon(Icons.album_rounded),
                title: Text(album.title),
                subtitle: Text(_songCount(context, album.trackCount)),
                trailing: _AlbumMenu(
                  scope: scope,
                  album: album,
                  open: () => openAlbum(album),
                ),
                onTap: () => openAlbum(album),
              ),
          ],
        ),
      ),
    );
  }
}
