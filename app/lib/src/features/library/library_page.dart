import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/composers_decades_page.dart';
import 'package:lekis/src/features/library/cover_flow_page.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/scoped_library_view.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/search/search_page.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(effectiveLibrarySourceProvider);
    final segment = ref.watch(librarySegmentProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LibraryHeader(),
            Expanded(
              child: ScopedLibraryView(
                key: ValueKey((source, segment)),
                scope: source,
                segment: segment,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LibraryHeader extends ConsumerWidget {
  const LibraryHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(effectiveLibrarySourceProvider);
    final plugins = ref.watch(librarySourcePluginsProvider);
    final segment = ref.watch(librarySegmentProvider);
    final l10n = context.l10n;
    final labels = <LibraryScope, String>{
      const LibraryScope.local(): l10n.arb.libraryLocalLibrary,
      const LibraryScope.nas(): 'NAS',
      for (final plugin in plugins) LibraryScope.plugin(plugin.id): plugin.name,
    };
    final categories = {
      LibrarySegment.albums: l10n.segAlbums,
      LibrarySegment.artists: l10n.segArtists,
      LibrarySegment.songs: l10n.segSongs,
      LibrarySegment.genres: l10n.segGenres,
      LibrarySegment.playlists: l10n.segPlaylists,
      LibrarySegment.liked: l10n.segLiked,
      LibrarySegment.folders: l10n.segFolders,
    };
    final titleStyle = LekisText.pageTitleStyle(context);
    final title = _SourceTitle(
      scope: source,
      labels: labels,
      style: titleStyle,
      onSelected: (scope) {
        if (scope.pluginId != null &&
            !ref
                .read(librarySourcePluginsProvider)
                .any((plugin) => plugin.id == scope.pluginId)) {
          return;
        }
        ref.read(librarySourceProvider.notifier).set(scope);
      },
    );
    final pluginId = source.pluginId;
    final tools = Row(
      key: const ValueKey('library-header-actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pluginId != null)
          IconButton(
            tooltip: l10n.arb.librarySearchOnlineMusic,
            icon: const Icon(Icons.search_rounded),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (context) => Scaffold(
                  appBar: AppBar(title: Text(labels[source] ?? pluginId)),
                  body: SearchPage(pluginId: pluginId),
                ),
              ),
            ),
          ),
        if (segment == LibrarySegment.albums || segment == LibrarySegment.songs)
          _SortMenu(albums: segment == LibrarySegment.albums),
        if (segment == LibrarySegment.albums) const _AlbumViewModeMenu(),
        if (segment == LibrarySegment.albums)
          IconButton(
            tooltip: l10n.coverFlow,
            icon: const Icon(Icons.view_carousel_rounded),
            onPressed: () =>
                Navigator.of(context).push(CoverFlowPage.route(scope: source)),
          ),
        if (pluginId == null && segment != LibrarySegment.albums)
          IconButton(
            key: const ValueKey('library-composers-decades'),
            tooltip: l10n.arb.libraryComposersDecades,
            icon: const Icon(Icons.history_edu_rounded),
            onPressed: () =>
                Navigator.of(context).push(ComposersDecadesPage.route()),
          ),
      ],
    );
    void select(LibrarySegment segment) =>
        ref.read(librarySegmentProvider.notifier).set(segment);

    final gutter = pageGutterOf(context);
    return Padding(
      padding: const EdgeInsets.only(
        top: LekisSpacing.lg,
        bottom: LekisSpacing.md,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          double widthOf(String label, TextStyle? style) {
            final painter = TextPainter(
              text: TextSpan(text: label, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final width = painter.width;
            painter.dispose();
            return width;
          }

          final theme = Theme.of(context);
          final categoryStyle =
              theme.segmentedButtonTheme.style?.textStyle?.resolve({
                WidgetState.selected,
              }) ??
              theme.textTheme.labelLarge;
          final categoryWidth =
              categories.values.fold<double>(
                0,
                (sum, label) =>
                    sum + widthOf(label, categoryStyle) + 2 * LekisSpacing.sm,
              ) +
              LekisSpacing.md;
          final available = constraints.maxWidth - 2 * gutter;
          final displayedTitle =
              labels[source] ?? source.pluginId ?? l10n.navLibrary;
          final titleWidth =
              widthOf(displayedTitle, titleStyle) + kMinInteractiveDimension;
          final toolsWidth = tools.children.length * kMinInteractiveDimension;
          if (available >=
              titleWidth + categoryWidth + toolsWidth + 2 * LekisSpacing.lg) {
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: title,
                    ),
                  ),
                  const SizedBox(width: LekisSpacing.lg),
                  LekisSegmentedControl<LibrarySegment>(
                    key: const ValueKey('library-segments'),
                    segments: [
                      for (final entry in categories.entries)
                        LekisSegmentItem(value: entry.key, label: entry.value),
                    ],
                    selected: segment,
                    onSelected: select,
                  ),
                  const SizedBox(width: LekisSpacing.sm),
                  tools,
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [title, tools],
                ),
              ),
              const SizedBox(height: LekisSpacing.md),
              _CategoryStrip(
                key: const ValueKey('library-category-select'),
                categories: categories,
                selected: segment,
                gutter: gutter,
                onSelected: select,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SourceTitle extends StatelessWidget {
  const _SourceTitle({
    required this.scope,
    required this.labels,
    required this.style,
    required this.onSelected,
  });

  final LibraryScope scope;
  final Map<LibraryScope, String> labels;
  final TextStyle? style;
  final ValueChanged<LibraryScope> onSelected;

  @override
  Widget build(BuildContext context) {
    final tooltip = context.l10n.arb.librarySwitchLibrarySource;
    final current = labels[scope] ?? scope.pluginId ?? '';
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            current,
            key: const ValueKey('library-title'),
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const Icon(Icons.expand_more_rounded),
      ],
    );
    return Semantics(
      key: const ValueKey('library-source-select'),
      header: true,
      child: LekisActionMenuButton<LibraryScope>(
        title: tooltip,
        tooltip: tooltip,
        onSelected: onSelected,
        actions: () => [
          for (final entry in labels.entries)
            LekisMenuAction(
              entry.key,
              switch (entry.key.kind) {
                LibraryScopeKind.local => Icons.library_music_outlined,
                LibraryScopeKind.nas => Icons.dns_outlined,
                LibraryScopeKind.plugin => Icons.extension_outlined,
              },
              entry.value,
              selected: entry.key == scope,
            ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: title,
        ),
      ),
    );
  }
}

class _CategoryStrip extends StatefulWidget {
  const _CategoryStrip({
    super.key,
    required this.categories,
    required this.selected,
    required this.gutter,
    required this.onSelected,
  });

  final Map<LibrarySegment, String> categories;
  final LibrarySegment selected;
  final double gutter;
  final ValueChanged<LibrarySegment> onSelected;

  @override
  State<_CategoryStrip> createState() => _CategoryStripState();
}

class _CategoryStripState extends State<_CategoryStrip> {
  final _keys = {
    for (final segment in LibrarySegment.values) segment: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(false));
  }

  @override
  void didUpdateWidget(_CategoryStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(true));
    }
  }

  void _reveal(bool animate) {
    final chip = _keys[widget.selected]?.currentContext;
    if (!mounted || chip == null || !chip.mounted) return;
    Scrollable.ensureVisible(
      chip,
      alignment: 0.5,
      duration: animate && !MediaQuery.disableAnimationsOf(context)
          ? LekisMotion.fast
          : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.arb.libraryCategory,
    container: true,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(
        dragDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        },
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: widget.gutter),
        child: Row(
          children: [
            for (final (index, entry) in widget.categories.entries.indexed) ...[
              if (index > 0) const SizedBox(width: LekisSpacing.sm),
              LekisChoiceChip(
                key: _keys[entry.key],
                label: entry.value,
                selected: entry.key == widget.selected,
                onSelected: (_) => widget.onSelected(entry.key),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _AlbumViewModeMenu extends ConsumerWidget {
  const _AlbumViewModeMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(albumViewModeProvider);
    final l10n = context.l10n;
    String label(AlbumViewMode mode) => switch (mode) {
      AlbumViewMode.grid => l10n.arb.libraryStandardGrid,
      AlbumViewMode.compactGrid => l10n.arb.libraryCompactGrid,
      AlbumViewMode.list => l10n.arb.libraryCompactList,
    };
    IconData iconOf(AlbumViewMode mode) => switch (mode) {
      AlbumViewMode.grid => Icons.grid_view_rounded,
      AlbumViewMode.compactGrid => Icons.apps_rounded,
      AlbumViewMode.list => Icons.view_list_rounded,
    };
    return LekisActionMenuButton<AlbumViewMode>(
      key: const ValueKey('library-album-view-mode'),
      title: l10n.arb.libraryDisplayMode,
      tooltip: l10n.arb.libraryView(label(current)),
      icon: iconOf(current),
      onSelected: (mode) => ref.read(albumViewModeProvider.notifier).set(mode),
      actions: () => [
        for (final mode in AlbumViewMode.values)
          LekisMenuAction(
            mode,
            iconOf(mode),
            label(mode),
            selected: mode == current,
          ),
      ],
    );
  }
}

class _SortMenu extends ConsumerWidget {
  const _SortMenu({required this.albums});
  final bool albums;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = albums ? albumSortProvider : songSortProvider;
    final current = ref.watch(provider);
    final l10n = context.l10n;
    String label(TrackSortDto sort) => switch (sort) {
      TrackSortDto.title => l10n.arb.enrichTagTitle,
      TrackSortDto.artist => l10n.arb.cmdPaletteArtist,
      TrackSortDto.album => l10n.arb.enrichTagAlbum,
      TrackSortDto.recentlyAdded => l10n.arb.libraryRecentlyAdded,
      TrackSortDto.mostPlayed => l10n.arb.libraryMostPlayed,
      TrackSortDto.releaseYear => l10n.arb.librarySortReleaseYear,
      TrackSortDto.fileModified => l10n.arb.librarySortFileModified,
    };
    final options = albums
        ? const [
            TrackSortDto.title,
            TrackSortDto.artist,
            TrackSortDto.recentlyAdded,
            TrackSortDto.releaseYear,
            TrackSortDto.fileModified,
          ]
        : TrackSortDto.values;
    return LekisActionMenuButton<TrackSortDto>(
      title: l10n.arb.playlistSort,
      tooltip: l10n.arb.librarySort(label(current)),
      icon: Icons.sort_rounded,
      onSelected: (value) => ref.read(provider.notifier).set(value),
      actions: () => [
        for (final sort in options)
          LekisMenuAction(
            sort,
            switch (sort) {
              TrackSortDto.title => Icons.title_rounded,
              TrackSortDto.artist => Icons.person_outline_rounded,
              TrackSortDto.album => Icons.album_outlined,
              TrackSortDto.recentlyAdded => Icons.schedule_rounded,
              TrackSortDto.mostPlayed => Icons.play_circle_outline_rounded,
              TrackSortDto.releaseYear => Icons.calendar_today_outlined,
              TrackSortDto.fileModified => Icons.update_rounded,
            },
            label(sort),
            selected: sort == current,
          ),
      ],
    );
  }
}
