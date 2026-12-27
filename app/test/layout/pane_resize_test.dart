import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart'
    show FolderEntryDto, FolderListingDto, FolderRootDto;
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/folders_view.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/app_shell.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/now_playing_context.dart';
import 'package:lekis/src/shell/sidebar.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _EmptySources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [
    SourceConfigDto(
      id: 1,
      kind: SourceKindDto.local,
      name: 'SONG',
      addresses: ['/song'],
      rootPath: '',
      options: {},
      enabled: true,
    ),
  ];
}

class _DisabledSync extends SyncController {
  @override
  Future<SyncUiState> build() async => const SyncUiState();
}

class _FixedNavPos extends NavBarPositionNotifier {
  @override
  NavBarPosition build() => NavBarPosition.bottom;

  @override
  Future<void> set(NavBarPosition value) async => state = value;
}

class _ActivePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 42,
    durationMs: 240000,
    queueLength: 5,
    queueIndex: 0,
  );
}

void main() {
  group('PaneLayoutBounds clamping', () {
    test('clampSidebarWidth respects min, max, and center preservation', () {
      expect(
        clampSidebarWidth(100, windowWidth: 1400),
        PaneLayoutBounds.sidebarMin,
      );
      expect(
        clampSidebarWidth(500, windowWidth: 1400),
        PaneLayoutBounds.sidebarMax,
      );
      expect(clampSidebarWidth(280, windowWidth: 1400), 280);
      // Window 900 with 320 right panel leaves 900 - 360 - 320 = 220 max for sidebar.
      expect(
        clampSidebarWidth(350, windowWidth: 900, activeRightPanelWidth: 320),
        220,
      );
      // Non-finite / negative values fall back to default.
      expect(
        clampSidebarWidth(double.nan, windowWidth: 1400),
        PaneLayoutBounds.sidebarDefault,
      );
    });

    test('clampContextPanelWidth respects min, max, and sidebar space', () {
      expect(
        clampContextPanelWidth(120, windowWidth: 1400, activeSidebarWidth: 248),
        PaneLayoutBounds.contextPanelMin,
      );
      expect(
        clampContextPanelWidth(700, windowWidth: 1400, activeSidebarWidth: 248),
        PaneLayoutBounds.contextPanelMax,
      );
      // Window 1200 with 300 sidebar leaves 1200 - 360 - 300 = 540.
      expect(
        clampContextPanelWidth(420, windowWidth: 1200, activeSidebarWidth: 300),
        420,
      );
      // Narrower window 960 with 260 sidebar leaves 960 - 360 - 260 = 340.
      expect(
        clampContextPanelWidth(500, windowWidth: 960, activeSidebarWidth: 260),
        340,
      );
    });

    test('clampFolderTreeWidth preserves track pane space', () {
      expect(
        clampFolderTreeWidth(100, availableWidth: 1000),
        PaneLayoutBounds.folderTreeMin,
      );
      expect(
        clampFolderTreeWidth(800, availableWidth: 1000),
        PaneLayoutBounds.folderTreeMax,
      );
      // Available 650 minus 300 tracks min = 350 max for tree.
      expect(clampFolderTreeWidth(500, availableWidth: 650), 350);
    });
  });

  group('PaneLayoutState persistence', () {
    test('JSON round-trip and corrupt fallback', () {
      const original = PaneLayoutState(
        sidebarWidth: 276.5,
        contextPanelWidth: 390,
        folderTreeWidth: 340,
      );
      final restored = PaneLayoutState.fromJsonString(original.toJsonString());
      expect(restored, original);

      // Corrupt or empty JSON safely returns defaults.
      expect(PaneLayoutState.fromJsonString(null), const PaneLayoutState());
      expect(
        PaneLayoutState.fromJsonString('{bad json'),
        const PaneLayoutState(),
      );
      expect(PaneLayoutState.fromJsonString('[]'), const PaneLayoutState());

      // Out-of-bounds values in saved JSON are clamped cleanly.
      final clamped = PaneLayoutState.fromJsonString(
        '{"sidebar":50,"contextPanel":9999,"folderTree":10}',
      );
      expect(clamped.sidebarWidth, PaneLayoutBounds.sidebarMin);
      expect(clamped.contextPanelWidth, PaneLayoutBounds.contextPanelMax);
      expect(clamped.folderTreeWidth, PaneLayoutBounds.folderTreeMin);
    });

    test('restorePaneLayout hydrates saved values from storage', () async {
      final store = <String, String>{
        SettingKeys.paneWidths:
            '{"sidebar":292,"contextPanel":410,"folderTree":260}',
      };
      final container = ProviderContainer(
        overrides: [
          paneLayoutStorageProvider.overrideWithValue(
            PaneLayoutStorage(
              read: (k) async => store[k],
              write: (k, v) async => store[k] = v,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restorePaneLayout(container);
      final state = container.read(paneLayoutProvider);
      expect(state.sidebarWidth, 292);
      expect(state.contextPanelWidth, 410);
      expect(state.folderTreeWidth, 260);

      container.read(paneLayoutProvider.notifier).resetFolderTreeWidth();
      await Future<void>.delayed(Duration.zero);
      expect(
        PaneLayoutState.fromJsonString(store[SettingKeys.paneWidths])
            .folderTreeWidth,
        PaneLayoutBounds.folderTreeDefault,
      );
    });
  });

  group('Resizable divider widget interactions', () {
    testWidgets(
      'Folder Browser divider drags smoothly, persists on end, and double-click resets',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.reset);

        final store = <String, String>{};
        final container = ProviderContainer(
          overrides: [
            paneLayoutStorageProvider.overrideWithValue(
              PaneLayoutStorage(
                read: (k) async => store[k],
                write: (k, v) async => store[k] = v,
              ),
            ),
            sourcesProvider.overrideWith(_EmptySources.new),
            scopedFolderRootsProvider.overrideWith(
              (ref, scope) async => const [
                FolderRootDto(sourceId: 1, name: 'SONG', trackCount: 10),
              ],
            ),
            folderListingProvider.overrideWith(
              (ref, key) async => const FolderListingDto(
                folders: [
                  FolderEntryDto(name: 'Pop', path: 'Pop', trackCount: 10),
                ],
                trackCount: 0,
              ),
            ),
            folderTracksListProvider.overrideWith((ref, key) {
              final list = PagedList<TrackRowDto>(fetch: (_, _) async => []);
              ref.onDispose(list.dispose);
              return list;
            }),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: FoldersView()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final handle = find.byKey(const ValueKey('folder-pane-resize-handle'));
        expect(handle, findsOneWidget);

        // Verify resizeColumn cursor is configured.
        final mouseRegion = tester.widget<MouseRegion>(
          find.descendant(of: handle, matching: find.byType(MouseRegion)),
        );
        expect(mouseRegion.cursor, SystemMouseCursors.resizeColumn);

        expect(
          container.read(paneLayoutProvider).folderTreeWidth,
          PaneLayoutBounds.folderTreeDefault,
        );

        // Drag divider right by +80 dp -> grows to 380 dp and persists.
        await tester.drag(handle, const Offset(80, 0));
        await tester.pumpAndSettle();
        expect(
          container.read(paneLayoutProvider).folderTreeWidth,
          closeTo(380, 2),
        );
        expect(
          PaneLayoutState.fromJsonString(store[SettingKeys.paneWidths])
              .folderTreeWidth,
          closeTo(380, 2),
        );

        // Double-click divider resets back to default (300 dp) and persists.
        final center = tester.getCenter(handle);
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(
          container.read(paneLayoutProvider).folderTreeWidth,
          PaneLayoutBounds.folderTreeDefault,
        );
      },
    );

    testWidgets(
      'AppShell sidebar and right queue panel dividers drag and double-click reset',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1440, 900);
        addTearDown(tester.view.reset);

        final store = <String, String>{};
        final container = ProviderContainer(
          overrides: [
            paneLayoutStorageProvider.overrideWithValue(
              PaneLayoutStorage(
                read: (k) async => store[k],
                write: (k, v) async => store[k] = v,
              ),
            ),
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            libraryIsEmptyProvider.overrideWith((_) async => true),
            sourcesProvider.overrideWith(_EmptySources.new),
            syncControllerProvider.overrideWith(_DisabledSync.new),
            lanScannerProvider.overrideWithValue(() async => []),
            navBarPositionProvider.overrideWith(_FixedNavPos.new),
            playbackProvider.overrideWith(_ActivePlayback.new),
            currentTrackProvider.overrideWith((_) async => null),
            queueListProvider.overrideWith((ref) {
              final list = PagedList<TrackRowDto>(fetch: (_, _) async => []);
              ref.onDispose(list.dispose);
              return list;
            }),
          ],
        );
        addTearDown(container.dispose);

        // Open right queue context panel.
        container
            .read(desktopSidePaneProvider.notifier)
            .set(DesktopSidePane.queue);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
          ),
        );
        await tester.pumpAndSettle();

        final sidebarHandle = find.byKey(
          const ValueKey('sidebar-resize-handle'),
        );
        final contextHandle = find.byKey(
          const ValueKey('context-panel-resize-handle'),
        );
        expect(sidebarHandle, findsOneWidget);
        expect(contextHandle, findsOneWidget);
        expect(find.byType(LekisSidebar), findsOneWidget);
        expect(find.byType(NowPlayingContextPanel), findsOneWidget);

        // Drag sidebar right by +50 dp.
        await tester.drag(sidebarHandle, const Offset(50, 0));
        await tester.pumpAndSettle();
        expect(
          container.read(paneLayoutProvider).sidebarWidth,
          closeTo(PaneLayoutBounds.sidebarDefault + 50, 2),
        );

        // Drag right context panel LEFT by -60 dp -> widens context panel by +60 dp.
        await tester.drag(contextHandle, const Offset(-60, 0));
        await tester.pumpAndSettle();
        expect(
          container.read(paneLayoutProvider).contextPanelWidth,
          closeTo(PaneLayoutBounds.contextPanelDefault + 60, 2),
        );

        // Verify persisted state has both custom widths.
        final saved = PaneLayoutState.fromJsonString(
          store[SettingKeys.paneWidths],
        );
        expect(
          saved.sidebarWidth,
          closeTo(PaneLayoutBounds.sidebarDefault + 50, 2),
        );
        expect(
          saved.contextPanelWidth,
          closeTo(PaneLayoutBounds.contextPanelDefault + 60, 2),
        );

        // Double-click context panel handle resets it to default.
        final ctxCenter = tester.getCenter(contextHandle);
        await tester.tapAt(ctxCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(ctxCenter);
        await tester.pumpAndSettle();
        expect(
          container.read(paneLayoutProvider).contextPanelWidth,
          PaneLayoutBounds.contextPanelDefault,
        );

        // Double-click sidebar handle resets it to default.
        final sideCenter = tester.getCenter(sidebarHandle);
        await tester.tapAt(sideCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(sideCenter);
        await tester.pumpAndSettle();
        expect(
          container.read(paneLayoutProvider).sidebarWidth,
          PaneLayoutBounds.sidebarDefault,
        );
      },
    );
  });
}
