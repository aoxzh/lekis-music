// Widget & provider tests for Autoplay / Infinite Radio (`∞`) UI across
// QueuePanel, QueueView, and Playback Settings.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/enrich/enrich_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/autoplay_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/features/settings/settings_page.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/usb_bit_perfect_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

TrackRowDto _track(int id, String title) => TrackRowDto(
  id: id,
  title: title,
  artistLine: 'Artist',
  albumTitle: 'Album',
  durationMs: BigInt.from(180000),
  loved: false,
  isLocal: true,
);

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 10,
    durationMs: 180000,
    queueLength: 2,
    queueIndex: 0,
  );
}

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref, {bool initialAutoplay = false})
    : _autoplay = initialAutoplay;

  bool _autoplay;
  final calls = <bool>[];

  @override
  bool autoplayEnabled() => _autoplay;

  @override
  Future<void> setAutoplayEnabled(bool enabled) async {
    _autoplay = enabled;
    calls.add(enabled);
  }
}

class _FakeSources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [];
}

class _FakePending extends EnrichPendingCountNotifier {
  @override
  int? build() => 0;
}

(ProviderContainer, _FakePlayerActions) _makeQueueContainer({
  bool initialAutoplay = false,
}) {
  final rows = [_track(10, 'Track One'), _track(11, 'Track Two')];
  final paged = PagedList<TrackRowDto>(
    pageSize: 20,
    count: () async => rows.length,
    fetch: (offset, limit) async => rows.skip(offset).take(limit).toList(),
  );
  late _FakePlayerActions actions;
  final container = ProviderContainer(
    overrides: [
      playbackProvider.overrideWith(_FakePlayback.new),
      queueListProvider.overrideWith((ref) {
        ref.onDispose(paged.dispose);
        return paged;
      }),
      queuePreviewProvider.overrideWith((ref) async => rows),
      playerActionsProvider.overrideWith(
        (ref) =>
            actions = _FakePlayerActions(ref, initialAutoplay: initialAutoplay),
      ),
      downloadStateProvider.overrideWith((ref, id) => null),
      trackArtworkProvider.overrideWith((ref, id) async => null),
    ],
  );
  container.read(playerActionsProvider);
  return (container, actions);
}

void main() {
  testWidgets(
    'desktop QueuePanel header toggles Autoplay with active state, feedback, and no overflow',
    (tester) async {
      tester.view.physicalSize = const Size(400, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (container, actions) = _makeQueueContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: LekisLocale(
              locale: const Locale('en', 'US'),
              child: Scaffold(
                body: SizedBox(
                  width: QueuePanel.width,
                  child: QueuePanel(onClose: () {}),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('queue-panel.autoplay'));
      expect(toggle, findsOneWidget);
      expect(find.byTooltip('Autoplay'), findsOneWidget);
      expect(find.byIcon(Icons.all_inclusive_rounded), findsOneWidget);

      IconButton button() => tester.widget<IconButton>(
        find.descendant(of: toggle, matching: find.byType(IconButton)),
      );

      expect(button().isSelected, isFalse);
      expect(container.read(autoplayEnabledProvider), isFalse);

      // Enable Autoplay.
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(actions.calls, [true]);
      expect(container.read(autoplayEnabledProvider), isTrue);
      expect(button().isSelected, isTrue);
      expect(find.text('Autoplay enabled'), findsOneWidget);

      // Disable Autoplay.
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(actions.calls, [true, false]);
      expect(container.read(autoplayEnabledProvider), isFalse);
      expect(button().isSelected, isFalse);
      expect(find.text('Autoplay disabled'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile QueueView header toggles Autoplay and reflects initial state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (container, actions) = _makeQueueContainer(initialAutoplay: true);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const LekisLocale(
              locale: Locale('en', 'US'),
              child: Scaffold(body: QueueView()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('queue-view.autoplay'));
      expect(toggle, findsOneWidget);
      expect(find.byTooltip('Autoplay'), findsOneWidget);

      IconButton button() => tester.widget<IconButton>(
        find.descendant(of: toggle, matching: find.byType(IconButton)),
      );

      expect(button().isSelected, isTrue);
      expect(container.read(autoplayEnabledProvider), isTrue);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(actions.calls, [false]);
      expect(container.read(autoplayEnabledProvider), isFalse);
      expect(button().isSelected, isFalse);
      expect(find.text('Autoplay disabled'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Playback settings exposes Autoplay switch synced with provider',
    (tester) async {
      UiProfile.debugOverride = UiProfile.desktop;
      addTearDown(() => UiProfile.debugOverride = null);
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late _FakePlayerActions actions;
      final container = ProviderContainer(
        overrides: [
          playerActionsProvider.overrideWith(
            (ref) => actions = _FakePlayerActions(ref),
          ),
          usbBitPerfectSupportedProvider.overrideWithValue(false),
          desktopLyricsSupportedProvider.overrideWithValue(false),
          sourcesProvider.overrideWith(_FakeSources.new),
          enrichPendingCountProvider.overrideWith(_FakePending.new),
          downloadsSummaryProvider.overrideWithValue((
            readyCount: 0,
            totalBytes: 0,
            activeCount: 0,
          )),
          aboutInfoProvider.overrideWithValue(
            const AboutInfo(coreVersion: '9.9.9', deviceId: 'dev-1'),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(playerActionsProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const LekisLocale(
              locale: Locale('en', 'US'),
              child: Material(child: SettingsPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const ValueKey('playback.autoplay'));
      await tester.scrollUntilVisible(
        tile,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(tile, findsOneWidget);
      expect(find.text('Autoplay'), findsOneWidget);
      expect(
        find.text('Automatically queue similar songs when the queue ends'),
        findsOneWidget,
      );

      final switchFinder = find.descendant(
        of: tile,
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(switchFinder).value, isFalse);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(actions.calls, [true]);
      expect(container.read(autoplayEnabledProvider), isTrue);
      expect(tester.widget<Switch>(switchFinder).value, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
