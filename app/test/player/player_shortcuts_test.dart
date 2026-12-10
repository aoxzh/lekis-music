import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:material_ui/material_ui.dart';

class _Playback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    trackId: 1,
    state: PlaybackStateDto.playing,
    durationMs: 180000,
    volume: 0.5,
    queueIndex: 1,
    queueLength: 3,
  );
}

class _Actions extends PlayerActions {
  _Actions(super.ref);
  final calls = <String>[];

  @override
  void playPause() => calls.add('playPause');

  @override
  void next() => calls.add('next');

  @override
  void previous() => calls.add('previous');

  @override
  void seekRelative(Duration delta) => calls.add('seek:${delta.inSeconds}');

  @override
  void setVolume(double volume) =>
      calls.add('volume:${volume.toStringAsFixed(2)}');
}

Future<_Actions> _mount(WidgetTester tester, {required Widget child}) async {
  late _Actions actions;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playbackProvider.overrideWith(_Playback.new),
        playerActionsProvider.overrideWith((ref) => actions = _Actions(ref)),
      ],
      child: MaterialApp(
        home: PlayerShortcuts(autofocus: true, child: Scaffold(body: child)),
      ),
    ),
  );
  await tester.pump();
  return actions;
}

Future<void> _sendModified(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

LogicalKeyboardKey _platformModifier() =>
    defaultTargetPlatform == TargetPlatform.macOS
    ? LogicalKeyboardKey.metaLeft
    : LogicalKeyboardKey.controlLeft;

void main() {
  testWidgets(
    'SearchBar focus yields Space, IME confirmation and arrow shortcuts on all desktop platforms',
    (tester) async {
      final controller = TextEditingController(text: '周杰伦');
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      final actions = await _mount(
        tester,
        child: SearchBar(controller: controller, focusNode: focusNode),
      );

      await tester.tap(find.byType(SearchBar));
      await tester.pump();
      expect(focusNode.hasPrimaryFocus, isTrue);

      // Plain Space must stay unhandled by Flutter so the platform text input
      // or CJK IME receives it instead of toggling playback.
      final spaceHandled = await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(spaceHandled, isFalse);
      expect(actions.calls, isEmpty);

      // Active IME composition + Space (candidate confirmation) must not pause.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'zhou',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        ),
      );
      await tester.pump();
      final imeSpaceHandled = await tester.sendKeyEvent(
        LogicalKeyboardKey.space,
      );
      expect(imeSpaceHandled, isFalse);
      expect(actions.calls, isEmpty);

      // Commit text and verify Shift+Arrow selects text instead of seeking.
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'hello',
          selection: TextSelection.collapsed(offset: 5),
        ),
      );
      await tester.pump();
      await _sendModified(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowLeft,
      );
      expect(actions.calls, isEmpty);
      expect(
        controller.selection,
        const TextSelection(baseOffset: 5, extentOffset: 4),
      );

      // Ctrl/Cmd + Arrows must not skip tracks or change volume while editing.
      final mod = _platformModifier();
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowLeft);
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowRight);
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowUp);
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowDown);
      expect(actions.calls, isEmpty);

      // Hardware media keys still work even while focused in a search field.
      // Use the Android key map for simulation because Flutter's desktop test
      // simulator omits USB HID media keycodes on some platforms.
      expect(
        await tester.sendKeyEvent(
          LogicalKeyboardKey.mediaPlayPause,
          platform: 'android',
        ),
        isTrue,
      );
      expect(
        await tester.sendKeyEvent(
          LogicalKeyboardKey.mediaTrackNext,
          platform: 'android',
        ),
        isTrue,
      );
      expect(
        await tester.sendKeyEvent(
          LogicalKeyboardKey.mediaTrackPrevious,
          platform: 'android',
        ),
        isTrue,
      );
      expect(actions.calls, ['playPause', 'next', 'previous']);
    },
    variant: TargetPlatformVariant.desktop(),
  );

  testWidgets(
    'PlayerShortcuts triggers Space and arrow shortcuts once focus leaves text input',
    (tester) async {
      final textFocus = FocusNode();
      final bodyFocus = FocusNode();
      addTearDown(textFocus.dispose);
      addTearDown(bodyFocus.dispose);

      final actions = await _mount(
        tester,
        child: Column(
          children: [
            TextField(focusNode: textFocus),
            Focus(focusNode: bodyFocus, child: const Text('Body')),
          ],
        ),
      );

      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.space), isFalse);
      expect(actions.calls, isEmpty);

      bodyFocus.requestFocus();
      await tester.pump();

      final mod = _platformModifier();
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.space), isTrue);
      await _sendModified(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowRight,
      );
      await _sendModified(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowLeft,
      );
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowRight);
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowLeft);
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowUp);
      await _sendModified(tester, mod, LogicalKeyboardKey.arrowDown);

      expect(actions.calls, [
        'playPause',
        'seek:10',
        'seek:-10',
        'next',
        'previous',
        'volume:0.55',
        'volume:0.45',
      ]);
    },
    variant: TargetPlatformVariant.desktop(),
  );

  testWidgets(
    'read-only SelectableText keeps Space play/pause while yielding arrow selection',
    (tester) async {
      final actions = await _mount(
        tester,
        child: const SelectableText('Unsynced lyrics line'),
      );

      await tester.tap(find.byType(SelectableText));
      await tester.pump();

      await _sendModified(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.arrowRight,
      );
      expect(actions.calls, isEmpty);

      expect(await tester.sendKeyEvent(LogicalKeyboardKey.space), isTrue);
      expect(actions.calls, ['playPause']);
    },
    variant: TargetPlatformVariant.desktop(),
  );
}
