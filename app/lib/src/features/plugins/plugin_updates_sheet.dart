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
    label: L10n.tr('Ed25519 签名有效', 'Ed25519 Signed'),
    isValid: true,
    isInvalid: false,
  ),
  'signed_invalid' => (
    label: L10n.tr('签名校验失败', 'Invalid Signature'),
    isValid: false,
    isInvalid: true,
  ),
  'signed_unverified' => (
    label: L10n.tr('含签名（待验公钥）', 'Signed (Unverified Key)'),
    isValid: false,
    isInvalid: false,
  ),
  _ => (label: L10n.tr('未签名', 'Unsigned'), isValid: false, isInvalid: false),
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
      title: L10n.tr('校验 Ed25519 签名', 'Verify Ed25519 Signature'),
      subtitle: L10n.tr(
        '输入插件发布者的 32 字节 Ed25519 公钥（Base64），核对 ${plugin.name} 的清单未被篡改。',
        'Paste the publisher 32-byte Ed25519 public key (Base64) to verify ${plugin.name}.',
      ),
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
          child: Text(L10n.tr('取消', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
          child: Text(L10n.tr('验证', 'Verify')),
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
          ? L10n.tr('签名验证通过：与该受信公钥匹配。', 'Signature valid for this public key.')
          : L10n.tr(
              '签名验证未通过（未签名或公钥不匹配）。',
              'Signature did not match (unsigned or wrong key).',
            ),
    );
  } catch (e) {
    if (context.mounted) {
      showFeatureSnack(context, L10n.tr('验证失败：$e', 'Verification failed: $e'));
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
          showFeatureSnack(
            context,
            L10n.tr('更新链接必须是有效的 HTTPS 地址', 'Update URL must be HTTPS'),
          );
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
      title: L10n.tr('检查插件更新', 'Check Plugin Updates'),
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
                  Text(L10n.tr('正在比对插件目录版本…', 'Checking catalog versions…')),
                ],
              ),
            );
          }
          if (snap.hasError) {
            return Text(
              L10n.tr('检查失败：${snap.error}', 'Check failed: ${snap.error}'),
              style: TextStyle(color: colors.danger),
            );
          }
          final updates = snap.data ?? const [];
          if (updates.isEmpty) {
            return Text(
              L10n.tr(
                '所有已安装插件均为最新版本。',
                'All installed plugins are up to date.',
              ),
            );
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
                    child: Text(L10n.tr('更新', 'Update')),
                  ),
                ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _future = _check()),
          child: Text(L10n.tr('重新检查', 'Recheck')),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(L10n.tr('关闭', 'Close')),
        ),
      ],
    );
  }
}
