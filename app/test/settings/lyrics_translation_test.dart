import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart' show LyricsFormatDto;
import 'package:lekis/src/features/now_playing/lyrics_ai_translate.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/plugins/plugin_updates_sheet.dart';
import 'package:lekis/src/features/settings/lyrics_translation_page.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSettingNotifier extends SettingNotifier {
  _FakeSettingNotifier(super.key, this._store);

  final Map<String, String> _store;

  @override
  Future<String?> build() async => _store[key];

  @override
  Future<void> set(String value) async {
    _store[key] = value;
    state = AsyncData(value);
  }
}

class _FakeGateway extends LyricsTranslationGateway {
  _FakeGateway({required this.fakeStatus, required this.fakeModels});

  core.LyricsTranslationStatusDto fakeStatus;
  List<core.HyMtModelStatusDto> fakeModels;
  int stopCalls = 0;
  int clearCalls = 0;
  final List<String> deletedModels = [];

  @override
  Future<core.LyricsTranslationStatusDto> status() async => fakeStatus;

  @override
  Future<List<core.HyMtModelStatusDto>> listModels() async => fakeModels;

  @override
  Future<bool> stopServer() async {
    stopCalls += 1;
    fakeStatus = core.LyricsTranslationStatusDto(
      cacheCount: fakeStatus.cacheCount,
      hasApiKey: fakeStatus.hasApiKey,
      serverRunning: false,
      systemRamMb: fakeStatus.systemRamMb,
      lowMemoryWarning: fakeStatus.lowMemoryWarning,
      modelsDir: fakeStatus.modelsDir,
      installedModelsBytes: fakeStatus.installedModelsBytes,
    );
    return true;
  }

  @override
  Future<int> clearCache() async {
    clearCalls += 1;
    final prev = fakeStatus.cacheCount;
    fakeStatus = core.LyricsTranslationStatusDto(
      cacheCount: 0,
      hasApiKey: fakeStatus.hasApiKey,
      serverRunning: fakeStatus.serverRunning,
      serverPort: fakeStatus.serverPort,
      serverIdleSecs: fakeStatus.serverIdleSecs,
      systemRamMb: fakeStatus.systemRamMb,
      lowMemoryWarning: fakeStatus.lowMemoryWarning,
      modelsDir: fakeStatus.modelsDir,
      installedModelsBytes: fakeStatus.installedModelsBytes,
    );
    return prev;
  }

  @override
  Future<void> deleteModel(String modelId) async {
    deletedModels.add(modelId);
  }
}

void main() {
  testWidgets(
    'LyricsTranslationPage renders low-RAM warning, running server stop, write-only API key and cache clear',
    (tester) async {
      final store = <String, String>{
        SettingKeys.lyricsTranslatorProvider: 'openai_compatible',
        SettingKeys.lyricsTranslatorTargetLang: 'zh-CN',
        SettingKeys.lyricsTranslatorBilingual: 'true',
      };
      final gw = _FakeGateway(
        fakeStatus: const core.LyricsTranslationStatusDto(
          cacheCount: 7,
          hasApiKey: true,
          serverRunning: true,
          serverPort: 41234,
          serverModelPath: '/data/HY-MT1.5-1.8B-IQ2_XXS.gguf',
          serverIdleSecs: 42,
          systemRamMb: 3888,
          lowMemoryWarning: true,
          modelsDir: '/data/models/lyrics-translator',
          installedModelsBytes: 560 * 1024 * 1024,
        ),
        fakeModels: const [
          core.HyMtModelStatusDto(
            id: 'hy-mt1.5-1.8b-iq2_xxs',
            displayName: 'Hunyuan HY-MT1.5 1.8B (IQ2_XXS · 轻量)',
            fileName: 'HY-MT1.5-1.8B-IQ2_XXS.gguf',
            license: 'Apache-2.0',
            approxSizeMb: 560,
            minRamMb: 4096,
            defaultUrl: 'https://example.com/model.gguf',
            installed: true,
            localBytes: 560 * 1024 * 1024,
            downloading: false,
            downloadedBytes: 0,
          ),
        ],
      );

      const watchedKeys = [
        SettingKeys.lyricsTranslatorProvider,
        SettingKeys.lyricsTranslatorBaseUrl,
        SettingKeys.lyricsTranslatorModel,
        SettingKeys.lyricsTranslatorTargetLang,
        SettingKeys.lyricsTranslatorBilingual,
        SettingKeys.lyricsTranslatorHymtModelId,
        SettingKeys.lyricsTranslatorLlamaServerPath,
        SettingKeys.lyricsTranslatorIdleUnloadSecs,
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lyricsTranslationGatewayProvider.overrideWithValue(gw),
            for (final key in watchedKeys)
              settingProvider(key).overrideWith(
                () => _FakeSettingNotifier(key, store),
              ),
          ],
          child: MaterialApp(
            theme: lekisLightTheme(),
            home: const LyricsTranslationPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Write-only API key indicator never exposes plaintext.
      expect(find.textContaining('已加密保存'), findsOneWidget);

      // Scroll down to low-RAM notice, server status, and cache tile.
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.low-ram-warning')),
        200,
        scrollable: list,
      );
      expect(find.byKey(const ValueKey('lyrics-tr.low-ram-warning')), findsOneWidget);
      expect(find.textContaining('3888 MB'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.server-status')),
        200,
        scrollable: list,
      );
      expect(find.textContaining('41234'), findsOneWidget);
      await tester.ensureVisible(find.text('卸载'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('卸载'));
      await tester.pumpAndSettle();
      expect(gw.stopCalls, 1);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.cache')),
        200,
        scrollable: list,
      );
      expect(find.textContaining('7 首歌词翻译'), findsOneWidget);
      await tester.ensureVisible(find.text('清空'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();
      expect(gw.clearCalls, 1);
      expect(find.textContaining('0 首歌词翻译'), findsOneWidget);
    },
  );

  test('parseAiTranslatedLyrics folds interleaved bilingual LRC timestamps', () {
    const original = ParsedLyrics(
      lines: [LyricLine(1000, 'Hello world')],
      synced: true,
      offsetMs: 50,
      source: 'embedded',
      format: LyricsFormatDto.lrc,
    );
    const dto = core.TrackLyricsTranslationDto(
      trackId: 1,
      targetLang: 'zh-CN',
      bilingual: true,
      backend: 'openai_compatible',
      model: 'hy-mt1.5-1.8b',
      translatedLrc: '[00:01.00]Hello world\n[00:01.00]你好世界',
      fromCache: true,
      alignedLines: 1,
      totalLines: 1,
    );
    final merged = parseAiTranslatedLyrics(original, dto);
    expect(merged.synced, isTrue);
    expect(merged.lines, hasLength(1));
    expect(merged.lines.first.text, 'Hello world');
    expect(merged.lines.first.translation, '你好世界');
    expect(merged.source, 'embedded · AI');
  });

  test('describePluginSignature classifies all Ed25519 signature states', () {
    expect(describePluginSignature('signed_valid').isValid, isTrue);
    expect(describePluginSignature('signed_invalid').isInvalid, isTrue);
    expect(describePluginSignature('signed_unverified').isValid, isFalse);
    expect(describePluginSignature('signed_unverified').isInvalid, isFalse);
    expect(describePluginSignature('unsigned').isValid, isFalse);
  });
}
