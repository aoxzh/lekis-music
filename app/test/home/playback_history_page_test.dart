import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/home/playback_history_page.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHistoryRepository extends PlaybackHistoryRepository {
  _FakeHistoryRepository(List<TrackRowDto> initial)
    : tracks = List<TrackRowDto>.of(initial);

  final List<TrackRowDto> tracks;
  final List<int> removedIds = [];
  int clearCount = 0;

  @override
  Future<List<TrackRowDto>> load({int limit = 500}) async =>
      List<TrackRowDto>.unmodifiable(tracks);

  @override
  Future<void> removeTrack(int trackId) async {
    removedIds.add(trackId);
    tracks.removeWhere((t) => t.id == trackId);
  }

  @override
  Future<void> clearAll() async {
    clearCount++;
    tracks.clear();
  }
}

TrackRowDto _track(int id, String title) => TrackRowDto(
  id: id,
  title: title,
  artistLine: 'Artist $id',
  albumTitle: 'Album $id',
  durationMs: BigInt.from(180000),
  artworkId: null,
  qualityBadge: 'FLAC',
  loved: false,
  isLocal: true,
);

void main() {
  testWidgets('removes individual track and clears all history after confirm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FakeHistoryRepository([
      _track(1, 'First Played'),
      _track(2, 'Second Played'),
      _track(3, 'Third Played'),
    ]);
    final container = ProviderContainer(
      overrides: [playbackHistoryRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisLightTheme(),
            home: const PlaybackHistoryPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('First Played'), findsOneWidget);
    expect(find.text('Second Played'), findsOneWidget);
    expect(find.text('Third Played'), findsOneWidget);

    // Per-item remove button deletes a single entry and bumps revision.
    final beforeRev = container.read(playHistoryRevisionProvider);
    await tester.tap(find.byKey(const ValueKey('history-remove-2')));
    await tester.pumpAndSettle();

    expect(repo.removedIds, [2]);
    expect(find.text('Second Played'), findsNothing);
    expect(find.text('First Played'), findsOneWidget);
    expect(container.read(playHistoryRevisionProvider), beforeRev + 1);

    // Swipe left to remove another track.
    await tester.drag(
      find.byKey(const ValueKey('history-dismiss-3')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    expect(repo.removedIds, [2, 3]);
    expect(find.text('Third Played'), findsNothing);
    expect(find.text('First Played'), findsOneWidget);

    // Clear All shows confirmation dialog; cancelling keeps history intact.
    await tester.tap(find.byKey(const ValueKey('history.clear-all')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('history.clear-all.confirm')),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.clearCount, 0);
    expect(find.text('First Played'), findsOneWidget);

    // Confirming Clear All empties history.
    await tester.tap(find.byKey(const ValueKey('history.clear-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('history.clear-all.confirm')));
    await tester.pumpAndSettle();

    expect(repo.clearCount, 1);
    expect(find.text('First Played'), findsNothing);
    expect(find.text('No playback history yet'), findsOneWidget);
  });

  testWidgets('fits narrow 320dp screen at 1.5x text scale without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FakeHistoryRepository([
      _track(1, 'A Very Long Track Title That Needs Ellipsis Cleanly'),
      _track(2, 'Second Track Title'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playbackHistoryRepositoryProvider.overrideWithValue(repo)],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisDarkTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const PlaybackHistoryPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('history-dismiss-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('history.clear-all')), findsOneWidget);

    // Narrow rows still expose Remove from history via the overflow menu.
    await tester.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await tester.pumpAndSettle();
    final removeItem = find.text('Remove from history');
    await tester.scrollUntilVisible(
      removeItem,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(removeItem);
    await tester.pumpAndSettle();
    await tester.tap(removeItem);
    await tester.pumpAndSettle();
    expect(repo.removedIds, [1]);
    expect(find.text('Second Track Title'), findsOneWidget);
  });

  testWidgets('keeps deleted track hidden if refresh fails after removeTrack', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FlakyRefreshHistoryRepository([
      _track(1, 'Stay Visible'),
      _track(2, 'Deleted Track'),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playbackHistoryRepositoryProvider.overrideWithValue(repo)],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisLightTheme(),
            home: const PlaybackHistoryPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Deleted Track'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('history-remove-2')));
    await tester.pumpAndSettle();

    expect(repo.removedIds, [2]);
    expect(find.text('Deleted Track'), findsNothing);
    expect(find.text('Stay Visible'), findsOneWidget);
  });
}

class _FlakyRefreshHistoryRepository extends _FakeHistoryRepository {
  _FlakyRefreshHistoryRepository(super.initial);

  int _loads = 0;

  @override
  Future<List<TrackRowDto>> load({int limit = 500}) async {
    _loads++;
    if (_loads > 1) {
      throw StateError('transient refresh failure');
    }
    return super.load(limit: limit);
  }
}
