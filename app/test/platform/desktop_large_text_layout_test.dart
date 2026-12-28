import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart'
    show FolderEntryDto, FolderListingDto, FolderRootDto;
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_models.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/folders_view.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/paged_track_list.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/settings_search.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/app_shell.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/shell/sidebar.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [
    SourceConfigDto(
      id: 1,
      kind: SourceKindDto.local,
      name: 'Music',
      addresses: ['/music'],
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

class _FixedPlayback extends PlaybackController {
  _FixedPlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;
}

class _FixedListDensity extends ListDensityNotifier {
  _FixedListDensity([this._initial = ListDensity.comfortable]);
  final ListDensity _initial;

  @override
  ListDensity build() => _initial;

  @override
  Future<void> set(ListDensity value) async => state = value;
}

class _SpyDownloadsController extends DownloadsController {
  _SpyDownloadsController({required this.resultFor});

  final int Function(List<int> ids) resultFor;
  final List<List<int>> calls = [];

  @override
  Future<DownloadsState> build() async =>
      DownloadsState(entries: const [], readyCount: 0, totalBytes: 0);

  @override
  Future<int> downloadTracks(List<int> trackIds) async {
    calls.add(List<int>.of(trackIds));
    return resultFor(trackIds);
  }
}

List<TrackRowDto> _uniformTasTracks() => [
  for (var i = 0; i < 6; i++)
    TrackRowDto(
      id: 100 + i,
      title: 'TAS Track ${i + 1} 绝对的声音',
      artistLine: 'Reference Artist ${i + 1}',
      albumTitle: 'The Absolute Sound - TAS 1996',
      durationMs: BigInt.from(215000 + i * 1000),
      loved: false,
      isLocal: true,
      qualityBadge: 'FLAC 16/44.1',
    ),
];

List<TrackRowDto> _mixedFolderTracks() => [
  TrackRowDto(
    id: 201,
    title: 'Morning Prelude',
    artistLine: 'Artist A',
    albumTitle: 'Album Alpha',
    durationMs: BigInt.from(180000),
    loved: false,
    isLocal: true,
    qualityBadge: 'FLAC 24/96',
  ),
  TrackRowDto(
    id: 202,
    title: 'Night Nocturne',
    artistLine: 'Artist B',
    albumTitle: 'Album Beta',
    durationMs: BigInt.from(240000),
    loved: false,
    isLocal: true,
    qualityBadge: 'MP3 320',
  ),
];

PagedList<TrackRowDto> _paged(List<TrackRowDto> items) =>
    PagedList<TrackRowDto>(
      pageSize: 50,
      count: () async => items.length,
      fetch: (offset, limit) async {
        if (offset >= items.length) return const [];
        return items.sublist(offset, (offset + limit).clamp(0, items.length));
      },
    );

double _effectiveFontSize(WidgetTester tester, Finder textFinder) {
  final element = tester.element(textFinder);
  final text = tester.widget<Text>(textFinder);
  final defaultStyle = DefaultTextStyle.of(element).style;
  final effective = defaultStyle.merge(text.style);
  final baseSize = effective.fontSize ?? 14.0;
  return MediaQuery.textScalerOf(element).scale(baseSize);
}

void main() {
  group('Desktop 4-pane large-text layout (100% - 200%)', () {
    const folderName = '1.绝对的声音-TAS 1996';

    for (final platform in const [
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      final scales = platform == TargetPlatform.linux
          ? const [1.0, 1.5, 1.75, 2.0]
          : const [1.0, 2.0];
      for (final scale in scales) {
        testWidgets(
          '${platform.name} at ${(scale * 100).round()}% keeps full folder title, '
          'track title > nav font size, and zero overflows in 2126x1008 (380/520/540)',
          (tester) async {
            debugDefaultTargetPlatformOverride = platform;
            UiProfile.debugOverride = UiProfile.desktop;
            addTearDown(() {
              debugDefaultTargetPlatformOverride = null;
              UiProfile.debugOverride = null;
            });

            tester.view.devicePixelRatio = 1.0;
            tester.view.physicalSize = const Size(2126, 1008);
            addTearDown(tester.view.reset);

            final folderTracks = _uniformTasTracks();
            final queueTracks = [
              for (var i = 0; i < 40; i++)
                TrackRowDto(
                  id: 500 + i,
                  title: 'Queue Song $i',
                  artistLine: 'Queue Artist $i',
                  durationMs: BigInt.from(190000),
                  loved: false,
                  isLocal: true,
                ),
            ];

            final folderList = _paged(folderTracks);
            final queueList = _paged(queueTracks);
            addTearDown(folderList.dispose);
            addTearDown(queueList.dispose);

            final container = ProviderContainer(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                libraryIsEmptyProvider.overrideWith((_) async => false),
                sourcesProvider.overrideWith(_FakeSources.new),
                syncControllerProvider.overrideWith(_DisabledSync.new),
                lanScannerProvider.overrideWithValue(() async => []),
                navBarPositionProvider.overrideWith(_FixedNavPos.new),
                listDensityProvider.overrideWith(_FixedListDensity.new),
                playbackProvider.overrideWith(
                  () => _FixedPlayback(
                    const PlaybackUiState(
                      state: PlaybackStateDto.playing,
                      trackId: 500,
                      durationMs: 190000,
                      queueLength: 40,
                      queueIndex: 0,
                    ),
                  ),
                ),
                currentTrackProvider.overrideWith((_) async => null),
                trackArtworkProvider.overrideWith((ref, id) async => null),
                scopedFolderRootsProvider.overrideWith(
                  (ref, scope) async => const [
                    FolderRootDto(sourceId: 1, name: 'Music', trackCount: 2391),
                  ],
                ),
                folderListingProvider.overrideWith((ref, key) async {
                  if (key.path.isEmpty) {
                    return const FolderListingDto(
                      folders: [
                        FolderEntryDto(
                          name: folderName,
                          path: folderName,
                          trackCount: 6,
                        ),
                      ],
                      trackCount: 0,
                    );
                  }
                  return const FolderListingDto(folders: [], trackCount: 6);
                }),
                folderTracksListProvider.overrideWith((ref, key) => folderList),
                queueListProvider.overrideWith((ref) => queueList),
              ],
            );
            addTearDown(container.dispose);

            // Configure custom wide desktop pane widths: 380 / 520 / 540.
            container
                .read(paneLayoutProvider.notifier)
                .adopt(
                  const PaneLayoutState(
                    sidebarWidth: 380,
                    folderTreeWidth: 520,
                    contextPanelWidth: 540,
                  ),
                );
            container
                .read(activeDestinationProvider.notifier)
                .set(LekisDestination.library);
            container
                .read(selectedFolderProvider.notifier)
                .set(
                  const FolderLocation(
                    sourceId: 1,
                    sourceName: 'Music',
                    path: folderName,
                  ),
                );
            container
                .read(desktopSidePaneProvider.notifier)
                .set(DesktopSidePane.queue);

            // Build the 4-pane desktop shell directly around FoldersView.
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: LekisLocale(
                  locale: const Locale('zh', 'CN'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!,
                    ),
                    home: Scaffold(
                      body: Row(
                        children: [
                          LekisSidebar(
                            selected: LekisDestination.library,
                            onSelected: (_) {},
                            width: 380,
                          ),
                          const Expanded(child: FoldersView()),
                          const SizedBox(width: 540, child: QueuePanel()),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            // 1. Folder title `1.绝对的声音-TAS 1996` is NOT truncated!
            final titleFinder = find.byKey(
              const ValueKey('folder-header.title'),
            );
            expect(titleFinder, findsOneWidget);
            final titleParagraph = tester.renderObject<RenderParagraph>(
              titleFinder,
            );
            expect(
              titleParagraph.didExceedMaxLines,
              isFalse,
              reason:
                  'Folder title must not truncate at ${(scale * 100).round()}% on ${platform.name}',
            );

            // Play button & more menu remain visible and unobstructed.
            final playFinder = find.byKey(const ValueKey('folder-header.play'));
            final moreFinder = find.byKey(const ValueKey('folder-header.more'));
            expect(playFinder, findsOneWidget);
            expect(moreFinder, findsOneWidget);
            if (scale >= 1.75) {
              // At high text scale in the 4-pane layout, actions wrap cleanly
              // onto a second row below the folder title.
              expect(
                tester.getTopLeft(playFinder).dy,
                greaterThanOrEqualTo(
                  tester.getBottomLeft(titleFinder).dy - 1.0,
                ),
              );
            }

            // 2. Visual hierarchy: Track title effective font size > Sidebar nav!
            final navTextFinder = find.descendant(
              of: find.byType(LekisSidebar),
              matching: find.text('资料库'),
            );
            final trackTitleFinder = find.text('TAS Track 1 绝对的声音');
            final queueTitleFinder = find.text('Queue Song 0');
            expect(navTextFinder, findsOneWidget);
            expect(trackTitleFinder, findsOneWidget);
            expect(queueTitleFinder, findsOneWidget);

            final navFontSize = _effectiveFontSize(tester, navTextFinder);
            final trackFontSize = _effectiveFontSize(tester, trackTitleFinder);
            final queueFontSize = _effectiveFontSize(tester, queueTitleFinder);

            expect(
              trackFontSize,
              greaterThan(navFontSize),
              reason:
                  'Track title ($trackFontSize) must stay larger than sidebar nav ($navFontSize) at ${(scale * 100).round()}%',
            );
            expect(queueFontSize, closeTo(13.0 * scale, 0.01));
            expect(trackFontSize, closeTo(15.0 * scale, 0.01));
            expect(navFontSize, closeTo(14.0 * scale, 0.01));

            // 3. Zero RenderFlex overflow / exceptions.
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('Responsive 4-pane queue overlay fallback & width restoration', () {
    testWidgets(
      'collapses queue into overlay drawer when squeezed at 200% scale and restores custom widths when widened',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(2126, 1008);
        addTearDown(tester.view.reset);

        final queueList = _paged([
          for (var i = 0; i < 10; i++)
            TrackRowDto(
              id: i + 1,
              title: 'Track $i',
              artistLine: 'Artist $i',
              durationMs: BigInt.from(180000),
              loved: false,
              isLocal: true,
            ),
        ]);
        addTearDown(queueList.dispose);

        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            libraryIsEmptyProvider.overrideWith((_) async => true),
            sourcesProvider.overrideWith(_FakeSources.new),
            syncControllerProvider.overrideWith(_DisabledSync.new),
            lanScannerProvider.overrideWithValue(() async => []),
            navBarPositionProvider.overrideWith(_FixedNavPos.new),
            listDensityProvider.overrideWith(_FixedListDensity.new),
            playbackProvider.overrideWith(
              () => _FixedPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 1,
                  durationMs: 180000,
                  queueLength: 10,
                  queueIndex: 0,
                ),
              ),
            ),
            currentTrackProvider.overrideWith((_) async => null),
            trackArtworkProvider.overrideWith((ref, id) async => null),
            queueListProvider.overrideWith((ref) => queueList),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(paneLayoutProvider.notifier)
            .adopt(
              const PaneLayoutState(
                sidebarWidth: 380,
                contextPanelWidth: 540,
                folderTreeWidth: 520,
              ),
            );
        container
            .read(desktopSidePaneProvider.notifier)
            .set(DesktopSidePane.queue);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: const AppShell(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // At 2126x1008: plenty of room -> docked inline with custom widths.
        expect(
          find.byKey(const ValueKey('context-panel-resize-handle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('context-panel-overlay-drawer')),
          findsNothing,
        );
        expect(
          tester.getSize(find.byType(LekisSidebar)).width,
          closeTo(380, 1),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('context-panel'))).width,
          closeTo(540, 1),
        );

        // Shrink window to 1440x900 at 200% scale: center pane would be
        // 1440 - 380 - 540 = 520 < 620 -> collapses to overlay drawer!
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('context-panel-overlay-drawer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('context-panel-resize-handle')),
          findsNothing,
        );
        // Saved custom widths remain untouched in PaneLayoutState.
        expect(container.read(paneLayoutProvider).sidebarWidth, 380);
        expect(container.read(paneLayoutProvider).contextPanelWidth, 540);

        // Widen window back to 2126x1008 -> docks inline again with exact
        // saved custom widths restored!
        tester.view.physicalSize = const Size(2126, 1008);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('context-panel-overlay-drawer')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('context-panel-resize-handle')),
          findsOneWidget,
        );
        expect(
          tester.getSize(find.byType(LekisSidebar)).width,
          closeTo(380, 1),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('context-panel'))).width,
          closeTo(540, 1),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group(
    'Long queue at 200% scale: Locate Current Track & hover/focus actions',
    () {
      testWidgets(
        'Locate Current Track scrolls highlighted row accurately into viewport at 200% scale',
        (tester) async {
          UiProfile.debugOverride = UiProfile.desktop;
          addTearDown(() => UiProfile.debugOverride = null);

          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = const Size(540, 800);
          addTearDown(tester.view.reset);

          const total = 240;
          const currentIndex = 135;
          final queueTracks = [
            for (var i = 0; i < total; i++)
              TrackRowDto(
                id: i + 1,
                title: 'Queue Item $i',
                artistLine: 'Artist $i',
                durationMs: BigInt.from(200000),
                loved: false,
                isLocal: true,
              ),
          ];
          final list = PagedList<TrackRowDto>(
            pageSize: 60,
            count: () async => queueTracks.length,
            fetch: (offset, limit) async {
              if (offset >= queueTracks.length) return const [];
              return queueTracks.sublist(
                offset,
                (offset + limit).clamp(0, queueTracks.length),
              );
            },
          );
          addTearDown(list.dispose);

          final container = ProviderContainer(
            overrides: [
              listDensityProvider.overrideWith(_FixedListDensity.new),
              playbackProvider.overrideWith(
                () => _FixedPlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: currentIndex + 1,
                    durationMs: 200000,
                    queueLength: total,
                    queueIndex: currentIndex,
                  ),
                ),
              ),
              queueListProvider.overrideWith((ref) => list),
              trackArtworkProvider.overrideWith((ref, id) async => null),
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
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: const TextScaler.linear(2.0),
                      disableAnimations: true,
                    ),
                    child: child!,
                  ),
                  home: const Scaffold(body: QueuePanel()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final listFinder = find.byKey(const ValueKey('queue-panel.list'));
          final listView = tester.widget<ListView>(listFinder);
          final computedExtent = listView.itemExtent!;
          expect(computedExtent, greaterThan(QueuePanel.rowExtent));

          // Scroll far away to the very start of the queue.
          final controller = listView.controller!;
          controller.jumpTo(0);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('queue-panel.row-$currentIndex')),
            findsNothing,
          );

          // Tap "Locate Current Track" button.
          await tester.tap(
            find.byKey(const ValueKey('queue-panel.jump-current')),
          );
          await tester.pumpAndSettle();

          // Highlighted current row must be accurately inside the viewport!
          final currentRow = find.byKey(
            const ValueKey('queue-panel.row-$currentIndex'),
          );
          expect(currentRow, findsOneWidget);
          final listRect = tester.getRect(listFinder);
          final rowRect = tester.getRect(currentRow);
          expect(rowRect.top, greaterThanOrEqualTo(listRect.top - 1));
          expect(rowRect.bottom, lessThanOrEqualTo(listRect.bottom + 1));

          // More menu button is always visible; move/remove hidden until hover.
          expect(
            find.byKey(const ValueKey('queue-panel.row-more-$currentIndex')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Move up'),
            ),
            findsNothing,
          );

          // Hover reveals Move up / Move down / Remove actions.
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(tester.getCenter(currentRow));
          await tester.pumpAndSettle();

          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Move up'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Move down'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Remove from Queue'),
            ),
            findsOneWidget,
          );

          // Moving pointer away hides quick actions again.
          await mouse.moveTo(Offset.zero);
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Move up'),
            ),
            findsNothing,
          );

          // Keyboard focus also reveals quick actions.
          final rowTitle = find.descendant(
            of: currentRow,
            matching: find.text('Queue Item $currentIndex'),
          );
          final focusNode = Focus.of(tester.element(rowTitle));
          focusNode.requestFocus();
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Move up'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: currentRow,
              matching: find.byTooltip('Remove from Queue'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('Uniform-album folder deduplication vs mixed folder display', () {
    Future<void> pumpFolder(
      WidgetTester tester, {
      required List<TrackRowDto> tracks,
      required String folderName,
    }) async {
      UiProfile.debugOverride = UiProfile.desktop;
      addTearDown(() => UiProfile.debugOverride = null);
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final list = _paged(tracks);
      addTearDown(list.dispose);

      final container = ProviderContainer(
        overrides: [
          sourcesProvider.overrideWith(_FakeSources.new),
          listDensityProvider.overrideWith(_FixedListDensity.new),
          playbackProvider.overrideWith(
            () => _FixedPlayback(const PlaybackUiState()),
          ),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          scopedFolderRootsProvider.overrideWith(
            (ref, scope) async => const [
              FolderRootDto(sourceId: 1, name: 'Music', trackCount: 10),
            ],
          ),
          folderListingProvider.overrideWith(
            (ref, key) async =>
                FolderListingDto(folders: const [], trackCount: tracks.length),
          ),
          folderTracksListProvider.overrideWith((ref, key) => list),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(selectedFolderProvider.notifier)
          .set(
            FolderLocation(sourceId: 1, sourceName: 'Music', path: folderName),
          );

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
    }

    testWidgets(
      'uniform album folder shows album + quality once in header and omits row repetition',
      (tester) async {
        await pumpFolder(
          tester,
          tracks: _uniformTasTracks(),
          folderName: 'TAS 1996',
        );

        expect(
          find.byKey(const ValueKey('folder-header.shared-album')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('folder-header.shared-quality')),
          findsOneWidget,
        );
        expect(
          find.textContaining('The Absolute Sound - TAS 1996'),
          findsOneWidget,
        );
        expect(find.text('FLAC 16/44.1'), findsOneWidget);

        // Individual TrackTile rows only show artist, without repeating album/badge.
        final firstTile = find.byType(TrackTile).first;
        expect(
          find.descendant(
            of: firstTile,
            matching: find.textContaining('The Absolute Sound - TAS 1996'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: firstTile,
            matching: find.byType(TrackQualityBadge),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: firstTile,
            matching: find.text('Reference Artist 1'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'mixed folder keeps per-track album and quality badges on each row',
      (tester) async {
        await pumpFolder(
          tester,
          tracks: _mixedFolderTracks(),
          folderName: 'Mixed Singles',
        );

        expect(
          find.byKey(const ValueKey('folder-header.shared-album')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('folder-header.shared-quality')),
          findsNothing,
        );
        expect(find.text('Artist A · Album Alpha'), findsOneWidget);
        expect(find.text('Artist B · Album Beta'), findsOneWidget);
        expect(find.text('FLAC 24/96'), findsOneWidget);
        expect(find.text('MP3 320'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Independent List Density setting & search', () {
    testWidgets(
      'toggling comfortable vs compact changes row height without shrinking text',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(900, 800);
        addTearDown(tester.view.reset);

        final tracks = _uniformTasTracks().take(3).toList();
        final list = _paged(tracks);
        addTearDown(list.dispose);

        final densityNotifier = _FixedListDensity(ListDensity.comfortable);
        final container = ProviderContainer(
          overrides: [
            listDensityProvider.overrideWith(() => densityNotifier),
            playbackProvider.overrideWith(
              () => _FixedPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 100,
                  durationMs: 215000,
                  queueLength: 3,
                  queueIndex: 0,
                ),
              ),
            ),
            queueListProvider.overrideWith((ref) => list),
            trackArtworkProvider.overrideWith((ref, id) async => null),
          ],
        );
        addTearDown(container.dispose);

        for (final scale in const [1.0, 2.0]) {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: LekisLocale(
                locale: const Locale('en', 'US'),
                child: MaterialApp(
                  theme: lekisDarkTheme(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: Row(
                      children: [
                        Expanded(child: PagedTrackList(list: list)),
                        const SizedBox(width: 360, child: QueuePanel()),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await densityNotifier.set(ListDensity.comfortable);
          await tester.pumpAndSettle();

          final trackTileFinder = find.byType(TrackTile).first;
          final queueRowFinder = find.byKey(
            const ValueKey('queue-panel.row-0'),
          );
          final trackTitleFinder = find
              .descendant(
                of: trackTileFinder,
                matching: find.text('TAS Track 1 绝对的声音'),
              )
              .first;
          final queueTitleFinder = find
              .descendant(
                of: queueRowFinder,
                matching: find.text('TAS Track 1 绝对的声音'),
              )
              .first;

          final comfortableTrackHeight = tester.getSize(trackTileFinder).height;
          final comfortableQueueHeight = tester.getSize(queueRowFinder).height;
          final comfortableTrackFont = _effectiveFontSize(
            tester,
            trackTitleFinder,
          );
          final comfortableQueueFont = _effectiveFontSize(
            tester,
            queueTitleFinder,
          );

          await densityNotifier.set(ListDensity.compact);
          await tester.pumpAndSettle();

          final compactTrackHeight = tester.getSize(trackTileFinder).height;
          final compactQueueHeight = tester.getSize(queueRowFinder).height;
          final compactTrackFont = _effectiveFontSize(tester, trackTitleFinder);
          final compactQueueFont = _effectiveFontSize(tester, queueTitleFinder);

          expect(
            compactTrackHeight,
            lessThan(comfortableTrackHeight),
            reason:
                'Compact track row must be shorter than comfortable at ${scale}x',
          );
          expect(
            compactQueueHeight,
            lessThan(comfortableQueueHeight),
            reason:
                'Compact queue row must be shorter than comfortable at ${scale}x',
          );
          // Text sizes must stay completely unchanged!
          expect(compactTrackFont, equals(comfortableTrackFont));
          expect(compactQueueFont, equals(comfortableQueueFont));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('settings search indexes List density in English and Chinese', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      late List<SettingsSearchItem> enResults;
      late List<SettingsSearchItem> zhResults;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LekisLocale(
            locale: const Locale('en', 'US'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Consumer(
                builder: (context, ref, _) {
                  enResults = searchSettings(ref, 'list density');
                  zhResults = searchSettings(ref, '紧凑');
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      expect(
        enResults.any((i) => i.key == const ValueKey('settings-list-density')),
        isTrue,
      );
      expect(
        zhResults.any((i) => i.key == const ValueKey('settings-list-density')),
        isTrue,
      );
    });
  });

  group('Case #13: Bulk download snackbar feedback', () {
    testWidgets(
      'pure local selection reports already available offline without calling downloadTracks',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(960, 760);
        addTearDown(tester.view.reset);

        final localTracks = [
          for (var i = 0; i < 2; i++)
            TrackRowDto(
              id: i + 1,
              title: 'Local Song ${i + 1}',
              artistLine: 'Local Artist',
              durationMs: BigInt.from(180000),
              loved: false,
              isLocal: true,
            ),
        ];
        final list = _paged(localTracks);
        addTearDown(list.dispose);

        final spy = _SpyDownloadsController(resultFor: (_) => 0);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              listDensityProvider.overrideWith(_FixedListDensity.new),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              downloadsProvider.overrideWith(() => spy),
            ],
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: PagedTrackList(list: list)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('Local Song 1'));
        await tester.pump();
        await tester.tap(find.text('Local Song 2'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.batch-download')),
        );
        await tester.pumpAndSettle();

        expect(spy.calls, isEmpty);
        expect(
          find.text('Selected songs are already available offline'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'mixed local + remote selection only sends remote ids and reports actual queued count',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(960, 760);
        addTearDown(tester.view.reset);

        final mixedTracks = [
          TrackRowDto(
            id: 1,
            title: 'Local Song',
            artistLine: 'Artist',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: true,
          ),
          TrackRowDto(
            id: 2,
            title: 'Remote Song A',
            artistLine: 'Artist',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: false,
          ),
          TrackRowDto(
            id: 3,
            title: 'Remote Song B',
            artistLine: 'Artist',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: false,
          ),
        ];
        final list = _paged(mixedTracks);
        addTearDown(list.dispose);

        // Simulate one remote track already cached offline, so only 1 newly queued.
        final spy = _SpyDownloadsController(resultFor: (_) => 1);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              listDensityProvider.overrideWith(_FixedListDensity.new),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              downloadsProvider.overrideWith(() => spy),
            ],
            child: LekisLocale(
              locale: const Locale('en', 'US'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: PagedTrackList(list: list)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('Local Song'));
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.select-all')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('paged-track-list.batch-download')),
        );
        await tester.pumpAndSettle();

        expect(spy.calls, [
          [2, 3],
        ]);
        expect(
          find.text('Queued 1 songs for offline download'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
