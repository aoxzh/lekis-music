// 网络环境（SRC-14）：结合连接类型与家庭 Wi-Fi SSID 精准判定在家 / 在外与计费网络。
//
// 仅靠 Wi-Fi 会在公司 / 咖啡馆误判为「在家」而先试局域网 NAS 地址；
// 配置 `network.home_ssids` 后，只有命中家庭 SSID 才算在家，未命中时自动降权局域网地址并启用转码。

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;

/// 根据当前连接判断是否在外；断网（或拿不到信息）时返回 `null`，表示不改。
@visibleForTesting
bool? awayFromConnectivity(List<ConnectivityResult> results) {
  final home = results.any(
    (r) => r == ConnectivityResult.wifi || r == ConnectivityResult.ethernet,
  );
  if (home) return false;
  if (results.contains(ConnectivityResult.mobile)) return true;
  return null;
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
      final val = line.substring(idx + 1).trim();
      if (val.isNotEmpty) return val;
    }
  }
  return null;
}

Future<String?> _detectCurrentWifiSsid(List<ConnectivityResult> results) async {
  if (kIsWeb || !results.contains(ConnectivityResult.wifi)) return null;
  if (!Platform.isWindows) return null;
  try {
    final res = await Process.run(
      'netsh',
      const ['wlan', 'show', 'interfaces'],
      runInShell: false,
    ).timeout(const Duration(seconds: 2));
    if (res.exitCode != 0) return null;
    return parseWindowsWlanSsid(res.stdout.toString());
  } catch (_) {
    return null;
  }
}

/// 常驻服务：监听连接变化与 SSID 并上报核心。在 `LekisApp` 里 watch。
final networkContextProvider = Provider<void>((ref) {
  final connectivity = Connectivity();
  String? lastSignature;

  Future<void> apply(List<ConnectivityResult> results) async {
    final away = awayFromConnectivity(results);
    if (away == null) return;
    final metered = results.contains(ConnectivityResult.mobile);
    final ssid = await _detectCurrentWifiSsid(results);
    final signature = '$away|$metered|${ssid ?? ''}';
    if (signature == lastSignature) return;
    lastSignature = signature;
    debugPrint(
      'network context: ${away ? 'away' : 'home'} metered=$metered ssid=${ssid ?? '-'} ($results)',
    );
    try {
      await core.setNetworkEnvironment(
        away: away,
        metered: metered,
        lowBattery: false,
        currentSsid: ssid,
      );
    } catch (_) {
      core.setNetworkAway(away: away);
    }
  }

  StreamSubscription<List<ConnectivityResult>>? sub;
  try {
    sub = connectivity.onConnectivityChanged.listen(
      (results) => unawaited(apply(results)),
      onError: (Object e) => debugPrint('connectivity: $e'),
    );
    unawaited(
      connectivity
          .checkConnectivity()
          .then(apply)
          .catchError((Object e) => debugPrint('connectivity: $e')),
    );
  } catch (e) {
    debugPrint('connectivity unavailable: $e');
  }
  ref.onDispose(() => sub?.cancel());
});
