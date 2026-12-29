// Navigation chrome: an icon rail for medium windows and a full sidebar for
// expanded ones. Both use the same destinations and the same active language:
// a soft accent block plus a small accent marker (the same accent the
// settings list and the player use, so there is one selection colour).
//
// On desktop the sidebar uses [LekisDesktopType], the scale every desktop
// pane shares (14 px entries, 12 px muted group labels).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/brand_mark.dart';

import 'destinations.dart';
import 'nav_icon.dart';

/// Desktop-style navigation column.
class LekisSidebar extends StatelessWidget {
  const LekisSidebar({
    super.key,
    required this.selected,
    required this.onSelected,
    this.width,
  });

  final LekisDestination selected;
  final ValueChanged<LekisDestination> onSelected;

  /// Optional custom logical width (defaults to [LekisSizes.desktopSidebarWidth]).
  final double? width;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final desktop = UiProfile.current.isDesktop
        ? LekisDesktopText.of(context)
        : null;
    final topWash = Color.alphaBlend(
      colors.accent.withValues(alpha: isDark ? 0.065 : 0.04),
      colors.surfaceElevated,
    );
    final brandStyle = (text.titleLarge ?? LekisText.title2).copyWith(
      color: scheme.onSurface,
      fontSize: desktop != null ? 19 : null,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
    );

    return RepaintBoundary(
      child: Material(
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [0.0, 0.34, 1.0],
              colors: [
                topWash,
                scheme.surface,
                Color.alphaBlend(
                  colors.surfaceElevated.withValues(
                    alpha: isDark ? 0.25 : 0.15,
                  ),
                  scheme.surface,
                ),
              ],
            ),
            border: Border(right: BorderSide(color: colors.outline)),
          ),
          child: SafeArea(
            right: false,
            bottom: false,
            child: SizedBox(
              width: width ?? LekisSizes.desktopSidebarWidth,
              child: _FillOrScroll(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        LekisSpacing.lg + LekisSpacing.xs,
                        LekisSpacing.lg,
                        LekisSpacing.lg,
                        LekisSpacing.xl,
                      ),
                      child: Row(
                        children: [
                          const _MoonMark(size: 36),
                          const SizedBox(
                            width: LekisSpacing.sm + LekisSpacing.xxs,
                          ),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                context.l10n.brandShort,
                                key: const ValueKey('sidebar.brand-title'),
                                maxLines: 1,
                                softWrap: false,
                                style: brandStyle,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LekisSpacing.xl,
                      ),
                      child: Text(
                        context.l10n.arb.shellBrowse,
                        style:
                            desktop?.sectionHeader ??
                            text.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              letterSpacing: 1.2,
                            ),
                      ),
                    ),
                    const SizedBox(height: LekisSpacing.sm),
                    for (final d in LekisDestination.values)
                      if (d != LekisDestination.settings)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.md,
                            vertical: 1.5,
                          ),
                          child: _SidebarItem(
                            destination: d,
                            selected: d == selected,
                            onTap: () => onSelected(d),
                          ),
                        ),
                    const Spacer(),
                    Divider(
                      color: colors.outline.withValues(alpha: 0.72),
                      height: 1,
                      indent: LekisSpacing.md,
                      endIndent: LekisSpacing.md,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        LekisSpacing.md,
                        LekisSpacing.sm,
                        LekisSpacing.md,
                        LekisSpacing.md,
                      ),
                      child: _SidebarItem(
                        destination: LekisDestination.settings,
                        selected: selected == LekisDestination.settings,
                        onTap: () => onSelected(LekisDestination.settings),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon-only navigation column for medium windows.
class LekisNavRail extends StatelessWidget {
  const LekisNavRail({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final LekisDestination selected;
  final ValueChanged<LekisDestination> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.lekisColors;
    return RepaintBoundary(
      child: Material(
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: colors.outline)),
          ),
          child: SafeArea(
            right: false,
            bottom: false,
            child: SizedBox(
              width: 84,
              // Short windows (phone landscape, split screen) scroll the rail
              // instead of pushing Settings off the bottom edge.
              child: _FillOrScroll(
                child: Column(
                  children: [
                    const SizedBox(height: LekisSpacing.md),
                    const _MoonMark(size: 40),
                    const SizedBox(height: LekisSpacing.xl),
                    for (final d in LekisDestination.values)
                      if (d != LekisDestination.settings)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: LekisSpacing.xs,
                          ),
                          child: _RailItem(
                            destination: d,
                            selected: d == selected,
                            onTap: () => onSelected(d),
                          ),
                        ),
                    const Spacer(),
                    SizedBox(
                      width: 36,
                      child: Divider(
                        color: colors.outline.withValues(alpha: 0.72),
                        height: LekisSpacing.md,
                      ),
                    ),
                    _RailItem(
                      destination: LekisDestination.settings,
                      selected: selected == LekisDestination.settings,
                      onTap: () => onSelected(LekisDestination.settings),
                    ),
                    const SizedBox(height: LekisSpacing.md),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays [child] out at least as tall as the viewport (so a Spacer inside
/// still pushes items apart) and scrolls when it does not fit.
class _FillOrScroll extends StatelessWidget {
  const _FillOrScroll({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: IntrinsicHeight(child: child),
      ),
    ),
  );
}

class _MoonMark extends StatelessWidget {
  const _MoonMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => LekisBrandMark(size: size);
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final LekisDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final reduce = lekisReduceMotion(context);
    final selected = widget.selected;
    final fg = selected
        ? lekisNavForeground(context)
        : _hovered
        ? scheme.onSurface
        : colors.onSurfaceVariant;
    final radius = BorderRadius.circular(LekisRadius.md);
    final desktop = UiProfile.current.isDesktop
        ? LekisDesktopText.of(context)
        : null;
    final baseLabel =
        (selected ? desktop?.itemSelected : desktop?.item) ??
        (text.bodyLarge ?? const TextStyle()).copyWith(
          color: selected ? scheme.onSurface : fg,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        );
    final label = !selected && _hovered
        ? baseLabel.copyWith(color: scheme.onSurface)
        : baseLabel;

    final itemLabel = widget.destination.labelOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final extraScale = (textScale - 1.0).clamp(0.0, 1.5);
    final iconSize = (20.0 * (1.0 + extraScale * 0.35)).clamp(20.0, 28.0);
    final markerHeight = (18.0 * (1.0 + extraScale * 0.35)).clamp(18.0, 26.0);
    final baseHeight = desktop != null
        ? LekisSpacing.xxl + LekisSpacing.sm
        : LekisSizes.touchTargetMin;
    final minHeight = math.max(baseHeight, 16.0 + 20.0 * textScale);
    final verticalPad = textScale > 1.15 ? LekisSpacing.xs : 0.0;

    final Color bg = selected
        ? colors.accentSoft
        : _hovered
        ? scheme.onSurface.withValues(alpha: isDark ? 0.055 : 0.04)
        : Colors.transparent;
    final Border? border = _focused
        ? Border.all(color: colors.accent, width: 1.5)
        : selected
        ? Border.all(
            color: colors.accent.withValues(alpha: isDark ? 0.28 : 0.18),
          )
        : null;

    return Semantics(
      container: true,
      selected: selected,
      button: true,
      label: itemLabel,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onHover: (v) {
            if (_hovered != v) setState(() => _hovered = v);
          },
          onFocusChange: (v) {
            if (_focused != v) setState(() => _focused = v);
          },
          onTap: () {
            lekisSelectionHaptic();
            widget.onTap();
          },
          // Neutral hover handled smoothly by AnimatedContainer above; keep
          // subtle splash/focus tint for keyboard & pointer clarity.
          hoverColor: Colors.transparent,
          focusColor: colors.accent.withValues(alpha: 0.12),
          child: AnimatedContainer(
            duration: reduce ? Duration.zero : LekisMotion.fast,
            curve: Curves.easeOutCubic,
            constraints: BoxConstraints(minHeight: minHeight),
            padding: EdgeInsets.fromLTRB(
              LekisSpacing.sm,
              verticalPad,
              LekisSpacing.md,
              verticalPad,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: border,
            ),
            child: Row(
              children: [
                _SidebarMarker(
                  selected: selected,
                  reduce: reduce,
                  height: markerHeight,
                ),
                const SizedBox(width: LekisSpacing.md),
                LekisNavIcon(
                  destination: widget.destination,
                  selected: selected,
                  size: iconSize,
                  reducedMotion: reduce,
                ),
                const SizedBox(width: LekisSpacing.md),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: reduce ? Duration.zero : LekisMotion.fast,
                    curve: Curves.easeOut,
                    style: label,
                    child: Text(
                      itemLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Accent presence marker, grown with the standard spring so the sidebar uses
/// the same motion language as the bottom bar.
class _SidebarMarker extends StatelessWidget {
  const _SidebarMarker({
    required this.selected,
    required this.reduce,
    this.height = 18,
  });

  final bool selected;
  final bool reduce;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 3,
      height: height,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1.0 : 0.0),
        duration: reduce
            ? Duration.zero
            : LekisMotion.settleDuration(LekisMotion.springStandard),
        curve: reduce
            ? Curves.linear
            : LekisSpringCurve(LekisMotion.springStandard),
        builder: (context, t, _) => Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.scale(
            scaleY: t.clamp(0.0, 1.12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(LekisRadius.pill),
                boxShadow: isDark && selected
                    ? [
                        BoxShadow(
                          color: colors.accent.withValues(alpha: 0.55),
                          blurRadius: 8,
                          spreadRadius: 0.5,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final LekisDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final reduce = lekisReduceMotion(context);
    final selected = widget.selected;
    final fg = selected
        ? lekisNavForeground(context)
        : _hovered
        ? theme.colorScheme.onSurface
        : colors.onSurfaceVariant;
    final itemLabel = widget.destination.labelOf(context);
    final radius = BorderRadius.circular(LekisRadius.md);
    final Color bg = selected
        ? colors.accentSoft
        : _hovered
        ? theme.colorScheme.onSurface.withValues(alpha: isDark ? 0.055 : 0.04)
        : Colors.transparent;
    final Border? border = _focused
        ? Border.all(color: colors.accent, width: 1.5)
        : selected
        ? Border.all(
            color: colors.accent.withValues(alpha: isDark ? 0.28 : 0.18),
          )
        : null;

    return Semantics(
      container: true,
      selected: selected,
      button: true,
      label: itemLabel,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: itemLabel,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onHover: (v) {
              if (_hovered != v) setState(() => _hovered = v);
            },
            onFocusChange: (v) {
              if (_focused != v) setState(() => _focused = v);
            },
            onTap: () {
              lekisSelectionHaptic();
              widget.onTap();
            },
            hoverColor: Colors.transparent,
            focusColor: colors.accent.withValues(alpha: 0.12),
            child: AnimatedContainer(
              duration: reduce ? Duration.zero : LekisMotion.fast,
              curve: Curves.easeOutCubic,
              width: 64,
              padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: border,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LekisNavIcon(
                    destination: widget.destination,
                    selected: selected,
                    size: 22,
                    reducedMotion: reduce,
                  ),
                  const SizedBox(height: LekisSpacing.xs),
                  AnimatedDefaultTextStyle(
                    duration: reduce ? Duration.zero : LekisMotion.fast,
                    curve: Curves.easeOut,
                    style: LekisText.microBadge.copyWith(color: fg),
                    child: Text(
                      itemLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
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
