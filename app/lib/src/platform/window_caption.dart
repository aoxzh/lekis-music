// Keeps the native window caption (title bar) in the app's brightness and
// synchronizes the Windows Taskbar thumbnail toolbar (ITaskbarList3, PTF-01).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/core_api.dart' as core;
import '../features/player/player_providers.dart';
import '../l10n/app_l10n.dart';

/// Tells the Windows runner to paint its caption light or dark and keeps the
/// native window title aligned with the active language. A no-op on non-Windows.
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

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isWindows) return;
    final brightness = Theme.of(context).brightness;
    if (brightness != _sent) {
      _sent = brightness;
      WindowCaptionSync._channel
          .invokeMethod<void>('setDarkCaption', brightness == Brightness.dark)
          .catchError((Object _) {});
    }
    final title = context.l10n.appName;
    if (title != _sentTitle) {
      _sentTitle = title;
      WindowCaptionSync._channel
          .invokeMethod<void>('setWindowTitle', title)
          .catchError((Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Syncs playback state to the Windows Taskbar thumbnail toolbar (`ITaskbarList3`)
/// and handles clicks coming back from the taskbar buttons.
class WindowsTaskbarSync extends ConsumerStatefulWidget {
  const WindowsTaskbarSync({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WindowsTaskbarSync> createState() => _WindowsTaskbarSyncState();
}

class _WindowsTaskbarSyncState extends ConsumerState<WindowsTaskbarSync> {
  bool? _sentPlaying;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    if (_isWindows) {
      WindowCaptionSync._channel.setMethodCallHandler(_onWindowCall);
    }
  }

  @override
  void dispose() {
    if (_isWindows) {
      WindowCaptionSync._channel.setMethodCallHandler(null);
    }
    super.dispose();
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
