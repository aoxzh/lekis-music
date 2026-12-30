// 正在播放里的收藏 / 评分 / 下载 / 添加到歌单。
//

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show artistIdForNameProvider;
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart';
import 'package:lekis/src/features/now_playing/alternate_source_sheet.dart';
import 'package:lekis/src/features/now_playing/artwork_editor_sheet.dart';
import 'package:lekis/src/features/now_playing/lyrics_editor_sheet.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_poster_sheet.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/playback_tools_sheet.dart';
import 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/video_action.dart';
import 'package:lekis/src/features/player/video_target.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../connect/connect_strings.dart';
import '../connect/play_on_device.dart';

export 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart'
    show showSignalPathCreditsSheet, trackRowFromTrackDto;

const BoxConstraints _touchTarget = BoxConstraints(
  minWidth: LekisSizes.touchTargetMin,
  minHeight: LekisSizes.touchTargetMin,
);

enum _MoreAction {
  alternateSource,
  video,
  videoExternal,
  rate,
  download,
  addToPlaylist,
  viewAlbum,
  viewArtist,
  playOnDevice,
  playbackTools,
  signalPath,
  editArtwork,
  editLyrics,
  sources,
  locateInLibraryFolder,
  revealInFolder,
  copyInfo,
  copyLyrics,
  shareLyrics,
  lyricsEarlier,
  lyricsLater,
  lyricsReset,
  deleteFromDisk,
}

List<String> nowPlayingArtistNames(TrackDto track) => {
  for (final artist in track.artists)
    if (artist.trim().isNotEmpty) artist.trim(),
}.toList();

Future<void> openNowPlayingArtist(
  BuildContext context,
  WidgetRef ref,
  List<String> names,
) async {
  if (names.isEmpty) return;
  final name = names.length == 1
      ? names.single
      : await showLekisActionList<String>(
          context,
          title: context.l10n.arb.nowPlayingChooseAnArtist,
          actions: [
            for (final artist in names)
              LekisMenuAction(artist, Icons.person_outline_rounded, artist),
          ],
        );
  if (!context.mounted || name == null) return;
  try {
    final id = await ref.read(artistIdForNameProvider(name).future);
    if (!context.mounted) return;
    if (id != null) {
      await Navigator.of(context).push(ArtistDetailPage.route(id));
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.arb.downloadsArtistNotFoundInLibrary),
        ),
      );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.arb.nowPlayingFailedToOpenArtist(error)),
        ),
      );
  }
}

class NowPlayingLibraryActions extends ConsumerWidget {
  const NowPlayingLibraryActions({super.key, this.showRating = true});

  /// `false` on narrow columns: rating moves into the “more” menu so the
  /// title keeps its room.
  final bool showRating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider).value;
    if (track == null) return const SizedBox.shrink();
    final libraryTrack = isLibraryTrackId(track.id);
    final canLove = canLoveTrackId(track.id);
    final rating = ratingOf(ref, track.id, track.rating?.toInt()) ?? 0;
    // 未评分时不在“喜欢”爱心旁并排显示空心五角星，避免“双收藏”语义混淆；
    // 已评分时展示带数字的星标胶囊（★ 4），未评分时入口留在“更多”菜单中。
    final showInlineRating = libraryTrack && showRating && rating > 0;
    return Row(
      key: const ValueKey('now-playing.library-actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (libraryTrack) CompactDownloadProgress(trackId: track.id),
        if (canLove)
          LovedButton(
            trackId: track.id,
            initialLoved: track.loved,
            size: LekisSpacing.xl,
            compact: false,
          ),
        if (showInlineRating) _RatingButton(track: track),
        _MoreButton(
          track: track,
          includeRating: libraryTrack && !showInlineRating,
        ),
      ],
    );
  }
}

/// One star showing the current rating; opens the 1–5 star sheet.
class _RatingButton extends ConsumerWidget {
  const _RatingButton({required this.track});

  final TrackDto track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final rating = ratingOf(ref, track.id, track.rating?.toInt()) ?? 0;
    final rated = rating > 0;
    return IconButton(
      key: const ValueKey('now-playing.rating'),
      tooltip: rated
          ? context.l10n.arb.nowPlayingRatingStars(rating)
          : context.l10n.arb.libraryRate,
      constraints: _touchTarget,
      padding: EdgeInsets.zero,
      onPressed: () =>
          showTrackRatingSheet(context, trackId: track.id, title: track.title),
      icon: rated
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.star_rounded,
                  size: LekisSpacing.lg + LekisSpacing.xs,
                  color: colors.accent,
                ),
                Text(
                  '$rating',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.accent,
                    fontFeatures: LekisText.tabularFigures,
                  ),
                ),
              ],
            )
          : Icon(
              Icons.star_border_rounded,
              size: LekisSpacing.xl,
              color: colors.onSurfaceVariant,
            ),
    );
  }
}

/// Download and add-to-playlist (plus rating on narrow columns).
class _MoreButton extends ConsumerWidget {
  const _MoreButton({required this.track, required this.includeRating});

  final TrackDto track;
  final bool includeRating;

  Future<void> _copyInfo(BuildContext context) async {
    final text = [
      track.title,
      if (track.artists.isNotEmpty) track.artists.join(' / '),
      if (track.albumTitle != null && track.albumTitle!.isNotEmpty)
        track.albumTitle!,
    ].join(' — ');
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.nowPlayingTrackInfoCopied)),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.nowPlayingCopyFailed(e))),
        );
    }
  }

  Future<void> _openAlbum(BuildContext context) async {
    final albumId = track.albumId;
    if (albumId == null) return;
    await Navigator.of(context).push(AlbumDetailPage.route(albumId.toInt()));
  }

  Future<void> _copyLyrics(BuildContext context) async {
    try {
      final dto = await core.lyrics(trackId: track.id);
      final text = dto == null
          ? ''
          : ParsedLyrics.parse(dto).lines
                .map((line) => line.text)
                .where((line) => line.trim().isNotEmpty)
                .join('\n');
      if (text.trim().isEmpty) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.arb.nowPlayingNoLyricsForThisTrack),
            ),
          );
        return;
      }
      await Clipboard.setData(ClipboardData(text: text));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.nowPlayingLyricsCopied)),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.nowPlayingFailedToCopyLyrics(e)),
          ),
        );
    }
  }

  Future<void> _adjustLyrics(
    BuildContext context,
    WidgetRef ref,
    int Function(int current) next,
  ) async {
    // Capture container and messenger before the first await so unmounting the
    // Now Playing controls while adjusting lyrics never throws a disposed-ref
    // StateError or drops the feedback SnackBar.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    try {
      final current = await core.lyrics(trackId: track.id);
      if (current == null) {
        if (messenger != null && messenger.mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(arb.nowPlayingNoLyricsForThisTrack)),
          );
        }
        return;
      }
      final offset = next(current.offsetMs).clamp(-60000, 60000);
      await core.setLyricsOffset(trackId: track.id, offsetMs: offset);
      container.invalidate(lyricsProvider(track.id));
      final label = '${offset >= 0 ? '+' : ''}${offset}ms';
      if (messenger != null && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(arb.nowPlayingLyricsOffset(label))),
          );
      }
    } catch (e) {
      if (messenger != null && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(arb.nowPlayingFailedToAdjustLyricsOffset(e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraryTrack = isLibraryTrackId(track.id);
    final canReadLyrics = libraryTrack || track.id <= -connectMediaTrackOffset;
    final downloadState = libraryTrack
        ? ref.watch(downloadStateProvider(track.id))
        : null;
    final artists = nowPlayingArtistNames(track);
    final pluginTrack = PluginTrackRef.fromUid(track.uid) != null;
    final video =
        supportsVideo &&
        pluginSupportsVideo(ref, PluginTrackRef.fromUid(track.uid)?.pluginId) &&
        videoEnabled(ref);
    final rating = ratingOf(ref, track.id, track.rating?.toInt()) ?? 0;
    final missingCover = track.artworkId == null;
    final playbackSpeed = ref.watch(
      playbackProvider.select((s) => s.playbackSpeed),
    );
    final speedChanged = (playbackSpeed - 1.0).abs() > 0.03;
    final speedTag = playbackSpeed.toStringAsFixed(
      (playbackSpeed * 10).roundToDouble() == playbackSpeed * 10 ? 1 : 2,
    );
    return LekisActionMenuButton<_MoreAction>(
      key: const ValueKey('now-playing.more'),
      tooltip: context.l10n.arb.nowPlayingMoreActions,
      title: track.title,
      artwork: TrackArtwork(
        trackId: track.id,
        hasArtwork: track.artworkId != null || !track.isLocal,
        placeholderLabel: track.title,
      ),
      subtitle: artists.join(' / '),
      onSelected: (action) {
        switch (action) {
          case _MoreAction.alternateSource:
            showAlternateSourceSheet(context, track);
          case _MoreAction.video:
            unawaited(
              watchTrackVideo(
                context,
                trackId: track.id,
                uid: track.uid,
                title: track.title,
                artists: track.artists,
              ),
            );
          case _MoreAction.videoExternal:
            unawaited(
              watchTrackVideo(
                context,
                trackId: track.id,
                uid: track.uid,
                title: track.title,
                artists: track.artists,
                external: true,
              ),
            );
          case _MoreAction.rate:
            showTrackRatingSheet(
              context,
              trackId: track.id,
              title: track.title,
            );
          case _MoreAction.download:
            runDownloadMenuAction(context, ref, track.id, downloadState);
          case _MoreAction.addToPlaylist:
            showAddToPlaylistSheet(
              context,
              trackId: track.id,
              trackTitle: track.title,
            );
          case _MoreAction.viewAlbum:
            unawaited(_openAlbum(context));
          case _MoreAction.viewArtist:
            unawaited(openNowPlayingArtist(context, ref, artists));
          case _MoreAction.playOnDevice:
            showPlayOnDeviceSheet(context, ref);
          case _MoreAction.playbackTools:
            showPlaybackToolsSheet(context);
          case _MoreAction.signalPath:
            unawaited(
              showSignalPathCreditsSheet(
                context,
                ref,
                track: trackRowFromTrackDto(track),
              ),
            );
          case _MoreAction.editArtwork:
            showArtworkEditor(context, ref, track);
          case _MoreAction.editLyrics:
            showLyricsEditor(context, ref, track.id);
          case _MoreAction.sources:
            showTrackSourcesSheet(
              context,
              trackId: track.id,
              trackTitle: track.title,
            );
          case _MoreAction.locateInLibraryFolder:
            unawaited(
              locateTrackInLibraryFolder(
                context,
                ref,
                trackRowFromTrackDto(track),
              ),
            );
          case _MoreAction.revealInFolder:
            unawaited(revealLocalTrack(context, ref, track.id));
          case _MoreAction.deleteFromDisk:
            unawaited(
              deleteLocalTrackFileFlow(
                context,
                ref,
                trackRowFromTrackDto(track),
              ),
            );
          case _MoreAction.copyInfo:
            unawaited(_copyInfo(context));
          case _MoreAction.copyLyrics:
            unawaited(_copyLyrics(context));
          case _MoreAction.shareLyrics:
            unawaited(openLyricsPoster(context, ref, trackId: track.id));
          case _MoreAction.lyricsEarlier:
            unawaited(_adjustLyrics(context, ref, (offset) => offset + 500));
          case _MoreAction.lyricsLater:
            unawaited(_adjustLyrics(context, ref, (offset) => offset - 500));
          case _MoreAction.lyricsReset:
            unawaited(_adjustLyrics(context, ref, (_) => 0));
        }
      },
      actions: () => [
        if (video)
          LekisMenuAction(
            _MoreAction.video,
            Icons.ondemand_video_rounded,
            watchVideoLabel(context),
          ),
        if (video)
          LekisMenuAction(
            _MoreAction.videoExternal,
            Icons.open_in_new_rounded,
            openVideoInBrowserLabel(context),
          ),
        if (!track.isLocal && libraryTrack)
          LekisMenuAction(
            _MoreAction.alternateSource,
            Icons.swap_horiz_rounded,
            context.l10n.arb.nowPlayingChangeAudioSource,
          ),
        if (includeRating && libraryTrack)
          LekisMenuAction(
            _MoreAction.rate,
            rating > 0 ? Icons.star_rounded : Icons.star_outline_rounded,
            rating > 0
                ? context.l10n.arb.nowPlayingRateStars(rating)
                : context.l10n.arb.libraryRate,
          ),
        if (libraryTrack && (!track.isLocal || downloadState != null))
          LekisMenuAction(_MoreAction.download, switch (downloadState) {
            null => Icons.download_for_offline_outlined,
            OfflineStateDto.ready => Icons.delete_outline_rounded,
            OfflineStateDto.failed => Icons.refresh_rounded,
            OfflineStateDto.downloading => Icons.close_rounded,
            OfflineStateDto.queued => Icons.download_rounded,
          }, downloadMenuLabel(downloadState)),
        if (libraryTrack)
          LekisMenuAction(
            _MoreAction.addToPlaylist,
            Icons.playlist_add_rounded,
            context.l10n.arb.playlistAddToPlaylist,
            startsGroup: true,
          ),
        if (track.albumId != null)
          LekisMenuAction(
            _MoreAction.viewAlbum,
            Icons.album_outlined,
            context.l10n.arb.downloadsViewAlbum,
          ),
        if (artists.isNotEmpty)
          LekisMenuAction(
            _MoreAction.viewArtist,
            Icons.person_outline_rounded,
            context.l10n.arb.downloadsViewArtist,
          ),
        LekisMenuAction(
          _MoreAction.playOnDevice,
          Icons.cast_rounded,
          ConnectStrings.playHere,
        ),
        LekisMenuAction(
          _MoreAction.playbackTools,
          Icons.speed_rounded,
          speedChanged
              ? context.l10n.arb.nowPlayingSpeedABLoopChapters(speedTag)
              : context.l10n.arb.nowPlayingSpeedABLoopChapters2,
        ),
        // Editors live in the menu, not as a floating button over the lyrics
        // (iOS 26 puts them with the rest of the lyric controls).
        if (!pluginTrack && libraryTrack)
          LekisMenuAction(
            _MoreAction.editArtwork,
            missingCover
                ? Icons.add_photo_alternate_outlined
                : Icons.image_outlined,
            missingCover
                ? context.l10n.arb.nowPlayingFetchEditArtwork
                : context.l10n.arb.nowPlayingEditArtwork,
            startsGroup: true,
          ),
        if (libraryTrack)
          LekisMenuAction(
            _MoreAction.editLyrics,
            Icons.edit_note_rounded,
            context.l10n.arb.nowPlayingEditLyrics,
            startsGroup: pluginTrack,
          ),
        LekisMenuAction(
          _MoreAction.signalPath,
          Icons.route_rounded,
          context.l10n.arb.signalPathAndCreditsTitle,
          startsGroup: !libraryTrack,
        ),
        if (libraryTrack)
          LekisMenuAction(
            _MoreAction.sources,
            Icons.storage_rounded,
            context.l10n.arb.nowPlayingViewSources,
          ),
        if (!pluginTrack && libraryTrack)
          LekisMenuAction(
            _MoreAction.locateInLibraryFolder,
            Icons.drive_file_move_outlined,
            context.l10n.arb.localFileLocateInLibraryFolder,
          ),
        if (!pluginTrack &&
            libraryTrack &&
            track.isLocal &&
            ref.read(localFileGatewayProvider).canReveal)
          LekisMenuAction(
            _MoreAction.revealInFolder,
            Icons.folder_open_rounded,
            revealFileMenuLabel(
              context,
              gateway: ref.read(localFileGatewayProvider),
            ),
          ),
        LekisMenuAction(
          _MoreAction.copyInfo,
          Icons.copy_all_rounded,
          context.l10n.arb.nowPlayingCopyTrackInfo,
        ),
        if (canReadLyrics)
          LekisMenuAction(
            _MoreAction.copyLyrics,
            Icons.content_copy_rounded,
            context.l10n.arb.nowPlayingCopyLyrics,
          ),
        if (canReadLyrics)
          LekisMenuAction(
            _MoreAction.shareLyrics,
            Icons.ios_share_rounded,
            context.l10n.arb.nowPlayingShareLyricsCard,
          ),
        if (libraryTrack)
          LekisMenuAction(
            _MoreAction.lyricsEarlier,
            Icons.fast_rewind_rounded,
            context.l10n.arb.nowPlayingLyricsN0N5sEarlier,
            startsGroup: true,
          ),
        if (libraryTrack)
          LekisMenuAction(
            _MoreAction.lyricsLater,
            Icons.fast_forward_rounded,
            context.l10n.arb.nowPlayingLyricsN0N5sLater,
          ),
        if (libraryTrack)
          LekisMenuAction(
            _MoreAction.lyricsReset,
            Icons.restart_alt_rounded,
            context.l10n.arb.nowPlayingResetLyricsOffset,
          ),
        if (canDeleteLocalFile(
          trackRowFromTrackDto(track),
          gateway: ref.read(localFileGatewayProvider),
          onlinePlugin: pluginTrack,
        ))
          LekisMenuAction(
            _MoreAction.deleteFromDisk,
            Icons.delete_forever_outlined,
            context.l10n.arb.localFileDeleteFromDisk,
            destructive: true,
            startsGroup: true,
          ),
      ],
    );
  }
}
