part of 'skeleton.dart';

// ---------------------------------------------------------------------------
// Composites matching real widgets
// ---------------------------------------------------------------------------

/// Pseudo-random but stable line widths, so a list of skeleton rows reads
/// like text rather than a barcode.
double _lineFactor(int index, {double min = 0.35, double max = 0.7}) {
  const steps = [0.62, 0.41, 0.78, 0.53, 0.69, 0.47, 0.84, 0.58];
  return min + (max - min) * steps[index % steps.length];
}

/// Height of one line box of [style] at the current text scale.
double _lineBox(BuildContext context, TextStyle? style) {
  final size = style?.fontSize ?? 14;
  return MediaQuery.textScalerOf(context).scale(size) * (style?.height ?? 1.3);
}

/// A text-line skeleton vertically centred in the line box of [style].
class _TextLine extends StatelessWidget {
  const _TextLine({required this.style, required this.widthFactor});

  final TextStyle? style;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    final box = _lineBox(context, style);
    final glyph = MediaQuery.textScalerOf(context)
        .scale((style?.fontSize ?? 14) * 0.72);
    return SizedBox(
      height: box,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: LekisSkeleton.line(
          widthFactor: widthFactor,
          height: math.min(glyph, box),
        ),
      ),
    );
  }
}

/// Skeleton of a [TrackTile]: same fixed height, padding and artwork slot.
class SkeletonTrackTile extends StatelessWidget {
  const SkeletonTrackTile({
    super.key,
    this.index = 0,
    this.showArtwork = true,
    this.numbered = false,
  });

  /// Row index; varies the line widths.
  final int index;
  final bool showArtwork;

  /// Album / playlist rows: a track number instead of artwork.
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget leading;
    if (numbered) {
      leading = const SizedBox(
        width: LekisSizes.listArtwork,
        child: Center(child: LekisSkeleton.line(width: LekisSpacing.lg)),
      );
    } else if (showArtwork) {
      leading = const LekisSkeleton(
        width: LekisSizes.listArtwork,
        height: LekisSizes.listArtwork,
        radius: LekisRadius.artworkList,
      );
    } else {
      leading = const SizedBox.shrink();
    }
    return SizedBox(
      height: TrackTile.extent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
        child: Row(
          children: [
            leading,
            const SizedBox(width: LekisSpacing.md),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TextLine(
                    style: theme.textTheme.bodyLarge,
                    widthFactor: _lineFactor(index, min: 0.4, max: 0.75),
                  ),
                  _TextLine(
                    style: theme.textTheme.bodySmall,
                    widthFactor: _lineFactor(index + 3, min: 0.25, max: 0.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: LekisSpacing.md),
            const LekisSkeleton.line(width: LekisSpacing.xxl, height: 10),
          ],
        ),
      ),
    );
  }
}

/// [count] [SkeletonTrackTile]s in a column (for a box inside a sliver
/// list, e.g. below a detail header).
class SkeletonTrackList extends StatelessWidget {
  const SkeletonTrackList({
    super.key,
    this.count = 8,
    this.numbered = false,
    this.padding = EdgeInsets.zero,
  });

  final int count;
  final bool numbered;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          SkeletonTrackTile(index: i, numbered: numbered),
      ],
    ),
  );
}

/// A page-filling, non-scrolling list of [SkeletonTrackTile]s with the
/// standard track list insets (gutter − sm).
class SkeletonTrackListView extends StatelessWidget {
  const SkeletonTrackListView({
    super.key,
    this.top = 0,
    this.header,
    this.numbered = false,
  });

  final double top;
  final Widget? header;

  /// Album / playlist rows (see [SkeletonTrackTile.numbered]).
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutterOf(context);
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        if (header != null) SliverToBoxAdapter(child: header),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            gutter - LekisSpacing.sm,
            top,
            gutter - LekisSpacing.sm,
            0,
          ),
          sliver: SliverFixedExtentList.builder(
            itemExtent: TrackTile.extent,
            itemCount: 40,
            itemBuilder: (context, i) =>
                SkeletonTrackTile(index: i, numbered: numbered),
          ),
        ),
      ],
    );
  }
}

/// Skeleton of an album / artwork card ([ArtworkCardFrame] + square cover):
/// square cover, then title and subtitle lines in their real line boxes.
class SkeletonAlbumCard extends StatelessWidget {
  const SkeletonAlbumCard({super.key, this.index = 0});

  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const AspectRatio(
          aspectRatio: 1,
          child: LekisSkeleton(radius: LekisRadius.artworkGrid),
        ),
        const SizedBox(height: LekisSpacing.sm),
        _TextLine(
          style: theme.textTheme.titleSmall,
          widthFactor: _lineFactor(index, min: 0.55, max: 0.9),
        ),
        _TextLine(
          style: theme.textTheme.bodySmall,
          widthFactor: _lineFactor(index + 5, min: 0.35, max: 0.65),
        ),
      ],
    );
  }
}

/// Skeleton of an [ArtworkShelf]: same title row, card width and height.
class SkeletonShelf extends StatelessWidget {
  const SkeletonShelf({super.key, this.titleWidth = 96});

  final double titleWidth;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutterOf(context);
    final safe = MediaQuery.paddingOf(context);
    final startPad = gutter + safe.left;
    final endPad = gutter + safe.right;
    final theme = Theme.of(context);
    final textBlock =
        LekisSpacing.sm +
        _lineBox(context, theme.textTheme.titleSmall) +
        _lineBox(context, theme.textTheme.bodySmall) +
        LekisSpacing.xxs;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - startPad - endPad;
        final width = shelfCardWidth(available);
        final count = available.isFinite
            ? (available / (width + LekisSpacing.lg)).ceil() + 1
            : 3;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                startPad,
                LekisSpacing.xl,
                endPad,
                LekisSpacing.sm,
              ),
              child: SizedBox(
                height: LekisSizes.touchTargetMin,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: LekisSkeleton.line(
                    width: titleWidth,
                    height: LekisSpacing.lg + LekisSpacing.xxs,
                  ),
                ),
              ),
            ),
            SizedBox(
              height: width + textBlock,
              child: ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.topStart,
                  maxWidth: double.infinity,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(start: startPad),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < count; i++) ...[
                          if (i > 0) const SizedBox(width: LekisSpacing.lg),
                          SizedBox(
                            width: width,
                            child: SkeletonAlbumCard(index: i),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A generic two-line list row: square / circle leading, title and
/// subtitle lines (playlists, podcasts, artists, stats).
class SkeletonListTile extends StatelessWidget {
  const SkeletonListTile({
    super.key,
    this.index = 0,
    this.height = 72,
    this.leadingSize = LekisSizes.listArtwork,
    this.circle = false,
    this.subtitle = true,
    this.padding = const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
  });

  final int index;
  final double height;
  final double leadingSize;
  final bool circle;
  final bool subtitle;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (circle)
              LekisSkeleton.circle(size: leadingSize)
            else
              LekisSkeleton(
                width: leadingSize,
                height: leadingSize,
                radius: LekisRadius.artworkList,
              ),
            const SizedBox(width: LekisSpacing.lg),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TextLine(
                    style: theme.textTheme.bodyLarge,
                    widthFactor: _lineFactor(index, min: 0.35, max: 0.7),
                  ),
                  if (subtitle)
                    _TextLine(
                      style: theme.textTheme.bodyMedium,
                      widthFactor: _lineFactor(index + 3, min: 0.25, max: 0.5),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A page-filling, non-scrolling column of [SkeletonListTile]s.
class SkeletonListView extends StatelessWidget {
  const SkeletonListView({
    super.key,
    this.padding = EdgeInsets.zero,
    this.itemHeight = 72,
    this.circle = false,
    this.subtitle = true,
  });

  final EdgeInsetsGeometry padding;
  final double itemHeight;
  final bool circle;
  final bool subtitle;

  @override
  Widget build(BuildContext context) => ListView.builder(
    physics: const NeverScrollableScrollPhysics(),
    padding: padding,
    itemExtent: itemHeight,
    itemCount: 30,
    itemBuilder: (context, i) => SkeletonListTile(
      index: i,
      height: itemHeight,
      circle: circle,
      subtitle: subtitle,
    ),
  );
}
