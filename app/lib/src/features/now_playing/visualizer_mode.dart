// 播放页 / 全屏舞台实时音频可视化三态模式（关闭 / FFT 频谱 / 音量包络）。
//
// 持久化复用 `SettingKeys.spectrumVisualizer`（`'off' | 'fft' | 'volume'`），
// 并向后兼容旧版布尔值 `'true'`（映射为 `fft`）与 `'false'`（映射为 `off`）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bridge/core_api.dart' as core;
import '../settings/settings_providers.dart';

/// 播放页与全屏舞台可视化器的三态切换模式（Issue #38）。
enum VisualizerMode {
  /// 关闭可视化器。
  off,

  /// 实时对数 FFT 频谱（支持柱状 / 波形两种子样式）。
  fft,

  /// 实时上沿音量信号包络（滚动 RMS / 峰值上包络）。
  volume;

  /// 是否处于显示状态（`fft` 或 `volume`）。
  bool get isEnabled => this != VisualizerMode.off;

  /// 顺次循环：`Off -> FFT -> Volume -> Off`。
  VisualizerMode get next => switch (this) {
    VisualizerMode.off => VisualizerMode.fft,
    VisualizerMode.fft => VisualizerMode.volume,
    VisualizerMode.volume => VisualizerMode.off,
  };

  /// 写入核心设置表的规范字符串。
  String get storageValue => name;

  /// 解析持久化值；兼容旧版布尔设置 `'true'` -> `fft`、`'false'` -> `off`。
  static VisualizerMode parse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    return switch (normalized) {
      'fft' || 'true' => VisualizerMode.fft,
      'volume' => VisualizerMode.volume,
      _ => VisualizerMode.off,
    };
  }
}

/// 可注入的核心设置读取函数（便于测试验证持久化与旧值迁移）。
typedef VisualizerSettingReader = Future<String?> Function(String key);

/// 可注入的核心设置写入函数（便于测试验证持久化输出）。
typedef VisualizerSettingWriter = Future<void> Function(
  String key,
  String value,
);

final visualizerSettingReaderProvider = Provider<VisualizerSettingReader>(
  (ref) =>
      (key) => core.getSetting(key: key),
);

final visualizerSettingWriterProvider = Provider<VisualizerSettingWriter>(
  (ref) =>
      (key, value) => core.setSetting(key: key, value: value),
);

/// 播放页 / 全屏舞台可视化模式状态（持久化至核心设置，默认关闭）。
final visualizerModeProvider =
    NotifierProvider<VisualizerModeNotifier, VisualizerMode>(
      VisualizerModeNotifier.new,
    );

class VisualizerModeNotifier extends Notifier<VisualizerMode> {
  bool _loaded = false;
  bool _userModified = false;

  @override
  VisualizerMode build() {
    if (!_loaded) {
      _loaded = true;
      unawaited(_restore());
    }
    return VisualizerMode.off;
  }

  Future<void> _restore() async {
    try {
      final readSetting = ref.read(visualizerSettingReaderProvider);
      final raw = await readSetting(SettingKeys.spectrumVisualizer);
      if (!ref.mounted || _userModified) return;
      final parsed = VisualizerMode.parse(raw);
      if (state != parsed) {
        state = parsed;
      }
    } catch (_) {
      // 测试环境未初始化核心时保持默认关闭。
    }
  }

  /// 按 `Off -> FFT -> Volume -> Off` 循环切换可视化模式。
  Future<void> cycle() => setMode(state.next);

  /// 显式切换至指定模式并持久化。
  Future<void> setMode(VisualizerMode mode) async {
    _userModified = true;
    if (state == mode) return;
    state = mode;
    try {
      final writeSetting = ref.read(visualizerSettingWriterProvider);
      await writeSetting(SettingKeys.spectrumVisualizer, mode.storageValue);
    } catch (_) {}
  }
}

/// 向后兼容布尔开关视图：将 [visualizerModeProvider] 映射为 `bool`，
/// 保留既有调用方与测试的 `toggle()` / `setEnabled(bool)` 语义。
final spectrumVisualizerEnabledProvider =
    NotifierProvider<SpectrumVisualizerEnabledNotifier, bool>(
      SpectrumVisualizerEnabledNotifier.new,
    );

class SpectrumVisualizerEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(visualizerModeProvider).isEnabled;

  Future<void> toggle() => setEnabled(!state);

  Future<void> setEnabled(bool value) => ref
      .read(visualizerModeProvider.notifier)
      .setMode(value ? VisualizerMode.fft : VisualizerMode.off);
}
