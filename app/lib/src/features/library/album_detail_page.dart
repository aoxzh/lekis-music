import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/enrich/enrich_actions.dart';
import 'package:lekis/src/features/library/artwork_actions.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/music_export_dialog.dart';
import 'package:lekis/src/features/library/widgets/album_card.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/shelf.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/duration_text.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:lekis/src/widgets/route_entrance.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

/// Album detail as its own page (compact windows).
class AlbumDetailPage extends StatelessWidget {
  const AlbumDetailPage({
    super.key,
    required this.albumId,
    this.heroTag,
    this.initialAlbum,
  });

  final int albumId;

  /// Tag of the cover this page was opened from ([AlbumCard.heroTag]).
  final Object? heroTag;

  /// What the opener already knows, shown while the full album loads (so
  /// the header – and the cover flight into it – is there on frame one).
  final AlbumDto? initialAlbum;

  static Route<void> route(
    int albumId, {
    Object? heroTag,
    AlbumDto? initialAlbum,
  }) => MaterialPageRoute<void>(
    settings: RouteSettings(name: '/album/$albumId'),
    // Live page during the transition, so the header and track list can
    // settle in behind the cover flight (RouteEntrance).
    allowSnapshotting: false,
    builder: (_) => AlbumDetailPage(
      albumId: albumId,
      heroTag: heroTag,
      initialAlbum: initialAlbum,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: AlbumDetailView(
        albumId: albumId,
        heroTag: heroTag,
        initialAlbum: initialAlbum,
      ),
    );
  }
}

/// Album detail body; embeddable as the secondary pane on wide windows.
class AlbumDetailView extends ConsumerWidget {
  const AlbumDetailView({
    super.key,
    required this.albumId,
    this.heroTag,
    this.initialAlbum,
  });

  final int albumId;
  final Object? heroTag;
  final AlbumDto? initialAlbum;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(albumProvider(albumId));
    final tracks = ref.watch(albumTracksProvider(albumId));
    final gutter = pageGutterOf(context);
    final totalDuration = ref.watch(albumTotalDurationProvider(albumId));
    final artists = ref.watch(albumArtistsProvider(albumId)).value;
    final artist = (artists == null || artists.isEmpty) ? null : artists.first;
    final moreAlbums = artist == null
        ? const <AlbumDto>[]
        : (ref.watch(artistAlbumsProvider(artist.id)).value ??
                  const <AlbumDto>[])
              .where((album) => album.id != albumId)
              .toList(growable: false);

    final shown = loaded.value ?? initialAlbum;
    if (shown == null) {
      return loaded.hasError
          ? LoadErrorView(
              error: loaded.error!,
              onRetry: () => ref.invalidate(albumProvider(albumId)),
            )
          : const LekisDelayedSkeleton(
              child: SkeletonTrackListView(
                top: LekisSpacing.lg,
                numbered: true,
              ),
            );
    }

    return Builder(
      builder: (context) {
        final album = shown;
        final rows = tracks.value ?? const <TrackRowDto>[];
        final actions = ref.read(playerActionsProvider);
        final density = ref.watch(listDensityProvider);
        final tileExtent = TrackTile.extentFor(context, density: density);
        return CustomScrollView(
          key: PageStorageKey('album-$albumId'),
          slivers: [
            SliverToBoxAdapter(
              child: _AlbumHeader(
                album: album,
                gutter: gutter,
                heroTag: heroTag,
                totalDuration: totalDuration,
                trackIds: [for (final row in rows) row.id],
                downloadableTrackIds: [
                  for (final row in rows)
                    if (!row.isLocal) row.id,
                ],
                onPlay: rows.isEmpty ? null : () => actions.playRows(rows),
                onShuffle: rows.isEmpty
                    ? null
                    : () => actions.playRows(rows, shuffle: true),
                onCopy: rows.isEmpty
                    ? null
                    : () => copyTrackListAsText(context, rows),
              ),
            ),
            if (tracks.isLoading && rows.isEmpty)
              SliverToBoxAdapter(
                child: LekisDelayedSkeleton(
                  child: SkeletonTrackList(
                    numbered: true,
                    padding: EdgeInsets.symmetric(
                      horizontal: gutter - LekisSpacing.sm,
                    ),
                  ),
                ),
              ),
            if (tracks.hasError)
              SliverToBoxAdapter(
                child: LoadErrorView(
                  error: tracks.error!,
                  onRetry: () => ref.invalidate(albumTracksProvider(albumId)),
                ),
              ),
            RouteEntrance.sliver(
              order: 2,
              sliver: SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: gutter - LekisSpacing.sm,
                ),
                sliver: SliverFixedExtentList.builder(
                  itemExtent: tileExtent,
                  itemCount: rows.length,
                  itemBuilder: (context, i) => TrackTile(
                    track: rows[i],
                    leadingNumber: i + 1,
                    density: density,
                    extentOverride: tileExtent,
                    onTap: () => actions.playRows(rows, start: i),
                  ),
                ),
              ),
            ),
            if (artist != null && moreAlbums.isNotEmpty)
              SliverToBoxAdapter(
                child: ArtworkShelf(
                  title: context.l10n.arb.libraryMoreBy(artist.name),
                  itemCount: moreAlbums.length,
                  itemBuilder: (context, i) {
                    final item = moreAlbums[i];
                    final tag = AlbumHeroTag(item.id, 'album-more-$albumId');
                    return AlbumCard(
                      album: item,
                      heroTag: tag,
                      onTap: () => Navigator.of(context).push(
                        AlbumDetailPage.route(
                          item.id,
                          heroTag: tag,
                          initialAlbum: item,
                        ),
                      ),
                    );
                  },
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

class _AlbumHeader extends ConsumerWidget {
  const _AlbumHeader({
    required this.album,
    required this.gutter,
    required this.heroTag,
    this.totalDuration,
    required this.trackIds,
    required this.downloadableTrackIds,
    required this.onPlay,
    required this.onShuffle,
    this.onCopy,
  });

  final AlbumDto album;
  final double gutter;
  final Object? heroTag;
  final Duration? totalDuration;
  final List<int> trackIds;
  final List<int> downloadableTrackIds;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = context.lekisColors;
    final artists = ref.watch(albumArtistsProvider(album.id)).value;
    final palette = ref.watch(
      albumArtworkProvider(album.id).select((a) => a.value?.palette),
    );
    final ambient = palette != null
        ? Color(0xFF000000 | (palette.primary & 0xFFFFFF))
        : colors.accent;
    final bg = theme.scaffoldBackgroundColor;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.72, 1.0],
          colors: [
            Color.alphaBlend(
              ambient.withValues(alpha: isDark ? 0.16 : 0.09),
              bg,
            ),
            Color.alphaBlend(
              ambient.withValues(alpha: isDark ? 0.04 : 0.025),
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
          LekisSpacing.xl,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= LekisSizes.gridArtworkMin * 3.5;
            final artSize = wide
                ? LekisSizes.gridArtworkMin * 1.5
                : (constraints.maxWidth * 0.66).clamp(
                    LekisSizes.gridArtworkMin,
                    LekisSizes.gridArtworkMin * 2,
                  );
            final align = wide
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center;
            final textAlign = wide ? TextAlign.start : TextAlign.center;
            final meta = [
              if (album.year != null) '${album.year}',
              context.l10n.arb.librarySongs(album.trackCount),
              if (totalDuration != null && totalDuration!.inSeconds > 0)
                formatTotalDuration(totalDuration!),
            ].join(' · ');

            final canOpenArtist = artists != null && artists.isNotEmpty;
            final artistLink = InkWell(
              borderRadius: BorderRadius.circular(LekisRadius.xs),
              hoverColor: colors.accentSoft.withValues(alpha: 0.45),
              onTap: !canOpenArtist
                  ? null
                  : () =>
                        Navigator.of(context)
                            .push(ArtistDetailPage.route(artists.first.id)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        album.artistLine,
                        textAlign: textAlign,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.accent,
                        ),
                      ),
                    ),
                    if (canOpenArtist) ...[
                      const SizedBox(width: LekisSpacing.xxs),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: colors.accent.withValues(alpha: 0.8),
                      ),
                    ],
                  ],
                ),
              ),
            );

            final info = Column(
              crossAxisAlignment: align,
              mainAxisSize: MainAxisSize.min,
              children: [
                RouteEntrance(
                  child: Column(
                    crossAxisAlignment: align,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          album.title,
                          textAlign: textAlign,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.25,
                          ),
                        ),
                      ),
                      const SizedBox(height: LekisSpacing.xs),
                      artistLink,
                      const SizedBox(height: LekisSpacing.xs),
                      Text(
                        meta,
                        textAlign: textAlign,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: LekisText.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: LekisSpacing.lg),
                RouteEntrance(
                  order: 1,
                  child: PlayShuffleButtons(
                    onPlay: onPlay,
                    onShuffle: onShuffle,
                    alignment: wide
                        ? WrapAlignment.start
                        : WrapAlignment.center,
                    queueTrackIds: trackIds,
                    onEnrich: trackIds.isEmpty
                        ? null
                        : () => enrichTracksFlow(context, trackIds),
                    onChangeArtwork: () => changeArtworkFlow(
                      context,
                      trackIds: trackIds,
                      albumId: album.id.toInt(),
                    ),
                    menuTitle: album.title,
                    menuSubtitle: meta,
                    moreActions: [
                      LekisMenuAction(
                        () => showMusicExport(context, albumId: album.id),
                        Icons.drive_file_move_outline,
                        context.l10n.arb.libraryExportAlbum,
                        startsGroup: true,
                      ),
                      if (onCopy != null)
                        LekisMenuAction(
                          onCopy!,
                          Icons.content_copy_rounded,
                          context.l10n.arb.playlistCopyTrackList,
                        ),
                    ],
                    trailing: [
                      if (downloadableTrackIds.isNotEmpty)
                        BatchDownloadButton(
                          trackIds: downloadableTrackIds,
                          tooltip: context.l10n.arb.libraryDownloadAlbum,
                        ),
                    ],
                  ),
                ),
              ],
            );

            final artRadius = LekisRadius.artworkFor(artSize);
            final art = DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(artRadius),
                border: Border.all(
                  color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.65),
                ),
              ),
              child: SizedBox.square(
                dimension: artSize,
                child: AlbumArtHero(
                  album: album,
                  tag: heroTag,
                  elevation: 8,
                  landing: true,
                ),
              ),
            );

            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  art,
                  const SizedBox(width: LekisSpacing.xl),
                  Expanded(child: info),
                ],
              );
            }
            return Column(
              children: [
                art,
                const SizedBox(height: LekisSpacing.lg),
                info,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "Play" + "Shuffle" pair used on album / artist / genre headers.
class PlayShuffleButtons extends StatelessWidget {
  const PlayShuffleButtons({
    super.key,
    required this.onPlay,
    required this.onShuffle,
    this.queueTrackIds = const [],
    this.onEnrich,
    this.onChangeArtwork,
    this.menuTitle,
    this.menuSubtitle,
    this.moreActions = const [],
    this.alignment = WrapAlignment.center,
    this.trailing = const [],
  });

  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  /// 非空时多一个"更多"按钮：整组下一首播放 / 加入播放队列。
  final List<int> queueTrackIds;

  /// 非空时"更多"菜单里多一项"补全封面和歌词"。
  final VoidCallback? onEnrich;

  /// 非空时"更多"菜单里多一项"更换封面…"。
  final VoidCallback? onChangeArtwork;

  final String? menuTitle;
  final String? menuSubtitle;
  final List<LekisMenuAction<VoidCallback>> moreActions;

  final WrapAlignment alignment;

  /// 放在同一行末尾的其他按钮（比如下载）。
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Wrap(
      spacing: LekisSpacing.sm,
      runSpacing: LekisSpacing.sm,
      alignment: alignment,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: onPlay,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(context.l10n.arb.actionPlay),
        ),
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            side: BorderSide(
              color: colors.accent.withValues(alpha: isDark ? 0.30 : 0.22),
            ),
          ),
          onPressed: onShuffle,
          icon: const Icon(Icons.shuffle_rounded),
          label: Text(context.l10n.arb.playlistShufflePlay),
        ),
        if (queueTrackIds.isNotEmpty || moreActions.isNotEmpty)
          LekisActionMenuButton<VoidCallback>(
            title: menuTitle ?? context.l10n.arb.libraryMoreActions,
            subtitle: menuSubtitle,
            key: const ValueKey('play-shuffle.queue-menu'),
            tooltip: context.l10n.arb.libraryMoreActions,
            onSelected: (run) => run(),
            actions: () => [
              if (queueTrackIds.isNotEmpty) ...[
                LekisMenuAction(
                  () => queueTracks(
                    context,
                    queueTrackIds,
                    where: QueuePlacement.next,
                  ),
                  Icons.queue_play_next_rounded,
                  QueueStrings.playNext,
                ),
                LekisMenuAction(
                  () => queueTracks(
                    context,
                    queueTrackIds,
                    where: QueuePlacement.end,
                  ),
                  Icons.add_to_queue_rounded,
                  QueueStrings.addToQueue,
                ),
              ],
              if (onEnrich != null)
                LekisMenuAction(
                  onEnrich!,
                  Icons.auto_fix_high_rounded,
                  EnrichActionStrings.action,
                  startsGroup: true,
                ),
              if (onChangeArtwork != null)
                LekisMenuAction(
                  onChangeArtwork!,
                  Icons.image_outlined,
                  ArtworkActionStrings.change,
                  startsGroup: onEnrich == null,
                ),
              ...moreActions,
            ],
          ),
        ...trailing,
      ],
    );
  }
}
