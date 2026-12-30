import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart'
    show LovedButton;
import 'package:lekis/src/features/now_playing/now_playing_library_actions.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _StaticSetting extends SettingNotifier {
  _StaticSetting(super.key);

  @override
  Future<String?> build() async => null;
}

class _IdlePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState();
}

Widget _wrapActions(TrackDto track) => ProviderScope(
  overrides: [
    currentTrackProvider.overrideWith((ref) async => track),
    playbackProvider.overrideWith(_IdlePlayback.new),
    settingProvider.overrideWith2(_StaticSetting.new),
    downloadStateProvider(track.id).overrideWithValue(null),
  ],
  child: LekisLocale(
    locale: const Locale('en'),
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: lekisDarkTheme(),
      home: const Scaffold(body: Center(child: NowPlayingLibraryActions())),
    ),
  ),
);

void main() {
  test(
    'track ID classification helpers distinguish library/radio/ephemeral',
    () {
      const radioId = -7;
      const podcastId = -(podcastEpisodeTrackOffset + 3);
      const copyId = -(connectMediaTrackOffset + 1);

      expect(isLibraryTrackId(1), isTrue);
      expect(isLibraryTrackId(0), isFalse);
      expect(isLibraryTrackId(radioId), isFalse);
      expect(isLibraryTrackId(podcastId), isFalse);
      expect(isLibraryTrackId(copyId), isFalse);

      expect(isRadioTrackId(radioId), isTrue);
      expect(isRadioTrackId(1), isFalse);
      expect(isRadioTrackId(podcastId), isFalse);
      expect(isRadioTrackId(copyId), isFalse);

      expect(canLoveTrackId(1), isTrue);
      expect(canLoveTrackId(radioId), isTrue);
      expect(canLoveTrackId(podcastId), isFalse);
      expect(canLoveTrackId(copyId), isFalse);
    },
  );

  testWidgets(
    'NowPlayingLibraryActions hides unsupported library/love actions for playTrackCopy synthetic tracks',
    (tester) async {
      const copyId = -(connectMediaTrackOffset + 1);
      final copyTrack = TrackDto(
        id: copyId,
        uid: 'copy:42:1:NumberedAlbum/02.wav',
        title: '02',
        artists: const ['Music'],
        albumTitle: 'NumberedAlbum',
        durationMs: BigInt.from(180000),
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: false,
      );

      await tester.pumpWidget(_wrapActions(copyTrack));
      await tester.pumpAndSettle();

      // Ephemeral copy audition must not show a fake-red heart button.
      expect(find.byType(LovedButton), findsNothing);

      // Open the More menu and confirm library-only actions are absent.
      await tester.tap(find.byKey(const ValueKey('now-playing.more')));
      await tester.pumpAndSettle();

      expect(find.text('Add to Playlist'), findsNothing);
      expect(find.text('Rate'), findsNothing);
      expect(find.text('Download'), findsNothing);
      expect(find.text('Edit Lyrics'), findsNothing);
      expect(find.text('View Sources'), findsNothing);
      // Issue #34: ConnectMedia ephemeral tracks support read-only sidecar &
      // embedded lyrics without writing to SQLite library tables.
      expect(find.text('Share Lyrics Card'), findsOneWidget);
      expect(find.text('Copy Lyrics'), findsOneWidget);
      expect(find.text('Copy Track Info'), findsOneWidget);
      expect(find.text('Signal Path & Credits'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NowPlayingLibraryActions keeps LovedButton for radio stations while hiding library-only menu actions',
    (tester) async {
      const radioId = -7;
      final station = TrackDto(
        id: radioId,
        uid: 'radio:7',
        title: 'Late Night FM',
        artists: const ['Radio'],
        durationMs: BigInt.zero,
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: false,
      );

      await tester.pumpWidget(_wrapActions(station));
      await tester.pumpAndSettle();

      expect(find.byType(LovedButton), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('now-playing.more')));
      await tester.pumpAndSettle();

      expect(find.text('Add to Playlist'), findsNothing);
      expect(find.text('Edit Lyrics'), findsNothing);
      expect(find.text('Download'), findsNothing);
      expect(find.text('Share Lyrics Card'), findsNothing);
      expect(find.text('Copy Lyrics'), findsNothing);
      expect(find.text('Copy Track Info'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NowPlayingLibraryActions hides lyrics and library actions for podcast episode tracks',
    (tester) async {
      const podcastId = -(podcastEpisodeTrackOffset + 3);
      final episode = TrackDto(
        id: podcastId,
        uid: 'podcast:3',
        title: 'Episode 3',
        artists: const ['Show'],
        durationMs: BigInt.from(1800000),
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: false,
      );

      await tester.pumpWidget(_wrapActions(episode));
      await tester.pumpAndSettle();

      expect(find.byType(LovedButton), findsNothing);

      await tester.tap(find.byKey(const ValueKey('now-playing.more')));
      await tester.pumpAndSettle();

      expect(find.text('Add to Playlist'), findsNothing);
      expect(find.text('Edit Lyrics'), findsNothing);
      expect(find.text('Share Lyrics Card'), findsNothing);
      expect(find.text('Copy Lyrics'), findsNothing);
      expect(find.text('Copy Track Info'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NowPlayingLibraryActions retains full library menu actions for persisted library tracks',
    (tester) async {
      tester.view.physicalSize = const Size(960, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final track = TrackDto(
        id: 1,
        uid: 'h:track-1',
        title: 'Midnight Signal',
        artists: const ['Luna Echo'],
        durationMs: BigInt.from(180000),
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: true,
      );

      await tester.pumpWidget(_wrapActions(track));
      await tester.pumpAndSettle();

      expect(find.byType(LovedButton), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('now-playing.more')));
      await tester.pumpAndSettle();

      expect(find.text('Add to Playlist'), findsOneWidget);
      expect(find.text('Edit Lyrics'), findsOneWidget);
      expect(find.text('View Sources'), findsOneWidget);
      expect(find.text('Share Lyrics Card'), findsOneWidget);
      expect(find.text('Copy Track Info'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
