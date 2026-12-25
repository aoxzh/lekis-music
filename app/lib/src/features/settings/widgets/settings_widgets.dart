// 设置区的共用骨架：页头、分组、行。
//
// 设置是“后台”页面：更安静、更密，但页头位置、边距、字号和资料库 / 音源一致。
// 所有设置页（含子页面）都用这里的组件，不再用 Material 默认的 AppBar / ListTile。
//
// 两种外观，由 [UiProfile.desktopSettings] 决定，调用方不用分支：
//  * 手机 / 平板：平铺的行 + 发丝分隔线，控件放在标题下面。
//  * 桌面（Windows / macOS / Linux）：Windows 11 设置那样的分组卡片，
//    行更紧凑，开关前面带“开 / 关”，选项用下拉框（[SettingsDropdownTile]）。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_l10n.dart';
import '../../../platform/ui_profile.dart';
import '../../../theme/theme.dart';
import '../../../widgets/action_menu.dart';
import '../../../widgets/lekis_glass_controls.dart';
import '../../library/widgets/page_gutter.dart';
import '../../sources/common.dart';
import 'settings_reveal.dart';

part 'settings_controls.dart';

/// 行首图标占的宽度（也是图标尺寸）。
const double _iconSlot = LekisSpacing.xl;

/// 行自身的左右内边距（水波纹铺满整行，内容仍落在页边距上）。
const double settingsRowInset = LekisSpacing.lg;

/// 行内文字相对分组左边缘的起点；分隔线从这里开始。
const double settingsTextInset = LekisSpacing.lg + _iconSlot + LekisSpacing.lg;

/// 柔和底色容器：柔和表面色、无描边、不用投影。
BoxDecoration settingsPanelDecoration(BuildContext context) {
  final colors = context.lekisColors;
  return BoxDecoration(
    color: colors.surfaceVariant,
    borderRadius: BorderRadius.circular(
      _desktop ? LekisRadius.sm : LekisRadius.md,
    ),
  );
}

/// 分组卡片：略高于页面底色的面 + 1px 描边，不用投影。
BoxDecoration settingsCardDecoration(BuildContext context) {
  final colors = context.lekisColors;
  return BoxDecoration(
    color: colors.surfaceElevated,
    borderRadius: BorderRadius.circular(
      _desktop ? LekisRadius.sm : LekisRadius.md,
    ),
    border: Border.all(color: colors.outline),
  );
}

bool get _desktop => UiProfile.current.desktopSettings;

/// 与资料库同位置、同字号的页头。被推入的子页面自动带返回按钮。
class SettingsPageHeader extends StatelessWidget {
  const SettingsPageHeader({
    super.key,
    required this.title,
    this.actions = const [],
  });

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutterOf(context);
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final theme = Theme.of(context);
    final compactHeader = canPop && !_desktop;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        // 返回按钮的图标和下方内容的左边缘对齐。
        canPop ? gutter - LekisSpacing.md : gutter,
        compactHeader ? LekisSpacing.xs : LekisSpacing.lg,
        gutter - LekisSpacing.sm,
        compactHeader ? LekisSpacing.xs : LekisSpacing.md,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: LekisSizes.touchTargetMin),
        child: Row(
          children: [
            if (canPop) ...[
              const BackButton(),
              const SizedBox(width: LekisSpacing.xs),
            ],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _desktop
                      ? LekisDesktopText.of(context).pageTitle
                      : compactHeader
                      ? theme.textTheme.titleLarge
                      : theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// 设置页面骨架：页头 + 内容，内容区自己负责滚动和底部留白。
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
  });

  final String title;
  final List<Widget> actions;
  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsPageHeader(title: title, actions: actions),
          Expanded(child: body),
        ],
      ),
    ),
  );
}

/// 设置内容的左右边距：页面边距；宽窗口里限制内容宽度并靠左对齐在标题下方。
/// 底部留出迷你播放器 / 浮动标签栏的空间。
EdgeInsets settingsContentPadding(BuildContext context, double maxWidth) {
  // Rows are flat (no card) and carry their own 16dp inner padding so the
  // ripple spans the row; pull the list out by that much so icons, section
  // headers and the page title all start on the page gutter.
  // Desktop cards carry the inset inside themselves, so no pull-out.
  final pull = _desktop ? 0.0 : settingsRowInset;
  final gutter = pageGutterOf(context) - pull;
  final right = math.max(
    gutter,
    maxWidth - pageGutterOf(context) - featureMaxContentWidth - pull,
  );
  return EdgeInsets.fromLTRB(
    gutter,
    LekisSpacing.sm,
    right,
    scrollEndPadding(context),
  );
}

/// 设置内容列表（少量固定内容）。
class SettingsListView extends StatelessWidget {
  const SettingsListView({super.key, required this.children, this.physics});

  final List<Widget> children;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ListView(
      physics: physics,
      padding: settingsContentPadding(context, constraints.maxWidth),
      children: children,
    ),
  );
}

/// 设置内容的 sliver 版本，给可能很长的列表用（下载、补全等）。
class SettingsScrollView extends StatelessWidget {
  const SettingsScrollView({super.key, required this.slivers, this.physics});

  final List<Widget> slivers;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => CustomScrollView(
      physics: physics,
      slivers: [
        SliverPadding(
          padding: settingsContentPadding(context, constraints.maxWidth),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    ),
  );
}

/// 桌面设置详情页的页面标题。小节标题和它一样时不再重复显示
/// （例如“外观”页里的“外观”分组）。
class SettingsPageTitle extends InheritedWidget {
  const SettingsPageTitle({
    super.key,
    required this.title,
    required super.child,
  });

  final String title;

  static String? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPageTitle>()?.title;

  @override
  bool updateShouldNotify(SettingsPageTitle oldWidget) =>
      title != oldWidget.title;
}

/// 小节标题：与首页书架标题同一风格，缩小一级。
///
/// 桌面上和侧栏的“浏览”、分类列表的“音乐 / 通用”同一层级：12 px 中等字重的
/// 元信息色（[LekisDesktopType.sectionHeader]），三栏共用。
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_desktop &&
        trailing == null &&
        SettingsPageTitle.of(context) == title) {
      // The page title right above already says this.
      return const SizedBox(height: LekisSpacing.xs);
    }
    return Padding(
      padding: _desktop
          // Desktop: a semibold label just above its card, like Windows 11.
          ? const EdgeInsets.fromLTRB(
              LekisSpacing.xxs,
              LekisSpacing.sm,
              LekisSpacing.xxs,
              LekisSpacing.sm,
            )
          : const EdgeInsets.fromLTRB(
              settingsRowInset,
              LekisSpacing.sm,
              settingsRowInset,
              LekisSpacing.xs,
            ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: _desktop
                    ? LekisDesktopText.of(context).sectionHeader
                    : text.labelLarge?.copyWith(
                        color: context.lekisColors.accent,
                      ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 一组可能很长的行（sliver）：小标题 + 平铺的行，按需构建。
///
/// 面板里每行自带透明 Material，水波纹画在面板之上。
class SettingsSliverSection extends StatelessWidget {
  const SettingsSliverSection({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    this.dividerIndent = settingsTextInset,
  });

  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    Widget list = SliverList.separated(
      itemCount: itemCount,
      itemBuilder: (context, i) => Material(
        type: MaterialType.transparency,
        child: itemBuilder(context, i),
      ),
      separatorBuilder: (_, _) =>
          Divider(height: 1, indent: _desktop ? 0 : dividerIndent),
    );
    if (_desktop) {
      list = DecoratedSliver(
        decoration: settingsCardDecoration(context),
        sliver: list,
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: SettingsSectionHeader(title)),
        list,
        const SliverToBoxAdapter(child: SizedBox(height: LekisSpacing.xl)),
      ],
    );
  }
}

/// 一组设置：小标题 + 平铺的行。
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.dividerIndent = settingsTextInset,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LekisSpacing.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(title, trailing: trailing),
        SettingsGroup(dividerIndent: dividerIndent, children: children),
      ],
    ),
  );
}

/// 平铺的一组行，行与行之间是从文字起点开始的 1px 分隔线。
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.children,
    this.dividerIndent = settingsTextInset,
  });

  final List<Widget> children;

  /// 分隔线起点；行首不是图标（例如封面）时传入对应的文字起点。
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    Widget row(Widget child) => SettingsReveal.control(
      context,
      child,
      key: child is SettingsBlockTile
          ? child.key ?? child.child.key
          : child.key,
    );
    if (_desktop) {
      // Windows 11: one card per group, full-width hairlines between rows.
      final colors = context.lekisColors;
      return DecoratedBox(
        decoration: settingsCardDecoration(context),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(LekisRadius.sm),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.outline),
                  row(children[i]),
                ],
              ],
            ),
          ),
        ),
      );
    }
    // Flat rows on the page background, hairline dividers between them —
    // no card, so Settings reads like the rest of the app's lists.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: dividerIndent),
            row(children[i]),
          ],
        ],
      ),
    );
  }
}
