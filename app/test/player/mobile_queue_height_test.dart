// Widget tests for GitHub Issue #24: Mobile queue sheet spans the entire
// usable screen height, preserves scroll position, and supports dismissal.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/autoplay_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisNavForeground;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart' show SheetGrabber;
import 'package:material_ui/material_ui.dart';

class _QueueItemsApi implements RustLibApi {
  _QueueItemsApi(this.total, {this.gate});
  final int total;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<List<TrackRowDto>> crateApiCorePlaybackQueueItems({
    required int offset,
    required int limit,
  }) async {
    calls++;
    final pending = gate;
    if (pending != null && !pending.isCompleted) {
      await pending.future;
    }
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
  }) {
    final start = queuePreviewStart(queueLength, currentIndex);
    final rows = [
      for (var i = 0; i < (queueLength - start).clamp(0, 30); i++)
        _track(start + i),
    ];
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
        queuePreviewProvider.overrideWith((ref) async => rows),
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

      // Switch to History tab and back to Up Next: PageStorageKey restores offset.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('queue-tab.switcher')),
          matching: find.text('History'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(QueueHistoryList), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('queue-tab.switcher')),
          matching: find.text('Up Next'),
        ),
      );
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
    'mobile queue seamlessly auto-pages in both directions without pinned Load buttons',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      final container = makeContainer(currentIndex: 20, queueLength: 80);
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      // Issue #25: NO permanently pinned "Load earlier" / "Load more" buttons.
      expect(
        find.byKey(const ValueKey('mobile-queue.load-earlier')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('mobile-queue.load-more')),
        findsNothing,
      );
      expect(find.textContaining('Load more'), findsNothing);
      expect(find.textContaining('Load earlier'), findsNothing);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;

      // Overscroll upward at the top edge -> seamlessly loads earlier tracks down to 0.
      await tester.drag(scrollable, const Offset(0, 400));
      await tester.pumpAndSettle();
      await tester.fling(scrollable, const Offset(0, 3000), 2500);
      await tester.pumpAndSettle();
      expect(find.text('Queue Track 0'), findsOneWidget);

      // Scroll down past the initial 30-track preview -> seamlessly loads through Track 79.
      for (var step = 0; step < 6; step++) {
        await tester.drag(scrollable, const Offset(0, -1400));
        await tester.pumpAndSettle();
      }
      expect(find.text('Queue Track 79'), findsOneWidget);
      expect(find.textContaining('Load more'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile queue shows total count and auto-loads more tracks when scrolling near end',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      final container = makeContainer(currentIndex: 0, queueLength: 80);
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      // Header displays the full queue length without any pinned Load more button.
      expect(find.text('80 tracks'), findsOneWidget);
      expect(find.textContaining('Load more'), findsNothing);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      // Scroll past the initial 30-track window to trigger seamless auto-loading.
      await tester.drag(scrollable, const Offset(0, -2500));
      await tester.pumpAndSettle();
      await tester.drag(scrollable, const Offset(0, -1500));
      await tester.pumpAndSettle();

      expect(find.textContaining('Load more'), findsNothing);
      // Should have scrolled well past track 30.
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      expect(list.itemCount, 80);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tail-of-queue position loads full 30-row window and auto-loads earlier on fling/overscroll',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      // Tail clamp keeps a full 30-track window for queues > 30 while keeping
      // smaller queues anchored at currentIndex - 1.
      expect(queuePreviewStart(20, 5), 4);
      expect(queuePreviewStart(80, 79), 50);
      expect(queuePreviewStart(879, 878), 849);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      final container = makeContainer(currentIndex: 79, queueLength: 80);
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      // Starts at 50..79 (full 30-row window) with current Track 79 visible and zero pinned buttons.
      expect(find.text('Queue Track 79'), findsOneWidget);
      expect(find.textContaining('Load earlier'), findsNothing);
      expect(find.textContaining('Load more'), findsNothing);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      // Fling upward to the top to seamlessly auto-load all earlier tracks down to 0.
      await tester.fling(scrollable, const Offset(0, 3000), 2500);
      await tester.pumpAndSettle();
      await tester.drag(scrollable, const Offset(0, 400));
      await tester.pumpAndSettle();

      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      expect(list.itemCount, 80);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'continuous downward scrolling seamlessly pages past 30, 100, and 200 tracks in an 879-track queue',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(879));
      addTearDown(RustLib.dispose);

      final container = makeContainer(currentIndex: 0, queueLength: 879);
      addTearDown(container.dispose);

      await tester.pumpWidget(host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Queue'));
      await tester.pumpAndSettle();

      expect(find.text('879 tracks'), findsOneWidget);
      expect(find.textContaining('Load more'), findsNothing);

      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      // Drag through multiple chunks sequentially; each scroll past the end
      // auto-loads another 100-track page seamlessly.
      for (var step = 0; step < 5; step++) {
        await tester.drag(scrollable, const Offset(0, -2400));
        await tester.pumpAndSettle();
      }
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      expect(list.itemCount, greaterThanOrEqualTo(230));
      expect(find.textContaining('Load more'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'drag-reorder past 30 tracks keeps optimistic order instead of snapping back',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      late _NoopActions spyActions;
      final start = queuePreviewStart(80, 0);
      final initialRows = [for (var i = 0; i < 30; i++) _track(start + i)];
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
          queuePreviewProvider.overrideWith((ref) async => initialRows),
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

      // Scroll down to auto-load tracks 30..79, then scroll back to top.
      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(scrollable, const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tester.drag(scrollable, const Offset(0, 2000));
      await tester.pumpAndSettle();

      // Reorder item 2 -> 0 while >30 rows are loaded: optimistic state must
      // persist on screen until the core acknowledges the edit.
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
        reason:
            'optimistic reorder must stay in place when >30 rows are loaded',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'previewStart shift preserves overlapping loaded window and maps actualIndex cleanly',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _QueueItemsApi(80));
      addTearDown(RustLib.dispose);

      late _TestPlayback playback;
      late _NoopActions spyActions;
      Completer<List<TrackRowDto>>? pendingShift;

      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => playback = _TestPlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 1,
                queueLength: 80,
                queueIndex: 0,
              ),
            ),
          ),
          queuePreviewProvider.overrideWith((ref) async {
            ref.watch(playbackProvider.select((s) => s.queueVersion));
            final idx = ref.watch(playbackProvider.select((s) => s.queueIndex));
            final len = ref.watch(
              playbackProvider.select((s) => s.queueLength),
            );
            final start = queuePreviewStart(len, idx);
            final pending = pendingShift;
            if (start == 39 && pending != null) {
              return pending.future;
            }
            return [
              for (var i = 0; i < (len - start).clamp(0, 30); i++)
                _track(start + i),
            ];
          }),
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

      // Scroll to auto-load full 80-track window while at index 0.
      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(scrollable, const Offset(0, -2400));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .itemCount,
        80,
      );

      // Jump to track 40 (previewStart shifts from 0 -> 39, overlapping [0..80)).
      pendingShift = Completer<List<TrackRowDto>>();
      playback.jumpTo(40, bumpVersion: false);
      await tester.pump();

      pendingShift.complete([for (var i = 39; i < 69; i++) _track(i)]);
      await tester.pumpAndSettle();

      // Overlapping shift preserves full 80-row window (no duplicate rows, no collapse!).
      expect(
        tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .itemCount,
        80,
      );
      // Scroll to / jump to the newly active track 40 and verify tapping Track 41 maps cleanly to index 41.
      await tester.tap(
        find.byKey(const ValueKey('queue-view.jump-to-current')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Queue Track 40'), findsOneWidget);

      await tester.tap(find.text('Queue Track 41'));
      await tester.pump();
      expect(spyActions.played, [41]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'auto-paging preserves ScrollableState identity and unexpanded/non-overlapping version shifts avoid O(N) refill',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final gate = Completer<void>();
      final api = _QueueItemsApi(10000, gate: gate);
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
          queuePreviewProvider.overrideWith((ref) async {
            ref.watch(playbackProvider.select((s) => s.queueVersion));
            final idx = ref.watch(playbackProvider.select((s) => s.queueIndex));
            final len = ref.watch(
              playbackProvider.select((s) => s.queueLength),
            );
            final start = queuePreviewStart(len, idx);
            return [
              for (var i = 0; i < (len - start).clamp(0, 30); i++)
                _track(start + i),
            ];
          }),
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

      // 1. Unexpanded track advances with bumpVersion: true must NOT trigger queueItems refill.
      playback.jumpTo(1, bumpVersion: true);
      await tester.pumpAndSettle();
      playback.jumpTo(2, bumpVersion: true);
      await tester.pumpAndSettle();
      expect(api.calls, 0);

      // 2. Non-overlapping jump to the far end of a 10,000-track queue must NOT refill 10k rows.
      playback.jumpTo(9990, bumpVersion: true);
      await tester.pumpAndSettle();
      expect(api.calls, 0);

      // Jump back to 0 and verify ScrollableState stays mounted (same instance) across loading state flip.
      playback.jumpTo(0, bumpVersion: true);
      await tester.pumpAndSettle();

      final scrollableFinder = find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('mobile-queue.list')),
            matching: find.byType(Scrollable),
          )
          .first;
      final stateBefore = tester.state<ScrollableState>(scrollableFinder);

      await tester.drag(scrollableFinder, const Offset(0, -1800));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('mobile-queue.loading-more')),
        findsOneWidget,
      );
      final stateDuring = tester.state<ScrollableState>(scrollableFinder);
      expect(identical(stateBefore, stateDuring), isTrue);

      gate.complete();
      await tester.pumpAndSettle();
      final stateAfter = tester.state<ScrollableState>(scrollableFinder);
      expect(identical(stateBefore, stateAfter), isTrue);
      expect(
        tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .itemCount,
        greaterThan(30),
      );

      // 3. Intermediate rebuild while an expanded refill is in flight must not cancel/restart it.
      final refillGate = Completer<void>();
      api.gate = refillGate;
      final callsBeforeRefill = api.calls;
      playback.jumpTo(3, bumpVersion: true);
      await tester.pump();
      await tester.pump();
      final callsDuringRefill = api.calls;
      expect(callsDuringRefill, greaterThan(callsBeforeRefill));

      // Trigger an unrelated playback rebuild (e.g. Playing -> Paused) while refill is awaiting.
      playback.state = playback.state.copyWith(state: PlaybackStateDto.paused);
      await tester.pump();
      await tester.pump();
      expect(
        api.calls,
        callsDuringRefill,
        reason: 'intermediate rebuild must not restart in-flight refill',
      );

      refillGate.complete();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .itemCount,
        greaterThan(30),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
