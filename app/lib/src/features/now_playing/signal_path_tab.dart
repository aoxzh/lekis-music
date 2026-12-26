part of 'signal_path_credits_sheet.dart';

class _SignalPathTab extends StatelessWidget {
  const _SignalPathTab({required this.signalPath});

  final SignalPathDto? signalPath;

  static const Color _bitPerfectEmerald = Color(0xFF10B981);
  static const Color _resampledAmber = Color(0xFFF59E0B);

  @override
  Widget build(BuildContext context) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final sp = signalPath;

    if (sp == null || _clean(sp.sourceCodec) == null) {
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

    final resampled = _isResampled(sp);
    final lossless = _isLossless(sp);
    final exclusive = sp.isBitPerfect || sp.outputMode == 'exclusive';

    final ({String label, Color color, IconData icon}) status = sp.isBitPerfect
        ? (
            label: arb.signalPathBitPerfect,
            color: _bitPerfectEmerald,
            icon: Icons.verified_rounded,
          )
        : resampled
        ? (
            label: arb.signalPathResampled,
            color: _resampledAmber,
            icon: Icons.sync_alt_rounded,
          )
        : lossless
        ? (
            label: arb.signalPathLossless,
            color: colors.accent,
            icon: Icons.high_quality_rounded,
          )
        : (
            label: sp.sourceCodec!.trim(),
            color: colors.onSurfaceVariant,
            icon: Icons.audiotrack_rounded,
          );

    final sourceSpecs = <String>[
      sp.sourceCodec!.trim(),
      if (sp.sourceBitsPerSample != null) '${sp.sourceBitsPerSample}-bit',
      if (sp.sourceSampleRate != null) _formatSampleRate(sp.sourceSampleRate!),
      if (sp.sourceChannels != null) _formatChannels(sp.sourceChannels!),
      if (sp.sourceBitrateKbps != null && sp.sourceBitrateKbps! > 0)
        '${sp.sourceBitrateKbps} kbps',
    ];

    final decoderDetail = sp.isDop
        ? <String>[
            'DSD over PCM',
            if (sp.outputSampleRate != null)
              _formatSampleRate(sp.outputSampleRate!),
          ].join(' · ')
        : <String>[
            sp.isBitPerfect && sp.sourceBitsPerSample != null
                ? 'PCM ${sp.sourceBitsPerSample}-bit'
                : 'PCM 32-bit float',
            if (sp.sourceSampleRate != null)
              _formatSampleRate(sp.sourceSampleRate!),
          ].join(' · ');

    final activeDspLabels = sp.isBitPerfect
        ? const <String>[]
        : _collectActiveDspLabels(sp, arb);

    final deviceName =
        _clean(sp.outputDevice) ?? arb.signalPathSystemDefaultDevice;
    final outputParts = <String>[
      if (_clean(sp.outputBackend) != null) sp.outputBackend.trim(),
      deviceName,
      if (sp.outputSampleRate != null) _formatSampleRate(sp.outputSampleRate!),
    ];

    final nodes = <_SignalNodeData>[
      _SignalNodeData(
        key: const ValueKey('signal-path.node.source'),
        title: arb.signalPathSource,
        subtitle: sourceSpecs.join(' · '),
        dotColor: status.color,
      ),
      _SignalNodeData(
        key: const ValueKey('signal-path.node.decoder'),
        title: arb.signalPathDecoder,
        subtitle: decoderDetail,
        badge: sp.isDop ? arb.signalPathDop : null,
        badgeColor: sp.isDop ? _bitPerfectEmerald : null,
        dotColor: sp.isDop ? _bitPerfectEmerald : status.color,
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
          badgeColor: _resampledAmber,
          dotColor: _resampledAmber,
        ),
      _SignalNodeData(
        key: const ValueKey('signal-path.node.dsp'),
        title: arb.signalPathDspProcessing,
        subtitle: activeDspLabels.isEmpty ? arb.signalPathBypassed : null,
        badge: activeDspLabels.isEmpty
            ? arb.signalPathBypassed
            : arb.signalPathActive,
        badgeColor: activeDspLabels.isEmpty
            ? (sp.isBitPerfect ? _bitPerfectEmerald : colors.onSurfaceVariant)
            : colors.accent,
        dotColor: activeDspLabels.isEmpty
            ? (sp.isBitPerfect ? _bitPerfectEmerald : colors.onSurfaceVariant)
            : colors.accent,
        chips: activeDspLabels,
      ),
      _SignalNodeData(
        key: const ValueKey('signal-path.node.output'),
        title: arb.signalPathOutput,
        subtitle: outputParts.join(' · '),
        badge: exclusive ? arb.signalPathExclusive : arb.signalPathShared,
        badgeColor: exclusive ? _bitPerfectEmerald : colors.onSurfaceVariant,
        dotColor: exclusive ? _bitPerfectEmerald : status.color,
      ),
    ];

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
          summary: [
            sourceSpecs.take(3).join(' · '),
            if (_clean(sp.outputBackend) != null) sp.outputBackend.trim(),
          ].where((s) => s.isNotEmpty).join(' → '),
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

  static bool _isResampled(SignalPathDto sp) {
    if (sp.resamplerActive) return true;
    return sp.sourceSampleRate != null &&
        sp.outputSampleRate != null &&
        sp.sourceSampleRate != sp.outputSampleRate;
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
  });

  final String label;
  final IconData icon;
  final Color color;
  final String summary;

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
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: LekisSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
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

String _formatSampleRate(int hz) {
  if (hz >= 1000000) {
    final mhz = hz / 1000000.0;
    return '${mhz.toStringAsFixed(2)} MHz';
  }
  if (hz % 1000 == 0) {
    return '${hz ~/ 1000} kHz';
  }
  return '${(hz / 1000.0).toStringAsFixed(1)} kHz';
}

String _formatChannels(int channels) => switch (channels) {
  1 => 'Mono',
  2 => 'Stereo',
  _ => '${channels}ch',
};

String _formatResampleArrow(int? srcHz, int? outHz) {
  final src = srcHz != null ? _formatSampleRate(srcHz) : '?';
  final out = outHz != null ? _formatSampleRate(outHz) : '?';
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
