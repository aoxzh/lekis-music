// Headless CI smoke test exercising real app themes (light / dark / OLED),
// all 4 ARB locales (zh / en / zh_TW / ja), and real desktop + phone AppShell
// navigation without requiring native FFI libraries.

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
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/app_shell.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/sidebar.dart';
import 'package:lekis/src/shell/tab_bar.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/theme/theme_settings.dart';
import 'package:material_ui/material_ui.dart';

class _EmptySources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => [];
}

class _DisabledSync extends SyncController {
  @override
  Future<SyncUiState> build() async => const SyncUiState();
}

class _IdlePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState();
}

class _FixedNavPos extends NavBarPositionNotifier {
  @override
  NavBarPosition build() => NavBarPosition.bottom;

  @override
  Future<void> set(NavBarPosition value) async => state = value;
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required UiProfile profile,
  required Size size,
  required ThemeData theme,
  Locale locale = const Locale('en'),
}) async {
  UiProfile.debugOverride = profile;
  addTearDown(() => UiProfile.debugOverride = null);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        coreEventSourceProvider.overrideWithValue(const Stream.empty()),
        playbackProvider.overrideWith(_IdlePlayback.new),
        libraryIsEmptyProvider.overrideWith((_) async => true),
        sourcesProvider.overrideWith(_EmptySources.new),
        syncControllerProvider.overrideWith(_DisabledSync.new),
        lanScannerProvider.overrideWithValue(() async => []),
        navBarPositionProvider.overrideWith(_FixedNavPos.new),
      ],
      child: LekisLocale(
        locale: locale,
        child: MaterialApp(
          locale: locale,
          theme: theme,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AppShell(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('resolves ARB localizations and L10n fallback across 4 locales', (
    tester,
  ) async {
    Future<void> pumpLocale(Locale locale) async {
      await tester.pumpWidget(
        ProviderScope(
          child: LekisLocale(
            locale: locale,
            child: MaterialApp(
              locale: locale,
              theme: lekisLightTheme(),
              darkTheme: lekisDarkTheme(),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) {
                  final l10n = AppLocalizations.of(context);
                  return Scaffold(
                    body: Column(
                      children: [
                        Text(l10n.appTitle),
                        Text(l10n.navLibrary),
                        Text(l10n.navSettings),
                        Text(l10n.settingsWriteSharedIndex),
                        Text(L10n.tr('中文回退', 'English fallback')),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpLocale(const Locale('zh'));
    expect(find.text('Lekis Music'), findsOneWidget);
    expect(find.text('资料库'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('写入共享扫描索引'), findsOneWidget);
    expect(find.text('中文回退'), findsOneWidget);

    await pumpLocale(const Locale('en'));
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Write Shared Scan Index'), findsOneWidget);
    expect(find.text('English fallback'), findsOneWidget);

    await pumpLocale(const Locale('zh', 'TW'));
    expect(find.text('Lekis Music'), findsOneWidget);
    expect(find.text('設定'), findsOneWidget);

    await pumpLocale(const Locale('ja'));
    expect(find.text('Lekis Music'), findsOneWidget);
    expect(find.text('ライブラリ'), findsOneWidget);
    expect(find.text('設定'), findsOneWidget);
  });

  test('builds light, dark, OLED, and accent themes with Lekis extensions', () {
    final light = lekisLightTheme();
    final dark = lekisDarkTheme();
    final oled = lekisDarkTheme(oled: true);
    final customAccent = lekisDarkTheme(accent: LekisAccent.ocean);

    expect(light.brightness, Brightness.light);
    expect(light.scaffoldBackgroundColor, LekisPalette.lightBackground);
    expect(light.extension<LekisColors>()?.accent, LekisPalette.lightAccent);
    expect(light.extension<LekisSurfaceStyle>()?.onMedia, isFalse);

    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, LekisPalette.darkBackground);
    expect(dark.extension<LekisColors>()?.accent, LekisPalette.darkAccent);

    expect(oled.scaffoldBackgroundColor, LekisPalette.oledBackground);
    expect(
      oled.extension<LekisColors>()?.surfaceElevated,
      LekisPalette.oledSurfaceElevated,
    );
    expect(
      customAccent.extension<LekisColors>()?.accent,
      LekisAccent.ocean.dark,
    );
  });

  testWidgets('boots real desktop AppShell with sidebar and player bar', (
    tester,
  ) async {
    await _pumpShell(
      tester,
      profile: UiProfile.desktop,
      size: const Size(1280, 800),
      theme: lekisDarkTheme(),
      locale: const Locale('en'),
    );

    expect(find.byType(LekisSidebar), findsOneWidget);
    expect(find.byType(PlayerBar), findsOneWidget);
    expect(find.byType(LekisTabBar), findsNothing);
    expect(find.byType(MiniPlayer), findsNothing);
  });

  testWidgets('boots real phone AppShell with tab bar and mini player', (
    tester,
  ) async {
    await _pumpShell(
      tester,
      profile: UiProfile.mobile,
      size: const Size(412, 915),
      theme: lekisLightTheme(),
      locale: const Locale('zh'),
    );

    expect(find.byType(LekisTabBar), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.byType(LekisSidebar), findsNothing);
    expect(find.byType(PlayerBar), findsNothing);
  });
}
