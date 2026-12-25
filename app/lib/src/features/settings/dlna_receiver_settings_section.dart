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

  Future<void> _toggle(bool enable, String currentName) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (enable) {
        final name = currentName.trim().isEmpty ? _customName : currentName;
        await cast_api.startDlnaReceiver(friendlyName: name);
      } else {
        await cast_api.stopDlnaReceiver();
      }
      ref.invalidate(dlnaReceiverStatusProvider);
    } catch (e) {
      if (mounted) {
        showFeatureSnack(context, describeCoreError(e));
      }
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
        title: l10n.pick('DLNA 接收端设备名', 'DLNA Receiver Name'),
        body: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 48,
          decoration: InputDecoration(
            labelText: l10n.pick('局域网显示名称', 'Friendly Name'),
            hintText: 'Lekis Music',
          ),
          onSubmitted: (v) => Navigator.of(dialog).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(ctrl.text),
            child: Text(l10n.pick('保存', 'Save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final trimmed = picked?.trim();
    if (trimmed == null || trimmed.isEmpty) return;
    setState(() => _customName = trimmed);
    if (running) {
      await _toggle(false, trimmed);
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
      title: l10n.pick('本机 DLNA 投屏接收端', 'Local DLNA Receiver'),
      children: [
        SettingsSwitchTile(
          key: const ValueKey('dlna-receiver.toggle'),
          icon: Icons.cast_connected_rounded,
          title: l10n.pick(
            '启用 DLNA MediaRenderer 接收端',
            'Enable DLNA MediaRenderer',
          ),
          subtitle: running
              ? l10n.pick(
                  '运行中 · 端口 ${status!.port} · 手机/局域网播放器可投屏到本机解码输出',
                  'Running on port ${status.port} · Cast from phones or UPnP apps to this device',
                )
              : l10n.pick(
                  '开启后将本机作为局域网 DLNA 音箱接收外部投屏音频流',
                  'Advertise this device as a LAN DLNA MediaRenderer speaker',
                ),
          value: running,
          onChanged: _busy ? null : (v) => _toggle(v, name),
        ),
        SettingsTile(
          key: const ValueKey('dlna-receiver.name'),
          icon: Icons.speaker_rounded,
          title: l10n.pick('接收端显示名称', 'Receiver Display Name'),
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
