// Unified micro badge / metadata tag primitive across Lekis.
//
// Replaces ad-hoc DecoratedBox / Container pills across library, playlists,
// plugins, enrich, podcasts, connect, and now playing with one consistent
// typography, padding, radius, and dark/light contrast system.

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Semantic tone of a [LekisBadge].
enum LekisBadgeVariant {
  /// Quiet muted fill (`surfaceVariant` / `onSurfaceVariant`), no border.
  neutral,

  /// Soft brand accent fill (`accentSoft` / `onSecondaryContainer`), no border.
  accent,

  /// Warm moonlight tint (`moon@0.14` / `moon`), no border.
  moon,

  /// Destructive / warning tint (`danger@0.12` / `danger`), no border.
  danger,

  /// Translucent foreground-alpha pill over artwork (`onSurface@0.14` / `onSurface`).
  onMedia,
}

/// Corner geometry of a [LekisBadge].
enum LekisBadgeShape {
  /// Compact technical tag (`LekisRadius.xs = 4`), e.g. `FLAC 24/96`.
  tag,

  /// Rounded status or count pill (`LekisRadius.pill = 999`), e.g. `Beta`, `12`.
  pill,
}

/// Shared micro badge / tag widget with tabular figures and theme-safe contrast.
class LekisBadge extends StatelessWidget {
  const LekisBadge({
    super.key,
    required this.label,
    this.variant = LekisBadgeVariant.neutral,
    this.shape = LekisBadgeShape.pill,
    this.icon,
    this.onMediaBorder = false,
    this.maxLines = 1,
  });

  final String label;
  final LekisBadgeVariant variant;
  final LekisBadgeShape shape;
  final IconData? icon;

  /// Optional hairline rim when [variant] is [LekisBadgeVariant.onMedia].
  final bool onMediaBorder;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;

    final (Color bg, Color fg, BoxBorder? border) = switch (variant) {
      LekisBadgeVariant.neutral => (
        colors.surfaceVariant,
        colors.onSurfaceVariant,
        null,
      ),
      LekisBadgeVariant.accent => (
        colors.accentSoft,
        scheme.onSecondaryContainer,
        null,
      ),
      LekisBadgeVariant.moon => (
        colors.moon.withValues(alpha: 0.14),
        colors.moon,
        null,
      ),
      LekisBadgeVariant.danger => (
        colors.danger.withValues(alpha: 0.12),
        colors.danger,
        null,
      ),
      LekisBadgeVariant.onMedia => (
        scheme.onSurface.withValues(alpha: 0.14),
        scheme.onSurface,
        onMediaBorder
            ? Border.all(color: scheme.onSurface.withValues(alpha: 0.22))
            : null,
      ),
    };

    final radius = shape == LekisBadgeShape.tag
        ? LekisRadius.xs
        : LekisRadius.pill;
    final padding = shape == LekisBadgeShape.tag
        ? const EdgeInsets.symmetric(
            horizontal: LekisSpacing.xs + LekisSpacing.xxs,
            vertical: LekisSpacing.xxs,
          )
        : const EdgeInsets.symmetric(
            horizontal: LekisSpacing.sm,
            vertical: LekisSpacing.xxs,
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: border,
      ),
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: LekisSpacing.xs),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: maxLines,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: LekisText.microBadge.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
