import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/app_locale.dart';
import 'package:material_ui/material_ui.dart';

/// Files currently owned by parallel Wave 2 branches or outside the Flutter UI
/// feature/widget/shell l10n scope.
const Set<String> _excludedRelativePaths = {
  'lib/src/features/library/scoped_library_view.dart',
  'lib/src/features/library/library_providers.dart',
  'lib/src/features/settings/equalizer_page.dart',
  'lib/src/features/settings/equalizer_providers.dart',
  'lib/src/features/settings/peq_editor_widgets.dart',
  'lib/src/features/settings/shortcuts_editor_dialog.dart',
  'lib/src/features/settings/sections/output_services_about_section.dart',
  'lib/src/shell/tab_bar_style.dart',
  'lib/src/shell/tab_bar.dart',
  'lib/src/features/settings/tab_bar_style_picker.dart',
  'lib/src/features/now_playing/playback_tools_sheet.dart',
  'lib/src/features/now_playing/widgets/spectrum_visualizer.dart',
  'lib/src/features/sync/sync_settings_section.dart',
  'lib/src/features/connect/cast_providers.dart',
  'lib/src/features/connect/remote_control_page.dart',
  'lib/src/platform/global_hotkeys.dart',
};

const List<String> _excludedDirPrefixes = [
  'lib/src/l10n/generated/',
  'lib/src/rust/',
  'lib/src/bridge/',
  'lib/src/platform/',
];

Map<String, dynamic> _readArb(String filename) {
  final file = File('lib/l10n/$filename');
  expect(
    file.existsSync(),
    isTrue,
    reason: 'Expected ${file.path} (run flutter test from the app/ directory).',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

Set<String> _extractPlaceholders(String value) {
  final found = <String>{};
  // Matches `{name}` and `{name, plural/select, ...}`.
  final re = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)(?:\s*,|\})');
  for (final match in re.allMatches(value)) {
    found.add(match.group(1)!);
  }
  return found;
}

int _findMatchingParen(String text, int openParenIndex) {
  final n = text.length;
  var i = openParenIndex + 1;
  var depth = 1;
  while (i < n && depth > 0) {
    if (i + 1 < n && text[i] == '/' && text[i + 1] == '/') {
      final nl = text.indexOf('\n', i);
      i = nl == -1 ? n : nl + 1;
      continue;
    }
    if (i + 1 < n && text[i] == '/' && text[i + 1] == '*') {
      final end = text.indexOf('*/', i + 2);
      i = end == -1 ? n : end + 2;
      continue;
    }
    final ch = text[i];
    if (ch == "'" || ch == '"') {
      final isTriple = i + 2 < n && text[i + 1] == ch && text[i + 2] == ch;
      final delim = isTriple ? '$ch$ch$ch' : ch;
      i += delim.length;
      while (i < n) {
        if (text[i] == r'\') {
          i += 2;
          continue;
        }
        if (text.startsWith(delim, i)) {
          i += delim.length;
          break;
        }
        i++;
      }
      continue;
    }
    if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      depth--;
      if (depth == 0) return i;
    }
    i++;
  }
  return -1;
}

bool _isInsideLineComment(String text, int offset) {
  final lineStart = text.lastIndexOf('\n', offset);
  final prefix = text.substring(lineStart + 1, offset).trimLeft();
  return prefix.startsWith('//') || prefix.startsWith('*');
}

void main() {
  group('4-language ARB parity (en, zh, zh_TW, ja)', () {
    const arbFiles = {
      'en': 'app_en.arb',
      'zh': 'app_zh.arb',
      'zh_TW': 'app_zh_TW.arb',
      'ja': 'app_ja.arb',
    };

    late Map<String, Map<String, dynamic>> arbs;
    late Set<String> enKeys;

    setUpAll(() {
      arbs = {for (final e in arbFiles.entries) e.key: _readArb(e.value)};
      enKeys = arbs['en']!.keys.where((k) => !k.startsWith('@')).toSet();
    });

    test('all four ARB files have identical message key sets', () {
      expect(enKeys.length, greaterThan(2000));
      for (final locale in ['zh', 'zh_TW', 'ja']) {
        final localeKeys = arbs[locale]!.keys
            .where((k) => !k.startsWith('@'))
            .toSet();
        final missing = enKeys.difference(localeKeys).toList()..sort();
        final extra = localeKeys.difference(enKeys).toList()..sort();
        expect(
          missing,
          isEmpty,
          reason:
              '$locale is missing ${missing.length} keys: '
              '${missing.take(20).join(', ')}',
        );
        expect(
          extra,
          isEmpty,
          reason:
              '$locale has ${extra.length} extra keys: '
              '${extra.take(20).join(', ')}',
        );
      }
    });

    test('no ARB entry is empty or whitespace-only', () {
      final empties = <String>[];
      for (final entry in arbs.entries) {
        final locale = entry.key;
        for (final key in enKeys) {
          final value = entry.value[key];
          if (value is! String || value.trim().isEmpty) {
            empties.add('$locale.$key');
          }
        }
      }
      expect(
        empties,
        isEmpty,
        reason: 'Empty ARB values found:\n${empties.join('\n')}',
      );
    });

    test('all placeholders match across en, zh, zh_TW, and ja', () {
      final mismatches = <String>[];
      final enMap = arbs['en']!;

      for (final key in enKeys) {
        final meta = enMap['@$key'] as Map<String, dynamic>?;
        final declared = (meta?['placeholders'] as Map<String, dynamic>?)?.keys
            .toSet();
        final enValue = enMap[key] as String;
        final expected = declared ?? _extractPlaceholders(enValue);

        for (final locale in ['en', 'zh', 'zh_TW', 'ja']) {
          final value = arbs[locale]![key] as String;
          final actual = _extractPlaceholders(value);
          if (actual.length != expected.length ||
              !actual.containsAll(expected)) {
            mismatches.add(
              '$locale.$key: expected $expected, got $actual ("$value")',
            );
          }
        }
      }

      expect(
        mismatches,
        isEmpty,
        reason:
            'ARB placeholder mismatches found:\n${mismatches.take(30).join('\n')}',
      );
    });
  });

  test('zero L10n.tr(...) or .pick(...) calls in owned lib/src/ omit zhTw: or ja:', () {
    final srcDir = Directory('lib/src');
    expect(srcDir.existsSync(), isTrue);

    final callPattern = RegExp(r'(?:L10n\.tr|\.pick)\s*\(');
    final offenders = <String>[];

    for (final entity in srcDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final rel = entity.path.replaceAll('\\', '/');
      if (_excludedRelativePaths.contains(rel)) continue;
      if (_excludedDirPrefixes.any(rel.startsWith)) continue;

      final text = entity.readAsStringSync();
      for (final match in callPattern.allMatches(text)) {
        if (_isInsideLineComment(text, match.start)) continue;
        final openParen = match.end - 1;
        final closeParen = _findMatchingParen(text, openParen);
        final callSource = closeParen == -1
            ? text.substring(match.start)
            : text.substring(match.start, closeParen + 1);
        final hasZhTw = callSource.contains('zhTw:');
        final hasJa = callSource.contains('ja:');
        if (!hasZhTw || !hasJa) {
          final line =
              '\n'.allMatches(text.substring(0, match.start)).length + 1;
          final preview = callSource.replaceAll(RegExp(r'\s+'), ' ').trim();
          final snippet = preview.length > 90
              ? '${preview.substring(0, 90)}…'
              : preview;
          offenders.add('$rel:$line -> $snippet');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Found ${offenders.length} L10n.tr/.pick calls missing zhTw: or ja::\n'
          '${offenders.take(40).join('\n')}',
    );
  });

  testWidgets(
    'context.l10n.arb and L10n.arb switch live across all 4 locales',
    (tester) async {
      Future<void> pumpLocale(Locale locale) async {
        await tester.pumpWidget(
          MaterialApp(
            home: LekisLocale(
              locale: locale,
              child: Builder(
                builder: (context) => Column(
                  children: [
                    Text(context.l10n.arb.navLibrary),
                    Text(context.l10n.arb.downloadsBatchDownload),
                    Text(L10n.arb.settingsAiLyricsTranslation),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpLocale(const Locale('zh', 'CN'));
      expect(find.text('资料库'), findsOneWidget);
      expect(find.text('批量下载'), findsOneWidget);
      expect(find.text('AI 歌词翻译'), findsOneWidget);

      await pumpLocale(const Locale('zh', 'TW'));
      expect(find.text('媒體庫'), findsOneWidget);
      expect(find.text('批次下載'), findsOneWidget);
      expect(find.text('AI 歌詞翻譯'), findsOneWidget);

      await pumpLocale(const Locale('en', 'US'));
      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Batch Download'), findsOneWidget);
      expect(find.text('AI Lyrics Translation'), findsOneWidget);

      await pumpLocale(const Locale('ja', 'JP'));
      expect(find.text('ライブラリ'), findsOneWidget);
      expect(find.text('一括ダウンロード'), findsOneWidget);
      expect(find.text('AI 歌詞翻訳'), findsOneWidget);

      // Ensure AppLocalePreference maps all 4 locales cleanly.
      expect(AppLocalePreference.zhTw.locale, const Locale('zh', 'TW'));
      expect(AppLocalePreference.ja.locale, const Locale('ja', 'JP'));
    },
  );
}
