// Floating bottom / side tab bar for mobile & compact windows.
//
// Renders a clean, opaque Material 3 capsule with a hairline border and an
// in-place tinted selection pill for the active tab, matching the floating
// mini player above it. Reduced motion jumps to the destination with a short
// fade.

import 'dart:math' as math;

import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/liquid_glass.dart';
import 'package:material_ui/material_ui.dart';

import 'destinations.dart';
import 'nav_icon.dart';

class LekisTabBar extends StatefulWidget {
  const LekisTabBar({
    super.key,
    required this.selected,
    required this.onSelected,
    this.axis = Axis.horizontal,
  });

  final LekisDestination selected;
  final ValueChanged<LekisDestination> onSelected;

  /// Horizontal: the bottom capsule on phones. Vertical: an icon-only
  /// capsule floating on the trailing edge of unfolded foldables / tablets.
  final Axis axis;

  /// The active slot's selection backdrop. Exposed for widget tests.
  static const Key selectionKey = ValueKey('lekis.tabbar.selection');

  /// Stable finders for tests and accessibility tooling.
  static const Key flatSurfaceKey = ValueKey('lekis.tabbar.flat');

  static Key tabKey(LekisDestination destination) =>
      ValueKey('lekis.tabbar.${destination.name}');

  /// Widest slot on expanded and wider windows (tablets in landscape, large
  /// portrait tablets): the capsule grows a little so labels breathe while
  /// still staying a compact, centred thumb-reachable capsule.
  static const double wideSlotWidth = 88;

  /// Widest the horizontal capsule gets in this window. The mini player
  /// above it uses the same width so the two read as stacked twins.
  static double horizontalMaxWidth(BuildContext context) {
    final slot = context.widthClass >= WindowWidthClass.expanded
        ? wideSlotWidth
        : LekisTabBarTokens.maxSlotWidth;
    return slot * LekisDestination.values.length +
        LekisTabBarTokens.innerInset * 2;
  }

  @override
  State<LekisTabBar> createState() => _LekisTabBarState();
}

class _LekisTabBarState extends State<LekisTabBar> {
  final List<int> _taps = List<int>.filled(
    LekisDestination.values.length,
    0,
    growable: false,
  );

  void _onTap(LekisDestination destination) {
    lekisSelectionHaptic();
    if (destination == widget.selected) {
      setState(() => _taps[destination.index]++);
    }
    widget.onSelected(destination);
  }

  bool get _vertical => widget.axis == Axis.vertical;

  /// Thickness of the capsule across its axis.
  static const double _thickness = LekisTabBarTokens.height;

  @override
  Widget build(BuildContext context) {
    final reduced = lekisReduceMotion(context);
    final count = LekisDestination.values.length;
    final bar = _flatBar(context, reduced);
    if (_vertical) {
      return SizedBox(
        width: _thickness,
        height:
            LekisTabBarTokens.verticalSlot * count +
            LekisTabBarTokens.innerInset * 2,
        child: bar,
      );
    }
    return SafeArea(
      top: false,
      left: false,
      right: false,
      minimum: const EdgeInsets.only(bottom: LekisSizes.miniPlayerMargin),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.lg),
        // A compact capsule centred under the content, not a full-width
        // strip: slots stay a thumb's width apart on any phone.
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: LekisTabBar.horizontalMaxWidth(context),
            ),
            child: SizedBox(height: _thickness, child: bar),
          ),
        ),
      ),
    );
  }

  Widget _flatBar(BuildContext context, bool reduced) {
    return RepaintBoundary(
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: context.l10n.pick(
          '主导航',
          'Main navigation',
          zhTw: '主導覽',
          ja: 'メインナビゲーション',
        ),
        child: LekisGlassCapsule(
          key: LekisTabBar.flatSurfaceKey,
          radius: LekisTabBarTokens.height / 2,
          child: _slots(context, reduced),
        ),
      ),
    );
  }

  Widget _slots(BuildContext context, bool reduced) {
    final vertical = _vertical;
    const inset = LekisTabBarTokens.innerInset;
    final items = [
      for (final destination in LekisDestination.values)
        Expanded(
          child: _TabItem(
            key: LekisTabBar.tabKey(destination),
            destination: destination,
            selected: destination == widget.selected,
            reducedMotion: reduced,
            bounceTrigger: _taps[destination.index],
            showLabel: !vertical,
            onTap: () => _onTap(destination),
          ),
        ),
    ];
    final row = Padding(
      padding: vertical
          ? const EdgeInsets.symmetric(vertical: inset)
          : const EdgeInsets.symmetric(horizontal: inset),
      child: Material(
        type: MaterialType.transparency,
        child: vertical ? Column(children: items) : Row(children: items),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final main = vertical ? constraints.maxHeight : constraints.maxWidth;
        final rects = _selectionRects(main);
        return Stack(
          fit: StackFit.expand,
          children: [
            for (final destination in LekisDestination.values)
              Positioned.fromRect(
                rect: rects[destination.index],
                child: IgnorePointer(
                  child: _SelectionBackdrop(
                    selected: destination == widget.selected,
                    reducedMotion: reduced,
                  ),
                ),
              ),
            row,
          ],
        );
      },
    );
  }

  /// Where each slot's selection block sits, concentric with the capsule.
  List<Rect> _selectionRects(double main) {
    const pad = LekisTabBarTokens.innerInset;
    const gap = LekisTabBarTokens.lensInset;
    const cross = _thickness - gap * 2;
    final count = LekisDestination.values.length;
    final slot = (main - pad * 2) / count;
    final along = slot + LekisTabBarTokens.lensOverhang;
    return [
      for (var i = 0; i < count; i++)
        () {
          final start = pad + (i + 0.5) * slot - along / 2;
          return _vertical
              ? Rect.fromLTWH(gap, start, cross, along)
              : Rect.fromLTWH(start, gap, along, cross);
        }(),
    ];
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    super.key,
    required this.destination,
    required this.selected,
    required this.reducedMotion,
    required this.bounceTrigger,
    required this.onTap,
    this.showLabel = true,
  });

  final LekisDestination destination;
  final bool selected;
  final bool reducedMotion;
  final int bounceTrigger;
  final VoidCallback onTap;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final text = Theme.of(context).textTheme;
    final activeColor = lekisNavForeground(context);
    final labelDuration = reducedMotion
        ? Duration.zero
        : LekisMotion.navFlat;

    final itemLabel = destination.labelOf(context);
    final Widget interactive = InkWell(
      onTap: onTap,
      customBorder: const StadiumBorder(),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: colors.accent.withValues(alpha: 0.06),
      focusColor: colors.accent.withValues(alpha: 0.16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              LekisNavIcon(
                destination: destination,
                selected: selected,
                reducedMotion: reducedMotion,
                bounceTrigger: bounceTrigger,
                motion: NavIconMotion.fadeScale,
              ),
              if (showLabel)
                const SizedBox(height: LekisTabBarTokens.iconGap),
              if (showLabel)
                SizedBox(
                  height: LekisTabBarTokens.labelHeight,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: selected ? 1.0 : 0.0),
                    duration: labelDuration,
                    curve: Curves.easeOutCubic,
                    builder: (context, t, child) =>
                        Opacity(opacity: 0.8 + 0.2 * t, child: child),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        itemLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: text.labelSmall?.copyWith(
                          color: selected
                              ? activeColor
                              : colors.onSurfaceVariant,
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: itemLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: showLabel
          ? interactive
          : Tooltip(message: itemLabel, child: interactive),
    );
  }
}

/// Crisp Material 3 selection pill for the active navigation slot.
class _SelectionBackdrop extends StatelessWidget {
  const _SelectionBackdrop({
    required this.selected,
    required this.reducedMotion,
  });

  final bool selected;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final duration = reducedMotion ? Duration.zero : LekisMotion.navFlat;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: selected ? 1.0 : 0.0),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final shortSide = math.min(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              return Container(
                key: selected ? LekisTabBar.selectionKey : null,
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(shortSide / 2),
                  border: Border.all(
                    color: colors.accent.withValues(
                      alpha: isDark ? 0.30 : 0.18,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
