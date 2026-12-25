// Feature tests for Listening Statistics / Year in Review (ListeningStatsPage).

import 'dart:typed_data' show Int32List;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/stats/listening_stats_page.dart';
import 'package:lekis/src/features/stats/listening_stats_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

ListeningSummaryDto _emptySummary() => ListeningSummaryDto(
  totalPlays: BigInt.zero,
  totalPlayedMs: BigInt.zero,
  uniqueTracks: BigInt.zero,
  uniqueArtists: BigInt.zero,
  uniqueAlbums: BigInt.zero,
  availableYears: Int32List.fromList(const []),
  months: [
    for (var i = 0; i < 12; i++)
      ListeningBucketDto(index: i, plays: BigInt.zero, playedMs: BigInt.zero),
  ],
  hours: [
    for (var i = 0; i < 24; i++)
      ListeningBucketDto(index: i, plays: BigInt.zero, playedMs: BigInt.zero),
  ],
  topArtists: const [],
  topAlbums: const [],
  topTracks: const [],
);

ListeningSummaryDto _populatedSummary({
  int plays = 42,
  int minutes = 150,
  String topArtist = 'YOASOBI',
}) => ListeningSummaryDto(
  totalPlays: BigInt.from(plays),
  totalPlayedMs: BigInt.from(minutes * 60000),
  uniqueTracks: BigInt.from(18),
  uniqueArtists: BigInt.from(7),
  uniqueAlbums: BigInt.from(9),
  availableYears: Int32List.fromList(const [2026, 2025]),
  months: [
    for (var i = 0; i < 12; i++)
      ListeningBucketDto(
        index: i,
        plays: BigInt.from(i == 0 ? 12 : 2),
        playedMs: BigInt.from((i == 0 ? 60 : 10) * 60000),
      ),
  ],
  hours: [
    for (var i = 0; i < 24; i++)
      ListeningBucketDto(
        index: i,
        plays: BigInt.from(i == 22 ? 15 : 1),
        playedMs: BigInt.from((i == 22 ? 50 : 5) * 60000),
      ),
  ],
  topArtists: [
    ArtistListeningDto(
      artist: topArtist,
      plays: BigInt.from(20),
      playedMs: BigInt.from(75 * 60000),
    ),
  ],
  topAlbums: [
    AlbumListeningDto(
      title: 'The Book',
      artist: topArtist,
      plays: BigInt.from(14),
      playedMs: BigInt.from(45 * 60000),
    ),
  ],
  topTracks: [
    TrackListeningDto(
      track: TrackRowDto(
        id: 101,
        title: 'Yoru ni Kakeru',
        artistLine: topArtist,
        albumTitle: 'The Book',
        durationMs: BigInt.from(261000),
        loved: true,
        isLocal: true,
      ),
      plays: BigInt.from(11),
      playedMs: BigInt.from(48 * 60000),
    ),
    TrackListeningDto(
      track: TrackRowDto(
        id: 102,
        title: 'Idol',
        artistLine: topArtist,
        albumTitle: 'The Book 3',
        durationMs: BigInt.from(213000),
        loved: false,
        isLocal: true,
      ),
      plays: BigInt.from(9),
      playedMs: BigInt.from(32 * 60000),
    ),
  ],
);

class _SpyStatsActions extends PlayerActions {
  _SpyStatsActions(super.ref);
  final calls = <String>[];

  @override
  void playRows(List<TrackRowDto> rows, {int start = 0, bool shuffle = false}) {
    calls.add(
      'playRows:${rows.map((r) => r.id).join(',')}:start=$start:shuffle=$shuffle',
    );
  }
}

void main() {
  Future<_SpyStatsActions> pumpStats(
    WidgetTester tester, {
    required List<int> years,
    required Future<ListeningSummaryDto> Function(int? year) summaryFor,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 1400);
    addTearDown(tester.view.reset);

    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          listeningYearsProvider.overrideWith((_) async => years),
          listeningSummaryProvider.overrideWith((_, year) => summaryFor(year)),
          playerActionsProvider.overrideWith(_SpyStatsActions.new),
        ],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return Scaffold(
                  body: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ListeningStatsPage(),
                      ),
                    ),
                    child: const Text('Open Stats'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Stats'));
    await tester.pumpAndSettle();
    return container.read(playerActionsProvider) as _SpyStatsActions;
  }

  testWidgets('renders empty state when listening history has zero plays', (
    tester,
  ) async {
    await pumpStats(
      tester,
      years: const [],
      summaryFor: (_) async => _emptySummary(),
    );

    expect(find.text('Listening Stats'), findsOneWidget);
    expect(find.text('No listening history yet'), findsOneWidget);
  });

  testWidgets('renders totals, charts, rankings, and plays top tracks', (
    tester,
  ) async {
    final actions = await pumpStats(
      tester,
      years: const [2026, 2025],
      summaryFor: (year) async => year == 2025
          ? _populatedSummary(plays: 12, minutes: 45, topArtist: 'Perfume')
          : _populatedSummary(),
    );

    expect(find.text('2h 30m'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('Monthly Listening'), findsOneWidget);
    expect(find.text('Listening by Hour'), findsOneWidget);
    expect(find.text('YOASOBI'), findsOneWidget);
    expect(find.text('The Book'), findsOneWidget);
    expect(find.text('Yoru ni Kakeru'), findsOneWidget);

    await tester.tap(find.byTooltip('Shuffle'));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('playRows:101,102:start=0:shuffle=true'));
  });

  testWidgets('switches time range to a specific year', (tester) async {
    await pumpStats(
      tester,
      years: const [2026, 2025],
      summaryFor: (year) async => year == 2025
          ? _populatedSummary(plays: 12, minutes: 45, topArtist: 'Perfume')
          : _populatedSummary(),
    );

    expect(find.text('YOASOBI'), findsOneWidget);

    await tester.tap(find.text('All Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025'));
    await tester.pumpAndSettle();

    expect(find.text('45m'), findsOneWidget);
    expect(find.text('Perfume'), findsOneWidget);
  });

  testWidgets('renders error card when summary query fails', (tester) async {
    await pumpStats(
      tester,
      years: const [2026],
      summaryFor: (_) async => throw StateError('query failed'),
    );

    expect(find.text('Failed to load listening stats'), findsOneWidget);
    expect(find.textContaining('query failed'), findsOneWidget);
  });
}
