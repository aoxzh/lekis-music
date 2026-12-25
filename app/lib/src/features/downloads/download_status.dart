// 下载状态的小控件和行内动作。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

void _showFailure(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> startDownload(
  BuildContext context,
  WidgetRef ref,
  int trackId,
) async {
  try {
    await ref.read(downloadsProvider.notifier).downloadTrack(trackId);
  } catch (e) {
    if (context.mounted) {
      _showFailure(
        context,
        context.l10n.arb.downloadsDownloadFailedDetail(describeCoreError(e)),
      );
    }
  }
}

Future<void> startDownloads(
  BuildContext context,
  WidgetRef ref,
  List<int> trackIds,
) async {
  if (trackIds.isEmpty) return;
  try {
    await ref.read(downloadsProvider.notifier).downloadTracks(trackIds);
  } catch (e) {
    if (context.mounted) {
      _showFailure(
        context,
        context.l10n.arb.downloadsDownloadFailedDetail(describeCoreError(e)),
      );
    }
  }
}

Future<void> removeDownload(
  BuildContext context,
  WidgetRef ref,
  int trackId,
) async {
  try {
    await ref.read(downloadsProvider.notifier).removeDownload(trackId);
  } catch (e) {
    if (context.mounted) {
      _showFailure(
        context,
        context.l10n.arb.downloadsRemoveFailedDetail(describeCoreError(e)),
      );
    }
  }
}

/// 曲目菜单里的下载动作文案。
String downloadMenuLabel(OfflineStateDto? state) => switch (state) {
  null => L10n.arb.downloadsDownload,
  OfflineStateDto.queued => L10n.arb.downloadsStartDownload,
  OfflineStateDto.downloading => L10n.arb.downloadsCancelDownload,
  OfflineStateDto.ready => L10n.arb.downloadsRemoveDownload,
  OfflineStateDto.failed => L10n.arb.downloadsRetryDownload,
};

/// 执行菜单动作：未下载 / 失败 / 排队 → 开始；下载中 / 已下载 → 删除。
Future<void> runDownloadMenuAction(
  BuildContext context,
  WidgetRef ref,
  int trackId,
  OfflineStateDto? state,
) async {
  switch (state) {
    case null:
    case OfflineStateDto.failed:
    case OfflineStateDto.queued:
      await startDownload(context, ref, trackId);
    case OfflineStateDto.downloading:
    case OfflineStateDto.ready:
      await removeDownload(context, ref, trackId);
  }
}

/// 单曲离线状态角标：下载中显示 16×16 进度环，已离线缓存显示极光绿离线图标（OFF-01）；
/// 其他状态不占空间。
class CompactDownloadProgress extends ConsumerWidget {
  const CompactDownloadProgress({super.key, required this.trackId});

  final int trackId;

  static const Key downloadedIconKey = ValueKey(
    'compact-download.downloaded-icon',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(downloadStateProvider(trackId));
    final colors = context.lekisColors;
    if (state == OfflineStateDto.ready) {
      return Padding(
        padding: const EdgeInsets.only(right: LekisSpacing.xs),
        child: Tooltip(
          message: l10n.arb.downloadsDownloadedForOffline,
          child: Icon(
            Icons.offline_pin_rounded,
            key: downloadedIconKey,
            size: 16,
            color: colors.aurora,
          ),
        ),
      );
    }
    if (state != OfflineStateDto.downloading) return const SizedBox.shrink();
    final progress = ref.watch(downloadProgressProvider(trackId));
    return Padding(
      padding: const EdgeInsets.only(right: LekisSpacing.xs),
      child: Tooltip(
        message: progress == null
            ? l10n.arb.downloadsDownloading
            : l10n.arb.downloadsDownloading2((progress * 100).round()),
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            value: progress,
            strokeWidth: 2,
            color: colors.accent,
            backgroundColor: colors.outline.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

/// 正在播放 / 曲目页用的下载按钮。
class TrackDownloadButton extends ConsumerWidget {
  const TrackDownloadButton({
    super.key,
    required this.trackId,
    this.compact = true,
  });

  final int trackId;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(downloadStateProvider(trackId));
    final progress = ref.watch(downloadProgressProvider(trackId));
    final colors = context.lekisColors;
    final dense = compact && !UiProfile.current.isMobile;
    final constraints = dense
        ? const BoxConstraints.tightFor(width: 36, height: 36)
        : const BoxConstraints(
            minWidth: LekisSizes.touchTargetMin,
            minHeight: LekisSizes.touchTargetMin,
          );
    final density = dense ? VisualDensity.compact : null;

    switch (state) {
      case null:
        return IconButton(
          tooltip: l10n.arb.downloadsDownload,
          visualDensity: density,
          constraints: constraints,
          padding: EdgeInsets.zero,
          onPressed: () => startDownload(context, ref, trackId),
          icon: Icon(
            Icons.download_for_offline_outlined,
            size: 22,
            color: colors.onSurfaceVariant,
          ),
        );
      case OfflineStateDto.queued:
        return IconButton(
          tooltip: l10n.arb.downloadsStartDownload,
          visualDensity: density,
          constraints: constraints,
          padding: EdgeInsets.zero,
          onPressed: () => startDownload(context, ref, trackId),
          icon: Icon(
            Icons.schedule_rounded,
            size: 22,
            color: colors.onSurfaceVariant,
          ),
        );
      case OfflineStateDto.downloading:
        return IconButton(
          tooltip: l10n.arb.downloadsCancelDownload,
          visualDensity: density,
          constraints: constraints,
          padding: EdgeInsets.zero,
          onPressed: () => removeDownload(context, ref, trackId),
          icon: SizedBox.square(
            dimension: 18,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2,
                  color: colors.accent,
                  backgroundColor: colors.outline.withValues(alpha: 0.35),
                ),
                Icon(Icons.close_rounded, size: 10, color: colors.accent),
              ],
            ),
          ),
        );
      case OfflineStateDto.ready:
        return IconButton(
          tooltip: l10n.arb.downloadsDownloaded,
          visualDensity: density,
          constraints: constraints,
          padding: EdgeInsets.zero,
          onPressed: null,
          icon: const Icon(Icons.download_done_rounded, size: 22),
        );
      case OfflineStateDto.failed:
        return IconButton(
          tooltip: l10n.arb.downloadsRetryDownload,
          visualDensity: density,
          constraints: constraints,
          padding: EdgeInsets.zero,
          onPressed: () => startDownload(context, ref, trackId),
          icon: Icon(Icons.refresh_rounded, size: 22, color: colors.danger),
        );
    }
  }
}

/// 专辑 / 多选下载按钮：全部完成时显示"已下载"，否则点击下载缺失的。
class BatchDownloadButton extends ConsumerWidget {
  const BatchDownloadButton({super.key, required this.trackIds, this.tooltip});

  final List<int> trackIds;
  final String? tooltip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final downloads = ref.watch(downloadsProvider).value;
    final ready = <int>{
      if (downloads != null)
        for (final entry in downloads.entries)
          if (entry.isReady) entry.trackId,
    };
    final allReady = trackIds.isNotEmpty && trackIds.every(ready.contains);
    return IconButton(
      tooltip: allReady
          ? l10n.arb.downloadsAllDownloaded
          : (tooltip ?? l10n.arb.downloadsDownloadAll),
      onPressed: allReady ? null : () => startDownloads(context, ref, trackIds),
      icon: Icon(
        allReady
            ? Icons.download_done_rounded
            : Icons.download_for_offline_outlined,
      ),
    );
  }
}
