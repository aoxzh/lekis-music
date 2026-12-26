// Now Playing layout guards (Fold5 inner screen, ~829×690 dp landscape):
// * lyrics / queue toggles exist once, in the row under the transport
//   (Apple Music style), not in the top bar;
// * the library actions stay on the title line (no five inline stars);
// * the title has a tappable “artist · album” line (links to both pages);
// * the queue toggle carries no count badge;
// * the only swipe-down hint is the leading chevron (no centred grabber);
// * the controls column is capped and vertically centred against the cover;
// * an open lyrics pane without lyrics shows its centred empty state;
// * covers without artwork tint the page from the placeholder colours.

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart';
import 'package:lekis/src/features/now_playing/now_playing_artwork.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 7,
    durationMs: 60000,
    queueLength: 1,
    queueIndex: 0,
  );
}

class _FakePosition extends PositionController {
  @override
  int build() => 0;
}

/// Video is off by default; this test enables it without touching the core.
class _Settings extends SettingNotifier {
  _Settings(super.key);

  @override
  Future<String?> build() async => key == SettingKeys.video ? 'true' : null;
}

TrackDto _track({
  String uid = 'track-7',
  String title = 'Lekis Stage Preview',
  List<String> artists = const ['月兔'],
  String? qualityBadge,
  int? rating,
}) => TrackDto(
  id: 7,
  uid: uid,
  title: title,
  artists: artists,
  albumId: 3,
  albumTitle: '夜航',
  durationMs: BigInt.from(60000),
  genres: const [],
  qualityBadge: qualityBadge,
  loved: false,
  rating: rating,
  playCount: 0,
  isLocal: false,
);

ProviderContainer _container({
  NowPlayingPane pane = NowPlayingPane.cover,
  LyricsDto? lyrics,
  TrackDto? track,
  Map<String, int> artistIds = const {},
  List<String>? lookups,
}) {
  final container = ProviderContainer(
    overrides: [
      // Classic cover layout (the app default is the CD player).
      nowPlayingStyleProvider.overrideWith(_CoverStyle.new),
      coreEventSourceProvider.overrideWithValue(const Stream.empty()),
      playbackProvider.overrideWith(_FakePlayback.new),
      positionProvider.overrideWith(_FakePosition.new),
      currentTrackProvider.overrideWith((ref) async => track ?? _track()),
      artistIdForNameProvider.overrideWith((ref, name) async {
        lookups?.add(name);
        return artistIds[name];
      }),
      artistProvider.overrideWith(
        (ref, id) async => ArtistDto(
          id: id,
          name: artistIds.keys.firstWhere((name) => artistIds[name] == id),
          aliases: const [],
        ),
      ),
      artistAlbumsProvider.overrideWith((ref, id) async => []),
      artistTracksProvider.overrideWith((ref, id) async => []),
      currentArtworkProvider.overrideWith((ref) async => null),
      settingProvider.overrideWith2((key) => _Settings(key)),
      downloadStateProvider.overrideWith((ref, id) => null),
      downloadProgressProvider.overrideWith((ref, id) => null),
      lyricsProvider.overrideWith(
        (ref, id) async => lyrics == null ? null : ParsedLyrics.parse(lyrics),
      ),
    ],
  );
  container.read(nowPlayingPaneProvider.notifier).set(pane);
  return container;
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container, {
  Size size = const Size(829, 690),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: lekisDarkTheme(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: const NowPlayingPage(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('compact title wraps across the full artist and actions row', (
    tester,
  ) async {
    final track = _track(title: '月光落在海面上的时候' * 5);
    final container = _container(track: track);
    addTearDown(container.dispose);
    await _pump(tester, container, size: const Size(320, 568));

    final title = find.byKey(const ValueKey('now-playing.title'));
    final paragraph = tester.renderObject<RenderParagraph>(title);
    expect(paragraph.maxLines, 2);
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: track.title.length),
    );
    expect(boxes.map((box) => box.top).toSet(), hasLength(2));
    final titleRect = tester.getRect(title);
    final artist = tester.getRect(find.text('月兔'));
    final more = tester.getRect(find.byKey(const ValueKey('now-playing.more')));
    expect(titleRect.left, closeTo(artist.left, 1));
    expect(titleRect.right, closeTo(more.right, 1));
    expect(titleRect.bottom, lessThanOrEqualTo(more.top));
    expect(artist.center.dy, closeTo(more.center.dy, 1));
    expect(
      artist.center.dy,
      closeTo(tester.getCenter(find.byType(LovedButton)).dy, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('one artist opens directly using the whole credited name', (
    tester,
  ) async {
    const artist = '月兔 / 夜航';
    final lookups = <String>[];
    final container = _container(
      track: _track(artists: ['', ' $artist ', artist]),
      artistIds: {artist: 19},
      lookups: lookups,
    );
    addTearDown(container.dispose);
    await _pump(tester, container, size: const Size(375, 667));

    await tester.tap(find.text(artist));
    await tester.pumpAndSettle();
    expect(lookups, [artist]);
    expect(
      tester.widget<ArtistDetailPage>(find.byType(ArtistDetailPage)).artistId,
      19,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('artist credit and menu let the listener choose a collaborator', (
    tester,
  ) async {
    final lookups = <String>[];
    final container = _container(
      track: _track(artists: const ['月兔', '星海']),
      artistIds: {'月兔': 19, '星海': 23},
      lookups: lookups,
    );
    addTearDown(container.dispose);
    await _pump(tester, container, size: const Size(375, 667));

    await tester.tap(find.text('月兔 / 星海'));
    await tester.pumpAndSettle();
    expect(find.text('月兔'), findsOneWidget);
    expect(find.text('星海'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(lookups, isEmpty);
    await tester.tap(find.byKey(const ValueKey('now-playing.more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看艺人'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('星海'));
    await tester.pumpAndSettle();
    expect(lookups, ['星海']);
    expect(
      tester.widget<ArtistDetailPage>(find.byType(ArtistDetailPage)).artistId,
      23,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bilibili track opens its official video from Now Playing', (
    tester,
  ) async {
    const channel = MethodChannel('dev.lekis/video');
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final container = _container(
      track: _track(uid: 'plugin:dev.mygo.bilibili:BV1GJ411x7h7'),
    );
    addTearDown(container.dispose);
    await _pump(tester, container);
    await tester.tap(find.byKey(const ValueKey('now-playing.more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.ondemand_video_rounded));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, {
      'url': 'https://player.bilibili.com/player.html?bvid=BV1GJ411x7h7&p=1',
    });
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('cover | controls: single toggles, compact actions, subtitle', (
    tester,
  ) async {
    final container = _container();
    addTearDown(container.dispose);
    await _pump(tester, container);

    // Lyrics / queue exist once, in the bottom row under the transport.
    expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
    expect(find.byIcon(Icons.queue_music_rounded), findsOneWidget);
    final transport = tester.getRect(find.byType(TransportControls));
    for (final key in const [
      NowPlayingActions.lyricsKey,
      NowPlayingActions.wallKey,
      NowPlayingActions.queueKey,
    ]) {
      final rect = tester.getRect(find.byKey(key));
      expect(rect.top, greaterThanOrEqualTo(transport.bottom));
      expect(
        find.descendant(
          of: find.byType(NowPlayingControls),
          matching: find.byKey(key),
        ),
        findsOneWidget,
      );
    }

    // At most one rating star, not five; on this narrow column rating lives
    // in the “more” menu next to download / add to playlist.
    expect(find.byIcon(Icons.star_border_rounded), findsNothing);
    expect(find.byKey(const ValueKey('now-playing.more')), findsOneWidget);

    // Actions sit on the title line.
    final title = tester.getRect(
      find.byKey(const ValueKey('now-playing.title')),
    );
    final actions = tester.getRect(
      find.byKey(const ValueKey('now-playing.library-actions')),
    );
    expect(actions.center.dy, closeTo(title.center.dy, title.height / 2));
    expect(actions.left, greaterThanOrEqualTo(title.right));

    // Artist · album line: two links, separated by “ · ”.
    final subtitle = find.byKey(const ValueKey('now-playing.subtitle'));
    expect(
      find.descendant(of: subtitle, matching: find.text('月兔')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: subtitle, matching: find.textContaining('夜航')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: subtitle, matching: find.byType(InkWell)),
      findsNWidgets(2),
    );

    // No count badge on the queue toggle (it read as a sticker on the cover).
    expect(
      find.descendant(
        of: find.byKey(NowPlayingActions.queueKey),
        matching: find.byType(Badge),
      ),
      findsNothing,
    );

    // One swipe-down hint only: the leading chevron. No centred grabber pill
    // (it duplicated the chevron and collided with Samsung's top-centre
    // multi-window handle).
    expect(
      find.byKey(const ValueKey('now-playing.top-bar.grabber')),
      findsNothing,
    );
    final close = tester.getRect(
      find.byKey(const ValueKey('now-playing.top-bar.close')),
    );
    expect(close.left, lessThan(829 / 4));

    // Controls: capped width, vertically centred against the cover.
    final controls = tester.getRect(find.byType(NowPlayingControls));
    expect(controls.width, lessThanOrEqualTo(nowPlayingControlsMaxWidth));
    final cover = tester.getRect(find.byType(NowPlayingArtwork));
    expect(controls.center.dy, closeTo(cover.center.dy, 1));

    await tester.tap(find.byKey(const ValueKey('now-playing.more')));
    await tester.pumpAndSettle();
    expect(find.text('评分'), findsOneWidget);
    expect(find.text('下载'), findsOneWidget);
    expect(find.text('添加到歌单'), findsOneWidget);
    // The lyrics editor lives here, not as a floating button over the lyrics.
    expect(find.text('编辑歌词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'wide portrait column hides empty star when unrated and shows pill when rated',
    (tester) async {
      final unrated = _container(track: _track(qualityBadge: 'FLAC 24/48'));
      addTearDown(unrated.dispose);
      await _pump(tester, unrated, size: const Size(700, 1000));

      // Unrated track does not duplicate the heart icon with an empty star.
      expect(find.byIcon(Icons.star_border_rounded), findsNothing);
      expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
      // Audio quality sits in its own outlined capsule badge, not inside subtitle.
      final badge = find.byKey(const ValueKey('now-playing.quality-badge'));
      expect(badge, findsOneWidget);
      expect(
        find.descendant(of: badge, matching: find.text('FLAC 24/48')),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(NowPlayingControls)).width,
        lessThanOrEqualTo(nowPlayingControlsMaxWidth),
      );
      expect(tester.takeException(), isNull);

      final rated = _container(track: _track(rating: 4));
      addTearDown(rated.dispose);
      await _pump(tester, rated, size: const Size(700, 1000));

      // Rated track displays its unambiguous ★ 4 indicator inline.
      expect(find.byKey(const ValueKey('now-playing.rating')), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('lyrics pane without lyrics shows a centred empty state', (
    tester,
  ) async {
    final container = _container(pane: NowPlayingPane.lyrics);
    addTearDown(container.dispose);
    await _pump(tester, container);

    // Toggles still appear once with lyrics open.
    expect(find.byIcon(Icons.lyrics_rounded), findsOneWidget);
    expect(find.byIcon(Icons.queue_music_rounded), findsOneWidget);

    final empty = find.text('暂无歌词');
    expect(empty, findsOneWidget);
    // Right-hand pane: horizontally in its middle (the split is at 45%).
    final center = tester.getCenter(empty);
    final paneLeft = 829 * 0.45;
    expect(center.dx, closeTo(paneLeft + (829 - paneLeft) / 2, 1));
    expect(tester.takeException(), isNull);
  });

  // Known issue from 0.1.0-alpha.1: with this track paused the lyrics pane
  // came up blank. Paused (the fixture state) must still show the lines.
  testWidgets('lyrics pane shows synced lines while paused', (tester) async {
    final container = _container(
      pane: NowPlayingPane.lyrics,
      lyrics: const LyricsDto(
        format: LyricsFormatDto.lrc,
        content: '[00:00.00]第一行歌词\n[00:05.00]第二行歌词\n[00:10.00]第三行歌词',
        source: 'test',
        offsetMs: 0,
        confidence: 1,
      ),
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('暂无歌词'), findsNothing);
    expect(find.text('第一行歌词'), findsWidgets);
    expect(find.text('第二行歌词'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('missing artwork tints from the placeholder colours', () async {
    final container = _container();
    addTearDown(container.dispose);
    await container.read(currentTrackProvider.future);
    await container.read(currentArtworkProvider.future);

    final palette = container.read(nowPlayingPaletteProvider(Brightness.dark));
    expect(palette, isNotNull);
    final (start, _) = placeholderGradientColors(
      container.read(currentTrackProvider).requireValue!.id.hashCode,
      Brightness.dark,
    );
    expect(palette!.primary, start.toARGB32() & 0xFFFFFF);

    final tint = NowPlayingTint.resolve(palette, lekisDarkTheme().colorScheme);
    // Same hue family as the placeholder, not the brand accent.
    expect(
      HSLColor.fromColor(tint.primary).hue,
      closeTo(HSLColor.fromColor(start).hue, 1),
    );
  });
}

class _CoverStyle extends NowPlayingStyleNotifier {
  @override
  NowPlayingStyle build() => NowPlayingStyle.cover;
}
