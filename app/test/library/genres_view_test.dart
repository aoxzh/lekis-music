import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/genres_view.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

const _sampleGenres = [
  GenreCountDto(name: 'Jazz', trackCount: 42),
  GenreCountDto(name: 'Electronic', trackCount: 18),
  GenreCountDto(name: 'Classical', trackCount: 105),
  GenreCountDto(name: '摇滚', trackCount: 27),
  GenreCountDto(name: 'Ambient', trackCount: 9),
  GenreCountDto(name: 'Custom Indie Space', trackCount: 6),
];

void main() {
  group('genreGridColumns & genreCardStyleFor', () {
    test('adapts column count across mobile, tablet, and desktop widths', () {
      expect(genreGridColumns(360), 2);
      expect(genreGridColumns(680), 3);
      expect(genreGridColumns(980), 4);
      expect(genreGridColumns(1280), greaterThanOrEqualTo(5));
    });

    test('resolves deterministic curated icons and palettes', () {
      expect(genreCardStyleFor('Rock').icon, Icons.electric_bolt_rounded);
      expect(genreCardStyleFor('摇滚').icon, Icons.electric_bolt_rounded);
      expect(genreCardStyleFor('Jazz').icon, Icons.nightlight_round);
      expect(genreCardStyleFor('Classical').icon, Icons.piano_rounded);
      expect(genreCardStyleFor('Electronic').icon, Icons.graphic_eq_rounded);
      expect(genreCardStyleFor('Ambient').icon, Icons.spa_rounded);

      // Unknown genres always map deterministically to the exact same style.
      final first = genreCardStyleFor('Bespoke Soundscape');
      final second = genreCardStyleFor('Bespoke Soundscape');
      expect(first, second);
      expect(first.icon, Icons.music_note_rounded);
    });
  });

  group('GenreList visual cards grid', () {
    testWidgets(
      'renders responsive GridView of GenreCards with metadata and navigation',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final fakeTrackList = PagedList<TrackRowDto>(
          count: () async => 0,
          fetch: (_, _) async => const [],
        );
        addTearDown(fakeTrackList.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              genresProvider.overrideWith((_) async => _sampleGenres),
              genreTracksListProvider.overrideWith(
                (ref, genre) => fakeTrackList,
              ),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: GenreList()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('genres.grid')), findsOneWidget);
        expect(find.byType(GenreCard), findsNWidgets(_sampleGenres.length));
        expect(find.text('Jazz'), findsOneWidget);
        expect(find.text('42 songs'), findsOneWidget);
        expect(find.text('Classical'), findsOneWidget);
        expect(find.text('105 songs'), findsOneWidget);

        // Hover interaction does not throw or overflow, and inner InkWell
        // avoids creating a duplicate Tab focus stop.
        final jazzCard = find.byKey(const ValueKey('genre-card.Jazz'));
        final innerInkWell = tester.widget<InkWell>(
          find.descendant(of: jazzCard, matching: find.byType(InkWell)),
        );
        expect(innerInkWell.canRequestFocus, isFalse);
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(jazzCard));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);

        // Tapping a card navigates into GenreDetailPage.
        await tester.tap(jazzCard);
        await tester.pumpAndSettle();
        expect(find.byType(GenreDetailPage), findsOneWidget);
        expect(find.text('Jazz'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('renders cleanly on narrow phone width without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [genresProvider.overrideWith((_) async => _sampleGenres)],
          child: LekisLocale(
            locale: const Locale('zh'),
            child: MaterialApp(
              theme: lekisLightTheme(),
              home: const Scaffold(body: GenreList()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final grid = tester.widget<GridView>(
        find.byKey(const ValueKey('genres.grid')),
      );
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 2);
      expect(find.text('42 首歌曲'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
