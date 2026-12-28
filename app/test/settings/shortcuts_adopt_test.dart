import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart';
import 'package:lekis/src/rust/frb_generated.dart';

class _DelayedShortcutsApi implements RustLibApi {
  final Completer<String?> completer = Completer<String?>();

  @override
  Future<String?> crateApiCoreLibraryGetSetting({required String key}) =>
      completer.future;

  @override
  Future<void> crateApiCoreLibrarySetSetting({
    required String key,
    required String value,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('DesktopShortcutsNotifier.adopt prevents late initial restore from overwriting', () async {
    final api = _DelayedShortcutsApi();
    RustLib.initMock(api: api);
    addTearDown(RustLib.dispose);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Triggers _restoreFromCore(), which waits on api.completer.
    container.read(desktopShortcutsProvider);

    final restored = DesktopShortcutConfig.defaults().copyWithBinding(
      DesktopShortcutAction.playPause,
      ShortcutBinding(keyId: LogicalKeyboardKey.keyP.keyId, ctrl: true),
    );
    container.read(desktopShortcutsProvider.notifier).adopt(restored);

    // Complete the stale initial load with a different binding.
    final stale = DesktopShortcutConfig.defaults().copyWithBinding(
      DesktopShortcutAction.playPause,
      ShortcutBinding(keyId: LogicalKeyboardKey.keyX.keyId, ctrl: true),
    );
    api.completer.complete(stale.encodeJson());
    await Future<void>.delayed(Duration.zero);

    expect(
      container
          .read(desktopShortcutsProvider)
          .bindingFor(DesktopShortcutAction.playPause)
          .logicalKey,
      LogicalKeyboardKey.keyP,
    );
  });
}
