import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/settings/settings_backup.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/theme_preference.dart';
import 'package:lekis/src/l10n/app_locale.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/theme/theme_settings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'quick-backup keys include autoPlayOnStartup, fontScale, and listDensity',
    () {
      expect(settingsBackupKeys, contains(SettingKeys.autoPlayOnStartup));
      expect(settingsBackupKeys, contains(SettingKeys.fontScale));
      expect(settingsBackupKeys, contains(SettingKeys.listDensity));
      expect(settingsBackupKeys, contains(SettingKeys.lyricsDialButton));
      expect(settingsBackupKeys, contains(SettingKeys.lyricsSourceBadge));
      expect(settingsBackupKeys, contains(SettingKeys.lyricsSingButton));
      expect(settingsBackupKeys, contains(SettingKeys.lyricsShareButton));
      expect(settingsBackupKeys, contains(SettingKeys.lyricsOffsetBar));
    },
  );

  test(
    'syncRestoredSettings re-hydrates UI providers via ProviderContainer',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await syncRestoredSettings(
        container,
        fullBackup: false,
        decoded: {
          themeSettingKey: ThemePreference.oledBlack.storageValue,
          SettingKeys.fontScale: '1.45',
          SettingKeys.listDensity: ListDensity.compact.storageValue,
          appLocaleSettingKey: AppLocalePreference.ja.storageValue,
          nowPlayingStyleSettingKey: NowPlayingStyle.walkman.storageValue,
          navBarPositionSettingKey: NavBarPosition.left.storageValue,
          SettingKeys.rememberLastView: 'false',
        },
      );

      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(container.read(oledBlackProvider), isTrue);
      expect(container.read(fontScaleProvider), 1.45);
      expect(container.read(listDensityProvider), ListDensity.compact);
      expect(container.read(appLocaleProvider), AppLocalePreference.ja);
      expect(container.read(nowPlayingStyleProvider), NowPlayingStyle.walkman);
      expect(container.read(navBarPositionProvider), NavBarPosition.left);
      expect(container.read(rememberLastViewProvider), isFalse);
    },
  );

  testWidgets(
    'syncRestoredSettings completes safely after originating ConsumerWidget unmounts',
    (tester) async {
      final gate = Completer<void>();
      final values = <String, String>{
        themeSettingKey: ThemePreference.light.storageValue,
        SettingKeys.fontScale: '1.60',
        SettingKeys.listDensity: ListDensity.compact.storageValue,
      };
      final container = ProviderContainer();
      addTearDown(container.dispose);

      late Future<void> restoreFuture;
      final showBackupHost = ValueNotifier<bool>(true);
      addTearDown(showBackupHost.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: showBackupHost,
              builder: (context, visible, _) => visible
                  ? Consumer(
                      builder: (context, ref, _) => TextButton(
                        key: const ValueKey('trigger-restore'),
                        onPressed: () {
                          final captured = ProviderScope.containerOf(
                            context,
                            listen: false,
                          );
                          restoreFuture = syncRestoredSettings(
                            captured,
                            fullBackup: true,
                            readSettingOverride: (key) async {
                              await gate.future;
                              return values[key];
                            },
                          );
                        },
                        child: const Text('Restore'),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('trigger-restore')));
      await tester.pump();

      // Unmount the originating Consumer widget while restore awaits I/O.
      showBackupHost.value = false;
      await tester.pumpAndSettle();

      gate.complete();
      await restoreFuture;

      expect(container.read(themeModeProvider), ThemeMode.light);
      expect(container.read(fontScaleProvider), 1.60);
      expect(container.read(listDensityProvider), ListDensity.compact);
      expect(tester.takeException(), isNull);
    },
  );
}
