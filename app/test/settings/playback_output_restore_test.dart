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
      expect(settings[SettingKeys.outputDeviceName], '');
      container.read(playbackOutputProvider.notifier).refresh();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
    });

    test('falls back to saved device name preserving ALSA prefix family when card index shifts', () async {
      const dacPlugShifted = OutputDeviceDto(
        id: 'alsa:plughw:CARD=2,DEV=0',
        name: 'USB Hi-Fi DAC',
        isDefault: false,
        supportsExclusive: false,
      );
      const dacHwShifted = OutputDeviceDto(
        id: 'alsa:hw:CARD=2,DEV=0',
        name: 'USB Hi-Fi DAC',
        isDefault: false,
        supportsExclusive: true,
      );
      final settings = <String, String>{
        SettingKeys.outputDevice: 'alsa:hw:CARD=1,DEV=0',
        SettingKeys.outputDeviceName: 'USB Hi-Fi DAC',
        SettingKeys.outputMode: OutputModeDto.exclusive.name,
      };
      final setDeviceCalls = <String?>[];
      final container = ProviderContainer(
        overrides: [
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              playbackSnapshot: () => _snapshot(),
              listOutputDevices: () => const [
                builtin,
                dacPlugShifted,
                dacHwShifted,
              ],
              setOutputDevice: setDeviceCalls.add,
              setOutputMode: (mode) => mode,
              getSetting: (key) async => settings[key],
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restorePlaybackOutput(container);
      await Future<void>.delayed(Duration.zero);

      expect(setDeviceCalls, ['alsa:hw:CARD=2,DEV=0']);
      expect(
        container.read(playbackOutputProvider).selectedDeviceId,
        'alsa:hw:CARD=2,DEV=0',
      );
      expect(settings[SettingKeys.outputDevice], 'alsa:hw:CARD=2,DEV=0');
      expect(settings[SettingKeys.outputDeviceName], 'USB Hi-Fi DAC');
    });

    test(
      're-probes DAC on bounded startup delays and cancels on user edit',
      () async {
        final settings = <String, String>{
          SettingKeys.outputDevice: usbDac.id,
          SettingKeys.outputDeviceName: usbDac.name,
          SettingKeys.outputMode: OutputModeDto.exclusive.name,
        };
        var connected = <OutputDeviceDto>[builtin];
        final setDeviceCalls = <String?>[];

        final container = ProviderContainer(
          overrides: [
            playbackOutputRetryDelaysProvider.overrideWithValue(const [
              Duration(milliseconds: 20),
              Duration(milliseconds: 40),
            ]),
            playbackOutputGatewayProvider.overrideWithValue(
              PlaybackOutputGateway(
                playbackSnapshot: () => _snapshot(),
                listOutputDevices: () => List.unmodifiable(connected),
                setOutputDevice: setDeviceCalls.add,
                setOutputMode: (mode) => mode,
                getSetting: (key) async => settings[key],
                setSetting: (key, value) async => settings[key] = value,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await restorePlaybackOutput(container);
        expect(setDeviceCalls, isEmpty);
        expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);

        // DAC enumerates before the second retry fires.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        connected = [builtin, usbDac];
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(setDeviceCalls, [usbDac.id]);
        expect(
          container.read(playbackOutputProvider).selectedDeviceId,
          usbDac.id,
        );
        expect(
          container.read(playbackOutputProvider).mode,
          OutputModeDto.exclusive,
        );
      },
    );

    test('refresh keeps in-flight selection when snapshot lags and reconnects synchronously from cache', () async {
      final settings = <String, String>{
        SettingKeys.outputDevice: usbDac.id,
        SettingKeys.outputDeviceName: usbDac.name,
        SettingKeys.outputMode: OutputModeDto.exclusive.name,
      };
      var connected = <OutputDeviceDto>[builtin];
      final setDeviceCalls = <String?>[];

      final container = ProviderContainer(
        overrides: [
          playbackOutputRetryDelaysProvider.overrideWithValue(const []),
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              playbackSnapshot: () => _snapshot(),
              listOutputDevices: () => List.unmodifiable(connected),
              setOutputDevice: setDeviceCalls.add,
              setOutputMode: (mode) => mode,
              getSetting: (key) async => settings[key],
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restorePlaybackOutput(container);
      connected = [builtin, usbDac];

      // Synchronous refresh (like PlayerBar._OutputDeviceButton) must reflect
      // the reconnected DAC immediately without waiting for async getSetting.
      container.read(playbackOutputProvider.notifier).refresh();
      final immediate = container.read(playbackOutputProvider);
      expect(immediate.selectedDeviceId, usbDac.id);
      expect(immediate.mode, OutputModeDto.exclusive);
      expect(setDeviceCalls, [usbDac.id]);

      // Subsequent refresh while Rust snapshot is still null keeps selection.
      container.read(playbackOutputProvider.notifier).refresh();
      expect(
        container.read(playbackOutputProvider).selectedDeviceId,
        usbDac.id,
      );
      expect(
        container.read(playbackOutputProvider).mode,
        OutputModeDto.exclusive,
      );

      // User selection also survives a lagging refresh and saves device name.
      await container
          .read(playbackOutputProvider.notifier)
          .selectDevice(builtin.id);
      expect(settings[SettingKeys.outputDevice], builtin.id);
      expect(settings[SettingKeys.outputDeviceName], builtin.name);
      container.read(playbackOutputProvider.notifier).refresh();
      expect(
        container.read(playbackOutputProvider).selectedDeviceId,
        builtin.id,
      );
    });

    test('selectDevice failure does not poison pending state and refresh clears unplugged pending device', () async {
      final settings = <String, String>{
        SettingKeys.outputDevice: usbDac.id,
        SettingKeys.outputDeviceName: usbDac.name,
      };
      var connected = <OutputDeviceDto>[builtin, usbDac];
      var throwOnSet = true;
      final container = ProviderContainer(
        overrides: [
          playbackOutputRetryDelaysProvider.overrideWithValue(const []),
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              playbackSnapshot: () => _snapshot(),
              listOutputDevices: () => List.unmodifiable(connected),
              setOutputDevice: (id) {
                if (throwOnSet) throw StateError('device busy');
              },
              setOutputMode: (mode) => mode,
              getSetting: (key) async => settings[key],
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(playbackOutputProvider.notifier).selectDevice(usbDac.id),
        throwsStateError,
      );
      container.read(playbackOutputProvider.notifier).refresh();
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
      expect(settings[SettingKeys.outputDevice], usbDac.id);

      // Once set succeeds, unplugging the pending device clears pending state.
      throwOnSet = false;
      await container
          .read(playbackOutputProvider.notifier)
          .selectDevice(usbDac.id);
      expect(
        container.read(playbackOutputProvider).selectedDeviceId,
        usbDac.id,
      );
      connected = [builtin];
      container.read(playbackOutputProvider.notifier).refresh();
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
    });

    test('restoreSaved clamps offline snapshot.outputDevice to null when device is missing', () async {
      final settings = <String, String>{
        SettingKeys.outputDevice: usbDac.id,
        SettingKeys.outputDeviceName: usbDac.name,
      };
      final container = ProviderContainer(
        overrides: [
          playbackOutputRetryDelaysProvider.overrideWithValue(const []),
          playbackOutputGatewayProvider.overrideWithValue(
            PlaybackOutputGateway(
              // Simulate Rust PendingOutputTarget overlaying offline saved_id.
              playbackSnapshot: () => _snapshot(outputDevice: usbDac.id),
              listOutputDevices: () => const [builtin],
              setOutputDevice: (_) {},
              setOutputMode: (mode) => mode,
              getSetting: (key) async => settings[key],
              setSetting: (key, value) async => settings[key] = value,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restorePlaybackOutput(container);
      expect(container.read(playbackOutputProvider).selectedDeviceId, isNull);
    });
  });
}
