// 进度条右侧时间的显示方式（Issue #21）：默认显示曲目总时长，
// 点按右侧时间可切换为剩余时间（`-mm:ss`），再点切回总时长。
//
// 持久化在核心设置库（`ui.timer_show_remaining`），首次读取时惰性恢复，
// 并随设置备份导入导出。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';

const String timerShowRemainingSettingKey = 'ui.timer_show_remaining';

/// `false`（默认）：右侧显示总时长；`true`：右侧显示剩余时间。
final showRemainingTimeProvider =
    NotifierProvider<ShowRemainingTimeNotifier, bool>(
      ShowRemainingTimeNotifier.new,
    );

class ShowRemainingTimeNotifier extends Notifier<bool> {
  /// 用户已主动切换（或已显式恢复）后，迟到的惰性恢复不再覆盖它。
  bool _settled = false;

  @override
  bool build() {
    unawaited(_restore());
    return false;
  }

  Future<void> _restore() async {
    try {
      final raw = await core.getSetting(key: timerShowRemainingSettingKey);
      if (raw == null || _settled || !ref.mounted) return;
      state = raw == 'true';
    } catch (_) {}
  }

  Future<void> set(bool value) async {
    _settled = true;
    if (state == value) return;
    state = value;
    try {
      await core.setSetting(
        key: timerShowRemainingSettingKey,
        value: value ? 'true' : 'false',
      );
    } catch (_) {
      // 持久化失败时仍保留本次会话内的切换结果。
    }
  }

  /// 在总时长与剩余时间之间切换。
  Future<void> toggle() => set(!state);

  void restore(bool value) {
    _settled = true;
    state = value;
  }
}

/// 右侧时间文案：默认总时长，[showRemaining] 时为 `-剩余`；时长未知为 `--:--`。
String trailingTimeLabel({
  required int positionMs,
  required int durationMs,
  required bool showRemaining,
  required String Function(int ms) format,
}) {
  if (durationMs <= 0) return '--:--';
  if (!showRemaining) return format(durationMs);
  final remaining = (durationMs - positionMs).clamp(0, durationMs);
  return '-${format(remaining)}';
}

/// 进度条右侧可点按的时间文字：默认总时长，点按在总时长 / 剩余时间之间切换。
class TrailingTimeText extends ConsumerWidget {
  const TrailingTimeText({
    super.key,
    required this.positionMs,
    required this.durationMs,
    required this.format,
    this.style,
  });

  final int positionMs;
  final int durationMs;
  final String Function(int ms) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showRemaining = ref.watch(showRemainingTimeProvider);
    final label = trailingTimeLabel(
      positionMs: positionMs,
      durationMs: durationMs,
      showRemaining: showRemaining,
      format: format,
    );
    final effectiveStyle = (style ?? const TextStyle()).copyWith(
      fontFeatures: style?.fontFeatures ?? LekisText.tabularFigures,
    );
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: effectiveStyle,
    );
    if (durationMs <= 0) return text;
    return Semantics(
      button: true,
      onTapHint: context.l10n.pick(
        showRemaining ? '显示总时长' : '显示剩余时间',
        showRemaining ? 'Show track length' : 'Show remaining time',
        zhTw: showRemaining ? '顯示總時長' : '顯示剩餘時間',
        ja: showRemaining ? '曲の長さを表示' : '残り時間を表示',
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              unawaited(ref.read(showRemainingTimeProvider.notifier).toggle()),
          child: text,
        ),
      ),
    );
  }
}
