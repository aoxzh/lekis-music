// 桌面迷你播放器（Mini Mode）与宿主容器：
//
// [MiniModeHost] 位于 `MaterialApp.builder`、Navigator 之上，进入迷你模式时主界面仅
// Offstage 冻结尺寸，页面栈与滚动位置完整保留，切回主窗口瞬时无损还原。
//
// [MiniPlayerView] 视觉与交互设计：
// - 随当前专辑封面取色的柔和氛围底色（深/浅色均经过对比度保护，拒绝生硬白块）；
// - 左侧完整无遮挡唱片封面（支持一键切换方形 / 沉浸全景两种模式）；
// - 右侧三层紧凑网格：顶部曲目信息 + 克制工具条（封面模式 / 睡眠定时 / 展开主窗口）、
//   中部核心播控栏（收藏心形 + 上一首 / 强调色圆胶囊播停 / 下一首 + 快捷音量静音）、
//   底部可悬停预览与拖拽定位的圆角进度条及等宽时间戳；
// - 任意空白区域拖拽移动窗口、双击展开回主窗口、滚轮调节音量并弹出即时音量 HUD。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';
import '../../widgets/marquee_text.dart';
import '../library/widgets/track_tile.dart' show formatDuration;
import '../now_playing/now_playing_tint.dart';
import '../player/player_providers.dart';
import '../player/sleep_timer.dart';
import '../player/widgets/player_controls.dart';
import 'mini_cover_backdrop.dart';
import 'mini_mode_controller.dart';

/// Shows [child] (the app's Navigator) normally, or [MiniPlayerView] while
/// [miniModeProvider] is on.
///
/// The hidden full UI keeps the size it had before the window shrank, so it
/// does not re-layout into the phone layout (and lose state) underneath.
class MiniModeHost extends ConsumerStatefulWidget {
  const MiniModeHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MiniModeHost> createState() => _MiniModeHostState();
}

class _MiniModeHostState extends ConsumerState<MiniModeHost> {
  Size? _fullSize;

  @override
  Widget build(BuildContext context) {
    final mini = ref.watch(miniModeProvider);
    final mq = MediaQuery.of(context);
    if (!mini) _fullSize = mq.size;
    final frozen = _fullSize ?? mq.size;

    Widget full = widget.child;
    if (mini) {
      full = MediaQuery(
        data: mq.copyWith(size: frozen),
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: frozen.width,
          maxWidth: frozen.width,
          minHeight: frozen.height,
          maxHeight: frozen.height,
          child: full,
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // Same element in both modes (stable key + position), so the
        // Navigator and every open page survive the switch.
        Offstage(
          key: const ValueKey('mini-mode.full'),
          offstage: mini,
          child: ExcludeFocus(
            excluding: mini,
            child: TickerMode(
              enabled: !mini,
              child: ClipRect(child: full),
            ),
          ),
        ),
        if (mini)
          HeroControllerScope.none(
            child: Navigator(
              key: const ValueKey('mini-mode.mini'),
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => const PlayerShortcuts(
                  autofocus: true,
                  child: MiniPlayerView(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MiniPanorama extends Notifier<bool> {
  static const setting = 'desktop.mini_player.cover_style';
  bool _edited = false;
  Future<void> _pendingSave = Future.value();

  @override
  bool build() {
    unawaited(_restore(ref.read(miniWindowGatewayProvider)));
    return false;
  }

  Future<void> _restore(MiniWindowGateway gateway) async {
    try {
      final saved = await gateway.getSetting(setting);
      if (ref.mounted && !_edited) state = saved == 'panorama';
    } catch (error) {
      debugPrint('mini mode: reading cover style failed: $error');
    }
  }

  void toggle() {
    _edited = true;
    state = !state;
    final style = state ? 'panorama' : 'square';
    final gateway = ref.read(miniWindowGatewayProvider);
    _pendingSave = _pendingSave.then((_) async {
      try {
        await gateway.setSetting(setting, style);
      } catch (error) {
        debugPrint('mini mode: saving cover style failed: $error');
      }
    });
  }
}

final _miniPanoramaProvider = NotifierProvider<_MiniPanorama, bool>(
  _MiniPanorama.new,
);

/// 桌面迷你置顶播放器视图。
class MiniPlayerView extends ConsumerStatefulWidget {
  const MiniPlayerView({super.key});

  static const Key expandKey = ValueKey('mini-player.expand');
  static const Key coverToggleKey = ValueKey('mini-player.cover-toggle');
  static const Key loveKey = ValueKey('mini-player.love');
  static const Key muteKey = ValueKey('mini-player.mute');

  @override
  ConsumerState<MiniPlayerView> createState() => _MiniPlayerViewState();
}

class _MiniPlayerViewState extends ConsumerState<MiniPlayerView> {
  bool _hovered = false;
  double? _scrubFraction;
  double? _volumeHud;
  Timer? _volumeHudTimer;

  @override
  void dispose() {
    _volumeHudTimer?.cancel();
    super.dispose();
  }

  void _showVolumeHud(double volume) {
    _volumeHudTimer?.cancel();
    setState(() => _volumeHud = volume);
    _volumeHudTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _volumeHud = null);
    });
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    final current = ref.read(playbackProvider).volume;
    final next = (current + (dy > 0 ? -0.04 : 0.04)).clamp(0.0, 1.0);
    ref.read(playerActionsProvider).setVolume(next);
    _showVolumeHud(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.lekisColors;
    final isDark = theme.brightness == Brightness.dark;
    final l10n = context.l10n;

    final (hasTrack, isPlaying, durationMs, volume) = ref.watch(
      playbackProvider.select(
        (s) => (s.hasTrack, s.isPlaying, s.durationMs, s.volume),
      ),
    );
    final track = ref.watch(currentTrackProvider).value;
    final panorama = ref.watch(_miniPanoramaProvider);
    final palette = ref.watch(nowPlayingPaletteProvider(theme.brightness));
    final rawAccent = palette != null
        ? Color(0xFF000000 | (palette.primary & 0xFFFFFF))
        : scheme.primary;

    // 随专辑主色微调的柔和氛围底色（深色沉稳深邃、浅色温润通透）
    final surfaceBase = Color.lerp(
      isDark ? const Color(0xFF14131A) : const Color(0xFFF6F5FA),
      rawAccent,
      isDark ? 0.14 : 0.065,
    )!;
    final surfaceEnd = Color.lerp(
      isDark ? const Color(0xFF0E0D13) : const Color(0xFFEEEBF6),
      rawAccent,
      isDark ? 0.06 : 0.03,
    )!;
    final accent = readableAccent(rawAccent, surfaceBase, minRatio: 3.2);
    final onAccent = readableOn(accent);
    final fg = isDark ? const Color(0xFFF6F4FC) : const Color(0xFF16131F);
    final fgMuted = fg.withValues(alpha: isDark ? 0.64 : 0.60);
    final trackBg = fg.withValues(alpha: isDark ? 0.14 : 0.12);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : fg.withValues(alpha: 0.10);

    final body = LayoutBuilder(
      builder: (context, bounds) {
        final w = bounds.maxWidth;
        final h = bounds.maxHeight;
        final short = h < 92;
        final narrow = w < 290;
        final compact = short || narrow;
        final inset = compact ? 7.0 : 12.0;

        // 方形封面撑满主体净高（无底部空白废条），全景模式向左铺展 56% 窗口宽
        final thumbnail = math
            .min(h - inset * 2, w * (narrow ? 0.28 : 0.27))
            .clamp(36.0, 100.0);
        final backdropWidth = w * (narrow ? 0.46 : 0.56);
        final contentLeft = panorama
            ? backdropWidth * (narrow ? 0.50 : 0.54)
            : inset + thumbnail + (compact ? 8.0 : 14.0);
        final utilBtnSize = compact ? 24.0 : 26.0;
        final utilIconSize = compact ? 15.0 : 16.0;
        final showExtras = !compact && w >= 330;
        final showTimes = !compact && hasTrack && durationMs > 0 && w >= 310;

        final subtitle = track == null
            ? ''
            : [
                track.artists.join(' / '),
                if (!narrow && track.albumTitle != null) track.albumTitle!,
              ].where((s) => s.isNotEmpty).join(' · ');

        final utilRow = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniIconChip(
              key: MiniPlayerView.coverToggleKey,
              size: utilBtnSize,
              tooltip: panorama
                  ? l10n.pick('切回方形封面', 'Show square cover')
                  : l10n.pick('展开封面全景', 'Show panoramic cover'),
              foreground: panorama ? accent : fgMuted,
              active: panorama,
              activeColor: accent,
              onPressed: ref.read(_miniPanoramaProvider.notifier).toggle,
              icon: Icon(
                panorama ? Icons.crop_square : Icons.panorama_outlined,
                size: utilIconSize,
              ),
            ),
            SizedBox(width: compact ? 1 : 2),
            SizedBox.square(
              dimension: utilBtnSize,
              child: IconTheme.merge(
                data: IconThemeData(size: utilIconSize, color: fgMuted),
                child: SleepTimerButton(
                  key: const ValueKey('mini-player.sleep-timer'),
                  compact: true,
                  iconSize: utilIconSize,
                  iconColor: fgMuted,
                ),
              ),
            ),
            SizedBox(width: compact ? 1 : 2),
            _MiniIconChip(
              key: MiniPlayerView.expandKey,
              size: utilBtnSize,
              tooltip: l10n.exitMiniPlayer,
              foreground: fgMuted,
              onPressed: () => ref.read(miniModeProvider.notifier).exit(),
              icon: Icon(Icons.open_in_full_rounded, size: utilIconSize),
            ),
          ],
        );

        final transportRow = Row(
          mainAxisAlignment: showExtras
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.center,
          children: [
            if (showExtras)
              _MiniIconChip(
                key: MiniPlayerView.loveKey,
                size: 28,
                tooltip: track?.loved == true
                    ? l10n.pick('取消喜欢', 'Remove from Liked')
                    : l10n.pick('喜欢', 'Like'),
                foreground: track?.loved == true
                    ? const Color(0xFFFF4D6D)
                    : fgMuted,
                onPressed: track == null
                    ? null
                    : () => ref
                          .read(playerActionsProvider)
                          .setLoved(track.id, !track.loved),
                icon: Icon(
                  track?.loved == true
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 17,
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MiniTransportIcon(
                  size: compact ? 26 : 30,
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg),
                    child: PreviousButton(size: compact ? 18 : 21),
                  ),
                ),
                SizedBox(width: compact ? 4 : 8),
                // 强调色圆形主播停按钮，成为视觉锚点
                Container(
                  width: compact ? 28 : 34,
                  height: compact ? 28 : 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hasTrack ? accent : fg.withValues(alpha: 0.14),
                    boxShadow: hasTrack
                        ? [
                            BoxShadow(
                              color: accent.withValues(
                                alpha: isDark ? 0.36 : 0.28,
                              ),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : const [],
                  ),
                  child: IconButtonTheme(
                    data: IconButtonThemeData(
                      style: IconButton.styleFrom(
                        foregroundColor: hasTrack ? onAccent : fgMuted,
                        minimumSize: Size.square(compact ? 28 : 34),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    child: PlayPauseButton(size: compact ? 18 : 21),
                  ),
                ),
                SizedBox(width: compact ? 4 : 8),
                _MiniTransportIcon(
                  size: compact ? 26 : 30,
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg),
                    child: NextButton(size: compact ? 18 : 21),
                  ),
                ),
              ],
            ),
            if (showExtras)
              _MiniIconChip(
                key: MiniPlayerView.muteKey,
                size: 28,
                tooltip: volume <= 0.001
                    ? l10n.pick('取消静音（滚轮调音量）', 'Unmute (scroll to adjust)')
                    : l10n.pick(
                        '静音 · ${(volume * 100).round()}%（滚轮调音量）',
                        'Mute · ${(volume * 100).round()}% (scroll to adjust)',
                      ),
                foreground: volume <= 0.001 ? accent : fgMuted,
                onPressed: () {
                  ref.read(playerActionsProvider).toggleMute();
                  _showVolumeHud(ref.read(playbackProvider).volume);
                },
                icon: Icon(
                  volume <= 0.001
                      ? Icons.volume_off_rounded
                      : volume < 0.5
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded,
                  size: 17,
                ),
              ),
          ],
        );

        final progressBar = ThinProgressBar(
          interactive: true,
          polished: true,
          accentColor: accent,
          trackColor: trackBg,
          hitHeight: compact ? 12 : 16,
          onDragPreview: (f) => setState(() => _scrubFraction = f),
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. 柔和专辑氛围渐变底面
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [surfaceBase, surfaceEnd],
                ),
              ),
            ),

            // 2. 封面层（方形清晰卡片 / 全景沉浸渐隐）
            Positioned.fill(
              child: MiniCoverBackdrop(
                panorama: panorama,
                thumbnail: thumbnail,
                width: backdropWidth,
                inset: inset,
                surfaceColor: surfaceBase,
                accentColor: accent,
              ),
            ),

            // 3. 顶部居中极轻拖拽手柄（悬停时浮现，暗示可拖拽）
            if (!compact)
              Positioned(
                top: 4,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 160),
                      opacity: _hovered ? 1.0 : 0.0,
                      child: Container(
                        width: 28,
                        height: 3,
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // 4. 全区域拖拽移动 + 双击还原主窗口（包裹曲目与播控，确保在封面/标题/空白区任意拖动流畅移动窗口，
            //    同时保留按钮点击与下方进度条独立横向拖动）
            Positioned.fill(
              bottom: hasTrack ? (compact ? 12 : inset + 16) : 0,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) =>
                    ref.read(miniWindowGatewayProvider).startDragging(),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: contentLeft,
                      right: inset,
                      top: compact ? 4 : inset - 2,
                      bottom: compact ? 0 : 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // 顶行：歌名艺人 + 克制工具条
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    top: compact ? 1 : 2,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      LekisMarqueeText(
                                        track?.title ?? l10n.notPlaying,
                                        active: track != null && isPlaying,
                                        style:
                                            (compact
                                                    ? theme
                                                          .textTheme
                                                          .labelMedium
                                                    : theme
                                                          .textTheme
                                                          .titleSmall)
                                                ?.copyWith(
                                                  color: fg,
                                                  fontWeight: FontWeight.w600,
                                                  height: 1.2,
                                                ),
                                      ),
                                      if (subtitle.isNotEmpty && !short) ...[
                                        const SizedBox(height: 1.5),
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: fgMuted,
                                                fontSize: 11.5,
                                                height: 1.2,
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              utilRow,
                            ],
                          ),

                          // 中行：播放控制与快捷收藏/音量
                          transportRow,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 5. 独立底部进度条区域（与窗口拖拽隔离，悬停/拖动时丝滑定位且绝不误拖窗口）
            if (hasTrack && !compact)
              Positioned(
                left: contentLeft,
                right: inset,
                bottom: inset - 2,
                height: 18,
                child: _MiniScrubRow(
                  durationMs: durationMs,
                  scrubFraction: _scrubFraction,
                  showTimes: showTimes,
                  timeColor: fgMuted,
                  bar: progressBar,
                ),
              ),

            // 极紧凑窗口（如 200×72）底部全宽贴边进度条，防止内容挤压溢出
            if (hasTrack && compact)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 12,
                child: progressBar,
              ),

            // 6. 滚轮调音量实时反馈胶囊（1.2s 后自动淡隐）
            if (_volumeHud != null)
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: _VolumeHudPill(
                      volume: _volumeHud!,
                      accent: accent,
                      isDark: isDark,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerSignal: _onPointerSignal,
        child: Material(
          color: colors.surfaceElevated,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: borderColor, width: 1.0),
            ),
            child: Semantics(label: l10n.miniPlayerMode, child: body),
          ),
        ),
      ),
    );
  }
}

class _MiniScrubRow extends ConsumerWidget {
  const _MiniScrubRow({
    required this.durationMs,
    required this.scrubFraction,
    required this.showTimes,
    required this.timeColor,
    required this.bar,
  });

  final int durationMs;
  final double? scrubFraction;
  final bool showTimes;
  final Color timeColor;
  final Widget bar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!showTimes) return bar;
    final posMs = scrubFraction != null
        ? (scrubFraction! * durationMs).round()
        : ref.watch(throttledPositionProvider).clamp(0, durationMs);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      fontSize: 10.5,
      color: timeColor,
      height: 1.0,
      fontFeatures: LekisText.tabularFigures,
    );
    return Row(
      children: [
        Text(formatDuration(posMs), style: style),
        const SizedBox(width: 8),
        Expanded(child: bar),
        const SizedBox(width: 8),
        Text(formatDuration(durationMs), style: style),
      ],
    );
  }
}

class _MiniIconChip extends StatelessWidget {
  const _MiniIconChip({
    super.key,
    required this.size,
    required this.tooltip,
    required this.foreground,
    required this.icon,
    required this.onPressed,
    this.active = false,
    this.activeColor,
  });

  final double size;
  final String tooltip;
  final Color foreground;
  final Widget icon;
  final VoidCallback? onPressed;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: size, height: size),
        style: IconButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: active
              ? (activeColor ?? foreground).withValues(alpha: 0.14)
              : Colors.transparent,
          hoverColor: foreground.withValues(alpha: 0.10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        icon: icon,
      ),
    );
  }
}

class _MiniTransportIcon extends StatelessWidget {
  const _MiniTransportIcon({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            minimumSize: Size.square(size),
            fixedSize: Size.square(size),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _VolumeHudPill extends StatelessWidget {
  const _VolumeHudPill({
    required this.volume,
    required this.accent,
    required this.isDark,
  });

  final double volume;
  final Color accent;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final pct = (volume * 100).round();
    final bg = isDark
        ? const Color(0xE616161E)
        : const Color(0xEB1B1824);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pct == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            size: 13,
            color: Colors.white.withValues(alpha: 0.90),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 44,
            height: 3.5,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: volume.clamp(0.0, 1.0),
                color: accent,
                backgroundColor: Colors.white.withValues(alpha: 0.22),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$pct%',
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              fontFeatures: LekisText.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
