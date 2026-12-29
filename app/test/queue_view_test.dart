import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_removals.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

TrackRowDto _row(int index) => TrackRowDto(
  id: 2000 + index,
  title: '曲目 $index',
  artistLine: '月兔',
  albumTitle: '月面',
  durationMs: BigInt.from(180000),
  loved: false,
  isLocal: false,
);

class _FakePlayback extends PlaybackController {
  _FakePlayback(this.queueIndex, this.queueLength);

  final int queueIndex;
  final int queueLength;

  void queueEdited() =>
      state = state.copyWith(queueVersion: state.queueVersion + 1);

  void acknowledgeRemoval() => state = state.copyWith(
    queueVersion: state.queueVersion + 1,
    queueLength: state.queueLength - 1,
    queueIndex: () => state.queueIndex! - 1,
  );

  @override
  PlaybackUiState build() => PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 2000 + queueIndex,
    durationMs: 180000,
    queueLength: queueLength,
    queueIndex: queueIndex,
  );
}

class _FakeActions extends PlayerActions {
  _FakeActions(super.ref);

  final played = <int>[];
  final removed = <int>[];
  final moved = <(int, int)>[];

  @override
  Future<void> playQueueAt(
    int index, {
    Iterable<int> loadedIds = const [],
  }) async => played.add(index);

  @override
  void removeQueueAt(int index) => removed.add(index);

  @override
  void moveQueueItem(int from, int to) => moved.add((from, to));
}

PagedList<TrackRowDto> _pagedQueue(
  List<TrackRowDto> items, {
  Future<List<TrackRowDto>> Function(int offset, int limit)? fetch,
  int initialPage = 0,
}) => PagedList<TrackRowDto>(
  fetch:
      fetch ??
      (offset, limit) async {
        if (offset >= items.length) return const [];
        final end = (offset + limit).clamp(0, items.length);
        return items.sublist(offset, end);
      },
  pageSize: 100,
  initialTotal: items.length,
  initialPage: initialPage,
);

void main() {
  testWidgets('remove from a refreshing list uses the visible occurrence', (
    tester,
  ) async {
    final queue = [for (var index = 0; index < 12; index++) _row(index)];
    queue[7] = _row(5);
    final expected = [...queue]
      ..removeAt(7)
      ..removeAt(4);
    final playback = _FakePlayback(5, queue.length);
    final refresh = Completer<List<TrackRowDto>>();
    final container = ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(() => playback),
        queueListProvider.overrideWith((ref) {
          final version = ref.watch(
            playbackProvider.select((s) => s.queueVersion),
          );
          final list = _pagedQueue(
            queue,
            fetch: (offset, limit) => version == 0
                ? Future.value(
                    offset >= queue.length
                        ? const []
                        : queue.sublist(
                            offset,
                            (offset + limit).clamp(0, queue.length),
                          ),
                  )
                : refresh.future,
          );
          ref.onDispose(list.dispose);
          return list;
        }),
        queueRemoveCommandProvider.overrideWith((ref) => queue.removeAt),
        trackArtworkProvider.overrideWith((ref, id) async => null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: const Scaffold(body: QueueList()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> remove(Finder title) async {
      final row = find.ancestor(of: title, matching: find.byType(ListTile));
      await tester.tap(
        find.descendant(of: row, matching: find.byTooltip('队列操作')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('从队列移除'));
      await tester.pumpAndSettle();
    }

    await remove(find.text('曲目 4'));
    expect(queue.length, 11);
    playback.acknowledgeRemoval();
    await tester.pump();
    await remove(find.text('曲目 5').last);
    expect(queue, expected);
    playback.queueEdited();
    await tester.pump();
    await remove(find.text('曲目 6'));
    expect(queue, expected);
    expect(find.text('队列已变化，请重新选择曲目'), findsOneWidget);
    refresh.complete(List.of(queue));
    await tester.pumpAndSettle();
  });

  testWidgets('move to next uses the selected occurrence in the full queue', (
    tester,
  ) async {
    final rows = [for (var i = 0; i < 20; i++) i == 7 ? _row(5) : _row(i)];
    final playback = _FakePlayback(5, rows.length);
    late _FakeActions actions;
    final container = ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(() => playback),
        queueListProvider.overrideWith((ref) {
          final list = _pagedQueue(rows);
          ref.onDispose(list.dispose);
          return list;
        }),
        playerActionsProvider.overrideWith(
          (ref) => actions = _FakeActions(ref),
        ),
        trackArtworkProvider.overrideWith((ref, id) async => null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: const Scaffold(body: QueueList()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> openMenuFor(Finder title) async {
      final row = find.ancestor(of: title, matching: find.byType(ListTile));
      await tester.tap(
        find.descendant(of: row, matching: find.byTooltip('队列操作')),
      );
      await tester.pumpAndSettle();
    }

    // Current track (5) and already-next track (6) omit "Move to next".
    for (final title in [find.text('曲目 5').first, find.text('曲目 6')]) {
      await openMenuFor(title);
      expect(find.text('移到下一首'), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
    }

    // Second occurrence of track 5 is at index 7 -> move to index 6.
    await openMenuFor(find.text('曲目 5').last);
    await tester.tap(find.text('移到下一首'));
    await tester.pumpAndSettle();
    expect(actions.moved, [(7, 6)]);
    expect(actions.played, isEmpty);
    expect(actions.removed, isEmpty);

    await openMenuFor(find.text('曲目 8'));
    playback.queueEdited();
    await tester.pump();
    await tester.tap(find.text('移到下一首'));
    await tester.pumpAndSettle();
    expect(actions.moved, [(7, 6)]);
    expect(find.text('队列已变化，请重新选择曲目'), findsOneWidget);
  });

  testWidgets('QueueList maps tap and remove directly to full queue indices', (
    tester,
  ) async {
    const currentIndex = 5;
    final rows = [for (var i = 0; i < 20; i++) _row(i)];

    late _FakeActions actions;
    final container = ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(() => _FakePlayback(currentIndex, 20)),
        queueListProvider.overrideWith((ref) {
          final list = _pagedQueue(rows);
          ref.onDispose(list.dispose);
          return list;
        }),
        playerActionsProvider.overrideWith(
          (ref) => actions = _FakeActions(ref),
        ),
        queueRemoveCommandProvider.overrideWith((ref) => actions.removeQueueAt),
        trackArtworkProvider.overrideWith((ref, trackId) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: const Scaffold(body: QueueList()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap track 6 -> actual queue index 6.
    await tester.tap(find.text('曲目 6'));
    await tester.pump();
    expect(actions.played, [6]);

    // Remove track 5 via its overflow menu -> actual index 5.
    final row5 = find.ancestor(
      of: find.text('曲目 5'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: row5, matching: find.byTooltip('队列操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('从队列移除'));
    await tester.pumpAndSettle();
    expect(actions.removed, [5]);

    // Drag handles are present for touch reordering.
    expect(find.byIcon(Icons.drag_handle_rounded), findsWidgets);
  });
}
