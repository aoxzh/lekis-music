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
    final compact = context.widthClass == WindowWidthClass.compact;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: LekisSpacing.lg,
        vertical: compact ? LekisSpacing.xs : LekisSpacing.sm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            key: const ValueKey('now-playing.top-bar.close'),
            tooltip: context.l10n.arb.connectClose,
            constraints: const BoxConstraints(
              minWidth: LekisSizes.touchTargetMin,
              minHeight: LekisSizes.touchTargetMin,
            ),
            onPressed: onClose,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDial)
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 168),
                      child: TextButton.icon(
                        key: const ValueKey('now-playing.top-bar.dial'),
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .onSurface,
                        ),
                        icon: Icon(
                          dial ? Icons.image_outlined : Icons.speed_rounded,
                        ),
                        label: Text(
                          dial
                              ? context.l10n.arb.nowPlayingBackToArtwork
                              : context.l10n.arb.nowPlayingTrackDial,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () => ref
                            .read(nowPlayingPaneProvider.notifier)
                            .set(
                              dial ? NowPlayingPane.cover : NowPlayingPane.dial,
                            ),
                      ),
                    ),
                  ),
                NowPlayingStyleMenuButton(
                  key: const ValueKey('now-playing.top-bar.style'),
                  showLabel: context.widthClass != WindowWidthClass.compact,
                ),
              ],
            ),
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
  static const Key spectrumKey = ValueKey('now-playing.actions.spectrum');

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
    final onMedia = context.lekisSurface.onMedia;
    final mutedIconColor = onMedia
        ? Colors.white.withValues(alpha: 0.56)
        : scheme.onSurface.withValues(alpha: 0.76);
    final activeIconColor = onMedia ? Colors.white : scheme.primary;
    final selectedBg = onMedia
        ? Colors.white.withValues(alpha: 0.18)
        : scheme.primary.withValues(alpha: 0.16);
    final selectedHoverBg = onMedia
        ? Colors.white.withValues(alpha: 0.24)
        : scheme.primary.withValues(alpha: 0.22);
    final idleHoverBg = onMedia
        ? Colors.white.withValues(alpha: 0.10)
        : scheme.onSurface.withValues(alpha: 0.08);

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
          color: active ? activeIconColor : mutedIconColor,
        );
        return decorate?.call(glyph) ?? glyph;
      }

      return IconButton(
        key: key,
        tooltip: tooltip,
        isSelected: selected,
        style: selected
            ? IconButton.styleFrom(
                backgroundColor: selectedBg,
                hoverColor: selectedHoverBg,
              )
            : IconButton.styleFrom(hoverColor: idleHoverBg),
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
    final visualizerMode = ref.watch(visualizerModeProvider);
    final visualizerTooltip = switch (visualizerMode) {
      VisualizerMode.off => l10n.pick(
        '音频可视化：关闭（点击开启 FFT 频谱）',
        'Visualizer: Off (tap for FFT spectrum)',
        zhTw: '音訊視覺化：關閉（點擊開啟 FFT 頻譜）',
        ja: 'ビジュアライザ：オフ（タップで FFT スペクトラム）',
      ),
      VisualizerMode.fft => l10n.pick(
        '音频可视化：FFT 频谱（点击切换音量包络）',
        'Visualizer: FFT spectrum (tap for Volume envelope)',
        zhTw: '音訊視覺化：FFT 頻譜（點擊切換音量包絡）',
        ja: 'ビジュアライザ：FFT（タップで音量エンベロープ）',
      ),
      VisualizerMode.volume => l10n.pick(
        '音频可视化：音量包络（点击关闭）',
        'Visualizer: Volume envelope (tap to turn off)',
        zhTw: '音訊視覺化：音量包絡（點擊關閉）',
        ja: 'ビジュアライザ：音量エンベロープ（タップでオフ）',
      ),
    };
    final visualizerSelectedIcon = visualizerMode == VisualizerMode.volume
        ? Icons.area_chart_rounded
        : Icons.equalizer_rounded;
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
            ? l10n.arb.nowPlayingHideCoverWall
            : l10n.arb.nowPlayingCoverWall,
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
            : l10n.arb.nowPlayingQueue(queueLength),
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
        tooltip: l10n.pick('均衡器', 'Equalizer', zhTw: '等化器', ja: 'イコライザー'),
        selected: false,
        icon: Icons.graphic_eq_rounded,
        selectedIcon: Icons.graphic_eq_rounded,
        iconSize: 22,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const EqualizerPage())),
      ),
      action(
        key: spectrumKey,
        tooltip: visualizerTooltip,
        selected: visualizerMode.isEnabled,
        icon: Icons.equalizer_outlined,
        selectedIcon: visualizerSelectedIcon,
        iconSize: 21,
        onPressed: () => ref.read(visualizerModeProvider.notifier).cycle(),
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
    final compact = context.widthClass == WindowWidthClass.compact;
    final sectionGap = compact ? LekisSpacing.sm : LekisSpacing.md;
    final onMedia = context.lekisSurface.onMedia;
    final baseSliderTheme = SliderTheme.of(context);
    final Widget column = ConstrainedBox(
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
                  compact: compact,
                  showRating: constraints.maxWidth >= _inlineRatingMinWidth,
                ),
              ),
            ),
            SizedBox(height: sectionGap),
            const _OptionalSpectrumStrip(),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: _controlsGridInset),
              child: RepaintBoundary(child: SeekBar()),
            ),
            SizedBox(height: sectionGap),
            const Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: TransportControls(large: true),
              ),
            ),
            if (!platformHasSystemVolume) ...[
              SizedBox(height: sectionGap),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: _controlsGridInset),
                child: VolumeControl(expand: true),
              ),
            ],
            SizedBox(height: sectionGap),
            const NowPlayingActions(),
          ],
        ),
      ),
    );
    if (!onMedia) return column;
    // Apple Music translucent white glass sliders over blurred artwork instead
    // of jarring neon-saturated album accents.
    return SliderTheme(
      data: baseSliderTheme.copyWith(
        activeTrackColor: Colors.white.withValues(alpha: 0.88),
        inactiveTrackColor: Colors.white.withValues(alpha: 0.20),
        thumbColor: Colors.white,
        overlayColor: Colors.white.withValues(alpha: 0.14),
        disabledActiveTrackColor: Colors.white.withValues(alpha: 0.34),
        disabledInactiveTrackColor: Colors.white.withValues(alpha: 0.12),
        disabledThumbColor: Colors.white.withValues(alpha: 0.45),
        trackHeight: 4.5,
      ),
      child: column,
    );
  }
}

class _OptionalSpectrumStrip extends ConsumerWidget {
  const _OptionalSpectrumStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(visualizerModeProvider);
    if (!mode.isEnabled) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _controlsGridInset,
        0,
        _controlsGridInset,
        LekisSpacing.sm,
      ),
      child: SpectrumVisualizer(height: 44, mode: mode),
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
    final onMedia = context.lekisSurface.onMedia;
    final titleStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: compact ? 18 : 20,
      fontWeight: FontWeight.w600,
      height: 1.2,
      letterSpacing: -0.1,
      color: onMedia ? Colors.white.withValues(alpha: 0.96) : null,
    );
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
    final subtitle = _NowPlayingSubtitle(track: track, compact: compact);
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
          _NowPlayingQualityRow(track: track, topSpacing: LekisSpacing.xxs),
        ],
      );
    }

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
    return withActions(metaColumn);
  }
}

/// 独立高对比度描边胶囊音频规格标签（如 `FLAC 24/48`、`DSD64 · DoP`）与独占输出标记。
class _NowPlayingQualityRow extends ConsumerWidget {
  const _NowPlayingQualityRow({required this.track, this.topSpacing = 0});

  final TrackDto track;
  final double topSpacing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final exclusiveSetting =
        ref.watch(playbackOutputProvider).mode == OutputModeDto.exclusive;
    final (
      playingTrackId,
      playbackState,
      isPodcast,
      speed,
      skipSilence,
    ) = ref.watch(
      playbackProvider.select(
        (s) =>
            (s.trackId, s.state, s.isPodcast, s.playbackSpeed, s.skipSilence),
      ),
    );
    final rawSignalPath =
        playingTrackId == track.id && playbackState != PlaybackStateDto.idle
        ? ref.read(playerActionsProvider).signalPath()
        : null;
    final quality = formatNowPlayingQualityBadge(
      rawQualityBadge: track.qualityBadge,
      signalPath: rawSignalPath,
      dopLabel: arb.signalPathDop,
    );
    final hasQuality = quality != null && quality.isNotEmpty;
    final isBitPerfect = rawSignalPath?.isBitPerfect ?? false;
    final exclusive =
        exclusiveSetting ||
        isBitPerfect ||
        rawSignalPath?.outputMode == 'exclusive';
    final isDsd =
        (rawSignalPath != null && isDsdSignalPath(rawSignalPath)) ||
        (quality != null && quality.toUpperCase().startsWith('DSD'));
    final speedAdjusted = (speed - 1.0).abs() > 0.03;
    final showSpeedPill = isPodcast || speedAdjusted || skipSilence;
    if (!hasQuality && !exclusive && !showSpeedPill) {
      return const SizedBox.shrink();
    }

    final speedText = (speed * 10).roundToDouble() == speed * 10
        ? '${speed.toStringAsFixed(1)}×'
        : '${speed.toStringAsFixed(2)}×';
    final speedPillLabel = skipSilence
        ? '$speedText · ${arb.nowPlayingSkipSilence}'
        : speedText;
    final speedActive = speedAdjusted || skipSilence;
    final minHitHeight = UiProfile.current.isMobile ? 40.0 : 28.0;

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
              label: arb.signalPathAndCreditsTitle,
              child: Tooltip(
                message: arb.signalPathAndCreditsTitle,
                child: InkWell(
                  key: const ValueKey('now-playing.quality-badge'),
                  onTap: () => showSignalPathCreditsSheet(
                    context,
                    ref,
                    track: trackRowFromTrackDto(track),
                  ),
                  onLongPress: () => showTrackSourcesSheet(
                    context,
                    trackId: track.id.toInt(),
                    trackTitle: track.title,
                  ),
                  borderRadius: BorderRadius.circular(LekisRadius.pill),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHitHeight),
                    child: Center(
                      widthFactor: 1,
                      child: LekisBadge(
                        label: quality,
                        icon: isDsd ? Icons.high_quality_rounded : null,
                        variant: isDsd
                            ? LekisBadgeVariant.moon
                            : LekisBadgeVariant.onMedia,
                        shape: LekisBadgeShape.pill,
                        onMediaBorder: !isDsd,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (exclusive)
            Tooltip(
              message: arb.nowPlayingExclusiveModeBypassesTheSystem,
              child: InkWell(
                key: const ValueKey('now-playing.exclusive-badge'),
                onTap: () => showSignalPathCreditsSheet(
                  context,
                  ref,
                  track: trackRowFromTrackDto(track),
                ),
                borderRadius: BorderRadius.circular(LekisRadius.pill),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHitHeight),
                  child: Center(
                    widthFactor: 1,
                    child: LekisBadge(
                      label: isBitPerfect
                          ? arb.signalPathBitPerfect
                          : arb.settingsModeExclusive,
                      icon: isBitPerfect
                          ? Icons.verified_rounded
                          : Icons.high_quality_rounded,
                      variant: LekisBadgeVariant.accent,
                      shape: LekisBadgeShape.pill,
                    ),
                  ),
                ),
              ),
            ),
          if (showSpeedPill)
            Tooltip(
              message: arb.nowPlayingSpeedPlaybackToolsTapTo,
              child: InkWell(
                key: const ValueKey('now-playing.speed-pill'),
                onTap: () => showPlaybackToolsSheet(context),
                borderRadius: BorderRadius.circular(LekisRadius.pill),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHitHeight),
                  child: Center(
                    widthFactor: 1,
                    child: LekisBadge(
                      label: speedPillLabel,
                      icon: Icons.speed_rounded,
                      variant: speedActive
                          ? LekisBadgeVariant.accent
                          : LekisBadgeVariant.onMedia,
                      shape: LekisBadgeShape.pill,
                      onMediaBorder: !speedActive,
                    ),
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
  const _NowPlayingSubtitle({required this.track, this.compact = false});

  final TrackDto track;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final artists = nowPlayingArtistNames(track);
    final artistNames = artists.join(' / ');
    final album = track.albumTitle;
    final albumId = track.albumId;
    final hasArtist = artists.isNotEmpty;
    final hasAlbum = album != null && album.isNotEmpty;
    final onMedia = context.lekisSurface.onMedia;
    final subtitleStyle =
        (compact
                ? theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    height: 1.25,
                  )
                : theme.textTheme.bodyLarge)
            ?.copyWith(
              color: onMedia
                  ? Colors.white.withValues(alpha: 0.66)
                  : theme.colorScheme.onSurfaceVariant,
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
                    semanticsLabel: context.l10n.arb.nowPlayingViewArtist(
                      artistNames,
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
                          semanticsLabel: context.l10n.arb.nowPlayingViewAlbum(
                            album,
                          ),
                          onTap: () =>
                              Navigator.of(context)
                                  .push(AlbumDetailPage.route(albumId.toInt())),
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
