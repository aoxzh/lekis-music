// Adaptive shell chrome across phones, foldables, Android tablets, and desktop
// windows:
// - Narrow mobile / desktop windows (< 840 dp) keep the floating tab bar (or
//   side tabs) + mini player.
// - Compact-height landscape phones / split-screen (< 480 dp tall) use the rail.
// - Wide desktop windows AND wide Android tablets / landscape foldables
//   (>= 840 dp wide, >= 480 dp tall) unlock the 3-pane adaptive shell
//   (`LekisSidebar` + `PlayerBar` + optional `NowPlayingContextPanel` at >= 1200 dp).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/mini_player.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/app_shell.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/now_playing_context.dart';
import 'package:lekis/src/shell/shell_chrome.dart';
import 'package:lekis/src/shell/sidebar.dart';
import 'package:lekis/src/shell/tab_bar.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _EmptySources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => [];
}

class _DisabledSync extends SyncController {
  @override
  Future<SyncUiState> build() async => const SyncUiState();
}

class _ActivePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 1,
    queueLength: 1,
    queueIndex: 0,
  );
}

class _FixedNavPos extends NavBarPositionNotifier {
  _FixedNavPos(this._initial);
  final NavBarPosition _initial;

  @override
  NavBarPosition build() => _initial;

  @override
  Future<void> set(NavBarPosition value) async => state = value;
}

void _profile(UiProfile profile) {
  UiProfile.debugOverride = profile;
  addTearDown(() => UiProfile.debugOverride = null);
}

Future<void> _pumpShell(
  WidgetTester tester,
  Size size, {
  NavBarPosition navPosition = NavBarPosition.bottom,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        coreEventSourceProvider.overrideWithValue(const Stream.empty()),
        libraryIsEmptyProvider.overrideWith((_) async => true),
        sourcesProvider.overrideWith(_EmptySources.new),
        syncControllerProvider.overrideWith(_DisabledSync.new),
        lanScannerProvider.overrideWithValue(() async => []),
        navBarPositionProvider.overrideWith(() => _FixedNavPos(navPosition)),
      ],
      child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectMobileChrome({Axis axis = Axis.horizontal}) {
  final bar = find.byType(LekisTabBar);
  expect(bar, findsOneWidget);
  expect((bar.evaluate().single.widget as LekisTabBar).axis, axis);
  expect(find.byType(MiniPlayer), findsOneWidget);
  expect(find.byType(LekisSidebar), findsNothing);
  expect(find.byType(PlayerBar), findsNothing);
  expect(find.byType(NowPlayingContextPanel), findsNothing);
  expect(find.byType(LekisNavRail), findsNothing);
}

void main() {
  group('shellChromeModeFor', () {
    ShellChromeMode mode(
      UiProfile profile,
      Size size, [
      NavBarPosition pos = NavBarPosition.bottom,
    ]) => shellChromeModeFor(size: size, navPosition: pos, profile: profile);

    test('phones and portrait tablets keep floating mobile chrome', () {
      for (final size in const [
        Size(412, 915), // phone portrait
        Size(690, 829), // Fold5 unfolded, portrait
        Size(800, 1280), // Lenovo TB710FU portrait
      ]) {
        expect(
          mode(UiProfile.mobile, size),
          ShellChromeMode.bottomBar,
          reason: '$size',
        );
        expect(
          mode(UiProfile.mobile, size, NavBarPosition.left),
          ShellChromeMode.sideTabs,
          reason: '$size',
        );
      }
    });

    test(
      'wide Android tablets and landscape foldables unlock sidebar from 840 dp',
      () {
        for (final size in const [
          Size(840, 800), // expanded breakpoint
          Size(904, 820), // Fold5 unfolded, landscape-ish
          Size(1280, 800), // Lenovo TB710FU landscape
          Size(1600, 1000), // big tablet
        ]) {
          expect(
            mode(UiProfile.mobile, size),
            ShellChromeMode.sidebar,
            reason: '$size',
          );
        }
      },
    );

    test('desktop switches to the sidebar from 840 dp', () {
      expect(
        mode(UiProfile.desktop, const Size(800, 800)),
        isNot(ShellChromeMode.sidebar),
      );
      expect(
        mode(UiProfile.desktop, const Size(840, 800)),
        ShellChromeMode.sidebar,
      );
      expect(
        mode(UiProfile.desktop, const Size(1280, 800)),
        ShellChromeMode.sidebar,
      );
    });

    test('short windows use the rail on every profile', () {
      expect(
        mode(UiProfile.mobile, const Size(915, 412)),
        ShellChromeMode.rail,
      );
      expect(
        mode(UiProfile.desktop, const Size(1280, 400)),
        ShellChromeMode.rail,
      );
    });
  });

  testWidgets(
    'Android tablet in landscape (1280x800) uses 3-pane adaptive shell',
    (tester) async {
      _profile(UiProfile.mobile);
      await _pumpShell(tester, const Size(1280, 800));
      expect(find.byType(LekisSidebar), findsOneWidget);
      expect(find.byType(PlayerBar), findsOneWidget);
      expect(find.byType(NowPlayingContextPanel), findsOneWidget);
      expect(find.byType(LekisTabBar), findsNothing);
      expect(find.byType(MiniPlayer), findsNothing);
    },
  );

  testWidgets('Android phone and portrait tablet keep mobile chrome', (
    tester,
  ) async {
    _profile(UiProfile.mobile);
    for (final size in const [Size(412, 915), Size(800, 1280)]) {
      await _pumpShell(tester, size);
      _expectMobileChrome();
    }
  });

  testWidgets('portrait tablet honours the side nav position setting', (
    tester,
  ) async {
    _profile(UiProfile.mobile);
    await _pumpShell(
      tester,
      const Size(800, 1280),
      navPosition: NavBarPosition.right,
    );
    _expectMobileChrome(axis: Axis.vertical);
  });

  testWidgets('desktop window at 1280x800 keeps the sidebar and player bar', (
    tester,
  ) async {
    _profile(UiProfile.desktop);
    await _pumpShell(tester, const Size(1280, 800));
    expect(find.byType(LekisSidebar), findsOneWidget);
    expect(find.byType(PlayerBar), findsOneWidget);
    expect(find.byType(LekisTabBar), findsNothing);
    expect(find.byType(MiniPlayer), findsNothing);
  });

  testWidgets(
    'desktop 840-1199 dp window suppresses un-toggleable overlay drawer',
    (tester) async {
      _profile(UiProfile.desktop);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 800);
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          libraryIsEmptyProvider.overrideWith((_) async => true),
          sourcesProvider.overrideWith(_EmptySources.new),
          syncControllerProvider.overrideWith(_DisabledSync.new),
          lanScannerProvider.overrideWithValue(() async => []),
          navBarPositionProvider.overrideWith(
            () => _FixedNavPos(NavBarPosition.bottom),
          ),
          playbackProvider.overrideWith(_ActivePlayback.new),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(desktopSidePaneProvider.notifier)
          .set(DesktopSidePane.queue);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('context-panel-overlay-drawer')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('context-panel-overlay-scrim')),
        findsNothing,
      );
      expect(find.byType(PlayerBar), findsOneWidget);
    },
  );
}
