// 资料库检查：重复歌曲与库健康（LIB-10 / LIB-11）。
//
// 页面只读 SQLite 的分页结果；唯一会主动读源文件的是"扫描损坏文件"。
// 和其它设置子页面一样用共用的页头 / 平铺行，不用卡片。

import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/downloads_models.dart';
import 'package:lekis/src/features/enrich/enrich_actions.dart';
import 'package:lekis/src/features/enrich/enrich_progress.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/library_health_providers.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/widgets/settings_widgets.dart';
import 'package:lekis/src/features/sources/common.dart'
    show describeCoreError, showFeatureSnack;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

part 'library_health_duplicates.dart';
part 'library_health_issues.dart';

/// 资料库检查页。从设置 > 资料库进入。
class LibraryHealthPage extends ConsumerWidget {
  const LibraryHealthPage({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/settings/library-health'),
    builder: (_) => const LibraryHealthPage(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return DefaultTabController(
      length: 2,
      child: SettingsScaffold(
        title: l10n.pick('资料库检查', 'Library Health'),
        actions: [
          IconButton(
            tooltip: l10n.pick('重新统计', 'Refresh'),
            onPressed: () {
              ref.invalidate(libraryHealthSummaryProvider);
              ref.invalidate(duplicateGroupListProvider);
              ref.invalidate(healthEntriesProvider);
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        body: const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionTabs(),
            EnrichProgressBanner(),
            Expanded(
              child: TabBarView(children: [_DuplicatesTab(), _HealthTab()]),
            ),
          ],
        ),
      ),
    );
  }
}

/// 页头下方的两个分区，左对齐在页边距上。
class _SectionTabs extends StatelessWidget {
  const _SectionTabs();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = settingsContentPadding(context, constraints.maxWidth);
        return TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          dividerHeight: 0,
          padding: EdgeInsets.only(left: inset.left, right: inset.right),
          tabs: [
            Tab(text: l10n.pick('重复歌曲', 'Duplicates')),
            Tab(text: l10n.pick('库健康', 'Health')),
          ],
        );
      },
    );
  }
}

/// 分页列表的公共外壳：设置页的边距、平铺行、行间分隔线。
class _FlatList extends StatelessWidget {
  const _FlatList({
    required this.header,
    required this.itemCount,
    required this.itemBuilder,
  });

  final Widget header;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ListView.separated(
      padding: settingsContentPadding(context, constraints.maxWidth),
      itemCount: itemCount + 1,
      separatorBuilder: (_, index) => index == 0
          ? const SizedBox.shrink()
          : const Divider(height: 1, indent: settingsTextInset),
      itemBuilder: (context, index) => index == 0
          ? header
          : Material(
              type: MaterialType.transparency,
              child: itemBuilder(context, index - 1),
            ),
    ),
  );
}


// ---------------------------------------------------------------------------
// 小工具
// ---------------------------------------------------------------------------

class _InlineError extends StatelessWidget {
  const _InlineError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SettingsTile(
    icon: Icons.error_outline_rounded,
    title: L10n.tr('读取失败', 'Couldn’t Load'),
    subtitle: Text(describeCoreError(error)),
    trailing: TextButton(
      onPressed: onRetry,
      child: Text(L10n.tr('重试', 'Try Again')),
    ),
  );
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: LekisSpacing.xxl),
    child: Center(child: CircularProgressIndicator()),
  );
}

/// 还没加载到的分页行：占住一行的高度，避免滚动时跳动。
class _LoadingRow extends StatelessWidget {
  const _LoadingRow();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 72);
}

IconData _healthIcon(HealthIssueKindDto kind) => switch (kind) {
  HealthIssueKindDto.missingCover => Icons.image_not_supported_outlined,
  HealthIssueKindDto.missingLyrics => Icons.lyrics_outlined,
  HealthIssueKindDto.missingTags => Icons.sell_outlined,
  HealthIssueKindDto.fakeLossless => Icons.graphic_eq_rounded,
  HealthIssueKindDto.unreadable => Icons.broken_image_outlined,
};

String _displayPath(String path) =>
    path.trim().isEmpty ? L10n.tr('（没有文件路径）', '(No file path)') : path;

String _trackTech({
  required String? format,
  required String? codec,
  required int? bitrateKbps,
  required int? bitDepth,
  required int? sampleRate,
  required int sizeBytes,
  required int durationMs,
}) {
  final parts = <String>[];
  if (format != null && format.isNotEmpty) {
    parts.add(format);
  } else if (codec != null && codec.isNotEmpty) {
    parts.add(codec.toUpperCase());
  }
  if (bitrateKbps != null && bitrateKbps > 0) {
    parts.add('$bitrateKbps kbps');
  }
  if (bitDepth != null && format == null) {
    parts.add('$bitDepth bit');
  }
  if (sampleRate != null && sampleRate > 0 && format == null) {
    parts.add(_sampleRate(sampleRate));
  }
  if (sizeBytes > 0) parts.add(formatBytes(sizeBytes));
  if (durationMs > 0) parts.add(_duration(durationMs));
  return parts.join(' · ');
}

String _sampleRate(int hz) => hz % 1000 == 0
    ? '${hz ~/ 1000} kHz'
    : '${(hz / 1000).toStringAsFixed(1)} kHz';

String _duration(int ms) {
  final total = ms ~/ 1000;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  if (minutes >= 60) {
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return '$hours:${rest.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
