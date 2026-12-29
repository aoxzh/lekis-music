// Shared floating chrome surfaces: crisp flat Material 3 capsules and pills
// with consistent elevation color, hairline rim, and subtle depth across
// mobile & desktop (Light, Dark, and OLED Black).

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The single shared surface for floating chrome: the bottom/side tab capsule,
/// mini player, remote playback bar, and floating overlay pills.
class LekisGlassCapsule extends StatelessWidget {
  const LekisGlassCapsule({
    super.key,
    required this.radius,
    required this.child,
  });

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final rimColor = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.06), colors.outline)
        : colors.outline;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: shape,
        border: Border.all(color: rimColor),
        boxShadow: [
          BoxShadow(
            color: colors.scrim.withValues(alpha: isDark ? 0.34 : 0.09),
            blurRadius: isDark ? 18 : 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: shape, child: child),
    );
  }
}

/// Outlined pill action button matching the Material 3 flat floating chrome.
class LekisGlassPill extends StatelessWidget {
  const LekisGlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.accent = false,
    this.radius = LekisRadius.pill,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool accent;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final Color bg = accent ? colors.accentSoft : colors.surfaceElevated;
    final Color borderColor = accent
        ? colors.accent.withValues(alpha: isDark ? 0.48 : 0.38)
        : (isDark
              ? Color.alphaBlend(
                  Colors.white.withValues(alpha: 0.05),
                  colors.outline,
                )
              : colors.outline);
    final hoverTint = accent
        ? colors.accent.withValues(alpha: isDark ? 0.16 : 0.10)
        : theme.colorScheme.onSurface.withValues(alpha: isDark ? 0.07 : 0.05);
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
          child: InkWell(
            borderRadius: shape,
            hoverColor: hoverTint,
            focusColor: colors.accent.withValues(alpha: 0.16),
            onTap: onTap,
            child: child,
          ),
        ),
      ),
    );
  }
}
