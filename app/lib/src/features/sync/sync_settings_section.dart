// 设置 > 多设备同步（SYN-*）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../settings/widgets/settings_widgets.dart';
import '../sources/common.dart' show describeCoreError, showFeatureSnack;
import '../sources/sources_providers.dart';
import 'sync_providers.dart';
import 'sync_strings.dart';

/// 多设备同步设置页的全部段落。
List<Widget> buildSyncSettingsSections() => const [
  _SyncChannelSection(),
  _HttpSyncSection(),
  _SyncStatusSection(),
];

class _SyncChannelSection extends ConsumerWidget {
  const _SyncChannelSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider).value;
    final sources =
        ref.watch(sourcesProvider).value ?? const <SourceConfigDto>[];
    final eligible = [
      for (final s in sources)
        if (s.id != null && isSyncCapableSource(s.kind)) s,
    ];
    final selectedId =
        sync?.sourceId != null && eligible.any((s) => s.id == sync!.sourceId)
        ? sync!.sourceId
        : null;

    return SettingsSection(
      title: SyncStrings.sectionChannel,
      children: [
        if (eligible.isEmpty)
          SettingsTile(
            icon: Icons.folder_off_outlined,
            title: SyncStrings.noFilesystemSources,
            subtitle: Text(SyncStrings.addSourceHint),
          )
        else
          SettingsDropdownTile<int?>(
            key: const ValueKey('sync.source-picker'),
            icon: Icons.sync_outlined,
            title: SyncStrings.sourceLabel,
            subtitle: SyncStrings.channelHint,
            value: selectedId,
            choices: [
              SettingsChoice<int?>(null, SyncStrings.sourceNone),
              for (final s in eligible) SettingsChoice<int?>(s.id, s.name),
            ],
            onChanged: (id) =>
                ref.read(syncControllerProvider.notifier).setSourceId(id),
          ),
        SettingsSwitchTile(
          key: const ValueKey('sync.auto-on-launch'),
          icon: Icons.autorenew_rounded,
          title: SyncStrings.autoOnLaunch,
          subtitle: SyncStrings.autoOnLaunchHint,
          value: sync?.autoOnLaunch ?? false,
          onChanged: selectedId == null
              ? null
              : (on) => ref
                    .read(syncControllerProvider.notifier)
                    .setAutoOnLaunch(on),
        ),
      ],
    );
  }
}

class _HttpSyncSection extends ConsumerWidget {
  const _HttpSyncSection();

  Future<void> _configure(
    BuildContext context,
    WidgetRef ref,
    SyncUiState sync,
  ) async {
    final l10n = context.l10n;
    final urlCtrl = TextEditingController(text: sync.httpUrl);
    final tokenCtrl = TextEditingController(text: sync.httpToken);
    final saved = await showLekisPanel<(String, String)>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick(
          '配置 lekis-node HTTP 同步中枢',
          'Configure lekis-node HTTP Hub',
        ),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              autofocus: true,
              autocorrect: false,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.pick('服务地址', 'Server URL'),
                hintText: 'https://sync.example.com',
              ),
            ),
            const SizedBox(height: LekisSpacing.md),
            TextField(
              controller: tokenCtrl,
              autocorrect: false,
              obscureText: true,
              decoration: InputDecoration(
                labelText: l10n.pick(
                  '访问令牌 (Bearer Token，可选)',
                  'Bearer Token (optional)',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialog).pop((urlCtrl.text, tokenCtrl.text)),
            child: Text(l10n.pick('保存', 'Save')),
          ),
        ],
      ),
    );
    urlCtrl.dispose();
    tokenCtrl.dispose();
    if (saved == null) return;
    await ref
        .read(syncControllerProvider.notifier)
        .setHttpConfig(url: saved.$1, token: saved.$2);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sync = ref.watch(syncControllerProvider).value ?? const SyncUiState();
    return SettingsSection(
      title: l10n.pick(
        '自托管 HTTP 同步 (lekis-node)',
        'Self-Hosted HTTP Sync (lekis-node)',
      ),
      children: [
        SettingsTile(
          key: const ValueKey('sync.http-config'),
          icon: Icons.cloud_sync_outlined,
          title: l10n.pick('lekis-node 同步中枢地址', 'lekis-node Sync Server'),
          subtitle: Text(
            sync.hasHttpServer
                ? sync.httpUrl
                : l10n.pick(
                    '未配置 · 支持外网随时跨设备同步收藏、歌单、播放记录与标签覆盖层',
                    'Not configured · Sync favorites, playlists, history & overlays over HTTPS',
                  ),
          ),
          chevron: true,
          onTap: () => _configure(context, ref, sync),
        ),
        if (sync.hasHttpServer)
          SettingsTile(
            key: const ValueKey('sync.http-now'),
            icon: Icons.http_rounded,
            title: l10n.pick('通过 HTTP 中枢同步', 'Sync via HTTP Hub'),
            subtitle: Text(
              l10n.pick(
                '立即向 ${sync.httpUrl} 推送并拉取增量同步日志',
                'Push and pull incremental HLC ops with ${sync.httpUrl}',
              ),
            ),
            trailing: FilledButton.tonalIcon(
              onPressed: sync.busy
                  ? null
                  : () async {
                      final report = await ref
                          .read(syncControllerProvider.notifier)
                          .syncHttpNow();
                      if (!context.mounted) return;
                      if (report != null) {
                        showFeatureSnack(
                          context,
                          SyncStrings.report(
                            report.pushed.toInt(),
                            report.pulled.toInt(),
                            report.applied.toInt(),
                          ),
                        );
                      }
                    },
              icon: sync.busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded, size: 18),
              label: Text(l10n.pick('HTTP 同步', 'HTTP Sync')),
            ),
          ),
      ],
    );
  }
}

class _SyncStatusSection extends ConsumerWidget {
  const _SyncStatusSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider).value ?? const SyncUiState();
    final colors = context.lekisColors;
    final statusText = switch (sync.status) {
      SyncStateDto.syncing => SyncStrings.syncing,
      SyncStateDto.unavailable =>
        sync.error != null
            ? SyncStrings.failed(describeCoreError(sync.error!))
            : SyncStrings.unavailable,
      SyncStateDto.idle =>
        sync.lastSummary != null
            ? SyncStrings.lastSynced(sync.lastSummary!)
            : SyncStrings.neverSynced,
    };

    return SettingsSection(
      title: SyncStrings.sectionStatus,
      children: [
        SettingsTile(
          icon: sync.busy
              ? Icons.sync_rounded
              : sync.status == SyncStateDto.unavailable
              ? Icons.sync_problem_outlined
              : Icons.cloud_done_outlined,
          title: sync.busy ? SyncStrings.syncing : SyncStrings.idle,
          subtitle: Text(
            statusText,
            style: sync.status == SyncStateDto.unavailable
                ? TextStyle(color: colors.danger)
                : null,
          ),
          trailing: FilledButton.tonalIcon(
            key: const ValueKey('sync.now-button'),
            onPressed: sync.sourceId == null || sync.busy
                ? null
                : () async {
                    final report = await ref
                        .read(syncControllerProvider.notifier)
                        .syncNow();
                    if (!context.mounted) return;
                    if (report != null) {
                      showFeatureSnack(
                        context,
                        SyncStrings.report(
                          report.pushed.toInt(),
                          report.pulled.toInt(),
                          report.applied.toInt(),
                        ),
                      );
                    }
                  },
            icon: sync.busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded, size: 18),
            label: Text(SyncStrings.syncNow),
          ),
        ),
        SettingsTile(
          icon: Icons.info_outline_rounded,
          title: SyncStrings.whatIsSyncedTitle,
          subtitle: Text(SyncStrings.whatIsSyncedBody),
        ),
      ],
    );
  }
}
