// End-to-end smoke test for core app theme, locale switching, and ARB wiring.
//
// Run under `flutter test integration_test/app_smoke_test.dart` (headless CI)
// or `flutter test -d <device> integration_test/app_smoke_test.dart` on a device.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('smoke: boots themed shell and resolves en/zh ARB localizations', (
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

    await pumpLocale(const Locale('en'));
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Write Shared Scan Index'), findsOneWidget);
  });
}
