part of 'walkman_postures.dart';

/// 卡座顶部 CNC 铭牌条（关闭、LEKIS 字标、型号丝印、OPERATE 指示灯、音效/歌词/队列/退出）。
class _DeckTopFascia extends StatelessWidget {
  const _DeckTopFascia({
    required this.vm,
    required this.tight,
    required this.showUtility,
  });

  final WalkmanViewModel vm;
  final bool tight;
  final bool showUtility;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final btnSize = tight ? 28.0 : 32.0;
    final btnStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: Size.square(btnSize),
      fixedSize: Size.square(btnSize),
      padding: EdgeInsets.zero,
    );

    return LayoutBuilder(
      builder: (context, c) {
        final showSpec = c.maxWidth >= 560;
        final showToggles = showUtility && c.maxWidth >= 760;
        final showLedCaption = c.maxWidth >= 360;

        return Row(
          children: [
            IconButton(
              key: const ValueKey('now-playing.top-bar.close'),
              tooltip: l10n.pick('关闭', 'Close'),
              style: btnStyle,
              onPressed: vm.onClose,
              color: WalkmanColors.engrave,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: tight ? 20 : 22,
              ),
            ),
            const SizedBox(width: 6),
            WalkmanWordmark(fontSize: tight ? 14 : 16),
            const SizedBox(width: 8),
            WalkmanStatusLed(
              transport: vm.transport,
              caption: showLedCaption ? 'OPERATE' : '',
              inline: true,
            ),
            if (showSpec) ...[
              const SizedBox(width: 10),
              Container(
                width: 1,
                height: 11,
                color: Colors.white.withValues(alpha: 0.16),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'LM-D1  STEREO CASSETTE DECK',
                  textScaler: TextScaler.noScaling,
                  style: WalkmanColors.engravedCaps(
                    color: WalkmanColors.engraveLight,
                    fontSize: 7.5,
                    letterSpacing: 1.4,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ] else
              const Spacer(),
            if (showToggles) ...[
              const SizedBox(width: 8),
              WalkmanSlideSwitch(
                value: vm.keySounds,
                onChanged: vm.onKeySoundsChanged,
                label: 'CLICK',
                haptics: vm.haptics,
              ),
              const SizedBox(width: 6),
              WalkmanSlideSwitch(
                value: vm.haptics,
                onChanged: vm.onHapticsChanged,
                label: 'HAPTIC',
                haptics: vm.haptics,
              ),
              const SizedBox(width: 8),
            ],
            if (showUtility) ...[
              IconButton(
                tooltip: l10n.lyrics,
                style: btnStyle,
                onPressed: vm.onToggleLyrics,
                color: vm.showLyrics
                    ? WalkmanColors.accent
                    : WalkmanColors.engrave,
                icon: Icon(
                  vm.showLyrics ? Icons.lyrics_rounded : Icons.lyrics_outlined,
                  size: tight ? 17 : 19,
                ),
              ),
              IconButton(
                tooltip: l10n.queue,
                style: btnStyle,
                onPressed: vm.onOpenQueue,
                color: WalkmanColors.engrave,
                icon: Icon(Icons.queue_music_rounded, size: tight ? 17 : 19),
              ),
              NowPlayingStyleMenuButton(
                key: const ValueKey('walkman.style-menu'),
                iconColor: WalkmanColors.engrave,
                iconSize: tight ? 17 : 19,
                buttonSize: btnSize,
              ),
              IconButton(
                key: const ValueKey('walkman.exit'),
                tooltip: l10n.pick('返回常规播放页', 'Back to standard player'),
                style: btnStyle,
                onPressed: vm.onExitWalkman,
                color: WalkmanColors.engrave,
                icon: Icon(
                  Icons.close_fullscreen_rounded,
                  size: tight ? 16 : 18,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 左侧完整磁带仓门区（带仓门标牌与齐平弹仓键）。
class _CassetteDoorBay extends StatelessWidget {
  const _CassetteDoorBay({required this.vm, required this.tight});

  final WalkmanViewModel vm;
  final bool tight;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: RepaintBoundary(
              child: Semantics(
                label: vm.displayLabel,
                child: WalkmanTapeWindow(
                  reels: vm.reels,
                  title: vm.title,
                  artist: vm.artist,
                  shellColor: vm.shellColor,
                  accentColor: vm.accentColor,
                  coverImage: vm.coverImage,
                  backlit: vm.transport.isMoving,
                  insertProgress: vm.insertProgress,
                  popProgress: vm.popProgress,
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: tight ? 3 : 6),
        Row(
          children: [
            Expanded(
              child: Text(
                'AUTO REVERSE · DIRECT DRIVE',
                textScaler: TextScaler.noScaling,
                style: WalkmanColors.engravedCaps(
                  color: WalkmanColors.engraveMuted,
                  fontSize: tight ? 6.5 : 7.0,
                  letterSpacing: 1.1,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            EjectArrowButton(
              onTap: vm.onOpenQueue,
              tooltip: l10n.queue,
              compact: tight,
            ),
          ],
        ),
      ],
    );
  }
}

/// 右侧录音室仪表与输出控制区（宽幅双独立 L/R VU 表 + 3 位滚轮计数器 + 横向输出推子）。
class _StudioMeterConsole extends StatelessWidget {
  const _StudioMeterConsole({
    required this.vm,
    required this.tight,
    required this.showVolume,
  });

  final WalkmanViewModel vm;
  final bool tight;
  final bool showVolume;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 宽幅独立 L / R 模拟 VU 仪表窗
        Expanded(
          child: RepaintBoundary(
            child: ExcludeSemantics(
              child: RecessedBezel(
                borderRadius: tight ? 8 : 10,
                padding: EdgeInsets.all(tight ? 4 : 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: WalkmanVuMeter(
                        controller: vm.vu,
                        backlit: vm.transport.isMoving,
                        channel: 0,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: WalkmanVuMeter(
                        controller: vm.vu,
                        backlit: vm.transport.isMoving,
                        channel: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: tight ? 5 : 8),

        // 机械 3 位磁带计数器 + 复位微键 + CrO2 丝印标牌
        RecessedBezel(
          borderRadius: 8,
          padding: EdgeInsets.symmetric(
            horizontal: tight ? 6 : 10,
            vertical: tight ? 4 : 6,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'TAPE COUNTER',
                      textScaler: TextScaler.noScaling,
                      style: WalkmanColors.engravedCaps(
                        color: WalkmanColors.engraveMuted,
                        fontSize: 6.2,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 3),
                    WalkmanTapeCounter(
                      reels: vm.reels,
                      digitWidth: tight ? 13 : 16,
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                WalkmanMiniButton(
                  caption: 'RESET',
                  diameter: tight ? 18 : 22,
                  onPress: vm.reels.resetCounter,
                  keySounds: vm.keySounds,
                  haptics: vm.haptics,
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'TYPE II · CrO2',
                      textScaler: TextScaler.noScaling,
                      style: WalkmanColors.engravedCaps(
                        color: WalkmanColors.accent,
                        fontSize: 6.8,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'DOLBY NR · HX PRO',
                      textScaler: TextScaler.noScaling,
                      style: WalkmanColors.engravedCaps(
                        color: WalkmanColors.engraveMuted,
                        fontSize: 6.2,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // 横向精密输出电平滑杆（OUTPUT LEVEL，叶节点 Consumer 避免拖音量时重建整机）
        if (showVolume) ...[
          const SizedBox(height: 8),
          _WalkmanVolumeConsole(onChanged: vm.onVolumeChanged),
        ],
      ],
    );
  }
}

/// 紧凑仪表条（Cover 竖屏形态：双针立体声 VU 表 + 3 位里程表 + 复位）。
class _CompactDeckStrip extends StatelessWidget {
  const _CompactDeckStrip({required this.vm});

  final WalkmanViewModel vm;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          Expanded(
            child: RepaintBoundary(
              child: ExcludeSemantics(
                child: RecessedBezel(
                  borderRadius: 8,
                  padding: const EdgeInsets.all(4),
                  child: WalkmanVuMeter(
                    controller: vm.vu,
                    backlit: vm.transport.isMoving,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          RecessedBezel(
            borderRadius: 8,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                WalkmanTapeCounter(reels: vm.reels, digitWidth: 14),
                const SizedBox(width: 6),
                WalkmanMiniButton(
                  caption: 'RST',
                  diameter: 18,
                  onPress: vm.reels.resetCounter,
                  keySounds: vm.keySounds,
                  haptics: vm.haptics,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一体化内嵌曲目与进度条显示槽（深色玻璃窗 + 精准暖橙进度滑杆）。
class _TrackScrubConsole extends StatelessWidget {
  const _TrackScrubConsole({required this.vm, this.compact = false});

  final WalkmanViewModel vm;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return RecessedBezel(
      borderRadius: 8,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 12,
        vertical: compact ? 3 : 5,
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final inline = c.maxWidth >= 520;
          if (inline) {
            return Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        vm.title.isEmpty ? 'NO TAPE LOADED' : vm.title,
                        style: const TextStyle(
                          color: WalkmanColors.chromeHi,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          height: 1.15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (vm.artist.isNotEmpty)
                        Text(
                          vm.artist,
                          style: const TextStyle(
                            color: WalkmanColors.engraveLight,
                            fontSize: 10.5,
                            height: 1.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 6,
                  child: _WalkmanScrubBar(vm: vm, compact: true),
                ),
              ],
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                vm.displayLabel,
                style: const TextStyle(
                  color: WalkmanColors.chromeHi,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                  height: 1.15,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
              _WalkmanScrubBar(vm: vm, compact: true),
            ],
          );
        },
      ),
    );
  }
}

class _WalkmanVolumeConsole extends ConsumerWidget {
  const _WalkmanVolumeConsole({required this.onChanged});

  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(playbackProvider.select((s) => s.volume));
    final pct = (volume * 100).round();
    return Semantics(
      slider: true,
      label: context.l10n.pick(
        '输出音量',
        'Output volume',
        zhTw: '輸出音量',
        ja: '出力音量',
      ),
      value: '$pct%',
      increasedValue: '${(pct + 5).clamp(0, 100)}%',
      decreasedValue: '${(pct - 5).clamp(0, 100)}%',
      onIncrease: () => onChanged((volume + 0.05).clamp(0.0, 1.0)),
      onDecrease: () => onChanged((volume - 0.05).clamp(0.0, 1.0)),
      child: RecessedBezel(
        borderRadius: 8,
        padding: const EdgeInsets.fromLTRB(10, 5, 10, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'OUTPUT LEVEL',
                  textScaler: TextScaler.noScaling,
                  style: WalkmanColors.engravedCaps(
                    color: WalkmanColors.engraveLight,
                    fontSize: 6.5,
                    letterSpacing: 1.1,
                  ),
                ),
                const Spacer(),
                Text(
                  '$pct%',
                  textScaler: TextScaler.noScaling,
                  style:
                      WalkmanColors.engravedCaps(
                        color: WalkmanColors.engrave,
                        fontSize: 7.0,
                        letterSpacing: 0.8,
                      ).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
            SizedBox(
              height: 28,
              width: double.infinity,
              child: WalkmanVolumeSlider(
                value: volume,
                onChanged: onChanged,
                axis: Axis.horizontal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalkmanScrubBar extends ConsumerWidget {
  const _WalkmanScrubBar({required this.vm, this.compact = false});

  final WalkmanViewModel vm;
  final bool compact;

  String _fmt(int ms) {
    final total = (ms / 1000).floor().clamp(0, 359999);
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = ref.watch(playbackProvider.select((s) => s.durationMs));
    final positionMs = ref.watch(throttledPositionProvider);
    final pos = duration > 0 ? positionMs.clamp(0, duration) : 0;
    final slider = Semantics(
      label: context.l10n.pick(
        '磁带播放进度',
        'Cassette playback progress',
        zhTw: '卡帶播放進度',
        ja: 'カセット再生位置',
      ),
      value: '${_fmt(pos)} / ${_fmt(duration)}',
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 2.5,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
          activeTrackColor: WalkmanColors.accent,
          inactiveTrackColor: WalkmanColors.engraveMuted.withValues(
            alpha: 0.42,
          ),
          thumbColor: WalkmanColors.chromeHi,
        ),
        child: Slider(
          value: duration > 0 ? pos / duration : 0.0,
          onChanged: duration > 0
              ? (v) => vm.onSeek((v * duration).round())
              : null,
        ),
      ),
    );
    final timeStyle = WalkmanColors.engravedCaps(
      color: WalkmanColors.engrave,
      fontSize: 8.5,
      letterSpacing: 0.8,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Row(
      children: [
        SizedBox(
          width: 42,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _fmt(pos),
              maxLines: 1,
              softWrap: false,
              style: timeStyle,
            ),
          ),
        ),
        Expanded(child: compact ? SizedBox(height: 24, child: slider) : slider),
        SizedBox(
          width: 42,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              _fmt(duration),
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.end,
              style: timeStyle.copyWith(color: WalkmanColors.engraveLight),
            ),
          ),
        ),
      ],
    );
  }
}
