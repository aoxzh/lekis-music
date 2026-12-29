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
import 'package:lekis/src/features/library/library_actions.dart'
    show describeCoreError, lovedOverridesProvider, ratingOverridesProvider;
import 'package:lekis/src/features/library/library_providers.dart'
    show likedTracksListProvider, lovedCountProvider;
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/autoplay_provider.dart';
import 'package:lekis/src/features/player/timer_display_mode.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart'
    show DesktopShortcutConfig, desktopShortcutsProvider;
import 'package:lekis/src/features/settings/theme_preference.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/app_locale.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';
import 'widgets/settings_widgets.dart';

const _backupKeys = [
  SettingKeys.gapless,
  SettingKeys.autoSkipUnplayable,
  SettingKeys.autoPlayOnStartup,
  SettingKeys.video,
  SettingKeys.replayGain,
  autoplayEnabledSettingKey,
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
  timerShowRemainingSettingKey,
  navBarPositionSettingKey,
  SettingKeys.rememberLastView,
  SettingKeys.paneWidths,
  SettingKeys.listDensity,
  SettingKeys.fontScale,
  SettingKeys.desktopShortcuts,
  'ui.lyrics_stage',
  'ui.lyrics_sparks',
  SettingKeys.lyricsDialButton,
  SettingKeys.lyricsSourceBadge,
  SettingKeys.lyricsSingButton,
  SettingKeys.lyricsShareButton,
  SettingKeys.lyricsOffsetBar,
];

@visibleForTesting
List<String> get settingsBackupKeys => _backupKeys;

void _showBackupSnack(ScaffoldMessengerState? messenger, String message) {
  if (messenger == null || !messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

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
          title: l10n.arb.settingsExportFullLibraryBackupJson,
          subtitle: Text(l10n.arb.settingsExportsSettingsLovedRatingsPlay),
          onTap: () => _exportFullBackup(context),
        ),
        SettingsTile(
          key: const ValueKey('backup.full-import'),
          icon: Icons.restore_page_outlined,
          title: l10n.arb.settingsRestoreFullBackupJson,
          subtitle: Text(l10n.arb.settingsImportAPreviouslySavedLekis),
          onTap: () => _importFullBackup(context),
        ),
        SettingsTile(
          key: const ValueKey('backup.batch-m3u8'),
          icon: Icons.library_music_outlined,
          title: l10n.arb.settingsBatchExportAllPlaylistsM3u8,
          subtitle: Text(l10n.arb.settingsExportEveryStaticPlaylistAs),
          onTap: () => _batchExportM3u8(context),
        ),
        SettingsTile(
          icon: Icons.upload_file_outlined,
          title: l10n.arb.settingsQuickExportSettingsClipboard,
          subtitle: Text(l10n.arb.settingsCopyLightweightSettingsJsonTo),
          onTap: () => _export(context),
        ),
        SettingsTile(
          icon: Icons.download_outlined,
          title: l10n.arb.settingsQuickImportSettingsClipboard,
          subtitle: Text(l10n.arb.settingsPasteExportedSettingsJsonTo),
          onTap: () => _import(context),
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
        dialogTitle: l10n.arb.settingsSaveFullLibraryBackup,
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(raw)),
        mimeType: 'application/json',
      );
      if (saved != null && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.arb.settingsSavedFullBackup(fileName))),
          );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.arb.settingsFullBackupExportFailed(describeCoreError(e)),
            ),
          ),
        );
    }
  }

  Future<void> _importFullBackup(BuildContext context) async {
    // Capture container and messenger before the first await so navigating
    // away from Settings mid-restore never touches a disposed WidgetRef.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = context.l10n;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: l10n.arb.settingsPickLekisBackupJson,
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
          title: l10n.arb.settingsRestoreFullBackup,
          body: Text(
            l10n.arb.settingsRestoreSettingsLovedRatingsPlay(file.name),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(l10n.arb.actionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(l10n.arb.settingsRestore),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      final report = await core.importFullBackup(rawJson: raw);
      await syncRestoredSettings(container, fullBackup: true);
      _showBackupSnack(
        messenger,
        l10n.arb.settingsRestoredSettingsTrackStatesFolders(
          report.settingsRestored,
          report.userStatesRestored,
          report.foldersRestored,
          report.playlistsRestored,
          report.playlistItemsRestored,
          report.overlaysRestored,
        ),
      );
    } catch (e) {
      _showBackupSnack(
        messenger,
        l10n.arb.settingsBackupRestoreFailed(describeCoreError(e)),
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
            SnackBar(content: Text(l10n.arb.settingsNoStaticPlaylistsToExport)),
          );
        return;
      }
      // ignore: deprecated_member_use
      final dirPath = await FilePicker.getDirectoryPath(
        dialogTitle: l10n.arb.settingsChooseFolderForExportedPlaylists,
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
              l10n.arb.settingsExportedPlaylistsTo(written, dirPath),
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
              l10n.arb.settingsBatchPlaylistExportFailed(describeCoreError(e)),
            ),
          ),
        );
    }
  }

  Future<void> _export(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = context.l10n;
    try {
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
          title: context.l10n.arb.settingsCopied2,
          body: SelectableText(text, style: _monospace(context)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.arb.connectClose),
            ),
          ],
        ),
      );
    } catch (e) {
      _showBackupSnack(
        messenger,
        l10n.arb.settingsFullBackupExportFailed(describeCoreError(e)),
      );
    }
  }

  Future<void> _import(BuildContext context) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final arb = context.l10n.arb;
    final controller = TextEditingController();
    String? error;
    final decoded = await showLekisPanel<Map<String, dynamic>>(
      context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => LekisPanel(
          title: context.l10n.arb.settingsImportSettings,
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
              hintText: context.l10n.arb.settingsPasteExportedJson,
              errorText: error,
              errorMaxLines: 2,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.arb.actionCancel),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final data = jsonDecode(controller.text);
                  if (data is Map<String, dynamic>) {
                    Navigator.of(context).pop(data);
                  } else {
                    setState(
                      () =>
                          error = context.l10n.arb.settingsTopLevelValueMustBe,
                    );
                  }
                } on FormatException {
                  setState(
                    () => error = context.l10n.arb.settingsCheckTheJsonFormat,
                  );
                }
              },
              child: Text(context.l10n.arb.playlistImport),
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
        if (!_backupKeys.contains(entry.key) &&
            entry.key != SettingKeys.desktopShortcuts) {
          continue;
        }
        final value = entry.value;
        if (value is! String) continue;
        await core.setSetting(key: entry.key, value: value);
        container.invalidate(settingProvider(entry.key));
        applied++;
      }
      await syncRestoredSettings(
        container,
        decoded: decoded,
        fullBackup: false,
      );
      _showBackupSnack(messenger, arb.settingsImportedSettings(applied));
    } catch (e) {
      _showBackupSnack(
        messenger,
        arb.settingsImportFailed(describeCoreError(e)),
      );
    }
  }
}

/// Re-hydrates all UI, layout, playback, shortcut, and user-state providers
/// after either a full library backup restore or a clipboard settings import.
///
/// Uses the root [ProviderContainer] instead of a page [WidgetRef] so
/// unmounting the Settings page mid-restore never throws a disposed-ref error.
@visibleForTesting
Future<void> syncRestoredSettings(
  ProviderContainer container, {
  Map<String, dynamic>? decoded,
  required bool fullBackup,
  Future<String?> Function(String key)? readSettingOverride,
}) async {
  Future<String?> readSetting(String key) async {
    if (readSettingOverride != null) {
      return readSettingOverride(key);
    }
    if (!fullBackup) {
      final raw = decoded?[key];
      return raw is String ? raw : null;
    }
    try {
      return await core.getSetting(key: key);
    } catch (_) {
      return null;
    }
  }

  if (fullBackup) {
    for (final key in _backupKeys) {
      container.invalidate(settingProvider(key));
    }
    container.invalidate(settingProvider(SettingKeys.desktopShortcuts));
    if (readSettingOverride == null) {
      await restoreThemePreference(container);
      await container
          .read(playbackOutputProvider.notifier)
          .restoreSaved(force: true);
      await restoreListDensity(container);
      await restoreFontScale(container);
    } else {
      final theme = await readSetting(themeSettingKey);
      if (theme != null) {
        applyThemePreference(container, ThemePreference.fromStorage(theme));
      }
      final listDensity = await readSetting(SettingKeys.listDensity);
      if (listDensity != null) {
        container
            .read(listDensityProvider.notifier)
            .adopt(ListDensity.fromStorage(listDensity));
      }
      final fontScale = parseFontScale(
        await readSetting(SettingKeys.fontScale),
      );
      if (fontScale != null) {
        container.read(fontScaleProvider.notifier).adopt(fontScale);
      }
    }
  } else {
    final theme = await readSetting(themeSettingKey);
    if (theme != null) {
      applyThemePreference(container, ThemePreference.fromStorage(theme));
    }
    final listDensity = await readSetting(SettingKeys.listDensity);
    if (listDensity != null) {
      container
          .read(listDensityProvider.notifier)
          .adopt(ListDensity.fromStorage(listDensity));
    }
    final fontScale = parseFontScale(await readSetting(SettingKeys.fontScale));
    if (fontScale != null) {
      container.read(fontScaleProvider.notifier).adopt(fontScale);
    }
    if (decoded != null &&
        (decoded.containsKey(SettingKeys.outputDevice) ||
            decoded.containsKey(SettingKeys.outputMode))) {
      await container
          .read(playbackOutputProvider.notifier)
          .restoreSaved(force: true);
    }
  }

  final navPos = await readSetting(navBarPositionSettingKey);
  if (navPos != null) {
    container
        .read(navBarPositionProvider.notifier)
        .restore(NavBarPosition.fromStorage(navPos));
  }
  final locale = await readSetting(appLocaleSettingKey);
  if (locale != null) {
    container
        .read(appLocaleProvider.notifier)
        .restore(AppLocalePreference.fromStorage(locale));
  }
  final npStyle = await readSetting(nowPlayingStyleSettingKey);
  if (npStyle != null) {
    container
        .read(nowPlayingStyleProvider.notifier)
        .restore(NowPlayingStyle.fromStorage(npStyle));
  }
  final wmSounds = await readSetting(walkmanKeySoundsSettingKey);
  if (wmSounds != null) {
    container
        .read(walkmanKeySoundsProvider.notifier)
        .restore(wmSounds != 'false');
  }
  final wmHaptics = await readSetting(walkmanHapticsSettingKey);
  if (wmHaptics != null) {
    container
        .read(walkmanHapticsProvider.notifier)
        .restore(wmHaptics != 'false');
  }
  final timerRemaining = await readSetting(timerShowRemainingSettingKey);
  if (timerRemaining != null) {
    container
        .read(showRemainingTimeProvider.notifier)
        .restore(timerRemaining == 'true');
  }
  final autoplay = await readSetting(autoplayEnabledSettingKey);
  if (autoplay != null) {
    try {
      await container
          .read(autoplayEnabledProvider.notifier)
          .setEnabled(autoplay == 'true');
    } catch (_) {}
  }
  final rememberLastView = await readSetting(SettingKeys.rememberLastView);
  if (rememberLastView != null) {
    container
        .read(rememberLastViewProvider.notifier)
        .adopt(rememberLastView != 'false');
  }
  final paneWidths = await readSetting(SettingKeys.paneWidths);
  if (paneWidths != null) {
    container
        .read(paneLayoutProvider.notifier)
        .adopt(PaneLayoutState.fromJsonString(paneWidths));
  }
  final shortcuts = await readSetting(SettingKeys.desktopShortcuts);
  if (shortcuts != null && shortcuts.isNotEmpty) {
    try {
      container
          .read(desktopShortcutsProvider.notifier)
          .adopt(DesktopShortcutConfig.decodeJson(shortcuts));
    } catch (_) {}
  }

  if (fullBackup) {
    container.invalidate(playlistsProvider);
    container.invalidate(playlistFoldersProvider);
    container.invalidate(likedTracksListProvider);
    container.invalidate(lovedCountProvider);
    container.invalidate(lovedOverridesProvider);
    container.invalidate(ratingOverridesProvider);
  }
}
