// Resizable desktop pane widths with responsive clamping and persistence.
//
// Persisted as a single JSON payload under [SettingKeys.paneWidths] so all
// desktop columns (navigation sidebar, folder browser tree, right queue/lyrics
// context panel) restore immediately before the first frame without flicker.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/core_api.dart' as core;
import '../features/settings/settings_providers.dart';
import '../theme/tokens.dart';

/// Bounds and defaults for resizable desktop split panes.
abstract final class PaneLayoutBounds {
  // Left navigation sidebar.
  static const double sidebarDefault = LekisSizes.desktopSidebarWidth;
  static const double sidebarMin = 180;
  static const double sidebarMax = 380;

  // Right Queue / Lyrics context panel.
  static const double contextPanelDefault = LekisSizes.desktopQueuePanelWidth;
  static const double contextPanelMin = 260;
  static const double contextPanelMax = 540;

  // Folder Browser left folder tree pane.
  static const double folderTreeDefault = 300;
  static const double folderTreeMin = 200;
  static const double folderTreeMax = 600;
  static const double folderTracksMin = 300;

  // Minimum space preserved for the center shell content area.
  static const double minCenterContentWidth = 360;
}

/// Effective minimum width preserved for the center content pane.
///
/// At 100% text scale this equals [PaneLayoutBounds.minCenterContentWidth]
/// (360 dp). At larger text scales it grows proportionally so headers and
/// lists remain legible before docking the right context panel inline.
double effectiveMinCenterContentWidth({double textScale = 1.0}) {
  final scale = textScale.isFinite ? textScale.clamp(1.0, 2.5).toDouble() : 1.0;
  return PaneLayoutBounds.minCenterContentWidth + (scale - 1.0) * 260.0;
}

/// Whether the right context panel (queue / lyrics) has enough room to dock
/// inline beside the sidebar and center content without squeezing the center
/// pane too narrow.
///
/// When `false`, the shell collapses the open context panel into a right-edge
/// overlay drawer while keeping the user's saved [sidebarWidth] and
/// [contextPanelWidth] untouched so they restore automatically when the window
/// widens again.
bool canDockContextPanelInline({
  required double windowWidth,
  required double sidebarWidth,
  required double contextPanelWidth,
  double textScale = 1.0,
}) {
  if (!windowWidth.isFinite || windowWidth < 1200) return false;
  final scale = textScale.isFinite ? textScale.clamp(1.0, 2.5).toDouble() : 1.0;
  final minCenter = effectiveMinCenterContentWidth(textScale: scale);
  final effectiveSidebar = _sanitize(
    sidebarWidth,
    fallback: PaneLayoutBounds.sidebarDefault,
  ).clamp(PaneLayoutBounds.sidebarMin, PaneLayoutBounds.sidebarMax);
  final effectivePanel = _sanitize(
    contextPanelWidth,
    fallback: PaneLayoutBounds.contextPanelDefault,
  ).clamp(PaneLayoutBounds.contextPanelMin, PaneLayoutBounds.contextPanelMax);

  if (windowWidth - effectiveSidebar - effectivePanel >= minCenter) {
    return true;
  }
  final minTotal =
      PaneLayoutBounds.sidebarMin +
      minCenter +
      PaneLayoutBounds.contextPanelMin;
  if (windowWidth < minTotal) return false;
  // At high text scale, prefer collapsing into an overlay drawer rather than
  // squeezing the user's preferred sidebar/queue widths and center pane.
  if (scale >= 1.5) return false;
  return (windowWidth - effectiveSidebar - PaneLayoutBounds.contextPanelMin) >=
      minCenter;
}

/// Clamps [desired] sidebar width to safe responsive bounds for [windowWidth].
double clampSidebarWidth(
  double desired, {
  required double windowWidth,
  double activeRightPanelWidth = 0,
  double textScale = 1.0,
}) {
  final minCenter = effectiveMinCenterContentWidth(textScale: textScale);
  final availableMax = math.max(
    PaneLayoutBounds.sidebarMin,
    windowWidth - minCenter - activeRightPanelWidth,
  );
  final upper = math.min(PaneLayoutBounds.sidebarMax, availableMax);
  return _sanitize(
    desired,
    fallback: PaneLayoutBounds.sidebarDefault,
  ).clamp(PaneLayoutBounds.sidebarMin, upper).toDouble();
}

/// Clamps [desired] right context panel width for [windowWidth].
double clampContextPanelWidth(
  double desired, {
  required double windowWidth,
  double activeSidebarWidth = 0,
  double textScale = 1.0,
}) {
  final minCenter = effectiveMinCenterContentWidth(textScale: textScale);
  final availableMax = math.max(
    PaneLayoutBounds.contextPanelMin,
    windowWidth - minCenter - activeSidebarWidth,
  );
  final upper = math.min(PaneLayoutBounds.contextPanelMax, availableMax);
  return _sanitize(
    desired,
    fallback: PaneLayoutBounds.contextPanelDefault,
  ).clamp(PaneLayoutBounds.contextPanelMin, upper).toDouble();
}

/// Clamps [desired] folder tree width for its container [availableWidth].
double clampFolderTreeWidth(double desired, {required double availableWidth}) {
  final minWidth = math.min(PaneLayoutBounds.folderTreeMin, availableWidth / 2);
  final availableMax = math.max(
    minWidth,
    availableWidth - PaneLayoutBounds.folderTracksMin,
  );
  final upper = math.min(PaneLayoutBounds.folderTreeMax, availableMax);
  return _sanitize(
    desired,
    fallback: PaneLayoutBounds.folderTreeDefault,
  ).clamp(minWidth, upper).toDouble();
}

double _sanitize(double value, {required double fallback}) =>
    value.isFinite && value > 0 ? value : fallback;

@immutable
class PaneLayoutState {
  const PaneLayoutState({
    this.sidebarWidth = PaneLayoutBounds.sidebarDefault,
    this.contextPanelWidth = PaneLayoutBounds.contextPanelDefault,
    this.folderTreeWidth = PaneLayoutBounds.folderTreeDefault,
  });

  final double sidebarWidth;
  final double contextPanelWidth;
  final double folderTreeWidth;

  PaneLayoutState copyWith({
    double? sidebarWidth,
    double? contextPanelWidth,
    double? folderTreeWidth,
  }) => PaneLayoutState(
    sidebarWidth: sidebarWidth ?? this.sidebarWidth,
    contextPanelWidth: contextPanelWidth ?? this.contextPanelWidth,
    folderTreeWidth: folderTreeWidth ?? this.folderTreeWidth,
  );

  Map<String, Object> toJsonMap() => {
    'sidebar': _round1(sidebarWidth),
    'contextPanel': _round1(contextPanelWidth),
    'folderTree': _round1(folderTreeWidth),
  };

  String toJsonString() => jsonEncode(toJsonMap());

  static PaneLayoutState fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const PaneLayoutState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return const PaneLayoutState();
      return PaneLayoutState(
        sidebarWidth: _parseWidth(
          decoded['sidebar'],
          fallback: PaneLayoutBounds.sidebarDefault,
          min: PaneLayoutBounds.sidebarMin,
          max: PaneLayoutBounds.sidebarMax,
        ),
        contextPanelWidth: _parseWidth(
          decoded['contextPanel'],
          fallback: PaneLayoutBounds.contextPanelDefault,
          min: PaneLayoutBounds.contextPanelMin,
          max: PaneLayoutBounds.contextPanelMax,
        ),
        folderTreeWidth: _parseWidth(
          decoded['folderTree'],
          fallback: PaneLayoutBounds.folderTreeDefault,
          min: PaneLayoutBounds.folderTreeMin,
          max: PaneLayoutBounds.folderTreeMax,
        ),
      );
    } catch (_) {
      return const PaneLayoutState();
    }
  }

  static double _parseWidth(
    Object? value, {
    required double fallback,
    required double min,
    required double max,
  }) {
    if (value is! num) return fallback;
    final d = value.toDouble();
    if (!d.isFinite) return fallback;
    return d.clamp(min, max).toDouble();
  }

  static double _round1(double v) => (v * 10).round() / 10;

  @override
  bool operator ==(Object other) =>
      other is PaneLayoutState &&
      other.sidebarWidth == sidebarWidth &&
      other.contextPanelWidth == contextPanelWidth &&
      other.folderTreeWidth == folderTreeWidth;

  @override
  int get hashCode =>
      Object.hash(sidebarWidth, contextPanelWidth, folderTreeWidth);
}

/// Persistence adapter for [PaneLayoutNotifier]; overridable in tests.
class PaneLayoutStorage {
  const PaneLayoutStorage({
    this.read = _defaultRead,
    this.write = _defaultWrite,
  });

  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;

  static Future<String?> _defaultRead(String key) => core.getSetting(key: key);

  static Future<void> _defaultWrite(String key, String value) =>
      core.setSetting(key: key, value: value);
}

final paneLayoutStorageProvider = Provider<PaneLayoutStorage>(
  (_) => const PaneLayoutStorage(),
);

final paneLayoutProvider =
    NotifierProvider<PaneLayoutNotifier, PaneLayoutState>(
      PaneLayoutNotifier.new,
    );

class PaneLayoutNotifier extends Notifier<PaneLayoutState> {
  @override
  PaneLayoutState build() => const PaneLayoutState();

  /// Hydrates saved widths on startup without writing back to storage.
  void adopt(PaneLayoutState value) {
    state = value;
  }

  void setSidebarWidth(double width) {
    final clamped = width
        .clamp(PaneLayoutBounds.sidebarMin, PaneLayoutBounds.sidebarMax)
        .toDouble();
    if ((state.sidebarWidth - clamped).abs() < 0.5) return;
    state = state.copyWith(sidebarWidth: clamped);
  }

  void resetSidebarWidth() {
    state = state.copyWith(sidebarWidth: PaneLayoutBounds.sidebarDefault);
    unawaited(persist());
  }

  void setContextPanelWidth(double width) {
    final clamped = width
        .clamp(
          PaneLayoutBounds.contextPanelMin,
          PaneLayoutBounds.contextPanelMax,
        )
        .toDouble();
    if ((state.contextPanelWidth - clamped).abs() < 0.5) return;
    state = state.copyWith(contextPanelWidth: clamped);
  }

  void resetContextPanelWidth() {
    state = state.copyWith(
      contextPanelWidth: PaneLayoutBounds.contextPanelDefault,
    );
    unawaited(persist());
  }

  void setFolderTreeWidth(double width) {
    final clamped = width
        .clamp(PaneLayoutBounds.folderTreeMin, PaneLayoutBounds.folderTreeMax)
        .toDouble();
    if ((state.folderTreeWidth - clamped).abs() < 0.5) return;
    state = state.copyWith(folderTreeWidth: clamped);
  }

  void resetFolderTreeWidth() {
    state = state.copyWith(folderTreeWidth: PaneLayoutBounds.folderTreeDefault);
    unawaited(persist());
  }

  /// Writes the current pane widths once (called on drag end or reset).
  Future<void> persist() async {
    try {
      final storage = ref.read(paneLayoutStorageProvider);
      await storage.write(SettingKeys.paneWidths, state.toJsonString());
    } catch (_) {
      // Ignore persistence failures when running without native core (e.g. widget tests).
    }
  }
}

/// Restores saved desktop pane widths before the first frame.
Future<void> restorePaneLayout(ProviderContainer container) async {
  try {
    final storage = container.read(paneLayoutStorageProvider);
    final raw = await storage.read(SettingKeys.paneWidths);
    if (raw == null || raw.isEmpty) return;
    container
        .read(paneLayoutProvider.notifier)
        .adopt(PaneLayoutState.fromJsonString(raw));
  } catch (_) {}
}
