// Windows-only settings for the notification-area icon, close behaviour, and startup.

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import '../../platform/ui_profile.dart';
import '../sources/common.dart';
import 'desktop_tray_settings.dart';
import 'strings.dart';
import 'widgets/settings_widgets.dart';

class DesktopTraySettingsSection extends ConsumerStatefulWidget {
  const DesktopTraySettingsSection({super.key});

  static bool get isSupported => UiProfile.current.supportsTray;

  @override
  ConsumerState<DesktopTraySettingsSection> createState() =>
      _DesktopTraySettingsSectionState();
}

class _DesktopTraySettingsSectionState
    extends ConsumerState<DesktopTraySettingsSection> {
  bool? _launchAtStartup;

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.windows) {
      try {
        _launchAtStartup = core.isLaunchAtStartupEnabled();
      } catch (_) {
        _launchAtStartup = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!DesktopTraySettingsSection.isSupported) return const SizedBox.shrink();

    final l10n = context.l10n;
    final settings = ref.watch(desktopTraySettingsProvider);
    final notifier = ref.read(desktopTraySettingsProvider.notifier);
    Future<void> save(Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        if (context.mounted) {
          showFeatureSnack(
            context,
            '${SettingsStrings.saveFailed}：${describeCoreError(error)}',
          );
        }
      }
    }

    return SettingsSection(
      title: SettingsStrings.system,
      children: [
        KeyedSubtree(
          key: const ValueKey('desktop-tray-enabled'),
          child: SettingsSwitchTile(
            icon: Icons.notifications_none_rounded,
            title: SettingsStrings.desktopTrayEnabled,
            subtitle: SettingsStrings.desktopTrayEnabledHint,
            value: settings.trayEnabled,
            onChanged: (value) => save(() => notifier.setTrayEnabled(value)),
          ),
        ),
        KeyedSubtree(
          key: const ValueKey('desktop-tray-close-to-tray'),
          child: SettingsSwitchTile(
            icon: Icons.close_fullscreen_rounded,
            title: SettingsStrings.desktopTrayCloseToTray,
            subtitle: settings.trayEnabled
                ? SettingsStrings.desktopTrayCloseToTrayHint
                : SettingsStrings.desktopTrayNeedsIcon,
            value: settings.closeToTray,
            onChanged: settings.trayEnabled
                ? (value) => save(() => notifier.setCloseToTray(value))
                : null,
          ),
        ),
        if (defaultTargetPlatform == TargetPlatform.windows &&
            _launchAtStartup != null)
          KeyedSubtree(
            key: const ValueKey('desktop-launch-at-startup'),
            child: SettingsSwitchTile(
              icon: Icons.power_settings_new_rounded,
              title: l10n.pick(
                '开机自动启动',
                'Launch at Startup',
                zhTw: '開機自動啟動',
                ja: 'システム起動時に自動開始',
              ),
              subtitle: l10n.pick(
                '登录 Windows 时自动在后台启动月兔音乐',
                'Automatically start Lekis Music when signing in to Windows',
                zhTw: '登入 Windows 時自動在背景啟動月兔音樂',
                ja: 'Windows にサインインした際、バックグラウンドで自動起動します',
              ),
              value: _launchAtStartup!,
              onChanged: (value) => save(() async {
                core.setLaunchAtStartup(enabled: value);
                setState(() => _launchAtStartup = value);
              }),
            ),
          ),
      ],
    );
  }
}
