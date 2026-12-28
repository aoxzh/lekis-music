import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/strings.dart';
import 'package:lekis/src/features/sources/widgets/source_detail.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSources extends SourcesNotifier {
  _FakeSources(this.items);
  final List<SourceConfigDto> items;

  @override
  Future<List<SourceConfigDto>> build() async => items;
}

class _SpySourceActions extends SourceActions {
  _SpySourceActions(super.ref, this.syncCompleter);

  final Completer<SyncReportDto> syncCompleter;
  int syncCalls = 0;

  @override
  Future<SyncReportDto> syncNow(int id) {
    syncCalls++;
    return syncCompleter.future;
  }
}

void main() {
  testWidgets(
    'SourceDetail Sync Now disables button, shows progress, and prevents duplicate calls',
    (tester) async {
      final completer = Completer<SyncReportDto>();
      late _SpySourceActions spy;
      const source = SourceConfigDto(
        id: 12,
        kind: SourceKindDto.webDav,
        name: 'Read-Only WebDAV',
        addresses: ['https://dav.example.com/music'],
        rootPath: '',
        options: {},
        enabled: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            sourcesProvider.overrideWith(() => _FakeSources(const [source])),
            sourceScanHistoryProvider.overrideWith((_) async => const {}),
            sourceActionsProvider.overrideWith(
              (ref) => spy = _SpySourceActions(ref, completer),
            ),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: SourceDetail(sourceId: 12)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final buttonFinder = find.byKey(const ValueKey('source-sync-now'));
      expect(buttonFinder, findsOneWidget);
      expect(
        tester.widget<ButtonStyleButton>(buttonFinder).onPressed,
        isNotNull,
      );

      // Tap once -> enters syncing busy state and disables the button.
      await tester.tap(buttonFinder);
      await tester.pump();

      expect(spy.syncCalls, 1);
      expect(tester.widget<ButtonStyleButton>(buttonFinder).onPressed, isNull);
      expect(
        find.descendant(
          of: buttonFinder,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      // Attempting a second tap while syncing does not trigger another syncNow.
      await tester.tap(buttonFinder, warnIfMissed: false);
      await tester.pump();
      expect(spy.syncCalls, 1);

      // Finish sync -> shows completion snackbar and re-enables the button.
      completer.complete(
        SyncReportDto(
          pushed: BigInt.zero,
          pulled: BigInt.from(4),
          applied: BigInt.from(2),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<ButtonStyleButton>(buttonFinder).onPressed,
        isNotNull,
      );
      expect(find.text(SourcesStrings.syncDone(0, 4, 2)), findsOneWidget);
    },
  );
}
