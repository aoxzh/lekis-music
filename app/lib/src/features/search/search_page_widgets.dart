part of 'search_page.dart';

class _SearchTools extends StatelessWidget {
  const _SearchTools({
    required this.source,
    required this.fixed,
    required this.sources,
    required this.onSelect,
  });
  final String? source;
  final bool fixed;
  final List<PluginInfoDto> sources;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final selected = sources.where((plugin) => plugin.id == source).firstOrNull;
    final choices = [
      SettingsChoice('', l10n.pick('资料库', 'Library')),
      if (source != null && selected == null)
        SettingsChoice(source!, l10n.pick('音源不可用', 'Source unavailable')),
      for (final plugin in sources) SettingsChoice(plugin.id, plugin.name),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final maxWidth = bounds.maxWidth.clamp(0.0, 208.0);
          final scope = l10n.pick('搜索范围', 'Search in');
          final selectable = !fixed && choices.length > 1;
          return Wrap(
            spacing: 16,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    scope,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: context.lekisColors.onSurfaceVariant,
                    ),
                  ),
                  if (selectable)
                    Semantics(
                      label: scope,
                      child: UiProfile.current.desktopSettings
                          ? SettingsComboBox<String>(
                              value: source ?? '',
                              choices: choices,
                              minWidth: maxWidth.clamp(0, 100),
                              maxWidth: maxWidth,
                              onChanged: onSelect,
                            )
                          : SizedBox(
                              width: maxWidth.clamp(
                                0,
                                source == null ? 104 : 154,
                              ),
                              child: LekisActionMenuButton<String>(
                                key: const ValueKey('search-source-picker'),
                                title: scope,
                                tooltip: scope,
                                onSelected: onSelect,
                                actions: () => [
                                  for (final choice in choices)
                                    LekisMenuAction(
                                      choice.value,
                                      choice.value.isEmpty
                                          ? Icons.library_music_outlined
                                          : Icons.extension_outlined,
                                      choice.label,
                                      selected: choice.value == (source ?? ''),
                                    ),
                                ],
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: LekisSizes.touchTargetMin,
                                  ),
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          choices
                                              .firstWhere(
                                                (choice) =>
                                                    choice.value ==
                                                    (source ?? ''),
                                              )
                                              .label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ),
                                      const Icon(Icons.arrow_drop_down_rounded),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    )
                  else
                    Text(
                      source == null
                          ? choices.first.label
                          : selected?.name ??
                                l10n.pick('音源不可用', 'Source unavailable'),
                      style: theme.textTheme.titleSmall,
                    ),
                ],
              ),
              if (!fixed)
                TextButton.icon(
                  key: const ValueKey('spotify-catalog-entry'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SpotifyCatalogPage(),
                    ),
                  ),
                  icon: const Icon(Icons.album_outlined, size: 18),
                  label: Text(
                    l10n.pick('在线专辑目录', 'Online album catalogue'),
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              if (selected != null &&
                  (selected.compatibility == 'mygo' ||
                      selected.runtime == 'rule'))
                TextButton.icon(
                  icon: const Icon(Icons.folder_outlined, size: 18),
                  label: Text(
                    l10n.pick('浏览音源', 'Browse source'),
                    style: theme.textTheme.labelLarge,
                  ),
                  onPressed: () => Navigator.of(context)
                      .push(PluginBrowsePage.route(selected.id, selected.name)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.results,
    required this.filter,
    required this.onFilter,
    this.pluginId,
  });

  final SearchResultsDto results;
  final _SearchFilter filter;
  final ValueChanged<_SearchFilter> onFilter;
  final String? pluginId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gutter = pageGutterOf(context);
    final theme = Theme.of(context);
    final tracks = results.tracks;
    final albums = results.albums;
    final artists = results.artists;
    final l10n = context.l10n;
    final limit = ref.watch(searchLimitProvider);
    final canMore =
        pluginId == null &&
        (tracks.length >= limit ||
            albums.length >= limit ||
            artists.length >= limit);
    final showFilters =
        [
          tracks.isNotEmpty,
          albums.isNotEmpty,
          artists.isNotEmpty,
        ].where((nonEmpty) => nonEmpty).length >
        1;
    final showTracks =
        filter == _SearchFilter.all || filter == _SearchFilter.tracks;
    final showAlbums =
        filter == _SearchFilter.all || filter == _SearchFilter.albums;
    final showArtists =
        filter == _SearchFilter.all || filter == _SearchFilter.artists;

    Widget sectionTitle(String t, {List<Widget> actions = const []}) => Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        LekisSpacing.xl,
        gutter,
        LekisSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(t, style: theme.textTheme.titleLarge),
            ),
          ),
          ...actions,
        ],
      ),
    );

    return CustomScrollView(
      slivers: [
        if (showFilters)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                LekisSpacing.sm,
                gutter,
                LekisSpacing.xs,
              ),
              child: Wrap(
                spacing: LekisSpacing.sm,
                runSpacing: LekisSpacing.xs,
                children: [
                  LekisChoiceChip(
                    label: l10n.pick('全部', 'All'),
                    selected: filter == _SearchFilter.all,
                    onSelected: (_) => onFilter(_SearchFilter.all),
                  ),
                  if (tracks.isNotEmpty)
                    LekisChoiceChip(
                      label: '${l10n.segSongs} ${tracks.length}',
                      selected: filter == _SearchFilter.tracks,
                      onSelected: (_) => onFilter(_SearchFilter.tracks),
                    ),
                  if (albums.isNotEmpty)
                    LekisChoiceChip(
                      label: '${l10n.segAlbums} ${albums.length}',
                      selected: filter == _SearchFilter.albums,
                      onSelected: (_) => onFilter(_SearchFilter.albums),
                    ),
                  if (artists.isNotEmpty)
                    LekisChoiceChip(
                      label: '${l10n.segArtists} ${artists.length}',
                      selected: filter == _SearchFilter.artists,
                      onSelected: (_) => onFilter(_SearchFilter.artists),
                    ),
                ],
              ),
            ),
          ),
        if (showTracks && tracks.isNotEmpty)
          SliverToBoxAdapter(
            child: sectionTitle(
              l10n.segSongs,
              actions: [
                IconButton(
                  tooltip: l10n.pick('播放全部', 'Play all'),
                  onPressed: () =>
                      ref.read(playerActionsProvider).playRows(tracks),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
                IconButton(
                  tooltip: l10n.pick('随机播放', 'Shuffle all'),
                  onPressed: () => ref
                      .read(playerActionsProvider)
                      .playRows(tracks, shuffle: true),
                  icon: const Icon(Icons.shuffle_rounded),
                ),
                LekisActionMenuButton<String>(
                  title: context.l10n.pick('搜索结果', 'Search Results'),
                  tooltip: l10n.pick('更多操作', 'More Actions'),
                  onSelected: (value) {
                    switch (value) {
                      case 'save':
                        final stamp = DateTime.now()
                            .toString()
                            .substring(0, 16)
                            .replaceAll('T', ' ');
                        unawaited(
                          saveTracksAsPlaylistFlow(
                            context,
                            ref,
                            tracks,
                            suggestedName:
                                '${l10n.pick('搜索结果', 'Search Results')} $stamp',
                          ),
                        );
                      case 'download':
                        final ids = [
                          for (final track in tracks)
                            if (!track.isLocal) track.id,
                        ];
                        if (ids.isEmpty) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  l10n.pick(
                                    '没有可下载的曲目',
                                    'No tracks available to download',
                                  ),
                                ),
                              ),
                            );
                          return;
                        }
                        unawaited(startDownloads(context, ref, ids));
                    }
                  },
                  actions: () => [
                    LekisMenuAction(
                      'save',
                      Icons.playlist_add_rounded,
                      context.l10n.pick('保存为歌单', 'Save as Playlist'),
                    ),
                    LekisMenuAction(
                      'download',
                      Icons.download_for_offline_outlined,
                      context.l10n.pick('下载全部', 'Download All'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: gutter - LekisSpacing.sm),
          sliver: SliverFixedExtentList.builder(
            itemExtent: TrackTile.extent,
            itemCount: showTracks ? tracks.length : 0,
            itemBuilder: (context, i) => TrackTile(
              track: tracks[i],
              onlinePlugin: pluginId != null,
              pluginId: pluginId,
              onTap: () =>
                  ref.read(playerActionsProvider).playRows(tracks, start: i),
            ),
          ),
        ),
        if (showAlbums && albums.isNotEmpty)
          SliverToBoxAdapter(
            child: ArtworkShelf(
              title: l10n.segAlbums,
              itemCount: albums.length,
              itemBuilder: (context, i) => AlbumCard(
                album: albums[i],
                onTap: () =>
                    Navigator.of(context)
                        .push(AlbumDetailPage.route(albums[i].id)),
              ),
            ),
          ),
        if (showArtists && artists.isNotEmpty)
          SliverToBoxAdapter(child: sectionTitle(l10n.segArtists)),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: gutter - LekisSpacing.sm),
          sliver: SliverList.builder(
            itemCount: showArtists ? artists.length : 0,
            itemBuilder: (context, i) {
              final a = artists[i];
              return ListTile(
                minTileHeight: LekisSizes.touchTargetMin + LekisSpacing.md,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LekisRadius.sm),
                ),
                leading: ArtistAvatar(name: a.name, artistId: a.id),
                title: Text(a.name),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () =>
                    Navigator.of(context).push(ArtistDetailPage.route(a.id)),
              );
            },
          ),
        ),
        if (canMore)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(gutter, LekisSpacing.lg, gutter, 0),
              child: Center(
                child: TextButton.icon(
                  onPressed: limit >= searchMaxLimit
                      ? null
                      : () => ref.read(searchLimitProvider.notifier).more(),
                  icon: const Icon(Icons.expand_more_rounded),
                  label: Text(
                    limit >= searchMaxLimit
                        ? l10n.pick(
                            '已显示前 $searchMaxLimit 个结果',
                            'Showing first $searchMaxLimit results',
                          )
                        : l10n.pick('显示更多结果', 'Show more results'),
                  ),
                ),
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

class _Hint extends StatelessWidget {
  const _Hint({
    required this.icon,
    required this.text,
    required this.message,
    this.actions = const [],
    this.mascot,
  });
  final IconData icon;

  /// Replaces the icon tile with a mascot (e.g. thinking for no results).
  final LekisMascotPose? mascot;
  final String text;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: pageGutterOf(context),
        vertical: 28,
      ),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mascot case final pose?)
              LekisMascot(pose: pose, size: 96)
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.lekisColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(LekisRadius.md),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(
                    icon,
                    size: 24,
                    color: context.lekisColors.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(text, style: theme.textTheme.titleLarge),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: context.lekisColors.onSurfaceVariant,
                    ),
                  ),
                  if (actions.isNotEmpty)
                    Wrap(spacing: LekisSpacing.sm, children: actions),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecentSearches extends StatelessWidget {
  const _RecentSearches({
    required this.queries,
    required this.onPick,
    required this.onRemove,
    required this.onClear,
  });

  final List<String> queries;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        pageGutterOf(context),
        16,
        pageGutterOf(context),
        scrollEndPadding(context),
      ),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _searchPaneWidth),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          l10n.pick('最近搜索', 'Recent searches'),
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: onClear,
                      child: Text(
                        l10n.pick('清空', 'Clear all'),
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                  ],
                ),
                for (final query in queries)
                  ListTile(
                    key: ValueKey(query),
                    contentPadding: const EdgeInsetsDirectional.only(start: 8),
                    minTileHeight: 48,
                    leading: Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: context.lekisColors.onSurfaceVariant,
                    ),
                    title: Text(
                      query,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                    onTap: () => onPick(query),
                    trailing: IconButton(
                      tooltip: l10n.pick('移除“$query”', 'Remove "$query"'),
                      onPressed: () => onRemove(query),
                      icon: const Icon(Icons.close_rounded, size: 16),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
