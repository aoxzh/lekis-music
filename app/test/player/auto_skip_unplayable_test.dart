import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';

void main() {
  test('SettingKeys.autoSkipUnplayable matches Rust core setting key', () {
    expect(SettingKeys.autoSkipUnplayable, 'playback.auto_skip_unplayable');
  });

  test(
    'TrackSkipped event surfaces concise toast via playbackErrorProvider',
    () async {
      final events = StreamController<CoreEventDto>.broadcast();
      addTearDown(events.close);

      final container = ProviderContainer(
        overrides: [coreEventSourceProvider.overrideWithValue(events.stream)],
      );
      addTearDown(container.dispose);

      // Mount PlaybackController so it listens to coreEventsProvider.
      container.listen(playbackProvider, (_, _) {});
      final failures = <String>[];
      container.listen<PlaybackFailure?>(playbackErrorProvider, (_, next) {
        if (next != null) failures.add(next.message);
      });

      events.add(
        const CoreEventDto.trackSkipped(
          trackId: 42,
          title: 'Corrupted Song',
          reason: 'file not found',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(failures, hasLength(1));
      expect(failures.single, contains('Corrupted Song'));

      events.add(
        const CoreEventDto.trackSkipped(
          trackId: 43,
          title: '   ',
          reason: 'network offline',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(failures, hasLength(2));
      expect(failures.last, isNotEmpty);
      expect(failures.last, isNot(contains('Corrupted Song')));
    },
  );
}
