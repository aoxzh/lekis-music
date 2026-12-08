// 播客页面的全部双语文案（SRC-12）。

import '../../l10n/app_l10n.dart';

abstract final class PodcastStrings {
  static String get title => L10n.arb.podcastTitle;
  static String get eyebrow => L10n.arb.podcastEyebrow;

  static String get tabSubscriptions => L10n.arb.podcastTabSubscriptions;
  static String get tabDiscover => L10n.arb.podcastTabDiscover;

  static String get searchHint =>
      L10n.arb.podcastSearchHint;
  static String get clear => L10n.arb.podcastClear;
  static String get refresh => L10n.arb.podcastRefresh;
  static String get refreshAll => L10n.arb.podcastRefreshAll;
  static String get retry => L10n.arb.podcastRetry;
  static String get region => L10n.arb.podcastRegion;
  static String get allGenres => L10n.arb.podcastAllGenres;
  static String get topCharts => L10n.arb.podcastTopCharts;
  static String get searchResults => L10n.arb.podcastSearchResults;

  static String get addByUrl => L10n.arb.podcastAddByUrl;
  static const addByUrlHint = 'https://example.com/feed.xml';
  static String get addByUrlBody =>
      L10n.arb.podcastAddByUrlBody;
  static String get add => L10n.arb.podcastAdd;
  static String get cancel => L10n.arb.podcastCancel;
  static String get importOpml => L10n.arb.podcastImportOpml;
  static String get exportOpml => L10n.arb.podcastExportOpml;
  static String get radio => L10n.arb.podcastRadio;
  static String get more => L10n.arb.podcastMore;

  static String get subscribe => L10n.arb.podcastSubscribe;
  static String get subscribed => L10n.arb.podcastSubscribed;
  static String get unsubscribe => L10n.arb.podcastUnsubscribe;
  static String get subscribedDone => L10n.arb.podcastSubscribedDone;
  static String get unsubscribedDone => L10n.arb.podcastUnsubscribedDone;
  static String get markPlayed => L10n.arb.podcastMarkPlayed;
  static String get markUnplayed => L10n.arb.podcastMarkUnplayed;
  static String get markAllPlayed => L10n.arb.podcastMarkAllPlayed;
  static String get played => L10n.arb.podcastPlayed;
  static String get play => L10n.arb.podcastPlay;
  static String get resume => L10n.arb.podcastResume;
  static String get openLink => L10n.arb.podcastOpenLink;
  static String get linkCopied => L10n.arb.podcastLinkCopied;

  static String get continueListening => L10n.arb.podcastContinueListening;
  static String get latestEpisodes => L10n.arb.podcastLatestEpisodes;
  static String get mySubscriptions => L10n.arb.podcastMySubscriptions;
  static String get episodes => L10n.arb.podcastEpisodes;
  static String get loadMore => L10n.arb.podcastLoadMore;

  static String get subscriptionsEmpty => L10n.arb.podcastSubscriptionsEmpty;
  static String get subscriptionsEmptyBody => L10n.arb.podcastSubscriptionsEmptyBody;
  static String get goDiscover => L10n.arb.podcastGoDiscover;
  static String get searchEmpty => L10n.arb.podcastSearchEmpty;
  static String get searchEmptyBody =>
      L10n.arb.podcastSearchEmptyBody;
  static String get chartEmpty =>
      L10n.arb.podcastChartEmpty;
  static String get episodesEmpty =>
      L10n.arb.podcastEpisodesEmpty;
  static String get loadFailed => L10n.arb.podcastLoadFailed;
  static String get networkHint => L10n.arb.podcastNetworkHint;
  static String get actionFailed => L10n.arb.podcastActionFailed;
  static String get opening => L10n.arb.podcastOpening;

  static String refreshReport(int refreshed, int failed, int added) {
    if (L10n.isEnglishActive) {
      final parts = <String>['Refreshed $refreshed'];
      if (added > 0) parts.add('$added new');
      if (failed > 0) parts.add('$failed failed');
      return parts.join(', ');
    }
    final parts = <String>['已刷新 $refreshed 个节目'];
    if (added > 0) parts.add('新增 $added 集');
    if (failed > 0) parts.add('$failed 个失败');
    return parts.join('，');
  }

  static String importReport(int added, int already, int failed) {
    if (L10n.isEnglishActive) {
      final parts = <String>['Subscribed $added'];
      if (already > 0) parts.add('$already existing');
      if (failed > 0) parts.add('$failed failed');
      return parts.join(', ');
    }
    final parts = <String>['新订阅 $added 个'];
    if (already > 0) parts.add('$already 个已订阅');
    if (failed > 0) parts.add('$failed 个暂时读取失败');
    return parts.join('，');
  }

  static String exported(String name) => L10n.arb.podcastExported(name);
  static String unplayedCount(int n) => L10n.arb.podcastUnplayedCount(n);
  static String episodeCount(int n) => L10n.arb.podcastEpisodeCount(n);
  static String lastError(String e) => L10n.arb.podcastLastError(e);
}

/// 播客目录地区列表。
List<(String, String)> get podcastRegions => [
  ('CN', L10n.arb.podcastRegionCn),
  ('HK', L10n.arb.podcastRegionHk),
  ('TW', L10n.arb.podcastRegionTw),
  ('SG', L10n.arb.podcastRegionSg),
  ('MY', L10n.arb.podcastRegionMy),
  ('US', L10n.arb.podcastRegionUs),
  ('GB', L10n.arb.podcastRegionGb),
  ('CA', L10n.arb.podcastRegionCa),
  ('AU', L10n.arb.podcastRegionAu),
  ('JP', L10n.arb.podcastRegionJp),
  ('KR', L10n.arb.podcastRegionKr),
  ('DE', L10n.arb.podcastRegionDe),
  ('FR', L10n.arb.podcastRegionFr),
  ('ES', L10n.arb.podcastRegionEs),
  ('IT', L10n.arb.podcastRegionIt),
  ('BR', L10n.arb.podcastRegionBr),
  ('IN', L10n.arb.podcastRegionIn),
];

/// 播客分类 ID。
List<(int, String)> get podcastGenres => [
  (1321, L10n.arb.podcastGenre1321),
  (1318, L10n.arb.podcastGenre1318),
  (1324, L10n.arb.podcastGenre1324),
  (1303, L10n.arb.podcastGenre1303),
  (1489, L10n.arb.podcastGenre1489),
  (1304, L10n.arb.podcastGenre1304),
  (1487, L10n.arb.podcastGenre1487),
  (1301, L10n.arb.podcastGenre1301),
  (1309, L10n.arb.podcastGenre1309),
  (1310, L10n.arb.podcastGenre1310),
  (1533, L10n.arb.podcastGenre1533),
  (1512, L10n.arb.podcastGenre1512),
  (1502, L10n.arb.podcastGenre1502),
  (1305, L10n.arb.podcastGenre1305),
  (1488, L10n.arb.podcastGenre1488),
  (1483, L10n.arb.podcastGenre1483),
  (1545, L10n.arb.podcastGenre1545),
  (1314, L10n.arb.podcastGenre1314),
];
