// Unified Apple iOS 27 Liquid Glass surface & scope backed exclusively by
// `liquid_glass_widgets` (`AdaptiveGlass`, `GlassButton`, `GlassTabBar`, etc.).
//
// In liquid mode (mobile default), floating chrome and interactive controls
// delegate directly to `liquid_glass_widgets`'s Apple iOS 27 optical presets
// (`ios27Light` / `ios27Dark`). In flat mode (or desktop profiles), everything
// renders crisp opaque Material 3 surfaces with zero backdrop shaders.

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:material_ui/material_ui.dart';

import '../platform/ui_profile.dart';
import '../shell/nav_icon.dart' show lekisReduceMotion;
import '../theme/theme.dart';

/// Broadcasts whether the app is currently in Liquid Glass mode (as opposed to
/// Flat / Desktop mode) so every widget—including stateless controls—uses the
/// exact same design system without mixed flat/glass styling.
class LekisGlassStyleScope extends InheritedWidget {
  const LekisGlassStyleScope({
    super.key,
    required this.liquid,
    required super.child,
  });

  final bool liquid;

  /// Returns `true` when the active profile supports glass AND the user has
  /// selected Liquid Glass style (defaults to `true` on mobile when no scope
  /// is mounted, matching `TabBarStyle.liquid`).
  static bool isLiquidOf(BuildContext context) {
    if (!UiProfile.current.supportsGlass) return false;
    final scope = context
        .dependOnInheritedWidgetOfExactType<LekisGlassStyleScope>();
    return scope?.liquid ?? true;
  }

  @override
  bool updateShouldNotify(LekisGlassStyleScope oldWidget) =>
      oldWidget.liquid != liquid;
}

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

/// The single shared surface for floating chrome: the side tab capsule, the
/// mini player, remote playback bar, and floating overlay pills all paint this
/// exact widget so they share the exact same `liquid_glass_widgets` iOS 27
/// material as [lgw.GlassTabBar.bottom].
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

/// Pill action button backed by official [lgw.GlassButton.custom] in Liquid
/// Glass mode, and a clean flat outlined pill in Flat or Desktop mode.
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
    final useGlass = !flat && LekisGlassStyleScope.isLiquidOf(context);
    final shape = BorderRadius.circular(radius);

    if (!useGlass) {
      final Color bg = accent ? colors.accentSoft : colors.surfaceElevated;
      final Color borderColor = accent
          ? colors.accent.withValues(alpha: 0.45)
          : colors.outline;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: shape,
          border: Border.all(color: borderColor),
        ),
        child: ClipRRect(
          borderRadius: shape,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(borderRadius: shape, onTap: onTap, child: child),
          ),
        ),
      );
    }

    final reduced = lekisReduceMotion(context);
    return lgw.GlassButton.custom(
      onTap: onTap ?? () {},
      enabled: onTap != null,
      useOwnLayer: true,
      shape: lgw.LiquidRoundedSuperellipse(borderRadius: radius),
      style: accent
          ? lgw.GlassButtonStyle.prominent
          : lgw.GlassButtonStyle.filled,
      tintColor: accent ? colors.accent.withValues(alpha: 0.24) : null,
      quality: reduced ? lgw.GlassQuality.minimal : lgw.GlassQuality.premium,
      stretch: 0.25,
      child: child,
    );
  }
}
