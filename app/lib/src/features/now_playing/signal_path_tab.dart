part of 'signal_path_credits_sheet.dart';

class _SignalPathTab extends StatelessWidget {
  const _SignalPathTab({required this.signalPath});

  final SignalPathDto? signalPath;

  static Color _bitPerfectColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF34D399)
      : const Color(0xFF047857);

  static Color _resampledColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFFBBF24)
      : const Color(0xFFB45309);

  @override
  Widget build(BuildContext context) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final sp = signalPath;

    if (sp == null || (_clean(sp.sourceCodec) == null && !sp.isDop)) {
      return Center(
        key: const ValueKey('signal-path.idle'),
        child: Padding(
          padding: const EdgeInsets.all(LekisSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.graphic_eq_rounded,
                size: 40,
                color: colors.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: LekisSpacing.md),
              Text(
                arb.signalPathIdle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final bitPerfectColor = _bitPerfectColor(context);
    final resampledColor = _resampledColor(context);
    final dsd = isDsdSignalPath(sp);
    final codecLabel = formatSignalCodecLabel(sp);
    final dopBadge = formatDopBadgeLabel(sp, dopLabel: arb.signalPathDop);
    final resampled = isSignalPathResampled(sp);
    final lossless = _isLossless(sp);
    final exclusive = sp.isBitPerfect || sp.outputMode == 'exclusive';

    final ({String label, Color color, IconData icon}) status = sp.isBitPerfect
        ? (
            label: arb.signalPathBitPerfect,
            color: bitPerfectColor,
            icon: Icons.verified_rounded,
          )
        : resampled
        ? (
            label: arb.signalPathResampled,
            color: resampledColor,
            icon: Icons.sync_alt_rounded,
          )
        : lossless
        ? (
            label: arb.signalPathLossless,
            color: colors.accent,
            icon: Icons.high_quality_rounded,
          )
        : (
            label: codecLabel.isNotEmpty
                ? codecLabel
                : (sp.sourceCodec ?? '').trim(),
            color: colors.onSurfaceVariant,
            icon: Icons.audiotrack_rounded,
          );

    final sourceSpecs = <String>[
      if (codecLabel.isNotEmpty) codecLabel,
      if (sp.sourceBitsPerSample != null) '${sp.sourceBitsPerSample}-bit',
      if (sp.sourceSampleRate != null)
        formatAudioSampleRate(sp.sourceSampleRate!),
      if (sp.sourceChannels != null) formatAudioChannels(sp.sourceChannels!),
      if (sp.sourceBitrateKbps != null && sp.sourceBitrateKbps! > 0)
        '${sp.sourceBitrateKbps} kbps',
    ];

    final decoderDetail = sp.isDop
        ? <String>[
            '$codecLabel · DSD over PCM',
            if (sp.outputSampleRate != null)
              formatAudioSampleRate(sp.outputSampleRate!),
          ].join(' · ')
        : dsd
        ? <String>[
            '$codecLabel → PCM 32-bit float',
            if (sp.outputSampleRate != null)
              formatAudioSampleRate(sp.outputSampleRate!),
          ].join(' · ')
        : <String>[
            sp.isBitPerfect && sp.sourceBitsPerSample != null
                ? 'PCM ${sp.sourceBitsPerSample}-bit'
                : 'PCM 32-bit float',
            if (sp.sourceSampleRate != null)
              formatAudioSampleRate(sp.sourceSampleRate!),
          ].join(' · ');

    final activeDspLabels = sp.isBitPerfect
        ? const <String>[]
        : _collectActiveDspLabels(sp, arb);

    final deviceName =
        _clean(sp.outputDevice) ?? arb.signalPathSystemDefaultDevice;
    final outputParts = <String>[
      if (_clean(sp.outputBackend) != null) sp.outputBackend.trim(),
      deviceName,
      if (sp.outputSampleRate != null)
        sp.isDop
            ? '${formatAudioSampleRate(sp.outputSampleRate!)} (${arb.signalPathDop})'
            : formatAudioSampleRate(sp.outputSampleRate!),
    ];

    final nodes = <_SignalNodeData>[
      _SignalNodeData(
        key: const ValueKey('signal-path.node.source'),
        title: arb.signalPathSource,
        subtitle: sourceSpecs.join(' · '),
        badge: dsd ? codecLabel : null,
        badgeColor: dsd ? colors.moon : null,
        dotColor: status.color,
      ),
      _SignalNodeData(
        key: const ValueKey('signal-path.node.decoder'),
        title: arb.signalPathDecoder,
        subtitle: decoderDetail,
        badge: sp.isDop
            ? dopBadge
            : (dsd ? '$codecLabel · PCM' : null),
        badgeColor: sp.isDop
            ? bitPerfectColor
            : (dsd ? colors.accent : null),
        dotColor: sp.isDop ? bitPerfectColor : status.color,
      ),
      if (resampled)
        _SignalNodeData(
          key: const ValueKey('signal-path.node.resampler'),
          title: arb.signalPathResampled,
          subtitle: _formatResampleArrow(
            sp.sourceSampleRate,
            sp.outputSampleRate,
          ),
          badge: arb.signalPathActive,
          badgeColor: resampledColor,
          dotColor: resampledColor,
        ),
      _SignalNodeData(
        key: const ValueKey('signal-path.node.dsp'),
        title: arb.signalPathDspProcessing,
        subtitle: activeDspLabels.isEmpty ? arb.signalPathBypassed : null,
        badge: activeDspLabels.isEmpty
            ? arb.signalPathBypassed
            : arb.signalPathActive,
        badgeColor: activeDspLabels.isEmpty
            ? (sp.isBitPerfect ? bitPerfectColor : colors.onSurfaceVariant)
            : colors.accent,
        dotColor: activeDspLabels.isEmpty
            ? (sp.isBitPerfect ? bitPerfectColor : colors.onSurfaceVariant)
            : colors.accent,
        chips: activeDspLabels,
      ),
      _SignalNodeData(
        key: const ValueKey('signal-path.node.output'),
        title: arb.signalPathOutput,
        subtitle: outputParts.join(' · '),
        badge: exclusive ? arb.signalPathExclusive : arb.signalPathShared,
        badgeColor: exclusive ? bitPerfectColor : colors.onSurfaceVariant,
        dotColor: exclusive ? bitPerfectColor : status.color,
      ),
    ];

    final bannerHeadline = sp.isDop
        ? [
            dopBadge,
            if (sp.sourceSampleRate != null)
              formatAudioSampleRate(sp.sourceSampleRate!),
            if (_clean(sp.outputBackend) != null) sp.outputBackend.trim(),
          ].join(' → ')
        : [
            sourceSpecs.take(3).join(' · '),
            if (_clean(sp.outputBackend) != null) sp.outputBackend.trim(),
          ].where((s) => s.isNotEmpty).join(' → ');

    return ListView(
      key: const ValueKey('signal-path.list'),
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.md,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      children: [
        _StatusBanner(
          key: const ValueKey('signal-path.status-badge'),
          label: status.label,
          icon: status.icon,
          color: status.color,
          secondaryBadge: sp.isDop
              ? dopBadge
              : (dsd ? codecLabel : null),
          secondaryBadgeColor: sp.isDop ? colors.moon : colors.accent,
          summary: bannerHeadline,
        ),
        const SizedBox(height: LekisSpacing.md),
        _AudioPropertiesCard(
          key: const ValueKey('signal-path.properties-card'),
          signalPath: sp,
          codecLabel: codecLabel,
          dopBadge: dopBadge,
          resampled: resampled,
          exclusive: exclusive,
          activeDspCount: activeDspLabels.length,
          bitPerfectColor: bitPerfectColor,
          resampledColor: resampledColor,
        ),
        const SizedBox(height: LekisSpacing.lg),
        for (var i = 0; i < nodes.length; i++)
          _SignalChainNode(
            data: nodes[i],
            isFirst: i == 0,
            isLast: i == nodes.length - 1,
          ),
      ],
    );
  }

  static bool _isLossless(SignalPathDto sp) {
    if (sp.sourceBitsPerSample != null) return true;
    final codec = (sp.sourceCodec ?? '').trim().toUpperCase();
    return codec == 'FLAC' ||
        codec == 'ALAC' ||
        codec == 'WAV' ||
        codec == 'PCM' ||
        codec == 'AIFF' ||
        codec == 'APE' ||
        codec == 'WAVPACK' ||
        codec == 'WV' ||
        codec.startsWith('DSD');
  }

  static List<String> _collectActiveDspLabels(
    SignalPathDto sp,
    AppLocalizations arb,
  ) {
    final items = <String>[];
    if (sp.replaygainDb != null) {
      items.add('${arb.signalPathReplayGain} (${_formatDb(sp.replaygainDb!)})');
    }
    if (sp.geqActive) {
      items.add(arb.signalPathGraphicEq);
    }
    if (sp.peqActive) {
      items.add(arb.signalPathParametricEq(sp.peqBandCount));
    }
    if (sp.crossfeedActive) {
      items.add(arb.signalPathCrossfeed);
    }
    if (sp.vocalReduction > VocalReductionNotifier.activeThreshold) {
      final pct = (sp.vocalReduction.clamp(0.0, 1.0) * 100).round();
      items.add('${arb.nowPlayingSingMode} ($pct%)');
    }
    if (sp.balance.abs() > 0.001) {
      items.add('${arb.signalPathBalance} (${_formatBalance(sp.balance)})');
    }
    if ((sp.tempoSpeed - 1.0).abs() > 0.001 || sp.pitchSemitones.abs() > 0.01) {
      items.add(
        '${arb.signalPathTempoPitch} (${_formatTempoPitch(sp.tempoSpeed, sp.pitchSemitones)})',
      );
    }
    if (sp.skipSilence) {
      items.add(arb.signalPathSkipSilence);
    }
    if (sp.limiterActive) {
      items.add(arb.signalPathLimiter);
    }
    return items;
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.summary,
    this.secondaryBadge,
    this.secondaryBadgeColor,
  });

  final String label;
  final IconData icon;
  final Color color;
  final String summary;
  final String? secondaryBadge;
  final Color? secondaryBadgeColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.md,
        vertical: LekisSpacing.md,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.16),
            color.withValues(alpha: 0.07),
          ],
        ),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.28)),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: LekisSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: LekisSpacing.sm,
                  runSpacing: LekisSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (secondaryBadge != null && secondaryBadge!.isNotEmpty)
                      _MiniStatusPill(
                        label: secondaryBadge!,
                        color: secondaryBadgeColor ?? color,
                        filled: true,
                      ),
                  ],
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: LekisSpacing.xxs),
                  Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Foobar2000-inspired DAC-verifiable audio stream properties grid.
///
/// Surfaces source & output stream specs in crisp tabular figures so
/// audiophiles can cross-check sample rate, bit depth, DSD/DoP transport,
/// resampling, and bit-perfect status directly against their DAC display.
class _AudioPropertiesCard extends StatelessWidget {
  const _AudioPropertiesCard({
    super.key,
    required this.signalPath,
    required this.codecLabel,
    required this.dopBadge,
    required this.resampled,
    required this.exclusive,
    required this.activeDspCount,
    required this.bitPerfectColor,
    required this.resampledColor,
  });

  final SignalPathDto signalPath;
  final String codecLabel;
  final String dopBadge;
  final bool resampled;
  final bool exclusive;
  final int activeDspCount;
  final Color bitPerfectColor;
  final Color resampledColor;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arb = l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final sp = signalPath;

    final outputRateText = sp.outputSampleRate == null
        ? '—'
        : sp.isDop
        ? '${formatAudioSampleRate(sp.outputSampleRate!)} (${arb.signalPathDop})'
        : formatAudioSampleRate(sp.outputSampleRate!);

    final dspText = sp.isBitPerfect
        ? arb.signalPathBypassed
        : resampled && activeDspCount > 0
        ? '${arb.signalPathResampled} · $activeDspCount DSP'
        : resampled
        ? arb.signalPathResampled
        : activeDspCount > 0
        ? '${arb.signalPathActive} ($activeDspCount)'
        : arb.signalPathBypassed;

    final dspTone = sp.isBitPerfect
        ? bitPerfectColor
        : resampled
        ? resampledColor
        : activeDspCount > 0
        ? colors.accent
        : colors.onSurfaceVariant;

    final modePrefix = exclusive
        ? arb.signalPathExclusive
        : arb.signalPathShared;
    final modeText = sp.isDop
        ? '$modePrefix · $dopBadge'
        : sp.isBitPerfect
        ? '$modePrefix · ${arb.signalPathBitPerfect}'
        : _clean(sp.outputBackend) != null
        ? '$modePrefix · ${sp.outputBackend.trim()}'
        : modePrefix;

    final modeTone = sp.isBitPerfect
        ? bitPerfectColor
        : exclusive
        ? colors.accent
        : colors.onSurfaceVariant;

    final items = <({Key key, String label, String value, Color? tone})>[
      (
        key: const ValueKey('signal-path.prop.codec'),
        label: l10n.pick('音源编码', 'Source Codec', zhTw: '音源編碼', ja: 'ソースコーデック'),
        value: sp.isDop
            ? dopBadge
            : (codecLabel.isNotEmpty ? codecLabel : '—'),
        tone: isDsdSignalPath(sp) ? colors.moon : null,
      ),
      (
        key: const ValueKey('signal-path.prop.sample-rate'),
        label: l10n.pick('音源采样率', 'Sample Rate', zhTw: '音源取樣率', ja: 'サンプルレート'),
        value: sp.sourceSampleRate != null
            ? formatAudioSampleRate(sp.sourceSampleRate!)
            : '—',
        tone: null,
      ),
      (
        key: const ValueKey('signal-path.prop.bit-depth'),
        label: l10n.pick('位深', 'Bit Depth', zhTw: '位元深度', ja: 'ビット深度'),
        value: sp.sourceBitsPerSample != null
            ? '${sp.sourceBitsPerSample}-bit'
            : '—',
        tone: null,
      ),
      (
        key: const ValueKey('signal-path.prop.channels'),
        label: l10n.pick('声道', 'Channels', zhTw: '聲道', ja: 'チャンネル'),
        value: sp.sourceChannels != null
            ? formatAudioChannels(sp.sourceChannels!)
            : '—',
        tone: null,
      ),
      if (sp.sourceBitrateKbps != null && sp.sourceBitrateKbps! > 0)
        (
          key: const ValueKey('signal-path.prop.bitrate'),
          label: l10n.pick('码率', 'Bitrate', zhTw: '位元率', ja: 'ビットレート'),
          value: '${sp.sourceBitrateKbps} kbps',
          tone: null,
        ),
      (
        key: const ValueKey('signal-path.prop.output-rate'),
        label: l10n.pick('输出采样率', 'Output Rate', zhTw: '輸出取樣率', ja: '出力レート'),
        value: outputRateText,
        tone: sp.isBitPerfect
            ? bitPerfectColor
            : resampled
            ? resampledColor
            : null,
      ),
      (
        key: const ValueKey('signal-path.prop.dsp'),
        label: l10n.pick('DSP / 重采样', 'DSP / Resample', zhTw: 'DSP / 重取樣', ja: 'DSP / リサンプル'),
        value: dspText,
        tone: dspTone,
      ),
      (
        key: const ValueKey('signal-path.prop.output-mode'),
        label: l10n.pick('输出模式', 'Output Mode', zhTw: '輸出模式', ja: '出力モード'),
        value: modeText,
        tone: modeTone,
      ),
    ];

    final surface = context.lekisSurface;
    return Container(
      padding: const EdgeInsets.all(LekisSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceVariant.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(
          color: surface.onMedia
              ? surface.panelBorder
              : colors.outline.withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.tune_rounded,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: LekisSpacing.xs),
              Expanded(
                child: Text(
                  l10n.pick(
                    '音频流属性（DAC 核对）',
                    'Audio Properties (DAC Verify)',
                    zhTw: '音訊串流屬性（DAC 核對）',
                    ja: 'オーディオ属性（DAC 確認用）',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: LekisSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale =
                  MediaQuery.textScalerOf(context).scale(12) / 12.0;
              final twoCols = constraints.maxWidth >= 280 && textScale < 1.75;
              const gap = LekisSpacing.sm;
              final cellWidth = twoCols
                  ? (constraints.maxWidth - gap) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: gap,
                runSpacing: LekisSpacing.sm,
                children: [
                  for (final item in items)
                    SizedBox(
                      key: item.key,
                      width: cellWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            item.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: item.tone ?? theme.colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                              fontFeatures: LekisText.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SignalNodeData {
  const _SignalNodeData({
    this.key,
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeColor,
    required this.dotColor,
    this.chips = const [],
  });

  final Key? key;
  final String title;
  final String? subtitle;
  final String? badge;
  final Color? badgeColor;
  final Color dotColor;
  final List<String> chips;
}

class _SignalChainNode extends StatelessWidget {
  const _SignalChainNode({
    required this.data,
    required this.isFirst,
    required this.isLast,
  });

  final _SignalNodeData data;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final lineColor = colors.outline.withValues(alpha: 0.65);

    return IntrinsicHeight(
      key: data.key,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 2,
                  height: 6,
                  color: isFirst ? Colors.transparent : lineColor,
                ),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: data.dotColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: data.dotColor.withValues(alpha: 0.35),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: isLast ? Colors.transparent : lineColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: LekisSpacing.md),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : LekisSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          data.title,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (data.badge != null) ...[
                        const SizedBox(width: LekisSpacing.sm),
                        _MiniStatusPill(
                          label: data.badge!,
                          color: data.badgeColor ?? colors.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                  if (data.subtitle != null && data.subtitle!.isNotEmpty) ...[
                    const SizedBox(height: LekisSpacing.xs),
                    Text(
                      data.subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: LekisText.tabularFigures,
                      ),
                    ),
                  ],
                  if (data.chips.isNotEmpty) ...[
                    const SizedBox(height: LekisSpacing.sm),
                    Wrap(
                      key: const ValueKey('signal-path.dsp-chips'),
                      spacing: LekisSpacing.xs,
                      runSpacing: LekisSpacing.xs,
                      children: [
                        for (final chip in data.chips)
                          _MiniStatusPill(
                            label: chip,
                            color: colors.accent,
                            filled: true,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStatusPill extends StatelessWidget {
  const _MiniStatusPill({
    required this.label,
    required this.color,
    this.filled = false,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: LekisSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: filled ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(LekisRadius.pill),
        border: Border.all(
          color: color.withValues(alpha: filled ? 0.30 : 0.25),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
          fontFeatures: LekisText.tabularFigures,
        ),
      ),
    );
  }
}

String _formatResampleArrow(int? srcHz, int? outHz) {
  final src = srcHz != null ? formatAudioSampleRate(srcHz) : '?';
  final out = outHz != null ? formatAudioSampleRate(outHz) : '?';
  return '$src → $out';
}

String _formatDb(double db) {
  final sign = db > 0.05 ? '+' : '';
  return '$sign${db.toStringAsFixed(1)} dB';
}

String _formatBalance(double balance) {
  final pct = (balance.abs() * 100).round();
  return balance < 0 ? 'L $pct%' : 'R $pct%';
}

String _formatTempoPitch(double speed, double pitchSemitones) {
  final parts = <String>[];
  if ((speed - 1.0).abs() > 0.001) {
    final s = (speed * 10).roundToDouble() == speed * 10
        ? speed.toStringAsFixed(1)
        : speed.toStringAsFixed(2);
    parts.add('$s×');
  }
  if (pitchSemitones.abs() > 0.01) {
    final sign = pitchSemitones > 0 ? '+' : '';
    final p = pitchSemitones.roundToDouble() == pitchSemitones
        ? pitchSemitones.round().toString()
        : pitchSemitones.toStringAsFixed(1);
    parts.add('$sign$p st');
  }
  return parts.join(' / ');
}
