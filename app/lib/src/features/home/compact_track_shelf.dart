import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart'
    show formatDuration;
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Compact multi-row horizontal track shelf (up to 3 tracks per column),
/// contrasting cleanly with full-size album cover shelves above it.
class CompactTrackShelf extends ConsumerStatefulWidget {
  const CompactTrackShelf({
    super.key,
    required this.title,
    required this.tracks,
    this.trailing,
    this.rowsPerColumn = 3,
  });

  final String title;
  final List<TrackRowDto> tracks;
  final Widget? trailing;
  final int rowsPerColumn;

  @override
  ConsumerState<CompactTrackShelf> createState() => _CompactTrackShelfState();
}

class _CompactTrackShelfState extends ConsumerState<CompactTrackShelf> {
  final _controller = ScrollController();
  bool _canPrev = false;
  bool _canNext = true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncEdges);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncEdges());
  }

  @override
  void didUpdateWidget(CompactTrackShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tracks.length != widget.tracks.length ||
        oldWidget.rowsPerColumn != widget.rowsPerColumn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncEdges());
    }
  }

  void _syncEdges() {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final prev = pos.pixels > pos.minScrollExtent + 1;
    final next = pos.pixels < pos.maxScrollExtent - 1;
    if (prev != _canPrev || next != _canNext) {
      setState(() {
        _canPrev = prev;
        _canNext = next;
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncEdges);
    _controller.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final target = (pos.pixels + direction * pos.viewportDimension * 0.8).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: LekisMotion.settleDuration(LekisMotion.springStandard),
      curve: LekisSpringCurve(LekisMotion.springStandard),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    if (tracks.isEmpty) return const SizedBox.shrink();
    final gutter = pageGutterOf(context);
    final safe = MediaQuery.paddingOf(context);
    final startPad = gutter + safe.left;
    final endPad = gutter + safe.right;
    final rowsPerCol = math.min(widget.rowsPerColumn, tracks.length);
    final colCount = (tracks.length / rowsPerCol).ceil();
    final scaler = MediaQuery.textScalerOf(context);
    final rowHeight = math.max(
      58.0,
      scaler.scale(14) * 1.45 + scaler.scale(12) * 1.45 + 18.0,
    );
    final shelfHeight =
        rowsPerCol * rowHeight + (rowsPerCol - 1) * LekisSpacing.xs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = math.max(
          0.0,
          constraints.maxWidth - startPad - endPad,
        );
        final colWidth = available <= 260
            ? math.max(120.0, available)
            : math.min(320.0, math.max(252.0, available * 0.84));
        final contentWidth =
            colCount * (colWidth + LekisSpacing.md) - LekisSpacing.md;
        final overflows = contentWidth > available + 0.5;
        final showArrows = overflows && !UiProfile.current.isMobile;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                startPad,
                LekisSpacing.xl,
                endPad - LekisSpacing.sm,
                LekisSpacing.sm,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: LekisSizes.touchTargetMin,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          widget.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    ?widget.trailing,
                    if (showArrows) ...[
                      IconButton(
                        tooltip: context.l10n.arb.libraryPreviousPage,
                        style: LekisButtonStyles.compactIcon(context),
                        onPressed: _canPrev ? () => _page(-1) : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      IconButton(
                        tooltip: context.l10n.arb.libraryNextPage,
                        style: LekisButtonStyles.compactIcon(context),
                        onPressed: _canNext ? () => _page(1) : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            RepaintBoundary(
              child: SizedBox(
                height: shelfHeight,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    dragDevices: const {
                      PointerDeviceKind.touch,
                      PointerDeviceKind.mouse,
                      PointerDeviceKind.trackpad,
                      PointerDeviceKind.stylus,
                    },
                  ),
                  child: ListView.separated(
                    controller: _controller,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.only(left: startPad, right: endPad),
                    itemCount: colCount,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: LekisSpacing.md),
                    itemBuilder: (context, colIndex) {
                      final start = colIndex * rowsPerCol;
                      final end = math.min(start + rowsPerCol, tracks.length);
                      return SizedBox(
                        width: colWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = start; i < end; i++) ...[
                              if (i > start)
                                const SizedBox(height: LekisSpacing.xs),
                              SizedBox(
                                height: rowHeight,
                                child: _CompactShelfTrackRow(
                                  track: tracks[i],
                                  onTap: () => ref
                                      .read(playerActionsProvider)
                                      .playRows(tracks, start: i),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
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

class _CompactShelfTrackRow extends StatefulWidget {
  const _CompactShelfTrackRow({required this.track, required this.onTap});

  final TrackRowDto track;
  final VoidCallback onTap;

  @override
  State<_CompactShelfTrackRow> createState() => _CompactShelfTrackRowState();
}

class _CompactShelfTrackRowState extends State<_CompactShelfTrackRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = context.lekisColors;
    final reduceMotion = lekisReduceMotion(context);
    final artist = track.artistLine.trim();
    final subtitle = artist.isEmpty ? context.l10n.unknownArtist : artist;
    final durationMs = track.durationMs.toInt();
    final radius = BorderRadius.circular(LekisRadius.md);

    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : LekisMotion.fast,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: _hovered
            ? Color.alphaBlend(
                colors.accent.withValues(alpha: isDark ? 0.08 : 0.05),
                colors.surfaceElevated,
              )
            : colors.surfaceElevated.withValues(alpha: isDark ? 0.68 : 0.85),
        borderRadius: radius,
        border: Border.all(
          color: _hovered
              ? colors.accent.withValues(alpha: isDark ? 0.36 : 0.28)
              : colors.outline.withValues(alpha: 0.65),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          hoverColor: Colors.transparent,
          focusColor: colors.accent.withValues(alpha: 0.14),
          onHover: (v) {
            if (_hovered != v) setState(() => _hovered = v);
          },
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.sm,
              vertical: LekisSpacing.xs,
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 44,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TrackArtwork(
                        trackId: track.id,
                        hasArtwork: track.artworkId != null || !track.isLocal,
                        radius: LekisRadius.artworkList,
                        placeholderLabel: track.title,
                      ),
                      IgnorePointer(
                        child: AnimatedOpacity(
                          duration: reduceMotion
                              ? Duration.zero
                              : LekisMotion.fast,
                          opacity: _hovered ? 1.0 : 0.0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.44),
                              borderRadius: BorderRadius.circular(
                                LekisRadius.artworkList,
                              ),
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (durationMs > 0) ...[
                  const SizedBox(width: LekisSpacing.xs),
                  Text(
                    formatDuration(durationMs),
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
