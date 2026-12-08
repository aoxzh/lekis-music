// 网络电台页面的全部双语文案。

import '../../l10n/app_l10n.dart';

abstract final class RadioStrings {
  static String get title => L10n.arb.radioTitle;
  static const eyebrow = 'RADIO';
  static String get intro => L10n.arb.radioIntro;

  static String get tabPopular => L10n.arb.radioTabPopular;
  static String get tabFavorites => L10n.arb.radioTabFavorites;
  static String get tabCustom => L10n.arb.radioTabCustom;
  static String get tabRecent => L10n.arb.radioTabRecent;

  static String get searchHint =>
      L10n.arb.radioSearchHint;
  static String get localSearchHint =>
      L10n.arb.radioLocalSearchHint;
  static String get sortBy => L10n.arb.radioSortBy;
  static String get sortDefault => L10n.arb.radioSortDefault;
  static String get sortNameAsc => L10n.arb.radioSortNameAsc;
  static String get sortNameDesc => L10n.arb.radioSortNameDesc;
  static String get noMatch => L10n.arb.radioNoMatch;
  static String get noMatchBody => L10n.arb.radioNoMatchBody;
  static String get clearSearch => L10n.arb.radioClearSearch;
  static String get search => L10n.arb.radioSearch;
  static String get clear => L10n.arb.radioClear;
  static String get refresh => L10n.arb.radioRefresh;
  static String get retry => L10n.arb.radioRetry;

  static String get allCountries => L10n.arb.radioAllCountries;
  static String get allLanguages => L10n.arb.radioAllLanguages;
  static String get allTags => L10n.arb.radioAllTags;
  static String get country => L10n.arb.radioCountry;
  static String get language => L10n.arb.radioLanguage;
  static String get tag => L10n.arb.radioTag;
  static String get filterFailed => L10n.arb.radioFilterFailed;

  static String get popularEmpty => L10n.arb.radioPopularEmpty;
  static String get popularEmptyBody => L10n.arb.radioPopularEmptyBody;
  static String get favoritesEmpty =>
      L10n.arb.radioFavoritesEmpty;
  static String get favoritesEmptyBody => L10n.arb.radioFavoritesEmptyBody;
  static String get customEmpty => L10n.arb.radioCustomEmpty;
  static String get customEmptyBody => L10n.arb.radioCustomEmptyBody;
  static String get recentEmpty => L10n.arb.radioRecentEmpty;
  static String get recentEmptyBody => L10n.arb.radioRecentEmptyBody;

  static String get loadFailed => L10n.arb.radioLoadFailed;
  static String get loadMore => L10n.arb.radioLoadMore;
  static String get loadingMore => L10n.arb.radioLoadingMore;
  static String get noMore => L10n.arb.radioNoMore;

  static String get play => L10n.arb.radioPlay;
  static String get pause => L10n.arb.radioPause;
  static String get favorite => L10n.arb.radioFavorite;
  static String get unfavorite => L10n.arb.radioUnfavorite;
  static String get deleteCustom => L10n.arb.radioDeleteCustom;
  static String get deleteTitle =>
      L10n.arb.radioDeleteTitle;
  static String deleteBody(String name) => L10n.arb.radioDeleteBody(name);
  static String get delete => L10n.arb.radioDelete;
  static String get cancel => L10n.arb.radioCancel;

  static String get addCustom => L10n.arb.radioAddCustom;
  static String get addCustomShort => L10n.arb.radioAddCustomShort;
  static String get fieldName => L10n.arb.radioFieldName;
  static String get fieldNameHint => L10n.arb.radioFieldNameHint;
  static String get fieldAddress =>
      L10n.arb.radioFieldAddress;
  static String get fieldAddressHint => L10n.arb.radioFieldAddressHint;
  static String get fieldHomepage => L10n.arb.radioFieldHomepage;
  static const fieldHomepageHint = 'https://example.com';
  static String get parseAndSave => L10n.arb.radioParseAndSave;
  static String get saving => L10n.arb.radioSaving;
  static String get addressRequired =>
      L10n.arb.radioAddressRequired;
  static String get added => L10n.arb.radioAdded;
  static String get deleted => L10n.arb.radioDeleted;

  static String get started => L10n.arb.radioStarted;
  static String get played => L10n.arb.radioPlayed;
  static String get favoriteDone => L10n.arb.radioFavoriteDone;
  static String get unfavoriteDone =>
      L10n.arb.radioUnfavoriteDone;
  static String get actionFailed => L10n.arb.radioActionFailed;
  static String get networkHint => L10n.arb.radioNetworkHint;
}
