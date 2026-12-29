import 'dart:async';
import 'dart:math' as math;

import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/library/library_actions.dart'
    show describeCoreError;
import 'package:lekis/src/features/library/library_providers.dart'
    show PagedList;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/enrich/enrich_actions.dart';
import 'package:lekis/src/features/library/artwork_actions.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/tag_editor_dialog.dart';
import 'package:lekis/src/features/library/music_export_dialog.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/features/player/video_action.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show ListDensity, listDensityProvider;
export 'package:lekis/src/features/settings/settings_providers.dart'
    show ListDensity, listDensityProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisNavForeground;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/features/library/widgets/press_feedback.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/lekis_badge.dart';
import 'package:lekis/src/widgets/marquee_text.dart';
import 'package:material_ui/material_ui.dart';

String formatDuration(int ms) {
  if (ms < 0) ms = 0;
  final total = ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// "FLAC 16/44.1" → "FLAC" for narrow rows; labels without a space stay whole.
String _compactQualityLabel(String label) {
  final space = label.indexOf(' ');
  return space > 0 ? label.substring(0, space) : label;
}

enum _TrackMenuAction {
  video,
  videoExternal,
  playNext,
  addToQueue,
  addToPlaylist,
  rate,
  editTags,
  exportMusic,
  locateInLibraryFolder,
  revealInFolder,
  enrich,
  artwork,
  sources,
  download,
  remove,
  deleteFromDisk,
}

/// Album and audio-quality metadata shared identically by every track in a
/// folder, allowing the folder header to show it once while rows omit repeats.
@immutable
class SharedTrackMetadata {
  const SharedTrackMetadata({this.albumTitle, this.qualityBadge});

  static const empty = SharedTrackMetadata();

  final String? albumTitle;
  final String? qualityBadge;

  static String describeError(Object error) => describeCoreError(error);

  bool get isEmpty => albumTitle == null && qualityBadge == null;

  /// Detects album title and quality badge shared identically across [tracks].
  /// Requires at least 2 tracks so single-track lists keep metadata on the row.
  static SharedTrackMetadata detect(Iterable<TrackRowDto> tracks) {
    var count = 0;
    String? sharedAlbum;
    var albumUniform = true;
    String? sharedQuality;
    var qualityUniform = true;

    for (final track in tracks) {
      count++;
      final album = track.albumTitle?.trim();
      if (album == null || album.isEmpty) {
        albumUniform = false;
      } else if (sharedAlbum == null) {
        sharedAlbum = album;
      } else if (sharedAlbum != album) {
        albumUniform = false;
      }

      final quality = track.qualityBadge?.trim();
      if (quality == null || quality.isEmpty) {
        qualityUniform = false;
      } else if (sharedQuality == null) {
        sharedQuality = quality;
      } else if (sharedQuality != quality) {
        qualityUniform = false;
      }

      if (!albumUniform && !qualityUniform && count >= 2) {
        return empty;
      }
    }
    if (count < 2) return empty;
    return SharedTrackMetadata(
      albumTitle: albumUniform ? sharedAlbum : null,
      qualityBadge: qualityUniform ? sharedQuality : null,
    );
  }

  /// Detects shared metadata from the loaded tracks of [list] without
  /// triggering additional page loads.
  static SharedTrackMetadata detectFromPagedList(PagedList<TrackRowDto> list) {
    if (list.isEmpty || list.isInitialLoading) return empty;
    final (loaded, _) = list.loadedWindow(0);
    if (loaded.length < 2) return empty;
    return detect(loaded);
  }
}

double _measureSingleLineHeight(
  TextStyle style,
  TextScaler textScaler,
  TextDirection textDirection,
) {
  final painter = TextPainter(
    text: TextSpan(text: 'Ag中文', style: style),
    maxLines: 1,
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// Fixed-height song row (so long lists can use `itemExtent`).
class TrackTile extends ConsumerStatefulWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.onLongPress,
    this.leadingNumber,
    this.showArtwork = true,
    this.showAlbum = true,
    this.showQualityBadge = true,
    this.density,
    this.extentOverride,
    this.selected = false,
    this.onlinePlugin = false,
    this.pluginId,
    this.onRemove,
    this.removeLabel,
  });

  /// Baseline row height at 100% text scale and comfortable density (56 dp).
  static double get extent => LekisSizes.listArtwork + LekisSpacing.sm;

  static (ListDensity, TextDirection, TextScaler, TextStyle?, TextStyle?)?
  _lastExtentKey;
  static double? _lastExtentValue;

  /// Computes the row height from actual font metrics, active [TextScaler],
  /// and [density] so title and subtitle scale cleanly up to 200%+ without
  /// clipping or overflow while keeping a shared `itemExtent` for long lists.
  ///
  /// Memoized on font metrics and [density] so scrolling lists do not run 3×
  /// [TextPainter] layouts per row build.
  static double extentFor(
    BuildContext context, {
    ListDensity density = ListDensity.comfortable,
  }) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final bodyLarge = theme.textTheme.bodyLarge;
    final bodySmall = theme.textTheme.bodySmall;
    final cacheKey = (density, direction, scaler, bodyLarge, bodySmall);
    if (_lastExtentKey == cacheKey && _lastExtentValue != null) {
      return _lastExtentValue!;
    }
    final titleStyle = bodyLarge ?? LekisText.body;
    final subtitleStyle = bodySmall ?? LekisText.caption;
    final titleH = _measureSingleLineHeight(titleStyle, scaler, direction);
    final subtitleH = _measureSingleLineHeight(
      subtitleStyle,
      scaler,
      direction,
    );
    final badgeH =
        _measureSingleLineHeight(LekisText.microBadge, scaler, direction) +
        LekisSpacing.xxs * 2;
    final secondLineH = math.max(subtitleH, badgeH);
    final isCompact = density == ListDensity.compact;
    final lineGap = isCompact ? 0.0 : LekisSpacing.xxs;
    final verticalPad = isCompact ? 6.0 : 14.0;
    final minHeight = isCompact ? LekisSizes.touchTargetMin : extent;
    final computed = math.max(
      minHeight,
      (titleH + secondLineH + lineGap + verticalPad + 2.0).ceilToDouble(),
    );
    _lastExtentKey = cacheKey;
    _lastExtentValue = computed;
    return computed;
  }

  final TrackRowDto track;
  final VoidCallback onTap;

  /// 批量选择：长按进入选择模式。
  final VoidCallback? onLongPress;

  /// Shown instead of artwork (album track lists).
  final int? leadingNumber;
  final bool showArtwork;

  /// Whether to append album title in the subtitle (suppressed when a folder
  /// header already shows the shared album name).
  final bool showAlbum;

  /// Whether to render the per-row quality badge (suppressed when a folder
  /// header already shows the shared quality badge).
  final bool showQualityBadge;

  /// Optional density override; defaults to [listDensityProvider].
  final ListDensity? density;

  /// Optional precomputed height (shared with parent `SliverFixedExtentList`).
  final double? extentOverride;

  /// 批量选择时高亮。
  final bool selected;

  /// Explicit source context, since NAS/server tracks are also non-local.
  final bool onlinePlugin;
  final String? pluginId;

  /// Optional context-specific remove action appended to the track menu.
  final VoidCallback? onRemove;
  final String? removeLabel;

  @override
  ConsumerState<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends ConsumerState<TrackTile> {
  bool _hovered = false;
  Timer? _hoverTimer;

  @override
  void dispose() {
    _hoverTimer?.cancel();
    super.dispose();
  }

  void _onHoverChange(bool entered) {
    _hoverTimer?.cancel();
    if (!entered) {
      if (_hovered) setState(() => _hovered = false);
      return;
    }
    _hoverTimer = Timer(const Duration(milliseconds: 260), () {
      if (mounted && !_hovered) setState(() => _hovered = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final leadingNumber = widget.leadingNumber;
    final showArtwork = widget.showArtwork;
    final selected = widget.selected;
    final onlinePlugin = widget.onlinePlugin;
    final pluginId = widget.pluginId;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final ListDensity density =
        widget.density ?? ref.watch(listDensityProvider);
    final rowExtent =
        widget.extentOverride ?? TrackTile.extentFor(context, density: density);
    final artSize = density == ListDensity.compact
        ? 40.0
        : LekisSizes.listArtwork;
    final isCurrent = ref.watch(
      playbackProvider.select((s) => s.trackId == track.id),
    );
    final downloadState = ref.watch(downloadStateProvider(track.id));
    final albumTitle = track.albumTitle?.trim();
    final subtitle = [
      track.artistLine,
      if (widget.showAlbum &&
          leadingNumber == null &&
          albumTitle != null &&
          albumTitle != track.title.trim())
        albumTitle,
    ].where((s) => s.isNotEmpty).join(' · ');
    final showVideo =
        supportsVideo &&
        pluginSupportsVideo(ref, pluginId) &&
        videoEnabled(ref);

    Widget leading;
    if (leadingNumber != null) {
      leading = ConstrainedBox(
        constraints: BoxConstraints(minWidth: artSize),
        child: Center(
          child: isCurrent
              ? Icon(Icons.graphic_eq_rounded, color: colors.accent)
              : Text(
                  '$leadingNumber',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
      );
    } else if (showArtwork) {
      leading = SizedBox.square(
        dimension: artSize,
        child: TrackArtwork(
          trackId: track.id,
          artworkId: track.artworkId,
          hasArtwork: track.artworkId != null || !track.isLocal,
          size: artSize,
          placeholderLabel: track.title,
        ),
      );
    } else {
      leading = const SizedBox.shrink();
    }
    if (selected) {
      leading = Stack(
        alignment: Alignment.center,
        children: [
          leading,
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(LekisRadius.artworkList),
              ),
              child: Icon(
                Icons.check_rounded,
                color: colors.onAccent,
                size: 24,
              ),
            ),
          ),
        ],
      );
    }

    void onMenu(_TrackMenuAction action) {
      switch (action) {
        case _TrackMenuAction.exportMusic:
          showMusicExport(context, trackId: track.id);
        case _TrackMenuAction.locateInLibraryFolder:
          unawaited(locateTrackInLibraryFolder(context, ref, track));
        case _TrackMenuAction.revealInFolder:
          unawaited(revealLocalTrack(context, ref, track.id));
        case _TrackMenuAction.deleteFromDisk:
          unawaited(deleteLocalTrackFileFlow(context, ref, track));
        case _TrackMenuAction.video:
          watchTrackVideo(context, trackId: track.id, pluginId: pluginId);
        case _TrackMenuAction.videoExternal:
          watchTrackVideo(
            context,
            trackId: track.id,
            pluginId: pluginId,
            external: true,
          );
        case _TrackMenuAction.playNext:
          queueTracks(context, [track.id], where: QueuePlacement.next);
        case _TrackMenuAction.addToQueue:
          queueTracks(context, [track.id], where: QueuePlacement.end);
        case _TrackMenuAction.addToPlaylist:
          showAddToPlaylistSheet(
            context,
            trackId: track.id,
            trackTitle: track.title,
          );
        case _TrackMenuAction.rate:
          showTrackRatingSheet(context, trackId: track.id, title: track.title);
        case _TrackMenuAction.editTags:
          showTrackTagEditor(
            context,
            trackId: track.id,
            trackTitle: track.title,
          );
        case _TrackMenuAction.enrich:
          if (onlinePlugin) {
            _fetchPluginLyrics(context, ref, track.id);
          } else {
            enrichTracksFlow(context, [track.id]);
          }
        case _TrackMenuAction.artwork:
          changeArtworkFlow(context, trackIds: [track.id]);
        case _TrackMenuAction.sources:
          showTrackSourcesSheet(
            context,
            trackId: track.id,
            trackTitle: track.title,
          );
        case _TrackMenuAction.download:
          runDownloadMenuAction(context, ref, track.id, downloadState);
        case _TrackMenuAction.remove:
          widget.onRemove?.call();
      }
    }

    List<LekisMenuAction<_TrackMenuAction>> menuItems() => [
      if (showVideo)
        LekisMenuAction(
          _TrackMenuAction.video,
          Icons.ondemand_video_rounded,
          watchVideoLabel(context),
        ),
      if (showVideo)
        LekisMenuAction(
          _TrackMenuAction.videoExternal,
          Icons.open_in_new_rounded,
          openVideoInBrowserLabel(context),
        ),
      LekisMenuAction(
        _TrackMenuAction.playNext,
        Icons.queue_play_next_rounded,
        QueueStrings.playNext,
      ),
      LekisMenuAction(
        _TrackMenuAction.addToQueue,
        Icons.add_to_queue_rounded,
        QueueStrings.addToQueue,
      ),
      LekisMenuAction(
        _TrackMenuAction.addToPlaylist,
        Icons.playlist_add_rounded,
        context.l10n.arb.playlistAddToPlaylist,
        startsGroup: true,
      ),
      LekisMenuAction(
        _TrackMenuAction.rate,
        Icons.star_outline_rounded,
        context.l10n.arb.libraryRate,
      ),
      if (track.isLocal)
        LekisMenuAction(
          _TrackMenuAction.editTags,
          Icons.edit_note_rounded,
          context.l10n.arb.libraryEditTags,
        ),
      if (!onlinePlugin && track.id > 0)
        LekisMenuAction(
          _TrackMenuAction.exportMusic,
          Icons.drive_file_move_outline,
          context.l10n.arb.libraryExportMusicFile,
        ),
      if (canLocateTrackInFolder(track, onlinePlugin: onlinePlugin))
        LekisMenuAction(
          _TrackMenuAction.locateInLibraryFolder,
          Icons.folder_special_outlined,
          context.l10n.arb.localFileLocateInLibraryFolder,
        ),
      if (!onlinePlugin &&
          track.id > 0 &&
          track.isLocal &&
          ref.read(localFileGatewayProvider).canReveal)
        LekisMenuAction(
          _TrackMenuAction.revealInFolder,
          Icons.folder_open_rounded,
          revealFileMenuLabel(
            context,
            gateway: ref.read(localFileGatewayProvider),
          ),
        ),
      LekisMenuAction(
        _TrackMenuAction.enrich,
        Icons.auto_fix_high_rounded,
        onlinePlugin
            ? context.l10n.arb.libraryFetchLyrics
            : EnrichActionStrings.action,
        startsGroup: true,
      ),
      if (!onlinePlugin)
        LekisMenuAction(
          _TrackMenuAction.artwork,
          Icons.image_outlined,
          ArtworkActionStrings.change,
        ),
      LekisMenuAction(
        _TrackMenuAction.sources,
        Icons.layers_outlined,
        UnifiedStrings.menuTitle,
      ),
      if (!track.isLocal || downloadState != null)
        LekisMenuAction(
          _TrackMenuAction.download,
          downloadState == null
              ? Icons.download_for_offline_outlined
              : downloadState == OfflineStateDto.ready
              ? Icons.delete_outline_rounded
              : downloadState == OfflineStateDto.failed
              ? Icons.refresh_rounded
              : Icons.download_done_rounded,
          downloadMenuLabel(downloadState),
        ),
      if (widget.onRemove != null)
        LekisMenuAction(
          _TrackMenuAction.remove,
          Icons.delete_outline_rounded,
          widget.removeLabel ?? context.l10n.arb.historyRemoveFromHistory,
          startsGroup: true,
          destructive: true,
        ),
      if (canDeleteLocalFile(
        track,
        gateway: ref.read(localFileGatewayProvider),
        onlinePlugin: onlinePlugin,
      ))
        LekisMenuAction(
          _TrackMenuAction.deleteFromDisk,
          Icons.delete_forever_outlined,
          context.l10n.arb.localFileDeleteFromDisk,
          startsGroup: widget.onRemove == null,
          destructive: true,
        ),
    ];

    // Right-click (mouse, trackpad, stylus button) opens the same menu at
    // the pointer, like every desktop music app.
    Future<void> openContextMenu(Offset position) async {
      final action = await showLekisPointerMenu(context, position, menuItems());
      if (action != null && context.mounted) onMenu(action);
    }

    final titleStyle = theme.textTheme.bodyLarge?.copyWith(
      color: isCurrent ? lekisNavForeground(context) : null,
      fontWeight: isCurrent ? FontWeight.w600 : null,
    );
    final animateMarquee = isCurrent || _hovered;

    return RepaintBoundary(
      child: Semantics(
        button: true,
        selected: selected,
        label: '${track.title}, ${track.artistLine}',
        child: MouseRegion(
          onEnter: (_) => _onHoverChange(true),
          onExit: (_) => _onHoverChange(false),
          child: PressFeedback(
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onSecondaryTapUp: (details) =>
                  openContextMenu(details.globalPosition),
              borderRadius: BorderRadius.circular(LekisRadius.sm),
              child: ColoredBox(
                color: selected ? colors.accentSoft : Colors.transparent,
                child: SizedBox(
                  height: rowExtent,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LekisSpacing.sm,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Metadata is secondary: on phones show just the codec,
                        // and hide the badge on narrow rows (scaled by text scale)
                        // so title/subtitle never overflow at large text scales.
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(14) / 14;
                        final compact = constraints.maxWidth < 560;
                        final qualityMinWidth =
                            340.0 + ((textScale - 1.0).clamp(0.0, 1.5) * 140.0);
                        final quality = widget.showQualityBadge
                            ? track.qualityBadge
                            : null;
                        final qualityLabel =
                            quality == null ||
                                constraints.maxWidth < qualityMinWidth
                            ? null
                            : compact
                            ? _compactQualityLabel(quality)
                            : quality;
                        final hasSubtitle = subtitle.isNotEmpty;
                        final lineGap = density == ListDensity.compact
                            ? 0.0
                            : LekisSpacing.xxs;
                        return Row(
                          children: [
                            leading,
                            SizedBox(
                              width: compact
                                  ? LekisSpacing.sm
                                  : LekisSpacing.md,
                            ),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (animateMarquee)
                                    LekisMarqueeText(
                                      track.title,
                                      active: true,
                                      style: titleStyle,
                                    )
                                  else
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: titleStyle,
                                    ),
                                  if (hasSubtitle || qualityLabel != null) ...[
                                    if (lineGap > 0) SizedBox(height: lineGap),
                                    Row(
                                      children: [
                                        if (hasSubtitle)
                                          Flexible(
                                            child: Text(
                                              subtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        colors.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        if (qualityLabel != null) ...[
                                          if (hasSubtitle)
                                            const SizedBox(
                                              width: LekisSpacing.xs + 2,
                                            ),
                                          Flexible(
                                            flex: 0,
                                            child: TrackQualityBadge(
                                              label: qualityLabel,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: LekisSpacing.xs),
                            CompactDownloadProgress(trackId: track.id),
                            LovedButton(
                              trackId: track.id,
                              initialLoved: track.loved,
                              size: LekisSpacing.lg,
                            ),
                            LekisActionMenuButton<_TrackMenuAction>(
                              tooltip: context.l10n.arb.libraryMoreActions,
                              title: track.title,
                              artwork: TrackArtwork(
                                trackId: track.id,
                                artworkId: track.artworkId,
                                hasArtwork:
                                    track.artworkId != null || !track.isLocal,
                                placeholderLabel: track.title,
                              ),
                              subtitle: track.artistLine,
                              compact: true,
                              actions: menuItems,
                              onSelected: onMenu,
                            ),
                            const SizedBox(width: LekisSpacing.xs),
                            ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 44),
                              child: Text(
                                formatDuration(track.durationMs.toInt()),
                                textAlign: TextAlign.end,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Neutral tag badge showing audio codec / quality (e.g. `FLAC 16/44.1`).
class TrackQualityBadge extends StatelessWidget {
  const TrackQualityBadge({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return LekisBadge(
      label: label,
      variant: LekisBadgeVariant.neutral,
      shape: LekisBadgeShape.tag,
    );
  }
}

Future<void> _fetchPluginLyrics(
  BuildContext context,
  WidgetRef ref,
  int id,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final result = await core.retryLyrics(trackId: id);
    container.invalidate(lyricsProvider(id));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result == null
              ? context.l10n.arb.libraryNoLyricsFound
              : context.l10n.arb.libraryLyricsUpdated,
        ),
      ),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(describeCoreError(error))));
  }
}
