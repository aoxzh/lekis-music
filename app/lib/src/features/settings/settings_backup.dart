// Settings & full library export/import (SET-02):
// - Full library user-state backup JSON (settings, loved/ratings/play counts,
//   folders, playlists, smart playlists, overlays — never includes secrets).
// - Batch export of all static playlists as `.m3u8` files.
// - Quick clipboard JSON subset for non-secret settings.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/theme_preference.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/app_locale.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/tab_bar_style.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';
import 'widgets/settings_widgets.dart';

const _backupKeys = [
  SettingKeys.gapless,
  SettingKeys.video,
  SettingKeys.replayGain,
  SettingKeys.homeSsids,
  SettingKeys.mobileStreamQuality,
  SettingKeys.pauseOnMetered,
  SettingKeys.outputDevice,
  SettingKeys.outputMode,
  SettingKeys.autoScanLocalMusic,
  themeSettingKey,
  appLocaleSettingKey,
  nowPlayingStyleSettingKey,
  walkmanKeySoundsSettingKey,
  walkmanHapticsSettingKey,
  tabBarStyleSettingKey,
  navBarPositionSettingKey,
  'ui.lyrics_stage',
  'ui.lyrics_sparks',
];

TextStyle? _monospace(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodySmall?.copyWith(
    fontFamily: 'monospace',
    color: theme.colorScheme.onSurface,
  );
}

class SettingsBackupSection extends ConsumerWidget {
  const SettingsBackupSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsSection(
      title: SettingsStrings.backup,
      children: [
        SettingsTile(
          key: const ValueKey('backup.full-export'),
          icon: Icons.backup_outlined,
          title: l10n.pick('导出完整资料库备份 (.json)', 'Export Full Library Backup (.json)'),
          subtitle: Text(
            l10n.pick(
              '导出偏好设置、收藏、评分、播放次数、歌单文件夹、全部歌单与标签覆盖层（不含任何密码或密钥）',
              'Exports settings, loved/ratings, play counts, folders, playlists & overlays (excludes all credentials)',
            ),
          ),
          onTap: () => _exportFullBackup(context),
        ),
        SettingsTile(
          key: const ValueKey('backup.full-import'),
          icon: Icons.restore_page_outlined,
          title: l10n.pick('从完整备份恢复 (.json)', 'Restore Full Backup (.json)'),
          subtitle: Text(
            l10n.pick(
              '导入先前保存的 Lekis 全量备份文件并合并恢复资料库用户数据',
              'Import a previously saved Lekis backup JSON and restore library state',
            ),
          ),
          onTap: () => _importFullBackup(context, ref),
        ),
        SettingsTile(
          key: const ValueKey('backup.batch-m3u8'),
          icon: Icons.library_music_outlined,
          title: l10n.pick('批量导出全部歌单 (.m3u8)', 'Batch Export All Playlists (.m3u8)'),
          subtitle: Text(
            l10n.pick(
              '将所有普通歌单一次性导出为 UTF-8 M3U8 文件保存到指定文件夹',
              'Export every static playlist as UTF-8 .m3u8 files into a chosen folder',
            ),
          ),
          onTap: () => _batchExportM3u8(context),
        ),
        SettingsTile(
          icon: Icons.upload_file_outlined,
          title: l10n.pick('快速复制设置 (剪贴板)', 'Quick Export Settings (Clipboard)'),
          subtitle: Text(
            l10n.pick(
              '仅复制轻量设置 JSON 到剪贴板（不含歌单和播放历史）',
              'Copy lightweight settings JSON to clipboard',
            ),
          ),
          onTap: () => _export(context),
        ),
        SettingsTile(
          icon: Icons.download_outlined,
          title: l10n.pick('粘贴恢复设置 (剪贴板)', 'Quick Import Settings (Clipboard)'),
          subtitle: Text(
            l10n.pick(
              '粘贴之前复制的轻量设置 JSON，覆盖当前设置',
              'Paste exported settings JSON to restore',
            ),
          ),
          onTap: () => _import(context, ref),
        ),
      ],
    );
  }

  Future<void> _exportFullBackup(BuildContext context) async {
    final l10n = context.l10n;
    try {
      final raw = await core.exportFullBackup();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final fileName = 'lekis-backup-$stamp.json';
      final saved = await FilePicker.saveFile(
        dialogTitle: l10n.pick('保存完整资料库备份', 'Save Full Library Backup'),
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(raw)),
        mimeType: 'application/json',
      );
      if (saved != null && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                l10n.pick('已保存完整备份：$fileName', 'Saved full backup: $fileName'),
              ),
            ),
          );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.pick('导出完整备份失败：$e', 'Full backup export failed: $e'),
            ),
          ),
        );
    }
  }

  Future<void> _importFullBackup(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: l10n.pick('选择 Lekis 全量备份文件', 'Pick Lekis Backup JSON'),
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (file == null || !context.mounted) return;
      final bytes = await file.readAsBytes();
      final raw = utf8.decode(bytes, allowMalformed: true);
      if (!context.mounted) return;
      final confirmed = await showLekisPanel<bool>(
        context,
        builder: (dialog) => LekisPanel(
          title: l10n.pick('恢复完整资料库备份', 'Restore Full Backup'),
          body: Text(
            l10n.pick(
              '将从「${file.name}」恢复非敏感偏好设置、收藏/评分/播放记录、歌单文件夹、全部歌单与标签覆盖层。现有资料库曲目不会被删除。是否继续？',
              'Restore settings, loved/ratings/play counts, folders, playlists, and tag overlays from "${file.name}"? Existing library tracks will not be deleted.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(l10n.pick('取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(l10n.pick('开始恢复', 'Restore')),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      final report = await core.importFullBackup(rawJson: raw);
      ref.invalidate(playlistsProvider);
      ref.invalidate(playlistFoldersProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.pick(
                '恢复完成：设置 ${report.settingsRestored} 项 · 曲目状态 ${report.userStatesRestored} 首 · 文件夹 ${report.foldersRestored} 个 · 歌单 ${report.playlistsRestored} 张（${report.playlistItemsRestored} 首）· 标签覆盖 ${report.overlaysRestored} 项',
                'Restored: ${report.settingsRestored} settings · ${report.userStatesRestored} track states · ${report.foldersRestored} folders · ${report.playlistsRestored} playlists (${report.playlistItemsRestored} items) · ${report.overlaysRestored} overlays',
              ),
            ),
          ),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.pick('恢复备份失败：$e', 'Backup restore failed: $e')),
          ),
        );
    }
  }

  Future<void> _batchExportM3u8(BuildContext context) async {
    final l10n = context.l10n;
    try {
      final map = await core.exportAllPlaylistsM3U();
      if (!context.mounted) return;
      if (map.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                l10n.pick('没有可导出的普通歌单', 'No static playlists to export'),
              ),
            ),
          );
        return;
      }
      // ignore: deprecated_member_use
      final dirPath = await FilePicker.getDirectoryPath(
        dialogTitle: l10n.pick('选择保存歌单的文件夹', 'Choose folder for exported playlists'),
      );
      if (dirPath == null || dirPath.isEmpty || !context.mounted) return;
      final sep = Platform.pathSeparator;
      var written = 0;
      for (final entry in map.entries) {
        final safeName = entry.key.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final filePath = '$dirPath$sep$safeName';
        await File(filePath).writeAsString(entry.value, encoding: utf8);
        written++;
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.pick(
                '已导出 $written 个歌单到 $dirPath',
                'Exported $written playlists to $dirPath',
              ),
            ),
          ),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.pick('批量导出失败：$e', 'Batch playlist export failed: $e'),
            ),
          ),
        );
    }
  }

  Future<void> _export(BuildContext context) async {
    final map = <String, String>{};
    for (final key in _backupKeys) {
      final value = await core.getSetting(key: key);
      if (value != null) map[key] = value;
    }
    final text = const JsonEncoder.withIndent('  ').convert(map);
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    await showLekisPanel<void>(
      context,
      builder: (context) => LekisPanel(
        title: context.l10n.pick('设置已复制', 'Settings Copied'),
        body: SelectableText(text, style: _monospace(context)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.pick('关闭', 'Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    String? error;
    final decoded = await showLekisPanel<Map<String, dynamic>>(
      context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => LekisPanel(
          title: context.l10n.pick('导入设置', 'Import Settings'),
          body: TextField(
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 14,
            style: _monospace(context),
            onChanged: (_) {
              if (error != null) setState(() => error = null);
            },
            decoration: InputDecoration(
              hintText: context.l10n.pick('粘贴导出的 JSON', 'Paste exported JSON'),
              errorText: error,
              errorMaxLines: 2,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.pick('取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final data = jsonDecode(controller.text);
                  if (data is Map<String, dynamic>) {
                    Navigator.of(context).pop(data);
                  } else {
                    setState(
                      () => error = context.l10n.pick(
                        '顶层必须是 JSON 对象',
                        'Top-level value must be a JSON object',
                      ),
                    );
                  }
                } on FormatException {
                  setState(
                    () => error = context.l10n.pick(
                      '无法读取 JSON，请检查格式',
                      'Check the JSON format',
                    ),
                  );
                }
              },
              child: Text(context.l10n.pick('导入', 'Import')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (decoded == null || !context.mounted) return;
    try {
      var applied = 0;
      for (final entry in decoded.entries) {
        if (!_backupKeys.contains(entry.key)) continue;
        final value = entry.value;
        if (value is! String) continue;
        await core.setSetting(key: entry.key, value: value);
        ref.invalidate(settingProvider(entry.key));
        applied++;
      }
      final theme = decoded[themeSettingKey];
      if (theme is String) {
        await setThemePreference(ref, ThemePreference.fromStorage(theme));
      }
      final tab = decoded[tabBarStyleSettingKey];
      if (tab is String) {
        await ref
            .read(tabBarStyleProvider.notifier)
            .set(TabBarStyle.fromStorage(tab));
      }
      final navPos = decoded[navBarPositionSettingKey];
      if (navPos is String) {
        await ref
            .read(navBarPositionProvider.notifier)
            .set(NavBarPosition.fromStorage(navPos));
      }
      final locale = decoded[appLocaleSettingKey];
      if (locale is String) {
        await ref
            .read(appLocaleProvider.notifier)
            .set(AppLocalePreference.fromStorage(locale));
      }
      final npStyle = decoded[nowPlayingStyleSettingKey];
      if (npStyle is String) {
        await ref
            .read(nowPlayingStyleProvider.notifier)
            .set(NowPlayingStyle.fromStorage(npStyle));
      }
      final wmSounds = decoded[walkmanKeySoundsSettingKey];
      if (wmSounds is String) {
        await ref
            .read(walkmanKeySoundsProvider.notifier)
            .set(wmSounds != 'false');
      }
      final wmHaptics = decoded[walkmanHapticsSettingKey];
      if (wmHaptics is String) {
        await ref
            .read(walkmanHapticsProvider.notifier)
            .set(wmHaptics != 'false');
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.pick('已导入 $applied 项设置', 'Imported $applied settings'),
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.pick('导入失败：$e', 'Import failed: $e')),
        ),
      );
    }
  }
}
