import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/cd_player/cd_disc_widget.dart';
import 'package:lekis/src/features/now_playing/cd_player/cd_player_theme.dart';
import 'package:lekis/src/features/now_playing/lyrics_classic.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_stage_settings.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 21,
    durationMs: 215000,
    queueLength: 4,
    queueIndex: 1,
    volume: 0.65,
  );
}

class _FakePosition extends PositionController {
  @override
  int build() => 48000;
}

class _FixedStyle extends NowPlayingStyleNotifier {
  _FixedStyle(this.initial);

  final NowPlayingStyle initial;
  NowPlayingStyle _prev = NowPlayingStyle.cover;

  @override
  NowPlayingStyle build() {
    if (!initial.isFullDeck) _prev = initial;
    return initial;
  }

  @override
  Future<void> set(NowPlayingStyle value) async {
    if (!value.isFullDeck) {
      _prev = value;
    } else if (!state.isFullDeck) {
      _prev = state;
    }
    state = value;
  }

  @override
  Future<void> enterCdPlayer() => set(NowPlayingStyle.cdPlayer);

  @override
  Future<void> exitFullDeck() => set(_prev);
}

class _FixedBool extends WalkmanBoolSettingNotifier {
  _FixedBool(bool initial) : super(settingKey: 'test', defaultValue: initial);

  @override
  Future<void> set(bool value) async => state = value;
}

class _StaticSetting extends SettingNotifier {
  _StaticSetting(super.key, this._values);
  final Map<String, String?> _values;

  @override
  Future<String?> build() async => _values[key];
}

class _RecordingPlayerActions extends PlayerActions {
  _RecordingPlayerActions(super.ref);

  int playPauseCalls = 0;
  int previousCalls = 0;
  int nextCalls = 0;
  final List<int> seekCalls = [];

  @override
  void playPause() => playPauseCalls++;

  @override
  void previous() => previousCalls++;

  @override
  void next() => nextCalls++;

  @override
  void seek(int positionMs) => seekCalls.add(positionMs);
}

ParsedLyrics _mandopopSyncedLyrics({int offsetMs = 0}) => ParsedLyrics.parse(
  LyricsDto(
    format: LyricsFormatDto.lrc,
    content:
        '[00:10.00]我問為什麼那女孩傳簡訊給我\n'
        '[00:20.00]而你為什麼不解釋 低著頭沉默?\n'
        '[00:30.00]我該相信你很愛我 不願意敷衍我\n'
        '[00:45.00]還是明白你已不想挽回什麼?\n'
        '[00:55.00]想問為什麼我不再是你的快樂\n'
        '[01:05.00]可是為什麼 卻苦笑說我都懂了?\n'
        '[01:15.00]自尊常常將人拖著 把愛都走曲折\n'
        '[01:25.00]假裝了解是怕真相太赤裸裸 狼狽比失去難受',
    source: 'embedded',
    offsetMs: offsetMs,
    confidence: 1,
  ),
);

ParsedLyrics _bilingualKaraokeLyrics() => ParsedLyrics.parse(
  const LyricsDto(
    format: LyricsFormatDto.enhancedLrc,
    content:
        '[00:45.00]<00:45.00>Night <00:47.00>drive <00:49.00>lights\n'
        '[00:45.00]夜色行车灯影\n'
        '[00:55.00]<00:55.00>Warm <00:57.00>walnut <00:59.00>desk',
    source: 'embedded',
    offsetMs: 0,
    confidence: 1,
  ),
);

ParsedLyrics _plainUnsyncedLyrics() => ParsedLyrics.parse(
  const LyricsDto(
    format: LyricsFormatDto.plain,
    content: 'First liner note line\nSecond liner note line',
    source: 'manual',
    offsetMs: 0,
    confidence: 1,
  ),
);

double _contrastRatio(Color fg, Color bg) {
  final opaqueFg = Color.alphaBlend(fg, bg);
  final l1 = opaqueFg.computeLuminance();
  final l2 = bg.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

final _sampleTrack = TrackDto(
  id: 21,
  uid: 'cd-test-21',
  title: 'Night Drive',
  artists: const ['Moon Quartet'],
  albumId: 9,
  albumTitle: 'Sessions 1701',
  durationMs: BigInt.from(215000),
  genres: const [],
  loved: false,
  playCount: 2,
  isLocal: true,
);

ProviderContainer _cdContainer({
  NowPlayingStyle style = NowPlayingStyle.cdPlayer,
  FutureOr<ParsedLyrics?> Function(Ref, int)? lyricsBuilder,
  Map<String, String?> settings = const {},
  void Function(_RecordingPlayerActions)? onActions,
}) => ProviderContainer(
  overrides: [
    coreEventSourceProvider.overrideWithValue(const Stream.empty()),
    playbackProvider.overrideWith(_FakePlayback.new),
    positionProvider.overrideWith(_FakePosition.new),
    currentTrackProvider.overrideWith((ref) async => _sampleTrack),
    currentArtworkProvider.overrideWith((ref) async => null),
    lyricsProvider.overrideWith(lyricsBuilder ?? (ref, id) async => null),
    lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
    settingProvider.overrideWith2((k) => _StaticSetting(k, settings)),
    nowPlayingStyleProvider.overrideWith(() => _FixedStyle(style)),
    walkmanKeySoundsProvider.overrideWith(() => _FixedBool(false)),
    walkmanHapticsProvider.overrideWith(() => _FixedBool(false)),
    if (onActions != null)
      playerActionsProvider.overrideWith((ref) {
        final actions = _RecordingPlayerActions(ref);
        onActions(actions);
        return actions;
      }),
  ],
);

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _host({
  Key? key,
  required ProviderContainer container,
  required Size size,
  bool disableAnimations = true,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return UncontrolledProviderScope(
    key: key,
    container: container,
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          disableAnimations: disableAnimations,
          textScaler: textScaler,
        ),
        child: const NowPlayingPage(),
      ),
    ),
  );
}

void main() {
  group('NowPlayingStyle.cdPlayer', () {
    test('round-trips storage value, reports isFullDeck, and migrates legacy vinyl', () {
      expect(
        NowPlayingStyle.fromStorage(NowPlayingStyle.cdPlayer.storageValue),
        NowPlayingStyle.cdPlayer,
      );
      expect(NowPlayingStyle.cdPlayer.storageValue, 'cd_player');
      expect(NowPlayingStyle.cdPlayer.isFullDeck, isTrue);
      expect(NowPlayingStyle.cover.isFullDeck, isFalse);
      // Unknown / legacy values (e.g. 'vinyl') fall back to the CD player default.
      expect(NowPlayingStyle.fromStorage('vinyl'), NowPlayingStyle.cdPlayer);
      expect(NowPlayingStyle.fromStorage(null), NowPlayingStyle.cdPlayer);
    });

    test('CD player is the default Now Playing style', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(nowPlayingStyleProvider), NowPlayingStyle.cdPlayer);
    });

    test('open acrylic lid stays compact and resolution-independent across heights', () {
      for (final height in const [240.0, 380.0, 560.0, 900.0]) {
        final matrix = CdAcrylicLid.lidTransformFor(
          angleRad: CdAcrylicLid.openAngleRad,
          height: height,
        );
        // Project the lid's front edge corners (x = ±width/2, y = height, z = 0)
        // in topCenter pivot coordinates.
        final halfW = height * 0.95 / 2;
        final v = matrix.storage;
        // Column-major 4x4: x' = v[0]*x, y' = v[5]*y, w = v[7]*y + v[15]
        final projectedY = (v[5] * height) / (v[7] * height + v[15]);
        final projectedHalfW = (v[0] * halfW) / (v[7] * height + v[15]);

        // Open lid rises ~10% of chassis height above rear hinges (never huge).
        expect(-projectedY / height, inInclusiveRange(0.07, 0.13));
        // Perspective flare stays subtle (< 8% wider than chassis, never exploding).
        expect(projectedHalfW / halfW, inInclusiveRange(1.01, 1.08));
      }
    });

    testWidgets(
      'switches one-tap from standard Now Playing into CD Player and back',
      (tester) async {
        final container = _cdContainer(style: NowPlayingStyle.cassette);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _host(container: container, size: const Size(390, 844)),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('now-playing.top-bar.style')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('now-playing.top-bar.style')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('now-playing.style-menu.cdPlayer')),
        );
        await tester.pumpAndSettle();

        expect(
          container.read(nowPlayingStyleProvider),
          NowPlayingStyle.cdPlayer,
        );
        expect(find.byKey(const ValueKey('cd-player.view')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('cd-player.key.play')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('cd-player.volume')), findsOneWidget);
        expect(find.byKey(const ValueKey('cd-player.lcd')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('cd-player.progress')),
          findsOneWidget,
        );

        // 交互测试：点击 LCD 切换剩余时间、切换桌面材质、直接点掀开盖缘合盖并再点亚克力盖掀开
        await tester.tap(find.byKey(const ValueKey('cd-player.lcd')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cd-player.toggle-desk')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('cd-player.lid.open-edge')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('cd-player.lid.open-edge')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('cd-player.lid.open-edge')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('cd-player.lid')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('cd-player.lid.open-edge')),
          findsOneWidget,
        );

        // 一键退出回原磁带样式
        await tester.tap(find.byKey(const ValueKey('cd-player.exit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          container.read(nowPlayingStyleProvider),
          NowPlayingStyle.cassette,
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final viewport in const [
      Size(320, 640),
      Size(390, 844),
      Size(640, 320),
      Size(640, 360),
      Size(844, 390),
      Size(1024, 600),
      Size(1280, 820),
    ]) {
      testWidgets(
        'renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} without overflow',
        (tester) async {
          final container = _cdContainer();
          addTearDown(container.dispose);

          await tester.pumpWidget(_host(container: container, size: viewport));
          await tester.pump();

          expect(find.byKey(const ValueKey('cd-player.view')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final viewport in const [Size(390, 844), Size(844, 360)]) {
      testWidgets(
        'refined cassette style renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          final container = _cdContainer(style: NowPlayingStyle.cassette);
          addTearDown(container.dispose);

          await tester.pumpWidget(_host(container: container, size: viewport));
          await tester.pump();

          expect(
            find.byKey(const ValueKey('now-playing.style.cassette')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    group('CD Player open-air lyrics experience', () {
      testWidgets(
        'narrow lyrics mode transitions cleanly to mini-CD header, mini-LCD, full-width progress & transport controls, and flips back on header tap',
        (tester) async {
          _setViewport(tester, const Size(420, 760));
          late _RecordingPlayerActions actions;
          final container = _cdContainer(
            lyricsBuilder: (ref, id) async => _mandopopSyncedLyrics(),
            onActions: (a) => actions = a,
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _host(container: container, size: const Size(420, 760)),
          );
          await tester.pumpAndSettle();

          // Deck mode initially: physical M-701 keys + lid toggle visible.
          expect(
            find.byKey(const ValueKey('cd-player.key.play')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.toggle-lid')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.stage')),
            findsNothing,
          );

          // Open lyrics via bottom-right coin.
          await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
          await tester.pumpAndSettle();

          // Borderless full-bleed stage replaces physical chassis (no muddy peek-through).
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.stage')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.veil-full')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.key.play')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('cd-player.toggle-lid')),
            findsNothing,
          );

          // Mini-CD badge, mini-LCD time toggle, preserved progress key, and transport controls.
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.mini-disc')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.mini-lcd')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.progress')),
            findsOneWidget,
          );
          expect(find.text('00:48'), findsWidgets);

          // Tapping mini-LCD toggles elapsed -> remaining (-02:47).
          await tester.tap(
            find.byKey(const ValueKey('cd-player.lyrics.mini-lcd')),
          );
          await tester.pump();
          expect(find.text('-02:47'), findsOneWidget);

          // Transport buttons drive playback actions cleanly.
          await tester.tap(find.byKey(const ValueKey('cd-player.lyrics.prev')));
          await tester.tap(find.byKey(const ValueKey('cd-player.lyrics.play')));
          await tester.tap(find.byKey(const ValueKey('cd-player.lyrics.next')));
          await tester.pump();
          expect(actions.previousCalls, 1);
          expect(actions.playPauseCalls, 1);
          expect(actions.nextCalls, 1);

          // Tapping top mini-CD header intuitively returns to the M-701 deck.
          await tester.tap(
            find.byKey(const ValueKey('cd-player.lyrics.back-to-deck')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('cd-player.key.play')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.toggle-lid')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.stage')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'cdLiner typography uses w700 active vs w500 inactive, prevents 15-char CJK orphan wraps at 420px, and avoids stuck hover pills on stationary cursor',
        (tester) async {
          tester.view.physicalSize = const Size(420, 760);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = _cdContainer(
            lyricsBuilder: (ref, id) async => _mandopopSyncedLyrics(),
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _host(container: container, size: const Size(420, 760)),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
          await tester.pumpAndSettle();

          // Genuine typographic weight hierarchy (active w700 vs inactive w500).
          final activeText = tester.widget<Text>(find.text('還是明白你已不想挽回什麼?'));
          final inactiveText = tester.widget<Text>(find.text('我問為什麼那女孩傳簡訊給我'));
          expect(activeText.style?.fontWeight, FontWeight.w700);
          expect(inactiveText.style?.fontWeight, FontWeight.w500);
          expect(activeText.style!.color!.a, closeTo(0.98, 0.02));
          expect(inactiveText.style!.color!.a, lessThan(0.45));

          // 15-char CJK lines from the reference screenshot fit on a single line
          // at 420px without breaking into single-character orphans (我 / 折).
          final line2Size = tester.getSize(find.text('我該相信你很愛我 不願意敷衍我'));
          final line6Size = tester.getSize(find.text('自尊常常將人拖著 把愛都走曲折'));
          final singleLineHeight = tester
              .getSize(find.text('我問為什麼那女孩傳簡訊給我'))
              .height;
          expect(line2Size.height, closeTo(singleLineHeight, 2.0));
          expect(line6Size.height, closeTo(singleLineHeight, 2.0));

          // Stationary cursor enter on line 0 does NOT stick a grey pill box.
          final line0 = find.byKey(const ValueKey('lyrics.line-0'));
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          final center0 = tester.getCenter(line0);
          await mouse.addPointer(location: center0);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          BoxDecoration decoOfLine0() =>
              tester.widget<AnimatedContainer>(line0).decoration!
                  as BoxDecoration;
          expect(decoOfLine0().color, Colors.transparent);

          // Deliberate pointer movement arms a restrained subtle hover highlight
          // that stays visibly below the active line's brightness.
          await mouse.moveTo(center0 + const Offset(12, 0));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          expect(decoOfLine0().color!.a, greaterThan(0.03));
          expect(decoOfLine0().color!.a, lessThanOrEqualTo(0.06));
          final hoveredText = tester.widget<Text>(find.text('我問為什麼那女孩傳簡訊給我'));
          expect(hoveredText.style!.color!.a, closeTo(0.78, 0.03));
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'wide desktop renders M-701 deck beside open-air borderless lyrics and reveals tabular hover timestamp',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 820);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = _cdContainer(
            lyricsBuilder: (ref, id) async => _mandopopSyncedLyrics(),
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _host(container: container, size: const Size(1280, 820)),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
          await tester.pumpAndSettle();

          // Both physical deck and open-air side lyrics pane are visible.
          expect(
            find.byKey(const ValueKey('cd-player.key.play')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.toggle-lid')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.side-pane')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.veil-side')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('cd-player.lyrics.mini-disc')),
            findsNothing,
          );

          // Deliberate hover on wide lyrics pane shows non-overlapping timestamp.
          final line0 = find.byKey(const ValueKey('lyrics.line-0'));
          final center0 = tester.getCenter(line0);
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: center0);
          await tester.pump();
          await mouse.moveTo(center0 + const Offset(10, 0));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          final ts = find.byKey(const ValueKey('lyrics.line-timestamp-0'));
          expect(ts, findsOneWidget);
          expect(tester.widget<Text>(ts).data, '00:10');
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'maintains WCAG AA contrast on both darkWalnut and warmOak desks including lyrics toolbar controls',
        (tester) async {
          _setViewport(tester, const Size(420, 760));
          final container = _cdContainer(
            lyricsBuilder: (ref, id) async =>
                _mandopopSyncedLyrics(offsetMs: 500),
            settings: const {
              SettingKeys.lyricsOffsetBar: 'true',
              SettingKeys.lyricsSourceBadge: 'true',
              SettingKeys.lyricsSingButton: 'true',
              SettingKeys.lyricsShareButton: 'true',
            },
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _host(container: container, size: const Size(420, 760)),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
          await tester.pumpAndSettle();

          void verifyPaletteContrast(CdPlayerPalette palette, String label) {
            final backdrop = Color.alphaBlend(
              palette.lyricsVeilCenter,
              palette.deskBase,
            );
            final active = tester.widget<Text>(find.text('還是明白你已不想挽回什麼?'));
            expect(
              _contrastRatio(active.style!.color!, backdrop),
              greaterThanOrEqualTo(4.5),
              reason: 'Active lyric contrast failed on $label',
            );

            final toggleSurface = tester.widget<Material>(
              find.byKey(const ValueKey('lyrics.offset-toggle-surface')),
            );
            final toggleText = tester.widget<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('lyrics.offset-toggle')),
                matching: find.byType(Text),
              ),
            );
            final toggleBg = Color.alphaBlend(
              toggleSurface.color!,
              palette.lyricsScene,
            );
            expect(
              _contrastRatio(toggleText.style!.color!, toggleBg),
              greaterThanOrEqualTo(4.5),
              reason: 'Offset toggle contrast failed on $label',
            );

            final barSurface = tester.widget<Material>(
              find.byKey(const ValueKey('lyrics.offset-bar')),
            );
            final barText = tester.widget<Text>(
              find.byKey(const ValueKey('lyrics.offset-value')),
            );
            final barBg = Color.alphaBlend(
              barSurface.color!,
              palette.lyricsScene,
            );
            expect(
              _contrastRatio(barText.style!.color!, barBg),
              greaterThanOrEqualTo(4.5),
              reason: 'Offset bar value contrast failed on $label',
            );

            // Toolbar must sit strictly between top mini-header and bottom progress bar.
            final headerBottom = tester
                .getRect(
                  find.byKey(const ValueKey('cd-player.lyrics.mini-lcd')),
                )
                .bottom;
            final progressTop = tester
                .getRect(find.byKey(const ValueKey('cd-player.progress')))
                .top;
            final barRect = tester.getRect(
              find.byKey(const ValueKey('lyrics.offset-bar')),
            );
            expect(barRect.top, greaterThanOrEqualTo(headerBottom));
            expect(barRect.bottom, lessThanOrEqualTo(progressTop));
          }

          // Default dark theme starts on darkWalnut.
          verifyPaletteContrast(CdPlayerPalette.darkWalnut, 'darkWalnut');

          // Toggle to warmOak light desk and verify full WCAG AA contrast.
          await tester.tap(find.byKey(const ValueKey('cd-player.toggle-desk')));
          await tester.pumpAndSettle();
          verifyPaletteContrast(CdPlayerPalette.warmOak, 'warmOak');
          expect(tester.takeException(), isNull);
        },
      );

      for (final viewport in const [
        Size(320, 640),
        Size(390, 844),
        Size(420, 760),
        Size(640, 320),
        Size(640, 360),
        Size(844, 390),
        Size(1024, 600),
        Size(1280, 820),
      ]) {
        testWidgets(
          'lyrics view renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} without overflow',
          (tester) async {
            _setViewport(tester, viewport);
            final container = _cdContainer(
              lyricsBuilder: (ref, id) async => _mandopopSyncedLyrics(),
            );
            addTearDown(container.dispose);

            await tester.pumpWidget(
              _host(container: container, size: viewport),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('cd-player.coin.lyrics')),
            );
            await tester.pumpAndSettle();

            expect(find.byType(ClassicLyrics), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }

      testWidgets(
        'renders karaoke + translation cleanly at 200% text scale with zero idle ticks',
        (tester) async {
          _setViewport(tester, const Size(390, 844));
          final container = _cdContainer(
            lyricsBuilder: (ref, id) async => _bilingualKaraokeLyrics(),
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            _host(
              container: container,
              size: const Size(390, 844),
              textScaler: const TextScaler.linear(2.0),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
          await tester.pumpAndSettle();
          expect(find.text('夜色行车灯影'), findsOneWidget);
          expect(tester.binding.transientCallbackCount, 0);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('renders plain unsynced lyrics cleanly in CD lyrics mode', (
        tester,
      ) async {
        _setViewport(tester, const Size(390, 844));
        final container = _cdContainer(
          lyricsBuilder: (ref, id) async => _plainUnsyncedLyrics(),
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          _host(container: container, size: const Size(390, 844)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('plain')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('renders empty lyrics state cleanly in CD lyrics mode', (
        tester,
      ) async {
        _setViewport(tester, const Size(390, 844));
        final container = _cdContainer(lyricsBuilder: (ref, id) async => null);
        addTearDown(container.dispose);
        await tester.pumpWidget(
          _host(container: container, size: const Size(390, 844)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('empty')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('renders loading lyrics state cleanly in CD lyrics mode', (
        tester,
      ) async {
        _setViewport(tester, const Size(390, 844));
        final loadingCompleter = Completer<ParsedLyrics?>();
        final container = _cdContainer(
          lyricsBuilder: (ref, id) => loadingCompleter.future,
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          _host(container: container, size: const Size(390, 844)),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cd-player.coin.lyrics')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const ValueKey('loading')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  });
}
