import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/main.dart' show installUnhandledErrorLogging;

void main() {
  test('installUnhandledErrorLogging logs errors without swallowing debug assertions', () {
    final origFlutter = FlutterError.onError;
    final origPlatform = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = origFlutter;
      PlatformDispatcher.instance.onError = origPlatform;
    });

    final flutterForwarded = <FlutterErrorDetails>[];
    final logs = <String>[];
    FlutterError.onError = flutterForwarded.add;
    PlatformDispatcher.instance.onError = null;

    // Debug mode: logs PlatformDispatcher errors, chains FlutterError, returns false.
    installUnhandledErrorLogging(log: logs.add, isDebugMode: true);

    final details = FlutterErrorDetails(
      exception: StateError('debug flutter error'),
      stack: StackTrace.current,
    );
    FlutterError.onError!(details);
    expect(flutterForwarded, [details]);

    final handledInDebug = PlatformDispatcher.instance.onError!(
      StateError('debug async error'),
      StackTrace.current,
    );
    expect(handledInDebug, isFalse);
    expect(logs.any((m) => m.contains('[Lekis][UnhandledError]')), isTrue);

    // Release mode: logs both FlutterError stack and PlatformDispatcher errors, returns true.
    logs.clear();
    flutterForwarded.clear();
    FlutterError.onError = flutterForwarded.add;
    PlatformDispatcher.instance.onError = null;
    installUnhandledErrorLogging(log: logs.add, isDebugMode: false);

    FlutterError.onError!(details);
    expect(flutterForwarded, [details]);
    expect(logs.any((m) => m.contains('[Lekis][FlutterError]')), isTrue);

    final handledInRelease = PlatformDispatcher.instance.onError!(
      StateError('release async error'),
      StackTrace.current,
    );
    expect(handledInRelease, isTrue);
    expect(logs.any((m) => m.contains('[Lekis][UnhandledError]')), isTrue);
  });
}
