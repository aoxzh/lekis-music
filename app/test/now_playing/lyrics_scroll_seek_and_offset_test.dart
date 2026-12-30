import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/lyrics_classic.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_stage_settings.dart';
import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 1,
    durationMs: 240000,
    queueLength: 1,
    queueIndex: 0,
  );
}

class _FakePosition extends PositionController {
  _FakePosition(this._initial);
  final int _initial;

  @override
  int build() => _initial;
}

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref);

  final List<int> seekCalls = [];

  @override
  void seek(int positionMs) {
    seekCalls.add(positionMs);
  }
}

class _StaticSetting extends SettingNotifier {
  _StaticSetting(super.key, this._values);
  final Map<String, String?> _values;

  @override
  Future<String?> build() async => _values[key];
}

ParsedLyrics _longSyncedLyrics({int offsetMs = 0}) {
  final buf = StringBuffer();
  for (var i = 0; i < 20; i++) {
    final sec = (i + 1) * 5;
    final mm = (sec ~/ 60).toString().padLeft(2, '0');
    final ss = (sec % 60).toString().padLeft(2, '0');
    buf.writeln('[$mm:$ss.00]Lyric line number ${i + 1}');
  }
  return ParsedLyrics.parse(
    LyricsDto(
      format: LyricsFormatDto.lrc,
      content: buf.toString(),
      source: 'embedded',
      offsetMs: offsetMs,
      confidence: 1,
    ),
  );
}

ParsedLyrics _plainLyrics() => ParsedLyrics.parse(
  const LyricsDto(
    format: LyricsFormatDto.plain,
    content: 'Plain line one\nPlain line two',
    source: 'manual',
    offsetMs: 0,
    confidence: 1,
  ),
);

void main() {
  group('formatLyricTimestamp', () {
    test('formats zero, negative, minute, and hour timestamps cleanly', () {
      expect(formatLyricTimestamp(-100), '00:00');
      expect(formatLyricTimestamp(0), '00:00');
      expect(formatLyricTimestamp(5300), '00:05');
      expect(formatLyricTimestamp(84000), '01:24');
      expect(formatLyricTimestamp(3725000), '1:02:05');
    });
  });

  group('ClassicLyrics Apple Music direct-seek & hover UX', () {
    testWidgets(
      'omits side scroll-seek bar and scrollbars, and seeks directly on line tap',
      (tester) async {
        tester.view.physicalSize = const Size(520, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late _FakePlayerActions fakeActions;
        final lyrics = _longSyncedLyrics();
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            playerActionsProvider.overrideWith((ref) {
              fakeActions = _FakePlayerActions(ref);
              return fakeActions;
            }),
            lyricsProvider.overrideWith((ref, id) async => lyrics),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2((k) => _StaticSetting(k, const {})),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: LyricsView(trackId: 1)),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Scrollbars are hidden on the classic lyrics viewport.
        expect(
          find.descendant(
            of: find.byType(ClassicLyrics),
            matching: find.byType(RawScrollbar),
          ),
          findsNothing,
        );

        // Manually drag the lyrics list up to inspect later lines.
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -320),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Legacy right-side scroll-seek overlay and hairline must never render.
        expect(
          find.byKey(const ValueKey('lyrics.scroll-seek-guide')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('lyrics.scroll-seek-button')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('lyrics.scroll-seek-timestamp')),
          findsNothing,
        );
        // Manual scrolling clears depth-of-field blur immediately for crisp reading.
        expect(find.byType(ImageFiltered), findsNothing);

        // Directly tapping a lyric line seeks to its exact timestamp.
        await tester.tap(find.text('Lyric line number 5'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(fakeActions.seekCalls, [25000]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'desktop hover highlights row with glass pill, shows non-overlapping trailing timestamp, and clears depth blur',
      (tester) async {
        tester.view.physicalSize = const Size(640, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final lyrics = _longSyncedLyrics();
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            lyricsProvider.overrideWith((ref, id) async => lyrics),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2((k) => _StaticSetting(k, const {})),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: LyricsView(trackId: 1)),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        // At rest (auto-following), inactive lines carry progressive depth blur.
        expect(find.byType(ImageFiltered), findsWidgets);
        expect(
          find.byKey(const ValueKey('lyrics.line-timestamp-2')),
          findsNothing,
        );

        // Hover over lyric line index 2 ("Lyric line number 3", 00:15).
        final lineFinder = find.byKey(const ValueKey('lyrics.line-2'));
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(lineFinder));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Hovered row shows its trailing tabular timestamp without overlapping text.
        final tsFinder = find.byKey(const ValueKey('lyrics.line-timestamp-2'));
        expect(tsFinder, findsOneWidget);
        expect(tester.widget<Text>(tsFinder).data, '00:15');
        final textRect = tester.getRect(find.text('Lyric line number 3'));
        final tsRect = tester.getRect(tsFinder);
        expect(tsRect.left, greaterThanOrEqualTo(textRect.right));

        // Hovering over the lyrics area smoothly clears depth blur to 0px.
        expect(find.byType(ImageFiltered), findsNothing);

        // Moving pointer outside the viewport hides the timestamp and restores blur.
        await gesture.moveTo(const Offset(1, 1));
        await gesture.removePointer();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tsFinder, findsNothing);

        // Wheel scroll pauses follow cleanly without any scroll-seek overlay and
        // resumes after the 3.5s idle timeout.
        final center = tester.getCenter(find.byType(ClassicLyrics));
        final wheel = TestPointer(2, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(wheel.hover(center));
        tester.binding.handlePointerEvent(wheel.scroll(const Offset(0, 220)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey('lyrics.scroll-seek-guide')),
          findsNothing,
        );
        await tester.pump(const Duration(milliseconds: 3600));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports 200% font scale and 200% lyrics scale without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(520, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final lyrics = _longSyncedLyrics();
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            lyricsProvider.overrideWith((ref, id) async => lyrics),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2(
              (k) =>
                  _StaticSetting(k, const {SettingKeys.lyricsFontScale: '2.0'}),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(520, 760),
                  textScaler: TextScaler.linear(2.0),
                  disableAnimations: true,
                ),
                child: Scaffold(body: LyricsView(trackId: 1)),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(ClassicLyrics), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('LyricsView instant ±0.5s offset toggle', () {
    testWidgets(
      'hides offset toggle, bar, sing, and share buttons by default when disabled',
      (tester) async {
        tester.view.physicalSize = const Size(480, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        for (final settingValues in [
          const <String, String?>{},
          const <String, String?>{SettingKeys.lyricsOffsetBar: 'false'},
        ]) {
          final container = ProviderContainer(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(() => _FakePosition(5000)),
              lyricsProvider.overrideWith(
                (ref, id) async => _longSyncedLyrics(),
              ),
              lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
              settingProvider.overrideWith2(
                (k) => _StaticSetting(k, settingValues),
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: LyricsView(trackId: 7)),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          expect(
            find.byKey(const ValueKey('lyrics.offset-toggle')),
            findsNothing,
          );
          expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsNothing);
          expect(
            find.byKey(const ValueKey('lyrics.sing-button')),
            findsNothing,
          );
          expect(find.byKey(const ValueKey('lyrics.share-card')), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'shows toggle and bar when lyricsOffsetBar is enabled and adjusts offset',
      (tester) async {
        tester.view.physicalSize = const Size(480, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final recordedOffsets = <(int, int)>[];
        var currentOffset = 0;

        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            lyricsProvider.overrideWith(
              (ref, id) async => _longSyncedLyrics(offsetMs: currentOffset),
            ),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2(
              (k) => _StaticSetting(k, {SettingKeys.lyricsOffsetBar: 'true'}),
            ),
            lyricsOffsetSetterProvider.overrideWithValue((
              trackId,
              offsetMs,
            ) async {
              recordedOffsets.add((trackId, offsetMs));
              currentOffset = offsetMs;
            }),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: LyricsView(trackId: 7)),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // When enabled in Appearance, both toggle pill and inline bar appear.
        expect(
          find.byKey(const ValueKey('lyrics.offset-toggle')),
          findsOneWidget,
        );
        expect(find.text('±0.5s'), findsOneWidget);
        expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsOneWidget);

        // Earlier (+500ms), then reset (0ms).
        await tester.tap(find.byKey(const ValueKey('lyrics.offset-earlier')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(recordedOffsets, [(7, 500)]);
        expect(find.text('+0.5s'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('lyrics.offset-reset')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(recordedOffsets, [(7, 500), (7, 0)]);

        // Later (-500ms).
        await tester.tap(find.byKey(const ValueKey('lyrics.offset-later')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(recordedOffsets.last, (7, -500));

        // Collapse and re-open via toggle pill.
        await tester.tap(find.byKey(const ValueKey('lyrics.offset-toggle')));
        await tester.pump();
        expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('lyrics.offset-toggle')));
        await tester.pump();
        expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'respects lyricsOffsetBar setting when enabled and hides toggle on plain lyrics',
      (tester) async {
        tester.view.physicalSize = const Size(480, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final syncedContainer = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            lyricsProvider.overrideWith((ref, id) async => _longSyncedLyrics()),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2(
              (k) => _StaticSetting(k, {SettingKeys.lyricsOffsetBar: 'true'}),
            ),
          ],
        );
        addTearDown(syncedContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: syncedContainer,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: LyricsView(trackId: 1)),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsOneWidget);

        // Plain (unsynced) lyrics omit both toggle and bar.
        final plainContainer = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            lyricsProvider.overrideWith((ref, id) async => _plainLyrics()),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2(
              (k) => _StaticSetting(k, {SettingKeys.lyricsOffsetBar: 'true'}),
            ),
          ],
        );
        addTearDown(plainContainer.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: plainContainer,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: LyricsView(trackId: 2)),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey('lyrics.offset-toggle')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'maintains WCAG AA contrast on dark and lekisOnMediaTheme for highlighted offset controls',
      (tester) async {
        tester.view.physicalSize = const Size(480, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        double contrastRatio(Color fg, Color bg) {
          final opaqueFg = Color.alphaBlend(fg, bg);
          final l1 = opaqueFg.computeLuminance();
          final l2 = bg.computeLuminance();
          final hi = l1 > l2 ? l1 : l2;
          final lo = l1 > l2 ? l2 : l1;
          return (hi + 0.05) / (lo + 0.05);
        }

        final themes = <(String, ThemeData, Color)>[
          ('dark', lekisDarkTheme(), lekisDarkTheme().colorScheme.surface),
          (
            'onMedia',
            lekisOnMediaTheme(
              scene: const Color(0xFF1A162B),
              foreground: Colors.white,
              accent: const Color(0xFFA799FF),
              onAccent: const Color(0xFF14121E),
            ),
            const Color(0xFF1A162B),
          ),
        ];

        for (final (label, theme, backdrop) in themes) {
          final container = ProviderContainer(
            overrides: [
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(() => _FakePosition(5000)),
              lyricsProvider.overrideWith(
                (ref, id) async => _longSyncedLyrics(offsetMs: 500),
              ),
              lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
              settingProvider.overrideWith2(
                (k) => _StaticSetting(k, {SettingKeys.lyricsOffsetBar: 'true'}),
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: theme,
                home: const Scaffold(body: LyricsView(trackId: 1)),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          final toggleSurface = tester.widget<Material>(
            find.byKey(const ValueKey('lyrics.offset-toggle-surface')),
          );
          final toggleText = tester.widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('lyrics.offset-toggle')),
              matching: find.byType(Text),
            ),
          );
          final toggleBg = Color.alphaBlend(toggleSurface.color!, backdrop);
          final toggleFg = toggleText.style!.color!;
          expect(
            contrastRatio(toggleFg, toggleBg),
            greaterThanOrEqualTo(4.5),
            reason: 'Offset toggle contrast failed on $label theme',
          );
          if (label == 'onMedia') {
            expect(
              toggleBg.computeLuminance(),
              lessThan(0.35),
              reason: 'On-media highlighted pill must not turn opaque white',
            );
          }

          final barSurface = tester.widget<Material>(
            find.byKey(const ValueKey('lyrics.offset-bar')),
          );
          final barText = tester.widget<Text>(
            find.byKey(const ValueKey('lyrics.offset-value')),
          );
          final barBg = Color.alphaBlend(barSurface.color!, backdrop);
          final barFg = barText.style!.color!;
          expect(
            contrastRatio(barFg, barBg),
            greaterThanOrEqualTo(4.5),
            reason: 'Offset bar non-zero label contrast failed on $label theme',
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'ephemeral ConnectMedia track renders embedded lyrics without DB-only offset or AI controls',
      (tester) async {
        tester.view.physicalSize = const Size(520, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const ephemeralId = -connectMediaTrackOffset - 1;
        final lyrics = _longSyncedLyrics();
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(() => _FakePosition(5000)),
            lyricsProvider.overrideWith((ref, id) async => lyrics),
            lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
            settingProvider.overrideWith2(
              (k) => _StaticSetting(k, {
                SettingKeys.lyricsOffsetBar: 'true',
                SettingKeys.lyricsTranslatorEnabled: 'true',
                SettingKeys.lyricsSourceBadge: 'true',
              }),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: LyricsView(trackId: ephemeralId)),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Lyric line number 1'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('lyrics.offset-toggle')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('lyrics.offset-bar')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
