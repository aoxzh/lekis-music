// 网络与电量环境（SRC-14）：结合连接类型、全平台 Wi-Fi SSID 与实时低电量状态
// 精准判定在家 / 在外、计费网络与省电模式。
//
// 仅靠 Wi-Fi 会在公司 / 咖啡馆误判为「在家」而先试局域网 NAS 地址；
// 配置 `network.home_ssids` 后，只有命中家庭 SSID 才算在家，未命中时自动降权局域网地址并启用转码。

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;

const MethodChannel _androidDiscoveryChannel = MethodChannel(
  'dev.lekis.lekis/discovery',
);
const MethodChannel _desktopWindowChannel = MethodChannel('lekis/window');

/// 低电量阈值（含）：未插电且剩余电量 <= 20% 视作低电量。
const int kLowBatteryThresholdPercent = 20;

/// 根据当前连接判断是否在外；断网（或拿不到信息）时返回 `null`，表示不改。
///
/// 当系统仅上报 `vpn`（不含 `wifi` / `ethernet`，例如移动端蜂窝 + WireGuard /
/// Tailscale 隧道）时视为外出，避免核心停留在旧的局域网状态。
@visibleForTesting
bool? awayFromConnectivity(List<ConnectivityResult> results) {
  final home = results.any(
    (r) => r == ConnectivityResult.wifi || r == ConnectivityResult.ethernet,
  );
  if (home) return false;
  if (results.contains(ConnectivityResult.mobile) ||
      results.contains(ConnectivityResult.vpn)) {
    return true;
  }
  return null;
}

/// 标准化 SSID（去除引号、空白与系统占位符 `<unknown ssid>` / `<redacted>`）。
@visibleForTesting
String? normalizeWifiSsid(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.isEmpty) return null;
  final lower = value.toLowerCase();
  if (lower == '<unknown ssid>' || lower == '<redacted>' || lower == '0x') {
    return null;
  }
  return value;
}

/// 解析 Windows `netsh wlan show interfaces` 输出中的当前 Wi-Fi SSID。
@visibleForTesting
String? parseWindowsWlanSsid(String output) {
  for (final rawLine in output.split('\n')) {
    final line = rawLine.trim();
    if (line.startsWith('BSSID')) continue;
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line.substring(0, idx).trim();
    if (key.toUpperCase() == 'SSID') {
      final val = normalizeWifiSsid(line.substring(idx + 1));
      if (val != null) return val;
    }
  }
  return null;
}

/// 解析 macOS `networksetup -getairportnetwork <dev>` 输出中的 SSID。
@visibleForTesting
String? parseMacOsNetworkSetupSsid(String output) {
  for (final rawLine in output.split('\n')) {
    final line = rawLine.trim();
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line.substring(0, idx).trim().toLowerCase();
    if (key.contains('current wi-fi network') ||
        key.contains('current airport network')) {
      return normalizeWifiSsid(line.substring(idx + 1));
    }
  }
  return null;
}

/// 解析 macOS `ipconfig getsummary <dev>` 输出中的 `SSID : ...` 字段。
@visibleForTesting
String? parseMacOsIpconfigSsid(String output) {
  for (final rawLine in output.split('\n')) {
    final line = rawLine.trim();
    if (line.startsWith('BSSID')) continue;
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line.substring(0, idx).trim();
    if (key == 'SSID') {
      final val = normalizeWifiSsid(line.substring(idx + 1));
      if (val != null) return val;
    }
  }
  return null;
}

/// 解析 Linux `nmcli -t -f active,ssid dev wifi` 输出中的当前活跃 SSID。
@visibleForTesting
String? parseLinuxNmcliSsid(String output) {
  for (final rawLine in output.split('\n')) {
    final line = rawLine.trimRight();
    if (!line.startsWith('yes:')) continue;
    final escaped = line.substring(4);
    final unescaped = StringBuffer();
    for (var i = 0; i < escaped.length; i++) {
      if (escaped[i] == r'\' && i + 1 < escaped.length) {
        unescaped.write(escaped[++i]);
      } else {
        unescaped.write(escaped[i]);
      }
    }
    final ssid = normalizeWifiSsid(unescaped.toString());
    if (ssid != null) return ssid;
  }
  return null;
}

/// 解析 Linux `iwgetid -r` 输出中的 SSID。
@visibleForTesting
String? parseLinuxIwgetidSsid(String output) {
  for (final rawLine in output.split('\n')) {
    final ssid = normalizeWifiSsid(rawLine);
    if (ssid != null) return ssid;
  }
  return null;
}

/// 解析 Windows runner `getPowerStatus`（Win32 `GetSystemPowerStatus`）返回字典。
@visibleForTesting
bool? parseWindowsPowerStatus(Map<Object?, Object?>? raw) {
  if (raw == null) return null;
  final available = raw['available'];
  if (available is bool && !available) return null;
  final direct = raw['lowBattery'];
  if (direct is bool) return direct;
  final batteryFlag = raw['batteryFlag'];
  if (batteryFlag is int && (batteryFlag & 128) != 0) return false;
  final saver = raw['batterySaver'];
  if (saver is bool && saver) return true;
  final acLine = raw['acLineStatus'];
  if (acLine is int && acLine != 0) return false;
  final pct = raw['batteryLifePercent'];
  if (pct is int && pct >= 0 && pct <= 100) {
    return pct <= kLowBatteryThresholdPercent;
  }
  if (batteryFlag is int && batteryFlag != 255) {
    return (batteryFlag & (2 | 4)) != 0;
  }
  return false;
}

/// 解析 macOS `pmset -g batt` 输出判断当前是否处于低电量状态。
@visibleForTesting
bool parseMacOsPmsetLowBattery(String output) {
  final lower = output.toLowerCase();
  if (lower.contains("from 'ac power'")) return false;
  final discharging =
      lower.contains("from 'battery power'") || lower.contains('discharging');
  if (!discharging) return false;
  final match = RegExp(r'(\d{1,3})%').firstMatch(output);
  if (match == null) return false;
  final pct = int.tryParse(match.group(1) ?? '');
  if (pct == null) return false;
  return pct <= kLowBatteryThresholdPercent;
}

/// Linux `/sys/class/power_supply/<node>` 电源节点快照（便于纯单元测试）。
@immutable
class LinuxPowerSupplySnapshot {
  const LinuxPowerSupplySnapshot({
    required this.type,
    this.online,
    this.status,
    this.capacity,
  });

  final String type;
  final bool? online;
  final String? status;
  final int? capacity;
}

/// 根据 Linux `/sys/class/power_supply/` 电源节点列表判定是否低电量。
@visibleForTesting
bool evaluateLinuxPowerSupply(List<LinuxPowerSupplySnapshot> supplies) {
  if (supplies.isEmpty) return false;
  var acOnline = false;
  final dischargingCapacities = <int>[];
  var hasBattery = false;

  for (final s in supplies) {
    final kind = s.type.trim().toLowerCase();
    if (kind == 'mains' || kind == 'usb') {
      if (s.online == true) acOnline = true;
      continue;
    }
    if (kind == 'battery') {
      hasBattery = true;
      final st = (s.status ?? '').trim().toLowerCase();
      if (st == 'charging' || st == 'full') {
        return false;
      }
      if (st == 'discharging' && s.capacity != null) {
        dischargingCapacities.add(s.capacity!.clamp(0, 100));
      }
    }
  }

  if (!hasBattery || acOnline || dischargingCapacities.isEmpty) return false;
  // 多电池笔记本取最大剩余电量，避免副电池耗尽但主电池满电时误判。
  final highest = dischargingCapacities.reduce((a, b) => a > b ? a : b);
  return highest <= kLowBatteryThresholdPercent;
}

Future<String?> _detectCurrentWifiSsid(List<ConnectivityResult> results) async {
  if (kIsWeb || !results.contains(ConnectivityResult.wifi)) return null;

  if (Platform.isWindows) {
    try {
      final res = await Process.run('netsh', const [
        'wlan',
        'show',
        'interfaces',
      ], runInShell: false).timeout(const Duration(seconds: 2));
      if (res.exitCode != 0) return null;
      return parseWindowsWlanSsid(res.stdout.toString());
    } catch (_) {
      return null;
    }
  }

  if (Platform.isAndroid) {
    try {
      final ssid = await _androidDiscoveryChannel
          .invokeMethod<String>('wifiSsid')
          .timeout(const Duration(seconds: 2));
      return normalizeWifiSsid(ssid);
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  if (Platform.isMacOS) {
    try {
      final viaCoreWlan = await _desktopWindowChannel
          .invokeMethod<String>('getWifiSsid')
          .timeout(const Duration(seconds: 2));
      final normalized = normalizeWifiSsid(viaCoreWlan);
      if (normalized != null) return normalized;
    } on MissingPluginException {
      // Fallback to system CLI utilities below.
    } catch (_) {}

    for (final iface in const ['en0', 'en1']) {
      try {
        final res = await Process.run('networksetup', [
          '-getairportnetwork',
          iface,
        ], runInShell: false).timeout(const Duration(seconds: 2));
        if (res.exitCode == 0) {
          final parsed = parseMacOsNetworkSetupSsid(res.stdout.toString());
          if (parsed != null) return parsed;
        }
      } catch (_) {}
      try {
        final res = await Process.run('ipconfig', [
          'getsummary',
          iface,
        ], runInShell: false).timeout(const Duration(seconds: 2));
        if (res.exitCode == 0) {
          final parsed = parseMacOsIpconfigSsid(res.stdout.toString());
          if (parsed != null) return parsed;
        }
      } catch (_) {}
    }
    return null;
  }

  if (Platform.isLinux) {
    try {
      final res = await Process.run('nmcli', const [
        '-t',
        '-f',
        'active,ssid',
        'dev',
        'wifi',
      ], runInShell: false).timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        final parsed = parseLinuxNmcliSsid(res.stdout.toString());
        if (parsed != null) return parsed;
      }
    } catch (_) {}

    try {
      final res = await Process.run('iwgetid', const [
        '-r',
      ], runInShell: false).timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        return parseLinuxIwgetidSsid(res.stdout.toString());
      }
    } catch (_) {}
  }

  return null;
}

Future<bool> _detectLowBattery() async {
  if (kIsWeb) return false;

  if (Platform.isWindows) {
    try {
      final raw = await _desktopWindowChannel
          .invokeMethod<Map<Object?, Object?>>('getPowerStatus')
          .timeout(const Duration(seconds: 2));
      return parseWindowsPowerStatus(raw) ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  if (Platform.isAndroid) {
    try {
      return await _androidDiscoveryChannel
              .invokeMethod<bool>('isLowBattery')
              .timeout(const Duration(seconds: 2)) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  if (Platform.isMacOS) {
    try {
      final res = await Process.run('pmset', const [
        '-g',
        'batt',
      ], runInShell: false).timeout(const Duration(seconds: 2));
      if (res.exitCode != 0) return false;
      return parseMacOsPmsetLowBattery(res.stdout.toString());
    } catch (_) {
      return false;
    }
  }

  if (Platform.isLinux) {
    try {
      final root = Directory('/sys/class/power_supply');
      if (!await root.exists()) return false;
      final supplies = <LinuxPowerSupplySnapshot>[];
      await for (final entity in root.list(followLinks: true)) {
        if (entity is! Directory) continue;
        final typeFile = File('${entity.path}/type');
        if (!await typeFile.exists()) continue;
        final type = (await typeFile.readAsString()).trim();
        bool? online;
        final onlineFile = File('${entity.path}/online');
        if (await onlineFile.exists()) {
          online = (await onlineFile.readAsString()).trim() == '1';
        }
        String? status;
        final statusFile = File('${entity.path}/status');
        if (await statusFile.exists()) {
          status = (await statusFile.readAsString()).trim();
        }
        int? capacity;
        final capFile = File('${entity.path}/capacity');
        if (await capFile.exists()) {
          capacity = int.tryParse((await capFile.readAsString()).trim());
        }
        supplies.add(
          LinuxPowerSupplySnapshot(
            type: type,
            online: online,
            status: status,
            capacity: capacity,
          ),
        );
      }
      return evaluateLinuxPowerSupply(supplies);
    } catch (_) {
      return false;
    }
  }

  return false;
}

/// Coordinates async Wi-Fi SSID / battery telemetry probes with a monotonic
/// generation counter so a slow probe from an earlier connectivity event can
/// never overwrite a newer handoff (e.g. Wi-Fi → cellular).
@visibleForTesting
class NetworkContextCoordinator {
  NetworkContextCoordinator({
    required this.detectWifiSsid,
    required this.detectLowBattery,
    required this.reportEnvironment,
    required this.reportAwayFallback,
  });

  final Future<String?> Function(List<ConnectivityResult> results)
  detectWifiSsid;
  final Future<bool> Function() detectLowBattery;
  final Future<void> Function({
    required bool away,
    required bool metered,
    required bool lowBattery,
    required String? currentSsid,
  })
  reportEnvironment;
  final void Function(bool away) reportAwayFallback;

  String? _lastSignature;
  List<ConnectivityResult>? _lastResults;
  int _applyGeneration = 0;
  bool _disposed = false;

  List<ConnectivityResult>? get lastResults => _lastResults;

  Future<void> apply(List<ConnectivityResult> results) async {
    if (_disposed) return;
    _lastResults = results;
    final generation = ++_applyGeneration;
    final away = awayFromConnectivity(results);
    if (away == null) return;
    final metered = results.contains(ConnectivityResult.mobile);
    final telemetry = await Future.wait<Object?>([
      detectWifiSsid(results),
      detectLowBattery(),
    ]);
    if (_disposed || generation != _applyGeneration) return;
    final ssid = telemetry[0] as String?;
    final lowBattery = (telemetry[1] as bool?) ?? false;
    final signature = '$away|$metered|$lowBattery|${ssid ?? ''}';
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    debugPrint(
      'network context: ${away ? 'away' : 'home'} metered=$metered '
      'lowBattery=$lowBattery ssid=${ssid ?? '-'} ($results)',
    );
    try {
      await reportEnvironment(
        away: away,
        metered: metered,
        lowBattery: lowBattery,
        currentSsid: ssid,
      );
    } catch (_) {
      if (_disposed || generation != _applyGeneration) return;
      reportAwayFallback(away);
    }
  }

  void dispose() {
    _disposed = true;
    _applyGeneration++;
  }
}

/// 常驻服务：监听连接变化、Wi-Fi SSID 与电量状态并上报核心。在 `LekisApp` 里 watch。
final networkContextProvider = Provider<void>((ref) {
  final connectivity = Connectivity();
  final coordinator = NetworkContextCoordinator(
    detectWifiSsid: _detectCurrentWifiSsid,
    detectLowBattery: _detectLowBattery,
    reportEnvironment:
        ({
          required away,
          required metered,
          required lowBattery,
          required currentSsid,
        }) => core.setNetworkEnvironment(
          away: away,
          metered: metered,
          lowBattery: lowBattery,
          currentSsid: currentSsid,
        ),
    reportAwayFallback: (away) => core.setNetworkAway(away: away),
  );

  StreamSubscription<List<ConnectivityResult>>? sub;
  Timer? pollTimer;
  try {
    sub = connectivity.onConnectivityChanged.listen(
      (results) => unawaited(coordinator.apply(results)),
      onError: (Object e) => debugPrint('connectivity: $e'),
    );
    unawaited(
      connectivity
          .checkConnectivity()
          .then(coordinator.apply)
          .catchError((Object e) => debugPrint('connectivity: $e')),
    );
    // 电量变化不触发网络连接回调，每 60 秒轻轮询一次（仅状态变化时上报核心）。
    pollTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      final results = coordinator.lastResults;
      if (results != null) {
        unawaited(coordinator.apply(results));
      }
    });
  } catch (e) {
    debugPrint('connectivity unavailable: $e');
  }
  ref.onDispose(() {
    coordinator.dispose();
    pollTimer?.cancel();
    sub?.cancel();
  });
});
