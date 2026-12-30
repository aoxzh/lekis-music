part of 'cd_player_deck_view.dart';

/// Full-bleed / side-feathered atmospheric veil over the wood desk while
/// lyrics are open. Keeps the warm wood grain perceptible while ensuring
/// effortless WCAG AA/AAA ink legibility with zero boxed card borders.
class _CdLyricsBackdropVeil extends StatelessWidget {
  const _CdLyricsBackdropVeil({
    required this.palette,
    required this.visible,
    required this.sideBySide,
    required this.lowPower,
  });

  final CdPlayerPalette palette;
  final bool visible;
  final bool sideBySide;
  final bool lowPower;

  @override
  Widget build(BuildContext context) {
    final instant = lowPower || MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: instant ? Duration.zero : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        child: DecoratedBox(
          key: ValueKey(
            sideBySide
                ? 'cd-player.lyrics.veil-side'
                : 'cd-player.lyrics.veil-full',
          ),
          decoration: BoxDecoration(
            gradient: sideBySide
                ? LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      palette.lyricsVeilCenter,
                      palette.lyricsVeilEdge,
                    ],
                    stops: const [0.0, 0.44, 0.56, 1.0],
                  )
                : RadialGradient(
                    center: const Alignment(0.0, -0.12),
                    radius: 1.15,
                    colors: [palette.lyricsVeilCenter, palette.lyricsVeilEdge],
                    stops: const [0.0, 1.0],
                  ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Shared borderless themed `LyricsView` for both narrow and wide CD modes.
class _CdThemedLyrics extends ConsumerWidget {
  const _CdThemedLyrics({
    required this.palette,
    required this.compact,
    required this.lowPower,
  });

  final CdPlayerPalette palette;
  final bool compact;
  final bool lowPower;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackId = ref.watch(playbackProvider.select((s) => s.trackId));
    return Theme(
      data: lekisOnMediaTheme(
        scene: palette.lyricsScene,
        foreground: palette.lyricsInk,
        accent: palette.lyricsAccent,
        onAccent: palette.lyricsOnAccent,
      ),
      child: LyricsView(
        key: ValueKey('cd-lyrics-$trackId'),
        trackId: trackId,
        compact: compact,
        lowPower: lowPower,
        presentation: LyricsPresentation.cdLiner,
      ),
    );
  }
}

/// Narrow / portrait open-air lyrics stage: compact spinning mini-CD track
/// header + recessed M-701 mini-LCD time pill + borderless fading lyrics.
class _CdNarrowLyricsStage extends StatelessWidget {
  const _CdNarrowLyricsStage({
    super.key,
    required this.palette,
    required this.lowPower,
    required this.compactHeight,
    required this.showRemaining,
    required this.onBackToDeck,
    required this.onToggleLcdTime,
  });

  final CdPlayerPalette palette;
  final bool lowPower;
  final bool compactHeight;
  final bool showRemaining;
  final VoidCallback onBackToDeck;
  final VoidCallback onToggleLcdTime;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('cd-player.lyrics.stage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CdLyricsMiniHeader(
          palette: palette,
          lowPower: lowPower,
          compactHeight: compactHeight,
          showRemaining: showRemaining,
          onBackToDeck: onBackToDeck,
          onToggleLcdTime: onToggleLcdTime,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  palette.lyricsDivider,
                  palette.lyricsDivider,
                  Colors.transparent,
                ],
                stops: const [0.0, 0.12, 0.88, 1.0],
              ),
            ),
          ),
        ),
        Expanded(
          child: _CdThemedLyrics(
            palette: palette,
            compact: true,
            lowPower: lowPower,
          ),
        ),
      ],
    );
  }
}

/// Wide / landscape open-air lyrics pane placed beside the physical M-701 deck.
class _CdSideLyricsPane extends StatelessWidget {
  const _CdSideLyricsPane({required this.palette, required this.lowPower});

  final CdPlayerPalette palette;
  final bool lowPower;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('cd-player.lyrics.side-pane'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 1,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                palette.lyricsDivider,
                palette.lyricsDivider,
                Colors.transparent,
              ],
              stops: const [0.0, 0.14, 0.86, 1.0],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _CdThemedLyrics(
                palette: palette,
                compact: false,
                lowPower: lowPower,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact spinning mini-CD + title/artist header (taps smoothly back to the
/// M-701 deck) paired with a recessed M-701 mini-LCD time readout.
class _CdLyricsMiniHeader extends ConsumerWidget {
  const _CdLyricsMiniHeader({
    required this.palette,
    required this.lowPower,
    required this.compactHeight,
    required this.showRemaining,
    required this.onBackToDeck,
    required this.onToggleLcdTime,
  });

  final CdPlayerPalette palette;
  final bool lowPower;
  final bool compactHeight;
  final bool showRemaining;
  final VoidCallback onBackToDeck;
  final VoidCallback onToggleLcdTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final track = ref.watch(currentTrackProvider).value;
    final artwork = ref.watch(currentArtworkProvider).value;
    final (isPlaying, hasTrack) = ref.watch(
      playbackProvider.select((s) => (s.isPlaying, s.hasTrack)),
    );

    final title =
        track?.title ??
        l10n.pick('未装载光盘', 'No Disc Loaded', zhTw: '未裝載光碟', ja: 'ディスクなし');
    final artist = track != null && track.artists.isNotEmpty
        ? track.artists.join(' / ')
        : null;
    final discSize = compactHeight ? 34.0 : 44.0;
    final backLabel = l10n.pick(
      '返回 CD 机视图',
      'Back to CD deck',
      zhTw: '返回 CD 機檢視',
      ja: 'CD デッキに戻る',
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        compactHeight ? 2 : 4,
        18,
        compactHeight ? 6 : 10,
      ),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: backLabel,
              child: Semantics(
                button: true,
                label: artist == null
                    ? '$title，$backLabel'
                    : '$title - $artist，$backLabel',
                onTap: onBackToDeck,
                excludeSemantics: true,
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: const ValueKey('cd-player.lyrics.back-to-deck'),
                    borderRadius: BorderRadius.circular(12),
                    splashColor: palette.lyricsInk.withValues(alpha: 0.08),
                    hoverColor: palette.lyricsInk.withValues(alpha: 0.05),
                    onTap: onBackToDeck,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          _CdMiniDiscBadge(
                            key: const ValueKey('cd-player.lyrics.mini-disc'),
                            size: discSize,
                            isPlaying: isPlaying && hasTrack,
                            reducedMotion: lowPower,
                            palette: palette,
                            cover: ArtworkImage(
                              hash: artwork?.hash,
                              radius: 0,
                              placeholderSeed: track?.id.hashCode ?? 0,
                              placeholderLabel: track?.title,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: compactHeight
                                ? Text(
                                    artist == null ? title : '$title · $artist',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.lyricsInk,
                                    ),
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.1,
                                          height: 1.25,
                                          color: palette.lyricsInk,
                                        ),
                                      ),
                                      if (artist != null)
                                        Text(
                                          artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w400,
                                            height: 1.3,
                                            color: palette.lyricsInk.withValues(
                                              alpha: 0.66,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _CdMiniLcdPill(
            palette: palette,
            showRemaining: showRemaining,
            onTap: onToggleLcdTime,
          ),
        ],
      ),
    );
  }
}

/// Miniature spinning CD badge that rotates smoothly while playing and halts
/// cleanly (zero ticker callbacks) when paused or in reduced-motion mode.
class _CdMiniDiscBadge extends StatefulWidget {
  const _CdMiniDiscBadge({
    super.key,
    required this.size,
    required this.isPlaying,
    required this.reducedMotion,
    required this.palette,
    required this.cover,
  });

  final double size;
  final bool isPlaying;
  final bool reducedMotion;
  final CdPlayerPalette palette;
  final Widget cover;

  @override
  State<_CdMiniDiscBadge> createState() => _CdMiniDiscBadgeState();
}

class _CdMiniDiscBadgeState extends State<_CdMiniDiscBadge>
    with SingleTickerProviderStateMixin {
  static const double _targetOmega = 1.85;
  static const double _spinTau = 0.28;

  late final Ticker _ticker;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0.0);
  double _omega = 0.0;
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _syncMotor();
  }

  @override
  void didUpdateWidget(covariant _CdMiniDiscBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      _syncMotor();
    }
  }

  void _syncMotor() {
    if (widget.reducedMotion) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
      return;
    }
    if (widget.isPlaying) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (_omega <= 0.01) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastElapsed = elapsed;
    final target = (widget.isPlaying && !widget.reducedMotion)
        ? _targetOmega
        : 0.0;
    _omega += (target - _omega) * (1.0 - math.exp(-dt / _spinTau));
    if (target == 0.0 && _omega < 0.01) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
      return;
    }
    _angle.value = (_angle.value + _omega * dt) % (math.pi * 2);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: widget.palette.isDarkDesk ? 0.45 : 0.20,
            ),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: ValueListenableBuilder<double>(
              valueListenable: _angle,
              builder: (context, angle, child) =>
                  Transform.rotate(angle: angle, child: child),
              child: ClipOval(
                child: SizedBox.square(dimension: size, child: widget.cover),
              ),
            ),
          ),
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.square(size),
                painter: _MiniDiscOverlayPainter(palette: widget.palette),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniDiscOverlayPainter extends CustomPainter {
  const _MiniDiscOverlayPainter({required this.palette});

  final CdPlayerPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: r);

    // Subtle specular sheen + outer metallic silver polycarbonate rim.
    canvas.drawCircle(
      center,
      r - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = const SweepGradient(
          colors: [
            Color(0xB8F5F3EC),
            Color(0x5587827A),
            Color(0xCCF7F8FA),
            Color(0x55757068),
            Color(0xB8F5F3EC),
          ],
        ).createShader(rect),
    );

    // Translucent polycarbonate clear clamping ring.
    final clearR = r * 0.30;
    canvas.drawCircle(center, clearR, Paint()..color = const Color(0xCCDDD8CE));
    canvas.drawCircle(
      center,
      clearR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.black.withValues(alpha: 0.32),
    );

    // Miniature Braun spindle hub + signal-orange dot.
    canvas.drawCircle(center, r * 0.16, Paint()..color = palette.chassisBottom);
    canvas.drawCircle(center, r * 0.08, Paint()..color = palette.accentOrange);
  }

  @override
  bool shouldRepaint(_MiniDiscOverlayPainter old) => old.palette != palette;
}

/// Recessed mini M-701 LCD pill showing elapsed/remaining time (tappable to
/// toggle, matching the physical deck LCD).
class _CdMiniLcdPill extends ConsumerWidget {
  const _CdMiniLcdPill({
    required this.palette,
    required this.showRemaining,
    required this.onTap,
  });

  final CdPlayerPalette palette;
  final bool showRemaining;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (isPlaying, hasTrack, durationMs) = ref.watch(
      playbackProvider.select((s) => (s.isPlaying, s.hasTrack, s.durationMs)),
    );
    final positionMs = ref.watch(
      throttledPositionProvider.select((ms) => (ms ~/ 1000) * 1000),
    );
    final useRemaining = showRemaining && durationMs > 0;
    final displayMs = useRemaining
        ? math.max(0, durationMs - positionMs)
        : positionMs;
    final text = hasTrack
        ? '${useRemaining ? '-' : ''}${formatLyricTimestamp(displayMs)}'
        : '--:--';
    final l10n = context.l10n;
    final hint = l10n.pick(
      '点击切换已播时间与剩余时间',
      'Tap to toggle elapsed and remaining time',
      zhTw: '點擊切換已播時間與剩餘時間',
      ja: 'タップして経過時間と残り時間を切り替え',
    );

    return Tooltip(
      message: hint,
      child: Semantics(
        button: true,
        label: l10n.pick(
          'CD 时间显示',
          'CD time display',
          zhTw: 'CD 時間顯示',
          ja: 'CD 時間表示',
        ),
        value: text,
        hint: hint,
        onTap: onTap,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: const ValueKey('cd-player.lyrics.mini-lcd'),
            onTap: onTap,
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: palette.lcdBg,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.55),
                  width: 0.9,
                ),
                boxShadow: [
                  BoxShadow(
                    color: palette.chassisRimHighlight.withValues(
                      alpha: palette.isDarkDesk ? 0.25 : 0.65,
                    ),
                    offset: const Offset(0, 1),
                    blurRadius: 0.5,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isPlaying
                          ? palette.accentOrange
                          : palette.lcdSegmentOn.withValues(
                              alpha: hasTrack ? 0.45 : 0.20,
                            ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                      fontFeatures: LekisText.tabularFigures,
                      color: palette.lcdSegmentOn,
                      shadows: [Shadow(color: palette.lcdGlow, blurRadius: 6)],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
