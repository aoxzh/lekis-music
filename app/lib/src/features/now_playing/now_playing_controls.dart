part of 'now_playing_page.dart';

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dial = ref.watch(nowPlayingPaneProvider) == NowPlayingPane.dial;
    final showDial =
        ref.watch(settingProvider(SettingKeys.lyricsDialButton)).value ==
        'true';
    return Padding(
      padding: const EdgeInsets.all(LekisSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            key: const ValueKey('now-playing.top-bar.close'),
            tooltip: context.l10n.pick('关闭', 'Close'),
            constraints: const BoxConstraints(
              minWidth: LekisSizes.touchTargetMin,
              minHeight: LekisSizes.touchTargetMin,
            ),
            onPressed: onClose,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showDial)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: TextButton.icon(
                    key: const ValueKey('now-playing.top-bar.dial'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                    ),
                    icon: Icon(
                      dial ? Icons.image_outlined : Icons.speed_rounded,
                    ),
                    label: Text(
                      dial
                          ? context.l10n.pick('返回封面', 'Back to artwork')
                          : context.l10n.pick('曲目刻度', 'Track dial'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => ref
                        .read(nowPlayingPaneProvider.notifier)
                        .set(dial ? NowPlayingPane.cover : NowPlayingPane.dial),
                  ),
                ),
              IconButton(
                key: const ValueKey('now-playing.top-bar.cd-player'),
                tooltip: context.l10n.styleCdPlayer,
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: () {
                  ref
                      .read(nowPlayingStyleProvider.notifier)
                      .enterCdPlayer()
                      .catchError((_) {});
                },
                icon: const Icon(Icons.album_outlined),
              ),
              IconButton(
                key: const ValueKey('now-playing.top-bar.walkman'),
                tooltip: context.l10n.styleWalkman,
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: () {
                  ref
                      .read(nowPlayingStyleProvider.notifier)
                      .enterWalkman()
                      .catchError((_) {});
                },
                icon: const Icon(Icons.voicemail_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Apple Music style row under the transport: lyrics, cover wall, queue.
///
/// On wide windows lyrics / queue open the third pane; otherwise lyrics
/// replace the cover and the queue opens as a bottom sheet.
class NowPlayingActions extends ConsumerWidget {
  const NowPlayingActions({super.key});

  static const Key lyricsKey = ValueKey('now-playing.actions.lyrics');
  static const Key wallKey = ValueKey('now-playing.actions.wall');
  static const Key queueKey = ValueKey('now-playing.actions.queue');
  static const Key equalizerKey = ValueKey('now-playing.actions.equalizer');

  void _toggle(WidgetRef ref, NowPlayingPane pane) {
    final current = ref.read(nowPlayingPaneProvider);
    ref
        .read(nowPlayingPaneProvider.notifier)
        .set(current == pane ? NowPlayingPane.cover : pane);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktopPanels = usesNowPlayingSidePanels(context);
    final pane = ref.watch(nowPlayingPaneProvider);
    final hasTrack = ref.watch(playbackProvider.select((s) => s.hasTrack));
    final queueLength = ref.watch(
      playbackProvider.select((s) => s.queueLength),
    );

    Widget action({
      required Key key,
      required String tooltip,
      required bool selected,
      required IconData icon,
      required IconData selectedIcon,
      required VoidCallback? onPressed,
      Widget Function(Widget icon)? decorate,
    }) {
      Widget wrap(IconData data) => decorate?.call(Icon(data)) ?? Icon(data);
      return IconButton(
        key: key,
        tooltip: tooltip,
        isSelected: selected,
        constraints: const BoxConstraints(
          minWidth: LekisSizes.touchTargetMin,
          minHeight: LekisSizes.touchTargetMin,
        ),
        onPressed: onPressed,
        icon: wrap(icon),
        selectedIcon: wrap(selectedIcon),
      );
    }

    final l10n = context.l10n;
    final buttons = <Widget>[
      action(
        key: lyricsKey,
        tooltip: pane == NowPlayingPane.lyrics ? l10n.hideLyrics : l10n.lyrics,
        selected: pane == NowPlayingPane.lyrics,
        icon: Icons.lyrics_outlined,
        selectedIcon: Icons.lyrics_rounded,
        onPressed: hasTrack ? () => _toggle(ref, NowPlayingPane.lyrics) : null,
      ),
      action(
        key: wallKey,
        tooltip: pane == NowPlayingPane.wall
            ? l10n.pick('隐藏封面墙', 'Hide Cover Wall')
            : l10n.pick('封面墙', 'Cover Wall'),
        selected: pane == NowPlayingPane.wall,
        icon: Icons.grid_view_outlined,
        selectedIcon: Icons.grid_view_rounded,
        onPressed: () => _toggle(ref, NowPlayingPane.wall),
      ),
      action(
        key: queueKey,
        // No count badge: the number on the icon read as a sticker on the
        // artwork. The queue itself shows the count in its header.
        tooltip: queueLength == 0
            ? l10n.queue
            : l10n.pick('播放队列（$queueLength 首）', 'Queue ($queueLength)'),
        selected: desktopPanels && pane == NowPlayingPane.queue,
        icon: Icons.queue_music_rounded,
        selectedIcon: Icons.queue_music_rounded,
        onPressed: hasTrack
            ? () {
                if (desktopPanels) {
                  _toggle(ref, NowPlayingPane.queue);
                } else {
                  showQueueSheet(context);
                }
              }
            : null,
      ),
      action(
        key: equalizerKey,
        tooltip: l10n.pick('均衡器', 'Equalizer'),
        selected: false,
        icon: Icons.graphic_eq_rounded,
        selectedIcon: Icons.graphic_eq_rounded,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const EqualizerPage())),
      ),
      const SleepTimerButton(key: ValueKey('now-playing.sleep-timer')),
      // Pick another Lekis device to play on / control.
      const ConnectDeviceButton(alwaysShow: true),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = buttons.length * LekisSizes.touchTargetMin;
        if (constraints.maxWidth >= minWidth) {
          return Row(
            key: const ValueKey('now-playing.actions'),
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: buttons,
          );
        }
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            key: const ValueKey('now-playing.actions'),
            mainAxisSize: MainAxisSize.min,
            children: buttons,
          ),
        );
      },
    );
  }
}

/// Widest the controls column gets: beyond this the seek bar would stretch
/// absurdly across wide windows (480 dp).
const double nowPlayingControlsMaxWidth =
    LekisSizes.desktopQueuePanelWidth * 1.5;

/// Below this column width the rating star moves into the “more” menu so the
/// title keeps enough room.
const double _inlineRatingMinWidth = LekisSizes.desktopQueuePanelWidth * 1.2;

/// Where the seek track (and its time labels) start inside [SeekBar]: the
/// slider's overlay radius. The title block lines up with it.
const double _seekTrackInset = LekisSizes.touchTargetMin / 2;

/// Title block, seek bar, transport and (desktop) volume.
///
/// One alignment for the whole column, Apple Music style: the title /
/// artist block is left-aligned on the seek track's start edge. The seek bar
/// spans the column and the transport sits centred under it, then (desktop) volume,
/// then the lyrics / wall / queue row at the very bottom.
class NowPlayingControls extends StatelessWidget {
  const NowPlayingControls({super.key});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: nowPlayingControlsMaxWidth),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              // Trailing icons: their 48 dp targets end where the seek track
              // ends, give or take the glyph inset.
              padding: const EdgeInsetsDirectional.only(
                start: _seekTrackInset,
                end: _seekTrackInset - LekisSpacing.md,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => _NowPlayingTitle(
                  compact: context.widthClass == WindowWidthClass.compact,
                  showRating: constraints.maxWidth >= _inlineRatingMinWidth,
                ),
              ),
            ),
            const SizedBox(height: LekisSpacing.sm),
            const SeekBar(),
            const SizedBox(height: LekisSpacing.sm),
            const Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: TransportControls(large: true),
              ),
            ),
            if (!platformHasSystemVolume) ...[
              const SizedBox(height: LekisSpacing.sm),
              const Center(
                child: VolumeControl(width: LekisSizes.desktopSidebarWidth),
              ),
            ],
            const SizedBox(height: LekisSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) => Padding(
                padding: EdgeInsets.symmetric(
                  horizontal:
                      ((constraints.maxWidth - 6 * LekisSizes.touchTargetMin) /
                              2)
                          .clamp(0, _seekTrackInset - LekisSpacing.md),
                ),
                child: const NowPlayingActions(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NowPlayingTitle extends ConsumerWidget {
  const _NowPlayingTitle({required this.compact, required this.showRating});

  final bool compact;
  final bool showRating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider).value;
    final titleStyle = Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w700);
    final titleText = track?.title ?? context.l10n.notPlaying;
    final Widget title = compact
        ? Text(
            titleText,
            key: const ValueKey('now-playing.title'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          )
        : LekisMarqueeText(
            titleText,
            key: const ValueKey('now-playing.title'),
            active: track != null,
            style: titleStyle,
          );
    if (track == null) return title;
    final subtitle = _NowPlayingSubtitle(track: track);
    final actions = NowPlayingLibraryActions(showRating: showRating);
    Widget withActions(Widget leading) => Row(
      children: [
        Expanded(child: leading),
        const SizedBox(width: LekisSpacing.sm),
        actions,
      ],
    );
    return compact
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [title, withActions(subtitle)],
          )
        : withActions(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, subtitle],
            ),
          );
  }
}

class _NowPlayingSubtitle extends ConsumerWidget {
  const _NowPlayingSubtitle({required this.track});

  final TrackDto track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final artists = nowPlayingArtistNames(track);
    final artistNames = artists.join(' / ');
    final album = track.albumTitle;
    final albumId = track.albumId;
    final quality = track.qualityBadge;
    final hasArtist = artists.isNotEmpty;
    final hasAlbum = album != null && album.isNotEmpty;
    final hasQuality = quality != null && quality.isNotEmpty;
    final exclusive =
        ref.watch(playbackOutputProvider).mode == OutputModeDto.exclusive;
    final subtitleStyle = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return LayoutBuilder(
      // The artist keeps its natural width (capped so the codec/quality badge
      // stays legible on narrow phones), the album takes remaining width and
      // ellipsises, and the short audio format badge keeps priority so specs
      // like "FLAC 24/96" never collapse to "FL...". Cap text scale so the
      // single-line metadata row still fits at accessibility sizes.
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final exclusiveW = exclusive ? (LekisSpacing.sm + 18.0) : 0.0;
        final avail = math.max(0.0, maxW - exclusiveW);
        final artistFraction = hasQuality
            ? (hasAlbum ? 0.36 : 0.44)
            : (hasAlbum || exclusive ? 0.45 : 1.0);
        final qualityCap = hasQuality ? avail * 0.56 : 0.0;
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.5,
          child: Row(
            key: const ValueKey('now-playing.subtitle'),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasArtist)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: avail * artistFraction),
                  child: _SubtitleLink(
                    label: artistNames,
                    style: subtitleStyle,
                    semanticsLabel: context.l10n.pick(
                      '查看艺人 $artistNames',
                      'View artist $artistNames',
                    ),
                    onTap: () => openNowPlayingArtist(context, ref, artists),
                  ),
                )
              else
                Flexible(
                  child: Text(context.l10n.unknownArtist, style: subtitleStyle),
                ),
              if (hasAlbum)
                Flexible(
                  child: albumId == null
                      ? Text(
                          hasArtist ? ' · $album' : album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subtitleStyle,
                        )
                      : _SubtitleLink(
                          label: album,
                          prefix: hasArtist ? ' · ' : '',
                          style: subtitleStyle,
                          semanticsLabel: context.l10n.pick(
                            '查看专辑 $album',
                            'View album $album',
                          ),
                          onTap: () =>
                              Navigator.of(context)
                                  .push(AlbumDetailPage.route(albumId.toInt())),
                        ),
                ),
              if (hasQuality)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: qualityCap),
                  child: _SubtitleLink(
                    label: quality,
                    prefix: ' · ',
                    style: subtitleStyle?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                    semanticsLabel: context.l10n.pick(
                      '查看曲目来源',
                      'View track sources',
                    ),
                    onTap: () => showTrackSourcesSheet(
                      context,
                      trackId: track.id.toInt(),
                      trackTitle: track.title,
                    ),
                  ),
                ),
              if (exclusive && maxW >= exclusiveW) ...[
                const SizedBox(width: LekisSpacing.sm),
                Tooltip(
                  message: context.l10n.pick(
                    '独占模式：绕过系统混音',
                    'Exclusive mode: bypasses the system mixer',
                  ),
                  child: Icon(
                    Icons.high_quality_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// A single tappable piece of the artist · album line.
///
/// Understated, the way Spotify and Apple Music do it: no permanent
/// underline (the line must still read as one sentence), the same muted
/// colour as the rest, and the affordance is a pointer plus an underline
/// only while a mouse actually hovers it. Touch platforms get the ripple.
class _SubtitleLink extends StatefulWidget {
  const _SubtitleLink({
    required this.label,
    required this.style,
    required this.onTap,
    required this.semanticsLabel,
    this.prefix = '',
  });

  final String label;
  final TextStyle? style;
  final VoidCallback onTap;
  final String semanticsLabel;

  /// Visible separator kept inside the ellipsised label (e.g. `· `), so it
  /// shrinks with the text instead of taking a fixed, unscrollable width.
  final String prefix;

  @override
  State<_SubtitleLink> createState() => _SubtitleLinkState();
}

class _SubtitleLinkState extends State<_SubtitleLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color =
        widget.style?.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      link: true,
      label: widget.semanticsLabel,
      onTap: widget.onTap,
      excludeSemantics: true,
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(LekisRadius.xs),
          child: Text(
            '${widget.prefix}${widget.label}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style?.copyWith(
              decoration: _hovered
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: color.withValues(alpha: 0.55),
              decorationStyle: TextDecorationStyle.solid,
            ),
          ),
        ),
      ),
    );
  }
}
