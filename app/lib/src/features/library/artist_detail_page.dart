import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/album_card.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/shelf.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/duration_text.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';

class ArtistDetailPage extends StatelessWidget {
  const ArtistDetailPage({super.key, required this.artistId});

  final int artistId;

  static Route<void> route(int artistId) => MaterialPageRoute<void>(
    settings: RouteSettings(name: '/artist/$artistId'),
    builder: (_) => ArtistDetailPage(artistId: artistId),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ArtistDetailView(artistId: artistId),
    );
  }
}

/// Artist header, albums shelf and songs. Embeddable as a secondary pane.
class ArtistDetailView extends ConsumerStatefulWidget {
  const ArtistDetailView({super.key, required this.artistId});

  final int artistId;

  /// Songs shown before the list expands.
  static const int _songPreview = 50;

  @override
  ConsumerState<ArtistDetailView> createState() => _ArtistDetailViewState();
}

class _ArtistDetailViewState extends ConsumerState<ArtistDetailView> {
  bool _showAllSongs = false;

  @override
  void didUpdateWidget(ArtistDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistId != widget.artistId) _showAllSongs = false;
  }

  @override
  Widget build(BuildContext context) {
    final artistId = widget.artistId;
    final artist = ref.watch(artistProvider(artistId));
    final albumsAsync = ref.watch(artistAlbumsProvider(artistId));
    final tracksAsync = ref.watch(artistTracksProvider(artistId));
    final albums = albumsAsync.value ?? const <AlbumDto>[];
    final tracks = tracksAsync.value ?? const <TrackRowDto>[];
    final totalDuration = ref.watch(artistTotalDurationProvider(artistId));
    final gutter = pageGutterOf(context);
    final theme = Theme.of(context);
    final actions = ref.read(playerActionsProvider);

    return artist.whenSkeleton(
      skeleton: const _ArtistSkeleton(),
      // Albums and songs arrive with the header instead of popping in.
      waitFor: [
        albumsAsync,
        tracksAsync,
      ].any((a) => !a.hasValue && !a.hasError),
      error: (e, _) => LoadErrorView(
        error: e,
        onRetry: () => ref.invalidate(artistProvider(artistId)),
      ),
      data: (artist) {
        final canExpand = tracks.length > ArtistDetailView._songPreview;
        final shown = canExpand && !_showAllSongs
            ? tracks.sublist(0, ArtistDetailView._songPreview)
            : tracks;
        final meta = tracks.isEmpty
            ? null
            : [
                context.l10n.arb.librarySongs2(tracks.length),
                if (totalDuration != null && totalDuration.inSeconds > 0)
                  formatTotalDuration(totalDuration),
              ].join(' · ');
        final density = ref.watch(listDensityProvider);
        final tileExtent = TrackTile.extentFor(context, density: density);
        return CustomScrollView(
          key: PageStorageKey('artist-$artistId'),
          slivers: [
            SliverToBoxAdapter(
              child: _ArtistHeader(
                artistId: artist.id,
                gutter: gutter,
                name: artist.name,
                meta: meta,
                trackIds: [for (final track in tracks) track.id],
                onPlay: tracks.isEmpty
                    ? null
                    : () => actions.playRows(tracks),
                onShuffle: tracks.isEmpty
                    ? null
                    : () => actions.playRows(tracks, shuffle: true),
                onCopy: tracks.isEmpty
                    ? null
                    : () => copyTrackListAsText(context, tracks),
              ),
            ),
            if (albums.isNotEmpty)
              SliverToBoxAdapter(
                child: ArtworkShelf(
                  title: context.l10n.arb.libraryAlbums,
                  itemCount: albums.length,
                  itemBuilder: (context, i) {
                    final tag = AlbumHeroTag(albums[i].id, 'artist-$artistId');
                    return AlbumCard(
                      album: albums[i],
                      heroTag: tag,
                      onTap: () => Navigator.of(context).push(
                        AlbumDetailPage.route(
                          albums[i].id,
                          heroTag: tag,
                          initialAlbum: albums[i],
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (shown.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  LekisSpacing.xl,
                  gutter,
                  LekisSpacing.sm,
                ),
                sliver: SliverToBoxAdapter(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: LekisSpacing.sm,
                    runSpacing: LekisSpacing.xs,
                    children: [
                      Text(
                        context.l10n.arb.librarySongs3,
                        style: theme.textTheme.titleLarge,
                      ),
                      if (canExpand)
                        TextButton(
                          key: const ValueKey('artist-songs-toggle'),
                          onPressed: () =>
                              setState(() => _showAllSongs = !_showAllSongs),
                          child: Text(
                            _showAllSongs
                                ? context.l10n.arb.libraryShowLess
                                : context.l10n.arb.libraryShowAllSongs(
                                    tracks.length,
                                  ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: gutter - LekisSpacing.sm,
              ),
              sliver: SliverFixedExtentList.builder(
                itemExtent: tileExtent,
                itemCount: shown.length,
                itemBuilder: (context, i) => TrackTile(
                  track: shown[i],
                  density: density,
                  extentOverride: tileExtent,
                  onTap: () => actions.playRows(tracks, start: i),
                ),
              ),
            ),
            if (canExpand && !_showAllSongs)
              SliverToBoxAdapter(
                child: Center(
                  child: TextButton.icon(
                    key: const ValueKey('artist-songs-show-all'),
                    onPressed: () => setState(() => _showAllSongs = true),
                    icon: const Icon(Icons.expand_more_rounded),
                    label: Text(
                      context.l10n.arb.libraryShowAllSongs(tracks.length),
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.only(bottom: scrollEndPadding(context)),
            ),
          ],
        );
      },
    );
  }
}

/// Loading layout of [ArtistDetailView]: header, an albums shelf, songs.
class _ArtistSkeleton extends StatelessWidget {
  const _ArtistSkeleton();

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutterOf(context);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return LayoutBuilder(
      builder: (context, constraints) {
        final row = landscape || constraints.maxWidth >= _ArtistHeader._rowFrom;
        final avatar = row
            ? _ArtistHeader._compactAvatar
            : LekisSizes.gridArtworkMin;
        final name = LekisSkeleton.line(
          width: LekisSizes.gridArtworkMin,
          height: LekisSpacing.xl,
        );
        const buttons = LekisSkeleton(
          width: LekisSizes.gridArtworkMin * 1.4,
          height: LekisSizes.buttonHeight,
          radius: LekisRadius.button,
        );
        final header = row
            ? Row(
                children: [
                  LekisSkeleton.circle(size: avatar),
                  const SizedBox(width: LekisSpacing.xl),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      name,
                      const SizedBox(height: LekisSpacing.md),
                      buttons,
                    ],
                  ),
                ],
              )
            : Column(
                children: [
                  LekisSkeleton.circle(size: avatar),
                  const SizedBox(height: LekisSpacing.lg),
                  name,
                  const SizedBox(height: LekisSpacing.lg),
                  buttons,
                ],
              );
        return SkeletonTrackListView(
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  LekisSpacing.lg,
                  gutter,
                  0,
                ),
                child: header,
              ),
              const SkeletonShelf(titleWidth: 56),
              const SizedBox(height: LekisSpacing.xl),
            ],
          ),
        );
      },
    );
  }
}

/// Avatar, name and play / shuffle.
///
/// Narrow portrait windows keep the centred stack; anything wider or in
/// landscape puts a smaller avatar on the left so the albums shelf below
/// stays on the first screen.
class _ArtistHeader extends ConsumerWidget {
  const _ArtistHeader({
    required this.artistId,
    required this.gutter,
    required this.name,
    this.meta,
    required this.trackIds,
    required this.onPlay,
    required this.onShuffle,
    this.onCopy,
  });

  final int artistId;
  final double gutter;
  final String name;
  final String? meta;
  final List<int> trackIds;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final VoidCallback? onCopy;

  /// Avatar side in the side-by-side layout.
  static const double _compactAvatar = LekisSizes.gridArtworkMin * 0.75;

  /// Panes at least this wide use the side-by-side layout.
  static const double _rowFrom = LekisSizes.gridArtworkMin * 3.5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = context.lekisColors;
    final palette = ref.watch(
      artistArtworkProvider(artistId).select((a) => a.value?.palette),
    );
    final ambient = palette != null
        ? Color(0xFF000000 | (palette.primary & 0xFFFFFF))
        : colors.accent;
    final bg = theme.scaffoldBackgroundColor;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    Widget framedAvatar(double size) => DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: ambient.withValues(alpha: isDark ? 0.24 : 0.14),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.16 : 0.70),
            width: 1.5,
          ),
        ),
        child: ArtistAvatar(name: name, artistId: artistId, size: size),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.74, 1.0],
          colors: [
            Color.alphaBlend(
              ambient.withValues(alpha: isDark ? 0.15 : 0.085),
              bg,
            ),
            Color.alphaBlend(
              ambient.withValues(alpha: isDark ? 0.035 : 0.02),
              bg,
            ),
            bg,
          ],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          gutter,
          LekisSpacing.lg,
          gutter,
          LekisSpacing.md,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final row = landscape || constraints.maxWidth >= _rowFrom;
            final title = Semantics(
              header: true,
              child: Text(
                name,
                textAlign: row ? TextAlign.start : TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                ),
              ),
            );
            final metaText = meta == null
                ? null
                : Text(
                    meta!,
                    textAlign: row ? TextAlign.start : TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  );
            final buttons = Wrap(
              alignment: row ? WrapAlignment.start : WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                PlayShuffleButtons(onPlay: onPlay, onShuffle: onShuffle),
                if (trackIds.isNotEmpty)
                  BatchDownloadButton(
                    trackIds: trackIds,
                    tooltip: context.l10n.arb.libraryDownloadAllSongs,
                  ),
                if (onCopy != null)
                  IconButton(
                    tooltip: context.l10n.arb.playlistCopyTrackList,
                    onPressed: onCopy,
                    icon: const Icon(Icons.content_copy_rounded),
                  ),
              ],
            );
            if (!row) {
              return Column(
                children: [
                  framedAvatar(LekisSizes.gridArtworkMin),
                  const SizedBox(height: LekisSpacing.lg),
                  title,
                  if (metaText != null) ...[
                    const SizedBox(height: LekisSpacing.xxs),
                    metaText,
                  ],
                  const SizedBox(height: LekisSpacing.lg),
                  buttons,
                ],
              );
            }
            return Row(
              children: [
                framedAvatar(_compactAvatar),
                const SizedBox(width: LekisSpacing.xl),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      title,
                      if (metaText != null) ...[
                        const SizedBox(height: LekisSpacing.xxs),
                        metaText,
                      ],
                      const SizedBox(height: LekisSpacing.md),
                      buttons,
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
