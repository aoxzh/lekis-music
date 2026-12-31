// 单个音源的详情：基本信息、凭据状态、状态、扫描进度，以及测试 / 编辑 / 重新扫描 / 删除。

import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/dto.dart';
import '../../../l10n/app_l10n.dart';
import '../../../rust/api/error.dart';
import '../../../theme/theme.dart';
import '../../sync/sync_providers.dart';
import '../common.dart';
import '../source_draft.dart';
import '../source_kind_info.dart';
import '../sources_providers.dart';
import '../strings.dart';
import 'add_source.dart';
import 'remote_folder_picker.dart';
import 'remote_source_browser.dart';
import 'source_status.dart';

class SourceDetail extends ConsumerStatefulWidget {
  const SourceDetail({super.key, required this.sourceId, this.onDeleted});

  final int sourceId;

  /// 宽窗口里删除后让父页面把右栏切回占位；窄窗口不传，默认返回上一页。
  final VoidCallback? onDeleted;

  @override
  ConsumerState<SourceDetail> createState() => _SourceDetailState();
}

class _SourceDetailState extends ConsumerState<SourceDetail> {
  bool _testing = false;
  bool _deleting = false;
  bool _syncing = false;
  ProviderSubscription<AsyncValue<List<SourceConfigDto>>>? _sourcesSub;
  String? _cachedCredentialRef;
  bool _credentialSaved = false;
  bool _credentialChecked = false;

  @override
  void initState() {
    super.initState();
    _syncCredentialFromAsync(ref.read(sourcesProvider), notify: false);
    _sourcesSub = ref.listenManual<AsyncValue<List<SourceConfigDto>>>(
      sourcesProvider,
      (_, next) => _syncCredentialFromAsync(next, force: !next.isLoading),
    );
  }

  @override
  void didUpdateWidget(SourceDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceId != widget.sourceId) {
      _cachedCredentialRef = null;
      _credentialSaved = false;
      _credentialChecked = false;
      _syncCredentialFromAsync(
        ref.read(sourcesProvider),
        notify: false,
        force: true,
      );
    }
  }

  @override
  void dispose() {
    _sourcesSub?.close();
    super.dispose();
  }

  void _syncCredentialFromAsync(
    AsyncValue<List<SourceConfigDto>> sourcesAsync, {
    bool notify = true,
    bool force = false,
  }) {
    final source = sourcesAsync.value
        ?.where((e) => e.id == widget.sourceId)
        .firstOrNull;
    if (source == null) {
      if (_cachedCredentialRef != null ||
          _credentialSaved ||
          _credentialChecked) {
        _cachedCredentialRef = null;
        _credentialSaved = false;
        _credentialChecked = false;
        if (notify && mounted) setState(() {});
      }
      return;
    }
    final credentialRef = source.credentialRef?.trim() ?? '';
    if (!force && _credentialChecked && _cachedCredentialRef == credentialRef) {
      return;
    }
    final saved = _readHasCredential(credentialRef);
    final changed =
        !_credentialChecked ||
        _cachedCredentialRef != credentialRef ||
        _credentialSaved != saved;
    _cachedCredentialRef = credentialRef;
    _credentialSaved = saved;
    _credentialChecked = true;
    if (notify && changed && mounted) setState(() {});
  }

  bool _readHasCredential(String credentialRef) {
    if (credentialRef.isEmpty) return false;
    try {
      return ref.read(sourceActionsProvider).hasCredential(credentialRef);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sourcesAsync = ref.watch(sourcesProvider);
    final source = sourcesAsync.value
        ?.where((e) => e.id == widget.sourceId)
        .firstOrNull;
    if (source == null) {
      if (sourcesAsync.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (sourcesAsync.hasError && !sourcesAsync.hasValue) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(LekisSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  describeCoreError(sourcesAsync.error!),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: context.lekisColors.danger),
                ),
                const SizedBox(height: LekisSpacing.md),
                TextButton(
                  key: const ValueKey('source-detail.retry'),
                  onPressed: () => ref.invalidate(sourcesProvider),
                  child: Text(SourcesStrings.retry),
                ),
              ],
            ),
          ),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(LekisSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.folder_off_outlined,
                size: 36,
                color: context.lekisColors.onSurfaceVariant,
              ),
              const SizedBox(height: LekisSpacing.md),
              Text(
                context.l10n.arb.sourcesNotFound,
                key: const ValueKey('source-detail.not-found'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.lekisColors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    final runtime =
        ref.watch(sourceRuntimeProvider.select((m) => m[widget.sourceId])) ??
        const SourceRuntime();
    final history = ref.watch(
      sourceScanHistoryProvider.select((h) => h.value?[widget.sourceId]),
    );
    final syncState = ref.watch(syncControllerProvider).value;
    final syncBusy =
        _syncing ||
        (syncState?.busy ?? false) ||
        syncState?.status == SyncStateDto.syncing;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final error = runtime.lastError;
    final username = (source.options['username'] ?? '').trim();
    final credentialSaved = _credentialSaved;
    final busy = _testing || _deleting || syncBusy;
    // 测试连接、凭据、备用地址只属于网络音源（NAS、媒体服务器）。
    final network = source.kind.isNetwork;
    final remoteFs = network && source.kind.isFilesystem;
    final scanMode = sourceScanModeOf(source);
    final includeFolders = sourceIncludeFoldersOf(source);
    final includeFiles = sourceIncludeFilesOf(source);
    final fastScan = sourceFastScanOf(source);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: featureMaxContentWidth),
        child: ListView(
          padding: featureScrollPadding(context),
          children: [
            Row(
              children: [
                SourceKindBadge(icon: source.kind.icon),
                const SizedBox(width: LekisSpacing.lg),
                Expanded(
                  child: Text(
                    source.name,
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: LekisSpacing.xl),
            _InfoRow(
              label: SourcesStrings.detailKind,
              value: source.kind.label,
            ),
            for (final (i, a) in source.addresses.indexed)
              _InfoRow(
                label: !network
                    ? SourcesStrings.detailPath
                    : i == 0
                    ? SourcesStrings.detailAddress
                    : SourcesStrings.detailAlternate,
                value: displayAddress(a),
              ),
            if (network && username.isNotEmpty)
              _InfoRow(label: SourcesStrings.detailUsername, value: username),
            if (network)
              _InfoRow(
                label: SourcesStrings.detailCredential,
                value: _credentialLabel(source, credentialSaved, username),
                leading: Icon(
                  credentialSaved ? Icons.lock : Icons.lock_open,
                  size: LekisSpacing.lg,
                  color: credentialSaved
                      ? colors.accent
                      : colors.onSurfaceVariant,
                ),
              ),
            _InfoRow(
              label: SourcesStrings.detailStatus,
              value: reachabilityLabel(source, runtime),
              leading: ReachabilityDot(
                reachable: source.enabled ? runtime.reachable : null,
              ),
            ),
            _InfoRow(
              label: SourcesStrings.detailLastScan,
              value: lastScanLabel(runtime, history),
            ),
            if (remoteFs)
              _InfoRow(
                label: SourcesStrings.detailScanScope,
                value: _scanScopeSummary(
                  scanMode,
                  includeFolders.length,
                  includeFiles.length,
                  fastScan,
                ),
              ),
            if (runtime.scanning) ...[
              const SizedBox(height: LekisSpacing.lg),
              ScanProgressView(
                runtime: runtime,
                onCancel: () => _cancelScan(context),
              ),
            ],
            if (error != null && !runtime.scanning) ...[
              const SizedBox(height: LekisSpacing.lg),
              Text(
                describeCoreError(error),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.danger,
                ),
              ),
            ],
            const SizedBox(height: LekisSpacing.xl),
            Wrap(
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.sm,
              children: [
                if (network)
                  OutlinedButton.icon(
                    key: const ValueKey('source-test-connection'),
                    onPressed: busy ? null : () => _test(context, source),
                    icon: _testing
                        ? const SizedBox.square(
                            dimension: LekisSpacing.lg,
                            child: CircularProgressIndicator(
                              strokeWidth: LekisSpacing.xxs,
                            ),
                          )
                        : const Icon(Icons.wifi_tethering),
                    label: Text(
                      _testing
                          ? SourcesStrings.testing
                          : SourcesStrings.testConnection,
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _edit(context, source),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(SourcesStrings.edit),
                ),
                if (source.kind.isFilesystem)
                  FilledButton.tonalIcon(
                    key: const ValueKey('source-browse-files'),
                    onPressed: busy
                        ? null
                        : () =>
                              Navigator.of(context)
                                  .push(RemoteSourceBrowserPage.route(source)),
                    icon: const Icon(Icons.folder_open_rounded),
                    label: Text(SourcesStrings.browseFiles),
                  ),
                if (remoteFs)
                  OutlinedButton.icon(
                    key: const ValueKey('source-manage-scope'),
                    onPressed: busy
                        ? null
                        : () => _manageScope(
                            context,
                            source,
                            includeFolders,
                            includeFiles,
                            fastScan,
                          ),
                    icon: const Icon(Icons.checklist_rounded),
                    label: Text(SourcesStrings.manageScanScope),
                  ),
                FilledButton.tonalIcon(
                  onPressed: runtime.scanning || busy
                      ? null
                      : () => _rescan(context, source),
                  icon: const Icon(Icons.refresh),
                  label: Text(SourcesStrings.rescan),
                ),
                if (source.kind.isFilesystem)
                  Tooltip(
                    message: context.l10n.arb.sourcesSyncTooltip,
                    child: OutlinedButton.icon(
                      key: const ValueKey('source-sync-now'),
                      onPressed: busy ? null : () => _sync(context),
                      icon: syncBusy
                          ? const SizedBox.square(
                              dimension: LekisSpacing.lg,
                              child: CircularProgressIndicator(
                                strokeWidth: LekisSpacing.xxs,
                              ),
                            )
                          : const Icon(Icons.sync),
                      label: Text(SourcesStrings.syncNow),
                    ),
                  ),
                TextButton.icon(
                  style: LekisButtonStyles.destructiveText(context),
                  onPressed: busy ? null : () => _delete(context, source),
                  icon: _deleting
                      ? const SizedBox.square(
                          dimension: LekisSpacing.lg,
                          child: CircularProgressIndicator(
                            strokeWidth: LekisSpacing.xxs,
                          ),
                        )
                      : const Icon(Icons.delete_outline),
                  label: Text(SourcesStrings.deleteSource),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _credentialLabel(SourceConfigDto source, bool saved, String username) {
    if (saved) return SourcesStrings.credentialSaved;
    // NFSv3 按 IP 授权，没有账号密码。
    if (source.kind == SourceKindDto.nfs) {
      return SourcesStrings.credentialAnonymous;
    }
    if (source.kind == SourceKindDto.smb && username.isEmpty) {
      return SourcesStrings.credentialGuest;
    }
    if (source.kind == SourceKindDto.webDav && username.isEmpty) {
      return SourcesStrings.credentialAnonymous;
    }
    return SourcesStrings.credentialNotSet;
  }

  Future<void> _test(BuildContext context, SourceConfigDto source) async {
    setState(() => _testing = true);
    try {
      await ref.read(sourceActionsProvider).test(source);
      if (context.mounted) {
        showFeatureSnack(context, SourcesStrings.testSuccess);
      }
    } catch (e) {
      if (!context.mounted) return;
      if (_isAndroidPermissionError(source, e)) {
        await showAndroidPermissionDialog(context);
      } else {
        showFeatureSnack(context, describeCoreError(e));
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _edit(BuildContext context, SourceConfigDto source) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => EditSourcePage(source: source)),
    );
    if (mounted && changed == true) {
      _syncCredentialFromAsync(ref.read(sourcesProvider), force: true);
    }
  }

  Future<void> _delete(BuildContext context, SourceConfigDto source) async {
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialogContext) => LekisPanel(
        title: SourcesStrings.deleteTitle,
        body: Text(SourcesStrings.deleteBody(source.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(SourcesStrings.cancel),
          ),
          FilledButton(
            style: LekisButtonStyles.destructiveFilled(dialogContext),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(SourcesStrings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    setState(() => _deleting = true);
    try {
      final cleaned = await ref.read(sourceActionsProvider).delete(source);
      if (!context.mounted) return;
      showFeatureSnack(
        context,
        cleaned ? SourcesStrings.deleted : SourcesStrings.deletedCredentialLeft,
      );
      final onDeleted = widget.onDeleted;
      if (onDeleted != null) {
        onDeleted();
      } else {
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (context.mounted) {
        showFeatureSnack(context, describeCoreError(e));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  bool _isAndroidPermissionError(SourceConfigDto source, Object error) =>
      source.kind == SourceKindDto.local &&
      Platform.isAndroid &&
      coreErrorKind(error) == ErrorKind.permissionDenied;

  Future<void> _rescan(BuildContext context, SourceConfigDto source) async {
    final mode = sourceScanModeOf(source);
    final folders = sourceIncludeFoldersOf(source);
    final files = sourceIncludeFilesOf(source);
    if (mode == SourceScanMode.manual && folders.isEmpty && files.isEmpty) {
      await _manageScope(
        context,
        source,
        folders,
        files,
        sourceFastScanOf(source),
      );
      return;
    }
    try {
      await ref.read(sourceActionsProvider).rescan(widget.sourceId);
    } catch (e) {
      if (!context.mounted) return;
      if (_isAndroidPermissionError(source, e)) {
        await showAndroidPermissionDialog(context);
      } else {
        showFeatureSnack(context, describeCoreError(e));
      }
    }
  }

  void _cancelScan(BuildContext context) {
    final wasScanning =
        ref.read(sourceRuntimeProvider)[widget.sourceId]?.scanning ?? false;
    final stopped = ref.read(sourceActionsProvider).cancelScan(widget.sourceId);
    if (stopped) {
      showFeatureSnack(context, SourcesStrings.stoppingScan);
    } else if (wasScanning) {
      showFeatureSnack(context, SourcesStrings.scanCancelled);
    }
  }

  Future<void> _manageScope(
    BuildContext context,
    SourceConfigDto source,
    List<String> currentFolders,
    List<String> currentFiles,
    bool fastScan,
  ) async {
    final actions = ref.read(sourceActionsProvider);
    final picked = await showRemoteContentPicker(
      context,
      initialFolders: currentFolders,
      initialFiles: currentFiles,
      title: SourcesStrings.manageScanScope,
      confirmLabel: SourcesStrings.saveAndScanSelected,
      load: (path) => actions.browseSaved(widget.sourceId, path),
    );
    if (picked == null || !context.mounted) return;
    try {
      await actions.updateScanScope(
        widget.sourceId,
        mode: SourceScanMode.selected,
        folders: picked.folders,
        files: picked.files,
        fastScan: fastScan,
        startScanNow: true,
      );
      if (context.mounted) {
        showFeatureSnack(context, SourcesStrings.scanStarted);
      }
    } catch (e) {
      if (context.mounted) showFeatureSnack(context, describeCoreError(e));
    }
  }

  String _scanScopeSummary(
    SourceScanMode mode,
    int folderCount,
    int fileCount,
    bool fastScan,
  ) {
    final base = switch (mode) {
      SourceScanMode.all => SourcesStrings.scanModeAll,
      SourceScanMode.manual => SourcesStrings.scanModeManual,
      SourceScanMode.selected =>
        '${SourcesStrings.scanModeSelected}（${SourcesStrings.selectedSummary(folderCount, fileCount)}）',
    };
    return fastScan ? '$base · ${SourcesStrings.fastScanTitle}' : base;
  }

  Future<void> _sync(BuildContext context) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final report = await ref
          .read(syncControllerProvider.notifier)
          .syncSource(widget.sourceId, rethrowError: true);
      if (context.mounted && report != null) {
        showFeatureSnack(context, formatSyncReport(report));
      }
    } catch (e) {
      if (context.mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }
}

/// 解释 Android 上为什么需要“音乐和音频”权限。
Future<void> showAndroidPermissionDialog(BuildContext context) =>
    showLekisPanel<void>(
      context,
      builder: (context) => LekisPanel(
        title: SourcesStrings.androidPermissionTitle,
        body: Text(SourcesStrings.androidPermissionBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(SourcesStrings.ok),
          ),
        ],
      ),
    );

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.leading});

  final String label;
  final String value;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: LekisSizes.touchTargetMin * 2,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          if (leading != null) ...[
            leading!,
            const SizedBox(width: LekisSpacing.sm),
          ],
          Expanded(
            child: SelectableText(value, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
