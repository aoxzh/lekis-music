// Feature tests for Desktop Quick Command Palette (Ctrl+K / ⌘+K) and
// Keyboard Shortcuts Cheat Sheet (no native FFI library required).

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/command_palette/command_palette.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSearchApi implements RustLibApi {
  _FakeSearchApi(this.results);

  final SearchResultsDto results;
  final queries = <String>[];

  @override
  Future<SearchResultsDto> crateApiCoreLibrarySearch({
    required String text,
    required int limit,
  }) async {
    queries.add(text);
    final q = text.toLowerCase();
    return SearchResultsDto(
      tracks: results.tracks
          .where(
            (t) =>
                t.title.toLowerCase().contains(q) ||
                t.artistLine.toLowerCase().contains(q),
          )
          .toList(),
      albums: results.albums
          .where(
            (a) =>
                a.title.toLowerCase().contains(q) ||
                a.artistLine.toLowerCase().contains(q),
          )
          .toList(),
      artists: results.artists
          .where((a) => a.name.toLowerCase().contains(q))
          .toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StaticPlayback extends PlaybackController {
  _StaticPlayback(this._state);
  final PlaybackUiState _state;

  @override
  PlaybackUiState build() => _state;
}

class _FakeStyleNotifier extends NowPlayingStyleNotifier {
  @override
  NowPlayingStyle build() => NowPlayingStyle.cover;

  @override
  Future<void> set(NowPlayingStyle value) async {
    state = value;
  }
}

class _SpyActions extends PlayerActions {
  _SpyActions(super.ref);
  final calls = <String>[];

  @override
  void playPause() => calls.add('playPause');

  @override
  void next() => calls.add('next');

  @override
  void previous() => calls.add('previous');

  @override
  void toggleMute() => calls.add('toggleMute');

  @override
  void playTracks(List<int> trackIds, {int start = 0, bool shuffle = false}) {
    calls.add('playTracks:${trackIds.join(',')}');
  }
}

void main() {
  late _FakeSearchApi fakeApi;

  setUp(() {
    fakeApi = _FakeSearchApi(
      SearchResultsDto(
        tracks: [
          TrackRowDto(
            id: 77,
            title: 'Starlit Reverie',
            artistLine: 'Moon Choir',
            albumTitle: 'Lunar Tape',
            durationMs: BigInt.from(210000),
            loved: false,
            isLocal: true,
          ),
        ],
        albums: const [
          AlbumDto(
            id: 9,
            title: 'Lunar Tape',
            artistLine: 'Moon Choir',
            trackCount: 10,
          ),
        ],
        artists: const [ArtistDto(id: 3, name: 'Moon Choir', aliases: [])],
      ),
    );
    RustLib.initMock(api: fakeApi);
  });

  tearDown(RustLib.dispose);

  Future<({_SpyActions actions, ProviderContainer container})> pumpHost(
    WidgetTester tester, {
    PlaybackUiState playback = const PlaybackUiState(
      state: PlaybackStateDto.playing,
      trackId: 1,
      volume: 0.8,
    ),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 720);
    addTearDown(tester.view.reset);

    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(() => _StaticPlayback(playback)),
          playerActionsProvider.overrideWith(_SpyActions.new),
          nowPlayingStyleProvider.overrideWith(_FakeStyleNotifier.new),
        ],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return Scaffold(
                  body: Column(
                    children: [
                      FilledButton(
                        onPressed: () => showCommandPalette(context),
                        child: const Text('Open Palette'),
                      ),
                      FilledButton(
                        onPressed: () => showKeyboardShortcutsDialog(context),
                        child: const Text('Open Shortcuts'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final spy = container.read(playerActionsProvider) as _SpyActions;
    return (actions: spy, container: container);
  }

  testWidgets(
    'lists quick actions without removed Vinyl style and closes on Esc',
    (tester) async {
      await pumpHost(tester);
      await tester.tap(find.text('Open Palette'));
      await tester.pumpAndSettle();

      expect(find.text('Pause playback'), findsOneWidget);
      expect(find.text('Next track'), findsOneWidget);
      expect(find.text('Mute audio'), findsOneWidget);
      expect(find.text('Switch style: Portable CD Player'), findsOneWidget);
      expect(find.textContaining('Vinyl'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('command-palette.input')), findsNothing);
    },
  );

  testWidgets('filters actions by keyword and runs selected style via Enter', (
    tester,
  ) async {
    final host = await pumpHost(tester);
    await tester.tap(find.text('Open Palette'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('command-palette.input')),
      'cd player',
    );
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();

    expect(find.text('Switch style: Portable CD Player'), findsOneWidget);
    expect(find.text('Pause playback'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(
      host.container.read(nowPlayingStyleProvider),
      NowPlayingStyle.cdPlayer,
    );
  });

  testWidgets('supports arrow-key navigation to execute Next track', (
    tester,
  ) async {
    final host = await pumpHost(tester);
    await tester.tap(find.text('Open Palette'));
    await tester.pumpAndSettle();

    // Index 0 is Pause playback; ArrowDown moves to index 1 (Next track).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(host.actions.calls, contains('next'));
  });

  testWidgets('runs debounced library search and plays tapped track', (
    tester,
  ) async {
    final host = await pumpHost(tester);
    await tester.tap(find.text('Open Palette'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('command-palette.input')),
      'starlit',
    );
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();

    expect(fakeApi.queries, contains('starlit'));
    expect(find.text('Starlit Reverie'), findsOneWidget);

    await tester.tap(find.text('Starlit Reverie'));
    await tester.pumpAndSettle();
    expect(host.actions.calls, contains('playTracks:77'));
  });

  testWidgets(
    'keyboard shortcuts dialog renders sections and dismisses cleanly',
    (tester) async {
      await pumpHost(tester);
      await tester.tap(find.text('Open Shortcuts'));
      await tester.pumpAndSettle();

      expect(find.text('Keyboard Shortcuts'), findsOneWidget);
      expect(find.text('Playback'), findsOneWidget);
      expect(find.text('Navigation & Modes'), findsOneWidget);
      expect(find.text('Global System Hotkeys'), findsOneWidget);
      expect(find.text('Open Command Palette'), findsOneWidget);
      expect(find.text('Customize'), findsOneWidget);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.text('Keyboard Shortcuts'), findsNothing);
    },
  );
}
