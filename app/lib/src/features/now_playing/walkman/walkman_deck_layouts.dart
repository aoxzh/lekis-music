part of 'walkman_postures.dart';

/// 形态 2：折叠屏悬停模式（水平折痕 Flex Mode）。
///
/// 上半屏（折痕之上）：横置卡座主机（双 VU 表 + 计数器 + 磁带窗 + 弹仓）；
/// 下半屏（折痕之下）：锁止式琴键排 + 进度与曲目 + 歌词/队列切换，严格避开折痕区。
class TabletopWalkmanLayout extends StatelessWidget {
  const TabletopWalkmanLayout({
    super.key,
    required this.vm,
    required this.fold,
  });

  final WalkmanViewModel vm;
  final FoldInfo fold;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final hinge = fold.hingeBounds;
    final topHeight = hinge != null
        ? hinge.top.clamp(120.0, size.height - 160.0)
        : size.height * 0.5;
    final hingeGap = hinge != null ? hinge.height.clamp(0.0, 64.0) : 0.0;

    return Column(
      key: const ValueKey('walkman.posture.tabletop'),
      children: [
        // 折痕上半屏：纯视觉卡座主机（抬头观影式展示双 VU 指针与旋转磁带）
        SizedBox(
          height: topHeight,
          width: double.infinity,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: _HorizontalDeckBand(
                vm: vm,
                includeTransportKeys: false,
              ),
            ),
          ),
        ),
        SizedBox(height: hingeGap),
        // 折痕下半屏：桌面操控台（机械琴键 + 曲目进度 + 可切换歌词/队列）
        Expanded(
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: BrushedChassis(
                borderRadius: 18,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            vm.displayLabel,
                            style: WalkmanColors.engravedCaps(
                              color: WalkmanColors.engrave,
                              fontSize: 10,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        WalkmanMiniButton(
                          caption: 'LYRICS',
                          icon: Icons.lyrics_outlined,
                          diameter: 28,
                          active: vm.showLyrics,
                          onPress: vm.onToggleLyrics,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                        const SizedBox(width: 8),
                        WalkmanMiniButton(
                          caption: 'QUEUE',
                          icon: Icons.queue_music_rounded,
                          diameter: 28,
                          onPress: vm.onOpenQueue,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                        const SizedBox(width: 8),
                        WalkmanMiniButton(
                          key: const ValueKey('walkman.exit'),
                          caption: 'STD',
                          icon: Icons.album_outlined,
                          diameter: 28,
                          onPress: vm.onExitWalkman,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _WalkmanScrubBar(vm: vm, onEnamel: false),
                    const SizedBox(height: 8),
                    if (vm.showLyrics)
                      Expanded(
                        child: RecessedBezel(
                          borderRadius: 12,
                          padding: const EdgeInsets.all(8),
                          child: vm.lyricsBuilder(compact: true),
                        ),
                      )
                    else
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final keyH = (c.maxHeight - 28).clamp(30.0, 56.0);
                            return Center(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  WalkmanMiniButton(
                                    caption: 'AMS',
                                    symbol: WalkmanKeySymbol.prev,
                                    diameter: 30,
                                    onPress: vm.onPrevious,
                                    keySounds: vm.keySounds,
                                    haptics: vm.haptics,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: WalkmanTransportKeys(
                                      transport: vm.transport,
                                      onStop: vm.onStop,
                                      onRewind: vm.onRewind,
                                      onPlay: vm.onPlay,
                                      onFastForward: vm.onFastForward,
                                      onPause: vm.onPause,
                                      keySounds: vm.keySounds,
                                      haptics: vm.haptics,
                                      keyHeight: keyH,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  WalkmanMiniButton(
                                    caption: 'AMS',
                                    symbol: WalkmanKeySymbol.next,
                                    diameter: 30,
                                    enabled: vm.canGoNext,
                                    onPress: vm.onNext,
                                    keySounds: vm.keySounds,
                                    haptics: vm.haptics,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 形态 3：展开态折叠屏（含竖向书本折痕）/ 平板 / 桌面宽屏横置立体声卡座。
class UnfoldedWalkmanLayout extends StatelessWidget {
  const UnfoldedWalkmanLayout({
    super.key,
    required this.vm,
    required this.fold,
  });

  final WalkmanViewModel vm;
  final FoldInfo fold;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hasVerticalHinge =
        fold.hasHinge && fold.hingeAxis == Axis.vertical && fold.hingeBounds != null;

    return SafeArea(
      key: const ValueKey('walkman.posture.unfolded'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final deckHeight = math.min(
              constraints.maxHeight * (vm.showLyrics ? 0.56 : 0.72),
              420.0,
            ).clamp(240.0, constraints.maxHeight - 108.0);

            // 展开态若处于歌词模式且存在竖向折痕或超宽屏，左右避开折痕并排显示
            if (vm.showLyrics &&
                (hasVerticalHinge || constraints.maxWidth >= 980)) {
              final leftW = hasVerticalHinge
                  ? (fold.hingeBounds!.left - 14).clamp(
                      360.0,
                      constraints.maxWidth - 280.0,
                    )
                  : constraints.maxWidth * 0.60;
              final gap = hasVerticalHinge ? fold.hingeBounds!.width + 12 : 16.0;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: leftW,
                    child: Column(
                      children: [
                        Expanded(
                          child: _HorizontalDeckBand(
                            vm: vm,
                            includeTransportKeys: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _NowPlayingFooterStrip(vm: vm),
                      ],
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    child: RecessedBezel(
                      borderRadius: 18,
                      padding: const EdgeInsets.all(14),
                      child: vm.lyricsBuilder(compact: false),
                    ),
                  ),
                ],
              );
            }

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1060),
                child: Column(
                  children: [
                    SizedBox(
                      height: deckHeight,
                      width: double.infinity,
                      child: _HorizontalDeckBand(
                        vm: vm,
                        includeTransportKeys: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _NowPlayingFooterStrip(vm: vm),
                    if (vm.showLyrics) ...[
                      const SizedBox(height: 10),
                      Expanded(
                        child: RecessedBezel(
                          borderRadius: 16,
                          padding: const EdgeInsets.all(12),
                          child: vm.lyricsBuilder(compact: true),
                        ),
                      ),
                    ] else
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Text(
                            l10n.pick(
                              '点击 EJECT 或右侧队列查看磁带仓 · 旋转/折叠设备自动切换卡座形态',
                              'Tap EJECT for queue · Fold or half-open for Cover & Tabletop deck modes',
                            ),
                            style: WalkmanColors.engravedCaps(
                              color: Colors.white.withValues(alpha: 0.42),
                              fontSize: 10,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 横置立体声卡座主体（蓝色烤漆主舱 + 右侧拉丝银端盖）。
class _HorizontalDeckBand extends StatelessWidget {
  const _HorizontalDeckBand({
    required this.vm,
    required this.includeTransportKeys,
  });

  final WalkmanViewModel vm;
  final bool includeTransportKeys;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return EnamelBody(
      borderRadius: 22,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 左侧 75% 蓝色烤漆主仓
          Expanded(
            flex: 75,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 14, 12),
              child: Column(
                children: [
                  // 顶栏：关闭、STEREO、型号铭文、LEKIS 字标
                  Row(
                    children: [
                      IconButton(
                        key: const ValueKey('now-playing.top-bar.close'),
                        tooltip: l10n.pick('关闭', 'Close'),
                        visualDensity: VisualDensity.compact,
                        onPressed: vm.onClose,
                        color: const Color(0xFFF1F3F6),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        'STEREO',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w900,
                          fontSize: 20,
                          letterSpacing: 1.8,
                          color: Color(0xFFF1F3F6),
                        ),
                      ),
                      const Spacer(),
                      Flexible(
                        child: Text(
                          'LM-W1 · HI-FI CASSETTE DECK',
                          textScaler: TextScaler.noScaling,
                          style: WalkmanColors.engravedCaps(
                            color: WalkmanColors.onEnamel.withValues(alpha: 0.8),
                            fontSize: 8,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const WalkmanWordmark(fontSize: 22),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // 中部核心：双独立 L/R VU 表 + 3 位里程表计数器 | 磁带窗 | 弹仓
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final gaugeW = (c.maxWidth * 0.30).clamp(124.0, 180.0);
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: gaugeW,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: RecessedBezel(
                                      borderRadius: 10,
                                      padding: const EdgeInsets.all(5),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: WalkmanVuMeter(
                                              controller: vm.vu,
                                              backlit: vm.transport.isMoving,
                                              channel: 0,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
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
                                  const SizedBox(height: 6),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        RecessedBezel(
                                          borderRadius: 6,
                                          padding: const EdgeInsets.all(3),
                                          child: WalkmanTapeCounter(
                                            reels: vm.reels,
                                            digitWidth: 14,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        WalkmanMiniButton(
                                          caption: 'RESET',
                                          diameter: 20,
                                          captionColor: WalkmanColors.onEnamel,
                                          onPress: vm.reels.resetCounter,
                                          keySounds: vm.keySounds,
                                          haptics: vm.haptics,
                                        ),
                                        const SizedBox(width: 6),
                                        WalkmanStatusLed(
                                          transport: vm.transport,
                                          captionColor: WalkmanColors.onEnamel,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Center(
                                child: WalkmanTapeWindow(
                                  reels: vm.reels,
                                  title: vm.title,
                                  artist: vm.artist,
                                  shellColor: vm.shellColor,
                                  accentColor: vm.accentColor,
                                  coverImage: vm.coverImage,
                                  insertProgress: vm.insertProgress,
                                  popProgress: vm.popProgress,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            EjectArrowButton(
                              onTap: vm.onOpenQueue,
                              tooltip: l10n.queue,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (includeTransportKeys) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        WalkmanMiniButton(
                          caption: 'AMS',
                          symbol: WalkmanKeySymbol.prev,
                          diameter: 28,
                          captionColor: WalkmanColors.onEnamel,
                          onPress: vm.onPrevious,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: WalkmanTransportKeys(
                            transport: vm.transport,
                            onStop: vm.onStop,
                            onRewind: vm.onRewind,
                            onPlay: vm.onPlay,
                            onFastForward: vm.onFastForward,
                            onPause: vm.onPause,
                            keySounds: vm.keySounds,
                            haptics: vm.haptics,
                            keyHeight: 52,
                          ),
                        ),
                        const SizedBox(width: 8),
                        WalkmanMiniButton(
                          caption: 'AMS',
                          symbol: WalkmanKeySymbol.next,
                          diameter: 28,
                          enabled: vm.canGoNext,
                          captionColor: WalkmanColors.onEnamel,
                          onPress: vm.onNext,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          // 右侧 25% 拉丝银端盖：MIC、CLICK/HAPTIC 拨动开关、音量推子、PHONES
          Expanded(
            flex: 25,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: BrushedChassis(
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          const MicGrille(height: 22),
                          Text(
                            'MIC',
                            textScaler: TextScaler.noScaling,
                            style: WalkmanColors.engravedCaps(fontSize: 6.5),
                          ),
                          const Spacer(),
                          WalkmanSlideSwitch(
                            value: vm.keySounds,
                            onChanged: vm.onKeySoundsChanged,
                            label: 'CLICK',
                            haptics: vm.haptics,
                          ),
                          const SizedBox(height: 6),
                          WalkmanSlideSwitch(
                            value: vm.haptics,
                            onChanged: vm.onHapticsChanged,
                            label: 'HAPTIC',
                            haptics: vm.haptics,
                          ),
                          const Spacer(),
                          const PhonesJack(size: 16),
                          Text(
                            'PHONES',
                            textScaler: TextScaler.noScaling,
                            style: WalkmanColors.engravedCaps(fontSize: 6),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            'VOLUME',
                            textScaler: TextScaler.noScaling,
                            style: WalkmanColors.engravedCaps(fontSize: 6.5),
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: WalkmanVolumeSlider(
                              value: vm.volume,
                              onChanged: vm.onVolumeChanged,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 紧凑仪表条（用于 Cover 竖屏形态：双针立体声 VU 表 + 3 位里程表 + 复位）。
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
            child: RecessedBezel(
              borderRadius: 8,
              padding: const EdgeInsets.all(4),
              child: WalkmanVuMeter(
                controller: vm.vu,
                backlit: vm.transport.isMoving,
              ),
            ),
          ),
          const SizedBox(width: 8),
          RecessedBezel(
            borderRadius: 8,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                WalkmanTapeCounter(reels: vm.reels, digitWidth: 14),
                const SizedBox(width: 6),
                WalkmanMiniButton(
                  caption: 'RST',
                  diameter: 18,
                  captionColor: WalkmanColors.onEnamel,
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

/// 展开态底部曲目信息与快捷功能条（歌词 / 队列 / 样式切换 / 进度拖动）。
class _NowPlayingFooterStrip extends StatelessWidget {
  const _NowPlayingFooterStrip({required this.vm});

  final WalkmanViewModel vm;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return RecessedBezel(
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vm.title.isEmpty ? 'NO TAPE' : vm.title,
                      style: const TextStyle(
                        color: Color(0xFFF3EFE6),
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (vm.artist.isNotEmpty)
                      Text(
                        vm.artist,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.lyrics,
                onPressed: vm.onToggleLyrics,
                color: vm.showLyrics
                    ? WalkmanColors.accent
                    : const Color(0xFFD6D3CD),
                icon: Icon(
                  vm.showLyrics ? Icons.lyrics_rounded : Icons.lyrics_outlined,
                ),
              ),
              IconButton(
                tooltip: l10n.queue,
                onPressed: vm.onOpenQueue,
                color: const Color(0xFFD6D3CD),
                icon: const Icon(Icons.queue_music_rounded),
              ),
              IconButton(
                key: const ValueKey('walkman.exit'),
                tooltip: l10n.pick('返回常规播放页', 'Back to standard player'),
                onPressed: vm.onExitWalkman,
                color: const Color(0xFFD6D3CD),
                icon: const Icon(Icons.album_outlined),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _WalkmanScrubBar(vm: vm, onEnamel: true),
        ],
      ),
    );
  }
}

class _WalkmanScrubBar extends StatelessWidget {
  const _WalkmanScrubBar({required this.vm, required this.onEnamel});

  final WalkmanViewModel vm;
  final bool onEnamel;

  String _fmt(int ms) {
    final total = (ms / 1000).floor().clamp(0, 359999);
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final duration = vm.durationMs;
    final pos = duration > 0 ? vm.positionMs.clamp(0, duration) : 0;
    final textColor = onEnamel
        ? WalkmanColors.onEnamel.withValues(alpha: 0.85)
        : WalkmanColors.engrave;
    return Row(
      children: [
        Text(
          _fmt(pos),
          style: WalkmanColors.engravedCaps(color: textColor, fontSize: 9),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              activeTrackColor: WalkmanColors.accent,
              inactiveTrackColor: textColor.withValues(alpha: 0.28),
              thumbColor: const Color(0xFFF3EFE6),
            ),
            child: Slider(
              value: duration > 0 ? pos / duration : 0.0,
              onChanged: duration > 0
                  ? (v) => vm.onSeek((v * duration).round())
                  : null,
            ),
          ),
        ),
        Text(
          _fmt(duration),
          style: WalkmanColors.engravedCaps(color: textColor, fontSize: 9),
        ),
      ],
    );
  }
}
