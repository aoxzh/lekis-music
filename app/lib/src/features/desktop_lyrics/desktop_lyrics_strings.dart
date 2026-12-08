// 桌面悬浮歌词（UIX-07）文案（中英双语）。

import '../../l10n/app_l10n.dart';

abstract final class DesktopLyricsStrings {
  static String get title => L10n.arb.desktopLyricsTitle;
  static String get toggleTooltip => L10n.arb.desktopLyricsToggleTooltip;
  static String get show => L10n.arb.desktopLyricsShow;
  static String get menuBarShow => L10n.arb.desktopLyricsMenuBarShow;
  static String get menuBarHint => L10n.arb.desktopLyricsMenuBarHint;
  static String get showHint => L10n.arb.desktopLyricsShowHint;
  static String get locked =>
      L10n.arb.desktopLyricsLocked;
  static String get lockedHint => L10n.arb.desktopLyricsLockedHint;
  static String get twoLine => L10n.arb.desktopLyricsTwoLine;
  static String get twoLineHint =>
      L10n.arb.desktopLyricsTwoLineHint;
  static String get fontSize => L10n.arb.desktopLyricsFontSize;
  static String get opacity => L10n.arb.desktopLyricsOpacity;
}
