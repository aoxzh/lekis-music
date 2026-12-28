import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/rust/frb_generated.dart';

class _FakeDownloadsApi implements RustLibApi {
  List<OfflineDownloadDto> downloads = const [];
  OfflineStatsDto stats = OfflineStatsDto(
    count: BigInt.zero,
    bytes: BigInt.zero,
  );
  int loadCalls = 0;

  @override
  Future<List<OfflineDownloadDto>> crateApiCoreLibraryOfflineDownloads() async {
    loadCalls++;
    return List<OfflineDownloadDto>.of(downloads);
  }

  @override
  Future<OfflineStatsDto> crateApiCoreLibraryOfflineStats() async => stats;

  @override
  Future<TrackDto> crateApiCoreLibraryGetTrack({required int trackId}) async =>
      TrackDto(
        id: trackId,
        uid: 'uid-$trackId',
        title: 'Track $trackId',
        artists: const ['Artist'],
        durationMs: BigInt.from(180000),
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OfflineDownloadDto _download({
  required int trackId,
  required OfflineStateDto state,
  required int bytes,
  required int total,
}) => OfflineDownloadDto(
  trackId: trackId,
  sourceId: 1,
  cachePath: '/offline/$trackId.flac',
  bytes: BigInt.from(bytes),
  totalBytes: BigInt.from(total),
  state: state,
  createdAt: 1,
  updatedAt: 2,
);

void main() {
  test('DownloadsController keeps receiving progress and refreshes after ref.invalidate', () async {
    final api = _FakeDownloadsApi()
      ..downloads = [
        _download(
          trackId: 1,
          state: OfflineStateDto.downloading,
          bytes: 100,
          total: 1000,
        ),
      ];
    RustLib.initMock(api: api);
    addTearDown(RustLib.dispose);

    final events = StreamController<CoreEventDto>.broadcast();
    addTearDown(events.close);

    final container = ProviderContainer(
      overrides: [coreEventSourceProvider.overrideWithValue(events.stream)],
    );
    addTearDown(container.dispose);

    // Keep provider alive like the Downloads page does.
    final sub = container.listen(downloadsProvider, (_, _) {});
    addTearDown(sub.close);

    final initial = await container.read(downloadsProvider.future);
    expect(initial.entryFor(1)?.downloadedBytes, 100);

    // Simulate Home pull-to-refresh invalidating downloadsProvider.
    container.invalidate(downloadsProvider);
    final afterInvalidate = await container.read(downloadsProvider.future);
    expect(afterInvalidate.entryFor(1)?.downloadedBytes, 100);

    // Progress event after invalidate must still flush (not freeze).
    events.add(
      CoreEventDto.offlineProgress(
        trackId: 1,
        downloaded: BigInt.from(600),
        total: BigInt.from(1000),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 280));
    expect(
      container.read(downloadsProvider).value?.entryFor(1)?.downloadedBytes,
      600,
    );

    // Explicit refresh after invalidate must also apply new state.
    api.downloads = [
      _download(
        trackId: 1,
        state: OfflineStateDto.downloading,
        bytes: 900,
        total: 1000,
      ),
    ];
    await container.read(downloadsProvider.notifier).refresh();
    expect(
      container.read(downloadsProvider).value?.entryFor(1)?.downloadedBytes,
      900,
    );
  });

  test(
    'LanDiscoveryNotifier keeps scanning cleanly after ref.invalidate',
    () async {
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          lanScannerProvider.overrideWithValue(() async {
            calls++;
            return const [];
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(lanDiscoveryProvider, (_, _) {});
      addTearDown(sub.close);

      await container.read(lanDiscoveryProvider.notifier).scan();
      expect(calls, 1);
      expect(container.read(lanDiscoveryProvider).hasScanned, isTrue);

      container.invalidate(lanDiscoveryProvider);
      expect(container.read(lanDiscoveryProvider).hasScanned, isFalse);

      await container.read(lanDiscoveryProvider.notifier).scan();
      expect(calls, 2);
      expect(container.read(lanDiscoveryProvider).hasScanned, isTrue);
    },
  );
}
