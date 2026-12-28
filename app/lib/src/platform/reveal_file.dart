import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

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

typedef _ShellExecuteWNative = ffi.IntPtr Function(
  ffi.IntPtr hwnd,
  ffi.Pointer<ffi.Uint16> lpOperation,
  ffi.Pointer<ffi.Uint16> lpFile,
  ffi.Pointer<ffi.Uint16> lpParameters,
  ffi.Pointer<ffi.Uint16> lpDirectory,
  ffi.Int32 nShowCmd,
);
typedef _ShellExecuteWDart = int Function(
  int hwnd,
  ffi.Pointer<ffi.Uint16> lpOperation,
  ffi.Pointer<ffi.Uint16> lpFile,
  ffi.Pointer<ffi.Uint16> lpParameters,
  ffi.Pointer<ffi.Uint16> lpDirectory,
  int nShowCmd,
);

typedef _LocalAllocNative = ffi.Pointer<ffi.Void> Function(
  ffi.Uint32 uFlags,
  ffi.Size uBytes,
);
typedef _LocalAllocDart = ffi.Pointer<ffi.Void> Function(
  int uFlags,
  int uBytes,
);

typedef _LocalFreeNative = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> hMem,
);
typedef _LocalFreeDart = ffi.Pointer<ffi.Void> Function(
  ffi.Pointer<ffi.Void> hMem,
);

/// Signature for opening a normalized Windows path via `ShellExecuteW`.
typedef WindowsOpenFileHandler = bool Function(String normalizedPath);

/// Test override for the Windows `ShellExecuteW` launcher used by [openFile].
/// When `null`, [openFile] invokes Win32 `ShellExecuteW` directly.
@visibleForTesting
WindowsOpenFileHandler? debugWindowsOpenFileOverride;

/// Encodes [value] as a NUL-terminated UTF-16LE code-unit buffer for Win32
/// `LPCWSTR` APIs. Returns `null` if [value] contains an embedded NUL.
@visibleForTesting
Uint16List? encodeWindowsUtf16(String value) {
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i++) {
    if (units[i] == 0) return null;
  }
  final out = Uint16List(units.length + 1);
  out.setRange(0, units.length, units);
  out[units.length] = 0;
  return out;
}

final class _Win32Shell {
  _Win32Shell._(this._shellExecuteW, this._localAlloc, this._localFree);

  static _Win32Shell? _instance;

  static _Win32Shell get instance {
    final existing = _instance;
    if (existing != null) return existing;
    final shell32 = ffi.DynamicLibrary.open('shell32.dll');
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final created = _Win32Shell._(
      shell32.lookupFunction<_ShellExecuteWNative, _ShellExecuteWDart>(
        'ShellExecuteW',
      ),
      kernel32.lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc'),
      kernel32.lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree'),
    );
    _instance = created;
    return created;
  }

  final _ShellExecuteWDart _shellExecuteW;
  final _LocalAllocDart _localAlloc;
  final _LocalFreeDart _localFree;

  static const int _lptr = 0x0040; // LMEM_FIXED | LMEM_ZEROINIT
  static const int _swShowNormal = 1;

  ffi.Pointer<ffi.Uint16> _allocUtf16(Uint16List units) {
    final raw = _localAlloc(_lptr, units.length * 2);
    if (raw == ffi.nullptr) return ffi.nullptr;
    final ptr = raw.cast<ffi.Uint16>();
    ptr.asTypedList(units.length).setAll(0, units);
    return ptr;
  }

  void _free(ffi.Pointer<ffi.Uint16> ptr) {
    if (ptr != ffi.nullptr) {
      _localFree(ptr.cast<ffi.Void>());
    }
  }

  bool open(String normalizedPath) {
    final opUnits = encodeWindowsUtf16('open');
    final fileUnits = encodeWindowsUtf16(normalizedPath);
    if (opUnits == null || fileUnits == null) return false;

    ffi.Pointer<ffi.Uint16> opPtr = ffi.nullptr;
    ffi.Pointer<ffi.Uint16> filePtr = ffi.nullptr;
    try {
      opPtr = _allocUtf16(opUnits);
      if (opPtr == ffi.nullptr) return false;
      filePtr = _allocUtf16(fileUnits);
      if (filePtr == ffi.nullptr) return false;

      final result = _shellExecuteW(
        0,
        opPtr,
        filePtr,
        ffi.nullptr,
        ffi.nullptr,
        _swShowNormal,
      );
      return result > 32;
    } finally {
      _free(filePtr);
      _free(opPtr);
    }
  }
}

/// Opens [path] with its default Windows shell handler via Win32
/// `ShellExecuteW(0, "open", normalized, NULL, NULL, SW_SHOWNORMAL)`.
///
/// Bypasses both `cmd.exe` and `explorer.exe` command-line parsing so paths
/// containing spaces, `,`, `=`, `&`, `%`, `|`, `^`, `!`, quotes, or non-ASCII
/// characters are delivered verbatim and genuine shell errors return `false`.
@visibleForTesting
bool shellExecuteOpenWindows(String path) {
  if (!Platform.isWindows) return false;
  final normalized = normalizeRevealPath(path, isWindows: true);
  if (normalized.isEmpty) return false;
  return _Win32Shell.instance.open(normalized);
}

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
      final handler = debugWindowsOpenFileOverride ?? shellExecuteOpenWindows;
      return handler(normalized);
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
