import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/now_playing/now_playing_backdrop.dart';

Future<ui.Image> _makeTestImage() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(1, 1);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(NowPlayingBackdrop.clearCache);

  test('evicts rejected cover futures so transient read errors do not poison cache', () async {
    NowPlayingBackdrop.clearCache();
    var attempts = 0;

    await expectLater(
      NowPlayingBackdrop.rememberInCacheForTest('cover:transient', () async {
        attempts++;
        throw const FileSystemException('cover bucket still being written');
      }),
      throwsA(isA<FileSystemException>()),
    );
    await Future<void>.delayed(Duration.zero);
    expect(NowPlayingBackdrop.cacheLengthForTest, 0);

    final img = await NowPlayingBackdrop.rememberInCacheForTest(
      'cover:transient',
      () async {
        attempts++;
        return _makeTestImage();
      },
    );
    addTearDown(img.dispose);
    expect(attempts, 2);
    expect(NowPlayingBackdrop.cacheLengthForTest, 1);
  });
}
