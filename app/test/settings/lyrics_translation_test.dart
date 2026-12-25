import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart' show LyricsFormatDto;
import 'package:lekis/src/features/now_playing/lyrics_ai_translate.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/plugins/plugin_updates_sheet.dart';
import 'package:lekis/src/features/settings/lyrics_translation_page.dart';
import 'package:lekis/src/features/settings/settings_categories.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/sources/common.dart';
import 'package:lekis/src/rust/api/error.dart';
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
  int startCalls = 0;
  int stopCalls = 0;
  int clearCalls = 0;
  final List<String> downloadedModels = [];
  final List<String> deletedModels = [];

  @override
  Future<core.LyricsTranslationStatusDto> status() async => fakeStatus;

  @override
  Future<List<core.HyMtModelStatusDto>> listModels() async => fakeModels;

  @override
  Future<core.HyMtModelStatusDto> downloadModel(
    String modelId, {
    String? customUrl,
  }) async {
    downloadedModels.add(modelId);
    fakeModels = [
      for (final m in fakeModels)
        if (m.id == modelId)
          core.HyMtModelStatusDto(
            id: m.id,
            displayName: m.displayName,
            fileName: m.fileName,
            license: m.license,
            approxSizeMb: m.approxSizeMb,
            minRamMb: m.minRamMb,
            defaultUrl: m.defaultUrl,
            installed: true,
            localBytes: 1286 * 1024 * 1024,
            downloading: false,
            downloadedBytes: 1286 * 1024 * 1024,
            totalBytes: 1286 * 1024 * 1024,
          )
        else
          m,
    ];
    return fakeModels.firstWhere((m) => m.id == modelId);
  }

  @override
  Future<core.LyricsTranslationStatusDto> startServer() async {
    startCalls += 1;
    fakeStatus = core.LyricsTranslationStatusDto(
      cacheCount: fakeStatus.cacheCount,
      hasApiKey: fakeStatus.hasApiKey,
      serverRunning: true,
      serverPort: 41234,
      serverModelPath: '/data/Hy-MT3-1.8B-Q4_K_M.gguf',
      serverIdleSecs: 0,
      systemRamMb: fakeStatus.systemRamMb,
      lowMemoryWarning: fakeStatus.lowMemoryWarning,
      modelsDir: fakeStatus.modelsDir,
      installedModelsBytes: 1286 * 1024 * 1024,
      llamaServerAvailable: true,
    );
    return fakeStatus;
  }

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
      llamaServerAvailable: fakeStatus.llamaServerAvailable,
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
      llamaServerAvailable: fakeStatus.llamaServerAvailable,
    );
    return prev;
  }

  @override
  Future<void> deleteModel(String modelId) async {
    deletedModels.add(modelId);
  }
}

const _watchedKeys = [
  SettingKeys.lyricsTranslatorEnabled,
  SettingKeys.lyricsTranslatorProvider,
  SettingKeys.lyricsTranslatorBaseUrl,
  SettingKeys.lyricsTranslatorModel,
  SettingKeys.lyricsTranslatorTargetLang,
  SettingKeys.lyricsTranslatorBilingual,
  SettingKeys.lyricsTranslatorHymtModelId,
  SettingKeys.lyricsTranslatorLlamaServerPath,
  SettingKeys.lyricsTranslatorIdleUnloadSecs,
];

void main() {
  testWidgets(
    'LyricsTranslationPage renders master switch, local server switch, disclaimer, low-RAM warning, write-only API key and cache clear',
    (tester) async {
      final store = <String, String>{
        SettingKeys.lyricsTranslatorEnabled: 'true',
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
          serverModelPath: '/data/Hy-MT3-1.8B-Q4_K_M.gguf',
          serverIdleSecs: 42,
          systemRamMb: 3888,
          lowMemoryWarning: true,
          modelsDir: '/data/models/lyrics-translator',
          installedModelsBytes: 1286 * 1024 * 1024,
          llamaServerAvailable: true,
        ),
        fakeModels: const [
          core.HyMtModelStatusDto(
            id: 'hy-mt3-1.8b-q4_k_m',
            displayName: 'Hy-MT3 1.8B (Q4_K_M · 2026-11)',
            fileName: 'Hy-MT3-1.8B-Q4_K_M.gguf',
            license: 'Apache-2.0',
            approxSizeMb: 1286,
            minRamMb: 4096,
            defaultUrl: 'https://example.com/Hy-MT3-1.8B-Q4_K_M.gguf',
            installed: true,
            localBytes: 1286 * 1024 * 1024,
            downloading: false,
            downloadedBytes: 0,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lyricsTranslationGatewayProvider.overrideWithValue(gw),
            for (final key in _watchedKeys)
              settingProvider(key)
                  .overrideWith(() => _FakeSettingNotifier(key, store)),
          ],
          child: MaterialApp(
            theme: lekisLightTheme(),
            home: const LyricsTranslationPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Master switch is visible at the top.
      expect(find.byKey(const ValueKey('lyrics-tr.enabled')), findsOneWidget);

      // Write-only API key indicator never exposes plaintext.
      expect(find.textContaining('已加密保存'), findsOneWidget);

      // Scroll down to low-RAM notice, server switch, disclaimer, and cache tile.
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.low-ram-warning')),
        200,
        scrollable: list,
      );
      expect(
        find.byKey(const ValueKey('lyrics-tr.low-ram-warning')),
        findsOneWidget,
      );
      expect(find.textContaining('3888 MB'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.server-status')),
        200,
        scrollable: list,
      );
      expect(find.textContaining('41234'), findsOneWidget);
      final serverSwitch = find.byKey(
        const ValueKey('lyrics-tr.server-switch'),
      );
      await tester.ensureVisible(serverSwitch);
      await tester.pumpAndSettle();
      // Toggle off -> stops local server.
      await tester.tap(serverSwitch);
      await tester.pumpAndSettle();
      expect(gw.stopCalls, 1);
      // Toggle back on -> starts local server & switches to hy_mt_local.
      await tester.tap(serverSwitch);
      await tester.pumpAndSettle();
      expect(gw.startCalls, 1);
      expect(store[SettingKeys.lyricsTranslatorProvider], 'hy_mt_local');

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.disclaimer')),
        200,
        scrollable: list,
      );
      expect(
        find.byKey(const ValueKey('lyrics-tr.disclaimer')),
        findsOneWidget,
      );
      expect(find.textContaining('无任何商业合作'), findsOneWidget);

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

  testWidgets(
    'Downloading Hy-MT3 model auto-enables AI lyrics, switches to local backend, and starts server',
    (tester) async {
      final store = <String, String>{
        SettingKeys.lyricsTranslatorEnabled: 'false',
        SettingKeys.lyricsTranslatorProvider: 'ollama',
      };
      final gw = _FakeGateway(
        fakeStatus: const core.LyricsTranslationStatusDto(
          cacheCount: 0,
          hasApiKey: false,
          serverRunning: false,
          systemRamMb: 16384,
          lowMemoryWarning: false,
          modelsDir: '/data/models/lyrics-translator',
          installedModelsBytes: 0,
          llamaServerAvailable: true,
        ),
        fakeModels: const [
          core.HyMtModelStatusDto(
            id: 'hy-mt3-1.8b-q4_k_m',
            displayName: 'Hy-MT3 1.8B (Q4_K_M · 2026-11)',
            fileName: 'Hy-MT3-1.8B-Q4_K_M.gguf',
            license: 'Apache-2.0',
            approxSizeMb: 1286,
            minRamMb: 4096,
            defaultUrl: 'https://example.com/Hy-MT3-1.8B-Q4_K_M.gguf',
            installed: false,
            localBytes: 0,
            downloading: false,
            downloadedBytes: 0,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lyricsTranslationGatewayProvider.overrideWithValue(gw),
            for (final key in _watchedKeys)
              settingProvider(key)
                  .overrideWith(() => _FakeSettingNotifier(key, store)),
          ],
          child: MaterialApp(
            theme: lekisLightTheme(),
            home: const LyricsTranslationPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('lyrics-tr.model.hy-mt3-1.8b-q4_k_m')),
        200,
        scrollable: list,
      );
      await tester.tap(find.text('下载并启动'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始下载'));
      await tester.pumpAndSettle();

      expect(gw.downloadedModels, ['hy-mt3-1.8b-q4_k_m']);
      expect(gw.startCalls, 1);
      expect(store[SettingKeys.lyricsTranslatorEnabled], 'true');
      expect(store[SettingKeys.lyricsTranslatorProvider], 'hy_mt_local');
      expect(
        store[SettingKeys.lyricsTranslatorHymtModelId],
        'hy-mt3-1.8b-q4_k_m',
      );
    },
  );

  test('describeCoreErrorDetail surfaces CoreError.detail instead of Instance of CoreError', () {
    const err = CoreError(
      kind: ErrorKind.unsupported,
      detail: '未检测到本地 llama-server.exe',
    );
    expect(describeCoreErrorDetail(err), '未检测到本地 llama-server.exe');
    expect(
      describeCoreErrorDetail(
        const CoreError(kind: ErrorKind.network, detail: '   '),
      ),
      isNot(contains('Instance of')),
    );
  });

  test(
    'AI lyrics translation belongs to Advanced category, not Appearance',
    () {
      expect(SettingsCategory.advanced.matches('ai 歌词翻译'), isTrue);
      expect(SettingsCategory.advanced.matches('hy-mt3'), isTrue);
      expect(SettingsCategory.appearance.matches('hy-mt3'), isFalse);
    },
  );

  test(
    'parseAiTranslatedLyrics folds interleaved bilingual LRC timestamps',
    () {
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
        model: 'hy-mt3-1.8b',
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
    },
  );

  test('describePluginSignature classifies all Ed25519 signature states', () {
    expect(describePluginSignature('signed_valid').isValid, isTrue);
    expect(describePluginSignature('signed_invalid').isInvalid, isTrue);
    expect(describePluginSignature('signed_unverified').isValid, isFalse);
    expect(describePluginSignature('signed_unverified').isInvalid, isFalse);
    expect(describePluginSignature('unsigned').isValid, isFalse);
  });
}
