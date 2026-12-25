// Sleep timer (PLY-11): pause playback after a chosen wall-clock duration
// or at the end of the current track ("放完这首").

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import 'player_providers.dart';

enum SleepTimerKind {
  off('off', null),
  endOfTrack('end_of_track', null),
  min15('15', Duration(minutes: 15)),
  min30('30', Duration(minutes: 30)),
  min60('60', Duration(hours: 1)),
  min90('90', Duration(minutes: 90)),
  custom('custom', null);

  const SleepTimerKind(this.id, this.duration);

  /// Built-in preset choices (excludes [custom] which asks for minutes).
  static const List<SleepTimerKind> presets = [
    off,
    endOfTrack,
    min15,
    min30,
    min60,
    min90,
  ];

  final String id;
  final Duration? duration;

  String get label => switch (this) {
    SleepTimerKind.off => L10n.tr('关闭', 'Off'),
    SleepTimerKind.endOfTrack => L10n.tr('放完这首', 'End of Track'),
    SleepTimerKind.min15 => L10n.tr('15 分钟', '15 min'),
    SleepTimerKind.min30 => L10n.tr('30 分钟', '30 min'),
    SleepTimerKind.min60 => L10n.tr('60 分钟', '60 min'),
    SleepTimerKind.min90 => L10n.tr('90 分钟', '90 min'),
    SleepTimerKind.custom => L10n.tr('自定义', 'Custom'),
  };
}

class SleepTimerState {
  const SleepTimerState({
    this.kind = SleepTimerKind.off,
    this.endsAt,
    this.customDuration,
    this.armedTrackId,
    this.armedQueueIndex,
  });

  final SleepTimerKind kind;
  final DateTime? endsAt;
  final Duration? customDuration;

  /// 「放完这首」激活时记录的当前曲目；切歌或停止时触发暂停并自动归零。
  final int? armedTrackId;
  final int? armedQueueIndex;

  bool get active => kind != SleepTimerKind.off;

  String get displayLabel {
    if (kind == SleepTimerKind.custom && customDuration != null) {
      final mins = customDuration!.inMinutes.clamp(1, 480);
      return L10n.tr('$mins 分钟', '$mins min');
    }
    return kind.label;
  }

  Duration? get remaining {
    final end = endsAt;
    if (end == null) return null;
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }
}

class SleepTimerNotifier extends Notifier<SleepTimerState> {
  Timer? _timer;
  Timer? _fadeTimer;
  Timer? _endOfTrackWatch;
  double? _fadeFrom;
  double? _expectedVolume;
  bool _fading = false;
  bool _fadeDismissed = false;
  Duration _fadeLength = fadeDuration;

  /// Fade the last few seconds instead of cutting the music off abruptly.
  static const fadeDuration = Duration(seconds: 8);
  static const _fadeTick = Duration(milliseconds: 250);

  @override
  SleepTimerState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _fadeTimer?.cancel();
      _endOfTrackWatch?.cancel();
    });
    ref.listen<(int?, int?)>(
      playbackProvider.select((s) => (s.trackId, s.queueIndex)),
      (_, next) => _onTrackPointerChanged(next.$1, next.$2),
    );
    // 用户在淡出期间手动调音量时，以用户为准：停止淡出但保留定时暂停。
    ref.listen<double>(playbackProvider.select((s) => s.volume), (_, next) {
      if (!_fading) return;
      final expected = _expectedVolume;
      if (expected == null || (next - expected).abs() > 0.02) {
        _cancelFade(restoreVolume: false);
        _fadeDismissed = true;
      }
    });
    return const SleepTimerState();
  }

  void _onTrackPointerChanged(int? nextTrackId, int? nextQueueIndex) {
    if (state.kind != SleepTimerKind.endOfTrack) return;
    final armedTrack = state.armedTrackId;
    final armedIndex = state.armedQueueIndex;
    if (armedTrack == null) {
      // 激活时尚无曲目：记住随后开始播放的第一首，不立即暂停。
      if (nextTrackId != null) {
        _fadeDismissed = false;
        state = SleepTimerState(
          kind: SleepTimerKind.endOfTrack,
          armedTrackId: nextTrackId,
          armedQueueIndex: nextQueueIndex,
        );
        _startEndOfTrackWatch();
      }
      return;
    }
    if (nextTrackId == null) {
      // 播放已停止 / 队列清空：自动关闭定时。
      _stopEndOfTrackWatch();
      _cancelFade(restoreVolume: true);
      state = const SleepTimerState();
      return;
    }
    if (nextTrackId != armedTrack || nextQueueIndex != armedIndex) {
      _stopEndOfTrackWatch();
      _pauseAndRestore();
      state = const SleepTimerState();
    }
  }

  /// 「放完这首」模式：最后几秒按当前进度淡出。用户往后拖进度时取消淡出，
  /// 让这一首重新拥有完整的结尾。
  void _startEndOfTrackWatch() {
    _endOfTrackWatch?.cancel();
    _endOfTrackWatch = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _checkEndOfTrack(),
    );
  }

  void _stopEndOfTrackWatch() {
    _endOfTrackWatch?.cancel();
    _endOfTrackWatch = null;
  }

  void _checkEndOfTrack() {
    if (state.kind != SleepTimerKind.endOfTrack) {
      _stopEndOfTrackWatch();
      return;
    }
    final playback = ref.read(playbackProvider);
    if (!playback.isPlaying || playback.durationMs <= 0) return;
    final remainingMs = (playback.durationMs - ref.read(positionProvider))
        .toInt();
    if (remainingMs <= 0) return;
    final remaining = Duration(milliseconds: remainingMs);
    if (remaining <= fadeDuration) {
      if (!_fading && !_fadeDismissed) {
        _startFade(length: remaining);
      }
    } else if (_fading) {
      // 用户往后拖了进度：取消淡出并恢复音量，等到新的结尾再淡。
      _cancelFade(restoreVolume: true);
      _fadeDismissed = false;
    } else {
      _fadeDismissed = false;
    }
  }

  void set(SleepTimerKind kind) {
    _timer?.cancel();
    _timer = null;
    _stopEndOfTrackWatch();
    _fadeDismissed = false;
    _cancelFade(restoreVolume: true);
    if (kind == SleepTimerKind.off) {
      state = const SleepTimerState();
      return;
    }
    if (kind == SleepTimerKind.endOfTrack) {
      final current = ref.read(playbackProvider);
      state = SleepTimerState(
        kind: SleepTimerKind.endOfTrack,
        armedTrackId: current.trackId,
        armedQueueIndex: current.queueIndex,
      );
      if (current.trackId != null) _startEndOfTrackWatch();
      return;
    }
    if (kind == SleepTimerKind.custom) {
      setCustom(const Duration(minutes: 25));
      return;
    }
    final duration = kind.duration!;
    _armTimed(kind: kind, duration: duration);
  }

  /// Arm a custom countdown duration (clamped to 1..480 minutes).
  void setCustom(Duration duration) {
    final mins = duration.inMinutes.clamp(1, 480);
    final clamped = Duration(minutes: mins);
    _timer?.cancel();
    _timer = null;
    _stopEndOfTrackWatch();
    _fadeDismissed = false;
    _cancelFade(restoreVolume: true);
    _armTimed(
      kind: SleepTimerKind.custom,
      duration: clamped,
      customDuration: clamped,
    );
  }

  void _armTimed({
    required SleepTimerKind kind,
    required Duration duration,
    Duration? customDuration,
  }) {
    // 倒计时结束前开始淡出；很短的定时器直接暂停。
    final fadeDelay = duration - fadeDuration;
    if (fadeDelay > Duration.zero) {
      _fadeTimer = Timer(fadeDelay, () => _startFade());
    }
    _timer = Timer(duration, _finish);
    state = SleepTimerState(
      kind: kind,
      endsAt: DateTime.now().add(duration),
      customDuration: customDuration,
    );
  }

  /// Push the current timed deadline back by [extra].
  void extend(Duration extra) {
    final end = state.endsAt;
    if (end == null) {
      set(SleepTimerKind.min15);
      return;
    }
    _timer?.cancel();
    _fadeTimer?.cancel();
    _stopEndOfTrackWatch();
    _fadeDismissed = false;
    _cancelFade(restoreVolume: true);
    final total = end.difference(DateTime.now()) + extra;
    if (total <= Duration.zero) {
      _finish();
      return;
    }
    final fadeDelay = total - fadeDuration;
    if (fadeDelay > Duration.zero) {
      _fadeTimer = Timer(fadeDelay, () => _startFade());
    }
    _timer = Timer(total, _finish);
    state = SleepTimerState(
      kind: state.kind,
      endsAt: DateTime.now().add(total),
      armedTrackId: state.armedTrackId,
      armedQueueIndex: state.armedQueueIndex,
    );
  }

  void _startFade({Duration length = fadeDuration}) {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    if (_fading || _fadeDismissed) return;
    final playback = ref.read(playbackProvider);
    if (!playback.isPlaying || playback.volume <= 0.01) return;
    _fading = true;
    _fadeFrom = playback.volume;
    _fadeLength = length < const Duration(milliseconds: 500)
        ? const Duration(milliseconds: 500)
        : length;
    final startedAt = DateTime.now();
    _fadeTimer = Timer.periodic(_fadeTick, (timer) {
      final fadeFrom = _fadeFrom;
      if (!_fading || fadeFrom == null) {
        timer.cancel();
        return;
      }
      final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
      final t = (elapsed / _fadeLength.inMilliseconds).clamp(0.0, 1.0);
      final volume = (fadeFrom * (1 - t)).clamp(0.0, 1.0);
      _expectedVolume = volume;
      ref.read(playerActionsProvider).fadeVolume(volume);
      if (t >= 1) timer.cancel();
    });
  }

  void _finish() {
    _timer = null;
    _stopEndOfTrackWatch();
    _pauseAndRestore();
    state = const SleepTimerState();
  }

  void _pauseAndRestore() {
    final restore = _fadeFrom;
    final wasFading = _fading;
    _cancelFade(restoreVolume: false);
    ref.read(playerActionsProvider).pause();
    if (wasFading && restore != null) {
      // 暂停后再恢复音量，避免淡出结束时突然“回响”，下次播放也是原音量。
      ref.read(playerActionsProvider).restoreVolume(restore);
    }
  }

  void _cancelFade({required bool restoreVolume}) {
    final from = _fadeFrom;
    final wasFading = _fading;
    _fading = false;
    _expectedVolume = null;
    _fadeFrom = null;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    if (wasFading && restoreVolume && from != null) {
      ref.read(playerActionsProvider).restoreVolume(from);
    }
  }

  void cancel() => set(SleepTimerKind.off);
}

final sleepTimerProvider =
    NotifierProvider<SleepTimerNotifier, SleepTimerState>(
      SleepTimerNotifier.new,
    );

enum _SleepMenuAction { custom, extend5, extend15 }

/// Prompts the user for a custom sleep timer duration (1–480 minutes).
Future<int?> showCustomSleepTimerDialog(BuildContext context) async {
  final controller = TextEditingController(text: '45');
  const quickMins = [5, 10, 20, 45, 120];
  final result = await showLekisPanel<int>(
    context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setLocal) {
        final parsed = int.tryParse(controller.text.trim());
        final valid = parsed != null && parsed >= 1 && parsed <= 480;
        return LekisPanel(
          title: L10n.tr('自定义睡眠定时', 'Custom Sleep Timer'),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: L10n.tr(
                    '定时时长（分钟，1–480）',
                    'Duration (minutes, 1–480)',
                  ),
                  suffixText: L10n.tr('分钟', 'min'),
                ),
                onChanged: (_) => setLocal(() {}),
                onSubmitted: (_) {
                  final v = int.tryParse(controller.text.trim());
                  if (v != null && v >= 1 && v <= 480) {
                    Navigator.of(dialog).pop(v);
                  }
                },
              ),
              const SizedBox(height: LekisSpacing.md),
              Wrap(
                spacing: LekisSpacing.xs,
                runSpacing: LekisSpacing.xs,
                children: [
                  for (final m in quickMins)
                    LekisChoiceChip(
                      label: L10n.tr('$m 分钟', '$m min'),
                      selected: parsed == m,
                      onSelected: (_) {
                        controller.text = '$m';
                        controller.selection = TextSelection.collapsed(
                          offset: controller.text.length,
                        );
                        setLocal(() {});
                      },
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(L10n.tr('取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: valid ? () => Navigator.of(dialog).pop(parsed) : null,
              child: Text(L10n.tr('开始定时', 'Start')),
            ),
          ],
        );
      },
    ),
  );
  controller.dispose();
  return result;
}

/// Moon button in Now Playing: pick a sleep timer without opening Settings.
class SleepTimerButton extends ConsumerStatefulWidget {
  const SleepTimerButton({
    super.key,
    this.compact = false,
    this.iconSize,
    this.iconColor,
  });

  /// Smaller icon/padding for the player bar's dense action cluster.
  final bool compact;
  final double? iconSize;
  final Color? iconColor;

  @override
  ConsumerState<SleepTimerButton> createState() => _SleepTimerButtonState();
}

class _SleepTimerButtonState extends ConsumerState<SleepTimerButton> {
  Timer? _ticker;

  void _syncTicker(SleepTimerState timer) {
    final needsTicker = timer.endsAt != null;
    if (needsTicker && _ticker == null) {
      // Only timed modes need the minute badge to keep counting down.
      _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    } else if (!needsTicker) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SleepTimerState>(
      sleepTimerProvider,
      (_, next) => _syncTicker(next),
    );
    final timer = ref.watch(sleepTimerProvider);
    _syncTicker(timer);
    final active = timer.active;
    final remaining = timer.kind == SleepTimerKind.endOfTrack
        ? null
        : timer.remaining;
    final minutes = remaining == null
        ? null
        : (remaining.inSeconds / 60).ceil().clamp(1, 999);
    final icon = Icon(
      active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
      size: widget.iconSize,
      color: active ? Theme.of(context).colorScheme.primary : widget.iconColor,
    );
    final buttonIcon = minutes != null && !widget.compact
        ? Badge(label: Text(L10n.tr('$minutes 分', '${minutes}m')), child: icon)
        : icon;
    final tooltip = active
        ? minutes == null
              ? L10n.tr(
                  '睡眠定时：${timer.displayLabel}',
                  'Sleep timer: ${timer.displayLabel}',
                )
              : L10n.tr(
                  '睡眠定时：${timer.displayLabel}（剩余约 $minutes 分钟）',
                  'Sleep timer: ${timer.displayLabel} (about $minutes min left)',
                )
        : L10n.tr('睡眠定时', 'Sleep timer');
    return LekisActionMenuButton<Object>(
      tooltip: tooltip,
      title: L10n.tr('睡眠定时', 'Sleep timer'),
      compact: widget.compact,
      triggerIcon: buttonIcon,
      onSelected: (value) async {
        final notifier = ref.read(sleepTimerProvider.notifier);
        if (value is SleepTimerKind) {
          notifier.set(value);
        } else if (value == _SleepMenuAction.custom) {
          final mins = await showCustomSleepTimerDialog(context);
          if (mins != null) {
            notifier.setCustom(Duration(minutes: mins));
          }
        } else if (value == _SleepMenuAction.extend5) {
          notifier.extend(const Duration(minutes: 5));
        } else if (value == _SleepMenuAction.extend15) {
          notifier.extend(const Duration(minutes: 15));
        }
      },
      actions: () => [
        for (final kind in SleepTimerKind.presets)
          LekisMenuAction<Object>(
            kind,
            switch (kind) {
              SleepTimerKind.off => Icons.timer_off_outlined,
              SleepTimerKind.endOfTrack => Icons.skip_next_rounded,
              _ => Icons.timer_outlined,
            },
            kind.label,
            selected: kind == timer.kind,
          ),
        LekisMenuAction<Object>(
          _SleepMenuAction.custom,
          Icons.tune_rounded,
          timer.kind == SleepTimerKind.custom
              ? L10n.tr(
                  '自定义（${timer.displayLabel}）…',
                  'Custom (${timer.displayLabel})…',
                )
              : L10n.tr('自定义时长…', 'Custom duration…'),
          selected: timer.kind == SleepTimerKind.custom,
          startsGroup: true,
        ),
        if (timer.endsAt != null) ...[
          LekisMenuAction<Object>(
            _SleepMenuAction.extend5,
            Icons.more_time_rounded,
            L10n.tr('再延长 5 分钟', 'Extend 5 min'),
            startsGroup: true,
          ),
          LekisMenuAction<Object>(
            _SleepMenuAction.extend15,
            Icons.more_time_rounded,
            L10n.tr('再延长 15 分钟', 'Extend 15 min'),
          ),
        ],
      ],
    );
  }
}
