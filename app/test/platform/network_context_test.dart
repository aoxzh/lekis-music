import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/platform/network_context.dart';

void main() {
  test(
    'wifi or ethernet is home, mobile or vpn-only is away, offline keeps',
    () {
      expect(awayFromConnectivity([ConnectivityResult.wifi]), isFalse);
      expect(awayFromConnectivity([ConnectivityResult.ethernet]), isFalse);
      expect(
        awayFromConnectivity([
          ConnectivityResult.mobile,
          ConnectivityResult.wifi,
        ]),
        isFalse,
      );
      expect(
        awayFromConnectivity([ConnectivityResult.wifi, ConnectivityResult.vpn]),
        isFalse,
      );
      expect(
        awayFromConnectivity([
          ConnectivityResult.ethernet,
          ConnectivityResult.vpn,
        ]),
        isFalse,
      );
      expect(awayFromConnectivity([ConnectivityResult.mobile]), isTrue);
      expect(
        awayFromConnectivity([
          ConnectivityResult.mobile,
          ConnectivityResult.vpn,
        ]),
        isTrue,
      );
      expect(awayFromConnectivity([ConnectivityResult.vpn]), isTrue);
      expect(awayFromConnectivity([ConnectivityResult.none]), isNull);
      expect(awayFromConnectivity([]), isNull);
    },
  );

  group('SSID parsing across platforms', () {
    test('normalizes quotes and filters redacted placeholders', () {
      expect(normalizeWifiSsid('"Home-5G"'), 'Home-5G');
      expect(normalizeWifiSsid('  Studio WiFi  '), 'Studio WiFi');
      expect(normalizeWifiSsid('<unknown ssid>'), isNull);
      expect(normalizeWifiSsid('"<unknown ssid>"'), isNull);
      expect(normalizeWifiSsid('<redacted>'), isNull);
      expect(normalizeWifiSsid('0x'), isNull);
      expect(normalizeWifiSsid('   '), isNull);
    });

    test('parses Windows netsh wlan show interfaces output', () {
      const output = '''
    Name                   : Wi-Fi
    State                  : connected
    SSID                   : MoonHome 5G
    BSSID                  : aa:bb:cc:dd:ee:ff
''';
      expect(parseWindowsWlanSsid(output), 'MoonHome 5G');
      expect(
        parseWindowsWlanSsid('BSSID : aa:bb:cc:dd:ee:ff\nState : disconnected'),
        isNull,
      );
    });

    test('parses macOS networksetup and ipconfig outputs', () {
      expect(
        parseMacOsNetworkSetupSsid('Current Wi-Fi Network: MoonLab_6G\n'),
        'MoonLab_6G',
      );
      expect(
        parseMacOsNetworkSetupSsid(
          'You are not associated with an AirPort network.',
        ),
        isNull,
      );
      expect(
        parseMacOsIpconfigSsid('''
<dictionary> {
  BSSID : 00:11:22:33:44:55
  SSID : HomeStudio
}
'''),
        'HomeStudio',
      );
      expect(parseMacOsIpconfigSsid('  SSID : <redacted>\n'), isNull);
    });

    test('parses Linux nmcli and iwgetid outputs', () {
      const nmcli = '''
no:NeighborWiFi
yes:Home\\:5GHz
no:Cafe
''';
      expect(parseLinuxNmcliSsid(nmcli), 'Home:5GHz');
      expect(parseLinuxNmcliSsid('no:Other\n'), isNull);
      expect(parseLinuxIwgetidSsid('OfficeNet\n'), 'OfficeNet');
      expect(parseLinuxIwgetidSsid('\n'), isNull);
    });
  });

  group('low-battery telemetry parsing across platforms', () {
    test('parses Windows Win32 GetSystemPowerStatus map', () {
      expect(
        parseWindowsPowerStatus({
          'available': true,
          'acLineStatus': 1,
          'batteryFlag': 1,
          'batteryLifePercent': 15,
          'batterySaver': false,
          'lowBattery': false,
        }),
        isFalse,
      );
      expect(
        parseWindowsPowerStatus({
          'available': true,
          'acLineStatus': 0,
          'batteryFlag': 2,
          'batteryLifePercent': 18,
          'batterySaver': false,
          'lowBattery': true,
        }),
        isTrue,
      );
      // Fallback calculation when only raw Win32 fields are passed:
      expect(
        parseWindowsPowerStatus({
          'acLineStatus': 0,
          'batteryFlag': 1,
          'batteryLifePercent': 12,
          'batterySaver': false,
        }),
        isTrue,
      );
      // Desktop PC (no system battery flag 128):
      expect(
        parseWindowsPowerStatus({
          'acLineStatus': 1,
          'batteryFlag': 128,
          'batteryLifePercent': 255,
          'batterySaver': false,
        }),
        isFalse,
      );
      // Battery Saver enabled:
      expect(
        parseWindowsPowerStatus({
          'acLineStatus': 0,
          'batteryFlag': 1,
          'batteryLifePercent': 55,
          'batterySaver': true,
        }),
        isTrue,
      );
      expect(parseWindowsPowerStatus({'available': false}), isNull);
    });

    test('parses macOS pmset -g batt output', () {
      expect(
        parseMacOsPmsetLowBattery(
          "Now drawing from 'AC Power'\n"
          " -InternalBattery-0 (id=123)\t14%; charging; 1:10 remaining\n",
        ),
        isFalse,
      );
      expect(
        parseMacOsPmsetLowBattery(
          "Now drawing from 'Battery Power'\n"
          " -InternalBattery-0 (id=123)\t18%; discharging; 0:42 remaining\n",
        ),
        isTrue,
      );
      expect(
        parseMacOsPmsetLowBattery(
          "Now drawing from 'Battery Power'\n"
          " -InternalBattery-0 (id=123)\t68%; discharging; 4:20 remaining\n",
        ),
        isFalse,
      );
      expect(
        parseMacOsPmsetLowBattery("Now drawing from 'AC Power'\n"),
        isFalse,
      );
    });

    test('evaluates Linux /sys/class/power_supply snapshots', () {
      // Desktop without battery:
      expect(evaluateLinuxPowerSupply(const []), isFalse);
      expect(
        evaluateLinuxPowerSupply(const [
          LinuxPowerSupplySnapshot(type: 'Mains', online: true),
        ]),
        isFalse,
      );
      // Laptop discharging at 15%:
      expect(
        evaluateLinuxPowerSupply(const [
          LinuxPowerSupplySnapshot(type: 'Mains', online: false),
          LinuxPowerSupplySnapshot(
            type: 'Battery',
            status: 'Discharging',
            capacity: 15,
          ),
        ]),
        isTrue,
      );
      // Laptop discharging at 65%:
      expect(
        evaluateLinuxPowerSupply(const [
          LinuxPowerSupplySnapshot(type: 'Mains', online: false),
          LinuxPowerSupplySnapshot(
            type: 'Battery',
            status: 'Discharging',
            capacity: 65,
          ),
        ]),
        isFalse,
      );
      // Laptop charging at 10%:
      expect(
        evaluateLinuxPowerSupply(const [
          LinuxPowerSupplySnapshot(type: 'Mains', online: true),
          LinuxPowerSupplySnapshot(
            type: 'Battery',
            status: 'Charging',
            capacity: 10,
          ),
        ]),
        isFalse,
      );
    });
  });

  group('NetworkContextCoordinator', () {
    test(
      'discards stale wifi probe when cellular handoff finishes first',
      () async {
        final slowWifiSsid = Completer<String?>();
        final reports =
            <({bool away, bool metered, bool lowBattery, String? ssid})>[];

        final coordinator = NetworkContextCoordinator(
          detectWifiSsid: (results) async {
            if (results.contains(ConnectivityResult.wifi)) {
              return slowWifiSsid.future;
            }
            return null;
          },
          detectLowBattery: () async => false,
          reportEnvironment:
              ({
                required away,
                required metered,
                required lowBattery,
                required currentSsid,
              }) async {
                reports.add((
                  away: away,
                  metered: metered,
                  lowBattery: lowBattery,
                  ssid: currentSsid,
                ));
              },
          reportAwayFallback: (_) {},
        );

        final wifiFuture = coordinator.apply([ConnectivityResult.wifi]);
        await coordinator.apply([ConnectivityResult.mobile]);
        expect(reports, [
          (away: true, metered: true, lowBattery: false, ssid: null),
        ]);

        // Earlier slow Wi-Fi probe resolves late: must NOT overwrite cellular state.
        slowWifiSsid.complete('Home-5G');
        await wifiFuture;
        expect(reports, hasLength(1));
        expect(reports.single.away, isTrue);
        expect(reports.single.metered, isTrue);
      },
    );

    test(
      'handles vpn-only transition as away without marking metered',
      () async {
        final reports =
            <({bool away, bool metered, bool lowBattery, String? ssid})>[];
        final coordinator = NetworkContextCoordinator(
          detectWifiSsid: (results) async =>
              results.contains(ConnectivityResult.wifi) ? 'Home-5G' : null,
          detectLowBattery: () async => false,
          reportEnvironment:
              ({
                required away,
                required metered,
                required lowBattery,
                required currentSsid,
              }) async {
                reports.add((
                  away: away,
                  metered: metered,
                  lowBattery: lowBattery,
                  ssid: currentSsid,
                ));
              },
          reportAwayFallback: (_) {},
        );

        await coordinator.apply([ConnectivityResult.wifi]);
        await coordinator.apply([ConnectivityResult.vpn]);
        expect(reports, [
          (away: false, metered: false, lowBattery: false, ssid: 'Home-5G'),
          (away: true, metered: false, lowBattery: false, ssid: null),
        ]);
      },
    );

    test('dispose cancels in-flight telemetry reporting', () async {
      final ssidCompleter = Completer<String?>();
      var reported = 0;
      final coordinator = NetworkContextCoordinator(
        detectWifiSsid: (_) => ssidCompleter.future,
        detectLowBattery: () async => false,
        reportEnvironment:
            ({
              required away,
              required metered,
              required lowBattery,
              required currentSsid,
            }) async {
              reported++;
            },
        reportAwayFallback: (_) => reported++,
      );

      final pending = coordinator.apply([ConnectivityResult.wifi]);
      coordinator.dispose();
      ssidCompleter.complete('Home-5G');
      await pending;
      expect(reported, 0);
    });
  });
}
