// Floating bottom tab bar for compact windows.
//
// The selection language follows Telegram Android's glass tabs (ideas only):
// each slot owns its selected backdrop instead of one pill travelling across
// the bar. The backdrop is a light accent wash that fades and scales in place
// (320 ms, decelerate, no shadow), while the icon colours cross-fade and the
// active label gains weight. On a narrow phone a stretching, grey-looking
// pill read as a moving shadow; an in-place tint stays calm.
//
// Two selectable looks share the same interaction:
//  * liquid glass: blurred translucent capsule, film grain, a rim light, and
//    an accent-tinted selection block;
//  * flat: an opaque hairline capsule and a plain tinted selection block.
//
// Both keep a selection haptic and an ink ripple. Reduced motion (and
// platforms that report animations disabled for low power/accessibility)
// jumps to the destination and uses a short fade.

import 'dart:math' as math;

import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/liquid_glass.dart';
import 'package:material_ui/material_ui.dart';

import 'destinations.dart';
import 'nav_icon.dart';
import 'tab_bar_style.dart';

class LekisTabBar extends StatefulWidget {
  const LekisTabBar({
    super.key,
    required this.selected,
    required this.onSelected,
    this.style = TabBarStyle.liquid,
    this.axis = Axis.horizontal,
  });

  final LekisDestination selected;
  final ValueChanged<LekisDestination> onSelected;
  final TabBarStyle style;

  /// Horizontal: the bottom capsule on phones. Vertical: an icon-only
  /// capsule floating on the trailing edge of unfolded foldables / tablets.
  final Axis axis;

  /// The active slot's selection backdrop. Exposed for widget tests.
  static const Key selectionKey = ValueKey('lekis.tabbar.selection');

  /// Stable finders for tests and accessibility tooling.
  static const Key liquidSurfaceKey = ValueKey('lekis.tabbar.liquid');
  static const Key flatSurfaceKey = ValueKey('lekis.tabbar.flat');

  static Key tabKey(LekisDestination destination) =>
      ValueKey('lekis.tabbar.${destination.name}');

  /// Widest slot on expanded and wider windows (tablets in landscape, large
  /// portrait tablets): the capsule grows a little so labels breathe and it
  /// does not look like a phone bar lost in the middle of the screen, while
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
    final bar = widget.style.resolved == TabBarStyle.flat
        ? _flatBar(context, reduced)
        : _liquidBar(context, reduced);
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

  Widget _liquidBar(BuildContext context, bool reduced) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: context.l10n.pick('主导航', 'Main navigation'),
      child: LekisGlassCapsule(
        key: LekisTabBar.liquidSurfaceKey,
        radius: LekisTabBarTokens.height / 2,
        enableLens: !reduced,
        child: _slots(context, reduced),
      ),
    );
  }

  Widget _flatBar(BuildContext context, bool reduced) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: context.l10n.pick('主导航', 'Main navigation'),
      child: LekisGlassCapsule(
        key: LekisTabBar.flatSurfaceKey,
        radius: LekisTabBarTokens.height / 2,
        flat: true,
        child: _slots(context, reduced),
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
            style: widget.style.resolved,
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
        final resolved = widget.style.resolved;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (resolved == TabBarStyle.liquid)
              _LiquidSelectionDroplet(
                targetRect: rects[widget.selected.index],
                vertical: vertical,
                reducedMotion: reduced,
              )
            else
              for (final destination in LekisDestination.values)
                Positioned.fromRect(
                  rect: rects[destination.index],
                  child: IgnorePointer(
                    child: _SelectionBackdrop(
                      selected: destination == widget.selected,
                      style: resolved,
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

  /// Where each slot's selection block sits (liquid_tab_bar's lens).
  ///
  /// Every block is the same size and centred on its own slot: as long as
  /// the bar is thick, [LekisTabBarTokens.lensInset] from the capsule on the
  /// sides it faces, and [LekisTabBarTokens.lensOverhang] longer than the
  /// slot. Its radius is half its thickness = capsule radius - lensInset, so
  /// it is concentric with the capsule; at the first / last slot the bar
  /// padding (2 x lensInset) leaves the same lensInset to the rounded end.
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
    required this.style,
    required this.reducedMotion,
    required this.bounceTrigger,
    required this.onTap,
    this.showLabel = true,
  });

  final LekisDestination destination;
  final bool selected;
  final TabBarStyle style;
  final bool reducedMotion;
  final int bounceTrigger;
  final VoidCallback onTap;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final text = Theme.of(context).textTheme;
    final liquid = style == TabBarStyle.liquid;
    final activeColor = lekisNavForeground(context);
    final labelDuration = reducedMotion
        ? LekisMotion.fast
        : (liquid ? LekisMotion.navSelection : LekisMotion.navFlat);

    final itemLabel = destination.labelOf(context);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: itemLabel,
      onTap: onTap,
      excludeSemantics: true,
      // No ripple / highlight box: the selection backdrop is the feedback;
      // a second square flash on top of it read as double emphasis.
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.accent.withValues(alpha: 0.04),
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
                  motion: liquid
                      ? NavIconMotion.bounce
                      : NavIconMotion.fadeScale,
                ),
                if (showLabel)
                  const SizedBox(height: LekisTabBarTokens.iconGap),
                if (showLabel)
                  SizedBox(
                    height: LekisTabBarTokens.labelHeight,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: selected ? 1.0 : 0.0),
                      duration: labelDuration,
                      curve: liquid ? Curves.easeOut : Curves.easeOutCubic,
                      // Every tab keeps its label (like iOS 26 / LiquidBottomTabs):
                      // icon-only slots read as sparse, scattered dots. The
                      // selected label lifts into full strength and weight.
                      builder: (context, t, child) => Opacity(
                        opacity: 0.8 + 0.2 * t,
                        child: Transform.translate(
                          offset: Offset(
                            0,
                            liquid && !reducedMotion ? (1 - t) * 1.5 : 0,
                          ),
                          child: child,
                        ),
                      ),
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
      ),
    );
  }
}

/// 液态玻璃模式下的可滑动变形「晶莹液滴」选中胶囊：
/// 切换 Tab 时沿导轨以弹性回弹平滑滑行，并在运动中段微微拉长变形（仿 iOS 26
/// 液态玻璃聚焦透镜），自带顶部凸面镜高光与 45° 菲涅尔亮边。
class _LiquidSelectionDroplet extends StatefulWidget {
  const _LiquidSelectionDroplet({
    required this.targetRect,
    required this.vertical,
    required this.reducedMotion,
  });

  final Rect targetRect;
  final bool vertical;
  final bool reducedMotion;

  @override
  State<_LiquidSelectionDroplet> createState() =>
      _LiquidSelectionDropletState();
}

class _LiquidSelectionDropletState extends State<_LiquidSelectionDroplet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );
  late Rect _fromRect = widget.targetRect;
  late Rect _toRect = widget.targetRect;

  @override
  void didUpdateWidget(_LiquidSelectionDroplet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetRect == widget.targetRect) return;
    if (widget.reducedMotion) {
      _controller.stop();
      _fromRect = widget.targetRect;
      _toRect = widget.targetRect;
      _controller.value = 1.0;
      return;
    }
    final cur = _currentRect();
    _fromRect = cur;
    _toRect = widget.targetRect;
    _controller.forward(from: 0.0);
  }

  Rect _currentRect() {
    if (!_controller.isAnimating) return _toRect;
    final t = Curves.easeOutBack.transform(_controller.value);
    return Rect.lerp(_fromRect, _toRect, t) ?? _toRect;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final rect = _currentRect();
        // 滑行中段液滴沿运动方向轻微拉长、垂直方向微收，模拟液态表面张力。
        final motion = _controller.isAnimating
            ? math.sin(_controller.value * math.pi).clamp(0.0, 1.0)
            : 0.0;
        final sx = widget.vertical ? 1.0 - 0.04 * motion : 1.0 + 0.11 * motion;
        final sy = widget.vertical ? 1.0 + 0.11 * motion : 1.0 - 0.04 * motion;
        final radius = math.min(rect.width, rect.height) / 2;

        return Positioned.fromRect(
          rect: rect,
          child: IgnorePointer(
            child: Transform.scale(
              scaleX: sx,
              scaleY: sy,
              child: Container(
                key: LekisTabBar.selectionKey,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.45, 1.0],
                    colors: isDark
                        ? [
                            Colors.white.withValues(alpha: 0.28),
                            colors.accent.withValues(alpha: 0.24),
                            colors.accent.withValues(alpha: 0.14),
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.88),
                            colors.accent.withValues(alpha: 0.18),
                            Colors.white.withValues(alpha: 0.48),
                          ],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: isDark ? 0.45 : 0.85),
                    width: 1.15,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colors.accent.withValues(
                        alpha: isDark ? 0.28 : 0.18,
                      ),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Flat 模式下的静止实心选中色块。
class _SelectionBackdrop extends StatelessWidget {
  const _SelectionBackdrop({
    required this.selected,
    required this.style,
    required this.reducedMotion,
  });

  final bool selected;
  final TabBarStyle style;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final liquid = style == TabBarStyle.liquid;
    final duration = reducedMotion
        ? LekisMotion.fast
        : (liquid ? LekisMotion.navSelection : LekisMotion.navFlat);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: selected ? 1.0 : 0.0),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        // Telegram's glass tabs grow the block from 60 % as it fades in.
        final scale = liquid && !reducedMotion ? 0.6 + 0.4 * t : 1.0;
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: scale,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final shortSide = math.min(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                return Container(
                  key: selected ? LekisTabBar.selectionKey : null,
                  decoration: BoxDecoration(
                    color: liquid
                        ? colors.accent.withValues(
                            alpha: isDark
                                ? LekisTabBarTokens.selectionTintDark
                                : LekisTabBarTokens.selectionTintLight,
                          )
                        : colors.accentSoft,
                    borderRadius: BorderRadius.circular(shortSide / 2),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
