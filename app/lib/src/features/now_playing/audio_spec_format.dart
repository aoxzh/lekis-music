// Audiophile audio format & DSD/DoP presentation helpers.
//
// Ensures DSD playback always surfaces its DSD format and rate tier
// (e.g. `DSD64`, `DSD128`, `DSD256`, `DSD512`) with `DoP` shown as a clear
// transport sub-label (`DSD64 · DoP`), never hiding DSD behind raw `DoP` or
// raw kHz notation like `DSD 1/2822.4`.

import 'package:lekis/src/bridge/dto.dart';

const List<({int dsd44k, int dsd48k, String label})> _dsdTiers = [
  (dsd44k: 2822400, dsd48k: 3072000, label: 'DSD64'),
  (dsd44k: 5644800, dsd48k: 6144000, label: 'DSD128'),
  (dsd44k: 11289600, dsd48k: 12288000, label: 'DSD256'),
  (dsd44k: 22579200, dsd48k: 24576000, label: 'DSD512'),
  (dsd44k: 45158400, dsd48k: 49152000, label: 'DSD1024'),
];

final RegExp _explicitDsdTierPattern = RegExp(
  r'\bDSD\s*(\d{2,4})\b',
  caseSensitive: false,
);

final RegExp _rawDsdQualityPattern = RegExp(
  r'^(?:DSD|DSF|DFF)\s+\d+\s*/\s*([\d.]+)(?:\s*(?:kHz|MHz))?$',
  caseSensitive: false,
);

bool _nearHz(int actual, int target) =>
    (actual - target).abs() <= (target * 0.025).round();

/// Returns whether [codec] refers to a DSD audio format.
bool isDsdCodecName(String? codec) {
  final upper = (codec ?? '').trim().toUpperCase();
  return upper.startsWith('DSD') || upper == 'DSF' || upper == 'DFF';
}

/// Returns whether [sp] represents a DSD playback stream (native, DoP, or
/// DSD-to-PCM).
bool isDsdSignalPath(SignalPathDto sp) =>
    sp.isDop || isDsdCodecName(sp.sourceCodec);

/// Derives a canonical DSD tier label (`DSD64`, `DSD128`, `DSD256`, `DSD512`,
/// `DSD1024`) from the codec name, DSD bit-clock sample rate, or DoP PCM
/// carrier rate (16 DSD bits per PCM frame). Falls back to `'DSD'` when the
/// stream is known to be DSD/DoP without a recognizable standard rate.
String? deriveDsdTier(
  int? sampleRateHz, {
  String? codec,
  int? dopOutputRateHz,
}) {
  final trimmedCodec = (codec ?? '').trim();
  if (trimmedCodec.isNotEmpty) {
    final match = _explicitDsdTierPattern.firstMatch(trimmedCodec);
    if (match != null) {
      return 'DSD${match.group(1)}';
    }
  }

  if (sampleRateHz != null && sampleRateHz > 0) {
    for (final tier in _dsdTiers) {
      if (_nearHz(sampleRateHz, tier.dsd44k) ||
          _nearHz(sampleRateHz, tier.dsd48k)) {
        return tier.label;
      }
    }
  }

  if (dopOutputRateHz != null && dopOutputRateHz > 0) {
    final impliedDsdHz = dopOutputRateHz * 16;
    for (final tier in _dsdTiers) {
      if (_nearHz(impliedDsdHz, tier.dsd44k) ||
          _nearHz(impliedDsdHz, tier.dsd48k)) {
        return tier.label;
      }
    }
  }

  if (isDsdCodecName(trimmedCodec) || dopOutputRateHz != null) {
    return 'DSD';
  }
  return null;
}

/// Returns whether the signal path is genuinely resampling audio.
///
/// DoP packs 1-bit DSD losslessly into a 16x-lower PCM carrier rate (e.g.
/// 2.82 MHz DSD64 -> 176.4 kHz DoP carrier), so a differing numeric
/// `outputSampleRate` during DoP or bit-perfect playback is NOT resampling.
bool isSignalPathResampled(SignalPathDto sp) {
  if (sp.isBitPerfect) return false;
  if (sp.isDop) return sp.resamplerActive;
  if (sp.resamplerActive) return true;
  if (isDsdSignalPath(sp)) return false;
  return sp.sourceSampleRate != null &&
      sp.outputSampleRate != null &&
      sp.sourceSampleRate != sp.outputSampleRate;
}

/// Formats a canonical source codec name for display (upgrading raw `"DSD"` to
/// `"DSD64"` / `"DSD128"` / `"DSD256"` / `"DSD512"` whenever derivable).
String formatSignalCodecLabel(SignalPathDto sp) {
  if (isDsdSignalPath(sp)) {
    return deriveDsdTier(
          sp.sourceSampleRate,
          codec: sp.sourceCodec,
          dopOutputRateHz: sp.isDop ? sp.outputSampleRate : null,
        ) ??
        'DSD';
  }
  return (sp.sourceCodec ?? '').trim();
}

/// Formats the DSD over PCM badge label so `DSD` is always prominent and `DoP`
/// appears as a clear transport sub-label (e.g. `DSD64 · DoP` or `DSD · DoP`).
String formatDopBadgeLabel(SignalPathDto sp, {String dopLabel = 'DoP'}) {
  final tier =
      deriveDsdTier(
        sp.sourceSampleRate,
        codec: sp.sourceCodec,
        dopOutputRateHz: sp.outputSampleRate,
      ) ??
      'DSD';
  return '$tier · $dopLabel';
}

/// Formats a sample rate in Hz to human-readable kHz / MHz notation.
String formatAudioSampleRate(int hz) {
  if (hz >= 1000000) {
    final mhz = hz / 1000000.0;
    return '${mhz.toStringAsFixed(2)} MHz';
  }
  if (hz % 1000 == 0) {
    return '${hz ~/ 1000} kHz';
  }
  return '${(hz / 1000.0).toStringAsFixed(1)} kHz';
}

/// Formats a channel count for audiophile inspection panels.
String formatAudioChannels(int channels) => switch (channels) {
  1 => 'Mono',
  2 => 'Stereo',
  6 => '5.1ch',
  8 => '7.1ch',
  _ => '${channels}ch',
};

/// Formats the compact Now Playing quality badge pill from either the live
/// [signalPath] or the track's stored [rawQualityBadge].
///
/// Guarantees DSD streams never hide behind raw `DoP` or awkward `DSD 1/2822.4`
/// text.
String? formatNowPlayingQualityBadge({
  String? rawQualityBadge,
  SignalPathDto? signalPath,
  String dopLabel = 'DoP',
}) {
  final sp = signalPath;
  if (sp != null &&
      (sp.isDop || (sp.sourceCodec?.trim().isNotEmpty ?? false))) {
    if (isDsdSignalPath(sp)) {
      final tier = formatSignalCodecLabel(sp);
      if (sp.isDop) return '$tier · $dopLabel';
      return sp.outputSampleRate != null ? '$tier · PCM' : tier;
    }
    final cleanedRaw = rawQualityBadge?.trim();
    if (cleanedRaw != null && cleanedRaw.isNotEmpty) {
      return cleanedRaw;
    }
    final codec = formatSignalCodecLabel(sp);
    if (codec.isEmpty) return null;
    if (sp.sourceBitsPerSample != null && sp.sourceSampleRate != null) {
      final khz = sp.sourceSampleRate! / 1000.0;
      final khzText = (khz - khz.round()).abs() < 0.05
          ? '${khz.round()}'
          : khz.toStringAsFixed(1);
      return '$codec ${sp.sourceBitsPerSample}/$khzText';
    }
    if (sp.sourceBitrateKbps != null && sp.sourceBitrateKbps! > 0) {
      return '$codec ${sp.sourceBitrateKbps}';
    }
    return codec;
  }

  final raw = rawQualityBadge?.trim();
  if (raw == null || raw.isEmpty) return null;
  final upper = raw.toUpperCase();
  if (upper == 'DOP' || upper.startsWith('DOP ')) {
    return 'DSD · $dopLabel';
  }

  final dsdRawMatch = _rawDsdQualityPattern.firstMatch(raw);
  if (dsdRawMatch != null) {
    final parsed = double.tryParse(dsdRawMatch.group(1)!);
    if (parsed != null && parsed > 0) {
      final hz = upper.contains('MHZ')
          ? (parsed * 1000000).round()
          : (parsed * 1000).round();
      return deriveDsdTier(hz, codec: 'DSD') ?? 'DSD';
    }
    return 'DSD';
  }

  if (isDsdCodecName(raw)) {
    final tier = deriveDsdTier(null, codec: raw) ?? 'DSD';
    if (upper.contains('DOP')) return '$tier · $dopLabel';
    return tier;
  }

  return raw;
}
