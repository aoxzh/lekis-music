part of 'command_palette.dart';

bool _shortcutsOpen = false;

/// 打开键盘快捷键速查表（支持直接跳转自定义编辑器）。
Future<void> showKeyboardShortcutsDialog(BuildContext context) async {
  if (_shortcutsOpen) return;
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  if (nav == null) return;
  _shortcutsOpen = true;
  var openEditor = false;
  try {
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final mod = isMac ? '⌘' : 'Ctrl';

    await showLekisPanel<void>(
      nav.context,
      builder: (dialog) => Consumer(
        builder: (dialog, ref, _) {
          final l10n = dialog.l10n;
          final theme = Theme.of(dialog);
          final scheme = theme.colorScheme;
          final cfg = ref.watch(desktopShortcutsProvider);
          String keyOf(DesktopShortcutAction a) =>
              cfg.bindingFor(a).displayLabel(isMac: isMac);

          final groups = <(String, List<(String, String)>)>[
            (
              l10n.pick('播放控制', 'Playback', zhTw: '播放控制', ja: '再生コントロール'),
              [
                (
                  keyOf(DesktopShortcutAction.playPause),
                  DesktopShortcutAction.playPause.label(l10n),
                ),
                (
                  keyOf(DesktopShortcutAction.nextTrack),
                  DesktopShortcutAction.nextTrack.label(l10n),
                ),
                (
                  keyOf(DesktopShortcutAction.previousTrack),
                  DesktopShortcutAction.previousTrack.label(l10n),
                ),
                (
                  keyOf(DesktopShortcutAction.seekForward),
                  DesktopShortcutAction.seekForward.label(l10n),
                ),
                (
                  keyOf(DesktopShortcutAction.seekBackward),
                  DesktopShortcutAction.seekBackward.label(l10n),
                ),
                (
                  '${keyOf(DesktopShortcutAction.volumeUp)} / ${keyOf(DesktopShortcutAction.volumeDown)}',
                  l10n.pick(
                    '增大 / 减小音量',
                    'Volume up / down',
                    zhTw: '調高 / 調低音量',
                    ja: '音量を上げる / 下げる',
                  ),
                ),
                (
                  keyOf(DesktopShortcutAction.toggleMute),
                  DesktopShortcutAction.toggleMute.label(l10n),
                ),
              ],
            ),
            (
              l10n.pick(
                '导航与模式',
                'Navigation & Modes',
                zhTw: '導覽與模式',
                ja: 'ナビゲーションとモード',
              ),
              [
                (
                  keyOf(DesktopShortcutAction.commandPalette),
                  DesktopShortcutAction.commandPalette.label(l10n),
                ),
                (
                  keyOf(DesktopShortcutAction.fullscreenStage),
                  DesktopShortcutAction.fullscreenStage.label(l10n),
                ),
                (
                  '$mod + F',
                  l10n.pick(
                    '搜索页 / 设置页聚焦搜索框',
                    'Focus search field',
                    zhTw: '搜尋頁 / 設定頁聚焦搜尋框',
                    ja: '検索フィールドにフォーカス',
                  ),
                ),
                (
                  '${keyOf(DesktopShortcutAction.showShortcuts)} / ?',
                  DesktopShortcutAction.showShortcuts.label(l10n),
                ),
                (
                  'Esc',
                  l10n.pick(
                    '关闭当前弹层或退出全屏',
                    'Close overlay or exit fullscreen',
                    zhTw: '關閉目前彈層或退出全螢幕',
                    ja: 'オーバーレイを閉じる / 全画面終了',
                  ),
                ),
              ],
            ),
            (
              l10n.pick(
                '全局系统热键',
                'Global System Hotkeys',
                zhTw: '全域系統熱鍵',
                ja: 'グローバルホットキー',
              ),
              [
                for (final a in const [
                  DesktopShortcutAction.globalPlayPause,
                  DesktopShortcutAction.globalNextTrack,
                  DesktopShortcutAction.globalPreviousTrack,
                  DesktopShortcutAction.globalToggleWindow,
                ])
                  (keyOf(a), a.label(l10n)),
              ],
            ),
          ];

          return LekisPanel(
            title: l10n.pick(
              '键盘快捷键',
              'Keyboard Shortcuts',
              zhTw: '鍵盤快速鍵',
              ja: 'キーボードショートカット',
            ),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var g = 0; g < groups.length; g++) ...[
                  if (g > 0) const SizedBox(height: LekisSpacing.md),
                  Text(
                    groups[g].$1,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: LekisSpacing.xs),
                  for (final row in groups[g].$2)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              row.$2,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          const SizedBox(width: LekisSpacing.md),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: LekisSpacing.sm,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(
                                LekisRadius.xs,
                              ),
                              border: Border.all(
                                color: scheme.outlineVariant,
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              row.$1,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                fontFeatures: LekisText.tabularFigures,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: () {
                  openEditor = true;
                  Navigator.of(dialog).pop();
                },
                label: Text(
                  l10n.pick('自定义快捷键', 'Customize', zhTw: '自訂快速鍵', ja: 'カスタマイズ'),
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialog).pop(),
                child: Text(l10n.pick('知道了', 'Got it', zhTw: '知道了', ja: '了解')),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    _shortcutsOpen = false;
  }
  if (openEditor && nav.mounted) {
    await showShortcutsEditorDialog(nav.context);
  }
}
