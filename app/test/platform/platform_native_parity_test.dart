import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/android_media_session.dart';
import 'package:lekis/src/platform/global_hotkeys.dart';
import 'package:lekis/src/platform/window_caption.dart';
import 'package:material_ui/material_ui.dart';

class _StubPlaybackController extends PlaybackController {
  _StubPlaybackController(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('globalHotkeys platform support', () {
    test('unlocks Windows, macOS, and Linux while excluding mobile', () {
      expect(isGlobalHotkeysSupportedPlatform(TargetPlatform.windows), isTrue);
      expect(isGlobalHotkeysSupportedPlatform(TargetPlatform.macOS), isTrue);
      expect(isGlobalHotkeysSupportedPlatform(TargetPlatform.linux), isTrue);
      expect(isGlobalHotkeysSupportedPlatform(TargetPlatform.android), isFalse);
      expect(isGlobalHotkeysSupportedPlatform(TargetPlatform.iOS), isFalse);
    });
  });

  group('Windows taskbar localization & Jump List fullscreen action', () {
    test('builds localized taskbar & jump list labels for all 4 locales', () {
      final zh = buildWindowsTaskbarLabels(const L10n(isEnglish: false));
      expect(zh['previous'], '上一首');
      expect(zh['jumpFullscreen'], '全屏播放舞台');

      final en = buildWindowsTaskbarLabels(const L10n(isEnglish: true));
      expect(en['previous'], 'Previous');
      expect(en['play'], 'Play');
      expect(en['pause'], 'Pause');
      expect(en['next'], 'Next');
      expect(en['jumpPlayPause'], 'Play / Pause');
      expect(en['jumpNext'], 'Next Track');
      expect(en['jumpFullscreen'], 'Now Playing Stage');

      final zhTw = buildWindowsTaskbarLabels(
        const L10n(isEnglish: false, isTraditionalChinese: true),
      );
      expect(zhTw['pause'], '暫停');
      expect(zhTw['jumpFullscreen'], '全螢幕播放舞台');

      final ja = buildWindowsTaskbarLabels(
        const L10n(isEnglish: false, isJapanese: true),
      );
      expect(ja['previous'], '前の曲');
      expect(ja['play'], '再生');
      expect(ja['pause'], '一時停止');
      expect(ja['next'], '次の曲');
      expect(ja['jumpFullscreen'], 'フルスクリーンステージ');
    });

    testWidgets(
      'syncs localized taskbar labels and toggles FullscreenStagePage from MaterialApp.builder',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final sentCalls = <MethodCall>[];
        const channel = MethodChannel('lekis/window');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              sentCalls.add(call);
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(
                () => _StubPlaybackController(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 42,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              builder: (context, child) => LekisLocale(
                locale: const Locale('ja'),
                child: WindowCaptionSync(
                  child: WindowsTaskbarSync(
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
              home: const Scaffold(body: Text('Home')),
            ),
          ),
        );
        await tester.pump();

        final labelCalls = sentCalls
            .where((c) => c.method == 'setTaskbarLabels')
            .toList();
        expect(labelCalls, hasLength(1));
        final labels = Map<String, dynamic>.from(
          labelCalls.single.arguments as Map,
        );
        expect(labels['previous'], '前の曲');
        expect(labels['jumpFullscreen'], 'フルスクリーンステージ');

        // Simulate Jump List `--action=fullscreen` message arriving from runner.
        final codec = const StandardMethodCodec();
        final encoded = codec.encodeMethodCall(
          const MethodCall('taskbarAction', 'fullscreen'),
        );
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage('lekis/window', encoded, (_) {});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(FullscreenStagePage), findsOneWidget);

        // Second `--action=fullscreen` toggles the stage off.
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage('lekis/window', encoded, (_) {});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        expect(find.byType(FullscreenStagePage), findsNothing);
      },
    );

    testWidgets(
      'replacing WindowsTaskbarSync keeps taskbarAction handler active after old state disposes',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        const channel = MethodChannel('lekis/window');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (_) async => null);
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );

        final keyNotifier = ValueNotifier<String>('first');
        addTearDown(keyNotifier.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playbackProvider.overrideWith(
                () => _StubPlaybackController(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 42,
                  ),
                ),
              ),
            ],
            child: ValueListenableBuilder<String>(
              valueListenable: keyNotifier,
              builder: (context, tag, _) => MaterialApp(
                builder: (context, child) => WindowsTaskbarSync(
                  key: ValueKey(tag),
                  child: child ?? const SizedBox.shrink(),
                ),
                home: const Scaffold(body: Text('Home')),
              ),
            ),
          ),
        );
        await tester.pump();

        // Force old WindowsTaskbarSync to dispose after new one runs initState.
        keyNotifier.value = 'second';
        await tester.pump();

        final codec = const StandardMethodCodec();
        final encoded = codec.encodeMethodCall(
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

  group('Android MediaSession rating / repeat / shuffle mappers', () {
    test('maps repeat modes symmetrically', () {
      expect(
        repeatModeToAudioService(RepeatModeDto.off),
        AudioServiceRepeatMode.none,
      );
      expect(
        repeatModeToAudioService(RepeatModeDto.all),
        AudioServiceRepeatMode.all,
      );
      expect(
        repeatModeToAudioService(RepeatModeDto.one),
        AudioServiceRepeatMode.one,
      );

      expect(
        repeatModeFromAudioService(AudioServiceRepeatMode.none),
        RepeatModeDto.off,
      );
      expect(
        repeatModeFromAudioService(AudioServiceRepeatMode.one),
        RepeatModeDto.one,
      );
      expect(
        repeatModeFromAudioService(AudioServiceRepeatMode.all),
        RepeatModeDto.all,
      );
      expect(
        repeatModeFromAudioService(AudioServiceRepeatMode.group),
        RepeatModeDto.all,
      );
    });

    test('maps shuffle modes symmetrically', () {
      expect(
        shuffleModeToAudioService(ShuffleModeDto.off),
        AudioServiceShuffleMode.none,
      );
      expect(
        shuffleModeToAudioService(ShuffleModeDto.random),
        AudioServiceShuffleMode.all,
      );
      expect(
        shuffleModeToAudioService(ShuffleModeDto.smart),
        AudioServiceShuffleMode.all,
      );

      expect(
        shuffleModeFromAudioService(AudioServiceShuffleMode.none),
        ShuffleModeDto.off,
      );
      expect(
        shuffleModeFromAudioService(AudioServiceShuffleMode.all),
        ShuffleModeDto.random,
      );
      expect(
        shuffleModeFromAudioService(AudioServiceShuffleMode.group),
        ShuffleModeDto.random,
      );
    });

    test('maps system Rating variants to loved boolean', () {
      expect(ratingToLoved(const Rating.newHeartRating(true)), isTrue);
      expect(ratingToLoved(const Rating.newHeartRating(false)), isFalse);
      expect(ratingToLoved(const Rating.newThumbRating(true)), isTrue);
      expect(ratingToLoved(const Rating.newThumbRating(false)), isFalse);
      expect(ratingToLoved(const Rating.newPercentageRating(80)), isTrue);
      expect(ratingToLoved(const Rating.newPercentageRating(0)), isFalse);
      expect(
        ratingToLoved(Rating.newStarRating(RatingStyle.range5stars, 4)),
        isTrue,
      );
      expect(
        ratingToLoved(Rating.newStarRating(RatingStyle.range5stars, 0)),
        isFalse,
      );
      expect(
        ratingToLoved(const Rating.newUnratedRating(RatingStyle.heart)),
        isFalse,
      );
    });
  });
}
