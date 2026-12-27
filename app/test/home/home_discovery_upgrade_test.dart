import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_models.dart';
import 'package:lekis/src/features/downloads/downloads_page.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/home/home_page.dart';
import 'package:lekis/src/features/home/home_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState();
}

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref);

  List<TrackRowDto>? lastRows;
  int? lastStart;

  @override
  void playRows(List<TrackRowDto> rows, {int start = 0, bool shuffle = false}) {
    lastRows = rows;
    lastStart = start;
  }
}

class _FakeDownloadsController extends DownloadsController {
  _FakeDownloadsController(this._state);
  final DownloadsState _state;

  @override
  Future<DownloadsState> build() async => _state;
}

List<AlbumDto> _albums() => const [
  AlbumDto(
    id: 1,
    title: 'Moonlight Echoes',
    artistLine: 'Luna Trio',
    year: 2025,
    trackCount: 10,
  ),
  AlbumDto(
    id: 2,
    title: 'Midnight Vinyl',
    artistLine: 'Velvet Quartet',
    year: 2024,
    trackCount: 8,
  ),
];

List<TrackRowDto> _tracks() => [
  for (var i = 0; i < 6; i++)
    TrackRowDto(
      id: 100 + i,
      title: 'Fresh Song ${i + 1}',
      artistLine: 'Artist ${i + 1}',
      durationMs: BigInt.from(210000 + i * 10000),
      loved: false,
      isLocal: true,
    ),
];

void main() {
  group('HomePage discovery upgrade', () {
    testWidgets(
      'shows BOTH Recently Added Albums and compact Recently Added Songs shelves plus Downloaded pill',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 960);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late _FakePlayerActions fakeActions;
        final recentTracks = _tracks();
        final readyDownloads = DownloadsState(
          entries: const [],
          readyCount: 12,
          totalBytes: 1024 * 1024 * 64,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              libraryIsEmptyProvider.overrideWith((_) async => false),
              playbackProvider.overrideWith(_FakePlayback.new),
              playerActionsProvider.overrideWith((ref) {
                fakeActions = _FakePlayerActions(ref);
                return fakeActions;
              }),
              recentlyAddedAlbumsProvider.overrideWith((_) async => _albums()),
              recentlyAddedProvider.overrideWith((_) async => recentTracks),
              recentlyPlayedProvider.overrideWith((_) async => const []),
              mostPlayedProvider.overrideWith((_) async => const []),
              lovedCountProvider.overrideWith((_) async => 4),
              homeQuickGenresProvider.overrideWith((_) async => const []),
              downloadsProvider.overrideWith(
                () => _FakeDownloadsController(readyDownloads),
              ),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const HomePage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both Recently Added Albums and Recently Added Songs shelves render together.
        expect(
          find.byKey(const ValueKey('home.recent-albums-shelf')),
          findsOneWidget,
        );
        expect(find.text('Recently Added Albums'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home.recent-songs-shelf')),
          findsOneWidget,
        );
        expect(find.text('Recently Added Songs'), findsOneWidget);
        expect(find.byType(CompactTrackShelf), findsOneWidget);
        expect(find.text('Fresh Song 2'), findsOneWidget);

        // Tapping a song inside CompactTrackShelf starts playback at that exact index.
        await tester.tap(find.text('Fresh Song 2'));
        await tester.pump();
        expect(fakeActions.lastRows, recentTracks);
        expect(fakeActions.lastStart, 1);

        // Downloaded quick-entry pill is visible with the ready count and opens DownloadsPage.
        final downloadedPill = find.byKey(
          const ValueKey('home.quick-downloaded'),
        );
        expect(downloadedPill, findsOneWidget);
        expect(find.text('Downloaded · 12'), findsOneWidget);

        await tester.tap(downloadedPill);
        await tester.pumpAndSettle();
        expect(find.byType(DownloadsPage), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('hides Downloaded quick-entry pill when readyCount is 0', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(640, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            libraryIsEmptyProvider.overrideWith((_) async => false),
            playbackProvider.overrideWith(_FakePlayback.new),
            recentlyAddedAlbumsProvider.overrideWith((_) async => _albums()),
            recentlyAddedProvider.overrideWith((_) async => _tracks()),
            recentlyPlayedProvider.overrideWith((_) async => const []),
            mostPlayedProvider.overrideWith((_) async => const []),
            lovedCountProvider.overrideWith((_) async => 0),
            homeQuickGenresProvider.overrideWith((_) async => const []),
            downloadsSummaryProvider.overrideWithValue((
              readyCount: 0,
              totalBytes: 0,
              activeCount: 0,
            )),
          ],
          child: LekisLocale(
            locale: const Locale('zh'),
            child: MaterialApp(theme: lekisDarkTheme(), home: const HomePage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home.quick-downloaded')), findsNothing);
      expect(find.text('最近添加专辑'), findsOneWidget);
      expect(find.text('最近添加歌曲'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
