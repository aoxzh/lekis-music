// Apple Music Sing — 实时人声消减状态管理（`0.0..=1.0`，不持久化）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/player/player_providers.dart';

/// 实时人声消减量（`0.0` 原声 .. `1.0` 最大人声衰减）。
final vocalReductionProvider = NotifierProvider<VocalReductionNotifier, double>(
  VocalReductionNotifier.new,
);

class VocalReductionNotifier extends Notifier<double> {
  /// 快捷开启 Sing 模式时的默认人声衰减量（85%）。
  static const double defaultActiveAmount = 0.85;

  /// 判定人声消减是否处于激活状态的阈值。
  static const double activeThreshold = 0.001;

  @override
  double build() {
    final raw = ref.read(playerActionsProvider).vocalReduction();
    if (!raw.isFinite) return 0.0;
    return raw.clamp(0.0, 1.0);
  }

  /// 设置实时人声消减量（钳制到 `0.0..=1.0` 并下发到播放引擎）。
  void setAmount(double amount) {
    final clamped = (amount.isFinite ? amount : 0.0).clamp(0.0, 1.0);
    state = clamped;
    ref.read(playerActionsProvider).setVocalReduction(clamped);
  }

  /// 在关闭（`0.0`）与默认 Sing 衰减（`0.85`）之间快捷切换。
  void toggle() {
    setAmount(state > activeThreshold ? 0.0 : defaultActiveAmount);
  }
}
