// Widget tests for the Queue Play History tab on desktop QueuePanel and mobile
// QueueView.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

TrackRowDto _track(int id, String title, String artist) => TrackRowDto(
  id: id,
  title: title,
  artistLine: artist,
  albumTitle: 'Album',
  durationMs: BigInt.from(215000),
  loved: false,
  isLocal: true,
);

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 10,
    durationMs: 215000,
    queueLength: 2,
    queueIndex: 0,
  );
}

class _FakeActions extends PlayerActions {
  _FakeActions(super.ref);

  final playedBatches = <(List<int>, int)>[];

  @override
  void playRows(List<TrackRowDto> rows, {int start = 0, bool shuffle = false}) {
    playedBatches.add(([for (final r in rows) r.id], start));
  }
}

ProviderContainer _makeContainer({
  required List<TrackRowDto> history,
  required List<(int, QueuePlacement)> enqueued,
  required void Function(_FakeActions) onActions,
}) {
  final queueRows = [
    _track(10, 'Current Track', 'Artist A'),
    _track(11, 'Next Track', 'Artist B'),
  ];
  final container = ProviderContainer(
    overrides: [
      playbackProvider.overrideWith(_FakePlayback.new),
      queueListProvider.overrideWith((ref) {
        final paged = PagedList<TrackRowDto>(
          pageSize: 20,
          count: () async => queueRows.length,
          fetch: (offset, limit) async =>
              queueRows.skip(offset).take(limit).toList(),
        );
        ref.onDispose(paged.dispose);
        return paged;
      }),
      queuePreviewProvider.overrideWith((ref) async => queueRows),
      queueHistoryProvider.overrideWith((ref) async => history),
      queueHistoryEnqueueProvider.overrideWith(
        (ref) =>
            (context, trackId, where) => enqueued.add((trackId, where)),
      ),
      playerActionsProvider.overrideWith((ref) {
        final actions = _FakeActions(ref);
        onActions(actions);
        return actions;
      }),
      downloadStateProvider.overrideWith((ref, id) => null),
      trackArtworkProvider.overrideWith((ref, id) async => null),
    ],
  );
  container.read(playerActionsProvider);
  return container;
}

void main() {
  testWidgets(
    'desktop QueuePanel switches between Up Next and History and supports actions',
    (tester) async {
      tester.view.physicalSize = const Size(400, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final history = [
        _track(101, 'Midnight Drive', 'Synth Runner'),
        _track(102, 'Paper Moon', 'Velvet Static'),
      ];
      final enqueued = <(int, QueuePlacement)>[];
      late _FakeActions actions;
      final container = _makeContainer(
        history: history,
        enqueued: enqueued,
        onActions: (a) => actions = a,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: LekisLocale(
              locale: const Locale('en', 'US'),
              child: Scaffold(
                body: SizedBox(
                  width: QueuePanel.width,
                  child: QueuePanel(onClose: () {}),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on Up Next.
      expect(find.byKey(const ValueKey('queue-panel.list')), findsOneWidget);
      expect(find.text('Current Track'), findsOneWidget);
      expect(find.byKey(const ValueKey('queue-history.list')), findsNothing);

      // Switch to History.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('queue-tab.switcher')),
          matching: find.text('History'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('queue-history.list')), findsOneWidget);
      expect(find.text('Midnight Drive'), findsOneWidget);
      expect(find.text('Paper Moon'), findsOneWidget);
      expect(find.text('Synth Runner · 3:35'), findsOneWidget);

      // Tap second history item to play immediately.
      await tester.tap(find.text('Paper Moon'));
      await tester.pump();
      expect(actions.playedBatches, hasLength(1));
      expect(actions.playedBatches.single.$1, [101, 102]);
      expect(actions.playedBatches.single.$2, 1);

      // Tap quick Play Next button on first history row.
      final firstRow = find.byKey(const ValueKey('queue-history.row-0'));
      await tester.tap(
        find.descendant(
          of: firstRow,
          matching: find.byIcon(Icons.queue_play_next_rounded),
        ),
      );
      await tester.pump();
      expect(enqueued, [(101, QueuePlacement.next)]);

      // Open row menu and tap Add to Queue.
      await tester.tap(
        find.descendant(
          of: firstRow,
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to Queue'));
      await tester.pumpAndSettle();
      expect(enqueued, [(101, QueuePlacement.next), (101, QueuePlacement.end)]);

      // Switch back to Up Next.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('queue-tab.switcher')),
          matching: find.text('Up Next'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('queue-panel.list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('desktop QueuePanel History shows graceful empty state', (
    tester,
  ) async {
    final container = _makeContainer(
      history: const [],
      enqueued: [],
      onActions: (_) {},
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: const LekisLocale(
            locale: Locale('en', 'US'),
            child: Scaffold(
              body: SizedBox(width: QueuePanel.width, child: QueuePanel()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('queue-tab.switcher')),
        matching: find.text('History'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('queue-history.empty')), findsOneWidget);
    expect(find.text('Nothing played yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile QueueView switches between Up Next and History', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = _makeContainer(
      history: [_track(201, 'Dawn Chorus', 'Morning Bell')],
      enqueued: [],
      onActions: (_) {},
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: const LekisLocale(
            locale: Locale('en', 'US'),
            child: Scaffold(body: QueueView()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(QueueList), findsOneWidget);
    expect(find.byType(QueueHistoryList), findsNothing);
    expect(find.byKey(const ValueKey('queue-tab.switcher')), findsNothing);

    final historyToggle = find.byKey(
      const ValueKey('queue-view.history-toggle'),
    );
    expect(tester.widget<IconButton>(historyToggle).isSelected, isFalse);

    await tester.tap(historyToggle);
    await tester.pumpAndSettle();

    expect(find.byType(QueueHistoryList), findsOneWidget);
    expect(find.text('Dawn Chorus'), findsOneWidget);
    expect(tester.widget<IconButton>(historyToggle).isSelected, isTrue);

    await tester.tap(historyToggle);
    await tester.pumpAndSettle();

    expect(find.byType(QueueList), findsOneWidget);
    expect(find.byType(QueueHistoryList), findsNothing);
    expect(tester.widget<IconButton>(historyToggle).isSelected, isFalse);
    expect(tester.takeException(), isNull);
  });
}
