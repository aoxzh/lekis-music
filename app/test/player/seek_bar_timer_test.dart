// Issue #21: the trailing time next to the seek bar shows the track length by
// default; tapping it toggles to the remaining time and back.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/timer_display_mode.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 1,
    durationMs: 225000, // 3:45
    queueLength: 1,
    queueIndex: 0,
  );
}

class _FakeThrottledPosition extends ThrottledPositionController {
  @override
  int build() => 90000; // 1:30 -> 2:15 remaining
}

const _trailing = ValueKey('player.seek.trailing-time');

Future<void> _pumpSeekBar(
  WidgetTester tester, {
  bool inlineTimes = false,
  double width = 400,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coreEventSourceProvider.overrideWithValue(const Stream.empty()),
        playbackProvider.overrideWith(_FakePlayback.new),
        throttledPositionProvider.overrideWith(_FakeThrottledPosition.new),
      ],
      child: MaterialApp(
        theme: lekisDarkTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: SeekBar(inlineTimes: inlineTimes),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

String _trailingText(WidgetTester tester) {
  final text = tester.widget<Text>(
    find.descendant(of: find.byKey(_trailing), matching: find.byType(Text)),
  );
  return text.data!;
}

void main() {
  group('trailingTimeLabel', () {
    String fmt(int ms) => '${ms ~/ 1000}s';

    test('defaults to the total length and toggles to remaining', () {
      expect(
        trailingTimeLabel(
          positionMs: 90000,
          durationMs: 225000,
          showRemaining: false,
          format: fmt,
        ),
        '225s',
      );
      expect(
        trailingTimeLabel(
          positionMs: 90000,
          durationMs: 225000,
          showRemaining: true,
          format: fmt,
        ),
        '-135s',
      );
    });

    test('unknown duration shows placeholder; remaining never negative', () {
      for (final showRemaining in const [false, true]) {
        expect(
          trailingTimeLabel(
            positionMs: 5000,
            durationMs: 0,
            showRemaining: showRemaining,
            format: fmt,
          ),
          '--:--',
        );
      }
      expect(
        trailingTimeLabel(
          positionMs: 300000,
          durationMs: 225000,
          showRemaining: true,
          format: fmt,
        ),
        '-0s',
      );
    });
  });

  for (final inline in const [false, true]) {
    testWidgets(
      'SeekBar(inlineTimes: $inline) shows track length, tap toggles remaining',
      (tester) async {
        await _pumpSeekBar(tester, inlineTimes: inline);

        expect(find.text('1:30'), findsOneWidget);
        expect(_trailingText(tester), '3:45');
        expect(find.text('-2:15'), findsNothing);

        await tester.tap(find.byKey(_trailing));
        await tester.pump();
        expect(_trailingText(tester), '-2:15');
        expect(find.text('3:45'), findsNothing);

        await tester.tap(find.byKey(_trailing));
        await tester.pump();
        expect(_trailingText(tester), '3:45');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('trailing time fits narrow widths without overflow', (
    tester,
  ) async {
    for (final inline in const [false, true]) {
      await _pumpSeekBar(tester, inlineTimes: inline, width: 220);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(_trailing));
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('trailing time is a click target for mouse users', (
    tester,
  ) async {
    await _pumpSeekBar(tester);
    final region = tester.widget<MouseRegion>(
      find
          .descendant(
            of: find.byKey(_trailing),
            matching: find.byType(MouseRegion),
          )
          .first,
    );
    expect(region.cursor, SystemMouseCursors.click);
  });

  test('showRemainingTimeProvider defaults to total length', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(showRemainingTimeProvider), isFalse);
    container.read(showRemainingTimeProvider.notifier).restore(true);
    expect(container.read(showRemainingTimeProvider), isTrue);
  });
}
