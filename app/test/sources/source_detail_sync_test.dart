import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/strings.dart';
import 'package:lekis/src/features/sources/widgets/source_detail.dart';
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
