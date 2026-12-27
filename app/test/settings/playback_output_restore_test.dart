import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';

PlaybackSnapshotDto _snapshot({
  String? outputDevice,
  OutputModeDto outputMode = OutputModeDto.shared,
}) => PlaybackSnapshotDto(
  state: PlaybackStateDto.idle,
  positionMs: BigInt.zero,
  durationMs: BigInt.zero,
  queueLen: 0,
  volume: 1.0,
  outputDevice: outputDevice,
  outputMode: outputMode,
  repeat: RepeatModeDto.off,
  shuffle: ShuffleModeDto.off,
  gapless: true,
  queueVersion: BigInt.zero,
  playbackSpeed: 1.0,
  skipSilence: false,
);

void main() {
  const builtin = OutputDeviceDto(
    id: 'alsa:default',
    name: 'Built-in Audio',
    isDefault: true,
    supportsExclusive: false,
  );
  const usbDac = OutputDeviceDto(
    id: 'alsa:hw:CARD=USB_DAC,DEV=0',
    name: 'USB Hi-Fi DAC',
    isDefault: false,
    supportsExclusive: true,
  );

  group('PlaybackOutput startup restore & DAC reconnection (#23)', () {
    test('syncs restored DAC and exclusive mode to playbackOutputProvider even when provider was already read on frame 1 and Rust snapshot lags', () async {
      final settings = <String, String>{
        SettingKeys.outputDevice: usbDac.id,
        SettingKeys.outputMode: OutputModeDto.exclusive.name,
      };
      final setDeviceCalls = <String?>[];
      final setModeCalls = <OutputModeDto>[];
      // Simulate Rust's async EngineCommand channel: snapshot still reports
      // `null` / `shared` right after `setOutputDevice` / `setOutputMode`.
      var snapshot = _snapshot();

      final container = ProviderContainer(
        overrides: [
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              playbackSnapshot: () => snapshot,
              listOutputDevices: () => const [builtin, usbDac],
              setOutputDevice: setDeviceCalls.add,
              setOutputMode: (mode) {
                setModeCalls.add(mode);
                return mode;
              },
              getSetting: (key) async => settings[key],
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Frame 1: PlayerBar reads playbackOutputProvider BEFORE startup
      // restore runs, caching `selectedDeviceId == null` (System Default).
      final initial = container.read(playbackOutputProvider);
      expect(initial.selectedDeviceId, isNull);
      expect(initial.mode, OutputModeDto.shared);

      // Background service restores saved output device & mode.
      await restorePlaybackOutput(container);

      expect(setDeviceCalls, [usbDac.id]);
      expect(setModeCalls, [OutputModeDto.exclusive]);

      // UI state reflects the restored DAC immediately without manual refresh.
      final restored = container.read(playbackOutputProvider);
      expect(restored.selectedDeviceId, usbDac.id);
      expect(restored.mode, OutputModeDto.exclusive);
      expect(restored.exclusiveSupported, isTrue);
    });

    test('does not overwrite a fast user device selection made before startup restore completes', () async {
      final settings = <String, String>{
        SettingKeys.outputDevice: usbDac.id,
        SettingKeys.outputMode: OutputModeDto.exclusive.name,
      };
      final readGate = Completer<void>();
      final setDeviceCalls = <String?>[];
      final container = ProviderContainer(
        overrides: [
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              playbackSnapshot: () => _snapshot(),
              listOutputDevices: () => const [builtin, usbDac],
              setOutputDevice: setDeviceCalls.add,
              setOutputMode: (mode) => mode,
              getSetting: (key) async {
                await readGate.future;
                return settings[key];
              },
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final restoreFuture = restorePlaybackOutput(container);
      // User explicitly selects System Default before startup restore finishes.
      await container.read(playbackOutputProvider.notifier).selectDevice(null);
      readGate.complete();
      await restoreFuture;

      expect(setDeviceCalls, [null]);
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
      expect(settings[SettingKeys.outputDevice], '');
    });

    test('reconnects saved DAC on refresh when DAC was powered off at launch, without overriding explicit System Default', () async {
      final settings = <String, String>{
        SettingKeys.outputDevice: usbDac.id,
        SettingKeys.outputMode: OutputModeDto.exclusive.name,
      };
      var connectedDevices = <OutputDeviceDto>[builtin];
      var snapshot = _snapshot();
      final setDeviceCalls = <String?>[];

      final container = ProviderContainer(
        overrides: [
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              playbackSnapshot: () => snapshot,
              listOutputDevices: () => List.unmodifiable(connectedDevices),
              setOutputDevice: (id) {
                setDeviceCalls.add(id);
                snapshot = _snapshot(
                  outputDevice: id,
                  outputMode: snapshot.outputMode,
                );
              },
              setOutputMode: (mode) {
                snapshot = _snapshot(
                  outputDevice: snapshot.outputDevice,
                  outputMode: mode,
                );
                return mode;
              },
              getSetting: (key) async => settings[key],
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // At launch, DAC is offline -> stays on System Default, keeps saved setting.
      await restorePlaybackOutput(container);
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
      expect(settings[SettingKeys.outputDevice], usbDac.id);
      expect(setDeviceCalls, isEmpty);

      // User powers on the DAC and clicks Refresh.
      connectedDevices = [builtin, usbDac];
      container.read(playbackOutputProvider.notifier).refresh();
      await Future<void>.delayed(Duration.zero);

      expect(setDeviceCalls, [usbDac.id]);
      final reconnected = container.read(playbackOutputProvider);
      expect(reconnected.selectedDeviceId, usbDac.id);
      expect(reconnected.mode, OutputModeDto.exclusive);

      // If user explicitly switches back to System Default, refresh must stay default.
      await container.read(playbackOutputProvider.notifier).selectDevice(null);
      expect(settings[SettingKeys.outputDevice], '');
      container.read(playbackOutputProvider.notifier).refresh();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
    });
  });
}
