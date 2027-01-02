// Widget tests for GitHub Issue #24: Mobile queue sheet spans the entire
// usable screen height, preserves scroll position, and supports dismissal.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/autoplay_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_stash_sheet.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisNavForeground;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart' show SheetGrabber;
import 'package:material_ui/material_ui.dart';

class _QueueItemsApi implements RustLibApi {
  _QueueItemsApi(this.total);
  final int total;
  int calls = 0;

  @override
  Future<List<TrackRowDto>> crateApiCorePlaybackQueueItems({
    required int offset,
    required int limit,
  }) async {
    calls++;
    return [
      for (var i = offset; i < (offset + limit).clamp(0, total); i++) _track(i),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestPlayback extends PlaybackController {
  _TestPlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;

  void bumpVersion() =>
      state = state.copyWith(queueVersion: state.queueVersion + 1);

  void jumpTo(int index, {bool bumpVersion = true}) => state = state.copyWith(
    trackId: () => index + 1,
    queueIndex: () => index,
    queueVersion: bumpVersion ? state.queueVersion + 1 : state.queueVersion,
  );
}

class _TestAutoplay extends AutoplayEnabledNotifier {
  @override
  bool build() => false;
}

class _NoopActions extends PlayerActions {
  _NoopActions(super.ref);

  final played = <int>[];
  final moved = <(int, int)>[];

  @override
  Future<void> playQueueAt(
    int index, {
    Iterable<int> loadedIds = const [],
  }) async {
    played.add(index);
  }

  @override
  void moveQueueItem(int from, int to) {
    moved.add((from, to));
  }
}

TrackRowDto _track(int index) => TrackRowDto(
  id: index + 1,
  title: 'Queue Track $index',
  artistLine: 'Artist $index',
  albumTitle: 'Album',
  durationMs: BigInt.from(180000),
  isLocal: true,
  loved: false,
);

void main() {
  setUp(() {
    UiProfile.debugOverride = UiProfile.mobile;
  });

  tearDown(() {
    UiProfile.debugOverride = null;
  });

  ProviderContainer makeContainer({
    int currentIndex = 5,
    int queueLength = 30,
    bool useMockApi = false,
  }) {
    return ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(
          () => _TestPlayback(
            PlaybackUiState(
              state: PlaybackStateDto.playing,
              trackId: currentIndex + 1,
              queueLength: queueLength,
              queueIndex: currentIndex,
            ),
          ),
        ),
        if (!useMockApi)
          queueListProvider.overrideWith((ref) {
            final list = PagedList<TrackRowDto>(
              fetch: (offset, limit) async {
                if (offset >= queueLength) return const [];
                final end = (offset + limit).clamp(0, queueLength);
                return [for (var i = offset; i < end; i++) _track(i)];
              },
              pageSize: 100,
              count: () async => queueLength,
              initialTotal: queueLength,
              initialPage: queueLength > 0
                  ? (currentIndex.clamp(0, queueLength - 1)) ~/ 100
                  : 0,
            );
            ref.onDispose(list.dispose);
            return list;
          }),
        queueHistoryProvider.overrideWith((ref) async => const []),
        autoplayEnabledProvider.overrideWith(_TestAutoplay.new),
        playerActionsProvider.overrideWith(_NoopActions.new),
        trackArtworkProvider.overrideWith((ref, id) async => null),
      ],
    );
  }

  Widget host(
    ProviderContainer container, {
    EdgeInsets safeArea = EdgeInsets.zero,
  }) => UncontrolledProviderScope(
    container: container,
    child: LekisLocale(
      locale: const Locale('en', 'US'),
      child: MaterialApp(
        theme: lekisDarkTheme(),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(padding: safeArea, viewPadding: safeArea),
            child: child!,
          );
        },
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
  );

  testWidgets(
    'mobile queue sheet spans entire usable screen height on 390x844 with safe area',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final container = makeContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        host(container, safeArea: const EdgeInsets.only(top: 44, bottom: 34)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      expect(find.byType(QueueView), findsOneWidget);
      final sheetRect = tester.getRect(find.byType(BottomSheet));
      // Usable height = 844 - 44 (top safe area) = 800.
      expect(sheetRect.top, closeTo(44, 1));
      expect(sheetRect.bottom, closeTo(844, 1));
      expect(sheetRect.height, closeTo(800, 1));
      // Much taller than the legacy 62% cap (844 * 0.62 = 523.3).
      expect(sheetRect.height, greaterThan(844 * 0.90));
      // Current track (Queue Track 5) is visible immediately.
      expect(find.text('Queue Track 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile queue sheet spans entire screen height on 1080x2160 phone (360x720 logical)',
    (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(1080, 2160);
      addTearDown(tester.view.reset);

      final container = makeContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      final sheetRect = tester.getRect(find.byType(BottomSheet));
      expect(sheetRect.height, closeTo(720, 1));
      expect(find.text('Queue Track 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'preserves scroll position across rebuilds and Up Next <-> History tab switches',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final container = makeContainer(currentIndex: 1, queueLength: 30);
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      final scrollable = find.descendant(
        of: find.byType(ReorderableListView),
        matching: find.byType(Scrollable),
      );
      await tester.drag(scrollable, const Offset(0, -350));
      await tester.pumpAndSettle();

      final scrolledOffset = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      expect(scrolledOffset, greaterThan(100));

      // Switch to History tab and back to Up Next via compact header toggle:
      // PageStorageKey restores offset.
      final historyToggle = find.byKey(
        const ValueKey('queue-view.history-toggle'),
      );
      await tester.tap(historyToggle);
      await tester.pumpAndSettle();
      expect(find.byType(QueueHistoryList), findsOneWidget);

      await tester.tap(historyToggle);
      await tester.pumpAndSettle();

      final restoredOffset = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      expect(restoredOffset, closeTo(scrolledOffset, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('supports dismissal via close button and downward drag', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final container = makeContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(host(container));
    await tester.pumpAndSettle();

    // 1. Dismiss via header close button.
    await tester.tap(find.text('Open Queue'));
    await tester.pumpAndSettle();
    expect(find.byType(QueueView), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('queue-view.close')));
    await tester.pumpAndSettle();
    expect(find.byType(QueueView), findsNothing);

    // 2. Dismiss via dragging down from the queue header.
    await tester.tap(find.text('Open Queue'));
    await tester.pumpAndSettle();
    expect(find.byType(QueueView), findsOneWidget);

    await tester.fling(find.text('Queue'), const Offset(0, 500), 1200);
    await tester.pumpAndSettle();
    expect(find.byType(QueueView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'onMedia glass queue sheet widens SheetGrabber hit area and keeps high-contrast active title',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final container = makeContainer(currentIndex: 5, queueLength: 30);
      addTearDown(container.dispose);

      final onMediaTheme = lekisOnMediaTheme(
        scene: const Color(0xFF1A1B20),
        foreground: const Color(0xFFF5F6FA),
        accent: const Color(0xFF5C6BC0),
        onAccent: Colors.white,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LekisLocale(
            locale: const Locale('en', 'US'),
            child: MaterialApp(
              theme: onMediaTheme,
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

      final grabber = find.byType(SheetGrabber);
      expect(grabber, findsOneWidget);
      expect(tester.getSize(grabber).height, greaterThanOrEqualTo(28));
      expect(
        find.byKey(const ValueKey('queue-view.jump-to-current')),
        findsOneWidget,
      );

      final titleWidget = tester.widget<Text>(find.text('Queue Track 5'));
      final expectedColor = lekisNavForeground(
        tester.element(find.text('Queue Track 5')),
      );
      expect(titleWidget.style?.color, expectedColor);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'swiping down from mid-queue scrolls smoothly toward track 0 without jumping lower (#30)',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      final container = makeContainer(
        currentIndex: 20,
        queueLength: 80,
        useMockApi: true,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      // Continuous full-queue list: no Load earlier / Load more buttons.
      expect(
        find.byKey(const ValueKey('mobile-queue.load-earlier')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('mobile-queue.load-more')),
        findsNothing,
      );
      expect(find.text('Queue Track 20'), findsOneWidget);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      final state = tester.state<ScrollableState>(scrollable);
      final initialOffset = state.position.pixels;
      expect(initialOffset, greaterThan(0));

      // Swiping down (positive dy) must scroll strictly upward toward Track 0,
      // never jumping lower below the current track.
      await tester.drag(scrollable, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(state.position.pixels, lessThan(initialOffset));

      await tester.fling(scrollable, const Offset(0, 3000), 2500);
      await tester.pumpAndSettle();
      expect(state.position.pixels, equals(0));
      expect(find.text('Queue Track 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tail-of-queue position opens on current track and scrolls cleanly to beginning',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(250));
      addTearDown(RustLib.dispose);

      final container = makeContainer(
        currentIndex: 249,
        queueLength: 250,
        useMockApi: true,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      // Opens directly at page 2 (tracks 200..249) with Track 249 in view.
      expect(find.text('250 tracks'), findsOneWidget);
      expect(find.text('Queue Track 249'), findsOneWidget);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      // Scroll smoothly up past the page boundary into page 1.
      final state = tester.state<ScrollableState>(scrollable);
      final beforeOffset = state.position.pixels;
      await tester.drag(scrollable, const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(state.position.pixels, lessThan(beforeOffset));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'continuous downward scrolling seamlessly pages through an 879-track queue',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(879));
      addTearDown(RustLib.dispose);

      final container = makeContainer(
        currentIndex: 0,
        queueLength: 879,
        useMockApi: true,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      expect(find.text('879 tracks'), findsOneWidget);
      expect(find.text('Queue Track 0'), findsOneWidget);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      final state = tester.state<ScrollableState>(scrollable);
      // Jump straight to the very end of the 879-track queue (page 8).
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(find.text('Queue Track 878'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'drag-reorder keeps optimistic order in place until core acknowledges',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      late _NoopActions spyActions;
      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => _TestPlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 1,
                queueLength: 80,
                queueIndex: 0,
              ),
            ),
          ),
          queueHistoryProvider.overrideWith((ref) async => const []),
          autoplayEnabledProvider.overrideWith(_TestAutoplay.new),
          playerActionsProvider.overrideWith(
            (ref) => spyActions = _NoopActions(ref),
          ),
          trackArtworkProvider.overrideWith((ref, id) async => null),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      // Reorder item 2 -> 0: optimistic overlay must stay in place until the
      // core acknowledges the edit.
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      expect(list.itemCount, 80);
      list.onReorderItem!(2, 0);
      await tester.pump();

      expect(spyActions.moved, [(2, 0)]);
      final topOfMoved = tester.getTopLeft(find.text('Queue Track 2')).dy;
      final topOfFirst = tester.getTopLeft(find.text('Queue Track 0')).dy;
      expect(
        topOfMoved,
        lessThan(topOfFirst),
        reason: 'optimistic reorder must stay in place until acknowledged',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'jump-to-current scrolls straight back to playing track across pages',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(260));
      addTearDown(RustLib.dispose);

      late _TestPlayback playback;
      late _NoopActions spyActions;

      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => playback = _TestPlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 1,
                queueLength: 260,
                queueIndex: 0,
              ),
            ),
          ),
          queueHistoryProvider.overrideWith((ref) async => const []),
          autoplayEnabledProvider.overrideWith(_TestAutoplay.new),
          playerActionsProvider.overrideWith(
            (ref) => spyActions = _NoopActions(ref),
          ),
          trackArtworkProvider.overrideWith((ref, id) async => null),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();
      expect(find.text('Queue Track 0'), findsOneWidget);

      // Advance playback to track 150 and tap Jump to Now Playing.
      playback.jumpTo(150, bumpVersion: false);
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey('queue-view.jump-to-current')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Queue Track 150'), findsOneWidget);

      // Tapping Queue Track 151 maps directly to actualIndex 151.
      await tester.tap(find.text('Queue Track 151'));
      await tester.pump();
      expect(spyActions.played, [151]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'large 10,000-track paged queue preserves ScrollableState identity and avoids O(N) fetches on jumps',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final api = _QueueItemsApi(10000);
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      late _TestPlayback playback;
      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => playback = _TestPlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 1,
                queueLength: 10000,
                queueIndex: 0,
              ),
            ),
          ),
          queueHistoryProvider.overrideWith((ref) async => const []),
          autoplayEnabledProvider.overrideWith(_TestAutoplay.new),
          playerActionsProvider.overrideWith((ref) => _NoopActions(ref)),
          trackArtworkProvider.overrideWith((ref, id) async => null),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      final scrollableFinder = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      final stateBefore = tester.state<ScrollableState>(scrollableFinder);

      // Advancing tracks without changing queue version must not issue O(N) fetches.
      final callsAfterOpen = api.calls;
      playback.jumpTo(1, bumpVersion: false);
      await tester.pumpAndSettle();
      playback.jumpTo(2, bumpVersion: false);
      await tester.pumpAndSettle();
      expect(api.calls, callsAfterOpen);

      // Jumping to the far end of a 10,000-track queue loads only the target page(s),
      // keeping ScrollableState mounted and fetch count O(1).
      playback.jumpTo(9990, bumpVersion: true);
      await tester.pumpAndSettle();
      expect(api.calls - callsAfterOpen, lessThanOrEqualTo(3));

      final stateAfter = tester.state<ScrollableState>(scrollableFinder);
      expect(identical(stateBefore, stateAfter), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showQueueStashSheet spans full usable screen height on mobile/DAP and stays bounded on desktop (#39)',
    (tester) async {
      for (final (size, safeArea) in const [
        (Size(390, 844), EdgeInsets.only(top: 44, bottom: 34)),
        (Size(320, 480), EdgeInsets.zero),
      ]) {
        UiProfile.debugOverride = UiProfile.mobile;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        final container = makeContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                builder: (context, child) {
                  final mq = MediaQuery.of(context);
                  return MediaQuery(
                    data: mq.copyWith(padding: safeArea, viewPadding: safeArea),
                    child: child!,
                  );
                },
                home: Scaffold(
                  body: Center(
                    child: Builder(
                      builder: (context) => ElevatedButton(
                        onPressed: () => showQueueStashSheet(context),
                        child: const Text('Manage Queues'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Manage Queues'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('queue-stash.sheet')), findsOneWidget);
        final sheetRect = tester.getRect(find.byType(BottomSheet));
        final expectedHeight = size.height - safeArea.top;
        expect(sheetRect.height, closeTo(expectedHeight, 1));
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('queue-stash.sheet.close')));
        await tester.pumpAndSettle();
      }

      // Desktop keeps a bounded centered dialog instead of a bottom sheet.
      UiProfile.debugOverride = UiProfile.desktop;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      final desktopContainer = makeContainer();
      addTearDown(desktopContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: desktopContainer,
          child: LekisLocale(
            locale: const Locale('en', 'US'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: Center(
                  child: Builder(
                    builder: (context) => ElevatedButton(
                      onPressed: () => showQueueStashSheet(context),
                      child: const Text('Manage Queues'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Manage Queues'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lekis-sheet.dialog')), findsOneWidget);
      final sheetRect = tester.getRect(
        find.byKey(const ValueKey('queue-stash.sheet')),
      );
      expect(sheetRect.height, lessThan(800 * 0.85));
      expect(sheetRect.height, greaterThan(400));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact QueueView header fits narrow 320x480 & 360x640 DAP screens with reclaimed list height (#39)',
    (tester) async {
      for (final (size, scale) in const [
        (Size(320, 480), 1.0),
        (Size(320, 480), 2.0),
        (Size(360, 640), 1.0),
        (Size(360, 640), 2.0),
      ]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);

        final container = makeContainer(currentIndex: 0, queueLength: 20);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(body: QueueView(onClose: () {})),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Separate height-eating rows are replaced by compact header icons.
        expect(find.byType(QueueStashBar), findsNothing);
        expect(find.byKey(const ValueKey('queue-tab.switcher')), findsNothing);
        expect(find.byType(TextField), findsNothing);

        expect(find.byKey(const ValueKey('queue-view.stash')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('queue-view.history-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('queue-view.filter-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('queue-view.jump-to-current')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('queue-view.autoplay')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('queue-view.close')), findsOneWidget);

        if (scale == 1.0) {
          // Track list starts well above 80 dp (reclaimed ~150 dp vs 200+ dp).
          final listTop = tester
              .getTopLeft(
                find.byKey(const PageStorageKey<String>('mobile-queue.list')),
              )
              .dy;
          expect(listTop, lessThan(80));
        }

        // Expand inline filter and verify zero overflow.
        await tester.tap(
          find.byKey(const ValueKey('queue-view.filter-toggle')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('queue-filter.input')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Collapse via filter close button.
        await tester.tap(find.byKey(const ValueKey('queue-filter.close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('queue-filter.input')), findsNothing);

        // Stash button opens full-height QueueStashSheet.
        await tester.tap(find.byKey(const ValueKey('queue-view.stash')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('queue-stash.sheet')), findsOneWidget);
        final stashRect = tester.getRect(find.byType(BottomSheet));
        expect(stashRect.height, closeTo(size.height, 1));
        await tester.tap(find.byKey(const ValueKey('queue-stash.sheet.close')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}
