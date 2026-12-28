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

  group('Windows ShellExecuteW helpers', () {
    test('encodeWindowsUtf16 preserves spaceless metacharacters & Unicode', () {
      const paths = [
        r'C:\Music\Hello,World.mp3',
        r'C:\Music\Track=01.flac',
        r'C:\Music\R&B%100|Live^2!(Deluxe),v=1.mp3',
        'C:\\Music\\"Quoted",曲=1🎵.flac',
      ];
      for (final path in paths) {
        final units = encodeWindowsUtf16(path);
        expect(units, isNotNull);
        expect(units!.last, 0);
        expect(String.fromCharCodes(units.sublist(0, units.length - 1)), path);
      }
    });

    test('encodeWindowsUtf16 rejects embedded NUL characters', () {
      expect(encodeWindowsUtf16('C:\\Music\\bad\u0000path.mp3'), isNull);
    });

    test(
      'shellExecuteOpenWindows returns false for empty, NUL, and missing paths',
      () {
        expect(shellExecuteOpenWindows(''), isFalse);
        expect(shellExecuteOpenWindows('   '), isFalse);
        expect(shellExecuteOpenWindows('C:\\Music\\bad\u0000.mp3'), isFalse);

        final missing =
            '${Directory.systemTemp.path}/lekis_nonexistent_dir_9f8e7d6c/'
            'Hello,World=01&R%100|Live^2!曲.mp3';
        expect(shellExecuteOpenWindows(missing), isFalse);
      },
      skip: !Platform.isWindows,
    );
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
      debugWindowsOpenFileOverride = null;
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
      var invoked = false;
      debugWindowsOpenFileOverride = (_) {
        invoked = true;
        return true;
      };
      final missing = '${temp.path}${Platform.pathSeparator}nope.mp3';
      expect(await revealFile(''), isFalse);
      expect(await revealFile(missing), isFalse);
      expect(await revealDirectory(file.path), isFalse);
      expect(await revealDirectory(missing), isFalse);
      expect(await openFile(''), isFalse);
      expect(await openFile(missing), isFalse);
      expect(invoked, isFalse);
    });

    test(
      'openFile passes spaceless metacharacter paths verbatim to ShellExecuteW',
      () async {
        const names = [
          'Hello,World.mp3',
          'Track=01.flac',
          'R&B%100^Live!Mix(1),v=2.mp3',
          '日本語,曲=01&テスト.flac',
        ];
        final seen = <String>[];
        var nextResult = true;
        debugWindowsOpenFileOverride = (normalizedPath) {
          seen.add(normalizedPath);
          return nextResult;
        };

        for (final name in names) {
          final f = File('${temp.path}${Platform.pathSeparator}$name')
            ..writeAsBytesSync(const [0]);
          // Pass forward slashes + surrounding whitespace to verify normalization.
          final input = '  ${f.path.replaceAll(r'\', '/')}  ';
          expect(await openFile(input), isTrue);
          expect(seen.last, f.path);
        }

        // Propagates ShellExecuteW failure (result <= 32 -> false).
        nextResult = false;
        expect(await openFile(file.path), isFalse);
        expect(seen.last, file.path);
      },
      skip: !Platform.isWindows,
    );
  });
}
