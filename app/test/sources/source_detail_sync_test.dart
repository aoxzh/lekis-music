import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/widgets/source_detail.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSourcesApi implements RustLibApi {
  bool nextCancelResult = false;
  final cancelCalls = <int>[];

  @override
  void crateApiCoreSourcesReportSourceReachability({
    required int sourceId,
    required bool reachable,
  }) {}

  @override
  bool crateApiCoreSourcesCancelScan({required int sourceId}) {
    cancelCalls.add(sourceId);
    return nextCancelResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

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

  testWidgets(
    'SourceRuntime clears scanning after Artwork phase finishes and via cancelScan failsafe (#28)',
    (tester) async {
      final api = _FakeSourcesApi();
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      final events = StreamController<CoreEventDto>.broadcast();
      addTearDown(events.close);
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
          coreEventSourceProvider.overrideWithValue(events.stream),
          sourcesProvider.overrideWith(() => _FakeSources(const [source])),
          sourceScanHistoryProvider.overrideWith((_) async => const {}),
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

      // Simulate Artwork progress reaching 1234/1234 followed by ScanFinished.
      events.add(
        CoreEventDto.scanProgress(
          sourceId: 12,
          phase: ScanPhaseDto.artwork,
          done: BigInt.from(1234),
          total: BigInt.from(1234),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(container.read(sourceRuntimeProvider)[12]?.scanning, isTrue);
      expect(find.byKey(const ValueKey('source-cancel-scan')), findsOneWidget);

      events.add(
        CoreEventDto.scanFinished(
          sourceId: 12,
          added: BigInt.from(1234),
          updated: BigInt.zero,
          removed: BigInt.zero,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(container.read(sourceRuntimeProvider)[12]?.scanning, isFalse);
      expect(find.byKey(const ValueKey('source-cancel-scan')), findsNothing);

      // Failsafe: if UI is ever stuck scanning without an active backend task,
      // tapping Stop (cancelScan returning false) clears stale scanning state.
      container.read(sourceRuntimeProvider.notifier).markScanStarting(12);
      await tester.pump();
      expect(container.read(sourceRuntimeProvider)[12]?.scanning, isTrue);

      api.nextCancelResult = false;
      await tester.tap(find.byKey(const ValueKey('source-cancel-scan')));
      await tester.pump();
      expect(api.cancelCalls, [12]);
      expect(container.read(sourceRuntimeProvider)[12]?.scanning, isFalse);
      expect(find.byKey(const ValueKey('source-cancel-scan')), findsNothing);
    },
  );
}
