import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/source_gateway.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/strings.dart';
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

class _DynamicSources extends SourcesNotifier {
  _DynamicSources(this.loader);
  final Future<List<SourceConfigDto>> Function() loader;

  @override
  Future<List<SourceConfigDto>> build() => loader();
}

class _SpyCredentialGateway implements SourceGateway {
  _SpyCredentialGateway({Set<String>? saved})
    : savedRefs = Set.of(saved ?? const {});

  final Set<String> savedRefs;
  int hasCredentialCalls = 0;

  @override
  Future<int> addSource(SourceConfigDto source) async => 1;

  @override
  Future<void> updateSource(SourceConfigDto source) async {}

  @override
  Future<void> removeSource(int sourceId) async {}

  @override
  Future<void> testSource(SourceConfigDto source) async {}

  @override
  Future<List<ShareDto>> listShares(SourceConfigDto source) async => const [];

  @override
  Future<SourceListingDto> browseSource(
    SourceConfigDto source,
    String path,
  ) async => const SourceListingDto(
    folders: [],
    audioFiles: 0,
    files: [],
    importedFolders: [],
  );

  @override
  Future<void> setCredential(String credentialRef, String secret) async {
    savedRefs.add(credentialRef);
  }

  @override
  Future<void> deleteCredential(String credentialRef) async {
    savedRefs.remove(credentialRef);
  }

  @override
  bool hasCredential(String credentialRef) {
    hasCredentialCalls++;
    return savedRefs.contains(credentialRef);
  }

  @override
  Future<MediaServerLoginDto> loginMediaServer({
    required SourceKindDto kind,
    required String baseUrl,
    required String username,
    required String password,
    required String credentialRef,
  }) async {
    savedRefs.add(credentialRef);
    return MediaServerLoginDto(
      userId: 'user-1',
      serverName: 'Test Server',
      resolvedBaseUrl: baseUrl,
    );
  }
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

  testWidgets(
    'SourceDetail shows loading spinner instead of sourcesNotFound while sourcesProvider reloads',
    (tester) async {
      const existing = SourceConfigDto(
        id: 1,
        kind: SourceKindDto.emby,
        name: 'Existing Emby',
        addresses: ['http://192.168.1.10:8096/emby'],
        rootPath: '',
        options: {},
        enabled: true,
      );
      const newlyAdded = SourceConfigDto(
        id: 2,
        kind: SourceKindDto.emby,
        name: 'New Emby',
        addresses: ['http://192.168.1.20:8096/emby'],
        rootPath: '',
        options: {},
        enabled: true,
      );

      var attempt = 0;
      final reloadCompleter = Completer<List<SourceConfigDto>>();
      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          sourceScanHistoryProvider.overrideWith((_) async => const {}),
          sourcesProvider.overrideWith(
            () => _DynamicSources(() {
              attempt++;
              if (attempt == 1) return Future.value(const [existing]);
              return reloadCompleter.future;
            }),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Prime sourcesProvider with the old list so hasValue == true.
      await container.read(sourcesProvider.future);
      // Trigger a reload (simulating SourceActions.add invalidating sourcesProvider).
      container.invalidate(sourcesProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: SourceDetail(sourceId: 2)),
            ),
          ),
        ),
      );
      await tester.pump();

      // While reloading, sourcesAsync.isLoading && sourcesAsync.hasValue is true:
      // must render CircularProgressIndicator, NEVER sourcesNotFound.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.byKey(const ValueKey('source-detail.not-found')),
        findsNothing,
      );

      // Complete reload with the new source -> renders details cleanly.
      reloadCompleter.complete(const [existing, newlyAdded]);
      await tester.pumpAndSettle();

      expect(find.text('New Emby'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('source-detail.not-found')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'SourceDetail caches hasCredential across ScanProgress ticks and refreshes on sourcesProvider reload',
    (tester) async {
      final api = _FakeSourcesApi();
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      final events = StreamController<CoreEventDto>.broadcast();
      addTearDown(events.close);
      final credGateway = _SpyCredentialGateway(saved: {'ref-emby-9'});

      const source = SourceConfigDto(
        id: 9,
        kind: SourceKindDto.emby,
        name: 'Media Emby',
        addresses: ['http://192.168.1.9:8096/emby'],
        rootPath: '',
        credentialRef: 'ref-emby-9',
        options: {},
        enabled: true,
      );

      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(events.stream),
          sourcesProvider.overrideWith(() => _FakeSources(const [source])),
          sourceScanHistoryProvider.overrideWith((_) async => const {}),
          sourceActionsProvider.overrideWith(
            (ref) => SourceActions(ref, gateway: credGateway),
          ),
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
              home: const Scaffold(body: SourceDetail(sourceId: 9)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(credGateway.hasCredentialCalls, 1);
      expect(find.text(SourcesStrings.credentialSaved), findsOneWidget);

      // Emit multiple ScanProgress ticks -> triggers repeated rebuilds,
      // but must NEVER re-invoke synchronous FFI hasCredential inside build().
      for (var i = 1; i <= 10; i++) {
        events.add(
          CoreEventDto.scanProgress(
            sourceId: 9,
            phase: ScanPhaseDto.readingTags,
            done: BigInt.from(i * 10),
            total: BigInt.from(500),
          ),
        );
        await tester.pump();
      }
      expect(credGateway.hasCredentialCalls, 1);

      // Removing the credential and reloading sourcesProvider refreshes the cache once.
      credGateway.savedRefs.remove('ref-emby-9');
      container.invalidate(sourcesProvider);
      await tester.pumpAndSettle();

      expect(credGateway.hasCredentialCalls, 2);
      expect(find.text(SourcesStrings.credentialNotSet), findsOneWidget);
    },
  );
}
