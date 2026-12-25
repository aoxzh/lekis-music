// Shared floating chrome surfaces: crisp flat Material 3 capsules and pills
// with consistent elevation color and hairline border across mobile & desktop.

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// The single shared surface for floating chrome: the bottom/side tab capsule,
/// mini player, remote playback bar, and floating overlay pills.
class LekisGlassCapsule extends StatelessWidget {
  const LekisGlassCapsule({
    super.key,
    required this.radius,
    required this.child,
    @Deprecated('Ignored; floating chrome is always flat Material 3.')
    this.flat = true,
    @Deprecated('Ignored; liquid glass lens has been removed.')
    this.enableLens = false,
  });

  final double radius;
  final Widget child;
  @Deprecated('Ignored; floating chrome is always flat Material 3.')
  final bool flat;
  @Deprecated('Ignored; liquid glass lens has been removed.')
  final bool enableLens;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: shape,
        border: Border.all(color: colors.outline),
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
    @Deprecated('Ignored; floating chrome is always flat Material 3.')
    this.flat = true,
    this.radius = LekisRadius.pill,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool accent;
  @Deprecated('Ignored; floating chrome is always flat Material 3.')
  final bool flat;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final shape = BorderRadius.circular(radius);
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
}
