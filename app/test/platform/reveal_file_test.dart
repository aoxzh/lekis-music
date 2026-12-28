import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/platform/reveal_file.dart';

void main() {
  group('normalizeRevealPath', () {
    test('converts forward slashes to backslashes on Windows', () {
      expect(
        normalizeRevealPath(
          '  C:/Music/Album/01 - Track.flac  ',
          isWindows: true,
        ),
        r'C:\Music\Album\01 - Track.flac',
      );
    });

    test('preserves POSIX separators when not Windows', () {
      expect(
        normalizeRevealPath('/music/library/01.flac', isWindows: false),
        '/music/library/01.flac',
      );
    });

    test('returns empty string for blank input', () {
      expect(normalizeRevealPath('   ', isWindows: true), '');
      expect(normalizeRevealPath('', isWindows: false), '');
    });
  });

  group('revealParentDirectory', () {
    test('handles Windows nested paths and drive roots', () {
      expect(
        revealParentDirectory('C:/Music/Artist/song.mp3', isWindows: true),
        r'C:\Music\Artist',
      );
      expect(revealParentDirectory(r'C:\song.mp3', isWindows: true), r'C:\');
    });

    test('handles Windows directory paths with trailing slashes', () {
      expect(
        revealParentDirectory(r'C:\Music\Album\\', isWindows: true),
        r'C:\Music',
      );
    });

    test('handles POSIX paths', () {
      expect(
        revealParentDirectory('/music/library/track.flac', isWindows: false),
        '/music/library',
      );
    });
  });

  group('Linux gdbus ShowItems formatting', () {
    test('escapes spaces, quotes, and backslashes safely in URI', () {
      final uri = formatLinuxShowItemsUri("/tmp/My Music/it's \"loud\".flac");
      expect(uri, startsWith('file://'));
      expect(uri, contains('My%20Music'));
      expect(uri, contains('%27'));
      expect(uri, contains('%22'));
      expect(uri, isNot(contains("'")));
      expect(uri, isNot(contains('"')));
    });

    test('builds valid gdbus ShowItems argument vector', () {
      final args = buildLinuxShowItemsArgs("/tmp/song's.flac");
      expect(args.sublist(0, 8), [
        'call',
        '--session',
        '--dest',
        'org.freedesktop.FileManager1',
        '--object-path',
        '/org/freedesktop/FileManager1',
        '--method',
        'org.freedesktop.FileManager1.ShowItems',
      ]);
      expect(args[8], startsWith("['file://"));
      expect(args[8], endsWith("']"));
      expect(args[9], '');
    });
  });

  group('buildWindowsRevealArgs', () {
    test('uses /select, for normal files and normalizes slashes', () {
      expect(
        buildWindowsRevealArgs(
          'C:/Music/Artist/01 Song.flac',
          isDirectory: false,
        ),
        ['/select,', r'C:\Music\Artist\01 Song.flac'],
      );
    });

    test('opens directory directly without /select,', () {
      expect(buildWindowsRevealArgs('C:/Music/Album', isDirectory: true), [
        r'C:\Music\Album',
      ]);
    });

    test('falls back to parent directory for filenames containing commas', () {
      expect(
        buildWindowsRevealArgs('C:/Music/Hello,World.mp3', isDirectory: false),
        [r'C:\Music'],
      );
    });
  });

  group('buildWindowsOpenCommand', () {
    test('uses explorer.exe directly and preserves shell metacharacters', () {
      final cmd = buildWindowsOpenCommand(
        '  C:/Music/R&B 100%|Live^2! (Deluxe),Mix.mp3  ',
      );
      expect(cmd.executable, 'explorer.exe');
      expect(cmd.executable.toLowerCase(), isNot('cmd'));
      expect(cmd.arguments, [r'C:\Music\R&B 100%|Live^2! (Deluxe),Mix.mp3']);
    });
  });

  group('existence checks', () {
    late Directory temp;
    late File file;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('lekis_reveal_test_');
      file = File('${temp.path}${Platform.pathSeparator}track.flac')
        ..writeAsBytesSync(const [0]);
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('inspectRevealEntity distinguishes file, directory, and missing', () {
      expect(inspectRevealEntity(file.path), FileSystemEntityType.file);
      expect(inspectRevealEntity(temp.path), FileSystemEntityType.directory);
      expect(
        inspectRevealEntity('${temp.path}${Platform.pathSeparator}missing.mp3'),
        FileSystemEntityType.notFound,
      );
      expect(inspectRevealEntity(''), FileSystemEntityType.notFound);
    });

    test('reveal/open return false for empty or missing paths', () async {
      final missing = '${temp.path}${Platform.pathSeparator}nope.mp3';
      expect(await revealFile(''), isFalse);
      expect(await revealFile(missing), isFalse);
      expect(await revealDirectory(file.path), isFalse);
      expect(await revealDirectory(missing), isFalse);
      expect(await openFile(''), isFalse);
      expect(await openFile(missing), isFalse);
    });
  });
}
