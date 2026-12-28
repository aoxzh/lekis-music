import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_models.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/paged_track_list.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState();
}

class _FakeLibraryActions extends LibraryActions {
  _FakeLibraryActions(super.ref);

  final List<(int trackId, bool loved)> calls = [];

  @override
  Future<bool> setLoved(int trackId, bool loved) async {
    calls.add((trackId, loved));
    return true;
  }
}

class _FakeDownloadsController extends DownloadsController {
  final List<List<int>> downloadedBatches = [];

  @override
  Future<DownloadsState> build() async =>
      DownloadsState(entries: const [], readyCount: 0, totalBytes: 0);

  @override
  Future<int> downloadTracks(List<int> trackIds) async {
    downloadedBatches.add(List<int>.of(trackIds));
    return trackIds.length;
  }
}

List<TrackRowDto> _makeTracks(int count, {bool allLoved = false}) => [
  for (var i = 0; i < count; i++)
    TrackRowDto(
      id: i + 1,
      title: 'Track ${i + 1}',
      artistLine: 'Artist ${i + 1}',
      durationMs: BigInt.from(180000),
      loved: allLoved,
      isLocal: false,
    ),
];

PagedList<TrackRowDto> _paged(List<TrackRowDto> items, {int pageSize = 3}) =>
    PagedList<TrackRowDto>(
      pageSize: pageSize,
      count: () async => items.length,
      fetch: (offset, limit) async {
        if (offset >= items.length) return const [];
        return items.sublist(offset, (offset + limit).clamp(0, items.length));
      },
    );

void main() {
  group('PagedTrackList batch multi-select toolbar', () {
    testWidgets(
      'Select All selects across pages, toggles to Deselect All, and clears cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(900, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final tracks = _makeTracks(5);
        final list = _paged(tracks, pageSize: 2);
        addTearDown(list.dispose);

        final fakeDownloads = _FakeDownloadsController();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              downloadsProvider.overrideWith(() => fakeDownloads),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: PagedTrackList(list: list)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );

        // Long-press first row to enter batch selection mode.
        await tester.longPress(find.text('Track 1'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsOneWidget,
        );
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.text('Select All'), findsOneWidget);

        // Select All loads every page (all 5 tracks) and flips label to Deselect All.
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.select-all')),
        );
        await tester.pumpAndSettle();

        expect(find.text('5 selected'), findsOneWidget);
        expect(find.text('Deselect All'), findsOneWidget);

        // Tapping Deselect All clears the selection and hides the toolbar.
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.select-all')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Batch Favorite loves unloved tracks and Batch Download queues selected tracks',
      (tester) async {
        tester.view.physicalSize = const Size(960, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final tracks = _makeTracks(4, allLoved: false);
        final list = _paged(tracks, pageSize: 10);
        addTearDown(list.dispose);

        late _FakeLibraryActions fakeLib;
        final fakeDownloads = _FakeDownloadsController();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              libraryActionsProvider.overrideWith((ref) {
                fakeLib = _FakeLibraryActions(ref);
                return fakeLib;
              }),
              downloadsProvider.overrideWith(() => fakeDownloads),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: PagedTrackList(list: list)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select Track 1 and Track 2, then batch favorite.
        await tester.longPress(find.text('Track 1'));
        await tester.pump();
        await tester.tap(find.text('Track 2'));
        await tester.pumpAndSettle();

        expect(find.text('2 selected'), findsOneWidget);
        expect(find.text('Like'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.batch-favorite')),
        );
        await tester.pumpAndSettle();

        expect(fakeLib.calls, [(1, true), (2, true)]);
        expect(find.text('Added 2 songs to favorites'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );

        // Enter selection again, select all 4, and batch download.
        await tester.longPress(find.text('Track 1'));
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.select-all')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.batch-download')),
        );
        await tester.pumpAndSettle();

        expect(fakeDownloads.downloadedBatches, hasLength(1));
        expect(fakeDownloads.downloadedBatches.single, [1, 2, 3, 4]);
        expect(
          find.text('Queued 4 songs for offline download'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Batch Favorite switches to Unlike when all selected tracks are already loved',
      (tester) async {
        tester.view.physicalSize = const Size(960, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final tracks = _makeTracks(3, allLoved: true);
        final list = _paged(tracks, pageSize: 10);
        addTearDown(list.dispose);

        late _FakeLibraryActions fakeLib;
        final fakeDownloads = _FakeDownloadsController();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              libraryActionsProvider.overrideWith((ref) {
                fakeLib = _FakeLibraryActions(ref);
                return fakeLib;
              }),
              downloadsProvider.overrideWith(() => fakeDownloads),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: PagedTrackList(list: list)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('Track 1'));
        await tester.pump();
        await tester.tap(find.text('Track 2'));
        await tester.pumpAndSettle();

        expect(find.text('Unlike'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.batch-favorite')),
        );
        await tester.pumpAndSettle();

        expect(fakeLib.calls, [(1, false), (2, false)]);
        expect(find.text('Removed 2 songs from favorites'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'swapping and disposing PagedList mid-Select-All does not crash or leak stale selection',
      (tester) async {
        tester.view.physicalSize = const Size(900, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final firstTracks = _makeTracks(25);
        final page1Completer = Completer<List<TrackRowDto>>();
        final firstList = PagedList<TrackRowDto>(
          pageSize: 20,
          count: () async => firstTracks.length,
          fetch: (offset, limit) async {
            if (offset == 0) return firstTracks.sublist(0, 20);
            return page1Completer.future;
          },
        );
        final replacementTracks = [
          for (var i = 0; i < 2; i++)
            TrackRowDto(
              id: 100 + i,
              title: 'New Track ${i + 1}',
              artistLine: 'New Artist',
              durationMs: BigInt.from(180000),
              loved: false,
              isLocal: true,
            ),
        ];
        final secondList = _paged(replacementTracks, pageSize: 10);
        addTearDown(secondList.dispose);

        final fakeDownloads = _FakeDownloadsController();
        final currentList = ValueNotifier<PagedList<TrackRowDto>>(firstList);
        addTearDown(currentList.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              downloadsProvider.overrideWith(() => fakeDownloads),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: ValueListenableBuilder<PagedList<TrackRowDto>>(
                    valueListenable: currentList,
                    builder: (_, list, _) => PagedTrackList(list: list),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter selection mode and start Select All (which awaits page1Completer).
        await tester.longPress(find.text('Track 1'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.select-all')),
        );
        await tester.pump();

        // Swap to a new PagedList and dispose the old one while page 1 is pending.
        currentList.value = secondList;
        await tester.pump();
        firstList.dispose();
        page1Completer.complete(firstTracks.sublist(20, 25));
        await tester.pumpAndSettle();

        // Selection cleared cleanly on swap; no stale rows or FlutterError.
        expect(find.text('New Track 1'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Ctrl+Click toggles, Shift+Click selects range, Escape clears selection, and local-only download reports unavailable',
      (tester) async {
        tester.view.physicalSize = const Size(960, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final localTracks = [
          for (var i = 0; i < 5; i++)
            TrackRowDto(
              id: i + 1,
              title: 'Local Track ${i + 1}',
              artistLine: 'Artist ${i + 1}',
              durationMs: BigInt.from(180000),
              loved: false,
              isLocal: true,
            ),
        ];
        final list = _paged(localTracks, pageSize: 10);
        addTearDown(list.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              downloadsProvider.overrideWith(_FakeDownloadsController.new),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: PagedTrackList(list: list)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Ctrl+Click selects Track 1.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tap(find.text('Local Track 1'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);

        // Shift+Click on Track 4 selects contiguous range 1..4.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(find.text('Local Track 4'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        expect(find.text('4 selected'), findsOneWidget);

        // Batch download on local-only selection distinguishes unavailable from already downloaded.
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.batch-download')),
        );
        await tester.pumpAndSettle();
        expect(find.text('No tracks available to download'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );

        // Re-select and clear with Escape.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tap(find.text('Local Track 2'));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('paged-track-list.batch-toolbar')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
