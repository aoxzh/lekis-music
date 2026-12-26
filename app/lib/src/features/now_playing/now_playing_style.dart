// 正在播放页视觉样式：便携 CD 机（默认）/ 封面 / 磁带 / 随身听卡座（折叠屏专属优化）。
//
// 持久化在核心设置库（`ui.now_playing_style`、`ui.walkman_key_sounds`、
// `ui.walkman_haptics`），首帧前恢复，支持导入导出备份。

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bridge/core_api.dart' as core;

const String nowPlayingStyleSettingKey = 'ui.now_playing_style';
const String walkmanKeySoundsSettingKey = 'ui.walkman_key_sounds';
const String walkmanHapticsSettingKey = 'ui.walkman_haptics';

enum NowPlayingStyle {
  cover('cover'),
  cassette('cassette'),
  walkman('walkman'),
  cdPlayer('cd_player');

  const NowPlayingStyle(this.storageValue);

  final String storageValue;

  /// 是否为全屏独立实体机身模式（接管整个正在播放页布局）。
  bool get isFullDeck => this == walkman || this == cdPlayer;

  static NowPlayingStyle fromStorage(String? value) => values.firstWhere(
    (s) => s.storageValue == value,
    orElse: () => NowPlayingStyle.cdPlayer,
  );
}

final nowPlayingStyleProvider =
    NotifierProvider<NowPlayingStyleNotifier, NowPlayingStyle>(
      NowPlayingStyleNotifier.new,
    );

class NowPlayingStyleNotifier extends Notifier<NowPlayingStyle> {
  /// 退出全屏机身模式时返回的常规样式（默认封面，即使首次启动默认是 CD 机）。
  NowPlayingStyle _lastStandardStyle = NowPlayingStyle.cover;

  @override
  NowPlayingStyle build() => NowPlayingStyle.cdPlayer;

  Future<void> set(NowPlayingStyle value) async {
    if (!value.isFullDeck) {
      _lastStandardStyle = value;
    } else if (!state.isFullDeck) {
      _lastStandardStyle = state;
    }
    if (state == value) return;
    final previous = state;
    state = value;
    try {
      await core.setSetting(
        key: nowPlayingStyleSettingKey,
        value: value.storageValue,
      );
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  /// 一键进入随身听卡座，同时记住当前的常规播放页样式以便一键返回。
  Future<void> enterWalkman() => set(NowPlayingStyle.walkman);

  /// 一键进入全屏博朗风 CD 机，同时记住当前的常规播放页样式以便一键返回。
  Future<void> enterCdPlayer() => set(NowPlayingStyle.cdPlayer);

  /// 一键返回进入全屏机身模式之前的常规播放页样式（默认封面）。
  Future<void> exitFullDeck() => set(_lastStandardStyle);

  /// 一键返回进入卡座之前的常规播放页样式（默认封面）。
  Future<void> exitWalkman() => exitFullDeck();

  void restore(NowPlayingStyle value) {
    if (!value.isFullDeck) {
      _lastStandardStyle = value;
    }
    state = value;
  }
}

/// 随身听机械按键音效开关（默认开启，独占比特完美模式下由核心自动静音跳过）。
final walkmanKeySoundsProvider =
    NotifierProvider<WalkmanBoolSettingNotifier, bool>(
      () => WalkmanBoolSettingNotifier(
        settingKey: walkmanKeySoundsSettingKey,
        defaultValue: true,
      ),
    );

/// 随身听机械按键震动反馈开关（默认开启）。
final walkmanHapticsProvider =
    NotifierProvider<WalkmanBoolSettingNotifier, bool>(
      () => WalkmanBoolSettingNotifier(
        settingKey: walkmanHapticsSettingKey,
        defaultValue: true,
      ),
    );

class WalkmanBoolSettingNotifier extends Notifier<bool> {
  WalkmanBoolSettingNotifier({
    required this.settingKey,
    required this.defaultValue,
  });

  final String settingKey;
  final bool defaultValue;

  @override
  bool build() => defaultValue;

  Future<void> set(bool value) async {
    if (state == value) return;
    final previous = state;
    state = value;
    try {
      await core.setSetting(key: settingKey, value: value ? 'true' : 'false');
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  void restore(bool value) => state = value;
}

Future<void> restoreNowPlayingStyle(ProviderContainer container) async {
  try {
    final raw = await core.getSetting(key: nowPlayingStyleSettingKey);
    if (raw != null) {
      container
          .read(nowPlayingStyleProvider.notifier)
          .restore(NowPlayingStyle.fromStorage(raw));
    }
  } catch (_) {}
  try {
    final raw = await core.getSetting(key: walkmanKeySoundsSettingKey);
    if (raw != null) {
      container.read(walkmanKeySoundsProvider.notifier).restore(raw != 'false');
    }
  } catch (_) {}
  try {
    final raw = await core.getSetting(key: walkmanHapticsSettingKey);
    if (raw != null) {
      container.read(walkmanHapticsProvider.notifier).restore(raw != 'false');
    }
  } catch (_) {}
}
