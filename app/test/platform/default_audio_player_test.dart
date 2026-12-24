import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/platform/default_audio_player.dart';

void main() {
  group('parseExternalAudioArgs', () {
    test('filters flags and non-audio files while preserving order and deduplicating', () {
      final parsed = parseExternalAudioArgs([
        '--action=play_pause',
        '-v',
        r'"C:\Music\01 - Intro.flac"',
        r'C:\Music\cover.jpg',
        r'C:\Music\02 - Song.mp3',
        r'C:\Music\01 - Intro.flac',
        r'C:\Videos\clip.mp4',
      ]);
      expect(parsed, [
        r'C:\Music\01 - Intro.flac',
        r'C:\Music\02 - Song.mp3',
      ]);
    });

    test('decodes Windows and POSIX file:// URIs', () {
      final parsed = parseExternalAudioArgs([
        'file:///D:/Audio/Music/hello%20world.mp3',
        'file:///mnt/audio/Music/track%2001.opus',
      ]);
      expect(parsed, [
        r'D:\Audio\Music\hello world.mp3',
        '/mnt/audio/Music/track 01.opus',
      ]);
    });

    test('respects optional fileExists predicate', () {
      final parsed = parseExternalAudioArgs(
        [
          '/music/exists.flac',
          '/music/missing.mp3',
        ],
        fileExists: (p) => p == '/music/exists.flac',
      );
      expect(parsed, ['/music/exists.flac']);
    });
  });
}
