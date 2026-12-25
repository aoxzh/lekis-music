import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Architecture & maintainability guard for the Flutter frontend.
///
/// Enforces the UI size and reuse rules documented in `docs/ARCHITECTURE.md`:
/// 1. No hand-written Dart file under `lib/src/features/`, `lib/src/theme/`,
///    or `lib/src/shell/` may grow past 1,000 lines (target <= 800).
/// 2. Reusable sheets and dialogs must not be duplicated with the same filename
///    across different feature folders.
void main() {
  final featuresDir = Directory('lib/src/features');
  const maxLines = 1000;

  void expectNoOversizedDartFiles(Directory dir, {required String label}) {
    expect(
      dir.existsSync(),
      isTrue,
      reason:
          'Expected ${dir.path} (run flutter test from the app/ directory).',
    );

    final offenders = <String>[];
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lineCount = entity.readAsLinesSync().length;
      if (lineCount > maxLines) {
        final relative = entity.path.replaceAll('\\', '/');
        offenders.add('$relative ($lineCount lines > $maxLines)');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Split oversized $label files into focused part files or sub-widgets '
          '(see docs/ARCHITECTURE.md):\n${offenders.join('\n')}',
    );
  }

  test('no feature Dart file exceeds 1000 lines', () {
    expectNoOversizedDartFiles(featuresDir, label: 'feature');
  });

  test('no theme Dart file exceeds 1000 lines', () {
    expectNoOversizedDartFiles(Directory('lib/src/theme'), label: 'theme');
  });

  test('no shell Dart file exceeds 1000 lines', () {
    expectNoOversizedDartFiles(Directory('lib/src/shell'), label: 'shell');
  });

  test('no duplicate sheet or dialog basenames across features', () {
    final byBasename = <String, List<String>>{};

    for (final entity in featuresDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      final basename = normalized.split('/').last;
      if (basename.endsWith('_sheet.dart') ||
          basename.endsWith('_dialog.dart')) {
        byBasename.putIfAbsent(basename, () => []).add(normalized);
      }
    }

    final duplicates = byBasename.entries
        .where((e) => e.value.length > 1)
        .map((e) => '${e.key}: ${e.value.join(', ')}')
        .toList();

    expect(
      duplicates,
      isEmpty,
      reason:
          'Unify duplicated sheets/dialogs into one canonical widget '
          '(see docs/ARCHITECTURE.md):\n${duplicates.join('\n')}',
    );
  });
}
