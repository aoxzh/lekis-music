// Keeps the native window caption (title bar) in the app's brightness,
// localizes Windows taskbar thumbnail tooltips & Jump List labels, and
// synchronizes the Windows Taskbar thumbnail toolbar (ITaskbarList3, PTF-01).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/core_api.dart' as core;
import '../features/now_playing/fullscreen_stage_page.dart';
import '../features/player/player_providers.dart';
import '../l10n/app_l10n.dart';

/// Builds localized taskbar thumbnail tooltips and Jump List labels for the
/// Windows runner (`lekis/window` -> `setTaskbarLabels`).
@visibleForTesting
Map<String, String> buildWindowsTaskbarLabels(L10n l10n) => <String, String>{
  'previous': l10n.pick('上一首', 'Previous', zhTw: '上一首', ja: '前の曲'),
  'play': l10n.pick('播放', 'Play', zhTw: '播放', ja: '再生'),
  'pause': l10n.pick('暂停', 'Pause', zhTw: '暫停', ja: '一時停止'),
  'next': l10n.pick('下一首', 'Next', zhTw: '下一首', ja: '次の曲'),
  'jumpPlayPause': l10n.pick(
    '播放 / 暂停',
    'Play / Pause',
    zhTw: '播放 / 暫停',
    ja: '再生 / 一時停止',
  ),
  'jumpNext': l10n.pick('下一首', 'Next Track', zhTw: '下一首', ja: '次の曲'),
  'jumpFullscreen': l10n.pick(
    '全屏播放舞台',
    'Now Playing Stage',
    zhTw: '全螢幕播放舞台',
    ja: 'フルスクリーンステージ',
  ),
};

/// Tells the Windows and Linux runners to paint their caption / GTK chrome
/// light or dark and keeps the native window title (and Windows taskbar
/// tooltips & Jump List labels) aligned with the active language. Also syncs
/// window title on macOS.
class WindowCaptionSync extends StatefulWidget {
  const WindowCaptionSync({super.key, required this.child});

  final Widget child;

  static const MethodChannel _channel = MethodChannel('lekis/window');

  @override
  State<WindowCaptionSync> createState() => _WindowCaptionSyncState();
}

class _WindowCaptionSyncState extends State<WindowCaptionSync> {
  Brightness? _sent;
  String? _sentTitle;
  String? _sentLabelsSignature;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _isMacOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
  bool get _isLinux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isWindows && !_isMacOS && !_isLinux) return;

    final l10n = context.l10n;
    final title = l10n.appName;
    if (title != _sentTitle) {
      _sentTitle = title;
      WindowCaptionSync._channel
          .invokeMethod<void>('setWindowTitle', title)
          .catchError((Object _) {});
    }

    if (!_isWindows && !_isLinux) return;

    final brightness = Theme.of(context).brightness;
    if (brightness != _sent) {
      _sent = brightness;
      WindowCaptionSync._channel
          .invokeMethod<void>('setDarkCaption', brightness == Brightness.dark)
          .catchError((Object _) {});
    }

    if (!_isWindows) return;

    final labels = buildWindowsTaskbarLabels(l10n);
    final signature = labels.values.join('|');
    if (signature != _sentLabelsSignature) {
      _sentLabelsSignature = signature;
      WindowCaptionSync._channel
          .invokeMethod<void>('setTaskbarLabels', labels)
          .catchError((Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Syncs playback state to the Windows Taskbar thumbnail toolbar (`ITaskbarList3`)
/// and handles clicks & Jump List actions coming back from the runner.
class WindowsTaskbarSync extends ConsumerStatefulWidget {
  const WindowsTaskbarSync({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WindowsTaskbarSync> createState() => _WindowsTaskbarSyncState();
}

class _WindowsTaskbarSyncState extends ConsumerState<WindowsTaskbarSync> {
  static Object? _activeHandlerToken;

  final Object _handlerToken = Object();
  bool? _sentPlaying;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      _activeHandlerToken = _handlerToken;
      WindowCaptionSync._channel.setMethodCallHandler(_onWindowCall);
    }
  }

  @override
  void dispose() {
    if (_isWindows && identical(_activeHandlerToken, _handlerToken)) {
      _activeHandlerToken = null;
      WindowCaptionSync._channel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  NavigatorState? _findRootNavigator() {
    if (!mounted) return null;
    final ancestor = Navigator.maybeOf(context, rootNavigator: true);
    if (ancestor != null) return ancestor;
    NavigatorState? descendant;
    void visit(Element element) {
      if (descendant != null) return;
      if (element is StatefulElement && element.state is NavigatorState) {
        descendant = element.state as NavigatorState;
        return;
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    return descendant;
  }

  void _toggleFullscreenStage() {
    final nav = _findRootNavigator();
    if (nav == null) return;
    var poppedStage = false;
    nav.popUntil((route) {
      if (route.settings.name == '/fullscreen-stage') {
        poppedStage = true;
        return false;
      }
      return true;
    });
    if (!poppedStage && ref.read(playbackProvider).hasTrack) {
      unawaited(nav.push(FullscreenStagePage.route()));
    }
  }

  Future<dynamic> _onWindowCall(MethodCall call) async {
    if (call.method != 'taskbarAction') return null;
    final action = call.arguments as String?;
    try {
      switch (action) {
        case 'previous':
          core.previous();
        case 'next':
          core.next();
        case 'play_pause':
          final playing = ref.read(playbackProvider).isPlaying;
          if (playing) {
            core.pause();
          } else {
            core.play();
          }
        case 'fullscreen':
          _toggleFullscreenStage();
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_isWindows) {
      final playing = ref.watch(playbackProvider.select((s) => s.isPlaying));
      if (playing != _sentPlaying) {
        _sentPlaying = playing;
        WindowCaptionSync._channel
            .invokeMethod<void>('updateTaskbarTransport', playing)
            .catchError((Object _) {});
      }
    }
    return widget.child;
  }
}
