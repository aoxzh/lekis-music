// Regression tests for P0 #2 (stale indices in bulk queue actions across
// async dialogs, dedupe pre-seeding current track ID & queueVersion guard)
// and one-tap Undo restoration via SnackBar.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _TestPlayback extends PlaybackController {
  _TestPlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;

  void update({int? queueIndex, int? queueLength, int? queueVersion}) {
    state = state.copyWith(
      queueIndex: queueIndex != null ? () => queueIndex : null,
      queueLength: queueLength ?? state.queueLength,
      queueVersion: queueVersion ?? state.queueVersion,
    );
  }
}

class _FakeQueueApi implements RustLibApi {
  _FakeQueueApi(this.ids);

  final List<int> ids;
  int clearUpcomingCalls = 0;
  int shuffleUpcomingCalls = 0;
  final List<List<int>> removedBatchCalls = [];
  final List<(List<int>, int)> restoredCalls = [];

  @override
  Future<List<TrackRowDto>> crateApiCorePlaybackQueueItems({
    required int offset,
    required int limit,
  }) async => [
    for (var i = offset; i < (offset + limit).clamp(0, ids.length); i++)
      TrackRowDto(
        id: ids[i],
        title: 'Track ${ids[i]}',
        artistLine: 'Artist',
        durationMs: BigInt.from(180000),
        loved: false,
        isLocal: true,
      ),
  ];

  @override
  void crateApiCorePlaybackQueueClearUpcoming() {
    clearUpcomingCalls++;
  }

  @override
  void crateApiCorePlaybackQueueShuffleUpcoming() {
    shuffleUpcomingCalls++;
  }

  @override
  void crateApiCorePlaybackQueueRemoveIndices({required List<int> indices}) {
    final batch = indices.toList();
    removedBatchCalls.add(batch);
    final desc = [...batch]..sort((a, b) => b.compareTo(a));
    for (final index in desc) {
      if (index >= 0 && index < ids.length) ids.removeAt(index);
    }
  }

  @override
  void crateApiCorePlaybackRestoreQueue({
    required Int64List trackIds,
    required int start,
  }) {
    restoredCalls.add((trackIds.map((e) => e.toInt()).toList(), start));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Clear Upcoming re-reads playbackProvider after dialog and offers Undo',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 800);
      addTearDown(tester.view.reset);

      final api = _FakeQueueApi([10, 20, 30, 40]);
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      late _TestPlayback playback;
      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => playback = _TestPlayback(
              const PlaybackUiState(
                trackId: 10,
                queueIndex: 0,
                queueLength: 4,
                queueVersion: 1,
              ),
            ),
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
              home: const Scaffold(body: QueuePanel()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open queue actions menu and choose "Clear Upcoming".
      await tester.tap(find.byTooltip('Queue actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear Upcoming'));
      await tester.pumpAndSettle();

      // Simulate track advancing from index 0 to index 2 while dialog is open.
      playback.update(queueIndex: 2, queueVersion: 2);
      await tester.pump();

      // Confirm dialog -> invokes single atomic queueClearUpcoming command.
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(api.clearUpcomingCalls, 1);

      // Tap Undo -> restores full queue snapshot via core.restoreQueue.
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(api.restoredCalls, hasLength(1));
      expect(api.restoredCalls.single.$1, orderedEquals([10, 20, 30, 40]));
      expect(api.restoredCalls.single.$2, 2);
    },
  );

  testWidgets(
    'Remove Duplicates pre-seeds current track ID so earlier duplicate is removed',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 800);
      addTearDown(tester.view.reset);

      // Track 42 appears at index 0 AND is currently playing at index 2.
      final api = _FakeQueueApi([42, 10, 42, 20]);
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => _TestPlayback(
              const PlaybackUiState(
                trackId: 42,
                queueIndex: 2,
                queueLength: 4,
                queueVersion: 1,
              ),
            ),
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
              home: const Scaffold(body: QueuePanel()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Queue actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove Duplicates'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      // Single atomic remove-indices batch removes earlier duplicate at index 0; playing row (42) stays.
      expect(api.removedBatchCalls, [
        [0],
      ]);
      expect(api.ids, [10, 42, 20]);
      expect(find.text('Undo'), findsOneWidget);
    },
  );
}
