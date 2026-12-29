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
      SettingsChoice('', l10n.arb.navLibrary),
      if (source != null && selected == null)
        SettingsChoice(source!, l10n.arb.searchSourceUnavailable),
      for (final plugin in sources) SettingsChoice(plugin.id, plugin.name),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final maxWidth = bounds.maxWidth.clamp(0.0, 208.0);
          final scope = l10n.arb.searchIn;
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
                          : selected?.name ?? l10n.arb.searchSourceUnavailable,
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
                    l10n.arb.searchOnlineAlbumCatalogue,
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              if (selected != null &&
                  (selected.compatibility == 'mygo' ||
                      selected.runtime == 'rule'))
                TextButton.icon(
                  icon: const Icon(Icons.folder_outlined, size: 18),
                  label: Text(
                    l10n.arb.searchBrowseSource,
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

    final density = ref.watch(listDensityProvider);
    final tileExtent = TrackTile.extentFor(context, density: density);
    final colors = context.lekisColors;

    Widget sectionTitle(
      String t, {
      int? count,
      List<Widget> actions = const [],
    }) => Padding(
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
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      t,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: LekisSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LekisSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceVariant,
                        borderRadius: BorderRadius.circular(LekisRadius.pill),
                      ),
                      child: Text(
                        '$count',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          fontFeatures: LekisText.tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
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
                    label: l10n.arb.podcastAllGenres,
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
              count: tracks.length,
              actions: [
                IconButton(
                  tooltip: l10n.arb.homePlayAll,
                  onPressed: () =>
                      ref.read(playerActionsProvider).playRows(tracks),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
                IconButton(
                  tooltip: l10n.arb.searchShuffleAll,
                  onPressed: () => ref
                      .read(playerActionsProvider)
                      .playRows(tracks, shuffle: true),
                  icon: const Icon(Icons.shuffle_rounded),
                ),
                LekisActionMenuButton<String>(
                  title: context.l10n.arb.podcastSearchResults,
                  tooltip: l10n.arb.libraryMoreActions,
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
                                '${l10n.arb.searchResultsTitle} $stamp',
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
                                  l10n.arb.libraryNoTracksAvailableToDownload,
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
                      context.l10n.arb.playlistSaveAsPlaylist,
                    ),
                    LekisMenuAction(
                      'download',
                      Icons.download_for_offline_outlined,
                      context.l10n.arb.downloadsDownloadAll,
                    ),
                  ],
                ),
              ],
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: gutter - LekisSpacing.sm),
          sliver: SliverFixedExtentList.builder(
            itemExtent: tileExtent,
            itemCount: showTracks ? tracks.length : 0,
            itemBuilder: (context, i) => TrackTile(
              track: tracks[i],
              density: density,
              extentOverride: tileExtent,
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
          SliverToBoxAdapter(
            child: sectionTitle(l10n.segArtists, count: artists.length),
          ),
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
                        ? l10n.arb.searchShowingFirstResults(searchMaxLimit)
                        : l10n.arb.searchShowMoreResults,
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
    final colors = context.lekisColors;
    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: pageGutterOf(context),
        vertical: 24,
      ),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _searchPaneWidth),
            child: Container(
              padding: const EdgeInsets.all(LekisSpacing.lg),
              decoration: BoxDecoration(
                color: colors.surfaceElevated.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(LekisRadius.md),
                border: Border.all(
                  color: colors.outline.withValues(alpha: 0.55),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (mascot case final pose?)
                    LekisMascot(pose: pose, size: 88)
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.accentSoft.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(LekisRadius.md),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Icon(icon, size: 24, color: colors.accent),
                      ),
                    ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            text,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          message,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (actions.isNotEmpty) ...[
                          const SizedBox(height: LekisSpacing.xs),
                          Wrap(spacing: LekisSpacing.sm, children: actions),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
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
    final colors = context.lekisColors;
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          l10n.arb.searchRecentSearches,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: onClear,
                      child: Text(
                        l10n.arb.searchClearAll,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LekisSpacing.xs),
                Material(
                  color: colors.surfaceElevated,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LekisRadius.md),
                    side: BorderSide(
                      color: colors.outline.withValues(alpha: 0.65),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < queries.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: LekisSpacing.xl + LekisSpacing.md,
                            color: colors.outline.withValues(alpha: 0.45),
                          ),
                        ListTile(
                          key: ValueKey(queries[i]),
                          hoverColor: colors.accentSoft.withValues(alpha: 0.32),
                          contentPadding: const EdgeInsetsDirectional.only(
                            start: LekisSpacing.md,
                            end: LekisSpacing.xs,
                          ),
                          minTileHeight: 48,
                          leading: Icon(
                            Icons.history_rounded,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                          title: Text(
                            queries[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge,
                          ),
                          onTap: () => onPick(queries[i]),
                          trailing: IconButton(
                            tooltip: l10n.arb.searchRemove(queries[i]),
                            onPressed: () => onRemove(queries[i]),
                            icon: const Icon(Icons.close_rounded, size: 16),
                          ),
                        ),
                      ],
                    ],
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
