// Unified interactive controls that render official Apple iOS 27
// `liquid_glass_widgets` components when Liquid Glass mode is active, and
// clean Material 3 controls when Flat mode or Desktop profile is active.

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:material_ui/material_ui.dart';

import '../shell/nav_icon.dart' show lekisReduceMotion;
import '../theme/theme.dart';
import 'liquid_glass.dart';

/// Toggle switch: official [lgw.GlassSwitch] in Liquid Glass mode, Material
/// [Switch] in Flat / Desktop mode.
class LekisSwitch extends StatelessWidget {
  const LekisSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (!LekisGlassStyleScope.isLiquidOf(context)) {
      return Switch(value: value, onChanged: onChanged);
    }
    final colors = context.lekisColors;
    final reduced = lekisReduceMotion(context);
    return lgw.GlassSwitch(
      value: value,
      onChanged: onChanged,
      activeColor: colors.accent,
      useOwnLayer: true,
      quality: reduced ? lgw.GlassQuality.minimal : lgw.GlassQuality.premium,
      semanticLabel: semanticLabel,
    );
  }
}

/// ListTile with a trailing [LekisSwitch] (drop-in replacement for
/// `SwitchListTile`).
class LekisSwitchListTile extends StatelessWidget {
  const LekisSwitchListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.secondary,
    required this.value,
    required this.onChanged,
    this.contentPadding,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? secondary;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: contentPadding,
      leading: secondary,
      title: title,
      subtitle: subtitle,
      trailing: LekisSwitch(value: value, onChanged: onChanged),
      onTap: onChanged == null ? null : () => onChanged!(!value),
    );
  }
}

/// Option descriptor for [LekisSegmentedControl].
class LekisSegmentItem<T> {
  const LekisSegmentItem({
    required this.value,
    required this.label,
    this.icon,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool enabled;
}

/// Segmented control: official [lgw.GlassSegmentedControl] in Liquid Glass
/// mode, Material [SegmentedButton] in Flat / Desktop mode.
class LekisSegmentedControl<T> extends StatelessWidget {
  const LekisSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.height = 38,
    this.scrollable = false,
  });

  final List<LekisSegmentItem<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;
  final double height;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final isLiquid = LekisGlassStyleScope.isLiquidOf(context);
    if (!isLiquid || segments.length < 2) {
      return SegmentedButton<T>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
          ),
        ),
        segments: [
          for (final s in segments)
            ButtonSegment<T>(
              value: s.value,
              enabled: s.enabled,
              icon: s.icon != null ? Icon(s.icon) : null,
              label: Text(
                s.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
              ),
            ),
        ],
        selected: {selected},
        onSelectionChanged: (set) => onSelected(set.first),
      );
    }

    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    final reduced = lekisReduceMotion(context);
    final rawIndex = segments.indexWhere((s) => s.value == selected);
    final selectedIndex = rawIndex < 0 ? 0 : rawIndex;
    final hasIcons = segments.any((s) => s.icon != null);
    final glassSegments = [
      for (final s in segments)
        lgw.GlassSegment(
          label: s.label,
          icon: s.icon != null ? Icon(s.icon, size: 16) : null,
        ),
    ];

    void handleSelect(int index) {
      final item = segments[index];
      if (item.enabled) onSelected(item.value);
    }

    final useScrollable = scrollable || segments.length > 6;
    final quality = reduced
        ? lgw.GlassQuality.minimal
        : lgw.GlassQuality.premium;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (useScrollable) {
          final scrollableControl = lgw.GlassSegmentedControl.scrollable(
            segments: glassSegments,
            selectedIndex: selectedIndex,
            onSegmentSelected: handleSelect,
            height: height,
            iconSize: 16,
            activeSelectedColor: colors.accent,
            selectedIconColor: colors.accent,
            unselectedIconColor: colors.onSurfaceVariant,
            selectedTextStyle: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.accent,
            ),
            unselectedTextStyle: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface.withValues(alpha: 0.78),
            ),
            useOwnLayer: true,
            quality: quality,
          );
          if (constraints.maxWidth.isFinite) {
            return scrollableControl;
          }
          final estimatedWidth = (segments.length * (hasIcons ? 104.0 : 96.0))
              .clamp(200.0, 720.0);
          return SizedBox(width: estimatedWidth, child: scrollableControl);
        }

        final control = lgw.GlassSegmentedControl(
          segments: glassSegments,
          selectedIndex: selectedIndex,
          onSegmentSelected: handleSelect,
          height: height,
          iconSize: 16,
          activeSelectedColor: colors.accent,
          selectedIconColor: colors.accent,
          unselectedIconColor: colors.onSurfaceVariant,
          selectedTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.accent,
          ),
          unselectedTextStyle: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: scheme.onSurface.withValues(alpha: 0.78),
          ),
          useOwnLayer: true,
          quality: quality,
        );

        if (constraints.maxWidth.isFinite) {
          return control;
        }
        final estimatedWidth = (segments.length * (hasIcons ? 104.0 : 84.0))
            .clamp(168.0, 520.0);
        return SizedBox(width: estimatedWidth, child: control);
      },
    );
  }
}

/// Filter / choice chip: official [lgw.GlassToggle.button] in Liquid Glass
/// mode, Material [ChoiceChip] in Flat / Desktop mode.
class LekisChoiceChip extends StatelessWidget {
  const LekisChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.avatar,
    this.icon,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final Widget? avatar;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (!LekisGlassStyleScope.isLiquidOf(context)) {
      return ChoiceChip(
        label: Text(label),
        avatar: avatar ?? (icon != null ? Icon(icon, size: 16) : null),
        selected: selected,
        onSelected: onSelected,
      );
    }

    final colors = context.lekisColors;
    final reduced = lekisReduceMotion(context);
    final quality = reduced
        ? lgw.GlassQuality.minimal
        : lgw.GlassQuality.premium;

    if (avatar != null) {
      return lgw.GlassToggle.button(
        value: selected,
        onChanged: onSelected == null ? null : (_) => onSelected!(!selected),
        activeColor: colors.accent,
        useOwnLayer: true,
        quality: quality,
        semanticsInMutuallyExclusiveGroup: true,
        semanticLabel: label,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            avatar!,
            const SizedBox(width: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    return lgw.GlassToggle.button(
      value: selected,
      onChanged: onSelected == null ? null : (_) => onSelected!(!selected),
      label: label,
      icon: icon != null ? Icon(icon, size: 16) : null,
      activeColor: colors.accent,
      useOwnLayer: true,
      quality: quality,
      semanticsInMutuallyExclusiveGroup: true,
    );
  }
}

/// Primary / secondary capsule action button (e.g. Play / Shuffle headers):
/// official [lgw.GlassButton.custom] in Liquid Glass mode, Material
/// [FilledButton.icon] / [FilledButton.tonalIcon] in Flat / Desktop mode.
class LekisActionButton extends StatelessWidget {
  const LekisActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.prominent = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    if (!LekisGlassStyleScope.isLiquidOf(context)) {
      final style = FilledButton.styleFrom(
        minimumSize: const Size(0, LekisSizes.touchTargetMin),
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
      );
      return prominent
          ? FilledButton.icon(
              style: style,
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
            )
          : FilledButton.tonalIcon(
              style: style,
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
            );
    }

    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    final reduced = lekisReduceMotion(context);
    final fg = prominent ? scheme.onPrimary : scheme.onSurface;
    return lgw.GlassButton.custom(
      onTap: onPressed ?? () {},
      enabled: onPressed != null,
      useOwnLayer: true,
      height: LekisSizes.touchTargetMin,
      shape: const lgw.LiquidRoundedSuperellipse(borderRadius: LekisRadius.pill),
      style: prominent
          ? lgw.GlassButtonStyle.prominent
          : lgw.GlassButtonStyle.filled,
      tintColor: prominent ? colors.accent : null,
      quality: reduced ? lgw.GlassQuality.minimal : lgw.GlassQuality.premium,
      stretch: 0.25,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: fg),
            const SizedBox(width: LekisSpacing.xs),
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
