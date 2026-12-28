import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

int _findMatchingParen(String text, int openParenIndex) {
  var depth = 1;
  var i = openParenIndex + 1;
  while (i < text.length && depth > 0) {
    if (i + 1 < text.length && text[i] == '/' && text[i + 1] == '/') {
      final nl = text.indexOf('\n', i);
      i = nl == -1 ? text.length : nl + 1;
      continue;
    }
    if (i + 1 < text.length && text[i] == '/' && text[i + 1] == '*') {
      final end = text.indexOf('*/', i + 2);
      i = end == -1 ? text.length : end + 2;
      continue;
    }
    final ch = text[i];
    if (ch == "'" || ch == '"') {
      final isTriple =
          i + 2 < text.length && text[i + 1] == ch && text[i + 2] == ch;
      final delim = isTriple ? '$ch$ch$ch' : ch;
      i += delim.length;
      while (i < text.length) {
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

void main() {
  test('inline pick/tr calls include zhTw and ja translations', () {
    const files = [
      'lib/src/platform/default_audio_player.dart',
      'lib/src/features/library/music_export_dialog.dart',
      'lib/src/platform/file_drop.dart',
      'lib/src/platform/android_media_session.dart',
      'lib/src/platform/desktop_video_window.dart',
    ];
    final callPattern = RegExp(r'\b(?:L10n\.tr|l10n\.pick|pick)\(');
    final missing = <String>[];

    for (final path in files) {
      final source = File(path).readAsStringSync();
      for (final match in callPattern.allMatches(source)) {
        final openParen = match.end - 1;
        final closeParen = _findMatchingParen(source, openParen);
        expect(
          closeParen,
          greaterThan(openParen),
          reason: 'Unbalanced in $path',
        );
        final args = source.substring(openParen + 1, closeParen);
        final line =
            '\n'.allMatches(source.substring(0, match.start)).length + 1;
        if (!args.contains('zhTw:') || !args.contains('ja:')) {
          missing.add('$path:$line');
        }
      }
    }

    expect(
      missing,
      isEmpty,
      reason:
          'Inline translations missing zhTw: or ja::\n${missing.join('\n')}',
    );
  });
}
