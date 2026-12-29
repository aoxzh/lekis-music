// Adaptive navigation shell.
//
//  * windows below 840 dp (phones, portrait tablets, narrow desktop) →
//    floating tab bar + MiniPlayer above it (or side tabs, per the nav bar
//    position setting); on wider portrait screens both capsules stay centred
//  * expanded windows 840 dp and wider (desktop, landscape tablets, unfolded
//    foldables; see [UiProfile.desktopShell] and [shellChromeModeFor]) →
//    sidebar + full-width PlayerBar along the bottom (+ optional right
//    context panel at >= 1200 dp)
//  * compact height (< 480 dp, e.g. phone landscape / split screen) →
//    NavigationRail
//
// Every size has the same destinations; each tab owns a nested Navigator
// kept alive in an IndexedStack, and the whole tab stack sits under one
// GlobalKey so resizing / folding only re-arranges the chrome around it.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lekis/src/bridge/dto.dart' show SpatialGroupModeDto;
import 'package:lekis/src/features/connect/connect_active.dart';
import 'package:lekis/src/features/connect/connect_providers.dart';
import 'package:lekis/src/features/connect/connect_runtime_host.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/now_playing/now_playing_route.dart';
import 'package:lekis/src/features/player/mini_player.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/settings/app_updater_provider.dart';
import 'package:lekis/src/features/sources/sources_page.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/layout/resizable_pane_divider.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/android_home_widget.dart';
import 'package:lekis/src/platform/file_drop.dart';
import 'package:lekis/src/theme/tokens.dart';

import 'destinations.dart';
import 'nav_bar_position.dart';
import 'navigation_state.dart';
import 'now_playing_context.dart';
import 'routes.dart';
import 'shell_chrome.dart';
import 'sidebar.dart';
import 'tab_bar.dart';

export 'destinations.dart' show LekisDestination;
export 'routes.dart'
    show
        openDownloads,
        openEnrichReview,
        openNowPlaying,
        openPlugins,
        NowPlayingRoute;

// 手机与窄窗口（< 840 dp）采用底部悬浮导航栏（或在「外观 → 导航栏位置」切到左/右侧
// 竖向胶囊）；宽窗口（>= 840 dp 且高度 >= 480 dp，涵盖桌面端与横屏平板/展开折叠屏，
// 见 [UiProfile.desktopShell] 与 [shellChromeModeFor]）切到侧边栏 + 底部播放栏。
ShellChromeMode _chromeModeOf(BuildContext context, NavBarPosition navPos) =>
    shellChromeModeFor(size: MediaQuery.sizeOf(context), navPosition: navPos);

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  /// Switches the shell to [destination] from anywhere below it.
  static void select(BuildContext context, LekisDestination destination) =>
      context.findAncestorStateOfType<_AppShellState>()?._select(destination);

  static void openAddSource(BuildContext context) =>
      context.findAncestorStateOfType<_AppShellState>()?._openAddSource();

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _destinations = LekisDestination.values;

  final _tabsKey = GlobalKey(debugLabel: 'AppShell.tabs');
  final _sourcesPageKey = GlobalKey<SourcesPageState>();
  final _navigatorKeys = [
    for (final d in _destinations)
      GlobalKey<NavigatorState>(debugLabel: 'tab:${d.name}'),
  ];
  final _heroControllers = [
    for (final _ in _destinations) MaterialApp.createMaterialHeroController(),
  ];

  /// Only mount each top-level tab on first visit so idle tabs (Search,
  /// Podcasts, Sources, Settings) do not allocate widget trees & caches at
  /// startup.
  late final Set<LekisDestination> _mountedTabs = {
    ref.read(activeDestinationProvider),
  };

  LekisDestination get _current => ref.read(activeDestinationProvider);

  NavigatorState? get _currentNavigator =>
      _navigatorKeys[_current.index].currentState;

  StreamSubscription<void>? _widgetOpen;

  @override
  void initState() {
    super.initState();
    // 点按 Android 桌面小组件 → 打开正在播放页。
    _widgetOpen = homeWidgetOpenRequests.listen((_) {
      if (mounted) unawaited(openNowPlaying(context));
    });
  }

  @override
  void dispose() {
    unawaited(_widgetOpen?.cancel());
    for (final c in _heroControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _select(LekisDestination destination) {
    if (destination == LekisDestination.settings) {
      // 用户点进设置页时每天最多自动检测一次更新，当天不再重复触发。
      unawaited(ref.read(appUpdaterProvider.notifier).checkOncePerDay());
    }
    if (destination == _current) {
      // Re-selecting the active tab returns to its root (including nested
      // sub-navigators such as phone folder browsing).
      _currentNavigator?.popUntil((route) => route.isFirst);
      ref.read(tabSubBackProvider).popToRoot(destination);
      return;
    }
    _mountedTabs.add(destination);
    ref.read(activeDestinationProvider.notifier).set(destination);
  }

  void _openAddSource() {
    final alreadyMounted = _mountedTabs.contains(LekisDestination.sources);
    _select(LekisDestination.sources);
    if (alreadyMounted) {
      _currentNavigator?.popUntil(
        (route) => route.isFirst && !route.willHandlePopInternally,
      );
      _sourcesPageKey.currentState?.addSource();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _sourcesPageKey.currentState?.addSource();
      });
    }
  }

  void _onSystemBack(bool didPop, Object? _) {
    if (didPop) return;
    final navigator = _currentNavigator;
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
    } else if (ref.read(tabSubBackProvider).pop(_current)) {
      // Handled by a nested sub-navigator inside the current tab.
    } else if (_current != LekisDestination.home) {
      _mountedTabs.add(LekisDestination.home);
      ref.read(activeDestinationProvider.notifier).set(LekisDestination.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(activeDestinationProvider);
    final subBack = ref.watch(tabSubBackProvider);
    _mountedTabs.add(current);

    final tabs = KeyedSubtree(
      key: _tabsKey,
      child: NotificationListener<NavigationNotification>(
        // Nested navigators report push/pop here; rebuild so the PopScope
        // below knows whether back belongs to the tab or the app.
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
          return false;
        },
        child: IndexedStack(
          index: current.index,
          sizing: StackFit.expand,
          children: [
            for (final d in _destinations)
              if (_mountedTabs.contains(d))
                _TabNavigator(
                  key: ValueKey(d),
                  page: d.buildPage(sourcesPageKey: _sourcesPageKey),
                  active: d == current,
                  navigatorKey: _navigatorKeys[d.index],
                  heroController: _heroControllers[d.index],
                )
              else
                const SizedBox.shrink(),
          ],
        ),
      ),
    );

    final navPos = ref.watch(navBarPositionProvider);
    final mode = _chromeModeOf(context, navPos);
    final content = ShellChrome(mode: mode, navPosition: navPos, child: tabs);
    return ListenableBuilder(
      listenable: subBack,
      builder: (context, child) {
        final canPopNow =
            (_navigatorKeys[current.index].currentState?.canPop() ?? false) ||
            subBack.canPop(current);
        return PopScope<Object?>(
          canPop: current == LekisDestination.home && !canPopNow,
          onPopInvokedWithResult: _onSystemBack,
          child: child!,
        );
      },
      // Starts Connect once (listen + advertise + browse) and shows the
      // pairing code when another device asks to pair with this one.
      child: FileDropHost(
        child: DesktopLyricsRuntimeHost(
          child: ConnectRuntimeHost(
            child: switch (mode) {
              ShellChromeMode.bottomBar => _BottomBarLayout(
                current: current,
                onSelected: _select,
                content: content,
              ),
              ShellChromeMode.sideTabs => _SideTabsLayout(
                current: current,
                onSelected: _select,
                position: navPos,
                content: content,
              ),
              ShellChromeMode.rail => _RailLayout(
                current: current,
                onSelected: _select,
                content: content,
              ),
              ShellChromeMode.sidebar => _SidebarLayout(
                current: current,
                onSelected: _select,
                content: content,
              ),
            },
          ),
        ),
      ),
    );
  }
}

/// One tab: a nested navigator whose root is the destination page.
class _TabNavigator extends StatelessWidget {
  const _TabNavigator({
    super.key,
    required this.page,
    required this.active,
    required this.navigatorKey,
    required this.heroController,
  });

  final Widget page;
  final bool active;
  final GlobalKey<NavigatorState> navigatorKey;
  final HeroController heroController;

  @override
  Widget build(BuildContext context) {
    return TickerMode(
      enabled: active,
      child: HeroMode(
        enabled: active,
        child: ExcludeFocus(
          excluding: !active,
          child: HeroControllerScope(
            controller: heroController,
            child: RepaintBoundary(
              child: Navigator(
                key: navigatorKey,
                onGenerateRoute: (settings) => MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => page,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomBarLayout extends ConsumerWidget {
  const _BottomBarLayout({
    required this.current,
    required this.onSelected,
    required this.content,
  });

  final LekisDestination current;
  final ValueChanged<LekisDestination> onSelected;
  final Widget content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      // Leave keyboard inset handling to the inner page Scaffold so forms
      // inside a nested Navigator do not subtract viewInsets twice, matching
      // _SideTabsLayout, _RailLayout, and _SidebarLayout.
      resizeToAvoidBottomInset: false,
      // The mini player and the tab bar float over the content; Scaffold adds
      // the chrome height to MediaQuery.padding.bottom so the last item
      // still scrolls clear (see scrollEndPadding).
      extendBody: true,
      body: content,
      bottomNavigationBar: RepaintBoundary(
        child: _BottomChromeFade(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A slim capsule exactly as wide as the tab capsule below it, with
              // a gap between them: two stacked pills, not one crowded slab.
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.lg - LekisSizes.miniPlayerMargin,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          LekisTabBar.horizontalMaxWidth(context) +
                          LekisSizes.miniPlayerMargin * 2,
                    ),
                    child: const MiniPlayer(),
                  ),
                ),
              ),
              LekisTabBar(selected: current, onSelected: onSelected),
            ],
          ),
        ),
      ),
    );
  }
}

/// Soft edge fade beneath the floating flat chrome so opaque cards separate
/// cleanly without heavy drop shadows.
class _BottomChromeFade extends StatelessWidget {
  const _BottomChromeFade({required this.child});

  final Widget child;

  static const double _fade = 60;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -_fade / 2,
          bottom: 0,
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, c) {
                final solid = (_fade / c.maxHeight).clamp(0.0, 1.0);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        bg.withValues(alpha: 0),
                        bg.withValues(alpha: 0.72),
                        bg.withValues(alpha: 0.88),
                      ],
                      stops: [0, solid, 1],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 侧边悬浮玻璃导航栏（左 / 右），参照 Apple iPhone Duo 非对称安全区（asymmetric
/// safeAreaInsets）设计：
/// - 页面根容器始终全宽铺满（不做硬裁切），首页横滑画廊与快捷胶囊直接从透明玻璃下穿过折射；
/// - 通过 [MediaQuery.padding] 向导航栏所在侧注入非对称安全区，使全应用所有静态按钮、
///   列表尾标、设置开关、Hero 播放键与 A–Z 索引条自动避让，零遮挡。
class _SideTabsLayout extends ConsumerWidget {
  const _SideTabsLayout({
    required this.current,
    required this.onSelected,
    required this.position,
    required this.content,
  });

  final LekisDestination current;
  final ValueChanged<LekisDestination> onSelected;
  final NavBarPosition position;
  final Widget content;

  /// 竖向悬浮胶囊自身宽度 + 边缘间距 + 呼吸留白（注入到对应侧的 SafeArea）。
  static const double sideSafeInset =
      LekisTabBarTokens.height + LekisSpacing.md + LekisSpacing.sm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(playbackProvider.select((s) => s.hasTrack));
    final hasRemote = ref.watch(activeRemoteProvider) != null;
    final isSpatialMember = ref.watch(
      spatialGroupProvider.select((s) => s.mode == SpatialGroupModeDto.member),
    );
    final mq = MediaQuery.of(context);
    // Reserve the band the floating mini player really occupies (card +
    // margin + gesture inset), not just the card.
    final mini = (hasTrack || hasRemote || isSpatialMember)
        ? MiniPlayer.bottomBandHeight(context)
        : 0.0;
    final isLeft = position == NavBarPosition.left;
    return Scaffold(
      // The content below gets a MediaQuery read from *outside* this
      // Scaffold, i.e. still carrying the keyboard inset. If this Scaffold
      // also shrank for the keyboard, the page's own Scaffold would subtract
      // it a second time and a form with the keyboard up (Sources > Add >
      // host) went blank on the Fold5. Leave the keyboard to the page.
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // 全宽绘制 + 非对称安全区：静态交互区自动避让，横向滚动流可无裁切穿过玻璃。
          Positioned.fill(
            child: MediaQuery(
              data: mq.copyWith(
                padding: mq.padding.copyWith(
                  left: isLeft
                      ? mq.padding.left + sideSafeInset
                      : mq.padding.left,
                  right: isLeft
                      ? mq.padding.right
                      : mq.padding.right + sideSafeInset,
                  bottom: mq.padding.bottom + mini,
                ),
              ),
              child: content,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: LekisSizes.floatingMiniPlayerMaxWidth,
                ),
                child: const MiniPlayer(atBottomEdge: true),
              ),
            ),
          ),
          Positioned(
            top: mq.padding.top,
            bottom: mini > 0 ? mini : mq.padding.bottom,
            left: isLeft ? LekisSpacing.md + mq.padding.left : null,
            right: isLeft ? null : LekisSpacing.md + mq.padding.right,
            child: Center(
              child: LekisTabBar(
                key: ValueKey('side-tab-bar.${position.storageValue}'),
                selected: current,
                onSelected: onSelected,
                axis: Axis.vertical,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailLayout extends StatelessWidget {
  const _RailLayout({
    required this.current,
    required this.onSelected,
    required this.content,
  });

  final LekisDestination current;
  final ValueChanged<LekisDestination> onSelected;
  final Widget content;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The content below gets a MediaQuery read from *outside* this
      // Scaffold, i.e. still carrying the keyboard inset. If this Scaffold
      // also shrank for the keyboard, the page's own Scaffold would subtract
      // it a second time and a form with the keyboard up (Sources > Add >
      // host) went blank on the Fold5. Leave the keyboard to the page.
      resizeToAvoidBottomInset: false,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LekisNavRail(selected: current, onSelected: onSelected),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: true,
                    removeBottom: true,
                    child: content,
                  ),
                ),
                // The mini player keeps clear of the gesture area itself
                // (and reserves it when nothing is playing).
                const SafeArea(
                  top: false,
                  left: false,
                  bottom: false,
                  child: MiniPlayer(atBottomEdge: true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Desktop (Spotify / Apple Music): sidebar | content | optional context
/// panel, with the persistent player bar along the whole bottom edge.
class _SidebarLayout extends ConsumerWidget {
  const _SidebarLayout({
    required this.current,
    required this.onSelected,
    required this.content,
  });

  final LekisDestination current;
  final ValueChanged<LekisDestination> onSelected;
  final Widget content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Room for content plus the resizable lyrics / queue panel.
    final sidePanel = context.widthClass >= WindowWidthClass.large;
    final paneLayout = ref.watch(paneLayoutProvider);
    final layoutNotifier = ref.read(paneLayoutProvider.notifier);
    final sidePaneRequested =
        ref.watch(desktopSidePaneProvider) != null &&
        ref.watch(
          playbackProvider.select((s) => s.hasTrack && s.trackId != null),
        );

    return Scaffold(
      // The content below gets a MediaQuery read from *outside* this
      // Scaffold, i.e. still carrying the keyboard inset. If this Scaffold
      // also shrank for the keyboard, the page's own Scaffold would subtract
      // it a second time and a form with the keyboard up (Sources > Add >
      // host) went blank on the Fold5. Leave the keyboard to the page.
      resizeToAvoidBottomInset: false,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final mqPadding = MediaQuery.paddingOf(context);
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final isRtl = Directionality.of(context) == TextDirection.rtl;
          final startInset = isRtl ? mqPadding.right : mqPadding.left;
          final endInset = isRtl ? mqPadding.left : mqPadding.right;
          final usableWidth = (constraints.maxWidth - startInset - endInset)
              .clamp(0.0, constraints.maxWidth)
              .toDouble();
          final dockInline =
              sidePanel &&
              canDockContextPanelInline(
                windowWidth: usableWidth,
                sidebarWidth: paneLayout.sidebarWidth,
                contextPanelWidth: paneLayout.contextPanelWidth,
                textScale: textScale,
              );
          final sidePaneDocked = sidePaneRequested && dockInline;
          // Only show the overlay drawer when PlayerBar has sidePanel enabled
          // (large windows with tight inline width); on 840–1199 dp windows
          // PlayerBar opens modal Queue/Now Playing instead of toggling the
          // side pane, so suppressing the overlay avoids un-toggleable scrims
          // and duplicate queue modals.
          final sidePaneOverlay = sidePanel && sidePaneRequested && !dockInline;

          final initialSidebar = clampSidebarWidth(
            paneLayout.sidebarWidth,
            windowWidth: usableWidth,
            textScale: textScale,
          );
          final contextPanelWidth = sidePaneDocked
              ? clampContextPanelWidth(
                  paneLayout.contextPanelWidth,
                  windowWidth: usableWidth,
                  activeSidebarWidth: initialSidebar,
                  textScale: textScale,
                )
              : 0.0;
          final sidebarWidth = clampSidebarWidth(
            paneLayout.sidebarWidth,
            windowWidth: usableWidth,
            activeRightPanelWidth: contextPanelWidth,
            textScale: textScale,
          );
          final overlayMaxWidth = math.max(
            PaneLayoutBounds.contextPanelMin,
            usableWidth - LekisSpacing.xl,
          );
          final overlayPanelWidth = paneLayout.contextPanelWidth
              .clamp(PaneLayoutBounds.contextPanelMin, overlayMaxWidth)
              .toDouble();
          final colors = context.lekisColors;
          final arb = context.l10n.arb;

          return Stack(
            children: [
              Positioned.fill(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LekisSidebar(
                      selected: current,
                      onSelected: onSelected,
                      width: sidebarWidth,
                    ),
                    Expanded(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeLeft: true,
                        removeBottom: true,
                        child: content,
                      ),
                    ),
                    if (dockInline)
                      NowPlayingContextPanel(
                        panelWidth: sidePaneDocked ? contextPanelWidth : null,
                      ),
                  ],
                ),
              ),
              PositionedDirectional(
                top: 0,
                bottom: 0,
                start:
                    startInset + sidebarWidth - PaneResizeHandle.hitWidth / 2,
                width: PaneResizeHandle.hitWidth,
                child: PaneResizeHandle(
                  key: const ValueKey('sidebar-resize-handle'),
                  currentExtent: sidebarWidth,
                  semanticLabel: arb.paneResizeSidebarHint,
                  onExtentChanged: (next) => layoutNotifier.setSidebarWidth(
                    clampSidebarWidth(
                      next,
                      windowWidth: usableWidth,
                      activeRightPanelWidth: contextPanelWidth,
                      textScale: textScale,
                    ),
                  ),
                  onExtentChangeEnd: () => unawaited(layoutNotifier.persist()),
                  onReset: layoutNotifier.resetSidebarWidth,
                ),
              ),
              if (sidePaneDocked)
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  end:
                      endInset +
                      contextPanelWidth -
                      PaneResizeHandle.hitWidth / 2,
                  width: PaneResizeHandle.hitWidth,
                  child: PaneResizeHandle(
                    key: const ValueKey('context-panel-resize-handle'),
                    currentExtent: contextPanelWidth,
                    invertDelta: true,
                    semanticLabel: arb.paneResizeContextPanelHint,
                    onExtentChanged: (next) =>
                        layoutNotifier.setContextPanelWidth(
                          clampContextPanelWidth(
                            next,
                            windowWidth: usableWidth,
                            activeSidebarWidth: sidebarWidth,
                            textScale: textScale,
                          ),
                        ),
                    onExtentChangeEnd: () =>
                        unawaited(layoutNotifier.persist()),
                    onReset: layoutNotifier.resetContextPanelWidth,
                  ),
                ),
              if (sidePaneOverlay) ...[
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('context-panel-overlay-scrim'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        ref.read(desktopSidePaneProvider.notifier).set(null),
                    child: ColoredBox(
                      color: colors.scrim.withValues(alpha: 0.36),
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  end: endInset,
                  width: overlayPanelWidth,
                  child: Material(
                    key: const ValueKey('context-panel-overlay-drawer'),
                    elevation: 12,
                    color: Colors.transparent,
                    child: NowPlayingContextPanel(
                      panelWidth: overlayPanelWidth,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
      // As the bottom bar, snack bars float above the player instead of
      // covering it. The bar opens Now Playing from its artwork / title only;
      // its lyrics / queue buttons toggle the context panel when there is
      // room for it.
      bottomNavigationBar: RepaintBoundary(
        child: SafeArea(
          top: false,
          child: PlayerBar(sidePanel: sidePanel),
        ),
      ),
    );
  }
}
