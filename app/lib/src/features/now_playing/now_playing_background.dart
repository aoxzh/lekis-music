import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/now_playing_backdrop.dart';
import 'package:lekis/src/features/now_playing/now_playing_route.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

Color _rgb(int v) => Color(0xFF000000 | (v & 0xFFFFFF));

/// The [LekisNowPlaying.gradientColors] fallback colours for [palette]
/// (chosen by the core), padded from primary/secondary if short; dark ambient
/// theme colours when there is no palette.
List<Color> gradientColorsFor(PaletteDto? palette, BuildContext context) {
  final n = LekisNowPlaying.gradientColors;
  if (palette == null) {
    final c = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    return [c.accentSoft, scheme.surface, c.surfaceVariant, c.accentSoft];
  }
  final src = [
    for (final v in palette.gradient) _rgb(v),
    _rgb(palette.primary),
    _rgb(palette.secondary),
  ];
  return [for (var i = 0; i < n; i++) src[i % src.length]];
}

/// Apple Music-inspired fluid Now Playing background:
/// 1. 3 oversized, compositionally offset & rotated layers of the actual album
///    cover with boosted colour saturation (~1.45x) and heavy Gaussian blur
///    (or a smooth ambient gradient fallback when there is no cover);
/// 2. a subtle slow breathing drift while playing (automatically paused when
///    paused, covered, or in low-power / reduced-motion mode so idle GPU is 0%);
/// 3. a silky adaptive dark contrast scrim + radial vignette (no coarse grain).
class NowPlayingBackground extends ConsumerStatefulWidget {
  const NowPlayingBackground({super.key, required this.lowPower});

  final bool lowPower;

  @override
  ConsumerState<NowPlayingBackground> createState() =>
      _NowPlayingBackgroundState();
}

class _NowPlayingBackgroundState extends ConsumerState<NowPlayingBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cycle = AnimationController(
    vsync: this,
    duration: LekisNowPlaying.gradientCycle,
  );

  /// False while the Now Playing route is still opening / closing.
  bool _settled = true;

  /// False when another route (sheet, dialog, equalizer) covers this page.
  bool _isCurrentRoute = true;

  /// False while playback is paused/idle so the GPU sleeps cleanly.
  bool _isPlaying = false;

  /// True when the OS / app requests reduced motion.
  bool _disableAnimations = false;

  bool get _staticMode => widget.lowPower || _disableAnimations;

  /// The mesh drifts only when visible and actively playing.
  void _syncCycle() {
    if (_staticMode || !_settled || !_isCurrentRoute || !_isPlaying) {
      _cycle.stop();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void initState() {
    super.initState();
    _isPlaying = ref.read(playbackProvider.select((s) => s.isPlaying));
    ref.listenManual<bool>(playbackProvider.select((s) => s.isPlaying), (
      _,
      playing,
    ) {
      if (_isPlaying == playing) return;
      _isPlaying = playing;
      _syncCycle();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settled = NowPlayingMotion.settledOf(context);
    _isCurrentRoute = ModalRoute.isCurrentOf(context) ?? true;
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _syncCycle();
  }

  @override
  void didUpdateWidget(covariant NowPlayingBackground old) {
    super.didUpdateWidget(old);
    _syncCycle();
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artwork = ref.watch(currentArtworkProvider).value;
    final palette = ref.watch(
      nowPlayingPaletteProvider(Theme.of(context).brightness),
    );
    final colors = gradientColorsFor(palette, context);
    final tint = NowPlayingTint.resolve(palette, Theme.of(context).colorScheme);
    final staticMode = _staticMode;

    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Color.alphaBlend(const Color(0xC009090D), colors.first),
          ),
          NowPlayingBackdrop(
            hash: artwork?.hash,
            colors: colors,
            scrim: tint.scene,
            protectionOpacity: tint.protectionOpacity,
            cycle: staticMode ? const AlwaysStoppedAnimation(0) : _cycle,
            crossfade: staticMode
                ? Duration.zero
                : LekisMotion.backgroundCrossfade,
          ),
        ],
      ),
    );
  }
}
