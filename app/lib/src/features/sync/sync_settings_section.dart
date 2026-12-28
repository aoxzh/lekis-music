// 设置 > 多设备同步（SYN-*）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../settings/widgets/settings_widgets.dart';
import '../sources/common.dart' show describeCoreError, showFeatureSnack;
import '../sources/sources_providers.dart';
import 'sync_providers.dart';
import 'sync_strings.dart';

/// Resolves [sync]'s saved source ID only when it still matches an existing
/// sync-capable filesystem source (returning `null` if that source was deleted).
int? _resolvedSyncSourceId(WidgetRef ref, SyncUiState? sync) {
  final id = sync?.sourceId;
  if (id == null) return null;
  final sources = ref.watch(sourcesProvider).value ?? const <SourceConfigDto>[];
  return sources.any((s) => s.id == id && isSyncCapableSource(s.kind))
      ? id
      : null;
}

/// 多设备同步设置页的全部段落。
List<Widget> buildSyncSettingsSections() => const [
  _SyncChannelSection(),
  _HttpSyncSection(),
  _SyncStatusSection(),
  _SyncSecurityMaintenanceSection(),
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

class _SyncSecurityMaintenanceSection extends ConsumerStatefulWidget {
  const _SyncSecurityMaintenanceSection();

  @override
  ConsumerState<_SyncSecurityMaintenanceSection> createState() =>
      _SyncSecurityMaintenanceSectionState();
}

class _SyncSecurityMaintenanceSectionState
    extends ConsumerState<_SyncSecurityMaintenanceSection> {
  bool _e2eeEnabled = false;
  bool _compacting = false;

  @override
  void initState() {
    super.initState();
    _refreshE2ee();
  }

  void _refreshE2ee() {
    try {
      _e2eeEnabled = core.syncE2EeEnabled();
    } catch (_) {
      _e2eeEnabled = false;
    }
  }

  Future<void> _configureE2ee(BuildContext context) async {
    final l10n = context.l10n;
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorText;

    final action = await showLekisPanel<({bool clear, String passphrase})>(
      context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) => LekisPanel(
          title: l10n.pick(
            '同步端到端加密 (E2EE)',
            'Sync End-to-End Encryption (E2EE)',
            zhTw: '同步端對端加密 (E2EE)',
            ja: '同期エンドツーエンド暗号化 (E2EE)',
          ),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.pick(
                  '使用 AES-256-GCM 加密共享目录中的同步日志与快照。口令仅存于系统安全凭据库，绝不写入明文 JSON 备份；所有同步设备须使用同一口令。',
                  'Encrypts sync logs and snapshots with AES-256-GCM. The passphrase is stored only in the OS credential store and never written to plaintext backups. All synced devices must use the same passphrase.',
                  zhTw: '使用 AES-256-GCM 加密共用資料夾中的同步日誌與快照。口令僅存於系統安全憑證庫，絕不寫入明文 JSON 備份；所有同步裝置須使用同一口令。',
                  ja: '共有フォルダの同期ログとスナップショットを AES-256-GCM で暗号化します。パスフレーズは OS の安全な資格情報ストアのみに保存され、平文バックアップには含まれません。全デバイスで同一のパスフレーズを設定してください。',
                ),
                style: Theme.of(dialog).textTheme.bodySmall,
              ),
              const SizedBox(height: LekisSpacing.md),
              TextField(
                key: const ValueKey('sync.e2ee-passphrase'),
                controller: passCtrl,
                autofocus: true,
                autocorrect: false,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.pick(
                    '加密口令',
                    'Encryption passphrase',
                    zhTw: '加密口令',
                    ja: '暗号化パスフレーズ',
                  ),
                ),
              ),
              const SizedBox(height: LekisSpacing.sm),
              TextField(
                key: const ValueKey('sync.e2ee-confirm'),
                controller: confirmCtrl,
                autocorrect: false,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.pick(
                    '确认加密口令',
                    'Confirm passphrase',
                    zhTw: '確認加密口令',
                    ja: 'パスフレーズを再入力',
                  ),
                  errorText: errorText,
                ),
              ),
            ],
          ),
          actions: [
            if (_e2eeEnabled)
              TextButton(
                onPressed: () =>
                    Navigator.of(dialog).pop((clear: true, passphrase: '')),
                child: Text(
                  l10n.pick(
                    '停用加密',
                    'Disable E2EE',
                    zhTw: '停用加密',
                    ja: '暗号化を無効化',
                  ),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
            ),
            FilledButton(
              onPressed: () {
                final p1 = passCtrl.text.trim();
                final p2 = confirmCtrl.text.trim();
                if (p1.isEmpty) {
                  setDialogState(
                    () => errorText = l10n.pick(
                      '口令不能为空',
                      'Passphrase cannot be empty',
                      zhTw: '口令不能為空',
                      ja: 'パスフレーズを入力してください',
                    ),
                  );
                  return;
                }
                if (p1 != p2) {
                  setDialogState(
                    () => errorText = l10n.pick(
                      '两次输入的口令不一致',
                      'Passphrases do not match',
                      zhTw: '兩次輸入的口令不一致',
                      ja: 'パスフレーズが一致しません',
                    ),
                  );
                  return;
                }
                Navigator.of(dialog).pop((clear: false, passphrase: p1));
              },
              child: Text(l10n.pick('保存', 'Save', zhTw: '儲存', ja: '保存')),
            ),
          ],
        ),
      ),
    );
    passCtrl.dispose();
    confirmCtrl.dispose();
    if (action == null) return;

    try {
      core.setSyncE2EePassphrase(
        passphrase: action.clear ? null : action.passphrase,
      );
      if (!mounted) return;
      setState(_refreshE2ee);
      showFeatureSnack(
        this.context,
        action.clear
            ? l10n.pick(
                '已停用同步端到端加密并清除口令',
                'Sync E2EE disabled and passphrase cleared',
                zhTw: '已停用同步端對端加密並清除口令',
                ja: '同期 E2EE を無効化しパスフレーズを削除しました',
              )
            : l10n.pick(
                '已保存同步端到端加密口令（存放在系统安全凭据库）',
                'Sync E2EE passphrase saved in OS credential store',
                zhTw: '已儲存同步端對端加密口令（存放於系統安全憑證庫）',
                ja: '同期 E2EE パスフレーズを OS 資格情報ストアに保存しました',
              ),
      );
    } catch (e) {
      if (mounted) showFeatureSnack(this.context, describeCoreError(e));
    }
  }

  Future<void> _compactNow(int sourceId) async {
    if (_compacting) return;
    final l10n = context.l10n;
    setState(() => _compacting = true);
    try {
      final report = await core.compactSync(sourceId: sourceId);
      if (!mounted) return;
      final segs = report.compactedSegments.toInt();
      final ops = report.retainedOps.toInt();
      final deleted = report.deletedSegments.toInt();
      showFeatureSnack(
        context,
        l10n.pick(
          '日志压缩完成：合并 $segs 个分片 · 保留 $ops 条状态 · 清理 $deleted 个旧分片',
          'Compaction complete: $segs segments merged · $ops ops retained · $deleted old segments removed',
          zhTw: '日誌壓縮完成：合併 $segs 個分片 · 保留 $ops 條狀態 · 清理 $deleted 個舊分片',
          ja: 'ログ圧縮完了：$segs セグメント統合・$ops 件保持・$deleted 件削除',
        ),
      );
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _compacting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sync = ref.watch(syncControllerProvider).value;
    final sourceId = _resolvedSyncSourceId(ref, sync);
    final isSyncing =
        (sync?.busy ?? false) || sync?.status == SyncStateDto.syncing;

    return SettingsSection(
      title: l10n.pick(
        '安全与日志维护',
        'Security & Log Maintenance',
        zhTw: '安全與日誌維護',
        ja: 'セキュリティとログ保守',
      ),
      children: [
        SettingsTile(
          key: const ValueKey('sync.e2ee-tile'),
          icon: _e2eeEnabled
              ? Icons.enhanced_encryption_outlined
              : Icons.lock_open_outlined,
          title: l10n.pick(
            '端到端加密口令 (E2EE)',
            'End-to-End Encryption (E2EE)',
            zhTw: '端對端加密口令 (E2EE)',
            ja: 'エンドツーエンド暗号化 (E2EE)',
          ),
          subtitle: Text(
            _e2eeEnabled
                ? l10n.pick(
                    '已启用 · 口令安全保存在系统凭据库中，不随明文备份导出',
                    'Enabled · Passphrase stored in OS credential store, excluded from plaintext backups',
                    zhTw: '已啟用 · 口令安全儲存於系統憑證庫中，不隨明文備份匯出',
                    ja: '有効・パスフレーズは OS 資格情報ストアに安全に保存（平文バックアップ除外）',
                  )
                : l10n.pick(
                    '未启用 · 可选为共享目录同步日志开启 AES-256-GCM 端到端加密',
                    'Off · Optionally encrypt shared folder sync logs with AES-256-GCM',
                    zhTw: '未啟用 · 可選為共用資料夾同步日誌開啟 AES-256-GCM 端對端加密',
                    ja: 'オフ・共有フォルダの同期ログを AES-256-GCM で暗号化できます',
                  ),
          ),
          chevron: true,
          onTap: () => _configureE2ee(context),
        ),
        SettingsTile(
          key: const ValueKey('sync.compact-tile'),
          icon: Icons.compress_rounded,
          title: l10n.pick(
            '手动压缩同步日志快照',
            'Compact Sync Log Snapshot',
            zhTw: '手動壓縮同步日誌快照',
            ja: '同期ログスナップショットを手動圧縮',
          ),
          subtitle: Text(
            l10n.pick(
              '将本机历史增量分片合并为单一快照并清理旧文件，加速新设备首次同步',
              'Merge local incremental log segments into a single snapshot and clean old files',
              zhTw: '將本機歷史增量分片合併為單一快照並清理舊檔案，加速新裝置首次同步',
              ja: '履歴ログセグメントを単一スナップショットへ統合し古いファイルを整理します',
            ),
          ),
          trailing: FilledButton.tonalIcon(
            key: const ValueKey('sync.compact-button'),
            onPressed: sourceId == null || _compacting || isSyncing
                ? null
                : () => _compactNow(sourceId),
            icon: _compacting
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cleaning_services_outlined, size: 18),
            label: Text(l10n.pick('立即压缩', 'Compact', zhTw: '立即壓縮', ja: '圧縮')),
          ),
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
          zhTw: '設定 lekis-node HTTP 同步中樞',
          ja: 'lekis-node HTTP 同期ハブ設定',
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
                labelText: l10n.pick(
                  '服务地址',
                  'Server URL',
                  zhTw: '伺服器網址',
                  ja: 'サーバー URL',
                ),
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
                  zhTw: '存取權杖 (Bearer Token，選填)',
                  ja: 'アクセストークン（任意）',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialog).pop((urlCtrl.text, tokenCtrl.text)),
            child: Text(l10n.pick('保存', 'Save', zhTw: '儲存', ja: '保存')),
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
        zhTw: '自託管 HTTP 同步 (lekis-node)',
        ja: 'セルフホスト HTTP 同期 (lekis-node)',
      ),
      children: [
        SettingsTile(
          key: const ValueKey('sync.http-config'),
          icon: Icons.cloud_sync_outlined,
          title: l10n.pick(
            'lekis-node 同步中枢地址',
            'lekis-node Sync Server',
            zhTw: 'lekis-node 同步中樞網址',
            ja: 'lekis-node 同期サーバー',
          ),
          subtitle: Text(
            sync.hasHttpServer
                ? sync.httpUrl
                : l10n.pick(
                    '未配置 · 支持外网随时跨设备同步喜欢、歌单、播放记录与自定义标签',
                    'Not configured · Sync liked tracks, playlists, history & custom tags over HTTPS',
                    zhTw: '未設定 · 支援外網隨時跨裝置同步最愛、播放清單、播放紀錄與自訂標籤',
                    ja: '未設定 · HTTPS 経由でお気に入り・プレイリスト・履歴・カスタムタグを同期',
                  ),
          ),
          chevron: true,
          onTap: () => _configure(context, ref, sync),
        ),
        if (sync.hasHttpServer)
          SettingsTile(
            key: const ValueKey('sync.http-now'),
            icon: Icons.http_rounded,
            title: l10n.pick(
              '通过 HTTP 中枢同步',
              'Sync via HTTP Hub',
              zhTw: '透過 HTTP 中樞同步',
              ja: 'HTTP ハブ経由で同期',
            ),
            subtitle: Text(
              l10n.pick(
                '立即向 ${sync.httpUrl} 推送并拉取增量同步日志',
                'Push and pull incremental sync logs with ${sync.httpUrl}',
                zhTw: '立即向 ${sync.httpUrl} 推送並拉取增量同步日誌',
                ja: '${sync.httpUrl} と差分同期ログを送受信します',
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
              label: Text(
                l10n.pick(
                  'HTTP 同步',
                  'HTTP Sync',
                  zhTw: 'HTTP 同步',
                  ja: 'HTTP 同期',
                ),
              ),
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
    final activeSourceId = _resolvedSyncSourceId(ref, sync);
    final isSyncing = sync.busy || sync.status == SyncStateDto.syncing;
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
          icon: isSyncing
              ? Icons.sync_rounded
              : sync.status == SyncStateDto.unavailable
              ? Icons.sync_problem_outlined
              : Icons.cloud_done_outlined,
          title: isSyncing ? SyncStrings.syncing : SyncStrings.idle,
          subtitle: Text(
            statusText,
            style: sync.status == SyncStateDto.unavailable
                ? TextStyle(color: colors.danger)
                : null,
          ),
          trailing: FilledButton.tonalIcon(
            key: const ValueKey('sync.now-button'),
            onPressed: activeSourceId == null || isSyncing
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
            icon: isSyncing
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
