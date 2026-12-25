// AI 歌词翻译设置页（OpenAI 兼容 / Ollama / 本地离线 Hy-MT3 1.8B GGUF）。
//
// API Key 仅通过 `setCredential` 写入系统加密凭据库，绝不存入明文设置表或回显。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../sources/common.dart';
import 'settings_guard.dart';
import 'settings_providers.dart';
import 'widgets/settings_widgets.dart';

/// 可选目标语言列表（代码 -> 双语显示名）。
const List<(String, String, String)> kLyricsTargetLanguages = [
  ('zh-CN', '简体中文', 'Simplified Chinese'),
  ('zh-TW', '繁体中文', 'Traditional Chinese'),
  ('en', '英语', 'English'),
  ('ja', '日语', 'Japanese'),
  ('ko', '韩语', 'Korean'),
  ('fr', '法语', 'French'),
  ('de', '德语', 'German'),
  ('es', '西班牙语', 'Spanish'),
];

/// 按当前界面语种返回目标语言显示名（支持 4 语）。
String lyricsTargetLanguageName(L10n l10n, String code, String zh, String en) =>
    switch (code) {
      'zh-CN' => l10n.arb.settingsLangZhCn,
      'zh-TW' => l10n.arb.settingsLangZhTw,
      'en' => l10n.arb.radioEnglish,
      'ja' => l10n.arb.radioJapanese,
      'ko' => l10n.arb.radioKorean,
      'fr' => l10n.arb.radioFrench,
      'de' => l10n.arb.radioGerman,
      'es' => l10n.arb.radioSpanish,
      _ => l10n.pick(zh, en, zhTw: zh, ja: en),
    };

/// 可注入的桥接门面，便于组件测试无需真实 Rust FFI。
class LyricsTranslationGateway {
  const LyricsTranslationGateway();

  Future<core.LyricsTranslationStatusDto> status() =>
      core.lyricsTranslationStatus();

  Future<List<core.HyMtModelStatusDto>> listModels() => core.listHymtModels();

  Future<core.HyMtModelStatusDto> downloadModel(
    String modelId, {
    String? customUrl,
  }) => core.downloadHymtModel(modelId: modelId, customUrl: customUrl);

  Future<void> deleteModel(String modelId) =>
      core.deleteHymtModel(modelId: modelId);

  Future<core.LyricsTranslationStatusDto> startServer() =>
      core.startHymtServer();

  Future<bool> stopServer() => core.stopHymtServer();

  Future<int> clearCache() => core.clearLyricsTranslationCache();

  Future<void> saveApiKey(String secret) => core.setCredential(
    credentialRef: SettingKeys.lyricsTranslatorApiKeyRef,
    secret: secret,
  );

  Future<void> deleteApiKey() => core.deleteCredential(
    credentialRef: SettingKeys.lyricsTranslatorApiKeyRef,
  );
}

final lyricsTranslationGatewayProvider = Provider<LyricsTranslationGateway>(
  (_) => const LyricsTranslationGateway(),
);

final lyricsTranslationStatusProvider =
    FutureProvider.autoDispose<core.LyricsTranslationStatusDto>(
      (ref) => ref.watch(lyricsTranslationGatewayProvider).status(),
    );

final hymtModelsProvider =
    FutureProvider.autoDispose<List<core.HyMtModelStatusDto>>(
      (ref) => ref.watch(lyricsTranslationGatewayProvider).listModels(),
    );

class LyricsTranslationPage extends ConsumerStatefulWidget {
  const LyricsTranslationPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const LyricsTranslationPage());

  @override
  ConsumerState<LyricsTranslationPage> createState() =>
      _LyricsTranslationPageState();
}

class _LyricsTranslationPageState extends ConsumerState<LyricsTranslationPage> {
  final Set<String> _busyModels = {};
  bool _serverBusy = false;
  String? _serverError;
  Timer? _pollTimer;

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _refreshAll() {
    ref.invalidate(lyricsTranslationStatusProvider);
    ref.invalidate(hymtModelsProvider);
  }

  void _syncPolling(bool active) {
    if (active && _pollTimer == null) {
      _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) ref.invalidate(hymtModelsProvider);
      });
    } else if (!active && _pollTimer != null) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _editTextSetting({
    required String title,
    required String key,
    required String initialValue,
    String? hint,
  }) async {
    final controller = TextEditingController(text: initialValue);
    final saved = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: title,
        body: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.of(dialog).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(L10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(L10n.arb.actionSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null || !mounted) return;
    await settingsGuard(
      context,
      () => ref.read(settingProvider(key).notifier).set(saved),
    );
  }

  Future<void> _editApiKey(bool hasExisting) async {
    final controller = TextEditingController();
    final action = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: L10n.arb.settingsTranslatorApiKey,
        subtitle: L10n.arb.settingsStoredEncryptedInTheOs2,
        body: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: hasExisting ? L10n.arb.settingsEnterANewKeyTo : 'sk-...',
          ),
        ),
        actions: [
          if (hasExisting)
            TextButton(
              onPressed: () => Navigator.of(dialog).pop('__delete__'),
              child: Text(
                L10n.arb.settingsClearKey,
                style: TextStyle(color: context.lekisColors.danger),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(L10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(L10n.arb.actionSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (action == null || !mounted) return;
    final gw = ref.read(lyricsTranslationGatewayProvider);
    await settingsGuard(context, () async {
      if (action == '__delete__') {
        await gw.deleteApiKey();
        if (mounted) {
          showFeatureSnack(context, L10n.arb.settingsApiKeyCleared);
        }
      } else if (action.isNotEmpty) {
        await gw.saveApiKey(action);
        if (mounted) {
          showFeatureSnack(context, L10n.arb.settingsApiKeySaved);
        }
      }
      _refreshAll();
    });
  }

  Future<void> _startLocalServer({String? afterDownloadName}) async {
    if (_serverBusy) return;
    setState(() {
      _serverBusy = true;
      _serverError = null;
    });
    try {
      final started = await ref
          .read(lyricsTranslationGatewayProvider)
          .startServer();
      if (!mounted) return;
      final port = started.serverPort;
      final msg = afterDownloadName != null
          ? L10n.arb.settingsDownloadedStarted(
              afterDownloadName,
              port != null ? ' (127.0.0.1:$port)' : '',
            )
          : port != null
          ? L10n.arb.settingsLocalServerStartedPort(port)
          : L10n.arb.settingsLocalServerStarted;
      showFeatureSnack(context, msg);
    } catch (e) {
      if (!mounted) return;
      final errText = describeCoreErrorDetail(e);
      setState(() => _serverError = errText);
      final msg = afterDownloadName != null
          ? L10n.arb.settingsModelDownloadedAndSelectedBut(errText)
          : L10n.arb.settingsFailedToStartLocalModel(errText);
      showFeatureSnack(context, msg);
    } finally {
      if (mounted) {
        setState(() => _serverBusy = false);
        _refreshAll();
      }
    }
  }

  Future<void> _stopLocalServer({bool silent = false}) async {
    if (_serverBusy) return;
    setState(() {
      _serverBusy = true;
      _serverError = null;
    });
    try {
      await ref.read(lyricsTranslationGatewayProvider).stopServer();
      if (mounted && !silent) {
        showFeatureSnack(context, L10n.arb.settingsLocalServerStoppedAndMemory);
      }
    } catch (e) {
      if (mounted && !silent) {
        final errText = describeCoreErrorDetail(e);
        showFeatureSnack(
          context,
          L10n.arb.settingsFailedToStopLocalServer(errText),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _serverBusy = false);
        _refreshAll();
      }
    }
  }

  Future<void> _toggleEnabled(
    bool on, {
    required String provider,
    required bool anyInstalled,
    required bool serverRunning,
  }) async {
    await settingsGuard(
      context,
      () => ref
          .read(settingProvider(SettingKeys.lyricsTranslatorEnabled).notifier)
          .set(on ? 'true' : 'false'),
    );
    if (!mounted) return;
    if (!on && serverRunning) {
      await _stopLocalServer(silent: true);
    } else if (on &&
        provider == 'hy_mt_local' &&
        anyInstalled &&
        !serverRunning) {
      await _startLocalServer();
    }
  }

  Future<void> _toggleLocalServer(bool on) async {
    if (!on) {
      await _stopLocalServer();
      return;
    }
    await settingsGuard(context, () async {
      await ref
          .read(settingProvider(SettingKeys.lyricsTranslatorProvider).notifier)
          .set('hy_mt_local');
      await ref
          .read(settingProvider(SettingKeys.lyricsTranslatorEnabled).notifier)
          .set('true');
    });
    if (!mounted) return;
    await _startLocalServer();
  }

  Future<void> _downloadModel(core.HyMtModelStatusDto spec) async {
    final urlCtrl = TextEditingController(text: spec.defaultUrl);
    final chosenUrl = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: L10n.arb.settingsDownloadOfflineModel,
        subtitle:
            '${spec.displayName} · ~${spec.approxSizeMb} MB (${spec.license})',
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L10n.arb.settingsModelsAreNeverBundledAnd,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: LekisSpacing.sm),
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: L10n.arb.settingsDownloadUrlOptionalMirror,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(L10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(urlCtrl.text.trim()),
            child: Text(L10n.arb.settingsDownload),
          ),
        ],
      ),
    );
    urlCtrl.dispose();
    if (chosenUrl == null || !mounted) return;
    setState(() {
      _busyModels.add(spec.id);
      _serverError = null;
    });
    _syncPolling(true);
    var downloadedOk = false;
    try {
      final custom = chosenUrl == spec.defaultUrl || chosenUrl.isEmpty
          ? null
          : chosenUrl;
      await ref
          .read(lyricsTranslationGatewayProvider)
          .downloadModel(spec.id, customUrl: custom);
      await ref
          .read(
            settingProvider(SettingKeys.lyricsTranslatorHymtModelId).notifier,
          )
          .set(spec.id);
      await ref
          .read(settingProvider(SettingKeys.lyricsTranslatorProvider).notifier)
          .set('hy_mt_local');
      await ref
          .read(settingProvider(SettingKeys.lyricsTranslatorEnabled).notifier)
          .set('true');
      downloadedOk = true;
    } catch (e) {
      if (mounted) {
        final errText = describeCoreErrorDetail(e);
        showFeatureSnack(context, L10n.arb.settingsDownloadFailed(errText));
      }
    } finally {
      if (mounted) {
        setState(() => _busyModels.remove(spec.id));
        _refreshAll();
      }
    }
    if (downloadedOk && mounted) {
      await _startLocalServer(afterDownloadName: spec.displayName);
    }
  }

  Future<void> _deleteModel(core.HyMtModelStatusDto spec) async {
    setState(() => _busyModels.add(spec.id));
    try {
      await ref.read(lyricsTranslationGatewayProvider).deleteModel(spec.id);
      if (mounted) {
        showFeatureSnack(context, L10n.arb.settingsDeleted(spec.fileName));
      }
    } finally {
      if (mounted) {
        setState(() => _busyModels.remove(spec.id));
        _refreshAll();
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const mb = 1024 * 1024;
    if (bytes >= 1024 * mb) {
      return '${(bytes / (1024 * mb)).toStringAsFixed(2)} GB';
    }
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.lekisColors;
    final enabled =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorEnabled)).value ==
        'true';
    final provider =
        ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorProvider))
            .value ??
        'ollama';
    final defaultUrl = provider == 'openai_compatible'
        ? 'https://api.openai.com/v1'
        : 'http://127.0.0.1:11434/v1';
    final defaultModel = provider == 'openai_compatible'
        ? 'gpt-4o-mini'
        : 'hy-mt3-1.8b';
    final baseUrl = ref
        .watch(settingProvider(SettingKeys.lyricsTranslatorBaseUrl))
        .value;
    final model = ref
        .watch(settingProvider(SettingKeys.lyricsTranslatorModel))
        .value;
    final targetLang =
        ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorTargetLang))
            .value ??
        'zh-CN';
    final bilingual =
        ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorBilingual))
            .value !=
        'false';
    final selectedHymt =
        ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorHymtModelId))
            .value ??
        'hy-mt3-1.8b-q4_k_m';
    final llamaPath = ref
        .watch(settingProvider(SettingKeys.lyricsTranslatorLlamaServerPath))
        .value;
    final idleSecs =
        ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorIdleUnloadSecs))
            .value ??
        '300';

    final statusAsync = ref.watch(lyricsTranslationStatusProvider);
    final modelsAsync = ref.watch(hymtModelsProvider);
    final status = statusAsync.value;
    final models = modelsAsync.value ?? const <core.HyMtModelStatusDto>[];
    final anyInstalled = models.any((m) => m.installed);
    final anyDownloading =
        _busyModels.isNotEmpty || models.any((m) => m.downloading);
    _syncPolling(anyDownloading);

    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final showRamWarning =
        (status?.lowMemoryWarning ?? false) ||
        (isAndroid && (status?.systemRamMb ?? 4096) <= 4096);
    final serverRunning = status?.serverRunning == true;
    final llamaMissing =
        status != null && !status.llamaServerAvailable && !serverRunning;

    return SettingsScaffold(
      title: l10n.arb.settingsAiLyricsTranslation,
      actions: [
        IconButton(
          tooltip: l10n.arb.settingsRefresh,
          icon: const Icon(Icons.refresh_rounded),
          onPressed: _refreshAll,
        ),
      ],
      body: SettingsListView(
        children: [
          SettingsSection(
            title: l10n.arb.settingsSwitchTranslationBackend,
            children: [
              SettingsSwitchTile(
                key: const ValueKey('lyrics-tr.enabled'),
                icon: Icons.auto_awesome_outlined,
                title: l10n.arb.settingsEnableAiLyricsTranslation,
                subtitle: l10n.arb.settingsShowTheAiTranslateButton,
                value: enabled,
                onChanged: (on) => _toggleEnabled(
                  on,
                  provider: provider,
                  anyInstalled: anyInstalled,
                  serverRunning: serverRunning,
                ),
              ),
              SettingsDropdownTile<String>(
                key: const ValueKey('lyrics-tr.provider'),
                icon: Icons.smart_toy_outlined,
                title: l10n.arb.settingsProvider,
                subtitle: l10n.arb.settingsTranslatesTheFullSongIn,
                value:
                    const {
                      'ollama',
                      'openai_compatible',
                      'hy_mt_local',
                    }.contains(provider)
                    ? provider
                    : 'ollama',
                choices: [
                  SettingsChoice('ollama', l10n.arb.settingsOllamaLocal),
                  SettingsChoice(
                    'openai_compatible',
                    l10n.arb.settingsOpenaiCompatibleApi,
                  ),
                  SettingsChoice(
                    'hy_mt_local',
                    l10n.arb.settingsLocalHyMt3N1N8B,
                  ),
                ],
                onChanged: (next) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.lyricsTranslatorProvider)
                            .notifier,
                      )
                      .set(next),
                ),
              ),
              SettingsDropdownTile<String>(
                key: const ValueKey('lyrics-tr.target-lang'),
                icon: Icons.translate_rounded,
                title: l10n.arb.settingsTargetLanguage,
                value: kLyricsTargetLanguages.any((e) => e.$1 == targetLang)
                    ? targetLang
                    : 'zh-CN',
                choices: [
                  for (final (code, zh, en) in kLyricsTargetLanguages)
                    SettingsChoice(
                      code,
                      '${lyricsTargetLanguageName(l10n, code, zh, en)} ($code)',
                    ),
                ],
                onChanged: (next) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.lyricsTranslatorTargetLang)
                            .notifier,
                      )
                      .set(next),
                ),
              ),
              SettingsSwitchTile(
                key: const ValueKey('lyrics-tr.bilingual'),
                icon: Icons.view_agenda_outlined,
                title: l10n.arb.settingsBilingualOutput,
                subtitle: l10n.arb.settingsKeepOriginalAndTranslationOn,
                value: bilingual,
                onChanged: (on) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.lyricsTranslatorBilingual)
                            .notifier,
                      )
                      .set(on ? 'true' : 'false'),
                ),
              ),
              if (provider != 'hy_mt_local') ...[
                SettingsTile(
                  key: const ValueKey('lyrics-tr.base-url'),
                  icon: Icons.link_rounded,
                  title: l10n.arb.settingsApiBaseUrl,
                  subtitle: Text(
                    (baseUrl == null || baseUrl.isEmpty) ? defaultUrl : baseUrl,
                  ),
                  chevron: true,
                  onTap: () => _editTextSetting(
                    title: l10n.arb.settingsApiBaseUrl,
                    key: SettingKeys.lyricsTranslatorBaseUrl,
                    initialValue: (baseUrl == null || baseUrl.isEmpty)
                        ? defaultUrl
                        : baseUrl,
                    hint: defaultUrl,
                  ),
                ),
                SettingsTile(
                  key: const ValueKey('lyrics-tr.model'),
                  icon: Icons.memory_rounded,
                  title: l10n.arb.settingsModelName,
                  subtitle: Text(
                    (model == null || model.isEmpty) ? defaultModel : model,
                  ),
                  chevron: true,
                  onTap: () => _editTextSetting(
                    title: l10n.arb.settingsModelName,
                    key: SettingKeys.lyricsTranslatorModel,
                    initialValue: (model == null || model.isEmpty)
                        ? defaultModel
                        : model,
                    hint: defaultModel,
                  ),
                ),
                SettingsTile(
                  key: const ValueKey('lyrics-tr.api-key'),
                  icon: Icons.key_outlined,
                  title: 'API Key',
                  subtitle: Text(
                    status?.hasApiKey == true
                        ? l10n.arb.settingsSavedSecurelyHidden
                        : l10n.arb.settingsNotSetOptionalForOllama,
                  ),
                  chevron: true,
                  onTap: () => _editApiKey(status?.hasApiKey == true),
                ),
              ],
            ],
          ),
          SettingsSection(
            title: l10n.arb.settingsOfflineModelHyMt3N1,
            children: [
              if (showRamWarning)
                SettingsTile(
                  key: const ValueKey('lyrics-tr.low-ram-warning'),
                  icon: Icons.warning_amber_rounded,
                  title: l10n.arb.settingsLowMemoryNoticeN4Gb,
                  subtitle: Text(
                    status?.systemRamMb != null
                        ? l10n.arb.settingsLowMemoryWarningMb(
                            status!.systemRamMb!,
                          )
                        : l10n.arb.settingsLowMemoryWarning,
                    style: TextStyle(color: colors.danger),
                  ),
                ),
              SettingsTile(
                key: const ValueKey('lyrics-tr.server-status'),
                icon: serverRunning
                    ? Icons.play_circle_outline_rounded
                    : Icons.stop_circle_outlined,
                title: l10n.arb.settingsLocalInferenceServer,
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _serverBusy
                          ? l10n.arb.settingsPreparingRuntimeAndStartingLocal
                          : serverRunning
                          ? l10n.arb.settingsLocalServerRunningIdle(
                              status!.serverPort ?? 0,
                              status.serverIdleSecs ?? 0,
                            )
                          : anyInstalled
                          ? l10n.arb.settingsStoppedToggleOnToStart
                          : l10n.arb.settingsNoOfflineModelInstalledAuto,
                    ),
                    if (_serverError != null && _serverError!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: LekisSpacing.xxs),
                        child: Text(
                          _serverError!,
                          style: TextStyle(color: colors.danger),
                        ),
                      ),
                  ],
                ),
                trailing: _serverBusy
                    ? const SizedBox.square(
                        dimension: LekisSpacing.lg,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Switch.adaptive(
                        key: const ValueKey('lyrics-tr.server-switch'),
                        value: serverRunning,
                        onChanged: (serverRunning || anyInstalled)
                            ? _toggleLocalServer
                            : null,
                      ),
              ),
              for (final spec in models)
                SettingsTile(
                  key: ValueKey('lyrics-tr.model.${spec.id}'),
                  icon:
                      (selectedHymt == spec.id || models.length == 1) &&
                          spec.installed
                      ? Icons.check_circle_outline_rounded
                      : Icons.download_for_offline_outlined,
                  title: spec.displayName,
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${spec.license} · ~${spec.approxSizeMb} MB · '
                        '${l10n.arb.settingsOfflineModelLanguagesRam(spec.minRamMb ~/ 1024)}'
                        '${spec.installed ? ' · ${_formatBytes(spec.localBytes)}' : ''}',
                      ),
                      if (spec.downloading)
                        Padding(
                          padding: const EdgeInsets.only(top: LekisSpacing.xxs),
                          child: LinearProgressIndicator(
                            value:
                                (spec.totalBytes != null &&
                                    spec.totalBytes! > 0)
                                ? (spec.downloadedBytes / spec.totalBytes!)
                                      .clamp(0.0, 1.0)
                                : null,
                          ),
                        ),
                      if (spec.error != null && spec.error!.isNotEmpty)
                        Text(
                          spec.error!,
                          style: TextStyle(color: colors.danger),
                        ),
                    ],
                  ),
                  onTap: spec.installed
                      ? () => settingsGuard(
                          context,
                          () => ref
                              .read(
                                settingProvider(
                                  SettingKeys.lyricsTranslatorHymtModelId,
                                ).notifier,
                              )
                              .set(spec.id),
                        )
                      : null,
                  trailing: spec.downloading || _busyModels.contains(spec.id)
                      ? const SizedBox.square(
                          dimension: LekisSpacing.lg,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : spec.installed
                      ? IconButton(
                          tooltip: l10n.arb.settingsDeleteModel,
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _deleteModel(spec),
                        )
                      : TextButton(
                          onPressed: () => _downloadModel(spec),
                          child: Text(l10n.arb.settingsDownloadStart),
                        ),
                ),
              SettingsTile(
                key: const ValueKey('lyrics-tr.llama-path'),
                icon: Icons.terminal_rounded,
                title: l10n.arb.settingsLlamaServerBinaryPath,
                subtitle: Text(
                  (llamaPath != null && llamaPath.isNotEmpty)
                      ? llamaPath
                      : isAndroid
                      ? l10n.arb.settingsAndroidCannotExecuteExternalLlama
                      : llamaMissing
                      ? l10n.arb.settingsNoLocalLlamaServerFound
                      : status?.llamaServerAvailable == true
                      ? l10n.arb.settingsLlamaServerReadyTapTo
                      : l10n.arb.settingsAutoDetectModelsDirApp,
                ),
                chevron: true,
                onTap: () async {
                  await _editTextSetting(
                    title: l10n.arb.settingsLlamaServerPath,
                    key: SettingKeys.lyricsTranslatorLlamaServerPath,
                    initialValue: llamaPath ?? '',
                    hint: 'llama-server',
                  );
                  if (mounted) _refreshAll();
                },
              ),
              SettingsDropdownTile<String>(
                key: const ValueKey('lyrics-tr.idle-unload'),
                icon: Icons.timer_outlined,
                title: l10n.arb.settingsIdleAutoUnload,
                subtitle: l10n.arb.settingsStopLlamaServerAutomaticallyAfter,
                value:
                    const {
                      '60',
                      '180',
                      '300',
                      '900',
                      '1800',
                      '0',
                    }.contains(idleSecs)
                    ? idleSecs
                    : '300',
                choices: [
                  SettingsChoice('60', l10n.arb.settingsN1Minute),
                  SettingsChoice('180', l10n.arb.settingsN3Minutes),
                  SettingsChoice('300', l10n.arb.settingsN5MinutesDefault),
                  SettingsChoice('900', l10n.arb.settingsN15Minutes),
                  SettingsChoice('1800', l10n.arb.settingsN30Minutes),
                  SettingsChoice('0', l10n.arb.settingsNever),
                ],
                onChanged: (next) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(
                          SettingKeys.lyricsTranslatorIdleUnloadSecs,
                        ).notifier,
                      )
                      .set(next),
                ),
              ),
              if (status != null)
                SettingsTile(
                  icon: Icons.folder_outlined,
                  title: l10n.arb.settingsModelsDirectory,
                  subtitle: Text(
                    '${status.modelsDir} (${_formatBytes(status.installedModelsBytes)})',
                  ),
                  trailing: IconButton(
                    tooltip: l10n.arb.pluginCopyPath,
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: status.modelsDir),
                      );
                      if (context.mounted) {
                        showFeatureSnack(context, l10n.arb.settingsPathCopied);
                      }
                    },
                  ),
                ),
              SettingsTile(
                key: const ValueKey('lyrics-tr.disclaimer'),
                icon: Icons.verified_user_outlined,
                title: l10n.arb.settingsThirdPartyModelNotice,
                subtitle: Text(l10n.arb.settingsTheRecommendedHyMt3N1),
              ),
            ],
          ),
          SettingsSection(
            title: l10n.arb.settingsTranslationCache,
            children: [
              SettingsTile(
                key: const ValueKey('lyrics-tr.cache'),
                icon: Icons.storage_outlined,
                title: l10n.arb.settingsPermanentCache,
                subtitle: Text(
                  l10n.arb.settingsCachedTranslationsAvailableOffline(
                    status?.cacheCount ?? 0,
                  ),
                ),
                trailing: TextButton(
                  onPressed: (status?.cacheCount ?? 0) > 0
                      ? () => settingsGuard(context, () async {
                          final removed = await ref
                              .read(lyricsTranslationGatewayProvider)
                              .clearCache();
                          _refreshAll();
                          if (context.mounted) {
                            showFeatureSnack(
                              context,
                              l10n.arb.settingsClearedCachedTranslations(
                                removed,
                              ),
                            );
                          }
                        })
                      : null,
                  child: Text(l10n.arb.cmdPaletteClear),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
