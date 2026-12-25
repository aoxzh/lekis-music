import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show artworkBucketFor, artworkFilePath;
import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/fold.dart';
import 'package:lekis/src/theme/theme.dart';

import 'cassette_painter.dart';
import 'reel_motion.dart';
import 'walkman_gauges.dart';
import 'walkman_keys.dart';
import 'walkman_postures.dart';

/// 完整随身听卡座播放界面（`NowPlayingStyle.walkman`）。
///
/// 使用单个共享 [Ticker] 同步推进：
/// 1. 磁带双卷轴真实面积守恒物理转动 + 3 位里程表计数器（[ReelMotion]）；
/// 2. Rust 核心实时左右声道电平轮询 + 欠阻尼模拟 VU 表针弹簧（[WalkmanVuController]）。
///
/// 布局自动适配三种形态：折叠外屏立式（Cover）、折叠展开横置（Unfolded）、悬停半开（Tabletop）。
class WalkmanDeckView extends ConsumerStatefulWidget {
  const WalkmanDeckView({
    super.key,
    required this.lowPower,
    required this.onClose,
  });

  final bool lowPower;
  final VoidCallback onClose;

  @override
  ConsumerState<WalkmanDeckView> createState() => _WalkmanDeckViewState();
}

class _WalkmanDeckViewState extends ConsumerState<WalkmanDeckView>
    with TickerProviderStateMixin {
  final ReelMotion _reels = ReelMotion();
  final WalkmanVuController _vu = WalkmanVuController();
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  /// 快进 / 快退视觉与周期跳转状态。
  WalkmanTransport? _windingOverride;
  Timer? _windTimer;

  /// 换带入仓 / 弹仓微动动画。
  late final AnimationController _insertAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final AnimationController _popAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  String? _loadedArtworkHash;
  ui.Image? _coverImage;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (!widget.lowPower) {
      _ticker.start();
    }
    ref.listenManual<int?>(playbackProvider.select((s) => s.trackId), (
      prev,
      next,
    ) {
      if (prev != null && next != null && prev != next && mounted) {
        _triggerInsertAnimation(ref.read(walkmanKeySoundsProvider));
      }
    });
  }

  @override
  void didUpdateWidget(WalkmanDeckView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lowPower != widget.lowPower) {
      if (widget.lowPower) {
        _ticker.stop();
        _vu.snapToZero();
      } else if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _windTimer?.cancel();
    _ticker.dispose();
    _insertAnim.dispose();
    _popAnim.dispose();
    _reels.dispose();
    _vu.dispose();
    _coverImage?.dispose();
    super.dispose();
  }

  WalkmanTransport _currentTransport({
    required bool hasTrack,
    required PlaybackStateDto state,
    required bool isPlaying,
  }) {
    if (_windingOverride != null) return _windingOverride!;
    if (!hasTrack ||
        state == PlaybackStateDto.idle ||
        state == PlaybackStateDto.ended) {
      return WalkmanTransport.stopped;
    }
    if (isPlaying) return WalkmanTransport.playing;
    return WalkmanTransport.paused;
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastElapsed == Duration.zero
        ? 0.0
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    if (dt <= 0) return;

    final playback = ref.read(playbackProvider);
    final progress = ref.read(progressProvider);
    final transport = _currentTransport(
      hasTrack: playback.hasTrack,
      state: playback.state,
      isPlaying: playback.isPlaying,
    );

    if (widget.lowPower) {
      _vu.snapToZero();
      return;
    }

    // 推进磁带物理转动（静止且进带稳定时无需重复通知）
    if (transport.isMoving ||
        _reels.tapeSpeed.abs() > 0.01 ||
        (_reels.shownProgress - progress).abs() > 0.004) {
      _reels.step(dt, transport, progress);
    }

    // 轮询 Rust 实时立体声电平并驱动双 VU 表针
    final activeAudio = playback.isPlaying && _windingOverride == null;
    if (activeAudio || !_vu.isAtRest) {
      double l = 0.0;
      double r = 0.0;
      if (activeAudio) {
        try {
          final levels = core.audioLevels();
          l = levels.left;
          r = levels.right;
        } catch (_) {
          // 测试环境或桥接未初始化时保持 0 电平。
        }
      }
      _vu.step(dt, active: activeAudio, rmsLeft: l, rmsRight: r);
    }
  }

  void _triggerInsertAnimation(bool keySounds) {
    if (widget.lowPower) return;
    _insertAnim.forward(from: 0.0);
    WalkmanFeedback.playSound(MechSoundKindDto.autoStop, enabled: keySounds);
  }

  void _triggerEjectAnimation(bool keySounds) {
    WalkmanFeedback.playSound(MechSoundKindDto.autoStop, enabled: keySounds);
    if (!widget.lowPower) {
      _popAnim.forward(from: 0.0).then((_) {
        if (mounted) _popAnim.reverse();
      });
    }
  }

  Future<void> _loadCoverImage(String? hash) async {
    if (hash == _loadedArtworkHash) return;
    _loadedArtworkHash = hash;
    if (hash == null || hash.isEmpty) {
      final prev = _coverImage;
      if (mounted) {
        setState(() => _coverImage = null);
      } else {
        _coverImage = null;
      }
      if (prev != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => prev.dispose());
      }
      return;
    }
    try {
      final path = artworkFilePath(hash, artworkBucketFor(128));
      final file = File(path);
      if (!await file.exists()) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 128);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || _loadedArtworkHash != hash) {
        frame.image.dispose();
        return;
      }
      final prev = _coverImage;
      setState(() => _coverImage = frame.image);
      if (prev != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => prev.dispose());
      }
    } catch (_) {
      // 封面缓存不可用时保留纯纸质标签，不中断播放体验。
    }
  }

  void _stopWinding() {
    _windTimer?.cancel();
    _windTimer = null;
    if (_windingOverride != null) {
      setState(() => _windingOverride = null);
    }
  }

  void _toggleWinding(WalkmanTransport direction) {
    if (_windingOverride == direction) {
      _stopWinding();
      return;
    }
    _windTimer?.cancel();
    setState(() => _windingOverride = direction);
    final stepMs = direction == WalkmanTransport.fastForwarding ? 5000 : -5000;
    void stepSeek() {
      if (!mounted) return;
      final playback = ref.read(playbackProvider);
      if (!playback.hasTrack || playback.durationMs <= 0) {
        _stopWinding();
        return;
      }
      final next = (ref.read(positionProvider) + stepMs).clamp(
        0,
        playback.durationMs,
      );
      ref.read(playerActionsProvider).seek(next);
      if (next <= 0 || next >= playback.durationMs) {
        _stopWinding();
      }
    }

    stepSeek();
    _windTimer = Timer.periodic(
      const Duration(milliseconds: 450),
      (_) => stepSeek(),
    );
  }

  void _handlePlay() {
    _stopWinding();
    final playback = ref.read(playbackProvider);
    if (!playback.hasTrack) {
      showQueueSheet(context);
      return;
    }
    if (!playback.isPlaying) {
      ref.read(playerActionsProvider).play();
    }
  }

  void _handlePause() {
    _stopWinding();
    final playback = ref.read(playbackProvider);
    if (!playback.hasTrack) return;
    if (playback.isPlaying) {
      ref.read(playerActionsProvider).pause();
    } else {
      ref.read(playerActionsProvider).play();
    }
  }

  void _handleStop() {
    final wasWinding = _windingOverride != null;
    _stopWinding();
    final playback = ref.read(playbackProvider);
    final keySounds = ref.read(walkmanKeySoundsProvider);
    if (wasWinding) return;
    if (playback.isPlaying) {
      ref.read(playerActionsProvider).pause();
      ref.read(playerActionsProvider).seek(0);
    } else {
      // 已停带时再次按 STOP·EJECT 弹出磁带仓（队列）
      _triggerEjectAnimation(keySounds);
      showQueueSheet(context);
    }
  }

  void _exitWalkman() {
    unawaited(
      ref
          .read(nowPlayingStyleProvider.notifier)
          .exitWalkman()
          .catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (trackId, hasTrack, playState, isPlaying, canGoNext) = ref.watch(
      playbackProvider.select(
        (s) => (s.trackId, s.hasTrack, s.state, s.isPlaying, s.canGoNext),
      ),
    );
    final track = ref.watch(currentTrackProvider).value;
    final artwork = ref.watch(currentArtworkProvider).value;
    final keySounds = ref.watch(walkmanKeySoundsProvider);
    final haptics = ref.watch(walkmanHapticsProvider);
    final showLyrics = ref.watch(
      nowPlayingPaneProvider.select((p) => p == NowPlayingPane.lyrics),
    );
    final actions = ref.read(playerActionsProvider);
    final fold = context.fold;
    final size = MediaQuery.sizeOf(context);
    final posture = resolveWalkmanPosture(fold, size);

    // 按需在帧后异步解码专辑封面小图贴在磁带标签上（避免 build 内同步 setState/dispose）
    final nextHash = artwork?.hash;
    if (nextHash != _loadedArtworkHash) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadCoverImage(nextHash));
      });
    }

    final accent = Theme.of(context).colorScheme.primary;
    final shellColor = Color.lerp(WalkmanColors.shellDefault, accent, 0.10)!;
    final transport = _currentTransport(
      hasTrack: hasTrack,
      state: playState,
      isPlaying: isPlaying,
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: context.l10n.pick(
        '随身听卡座播放器',
        'Walkman cassette deck player',
        zhTw: '隨身聽卡座播放器',
        ja: 'ウォークマンカセットデッキプレーヤー',
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            radius: 1.2,
            colors: [WalkmanColors.backdropGlow, WalkmanColors.backdrop],
          ),
        ),
        child: AnimatedBuilder(
          animation: Listenable.merge([_insertAnim, _popAnim]),
          builder: (context, _) {
            final insert =
                1.0 -
                Curves.easeOutBack.transform(_insertAnim.value).clamp(0.0, 1.0);
            final vm = WalkmanViewModel(
              transport: transport,
              reels: _reels,
              vu: _vu,
              title: track?.title ?? '',
              artist: track?.artists.join(' / ') ?? '',
              canGoNext: canGoNext,
              keySounds: keySounds,
              haptics: haptics,
              shellColor: shellColor,
              accentColor: WalkmanColors.accent,
              coverImage: _coverImage,
              insertProgress: _insertAnim.isAnimating ? insert : 0.0,
              popProgress: _popAnim.value,
              showLyrics: showLyrics,
              onClose: widget.onClose,
              onPlay: _handlePlay,
              onPause: _handlePause,
              onStop: _handleStop,
              onRewind: () => _toggleWinding(WalkmanTransport.rewinding),
              onFastForward: () =>
                  _toggleWinding(WalkmanTransport.fastForwarding),
              onPrevious: () {
                _stopWinding();
                actions.previous();
              },
              onNext: () {
                _stopWinding();
                actions.next();
              },
              onSeek: actions.seek,
              onVolumeChanged: actions.setVolume,
              onKeySoundsChanged: (v) =>
                  unawaited(ref.read(walkmanKeySoundsProvider.notifier).set(v)),
              onHapticsChanged: (v) =>
                  unawaited(ref.read(walkmanHapticsProvider.notifier).set(v)),
              onOpenQueue: () {
                _triggerEjectAnimation(keySounds);
                showQueueSheet(context);
              },
              onToggleLyrics: () {
                final next = showLyrics
                    ? NowPlayingPane.cover
                    : NowPlayingPane.lyrics;
                ref.read(nowPlayingPaneProvider.notifier).set(next);
              },
              onExitWalkman: _exitWalkman,
              lyricsBuilder: ({required bool compact}) => Theme(
                data: lekisOnMediaTheme(
                  scene: const Color(0xFF181A20),
                  foreground: const Color(0xFFF8F5FC),
                  accent: WalkmanColors.accent,
                  onAccent: const Color(0xFF181A20),
                ),
                child: LyricsView(
                  key: ValueKey('walkman-lyrics-$trackId'),
                  trackId: trackId,
                  compact: compact,
                  lowPower: widget.lowPower,
                ),
              ),
            );

            return switch (posture) {
              WalkmanPosture.cover => CoverWalkmanLayout(vm: vm),
              WalkmanPosture.tabletop => TabletopWalkmanLayout(
                vm: vm,
                fold: fold,
              ),
              WalkmanPosture.unfolded => UnfoldedWalkmanLayout(
                vm: vm,
                fold: fold,
              ),
            };
          },
        ),
      ),
    );
  }
}
