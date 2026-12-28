// 本机 DLNA MediaRenderer 投屏接收端设置区（CST-04）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/api/cast.dart' as cast_api;
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../sources/common.dart' show describeCoreError, showFeatureSnack;
import 'widgets/settings_widgets.dart';

final dlnaReceiverStatusProvider =
    FutureProvider.autoDispose<cast_api.DlnaReceiverStatusDto>(
      (ref) => cast_api.dlnaReceiverStatus(),
    );

class DlnaReceiverSettingsSection extends ConsumerStatefulWidget {
  const DlnaReceiverSettingsSection({super.key});

  @override
  ConsumerState<DlnaReceiverSettingsSection> createState() =>
      _DlnaReceiverSettingsSectionState();
}

class _DlnaReceiverSettingsSectionState
    extends ConsumerState<DlnaReceiverSettingsSection> {
  bool _busy = false;
  String _customName = 'Lekis Music';

  Future<bool> _toggle(bool enable, String currentName) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      if (enable) {
        final name = currentName.trim().isEmpty ? _customName : currentName;
        await cast_api.startDlnaReceiver(friendlyName: name);
      } else {
        await cast_api.stopDlnaReceiver();
      }
      if (!mounted) return true;
      ref.invalidate(dlnaReceiverStatusProvider);
      return true;
    } catch (e) {
      if (mounted) {
        showFeatureSnack(context, describeCoreError(e));
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editName(String current, bool running) async {
    final l10n = context.l10n;
    final ctrl = TextEditingController(
      text: current.isEmpty ? _customName : current,
    );
    final picked = await showLekisPanel<String>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.arb.settingsDlnaReceiverName,
        body: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 48,
          decoration: InputDecoration(
            labelText: l10n.arb.settingsFriendlyName,
            hintText: 'Lekis Music',
          ),
          onSubmitted: (v) => Navigator.of(dialog).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(ctrl.text),
            child: Text(l10n.arb.actionSave),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted) return;
    final trimmed = picked?.trim();
    if (trimmed == null || trimmed.isEmpty) return;
    setState(() => _customName = trimmed);
    if (running) {
      final stopped = await _toggle(false, trimmed);
      if (!mounted || !stopped) return;
      await _toggle(true, trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final asyncStatus = ref.watch(dlnaReceiverStatusProvider);
    final status = asyncStatus.value;
    final running = status?.running ?? false;
    final name = (status?.friendlyName.isNotEmpty ?? false)
        ? status!.friendlyName
        : _customName;

    return SettingsSection(
      title: l10n.arb.settingsLocalDlnaReceiver,
      children: [
        SettingsSwitchTile(
          key: const ValueKey('dlna-receiver.toggle'),
          icon: Icons.cast_connected_rounded,
          title: l10n.arb.settingsEnableDlnaMediarenderer,
          subtitle: running
              ? l10n.arb.settingsDlnaRunningOnPort(status!.port)
              : l10n.arb.settingsAdvertiseThisDeviceAsA,
          value: running,
          onChanged: _busy ? null : (v) => _toggle(v, name),
        ),
        SettingsTile(
          key: const ValueKey('dlna-receiver.name'),
          icon: Icons.speaker_rounded,
          title: l10n.arb.settingsReceiverDisplayName,
          subtitle: Text(
            running && status?.locationUrl != null
                ? '$name · ${status!.locationUrl}'
                : name,
          ),
          chevron: true,
          onTap: _busy ? null : () => _editName(name, running),
        ),
      ],
    );
  }
}
