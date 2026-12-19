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
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.lg,
        vertical: LekisSpacing.sm,
      ),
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
              NowPlayingStyleMenuButton(
                key: const ValueKey('now-playing.top-bar.style'),
                showLabel: context.widthClass != WindowWidthClass.compact,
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

    final scheme = Theme.of(context).colorScheme;
    final mutedIconColor = scheme.onSurface.withValues(alpha: 0.76);

    Widget action({
      required Key key,
      required String tooltip,
      required bool selected,
      required IconData icon,
      required IconData selectedIcon,
      required VoidCallback? onPressed,
      double iconSize = 21,
      Widget Function(Widget icon)? decorate,
    }) {
      Widget wrap(IconData data, {required bool active}) {
        final glyph = Icon(
          data,
          size: iconSize,
          color: active ? scheme.primary : mutedIconColor,
        );
        return decorate?.call(glyph) ?? glyph;
      }

      return IconButton(
        key: key,
        tooltip: tooltip,
        isSelected: selected,
        constraints: const BoxConstraints(
          minWidth: LekisSizes.touchTargetMin,
          minHeight: LekisSizes.touchTargetMin,
        ),
        onPressed: onPressed,
        icon: wrap(icon, active: false),
        selectedIcon: wrap(selectedIcon, active: true),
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
        icon: Icons.photo_library_outlined,
        selectedIcon: Icons.photo_library_rounded,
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
        iconSize: 23,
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
        iconSize: 22,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const EqualizerPage())),
      ),
      SleepTimerButton(
        key: const ValueKey('now-playing.sleep-timer'),
        iconSize: 21,
        iconColor: mutedIconColor,
      ),
      // Pick another Lekis device to play on / control.
      ConnectDeviceButton(
        alwaysShow: true,
        iconSize: 21,
        iconColor: mutedIconColor,
      ),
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

/// Optical margin inside the controls column so 48 dp [IconButton] glyphs at
/// the edges of [NowPlayingActions] align visually with the flush [SeekBar],
/// title block and [VolumeControl] above them.
const double _controlsGridInset = LekisSpacing.md;

/// Title block, seek bar, transport and (desktop) volume.
///
/// One strict vertical grid for the whole column: title, flush seek track,
/// timestamps, full-width volume slider and the bottom toolbar's outer glyphs
/// all share the same left and right rails.
class NowPlayingControls extends StatelessWidget {
  const NowPlayingControls({super.key});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: nowPlayingControlsMaxWidth),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _controlsGridInset,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => _NowPlayingTitle(
                  compact: context.widthClass == WindowWidthClass.compact,
                  showRating: constraints.maxWidth >= _inlineRatingMinWidth,
                ),
              ),
            ),
            const SizedBox(height: LekisSpacing.md),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: _controlsGridInset),
              child: SeekBar(),
            ),
            const SizedBox(height: LekisSpacing.md),
            const Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: TransportControls(large: true),
              ),
            ),
            if (!platformHasSystemVolume) ...[
              const SizedBox(height: LekisSpacing.md),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: _controlsGridInset),
                child: VolumeControl(expand: true),
              ),
            ],
            const SizedBox(height: LekisSpacing.md),
            const NowPlayingActions(),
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
    final style = ref.watch(nowPlayingStyleProvider);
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
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: leading),
        const SizedBox(width: LekisSpacing.sm),
        actions,
      ],
    );
    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          withActions(subtitle),
          _NowPlayingQualityRow(track: track, topSpacing: LekisSpacing.xs),
        ],
      );
    }

    // 黑胶模式下封面被压在唱片中央小纸标里，在宽屏标题区左侧补一枚精致方封面缩略图，
    // 既恢复完整专辑封面的视觉情绪传达，也平衡左右两栏的视觉重心。
    final showVinylSleeve = style == NowPlayingStyle.vinyl;
    final metaColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        const SizedBox(height: LekisSpacing.xxs),
        subtitle,
        _NowPlayingQualityRow(
          track: track,
          topSpacing: LekisSpacing.xs + LekisSpacing.xxs,
        ),
      ],
    );
    if (!showVinylSleeve) return withActions(metaColumn);

    return withActions(
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _VinylSleeveThumbnail(track: track),
          const SizedBox(width: LekisSpacing.md),
          Expanded(child: metaColumn),
        ],
      ),
    );
  }
}

/// 黑胶宽屏标题区旁展示的完整方形专辑封面预览（点击可直达专辑页）。
class _VinylSleeveThumbnail extends ConsumerWidget {
  const _VinylSleeveThumbnail({required this.track});

  final TrackDto track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artwork = ref.watch(currentArtworkProvider).value;
    final albumId = track.albumId;
    final thumb = Container(
      key: const ValueKey('now-playing.vinyl-sleeve'),
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(LekisRadius.sm),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.34),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(LekisRadius.sm - 0.8),
        child: ArtworkImage(
          hash: artwork?.hash,
          radius: 0,
          placeholderSeed: track.id.hashCode,
          placeholderLabel: track.title,
        ),
      ),
    );
    if (albumId == null) return thumb;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => Navigator.of(
          context,
        ).push(AlbumDetailPage.route(albumId.toInt())),
        child: Tooltip(
          message: track.albumTitle ?? context.l10n.pick('查看专辑', 'View album'),
          child: thumb,
        ),
      ),
    );
  }
}

/// 独立高对比度描边胶囊音频规格标签（如 `FLAC 24/48`）与独占输出标记。
class _NowPlayingQualityRow extends ConsumerWidget {
  const _NowPlayingQualityRow({required this.track, this.topSpacing = 0});

  final TrackDto track;
  final double topSpacing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quality = track.qualityBadge;
    final hasQuality = quality != null && quality.isNotEmpty;
    final exclusive =
        ref.watch(playbackOutputProvider).mode == OutputModeDto.exclusive;
    final (isPodcast, speed, skipSilence) = ref.watch(
      playbackProvider.select(
        (s) => (s.isPodcast, s.playbackSpeed, s.skipSilence),
      ),
    );
    final speedAdjusted = (speed - 1.0).abs() > 0.03;
    final showSpeedPill = isPodcast || speedAdjusted || skipSilence;
    if (!hasQuality && !exclusive && !showSpeedPill) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final badgeFg = scheme.onSurface.withValues(alpha: 0.90);
    final badgeBg = scheme.onSurface.withValues(alpha: 0.08);
    final badgeBorder = scheme.onSurface.withValues(alpha: 0.28);
    final speedText = (speed * 10).roundToDouble() == speed * 10
        ? '${speed.toStringAsFixed(1)}×'
        : '${speed.toStringAsFixed(2)}×';
    final speedPillLabel = skipSilence
        ? '$speedText · ${context.l10n.pick('跳静音', 'Skip silence')}'
        : speedText;
    final speedActive = speedAdjusted || skipSilence;

    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      child: Wrap(
      spacing: LekisSpacing.xs,
      runSpacing: LekisSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasQuality)
          Semantics(
            button: true,
            label: context.l10n.pick('查看曲目来源：$quality', 'Track source: $quality'),
            child: InkWell(
              key: const ValueKey('now-playing.quality-badge'),
              onTap: () => showTrackSourcesSheet(
                context,
                trackId: track.id.toInt(),
                trackTitle: track.title,
              ),
              borderRadius: BorderRadius.circular(LekisRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(LekisRadius.pill),
                  border: Border.all(color: badgeBorder, width: 0.9),
                ),
                child: Text(
                  quality,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeFg,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.35,
                    height: 1.25,
                    fontFeatures: LekisText.tabularFigures,
                  ),
                ),
              ),
            ),
          ),
        if (exclusive)
          Tooltip(
            message: context.l10n.pick(
              '独占模式：绕过系统混音',
              'Exclusive mode: bypasses the system mixer',
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: LekisSpacing.xs + LekisSpacing.xxs,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(LekisRadius.pill),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.45),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.high_quality_rounded,
                    size: 13,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    context.l10n.pick('独占', 'Exclusive'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (showSpeedPill)
          Tooltip(
            message: context.l10n.pick(
              '倍速与播放工具（点击调节倍速、跳过静音或查看章节）',
              'Speed & playback tools (tap to adjust speed, skip silence, or view chapters)',
            ),
            child: InkWell(
              key: const ValueKey('now-playing.speed-pill'),
              onTap: () => showPlaybackToolsSheet(context),
              borderRadius: BorderRadius.circular(LekisRadius.pill),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: speedActive
                      ? scheme.primary.withValues(alpha: 0.16)
                      : badgeBg,
                  borderRadius: BorderRadius.circular(LekisRadius.pill),
                  border: Border.all(
                    color: speedActive
                        ? scheme.primary.withValues(alpha: 0.45)
                        : badgeBorder,
                    width: 0.9,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.speed_rounded,
                      size: 13,
                      color: speedActive ? scheme.primary : badgeFg,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      speedPillLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: speedActive ? scheme.primary : badgeFg,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        fontFeatures: LekisText.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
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
    final hasArtist = artists.isNotEmpty;
    final hasAlbum = album != null && album.isNotEmpty;
    final subtitleStyle = theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final artistFraction = hasAlbum ? 0.50 : 1.0;
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.5,
          child: Row(
            key: const ValueKey('now-playing.subtitle'),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasArtist)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxW * artistFraction),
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
                          onTap: () => Navigator.of(
                            context,
                          ).push(AlbumDetailPage.route(albumId.toInt())),
                        ),
                ),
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
