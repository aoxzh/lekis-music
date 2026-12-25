// Feature tests for Internet Radio (RadioPage, RadioStationTile,
// AddRadioDialog, and RadioBrowseNotifier) without native FFI dependencies.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/radio/radio_page.dart';
import 'package:lekis/src/features/radio/radio_providers.dart';
import 'package:lekis/src/features/radio/radio_strings.dart';
import 'package:lekis/src/features/radio/widgets/add_radio_dialog.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

RadioStationDto _station(
  int id,
  String name, {
  bool custom = false,
  bool favorite = false,
  String? codec = 'FLAC',
  int? bitrate = 1024,
  String? country = 'Japan',
  String? language = 'Japanese',
  List<String> tags = const ['jazz', 'lofi'],
}) => RadioStationDto(
  id: id,
  stationUuid: custom ? null : 'uuid-$id',
  name: name,
  url: 'https://radio.example.test/$id',
  country: country,
  countryCode: 'JP',
  language: language,
  tags: tags,
  codec: codec,
  bitrate: bitrate,
  custom: custom,
  favorite: favorite,
);

class _FakeBrowseNotifier extends RadioBrowseNotifier {
  _FakeBrowseNotifier(this._initial);
  final RadioBrowseState _initial;

  @override
  Future<RadioBrowseState> build() async => _initial;

  @override
  Future<void> reload({
    required String search,
    String? countryCode,
    String? language,
    String? tag,
  }) async {
    state = AsyncData(_initial);
  }
}

class _FakeStationsNotifier extends RadioStationsNotifier {
  _FakeStationsNotifier(List<RadioStationDto> initial)
    : super(() async => initial);
}

class _SpyRadioActions extends RadioActions {
  _SpyRadioActions(super.ref);
  final calls = <String>[];

  @override
  Future<void> playStations(List<RadioStationDto> stations, int start) async {
    calls.add('play:${stations[start].id}');
  }

  @override
  Future<void> setFavorite(RadioStationDto station, bool favorite) async {
    calls.add('fav:${station.id}:$favorite');
  }

  @override
  Future<RadioStationDto> addCustom({
    required String name,
    required String address,
    String? homepage,
  }) async {
    calls.add('add:$name|$address|$homepage');
    return _station(99, name.isEmpty ? 'Custom' : name, custom: true);
  }

  @override
  Future<void> deleteCustom(RadioStationDto station) async {
    calls.add('delete:${station.id}');
  }
}

class _IdlePlayback extends PlaybackController {
  _IdlePlayback([this._trackId]);
  final int? _trackId;

  @override
  PlaybackUiState build() => PlaybackUiState(trackId: _trackId);
}

class _FakeRadioRustApi implements RustLibApi {
  int browseCalls = 0;

  @override
  Future<RadioPageDto> crateApiCorePlaybackRadioBrowse({
    required String search,
    String? countryCode,
    String? language,
    String? tag,
    required RadioSortDto sort,
    required int offset,
    required int limit,
  }) async {
    browseCalls++;
    if (offset == 0) {
      return RadioPageDto(
        stations: [_station(1, 'Tokyo Jazz'), _station(2, 'Ambient Moon')],
        hasMore: true,
      );
    }
    return RadioPageDto(
      stations: [
        _station(2, 'Ambient Moon'), // duplicate id should be deduped
        _station(3, 'Classical FM'),
      ],
      hasMore: false,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('RadioBrowseNotifier paginates and deduplicates stations', () async {
    final fakeApi = _FakeRadioRustApi();
    RustLib.initMock(api: fakeApi);
    addTearDown(RustLib.dispose);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    final first = await container.read(radioBrowseProvider.future);
    expect(first.stations.map((s) => s.id), [1, 2]);
    expect(first.hasMore, isTrue);

    await container.read(radioBrowseProvider.notifier).loadMore();
    final after = container.read(radioBrowseProvider).value!;
    expect(after.stations.map((s) => s.id), [1, 2, 3]);
    expect(after.hasMore, isFalse);
    expect(fakeApi.browseCalls, 2);
  });

  testWidgets(
    'RadioPage renders popular stations, plays, toggles favorite, and switches tabs',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 800);
      addTearDown(tester.view.reset);

      late _SpyRadioActions spyActions;
      final popular = [
        _station(1, 'Tokyo Jazz', codec: 'FLAC', bitrate: 1024),
        _station(2, 'Midnight Lo-Fi', codec: 'AAC', bitrate: 128),
      ];
      final favorites = [_station(1, 'Tokyo Jazz', favorite: true)];
      final custom = [
        _station(7, 'My Home Stream', custom: true, codec: 'MP3', bitrate: 320),
      ];

      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(_IdlePlayback.new),
            radioBrowseProvider.overrideWith(
              () => _FakeBrowseNotifier(
                RadioBrowseState(stations: popular, hasMore: false),
              ),
            ),
            radioFilterOptionsProvider.overrideWith(
              (_) async => const RadioFilterOptionsDto(
                countries: [
                  RadioFilterOptionDto(
                    name: 'Japan',
                    value: 'JP',
                    stationCount: 20,
                  ),
                ],
                languages: [
                  RadioFilterOptionDto(
                    name: 'Japanese',
                    value: 'japanese',
                    stationCount: 12,
                  ),
                ],
                tags: [
                  RadioFilterOptionDto(
                    name: 'Jazz',
                    value: 'jazz',
                    stationCount: 50,
                  ),
                ],
              ),
            ),
            radioFavoritesProvider.overrideWith(
              () => _FakeStationsNotifier(favorites),
            ),
            radioCustomProvider.overrideWith(
              () => _FakeStationsNotifier(custom),
            ),
            radioRecentProvider.overrideWith(
              () => _FakeStationsNotifier(const []),
            ),
            radioActionsProvider.overrideWith(
              (ref) => spyActions = _SpyRadioActions(ref),
            ),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const RadioPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tokyo Jazz'), findsOneWidget);
      expect(find.text('FLAC 1024'), findsOneWidget);
      expect(find.text('Japan · Japanese'), findsNWidgets(2));

      await tester.tap(find.text('Tokyo Jazz'));
      await tester.pump();
      expect(spyActions.calls, contains('play:1'));

      await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
      await tester.pump();
      expect(spyActions.calls, contains('fav:1:true'));

      // Switch to Custom tab.
      await tester.tap(find.text(RadioStrings.tabCustom));
      await tester.pumpAndSettle();
      expect(find.text('My Home Stream'), findsOneWidget);

      // Switch to Recent tab (empty state).
      await tester.tap(find.text(RadioStrings.tabRecent));
      await tester.pumpAndSettle();
      expect(find.text(RadioStrings.recentEmpty), findsOneWidget);
    },
  );

  testWidgets('AddRadioDialog validates address and saves custom stream', (
    tester,
  ) async {
    late _SpyRadioActions spyActions;
    RadioStationDto? created;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          radioActionsProvider.overrideWith(
            (ref) => spyActions = _SpyRadioActions(ref),
          ),
        ],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () async {
                    created = await showAddRadioDialog(context);
                  },
                  child: const Text('Add'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    // Empty address shows validation error.
    await tester.tap(find.text(RadioStrings.parseAndSave));
    await tester.pump();
    expect(find.text(RadioStrings.addressRequired), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '  Synthwave FM  ');
    await tester.enterText(
      fields.at(1),
      '  https://stream.example.test/live.mp3  ',
    );
    await tester.enterText(fields.at(2), 'https://example.test');
    await tester.tap(find.text(RadioStrings.parseAndSave));
    await tester.pumpAndSettle();

    expect(
      spyActions.calls,
      contains(
        'add:Synthwave FM|https://stream.example.test/live.mp3|https://example.test',
      ),
    );
    expect(created?.name, 'Synthwave FM');
  });
}
