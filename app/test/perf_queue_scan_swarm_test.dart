// Regression & performance tests for:
// - Issue #30: Mobile QueueList full virtualization & smooth upward scrolling
// - Issue #28: Scan lifecycle (Artwork phase, late events, cancelScan reconciliation)
// - Flutter perf: PositionTick isolation, catalog burst throttling, download
//   5 Hz progress fan-out isolation, Artwork N+1 / path FFI caching, and
//   PlaybackSession Open-With autosave retention.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/autoplay_provider.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/strings.dart';
import 'package:lekis/src/features/sources/widgets/source_detail.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

TrackRowDto _queueTrack(int index, {int? artworkId}) => TrackRowDto(
  id: index + 1,
  title: 'Queue Track $index',
  artistLine: 'Artist $index',
  albumTitle: 'Album',
  durationMs: BigInt.from(180000),
  artworkId: artworkId,
  isLocal: true,
  loved: false,
);

class _StaticPlayback extends PlaybackController {
  _StaticPlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;
}

class _StaticAutoplay extends AutoplayEnabledNotifier {
  @override
  bool build() => false;
}

class _SpyPlayerActions extends PlayerActions {
  _SpyPlayerActions(super.ref);
  final moved = <(int, int)>[];
  final played = <int>[];

  @override
  void moveQueueItem(int from, int to) => moved.add((from, to));

  @override
  Future<void> playQueueAt(
    int index, {
    Iterable<int> loadedIds = const [],
  }) async => played.add(index);
}

class _StaticSources extends SourcesNotifier {
  _StaticSources(this._items);
  final List<SourceConfigDto> _items;

  @override
  Future<List<SourceConfigDto>> build() async => _items;
}

class _SwarmMockCoreApi implements RustLibApi {
  _SwarmMockCoreApi({
    this.queueTotal = 500,
    this.cancelScanReturn = true,
    this.pageGateOffset,
    this.pageGate,
  });

  final int queueTotal;
  bool cancelScanReturn;
  final int? pageGateOffset;
  final Completer<void>? pageGate;

  final List<(int offset, int limit)> queueItemRequests = [];
  final List<int> cancelScanCalls = [];
  final List<int> getArtworkByIdCalls = [];
  final List<int> trackArtworkCalls = [];
  final List<(String hash, int width)> artworkPathCalls = [];
  int savePlaybackStateCalls = 0;
  int restorePlaybackStateCalls = 0;
  List<OfflineDownloadDto> offlineList = const [];

  @override
  Future<List<TrackRowDto>> crateApiCorePlaybackQueueItems({
    required int offset,
    required int limit,
  }) async {
    queueItemRequests.add((offset, limit));
    if (pageGateOffset != null && offset == pageGateOffset && pageGate != null) {
      await pageGate!.future;
    }
    return [
      for (var i = offset; i < (offset + limit).clamp(0, queueTotal); i++)
        _queueTrack(i),
    ];
  }

  @override
  bool crateApiCoreSourcesCancelScan({required int sourceId}) {
    cancelScanCalls.add(sourceId);
    return cancelScanReturn;
  }

  @override
  void crateApiCoreSourcesReportSourceReachability({
    required int sourceId,
    required bool reachable,
  }) {}

  @override
  Future<List<SourceInfoDto>> crateApiCoreSourcesListSourceInfos() async =>
      const [];

  @override
  bool crateApiCoreSourcesHasCredential({required String credentialRef}) =>
      false;

  @override
  Future<ArtworkDto> crateApiCoreLibraryGetArtwork({
    required int artworkId,
  }) async {
    getArtworkByIdCalls.add(artworkId);
    return ArtworkDto(
      id: artworkId,
      hash: 'art-hash-$artworkId',
      source: 'embedded',
      width: 512,
      height: 512,
    );
  }

  @override
  Future<ArtworkDto?> crateApiCoreEnrichArtwork({required int trackId}) async {
    trackArtworkCalls.add(trackId);
    return null;
  }

  @override
  String crateApiCoreEnrichArtworkPath({
    required String hash,
    required int width,
  }) {
    artworkPathCalls.add((hash, width));
    return '/cache/artwork/${hash}_$width.webp';
  }

  @override
  Future<void> crateApiCorePlaybackSavePlaybackState() async {
    savePlaybackStateCalls++;
  }

  @override
  Future<bool> crateApiCorePlaybackRestorePlaybackState() async {
    restorePlaybackStateCalls++;
    return true;
  }

  @override
  PlaybackSnapshotDto crateApiCorePlaybackPlaybackSnapshot() =>
      PlaybackSnapshotDto(
        state: PlaybackStateDto.idle,
        positionMs: BigInt.zero,
        durationMs: BigInt.zero,
        queueLen: 0,
        volume: 1.0,
        outputMode: OutputModeDto.shared,
        repeat: RepeatModeDto.off,
        shuffle: ShuffleModeDto.off,
        gapless: true,
        queueVersion: BigInt.zero,
        playbackSpeed: 1.0,
        skipSilence: false,
      );

  @override
  Future<List<PlaylistDto>> crateApiCorePlaylistsListPlaylists() async =>
      const [];

  @override
  Future<List<OfflineDownloadDto>>
  crateApiCoreLibraryOfflineDownloads() async => offlineList;

  @override
  Future<OfflineStatsDto> crateApiCoreLibraryOfflineStats() async =>
      OfflineStatsDto(count: BigInt.zero, bytes: BigInt.zero);

  @override
  Future<TrackDto> crateApiCoreLibraryGetTrack({required int trackId}) async =>
      TrackDto(
        id: trackId,
        uid: 'track-$trackId',
        title: 'Download Track $trackId',
        artists: const ['Artist'],
        albumTitle: 'Album',
        durationMs: BigInt.from(180000),
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Issue #30: Full-queue virtualized scrolling in mobile QueueList', () {
    setUp(() {
      UiProfile.debugOverride = UiProfile.mobile;
    });

    tearDown(() {
      UiProfile.debugOverride = null;
    });

    testWidgets(
      'swiping down from mid-queue scrolls smoothly UP toward index 0 without jumping downward',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        const queueLength = 500;
        const currentIndex = 25;
        final api = _SwarmMockCoreApi(queueTotal: queueLength);
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final start = queuePreviewStart(queueLength, currentIndex);
        final seedRows = [
          for (var i = 0; i < queuePreviewPageSize; i++) _queueTrack(start + i),
        ];

        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(
              () => _StaticPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: currentIndex + 1,
                  queueLength: queueLength,
                  queueIndex: currentIndex,
                ),
              ),
            ),
            queuePreviewProvider.overrideWith((ref) async => seedRows),
            queueHistoryProvider.overrideWith((ref) async => const []),
            autoplayEnabledProvider.overrideWith(_StaticAutoplay.new),
            playerActionsProvider.overrideWith(_SpyPlayerActions.new),
            trackArtworkProvider.overrideWith((ref, id) async => null),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: Center(
                    child: Builder(
                      builder: (context) => ElevatedButton(
                        onPressed: () => showQueueSheet(context),
                        child: const Text('Open Queue'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Queue'));
        await tester.pumpAndSettle();

        // Full virtualized queue count from frame 0; no Earlier/More buttons.
        final listView = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        expect(listView.itemCount, queueLength);
        expect(find.text('Queue Track $currentIndex'), findsOneWidget);
        expect(find.textContaining('Earlier'), findsNothing);
        expect(find.textContaining('More'), findsNothing);

        final scrollableFinder = find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
              matching: find.byType(Scrollable),
            )
            .first;
        final initialPixels = tester
            .state<ScrollableState>(scrollableFinder)
            .position
            .pixels;
        expect(initialPixels, greaterThan(1000));

        // Swipe DOWN (positive dy) to reveal earlier tracks toward index 0.
        await tester.drag(scrollableFinder, const Offset(0, 350));
        await tester.pumpAndSettle();

        final afterDragPixels = tester
            .state<ScrollableState>(scrollableFinder)
            .position
            .pixels;
        expect(
          afterDragPixels,
          lessThan(initialPixels - 200),
          reason:
              'Swiping down must decrease scroll offset toward queue start, never jump downward',
        );

        // Continue swiping up to the very beginning of the queue.
        for (var i = 0; i < 4; i++) {
          await tester.fling(scrollableFinder, const Offset(0, 2000), 2500);
          await tester.pumpAndSettle();
        }
        expect(
          tester.state<ScrollableState>(scrollableFinder).position.pixels,
          closeTo(0.0, 1.0),
        );
        expect(find.text('Queue Track 0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'resolving an earlier page asynchronously never shifts scroll position',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        const queueLength = 500;
        const currentIndex = 150;
        final gate = Completer<void>();
        final api = _SwarmMockCoreApi(
          queueTotal: queueLength,
          pageGateOffset: 0,
          pageGate: gate,
        );
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final start = queuePreviewStart(queueLength, currentIndex);
        final seedRows = [
          for (var i = 0; i < queuePreviewPageSize; i++) _queueTrack(start + i),
        ];

        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(
              () => _StaticPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: currentIndex + 1,
                  queueLength: queueLength,
                  queueIndex: currentIndex,
                ),
              ),
            ),
            queuePreviewProvider.overrideWith((ref) async => seedRows),
            queueHistoryProvider.overrideWith((ref) async => const []),
            autoplayEnabledProvider.overrideWith(_StaticAutoplay.new),
            playerActionsProvider.overrideWith(_SpyPlayerActions.new),
            trackArtworkProvider.overrideWith((ref, id) async => null),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: QueueList()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollableFinder = find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
              matching: find.byType(Scrollable),
            )
            .first;
        // Jump into page 0 range while page 0 is still gated on `gate`.
        final position = tester
            .state<ScrollableState>(scrollableFinder)
            .position;
        position.jumpTo(500);
        await tester.pump();

        final pixelsBeforeLoad = position.pixels;
        gate.complete();
        await tester.pumpAndSettle();

        expect(
          position.pixels,
          closeTo(pixelsBeforeLoad, 0.5),
          reason:
              'Completing an earlier page fetch must preserve exact scroll offset',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2000-track queue opens directly at current track without fetching page 0 and supports O(1) optimistic reorder',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        const queueLength = 2000;
        const currentIndex = 1200;
        final api = _SwarmMockCoreApi(queueTotal: queueLength);
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        late _SpyPlayerActions actions;
        final start = queuePreviewStart(queueLength, currentIndex);
        final seedRows = [
          for (var i = 0; i < queuePreviewPageSize; i++) _queueTrack(start + i),
        ];

        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(
              () => _StaticPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: currentIndex + 1,
                  queueLength: queueLength,
                  queueIndex: currentIndex,
                ),
              ),
            ),
            queuePreviewProvider.overrideWith((ref) async => seedRows),
            queueHistoryProvider.overrideWith((ref) async => const []),
            autoplayEnabledProvider.overrideWith(_StaticAutoplay.new),
            playerActionsProvider.overrideWith(
              (ref) => actions = _SpyPlayerActions(ref),
            ),
            trackArtworkProvider.overrideWith((ref, id) async => null),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: QueueList()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Did NOT wastefully fetch page 0 when opening at track 1200.
        expect(api.queueItemRequests.any((r) => r.$1 == 0), isFalse);
        expect(find.text('Queue Track 1200'), findsOneWidget);

        // O(1) optimistic drag-reorder moves 1202 above 1200 without copying 2000 rows.
        final listView = tester.widget<ReorderableListView>(
          find.byType(ReorderableListView),
        );
        listView.onReorderItem!(1202, 1200);
        await tester.pump();

        expect(actions.moved, [(1202, 1200)]);
        expect(
          tester.getTopLeft(find.text('Queue Track 1202')).dy,
          lessThan(tester.getTopLeft(find.text('Queue Track 1200')).dy),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Issue #28: Scan lifecycle, late progress guard & cancelScan', () {
    const source = SourceConfigDto(
      id: 42,
      kind: SourceKindDto.webDav,
      name: 'Read-Only WebDAV',
      addresses: ['https://dav.example.com/music'],
      rootPath: '',
      options: {},
      enabled: true,
    );

    test(
      'phase transition clears stale total and late Artwork progress after ScanFinished cannot resurrect scanning',
      () async {
        final api = _SwarmMockCoreApi();
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final events = StreamController<CoreEventDto>.broadcast();
        addTearDown(events.close);

        final container = ProviderContainer(
          overrides: [coreEventSourceProvider.overrideWithValue(events.stream)],
        );
        addTearDown(container.dispose);

        final sub = container.listen(sourceRuntimeProvider, (_, _) {});
        addTearDown(sub.close);

        // Walking (uncounted) -> ReadingTags (50/100) -> WritingSharedIndex (0/null).
        events.add(
          CoreEventDto.scanProgress(
            sourceId: 42,
            phase: ScanPhaseDto.readingTags,
            done: BigInt.from(50),
            total: BigInt.from(100),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        var rt = container.read(sourceRuntimeProvider)[42]!;
        expect(rt.scanning, isTrue);
        expect(rt.total, 100);

        events.add(
          CoreEventDto.scanProgress(
            sourceId: 42,
            phase: ScanPhaseDto.writingSharedIndex,
            done: BigInt.zero,
            total: null,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        rt = container.read(sourceRuntimeProvider)[42]!;
        expect(rt.phase, ScanPhaseDto.writingSharedIndex);
        expect(
          rt.total,
          isNull,
          reason: 'Uncounted phase must clear previous phase total',
        );

        // Artwork progress reaches N/N -> ScanFinished clears scanning.
        events.add(
          CoreEventDto.scanProgress(
            sourceId: 42,
            phase: ScanPhaseDto.artwork,
            done: BigInt.from(1234),
            total: BigInt.from(1234),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(sourceRuntimeProvider)[42]!.scanning, isTrue);

        events.add(
          CoreEventDto.scanFinished(
            sourceId: 42,
            added: BigInt.from(10),
            updated: BigInt.from(2),
            removed: BigInt.zero,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        rt = container.read(sourceRuntimeProvider)[42]!;
        expect(rt.scanning, isFalse);
        expect(rt.cancelling, isFalse);
        expect(rt.lastScan?.added, 10);

        // Late/out-of-order Artwork progress after ScanFinished must NOT resurrect scanning.
        events.add(
          CoreEventDto.scanProgress(
            sourceId: 42,
            phase: ScanPhaseDto.artwork,
            done: BigInt.from(1234),
            total: BigInt.from(1234),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(sourceRuntimeProvider)[42]!.scanning, isFalse);
      },
    );

    testWidgets(
      'SourceDetail Stop button shows stopping state on active cancel and reconciles immediately when core returns false',
      (tester) async {
        final api = _SwarmMockCoreApi(cancelScanReturn: true);
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final events = StreamController<CoreEventDto>.broadcast();
        addTearDown(events.close);

        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(events.stream),
            sourcesProvider.overrideWith(() => _StaticSources(const [source])),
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
                home: const Scaffold(body: SourceDetail(sourceId: 42)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter Artwork scanning at 1234/1234.
        events.add(
          CoreEventDto.scanProgress(
            sourceId: 42,
            phase: ScanPhaseDto.artwork,
            done: BigInt.from(1234),
            total: BigInt.from(1234),
          ),
        );
        await tester.pump();
        await tester.pump();

        final stopButton = find.byKey(const ValueKey('source-cancel-scan'));
        final rescanButton = find.widgetWithText(
          FilledButton,
          SourcesStrings.rescan,
        );
        expect(stopButton, findsOneWidget);
        expect(
          tester.widget<ButtonStyleButton>(rescanButton).onPressed,
          isNull,
        );

        // 1. Tap Stop while core has an active scan -> enters cancelling state.
        await tester.tap(stopButton);
        await tester.pump();
        expect(api.cancelScanCalls, [42]);
        expect(container.read(sourceRuntimeProvider)[42]!.cancelling, isTrue);
        expect(find.text(SourcesStrings.stoppingScan), findsAtLeastNWidgets(1));

        // Late intermediate progress preserves cancelling indicator.
        events.add(
          CoreEventDto.scanProgress(
            sourceId: 42,
            phase: ScanPhaseDto.artwork,
            done: BigInt.from(1234),
            total: BigInt.from(1234),
          ),
        );
        await tester.pump();
        expect(container.read(sourceRuntimeProvider)[42]!.cancelling, isTrue);

        // 2. If core confirms no scan is active (returns false), tapping Stop
        // immediately reconciles stuck state and re-enables Rescan.
        api.cancelScanReturn = false;
        await tester.tap(stopButton);
        await tester.pumpAndSettle();

        expect(container.read(sourceRuntimeProvider)[42]!.scanning, isFalse);
        expect(container.read(sourceRuntimeProvider)[42]!.cancelling, isFalse);
        expect(stopButton, findsNothing);
        expect(
          tester.widget<ButtonStyleButton>(rescanButton).onPressed,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Performance: rebuild isolation, throttling, artwork caching & autosave', () {
    test(
      'high-frequency PositionTick events never wake catalog, scan, playback-control, artwork, or playlist providers',
      () async {
        final api = _SwarmMockCoreApi();
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final events = StreamController<CoreEventDto>.broadcast();
        addTearDown(events.close);

        final container = ProviderContainer(
          overrides: [coreEventSourceProvider.overrideWithValue(events.stream)],
        );
        addTearDown(container.dispose);

        var catalogHits = 0;
        var scanHits = 0;
        var playbackControlHits = 0;
        var runtimeHits = 0;
        var playbackHits = 0;
        var playlistHits = 0;
        var positionHits = 0;

        container.listen<int>(catalogRevisionProvider, (_, _) => catalogHits++);
        container.listen<SequencedCoreEvent>(
          scanCoreEventProvider,
          (_, _) => scanHits++,
        );
        container.listen<SequencedCoreEvent>(
          playbackCoreEventProvider,
          (_, _) => playbackControlHits++,
        );
        container.listen(sourceRuntimeProvider, (_, _) => runtimeHits++);
        container.listen(playbackProvider, (_, _) => playbackHits++);
        container.listen(playlistsProvider, (_, _) => playlistHits++);
        container.listen<int>(positionProvider, (_, _) => positionHits++);
        await container.read(playlistsProvider.future);
        playlistHits = 0;

        for (var i = 1; i <= 50; i++) {
          events.add(
            CoreEventDto.positionTick(
              positionMs: BigInt.from(i * 200),
              bufferedMs: BigInt.from(i * 400),
            ),
          );
        }
        await Future<void>.delayed(Duration.zero);

        expect(positionHits, 50);
        expect(container.read(positionProvider), 10000);
        expect(catalogHits, 0);
        expect(scanHits, 0);
        expect(playbackControlHits, 0);
        expect(runtimeHits, 0);
        expect(playbackHits, 0);
        expect(playlistHits, 0);
      },
    );

    test(
      'debouncedCatalogRevisionProvider fires immediately on leading edge and coalesces rapid bursts',
      () async {
        final events = StreamController<CoreEventDto>.broadcast();
        addTearDown(events.close);

        final container = ProviderContainer(
          overrides: [coreEventSourceProvider.overrideWithValue(events.stream)],
        );
        addTearDown(container.dispose);

        final observed = <int>[];
        container.listen<int>(
          debouncedCatalogRevisionProvider,
          (_, next) => observed.add(next),
        );

        // Emit 20 rapid catalog changes back to back.
        for (var i = 0; i < 20; i++) {
          events.add(
            const CoreEventDto.libraryChanged(scope: LibraryScopeDto.catalog),
          );
        }
        await Future<void>.delayed(Duration.zero);

        // Leading edge fires immediately (1); remaining 19 coalesce inside window.
        expect(observed, [1]);

        await Future<void>.delayed(const Duration(milliseconds: 300));
        // Exactly one trailing edge fires after cooldown.
        expect(observed, [1, 2]);
      },
    );

    test(
      'downloadStateProvider and downloadsSummaryProvider do not rebuild on 5 Hz OfflineProgress byte ticks',
      () async {
        final api = _SwarmMockCoreApi();
        api.offlineList = [
          OfflineDownloadDto(
            trackId: 77,
            sourceId: 1,
            cachePath: '/cache/offline/77.flac',
            state: OfflineStateDto.downloading,
            bytes: BigInt.from(100),
            totalBytes: BigInt.from(1000),
            createdAt: 1,
            updatedAt: 1,
          ),
        ];
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final events = StreamController<CoreEventDto>.broadcast();
        addTearDown(events.close);

        final container = ProviderContainer(
          overrides: [coreEventSourceProvider.overrideWithValue(events.stream)],
        );
        addTearDown(container.dispose);

        await container.read(downloadsProvider.future);

        var stateRebuilds = 0;
        var summaryRebuilds = 0;
        final progressValues = <double?>[];

        container.listen<OfflineStateDto?>(
          downloadStateProvider(77),
          (_, _) => stateRebuilds++,
        );
        container.listen<DownloadsSummary>(
          downloadsSummaryProvider,
          (_, _) => summaryRebuilds++,
        );
        container.listen<double?>(
          downloadProgressProvider(77),
          (_, next) => progressValues.add(next),
        );

        expect(container.read(downloadStateProvider(77)), OfflineStateDto.downloading);

        events.add(
          CoreEventDto.offlineProgress(
            trackId: 77,
            downloaded: BigInt.from(500),
            total: BigInt.from(1000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));

        events.add(
          CoreEventDto.offlineProgress(
            trackId: 77,
            downloaded: BigInt.from(800),
            total: BigInt.from(1000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));

        expect(progressValues, [0.5, 0.8]);
        expect(stateRebuilds, 0);
        expect(summaryRebuilds, 0);
      },
    );

    testWidgets(
      'TrackArtwork deduplicates shared artworkId, AlbumArtwork uses listed artworkHash, and artworkPathResolverProvider caches FFI paths',
      (tester) async {
        final api = _SwarmMockCoreApi();
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        var albumArtworkProviderCalls = 0;
        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _StaticPlayback(const PlaybackUiState()),
            ),
            downloadStateProvider.overrideWith((ref, id) => null),
            albumArtworkProvider.overrideWith((ref, id) async {
              albumArtworkProviderCalls++;
              return null;
            }),
          ],
        );
        addTearDown(container.dispose);

        // 1. 5 TrackTiles sharing artworkId 42 -> only 1 getArtwork(42) call, 0 per-track calls.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: ListView(
                    children: [
                      for (var i = 0; i < 5; i++)
                        TrackTile(
                          track: _queueTrack(i, artworkId: 42),
                          onTap: () {},
                        ),
                      const SizedBox.square(
                        dimension: 120,
                        child: AlbumArtwork(
                          album: AlbumDto(
                            id: 9,
                            title: 'Listed Cover Album',
                            artistLine: 'Artist',
                            trackCount: 10,
                            artworkHash: 'preloaded-hash',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(api.getArtworkByIdCalls, [42]);
        expect(api.trackArtworkCalls, isEmpty);
        expect(albumArtworkProviderCalls, 0);

        // 2. artworkPathResolverProvider caches repeated (hash, width) lookups.
        api.artworkPathCalls.clear();
        final resolve = container.read(artworkPathResolverProvider);
        for (var i = 0; i < 10; i++) {
          expect(resolve('preloaded-hash', 256), '/cache/artwork/preloaded-hash_256.webp');
        }
        expect(api.artworkPathCalls, hasLength(1));
      },
    );

    test(
      'PlaybackSessionController.restore(skipRestore: true) skips loading old session while keeping autosave active',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final api = _SwarmMockCoreApi();
        RustLib.initMock(api: api);
        addTearDown(RustLib.dispose);

        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _StaticPlayback(const PlaybackUiState()),
            ),
          ],
        );
        addTearDown(container.dispose);

        final session = container.read(playbackSessionProvider);
        await session.restore(skipRestore: true);
        await session.saveNow();

        expect(api.restorePlaybackStateCalls, 0);
        expect(api.savePlaybackStateCalls, 1);
      },
    );
  });
}
