// The shareable lyrics card: a few lines of the song set in editorial type
// over one of four looks, with the cover, title, artist and a small Lekis
// mark. It is laid out at a fixed logical size (360 dp wide) so the exported
// PNG looks the same on every device; the sheet scales the preview to fit.

import 'dart:ui' as ui;

import 'package:lekis/src/bridge/dto.dart' show PaletteDto;
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/now_playing/lyric_typography.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Visual looks of the lyrics card.
enum LyricsPosterTheme {
  /// Deep gradient tinted from the cover palette.
  albumGradient,

  /// Translucent glass panel over the blurred cover.
  frostedGlass,

  /// Warm paper, a faint grid and one orange accent (Braun / Dieter Rams).
  braunEditorial,

  /// Pure black, high contrast, nothing else.
  darkOled,
}

/// Card proportions.
enum LyricsPosterAspect {
  /// 1:1, for feeds and chats.
  square(1),

  /// 9:16, for stories.
  story(9 / 16);

  const LyricsPosterAspect(this.ratio);

  /// Width / height.
  final double ratio;

  /// Logical card size; exported at 3× (1080 px wide).
  Size get size => Size(LyricsPosterCard.width, LyricsPosterCard.width / ratio);
}

/// One lyric line on the card.
@immutable
class LyricsPosterLine {
  const LyricsPosterLine(this.text, {this.translation});

  final String text;

  /// Secondary line (translation / romanisation), when the lyrics have one.
  final String? translation;

  @override
  bool operator ==(Object other) =>
      other is LyricsPosterLine &&
      other.text == text &&
      other.translation == translation;

  @override
  int get hashCode => Object.hash(text, translation);
}

/// Most lines one card holds.
const int lyricsPosterMaxLines = 5;

/// Plain-text quote of [lines]: “line\nline”\n— Title, Artist.
String lyricsPosterQuote(
  List<LyricsPosterLine> lines, {
  required String title,
  required String artist,
  bool includeTranslation = false,
}) {
  final body = [
    for (final line in lines) ...[
      line.text.trim(),
      if (includeTranslation &&
          line.translation != null &&
          line.translation!.trim().isNotEmpty)
        line.translation!.trim(),
    ],
  ].join('\n');
  final credit = [
    if (title.trim().isNotEmpty) title.trim(),
    if (artist.trim().isNotEmpty) artist.trim(),
  ].join(', ');
  return credit.isEmpty ? '“$body”' : '“$body”\n— $credit';
}

/// The colours one look resolves to.
@immutable
class _PosterInk {
  const _PosterInk({
    required this.ink,
    required this.muted,
    required this.accent,
    required this.rule,
    this.background,
    this.gradient,
  });

  final Color ink;
  final Color muted;
  final Color accent;
  final Color rule;
  final Color? background;
  final Gradient? gradient;
}

// Braun paper palette, shared with the CD player's warm-oak deck.
const Color _paper = Color(0xFFF6F2E7);
const Color _paperInk = Color(0xFF2B2823);
const Color _paperMuted = Color(0xFF6B6458);
const Color _braunOrange = Color(0xFFFF781C);

/// The lyrics card itself. Wrap it in a [RepaintBoundary] to export it.
class LyricsPosterCard extends StatelessWidget {
  const LyricsPosterCard({
    super.key,
    required this.lines,
    required this.title,
    required this.artist,
    this.theme = LyricsPosterTheme.albumGradient,
    this.aspect = LyricsPosterAspect.square,
    this.artworkHash,
    this.palette,
    this.placeholderSeed = 0,
    this.showTranslation = false,
  });

  /// Logical card width (1080 px at the 3× export ratio).
  static const double width = 360;

  final List<LyricsPosterLine> lines;
  final String title;
  final String artist;
  final LyricsPosterTheme theme;
  final LyricsPosterAspect aspect;

  /// Cover hash; `null` paints the app's placeholder artwork.
  final String? artworkHash;

  /// Cover palette for [LyricsPosterTheme.albumGradient].
  final PaletteDto? palette;
  final int placeholderSeed;
  final bool showTranslation;

  _PosterInk _resolve() {
    switch (theme) {
      case LyricsPosterTheme.albumGradient:
        final p =
            palette ?? placeholderPalette(placeholderSeed, Brightness.dark);
        final tint = NowPlayingTint.resolve(p, const ColorScheme.dark());
        final primary = Color(0xFF000000 | (p.primary & 0xFFFFFF));
        final secondary = Color(0xFF000000 | (p.secondary & 0xFFFFFF));
        return _PosterInk(
          ink: tint.foreground,
          muted: tint.foreground.withValues(alpha: 0.68),
          accent: tint.primary,
          rule: tint.foreground.withValues(alpha: 0.18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(const Color(0x66000000), primary),
              Color.alphaBlend(const Color(0x9E000000), secondary),
              Color.alphaBlend(const Color(0xD6000000), primary),
            ],
            stops: const [0, 0.55, 1],
          ),
        );
      case LyricsPosterTheme.frostedGlass:
        return const _PosterInk(
          ink: Color(0xFFFFFFFF),
          muted: Color(0xB3FFFFFF),
          accent: Color(0xFFFFFFFF),
          rule: Color(0x40FFFFFF),
          background: Color(0xFF15121C),
        );
      case LyricsPosterTheme.braunEditorial:
        return const _PosterInk(
          ink: _paperInk,
          muted: _paperMuted,
          accent: _braunOrange,
          rule: Color(0x1F2B2823),
          background: _paper,
        );
      case LyricsPosterTheme.darkOled:
        return const _PosterInk(
          ink: Color(0xFFFFFFFF),
          muted: Color(0x8CFFFFFF),
          accent: Color(0xFFFFFFFF),
          rule: Color(0x29FFFFFF),
          background: Color(0xFF000000),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = aspect.size;
    final ink = _resolve();
    final story = aspect == LyricsPosterAspect.story;
    final glass = theme == LyricsPosterTheme.frostedGlass;
    final radius = BorderRadius.circular(LekisRadius.xl);
    final media = MediaQuery.maybeOf(context) ?? const MediaQueryData();

    Widget content = _PosterLayout(
      lines: lines,
      title: title,
      artist: artist,
      story: story,
      theme: theme,
      ink: ink,
      artwork: ArtworkImage(
        hash: artworkHash,
        radius: story ? LekisRadius.lg : LekisRadius.md,
        placeholderSeed: placeholderSeed,
        placeholderLabel: title,
      ),
      showTranslation: showTranslation,
    );
    final pad = story ? 32.0 : 28.0;
    if (glass) {
      content = Padding(
        padding: EdgeInsets.all(story ? 20 : 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0x24FFFFFF),
            borderRadius: BorderRadius.circular(LekisRadius.lg + 4),
            border: Border.all(color: const Color(0x47FFFFFF)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x33FFFFFF), Color(0x0DFFFFFF)],
            ),
          ),
          child: Padding(padding: EdgeInsets.all(pad - 12), child: content),
        ),
      );
    } else {
      content = Padding(padding: EdgeInsets.all(pad), child: content);
    }

    return Semantics(
      container: true,
      label: context.l10n.arb.nowPlayingLyricsPosterPreview,
      child: MediaQuery(
        // A fixed design: the system text size must not reflow the card, and
        // covers decode at the 3× export density.
        data: media.copyWith(
          textScaler: TextScaler.noScaling,
          devicePixelRatio: 3,
        ),
        child: SizedBox.fromSize(
          size: size,
          child: ClipRRect(
            borderRadius: radius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ink.background,
                gradient: ink.gradient,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (glass) ...[
                    _BlurredCover(
                      hash: artworkHash,
                      seed: placeholderSeed,
                      size: size,
                    ),
                    const ColoredBox(color: Color(0x47000000)),
                  ],
                  if (theme == LyricsPosterTheme.braunEditorial)
                    const CustomPaint(
                      painter: _GridPainter(color: Color(0x142B2823)),
                    ),
                  if (theme == LyricsPosterTheme.albumGradient)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(-0.8, -0.9),
                          radius: 1.1,
                          colors: [Color(0x1FFFFFFF), Color(0x00FFFFFF)],
                        ),
                      ),
                    ),
                  content,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterLayout extends StatelessWidget {
  const _PosterLayout({
    required this.lines,
    required this.title,
    required this.artist,
    required this.story,
    required this.theme,
    required this.ink,
    required this.artwork,
    required this.showTranslation,
  });

  final List<LyricsPosterLine> lines;
  final String title;
  final String artist;
  final bool story;
  final LyricsPosterTheme theme;
  final _PosterInk ink;
  final Widget artwork;
  final bool showTranslation;

  @override
  Widget build(BuildContext context) {
    final editorial = theme == LyricsPosterTheme.braunEditorial;
    final titleStyle = TextStyle(
      color: ink.ink,
      fontSize: story ? 17 : 14,
      fontWeight: FontWeight.w700,
      height: 1.25,
      letterSpacing: -0.2,
    );
    final artistStyle = TextStyle(
      color: ink.muted,
      fontSize: story ? 13 : 12,
      fontWeight: FontWeight.w500,
      height: 1.3,
    );
    final credit = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: lyricTextStyleFor(title, titleStyle),
        ),
        if (artist.isNotEmpty)
          Text(
            artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: lyricTextStyleFor(artist, artistStyle),
          ),
      ],
    );
    final lyrics = Expanded(
      child: _PosterLyrics(
        lines: lines,
        ink: ink,
        story: story,
        editorial: editorial,
        showTranslation: showTranslation,
      ),
    );
    final mark = _PosterMark(ink: ink, editorial: editorial);

    if (story) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          mark,
          const SizedBox(height: LekisSpacing.xl),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox.square(dimension: 132, child: artwork),
          ),
          const SizedBox(height: LekisSpacing.xl),
          lyrics,
          const SizedBox(height: LekisSpacing.xl),
          if (editorial) _Rule(color: ink.ink),
          if (editorial) const SizedBox(height: LekisSpacing.md),
          credit,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox.square(dimension: 48, child: artwork),
            const SizedBox(width: LekisSpacing.md),
            Expanded(child: credit),
          ],
        ),
        const SizedBox(height: LekisSpacing.lg),
        if (editorial) _Rule(color: ink.ink),
        if (editorial) const SizedBox(height: LekisSpacing.md),
        lyrics,
        const SizedBox(height: LekisSpacing.md),
        mark,
      ],
    );
  }
}

/// The selected lines, scaled down (never clipped) when they run long.
class _PosterLyrics extends StatelessWidget {
  const _PosterLyrics({
    required this.lines,
    required this.ink,
    required this.story,
    required this.editorial,
    required this.showTranslation,
  });

  final List<LyricsPosterLine> lines;
  final _PosterInk ink;
  final bool story;
  final bool editorial;
  final bool showTranslation;

  @override
  Widget build(BuildContext context) {
    final size = story ? 27.0 : 22.0;
    final lineStyle = TextStyle(
      color: ink.ink,
      fontSize: size,
      fontWeight: editorial ? FontWeight.w700 : FontWeight.w800,
      height: 1.22,
      letterSpacing: editorial ? -0.6 : -0.3,
    );
    final translationStyle = TextStyle(
      color: ink.muted,
      fontSize: size * 0.6,
      fontWeight: FontWeight.w500,
      height: 1.3,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < lines.length; i++) ...[
                  if (i > 0) SizedBox(height: story ? 14 : 10),
                  Text(
                    lines[i].text,
                    style: lyricTextStyleFor(lines[i].text, lineStyle),
                  ),
                  if (showTranslation &&
                      (lines[i].translation?.trim().isNotEmpty ?? false)) ...[
                    const SizedBox(height: LekisSpacing.xxs),
                    Text(
                      lines[i].translation!.trim(),
                      style: lyricTextStyleFor(
                        lines[i].translation!,
                        translationStyle,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Small Lekis signature: an accent glyph and the brand in spaced caps.
class _PosterMark extends StatelessWidget {
  const _PosterMark({required this.ink, required this.editorial});

  final _PosterInk ink;
  final bool editorial;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (editorial)
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: ink.accent,
              shape: BoxShape.circle,
            ),
          )
        else
          Icon(Icons.graphic_eq_rounded, size: 13, color: ink.accent),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            context.l10n.appName.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink.muted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 1.2, child: ColoredBox(color: color));
}

/// Fills the card with a heavily blurred copy of the cover.
class _BlurredCover extends StatelessWidget {
  const _BlurredCover({
    required this.hash,
    required this.seed,
    required this.size,
  });

  final String? hash;
  final int seed;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final side = size.longestSide * 1.25;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: 36,
        sigmaY: 36,
        tileMode: TileMode.clamp,
      ),
      child: OverflowBox(
        maxWidth: side,
        maxHeight: side,
        child: SizedBox.square(
          dimension: side,
          child: ArtworkImage(hash: hash, radius: 0, placeholderSeed: seed),
        ),
      ),
    );
  }
}

/// The faint editorial grid of the Braun look.
class _GridPainter extends CustomPainter {
  const _GridPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.5;
    const step = LyricsPosterCard.width / 12;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.color != color;
}
