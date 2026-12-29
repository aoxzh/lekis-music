// Widget and unit tests for the shareable lyrics poster card and sheet.

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show trackArtworkProvider;
import 'package:lekis/src/features/now_playing/lyrics_ai_translate.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_poster_card.dart';
import 'package:lekis/src/features/now_playing/lyrics_poster_sheet.dart';
import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

ParsedLyrics _sampleLyrics({bool synced = true, bool withTranslations = true}) {
  return ParsedLyrics(
    synced: synced,
    source: 'lrclib',
    format: synced ? LyricsFormatDto.lrc : LyricsFormatDto.plain,
    lines: [
      LyricLine(
        0,
        'Midnight rain taps softly on the window glass',
        translation: withTranslations ? '午夜细雨轻敲窗玻璃' : null,
      ),
      const LyricLine(2000, '   '), // instrumental / blank line
      LyricLine(
        4000,
        'Neon reflections drift across the empty street',
        translation: withTranslations ? '霓虹倒影掠过空荡街头' : null,
      ),
      LyricLine(
        8000,
        'Every distant echo carries your melody home',
        translation: withTranslations ? '远处回声把你的旋律带回家' : null,
      ),
      LyricLine(
        12000,
        'Hold the quiet rhythm until the morning breaks',
        translation: withTranslations ? '守住轻缓节拍直到破晓' : null,
      ),
      LyricLine(
        16000,
        'Footsteps fade into the silver dawn',
        translation: withTranslations ? '脚步声渐入银白晨曦' : null,
      ),
      LyricLine(
        20000,
        'One last chord lingers in the warm air',
        translation: withTranslations ? '最后一个和弦在暖风中萦绕' : null,
      ),
    ],
  );
}

final _samplePalette = PaletteDto(
  primary: 0x3A2E7A,
  secondary: 0x7A4E9C,
  onPrimary: 0xFFFFFF,
  gradient: Uint32List.fromList([0x3A2E7A, 0x523E8B, 0x7A4E9C, 0x221A4C]),
);

Widget _wrapSheet({
  required ParsedLyrics lyrics,
  int activeIndex = 2,
  Size size = const Size(960, 740),
  ArtworkDto? artwork,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [trackArtworkProvider.overrideWith((ref, id) async => artwork)],
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: true),
        child: Scaffold(
          body: LyricsPosterSheet(
            trackId: 42,
            title: 'Midnight Signal',
            artist: 'Luna Echo',
            lyrics: lyrics,
            activeIndex: activeIndex,
          ),
        ),
      ),
    ),
  );
}

void main() {
  test(
    'default selection picks active line plus next two, skipping blanks',
    () {
      final synced = _sampleLyrics(synced: true);
      // Line index 2 in synced.lines is candidate index 1 (since index 1 is blank).
      expect(lyricsPosterDefaultSelection(synced, 2), {1, 2, 3});

      final plain = _sampleLyrics(synced: false);
      expect(lyricsPosterDefaultSelection(plain, 4), {0, 1, 2});
    },
  );

  test('lyricsPosterQuote formats quote with optional translations', () {
    const lines = [
      LyricsPosterLine('First line', translation: '第一行'),
      LyricsPosterLine('Second line', translation: '第二行'),
    ];
    expect(
      lyricsPosterQuote(
        lines,
        title: 'Starlight',
        artist: 'Mika',
        includeTranslation: false,
      ),
      '“First line\nSecond line”\n— Starlight, Mika',
    );
    expect(
      lyricsPosterQuote(
        lines,
        title: 'Starlight',
        artist: 'Mika',
        includeTranslation: true,
      ),
      '“First line\n第一行\nSecond line\n第二行”\n— Starlight, Mika',
    );
  });

  testWidgets('line selection enforces 1-5 cap and updates preview', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrapSheet(lyrics: _sampleLyrics(), activeIndex: 0),
    );
    await tester.pumpAndSettle();

    // Default selects 3 lines (0, 1, 2).
    expect(find.text('3/5'), findsOneWidget);

    // Select 2 more lines → reaches 5/5 cap.
    await tester.tap(find.byKey(const ValueKey('lyrics-poster.line-3')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('lyrics-poster.line-4')));
    await tester.pump();
    expect(find.text('5/5'), findsOneWidget);

    // Attempting a 6th line stays at 5/5 and updates hint.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('lyrics-poster.line-5')),
      100,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('lyrics-poster.lines')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('lyrics-poster.line-5')));
    await tester.pump();
    expect(find.text('5/5'), findsOneWidget);

    // Deselecting down to 1 line works; deselecting the last line is prevented.
    for (final idx in [4, 3, 2, 1]) {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('lyrics-poster.line-$idx')),
        -100,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('lyrics-poster.lines')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.byKey(ValueKey('lyrics-poster.line-$idx')));
      await tester.pump();
    }
    expect(find.text('1/5'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lyrics-poster.line-0')));
    await tester.pump();
    expect(find.text('1/5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'switching all 4 themes and 2 aspects renders cleanly on desktop and mobile',
    (tester) async {
      for (final size in [const Size(960, 740), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _wrapSheet(lyrics: _sampleLyrics(withTranslations: true), size: size),
        );
        await tester.pumpAndSettle();

        for (final posterTheme in LyricsPosterTheme.values) {
          await tester.tap(
            find.byKey(ValueKey('lyrics-poster.theme.${posterTheme.name}')),
          );
          await tester.pump();
          final card = tester.widget<LyricsPosterCard>(
            find.byKey(const ValueKey('lyrics-poster.card')),
          );
          expect(card.theme, posterTheme);
          expect(tester.takeException(), isNull);
        }

        // Toggle aspect to Story (9:16) and back to Square (1:1).
        await tester.tap(find.byIcon(Icons.crop_portrait_rounded));
        await tester.pump();
        expect(
          tester
              .widget<LyricsPosterCard>(
                find.byKey(const ValueKey('lyrics-poster.card')),
              )
              .aspect,
          LyricsPosterAspect.story,
        );

        await tester.tap(find.byIcon(Icons.crop_square_rounded));
        await tester.pump();
        expect(
          tester
              .widget<LyricsPosterCard>(
                find.byKey(const ValueKey('lyrics-poster.card')),
              )
              .aspect,
          LyricsPosterAspect.square,
        );

        // Toggle translation switch off and back on.
        final translationToggle = find.byKey(
          const ValueKey('lyrics-poster.translation'),
        );
        expect(translationToggle, findsOneWidget);
        await tester.tap(translationToggle);
        await tester.pump();
        expect(
          tester
              .widget<LyricsPosterCard>(
                find.byKey(const ValueKey('lyrics-poster.card')),
              )
              .showTranslation,
          isFalse,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'LyricsPosterCard renders long lines across all combos without overflow',
    (tester) async {
      final longLines = [
        for (var i = 0; i < 5; i++)
          LyricsPosterLine(
            'This is a deliberately very long lyric line number $i that wraps across multiple lines on the card',
            translation: '这是一句很长的双语歌词翻译用于测试海报卡片排版不会溢出 $i',
          ),
      ];

      for (final theme in LyricsPosterTheme.values) {
        for (final aspect in LyricsPosterAspect.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: Center(
                  child: FittedBox(
                    child: LyricsPosterCard(
                      lines: longLines,
                      title: 'A Very Long Track Title That Ellipsizes Cleanly',
                      artist: 'Artist One / Artist Two / Featured Guest',
                      theme: theme,
                      aspect: aspect,
                      palette: _samplePalette,
                      showTranslation: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets('Copy Text writes formatted quote to clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    tester.view.physicalSize = const Size(960, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrapSheet(
        lyrics: _sampleLyrics(withTranslations: false),
        activeIndex: 0,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('lyrics-poster.copy')));
    await tester.pump();

    expect(copied, contains('Midnight rain taps softly on the window glass'));
    expect(copied, contains('— Midnight Signal, Luna Echo'));
    expect(find.byKey(const ValueKey('lyrics-poster.status')), findsOneWidget);
  });

  testWidgets(
    'LyricsView hides share card button by default and shows it only when enabled with lyrics',
    (tester) async {
      Future<void> mount(
        ParsedLyrics? lyrics, {
        Map<String, String?> settings = const {},
      }) async {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              lyricsProvider(1).overrideWith((ref) async => lyrics),
              lyricsPrefetchProvider.overrideWith((ref) {}),
              settingProvider.overrideWith2((k) => _StaticSetting(k, settings)),
              positionProvider.overrideWith(_ZeroPosition.new),
              playbackProvider.overrideWith(_IdlePlayback.new),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: LyricsView(trackId: 1)),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // Hidden by default even when lyrics exist.
      await mount(_sampleLyrics(synced: false));
      expect(find.byKey(const ValueKey('lyrics.share-card')), findsNothing);

      // Still hidden when enabled in Appearance if no lyrics exist.
      await mount(null, settings: {SettingKeys.lyricsShareButton: 'true'});
      expect(find.byKey(const ValueKey('lyrics.share-card')), findsNothing);

      // Visible when enabled in Appearance and lyrics exist.
      await mount(
        _sampleLyrics(synced: false),
        settings: {SettingKeys.lyricsShareButton: 'true'},
      );
      expect(find.byKey(const ValueKey('lyrics.share-card')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('LyricsView omits lyrics search action for synthetic track IDs', (
    tester,
  ) async {
    const syntheticId = -(connectMediaTrackOffset + 7);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lyricsProvider(syntheticId).overrideWith((ref) async => null),
          lyricsPrefetchProvider.overrideWith((ref) {}),
          settingProvider.overrideWith2((k) => _StaticSetting(k)),
          positionProvider.overrideWith(_ZeroPosition.new),
          playbackProvider.overrideWith(_IdlePlayback.new),
        ],
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: const Scaffold(body: LyricsView(trackId: syntheticId)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'openLyricsPoster merges active AI translation when opened from More menu',
    (tester) async {
      tester.view.physicalSize = const Size(960, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const original = ParsedLyrics(
        synced: true,
        source: 'lrclib',
        format: LyricsFormatDto.lrc,
        lines: [
          LyricLine(0, 'Hello midnight'),
          LyricLine(4000, 'Neon reflections'),
        ],
      );
      const aiDto = core.TrackLyricsTranslationDto(
        trackId: 1,
        targetLang: 'zh-CN',
        bilingual: true,
        backend: 'openai_compatible',
        model: 'hy-mt3-1.8b',
        translatedLrc:
            '[00:00.00]Hello midnight\n[00:00.00]你好午夜\n'
            '[00:04.00]Neon reflections\n[00:04.00]霓虹倒影',
        fromCache: true,
        alignedLines: 2,
        totalLines: 2,
      );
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lyricsProvider(1).overrideWith((ref) async => original),
            lyricsAiTranslationProvider(1).overrideWith((ref) async => aiDto),
            currentTrackProvider.overrideWith((ref) async => track),
            trackArtworkProvider(1).overrideWith((ref) async => null),
            settingProvider.overrideWith2(
              (k) => _StaticSetting(k, {
                SettingKeys.lyricsTranslatorEnabled: 'true',
                SettingKeys.lyricsTranslation: 'true',
              }),
            ),
            positionProvider.overrideWith(_ZeroPosition.new),
            playbackProvider.overrideWith(_IdlePlayback.new),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  // Pre-warm async providers before tapping.
                  ref.watch(lyricsProvider(1));
                  ref.watch(lyricsAiTranslationProvider(1));
                  ref.watch(currentTrackProvider);
                  ref.watch(
                    settingProvider(SettingKeys.lyricsTranslatorEnabled),
                  );
                  ref.watch(settingProvider(SettingKeys.lyricsTranslation));
                  return ElevatedButton(
                    onPressed: () => openLyricsPoster(context, ref, trackId: 1),
                    child: const Text('Open Poster'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Poster'));
      await tester.pumpAndSettle();

      expect(find.byType(LyricsPosterSheet), findsOneWidget);
      expect(find.text('你好午夜'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}

class _StaticSetting extends SettingNotifier {
  _StaticSetting(super.key, [this._values = const {}]);

  final Map<String, String?> _values;

  @override
  Future<String?> build() async => _values[key];
}

class _ZeroPosition extends PositionController {
  @override
  int build() => 0;
}

class _IdlePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState();
}
