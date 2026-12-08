// 多设备同步（SYN-*）的全部文案（中英双语）。

import '../../l10n/app_l10n.dart';

abstract final class SyncStrings {
  static String get title => L10n.arb.syncTitle;
  static String get hint => L10n.arb.syncHint;
  static String get sectionChannel => L10n.arb.syncSectionChannel;
  static String get channelHint => L10n.arb.syncChannelHint;
  static String get sourceLabel => L10n.arb.syncSourceLabel;
  static String get sourceNone => L10n.arb.syncSourceNone;
  static String get noFilesystemSources => L10n.arb.syncNoFilesystemSources;
  static String get addSourceHint => L10n.arb.syncAddSourceHint;

  static String get sectionStatus => L10n.arb.syncSectionStatus;
  static String get syncNow => L10n.arb.syncSyncNow;
  static String get syncing => L10n.arb.syncSyncing;
  static String get idle => L10n.arb.syncIdle;
  static String get unavailable =>
      L10n.arb.syncUnavailable;
  static String get autoOnLaunch => L10n.arb.syncAutoOnLaunch;
  static String get autoOnLaunchHint =>
      L10n.arb.syncAutoOnLaunchHint;
  static String get neverSynced => L10n.arb.syncNeverSynced;
  static String get whatIsSyncedTitle => L10n.arb.syncWhatIsSyncedTitle;
  static String get whatIsSyncedBody => L10n.arb.syncWhatIsSyncedBody;

  static String report(int pushed, int pulled, int applied) => L10n.arb.syncReport(pushed, pulled, applied);

  static String lastSynced(String summary) =>
      L10n.arb.syncLastSynced(summary);
  static String failed(String detail) =>
      L10n.arb.syncFailed(detail);
}
