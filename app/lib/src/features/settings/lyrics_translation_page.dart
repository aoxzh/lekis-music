// AI 歌词翻译设置页（OpenAI 兼容 / Ollama / 本地离线 HY-MT 1.8B GGUF）。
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
            child: Text(L10n.tr('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(L10n.tr('保存', 'Save')),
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
        title: L10n.tr('翻译接口 API Key', 'Translator API Key'),
        subtitle: L10n.tr(
          '密钥仅加密保存在系统钥匙串中，绝不以明文存储或回显。',
          'Stored encrypted in the OS credential store; never saved in plaintext or displayed back.',
        ),
        body: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: hasExisting
                ? L10n.tr('输入新密钥以覆盖', 'Enter a new key to replace')
                : 'sk-...',
          ),
        ),
        actions: [
          if (hasExisting)
            TextButton(
              onPressed: () => Navigator.of(dialog).pop('__delete__'),
              child: Text(
                L10n.tr('清除密钥', 'Clear Key'),
                style: TextStyle(color: context.lekisColors.danger),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(L10n.tr('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(L10n.tr('保存', 'Save')),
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
          showFeatureSnack(context, L10n.tr('已清除 API Key', 'API key cleared'));
        }
      } else if (action.isNotEmpty) {
        await gw.saveApiKey(action);
        if (mounted) {
          showFeatureSnack(context, L10n.tr('API Key 已加密保存', 'API key saved'));
        }
      }
      _refreshAll();
    });
  }

  Future<void> _downloadModel(core.HyMtModelStatusDto spec) async {
    final urlCtrl = TextEditingController(text: spec.defaultUrl);
    final chosenUrl = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: L10n.tr('下载离线模型', 'Download Offline Model'),
        subtitle:
            '${spec.displayName} · ~${spec.approxSizeMb} MB (${spec.license})',
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L10n.tr(
                '模型不内置于安装包，仅按需下载到本机数据目录；可替换为自定义镜像链接。',
                'Models are downloaded on demand into app data. You may replace the URL with a mirror.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: LekisSpacing.sm),
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: L10n.tr('下载地址（可选镜像）', 'Download URL (optional mirror)'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(L10n.tr('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(urlCtrl.text.trim()),
            child: Text(L10n.tr('开始下载', 'Download')),
          ),
        ],
      ),
    );
    urlCtrl.dispose();
    if (chosenUrl == null || !mounted) return;
    setState(() => _busyModels.add(spec.id));
    _syncPolling(true);
    try {
      final custom = chosenUrl == spec.defaultUrl || chosenUrl.isEmpty
          ? null
          : chosenUrl;
      await ref
          .read(lyricsTranslationGatewayProvider)
          .downloadModel(spec.id, customUrl: custom);
      await ref
          .read(settingProvider(SettingKeys.lyricsTranslatorHymtModelId).notifier)
          .set(spec.id);
      if (mounted) {
        showFeatureSnack(
          context,
          L10n.tr('模型下载完成：${spec.fileName}', 'Downloaded ${spec.fileName}'),
        );
      }
    } catch (e) {
      if (mounted) {
        showFeatureSnack(
          context,
          L10n.tr('模型下载失败：$e', 'Download failed: $e'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busyModels.remove(spec.id));
        _refreshAll();
      }
    }
  }

  Future<void> _deleteModel(core.HyMtModelStatusDto spec) async {
    setState(() => _busyModels.add(spec.id));
    try {
      await ref.read(lyricsTranslationGatewayProvider).deleteModel(spec.id);
      if (mounted) {
        showFeatureSnack(
          context,
          L10n.tr('已删除模型：${spec.fileName}', 'Deleted ${spec.fileName}'),
        );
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
    final provider =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorProvider)).value ??
        'ollama';
    final defaultUrl = provider == 'openai_compatible'
        ? 'https://api.openai.com/v1'
        : 'http://127.0.0.1:11434/v1';
    final defaultModel =
        provider == 'openai_compatible' ? 'gpt-4o-mini' : 'hy-mt1.5-1.8b';
    final baseUrl =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorBaseUrl)).value;
    final model =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorModel)).value;
    final targetLang =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorTargetLang)).value ??
        'zh-CN';
    final bilingual =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorBilingual)).value !=
        'false';
    final selectedHymt =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorHymtModelId)).value ??
        'hy-mt1.5-1.8b-q4_k_m';
    final llamaPath = ref
        .watch(settingProvider(SettingKeys.lyricsTranslatorLlamaServerPath))
        .value;
    final idleSecs = ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorIdleUnloadSecs))
            .value ??
        '300';

    final statusAsync = ref.watch(lyricsTranslationStatusProvider);
    final modelsAsync = ref.watch(hymtModelsProvider);
    final status = statusAsync.value;
    final models = modelsAsync.value ?? const <core.HyMtModelStatusDto>[];
    final anyDownloading =
        _busyModels.isNotEmpty || models.any((m) => m.downloading);
    _syncPolling(anyDownloading);

    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final showRamWarning = (status?.lowMemoryWarning ?? false) ||
        (isAndroid && (status?.systemRamMb ?? 4096) <= 4096);

    return SettingsScaffold(
      title: l10n.pick('AI 歌词翻译', 'AI Lyrics Translation'),
      actions: [
        IconButton(
          tooltip: l10n.pick('刷新状态', 'Refresh'),
          icon: const Icon(Icons.refresh_rounded),
          onPressed: _refreshAll,
        ),
      ],
      body: SettingsListView(
        children: [
          SettingsSection(
            title: l10n.pick('翻译后端', 'Translation Backend'),
            children: [
              SettingsDropdownTile<String>(
                key: const ValueKey('lyrics-tr.provider'),
                icon: Icons.smart_toy_outlined,
                title: l10n.pick('提供方', 'Provider'),
                subtitle: l10n.pick(
                  '整首歌作为上下文一次翻译，保留 LRC 时间戳并永久缓存到本机 SQLite。',
                  'Translates the full song in one pass, preserves LRC timestamps, and caches permanently in SQLite.',
                ),
                value: const {'ollama', 'openai_compatible', 'hy_mt_local'}
                        .contains(provider)
                    ? provider
                    : 'ollama',
                choices: [
                  SettingsChoice('ollama', l10n.pick('Ollama（本地）', 'Ollama (Local)')),
                  SettingsChoice(
                    'openai_compatible',
                    l10n.pick('OpenAI 兼容接口', 'OpenAI-Compatible API'),
                  ),
                  SettingsChoice(
                    'hy_mt_local',
                    l10n.pick('本地 HY-MT 1.8B (GGUF)', 'Local HY-MT 1.8B (GGUF)'),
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
                title: l10n.pick('目标语言', 'Target Language'),
                value: kLyricsTargetLanguages.any((e) => e.$1 == targetLang)
                    ? targetLang
                    : 'zh-CN',
                choices: [
                  for (final (code, zh, en) in kLyricsTargetLanguages)
                    SettingsChoice(code, l10n.pick('$zh ($code)', '$en ($code)')),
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
                title: l10n.pick('双语对照输出', 'Bilingual Output'),
                subtitle: l10n.pick(
                  '同一时间戳保留原文与译文；关闭后仅显示译文。',
                  'Keep original and translation on matching timestamps; turn off for translation only.',
                ),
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
                  title: l10n.pick('接口地址 (Base URL)', 'API Base URL'),
                  subtitle: Text(
                    (baseUrl == null || baseUrl.isEmpty) ? defaultUrl : baseUrl,
                  ),
                  chevron: true,
                  onTap: () => _editTextSetting(
                    title: l10n.pick('接口地址 (Base URL)', 'API Base URL'),
                    key: SettingKeys.lyricsTranslatorBaseUrl,
                    initialValue:
                        (baseUrl == null || baseUrl.isEmpty) ? defaultUrl : baseUrl,
                    hint: defaultUrl,
                  ),
                ),
                SettingsTile(
                  key: const ValueKey('lyrics-tr.model'),
                  icon: Icons.memory_rounded,
                  title: l10n.pick('模型名称', 'Model Name'),
                  subtitle: Text(
                    (model == null || model.isEmpty) ? defaultModel : model,
                  ),
                  chevron: true,
                  onTap: () => _editTextSetting(
                    title: l10n.pick('模型名称', 'Model Name'),
                    key: SettingKeys.lyricsTranslatorModel,
                    initialValue:
                        (model == null || model.isEmpty) ? defaultModel : model,
                    hint: defaultModel,
                  ),
                ),
                SettingsTile(
                  key: const ValueKey('lyrics-tr.api-key'),
                  icon: Icons.key_outlined,
                  title: 'API Key',
                  subtitle: Text(
                    status?.hasApiKey == true
                        ? l10n.pick('已加密保存（不会回显）', 'Saved securely (hidden)')
                        : l10n.pick('未设置（本地 Ollama 可留空）', 'Not set (optional for Ollama)'),
                  ),
                  chevron: true,
                  onTap: () => _editApiKey(status?.hasApiKey == true),
                ),
              ],
            ],
          ),
          SettingsSection(
            title: l10n.pick('离线模型 · 混元 HY-MT 1.8B', 'Offline Models · HY-MT 1.8B'),
            children: [
              if (showRamWarning)
                SettingsTile(
                  key: const ValueKey('lyrics-tr.low-ram-warning'),
                  icon: Icons.warning_amber_rounded,
                  title: l10n.pick('低内存设备提示（≤ 4 GB）', 'Low-Memory Notice (≤ 4 GB)'),
                  subtitle: Text(
                    l10n.pick(
                      '检测到当前设备内存偏小${status?.systemRamMb != null ? '（${status!.systemRamMb} MB）' : ''}。建议优先选择 IQ2_XXS 轻量量化或改用远端 OpenAI 兼容 / Ollama 接口，避免后台 OOM。',
                      'Device memory is limited${status?.systemRamMb != null ? ' (${status!.systemRamMb} MB)' : ''}. Prefer IQ2_XXS or a remote OpenAI-compatible / Ollama endpoint to avoid OOM.',
                    ),
                    style: TextStyle(color: colors.danger),
                  ),
                ),
              SettingsTile(
                key: const ValueKey('lyrics-tr.llama-path'),
                icon: Icons.terminal_rounded,
                title: l10n.pick('llama-server 路径', 'llama-server Binary Path'),
                subtitle: Text(
                  (llamaPath == null || llamaPath.isEmpty)
                      ? l10n.pick('自动检测（模型目录 / 程序目录 / PATH）', 'Auto-detect (models dir / app dir / PATH)')
                      : llamaPath,
                ),
                chevron: true,
                onTap: () => _editTextSetting(
                  title: l10n.pick('llama-server 可执行文件路径', 'llama-server Path'),
                  key: SettingKeys.lyricsTranslatorLlamaServerPath,
                  initialValue: llamaPath ?? '',
                  hint: 'llama-server',
                ),
              ),
              SettingsDropdownTile<String>(
                key: const ValueKey('lyrics-tr.idle-unload'),
                icon: Icons.timer_outlined,
                title: l10n.pick('空闲自动卸载', 'Idle Auto-Unload'),
                subtitle: l10n.pick(
                  '翻译完成后超过设定时间自动关闭 llama-server 释放内存。',
                  'Stop llama-server automatically after inactivity to reclaim RAM.',
                ),
                value: const {'60', '180', '300', '900', '1800', '0'}
                        .contains(idleSecs)
                    ? idleSecs
                    : '300',
                choices: [
                  SettingsChoice('60', l10n.pick('1 分钟', '1 minute')),
                  SettingsChoice('180', l10n.pick('3 分钟', '3 minutes')),
                  SettingsChoice('300', l10n.pick('5 分钟（默认）', '5 minutes (default)')),
                  SettingsChoice('900', l10n.pick('15 分钟', '15 minutes')),
                  SettingsChoice('1800', l10n.pick('30 分钟', '30 minutes')),
                  SettingsChoice('0', l10n.pick('不自动卸载', 'Never')),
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
              SettingsTile(
                key: const ValueKey('lyrics-tr.server-status'),
                icon: status?.serverRunning == true
                    ? Icons.play_circle_outline_rounded
                    : Icons.stop_circle_outlined,
                title: l10n.pick('本地推理进程状态', 'Local Server Status'),
                subtitle: Text(
                  status?.serverRunning == true
                      ? l10n.pick(
                          '运行中 · 127.0.0.1:${status!.serverPort ?? 0} · 已空闲 ${status.serverIdleSecs ?? 0} 秒',
                          'Running · 127.0.0.1:${status.serverPort ?? 0} · idle ${status.serverIdleSecs ?? 0}s',
                        )
                      : l10n.pick('未启动（翻译时按需拉起）', 'Stopped (launches on demand)'),
                ),
                trailing: status?.serverRunning == true
                    ? TextButton(
                        onPressed: () => settingsGuard(context, () async {
                          await ref
                              .read(lyricsTranslationGatewayProvider)
                              .stopServer();
                          _refreshAll();
                        }),
                        child: Text(l10n.pick('卸载', 'Stop')),
                      )
                    : null,
              ),
              for (final spec in models)
                SettingsTile(
                  key: ValueKey('lyrics-tr.model.${spec.id}'),
                  icon: selectedHymt == spec.id
                      ? Icons.radio_button_checked_rounded
                      : Icons.download_for_offline_outlined,
                  title: spec.displayName,
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${spec.license} · ~${spec.approxSizeMb} MB · '
                        '${l10n.pick('建议内存 ≥ ${spec.minRamMb ~/ 1024} GB', 'Rec. RAM ≥ ${spec.minRamMb ~/ 1024} GB')}'
                        '${spec.installed ? ' · ${_formatBytes(spec.localBytes)}' : ''}',
                      ),
                      if (spec.downloading)
                        Padding(
                          padding: const EdgeInsets.only(top: LekisSpacing.xxs),
                          child: LinearProgressIndicator(
                            value: (spec.totalBytes != null && spec.totalBytes! > 0)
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
                              tooltip: l10n.pick('删除模型', 'Delete Model'),
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => _deleteModel(spec),
                            )
                          : TextButton(
                              onPressed: () => _downloadModel(spec),
                              child: Text(l10n.pick('下载', 'Download')),
                            ),
                ),
              if (status != null)
                SettingsTile(
                  icon: Icons.folder_outlined,
                  title: l10n.pick('模型存放目录', 'Models Directory'),
                  subtitle: Text(
                    '${status.modelsDir} (${_formatBytes(status.installedModelsBytes)})',
                  ),
                  trailing: IconButton(
                    tooltip: l10n.pick('复制路径', 'Copy Path'),
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: status.modelsDir),
                      );
                      if (context.mounted) {
                        showFeatureSnack(
                          context,
                          l10n.pick('已复制目录路径', 'Path copied'),
                        );
                      }
                    },
                  ),
                ),
            ],
          ),
          SettingsSection(
            title: l10n.pick('翻译缓存', 'Translation Cache'),
            children: [
              SettingsTile(
                key: const ValueKey('lyrics-tr.cache'),
                icon: Icons.storage_outlined,
                title: l10n.pick('永久翻译缓存', 'Permanent Cache'),
                subtitle: Text(
                  l10n.pick(
                    '已缓存 ${status?.cacheCount ?? 0} 首歌词翻译（离线可直接复用）',
                    '${status?.cacheCount ?? 0} cached translations (available offline)',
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
                                l10n.pick(
                                  '已清空 $removed 条翻译缓存',
                                  'Cleared $removed cached translations',
                                ),
                              );
                            }
                          })
                      : null,
                  child: Text(l10n.pick('清空', 'Clear')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
