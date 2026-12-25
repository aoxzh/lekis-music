// 插件目录更新检查面板与 Ed25519 签名状态辅助（阶段 C2）。

import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../settings/widgets/settings_widgets.dart';
import '../sources/common.dart';
import 'plugin_download.dart';
import 'plugin_registry.dart';

/// 把 `PluginInfoDto.signatureStatus` 转为可读的双语标签与风险语义。
({String label, bool isValid, bool isInvalid}) describePluginSignature(
  String status,
) => switch (status) {
  'signed_valid' => (
    label: L10n.arb.pluginEd25519Signed,
    isValid: true,
    isInvalid: false,
  ),
  'signed_invalid' => (
    label: L10n.arb.pluginInvalidSignature,
    isValid: false,
    isInvalid: true,
  ),
  'signed_unverified' => (
    label: L10n.arb.pluginSignedUnverifiedKey,
    isValid: false,
    isInvalid: false,
  ),
  _ => (label: L10n.arb.pluginUnsigned, isValid: false, isInvalid: false),
};

/// 弹窗允许用户粘贴受信 Ed25519 公钥（base64，32 字节）校验已安装插件的 `plugin.json`。
Future<void> showVerifyPluginSignatureDialog(
  BuildContext context,
  PluginInfoDto plugin,
) async {
  final controller = TextEditingController();
  final pubKey = await showLekisPanel<String>(
    context,
    builder: (dialog) => LekisPanel(
      title: L10n.arb.pluginVerifyEd25519Signature,
      subtitle: L10n.arb.pluginPasteThePublisherN32Byte(plugin.name),
      body: TextField(
        controller: controller,
        autofocus: true,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'Ed25519 Public Key (Base64)',
        ),
        onSubmitted: (v) => Navigator.of(dialog).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text(L10n.arb.actionCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
          child: Text(L10n.arb.pluginVerify),
        ),
      ],
    ),
  );
  controller.dispose();
  if (pubKey == null || pubKey.isEmpty || !context.mounted) return;
  try {
    final ok = await core.verifyPluginManifestSignature(
      pluginId: plugin.id,
      trustedPublicKeyB64: pubKey,
    );
    if (!context.mounted) return;
    showFeatureSnack(
      context,
      ok
          ? L10n.arb.pluginSignatureValidForThisPublic
          : L10n.arb.pluginSignatureDidNotMatchUnsigned,
    );
  } catch (e) {
    if (context.mounted) {
      showFeatureSnack(context, L10n.arb.pluginVerificationFailed(e));
    }
  }
}

/// 打开插件更新检查弹窗，支持从默认社区目录与自定义源批量比对 SemVer。
Future<void> showPluginUpdatesPanel(
  BuildContext context, {
  required List<String> catalogUrls,
  required Future<void> Function(Uri uri, {String? expectedSha256}) onUpdate,
}) async {
  final urls = catalogUrls.isEmpty ? const [pluginRegistryUrl] : catalogUrls;
  await showLekisPanel<void>(
    context,
    builder: (dialog) => _PluginUpdatesDialog(
      catalogUrls: urls,
      onUpdate: (update) async {
        final uri = pluginPackageUri(update.downloadUrl);
        if (uri == null) {
          showFeatureSnack(context, L10n.arb.pluginUpdateUrlMustBeHttps);
          return;
        }
        Navigator.of(dialog).pop();
        await onUpdate(uri, expectedSha256: update.sha256);
      },
    ),
  );
}

class _PluginUpdatesDialog extends StatefulWidget {
  const _PluginUpdatesDialog({
    required this.catalogUrls,
    required this.onUpdate,
  });

  final List<String> catalogUrls;
  final Future<void> Function(PluginUpdateInfoDto update) onUpdate;

  @override
  State<_PluginUpdatesDialog> createState() => _PluginUpdatesDialogState();
}

class _PluginUpdatesDialogState extends State<_PluginUpdatesDialog> {
  late Future<List<PluginUpdateInfoDto>> _future;

  @override
  void initState() {
    super.initState();
    _future = _check();
  }

  Future<List<PluginUpdateInfoDto>> _check() async {
    final seen = <String, PluginUpdateInfoDto>{};
    Object? lastError;
    var anyOk = false;
    for (final url in widget.catalogUrls) {
      try {
        final found = await core.checkPluginUpdates(catalogUrl: url);
        anyOk = true;
        for (final item in found) {
          seen.putIfAbsent(item.id, () => item);
        }
      } catch (e) {
        lastError = e;
      }
    }
    if (!anyOk && lastError != null) throw lastError;
    return seen.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return LekisPanel(
      title: L10n.arb.pluginCheckPluginUpdates,
      body: FutureBuilder<List<PluginUpdateInfoDto>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: LekisSpacing.lg),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: LekisSpacing.md),
                  Text(L10n.arb.pluginCheckingCatalogVersions),
                ],
              ),
            );
          }
          if (snap.hasError) {
            return Text(
              L10n.arb.pluginCheckFailed('${snap.error}'),
              style: TextStyle(color: colors.danger),
            );
          }
          final updates = snap.data ?? const [];
          if (updates.isEmpty) {
            return Text(L10n.arb.pluginAllInstalledPluginsAreUp);
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final u in updates)
                SettingsTile(
                  icon: Icons.system_update_alt_rounded,
                  title: u.id,
                  subtitle: Text(
                    'v${u.currentVersion} → v${u.latestVersion}'
                    '${u.changelog != null ? '\n${u.changelog}' : ''}',
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () => widget.onUpdate(u),
                    child: Text(L10n.arb.pluginUpdate),
                  ),
                ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _future = _check()),
          child: Text(L10n.arb.pluginRecheck),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(L10n.arb.connectClose),
        ),
      ],
    );
  }
}
