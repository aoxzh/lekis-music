// Bug #7: PlaybackController must drop the A-B loop bounds when the core
// reports a different track, otherwise the new track inherits a stale loop.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_providers.dart';

/// Real event handling (registered by `super.build()`), seeded with a track
/// that has an active A-B loop instead of a core snapshot.
class _SeededPlayback extends PlaybackController {
  @override
  PlaybackUiState build() {
    super.build();
    return const PlaybackUiState(
      state: PlaybackStateDto.playing,
      trackId: 7,
      durationMs: 200000,
      abLoopAMs: 10000,
      abLoopBMs: 20000,
    );
  }
}

CoreEventDto _changed(int? trackId, {PlaybackStateDto? state}) =>
    CoreEventDto.playbackChanged(
      state: state ?? PlaybackStateDto.playing,
      trackId: trackId,
      positionMs: BigInt.zero,
      durationMs: BigInt.from(180000),
    );

void main() {
  late StreamController<CoreEventDto> events;
  late ProviderContainer container;

  setUp(() {
    events = StreamController<CoreEventDto>.broadcast();
    container = ProviderContainer(
      overrides: [
        coreEventSourceProvider.overrideWithValue(events.stream),
        playbackProvider.overrideWith(_SeededPlayback.new),
      ],
    );
    // Keep the providers alive for the whole test.
    container.listen(playbackProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await events.close();
  });

  Future<void> emit(CoreEventDto event) async {
    events.add(event);
    await Future<void>.delayed(Duration.zero);
  }

  test('same-track playback updates keep the A-B loop', () async {
    expect(container.read(playbackProvider).abLoopAMs, 10000);

    await emit(_changed(7, state: PlaybackStateDto.paused));

    final state = container.read(playbackProvider);
    expect(state.state, PlaybackStateDto.paused);
    expect(state.abLoopAMs, 10000);
    expect(state.abLoopBMs, 20000);
  });

  test('track change clears both A-B loop bounds', () async {
    await emit(_changed(8));

    final state = container.read(playbackProvider);
    expect(state.trackId, 8);
    expect(state.durationMs, 180000);
    expect(state.abLoopAMs, isNull);
    expect(state.abLoopBMs, isNull);
  });

  test('stopping (no track) also clears the A-B loop', () async {
    await emit(_changed(null, state: PlaybackStateDto.idle));

    final state = container.read(playbackProvider);
    expect(state.trackId, isNull);
    expect(state.abLoopAMs, isNull);
    expect(state.abLoopBMs, isNull);
  });
}
