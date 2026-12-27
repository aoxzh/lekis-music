// Integrated Linux desktop window chrome (CSD) with graceful fallback.
//
// Replaces the bulky, unstyled server-side gray GTK titlebar on standard Linux
// stacking desktops (Cinnamon/Linux Mint, GNOME, KDE Plasma, XFCE, MATE, etc.)
// with a slim Moonlit-Indigo title strip, ambient cover-art tint, custom vector
// window controls, drag-to-move, double-click maximize, system window menu on
// right-click, and native perimeter resize handles (X11 + Wayland).
//
// Framelessness is applied directly by `linux/runner/my_application.cc` via
// `gtk_window_set_decorated(window, FALSE)` before the first frame rather than
// via `window.titleBarStyle = TitleBarStyle.hidden` (which triggers
// cnativeapi's 132 px shadow gutter on non-RGBA X11 windows).
//
// Automatically steps aside on tiling window managers (i3, Sway, Hyprland,
// bspwm, dwm, etc.) or when the user opts out via `LEKIS_NATIVE_TITLEBAR=1` or
// `LEKIS_LINUX_CSD=0`.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../features/now_playing/now_playing_tint.dart';
import '../features/player/player_providers.dart';
import '../l10n/app_l10n.dart';
import '../theme/theme.dart';
import '../widgets/brand_mark.dart';

/// Height of the integrated Linux desktop titlebar in logical pixels.
const double kLinuxTitleBarHeight = 34;

/// Thickness of the invisible perimeter resize strips when unmaximized.
const double _kResizeEdgeSize = 5;
const double _kResizeCornerSize = 10;

/// Known Linux tiling window managers where client-side window buttons are
/// redundant and native WM tiling chrome should stay untouched.
const Set<String> _kTilingWindowManagers = {
  'i3',
  'sway',
  'hyprland',
  'bspwm',
  'dwm',
  'awesome',
  'river',
  'qtile',
  'xmonad',
  'herbstluftwm',
  'leftwm',
  'niri',
  'ratpoison',
  'spectrwm',
};

/// Decides whether the integrated Linux desktop chrome should be active.
///
/// Mirrors `should_use_integrated_chrome()` in `linux/runner/my_application.cc`.
bool shouldUseLinuxIntegratedChrome({
  TargetPlatform? platform,
  Map<String, String>? environment,
}) {
  if (kIsWeb) return false;
  final effectivePlatform = platform ?? defaultTargetPlatform;
  if (effectivePlatform != TargetPlatform.linux) return false;

  final env = environment ?? Platform.environment;

  bool isTruthy(String? value) {
    if (value == null) return false;
    final v = value.trim().toLowerCase();
    return v == '1' || v == 'true' || v == 'yes';
  }

  bool isFalsy(String? value) {
    if (value == null) return false;
    final v = value.trim().toLowerCase();
    return v == '0' || v == 'false' || v == 'no';
  }

  if (isTruthy(env['LEKIS_NATIVE_TITLEBAR'])) return false;
  final csdOverride = env['LEKIS_LINUX_CSD'];
  if (isFalsy(csdOverride)) return false;
  if (isTruthy(csdOverride)) return true;

  for (final key in const [
    'SWAYSOCK',
    'HYPRLAND_INSTANCE_SIGNATURE',
    'I3SOCK',
  ]) {
    final value = env[key];
    if (value != null && value.trim().isNotEmpty) return false;
  }

  for (final key in const [
    'XDG_CURRENT_DESKTOP',
    'XDG_SESSION_DESKTOP',
    'DESKTOP_SESSION',
  ]) {
    final raw = env[key];
    if (raw == null || raw.isEmpty) continue;
    for (final part in raw.split(':')) {
      final token = part.trim().toLowerCase();
      if (_kTilingWindowManagers.contains(token)) return false;
    }
  }

  return true;
}

/// Native window operations needed by [LinuxWindowChrome]. Swapped for a fake
/// in widget tests so no native GTK window is touched there.
abstract interface class LinuxWindowChromeGateway {
  bool get isAttached;
  bool get isFocused;
  bool get isMaximized;
  bool get isFullScreen;

  /// Resolves the app's native window handle (without mutating GTK shadow /
  /// decoration state managed by `my_application.cc`). Returns `true` once
  /// attached.
  bool attach();

  /// Subscribes to window focus / maximize / fullscreen changes and returns
  /// a disposer callback.
  VoidCallback? listen(VoidCallback onChanged);

  void startDragging();
  void startResizing(ResizeEdge edge);
  void toggleMaximize();
  void showSystemMenu(Offset globalPosition);
  void minimize();
  void maximize();
  void unmaximize();
  void close();
}

class _NativeLinuxWindowChromeGateway implements LinuxWindowChromeGateway {
  Window? _window;

  Window? _resolve() {
    if (_window != null) return _window;
    try {
      return _window = WindowManager.instance.getCurrent();
    } catch (_) {
      return null;
    }
  }

  @override
  bool get isAttached => _window != null;

  @override
  bool get isFocused {
    try {
      return _resolve()?.isFocused ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  bool get isMaximized {
    try {
      return _resolve()?.isMaximized ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  bool get isFullScreen {
    try {
      return _resolve()?.isFullScreen ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  bool attach() => _resolve() != null;

  @override
  VoidCallback? listen(VoidCallback onChanged) {
    final w = _resolve();
    if (w == null) return null;
    try {
      final id = w.addListener((event) {
        switch (event) {
          case WindowFocusedEvent():
          case WindowBlurredEvent():
          case WindowMaximizedEvent():
          case WindowRestoredEvent():
          case WindowEnteredFullScreenEvent():
          case WindowExitedFullScreenEvent():
            onChanged();
          default:
            break;
        }
      });
      return () {
        try {
          w.removeListener(id);
        } catch (_) {}
      };
    } catch (_) {
      return null;
    }
  }

  @override
  void startDragging() {
    try {
      _resolve()?.startDragging();
    } catch (_) {}
  }

  @override
  void startResizing(ResizeEdge edge) {
    try {
      _resolve()?.startResizing(edge);
    } catch (_) {}
  }

  @override
  void toggleMaximize() {
    try {
      final w = _resolve();
      if (w == null) return;
      if (!w.performTitleBarDoubleClick()) {
        if (w.isMaximized) {
          w.unmaximize();
        } else {
          w.maximize();
        }
      }
    } catch (_) {}
  }

  @override
  void showSystemMenu(Offset globalPosition) {
    try {
      _resolve()?.showSystemMenu(globalPosition.toNative());
    } catch (_) {}
  }

  @override
  void minimize() {
    try {
      final w = _resolve();
      if (w == null) return;
      if (w.isMinimized) {
        w.restore();
      } else {
        w.minimize();
      }
    } catch (_) {}
  }

  @override
  void maximize() {
    try {
      _resolve()?.maximize();
    } catch (_) {}
  }

  @override
  void unmaximize() {
    try {
      _resolve()?.unmaximize();
    } catch (_) {}
  }

  static const MethodChannel _windowChannel = MethodChannel('lekis/window');

  @override
  void close() {
    try {
      final w = _resolve();
      if (w != null) {
        w.close();
        return;
      }
    } catch (_) {}
    unawaited(
      _windowChannel
          .invokeMethod<void>('closeWindow')
          .catchError((Object _) {}),
    );
  }
}

/// Wraps the full desktop app on Linux with a cohesive integrated titlebar,
/// crisp 1 px outer window frame, and native perimeter resize handles.
///
/// Acts as a zero-overhead passthrough on non-Linux platforms, tiling WMs,
/// or explicit native-titlebar opt-out. When enabled, keeps a stable element
/// tree around [child] so maximizing, restoring, or toggling fullscreen never
/// unmounts stateful descendants.
class LinuxWindowChrome extends ConsumerStatefulWidget {
  const LinuxWindowChrome({
    super.key,
    required this.child,
    this.gateway,
    this.enabledOverride,
  });

  final Widget child;

  /// Test hook: injects a fake window gateway instead of touching GTK.
  @visibleForTesting
  final LinuxWindowChromeGateway? gateway;

  /// Test hook: forces integrated chrome on or off regardless of host OS.
  @visibleForTesting
  final bool? enabledOverride;

  static const Key titleBarKey = ValueKey('linux-titlebar');
  static const Key dragAreaKey = ValueKey('linux-titlebar.drag-area');
  static const Key minimizeKey = ValueKey('linux-titlebar.minimize');
  static const Key maximizeKey = ValueKey('linux-titlebar.maximize');
  static const Key closeKey = ValueKey('linux-titlebar.close');
  static const Key frameBorderKey = ValueKey('linux-window.frame-border');
  static const Key hoverTooltipKey = ValueKey('linux-titlebar.hover-tooltip');

  /// Key for an individual perimeter resize strip (used in widget tests).
  static Key resizeEdgeKey(ResizeEdge edge) =>
      ValueKey('linux-resize.${edge.name}');

  @override
  ConsumerState<LinuxWindowChrome> createState() => _LinuxWindowChromeState();
}

class _LinuxWindowChromeState extends ConsumerState<LinuxWindowChrome> {
  static const Duration _tooltipDelay = Duration(milliseconds: 500);

  late final LinuxWindowChromeGateway _gateway =
      widget.gateway ?? _NativeLinuxWindowChromeGateway();
  VoidCallback? _unlisten;
  bool _retriedPostFrame = false;

  bool _focused = true;
  bool _maximized = false;
  bool _fullScreen = false;

  Timer? _tooltipTimer;
  String? _visibleTooltip;
  double _visibleTooltipRightInset = LekisSpacing.xs;

  bool get _enabled =>
      widget.enabledOverride ?? shouldUseLinuxIntegratedChrome();

  @override
  void initState() {
    super.initState();
    if (_enabled) {
      _tryAttach();
    }
  }

  @override
  void dispose() {
    _tooltipTimer?.cancel();
    _tooltipTimer = null;
    _unlisten?.call();
    _unlisten = null;
    super.dispose();
  }

  void _onButtonHoverChanged(String? label, double rightInset) {
    _tooltipTimer?.cancel();
    _tooltipTimer = null;
    if (label == null || _fullScreen) {
      if (_visibleTooltip != null && mounted) {
        setState(() => _visibleTooltip = null);
      }
      return;
    }
    if (_visibleTooltip != null) {
      // Moving directly between adjacent caption buttons updates immediately.
      if (mounted) {
        setState(() {
          _visibleTooltip = label;
          _visibleTooltipRightInset = rightInset;
        });
      }
      return;
    }
    _tooltipTimer = Timer(_tooltipDelay, () {
      if (!mounted || _fullScreen) return;
      setState(() {
        _visibleTooltip = label;
        _visibleTooltipRightInset = rightInset;
      });
    });
  }

  void _tryAttach() {
    if (!mounted || _unlisten != null) return;
    if (_gateway.attach()) {
      _unlisten = _gateway.listen(_syncWindowState);
      _syncWindowState(notify: false);
      return;
    }
    if (_retriedPostFrame) return;
    _retriedPostFrame = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryAttach());
  }

  void _syncWindowState({bool notify = true}) {
    final focused = _gateway.isFocused;
    final maximized = _gateway.isMaximized;
    final fullScreen = _gateway.isFullScreen;
    if (focused == _focused &&
        maximized == _maximized &&
        fullScreen == _fullScreen) {
      return;
    }
    if (fullScreen) {
      _tooltipTimer?.cancel();
      _tooltipTimer = null;
    }
    if (!notify) {
      _focused = focused;
      _maximized = maximized;
      _fullScreen = fullScreen;
      if (fullScreen) _visibleTooltip = null;
      return;
    }
    if (!mounted) return;
    setState(() {
      _focused = focused;
      _maximized = maximized;
      _fullScreen = fullScreen;
      if (fullScreen) _visibleTooltip = null;
    });
  }

  Widget _resizeEdge({
    required ResizeEdge edge,
    required MouseCursor cursor,
    double? left,
    double? right,
    double? top,
    double? bottom,
    double? width,
    double? height,
  }) => Positioned(
    left: left,
    right: right,
    top: top,
    bottom: bottom,
    width: width,
    height: height,
    child: MouseRegion(
      cursor: cursor,
      child: GestureDetector(
        key: LinuxWindowChrome.resizeEdgeKey(edge),
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => _gateway.startResizing(edge),
      ),
    ),
  );

  List<Widget> _buildResizeEdges() => [
    // Top / bottom / left / right edges (aligned flush with the 5x5 top-right
    // corner so there is no dead gap while keeping the close button effortless).
    _resizeEdge(
      edge: ResizeEdge.top,
      cursor: SystemMouseCursors.resizeUp,
      left: _kResizeCornerSize,
      right: _kResizeEdgeSize,
      top: 0,
      height: _kResizeEdgeSize - 1,
    ),
    _resizeEdge(
      edge: ResizeEdge.bottom,
      cursor: SystemMouseCursors.resizeDown,
      left: _kResizeCornerSize,
      right: _kResizeCornerSize,
      bottom: 0,
      height: _kResizeEdgeSize,
    ),
    _resizeEdge(
      edge: ResizeEdge.left,
      cursor: SystemMouseCursors.resizeLeft,
      left: 0,
      top: _kResizeCornerSize,
      bottom: _kResizeCornerSize,
      width: _kResizeEdgeSize,
    ),
    _resizeEdge(
      edge: ResizeEdge.right,
      cursor: SystemMouseCursors.resizeRight,
      right: 0,
      top: _kResizeEdgeSize,
      bottom: _kResizeCornerSize,
      width: _kResizeEdgeSize,
    ),
    // Corners
    _resizeEdge(
      edge: ResizeEdge.topLeft,
      cursor: SystemMouseCursors.resizeUpLeft,
      left: 0,
      top: 0,
      width: _kResizeCornerSize,
      height: _kResizeCornerSize,
    ),
    _resizeEdge(
      edge: ResizeEdge.topRight,
      cursor: SystemMouseCursors.resizeUpRight,
      right: 0,
      top: 0,
      width: _kResizeEdgeSize,
      height: _kResizeEdgeSize,
    ),
    _resizeEdge(
      edge: ResizeEdge.bottomLeft,
      cursor: SystemMouseCursors.resizeDownLeft,
      left: 0,
      bottom: 0,
      width: _kResizeCornerSize,
      height: _kResizeCornerSize,
    ),
    _resizeEdge(
      edge: ResizeEdge.bottomRight,
      cursor: SystemMouseCursors.resizeDownRight,
      right: 0,
      bottom: 0,
      width: _kResizeCornerSize,
      height: _kResizeCornerSize,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;

    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final borderColor = _focused
        ? colors.outline
        : colors.outline.withValues(alpha: 0.48);
    final showFrameAndResize = !_fullScreen && !_maximized;
    final tooltipText = _fullScreen ? null : _visibleTooltip;

    // Keep one stable `Stack -> Column -> [slot0, Expanded(child)]` structure
    // across maximize, restore, and fullscreen transitions so neither
    // `widget.child` nor `_LinuxTitleBar` loses its element state.
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _fullScreen
                ? const SizedBox.shrink()
                : _LinuxTitleBar(
                    focused: _focused,
                    maximized: _maximized,
                    gateway: _gateway,
                    onButtonHoverChanged: _onButtonHoverChanged,
                  ),
            Expanded(child: widget.child),
          ],
        ),
        if (tooltipText != null)
          Positioned(
            top: kLinuxTitleBarHeight + 4,
            right: _visibleTooltipRightInset,
            child: IgnorePointer(
              child: DecoratedBox(
                key: LinuxWindowChrome.hoverTooltipKey,
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(LekisRadius.xs),
                  border: Border.all(color: colors.outline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.sm,
                    vertical: LekisSpacing.xs,
                  ),
                  child: Text(
                    tooltipText,
                    maxLines: 1,
                    softWrap: false,
                    style: (theme.textTheme.labelSmall ?? LekisText.caption)
                        .copyWith(
                          color: theme.colorScheme.onSurface,
                          decoration: TextDecoration.none,
                        ),
                  ),
                ),
              ),
            ),
          ),
        if (showFrameAndResize) ..._buildResizeEdges(),
        if (showFrameAndResize)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                key: LinuxWindowChrome.frameBorderKey,
                decoration: BoxDecoration(
                  border: Border.all(color: borderColor),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LinuxTitleBar extends ConsumerWidget {
  const _LinuxTitleBar({
    required this.focused,
    required this.maximized,
    required this.gateway,
    required this.onButtonHoverChanged,
  });

  final bool focused;
  final bool maximized;
  final LinuxWindowChromeGateway gateway;
  final void Function(String? label, double rightInset) onButtonHoverChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.lekisColors;
    final isDark = theme.brightness == Brightness.dark;
    final l10n = context.l10n;

    final hasTrack = ref.watch(playbackProvider.select((s) => s.hasTrack));
    final track = hasTrack ? ref.watch(currentTrackProvider).value : null;
    final palette = hasTrack
        ? ref.watch(nowPlayingPaletteProvider(theme.brightness))
        : null;
    final ambientTint = palette != null
        ? Color(0xFF000000 | (palette.primary & 0xFFFFFF))
        : null;

    final baseBg = Color.alphaBlend(
      colors.surfaceElevated.withValues(alpha: isDark ? 0.45 : 0.35),
      scheme.surface,
    );
    final bg = ambientTint != null
        ? Color.alphaBlend(
            ambientTint.withValues(alpha: isDark ? 0.07 : 0.045),
            baseBg,
          )
        : baseBg;
    final bottomLine = ambientTint != null
        ? Color.alphaBlend(
            ambientTint.withValues(alpha: isDark ? 0.20 : 0.14),
            colors.outline.withValues(alpha: 0.72),
          )
        : colors.outline.withValues(alpha: 0.72);

    final fgOpacity = focused ? 0.90 : 0.52;
    final nowPlayingText = track == null
        ? null
        : [
            track.title,
            if (track.artists.isNotEmpty) track.artists.join(' / '),
          ].join(' — ');

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: AnimatedContainer(
        key: LinuxWindowChrome.titleBarKey,
        duration: LekisMotion.normal,
        curve: Curves.easeOutCubic,
        height: kLinuxTitleBarHeight,
        decoration: BoxDecoration(
          color: bg,
          border: Border(bottom: BorderSide(color: bottomLine)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  key: LinuxWindowChrome.dragAreaKey,
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => gateway.startDragging(),
                  onDoubleTap: gateway.toggleMaximize,
                  onSecondaryTapDown: (details) =>
                      gateway.showSystemMenu(details.globalPosition),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final showNowPlaying =
                          nowPlayingText != null && constraints.maxWidth >= 420;
                      final titleWidget = Text(
                        l10n.appName,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style:
                            (theme.textTheme.labelMedium ?? LekisText.caption)
                                .copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0,
                                  color: scheme.onSurface.withValues(
                                    alpha: fgOpacity,
                                  ),
                                ),
                      );
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LekisSpacing.md,
                        ),
                        child: Row(
                          children: [
                            Opacity(
                              opacity: focused ? 1.0 : 0.65,
                              child: const LekisBrandMark(size: 16),
                            ),
                            const SizedBox(width: LekisSpacing.sm),
                            if (showNowPlaying) ...[
                              Flexible(flex: 0, child: titleWidget),
                              const SizedBox(width: LekisSpacing.md),
                              Container(
                                width: 3,
                                height: 3,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: focused ? 0.55 : 0.35,
                                  ),
                                ),
                              ),
                              const SizedBox(width: LekisSpacing.md),
                              Expanded(
                                child: Text(
                                  nowPlayingText,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      (theme.textTheme.bodySmall ??
                                              LekisText.caption)
                                          .copyWith(
                                            fontSize: 12,
                                            letterSpacing: 0,
                                            color: colors.onSurfaceVariant
                                                .withValues(
                                                  alpha: focused ? 0.85 : 0.50,
                                                ),
                                          ),
                                ),
                              ),
                            ] else
                              Expanded(child: titleWidget),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: LekisSpacing.xs),
              _WindowControlButton(
                key: LinuxWindowChrome.minimizeKey,
                kind: _WindowControlKind.minimize,
                tooltip: l10n.pick('最小化', 'Minimize', zhTw: '最小化', ja: '最小化'),
                focused: focused,
                onPressed: gateway.minimize,
                onHoverChanged: (label) =>
                    onButtonHoverChanged(label, LekisSpacing.xs + 68),
              ),
              _WindowControlButton(
                key: LinuxWindowChrome.maximizeKey,
                kind: maximized
                    ? _WindowControlKind.restore
                    : _WindowControlKind.maximize,
                tooltip: maximized
                    ? l10n.pick('还原', 'Restore', zhTw: '還原', ja: '元のサイズに戻す')
                    : l10n.pick('最大化', 'Maximize', zhTw: '最大化', ja: '最大化'),
                focused: focused,
                onPressed: maximized ? gateway.unmaximize : gateway.maximize,
                onHoverChanged: (label) =>
                    onButtonHoverChanged(label, LekisSpacing.xs + 34),
              ),
              _WindowControlButton(
                key: LinuxWindowChrome.closeKey,
                kind: _WindowControlKind.close,
                tooltip: l10n.pick('关闭', 'Close', zhTw: '關閉', ja: '閉じる'),
                focused: focused,
                isClose: true,
                onPressed: gateway.close,
                onHoverChanged: (label) =>
                    onButtonHoverChanged(label, LekisSpacing.xs),
              ),
              const SizedBox(width: LekisSpacing.xs),
            ],
          ),
        ),
      ),
    );
  }
}

enum _WindowControlKind { minimize, maximize, restore, close }

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    super.key,
    required this.kind,
    required this.tooltip,
    required this.focused,
    required this.onPressed,
    required this.onHoverChanged,
    this.isClose = false,
  });

  final _WindowControlKind kind;
  final String tooltip;
  final bool focused;
  final VoidCallback onPressed;
  final ValueChanged<String?> onHoverChanged;
  final bool isClose;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.lekisColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final Color bg;
    final Color fg;
    if (widget.isClose && (_hovered || _pressed)) {
      bg = colors.danger.withValues(alpha: _pressed ? 0.92 : 0.85);
      fg = bg.computeLuminance() > 0.35
          ? LekisPalette.lightOnSurface
          : Colors.white;
    } else if (_pressed) {
      bg = scheme.onSurface.withValues(alpha: isDark ? 0.16 : 0.12);
      fg = scheme.onSurface;
    } else if (_hovered) {
      bg = scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.08);
      fg = scheme.onSurface;
    } else {
      bg = Colors.transparent;
      fg = scheme.onSurface.withValues(alpha: widget.focused ? 0.78 : 0.45);
    }

    // Do NOT use Material [Tooltip] here: [LinuxWindowChrome] is mounted in
    // `MaterialApp.builder` above `Navigator` (with no [Overlay] ancestor), so
    // `Tooltip`'s `OverlayPortal` throws `No Overlay widget found` after 500 ms
    // of hover and replaces the close button with a wide gray `ErrorWidget`.
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          setState(() => _hovered = true);
          widget.onHoverChanged(widget.tooltip);
        },
        onExit: (_) {
          setState(() {
            _hovered = false;
            _pressed = false;
          });
          widget.onHoverChanged(null);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            setState(() => _pressed = true);
            widget.onHoverChanged(null);
          },
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: SizedBox(
            width: 34,
            height: kLinuxTitleBarHeight,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                width: 26,
                height: 24,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(10),
                    painter: _WindowControlPainter(
                      kind: widget.kind,
                      color: fg,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowControlPainter extends CustomPainter {
  const _WindowControlPainter({required this.kind, required this.color});

  final _WindowControlKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (kind) {
      case _WindowControlKind.minimize:
        final y = size.height * 0.55;
        canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), paint);
      case _WindowControlKind.maximize:
        final rect = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
          paint,
        );
      case _WindowControlKind.restore:
        final front = Rect.fromLTWH(1, 3, size.width - 4, size.height - 4);
        canvas.drawRRect(
          RRect.fromRectAndRadius(front, const Radius.circular(1.2)),
          paint,
        );
        final back = Path()
          ..moveTo(3, 3)
          ..lineTo(3, 1.5)
          ..lineTo(size.width - 1, 1.5)
          ..lineTo(size.width - 1, size.height - 3)
          ..lineTo(size.width - 3, size.height - 3);
        canvas.drawPath(back, paint);
      case _WindowControlKind.close:
        canvas.drawLine(
          const Offset(1.5, 1.5),
          Offset(size.width - 1.5, size.height - 1.5),
          paint,
        );
        canvas.drawLine(
          Offset(size.width - 1.5, 1.5),
          Offset(1.5, size.height - 1.5),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_WindowControlPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
