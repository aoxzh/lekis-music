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
        title: l10n.arb.settingsConfigureApiKey(info.name),
        subtitle: l10n.arb.settingsStoredEncryptedInTheOs,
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
                ? l10n.arb.settingsEnterANewKeyTo
                : l10n.arb.settingsPasteYourApiKey,
          ),
        ),
        actions: [
          if (info.hasKey)
            TextButton(
              onPressed: () => Navigator.of(dialog).pop('__delete__'),
              child: Text(
                l10n.arb.settingsClearKey,
                style: TextStyle(color: context.lekisColors.danger),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(l10n.arb.actionSave),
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
        title: l10n.arb.settingsDeleteCustomApi,
        body: Text(l10n.arb.settingsDeleteAndItsSavedSecret(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.arb.playlistDelete),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await settingsGuard(context, () async {
      await ref.read(enrichProvidersGatewayProvider).deleteCustomApi(id: rawId);
      if (mounted) _refresh();
    });
  }

  Future<void> _testProvider(core.EnrichProviderInfoDto info) async {
    final l10n = context.l10n;
    final gateway = ref.read(enrichProvidersGatewayProvider);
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
            if (dialogContext.mounted) setLocal(() => testing = true);
            try {
              final res = await gateway.testProvider(
                providerId: info.id,
                kind: info.kind,
                title: titleCtrl.text.trim(),
                artist: artistCtrl.text.trim(),
                album: albumCtrl.text.trim().isEmpty
                    ? null
                    : albumCtrl.text.trim(),
              );
              if (dialogContext.mounted) setLocal(() => outcome = res);
              if (mounted) _refresh();
            } catch (e) {
              if (dialogContext.mounted) {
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
              }
            } finally {
              if (dialogContext.mounted) setLocal(() => testing = false);
            }
          }

          final colors = dialogContext.lekisColors;
          return LekisPanel(
            title: l10n.arb.settingsTest(info.name),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.arb.settingsTrackTitle,
                  ),
                ),
                const SizedBox(height: LekisSpacing.sm),
                TextField(
                  controller: artistCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.arb.cmdPaletteArtist,
                  ),
                ),
                if (info.kind == 'artwork') ...[
                  const SizedBox(height: LekisSpacing.sm),
                  TextField(
                    controller: albumCtrl,
                    decoration: InputDecoration(
                      labelText: l10n.arb.nowPlayingAlbumOptional,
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
                                ? l10n.arb.settingsOkMsMatches(
                                    outcome!.elapsedMs,
                                    outcome!.matchCount,
                                  )
                                : l10n.arb.settingsFailedMs(outcome!.elapsedMs),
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
                child: Text(l10n.arb.connectClose),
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
                label: Text(l10n.arb.settingsRunTest),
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
        title: l10n.arb.settingsCustomLrclibBaseUrl,
        subtitle: l10n.arb.settingsLeaveBlankToRestoreDefault,
        body: TextField(
          controller: ctrl,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(hintText: 'https://lrclib.net'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(ctrl.text.trim()),
            child: Text(l10n.arb.actionSave),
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
        title: Text(l10n.arb.settingsMetadataCustomApis),
        actions: [
          if (anyCircuitOpen)
            TextButton.icon(
              onPressed: () {
                ref.read(enrichProvidersGatewayProvider).resetCircuitBreakers();
                _refresh();
                showFeatureSnack(
                  context,
                  l10n.arb.settingsProviderCircuitBreakersReset,
                );
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(l10n.arb.settingsResetBreakers),
            ),
          Padding(
            padding: const EdgeInsets.only(right: LekisSpacing.sm),
            child: FilledButton.icon(
              key: const ValueKey('enrich-providers.add-custom'),
              onPressed: () => _addOrEditCustomApi(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(l10n.arb.settingsAddApi),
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
                  label: l10n.arb.settingsArtworkSources,
                  icon: Icons.album_outlined,
                ),
                LekisSegmentItem(
                  value: 'lyrics',
                  label: l10n.arb.settingsLyricsSources,
                  icon: Icons.lyrics_outlined,
                ),
              ],
              selected: _kind,
              onSelected: (v) => setState(() => _kind = v),
            ),
          ),
          if (_kind == 'artwork')
            SettingsSection(
              title: l10n.arb.settingsScrapingStrategy,
              children: [
                SettingsSwitchTile(
                  key: const ValueKey('enrich-providers.nas-embedded'),
                  icon: Icons.image_outlined,
                  title: l10n.arb.settingsExtractEmbeddedCoverFromFirst,
                  subtitle: l10n.arb.settingsReadsOnlyTheFirstTrack,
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
              title: l10n.arb.settingsLyricsSourceOptions,
              children: [
                SettingsTile(
                  icon: Icons.dns_outlined,
                  title: l10n.arb.settingsCustomLrclibMirrorUrl,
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
                  ? l10n.arb.settingsArtworkProvidersHigherPriorityRuns
                  : l10n.arb.settingsLyricsProvidersHigherPriorityRuns,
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
        _StatusPill(label: l10n.arb.settingsCustomApi, color: colors.accent)
      else if (info.requiresKey)
        _StatusPill(
          label: info.hasKey
              ? l10n.arb.settingsKeySaved
              : l10n.arb.settingsApiKeyNeeded,
          color: info.hasKey ? colors.accent : colors.onSurfaceVariant,
        )
      else if (info.optionalKey && info.hasKey)
        _StatusPill(label: l10n.arb.settingsPrivateKey, color: colors.accent),
      if (info.circuitOpen)
        _StatusPill(label: l10n.arb.settingsCircuitOpen, color: colors.danger),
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
                tooltip: l10n.arb.settingsMoveUp,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: canMoveUp ? onMoveUp : null,
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
              IconButton.outlined(
                tooltip: l10n.arb.settingsMoveDown,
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
                        ? l10n.arb.settingsUpdateKey
                        : l10n.arb.settingsSetApiKey,
                  ),
                ),
              if (onEditCustom != null)
                OutlinedButton.icon(
                  onPressed: onEditCustom,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(l10n.arb.sourcesEdit),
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
                    l10n.arb.playlistDelete,
                    style: TextStyle(color: colors.danger),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: onTest,
                icon: const Icon(Icons.bolt_rounded, size: 16),
                label: Text(l10n.arb.settingsTest2),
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
