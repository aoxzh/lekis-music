import 'dart:io';

import 'package:flutter/foundation.dart';

/// Whether the current platform has a file manager we can reveal files in.
bool get canRevealFiles => !Platform.isAndroid && !Platform.isIOS;

/// Normalizes [path] separators for the target platform (converts `/` to `\`
/// on Windows and strips surrounding whitespace).
@visibleForTesting
String normalizeRevealPath(String path, {bool? isWindows}) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return '';
  final windows = isWindows ?? Platform.isWindows;
  return windows ? trimmed.replaceAll('/', r'\') : trimmed;
}

/// Returns the parent directory of [path] using the appropriate separator.
@visibleForTesting
String revealParentDirectory(String path, {bool? isWindows}) {
  final normalized = normalizeRevealPath(path, isWindows: isWindows);
  if (normalized.isEmpty) return '';
  final windows = isWindows ?? Platform.isWindows;
  if (windows) {
    final withoutTrailing = normalized.replaceFirst(
      RegExp(r'(?<![A-Za-z]:)\\+$'),
      '',
    );
    final idx = withoutTrailing.lastIndexOf(r'\');
    if (idx < 0) return withoutTrailing;
    if (idx == 2 && withoutTrailing.length >= 3 && withoutTrailing[1] == ':') {
      return withoutTrailing.substring(0, 3);
    }
    return withoutTrailing.substring(0, idx);
  }
  final parent = File(normalized).parent.path;
  return parent.isEmpty ? normalized : parent;
}

/// Formats a `file://` URI safely for embedding inside a single-quoted D-Bus
/// GVariant array literal (`['...']`).
@visibleForTesting
String formatLinuxShowItemsUri(String path) {
  final uri = Uri.file(path, windows: false).toString();
  // Uri.file leaves single quotes unencoded; escape them so the GVariant
  // string literal cannot break or inject tokens.
  return uri
      .replaceAll(r'\', '%5C')
      .replaceAll("'", '%27')
      .replaceAll('"', '%22');
}

/// Builds the `gdbus` command arguments for `org.freedesktop.FileManager1.ShowItems`.
@visibleForTesting
List<String> buildLinuxShowItemsArgs(String path) {
  final escapedUri = formatLinuxShowItemsUri(path);
  return [
    'call',
    '--session',
    '--dest',
    'org.freedesktop.FileManager1',
    '--object-path',
    '/org/freedesktop/FileManager1',
    '--method',
    'org.freedesktop.FileManager1.ShowItems',
    "['$escapedUri']",
    '',
  ];
}

/// Builds `explorer.exe` arguments for revealing [path] on Windows.
///
/// Windows `explorer.exe` splits unquoted commas inside `/select,` paths, and
/// Dart's `Process.start` only quotes args containing whitespace or quotes.
/// When a file path contains a comma (with no built-in way to pass a raw
/// unescaped `/select,"path"` command line), open the parent directory instead
/// so Explorer never falls back to Documents.
@visibleForTesting
List<String> buildWindowsRevealArgs(String path, {required bool isDirectory}) {
  final normalized = normalizeRevealPath(path, isWindows: true);
  if (isDirectory) return [normalized];
  if (normalized.contains(',')) {
    final parent = revealParentDirectory(normalized, isWindows: true);
    return [parent.isEmpty ? normalized : parent];
  }
  return ['/select,', normalized];
}

/// Returns the [FileSystemEntityType] for [path], or `notFound` on error.
@visibleForTesting
FileSystemEntityType inspectRevealEntity(String path) {
  if (path.isEmpty) return FileSystemEntityType.notFound;
  try {
    return FileSystemEntity.typeSync(path, followLinks: true);
  } catch (_) {
    return FileSystemEntityType.notFound;
  }
}

/// Reveals [path] in the system file manager. Directories are opened directly;
/// regular files are selected/highlighted when the platform supports it.
/// Returns `false` when unsupported, missing on disk, or the process fails.
Future<bool> revealFile(String path) async {
  if (path.isEmpty || !canRevealFiles) return false;
  final normalized = normalizeRevealPath(path);
  final entityType = inspectRevealEntity(normalized);
  if (entityType == FileSystemEntityType.notFound) return false;
  final isDirectory = entityType == FileSystemEntityType.directory;

  try {
    if (Platform.isWindows) {
      await Process.start(
        'explorer.exe',
        buildWindowsRevealArgs(normalized, isDirectory: isDirectory),
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start(
        'open',
        isDirectory ? [normalized] : ['-R', normalized],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    if (Platform.isLinux) {
      if (isDirectory) {
        await Process.start('xdg-open', [
          normalized,
        ], mode: ProcessStartMode.detached);
        return true;
      }
      try {
        final result = await Process.run(
          'gdbus',
          buildLinuxShowItemsArgs(normalized),
        ).timeout(const Duration(seconds: 2));
        if (result.exitCode == 0) return true;
      } catch (_) {
        // Fall through to xdg-open on parent directory.
      }
      final dir = revealParentDirectory(normalized, isWindows: false);
      await Process.start('xdg-open', [
        dir.isEmpty ? normalized : dir,
      ], mode: ProcessStartMode.detached);
      return true;
    }
  } catch (_) {
    return false;
  }
  return false;
}

/// Reveals directory [path] directly in the system file manager.
Future<bool> revealDirectory(String path) async {
  if (path.isEmpty || !canRevealFiles) return false;
  final normalized = normalizeRevealPath(path);
  final entityType = inspectRevealEntity(normalized);
  if (entityType != FileSystemEntityType.directory) return false;
  return revealFile(normalized);
}

/// Builds the Windows command to open [path] with its default shell handler.
///
/// Launches `explorer.exe` directly without `cmd /c start` so shell
/// metacharacters (`&`, `%`, `|`, `^`, `!`, parentheses) in audio filenames
/// such as `C:\Music\R&B.mp3` are never interpreted or split by `cmd.exe`.
@visibleForTesting
({String executable, List<String> arguments}) buildWindowsOpenCommand(
  String path,
) => (
  executable: 'explorer.exe',
  arguments: [normalizeRevealPath(path, isWindows: true)],
);

/// Opens [path] with the platform's default application. Returns false when
/// unsupported, missing on disk, or the process could not start.
Future<bool> openFile(String path) async {
  if (path.isEmpty || !canRevealFiles) return false;
  final normalized = normalizeRevealPath(path);
  if (inspectRevealEntity(normalized) == FileSystemEntityType.notFound) {
    return false;
  }
  try {
    if (Platform.isWindows) {
      final command = buildWindowsOpenCommand(normalized);
      await Process.start(
        command.executable,
        command.arguments,
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [
        normalized,
      ], mode: ProcessStartMode.detached);
      return true;
    }
    if (Platform.isLinux) {
      await Process.start('xdg-open', [
        normalized,
      ], mode: ProcessStartMode.detached);
      return true;
    }
  } catch (_) {
    return false;
  }
  return false;
}
