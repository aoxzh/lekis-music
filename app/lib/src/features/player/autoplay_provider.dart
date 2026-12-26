import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/player/player_providers.dart';

/// Persistent setting key for Autoplay / Infinite Radio (`∞`).
const String autoplayEnabledSettingKey = 'playback.autoplay_enabled';

/// Reactive state for Autoplay / Infinite Radio (`∞`).
///
/// Initialized from [PlayerActions.autoplayEnabled] and persisted via
/// [PlayerActions.setAutoplayEnabled].
class AutoplayEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(playerActionsProvider).autoplayEnabled();

  Future<void> setEnabled(bool enabled) async {
    if (state == enabled) return;
    final previous = state;
    state = enabled;
    try {
      await ref.read(playerActionsProvider).setAutoplayEnabled(enabled);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  Future<bool> toggle() async {
    final next = !state;
    await setEnabled(next);
    return state;
  }
}

final autoplayEnabledProvider = NotifierProvider<AutoplayEnabledNotifier, bool>(
  AutoplayEnabledNotifier.new,
);
