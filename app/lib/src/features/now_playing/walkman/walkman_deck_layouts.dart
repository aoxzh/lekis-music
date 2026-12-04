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
    final maxTop = math.max(100.0, size.height - 160.0);
    final minTop = math.min(120.0, maxTop);
    final topHeight = hinge != null
        ? hinge.top.clamp(minTop, maxTop)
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
      child: LayoutBuilder(
        builder: (context, outer) {
          final compact = outer.maxHeight < 460;
          final pad = compact
              ? const EdgeInsets.fromLTRB(10, 6, 10, 6)
              : const EdgeInsets.fromLTRB(14, 10, 14, 14);
          return Padding(
            padding: pad,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 展开态或较宽直板横屏若处于歌词模式，左右并排显示避免竖向挤压溢出
                if (vm.showLyrics &&
                    (hasVerticalHinge ||
                        constraints.maxWidth >= 980 ||
                        (compact && constraints.maxWidth >= 740))) {
                  final gap = hasVerticalHinge
                      ? fold.hingeBounds!.width + 12
                      : (compact ? 10.0 : 16.0);
                  final maxLeft = math.max(
                    200.0,
                    constraints.maxWidth - gap - 180.0,
                  );
                  final minLeft = math.min(260.0, maxLeft);
                  final leftW = hasVerticalHinge
                      ? (fold.hingeBounds!.left - 14).clamp(minLeft, maxLeft)
                      : (constraints.maxWidth * (compact ? 0.62 : 0.60)).clamp(
                          minLeft,
                          maxLeft,
                        );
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
                            SizedBox(height: compact ? 6 : 10),
                            _NowPlayingFooterStrip(vm: vm, compact: compact),
                          ],
                        ),
                      ),
                      SizedBox(width: gap),
                      Expanded(
                        child: RecessedBezel(
                          borderRadius: compact ? 14 : 18,
                          padding: EdgeInsets.all(compact ? 8 : 14),
                          child: vm.lyricsBuilder(compact: compact),
                        ),
                      ),
                    ],
                  );
                }

                // 直板手机横屏（高度 < 460 dp）：卡座主体自适应占满剩余空间 + 紧凑单行底条，
                // 杜绝固定高度 clamp 越界或竖向溢出崩溃。
                if (compact) {
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1060),
                      child: Column(
                        children: [
                          Expanded(
                            child: vm.showLyrics
                                ? RecessedBezel(
                                    borderRadius: 14,
                                    padding: const EdgeInsets.all(10),
                                    child: vm.lyricsBuilder(compact: true),
                                  )
                                : _HorizontalDeckBand(
                                    vm: vm,
                                    includeTransportKeys: true,
                                  ),
                          ),
                          const SizedBox(height: 6),
                          _NowPlayingFooterStrip(vm: vm, compact: true),
                        ],
                      ),
                    ),
                  );
                }

                final maxDeck = math.max(180.0, constraints.maxHeight - 130.0);
                final minDeck = math.min(240.0, maxDeck);
                final deckHeight = math.min(
                  constraints.maxHeight * (vm.showLyrics ? 0.56 : 0.72),
                  420.0,
                ).clamp(minDeck, maxDeck);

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
          );
        },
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
    return LayoutBuilder(
      builder: (context, band) {
        final tight = band.maxHeight < 255;
        final narrow = band.maxWidth < 480;
        return EnamelBody(
          borderRadius: tight ? 16 : 22,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 左侧 75% 烤漆主仓
              Expanded(
                flex: 75,
                child: Padding(
                  padding: tight
                      ? const EdgeInsets.fromLTRB(10, 4, 10, 6)
                      : const EdgeInsets.fromLTRB(16, 10, 14, 12),
                  child: Column(
                    children: [
                      // 顶栏：关闭、STEREO、型号铭文、LEKIS 字标
                      Row(
                        children: [
                          IconButton(
                            key: const ValueKey('now-playing.top-bar.close'),
                            tooltip: l10n.pick('关闭', 'Close'),
                            visualDensity: VisualDensity.compact,
                            padding: tight ? EdgeInsets.zero : null,
                            constraints: tight
                                ? const BoxConstraints.tightFor(
                                    width: 30,
                                    height: 30,
                                  )
                                : null,
                            onPressed: vm.onClose,
                            color: const Color(0xFFF1F3F6),
                            icon: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: tight ? 20 : 24,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'STEREO',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontFamily: 'serif',
                              fontWeight: FontWeight.w900,
                              fontSize: tight ? 14 : 20,
                              letterSpacing: tight ? 1.2 : 1.8,
                              color: const Color(0xFFF1F3F6),
                            ),
                          ),
                          const Spacer(),
                          if (!narrow) ...[
                            Flexible(
                              child: Text(
                                'LM-W1 · HI-FI CASSETTE DECK',
                                textScaler: TextScaler.noScaling,
                                style: WalkmanColors.engravedCaps(
                                  color: WalkmanColors.onEnamel.withValues(
                                    alpha: 0.8,
                                  ),
                                  fontSize: tight ? 7 : 8,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            SizedBox(width: tight ? 8 : 12),
                          ],
                          WalkmanWordmark(fontSize: tight ? 16 : 22),
                        ],
                      ),
                      SizedBox(height: tight ? 3 : 8),
                      // 中部核心：双独立 L/R VU 表 + 3 位里程表计数器 | 磁带窗 | 弹仓
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final maxGauge = math.max(
                              84.0,
                              math.min(180.0, c.maxWidth * 0.36),
                            );
                            final minGauge = math.min(124.0, maxGauge);
                            final gaugeW = (c.maxWidth * 0.30).clamp(
                              minGauge,
                              maxGauge,
                            );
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
                                          borderRadius: tight ? 8 : 10,
                                          padding: EdgeInsets.all(
                                            tight ? 3 : 5,
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Expanded(
                                                child: WalkmanVuMeter(
                                                  controller: vm.vu,
                                                  backlit:
                                                      vm.transport.isMoving,
                                                  channel: 0,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: WalkmanVuMeter(
                                                  controller: vm.vu,
                                                  backlit:
                                                      vm.transport.isMoving,
                                                  channel: 1,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      SizedBox(height: tight ? 3 : 6),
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
                                                digitWidth: tight ? 11 : 14,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            WalkmanMiniButton(
                                              caption: 'RESET',
                                              diameter: tight ? 16 : 20,
                                              captionColor:
                                                  WalkmanColors.onEnamel,
                                              onPress: vm.reels.resetCounter,
                                              keySounds: vm.keySounds,
                                              haptics: vm.haptics,
                                            ),
                                            const SizedBox(width: 6),
                                            WalkmanStatusLed(
                                              transport: vm.transport,
                                              captionColor:
                                                  WalkmanColors.onEnamel,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: tight ? 8 : 14),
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
                                SizedBox(width: tight ? 4 : 8),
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
                        SizedBox(height: tight ? 4 : 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            WalkmanMiniButton(
                              caption: 'AMS',
                              symbol: WalkmanKeySymbol.prev,
                              diameter: tight ? 22 : 28,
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
                                keyHeight: tight ? 34 : 52,
                              ),
                            ),
                            const SizedBox(width: 8),
                            WalkmanMiniButton(
                              caption: 'AMS',
                              symbol: WalkmanKeySymbol.next,
                              diameter: tight ? 22 : 28,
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
                  padding: EdgeInsets.all(tight ? 4 : 6),
                  child: BrushedChassis(
                    borderRadius: tight ? 12 : 16,
                    padding: EdgeInsets.symmetric(
                      horizontal: tight ? 6 : 10,
                      vertical: tight ? 6 : 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, col) {
                              final showDeco = col.maxHeight >= 190;
                              return Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (showDeco) ...[
                                    const MicGrille(height: 22),
                                    Text(
                                      'MIC',
                                      textScaler: TextScaler.noScaling,
                                      style: WalkmanColors.engravedCaps(
                                        fontSize: 6.5,
                                      ),
                                    ),
                                    const Spacer(),
                                  ],
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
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
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (showDeco) ...[
                                    const Spacer(),
                                    const PhonesJack(size: 16),
                                    Text(
                                      'PHONES',
                                      textScaler: TextScaler.noScaling,
                                      style: WalkmanColors.engravedCaps(
                                        fontSize: 6,
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                'VOLUME',
                                textScaler: TextScaler.noScaling,
                                style: WalkmanColors.engravedCaps(
                                  fontSize: 6.5,
                                ),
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
      },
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
  const _NowPlayingFooterStrip({required this.vm, this.compact = false});

  final WalkmanViewModel vm;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (compact) {
      const compactBtn = BoxConstraints.tightFor(width: 30, height: 30);
      final titleLine = vm.artist.isEmpty
          ? (vm.title.isEmpty ? 'NO TAPE' : vm.title)
          : '${vm.title} · ${vm.artist}';
      return RecessedBezel(
        borderRadius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: LayoutBuilder(
          builder: (context, c) {
            final showTitle = c.maxWidth >= 460;
            return Row(
              children: [
                if (showTitle) ...[
                  Flexible(
                    flex: 3,
                    child: Text(
                      titleLine,
                      style: const TextStyle(
                        color: Color(0xFFF3EFE6),
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  flex: 5,
                  child: _WalkmanScrubBar(
                    vm: vm,
                    onEnamel: true,
                    compact: true,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: l10n.lyrics,
                  padding: EdgeInsets.zero,
                  constraints: compactBtn,
                  onPressed: vm.onToggleLyrics,
                  color: vm.showLyrics
                      ? WalkmanColors.accent
                      : const Color(0xFFD6D3CD),
                  icon: Icon(
                    vm.showLyrics
                        ? Icons.lyrics_rounded
                        : Icons.lyrics_outlined,
                    size: 18,
                  ),
                ),
                IconButton(
                  tooltip: l10n.queue,
                  padding: EdgeInsets.zero,
                  constraints: compactBtn,
                  onPressed: vm.onOpenQueue,
                  color: const Color(0xFFD6D3CD),
                  icon: const Icon(Icons.queue_music_rounded, size: 18),
                ),
                IconButton(
                  key: const ValueKey('walkman.exit'),
                  tooltip: l10n.pick('返回常规播放页', 'Back to standard player'),
                  padding: EdgeInsets.zero,
                  constraints: compactBtn,
                  onPressed: vm.onExitWalkman,
                  color: const Color(0xFFD6D3CD),
                  icon: const Icon(Icons.album_outlined, size: 18),
                ),
              ],
            );
          },
        ),
      );
    }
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
  const _WalkmanScrubBar({
    required this.vm,
    required this.onEnamel,
    this.compact = false,
  });

  final WalkmanViewModel vm;
  final bool onEnamel;
  final bool compact;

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
    final slider = SliderTheme(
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
    );
    return Row(
      children: [
        Text(
          _fmt(pos),
          style: WalkmanColors.engravedCaps(color: textColor, fontSize: 9),
        ),
        Expanded(
          child: compact ? SizedBox(height: 28, child: slider) : slider,
        ),
        Text(
          _fmt(duration),
          style: WalkmanColors.engravedCaps(color: textColor, fontSize: 9),
        ),
      ],
    );
  }
}
