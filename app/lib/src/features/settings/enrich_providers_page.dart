// 高级设置 › 元数据与自定义 API 源（Jellyfin 风格提供方优先级、API Key 与自定义 HTTP API）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/sources/common.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

import 'custom_enrich_api_sheet.dart';
import 'enrich_providers_gateway.dart';
import 'settings_guard.dart';
import 'settings_providers.dart';
import 'widgets/settings_widgets.dart';

class EnrichProvidersPage extends ConsumerStatefulWidget {
  const EnrichProvidersPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const EnrichProvidersPage());

  @override
  ConsumerState<EnrichProvidersPage> createState() =>
      _EnrichProvidersPageState();
}

class _EnrichProvidersPageState extends ConsumerState<EnrichProvidersPage> {
  String _kind = 'artwork';

  void _refresh() {
    ref.invalidate(enrichProvidersStatusProvider);
    ref.invalidate(customEnrichApisProvider);
  }

  Future<void> _saveKindPrefs(List<core.EnrichProviderInfoDto> kindList) async {
    final disabled = [
      for (final p in kindList)
        if (!p.enabled) p.id,
    ];
    final order = [for (final p in kindList) p.id];
    await settingsGuard(context, () async {
      await ref
          .read(enrichProvidersGatewayProvider)
          .saveProviderPrefs(
            kind: _kind,
            disabledIds: disabled,
            orderIds: order,
          );
      _refresh();
    });
  }

  Future<void> _toggleProvider(
    List<core.EnrichProviderInfoDto> kindList,
    int index,
    bool enabled,
  ) async {
    final item = kindList[index];
    if (item.isCustom) {
      final rawId = item.id.replaceFirst('custom:', '');
      final customList = ref.read(customEnrichApisProvider).value ?? const [];
      final found = customList.where((c) => c.id == rawId).firstOrNull;
      if (found != null) {
        await settingsGuard(context, () async {
          await ref
              .read(enrichProvidersGatewayProvider)
              .upsertCustomApi(
                config: core.CustomEnrichApiDto(
                  id: found.id,
                  name: found.name,
                  kind: found.kind,
                  enabled: enabled,
                  method: found.method,
                  urlTemplate: found.urlTemplate,
                  bodyTemplate: found.bodyTemplate,
                  authMode: found.authMode,
                  authParamName: found.authParamName,
                  extraHeaders: found.extraHeaders,
                  responseMode: found.responseMode,
                  responsePath: found.responsePath,
                  confidence: found.confidence,
                ),
              );
          _refresh();
        });
        return;
      }
    }
    final updated = [
      for (var i = 0; i < kindList.length; i++)
        i == index
            ? core.EnrichProviderInfoDto(
                id: kindList[i].id,
                name: kindList[i].name,
                kind: kindList[i].kind,
                enabled: enabled,
                priority: kindList[i].priority,
                requiresKey: kindList[i].requiresKey,
                optionalKey: kindList[i].optionalKey,
                hasKey: kindList[i].hasKey,
                circuitOpen: kindList[i].circuitOpen,
                isCustom: kindList[i].isCustom,
                description: kindList[i].description,
              )
            : kindList[i],
    ];
    await _saveKindPrefs(updated);
  }

  Future<void> _moveProvider(
    List<core.EnrichProviderInfoDto> kindList,
    int index,
    int delta,
  ) async {
    final target = index + delta;
    if (target < 0 || target >= kindList.length) return;
    final copy = [...kindList];
    final moved = copy.removeAt(index);
    copy.insert(target, moved);
    await _saveKindPrefs(copy);
  }

  Future<void> _configureBuiltinKey(core.EnrichProviderInfoDto info) async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    final action = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick(
          '配置 ${info.name} API Key',
          'Configure ${info.name} API Key',
        ),
        subtitle: l10n.pick(
          '密钥仅加密存入系统钥匙串，绝不写入明文配置或回显。',
          'Stored encrypted in the OS credential store; never saved in plaintext or displayed back.',
        ),
        body: TextField(
          key: const ValueKey('enrich-provider.key-field'),
          controller: controller,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: info.id == 'discogs'
                ? 'Personal Access Token'
                : 'API Key',
            hintText: info.hasKey
                ? l10n.pick('输入新密钥以覆盖', 'Enter a new key to replace')
                : l10n.pick('粘贴你的 API Key', 'Paste your API key'),
          ),
        ),
        actions: [
          if (info.hasKey)
            TextButton(
              onPressed: () => Navigator.of(dialog).pop('__delete__'),
              child: Text(
                l10n.pick('清除密钥', 'Clear Key'),
                style: TextStyle(color: context.lekisColors.danger),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(l10n.pick('保存', 'Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (action == null || !mounted) return;
    final gateway = ref.read(enrichProvidersGatewayProvider);
    await settingsGuard(context, () async {
      if (action == '__delete__') {
        await gateway.deleteProviderKey(providerId: info.id);
      } else if (action.isNotEmpty) {
        await gateway.saveProviderKey(providerId: info.id, secret: action);
      }
      _refresh();
    });
  }

  Future<void> _addOrEditCustomApi({
    core.CustomEnrichApiDto? existing,
    bool hasExistingSecret = false,
  }) async {
    final result = await showCustomEnrichApiSheet(
      context,
      existing: existing,
      defaultKind: _kind,
      hasExistingSecret: hasExistingSecret,
    );
    if (result == null || !mounted) return;
    final gateway = ref.read(enrichProvidersGatewayProvider);
    await settingsGuard(context, () async {
      await gateway.upsertCustomApi(
        config: result.config,
        secret: result.secret,
      );
      _refresh();
    });
  }

  Future<void> _deleteCustomApi(String rawId, String name) async {
    final l10n = context.l10n;
    final confirm = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick('删除自定义源', 'Delete Custom API'),
        body: Text(
          l10n.pick(
            '确定删除「$name」及其保存的密钥吗？',
            'Delete "$name" and its saved secret?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.pick('删除', 'Delete')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await settingsGuard(context, () async {
      await ref.read(enrichProvidersGatewayProvider).deleteCustomApi(id: rawId);
      _refresh();
    });
  }

  Future<void> _testProvider(core.EnrichProviderInfoDto info) async {
    final l10n = context.l10n;
    final titleCtrl = TextEditingController(text: '晴天');
    final artistCtrl = TextEditingController(text: '周杰伦');
    final albumCtrl = TextEditingController(text: '叶惠美');
    core.EnrichProviderTestResultDto? outcome;
    var testing = false;

    await showLekisPanel<void>(
      context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialogContext, setLocal) {
          Future<void> runTest() async {
            if (testing) return;
            setLocal(() => testing = true);
            try {
              final res = await ref
                  .read(enrichProvidersGatewayProvider)
                  .testProvider(
                    providerId: info.id,
                    kind: info.kind,
                    title: titleCtrl.text.trim(),
                    artist: artistCtrl.text.trim(),
                    album: albumCtrl.text.trim().isEmpty
                        ? null
                        : albumCtrl.text.trim(),
                  );
              setLocal(() => outcome = res);
              _refresh();
            } catch (e) {
              setLocal(
                () => outcome = core.EnrichProviderTestResultDto(
                  providerId: info.id,
                  kind: info.kind,
                  ok: false,
                  elapsedMs: BigInt.zero,
                  matchCount: 0,
                  error: describeCoreError(e),
                ),
              );
            } finally {
              setLocal(() => testing = false);
            }
          }

          final colors = dialogContext.lekisColors;
          return LekisPanel(
            title: l10n.pick('测试 ${info.name}', 'Test ${info.name}'),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.pick('歌曲名', 'Track Title'),
                  ),
                ),
                const SizedBox(height: LekisSpacing.sm),
                TextField(
                  controller: artistCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.pick('艺人', 'Artist'),
                  ),
                ),
                if (info.kind == 'artwork') ...[
                  const SizedBox(height: LekisSpacing.sm),
                  TextField(
                    controller: albumCtrl,
                    decoration: InputDecoration(
                      labelText: l10n.pick('专辑（可选）', 'Album (optional)'),
                    ),
                  ),
                ],
                if (outcome != null) ...[
                  const SizedBox(height: LekisSpacing.md),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceVariant.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(LekisRadius.sm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(LekisSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            outcome!.ok
                                ? l10n.pick(
                                    '成功 · ${outcome!.elapsedMs} ms · 命中 ${outcome!.matchCount} 条',
                                    'OK · ${outcome!.elapsedMs} ms · ${outcome!.matchCount} matches',
                                  )
                                : l10n.pick(
                                    '失败 · ${outcome!.elapsedMs} ms',
                                    'Failed · ${outcome!.elapsedMs} ms',
                                  ),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: outcome!.ok
                                  ? colors.accent
                                  : colors.danger,
                            ),
                          ),
                          if (outcome!.preview != null &&
                              outcome!.preview!.isNotEmpty) ...[
                            const SizedBox(height: LekisSpacing.xs),
                            Text(
                              outcome!.preview!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(dialogContext)
                                  .textTheme
                                  .bodySmall,
                            ),
                          ],
                          if (outcome!.error != null &&
                              outcome!.error!.isNotEmpty) ...[
                            const SizedBox(height: LekisSpacing.xs),
                            Text(
                              outcome!.error!,
                              style: Theme.of(dialogContext).textTheme.bodySmall
                                  ?.copyWith(color: colors.danger),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialog).pop(),
                child: Text(l10n.pick('关闭', 'Close')),
              ),
              FilledButton.icon(
                onPressed: testing ? null : runTest,
                icon: testing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(l10n.pick('开始测试', 'Run Test')),
              ),
            ],
          );
        },
      ),
    );
    titleCtrl.dispose();
    artistCtrl.dispose();
    albumCtrl.dispose();
  }

  Future<void> _editLrclibUrl(String current) async {
    final l10n = context.l10n;
    final ctrl = TextEditingController(text: current);
    final saved = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick('自定义 LRCLIB 镜像地址', 'Custom LRCLIB Base URL'),
        subtitle: l10n.pick(
          '留空恢复官方默认地址 https://lrclib.net',
          'Leave blank to restore default https://lrclib.net',
        ),
        body: TextField(
          controller: ctrl,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(hintText: 'https://lrclib.net'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(ctrl.text.trim()),
            child: Text(l10n.pick('保存', 'Save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null || !mounted) return;
    await settingsGuard(
      context,
      () => ref
          .read(settingProvider(SettingKeys.lrclibBaseUrl).notifier)
          .set(saved),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusAsync = ref.watch(enrichProvidersStatusProvider);
    final customApis = ref.watch(customEnrichApisProvider).value ?? const [];
    final nasEmbedded =
        ref.watch(settingProvider(SettingKeys.nasEmbeddedArtwork)).value !=
        'false';
    final lrclibUrl =
        ref.watch(settingProvider(SettingKeys.lrclibBaseUrl)).value ?? '';

    final allProviders =
        statusAsync.value ?? const <core.EnrichProviderInfoDto>[];
    final kindList = [
      for (final p in allProviders)
        if (p.kind == _kind) p,
    ];
    final anyCircuitOpen = allProviders.any((p) => p.circuitOpen);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.pick('元数据与自定义 API 源', 'Metadata & Custom APIs')),
        actions: [
          if (anyCircuitOpen)
            TextButton.icon(
              onPressed: () {
                ref.read(enrichProvidersGatewayProvider).resetCircuitBreakers();
                _refresh();
                showFeatureSnack(
                  context,
                  l10n.pick('已重置提供方熔断状态', 'Provider circuit breakers reset'),
                );
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(l10n.pick('重置熔断', 'Reset Breakers')),
            ),
          Padding(
            padding: const EdgeInsets.only(right: LekisSpacing.sm),
            child: FilledButton.icon(
              key: const ValueKey('enrich-providers.add-custom'),
              onPressed: () => _addOrEditCustomApi(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(l10n.pick('添加 API', 'Add API')),
            ),
          ),
        ],
      ),
      body: SettingsListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              LekisSpacing.lg,
              LekisSpacing.md,
              LekisSpacing.lg,
              LekisSpacing.sm,
            ),
            child: LekisSegmentedControl<String>(
              segments: [
                LekisSegmentItem(
                  value: 'artwork',
                  label: l10n.pick('专辑封面源', 'Artwork Sources'),
                  icon: Icons.album_outlined,
                ),
                LekisSegmentItem(
                  value: 'lyrics',
                  label: l10n.pick('歌词源', 'Lyrics Sources'),
                  icon: Icons.lyrics_outlined,
                ),
              ],
              selected: _kind,
              onSelected: (v) => setState(() => _kind = v),
            ),
          ),
          if (_kind == 'artwork')
            SettingsSection(
              title: l10n.pick('刮削策略（类 Jellyfin 加速）', 'Scraping Strategy'),
              children: [
                SettingsSwitchTile(
                  key: const ValueKey('enrich-providers.nas-embedded'),
                  icon: Icons.image_outlined,
                  title: l10n.pick(
                    'NAS 每专辑抽首曲提取内嵌封面',
                    'Extract Embedded Cover from First NAS Album Track',
                  ),
                  subtitle: l10n.pick(
                    '目录缺少 cover.jpg 时只轻读专辑第 1 首歌的文件头，减少联网封面补全',
                    'Reads only the first track header per NAS album when no cover.jpg sidecar exists',
                  ),
                  value: nasEmbedded,
                  onChanged: (v) => settingsGuard(
                    context,
                    () => ref
                        .read(
                          settingProvider(SettingKeys.nasEmbeddedArtwork)
                              .notifier,
                        )
                        .set(v ? 'true' : 'false'),
                  ),
                ),
              ],
            )
          else
            SettingsSection(
              title: l10n.pick('歌词源高级选项', 'Lyrics Source Options'),
              children: [
                SettingsTile(
                  icon: Icons.dns_outlined,
                  title: l10n.pick(
                    'LRCLIB 自定义镜像地址',
                    'Custom LRCLIB Mirror URL',
                  ),
                  subtitle: Text(
                    lrclibUrl.isEmpty ? 'https://lrclib.net' : lrclibUrl,
                  ),
                  chevron: true,
                  onTap: () => _editLrclibUrl(lrclibUrl),
                ),
              ],
            ),
          if (statusAsync.isLoading && allProviders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(LekisSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            SettingsSection(
              title: _kind == 'artwork'
                  ? l10n.pick(
                      '专辑封面提供方优先级（靠前优先并发）',
                      'Artwork Providers (Higher Priority Runs First)',
                    )
                  : l10n.pick(
                      '歌词提供方优先级（靠前优先）',
                      'Lyrics Providers (Higher Priority Runs First)',
                    ),
              children: [
                for (var i = 0; i < kindList.length; i++)
                  _ProviderRow(
                    info: kindList[i],
                    canMoveUp: i > 0,
                    canMoveDown: i + 1 < kindList.length,
                    onToggle: (v) => _toggleProvider(kindList, i, v),
                    onMoveUp: () => _moveProvider(kindList, i, -1),
                    onMoveDown: () => _moveProvider(kindList, i, 1),
                    onConfigureKey:
                        (!kindList[i].isCustom &&
                            (kindList[i].requiresKey ||
                                kindList[i].optionalKey))
                        ? () => _configureBuiltinKey(kindList[i])
                        : null,
                    onEditCustom: kindList[i].isCustom
                        ? () {
                            final rawId = kindList[i].id.replaceFirst(
                              'custom:',
                              '',
                            );
                            final cfg = customApis
                                .where((c) => c.id == rawId)
                                .firstOrNull;
                            if (cfg != null) {
                              _addOrEditCustomApi(
                                existing: cfg,
                                hasExistingSecret: kindList[i].hasKey,
                              );
                            }
                          }
                        : null,
                    onDeleteCustom: kindList[i].isCustom
                        ? () => _deleteCustomApi(
                            kindList[i].id.replaceFirst('custom:', ''),
                            kindList[i].name,
                          )
                        : null,
                    onTest: () => _testProvider(kindList[i]),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.info,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggle,
    required this.onMoveUp,
    required this.onMoveDown,
    this.onConfigureKey,
    this.onEditCustom,
    this.onDeleteCustom,
    required this.onTest,
  });

  final core.EnrichProviderInfoDto info;
  final bool canMoveUp;
  final bool canMoveDown;
  final ValueChanged<bool> onToggle;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback? onConfigureKey;
  final VoidCallback? onEditCustom;
  final VoidCallback? onDeleteCustom;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.lekisColors;
    final theme = Theme.of(context);

    final badges = <Widget>[
      if (info.isCustom)
        _StatusPill(
          label: l10n.pick('自定义 API', 'Custom API'),
          color: colors.accent,
        )
      else if (info.requiresKey)
        _StatusPill(
          label: info.hasKey
              ? l10n.pick('已配置 Key', 'Key Saved')
              : l10n.pick('需 API Key', 'API Key Needed'),
          color: info.hasKey ? colors.accent : colors.onSurfaceVariant,
        )
      else if (info.optionalKey && info.hasKey)
        _StatusPill(
          label: l10n.pick('私有 Key', 'Private Key'),
          color: colors.accent,
        ),
      if (info.circuitOpen)
        _StatusPill(
          label: l10n.pick('已熔断', 'Circuit Open'),
          color: colors.danger,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.md,
        vertical: LekisSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: LekisSpacing.xs,
                      runSpacing: LekisSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          info.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        ...badges,
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      info.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: LekisSpacing.xs),
              Switch.adaptive(value: info.enabled, onChanged: onToggle),
            ],
          ),
          const SizedBox(height: LekisSpacing.xs),
          Wrap(
            spacing: LekisSpacing.xs,
            runSpacing: LekisSpacing.xs,
            children: [
              IconButton.outlined(
                tooltip: l10n.pick('上移优先级', 'Move Up'),
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: canMoveUp ? onMoveUp : null,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
              IconButton.outlined(
                tooltip: l10n.pick('下移优先级', 'Move Down'),
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: canMoveDown ? onMoveDown : null,
                icon: const Icon(Icons.arrow_downward_rounded),
              ),
              if (onConfigureKey != null)
                OutlinedButton.icon(
                  onPressed: onConfigureKey,
                  icon: const Icon(Icons.key_rounded, size: 16),
                  label: Text(
                    info.hasKey
                        ? l10n.pick('更新 Key', 'Update Key')
                        : l10n.pick('配置 Key', 'Set API Key'),
                  ),
                ),
              if (onEditCustom != null)
                OutlinedButton.icon(
                  onPressed: onEditCustom,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(l10n.pick('编辑', 'Edit')),
                ),
              if (onDeleteCustom != null)
                OutlinedButton.icon(
                  onPressed: onDeleteCustom,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 16,
                    color: colors.danger,
                  ),
                  label: Text(
                    l10n.pick('删除', 'Delete'),
                    style: TextStyle(color: colors.danger),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: onTest,
                icon: const Icon(Icons.bolt_rounded, size: 16),
                label: Text(l10n.pick('测试', 'Test')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(LekisRadius.xs),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
