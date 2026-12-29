// 音频信号路径（Signal Path）与曲目制作信息（Credits）检查面板。
// 移动端为底部自适应半屏表（LekisSheet），桌面 / 宽屏为圆角居中弹窗。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart'
    show trackSourcesProvider;
import 'package:lekis/src/features/now_playing/audio_spec_format.dart';
import 'package:lekis/src/features/now_playing/vocal_reduction_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show playbackOutputProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

part 'signal_path_tab.dart';
part 'track_credits_tab.dart';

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
      if (detail?.isLocal ?? true) {
        try {
          final localInfo = await ref
              .read(localFileGatewayProvider)
              .trackLocalFileInfo(trackId);
          filePath = _clean(localInfo?.absolutePath);
        } catch (_) {}
      }
      if (filePath == null) {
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
      }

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

    // 订阅关键播放、输出模式与人声消减状态，保证面板打开期间切换曲目、独占/DoP 或 DSP 后能实时刷新。
    ref.watch(
      playbackProvider.select(
        (s) => (s.trackId, s.state, s.playbackSpeed, s.skipSilence),
      ),
    );
    ref.watch(playbackOutputProvider);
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
