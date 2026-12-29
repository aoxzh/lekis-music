// Audiophile DAC quick-glance audio spec badge for the desktop player bar.
//
// Displays the live audio stream format (e.g. `FLAC · 24-bit / 96 kHz` or
// `DSD64 · DoP` — never hiding DSD behind raw `DoP`) and opens the Signal Path
// & Credits inspection sheet on click so listeners can immediately cross-check
// their external DAC display.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show playbackOutputProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic status tier of the active audio stream for quick visual scanning.
enum AudioSpecTier {
  /// True bit-perfect exclusive link (or DoP bit-perfect).
  bitPerfect,

  /// DSD stream (native or DoP) without confirmed bit-perfect flag.
  dsd,

  /// Hi-Res lossless PCM (>= 24-bit or >= 88.2 kHz).
  hiRes,

  /// Standard lossless PCM (e.g. CD-quality 16-bit / 44.1 kHz).
  lossless,

  /// Resampler active (output rate differs from source rate).
  resampled,

  /// Lossy or generic format.
  standard,
}

/// Formatted audio spec summary rendered in the player bar pill and tooltip.
@immutable
class AudioSpecBadgeData {
  const AudioSpecBadgeData({
    required this.label,
    required this.detailSummary,
    required this.tier,
    required this.isDsd,
    required this.isDop,
    required this.isBitPerfect,
    required this.isResampled,
  });

  /// Short pill text (e.g. `FLAC · 24-bit / 96 kHz`, `DSD64 · DoP`).
  final String label;

  /// Richer DAC cross-check line for tooltips (includes output rate / mode).
  final String detailSummary;

  final AudioSpecTier tier;
  final bool isDsd;
  final bool isDop;
  final bool isBitPerfect;
  final bool isResampled;
}

/// Formats a sample rate in Hz into crisp audiophile notation (`44.1 kHz`,
/// `96 kHz`, `2.82 MHz`).
String formatAudioSampleRate(int hz) {
  if (hz >= 1000000) {
    final mhz = hz / 1000000.0;
    final rounded = (mhz * 100).roundToDouble() / 100;
    final text = rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return '$text MHz';
  }
  final khz = hz / 1000.0;
  if ((khz - khz.roundToDouble()).abs() < 0.05) {
    return '${khz.round()} kHz';
  }
  return '${khz.toStringAsFixed(1)} kHz';
}

/// Derives the canonical DSD tier label (`DSD64`, `DSD128`, `DSD256`, `DSD512`,
/// `DSD1024`, or `DSD`) from codec name, native DSD sample rate, DoP PCM
/// carrier rate, or a fallback quality badge string.
String resolveDsdTierLabel({
  String? codec,
  int? sourceSampleRate,
  int? outputSampleRate,
  bool isDop = false,
  String? fallbackBadge,
}) {
  final codecMatch = RegExp(
    r'\bDSD\s*(64|128|256|512|1024)\b',
    caseSensitive: false,
  ).firstMatch(codec ?? '');
  if (codecMatch != null) {
    return 'DSD${codecMatch.group(1)}';
  }

  String? tierFromDsdHz(int? hz) {
    if (hz == null || hz <= 0) return null;
    if (hz >= 40000000) return 'DSD1024';
    if (hz >= 20000000) return 'DSD512';
    if (hz >= 10000000) return 'DSD256';
    if (hz >= 5000000) return 'DSD128';
    if (hz >= 2500000) return 'DSD64';
    return null;
  }

  String? tierFromDopCarrierHz(int? hz) {
    if (hz == null || hz <= 0) return null;
    if ((hz - 1411200).abs() <= 24000 || (hz - 1536000).abs() <= 24000) {
      return 'DSD512';
    }
    if ((hz - 705600).abs() <= 16000 || (hz - 768000).abs() <= 16000) {
      return 'DSD256';
    }
    if ((hz - 352800).abs() <= 10000 || (hz - 384000).abs() <= 10000) {
      return 'DSD128';
    }
    if ((hz - 176400).abs() <= 6000 || (hz - 192000).abs() <= 6000) {
      return 'DSD64';
    }
    return null;
  }

  final fromNative = tierFromDsdHz(sourceSampleRate);
  if (fromNative != null) return fromNative;

  if (isDop) {
    final fromSourceCarrier = tierFromDopCarrierHz(sourceSampleRate);
    if (fromSourceCarrier != null) return fromSourceCarrier;
    final fromOutputCarrier = tierFromDopCarrierHz(outputSampleRate);
    if (fromOutputCarrier != null) return fromOutputCarrier;
  }

  if (fallbackBadge != null && fallbackBadge.isNotEmpty) {
    final badgeTier = RegExp(
      r'\bDSD\s*(64|128|256|512|1024)\b',
      caseSensitive: false,
    ).firstMatch(fallbackBadge);
    if (badgeTier != null) return 'DSD${badgeTier.group(1)}';

    final khzMatch = RegExp(r'/(\d+(?:\.\d+)?)').firstMatch(fallbackBadge);
    if (khzMatch != null) {
      final khz = double.tryParse(khzMatch.group(1)!);
      if (khz != null) {
        final fromBadgeHz = tierFromDsdHz((khz * 1000).round());
        if (fromBadgeHz != null) return fromBadgeHz;
      }
    }
  }

  return 'DSD';
}

bool _isLosslessCodec(String upperCodec, int? bitsPerSample) {
  if (bitsPerSample != null && bitsPerSample > 0) return true;
  return upperCodec == 'FLAC' ||
      upperCodec == 'ALAC' ||
      upperCodec == 'WAV' ||
      upperCodec == 'PCM' ||
      upperCodec == 'AIFF' ||
      upperCodec == 'APE' ||
      upperCodec == 'WAVPACK' ||
      upperCodec == 'WV' ||
      upperCodec == 'TTA' ||
      upperCodec.startsWith('DSD');
}

bool _looksLikeDsdCodec(String upperCodec) =>
    upperCodec.startsWith('DSD') ||
    upperCodec == 'DSF' ||
    upperCodec == 'DFF' ||
    upperCodec == 'SACD' ||
    upperCodec == 'DOP';

/// Computes a clean, audiophile-friendly badge summary from live [SignalPathDto]
/// telemetry, falling back gracefully to [fallbackQualityBadge] (e.g. restored
/// paused session before the decoder opens).
///
/// Guarantees DSD tracks ALWAYS display `DSD` (or `DSD64`/`DSD128`/...) and
/// never hide behind bare `DoP`.
AudioSpecBadgeData? formatAudioSpecBadge({
  SignalPathDto? signalPath,
  String? fallbackQualityBadge,
}) {
  final codecRaw = signalPath?.sourceCodec?.trim();
  if (signalPath != null && codecRaw != null && codecRaw.isNotEmpty) {
    final upper = codecRaw.toUpperCase();
    final isDsd = signalPath.isDop || _looksLikeDsdCodec(upper);
    final isDop = signalPath.isDop || upper == 'DOP';

    if (isDsd) {
      final dsdTier = resolveDsdTierLabel(
        codec: codecRaw,
        sourceSampleRate: signalPath.sourceSampleRate,
        outputSampleRate: signalPath.outputSampleRate,
        isDop: isDop,
        fallbackBadge: fallbackQualityBadge,
      );
      final label = isDop ? '$dsdTier · DoP' : dsdTier;
      final detailParts = <String>[
        label,
        if (signalPath.sourceSampleRate != null &&
            signalPath.sourceSampleRate! > 0)
          formatAudioSampleRate(signalPath.sourceSampleRate!),
        if (isDop &&
            signalPath.outputSampleRate != null &&
            signalPath.outputSampleRate! > 0)
          'PCM ${formatAudioSampleRate(signalPath.outputSampleRate!)}',
        if (!isDop &&
            signalPath.outputSampleRate != null &&
            signalPath.outputSampleRate! > 0 &&
            signalPath.outputSampleRate != signalPath.sourceSampleRate)
          '→ ${formatAudioSampleRate(signalPath.outputSampleRate!)}',
        if (signalPath.outputBackend.trim().isNotEmpty)
          signalPath.outputBackend.trim(),
      ];
      final dsdResampled =
          !isDop && !signalPath.isBitPerfect && signalPath.resamplerActive;
      return AudioSpecBadgeData(
        label: label,
        detailSummary: detailParts.join(' · '),
        tier: signalPath.isBitPerfect
            ? AudioSpecTier.bitPerfect
            : dsdResampled
            ? AudioSpecTier.resampled
            : AudioSpecTier.dsd,
        isDsd: true,
        isDop: isDop,
        isBitPerfect: signalPath.isBitPerfect,
        isResampled: dsdResampled,
      );
    }

    final bits = signalPath.sourceBitsPerSample;
    final sr = signalPath.sourceSampleRate;
    final bitrate = signalPath.sourceBitrateKbps;
    final lossless = _isLosslessCodec(upper, bits);
    final resampled =
        signalPath.resamplerActive ||
        (sr != null &&
            signalPath.outputSampleRate != null &&
            sr != signalPath.outputSampleRate);
    final hiRes = (bits ?? 0) >= 24 || (sr ?? 0) >= 88200;

    final String label;
    if (bits != null && bits > 0 && sr != null && sr > 0) {
      label = '$codecRaw · $bits-bit / ${formatAudioSampleRate(sr)}';
    } else if (!lossless && bitrate != null && bitrate > 0) {
      label = '$codecRaw · $bitrate kbps';
    } else if (sr != null && sr > 0) {
      label = '$codecRaw · ${formatAudioSampleRate(sr)}';
    } else if (bitrate != null && bitrate > 0) {
      label = '$codecRaw · $bitrate kbps';
    } else {
      label = codecRaw;
    }

    final detailParts = <String>[
      label,
      if (resampled && sr != null && signalPath.outputSampleRate != null)
        '${formatAudioSampleRate(sr)} → ${formatAudioSampleRate(signalPath.outputSampleRate!)}',
      if (signalPath.outputBackend.trim().isNotEmpty)
        signalPath.outputBackend.trim(),
    ];

    final tier = signalPath.isBitPerfect
        ? AudioSpecTier.bitPerfect
        : resampled
        ? AudioSpecTier.resampled
        : hiRes
        ? AudioSpecTier.hiRes
        : lossless
        ? AudioSpecTier.lossless
        : AudioSpecTier.standard;

    return AudioSpecBadgeData(
      label: label,
      detailSummary: detailParts.join(' · '),
      tier: tier,
      isDsd: false,
      isDop: false,
      isBitPerfect: signalPath.isBitPerfect,
      isResampled: resampled,
    );
  }

  final rawBadge = fallbackQualityBadge?.trim();
  if (rawBadge == null || rawBadge.isEmpty) return null;
  final upperBadge = rawBadge.toUpperCase();

  // Never show bare "DoP" without "DSD".
  if (upperBadge == 'DOP' || upperBadge.contains('DOP')) {
    final dsdTier = resolveDsdTierLabel(isDop: true, fallbackBadge: rawBadge);
    final label = '$dsdTier · DoP';
    return AudioSpecBadgeData(
      label: label,
      detailSummary: label,
      tier: AudioSpecTier.dsd,
      isDsd: true,
      isDop: true,
      isBitPerfect: false,
      isResampled: false,
    );
  }

  if (upperBadge.startsWith('DSD') ||
      upperBadge == 'DSF' ||
      upperBadge == 'DFF') {
    final dsdTier = resolveDsdTierLabel(fallbackBadge: rawBadge);
    return AudioSpecBadgeData(
      label: dsdTier,
      detailSummary: dsdTier,
      tier: AudioSpecTier.dsd,
      isDsd: true,
      isDop: false,
      isBitPerfect: false,
      isResampled: false,
    );
  }

  final pcmMatch = RegExp(
    r'^([A-Za-z0-9]+)\s+(\d+)(?:\s*-?\s*bit)?\s*/\s*(\d+(?:\.\d+)?)\s*(?:kHz)?$',
    caseSensitive: false,
  ).firstMatch(rawBadge);
  if (pcmMatch != null) {
    final codec = pcmMatch.group(1)!.toUpperCase();
    final bits = int.tryParse(pcmMatch.group(2)!);
    final khz = double.tryParse(pcmMatch.group(3)!);
    if (bits != null && khz != null) {
      final srHz = (khz * 1000).round();
      final label = '$codec · $bits-bit / ${formatAudioSampleRate(srHz)}';
      final hiRes = bits >= 24 || srHz >= 88200;
      return AudioSpecBadgeData(
        label: label,
        detailSummary: label,
        tier: hiRes ? AudioSpecTier.hiRes : AudioSpecTier.lossless,
        isDsd: false,
        isDop: false,
        isBitPerfect: false,
        isResampled: false,
      );
    }
  }

  final lossyMatch = RegExp(
    r'^([A-Za-z0-9]+)\s+(\d+)(?:\s*kbps)?$',
    caseSensitive: false,
  ).firstMatch(rawBadge);
  if (lossyMatch != null) {
    final codec = lossyMatch.group(1)!.toUpperCase();
    final kbps = lossyMatch.group(2)!;
    final label = '$codec · $kbps kbps';
    return AudioSpecBadgeData(
      label: label,
      detailSummary: label,
      tier: AudioSpecTier.standard,
      isDsd: false,
      isDop: false,
      isBitPerfect: false,
      isResampled: false,
    );
  }

  return AudioSpecBadgeData(
    label: rawBadge,
    detailSummary: rawBadge,
    tier: _isLosslessCodec(upperBadge, null)
        ? AudioSpecTier.lossless
        : AudioSpecTier.standard,
    isDsd: false,
    isDop: false,
    isBitPerfect: false,
    isResampled: false,
  );
}

/// Clickable audiophile quick-glance audio spec pill for the desktop player bar.
///
/// Opens [showSignalPathCreditsSheet] on click so listeners can verify live
/// sample rate, bit depth, DSD/DoP transport, and bit-perfect status.
class PlayerBarAudioSpecBadge extends ConsumerWidget {
  const PlayerBarAudioSpecBadge({super.key, this.maxWidth = 176});

  static const Key badgeKey = ValueKey('player-bar.audio-spec');

  final double maxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Re-evaluate only when stream-relevant playback or output metadata changes
    // (never on position ticks).
    final hasTrack = ref
        .watch(
          playbackProvider.select(
            (s) => (
              s.hasTrack,
              s.trackId,
              s.state,
              s.playbackSpeed,
              s.skipSilence,
            ),
          ),
        )
        .$1;
    if (!hasTrack) return const SizedBox.shrink();

    ref.watch(
      playbackOutputProvider.select((s) => (s.mode, s.selectedDeviceId)),
    );
    final track = ref.watch(currentTrackProvider.select((a) => a.value));
    final signalPath = ref.read(playerActionsProvider).signalPath();
    final spec = formatAudioSpecBadge(
      signalPath: signalPath,
      fallbackQualityBadge: track?.qualityBadge,
    );
    if (spec == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = context.lekisColors;
    final arb = context.l10n.arb;

    final Color dotColor = switch (spec.tier) {
      AudioSpecTier.bitPerfect => colors.aurora,
      AudioSpecTier.dsd || AudioSpecTier.hiRes => colors.moon,
      AudioSpecTier.resampled =>
        isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309),
      AudioSpecTier.lossless => colors.accent,
      AudioSpecTier.standard => colors.onSurfaceVariant,
    };

    final Color fgColor = switch (spec.tier) {
      AudioSpecTier.bitPerfect =>
        isDark
            ? colors.aurora
            : Color.lerp(colors.aurora, theme.colorScheme.onSurface, 0.25)!,
      AudioSpecTier.dsd || AudioSpecTier.hiRes => colors.moon,
      AudioSpecTier.resampled =>
        isDark ? const Color(0xFFFBBF24) : const Color(0xFF92400E),
      AudioSpecTier.lossless => theme.colorScheme.onSurface,
      AudioSpecTier.standard => colors.onSurfaceVariant,
    };

    final Color bgColor = switch (spec.tier) {
      AudioSpecTier.bitPerfect => dotColor.withValues(
        alpha: isDark ? 0.14 : 0.10,
      ),
      AudioSpecTier.dsd || AudioSpecTier.hiRes => colors.moon.withValues(
        alpha: isDark ? 0.13 : 0.10,
      ),
      AudioSpecTier.resampled => dotColor.withValues(
        alpha: isDark ? 0.14 : 0.10,
      ),
      AudioSpecTier.lossless => colors.accentSoft.withValues(
        alpha: isDark ? 0.72 : 0.65,
      ),
      AudioSpecTier.standard => colors.surfaceVariant.withValues(
        alpha: isDark ? 0.8 : 0.9,
      ),
    };

    final Color borderColor = switch (spec.tier) {
      AudioSpecTier.bitPerfect ||
      AudioSpecTier.dsd ||
      AudioSpecTier.hiRes ||
      AudioSpecTier.resampled => dotColor.withValues(
        alpha: isDark ? 0.36 : 0.30,
      ),
      AudioSpecTier.lossless => colors.accent.withValues(
        alpha: isDark ? 0.30 : 0.22,
      ),
      AudioSpecTier.standard => colors.outline,
    };

    final statusNote = spec.isBitPerfect
        ? arb.signalPathBitPerfect
        : spec.isResampled
        ? arb.signalPathResampled
        : null;
    final tooltipText = [
      arb.signalPathAndCreditsTitle,
      spec.detailSummary,
      ?statusNote,
    ].join(' · ');

    final radius = BorderRadius.circular(LekisRadius.pill);

    return Tooltip(
      message: tooltipText,
      waitDuration: LekisMotion.normal,
      child: Semantics(
        button: true,
        label: tooltipText,
        excludeSemantics: true,
        child: Material(
          color: bgColor,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: badgeKey,
            borderRadius: radius,
            hoverColor: dotColor.withValues(alpha: isDark ? 0.16 : 0.10),
            focusColor: dotColor.withValues(alpha: 0.18),
            onTap: () => showSignalPathCreditsSheet(
              context,
              ref,
              track: track == null ? null : trackRowFromTrackDto(track),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth, minHeight: 26),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.sm + LekisSpacing.xxs,
                  vertical: LekisSpacing.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        boxShadow:
                            isDark &&
                                (spec.tier == AudioSpecTier.bitPerfect ||
                                    spec.tier == AudioSpecTier.dsd ||
                                    spec.tier == AudioSpecTier.hiRes)
                            ? [
                                BoxShadow(
                                  color: dotColor.withValues(alpha: 0.55),
                                  blurRadius: 5,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    const SizedBox(width: LekisSpacing.xs + LekisSpacing.xxs),
                    Flexible(
                      child: Text(
                        spec.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: LekisText.microBadge.copyWith(
                          fontSize: 11,
                          color: fgColor,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
