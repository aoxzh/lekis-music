// 补全确认页的全部双语文案。

import '../../l10n/app_l10n.dart';

abstract final class EnrichStrings {
  static String get title => L10n.arb.enrichTitle;
  static String titleWithCount(int n) =>
      L10n.arb.enrichTitleWithCount(n);
  static String get acceptAll => L10n.arb.enrichAcceptAll;
  static String get acceptAllConfirmTitle => L10n.arb.enrichAcceptAllConfirmTitle;
  static String acceptAllConfirmBody(int n) => L10n.arb.enrichAcceptAllConfirmBody(n);
  static String get cancel => L10n.arb.enrichCancel;
  static String get confirm => L10n.arb.enrichConfirm;
  static String acceptedAll(int n) => L10n.arb.enrichAcceptedAll(n);
  static String get accept => L10n.arb.enrichAccept;
  static String get reject => L10n.arb.enrichReject;
  static String get accepted => L10n.arb.enrichAccepted;
  static String get rejected => L10n.arb.enrichRejected;
  static String get emptyTitle => L10n.arb.enrichEmptyTitle;
  static String get emptyBody => L10n.arb.enrichEmptyBody;
  static String get loadFailed => L10n.arb.enrichLoadFailed;
  static String get retry => L10n.arb.enrichRetry;

  static String get kindArtwork => L10n.arb.enrichKindArtwork;
  static String get kindLyrics => L10n.arb.enrichKindLyrics;
  static String get kindTags => L10n.arb.enrichKindTags;
  static String get kindOther => L10n.arb.enrichKindOther;

  static String get current => L10n.arb.enrichCurrent;
  static String get proposed => L10n.arb.enrichProposed;
  static String get none => L10n.arb.enrichNone;
  static String get unknownTrack => L10n.arb.enrichUnknownTrack;
  static String score(int percent) =>
      L10n.arb.enrichScore(percent);
  static String fromSource(String source) =>
      L10n.arb.enrichFromSource(source);
  static String dimensions(int w, int h) => '$w × $h';
  static String get unreadablePayload =>
      L10n.arb.enrichUnreadablePayload;

  static String get tagTitle => L10n.arb.enrichTagTitle;
  static String get tagArtists => L10n.arb.enrichTagArtists;
  static String get tagAlbum => L10n.arb.enrichTagAlbum;
  static String get tagYear => L10n.arb.enrichTagYear;
  static String get tagTrackNo => L10n.arb.enrichTagTrackNo;
  static String get tagDiscNo => L10n.arb.enrichTagDiscNo;
  static String get tagGenres => L10n.arb.enrichTagGenres;
  static String get listSeparator => L10n.arb.enrichListSeparator;
}
