part of 'settings_widgets.dart';

/// IconButton 自带一圈内边距；把它向外挪一点，让图标和箭头 / 数值的右边缘对齐。
Widget settingsAlignTrailing(Widget trailing) => trailing is IconButton
    ? Transform.translate(
        offset: const Offset(LekisSpacing.md, 0),
        child: trailing,
      )
    : trailing;

/// 行首图标：统一尺寸、元信息色；需要强调（如错误）时可以覆盖颜色。
class SettingsLeadingIcon extends StatelessWidget {
  const SettingsLeadingIcon(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: _desktop ? LekisSpacing.lg + LekisSpacing.xs : _iconSlot,
    color: color ?? context.lekisColors.onSurfaceVariant,
  );
}

/// 一行设置：图标、标题、可选说明、右侧的值 / 控件 / 箭头。最小高度 48dp。
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.annotation,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.selected = false,
  });

  final IconData icon;
  final String title;

  /// Short status beside the title. Wraps without narrowing the subtitle.
  final String? annotation;

  /// 说明文字；默认用 bodySmall（元信息色），可以覆盖颜色。
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// 是否在末尾显示进入下一级的箭头。
  final bool chevron;

  /// 双栏布局里右栏正在显示这一行对应的子页面。
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final row = _build(context, theme, colors);
    if (onTap == null && !selected) return row;
    return Semantics(
      container: true,
      button: onTap == null ? null : true,
      selected: selected ? true : null,
      child: selected
          ? DecoratedBox(
              decoration: settingsPanelDecoration(context),
              child: row,
            )
          : row,
    );
  }

  Widget _build(BuildContext context, ThemeData theme, LekisColors colors) {
    final desktop = _desktop ? LekisDesktopText.of(context) : null;
    final label = Text(
      title,
      style: desktop?.rowTitle ?? theme.textTheme.bodyLarge,
    );
    final end = chevron
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (trailing != null) ...[
                trailing!,
                const SizedBox(width: LekisSpacing.xs),
              ],
              const Icon(Icons.chevron_right_rounded),
            ],
          )
        : trailing;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        // Desktop rows are a touch taller (Windows 11 cards) but carry the
        // same content; mobile keeps the 48 dp touch target.
        constraints: BoxConstraints(
          minHeight: _desktop
              ? LekisSizes.touchTargetMin + LekisSpacing.md
              : LekisSizes.touchTargetMin,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: LekisSpacing.lg,
            vertical: _desktop ? LekisSpacing.md : LekisSpacing.sm,
          ),
          child: Row(
            children: [
              SettingsLeadingIcon(icon),
              const SizedBox(width: LekisSpacing.lg),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (annotation == null)
                      label
                    else
                      Wrap(
                        spacing: LekisSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          label,
                          Text(
                            annotation!,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.accent,
                            ),
                          ),
                        ],
                      ),
                    if (subtitle != null) ...[
                      const SizedBox(height: LekisSpacing.xxs),
                      DefaultTextStyle.merge(
                        style: desktop?.secondary ?? theme.textTheme.bodySmall,
                        child: subtitle!,
                      ),
                    ],
                  ],
                ),
              ),
              if (end != null) ...[
                const SizedBox(width: LekisSpacing.md),
                IconTheme.merge(
                  data: IconThemeData(color: colors.onSurfaceVariant),
                  child: DefaultTextStyle.merge(
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    child: settingsAlignTrailing(end),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 开关行：整行可点。
class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final toggle = LekisSwitch(value: value, onChanged: onChanged);
    return MergeSemantics(
      child: SettingsTile(
        icon: icon,
        title: title,
        subtitle: subtitle == null ? null : Text(subtitle!),
        // Windows-style toggle: the state is spelled out next to it.
        trailing: _desktop
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      value
                          ? SettingsWidgetStrings.on
                          : SettingsWidgetStrings.off,
                    ),
                  ),
                  const SizedBox(width: LekisSpacing.sm),
                  toggle,
                ],
              )
            : toggle,
        onTap: onChanged == null ? null : () => onChanged!(!value),
      ),
    );
  }
}

/// 控件放在标题下面的设置行（分段按钮、下拉框、预览选择器等）。
class SettingsBlockTile extends StatelessWidget {
  const SettingsBlockTile({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.hint,
    this.trailing,
    this.titleStyle,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final String? hint;
  final Widget? trailing;

  /// 覆盖标题样式（例如把状态文字作为标题时用元信息色）。
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 宽窗口里控件和标题文字对齐；手机上让控件用满整行宽度。
    final indent = context.isCompactWidth
        ? 0.0
        : settingsTextInset - LekisSpacing.lg;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.lg,
        vertical: LekisSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _iconSlot),
            child: Row(
              children: [
                SettingsLeadingIcon(icon),
                const SizedBox(width: LekisSpacing.lg),
                Expanded(
                  child: Text(
                    title,
                    style:
                        titleStyle ??
                        (_desktop
                            ? LekisDesktopText.of(context).rowTitle
                            : theme.textTheme.bodyLarge),
                  ),
                ),
                if (trailing != null) settingsAlignTrailing(trailing!),
              ],
            ),
          ),
          const SizedBox(height: LekisSpacing.sm),
          Padding(
            padding: EdgeInsets.only(left: indent),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                child,
                if (hint != null) ...[
                  const SizedBox(height: LekisSpacing.sm),
                  Text(
                    hint!,
                    style: _desktop
                        ? LekisDesktopText.of(context).secondary
                        : theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置控件自己的几处文案。
abstract final class SettingsWidgetStrings {
  static String get on => L10n.arb.settingsOn;
  static String get off => L10n.arb.settingsOff;
}

/// 下拉框里的一个选项。
@immutable
class SettingsChoice<T> {
  const SettingsChoice(this.value, this.label, {this.enabled = true});

  final T value;
  final String label;

  /// `false`：显示但不能选（例如当前设备不支持独占）。
  final bool enabled;
}

/// A settings value that opens a choice list. Wrapping the result in
/// SettingsChoice keeps a nullable value (system default) distinct from Cancel.
class SettingsSelectField<T> extends StatelessWidget {
  const SettingsSelectField({
    super.key,
    required this.title,
    required this.icon,
    required this.value,
    required this.choices,
    required this.onChanged,
  });

  final String title;
  final IconData icon;
  final T value;
  final List<SettingsChoice<T>> choices;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final select = onChanged;
    if (_desktop) {
      return SettingsComboBox<T>(
        value: value,
        choices: choices,
        onChanged: choices.isEmpty ? null : select,
      );
    }
    final selected = choices
        .where((choice) => choice.value == value)
        .firstOrNull;
    final colors = context.lekisColors;
    return Semantics(
      label: title,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.surfaceVariant,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LekisRadius.md),
          ),
        ),
        onPressed: select == null || !choices.any((item) => item.enabled)
            ? null
            : () async {
                FocusManager.instance.primaryFocus?.unfocus();
                final result = await showLekisActionList<SettingsChoice<T>>(
                  context,
                  title: title,
                  actions: [
                    for (final choice in choices)
                      LekisMenuAction(
                        choice,
                        icon,
                        choice.label,
                        enabled: choice.enabled,
                        selected: value == choice.value,
                      ),
                  ],
                );
                if (context.mounted && result != null) select(result.value);
              },
        child: Row(
          children: [
            Expanded(
              child: Text(
                selected?.label ?? '—',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: LekisSpacing.sm),
            Icon(Icons.expand_more_rounded, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// 桌面的下拉框（Windows 的 ComboBox）：当前值 + 向下箭头，点开是菜单，
/// 当前项前面打勾。支持键盘（方向键 / Enter / Esc）和鼠标悬停。
class SettingsComboBox<T> extends StatelessWidget {
  const SettingsComboBox({
    super.key,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.controller,
    this.minWidth = 128,
    this.maxWidth = 280,
  });

  final T value;
  final List<SettingsChoice<T>> choices;

  /// `null` 时禁用。
  final ValueChanged<T>? onChanged;

  /// 让整行点击也能打开菜单。
  final MenuController? controller;
  final double minWidth;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final current = choices.where((c) => c.value == value).firstOrNull;
    return MenuAnchor(
      controller: controller,
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(maxWidth, double.infinity)),
      ),
      menuChildren: [
        for (final choice in choices)
          MenuItemButton(
            key: ValueKey('settings-choice-${choice.label}'),
            leadingIcon: SizedBox.square(
              dimension: LekisSpacing.lg,
              child: choice.value == value
                  ? const Icon(Icons.check_rounded, size: LekisSpacing.lg)
                  : null,
            ),
            onPressed: choice.enabled && onChanged != null
                ? () => onChanged!(choice.value)
                : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: (maxWidth - LekisSpacing.lg * 3).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Text(
                choice.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
      // Hug the label (within min / max) and keep the arrow on the right
      // edge, like a Windows ComboBox — no empty half box.
      builder: (context, menu, _) => IntrinsicWidth(
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth, maxWidth: maxWidth),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: Size(
                0,
                _desktop
                    ? LekisSizes.buttonHeightDesktop
                    : LekisSizes.buttonHeight,
              ),
              padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
              alignment: AlignmentDirectional.centerStart,
              foregroundColor: theme.colorScheme.onSurface,
              side: BorderSide(color: colors.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  _desktop ? LekisRadius.sm : LekisRadius.md,
                ),
              ),
            ),
            onPressed: onChanged == null
                ? null
                : () => menu.isOpen ? menu.close() : menu.open(),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    current?.label ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: LekisSpacing.sm),
                Icon(
                  Icons.expand_more_rounded,
                  size: LekisSpacing.lg + LekisSpacing.xxs,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行“标题 + 说明 + 右侧下拉框”的设置（桌面用它代替分段按钮 / 选择片）。
/// 整行可点，点击打开下拉菜单。
class SettingsDropdownTile<T> extends StatefulWidget {
  const SettingsDropdownTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.subtitle,
    this.leading = const [],
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final T value;
  final List<SettingsChoice<T>> choices;
  final ValueChanged<T>? onChanged;

  /// 放在下拉框前面的附加控件（例如“刷新设备”按钮）。
  final List<Widget> leading;

  @override
  State<SettingsDropdownTile<T>> createState() =>
      _SettingsDropdownTileState<T>();
}

class _SettingsDropdownTileState<T> extends State<SettingsDropdownTile<T>> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    if (!_desktop) {
      return SettingsBlockTile(
        icon: widget.icon,
        title: widget.title,
        hint: widget.subtitle,
        trailing: widget.leading.isEmpty
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: widget.leading),
        child: SettingsSelectField<T>(
          icon: widget.icon,
          title: widget.title,
          value: widget.value,
          choices: widget.choices,
          onChanged: widget.onChanged,
        ),
      );
    }
    return SettingsTile(
      icon: widget.icon,
      title: widget.title,
      subtitle: widget.subtitle == null ? null : Text(widget.subtitle!),
      onTap: widget.onChanged == null ? null : _menu.open,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...widget.leading,
          SettingsComboBox<T>(
            controller: _menu,
            value: widget.value,
            choices: widget.choices,
            onChanged: widget.onChanged,
          ),
        ],
      ),
    );
  }
}
