// 正在播放页歌词视图的 AI 翻译状态与快捷按钮（复用 SQLite 永久缓存）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart' show LyricsDto, LyricsFormatDto;
import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../settings/lyrics_translation_page.dart';
import '../sources/common.dart';
import 'lyrics_parser.dart';

/// 按曲目查询 SQLite 中已缓存的 AI 歌词翻译；在未初始化 Rust FFI 的独立测试中静默返回 `null`。
final lyricsAiTranslationProvider = FutureProvider.autoDispose
    .family<core.TrackLyricsTranslationDto?, int>((ref, trackId) async {
      try {
        return await core.cachedTrackLyricsTranslation(trackId: trackId);
      } catch (_) {
        return null;
      }
    });

/// 本次会话中被用户临时隐藏 AI 译文的曲目集合（不删除 SQLite 缓存）。
class _HiddenTracksNotifier extends Notifier<Set<int>> {
  @override
  Set<int> build() => const {};

  void setHidden(int trackId, bool hidden) {
    final next = {...state};
    if (hidden) {
      next.add(trackId);
    } else {
      next.remove(trackId);
    }
    state = next;
  }
}

final lyricsAiHiddenTracksProvider =
    NotifierProvider<_HiddenTracksNotifier, Set<int>>(
      _HiddenTracksNotifier.new,
    );

/// 将缓存/实时返回的翻译 LRC 合并解析为可直接渲染的双语 [ParsedLyrics]。
ParsedLyrics parseAiTranslatedLyrics(
  ParsedLyrics original,
  core.TrackLyricsTranslationDto translation,
) {
  final reparsed = ParsedLyrics.parse(
    LyricsDto(
      format: original.synced ? LyricsFormatDto.lrc : LyricsFormatDto.plain,
      content: translation.translatedLrc,
      source: '${original.source} · AI',
      offsetMs: original.offsetMs,
      confidence: 1.0,
    ),
  );
  return reparsed.isEmpty ? original : reparsed;
}

/// 歌词视图右下角轻量 AI 翻译切换/触发按钮。
///
/// - 尚未缓存时点击：触发 `translateTrackLyrics` 并写入永久 SQLite 缓存；
/// - 已有缓存时点击：在“原歌词”与“AI 双语译文”之间即时切换；
/// - 长按或点击菜单：支持强制重译、切换目标语言或打开 AI 翻译设置页。
class LyricsAiTranslateButton extends ConsumerStatefulWidget {
  const LyricsAiTranslateButton({
    super.key,
    required this.trackId,
    required this.hasCached,
    required this.active,
  });

  final int trackId;
  final bool hasCached;
  final bool active;

  @override
  ConsumerState<LyricsAiTranslateButton> createState() =>
      _LyricsAiTranslateButtonState();
}

class _LyricsAiTranslateButtonState
    extends ConsumerState<LyricsAiTranslateButton> {
  bool _busy = false;

  Future<void> _translate({
    String? targetLang,
    bool forceRefresh = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await core.translateTrackLyrics(
        trackId: widget.trackId,
        targetLang: targetLang,
        forceRefresh: forceRefresh,
      );
      ref
          .read(lyricsAiHiddenTracksProvider.notifier)
          .setHidden(widget.trackId, false);
      ref.invalidate(lyricsAiTranslationProvider(widget.trackId));
      if (mounted && !result.fromCache) {
        showFeatureSnack(
          context,
          L10n.tr(
            '翻译完成（${result.model}，已缓存）',
            'Translated (${result.model}, cached)',
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final reason = describeCoreErrorDetail(e);
        showFeatureSnack(
          context,
          L10n.tr(
            'AI 翻译失败（可在设置 → 高级 → AI 歌词翻译 中配置）：$reason',
            'AI translation failed (configure in Settings → Advanced → AI Lyrics Translation): $reason',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showMenu(BuildContext context) async {
    final l10n = context.l10n;
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final offset = box.localToGlobal(Offset.zero, ancestor: overlay);
    final rect = RelativeRect.fromRect(
      offset & box.size,
      Offset.zero & overlay.size,
    );
    final chosen = await showMenu<String>(
      context: context,
      position: rect,
      items: [
        PopupMenuItem(
          value: '__retranslate__',
          child: Text(l10n.pick('重新翻译', 'Re-translate')),
        ),
        for (final (code, zh, en) in kLyricsTargetLanguages.take(5))
          PopupMenuItem(
            value: 'lang:$code',
            child: Text(
              l10n.pick('译为 $zh ($code)', 'Translate to $en ($code)'),
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: '__settings__',
          child: Text(l10n.pick('AI 翻译设置…', 'Translation Settings…')),
        ),
      ],
    );
    if (!context.mounted || chosen == null) return;
    if (chosen == '__retranslate__') {
      await _translate(forceRefresh: true);
    } else if (chosen.startsWith('lang:')) {
      await _translate(targetLang: chosen.substring(5), forceRefresh: false);
    } else if (chosen == '__settings__') {
      await Navigator.of(context).push(LyricsTranslationPage.route());
      ref.invalidate(lyricsAiTranslationProvider(widget.trackId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final l10n = context.l10n;
    final fg = widget.active ? colors.accent : colors.onSurfaceVariant;
    final tooltip = widget.hasCached
        ? (widget.active
              ? l10n.pick(
                  '隐藏 AI 翻译（长按更多）',
                  'Hide AI translation (hold for menu)',
                )
              : l10n.pick(
                  '显示 AI 翻译（长按更多）',
                  'Show AI translation (hold for menu)',
                ))
        : l10n.pick(
            'AI 翻译歌词（长按选语言/设置）',
            'AI translate lyrics (hold for options)',
          );

    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surfaceElevated.withValues(alpha: 0.92),
        elevation: 2,
        borderRadius: BorderRadius.circular(LekisRadius.pill),
        child: InkWell(
          key: const ValueKey('lyrics.ai-translate'),
          borderRadius: BorderRadius.circular(LekisRadius.pill),
          onTap: _busy
              ? null
              : () {
                  if (widget.hasCached) {
                    ref
                        .read(lyricsAiHiddenTracksProvider.notifier)
                        .setHidden(widget.trackId, widget.active);
                  } else {
                    _translate();
                  }
                },
          onLongPress: _busy ? null : () => _showMenu(context),
          onSecondaryTap: _busy ? null : () => _showMenu(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.sm,
              vertical: LekisSpacing.xs,
            ),
            child: _busy
                ? SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accent,
                    ),
                  )
                : Icon(Icons.translate_rounded, size: 16, color: fg),
          ),
        ),
      ),
    );
  }
}
