// 音频信号路径（Signal Path）与曲目制作信息（Credits）检查面板。
// 移动端为底部自适应半屏表（LekisSheet），桌面 / 宽屏为圆角居中弹窗。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart'
    show trackSourcesProvider;
import 'package:lekis/src/features/now_playing/vocal_reduction_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

/// 将完整的 [TrackDto] 转为轻量 [TrackRowDto] 供检查面板展示。
TrackRowDto trackRowFromTrackDto(TrackDto track) => TrackRowDto(
  id: track.id,
  title: track.title,
  artistLine: track.artists
      .map((a) => a.trim())
      .where((a) => a.isNotEmpty)
      .join(' / '),
  albumTitle: track.albumTitle,
  durationMs: track.durationMs,
  artworkId: track.artworkId,
  qualityBadge: track.qualityBadge,
  loved: track.loved,
  isLocal: track.isLocal,
);

/// Credits 标签页聚合后的曲目元数据视图模型（可由测试直接覆写或传入）。
@immutable
class TrackCreditsInfo {
  const TrackCreditsInfo({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.composer,
    this.work,
    this.movement,
    this.year,
    this.genres = const [],
    this.playCount,
    this.filePath,
    this.qualityBadge,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? composer;
  final String? work;
  final String? movement;
  final int? year;
  final List<String> genres;
  final int? playCount;
  final String? filePath;
  final String? qualityBadge;

  bool get isEmpty =>
      _clean(title) == null &&
      _clean(artist) == null &&
      _clean(album) == null &&
      _clean(albumArtist) == null &&
      _clean(composer) == null &&
      _clean(work) == null &&
      _clean(movement) == null &&
      year == null &&
      genres.where((g) => g.trim().isNotEmpty).isEmpty &&
      playCount == null &&
      _clean(filePath) == null;
}

String? _clean(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

/// 聚合指定曲目的完整制作人员与文件路径信息（出错时优雅降级为空字段）。
final trackCreditsProvider = FutureProvider.autoDispose
    .family<TrackCreditsInfo?, int>((ref, trackId) async {
      final current = ref.read(currentTrackProvider).value;
      TrackDto? detail;
      if (current != null && current.id == trackId) {
        detail = current;
      } else {
        try {
          detail = await core.getTrack(trackId: trackId);
        } catch (_) {}
      }

      TrackTagOverridesDto? overrides;
      try {
        overrides = await core.trackTagOverrides(trackId: trackId);
      } catch (_) {}

      TrackTagOverridesDto? fileTags;
      if (detail?.isLocal ?? true) {
        try {
          fileTags = await core.readTrackFileTags(trackId: trackId);
        } catch (_) {}
      }

      String? filePath;
      try {
        final sources = await ref.watch(trackSourcesProvider(trackId).future);
        if (sources.isNotEmpty) {
          final preferred = sources.firstWhere(
            (s) => s.preferred && s.path.trim().isNotEmpty,
            orElse: () => sources.firstWhere(
              (s) => s.path.trim().isNotEmpty,
              orElse: () => sources.first,
            ),
          );
          filePath = _clean(preferred.path);
        }
      } catch (_) {}

      if (detail == null &&
          overrides == null &&
          fileTags == null &&
          filePath == null) {
        return null;
      }

      final title =
          _clean(overrides?.title) ??
          _clean(detail?.title) ??
          _clean(fileTags?.title);
      final artist =
          _clean(overrides?.artist) ??
          _clean(
            detail?.artists
                .map((a) => a.trim())
                .where((a) => a.isNotEmpty)
                .join(' / '),
          ) ??
          _clean(fileTags?.artist);
      final album =
          _clean(overrides?.album) ??
          _clean(detail?.albumTitle) ??
          _clean(fileTags?.album);
      final albumArtist =
          _clean(overrides?.albumArtist) ?? _clean(fileTags?.albumArtist);
      final composer =
          _clean(overrides?.composer) ?? _clean(fileTags?.composer);
      final year = overrides?.year ?? detail?.year ?? fileTags?.year;
      final overrideGenre = _clean(overrides?.genre);
      final fileGenre = _clean(fileTags?.genre);
      final genres = <String>[
        if (overrideGenre != null)
          overrideGenre
        else if (detail != null && detail.genres.isNotEmpty)
          ...detail.genres.map((g) => g.trim()).where((g) => g.isNotEmpty)
        else
          ?fileGenre,
      ];

      return TrackCreditsInfo(
        title: title,
        artist: artist,
        album: album,
        albumArtist: albumArtist,
        composer: composer,
        year: year,
        genres: genres,
        playCount: detail?.playCount.toInt(),
        filePath: filePath,
        qualityBadge: detail?.qualityBadge,
      );
    });

/// 打开音频信号路径 & 曲目制作信息面板。
///
/// 紧凑/移动端使用 [showLekisSheet] 底部表，宽屏/桌面端使用圆角居中弹窗。
Future<void> showSignalPathCreditsSheet(
  BuildContext context,
  WidgetRef ref, {
  TrackRowDto? track,
  int initialTab = 0,
}) {
  final wide =
      !UiProfile.current.prefersSheets ||
      context.widthClass >= WindowWidthClass.expanded;
  if (!wide) {
    return showLekisSheet<void>(
      context,
      heightFactor: 0.78,
      builder: (_) =>
          SignalPathCreditsSheet(track: track, initialTab: initialTab),
    );
  }
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    animationStyle: lekisPanelMotion(context),
    barrierColor: theme.dialogTheme.barrierColor,
    builder: (context) {
      final size = MediaQuery.sizeOf(context);
      return Theme(
        data: theme,
        child: Dialog(
          key: const ValueKey('signal-path-credits.dialog'),
          insetPadding: const EdgeInsets.all(LekisSpacing.xl),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LekisRadius.panel),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: math.min(540, size.width - LekisSpacing.xl * 2),
            height: math.min(640, size.height * 0.85),
            child: SignalPathCreditsSheet(
              track: track,
              initialTab: initialTab,
              isDialog: true,
            ),
          ),
        ),
      );
    },
  );
}

/// 音频信号路径（Signal Path）与制作人员（Credits）检查主体视图。
class SignalPathCreditsSheet extends ConsumerStatefulWidget {
  const SignalPathCreditsSheet({
    super.key,
    this.track,
    this.credits,
    this.initialTab = 0,
    this.isDialog = false,
  });

  final TrackRowDto? track;

  /// 可选预置的 Credits 数据（供测试或调用方直接传入）。
  final TrackCreditsInfo? credits;

  /// 初始标签页：`0` 为 Signal Path，`1` 为 Credits。
  final int initialTab;

  /// 是否呈现在桌面弹窗内（显示右上角关闭按钮）。
  final bool isDialog;

  @override
  ConsumerState<SignalPathCreditsSheet> createState() =>
      _SignalPathCreditsSheetState();
}

class _SignalPathCreditsSheetState
    extends ConsumerState<SignalPathCreditsSheet> {
  late int _tab = widget.initialTab.clamp(0, 1);

  @override
  Widget build(BuildContext context) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);

    // 订阅关键播放与人声消减状态，保证面板打开期间切换曲目或 DSP 后能实时刷新。
    ref.watch(
      playbackProvider.select(
        (s) => (s.trackId, s.state, s.playbackSpeed, s.skipSilence),
      ),
    );
    ref.watch(vocalReductionProvider);
    final signalPath = ref.read(playerActionsProvider).signalPath();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            LekisSpacing.lg,
            widget.isDialog ? LekisSpacing.lg : LekisSpacing.sm,
            LekisSpacing.md,
            LekisSpacing.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  arb.signalPathAndCreditsTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (widget.isDialog)
                IconButton(
                  key: const ValueKey('signal-path-credits.close'),
                  tooltip: arb.connectClose,
                  style: LekisButtonStyles.compactIcon(context),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.lg,
            0,
            LekisSpacing.lg,
            LekisSpacing.md,
          ),
          child: LekisSegmentedControl<int>(
            key: const ValueKey('signal-path-credits.tabs'),
            selected: _tab,
            onSelected: (value) => setState(() => _tab = value),
            segments: [
              LekisSegmentItem<int>(
                value: 0,
                label: arb.signalPathTab,
                icon: Icons.route_rounded,
              ),
              LekisSegmentItem<int>(
                value: 1,
                label: arb.signalPathCreditsTab,
                icon: Icons.info_outline_rounded,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _tab == 0
              ? _SignalPathTab(signalPath: signalPath)
              : _CreditsTab(
                  track: widget.track,
                  creditsOverride: widget.credits,
                  signalPath: signalPath,
                ),
        ),
      ],
    );
  }
}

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

class _CreditsTab extends ConsumerWidget {
  const _CreditsTab({
    required this.track,
    required this.creditsOverride,
    required this.signalPath,
  });

  final TrackRowDto? track;
  final TrackCreditsInfo? creditsOverride;
  final SignalPathDto? signalPath;

  Future<void> _copyFilePath(BuildContext context, String filePath) async {
    final arb = context.l10n.arb;
    await Clipboard.setData(ClipboardData(text: filePath));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(arb.creditsPathCopied)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;

    final currentTrack = ref.watch(currentTrackProvider).value;
    final trackId = track?.id ?? currentTrack?.id;
    final asyncCredits = creditsOverride != null || trackId == null
        ? null
        : ref.watch(trackCreditsProvider(trackId));
    final loaded = creditsOverride ?? asyncCredits?.value;

    final title =
        _clean(loaded?.title) ??
        _clean(track?.title) ??
        _clean(currentTrack?.title);
    final artist =
        _clean(loaded?.artist) ??
        _clean(track?.artistLine) ??
        _clean(
          currentTrack?.artists
              .map((a) => a.trim())
              .where((a) => a.isNotEmpty)
              .join(' / '),
        );
    final album =
        _clean(loaded?.album) ??
        _clean(track?.albumTitle) ??
        _clean(currentTrack?.albumTitle);
    final albumArtist = _clean(loaded?.albumArtist);
    final composer = _clean(loaded?.composer);
    final work = _clean(loaded?.work);
    final movement = _clean(loaded?.movement);
    final year = loaded?.year ?? currentTrack?.year;
    final genresList = loaded != null && loaded.genres.isNotEmpty
        ? loaded.genres
        : (currentTrack?.genres ?? const <String>[]);
    final genre = _clean(
      genresList.map((g) => g.trim()).where((g) => g.isNotEmpty).join(', '),
    );
    final playCount = loaded?.playCount ?? currentTrack?.playCount.toInt();
    final replaygainDb = signalPath?.replaygainDb;
    final filePath = _clean(loaded?.filePath);

    final rows = <({String label, String value, bool tabular})>[
      if (title != null)
        (label: arb.enrichTagTitle, value: title, tabular: false),
      if (artist != null)
        (label: arb.enrichTagArtists, value: artist, tabular: false),
      if (album != null)
        (label: arb.enrichTagAlbum, value: album, tabular: false),
      if (albumArtist != null)
        (label: arb.creditsAlbumArtist, value: albumArtist, tabular: false),
      if (composer != null)
        (label: arb.creditsComposer, value: composer, tabular: false),
      if (work != null) (label: arb.creditsWork, value: work, tabular: false),
      if (movement != null)
        (label: arb.creditsMovement, value: movement, tabular: false),
      if (year != null && year > 0)
        (label: arb.creditsYear, value: '$year', tabular: true),
      if (genre != null)
        (label: arb.creditsGenre, value: genre, tabular: false),
      if (playCount != null)
        (label: arb.creditsPlayCount, value: '$playCount', tabular: true),
      if (replaygainDb != null)
        (
          label: arb.signalPathReplayGain,
          value: _formatDb(replaygainDb),
          tabular: true,
        ),
    ];

    if (rows.isEmpty && filePath == null) {
      if (asyncCredits != null && asyncCredits.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        key: const ValueKey('credits.empty'),
        child: Padding(
          padding: const EdgeInsets.all(LekisSpacing.xl),
          child: Text(
            arb.signalPathIdle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return ListView(
      key: const ValueKey('credits.list'),
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.md,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          _CreditRow(
            label: rows[i].label,
            value: rows[i].value,
            tabular: rows[i].tabular,
          ),
          if (i < rows.length - 1)
            Divider(height: 1, color: colors.outline.withValues(alpha: 0.4)),
        ],
        if (filePath != null) ...[
          if (rows.isNotEmpty) const SizedBox(height: LekisSpacing.lg),
          Container(
            key: const ValueKey('credits.file-path-card'),
            padding: const EdgeInsets.all(LekisSpacing.md),
            decoration: BoxDecoration(
              color: colors.surfaceVariant.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(LekisRadius.md),
              border: Border.all(color: colors.outline.withValues(alpha: 0.55)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        arb.creditsFilePath,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('credits.copy-path'),
                      onPressed: () =>
                          unawaited(_copyFilePath(context, filePath)),
                      icon: const Icon(Icons.content_copy_rounded, size: 15),
                      label: Text(arb.creditsCopyPath),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: LekisSpacing.sm,
                          vertical: LekisSpacing.xs,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LekisSpacing.xs),
                SelectableText(
                  filePath,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CreditRow extends StatelessWidget {
  const _CreditRow({
    required this.label,
    required this.value,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: LekisSpacing.md),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: tabular ? LekisText.tabularFigures : null,
              ),
            ),
          ),
        ],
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
