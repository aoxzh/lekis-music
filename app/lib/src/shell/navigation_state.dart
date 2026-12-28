// Last active view persistence and startup restoration.
//
// Remembers the user's top-level tab, Library scope & sub-tab, Folder Browser
// selected source & path, desktop Settings category, and optional right side
// pane so reopening the app resumes right where they left off instead of
// always landing on Home. Falls back safely to Home / root if a saved source
// or folder no longer exists.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/core_api.dart' as core;
import '../bridge/dto.dart';
import '../features/library/folder_tree_state.dart';
import '../features/library/library_providers.dart';
import '../features/player/player_bar.dart'
    show DesktopSidePane, desktopSidePaneProvider;
import '../features/settings/settings_providers.dart';
import 'destinations.dart';

const String _envStartTab = String.fromEnvironment('LEKIS_START_TAB');

LekisDestination _initialDestination() => LekisDestination.values.firstWhere(
  (d) => d.name == _envStartTab,
  orElse: () => LekisDestination.home,
);

/// Top-level active destination in [AppShell].
class ActiveDestinationNotifier extends Notifier<LekisDestination> {
  @override
  LekisDestination build() => _initialDestination();

  void set(LekisDestination destination) {
    if (state == destination) return;
    state = destination;
  }

  void adopt(LekisDestination destination) {
    state = destination;
  }
}

final activeDestinationProvider =
    NotifierProvider<ActiveDestinationNotifier, LekisDestination>(
      ActiveDestinationNotifier.new,
    );

/// Callback contract allowing a nested navigator inside a tab (such as phone
/// folder browsing) to participate in system Back and tab re-tap pop-to-root.
class TabSubBackHandler {
  const TabSubBackHandler({
    required this.canPop,
    required this.pop,
    required this.popToRoot,
  });

  final bool Function() canPop;
  final bool Function() pop;
  final VoidCallback popToRoot;
}

class TabSubBackRegistry extends ChangeNotifier {
  final Map<LekisDestination, TabSubBackHandler> _handlers = {};
  bool _disposed = false;

  void register(LekisDestination tab, TabSubBackHandler handler) {
    if (_disposed) return;
    _handlers[tab] = handler;
    notifyListeners();
  }

  void unregister(LekisDestination tab, TabSubBackHandler handler) {
    if (!identical(_handlers[tab], handler)) return;
    _handlers.remove(tab);
    if (_disposed || !hasListeners) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && hasListeners) notifyListeners();
    });
  }

  void notifyChanged() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _handlers.clear();
    super.dispose();
  }

  bool canPop(LekisDestination tab) => _handlers[tab]?.canPop() ?? false;

  bool pop(LekisDestination tab) => _handlers[tab]?.pop() ?? false;

  void popToRoot(LekisDestination tab) => _handlers[tab]?.popToRoot();
}

final tabSubBackProvider = Provider<TabSubBackRegistry>((ref) {
  final registry = TabSubBackRegistry();
  ref.onDispose(registry.dispose);
  return registry;
});

/// Whether startup restores the last visited page and folder (enabled by default).
class RememberLastViewNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void adopt(bool enabled) => state = enabled;

  Future<void> set(bool enabled) async {
    if (state == enabled) return;
    final previous = state;
    state = enabled;
    try {
      final storage = ref.read(lastViewStorageProvider);
      await storage.writeSetting(
        SettingKeys.rememberLastView,
        enabled ? 'true' : 'false',
      );
      if (enabled) {
        await ref.read(lastViewPersistenceProvider).saveNow();
      }
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

final rememberLastViewProvider =
    NotifierProvider<RememberLastViewNotifier, bool>(
      RememberLastViewNotifier.new,
    );

/// Serializable snapshot of the user's last active view.
@immutable
class LastViewSnapshot {
  const LastViewSnapshot({
    this.destination = LekisDestination.home,
    this.libraryScope = const LibraryScope.local(),
    this.librarySegment = LibrarySegment.albums,
    this.folderSourceId,
    this.folderSourceName,
    this.folderPath,
    this.settingsCategoryName,
    this.desktopSidePane,
  });

  static const int currentVersion = 1;

  final LekisDestination destination;
  final LibraryScope libraryScope;
  final LibrarySegment librarySegment;
  final int? folderSourceId;
  final String? folderSourceName;
  final String? folderPath;
  final String? settingsCategoryName;
  final DesktopSidePane? desktopSidePane;

  Map<String, Object?> toJsonMap() => {
    'v': currentVersion,
    'destination': destination.name,
    'libraryScopeKind': libraryScope.kind.name,
    if (libraryScope.pluginId != null) 'libraryPluginId': libraryScope.pluginId,
    'librarySegment': librarySegment.name,
    if (folderSourceId != null) 'folderSourceId': folderSourceId,
    if (folderSourceName != null) 'folderSourceName': folderSourceName,
    if (folderPath != null) 'folderPath': folderPath,
    if (settingsCategoryName != null) 'settingsCategory': settingsCategoryName,
    if (desktopSidePane != null) 'desktopSidePane': desktopSidePane!.name,
  };

  String toJsonString() => jsonEncode(toJsonMap());

  static LastViewSnapshot? fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return null;
      final destination = _enumByName(
        LekisDestination.values,
        decoded['destination'],
        fallback: LekisDestination.home,
      );
      final scopeKind = _enumByName(
        LibraryScopeKind.values,
        decoded['libraryScopeKind'],
        fallback: LibraryScopeKind.local,
      );
      final pluginId = decoded['libraryPluginId'] is String
          ? (decoded['libraryPluginId']! as String).trim()
          : null;
      final libraryScope = switch (scopeKind) {
        LibraryScopeKind.local => const LibraryScope.local(),
        LibraryScopeKind.nas => const LibraryScope.nas(),
        LibraryScopeKind.plugin =>
          (pluginId != null && pluginId.isNotEmpty)
              ? LibraryScope.plugin(pluginId)
              : const LibraryScope.local(),
      };
      final librarySegment = _enumByName(
        LibrarySegment.values,
        decoded['librarySegment'],
        fallback: LibrarySegment.albums,
      );
      final rawSourceId = decoded['folderSourceId'];
      final folderSourceId = rawSourceId is int
          ? rawSourceId
          : (rawSourceId is num ? rawSourceId.toInt() : null);
      final folderSourceName = decoded['folderSourceName'] is String
          ? decoded['folderSourceName']! as String
          : null;
      final folderPath = decoded['folderPath'] is String
          ? decoded['folderPath']! as String
          : null;
      final settingsCategoryName = decoded['settingsCategory'] is String
          ? decoded['settingsCategory']! as String
          : null;
      final sidePaneName = decoded['desktopSidePane'];
      final desktopSidePane = sidePaneName is String
          ? DesktopSidePane.values
                .where((p) => p.name == sidePaneName)
                .firstOrNull
          : null;

      return LastViewSnapshot(
        destination: destination,
        libraryScope: libraryScope,
        librarySegment: librarySegment,
        folderSourceId: folderSourceId,
        folderSourceName: folderSourceName,
        folderPath: folderPath,
        settingsCategoryName: settingsCategoryName,
        desktopSidePane: desktopSidePane,
      );
    } catch (_) {
      return null;
    }
  }

  static T _enumByName<T extends Enum>(
    List<T> values,
    Object? raw, {
    required T fallback,
  }) {
    if (raw is! String) return fallback;
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) =>
      other is LastViewSnapshot &&
      other.destination == destination &&
      other.libraryScope == libraryScope &&
      other.librarySegment == librarySegment &&
      other.folderSourceId == folderSourceId &&
      other.folderSourceName == folderSourceName &&
      other.folderPath == folderPath &&
      other.settingsCategoryName == settingsCategoryName &&
      other.desktopSidePane == desktopSidePane;

  @override
  int get hashCode => Object.hash(
    destination,
    libraryScope,
    librarySegment,
    folderSourceId,
    folderSourceName,
    folderPath,
    settingsCategoryName,
    desktopSidePane,
  );
}

/// IO boundary for reading/writing saved navigation state and validating
/// folders against live library data. Overridable in unit tests.
class LastViewStorage {
  const LastViewStorage({
    this.readSetting = _defaultReadSetting,
    this.writeSetting = _defaultWriteSetting,
    this.folderRoots = _defaultFolderRoots,
    this.listSources = _defaultListSources,
    this.listFolder = _defaultListFolder,
    this.listPlugins = _defaultListPlugins,
  });

  final Future<String?> Function(String key) readSetting;
  final Future<void> Function(String key, String value) writeSetting;
  final Future<List<core.FolderRootDto>> Function() folderRoots;
  final Future<List<SourceConfigDto>> Function() listSources;
  final Future<core.FolderListingDto> Function(int sourceId, String path)
  listFolder;
  final Future<List<PluginInfoDto>> Function() listPlugins;

  static Future<String?> _defaultReadSetting(String key) =>
      core.getSetting(key: key);

  static Future<void> _defaultWriteSetting(String key, String value) =>
      core.setSetting(key: key, value: value);

  static Future<List<core.FolderRootDto>> _defaultFolderRoots() =>
      core.folderRoots();

  static Future<List<SourceConfigDto>> _defaultListSources() =>
      core.listSources();

  static Future<core.FolderListingDto> _defaultListFolder(
    int sourceId,
    String path,
  ) => core.listFolder(sourceId: sourceId, path: path);

  static Future<List<PluginInfoDto>> _defaultListPlugins() => core.plugins();
}

final lastViewStorageProvider = Provider<LastViewStorage>(
  (_) => const LastViewStorage(),
);

const Duration _saveDebounce = Duration(milliseconds: 250);

/// Observes navigation providers and persists [LastViewSnapshot] cleanly on
/// changes (debounced) and immediately when the app backgrounds / exits.
class LastViewPersistenceController with WidgetsBindingObserver {
  LastViewPersistenceController(this._ref);

  final Ref _ref;
  Timer? _pending;
  bool _saving = false;
  bool _saveAgain = false;
  bool _disposed = false;
  String? _lastWrittenJson;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _ref.listen<LekisDestination>(activeDestinationProvider, (_, _) {
      scheduleSave();
    });
    _ref.listen<LibraryScope>(librarySourceProvider, (_, _) {
      scheduleSave();
    });
    _ref.listen<LibrarySegment>(librarySegmentProvider, (_, _) {
      scheduleSave();
    });
    _ref.listen<FolderLocation?>(selectedFolderProvider, (_, _) {
      scheduleSave();
    });
    _ref.listen<String?>(selectedSettingsCategoryNameProvider, (_, _) {
      scheduleSave();
    });
    _ref.listen<DesktopSidePane?>(desktopSidePaneProvider, (_, _) {
      scheduleSave();
    });
  }

  LastViewSnapshot captureSnapshot() {
    final folder = _ref.read(selectedFolderProvider);
    return LastViewSnapshot(
      destination: _ref.read(activeDestinationProvider),
      libraryScope: _ref.read(librarySourceProvider),
      librarySegment: _ref.read(librarySegmentProvider),
      folderSourceId: folder?.sourceId,
      folderSourceName: folder?.sourceName,
      folderPath: folder?.path,
      settingsCategoryName: _ref.read(selectedSettingsCategoryNameProvider),
      desktopSidePane: _ref.read(desktopSidePaneProvider),
    );
  }

  void scheduleSave({Duration delay = _saveDebounce}) {
    if (_disposed || !_ref.read(rememberLastViewProvider)) return;
    _pending?.cancel();
    _pending = Timer(delay, () => unawaited(saveNow()));
  }

  Future<void> saveNow() async {
    if (_disposed || !_ref.read(rememberLastViewProvider)) return;
    if (_saving) {
      _saveAgain = true;
      return;
    }
    final payload = captureSnapshot().toJsonString();
    if (payload == _lastWrittenJson) return;
    _saving = true;
    try {
      await _ref
          .read(lastViewStorageProvider)
          .writeSetting(SettingKeys.lastViewState, payload);
      _lastWrittenJson = payload;
    } catch (_) {
      // Ignore when native core is unavailable (e.g. isolated widget tests).
    } finally {
      _saving = false;
      if (_saveAgain && !_disposed) {
        _saveAgain = false;
        unawaited(saveNow());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _pending?.cancel();
      _pending = null;
      unawaited(saveNow());
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _pending?.cancel();
  }
}

final lastViewPersistenceProvider = Provider<LastViewPersistenceController>((
  ref,
) {
  final controller = LastViewPersistenceController(ref);
  controller.start();
  ref.onDispose(controller.dispose);
  return controller;
});

bool _sourceMatchesScope(SourceConfigDto source, LibraryScope scope) =>
    switch (scope.kind) {
      LibraryScopeKind.local => source.kind == SourceKindDto.local,
      LibraryScopeKind.nas =>
        source.kind != SourceKindDto.local &&
            source.kind != SourceKindDto.radio &&
            source.kind != SourceKindDto.plugin,
      LibraryScopeKind.plugin =>
        source.kind == SourceKindDto.plugin &&
            source.rootPath == scope.pluginId,
    };

/// Validates a saved folder location against live roots & folder listings,
/// walking up parent folders if a subfolder disappeared, or returning `null`
/// if the source itself no longer exists in [scope].
Future<FolderLocation?> _resolveValidFolder({
  required LastViewStorage storage,
  required LibraryScope scope,
  required int sourceId,
  required String savedPath,
}) async {
  final roots = await storage.folderRoots();
  final root = roots.where((r) => r.sourceId == sourceId).firstOrNull;
  if (root == null) return null;

  try {
    final sources = await storage.listSources();
    final matched = sources.where((s) => s.id?.toInt() == sourceId).firstOrNull;
    if (matched != null && !_sourceMatchesScope(matched, scope)) {
      return null;
    }
  } catch (_) {
    // If sources lookup fails, still allow matching root id.
  }

  final normalizedSegments = savedPath
      .split('/')
      .where((s) => s.isNotEmpty)
      .toList(growable: false);

  // Walk from the exact saved path up to the source root until an existing
  // directory (containing subfolders or tracks) is found.
  for (var len = normalizedSegments.length; len >= 1; len--) {
    final candidate = normalizedSegments.take(len).join('/');
    try {
      final listing = await storage.listFolder(sourceId, candidate);
      if (listing.folders.isNotEmpty || listing.trackCount > 0) {
        return FolderLocation(
          sourceId: root.sourceId,
          sourceName: root.name,
          path: candidate,
        );
      }
    } catch (_) {
      // Try parent directory.
    }
  }

  return FolderLocation(
    sourceId: root.sourceId,
    sourceName: root.name,
    path: '',
  );
}

/// Restores the last active navigation view before the first frame.
///
/// Honors [SettingKeys.rememberLastView] (default `true`) and explicit
/// `--dart-define=LEKIS_START_TAB=...` overrides.
Future<void> restoreLastViewState(
  ProviderContainer container, {
  String startTabOverride = _envStartTab,
}) async {
  try {
    final storage = container.read(lastViewStorageProvider);
    final rawEnabled = await storage.readSetting(SettingKeys.rememberLastView);
    final enabled = rawEnabled != 'false';
    container.read(rememberLastViewProvider.notifier).adopt(enabled);
    if (!enabled) return;

    final rawSnapshot = await storage.readSetting(SettingKeys.lastViewState);
    final snapshot = LastViewSnapshot.fromJsonString(rawSnapshot);
    if (snapshot == null) return;

    // Validate plugin scope if applicable; fall back cleanly to Local.
    var effectiveScope = snapshot.libraryScope;
    if (effectiveScope.kind == LibraryScopeKind.plugin) {
      try {
        final plugins = await storage.listPlugins();
        final active = plugins.any(
          (p) =>
              p.id == effectiveScope.pluginId &&
              p.enabled &&
              p.error == null &&
              p.kinds.contains('source'),
        );
        if (!active) effectiveScope = const LibraryScope.local();
      } catch (_) {
        effectiveScope = const LibraryScope.local();
      }
    }

    container.read(librarySourceProvider.notifier).adopt(effectiveScope);
    container
        .read(librarySegmentProvider.notifier)
        .set(snapshot.librarySegment);

    if (snapshot.settingsCategoryName != null) {
      container
          .read(selectedSettingsCategoryNameProvider.notifier)
          .set(snapshot.settingsCategoryName);
    }

    if (snapshot.desktopSidePane != null) {
      container
          .read(desktopSidePaneProvider.notifier)
          .set(snapshot.desktopSidePane);
    }

    if (snapshot.folderSourceId != null) {
      final validFolder = await _resolveValidFolder(
        storage: storage,
        scope: effectiveScope,
        sourceId: snapshot.folderSourceId!,
        savedPath: snapshot.folderPath ?? '',
      );
      if (validFolder != null) {
        container.read(selectedFolderProvider.notifier).set(validFolder);
        container
            .read(folderTreeExpansionProvider.notifier)
            .expandAncestors(validFolder, includeSelf: true);
      } else {
        container.read(selectedFolderProvider.notifier).set(null);
      }
    }

    // Explicit --dart-define=LEKIS_START_TAB overrides restored top-level tab.
    if (startTabOverride.isEmpty) {
      container
          .read(activeDestinationProvider.notifier)
          .adopt(snapshot.destination);
    }
  } catch (_) {
    // Fall back safely to default Home view on any storage / decode error.
  }
}
