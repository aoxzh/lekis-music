import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/widgets/source_detail.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSources extends SourcesNotifier {
  _FakeSources(this.items);
  final List<SourceConfigDto> items;

  @override
  Future<List<SourceConfigDto>> build() async => items;
}

class _SpySyncGateway implements SyncGateway {
  _SpySyncGateway(this.syncCompleter);

  final Completer<SyncReportDto> syncCompleter;
  final Map<String, String> settings = {};
  int syncCalls = 0;
  int? lastSourceId;

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async =>
      settings[key] = value;

  @override
  Future<SyncReportDto> syncNow(int sourceId) {
    syncCalls++;
    lastSourceId = sourceId;
    return syncCompleter.future;
  }

  @override
  Future<SyncReportDto> syncHttp(String baseUrl, String? token) =>
      syncCompleter.future;
}

void main() {
  testWidgets(
    'SourceDetail Sync State disables button, shows progress, syncs via syncControllerProvider, and prevents duplicate calls',
    (tester) async {
      final completer = Completer<SyncReportDto>();
      final spy = _SpySyncGateway(completer);
      const source = SourceConfigDto(
        id: 12,
        kind: SourceKindDto.webDav,
        name: 'Read-Only WebDAV',
        addresses: ['https://dav.example.com/music'],
        rootPath: '',
        options: {},
        enabled: true,
      );

      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          sourcesProvider.overrideWith(() => _FakeSources(const [source])),
          sourceScanHistoryProvider.overrideWith((_) async => const {}),
          syncGatewayProvider.overrideWithValue(spy),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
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
      expect(spy.lastSourceId, 12);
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

      // Finish sync -> updates syncControllerProvider state, shows snackbar, re-enables button.
      final report = SyncReportDto(
        pushed: BigInt.zero,
        pulled: BigInt.from(4),
        applied: BigInt.from(2),
        pushSkippedReadOnly: false,
        pendingOutbox: BigInt.zero,
        remoteDevices: 1,
      );
      completer.complete(report);
      await tester.pumpAndSettle();

      expect(
        tester.widget<ButtonStyleButton>(buttonFinder).onPressed,
        isNotNull,
      );
      expect(find.text(formatSyncReport(report)), findsOneWidget);
      expect(container.read(syncControllerProvider).value?.lastReport, report);
      expect(
        container.read(syncControllerProvider).value?.lastSummary,
        isNotNull,
      );
    },
  );
}
