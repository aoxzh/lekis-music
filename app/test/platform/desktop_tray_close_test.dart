import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/desktop_tray_settings.dart';
import 'package:lekis/src/platform/desktop_tray/desktop_tray_controller.dart';
import 'package:lekis/src/shell/navigation_state.dart';

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref);

  int pauseCalls = 0;

  @override
  void pause() {
    pauseCalls++;
  }
}

class _FakePlaybackSession extends PlaybackSessionController {
  _FakePlaybackSession(super.ref);

  int saveCalls = 0;
  Completer<void>? gate;

  @override
  Future<void> saveNow() async {
    saveCalls++;
    if (gate != null) await gate!.future;
  }
}

class _FakeLastView extends LastViewPersistenceController {
  _FakeLastView(super.ref);

  int saveCalls = 0;
  Completer<void>? gate;

  @override
  Future<void> saveNow() async {
    saveCalls++;
    if (gate != null) await gate!.future;
  }
}

class _FixedTraySettings extends DesktopTraySettingsNotifier {
  _FixedTraySettings(this._initial);

  final DesktopTraySettings _initial;

  @override
  DesktopTraySettings build() => _initial;
}

final _testTrayProvider = Provider<DesktopTrayController>((ref) {
  throw UnimplementedError('override in test');
});

void main() {
  group('DesktopTrayController Linux close & StatusNotifier guard', () {
    test('skips tray creation and bypasses close-to-tray when StatusNotifier is unavailable on Linux', () async {
      late _FakePlayerActions actions;
      late _FakePlaybackSession session;
      late _FakeLastView lastView;
      var createCalls = 0;
      final sessionGate = Completer<void>();
      final viewGate = Completer<void>();

      final container = ProviderContainer(
        overrides: [
          desktopTraySettingsProvider.overrideWith(
            () => _FixedTraySettings(
              const DesktopTraySettings(trayEnabled: true, closeToTray: true),
            ),
          ),
          playerActionsProvider.overrideWith(
            (ref) => actions = _FakePlayerActions(ref),
          ),
          playbackSessionProvider.overrideWith(
            (ref) => session = _FakePlaybackSession(ref)..gate = sessionGate,
          ),
          lastViewPersistenceProvider.overrideWith(
            (ref) => lastView = _FakeLastView(ref)..gate = viewGate,
          ),
          _testTrayProvider.overrideWith(
            (ref) => DesktopTrayController(
              ref,
              isLinuxOverride: true,
              traySupportedOverride: true,
              hasTrayIconOverride: true,
              statusNotifierProbe: () async => false,
              onCreateTrayOverride: () async => createCalls++,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(_testTrayProvider);
      await controller.applySettings(
        const DesktopTraySettings(trayEnabled: true, closeToTray: true),
      );
      expect(createCalls, 0);

      // Direct close must await both saves and pause audio before returning.
      var done = false;
      final closeFuture = controller.handleCloseRequestForTest().then((hide) {
        done = true;
        return hide;
      });
      await Future<void>.delayed(Duration.zero);
      expect(actions.pauseCalls, 1);
      expect(session.saveCalls, 1);
      expect(lastView.saveCalls, 1);
      expect(done, isFalse);

      // Concurrent close request coalesces onto the in-flight pause/save.
      final secondClose = controller.handleCloseRequestForTest();
      await Future<void>.delayed(Duration.zero);
      expect(actions.pauseCalls, 1);
      expect(session.saveCalls, 1);

      sessionGate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);

      viewGate.complete();
      expect(await closeFuture, isFalse);
      expect(await secondClose, isFalse);
    });

    test(
      'hides to tray without pausing when Linux StatusNotifier is available',
      () async {
        _FakePlayerActions? actions;
        var createCalls = 0;

        final container = ProviderContainer(
          overrides: [
            desktopTraySettingsProvider.overrideWith(
              () => _FixedTraySettings(
                const DesktopTraySettings(trayEnabled: true, closeToTray: true),
              ),
            ),
            playerActionsProvider.overrideWith(
              (ref) => actions = _FakePlayerActions(ref),
            ),
            _testTrayProvider.overrideWith(
              (ref) => DesktopTrayController(
                ref,
                isLinuxOverride: true,
                traySupportedOverride: true,
                hasTrayIconOverride: true,
                statusNotifierProbe: () async => true,
                onCreateTrayOverride: () async => createCalls++,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final controller = container.read(_testTrayProvider);
        await controller.applySettings(
          const DesktopTraySettings(trayEnabled: true, closeToTray: true),
        );
        expect(createCalls, 1);

        expect(await controller.handleCloseRequestForTest(), isTrue);
        expect(actions?.pauseCalls ?? 0, 0);
      },
    );

    test(
      'direct close pauses and finishes even if closeToTray is false',
      () async {
        late _FakePlayerActions actions;
        late _FakePlaybackSession session;
        late _FakeLastView lastView;

        final container = ProviderContainer(
          overrides: [
            desktopTraySettingsProvider.overrideWith(
              () => _FixedTraySettings(
                const DesktopTraySettings(
                  trayEnabled: true,
                  closeToTray: false,
                ),
              ),
            ),
            playerActionsProvider.overrideWith(
              (ref) => actions = _FakePlayerActions(ref),
            ),
            playbackSessionProvider.overrideWith(
              (ref) => session = _FakePlaybackSession(ref),
            ),
            lastViewPersistenceProvider.overrideWith(
              (ref) => lastView = _FakeLastView(ref),
            ),
            _testTrayProvider.overrideWith(
              (ref) => DesktopTrayController(
                ref,
                isLinuxOverride: false,
                traySupportedOverride: true,
                hasTrayIconOverride: true,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final controller = container.read(_testTrayProvider);
        expect(await controller.handleCloseRequestForTest(), isFalse);
        expect(actions.pauseCalls, 1);
        expect(session.saveCalls, 1);
        expect(lastView.saveCalls, 1);
      },
    );
  });
}
