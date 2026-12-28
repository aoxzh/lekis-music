// 可自定义桌面快捷键管理器（应用内 + 全局热键，支持冲突检测、录制与重置）。
//
// 持久化到核心设置的 JSON（`SettingKeys.desktopShortcuts`），应用内快捷键
// 立即生效于 [PlayerShortcuts]，全局热键规格保存为标准化字串供 Wave 2 Rust
// `global_hotkeys.rs` 直接加载。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import '../../rust/api/global_hotkeys.dart' as hotkeys;
import '../../rust/frb_generated.dart' show RustLib;
import '../../theme/theme.dart';
import '../../widgets/adaptive_panel.dart';
import 'settings_providers.dart';
import 'widgets/settings_widgets.dart';

/// 可自定义快捷键对应的动作。
enum DesktopShortcutAction {
  playPause(isGlobal: false),
  nextTrack(isGlobal: false),
  previousTrack(isGlobal: false),
  seekForward(isGlobal: false),
  seekBackward(isGlobal: false),
  volumeUp(isGlobal: false),
  volumeDown(isGlobal: false),
  toggleMute(isGlobal: false),
  commandPalette(isGlobal: false),
  fullscreenStage(isGlobal: false),
  showShortcuts(isGlobal: false),
  globalPlayPause(isGlobal: true),
  globalNextTrack(isGlobal: true),
  globalPreviousTrack(isGlobal: true),
  globalToggleWindow(isGlobal: true);

  const DesktopShortcutAction({required this.isGlobal});

  final bool isGlobal;

  String label(L10n l10n) => switch (this) {
    DesktopShortcutAction.playPause => l10n.pick(
      '播放 / 暂停',
      'Play / Pause',
      zhTw: '播放 / 暫停',
      ja: '再生 / 一時停止',
    ),
    DesktopShortcutAction.nextTrack => l10n.pick(
      '下一首',
      'Next track',
      zhTw: '下一首',
      ja: '次の曲',
    ),
    DesktopShortcutAction.previousTrack => l10n.pick(
      '上一首',
      'Previous track',
      zhTw: '上一首',
      ja: '前の曲',
    ),
    DesktopShortcutAction.seekForward => l10n.pick(
      '快进 10 秒',
      'Seek forward 10s',
      zhTw: '快轉 10 秒',
      ja: '10 秒進む',
    ),
    DesktopShortcutAction.seekBackward => l10n.pick(
      '快退 10 秒',
      'Seek backward 10s',
      zhTw: '倒轉 10 秒',
      ja: '10 秒戻る',
    ),
    DesktopShortcutAction.volumeUp => l10n.pick(
      '增大音量 +5%',
      'Volume up +5%',
      zhTw: '調高音量 +5%',
      ja: '音量を上げる +5%',
    ),
    DesktopShortcutAction.volumeDown => l10n.pick(
      '减小音量 -5%',
      'Volume down -5%',
      zhTw: '調低音量 -5%',
      ja: '音量を下げる -5%',
    ),
    DesktopShortcutAction.toggleMute => l10n.pick(
      '静音 / 取消静音',
      'Mute / Unmute',
      zhTw: '靜音 / 取消靜音',
      ja: 'ミュート / 解除',
    ),
    DesktopShortcutAction.commandPalette => l10n.pick(
      '打开快捷命令面板',
      'Open Command Palette',
      zhTw: '開啟快捷命令面板',
      ja: 'コマンドパレットを開く',
    ),
    DesktopShortcutAction.fullscreenStage => l10n.pick(
      '进入 / 退出全屏舞台',
      'Toggle Fullscreen Stage',
      zhTw: '進入 / 退出全螢幕舞台',
      ja: '全画面ステージを切り替え',
    ),
    DesktopShortcutAction.showShortcuts => l10n.pick(
      '查看快捷键速查表',
      'Show Shortcuts Reference',
      zhTw: '檢視快速鍵速查表',
      ja: 'ショートカット一覧を表示',
    ),
    DesktopShortcutAction.globalPlayPause => l10n.pick(
      '全局播放 / 暂停',
      'Global Play / Pause',
      zhTw: '全域播放 / 暫停',
      ja: 'グローバル再生 / 一時停止',
    ),
    DesktopShortcutAction.globalNextTrack => l10n.pick(
      '全局下一首',
      'Global Next Track',
      zhTw: '全域下一首',
      ja: 'グローバル次の曲',
    ),
    DesktopShortcutAction.globalPreviousTrack => l10n.pick(
      '全局上一首',
      'Global Previous Track',
      zhTw: '全域上一首',
      ja: 'グローバル前の曲',
    ),
    DesktopShortcutAction.globalToggleWindow => l10n.pick(
      '全局唤起 / 隐藏窗口',
      'Global Show / Hide Window',
      zhTw: '全域喚起 / 隱藏視窗',
      ja: 'グローバルウィンドウ表示切替',
    ),
  };
}

/// 单个键盘快捷键绑定。
@immutable
class ShortcutBinding {
  const ShortcutBinding({
    required this.keyId,
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
  });

  final int keyId;
  final bool ctrl;
  final bool alt;
  final bool shift;
  final bool meta;

  LogicalKeyboardKey get logicalKey =>
      LogicalKeyboardKey.findKeyByKeyId(keyId) ?? LogicalKeyboardKey(keyId);

  SingleActivator toActivator() => SingleActivator(
    logicalKey,
    control: ctrl,
    alt: alt,
    shift: shift,
    meta: meta,
  );

  bool get hasModifier => ctrl || alt || shift || meta;

  /// 用于展示给用户的可读按键文本（按平台渲染 `⌘`/`Ctrl` 等）。
  String displayLabel({bool? isMac}) {
    final mac = isMac ?? (defaultTargetPlatform == TargetPlatform.macOS);
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (alt) mac ? '⌥' : 'Alt',
      if (shift) 'Shift',
      if (meta) mac ? '⌘' : 'Super',
      _keyLabel(logicalKey),
    ];
    return parts.join(' + ');
  }

  /// 跨进程/Rust 全局热键标准规格字符串（如 `Ctrl+Alt+P`、`Cmd+Option+Right`）。
  String toSpec() {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      if (meta) 'Cmd',
      _keySpecToken(logicalKey),
    ];
    return parts.join('+');
  }

  Map<String, Object> toJson() => {
    'keyId': keyId,
    'ctrl': ctrl,
    'alt': alt,
    'shift': shift,
    'meta': meta,
    'spec': toSpec(),
  };

  static ShortcutBinding? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final keyId = raw['keyId'];
    if (keyId is! int) return null;
    return ShortcutBinding(
      keyId: keyId,
      ctrl: raw['ctrl'] == true,
      alt: raw['alt'] == true,
      shift: raw['shift'] == true,
      meta: raw['meta'] == true,
    );
  }

  bool sameCombination(ShortcutBinding other) =>
      keyId == other.keyId &&
      ctrl == other.ctrl &&
      alt == other.alt &&
      shift == other.shift &&
      meta == other.meta;

  @override
  bool operator ==(Object other) =>
      other is ShortcutBinding && sameCombination(other);

  @override
  int get hashCode => Object.hash(keyId, ctrl, alt, shift, meta);
}

String _keyLabel(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.space) return 'Space';
  if (key == LogicalKeyboardKey.arrowLeft) return '←';
  if (key == LogicalKeyboardKey.arrowRight) return '→';
  if (key == LogicalKeyboardKey.arrowUp) return '↑';
  if (key == LogicalKeyboardKey.arrowDown) return '↓';
  if (key == LogicalKeyboardKey.slash) return '/';
  if (key == LogicalKeyboardKey.escape) return 'Esc';
  if (key == LogicalKeyboardKey.enter) return 'Enter';
  final label = key.keyLabel.trim();
  if (label.isNotEmpty) return label.toUpperCase();
  return key.debugName ?? 'Key';
}

String _keySpecToken(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.space) return 'Space';
  if (key == LogicalKeyboardKey.arrowLeft) return 'Left';
  if (key == LogicalKeyboardKey.arrowRight) return 'Right';
  if (key == LogicalKeyboardKey.arrowUp) return 'Up';
  if (key == LogicalKeyboardKey.arrowDown) return 'Down';
  if (key == LogicalKeyboardKey.slash) return 'Slash';
  final label = key.keyLabel.trim();
  if (label.isNotEmpty) return label.toUpperCase();
  return key.debugName ?? 'Key';
}

/// 全部桌面快捷键配置快照。
@immutable
class DesktopShortcutConfig {
  const DesktopShortcutConfig(this.bindings);

  final Map<DesktopShortcutAction, ShortcutBinding> bindings;

  static DesktopShortcutConfig defaults({bool? isMac}) {
    final mac = isMac ?? (defaultTargetPlatform == TargetPlatform.macOS);
    ShortcutBinding primary(LogicalKeyboardKey key) =>
        ShortcutBinding(keyId: key.keyId, ctrl: !mac, meta: mac);
    return DesktopShortcutConfig({
      DesktopShortcutAction.playPause: ShortcutBinding(
        keyId: LogicalKeyboardKey.space.keyId,
      ),
      DesktopShortcutAction.nextTrack: primary(LogicalKeyboardKey.arrowRight),
      DesktopShortcutAction.previousTrack: primary(
        LogicalKeyboardKey.arrowLeft,
      ),
      DesktopShortcutAction.seekForward: ShortcutBinding(
        keyId: LogicalKeyboardKey.arrowRight.keyId,
        shift: true,
      ),
      DesktopShortcutAction.seekBackward: ShortcutBinding(
        keyId: LogicalKeyboardKey.arrowLeft.keyId,
        shift: true,
      ),
      DesktopShortcutAction.volumeUp: primary(LogicalKeyboardKey.arrowUp),
      DesktopShortcutAction.volumeDown: primary(LogicalKeyboardKey.arrowDown),
      DesktopShortcutAction.toggleMute: ShortcutBinding(
        keyId: LogicalKeyboardKey.keyM.keyId,
      ),
      DesktopShortcutAction.commandPalette: primary(LogicalKeyboardKey.keyK),
      DesktopShortcutAction.fullscreenStage: ShortcutBinding(
        keyId: LogicalKeyboardKey.f11.keyId,
      ),
      DesktopShortcutAction.showShortcuts: primary(LogicalKeyboardKey.slash),
      DesktopShortcutAction.globalPlayPause: ShortcutBinding(
        keyId: LogicalKeyboardKey.keyP.keyId,
        ctrl: !mac,
        meta: mac,
        alt: true,
      ),
      DesktopShortcutAction.globalNextTrack: ShortcutBinding(
        keyId: LogicalKeyboardKey.arrowRight.keyId,
        ctrl: !mac,
        meta: mac,
        alt: true,
      ),
      DesktopShortcutAction.globalPreviousTrack: ShortcutBinding(
        keyId: LogicalKeyboardKey.arrowLeft.keyId,
        ctrl: !mac,
        meta: mac,
        alt: true,
      ),
      DesktopShortcutAction.globalToggleWindow: ShortcutBinding(
        keyId: LogicalKeyboardKey.keyL.keyId,
        ctrl: !mac,
        meta: mac,
        alt: true,
      ),
    });
  }

  ShortcutBinding bindingFor(DesktopShortcutAction action) =>
      bindings[action] ?? defaults().bindings[action]!;

  /// 检查 [candidate] 在同作用域（应用内 / 全局）是否与其它动作冲突。
  DesktopShortcutAction? findConflict(
    DesktopShortcutAction target,
    ShortcutBinding candidate,
  ) {
    for (final entry in bindings.entries) {
      if (entry.key == target) continue;
      if (entry.key.isGlobal != target.isGlobal) continue;
      if (entry.value.sameCombination(candidate)) return entry.key;
    }
    return null;
  }

  bool get isDefault {
    final def = defaults();
    for (final action in DesktopShortcutAction.values) {
      if (bindingFor(action) != def.bindingFor(action)) return false;
    }
    return true;
  }

  DesktopShortcutConfig copyWithBinding(
    DesktopShortcutAction action,
    ShortcutBinding binding,
  ) => DesktopShortcutConfig({...bindings, action: binding});

  String encodeJson() {
    final map = <String, Object>{
      for (final entry in bindings.entries)
        entry.key.name: entry.value.toJson(),
    };
    return jsonEncode(map);
  }

  static DesktopShortcutConfig decodeJson(String raw) {
    final base = Map<DesktopShortcutAction, ShortcutBinding>.of(
      defaults().bindings,
    );
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final action in DesktopShortcutAction.values) {
          final parsed = ShortcutBinding.fromJson(decoded[action.name]);
          if (parsed != null) base[action] = parsed;
        }
      }
    } catch (_) {}
    return DesktopShortcutConfig(base);
  }
}

/// 将 [DesktopShortcutConfig] 中的全局热键列表同步并热重载到 Rust 系统热键注册表，
/// 同时保留不冲突的内置辅助动作（如桌面歌词显隐/锁定与红心收藏）。
void syncGlobalHotkeysToRust(DesktopShortcutConfig config) {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.windows &&
          defaultTargetPlatform != TargetPlatform.macOS &&
          defaultTargetPlatform != TargetPlatform.linux)) {
    return;
  }
  if (!RustLib.instance.initialized) return;

  final configured = <hotkeys.GlobalHotkeyBindingDto>[
    hotkeys.GlobalHotkeyBindingDto(
      action: 'play_pause',
      spec: config.bindingFor(DesktopShortcutAction.globalPlayPause).toSpec(),
    ),
    hotkeys.GlobalHotkeyBindingDto(
      action: 'next',
      spec: config.bindingFor(DesktopShortcutAction.globalNextTrack).toSpec(),
    ),
    hotkeys.GlobalHotkeyBindingDto(
      action: 'previous',
      spec: config
          .bindingFor(DesktopShortcutAction.globalPreviousTrack)
          .toSpec(),
    ),
    hotkeys.GlobalHotkeyBindingDto(
      action: 'toggle_window',
      spec: config
          .bindingFor(DesktopShortcutAction.globalToggleWindow)
          .toSpec(),
    ),
  ];

  final managedActions = {for (final b in configured) b.action};
  final usedSpecs = {for (final b in configured) b.spec.toLowerCase()};

  try {
    final existing = hotkeys.getGlobalHotkeys();
    for (final item in existing) {
      if (managedActions.contains(item.action)) continue;
      if (usedSpecs.contains(item.spec.toLowerCase())) continue;
      configured.add(item);
      usedSpecs.add(item.spec.toLowerCase());
    }
  } catch (_) {}

  hotkeys.setGlobalHotkeys(bindings: configured);
}

final desktopShortcutsProvider =
    NotifierProvider<DesktopShortcutsNotifier, DesktopShortcutConfig>(
      DesktopShortcutsNotifier.new,
    );

class DesktopShortcutsNotifier extends Notifier<DesktopShortcutConfig> {
  bool _loaded = false;
  bool _userEdited = false;

  @override
  DesktopShortcutConfig build() {
    if (!_loaded) {
      _loaded = true;
      unawaited(_restoreFromCore());
    }
    return DesktopShortcutConfig.defaults();
  }

  /// Hydrates a restored shortcut configuration without writing back to storage.
  void adopt(DesktopShortcutConfig config) {
    _userEdited = true;
    _loaded = true;
    state = config;
    try {
      syncGlobalHotkeysToRust(config);
    } catch (_) {}
  }

  Future<void> _restoreFromCore() async {
    try {
      final raw = await core.getSetting(key: SettingKeys.desktopShortcuts);
      if (!ref.mounted || _userEdited) return;
      if (raw != null && raw.isNotEmpty) {
        final decoded = DesktopShortcutConfig.decodeJson(raw);
        if (!ref.mounted || _userEdited) return;
        state = decoded;
        try {
          syncGlobalHotkeysToRust(decoded);
        } catch (_) {}
      }
    } catch (_) {
      // 测试环境或桥接尚未初始化时保持默认快捷键。
    }
  }

  Future<void> setBinding(
    DesktopShortcutAction action,
    ShortcutBinding binding, {
    DesktopShortcutAction? swapWith,
  }) async {
    _userEdited = true;
    final previous = state;
    var next = state.copyWithBinding(action, binding);
    if (swapWith != null) {
      next = next.copyWithBinding(swapWith, state.bindingFor(action));
    }
    final touchesGlobal = action.isGlobal || (swapWith?.isGlobal ?? false);
    state = next;
    try {
      if (touchesGlobal) {
        syncGlobalHotkeysToRust(next);
      }
      await core.setSetting(
        key: SettingKeys.desktopShortcuts,
        value: next.encodeJson(),
      );
    } catch (_) {
      state = previous;
      if (touchesGlobal) {
        try {
          syncGlobalHotkeysToRust(previous);
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> resetAction(DesktopShortcutAction action) =>
      setBinding(action, DesktopShortcutConfig.defaults().bindingFor(action));

  Future<void> resetAll() async {
    _userEdited = true;
    final previous = state;
    final next = DesktopShortcutConfig.defaults();
    state = next;
    try {
      if (RustLib.instance.initialized) {
        hotkeys.resetGlobalHotkeys();
        syncGlobalHotkeysToRust(next);
      }
      await core.setSetting(
        key: SettingKeys.desktopShortcuts,
        value: next.encodeJson(),
      );
    } catch (_) {
      state = previous;
      try {
        syncGlobalHotkeysToRust(previous);
      } catch (_) {}
      rethrow;
    }
  }
}

bool _isModifierKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.control ||
    key == LogicalKeyboardKey.controlLeft ||
    key == LogicalKeyboardKey.controlRight ||
    key == LogicalKeyboardKey.shift ||
    key == LogicalKeyboardKey.shiftLeft ||
    key == LogicalKeyboardKey.shiftRight ||
    key == LogicalKeyboardKey.alt ||
    key == LogicalKeyboardKey.altLeft ||
    key == LogicalKeyboardKey.altRight ||
    key == LogicalKeyboardKey.meta ||
    key == LogicalKeyboardKey.metaLeft ||
    key == LogicalKeyboardKey.metaRight;

/// 打开桌面快捷键自定义管理器对话框。
Future<void> showShortcutsEditorDialog(BuildContext context) {
  return showLekisPanel<void>(
    context,
    builder: (_) => const _ShortcutsEditorPanel(),
  );
}

class _ShortcutsEditorPanel extends ConsumerStatefulWidget {
  const _ShortcutsEditorPanel();

  @override
  ConsumerState<_ShortcutsEditorPanel> createState() =>
      _ShortcutsEditorPanelState();
}

class _ShortcutsEditorPanelState extends ConsumerState<_ShortcutsEditorPanel> {
  DesktopShortcutAction? _recording;
  ShortcutBinding? _pendingCandidate;
  DesktopShortcutAction? _conflictAction;
  String? _notice;
  final FocusNode _captureFocus = FocusNode(debugLabel: 'shortcut-capture');

  @override
  void dispose() {
    _captureFocus.dispose();
    super.dispose();
  }

  void _startRecording(DesktopShortcutAction action) {
    setState(() {
      _recording = action;
      _pendingCandidate = null;
      _conflictAction = null;
      _notice = null;
    });
    _captureFocus.requestFocus();
  }

  void _cancelRecording() {
    setState(() {
      _recording = null;
      _pendingCandidate = null;
      _conflictAction = null;
    });
  }

  KeyEventResult _handleCaptureKey(FocusNode _, KeyEvent event) {
    final action = _recording;
    if (action == null || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _cancelRecording();
      return KeyEventResult.handled;
    }
    if (_isModifierKey(key)) return KeyEventResult.handled;

    final hw = HardwareKeyboard.instance;
    final candidate = ShortcutBinding(
      keyId: key.keyId,
      ctrl: hw.isControlPressed,
      alt: hw.isAltPressed,
      shift: hw.isShiftPressed,
      meta: hw.isMetaPressed,
    );

    if (action.isGlobal && !candidate.hasModifier) {
      setState(() {
        _notice = context.l10n.pick(
          '全局热键至少需要一个修饰键（Ctrl / Alt / Shift / ⌘）。',
          'Global hotkeys require at least one modifier key (Ctrl / Alt / Shift / ⌘).',
          zhTw: '全域熱鍵至少需要一個修飾鍵（Ctrl / Alt / Shift / ⌘）。',
          ja: 'グローバルホットキーには修飾キー（Ctrl / Alt / Shift / ⌘）が 1 つ以上必要です。',
        );
      });
      return KeyEventResult.handled;
    }

    final config = ref.read(desktopShortcutsProvider);
    final conflict = config.findConflict(action, candidate);
    if (conflict != null) {
      setState(() {
        _pendingCandidate = candidate;
        _conflictAction = conflict;
        _notice = null;
      });
      return KeyEventResult.handled;
    }

    unawaited(_applyBinding(action, candidate));
    return KeyEventResult.handled;
  }

  Future<void> _applyBinding(
    DesktopShortcutAction action,
    ShortcutBinding binding, {
    DesktopShortcutAction? swapWith,
  }) async {
    try {
      await ref
          .read(desktopShortcutsProvider.notifier)
          .setBinding(action, binding, swapWith: swapWith);
      if (mounted) {
        setState(() {
          _recording = null;
          _pendingCandidate = null;
          _conflictAction = null;
          _notice = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _notice = '$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final config = ref.watch(desktopShortcutsProvider);
    final defaults = DesktopShortcutConfig.defaults();

    final inApp = DesktopShortcutAction.values
        .where((a) => !a.isGlobal)
        .toList(growable: false);
    final global = DesktopShortcutAction.values
        .where((a) => a.isGlobal)
        .toList(growable: false);

    Widget buildRow(DesktopShortcutAction action) {
      final current = config.bindingFor(action);
      final isDefault = current == defaults.bindingFor(action);
      final recording = _recording == action;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                action.label(l10n),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            const SizedBox(width: LekisSpacing.sm),
            OutlinedButton(
              key: ValueKey('shortcut-bind.${action.name}'),
              style: recording
                  ? OutlinedButton.styleFrom(
                      side: BorderSide(color: scheme.primary, width: 1.5),
                    )
                  : null,
              onPressed: () =>
                  recording ? _cancelRecording() : _startRecording(action),
              child: Text(
                recording
                    ? l10n.pick(
                        '请按键… (Esc 取消)',
                        'Press keys… (Esc)',
                        zhTw: '請按鍵… (Esc 取消)',
                        ja: 'キーを入力… (Esc)',
                      )
                    : current.displayLabel(),
                style: const TextStyle(fontFeatures: LekisText.tabularFigures),
              ),
            ),
            if (!isDefault)
              IconButton(
                tooltip: l10n.pick(
                  '恢复默认',
                  'Reset to default',
                  zhTw: '還原預設',
                  ja: 'デフォルトに戻す',
                ),
                style: LekisButtonStyles.compactIcon(context),
                onPressed: () => unawaited(
                  ref
                      .read(desktopShortcutsProvider.notifier)
                      .resetAction(action),
                ),
                icon: const Icon(Icons.restart_alt_rounded),
              ),
          ],
        ),
      );
    }

    return Focus(
      focusNode: _captureFocus,
      onKeyEvent: _handleCaptureKey,
      child: LekisPanel(
        title: l10n.pick(
          '自定义键盘快捷键',
          'Customize Keyboard Shortcuts',
          zhTw: '自訂鍵盤快速鍵',
          ja: 'キーボードショートカット設定',
        ),
        subtitle: l10n.pick(
          '点击任意按键按钮后直接按下新组合键即可修改，应用内快捷键实时生效',
          'Click any binding and press a new key combination; in-app shortcuts update immediately',
          zhTw: '點選任意按鍵按鈕後直接按下新組合鍵即可修改，應用程式內快速鍵即時生效',
          ja: '割り当てをクリックして新しいキーを押すと変更できます。アプリ内ショートカットは即座に反映されます。',
        ),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_conflictAction != null &&
                _recording != null &&
                _pendingCandidate != null) ...[
              DecoratedBox(
                decoration: settingsPanelDecoration(context)
                    .copyWith(color: scheme.errorContainer),
                child: Padding(
                  padding: const EdgeInsets.all(LekisSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.pick(
                          '按键冲突：${_pendingCandidate!.displayLabel()} 已被「${_conflictAction!.label(l10n)}」占用。',
                          'Conflict: ${_pendingCandidate!.displayLabel()} is already assigned to "${_conflictAction!.label(l10n)}".',
                          zhTw:
                              '按鍵衝突：${_pendingCandidate!.displayLabel()} 已被「${_conflictAction!.label(l10n)}」佔用。',
                          ja: '競合：${_pendingCandidate!.displayLabel()} はすでに「${_conflictAction!.label(l10n)}」に割り当てられています。',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: LekisSpacing.sm),
                      Wrap(
                        spacing: LekisSpacing.sm,
                        children: [
                          FilledButton.tonal(
                            onPressed: () => unawaited(
                              _applyBinding(
                                _recording!,
                                _pendingCandidate!,
                                swapWith: _conflictAction,
                              ),
                            ),
                            child: Text(
                              l10n.pick(
                                '互换两项快捷键',
                                'Swap bindings',
                                zhTw: '互換兩項快速鍵',
                                ja: '割り当てを入れ替える',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _cancelRecording,
                            child: Text(
                              l10n.pick(
                                '取消',
                                'Cancel',
                                zhTw: '取消',
                                ja: 'キャンセル',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: LekisSpacing.md),
            ],
            if (_notice != null) ...[
              Text(
                _notice!,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
              const SizedBox(height: LekisSpacing.sm),
            ],
            Text(
              l10n.pick(
                '应用内快捷键',
                'In-App Shortcuts',
                zhTw: '應用程式內快速鍵',
                ja: 'アプリ内ショートカット',
              ),
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: LekisSpacing.xs),
            for (final action in inApp) buildRow(action),
            const Divider(height: LekisSpacing.xl),
            Text(
              l10n.pick(
                '全局系统热键（Windows / macOS / Linux）',
                'Global System Hotkeys (Windows / macOS / Linux)',
                zhTw: '全域系統熱鍵（Windows / macOS / Linux）',
                ja: 'グローバルホットキー（Windows / macOS / Linux）',
              ),
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: LekisSpacing.xs),
            for (final action in global) buildRow(action),
          ],
        ),
        actions: [
          TextButton(
            onPressed: config.isDefault
                ? null
                : () => unawaited(
                    ref.read(desktopShortcutsProvider.notifier).resetAll(),
                  ),
            child: Text(
              l10n.pick('全部恢复默认', 'Reset All', zhTw: '全部還原預設', ja: 'すべてリセット'),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.pick('完成', 'Done', zhTw: '完成', ja: '完了')),
          ),
        ],
      ),
    );
  }
}
