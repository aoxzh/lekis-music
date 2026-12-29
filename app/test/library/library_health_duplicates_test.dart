// Widget & unit tests for Case #1 UI safety in duplicate cleanup:
// - Physical disk deletion is OFF by default (library-only removal unless opted in).
// - CUE / multi-track shared files are detected, warned clearly, and excluded
//   from single-track physical deletion candidates.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_health_page.dart';
import 'package:lekis/src/features/library/library_health_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingGateway implements UnifiedLibraryGateway {
  final deleted = <(int, String, bool)>[];

  @override
  Future<bool> deleteDuplicateFile({
    required int sourceId,
    required String path,
    required bool deleteSourceFile,
  }) async {
    deleted.add((sourceId, path, deleteSourceFile));
    return true;
  }

  @override
  Future<int> mergeTracks(int keepId, List<int> absorbIds) async =>
      absorbIds.length;

  @override
  Future<int> splitTrackSource({
    required int trackId,
    required int sourceId,
    int? fileId,
    String? externalId,
  }) async => 1;

  @override
  Future<List<TrackSourceInfoDto>> trackSources(int trackId) async => const [];
}

class _SpyPlayerActions extends PlayerActions {
  _SpyPlayerActions(super.ref);

  final playedCopies = <(int, int?, String)>[];
  final playedTracks = <List<int>>[];

  @override
  Future<void> playTrackCopy({
    required int trackId,
    int? sourceId,
    required String path,
  }) async {
    playedCopies.add((trackId, sourceId, path));
  }

  @override
  void playTracks(List<int> trackIds, {int start = 0, bool shuffle = false}) {
    playedTracks.add(trackIds);
  }
}

DuplicateTrackDto _track({
  required int trackId,
  required String path,
  required bool keep,
  String? format,
  String? codec,
  int sourceId = 1,
}) => DuplicateTrackDto(
  trackId: trackId,
  sourceId: sourceId,
  title: 'Track A',
  artistLine: 'Artist',
  albumTitle: 'Album',
  albumId: 1,
  path: path,
  durationMs: BigInt.from(200000),
  sizeBytes: BigInt.from(keep ? 30000000 : 6000000),
  format: format ?? (keep ? 'FLAC' : 'MP3'),
  codec: codec ?? (keep ? 'flac' : 'mp3'),
  bitrateKbps: keep ? 960 : 320,
  bitDepth: keep ? 16 : null,
  sampleRate: 44100,
  qualityScore: keep ? 100 : 50,
  suggestedKeep: keep,
);

Widget _pumpHealthPage(
  _RecordingGateway gateway,
  List<DuplicateGroupDto> groups, {
  void Function(_SpyPlayerActions actions)? onActionsCreated,
}) {
  final paged = PagedList<DuplicateGroupDto>(
    pageSize: 20,
    maxCachedPages: 2,
    fetch: (_, _) async => groups,
    count: () async => groups.length,
  );
  return ProviderScope(
    overrides: [
      unifiedLibraryGatewayProvider.overrideWithValue(gateway),
      if (onActionsCreated != null)
        playerActionsProvider.overrideWith((ref) {
          final actions = _SpyPlayerActions(ref);
          onActionsCreated(actions);
          return actions;
        }),
      libraryHealthSummaryProvider.overrideWith(
        (_) async => LibraryHealthSummaryDto(
          totalTracks: BigInt.from(groups.length * 2),
          duplicateGroups: BigInt.from(groups.length),
          missingCover: BigInt.zero,
          missingLyrics: BigInt.zero,
          missingTags: BigInt.zero,
          fakeLossless: BigInt.zero,
          unreadableFiles: BigInt.zero,
        ),
      ),
      duplicateGroupListProvider.overrideWithValue(paged),
    ],
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: const LibraryHealthPage(),
    ),
  );
}

void main() {
  group('isSharedOrCueDuplicate', () {
    test('detects .cue paths, CUE format/codec, and shared file paths', () {
      final cuePathTrack = _track(
        trackId: 2,
        path: '/music/album/disc.cue#track01',
        keep: false,
      );
      final cueFormatTrack = _track(
        trackId: 3,
        path: '/music/album/disc.mp3',
        keep: false,
        format: 'MP3 (CUE)',
      );
      final sharedA = _track(
        trackId: 4,
        path: '/music/album/shared.flac',
        keep: true,
      );
      final sharedB = _track(
        trackId: 5,
        path: r'/music\album\shared.flac',
        keep: false,
      );
      final standalone = _track(
        trackId: 6,
        path: '/music/album/standalone.mp3',
        keep: false,
      );
      final group = DuplicateGroupDto(
        key: 'meta:test',
        title: 'Track A',
        artistLine: 'Artist',
        albumTitle: 'Album',
        albumId: 1,
        keepTrackId: 4,
        tracks: [cuePathTrack, cueFormatTrack, sharedA, sharedB, standalone],
      );

      expect(isSharedOrCueDuplicate(cuePathTrack, group), isTrue);
      expect(isSharedOrCueDuplicate(cueFormatTrack, group), isTrue);
      expect(isSharedOrCueDuplicate(sharedB, group), isTrue);
      expect(isSharedOrCueDuplicate(standalone, group), isFalse);
    });
  });

  testWidgets(
    'duplicate delete dialog defaults physical disk deletion to OFF and allows explicit opt-in',
    (tester) async {
      final gateway = _RecordingGateway();
      final group = DuplicateGroupDto(
        key: 'meta:normal',
        title: 'Normal Song',
        artistLine: 'Artist',
        albumTitle: 'Album',
        albumId: 1,
        keepTrackId: 10,
        tracks: [
          _track(trackId: 10, path: '/lib/normal.flac', keep: true),
          _track(trackId: 11, path: '/lib/normal.mp3', keep: false),
        ],
      );

      await tester.pumpWidget(_pumpHealthPage(gateway, [group]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Normal Song'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('duplicate.delete-lower.10')));
      await tester.pumpAndSettle();

      // Default: checkbox is unchecked (library-only removal).
      final toggle = find.byKey(const ValueKey('duplicate.delete-disk-toggle'));
      expect(tester.widget<CheckboxListTile>(toggle).value, isFalse);

      await tester.tap(find.byKey(const ValueKey('duplicate.delete-confirm')));
      await tester.pumpAndSettle();
      expect(gateway.deleted, [(1, '/lib/normal.mp3', false)]);

      // Second time: user explicitly opts into physical disk deletion.
      gateway.deleted.clear();
      await tester.tap(find.byKey(const ValueKey('duplicate.delete-lower.10')));
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(toggle).value, isTrue);

      await tester.tap(find.byKey(const ValueKey('duplicate.delete-confirm')));
      await tester.pumpAndSettle();
      expect(gateway.deleted, [(1, '/lib/normal.mp3', true)]);
    },
  );

  testWidgets(
    'CUE and shared-file duplicates are excluded from deletion with clear warning',
    (tester) async {
      final gateway = _RecordingGateway();
      final cueOnlyGroup = DuplicateGroupDto(
        key: 'meta:cue-only',
        title: 'CUE Track',
        artistLine: 'Artist',
        albumTitle: 'Album',
        albumId: 1,
        keepTrackId: 20,
        tracks: [
          _track(trackId: 20, path: '/lib/a.flac', keep: true),
          _track(
            trackId: 21,
            path: '/lib/disc.cue#track01',
            keep: false,
            format: 'CUE',
          ),
        ],
      );
      final mixedGroup = DuplicateGroupDto(
        key: 'meta:mixed',
        title: 'Mixed Track',
        artistLine: 'Artist',
        albumTitle: 'Album',
        albumId: 2,
        keepTrackId: 30,
        tracks: [
          _track(trackId: 30, path: '/lib/shared.flac', keep: true),
          _track(trackId: 31, path: '/lib/shared.flac', keep: false),
          _track(trackId: 32, path: '/lib/extra.mp3', keep: false),
        ],
      );

      await tester.pumpWidget(
        _pumpHealthPage(gateway, [cueOnlyGroup, mixedGroup]),
      );
      await tester.pumpAndSettle();

      // 1. CUE-only group: bulk delete button hidden, per-row delete hidden, warnings shown.
      await tester.tap(find.text('CUE Track'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('duplicate.delete-lower.20')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('duplicate.delete-row.21')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('duplicate.shared-cue-warning.21')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('duplicate.shared-cue-banner.20')),
        findsOneWidget,
      );

      // 2. Mixed group: shared copy (31) protected; standalone copy (32) still removable (library-only by default).
      await tester.tap(find.text('Mixed Track'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('duplicate.delete-row.31')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('duplicate.shared-cue-warning.31')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('duplicate.delete-row.32')),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('duplicate.delete-lower.30')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('duplicate.delete-lower.30')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('duplicate.delete-confirm')));
      await tester.pumpAndSettle();

      // Only the standalone MP3 was removed, and with deleteSourceFile: false by default.
      expect(gateway.deleted, [(1, '/lib/extra.mp3', false)]);
    },
  );

  testWidgets(
    'Issue #31: play button on each duplicate copy plays that exact (sourceId, path) copy instead of shared trackId',
    (tester) async {
      final gateway = _RecordingGateway();
      late _SpyPlayerActions actions;
      // Both copies share trackId=42 (already unified), with distinct paths.
      final group = DuplicateGroupDto(
        key: 'meta:unified-song',
        title: 'Unified Song',
        artistLine: 'Artist',
        albumTitle: 'Album',
        albumId: 1,
        keepTrackId: 42,
        tracks: [
          _track(trackId: 42, sourceId: 1, path: 'Album/01.flac', keep: true),
          _track(trackId: 42, sourceId: 2, path: 'Album/02.mp3', keep: false),
        ],
      );

      await tester.pumpWidget(
        _pumpHealthPage(gateway, [group], onActionsCreated: (a) => actions = a),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unified Song'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('duplicate.play-row.42.Album/01.flac')),
      );
      await tester.tap(
        find.byKey(const ValueKey('duplicate.play-row.42.Album/02.mp3')),
      );
      await tester.pumpAndSettle();

      expect(actions.playedTracks, isEmpty);
      expect(actions.playedCopies, [
        (42, 1, 'Album/01.flac'),
        (42, 2, 'Album/02.mp3'),
      ]);
    },
  );
}
