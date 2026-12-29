import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/app.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_artwork.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_categories.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/settings_search.dart';
import 'package:lekis/src/features/settings/storage_management_page.dart';
import 'package:lekis/src/features/settings/widgets/settings_reveal.dart';
import 'package:lekis/src/features/settings/widgets/settings_widgets.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/app_locale.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/platform/global_hotkeys.dart';
import 'package:lekis/src/platform/network_context.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/platform/window_caption.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryFontScale extends FontScaleNotifier {
  _MemoryFontScale([this.initial = kFontScaleDefault]);

  final double initial;
  final List<double> saved = [];

  @override
  double build() => normalizeFontScale(initial);

  @override
  Future<void> set(double value) async {
    final normalized = normalizeFontScale(value);
    state = normalized;
    saved.add(normalized);
  }
}

class _CoverStyle extends NowPlayingStyleNotifier {
  @override
  NowPlayingStyle build() => NowPlayingStyle.cover;
}

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 7,
    durationMs: 180000,
    queueLength: 1,
    queueIndex: 0,
  );
}

class _FakePosition extends PositionController {
  @override
  int build() => 42000;
}

class _NullSettings extends SettingNotifier {
  _NullSettings(super.key);

  @override
  Future<String?> build() async => null;
}

class _EmptySources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [];
}

class _DisabledSync extends SyncController {
  @override
  Future<SyncUiState> build() async => const SyncUiState();
}

class _FixedNavPos extends NavBarPositionNotifier {
  @override
  NavBarPosition build() => NavBarPosition.bottom;

  @override
  Future<void> set(NavBarPosition value) async => state = value;
}

class _NoopPlaybackSession extends PlaybackSessionController {
  _NoopPlaybackSession(super.ref);

  @override
  void start() {}

  @override
  void dispose() {}
}

class _NoopPlayHistory extends PlayHistoryTracker {
  _NoopPlayHistory(super.ref);

  @override
  void dispose() {}
}

class _NoopLastViewPersistence extends LastViewPersistenceController {
  _NoopLastViewPersistence(super.ref);

  @override
  void start() {}

  @override
  void dispose() {}
}

TrackDto _sampleTrack({
  String title = 'Moonlight Over The Quiet Harbor',
  String? qualityBadge = 'FLAC 24/96',
}) => TrackDto(
  id: 7,
  uid: 'track-font-scale-7',
  title: title,
  artists: const ['月兔'],
  albumId: 3,
  albumTitle: '夜航',
  durationMs: BigInt.from(180000),
  genres: const [],
  qualityBadge: qualityBadge,
  loved: false,
  playCount: 0,
  isLocal: false,
);

Widget _wrapWithLocale(
  Widget child, {
  required ProviderContainer container,
  double systemTextScale = 1.0,
  Locale locale = const Locale('en'),
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: locale,
      supportedLocales: kLekisSupportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: lekisDarkTheme(),
      builder: (context, inner) {
        final mediaQuery = MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(systemTextScale),
          disableAnimations: true,
        );
        final fontScale = container.read(fontScaleProvider);
        final effective = composeFontTextScaler(
          mediaQuery.textScaler,
          fontScale,
        );
        return MediaQuery(
          data: identical(effective, mediaQuery.textScaler)
              ? mediaQuery
              : mediaQuery.copyWith(textScaler: effective),
          child: LekisLocale(
            locale: locale,
            child: inner ?? const SizedBox.shrink(),
          ),
        );
      },
      home: child,
    ),
  );
}

ProviderContainer _nowPlayingContainer({
  double fontScale = 1.0,
  TrackDto? track,
}) {
  return ProviderContainer(
    overrides: [
      fontScaleProvider.overrideWith(() => _MemoryFontScale(fontScale)),
      nowPlayingStyleProvider.overrideWith(_CoverStyle.new),
      coreEventSourceProvider.overrideWithValue(const Stream.empty()),
      playbackProvider.overrideWith(_FakePlayback.new),
      positionProvider.overrideWith(_FakePosition.new),
      currentTrackProvider.overrideWith((ref) async => track ?? _sampleTrack()),
      currentArtworkProvider.overrideWith((ref) async => null),
      settingProvider.overrideWith2((key) => _NullSettings(key)),
      downloadStateProvider.overrideWith((ref, id) => null),
      downloadProgressProvider.overrideWith((ref, id) => null),
      lyricsProvider.overrideWith((ref, id) async => null),
    ],
  );
}

void main() {
  group('font scale helpers', () {
    test('normalizeFontScale clamps to 0.70..2.00 and snaps to 5% steps', () {
      expect(normalizeFontScale(0.20), 0.70);
      expect(normalizeFontScale(0.70), 0.70);
      expect(normalizeFontScale(0.72), 0.70);
      expect(normalizeFontScale(0.73), 0.75);
      expect(normalizeFontScale(1.00), 1.00);
      expect(normalizeFontScale(1.14), 1.15);
      expect(normalizeFontScale(1.98), 2.00);
      expect(normalizeFontScale(3.50), 2.00);
      expect(normalizeFontScale(double.nan), 1.00);
      expect(normalizeFontScale(double.infinity), 1.00);
      expect(normalizeFontScale(double.negativeInfinity), 1.00);
    });

    test('parseFontScale rejects invalid strings and clamps valid values', () {
      expect(parseFontScale(null), isNull);
      expect(parseFontScale(''), isNull);
      expect(parseFontScale('abc'), isNull);
      expect(parseFontScale('NaN'), isNull);
      expect(parseFontScale('Infinity'), isNull);
      expect(parseFontScale('0.40'), 0.70);
      expect(parseFontScale('1.35'), 1.35);
      expect(parseFontScale(' 2.8 '), 2.00);
    });

    test('formatFontScalePercent formats rounded percentages', () {
      expect(formatFontScalePercent(0.70), '70%');
      expect(formatFontScalePercent(1.00), '100%');
      expect(formatFontScalePercent(1.15), '115%');
      expect(formatFontScalePercent(2.00), '200%');
    });

    test(
      'composeFontTextScaler preserves identity at 1.0 and clamps safely',
      () {
        const system = TextScaler.linear(1.2);
        expect(identical(composeFontTextScaler(system, 1.0), system), isTrue);

        expect(
          composeFontTextScaler(TextScaler.noScaling, 0.70).scale(10),
          closeTo(7.0, 0.001),
        );
        expect(
          composeFontTextScaler(TextScaler.noScaling, 1.50).scale(10),
          closeTo(15.0, 0.001),
        );
        expect(
          composeFontTextScaler(TextScaler.noScaling, 2.00).scale(10),
          closeTo(20.0, 0.001),
        );
        // OS 2.0x * custom 1.5x = 3.0x -> clamped to 2.50x
        expect(
          composeFontTextScaler(const TextScaler.linear(2.0), 1.50).scale(10),
          closeTo(25.0, 0.001),
        );
        // OS 0.8x * custom 0.7x = 0.56x -> clamped to 0.70x
        expect(
          composeFontTextScaler(const TextScaler.linear(0.8), 0.70).scale(10),
          closeTo(7.0, 0.001),
        );
      },
    );

    test('FontScaleNotifier adopt clamps cleanly without throwing', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(fontScaleProvider), 1.00);
      container.read(fontScaleProvider.notifier).adopt(0.25);
      expect(container.read(fontScaleProvider), 0.70);
      container.read(fontScaleProvider.notifier).adopt(2.75);
      expect(container.read(fontScaleProvider), 2.00);
      container.read(fontScaleProvider.notifier).adopt(1.23);
      expect(container.read(fontScaleProvider), 1.25);
    });
  });

  group('settings UI & search', () {
    testWidgets('appearance font size slider updates readout and resets', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final notifier = _MemoryFontScale(1.0);
      final container = ProviderContainer(
        overrides: [
          fontScaleProvider.overrideWith(() => notifier),
          settingProvider.overrideWith2((key) => _NullSettings(key)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _wrapWithLocale(
          Scaffold(
            body: ListView(children: SettingsCategory.appearance.sections),
          ),
          container: container,
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const ValueKey('settings-font-scale'));
      await tester.scrollUntilVisible(tile, 200);
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsWidgets);
      expect(
        find.byKey(const ValueKey('settings-font-scale-reset')),
        findsNothing,
      );

      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('settings-font-scale-slider')),
      );
      expect(slider.min, kFontScaleMin);
      expect(slider.max, kFontScaleMax);
      expect(slider.divisions, 26);

      slider.onChanged!(1.50);
      await tester.pumpAndSettle();

      expect(container.read(fontScaleProvider), 1.50);
      expect(notifier.saved.last, 1.50);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('settings-font-scale-value')),
            )
            .data,
        '150%',
      );
      final reset = find.byKey(const ValueKey('settings-font-scale-reset'));
      expect(reset, findsOneWidget);

      await tester.tap(reset);
      await tester.pumpAndSettle();

      expect(container.read(fontScaleProvider), 1.00);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('settings-font-scale-value')),
            )
            .data,
        '100%',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('appearance font size tile has no overflow at 70% and 200%', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final scale in [0.70, 2.00]) {
        final container = ProviderContainer(
          overrides: [
            fontScaleProvider.overrideWith(() => _MemoryFontScale(scale)),
            settingProvider.overrideWith2((key) => _NullSettings(key)),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithLocale(
            Scaffold(
              body: ListView(children: SettingsCategory.appearance.sections),
            ),
            container: container,
          ),
        );
        await tester.pumpAndSettle();
        final tile = find.byKey(const ValueKey('settings-font-scale'));
        await tester.scrollUntilVisible(tile, 200);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'scale=$scale');
      }
    });

    testWidgets('searchSettings finds font size across locales', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [settingProvider.overrideWith2((key) => _NullSettings(key))],
      );
      addTearDown(container.dispose);

      late List<SettingsSearchItem> enHits;
      late List<SettingsSearchItem> zhHits;
      late List<SettingsSearchItem> jaHits;

      await tester.pumpWidget(
        _wrapWithLocale(
          Consumer(
            builder: (context, ref, _) {
              enHits = searchSettings(ref, 'font size');
              zhHits = searchSettings(ref, '字体大小');
              jaHits = searchSettings(ref, '文字サイズ');
              return const SizedBox.shrink();
            },
          ),
          container: container,
        ),
      );
      await tester.pumpAndSettle();

      for (final hits in [enHits, zhHits, jaHits]) {
        expect(
          hits.any((e) => e.key == const ValueKey('settings-font-scale')),
          isTrue,
        );
      }
    });

    testWidgets(
      'SettingsReveal highlights settings-font-scale and settings.storage',
      (tester) async {
        final fontToken = Object();
        final fontContainer = ProviderContainer(
          overrides: [
            fontScaleProvider.overrideWith(() => _MemoryFontScale(1.0)),
            settingProvider.overrideWith2((key) => _NullSettings(key)),
          ],
        );
        addTearDown(fontContainer.dispose);

        await tester.pumpWidget(
          _wrapWithLocale(
            SettingsReveal(
              target: const ValueKey('settings-font-scale'),
              request: fontToken,
              child: Scaffold(
                body: ListView(children: SettingsCategory.appearance.sections),
              ),
            ),
            container: fontContainer,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(ObjectKey(fontToken)), findsOneWidget);

        final storageToken = Object();
        final storageContainer = ProviderContainer(
          overrides: [
            settingProvider.overrideWith2((key) => _NullSettings(key)),
            storageUsageProvider.overrideWith(
              (ref) => Completer<Never>().future,
            ),
          ],
        );
        addTearDown(storageContainer.dispose);

        await tester.pumpWidget(
          _wrapWithLocale(
            SettingsReveal(
              target: const ValueKey('settings.storage'),
              request: storageToken,
              child: const Scaffold(
                body: SingleChildScrollView(
                  child: SettingsGroup(
                    children: [
                      StorageSettingsTile(key: ValueKey('settings.storage')),
                    ],
                  ),
                ),
              ),
            ),
            container: storageContainer,
          ),
        );
        await tester.pump();
        expect(find.byKey(ObjectKey(storageToken)), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'font scale slider places 100% tick proportionally along 70%..200%',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [
            fontScaleProvider.overrideWith(() => _MemoryFontScale(1.0)),
            settingProvider.overrideWith2((key) => _NullSettings(key)),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithLocale(
            Scaffold(
              body: ListView(children: SettingsCategory.appearance.sections),
            ),
            container: container,
          ),
        );
        await tester.pumpAndSettle();

        final tile = find.byKey(const ValueKey('settings-font-scale'));
        await tester.scrollUntilVisible(tile, 200);
        await tester.pumpAndSettle();

        final minRect = tester.getRect(
          find.byKey(const ValueKey('settings-font-scale-tick-min')),
        );
        final defaultRect = tester.getRect(
          find.byKey(const ValueKey('settings-font-scale-tick-default')),
        );
        final maxRect = tester.getRect(
          find.byKey(const ValueKey('settings-font-scale-tick-max')),
        );

        expect(defaultRect.left, greaterThan(minRect.right));
        expect(maxRect.left, greaterThan(defaultRect.right));

        final span = maxRect.right - minRect.left;
        final fraction = (defaultRect.center.dx - minRect.left) / span;
        const expected =
            (kFontScaleDefault - kFontScaleMin) /
            (kFontScaleMax - kFontScaleMin);
        expect(fraction, closeTo(expected, 0.08));
      },
    );

    testWidgets(
      'LekisApp preserves host widgets and Windows taskbar handler when crossing 100% font scale',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          UiProfile.debugOverride = null;
        });
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const channel = MethodChannel('lekis/window');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (_) async => null);
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );

        final scaleNotifier = _MemoryFontScale(1.0);
        final container = ProviderContainer(
          overrides: [
            fontScaleProvider.overrideWith(() => scaleNotifier),
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(_FakePosition.new),
            currentTrackProvider.overrideWith((_) async => _sampleTrack()),
            currentArtworkProvider.overrideWith((_) async => null),
            libraryIsEmptyProvider.overrideWith((_) async => true),
            sourcesProvider.overrideWith(_EmptySources.new),
            syncControllerProvider.overrideWith(_DisabledSync.new),
            lanScannerProvider.overrideWithValue(() async => const []),
            navBarPositionProvider.overrideWith(_FixedNavPos.new),
            settingProvider.overrideWith2((key) => _NullSettings(key)),
            playbackSessionProvider.overrideWith(_NoopPlaybackSession.new),
            lastViewPersistenceProvider.overrideWith(
              _NoopLastViewPersistence.new,
            ),
            playHistoryProvider.overrideWith(_NoopPlayHistory.new),
            networkContextProvider.overrideWith((_) {}),
            globalHotkeysProvider.overrideWith((_) {}),
            artworkPrefetchProvider.overrideWith((_) {}),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const LekisApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final captionStateBefore = tester.state(find.byType(WindowCaptionSync));
        final taskbarStateBefore = tester.state(
          find.byType(WindowsTaskbarSync),
        );

        // Cross from 100% -> 150% -> 100%: host wrapper states must stay identical.
        await scaleNotifier.set(1.50);
        await tester.pump();
        expect(
          identical(
            tester.state(find.byType(WindowCaptionSync)),
            captionStateBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.state(find.byType(WindowsTaskbarSync)),
            taskbarStateBefore,
          ),
          isTrue,
        );

        await scaleNotifier.set(1.00);
        await tester.pump();
        expect(
          identical(
            tester.state(find.byType(WindowsTaskbarSync)),
            taskbarStateBefore,
          ),
          isTrue,
        );

        // Windows taskbar Jump List action must still work after crossing 100%.
        final encoded = const StandardMethodCodec().encodeMethodCall(
          const MethodCall('taskbarAction', 'fullscreen'),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage('lekis/window', encoded, (_) {});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(FullscreenStagePage), findsOneWidget);
      },
    );
  });

  group('Now Playing typography & compact DAP layout', () {
    testWidgets('compact DAP 360x640 has balanced title and healthy artwork', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final scale in [1.0, 1.5, 2.0]) {
        final container = _nowPlayingContainer(fontScale: scale);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithLocale(const NowPlayingPage(), container: container),
        );
        await tester.pumpAndSettle();

        final titleFinder = find.byKey(const ValueKey('now-playing.title'));
        final titleText = tester.widget<Text>(titleFinder);
        expect(titleText.maxLines, 2);
        expect(titleText.overflow, TextOverflow.ellipsis);
        expect(titleText.style?.fontSize, 18);
        expect(titleText.style?.fontWeight, FontWeight.w600);
        expect(titleText.style?.height, 1.2);

        final artworkRect = tester.getRect(find.byType(NowPlayingArtwork));
        expect(
          artworkRect.height,
          greaterThanOrEqualTo(scale == 1.0 ? 220 : 160),
          reason:
              'artwork height at 360x640 scale=$scale was ${artworkRect.height}',
        );
        expect(tester.takeException(), isNull, reason: 'scale=$scale');
      }
    });

    testWidgets('compact DAP 320x568 has zero overflow at 70%, 100%, 200%', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final scale in [0.7, 1.0, 2.0]) {
        final container = _nowPlayingContainer(fontScale: scale);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapWithLocale(const NowPlayingPage(), container: container),
        );
        await tester.pumpAndSettle();

        final artworkRect = tester.getRect(find.byType(NowPlayingArtwork));
        expect(
          artworkRect.height,
          greaterThanOrEqualTo(140),
          reason:
              'artwork height at 320x568 scale=$scale was ${artworkRect.height}',
        );
        expect(tester.takeException(), isNull, reason: 'scale=$scale');
      }
    });

    testWidgets('wide Now Playing uses 20sp w600 h1.2 title', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final container = _nowPlayingContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _wrapWithLocale(const NowPlayingPage(), container: container),
      );
      await tester.pumpAndSettle();

      final titleElement = tester.element(
        find.byKey(const ValueKey('now-playing.title')),
      );
      final titleParagraph = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.byKey(const ValueKey('now-playing.title')),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(titleParagraph.text.style?.fontSize, 20);
      expect(titleParagraph.text.style?.fontWeight, FontWeight.w600);
      expect(titleParagraph.text.style?.height, 1.2);
      expect(MediaQuery.textScalerOf(titleElement).scale(10), 10);
      expect(tester.takeException(), isNull);
    });
  });
}
