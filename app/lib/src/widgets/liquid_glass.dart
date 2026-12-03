// Unified Apple iOS 27 Liquid Glass surface for floating chrome (bottom tab
// bar, side tab capsule, mini player, floating index pills).
//
// Backed by `liquid_glass_widgets` (`AdaptiveGlass` + `ios27Light`/`ios27Dark`
// presets): real paraxial edge refraction, chromatic-free optical rim light,
// superellipse geometry and calibrated frost on Impeller (Android / iOS /
// macOS), with an automatic lightweight/frosted fallback elsewhere and a crisp
// opaque flat surface when flat mode or desktop profile is active.

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:material_ui/material_ui.dart';

import '../platform/ui_profile.dart';
import '../theme/tokens.dart';

/// A superellipse Liquid Glass surface powered by `liquid_glass_widgets`
/// using Apple iOS 27 optical presets (`ios27Light` / `ios27Dark`).
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.radius,
    required this.child,
    this.enableLens = true,
    this.settings,
  });

  final double radius;
  final Widget child;

  /// Turn off the multi-pass refractive shader when reduced motion is active,
  /// keeping a calm frosted backdrop (`GlassQuality.minimal`).
  final bool enableLens;

  /// Optional override over the built-in iOS 27 light/dark optical preset.
  final lgw.LiquidGlassSettings? settings;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedSettings =
        settings ??
        (isDark
            ? lgw.LiquidGlassSettings.ios27Dark
            : lgw.LiquidGlassSettings.ios27Light);

    return lgw.AdaptiveGlass(
      shape: lgw.LiquidRoundedSuperellipse(borderRadius: radius),
      settings: resolvedSettings,
      quality: enableLens
          ? lgw.GlassQuality.premium
          : lgw.GlassQuality.minimal,
      useOwnLayer: true,
      allowElevation: false,
      child: child,
    );
  }
}

/// The single shared surface for floating chrome: the bottom tab bar, the side
/// tab capsule, the mini player, and floating overlay pills all paint this
/// exact widget so they always read as one unified material family.
///
/// * liquid ([flat] false, mobile profile): iOS 27 calibrated [LiquidGlass]
///   with real superellipse paraxial refraction and subtle optical rim light;
/// * flat (or desktop profile): an opaque elevated surface with a 1 px outline
///   and zero backdrop blur.
class LekisGlassCapsule extends StatelessWidget {
  const LekisGlassCapsule({
    super.key,
    required this.radius,
    required this.child,
    this.flat = false,
    this.enableLens = true,
  });

  final double radius;
  final Widget child;
  final bool flat;

  /// Turn off the refractive lens when reduced motion is enabled.
  final bool enableLens;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final shape = BorderRadius.circular(radius);
    // Desktop profiles have no glass: always the flat opaque surface.
    if (flat || !UiProfile.current.supportsGlass) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: shape,
          border: Border.all(color: colors.outline),
        ),
        child: ClipRRect(borderRadius: shape, child: child),
      );
    }

    return LiquidGlass(
      radius: radius,
      enableLens: enableLens,
      child: child,
    );
  }
}

/// Lightweight translucent pill for scrolling content (zero `BackdropFilter`
/// cost, keeping long lists at 120 fps): matches the restrained translucency
/// and fine hairline of iOS 27 glass in liquid mode, and drops cleanly to a
/// solid flat chip in flat mode or on desktop.
class LekisGlassPill extends StatelessWidget {
  const LekisGlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.accent = false,
    this.flat = false,
    this.radius = LekisRadius.pill,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool accent;
  final bool flat;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final useGlass = !flat && UiProfile.current.supportsGlass;
    final shape = BorderRadius.circular(radius);

    final Color bg = accent
        ? colors.accentSoft.withValues(alpha: useGlass ? 0.68 : 1.0)
        : colors.surfaceElevated.withValues(
            alpha: useGlass ? (isDark ? 0.52 : 0.72) : 1.0,
          );
    final Color borderColor = accent
        ? colors.accent.withValues(alpha: useGlass ? 0.35 : 0.45)
        : (useGlass
              ? (isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.08))
              : colors.outline);

    final body = Material(
      type: MaterialType.transparency,
      child: InkWell(borderRadius: shape, onTap: onTap, child: child),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: shape,
        border: Border.all(color: borderColor, width: useGlass ? 0.75 : 1.0),
      ),
      child: ClipRRect(borderRadius: shape, child: body),
    );
  }
}
