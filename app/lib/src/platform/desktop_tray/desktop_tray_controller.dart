// Desktop tray icon and window close behaviour (Windows notification area,
// macOS menu bar, Linux StatusNotifier / AppIndicator).
//
// The tray menu mirrors [playbackProvider] instead of keeping its own state:
// every label comes from the same core events that drive the in-app transport
// controls, so "暂停" / "Pause" can only appear while the core reports playing.
//
// Android keeps using audio_service and never creates these native objects.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../bridge/core_api.dart' as core;
import '../../features/now_playing/now_playing_backdrop.dart';
import '../../features/player/playback_session.dart';
import '../../features/player/player_providers.dart';
import '../../features/settings/desktop_tray_settings.dart';
import '../../shell/navigation_state.dart';
import '../../l10n/app_l10n.dart';
import '../../l10n/app_locale.dart';
import 'desktop_tray_menu_state.dart';

const String _windowsTrayIconAsset = 'assets/brand/tray_icon.ico';
const String _pngTrayIconAsset = 'assets/brand/mark.png';
const MethodChannel _windowChannel = MethodChannel('lekis/window');

String get _trayTooltip =>
    L10n.tr('月兔音乐', 'Lekis Music', zhTw: '月兔音樂', ja: 'Lekis Music');

bool get _desktopTraySupported =>
    !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

List<String> get _trayIconAssetCandidates => Platform.isWindows
    ? const [_windowsTrayIconAsset, _pngTrayIconAsset]
    : const [_pngTrayIconAsset, _windowsTrayIconAsset];

/// One controller owns the native tray icon, its menu and the window close
/// hook. It is created from [desktopTrayControllerProvider].
class DesktopTrayController {
  DesktopTrayController(
    this._ref, {
    this.statusNotifierProbe,
    this.isLinuxOverride,
    this.traySupportedOverride,
    this.hasTrayIconOverride,
    this.onCreateTrayOverride,
  });

  final Ref _ref;
  @visibleForTesting
  final Future<bool> Function()? statusNotifierProbe;
  @visibleForTesting
  final bool? isLinuxOverride;
  @visibleForTesting
  final bool? traySupportedOverride;
  @visibleForTesting
  final bool? hasTrayIconOverride;
  @visibleForTesting
  final Future<void> Function()? onCreateTrayOverride;

  TrayIcon? _trayIcon;
  Image? _trayImage;
  MenuItem? _windowItem;
  MenuItem? _playPauseItem;
  MenuItem? _previousItem;
  MenuItem? _nextItem;
  MenuItem? _quitItem;

  int? _trackId;
  int _tooltipGeneration = 0;
  String? _nowPlayingLabel;

  Window? _window;
  int? _closeListener;
  bool _retryScheduled = false;
  bool _creating = false;
  bool _quitting = false;
  bool _disposed = false;
  Future<void>? _directCloseFuture;

  DesktopTrayMenuState _menuState = const DesktopTrayMenuState(
    isPlaying: false,
    hasTrack: false,
  );

  bool get _isLinux => isLinuxOverride ?? (!kIsWeb && Platform.isLinux);
  bool get _isTraySupported => traySupportedOverride ?? _desktopTraySupported;
  bool get _hasTrayIcon => _trayIcon != null || (hasTrayIconOverride ?? false);

  bool get isActive => _trayIcon != null;

  Future<bool> _checkStatusNotifierAvailable() async {
    if (!_isLinux) return true;
    final probe = statusNotifierProbe;
    if (probe != null) return probe();
    try {
      final available = await _windowChannel.invokeMethod<bool>(
        'isStatusNotifierAvailable',
      );
      return available ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Installs the close hook synchronously so the very first close click /
  /// Alt+F4 / Cmd+W already respects "close to tray".
  void installCloseHandler() {
    if (!_desktopTraySupported || _disposed || _closeListener != null) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null) {
      if (!_retryScheduled) {
        _retryScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _retryScheduled = false;
          installCloseHandler();
        });
      }
      return;
    }
    _window = window;
    _closeListener = window.addListener(_onWindowEvent);
  }

  Future<void> initialize() async {
    if (!_desktopTraySupported || _disposed) return;
    installCloseHandler();
    updatePlayback(_ref.read(playbackProvider));
    await applySettings(_ref.read(desktopTraySettingsProvider));
  }

  void updatePlayback(PlaybackUiState playback) {
    _menuState = DesktopTrayMenuState.fromPlayback(playback);
    _applyMenuState();
    if (!_desktopTraySupported) return;
    if (playback.trackId != _trackId) {
      _trackId = playback.trackId;
      unawaited(_refreshNowPlaying(playback.trackId));
    }
  }

  Future<void> _refreshNowPlaying(int? trackId) async {
    final generation = ++_tooltipGeneration;
    if (trackId == null) {
      _nowPlayingLabel = null;
      _applyTooltip();
      return;
    }
    try {
      final track = await core.getTrack(trackId: trackId);
      if (_disposed || generation != _tooltipGeneration) return;
      final artists = track.artists.join(' / ');
      _nowPlayingLabel = artists.isEmpty
          ? track.title
          : '${track.title} — $artists';
    } catch (error) {
      if (_disposed || generation != _tooltipGeneration) return;
      debugPrint('desktop tray: track label failed: $error');
      _nowPlayingLabel = null;
    }
    _applyTooltip();
  }

  String get _tooltipText {
    final label = _nowPlayingLabel;
    if (label == null || label.isEmpty) return _trayTooltip;
    final text = '$label · $_trayTooltip';
    return text.length <= 120 ? text : '${text.substring(0, 119)}…';
  }

  void _applyTooltip() {
    _trayIcon?.setTooltip(_tooltipText);
  }

  /// Refreshes localized tray tooltip & menu labels after an in-app language change.
  void refreshLocale() {
    if (!_desktopTraySupported || _disposed) return;
    _applyTooltip();
    _applyMenuState();
  }

  void _syncMacOsCloseToTray(DesktopTraySettings settings) {
    if (kIsWeb || !Platform.isMacOS) return;
    final keepRunning =
        !_quitting &&
        !_disposed &&
        _trayIcon != null &&
        settings.trayEnabled &&
        settings.closeToTray;
    _windowChannel
        .invokeMethod<void>('setCloseToTray', keepRunning)
        .catchError((Object _) {});
  }

  Future<void> applySettings(DesktopTraySettings settings) async {
    if (!_isTraySupported || _disposed) return;
    if (!settings.trayEnabled) {
      _disposeTray();
      _syncMacOsCloseToTray(settings);
      return;
    }
    if (_isLinux && !await _checkStatusNotifierAvailable()) {
      if (_disposed) return;
      _disposeTray();
      return;
    }
    if (_disposed) return;
    final afterProbe = _ref.read(desktopTraySettingsProvider);
    if (!afterProbe.trayEnabled) {
      _disposeTray();
      _syncMacOsCloseToTray(afterProbe);
      return;
    }
    if (_trayIcon != null || _creating) {
      _syncMacOsCloseToTray(afterProbe);
      return;
    }
    _creating = true;
    try {
      final override = onCreateTrayOverride;
      if (override != null) {
        await override();
      } else {
        await _createTray();
      }
    } finally {
      _creating = false;
    }
    // The setting may have been switched off while the native icon was being
    // created.
    final latest = _ref.read(desktopTraySettingsProvider);
    if (!latest.trayEnabled) {
      _disposeTray();
    }
    _syncMacOsCloseToTray(latest);
  }

  Image? _loadTrayImage() {
    for (final asset in _trayIconAssetCandidates) {
      final img = ImageAsset.fromAsset(asset);
      if (img != null) return img;
    }
    return null;
  }

  Future<void> _createTray() async {
    try {
      final icon = TrayIcon.create();
      if (icon == null) throw StateError('TrayIcon.create() returned null');
      final image = _loadTrayImage();
      if (image == null) {
        icon.dispose();
        throw StateError(
          'tray icon asset missing: ${_trayIconAssetCandidates.join(', ')}',
        );
      }
      final menu = _buildMenu();
      if (menu == null) {
        image.dispose();
        icon.dispose();
        throw StateError('could not build the tray menu');
      }

      _trayIcon = icon;
      _trayImage = image;
      _applyMenuState();

      icon.icon = image;
      _applyTooltip();
      icon.setContextMenu(menu);
      icon.setContextMenuTrigger(
        Platform.isWindows
            ? ContextMenuTrigger.rightClicked
            : ContextMenuTrigger.clicked,
      );
      icon.setVisible(true);
      icon.addListener((event) {
        if (event is TrayIconDoubleClickedEvent) _showWindow();
      });
    } catch (error, stack) {
      debugPrint('desktop tray: failed to create icon: $error\n$stack');
      _disposeTray();
    }
  }

  Menu? _buildMenu() {
    final menu = Menu.create();
    if (menu == null) return null;

    MenuItem? item(String label, void Function() action) {
      final entry = MenuItem.createWithLabelAndType(label, MenuItemType.normal);
      if (entry == null) return null;
      entry.addListener((event) {
        if (event is MenuItemClickedEvent) action();
      });
      return entry;
    }

    final window = item(_menuState.windowLabel, _toggleWindow);
    final playPause = item(_menuState.playPauseLabel, _playPause);
    final previous = item(_menuState.previousLabel, _previous);
    final next = item(_menuState.nextLabel, _next);
    final quit = item(_menuState.quitLabel, () => unawaited(quitApp()));
    if (window == null ||
        playPause == null ||
        previous == null ||
        next == null ||
        quit == null) {
      return null;
    }

    _windowItem = window;
    _playPauseItem = playPause;
    _previousItem = previous;
    _nextItem = next;
    _quitItem = quit;

    menu.addItem(window);
    menu.addSeparator();
    menu.addItem(playPause);
    menu.addItem(previous);
    menu.addItem(next);
    menu.addSeparator();
    menu.addItem(quit);
    return menu;
  }

  void _applyMenuState() {
    final state = _menuState;
    _windowItem?.label = state.windowLabel;
    _playPauseItem
      ?..label = state.playPauseLabel
      ..isEnabled = state.mediaEnabled;
    _previousItem
      ?..label = state.previousLabel
      ..isEnabled = state.mediaEnabled;
    _nextItem
      ?..label = state.nextLabel
      ..isEnabled = state.mediaEnabled;
    _quitItem?.label = state.quitLabel;
  }

  /// Resolves whether a close request should hide to tray (`true`) or proceed
  /// to close the window after pausing audio and flushing session state
  /// (`false`).
  @visibleForTesting
  Future<bool> handleCloseRequestForTest() => _handleCloseRequest();

  Future<bool> _handleCloseRequest() async {
    if (_quitting || _disposed) return false;
    if (_directCloseFuture != null) {
      await _directCloseFuture;
      return false;
    }
    final settings = _ref.read(desktopTraySettingsProvider);
    if (!settings.trayEnabled || !settings.closeToTray || !_hasTrayIcon) {
      await _prepareDirectClose();
      return false;
    }
    if (_isLinux && !await _checkStatusNotifierAvailable()) {
      if (!_quitting && !_disposed) {
        await _prepareDirectClose();
      }
      return false;
    }
    if (_quitting || _disposed) return false;
    final latest = _ref.read(desktopTraySettingsProvider);
    if (!latest.trayEnabled || !latest.closeToTray || !_hasTrayIcon) {
      await _prepareDirectClose();
      return false;
    }
    return true;
  }

  Future<void> _prepareDirectClose() {
    return _directCloseFuture ??= _runDirectClose();
  }

  Future<void> _runDirectClose() async {
    try {
      try {
        _ref.read(playerActionsProvider).pause();
      } catch (error) {
        debugPrint('desktop tray: pause on close failed: $error');
      }
      try {
        await Future.wait([
          _ref.read(playbackSessionProvider).saveNow(),
          _ref.read(lastViewPersistenceProvider).saveNow(),
        ]).timeout(const Duration(milliseconds: 1500));
      } catch (error) {
        debugPrint('desktop tray: save on close failed: $error');
      }
    } finally {
      _directCloseFuture = null;
    }
  }

  Future<void> _onWindowEvent(WindowEvent event) async {
    if (event is! WindowCloseRequestedEvent) return;
    if (!await _handleCloseRequest()) return;
    event.request.cancel();
    _ref.read(playbackSessionProvider).scheduleSave(delay: Duration.zero);
    unawaited(_ref.read(lastViewPersistenceProvider).saveNow());
    _window?.hide();
    _trimBackgroundCaches();
  }

  /// Releases decoded image & backdrop GPU caches while hidden in the tray so
  /// background playback keeps desktop RAM lean.
  void _trimBackgroundCaches() {
    PaintingBinding.instance.imageCache.clear();
    NowPlayingBackdrop.clearCache();
  }

  void _toggleWindow() {
    final window = _window ?? WindowManager.instance.getCurrent();
    if (window == null) return;
    _window = window;
    if (window.isVisible && !window.isMinimized) {
      window.hide();
      _trimBackgroundCaches();
    } else {
      _showWindow();
    }
  }

  void _showWindow() {
    final window = _window ?? WindowManager.instance.getCurrent();
    if (window == null) return;
    _window = window;
    if (window.isMinimized) window.restore();
    if (!window.isVisible) window.show();
    window.focus();
  }

  void _playPause() {
    if (!_ref.read(playbackProvider).hasTrack) return;
    _ref.read(playerActionsProvider).playPause();
  }

  void _previous() {
    if (!_ref.read(playbackProvider).hasTrack) return;
    _ref.read(playerActionsProvider).previous();
  }

  void _next() {
    if (!_ref.read(playbackProvider).hasTrack) return;
    _ref.read(playerActionsProvider).next();
  }

  /// Stops audio, saves the session and really closes the process. A short
  /// fallback exit covers a runner that declines the close request.
  Future<void> quitApp() async {
    if (_quitting || _disposed) return;
    _quitting = true;
    _syncMacOsCloseToTray(const DesktopTraySettings(trayEnabled: false));
    try {
      _ref.read(playerActionsProvider).pause();
    } catch (error) {
      debugPrint('desktop tray: pause on quit failed: $error');
    }
    try {
      await Future.wait([
        _ref.read(playbackSessionProvider).saveNow(),
        _ref.read(lastViewPersistenceProvider).saveNow(),
      ]).timeout(const Duration(seconds: 2));
    } catch (error) {
      debugPrint('desktop tray: save on quit failed: $error');
    }
    _disposeTray();
    final window = _window ?? WindowManager.instance.getCurrent();
    try {
      if (_isLinux) {
        await _windowChannel.invokeMethod<void>('closeWindow');
      } else if (window != null) {
        window.close();
      } else {
        exit(0);
      }
    } catch (error) {
      debugPrint('desktop tray: window close failed: $error');
      try {
        if (window != null) {
          window.close();
        } else {
          exit(0);
        }
      } catch (_) {
        exit(0);
      }
    }
    Timer(const Duration(seconds: 3), () => exit(0));
  }

  void _disposeTray() {
    final icon = _trayIcon;
    final image = _trayImage;
    _trayIcon = null;
    _trayImage = null;
    _windowItem = null;
    _playPauseItem = null;
    _previousItem = null;
    _nextItem = null;
    _quitItem = null;
    image?.dispose();
    icon?.setContextMenu(null);
    icon?.dispose();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _syncMacOsCloseToTray(const DesktopTraySettings(trayEnabled: false));
    final listener = _closeListener;
    if (listener != null) {
      _window?.removeListener(listener);
      _closeListener = null;
    }
    _disposeTray();
  }
}

final desktopTrayControllerProvider = Provider<DesktopTrayController>((ref) {
  final controller = DesktopTrayController(ref);
  ref.onDispose(controller.dispose);
  ref.listen<PlaybackUiState>(
    playbackProvider,
    (_, next) => controller.updatePlayback(next),
  );
  ref.listen<DesktopTraySettings>(
    desktopTraySettingsProvider,
    (_, next) => unawaited(controller.applySettings(next)),
  );
  ref.listen<AppLocalePreference>(appLocaleProvider, (_, _) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.refreshLocale();
    });
  });
  controller.installCloseHandler();
  return controller;
});
