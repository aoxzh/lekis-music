import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/press_feedback.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Scale applied to artwork under the mouse / finger.
const double _hoverScale = 1.03;
const double _pressScale = 0.97;

/// Hover / press feedback shared by artwork cards: gentle scale + ink.
class ArtworkCardFrame extends StatefulWidget {
  const ArtworkCardFrame({
    super.key,
    required this.onTap,
    required this.artwork,
    required this.title,
    this.subtitle,
    this.selected = false,
    this.semanticLabel,
    this.menu,
  });

  final VoidCallback onTap;
  final Widget artwork;
  final String title;
  final String? subtitle;
  final bool selected;
  final String? semanticLabel;
  final Widget? menu;

  /// Height of the text block below the artwork (for fixed-height shelves).
  static double textBlockHeight(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double lineOf(TextStyle? s) {
      final size = s?.fontSize ?? 14;
      return scaler.scale(size) * (s?.height ?? 1.3);
    }

    // The extra 2 px absorb sub-pixel rounding between the computed line boxes
    // and the text layout; without it the shelf overflows by exactly 1 px.
    return LekisSpacing.sm +
        lineOf(t.titleSmall) +
        lineOf(t.bodySmall) +
        LekisSpacing.xxs;
  }

  @override
  State<ArtworkCardFrame> createState() => _ArtworkCardFrameState();
}

class _ArtworkCardFrameState extends State<ArtworkCardFrame> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final reduceMotion = lekisReduceMotion(context);
    final scale = reduceMotion
        ? 1.0
        : _pressed
        ? _pressScale
        : _hovered
        ? _hoverScale
        : 1.0;
    return RepaintBoundary(
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.semanticLabel ?? widget.title,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: FocusableActionDetector(
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    widget.onTap();
                    return null;
                  },
                ),
              },
              onShowFocusHighlight: (v) => setState(() => _hovered = v),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      AnimatedScale(
                        scale: scale,
                        duration: reduceMotion
                            ? Duration.zero
                            : LekisMotion.fast,
                        curve: Curves.easeOutCubic,
                        child: RepaintBoundary(
                          child: DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                LekisRadius.artworkGrid,
                              ),
                              border: widget.selected
                                  ? Border.all(
                                      color: colors.accent,
                                      width: LekisSpacing.xxs,
                                    )
                                  : null,
                            ),
                            child: widget.artwork,
                          ),
                        ),
                      ),
                      if (widget.menu != null)
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: Material(
                            type: MaterialType.transparency,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.surfaceElevated.withValues(
                                      alpha: 0.91,
                                    ),
                                  ),
                                  child: const SizedBox.square(
                                    dimension:
                                        LekisSpacing.xl + LekisSpacing.xs,
                                  ),
                                ),
                                widget.menu!,
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: LekisSpacing.sm),
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  if (widget.subtitle != null)
                    Text(
                      widget.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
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

/// Hero tag for an album cover. [scope] tells apart the places one album
/// can appear on the same page (grid, an artist's shelf, ...), so tags stay
/// unique within a route.
@immutable
class AlbumHeroTag {
  const AlbumHeroTag(this.albumId, this.scope);

  final int albumId;
  final Object scope;

  @override
  bool operator ==(Object other) =>
      other is AlbumHeroTag && other.albumId == albumId && other.scope == scope;

  @override
  int get hashCode => Object.hash(albumId, scope);
}

/// Album cover that flies between a card and the album page.
///
/// During the flight the corner radius and shadow are interpolated between
/// the two ends, and the image is laid out at the destination size and
/// scaled, so the same thumbnail is shown the whole way (no reload flicker).
class AlbumArtHero extends StatelessWidget {
  const AlbumArtHero({
    super.key,
    required this.album,
    required this.tag,
    this.radius,
    this.elevation = 0,
    this.landing = false,
  });

  final AlbumDto album;

  /// The page end of the flight (album detail). Its spot stays empty while
  /// the cover is in the air: a grey tile waiting there reads as a ghost of
  /// the cover before it lands.
  final bool landing;

  /// `null` → no hero (e.g. the detail pane of a two-pane layout).
  final Object? tag;

  /// Fixed corner radius; `null` → [LekisRadius.artworkFor] the side.
  final double? radius;
  final double elevation;

  double _radiusFor(double side) => radius ?? LekisRadius.artworkFor(side);

  static Widget _frame(
    BuildContext context,
    AlbumDto album,
    double radius,
    double elevation,
  ) => Material(
    type: elevation > 0 ? MaterialType.canvas : MaterialType.transparency,
    color: elevation > 0 ? context.lekisColors.surfaceVariant : null,
    elevation: elevation,
    shadowColor: context.lekisColors.scrim,
    borderRadius: BorderRadius.circular(radius),
    child: AlbumArtwork(album: album, radius: radius),
  );

  static Widget _shuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    final fromBox = fromHeroContext.findRenderObject();
    final toBox = toHeroContext.findRenderObject();
    final from = fromHeroContext.findAncestorWidgetOfExactType<AlbumArtHero>();
    final to = toHeroContext.findAncestorWidgetOfExactType<AlbumArtHero>();
    if (from == null ||
        to == null ||
        fromBox is! RenderBox ||
        toBox is! RenderBox) {
      return (toHeroContext.widget as Hero).child;
    }
    // animation runs 0 → 1 towards the pushed page in both directions.
    final push = direction == HeroFlightDirection.push;
    final card = push ? from : to;
    final page = push ? to : from;
    final cardSide = (push ? fromBox : toBox).size.width;
    final pageSide = (push ? toBox : fromBox).size.width;
    final cardRadius = card._radiusFor(cardSide);
    final pageRadius = page._radiusFor(pageSide);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final t = animation.value;
          final side = constraints.biggest.shortestSide;
          // Fly the card's own artwork: it is already decoded at card size,
          // while the page-size image may not be yet on a first open (the
          // shuttle would fly an empty tile and the cover pop in after).
          final scale = side <= 0 ? 1.0 : cardSide / side;
          final r = lerpDouble(cardRadius, pageRadius, t)! * scale;
          final e = lerpDouble(card.elevation, page.elevation, t)!;
          return FittedBox(
            child: SizedBox.square(
              dimension: cardSide,
              child: _frame(context, card.album, r, e * scale),
            ),
          );
        },
      ),
    );
  }

  /// Straight-line flight (the default Material arc swoops on a grid → page
  /// path; a card that opens grows towards its spot).
  static RectTween _rectTween(Rect? begin, Rect? end) =>
      RectTween(begin: begin, end: end);

  /// What stays behind while the cover is in the air: an empty artwork slot
  /// rather than a hole in the grid; nothing at the landing spot on the page.
  Widget _placeholder(BuildContext context, Size size, Widget child) {
    if (landing) return SizedBox.fromSize(size: size);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.lekisColors.surfaceVariant,
        borderRadius: BorderRadius.circular(_radiusFor(size.shortestSide)),
      ),
      child: SizedBox.fromSize(size: size),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Reduced motion: no flight; the page simply fades in.
    final t = lekisReduceMotion(context) ? null : tag;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        final content = _frame(context, album, _radiusFor(side), elevation);
        if (t == null) return content;
        return Hero(
          tag: t,
          createRectTween: _rectTween,
          flightShuttleBuilder: _shuttle,
          placeholderBuilder: _placeholder,
          child: content,
        );
      },
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.album,
    required this.onTap,
    this.selected = false,
    this.heroTag,
    this.useListedArtwork = false,
    this.compact = false,
    this.menu,
  });

  final AlbumDto album;
  final VoidCallback onTap;
  final bool selected;
  final bool useListedArtwork;
  final bool compact;
  final Widget? menu;

  /// Pass the same tag to `AlbumDetailPage.route` for a cover flight.
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      album.artistLine,
      if (!compact && album.year != null) '${album.year}',
    ].where((s) => s.isNotEmpty).join(' · ');
    return ArtworkCardFrame(
      onTap: onTap,
      selected: selected,
      menu: menu,
      artwork: AspectRatio(
        aspectRatio: 1,
        child: useListedArtwork
            ? ArtworkImage(
                hash: album.artworkHash,
                radius: compact ? LekisRadius.sm : LekisRadius.artworkGrid,
                placeholderSeed: album.id,
                placeholderIcon: Icons.album_rounded,
                placeholderLabel: album.title,
              )
            : AlbumArtHero(
                album: album,
                tag: heroTag,
                radius: compact ? LekisRadius.sm : LekisRadius.artworkGrid,
              ),
      ),
      title: album.title,
      subtitle: subtitle.isEmpty ? null : subtitle,
    );
  }
}

/// 高效列表模式下的专辑行（固定高度，适合大曲库快速浏览）。
class AlbumListTile extends StatelessWidget {
  const AlbumListTile({
    super.key,
    required this.album,
    required this.onTap,
    this.selected = false,
    this.useListedArtwork = false,
    this.heroTag,
    this.menu,
  });

  static double get extent => LekisSizes.listArtwork + LekisSpacing.sm * 2;

  /// 自适应大字号的行高，保证 2.0× 系统字体缩放下也不裁切。
  static double extentOf(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double lineOf(TextStyle? s, double fallback) =>
        scaler.scale(s?.fontSize ?? fallback) * (s?.height ?? 1.3);
    final textHeight =
        lineOf(t.bodyLarge, 16) + lineOf(t.bodySmall, 12) + LekisSpacing.md;
    return math.max(extent, textHeight);
  }

  final AlbumDto album;
  final VoidCallback onTap;
  final bool selected;
  final bool useListedArtwork;
  final Object? heroTag;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final l10n = context.l10n;
    final meta = [
      if (album.artistLine.isNotEmpty) album.artistLine,
      if (album.year != null) '${album.year}',
      if (album.trackCount > 0)
        l10n.arb.librarySongCountShort(album.trackCount),
    ].join(' · ');

    return RepaintBoundary(
      child: PressFeedback(
        child: InkWell(
          borderRadius: BorderRadius.circular(LekisRadius.sm),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              color: selected ? colors.accentSoft : null,
              borderRadius: BorderRadius.circular(LekisRadius.sm),
            ),
            padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: LekisSizes.listArtwork,
                  child: useListedArtwork
                      ? ArtworkImage(
                          hash: album.artworkHash,
                          size: LekisSizes.listArtwork,
                          radius: LekisRadius.artworkList,
                          placeholderSeed: album.id,
                          placeholderIcon: Icons.album_rounded,
                          placeholderLabel: album.title,
                        )
                      : AlbumArtHero(
                          album: album,
                          tag: heroTag,
                          radius: LekisRadius.artworkList,
                        ),
                ),
                const SizedBox(width: LekisSpacing.md),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        album.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (menu != null)
                  menu!
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AlbumCardPlaceholder extends StatelessWidget {
  const AlbumCardPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceVariant,
              borderRadius: BorderRadius.circular(LekisRadius.artworkGrid),
            ),
          ),
        ),
      ],
    );
  }
}
