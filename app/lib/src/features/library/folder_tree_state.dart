// Persistent expansion & leaf-knowledge state for the hierarchical Folder Tree.
//
// Kept separate from widgets so navigation startup restoration can expand all
// ancestor folders of a restored path without pulling in UI widgets.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_events.dart';
import '../../bridge/dto.dart';
import 'library_providers.dart' show FolderKey, FolderLocation;

@immutable
class FolderTreeExpansionState {
  const FolderTreeExpansionState({
    this.expanded = const {},
    this.userCollapsed = const {},
    this.knownHasSubfolders = const {},
  });

  /// Currently expanded folder keys (`path == ''` denotes a source root).
  final Set<FolderKey> expanded;

  /// Keys explicitly collapsed by the user so auto-expansion does not re-open them.
  final Set<FolderKey> userCollapsed;

  /// Cached leaf status once a folder's listing has been fetched (`false` = leaf).
  final Map<FolderKey, bool> knownHasSubfolders;

  bool isExpanded(FolderKey key) => expanded.contains(key);

  bool isKnownLeaf(FolderKey key) => knownHasSubfolders[key] == false;

  FolderTreeExpansionState copyWith({
    Set<FolderKey>? expanded,
    Set<FolderKey>? userCollapsed,
    Map<FolderKey, bool>? knownHasSubfolders,
  }) => FolderTreeExpansionState(
    expanded: expanded ?? this.expanded,
    userCollapsed: userCollapsed ?? this.userCollapsed,
    knownHasSubfolders: knownHasSubfolders ?? this.knownHasSubfolders,
  );
}

class FolderTreeExpansionNotifier extends Notifier<FolderTreeExpansionState> {
  @override
  FolderTreeExpansionState build() {
    ref.listen<AsyncValue<CoreEventDto>>(coreEventsProvider, (_, next) {
      final event = next.value;
      if (event is CoreEventDto_ScanFinished ||
          (event is CoreEventDto_LibraryChanged &&
              event.scope == LibraryScopeDto.catalog)) {
        if (state.knownHasSubfolders.isNotEmpty) {
          state = state.copyWith(knownHasSubfolders: const {});
        }
      }
    });
    return const FolderTreeExpansionState();
  }

  /// Toggles expansion of [key]. Collapsing records it in [userCollapsed] so
  /// automatic root expansion respects the user's explicit choice.
  void toggle(FolderKey key) {
    if (state.expanded.contains(key)) {
      collapse(key);
    } else {
      expand(key);
    }
  }

  void expand(FolderKey key) {
    if (state.expanded.contains(key) && !state.userCollapsed.contains(key)) {
      return;
    }
    state = state.copyWith(
      expanded: {...state.expanded, key},
      userCollapsed: {...state.userCollapsed}..remove(key),
    );
  }

  void collapse(FolderKey key) {
    final nextExpanded = {...state.expanded}..remove(key);
    final nextCollapsed = {...state.userCollapsed, key};
    if (nextExpanded.length == state.expanded.length &&
        state.userCollapsed.contains(key)) {
      return;
    }
    state = state.copyWith(
      expanded: nextExpanded,
      userCollapsed: nextCollapsed,
    );
  }

  /// Expands the source root and every proper ancestor of [location], plus
  /// optionally [location] itself when [includeSelf] is true.
  void expandAncestors(FolderLocation location, {bool includeSelf = false}) {
    final keysToExpand = <FolderKey>{(sourceId: location.sourceId, path: '')};
    final segments = location.segments;
    final limit = includeSelf ? segments.length : segments.length - 1;
    for (var i = 1; i <= limit; i++) {
      keysToExpand.add((sourceId: location.sourceId, path: location.pathAt(i)));
    }
    if (keysToExpand.every(state.expanded.contains)) return;
    state = state.copyWith(
      expanded: {...state.expanded, ...keysToExpand},
      userCollapsed: {...state.userCollapsed}..removeAll(keysToExpand),
    );
  }

  /// Auto-expands [rootKey] on first sight unless the user explicitly collapsed it.
  void autoExpandRoot(FolderKey rootKey) {
    if (state.expanded.contains(rootKey) ||
        state.userCollapsed.contains(rootKey)) {
      return;
    }
    state = state.copyWith(expanded: {...state.expanded, rootKey});
  }

  /// Records whether [key] has subfolders after its listing completes.
  void recordHasSubfolders(FolderKey key, bool hasSubfolders) {
    if (state.knownHasSubfolders[key] == hasSubfolders) return;
    state = state.copyWith(
      knownHasSubfolders: {...state.knownHasSubfolders, key: hasSubfolders},
    );
  }

  /// Batches multiple leaf-status discoveries into a single state update.
  void recordHasSubfoldersBatch(Map<FolderKey, bool> updates) {
    if (updates.isEmpty) return;
    var changed = false;
    final next = {...state.knownHasSubfolders};
    for (final entry in updates.entries) {
      if (next[entry.key] != entry.value) {
        next[entry.key] = entry.value;
        changed = true;
      }
    }
    if (!changed) return;
    state = state.copyWith(knownHasSubfolders: next);
  }

  void reset() {
    state = const FolderTreeExpansionState();
  }
}

final folderTreeExpansionProvider =
    NotifierProvider<FolderTreeExpansionNotifier, FolderTreeExpansionState>(
      FolderTreeExpansionNotifier.new,
    );
