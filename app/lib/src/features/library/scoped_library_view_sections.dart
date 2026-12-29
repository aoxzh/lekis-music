part of 'scoped_library_view.dart';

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
