// Desktop settings (Windows / macOS / Linux, wide windows): the Windows 11
// Settings layout.
//
//   ┌──────────────────┬───────────────────────────────────────┐
//   │ 设置             │ 播放                                  │
//   │ [查找设置   ]    │                                       │
//   │ 音乐             │ ┌───────────────────────────────────┐ │
//   │   下载           │ │ 输出设备             [默认    ⌄]  │ │
//   │   整理资料库     │ ├───────────────────────────────────┤ │
//   │ 通用             │ │ 无缝播放                 开 (●)   │ │
//   │  ▍播放           │ └───────────────────────────────────┘ │
//   │   …              │                                       │
//   └──────────────────┴───────────────────────────────────────┘
//
// Left: title, search box (Ctrl+F / ⌘F), the category list grouped like the
// phone home page (音乐 / 通用 / 更多). Right: the selected category's title
// and its sections, which render as Windows-style cards with dropdowns and
// labelled toggles (see settings_widgets.dart). Every row is reachable with
// Tab / arrow keys and shows hover and focus states.
//
// Type follows [LekisDesktopType]: the detail title (22) outranks the list
// title (18); list entries are 14 like the sidebar; group labels are 12 and
// muted in all three columns. A section whose title repeats the page title
// is not labelled again ([SettingsPageTitle]). 音源 is not listed: the
// sidebar already has it as a destination.
//
// Categories come from [SettingsCategory]; adding one there adds it here,
// to the phone home list and to the search.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../../shell/app_shell.dart';
import '../../shell/nav_icon.dart' show lekisNavForeground;
import '../../shell/navigation_state.dart';
import '../../theme/theme.dart';
import '../downloads/downloads_providers.dart';
import '../enrich/enrich_providers.dart';
import '../library/widgets/page_gutter.dart';
import '../sources/sources_providers.dart';
import 'settings_categories.dart';
import 'settings_page.dart' show SettingsSetupCard;
import 'settings_search.dart';
import 'strings.dart';
import 'widgets/settings_widgets.dart' show SettingsPageTitle;

/// Width of the category list on roomy desktop panes.
const double desktopSettingsNavWidth = 288;

/// Compact category list width when the settings pane is narrower than
/// [_kCompactNavBreakpoint] (e.g. inside 840–1200 dp windows with sidebar /
/// queue panel open).
const double desktopSettingsCompactNavWidth = 232;

const double _kCompactNavBreakpoint = 960;
const double _kSinglePaneBreakpoint = 700;

/// Widest the detail column gets, so a row's label and its control stay
/// within one glance on wide monitors (Windows Settings caps its cards too).
const double desktopSettingsDetailMaxWidth = LekisSizes.contentMaxForm;

class DesktopSettingsView extends ConsumerStatefulWidget {
  const DesktopSettingsView({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.onSearchSelected,
    this.target,
  });

  final SettingsCategory selected;
  final ValueChanged<SettingsCategory> onSelected;
  final ValueChanged<SettingsSearchItem> onSearchSelected;
  final SettingsSearchItem? target;

  static const Key searchKey = ValueKey('settings-search');

  @override
  ConsumerState<DesktopSettingsView> createState() =>
      _DesktopSettingsViewState();
}

class _DesktopSettingsViewState extends ConsumerState<DesktopSettingsView> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'settings.search');
  late final TabSubBackRegistry _subBackRegistry;
  late final TabSubBackHandler _subBackHandler;
  bool _showingDetail = false;
  bool _isSinglePane = false;

  String get _query => _search.text.trim().toLowerCase();

  void _setShowingDetail(bool showing) {
    if (_showingDetail == showing) return;
    setState(() => _showingDetail = showing);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _subBackRegistry.notifyChanged();
    });
  }

  @override
  void initState() {
    super.initState();
    _search.addListener(_onQueryChanged);
    HardwareKeyboard.instance.addHandler(_onKey);
    _subBackRegistry = ref.read(tabSubBackProvider);
    _subBackHandler = TabSubBackHandler(
      canPop: () => _isSinglePane && _showingDetail,
      pop: () {
        if (!_isSinglePane || !_showingDetail) return false;
        _setShowingDetail(false);
        return true;
      },
      popToRoot: () {
        if (_showingDetail) _setShowingDetail(false);
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _subBackRegistry.register(LekisDestination.settings, _subBackHandler);
      }
    });
  }

  @override
  void didUpdateWidget(covariant DesktopSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.target != null && widget.target != oldWidget.target) {
      _showingDetail = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _subBackRegistry.notifyChanged();
      });
    }
  }

  @override
  void dispose() {
    _subBackRegistry.unregister(LekisDestination.settings, _subBackHandler);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onQueryChanged() => setState(() {});

  /// Ctrl+F (⌘F on macOS) focuses the search box while this page is the
  /// visible tab and nothing is pushed over it.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.keyF) {
      return false;
    }
    final keys = HardwareKeyboard.instance;
    if (!(keys.isControlPressed || keys.isMetaPressed) ||
        keys.isAltPressed ||
        keys.isShiftPressed ||
        !mounted) {
      return false;
    }
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (ModalRoute.isCurrentOf(context) == false ||
        ModalRoute.isCurrentOf(Navigator.of(context).context) == false) {
      return false;
    }
    void focusSearch() {
      _searchFocus.requestFocus();
      _search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _search.text.length,
      );
    }

    if (_showingDetail) {
      _setShowingDetail(false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusSearch();
      });
    } else {
      focusSearch();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final singlePane = width < _kSinglePaneBreakpoint;
          if (_isSinglePane != singlePane) {
            _isSinglePane = singlePane;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _subBackRegistry.notifyChanged();
            });
          }
          if (singlePane) {
            return _showingDetail
                ? _detail(context, showBackButton: true)
                : _nav(context, singlePane: true);
          }
          final navWidth = width < _kCompactNavBreakpoint
              ? desktopSettingsCompactNavWidth
              : desktopSettingsNavWidth;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: navWidth,
                child: _nav(context, singlePane: false),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: context.lekisColors.outline.withValues(alpha: 0.6),
              ),
              Expanded(child: _detail(context, showBackButton: false)),
            ],
          );
        },
      ),
    ),
  );

  Widget _nav(BuildContext context, {required bool singlePane}) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final type = LekisDesktopText.of(context);
    final downloads = ref.watch(downloadsSummaryProvider);
    final pending = ref.watch(enrichPendingCountProvider);
    final query = _query;
    final results = searchSettings(ref, query);
    bool linkMatches(String title, String hint) =>
        query.isEmpty ||
        title.toLowerCase().contains(query) ||
        hint.toLowerCase().contains(query);

    final groups = <Widget>[
      for (final item in results)
        SettingsSearchRow(
          item: item,
          onTap: () {
            if (singlePane && !item.inPlugins) {
              _setShowingDetail(true);
            }
            widget.onSearchSelected(item);
          },
        ),
    ];
    VoidCallback? firstAction = results.isEmpty
        ? null
        : () {
            if (singlePane && !results.first.inPlugins) {
              _setShowingDetail(true);
            }
            widget.onSearchSelected(results.first);
          };
    for (final group in SettingsCategoryGroup.values) {
      final items = <_NavItem>[
        if (group == SettingsCategoryGroup.music) ...[
          if (linkMatches(
            SettingsStrings.downloads,
            SettingsStrings.downloadsHint,
          ))
            _NavItem(
              key: const ValueKey('settings-downloads'),
              icon: Icons.download_for_offline_outlined,
              title: SettingsStrings.downloads,
              tooltip: SettingsStrings.downloadsHint,
              trailing: downloads.activeCount > 0
                  ? const SizedBox.square(
                      dimension: LekisSpacing.md,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: () => openDownloads(context),
            ),
        ],
        for (final c in SettingsCategory.inGroup(group))
          if (c.matches(query))
            _NavItem(
              key: ValueKey('settings-category-${c.name}'),
              icon: c.icon,
              title: c.titleOf(context),
              tooltip: c.hint,
              selected: !singlePane && c == widget.selected,
              trailing:
                  c == SettingsCategory.organize &&
                      pending != null &&
                      pending > 0
                  ? Badge.count(count: pending)
                  : null,
              onTap: () {
                if (singlePane) _setShowingDetail(true);
                widget.onSelected(c);
              },
            ),
      ];
      if (items.isEmpty) continue;
      firstAction ??= items.first.onTap;
      groups.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.md,
            LekisSpacing.lg,
            LekisSpacing.md,
            LekisSpacing.xs,
          ),
          child: Semantics(
            header: true,
            child: Text(group.titleOf(context), style: type.sectionHeader),
          ),
        ),
      );
      groups.addAll(items);
    }

    final navHorizontalInset = pageGutterOf(context) - LekisSpacing.md;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        navHorizontalInset,
        0,
        singlePane ? navHorizontalInset : LekisSpacing.sm,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              LekisSpacing.md,
              LekisSpacing.xl,
              LekisSpacing.md,
              LekisSpacing.lg,
            ),
            child: Semantics(
              header: true,
              child: Text(context.l10n.settingsTitle, style: type.paneTitle),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.xs),
            child: TextField(
              key: DesktopSettingsView.searchKey,
              controller: _search,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => firstAction?.call(),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: colors.surfaceElevated,
                hintText: context.l10n.searchSettingsHint,
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: context.l10n.arb.playlistClearSearch,
                        iconSize: 16,
                        onPressed: _search.clear,
                        icon: const Icon(Icons.close_rounded),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(LekisRadius.sm),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(LekisRadius.sm),
                  borderSide: BorderSide(
                    color: colors.outline.withValues(alpha: 0.8),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(LekisRadius.sm),
                  borderSide: BorderSide(color: colors.accent, width: 1.5),
                ),
              ),
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(LekisSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          size: 22,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: LekisSpacing.xs),
                        Text(
                          SettingsStrings.searchEmpty,
                          style: type.secondary,
                        ),
                      ],
                    ),
                  )
                : FocusTraversalGroup(
                    child: ListView(
                      padding: EdgeInsets.only(
                        bottom: scrollEndPadding(context),
                      ),
                      children: groups,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _detail(BuildContext context, {required bool showBackButton}) {
    final sources = ref.watch(sourcesProvider).value;
    final noSources = sources != null && sources.isEmpty;
    final category = widget.selected;
    final gutter = pageGutterOf(context);
    final detail = KeyedSubtree(
      key: ValueKey(category),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              showBackButton ? gutter - LekisSpacing.md : gutter,
              LekisSpacing.xl,
              gutter,
              LekisSpacing.lg,
            ),
            child: Row(
              children: [
                if (showBackButton) ...[
                  BackButton(onPressed: () => _setShowingDetail(false)),
                  const SizedBox(width: LekisSpacing.xs),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      category.titleOf(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LekisDesktopText.of(context).pageTitle,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FocusTraversalGroup(
              child: ListView(
                key: PageStorageKey('settings-detail-${category.name}'),
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  0,
                  gutter,
                  scrollEndPadding(context),
                ),
                children: [
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: LekisSizes.contentMaxForm,
                      ),
                      child: SettingsPageTitle(
                        title: category.titleOf(context),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (noSources) const SettingsSetupCard(),
                            ...category.sections,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return widget.target?.reveal(detail) ?? detail;
  }
}

/// One row of the category list: Windows 11 navigation item (accent pill on
/// the selected row, subtle fill, hover / focus highlight, hint as tooltip).
/// No chevrons: in this master-detail layout every entry just switches the
/// pane (or opens a page in place), like Windows Settings.
class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.tooltip,
    this.selected = false,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? tooltip;
  final VoidCallback onTap;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final type = LekisDesktopText.of(context);
    final radius = BorderRadius.circular(LekisRadius.sm);
    final selectedBg = Color.alphaBlend(
      colors.accentSoft.withValues(alpha: 0.42),
      colors.surfaceElevated,
    );
    Widget item = Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: selected ? selectedBg : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          hoverColor: colors.accentSoft.withValues(alpha: 0.30),
          focusColor: colors.accentSoft.withValues(alpha: 0.40),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: LekisSpacing.xxl + LekisSpacing.sm,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: LekisSpacing.xs),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: LekisMotion.fast,
                    curve: Curves.easeOutCubic,
                    width: 3,
                    height: selected ? LekisSpacing.lg : 0,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(LekisRadius.pill),
                    ),
                  ),
                  const SizedBox(width: LekisSpacing.sm + 1),
                  Icon(
                    icon,
                    size: LekisSpacing.lg + LekisSpacing.xxs,
                    color: selected
                        ? lekisNavForeground(context)
                        : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: LekisSpacing.md),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: selected ? type.itemSelected : type.item,
                    ),
                  ),
                  if (trailing != null) ...[
                    trailing!,
                    const SizedBox(width: LekisSpacing.sm),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (tooltip != null) {
      item = Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 600),
        child: item,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(selected: selected, button: true, child: item),
    );
  }
}
