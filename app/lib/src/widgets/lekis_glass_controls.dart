// Unified Material 3 interactive controls used across mobile and desktop so
// switches, segmented controls, chips and action buttons stay visually
// cohesive everywhere in the app.

import 'package:material_ui/material_ui.dart';

import '../platform/ui_profile.dart';
import '../theme/theme.dart';

/// Toggle switch rendered as a standard Material 3 [Switch].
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
    final control = Switch(value: value, onChanged: onChanged);
    if (semanticLabel == null) return control;
    return Semantics(label: semanticLabel, child: control);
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

/// Material 3 [SegmentedButton] wrapper.
class LekisSegmentedControl<T> extends StatelessWidget {
  const LekisSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.height,
    this.scrollable = false,
  });

  final List<LekisSegmentItem<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  /// Optional explicit height override. Defaults to the platform-aware height
  /// from [SegmentedButtonThemeData] ([LekisSizes.buttonHeightDesktop] on
  /// desktop, [LekisSizes.segmentedHeight] on mobile).
  final double? height;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final desktop = UiProfile.current.isDesktop;
    final resolvedHeight =
        height ??
        (desktop ? LekisSizes.buttonHeightDesktop : LekisSizes.segmentedHeight);
    final control = SegmentedButton<T>(
      showSelectedIcon: false,
      style: ButtonStyle(
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: desktop ? 10 : LekisSpacing.md),
        ),
        minimumSize: WidgetStatePropertyAll(Size(0, resolvedHeight)),
      ),
      segments: [
        for (final s in segments)
          ButtonSegment<T>(
            value: s.value,
            enabled: s.enabled,
            icon: s.icon != null ? Icon(s.icon) : null,
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(s.label, maxLines: 1, softWrap: false),
            ),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (set) => onSelected(set.first),
    );
    if (!scrollable) return control;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: control,
    );
  }
}

/// Material 3 [ChoiceChip] wrapper.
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
    return ChoiceChip(
      label: Text(label),
      avatar: avatar ?? (icon != null ? Icon(icon, size: 16) : null),
      selected: selected,
      onSelected: onSelected,
    );
  }
}

/// Primary / secondary action button backed by Material 3
/// [FilledButton.icon] / [FilledButton.tonalIcon].
@Deprecated('Use FilledButton.icon or FilledButton.tonalIcon directly.')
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
    return prominent
        ? FilledButton.icon(
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          )
        : FilledButton.tonalIcon(
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          );
  }
}
