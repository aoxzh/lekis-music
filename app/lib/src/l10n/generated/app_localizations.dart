import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
    Locale('zh'),
    Locale('zh', 'TW'),
  ];

  /// Application display title.
  ///
  /// In en, this message translates to:
  /// **'Lekis Music'**
  String get appTitle;

  /// Navigation label for the Home screen.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// Navigation label for the Library screen.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get navLibrary;

  /// Navigation label for the Playlists screen.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get navPlaylists;

  /// Navigation label for the Search screen.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// Navigation label for the Sources screen.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get navSources;

  /// Navigation label for the Settings screen.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// Play action button label.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get actionPlay;

  /// Pause action button label.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get actionPause;

  /// Cancel action button label.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// Save action button label.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// Retry action button label.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// Setting title for writing .lekis/index/ scan cache.
  ///
  /// In en, this message translates to:
  /// **'Write Shared Scan Index'**
  String get settingsWriteSharedIndex;

  /// Setting title for saving covers, lyrics, and .lekis-meta.json beside audio files.
  ///
  /// In en, this message translates to:
  /// **'Save Enrichment to Source Folders'**
  String get settingsWriteEnrichSidecars;

  /// Action tile to export already-fetched covers and lyrics to source folders.
  ///
  /// In en, this message translates to:
  /// **'Export Existing Enrichment to Folders Now'**
  String get settingsSidecarBackfillNow;

  /// No description provided for @desktopLyricsTitle.
  ///
  /// In en, this message translates to:
  /// **'Desktop Lyrics'**
  String get desktopLyricsTitle;

  /// No description provided for @desktopLyricsToggleTooltip.
  ///
  /// In en, this message translates to:
  /// **'Desktop Lyrics'**
  String get desktopLyricsToggleTooltip;

  /// No description provided for @desktopLyricsShow.
  ///
  /// In en, this message translates to:
  /// **'Show Desktop Lyrics'**
  String get desktopLyricsShow;

  /// No description provided for @desktopLyricsMenuBarShow.
  ///
  /// In en, this message translates to:
  /// **'Show Menu Bar Lyrics'**
  String get desktopLyricsMenuBarShow;

  /// No description provided for @desktopLyricsMenuBarHint.
  ///
  /// In en, this message translates to:
  /// **'Show the current line in the macOS menu bar; click for playback controls. Works independently of the desktop overlay.'**
  String get desktopLyricsMenuBarHint;

  /// No description provided for @desktopLyricsShowHint.
  ///
  /// In en, this message translates to:
  /// **'A compact lyrics panel, independent of menu bar lyrics'**
  String get desktopLyricsShowHint;

  /// No description provided for @desktopLyricsLocked.
  ///
  /// In en, this message translates to:
  /// **'Lock Overlay (Click-Through)'**
  String get desktopLyricsLocked;

  /// No description provided for @desktopLyricsLockedHint.
  ///
  /// In en, this message translates to:
  /// **'Clicks pass through when locked; hover the lock icon to unlock anytime'**
  String get desktopLyricsLockedHint;

  /// No description provided for @desktopLyricsTwoLine.
  ///
  /// In en, this message translates to:
  /// **'Two-Line Display'**
  String get desktopLyricsTwoLine;

  /// No description provided for @desktopLyricsTwoLineHint.
  ///
  /// In en, this message translates to:
  /// **'Show translation or next lyric line'**
  String get desktopLyricsTwoLineHint;

  /// No description provided for @desktopLyricsFontSize.
  ///
  /// In en, this message translates to:
  /// **'Font Size'**
  String get desktopLyricsFontSize;

  /// No description provided for @desktopLyricsOpacity.
  ///
  /// In en, this message translates to:
  /// **'Opacity'**
  String get desktopLyricsOpacity;

  /// No description provided for @syncTitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-Device Sync'**
  String get syncTitle;

  /// No description provided for @syncHint.
  ///
  /// In en, this message translates to:
  /// **'Sync favorites, playlists & history via NAS or shared folder'**
  String get syncHint;

  /// No description provided for @syncSectionChannel.
  ///
  /// In en, this message translates to:
  /// **'Sync Folder'**
  String get syncSectionChannel;

  /// No description provided for @syncChannelHint.
  ///
  /// In en, this message translates to:
  /// **'Pick a filesystem source reachable by all devices (e.g. NAS SMB / WebDAV). Lekis stores incremental operation logs in .lekis/sync/ with no server or account.'**
  String get syncChannelHint;

  /// No description provided for @syncSourceLabel.
  ///
  /// In en, this message translates to:
  /// **'Sync Source'**
  String get syncSourceLabel;

  /// No description provided for @syncSourceNone.
  ///
  /// In en, this message translates to:
  /// **'Sync Disabled'**
  String get syncSourceNone;

  /// No description provided for @syncNoFilesystemSources.
  ///
  /// In en, this message translates to:
  /// **'No filesystem sources available yet (Local / SMB / WebDAV / NFS / SFTP).'**
  String get syncNoFilesystemSources;

  /// No description provided for @syncAddSourceHint.
  ///
  /// In en, this message translates to:
  /// **'Add a shared folder in Sources first, then select it here.'**
  String get syncAddSourceHint;

  /// No description provided for @syncSectionStatus.
  ///
  /// In en, this message translates to:
  /// **'Sync Status'**
  String get syncSectionStatus;

  /// No description provided for @syncSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync Now'**
  String get syncSyncNow;

  /// No description provided for @syncSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncSyncing;

  /// No description provided for @syncIdle.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get syncIdle;

  /// No description provided for @syncUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Last sync failed or folder unreachable'**
  String get syncUnavailable;

  /// No description provided for @syncAutoOnLaunch.
  ///
  /// In en, this message translates to:
  /// **'Auto-Sync on Launch'**
  String get syncAutoOnLaunch;

  /// No description provided for @syncAutoOnLaunchHint.
  ///
  /// In en, this message translates to:
  /// **'Sync automatically when Lekis starts'**
  String get syncAutoOnLaunchHint;

  /// No description provided for @syncNeverSynced.
  ///
  /// In en, this message translates to:
  /// **'Never synced'**
  String get syncNeverSynced;

  /// No description provided for @syncWhatIsSyncedTitle.
  ///
  /// In en, this message translates to:
  /// **'What Gets Synced'**
  String get syncWhatIsSyncedTitle;

  /// No description provided for @syncWhatIsSyncedBody.
  ///
  /// In en, this message translates to:
  /// **'Favorites, 1–5 star ratings, playlists, play counts, lyrics offsets & tag overrides; audio files and local settings stay per-device.'**
  String get syncWhatIsSyncedBody;

  /// No description provided for @syncReport.
  ///
  /// In en, this message translates to:
  /// **'Pushed {pushed} · Pulled {pulled} · Applied {applied}'**
  String syncReport(int pushed, int pulled, int applied);

  /// No description provided for @syncLastSynced.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {summary}'**
  String syncLastSynced(String summary);

  /// No description provided for @syncFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed: {detail}'**
  String syncFailed(String detail);

  /// No description provided for @enrichTitle.
  ///
  /// In en, this message translates to:
  /// **'Metadata Review'**
  String get enrichTitle;

  /// No description provided for @enrichTitleWithCount.
  ///
  /// In en, this message translates to:
  /// **'Metadata Review ({n})'**
  String enrichTitleWithCount(int n);

  /// No description provided for @enrichAcceptAll.
  ///
  /// In en, this message translates to:
  /// **'Accept All'**
  String get enrichAcceptAll;

  /// No description provided for @enrichAcceptAllConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Accept All?'**
  String get enrichAcceptAllConfirmTitle;

  /// No description provided for @enrichAcceptAllConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Apply all {n} auto-matched artwork, lyrics, and tag updates. You can still edit them manually later.'**
  String enrichAcceptAllConfirmBody(int n);

  /// No description provided for @enrichCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get enrichCancel;

  /// No description provided for @enrichConfirm.
  ///
  /// In en, this message translates to:
  /// **'Accept All'**
  String get enrichConfirm;

  /// No description provided for @enrichAcceptedAll.
  ///
  /// In en, this message translates to:
  /// **'Accepted {n}'**
  String enrichAcceptedAll(int n);

  /// No description provided for @enrichAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get enrichAccept;

  /// No description provided for @enrichReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get enrichReject;

  /// No description provided for @enrichAccepted.
  ///
  /// In en, this message translates to:
  /// **'Accepted'**
  String get enrichAccepted;

  /// No description provided for @enrichRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get enrichRejected;

  /// No description provided for @enrichEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing to Review'**
  String get enrichEmptyTitle;

  /// No description provided for @enrichEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Low-confidence artwork, lyrics, and tag matches appear here for your approval.'**
  String get enrichEmptyBody;

  /// No description provided for @enrichLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load review queue'**
  String get enrichLoadFailed;

  /// No description provided for @enrichRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get enrichRetry;

  /// No description provided for @enrichKindArtwork.
  ///
  /// In en, this message translates to:
  /// **'Artwork'**
  String get enrichKindArtwork;

  /// No description provided for @enrichKindLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get enrichKindLyrics;

  /// No description provided for @enrichKindTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get enrichKindTags;

  /// No description provided for @enrichKindOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get enrichKindOther;

  /// No description provided for @enrichCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get enrichCurrent;

  /// No description provided for @enrichProposed.
  ///
  /// In en, this message translates to:
  /// **'Proposed'**
  String get enrichProposed;

  /// No description provided for @enrichNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get enrichNone;

  /// No description provided for @enrichUnknownTrack.
  ///
  /// In en, this message translates to:
  /// **'Unknown Track'**
  String get enrichUnknownTrack;

  /// No description provided for @enrichScore.
  ///
  /// In en, this message translates to:
  /// **'Match {percent}%'**
  String enrichScore(int percent);

  /// No description provided for @enrichFromSource.
  ///
  /// In en, this message translates to:
  /// **'From {source}'**
  String enrichFromSource(String source);

  /// No description provided for @enrichUnreadablePayload.
  ///
  /// In en, this message translates to:
  /// **'This suggestion cannot be parsed and can be rejected.'**
  String get enrichUnreadablePayload;

  /// No description provided for @enrichTagTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get enrichTagTitle;

  /// No description provided for @enrichTagArtists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get enrichTagArtists;

  /// No description provided for @enrichTagAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get enrichTagAlbum;

  /// No description provided for @enrichTagYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get enrichTagYear;

  /// No description provided for @enrichTagTrackNo.
  ///
  /// In en, this message translates to:
  /// **'Track #'**
  String get enrichTagTrackNo;

  /// No description provided for @enrichTagDiscNo.
  ///
  /// In en, this message translates to:
  /// **'Disc #'**
  String get enrichTagDiscNo;

  /// No description provided for @enrichTagGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get enrichTagGenres;

  /// No description provided for @enrichListSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get enrichListSeparator;

  /// No description provided for @radioTitle.
  ///
  /// In en, this message translates to:
  /// **'Internet Radio'**
  String get radioTitle;

  /// No description provided for @radioIntro.
  ///
  /// In en, this message translates to:
  /// **'Public stations from Radio Browser. Favorites are saved locally, or add your own stream URL.'**
  String get radioIntro;

  /// No description provided for @radioTabPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get radioTabPopular;

  /// No description provided for @radioTabFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get radioTabFavorites;

  /// No description provided for @radioTabCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get radioTabCustom;

  /// No description provided for @radioTabRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get radioTabRecent;

  /// No description provided for @radioSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search stations, e.g. Jazz, News, BBC'**
  String get radioSearchHint;

  /// No description provided for @radioLocalSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, country, or tag'**
  String get radioLocalSearchHint;

  /// No description provided for @radioSortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get radioSortBy;

  /// No description provided for @radioSortDefault.
  ///
  /// In en, this message translates to:
  /// **'Default Order'**
  String get radioSortDefault;

  /// No description provided for @radioSortNameAsc.
  ///
  /// In en, this message translates to:
  /// **'Name A–Z'**
  String get radioSortNameAsc;

  /// No description provided for @radioSortNameDesc.
  ///
  /// In en, this message translates to:
  /// **'Name Z–A'**
  String get radioSortNameDesc;

  /// No description provided for @radioNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No Matching Stations'**
  String get radioNoMatch;

  /// No description provided for @radioNoMatchBody.
  ///
  /// In en, this message translates to:
  /// **'Try another name, country, language, or tag.'**
  String get radioNoMatchBody;

  /// No description provided for @radioClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear Search'**
  String get radioClearSearch;

  /// No description provided for @radioSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get radioSearch;

  /// No description provided for @radioClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get radioClear;

  /// No description provided for @radioRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get radioRefresh;

  /// No description provided for @radioRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get radioRetry;

  /// No description provided for @radioAllCountries.
  ///
  /// In en, this message translates to:
  /// **'All Countries'**
  String get radioAllCountries;

  /// No description provided for @radioAllLanguages.
  ///
  /// In en, this message translates to:
  /// **'All Languages'**
  String get radioAllLanguages;

  /// No description provided for @radioAllTags.
  ///
  /// In en, this message translates to:
  /// **'All Tags'**
  String get radioAllTags;

  /// No description provided for @radioCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get radioCountry;

  /// No description provided for @radioLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get radioLanguage;

  /// No description provided for @radioTag.
  ///
  /// In en, this message translates to:
  /// **'Tag / Genre'**
  String get radioTag;

  /// No description provided for @radioFilterFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load filters; showing common list'**
  String get radioFilterFailed;

  /// No description provided for @radioPopularEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Stations Found'**
  String get radioPopularEmpty;

  /// No description provided for @radioPopularEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Try another keyword or broaden country / language / tag filters.'**
  String get radioPopularEmptyBody;

  /// No description provided for @radioFavoritesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Favorite Stations'**
  String get radioFavoritesEmpty;

  /// No description provided for @radioFavoritesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on any station to save it here.'**
  String get radioFavoritesEmptyBody;

  /// No description provided for @radioCustomEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Custom Stations'**
  String get radioCustomEmpty;

  /// No description provided for @radioCustomEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add an http/https stream URL or paste an M3U / PLS playlist.'**
  String get radioCustomEmptyBody;

  /// No description provided for @radioRecentEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Recent Stations'**
  String get radioRecentEmpty;

  /// No description provided for @radioRecentEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Play any station and it will appear here.'**
  String get radioRecentEmptyBody;

  /// No description provided for @radioLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load stations'**
  String get radioLoadFailed;

  /// No description provided for @radioLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load More'**
  String get radioLoadMore;

  /// No description provided for @radioLoadingMore.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get radioLoadingMore;

  /// No description provided for @radioNoMore.
  ///
  /// In en, this message translates to:
  /// **'No more stations'**
  String get radioNoMore;

  /// No description provided for @radioPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get radioPlay;

  /// No description provided for @radioPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get radioPause;

  /// No description provided for @radioFavorite.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get radioFavorite;

  /// No description provided for @radioUnfavorite.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get radioUnfavorite;

  /// No description provided for @radioDeleteCustom.
  ///
  /// In en, this message translates to:
  /// **'Delete Station'**
  String get radioDeleteCustom;

  /// No description provided for @radioDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this station?'**
  String get radioDeleteTitle;

  /// No description provided for @radioDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" will be removed from this device and your favorites.'**
  String radioDeleteBody(String name);

  /// No description provided for @radioDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get radioDelete;

  /// No description provided for @radioCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get radioCancel;

  /// No description provided for @radioAddCustom.
  ///
  /// In en, this message translates to:
  /// **'Add Custom Station'**
  String get radioAddCustom;

  /// No description provided for @radioAddCustomShort.
  ///
  /// In en, this message translates to:
  /// **'Add Station'**
  String get radioAddCustomShort;

  /// No description provided for @radioFieldName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get radioFieldName;

  /// No description provided for @radioFieldNameHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. My Jazz Radio'**
  String get radioFieldNameHint;

  /// No description provided for @radioFieldAddress.
  ///
  /// In en, this message translates to:
  /// **'Stream URL / M3U / PLS'**
  String get radioFieldAddress;

  /// No description provided for @radioFieldAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Starts with http:// or https://, or paste M3U/PLS playlist text.'**
  String get radioFieldAddressHint;

  /// No description provided for @radioFieldHomepage.
  ///
  /// In en, this message translates to:
  /// **'Homepage (Optional)'**
  String get radioFieldHomepage;

  /// No description provided for @radioParseAndSave.
  ///
  /// In en, this message translates to:
  /// **'Parse & Save'**
  String get radioParseAndSave;

  /// No description provided for @radioSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get radioSaving;

  /// No description provided for @radioAddressRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a stream URL or M3U/PLS'**
  String get radioAddressRequired;

  /// No description provided for @radioAdded.
  ///
  /// In en, this message translates to:
  /// **'Custom station added'**
  String get radioAdded;

  /// No description provided for @radioDeleted.
  ///
  /// In en, this message translates to:
  /// **'Custom station deleted'**
  String get radioDeleted;

  /// No description provided for @radioStarted.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get radioStarted;

  /// No description provided for @radioPlayed.
  ///
  /// In en, this message translates to:
  /// **'Playback started'**
  String get radioPlayed;

  /// No description provided for @radioFavoriteDone.
  ///
  /// In en, this message translates to:
  /// **'Added to favorites'**
  String get radioFavoriteDone;

  /// No description provided for @radioUnfavoriteDone.
  ///
  /// In en, this message translates to:
  /// **'Removed from favorites'**
  String get radioUnfavoriteDone;

  /// No description provided for @radioActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed'**
  String get radioActionFailed;

  /// No description provided for @radioNetworkHint.
  ///
  /// In en, this message translates to:
  /// **'Public API mirrors rotate automatically if blocked.'**
  String get radioNetworkHint;

  /// No description provided for @pluginTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get pluginTitle;

  /// No description provided for @pluginManageTitle.
  ///
  /// In en, this message translates to:
  /// **'Local Plugins'**
  String get pluginManageTitle;

  /// No description provided for @pluginInstall.
  ///
  /// In en, this message translates to:
  /// **'Install Plugin'**
  String get pluginInstall;

  /// No description provided for @pluginInstallFolder.
  ///
  /// In en, this message translates to:
  /// **'Install from Folder'**
  String get pluginInstallFolder;

  /// No description provided for @pluginInstallZip.
  ///
  /// In en, this message translates to:
  /// **'Install from .zip'**
  String get pluginInstallZip;

  /// No description provided for @pluginImportSource.
  ///
  /// In en, this message translates to:
  /// **'Import an online source'**
  String get pluginImportSource;

  /// No description provided for @pluginInstallLink.
  ///
  /// In en, this message translates to:
  /// **'Install from link'**
  String get pluginInstallLink;

  /// No description provided for @pluginBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse plugin catalog'**
  String get pluginBrowse;

  /// No description provided for @pluginCatalogTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugin catalog'**
  String get pluginCatalogTitle;

  /// No description provided for @pluginDefaultSource.
  ///
  /// In en, this message translates to:
  /// **'Default community catalog'**
  String get pluginDefaultSource;

  /// No description provided for @pluginBuiltinSourceToggle.
  ///
  /// In en, this message translates to:
  /// **'Use the default community catalog'**
  String get pluginBuiltinSourceToggle;

  /// No description provided for @pluginBuiltinSourceHint.
  ///
  /// In en, this message translates to:
  /// **'When off, the built-in community catalog is not loaded or shown. Your own plugin sources and installed plugins keep working.'**
  String get pluginBuiltinSourceHint;

  /// No description provided for @pluginAddSource.
  ///
  /// In en, this message translates to:
  /// **'Add plugin source'**
  String get pluginAddSource;

  /// No description provided for @pluginSourceUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Plugin catalog HTTPS URL'**
  String get pluginSourceUrlLabel;

  /// No description provided for @pluginSourceUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/catalog.json'**
  String get pluginSourceUrlHint;

  /// No description provided for @pluginSourceInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid plugin source URL, or it is already added'**
  String get pluginSourceInvalid;

  /// No description provided for @pluginSourceAdded.
  ///
  /// In en, this message translates to:
  /// **'Plugin source added'**
  String get pluginSourceAdded;

  /// No description provided for @pluginSourceRemoved.
  ///
  /// In en, this message translates to:
  /// **'Plugin source removed'**
  String get pluginSourceRemoved;

  /// No description provided for @pluginRemoveSource.
  ///
  /// In en, this message translates to:
  /// **'Remove plugin source'**
  String get pluginRemoveSource;

  /// No description provided for @pluginSourceLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load plugin source'**
  String get pluginSourceLoadFailed;

  /// No description provided for @pluginSourceEmpty.
  ///
  /// In en, this message translates to:
  /// **'This plugin source has no plugins'**
  String get pluginSourceEmpty;

  /// No description provided for @pluginCatalogLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading plugin catalog…'**
  String get pluginCatalogLoading;

  /// No description provided for @pluginCatalogFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the plugin catalog'**
  String get pluginCatalogFailed;

  /// No description provided for @pluginCatalogEmpty.
  ///
  /// In en, this message translates to:
  /// **'The catalog is empty'**
  String get pluginCatalogEmpty;

  /// No description provided for @pluginDownloadInstall.
  ///
  /// In en, this message translates to:
  /// **'Download and install'**
  String get pluginDownloadInstall;

  /// No description provided for @pluginChecksumMismatch.
  ///
  /// In en, this message translates to:
  /// **'The package SHA-256 does not match the catalog. Installation stopped.'**
  String get pluginChecksumMismatch;

  /// No description provided for @pluginProviderNotice.
  ///
  /// In en, this message translates to:
  /// **'Plugins are made and maintained by third-party community contributors, not by Lekis Music. Neither Lekis Music nor any content rights holder (such as Bilibili) is affiliated with, endorses, or is connected to these plugins; the plugin author and the respective rights holders are responsible for the content and services they provide.'**
  String get pluginProviderNotice;

  /// No description provided for @pluginSourceHint.
  ///
  /// In en, this message translates to:
  /// **'After installing a source plugin, select it in Search. You can also install a ZIP or use an HTTPS link from the plugin author.'**
  String get pluginSourceHint;

  /// No description provided for @pluginInstallHint.
  ///
  /// In en, this message translates to:
  /// **'The package must contain plugin.json at its root or inside a single top-level folder.'**
  String get pluginInstallHint;

  /// No description provided for @pluginInstallCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get pluginInstallCancel;

  /// No description provided for @pluginInstalled.
  ///
  /// In en, this message translates to:
  /// **'Plugin installed'**
  String get pluginInstalled;

  /// No description provided for @pluginInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to install plugin'**
  String get pluginInstallFailed;

  /// No description provided for @pluginInstallInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid plugin package or already installed'**
  String get pluginInstallInvalid;

  /// No description provided for @pluginInstallNoPath.
  ///
  /// In en, this message translates to:
  /// **'No file path selected'**
  String get pluginInstallNoPath;

  /// No description provided for @pluginInstallFolderUnsupported.
  ///
  /// In en, this message translates to:
  /// **'On Android, zip the plugin folder and install from .zip.'**
  String get pluginInstallFolderUnsupported;

  /// No description provided for @pluginEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No Plugins Installed'**
  String get pluginEmptyTitle;

  /// No description provided for @pluginEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Plugins add extra lyrics, artwork, or source providers.'**
  String get pluginEmptyHint;

  /// No description provided for @pluginLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load plugins'**
  String get pluginLoadFailed;

  /// No description provided for @pluginRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get pluginRetry;

  /// No description provided for @pluginRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get pluginRefresh;

  /// No description provided for @pluginEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get pluginEnabled;

  /// No description provided for @pluginDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get pluginDisabled;

  /// No description provided for @pluginRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove Plugin'**
  String get pluginRemove;

  /// No description provided for @pluginRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove Plugin?'**
  String get pluginRemoveTitle;

  /// No description provided for @pluginRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" and its data will be removed. This cannot be undone.'**
  String pluginRemoveBody(String name);

  /// No description provided for @pluginCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get pluginCancel;

  /// No description provided for @pluginConfirmRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get pluginConfirmRemove;

  /// No description provided for @pluginRemoved.
  ///
  /// In en, this message translates to:
  /// **'Plugin removed'**
  String get pluginRemoved;

  /// No description provided for @pluginRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to remove plugin'**
  String get pluginRemoveFailed;

  /// No description provided for @pluginActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed'**
  String get pluginActionFailed;

  /// No description provided for @pluginManifestError.
  ///
  /// In en, this message translates to:
  /// **'Manifest Error'**
  String get pluginManifestError;

  /// No description provided for @pluginInvalidManifest.
  ///
  /// In en, this message translates to:
  /// **'Invalid Manifest'**
  String get pluginInvalidManifest;

  /// No description provided for @pluginDetails.
  ///
  /// In en, this message translates to:
  /// **'Details & Settings'**
  String get pluginDetails;

  /// No description provided for @pluginInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get pluginInfo;

  /// No description provided for @pluginVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get pluginVersion;

  /// No description provided for @pluginKind.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get pluginKind;

  /// No description provided for @pluginRuntime.
  ///
  /// In en, this message translates to:
  /// **'Runtime'**
  String get pluginRuntime;

  /// No description provided for @pluginAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get pluginAuthor;

  /// No description provided for @pluginHomepage.
  ///
  /// In en, this message translates to:
  /// **'Homepage'**
  String get pluginHomepage;

  /// No description provided for @pluginDirectory.
  ///
  /// In en, this message translates to:
  /// **'Directory'**
  String get pluginDirectory;

  /// No description provided for @pluginEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get pluginEntry;

  /// No description provided for @pluginPermissions.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get pluginPermissions;

  /// No description provided for @pluginNoPermissions.
  ///
  /// In en, this message translates to:
  /// **'No extra permissions'**
  String get pluginNoPermissions;

  /// No description provided for @pluginNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get pluginNetwork;

  /// No description provided for @pluginRequestHeaders.
  ///
  /// In en, this message translates to:
  /// **'Request Headers'**
  String get pluginRequestHeaders;

  /// No description provided for @pluginProcess.
  ///
  /// In en, this message translates to:
  /// **'External Process'**
  String get pluginProcess;

  /// No description provided for @pluginWebSignIn.
  ///
  /// In en, this message translates to:
  /// **'Web Sign-In'**
  String get pluginWebSignIn;

  /// No description provided for @pluginStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get pluginStorage;

  /// No description provided for @pluginSettings.
  ///
  /// In en, this message translates to:
  /// **'Plugin Settings'**
  String get pluginSettings;

  /// No description provided for @pluginNoSettings.
  ///
  /// In en, this message translates to:
  /// **'This plugin has no configurable settings.'**
  String get pluginNoSettings;

  /// No description provided for @pluginSettingsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load plugin settings'**
  String get pluginSettingsLoadFailed;

  /// No description provided for @pluginSaveSettings.
  ///
  /// In en, this message translates to:
  /// **'Save Settings'**
  String get pluginSaveSettings;

  /// No description provided for @pluginSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Plugin settings saved'**
  String get pluginSettingsSaved;

  /// No description provided for @pluginSettingsFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save plugin settings'**
  String get pluginSettingsFailed;

  /// No description provided for @pluginSecretKept.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep saved value'**
  String get pluginSecretKept;

  /// No description provided for @pluginSecretSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved (hidden)'**
  String get pluginSecretSaved;

  /// No description provided for @pluginSettingKey.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get pluginSettingKey;

  /// No description provided for @pluginHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get pluginHelp;

  /// No description provided for @pluginPluginDir.
  ///
  /// In en, this message translates to:
  /// **'Local plugins folder'**
  String get pluginPluginDir;

  /// No description provided for @pluginPluginDirHint.
  ///
  /// In en, this message translates to:
  /// **'You can also drop plugin folders or .zip files here for next launch.'**
  String get pluginPluginDirHint;

  /// No description provided for @pluginCopyPath.
  ///
  /// In en, this message translates to:
  /// **'Copy Path'**
  String get pluginCopyPath;

  /// No description provided for @pluginCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get pluginCopied;

  /// No description provided for @pluginOpenInExplorer.
  ///
  /// In en, this message translates to:
  /// **'Open in Explorer'**
  String get pluginOpenInExplorer;

  /// No description provided for @pluginClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get pluginClose;

  /// No description provided for @pluginSettingsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No settings declared'**
  String get pluginSettingsEmpty;

  /// No description provided for @pluginCheckUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get pluginCheckUpdates;

  /// No description provided for @pluginSignature.
  ///
  /// In en, this message translates to:
  /// **'Manifest Signature'**
  String get pluginSignature;

  /// No description provided for @pluginVerifySignature.
  ///
  /// In en, this message translates to:
  /// **'Verify with Trusted Key'**
  String get pluginVerifySignature;

  /// No description provided for @podcastTitle.
  ///
  /// In en, this message translates to:
  /// **'Podcasts'**
  String get podcastTitle;

  /// No description provided for @podcastEyebrow.
  ///
  /// In en, this message translates to:
  /// **'PODCASTS'**
  String get podcastEyebrow;

  /// No description provided for @podcastTabSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get podcastTabSubscriptions;

  /// No description provided for @podcastTabDiscover.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get podcastTabDiscover;

  /// No description provided for @podcastSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search podcasts or paste an RSS URL'**
  String get podcastSearchHint;

  /// No description provided for @podcastClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get podcastClear;

  /// No description provided for @podcastRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get podcastRefresh;

  /// No description provided for @podcastRefreshAll.
  ///
  /// In en, this message translates to:
  /// **'Refresh All'**
  String get podcastRefreshAll;

  /// No description provided for @podcastRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get podcastRetry;

  /// No description provided for @podcastRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get podcastRegion;

  /// No description provided for @podcastAllGenres.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get podcastAllGenres;

  /// No description provided for @podcastTopCharts.
  ///
  /// In en, this message translates to:
  /// **'Top Charts'**
  String get podcastTopCharts;

  /// No description provided for @podcastSearchResults.
  ///
  /// In en, this message translates to:
  /// **'Search Results'**
  String get podcastSearchResults;

  /// No description provided for @podcastAddByUrl.
  ///
  /// In en, this message translates to:
  /// **'Add by RSS URL'**
  String get podcastAddByUrl;

  /// No description provided for @podcastAddByUrlBody.
  ///
  /// In en, this message translates to:
  /// **'Supports RSS / Atom and feed:// URLs.'**
  String get podcastAddByUrlBody;

  /// No description provided for @podcastAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get podcastAdd;

  /// No description provided for @podcastCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get podcastCancel;

  /// No description provided for @podcastImportOpml.
  ///
  /// In en, this message translates to:
  /// **'Import OPML'**
  String get podcastImportOpml;

  /// No description provided for @podcastExportOpml.
  ///
  /// In en, this message translates to:
  /// **'Export OPML'**
  String get podcastExportOpml;

  /// No description provided for @podcastRadio.
  ///
  /// In en, this message translates to:
  /// **'Internet Radio'**
  String get podcastRadio;

  /// No description provided for @podcastMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get podcastMore;

  /// No description provided for @podcastSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get podcastSubscribe;

  /// No description provided for @podcastSubscribed.
  ///
  /// In en, this message translates to:
  /// **'Subscribed'**
  String get podcastSubscribed;

  /// No description provided for @podcastUnsubscribe.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribe'**
  String get podcastUnsubscribe;

  /// No description provided for @podcastSubscribedDone.
  ///
  /// In en, this message translates to:
  /// **'Subscribed'**
  String get podcastSubscribedDone;

  /// No description provided for @podcastUnsubscribedDone.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribed'**
  String get podcastUnsubscribedDone;

  /// No description provided for @podcastMarkPlayed.
  ///
  /// In en, this message translates to:
  /// **'Mark as Played'**
  String get podcastMarkPlayed;

  /// No description provided for @podcastMarkUnplayed.
  ///
  /// In en, this message translates to:
  /// **'Mark as Unplayed'**
  String get podcastMarkUnplayed;

  /// No description provided for @podcastMarkAllPlayed.
  ///
  /// In en, this message translates to:
  /// **'Mark All Played'**
  String get podcastMarkAllPlayed;

  /// No description provided for @podcastPlayed.
  ///
  /// In en, this message translates to:
  /// **'Played'**
  String get podcastPlayed;

  /// No description provided for @podcastPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get podcastPlay;

  /// No description provided for @podcastResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get podcastResume;

  /// No description provided for @podcastOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Copy Episode Link'**
  String get podcastOpenLink;

  /// No description provided for @podcastLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get podcastLinkCopied;

  /// No description provided for @podcastContinueListening.
  ///
  /// In en, this message translates to:
  /// **'Continue Listening'**
  String get podcastContinueListening;

  /// No description provided for @podcastLatestEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Latest Episodes'**
  String get podcastLatestEpisodes;

  /// No description provided for @podcastMySubscriptions.
  ///
  /// In en, this message translates to:
  /// **'My Subscriptions'**
  String get podcastMySubscriptions;

  /// No description provided for @podcastEpisodes.
  ///
  /// In en, this message translates to:
  /// **'Episodes'**
  String get podcastEpisodes;

  /// No description provided for @podcastLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load More'**
  String get podcastLoadMore;

  /// No description provided for @podcastSubscriptionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Subscriptions Yet'**
  String get podcastSubscriptionsEmpty;

  /// No description provided for @podcastSubscriptionsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Explore charts in Discover, search, paste an RSS feed URL, or import an OPML file.'**
  String get podcastSubscriptionsEmptyBody;

  /// No description provided for @podcastGoDiscover.
  ///
  /// In en, this message translates to:
  /// **'Explore Discover'**
  String get podcastGoDiscover;

  /// No description provided for @podcastSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Shows Found'**
  String get podcastSearchEmpty;

  /// No description provided for @podcastSearchEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Try another keyword or paste an RSS URL.'**
  String get podcastSearchEmptyBody;

  /// No description provided for @podcastChartEmpty.
  ///
  /// In en, this message translates to:
  /// **'No chart data for this region'**
  String get podcastChartEmpty;

  /// No description provided for @podcastEpisodesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No playable episodes yet'**
  String get podcastEpisodesEmpty;

  /// No description provided for @podcastLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load podcasts'**
  String get podcastLoadFailed;

  /// No description provided for @podcastNetworkHint.
  ///
  /// In en, this message translates to:
  /// **'Check your network connection; episodes are fetched directly from their RSS feeds.'**
  String get podcastNetworkHint;

  /// No description provided for @podcastActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed'**
  String get podcastActionFailed;

  /// No description provided for @podcastOpening.
  ///
  /// In en, this message translates to:
  /// **'Loading show…'**
  String get podcastOpening;

  /// No description provided for @podcastExported.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}'**
  String podcastExported(String name);

  /// No description provided for @podcastUnplayedCount.
  ///
  /// In en, this message translates to:
  /// **'{n} unplayed'**
  String podcastUnplayedCount(int n);

  /// No description provided for @podcastEpisodeCount.
  ///
  /// In en, this message translates to:
  /// **'{n} episodes'**
  String podcastEpisodeCount(int n);

  /// No description provided for @podcastLastError.
  ///
  /// In en, this message translates to:
  /// **'Last refresh failed: {e}'**
  String podcastLastError(String e);

  /// No description provided for @podcastRegionCn.
  ///
  /// In en, this message translates to:
  /// **'China'**
  String get podcastRegionCn;

  /// No description provided for @podcastRegionHk.
  ///
  /// In en, this message translates to:
  /// **'Hong Kong'**
  String get podcastRegionHk;

  /// No description provided for @podcastRegionTw.
  ///
  /// In en, this message translates to:
  /// **'Taiwan'**
  String get podcastRegionTw;

  /// No description provided for @podcastRegionSg.
  ///
  /// In en, this message translates to:
  /// **'Singapore'**
  String get podcastRegionSg;

  /// No description provided for @podcastRegionMy.
  ///
  /// In en, this message translates to:
  /// **'Malaysia'**
  String get podcastRegionMy;

  /// No description provided for @podcastRegionUs.
  ///
  /// In en, this message translates to:
  /// **'United States'**
  String get podcastRegionUs;

  /// No description provided for @podcastRegionGb.
  ///
  /// In en, this message translates to:
  /// **'United Kingdom'**
  String get podcastRegionGb;

  /// No description provided for @podcastRegionCa.
  ///
  /// In en, this message translates to:
  /// **'Canada'**
  String get podcastRegionCa;

  /// No description provided for @podcastRegionAu.
  ///
  /// In en, this message translates to:
  /// **'Australia'**
  String get podcastRegionAu;

  /// No description provided for @podcastRegionJp.
  ///
  /// In en, this message translates to:
  /// **'Japan'**
  String get podcastRegionJp;

  /// No description provided for @podcastRegionKr.
  ///
  /// In en, this message translates to:
  /// **'South Korea'**
  String get podcastRegionKr;

  /// No description provided for @podcastRegionDe.
  ///
  /// In en, this message translates to:
  /// **'Germany'**
  String get podcastRegionDe;

  /// No description provided for @podcastRegionFr.
  ///
  /// In en, this message translates to:
  /// **'France'**
  String get podcastRegionFr;

  /// No description provided for @podcastRegionEs.
  ///
  /// In en, this message translates to:
  /// **'Spain'**
  String get podcastRegionEs;

  /// No description provided for @podcastRegionIt.
  ///
  /// In en, this message translates to:
  /// **'Italy'**
  String get podcastRegionIt;

  /// No description provided for @podcastRegionBr.
  ///
  /// In en, this message translates to:
  /// **'Brazil'**
  String get podcastRegionBr;

  /// No description provided for @podcastRegionIn.
  ///
  /// In en, this message translates to:
  /// **'India'**
  String get podcastRegionIn;

  /// No description provided for @podcastGenre1321.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get podcastGenre1321;

  /// No description provided for @podcastGenre1318.
  ///
  /// In en, this message translates to:
  /// **'Technology'**
  String get podcastGenre1318;

  /// No description provided for @podcastGenre1324.
  ///
  /// In en, this message translates to:
  /// **'Society & Culture'**
  String get podcastGenre1324;

  /// No description provided for @podcastGenre1303.
  ///
  /// In en, this message translates to:
  /// **'Comedy'**
  String get podcastGenre1303;

  /// No description provided for @podcastGenre1489.
  ///
  /// In en, this message translates to:
  /// **'News'**
  String get podcastGenre1489;

  /// No description provided for @podcastGenre1304.
  ///
  /// In en, this message translates to:
  /// **'Education'**
  String get podcastGenre1304;

  /// No description provided for @podcastGenre1487.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get podcastGenre1487;

  /// No description provided for @podcastGenre1301.
  ///
  /// In en, this message translates to:
  /// **'Arts'**
  String get podcastGenre1301;

  /// No description provided for @podcastGenre1309.
  ///
  /// In en, this message translates to:
  /// **'TV & Film'**
  String get podcastGenre1309;

  /// No description provided for @podcastGenre1310.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get podcastGenre1310;

  /// No description provided for @podcastGenre1533.
  ///
  /// In en, this message translates to:
  /// **'Science'**
  String get podcastGenre1533;

  /// No description provided for @podcastGenre1512.
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get podcastGenre1512;

  /// No description provided for @podcastGenre1502.
  ///
  /// In en, this message translates to:
  /// **'Leisure'**
  String get podcastGenre1502;

  /// No description provided for @podcastGenre1305.
  ///
  /// In en, this message translates to:
  /// **'Kids & Family'**
  String get podcastGenre1305;

  /// No description provided for @podcastGenre1488.
  ///
  /// In en, this message translates to:
  /// **'True Crime'**
  String get podcastGenre1488;

  /// No description provided for @podcastGenre1483.
  ///
  /// In en, this message translates to:
  /// **'Fiction'**
  String get podcastGenre1483;

  /// No description provided for @podcastGenre1545.
  ///
  /// In en, this message translates to:
  /// **'Sports'**
  String get podcastGenre1545;

  /// No description provided for @podcastGenre1314.
  ///
  /// In en, this message translates to:
  /// **'Religion & Spirituality'**
  String get podcastGenre1314;

  /// No description provided for @connectTitle.
  ///
  /// In en, this message translates to:
  /// **'Play on Other Devices'**
  String get connectTitle;

  /// No description provided for @connectThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This Device'**
  String get connectThisDevice;

  /// No description provided for @connectListening.
  ///
  /// In en, this message translates to:
  /// **'Listening — devices on your LAN can connect'**
  String get connectListening;

  /// No description provided for @connectNotListening.
  ///
  /// In en, this message translates to:
  /// **'Not listening'**
  String get connectNotListening;

  /// No description provided for @connectPortLabel.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get connectPortLabel;

  /// No description provided for @connectRenamed.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get connectRenamed;

  /// No description provided for @connectRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Device Name'**
  String get connectRenameTitle;

  /// No description provided for @connectRenameHint.
  ///
  /// In en, this message translates to:
  /// **'Shown on other devices'**
  String get connectRenameHint;

  /// No description provided for @connectAllowControl.
  ///
  /// In en, this message translates to:
  /// **'Allow Remote Control'**
  String get connectAllowControl;

  /// No description provided for @connectAllowControlHint.
  ///
  /// In en, this message translates to:
  /// **'Turning off stops discovery and disconnects active remotes'**
  String get connectAllowControlHint;

  /// No description provided for @connectControlledBy.
  ///
  /// In en, this message translates to:
  /// **'Controlled Remotely'**
  String get connectControlledBy;

  /// No description provided for @connectIncomingPairing.
  ///
  /// In en, this message translates to:
  /// **'Pairing Request'**
  String get connectIncomingPairing;

  /// No description provided for @connectIncomingPairingBody.
  ///
  /// In en, this message translates to:
  /// **'Enter this pairing code on the other device:'**
  String get connectIncomingPairingBody;

  /// No description provided for @connectPairingCode.
  ///
  /// In en, this message translates to:
  /// **'Pairing Code'**
  String get connectPairingCode;

  /// No description provided for @connectClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get connectClose;

  /// No description provided for @connectPaired.
  ///
  /// In en, this message translates to:
  /// **'Paired'**
  String get connectPaired;

  /// No description provided for @connectNearby.
  ///
  /// In en, this message translates to:
  /// **'Devices on LAN'**
  String get connectNearby;

  /// No description provided for @connectNearbyHint.
  ///
  /// In en, this message translates to:
  /// **'Open Lekis on both devices on the same network'**
  String get connectNearbyHint;

  /// No description provided for @connectNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No devices found yet. Open Lekis on another device or add by IP address.'**
  String get connectNoDevices;

  /// No description provided for @connectSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get connectSearching;

  /// No description provided for @connectPair.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get connectPair;

  /// No description provided for @connectConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connectConnect;

  /// No description provided for @connectDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get connectDisconnect;

  /// No description provided for @connectForget.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get connectForget;

  /// No description provided for @connectConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connectConnected;

  /// No description provided for @connectOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get connectOffline;

  /// No description provided for @connectPlayHere.
  ///
  /// In en, this message translates to:
  /// **'Play on This Device'**
  String get connectPlayHere;

  /// No description provided for @connectRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get connectRemote;

  /// No description provided for @connectAddByAddress.
  ///
  /// In en, this message translates to:
  /// **'Add by Address'**
  String get connectAddByAddress;

  /// No description provided for @connectAddByAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Enter IP and port manually if multicast is blocked'**
  String get connectAddByAddressHint;

  /// No description provided for @connectHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get connectHost;

  /// No description provided for @connectHostHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 192.168.1.20'**
  String get connectHostHint;

  /// No description provided for @connectPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get connectPort;

  /// No description provided for @connectAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get connectAdd;

  /// No description provided for @connectCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get connectCancel;

  /// No description provided for @connectPairTitle.
  ///
  /// In en, this message translates to:
  /// **'Pair Device'**
  String get connectPairTitle;

  /// No description provided for @connectPairBody.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit pairing code shown on the other device:'**
  String get connectPairBody;

  /// No description provided for @connectPairCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Pairing Code'**
  String get connectPairCodeLabel;

  /// No description provided for @connectPairConfirm.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get connectPairConfirm;

  /// No description provided for @connectPairRetry.
  ///
  /// In en, this message translates to:
  /// **'Wrong code, try again'**
  String get connectPairRetry;

  /// No description provided for @connectPairFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing failed'**
  String get connectPairFailed;

  /// No description provided for @connectUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Unable to reach device: keep Lekis open on the same network'**
  String get connectUnreachable;

  /// No description provided for @connectTransferTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfer Playback'**
  String get connectTransferTitle;

  /// No description provided for @connectTransferBody.
  ///
  /// In en, this message translates to:
  /// **'Hand off the current queue and position, pausing here.'**
  String get connectTransferBody;

  /// No description provided for @connectNothingPlaying.
  ///
  /// In en, this message translates to:
  /// **'Nothing playing'**
  String get connectNothingPlaying;

  /// No description provided for @connectTransferDone.
  ///
  /// In en, this message translates to:
  /// **'Playing on the other device'**
  String get connectTransferDone;

  /// No description provided for @connectTransferPartial.
  ///
  /// In en, this message translates to:
  /// **'Some tracks were unavailable and skipped'**
  String get connectTransferPartial;

  /// No description provided for @connectTransferFailed.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed'**
  String get connectTransferFailed;

  /// No description provided for @connectNoDevicesToPlay.
  ///
  /// In en, this message translates to:
  /// **'No paired devices yet'**
  String get connectNoDevicesToPlay;

  /// No description provided for @connectDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get connectDevices;

  /// No description provided for @connectPickerTooltip.
  ///
  /// In en, this message translates to:
  /// **'Play on Other Devices'**
  String get connectPickerTooltip;

  /// No description provided for @connectPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose Playback Device'**
  String get connectPickerTitle;

  /// No description provided for @connectPickerHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a device to transfer playback, or tap Remote to control it without transferring.'**
  String get connectPickerHint;

  /// No description provided for @connectPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No other Lekis devices found on your LAN yet.'**
  String get connectPickerEmpty;

  /// No description provided for @connectThisDeviceNow.
  ///
  /// In en, this message translates to:
  /// **'Playing on This Device'**
  String get connectThisDeviceNow;

  /// No description provided for @connectBackToThisDevice.
  ///
  /// In en, this message translates to:
  /// **'Switch Back Here'**
  String get connectBackToThisDevice;

  /// No description provided for @connectControlOnly.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get connectControlOnly;

  /// No description provided for @connectNotPaired.
  ///
  /// In en, this message translates to:
  /// **'Not paired'**
  String get connectNotPaired;

  /// No description provided for @connectPlayingOn.
  ///
  /// In en, this message translates to:
  /// **'Playing on'**
  String get connectPlayingOn;

  /// No description provided for @connectNothingOnRemote.
  ///
  /// In en, this message translates to:
  /// **'Nothing playing on that device'**
  String get connectNothingOnRemote;

  /// No description provided for @connectUpNext.
  ///
  /// In en, this message translates to:
  /// **'Up Next'**
  String get connectUpNext;

  /// No description provided for @connectVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get connectVolume;

  /// No description provided for @connectStopControlling.
  ///
  /// In en, this message translates to:
  /// **'Stop Controlling'**
  String get connectStopControlling;

  /// No description provided for @connectRemoteOffline.
  ///
  /// In en, this message translates to:
  /// **'Disconnected from remote device'**
  String get connectRemoteOffline;

  /// No description provided for @connectPlayingOnDevice.
  ///
  /// In en, this message translates to:
  /// **'Playing on {name}'**
  String connectPlayingOnDevice(String name);

  /// No description provided for @connectCastSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Chromecast & DLNA Speakers'**
  String get connectCastSectionTitle;

  /// No description provided for @connectCastRefresh.
  ///
  /// In en, this message translates to:
  /// **'Scan cast devices'**
  String get connectCastRefresh;

  /// No description provided for @connectCastScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning LAN for Chromecast & DLNA devices…'**
  String get connectCastScanning;

  /// No description provided for @connectCastEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Chromecast or DLNA speakers found on your LAN. Tap refresh to scan again.'**
  String get connectCastEmpty;

  /// No description provided for @connectCastActiveOn.
  ///
  /// In en, this message translates to:
  /// **'Casting to {name}'**
  String connectCastActiveOn(String name);

  /// No description provided for @connectCastStop.
  ///
  /// In en, this message translates to:
  /// **'Stop Casting'**
  String get connectCastStop;

  /// No description provided for @connectCastNothingPlaying.
  ///
  /// In en, this message translates to:
  /// **'Start playing a track before casting'**
  String get connectCastNothingPlaying;

  /// No description provided for @connectCastFailed.
  ///
  /// In en, this message translates to:
  /// **'Casting failed'**
  String get connectCastFailed;

  /// No description provided for @connectSpatialTitle.
  ///
  /// In en, this message translates to:
  /// **'Multi-Device Spatial Audio'**
  String get connectSpatialTitle;

  /// No description provided for @connectSpatialBetaNotice.
  ///
  /// In en, this message translates to:
  /// **'Beta feature: LAN multi-device sync is still being tuned. Use delay sliders below to fine-tune.'**
  String get connectSpatialBetaNotice;

  /// No description provided for @connectSpatialSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Combine devices into stereo pairs, 2.1, or surround soundfields'**
  String get connectSpatialSubtitle;

  /// No description provided for @connectSpatialStageHint.
  ///
  /// In en, this message translates to:
  /// **'Drag nodes to place speakers; tap a node to play a locate chime'**
  String get connectSpatialStageHint;

  /// No description provided for @connectSpatialFront.
  ///
  /// In en, this message translates to:
  /// **'F'**
  String get connectSpatialFront;

  /// No description provided for @connectSpatialRear.
  ///
  /// In en, this message translates to:
  /// **'B'**
  String get connectSpatialRear;

  /// No description provided for @connectSpatialLeft.
  ///
  /// In en, this message translates to:
  /// **'L'**
  String get connectSpatialLeft;

  /// No description provided for @connectSpatialRight.
  ///
  /// In en, this message translates to:
  /// **'R'**
  String get connectSpatialRight;

  /// No description provided for @connectSpatialActiveHost.
  ///
  /// In en, this message translates to:
  /// **'Spatial soundfield active · {count} devices'**
  String connectSpatialActiveHost(int count);

  /// No description provided for @connectSpatialMemberWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for host playback…'**
  String get connectSpatialMemberWaiting;

  /// No description provided for @connectSpatialAdjust.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get connectSpatialAdjust;

  /// No description provided for @connectSpatialDisband.
  ///
  /// In en, this message translates to:
  /// **'Stop Group'**
  String get connectSpatialDisband;

  /// No description provided for @connectSpatialLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave Group'**
  String get connectSpatialLeave;

  /// No description provided for @connectSpatialStartWithCount.
  ///
  /// In en, this message translates to:
  /// **'Start Soundfield ({count})'**
  String connectSpatialStartWithCount(int count);

  /// No description provided for @connectSpatialApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get connectSpatialApply;

  /// No description provided for @connectSpatialLocate.
  ///
  /// In en, this message translates to:
  /// **'Locate'**
  String get connectSpatialLocate;

  /// No description provided for @connectSpatialSyncClick.
  ///
  /// In en, this message translates to:
  /// **'Sync Click'**
  String get connectSpatialSyncClick;

  /// No description provided for @connectSpatialSyncClickHint.
  ///
  /// In en, this message translates to:
  /// **'Sync click sent to all devices; adjust delay sliders until clicks align'**
  String get connectSpatialSyncClickHint;

  /// No description provided for @connectSpatialGain.
  ///
  /// In en, this message translates to:
  /// **'Gain'**
  String get connectSpatialGain;

  /// No description provided for @connectSpatialDelay.
  ///
  /// In en, this message translates to:
  /// **'Delay Offset'**
  String get connectSpatialDelay;

  /// No description provided for @connectSpatialDevicesHeader.
  ///
  /// In en, this message translates to:
  /// **'Participating Devices'**
  String get connectSpatialDevicesHeader;

  /// No description provided for @connectSpatialEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Open Lekis on another device on the same LAN to build a stereo or surround group.'**
  String get connectSpatialEmptyHint;

  /// No description provided for @connectSpatialNeedDevices.
  ///
  /// In en, this message translates to:
  /// **'Select at least one device'**
  String get connectSpatialNeedDevices;

  /// No description provided for @connectSpatialFailed.
  ///
  /// In en, this message translates to:
  /// **'Spatial group action failed'**
  String get connectSpatialFailed;

  /// No description provided for @connectSpatialConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get connectSpatialConnecting;

  /// No description provided for @connectSpatialSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get connectSpatialSynced;

  /// No description provided for @connectSpatialRoleLabelTitle.
  ///
  /// In en, this message translates to:
  /// **'Channel Role'**
  String get connectSpatialRoleLabelTitle;

  /// No description provided for @playlistOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get playlistOk;

  /// No description provided for @playlistCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get playlistCancel;

  /// No description provided for @playlistSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get playlistSave;

  /// No description provided for @playlistDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get playlistDelete;

  /// No description provided for @playlistCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get playlistCreate;

  /// No description provided for @playlistClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get playlistClose;

  /// No description provided for @playlistOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get playlistOpen;

  /// No description provided for @playlistRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get playlistRename;

  /// No description provided for @playlistRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get playlistRetry;

  /// No description provided for @playlistPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get playlistPlay;

  /// No description provided for @playlistNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get playlistNameLabel;

  /// No description provided for @playlistNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Name can\'t be empty'**
  String get playlistNameEmpty;

  /// No description provided for @playlistDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete playlist?'**
  String get playlistDeleteTitle;

  /// No description provided for @playlistDeleteSmartBody.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" and its rules will be deleted. Your music files are not affected.'**
  String playlistDeleteSmartBody(String name);

  /// No description provided for @playlistDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" will be deleted. Your music files are not affected.'**
  String playlistDeleteBody(String name);

  /// No description provided for @playlistActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed: {e}'**
  String playlistActionFailed(String e);

  /// No description provided for @playlistDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted \"{name}\"'**
  String playlistDeleted(String name);

  /// No description provided for @playlistRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename Playlist'**
  String get playlistRenameTitle;

  /// No description provided for @playlistDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate Playlist'**
  String get playlistDuplicate;

  /// No description provided for @playlistDuplicateTitle.
  ///
  /// In en, this message translates to:
  /// **'Duplicate as Playlist'**
  String get playlistDuplicateTitle;

  /// No description provided for @playlistDuplicateName.
  ///
  /// In en, this message translates to:
  /// **'{name} copy'**
  String playlistDuplicateName(String name);

  /// No description provided for @playlistDuplicating.
  ///
  /// In en, this message translates to:
  /// **'Duplicating Playlist'**
  String get playlistDuplicating;

  /// No description provided for @playlistDuplicated.
  ///
  /// In en, this message translates to:
  /// **'Copied {count} tracks to \"{name}\"'**
  String playlistDuplicated(String name, int count);

  /// No description provided for @playlistDuplicatedSmart.
  ///
  /// In en, this message translates to:
  /// **'Copied smart playlist \"{name}\"'**
  String playlistDuplicatedSmart(String name);

  /// No description provided for @playlistDuplicateSmartUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Smart playlists cannot be duplicated as regular playlists'**
  String get playlistDuplicateSmartUnsupported;

  /// No description provided for @playlistMergePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Merge Playlist'**
  String get playlistMergePlaylist;

  /// No description provided for @playlistMergePickTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a Playlist to Merge'**
  String get playlistMergePickTitle;

  /// No description provided for @playlistMergeBody.
  ///
  /// In en, this message translates to:
  /// **'Append the {count} tracks from \"{name}\" to the end of this playlist.'**
  String playlistMergeBody(String name, int count);

  /// No description provided for @playlistMergeAction.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get playlistMergeAction;

  /// No description provided for @playlistMergeNoOthers.
  ///
  /// In en, this message translates to:
  /// **'No other playlists to merge'**
  String get playlistMergeNoOthers;

  /// No description provided for @playlistMergeSmartTarget.
  ///
  /// In en, this message translates to:
  /// **'Smart playlists cannot receive merged tracks'**
  String get playlistMergeSmartTarget;

  /// No description provided for @playlistMergingPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Merging Playlist'**
  String get playlistMergingPlaylist;

  /// No description provided for @playlistCopyPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Copy Playlist'**
  String get playlistCopyPlaylist;

  /// No description provided for @playlistCopiedPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Copied {n} playlist tracks'**
  String playlistCopiedPlaylist(int n);

  /// No description provided for @playlistNothingToCopy.
  ///
  /// In en, this message translates to:
  /// **'No tracks to copy'**
  String get playlistNothingToCopy;

  /// No description provided for @playlistCopyPlaylistFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to copy playlist: {e}'**
  String playlistCopyPlaylistFailed(String e);

  /// No description provided for @playlistCopyTrackList.
  ///
  /// In en, this message translates to:
  /// **'Copy Track List'**
  String get playlistCopyTrackList;

  /// No description provided for @playlistCopiedTrackList.
  ///
  /// In en, this message translates to:
  /// **'Copied {n} tracks'**
  String playlistCopiedTrackList(int n);

  /// No description provided for @playlistNoTracksToCopy.
  ///
  /// In en, this message translates to:
  /// **'No tracks to copy'**
  String get playlistNoTracksToCopy;

  /// No description provided for @playlistCopyTracksFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to copy: {e}'**
  String playlistCopyTracksFailed(String e);

  /// No description provided for @playlistSaveAsPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Save as Playlist'**
  String get playlistSaveAsPlaylist;

  /// No description provided for @playlistSavingPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Saving Playlist'**
  String get playlistSavingPlaylist;

  /// No description provided for @playlistNoTracksToSave.
  ///
  /// In en, this message translates to:
  /// **'No tracks to save'**
  String get playlistNoTracksToSave;

  /// No description provided for @playlistSavePlaylistEmpty.
  ///
  /// In en, this message translates to:
  /// **'No tracks were saved'**
  String get playlistSavePlaylistEmpty;

  /// No description provided for @playlistRemoveDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Remove Duplicates'**
  String get playlistRemoveDuplicates;

  /// No description provided for @playlistRemoveDuplicatesTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove Duplicate Tracks?'**
  String get playlistRemoveDuplicatesTitle;

  /// No description provided for @playlistRemoveDuplicatesBody.
  ///
  /// In en, this message translates to:
  /// **'This removes {count} duplicate entries, keeping the first occurrence of each track.'**
  String playlistRemoveDuplicatesBody(int count);

  /// No description provided for @playlistRemovingDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Removing Duplicates'**
  String get playlistRemovingDuplicates;

  /// No description provided for @playlistNoDuplicates.
  ///
  /// In en, this message translates to:
  /// **'No duplicate tracks'**
  String get playlistNoDuplicates;

  /// No description provided for @playlistRemoveMissing.
  ///
  /// In en, this message translates to:
  /// **'Remove Missing Tracks'**
  String get playlistRemoveMissing;

  /// No description provided for @playlistRemoveMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove Missing Tracks?'**
  String get playlistRemoveMissingTitle;

  /// No description provided for @playlistRemoveMissingBody.
  ///
  /// In en, this message translates to:
  /// **'This removes {count} unavailable entries; other tracks stay.'**
  String playlistRemoveMissingBody(int count);

  /// No description provided for @playlistRemovingMissing.
  ///
  /// In en, this message translates to:
  /// **'Removing Missing Tracks'**
  String get playlistRemovingMissing;

  /// No description provided for @playlistNoMissing.
  ///
  /// In en, this message translates to:
  /// **'No missing tracks'**
  String get playlistNoMissing;

  /// No description provided for @playlistSelectEntries.
  ///
  /// In en, this message translates to:
  /// **'Select Tracks'**
  String get playlistSelectEntries;

  /// No description provided for @playlistRemoveSelected.
  ///
  /// In en, this message translates to:
  /// **'Remove Selected'**
  String get playlistRemoveSelected;

  /// No description provided for @playlistRemoveSelectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {count} selected tracks?'**
  String playlistRemoveSelectedTitle(int count);

  /// No description provided for @playlistRemoveSelectedBody.
  ///
  /// In en, this message translates to:
  /// **'This removes {count} entries from the playlist; your music files are not affected.'**
  String playlistRemoveSelectedBody(int count);

  /// No description provided for @playlistSelectionExpired.
  ///
  /// In en, this message translates to:
  /// **'The selection changed; please select the tracks again'**
  String get playlistSelectionExpired;

  /// No description provided for @playlistRemovingSelected.
  ///
  /// In en, this message translates to:
  /// **'Removing Selected Tracks'**
  String get playlistRemovingSelected;

  /// No description provided for @playlistSortPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Sort Playlist'**
  String get playlistSortPlaylist;

  /// No description provided for @playlistSortByTitle.
  ///
  /// In en, this message translates to:
  /// **'By Title'**
  String get playlistSortByTitle;

  /// No description provided for @playlistSortByArtist.
  ///
  /// In en, this message translates to:
  /// **'By Artist'**
  String get playlistSortByArtist;

  /// No description provided for @playlistSortByAlbum.
  ///
  /// In en, this message translates to:
  /// **'By Album'**
  String get playlistSortByAlbum;

  /// No description provided for @playlistSortByAdded.
  ///
  /// In en, this message translates to:
  /// **'By Date Added'**
  String get playlistSortByAdded;

  /// No description provided for @playlistSortByDuration.
  ///
  /// In en, this message translates to:
  /// **'By Duration'**
  String get playlistSortByDuration;

  /// No description provided for @playlistReverseOrder.
  ///
  /// In en, this message translates to:
  /// **'Reverse Order'**
  String get playlistReverseOrder;

  /// No description provided for @playlistShuffleOrder.
  ///
  /// In en, this message translates to:
  /// **'Shuffle Order'**
  String get playlistShuffleOrder;

  /// No description provided for @playlistShufflePlay.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get playlistShufflePlay;

  /// No description provided for @playlistSearchPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Search playlist'**
  String get playlistSearchPlaylist;

  /// No description provided for @playlistClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get playlistClearSearch;

  /// No description provided for @playlistNoMatchingTracks.
  ///
  /// In en, this message translates to:
  /// **'No matching songs'**
  String get playlistNoMatchingTracks;

  /// No description provided for @playlistSortConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Sort Playlist?'**
  String get playlistSortConfirmTitle;

  /// No description provided for @playlistSortConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This reorders and saves the playlist by {label}.'**
  String playlistSortConfirmBody(String label);

  /// No description provided for @playlistSortingPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Sorting Playlist'**
  String get playlistSortingPlaylist;

  /// No description provided for @playlistSortedPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist sorted'**
  String get playlistSortedPlaylist;

  /// No description provided for @playlistSortPartial.
  ///
  /// In en, this message translates to:
  /// **'Sorted with {failed} failed moves'**
  String playlistSortPartial(int failed);

  /// No description provided for @playlistNothingToSort.
  ///
  /// In en, this message translates to:
  /// **'No tracks to sort'**
  String get playlistNothingToSort;

  /// No description provided for @playlistAlreadySorted.
  ///
  /// In en, this message translates to:
  /// **'Playlist is already in this order'**
  String get playlistAlreadySorted;

  /// No description provided for @playlistSmartSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Smart playlist · live rules'**
  String get playlistSmartSubtitle;

  /// No description provided for @playlistKindSmart.
  ///
  /// In en, this message translates to:
  /// **'Smart'**
  String get playlistKindSmart;

  /// No description provided for @playlistKindPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get playlistKindPlaylist;

  /// No description provided for @playlistCreatedAndAdded.
  ///
  /// In en, this message translates to:
  /// **'Created \"{name}\" and added'**
  String playlistCreatedAndAdded(String name);

  /// No description provided for @playlistAddedTo.
  ///
  /// In en, this message translates to:
  /// **'Added to \"{name}\"'**
  String playlistAddedTo(String name);

  /// No description provided for @playlistAlreadyIn.
  ///
  /// In en, this message translates to:
  /// **'Already in \"{name}\"'**
  String playlistAlreadyIn(String name);

  /// No description provided for @playlistAddFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add: {e}'**
  String playlistAddFailed(String e);

  /// No description provided for @playlistCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create: {e}'**
  String playlistCreateFailed(String e);

  /// No description provided for @playlistLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load: {e}'**
  String playlistLoadFailed(String e);

  /// No description provided for @playlistNewPlaylist.
  ///
  /// In en, this message translates to:
  /// **'New Playlist'**
  String get playlistNewPlaylist;

  /// No description provided for @playlistNewSmartPlaylist.
  ///
  /// In en, this message translates to:
  /// **'New Smart Playlist'**
  String get playlistNewSmartPlaylist;

  /// No description provided for @playlistCreateAndAdd.
  ///
  /// In en, this message translates to:
  /// **'Create & Add'**
  String get playlistCreateAndAdd;

  /// No description provided for @playlistAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to Playlist'**
  String get playlistAddToPlaylist;

  /// No description provided for @playlistAddingTracks.
  ///
  /// In en, this message translates to:
  /// **'Adding to Playlist'**
  String get playlistAddingTracks;

  /// No description provided for @playlistNewShort.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get playlistNewShort;

  /// No description provided for @playlistNoPlaylistsCreate.
  ///
  /// In en, this message translates to:
  /// **'No playlists yet — create one first'**
  String get playlistNoPlaylistsCreate;

  /// No description provided for @playlistSmartNotAddable.
  ///
  /// In en, this message translates to:
  /// **'Smart playlists are rule-based; can\'t add manually'**
  String get playlistSmartNotAddable;

  /// No description provided for @playlistMyPlaylists.
  ///
  /// In en, this message translates to:
  /// **'My Playlists'**
  String get playlistMyPlaylists;

  /// No description provided for @playlistImportPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Import Playlist'**
  String get playlistImportPlaylist;

  /// No description provided for @playlistListLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load playlists'**
  String get playlistListLoadFailed;

  /// No description provided for @playlistPlaylistActions.
  ///
  /// In en, this message translates to:
  /// **'Playlist actions'**
  String get playlistPlaylistActions;

  /// No description provided for @playlistEditRules.
  ///
  /// In en, this message translates to:
  /// **'Edit Rules'**
  String get playlistEditRules;

  /// No description provided for @playlistEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No playlists yet'**
  String get playlistEmptyTitle;

  /// No description provided for @playlistEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Create a playlist, or build a smart one from rules'**
  String get playlistEmptyMessage;

  /// No description provided for @playlistPlaylistLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load playlist: {e}'**
  String playlistPlaylistLoadFailed(String e);

  /// No description provided for @playlistEntriesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load entries: {e}'**
  String playlistEntriesLoadFailed(String e);

  /// No description provided for @playlistRulesEvalFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t evaluate rules: {e}'**
  String playlistRulesEvalFailed(String e);

  /// No description provided for @playlistDownloadPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get playlistDownloadPlaylist;

  /// No description provided for @playlistExportPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Export Playlist'**
  String get playlistExportPlaylist;

  /// No description provided for @playlistDeletePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Delete Playlist'**
  String get playlistDeletePlaylist;

  /// No description provided for @playlistTrackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'(Track unavailable)'**
  String get playlistTrackUnavailable;

  /// No description provided for @playlistMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move Up'**
  String get playlistMoveUp;

  /// No description provided for @playlistMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move Down'**
  String get playlistMoveDown;

  /// No description provided for @playlistMoveToTop.
  ///
  /// In en, this message translates to:
  /// **'Move to Top'**
  String get playlistMoveToTop;

  /// No description provided for @playlistMoveToBottom.
  ///
  /// In en, this message translates to:
  /// **'Move to Bottom'**
  String get playlistMoveToBottom;

  /// No description provided for @playlistEntryActions.
  ///
  /// In en, this message translates to:
  /// **'Entry actions'**
  String get playlistEntryActions;

  /// No description provided for @playlistRemoveFromPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Remove from Playlist'**
  String get playlistRemoveFromPlaylist;

  /// No description provided for @playlistSmartEmpty.
  ///
  /// In en, this message translates to:
  /// **'No songs match these rules yet'**
  String get playlistSmartEmpty;

  /// No description provided for @playlistStaticEmpty.
  ///
  /// In en, this message translates to:
  /// **'This playlist is empty — add songs from a song\'s menu'**
  String get playlistStaticEmpty;

  /// No description provided for @playlistImportSummaryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No entries in the file; created an empty playlist.'**
  String get playlistImportSummaryEmpty;

  /// No description provided for @playlistImportedName.
  ///
  /// In en, this message translates to:
  /// **'Imported Playlist'**
  String get playlistImportedName;

  /// No description provided for @playlistSmartNotExportable.
  ///
  /// In en, this message translates to:
  /// **'Smart playlists have no fixed entries and can\'t be exported'**
  String get playlistSmartNotExportable;

  /// No description provided for @playlistM3uSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Works with most players, cars and NAS'**
  String get playlistM3uSubtitle;

  /// No description provided for @playlistXspfSubtitle.
  ///
  /// In en, this message translates to:
  /// **'XML format; keeps artist and title metadata'**
  String get playlistXspfSubtitle;

  /// No description provided for @playlistExportFormat.
  ///
  /// In en, this message translates to:
  /// **'Export {format}'**
  String playlistExportFormat(String format);

  /// No description provided for @playlistM3uExportHint.
  ///
  /// In en, this message translates to:
  /// **'A UTF-8 .m3u8 file. Copy and paste it elsewhere, or save it to this device.'**
  String get playlistM3uExportHint;

  /// No description provided for @playlistXspfExportHint.
  ///
  /// In en, this message translates to:
  /// **'A UTF-8 .xspf (XML) file that keeps artist/title for importing into other players.'**
  String get playlistXspfExportHint;

  /// No description provided for @playlistCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get playlistCopy;

  /// No description provided for @playlistSaveFile.
  ///
  /// In en, this message translates to:
  /// **'Save File'**
  String get playlistSaveFile;

  /// No description provided for @playlistSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {fileName}'**
  String playlistSaved(String fileName);

  /// No description provided for @playlistPickPlaylistFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a playlist file'**
  String get playlistPickPlaylistFile;

  /// No description provided for @playlistImportNoContent.
  ///
  /// In en, this message translates to:
  /// **'Choose a playlist file or paste its contents'**
  String get playlistImportNoContent;

  /// No description provided for @playlistChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose File'**
  String get playlistChooseFile;

  /// No description provided for @playlistPasteFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste from Clipboard'**
  String get playlistPasteFromClipboard;

  /// No description provided for @playlistImportHint.
  ///
  /// In en, this message translates to:
  /// **'Paste .m3u / .m3u8 / .xspf contents here, or tap \"Choose File\" above'**
  String get playlistImportHint;

  /// No description provided for @playlistImporting.
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get playlistImporting;

  /// No description provided for @playlistImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get playlistImport;

  /// No description provided for @playlistImportDone.
  ///
  /// In en, this message translates to:
  /// **'Import Complete'**
  String get playlistImportDone;

  /// No description provided for @playlistImportCounts.
  ///
  /// In en, this message translates to:
  /// **'{matched} matched · {unmatched} unmatched'**
  String playlistImportCounts(int matched, int unmatched);

  /// No description provided for @playlistUnmatchedPaths.
  ///
  /// In en, this message translates to:
  /// **'Unmatched paths'**
  String get playlistUnmatchedPaths;

  /// No description provided for @playlistOpenPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Open Playlist'**
  String get playlistOpenPlaylist;

  /// No description provided for @playlistSmartRulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Smart Playlist Rules'**
  String get playlistSmartRulesTitle;

  /// No description provided for @playlistRulesIntro.
  ///
  /// In en, this message translates to:
  /// **'Rules are evaluated live. AND / OR groups can be nested freely.'**
  String get playlistRulesIntro;

  /// No description provided for @playlistSaveRules.
  ///
  /// In en, this message translates to:
  /// **'Save Rules'**
  String get playlistSaveRules;

  /// No description provided for @playlistCondition.
  ///
  /// In en, this message translates to:
  /// **'Condition'**
  String get playlistCondition;

  /// No description provided for @playlistNot.
  ///
  /// In en, this message translates to:
  /// **'Negate (NOT)'**
  String get playlistNot;

  /// No description provided for @playlistMatchAll.
  ///
  /// In en, this message translates to:
  /// **'Match all (AND)'**
  String get playlistMatchAll;

  /// No description provided for @playlistMatchAny.
  ///
  /// In en, this message translates to:
  /// **'Match any (OR)'**
  String get playlistMatchAny;

  /// No description provided for @playlistDeleteGroup.
  ///
  /// In en, this message translates to:
  /// **'Delete group'**
  String get playlistDeleteGroup;

  /// No description provided for @playlistEmptyOr.
  ///
  /// In en, this message translates to:
  /// **'An empty OR group matches nothing'**
  String get playlistEmptyOr;

  /// No description provided for @playlistEmptyAnd.
  ///
  /// In en, this message translates to:
  /// **'An empty AND group matches all songs'**
  String get playlistEmptyAnd;

  /// No description provided for @playlistAddCondition.
  ///
  /// In en, this message translates to:
  /// **'Add Condition'**
  String get playlistAddCondition;

  /// No description provided for @playlistAddOrGroup.
  ///
  /// In en, this message translates to:
  /// **'Add OR Group'**
  String get playlistAddOrGroup;

  /// No description provided for @playlistAnyHolds.
  ///
  /// In en, this message translates to:
  /// **'Any condition in the group must match'**
  String get playlistAnyHolds;

  /// No description provided for @playlistAllHold.
  ///
  /// In en, this message translates to:
  /// **'All conditions in the group must match'**
  String get playlistAllHold;

  /// No description provided for @playlistField.
  ///
  /// In en, this message translates to:
  /// **'Field'**
  String get playlistField;

  /// No description provided for @playlistDeleteCondition.
  ///
  /// In en, this message translates to:
  /// **'Delete condition'**
  String get playlistDeleteCondition;

  /// No description provided for @playlistValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get playlistValue;

  /// No description provided for @playlistValueList.
  ///
  /// In en, this message translates to:
  /// **'Values (comma-separated)'**
  String get playlistValueList;

  /// No description provided for @playlistYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get playlistYes;

  /// No description provided for @playlistNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get playlistNo;

  /// No description provided for @playlistMin.
  ///
  /// In en, this message translates to:
  /// **'Min'**
  String get playlistMin;

  /// No description provided for @playlistMax.
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get playlistMax;

  /// No description provided for @playlistOtherSettings.
  ///
  /// In en, this message translates to:
  /// **'Other Settings'**
  String get playlistOtherSettings;

  /// No description provided for @playlistLimitLabel.
  ///
  /// In en, this message translates to:
  /// **'Max songs (blank = no limit, up to 5000)'**
  String get playlistLimitLabel;

  /// No description provided for @playlistSort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get playlistSort;

  /// No description provided for @playlistSortDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get playlistSortDefault;

  /// No description provided for @playlistDescending.
  ///
  /// In en, this message translates to:
  /// **'Descending'**
  String get playlistDescending;

  /// No description provided for @playlistRulesInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid rules: {e}'**
  String playlistRulesInvalid(String e);

  /// No description provided for @playlistPreviewing.
  ///
  /// In en, this message translates to:
  /// **'Previewing…'**
  String get playlistPreviewing;

  /// No description provided for @playlistSyncFromServer.
  ///
  /// In en, this message translates to:
  /// **'Sync Server Playlists'**
  String get playlistSyncFromServer;

  /// No description provided for @playlistSyncFromServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Sync Playlists from Server'**
  String get playlistSyncFromServerTitle;

  /// No description provided for @playlistSyncFromServerHint.
  ///
  /// In en, this message translates to:
  /// **'Pull playlists from your media server and link them for two-way sync.'**
  String get playlistSyncFromServerHint;

  /// No description provided for @playlistSyncAllServers.
  ///
  /// In en, this message translates to:
  /// **'Sync All Media Servers'**
  String get playlistSyncAllServers;

  /// No description provided for @playlistNoMediaServers.
  ///
  /// In en, this message translates to:
  /// **'No OpenSubsonic, Jellyfin, Emby, or Plex media server configured'**
  String get playlistNoMediaServers;

  /// No description provided for @playlistPushToServer.
  ///
  /// In en, this message translates to:
  /// **'Push to Media Server'**
  String get playlistPushToServer;

  /// No description provided for @playlistPushToServerTitle.
  ///
  /// In en, this message translates to:
  /// **'Push Playlist to Server'**
  String get playlistPushToServerTitle;

  /// No description provided for @playlistPushToServerHint.
  ///
  /// In en, this message translates to:
  /// **'Creates \"{name}\" on the selected server and links it for two-way sync (tracks from that server only).'**
  String playlistPushToServerHint(String name);

  /// No description provided for @playlistPushedPlaylistToServer.
  ///
  /// In en, this message translates to:
  /// **'Pushed \"{name}\" to \"{server}\" with two-way sync enabled'**
  String playlistPushedPlaylistToServer(String name, String server);

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsGroupMusic.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get settingsGroupMusic;

  /// No description provided for @settingsGroupGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGroupGeneral;

  /// No description provided for @settingsGroupMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get settingsGroupMore;

  /// No description provided for @settingsPlaybackHint.
  ///
  /// In en, this message translates to:
  /// **'Output device, gapless, EQ, sleep timer'**
  String get settingsPlaybackHint;

  /// No description provided for @settingsAppearanceHint.
  ///
  /// In en, this message translates to:
  /// **'Theme, language, Now Playing style & lyrics'**
  String get settingsAppearanceHint;

  /// No description provided for @settingsAppearanceHintDesktop.
  ///
  /// In en, this message translates to:
  /// **'Theme, language, Now Playing style & lyrics'**
  String get settingsAppearanceHintDesktop;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get settingsSearchHint;

  /// No description provided for @settingsSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No matching settings'**
  String get settingsSearchEmpty;

  /// No description provided for @settingsLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get settingsLyrics;

  /// No description provided for @settingsLyricsHint.
  ///
  /// In en, this message translates to:
  /// **'Lyrics layout and word-by-word stage'**
  String get settingsLyricsHint;

  /// No description provided for @settingsOrganize.
  ///
  /// In en, this message translates to:
  /// **'Library Tools'**
  String get settingsOrganize;

  /// No description provided for @settingsOrganizeHint.
  ///
  /// In en, this message translates to:
  /// **'Library health checks and metadata review'**
  String get settingsOrganizeHint;

  /// No description provided for @settingsAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get settingsAdvanced;

  /// No description provided for @settingsAdvancedHint.
  ///
  /// In en, this message translates to:
  /// **'Exclusive audio, ReplayGain, scrobbling, backup & logs'**
  String get settingsAdvancedHint;

  /// No description provided for @settingsPluginsHint.
  ///
  /// In en, this message translates to:
  /// **'Manage plugins, community catalog & sources'**
  String get settingsPluginsHint;

  /// No description provided for @settingsAboutHint.
  ///
  /// In en, this message translates to:
  /// **'Version, author, bug reports & project info'**
  String get settingsAboutHint;

  /// No description provided for @settingsSourcesNone.
  ///
  /// In en, this message translates to:
  /// **'No sources yet — add a music folder here'**
  String get settingsSourcesNone;

  /// No description provided for @settingsSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Add your music first'**
  String get settingsSetupTitle;

  /// No description provided for @settingsSetupBody.
  ///
  /// In en, this message translates to:
  /// **'Add a local folder on this device, or connect a NAS / media server. Lekis scans and organizes automatically.'**
  String get settingsSetupBody;

  /// No description provided for @settingsSetupAction.
  ///
  /// In en, this message translates to:
  /// **'Add Music'**
  String get settingsSetupAction;

  /// No description provided for @settingsNormalize.
  ///
  /// In en, this message translates to:
  /// **'Volume Normalization'**
  String get settingsNormalize;

  /// No description provided for @settingsNormalizeHint.
  ///
  /// In en, this message translates to:
  /// **'Keep track loudness consistent (ReplayGain)'**
  String get settingsNormalizeHint;

  /// No description provided for @settingsAudioOutput.
  ///
  /// In en, this message translates to:
  /// **'Audio Output'**
  String get settingsAudioOutput;

  /// No description provided for @settingsServicesGroup.
  ///
  /// In en, this message translates to:
  /// **'Services & Extensions'**
  String get settingsServicesGroup;

  /// No description provided for @settingsScrobbleHint.
  ///
  /// In en, this message translates to:
  /// **'Scrobble played tracks to Last.fm / ListenBrainz'**
  String get settingsScrobbleHint;

  /// No description provided for @settingsDataGroup.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get settingsDataGroup;

  /// No description provided for @settingsPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsPlayback;

  /// No description provided for @settingsOutputDevice.
  ///
  /// In en, this message translates to:
  /// **'Output Device'**
  String get settingsOutputDevice;

  /// No description provided for @settingsSystemDefault.
  ///
  /// In en, this message translates to:
  /// **'System Default'**
  String get settingsSystemDefault;

  /// No description provided for @settingsDefaultSuffix.
  ///
  /// In en, this message translates to:
  /// **'{name} (Default)'**
  String settingsDefaultSuffix(String name);

  /// No description provided for @settingsNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No available output devices'**
  String get settingsNoDevices;

  /// No description provided for @settingsRefreshDevices.
  ///
  /// In en, this message translates to:
  /// **'Refresh devices'**
  String get settingsRefreshDevices;

  /// No description provided for @settingsOutputMode.
  ///
  /// In en, this message translates to:
  /// **'Output Mode'**
  String get settingsOutputMode;

  /// No description provided for @settingsModeShared.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get settingsModeShared;

  /// No description provided for @settingsModeExclusive.
  ///
  /// In en, this message translates to:
  /// **'Exclusive'**
  String get settingsModeExclusive;

  /// No description provided for @settingsModeSharedHint.
  ///
  /// In en, this message translates to:
  /// **'Mixes with other apps via the system mixer; resampling may occur.'**
  String get settingsModeSharedHint;

  /// No description provided for @settingsModeExclusiveHint.
  ///
  /// In en, this message translates to:
  /// **'Bypasses the system mixer for bit-perfect output. Volume & ReplayGain are bypassed and other apps cannot play audio.'**
  String get settingsModeExclusiveHint;

  /// No description provided for @settingsExclusiveUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Exclusive mode is not supported on this device'**
  String get settingsExclusiveUnsupported;

  /// No description provided for @settingsUsbBitPerfect.
  ///
  /// In en, this message translates to:
  /// **'USB DAC bit-perfect output'**
  String get settingsUsbBitPerfect;

  /// No description provided for @settingsUsbBitPerfectHint.
  ///
  /// In en, this message translates to:
  /// **'Bypasses the system mixer and sends the original sample rate and bit depth to the USB DAC (uses Android 14+ bit-perfect mixer when available, or direct USB Audio UAC1/UAC2 driver). While active, player volume, ReplayGain, EQ and crossfade are bypassed and gapless playback is unavailable.'**
  String get settingsUsbBitPerfectHint;

  /// No description provided for @settingsUsbStatus.
  ///
  /// In en, this message translates to:
  /// **'Direct output status'**
  String get settingsUsbStatus;

  /// No description provided for @settingsUsbStatusUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not available on this platform'**
  String get settingsUsbStatusUnavailable;

  /// No description provided for @settingsUsbStatusNoDevice.
  ///
  /// In en, this message translates to:
  /// **'No USB audio device connected; using normal output'**
  String get settingsUsbStatusNoDevice;

  /// No description provided for @settingsUsbStatusOldAndroid.
  ///
  /// In en, this message translates to:
  /// **'Requires Android 14 or later (this device is API {sdk}); using normal output'**
  String settingsUsbStatusOldAndroid(int sdk);

  /// No description provided for @settingsUsbStatusUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{device} does not support bit-perfect output; using normal output'**
  String settingsUsbStatusUnsupported(String device);

  /// No description provided for @settingsUsbStatusReady.
  ///
  /// In en, this message translates to:
  /// **'Ready: {device} — direct output starts with the next track'**
  String settingsUsbStatusReady(String device);

  /// No description provided for @settingsUsbStatusActive.
  ///
  /// In en, this message translates to:
  /// **'Direct to {device} · {format}'**
  String settingsUsbStatusActive(String device, String format);

  /// No description provided for @settingsUsbStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Direct output failed, using normal output for this track: {reason}'**
  String settingsUsbStatusFailed(String reason);

  /// No description provided for @settingsUsbUnknownDevice.
  ///
  /// In en, this message translates to:
  /// **'USB device'**
  String get settingsUsbUnknownDevice;

  /// No description provided for @settingsUsbContainer.
  ///
  /// In en, this message translates to:
  /// **'{bits}-bit container'**
  String settingsUsbContainer(int bits);

  /// No description provided for @settingsUsbBypassedNote.
  ///
  /// In en, this message translates to:
  /// **'Volume, ReplayGain, EQ and crossfade are bypassed; gapless is unavailable.'**
  String get settingsUsbBypassedNote;

  /// No description provided for @settingsUsbMixerDefaultNote.
  ///
  /// In en, this message translates to:
  /// **'Locked to the file sample rate. Volume, ReplayGain, EQ and crossfade are bypassed in the player. This phone did not advertise bit-perfect passthrough, so system volume may still apply.'**
  String get settingsUsbMixerDefaultNote;

  /// No description provided for @settingsUsbResampledNote.
  ///
  /// In en, this message translates to:
  /// **'This track\'s sample rate is not in the device list, so playback is locked to an integer multiple and resampled. Volume and EQ still apply. This is not bit-perfect.'**
  String get settingsUsbResampledNote;

  /// No description provided for @settingsUsbRateLockedNote.
  ///
  /// In en, this message translates to:
  /// **'Locked to a sample rate the device lists, through the normal mixer. Volume and EQ still apply. This is not bit-perfect.'**
  String get settingsUsbRateLockedNote;

  /// No description provided for @settingsUsbRateLockReadyNote.
  ///
  /// In en, this message translates to:
  /// **'This device did not advertise a bit-perfect mixer. Playback still locks the DAC to the track rate, or to an integer multiple of it.'**
  String get settingsUsbRateLockReadyNote;

  /// No description provided for @settingsUsbPermissionNote.
  ///
  /// In en, this message translates to:
  /// **'Grant USB access in the system prompt for direct bit-perfect output (uses your DAC\'s hardware volume; toggle off and on again to re-prompt if dismissed). While waiting, rate-locked system output is used as fallback.'**
  String get settingsUsbPermissionNote;

  /// No description provided for @settingsGapless.
  ///
  /// In en, this message translates to:
  /// **'Gapless Playback'**
  String get settingsGapless;

  /// No description provided for @settingsVideo.
  ///
  /// In en, this message translates to:
  /// **'Video Playback'**
  String get settingsVideo;

  /// No description provided for @settingsVideoHint.
  ///
  /// In en, this message translates to:
  /// **'Show “Watch video” in track menus. The official Video Playback plugin is on by default; turn it off to hide the entry.'**
  String get settingsVideoHint;

  /// No description provided for @settingsGaplessHint.
  ///
  /// In en, this message translates to:
  /// **'Remove silence between consecutive tracks for live and classical albums'**
  String get settingsGaplessHint;

  /// No description provided for @settingsCrossfade.
  ///
  /// In en, this message translates to:
  /// **'Crossfade'**
  String get settingsCrossfade;

  /// No description provided for @settingsCrossfadeHint.
  ///
  /// In en, this message translates to:
  /// **'Blend between tracks with equal-power crossfade; consecutive album tracks stay gapless'**
  String get settingsCrossfadeHint;

  /// No description provided for @settingsCrossfadeOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsCrossfadeOff;

  /// No description provided for @settingsCrossfadeSeconds.
  ///
  /// In en, this message translates to:
  /// **'{s}s'**
  String settingsCrossfadeSeconds(int s);

  /// No description provided for @settingsCrossfadeSmartSilence.
  ///
  /// In en, this message translates to:
  /// **'Smart Trailing Silence'**
  String get settingsCrossfadeSmartSilence;

  /// No description provided for @settingsCrossfadeSmartSilenceHint.
  ///
  /// In en, this message translates to:
  /// **'Use EBU R128 loudness detection to trigger crossfade early over trailing silence'**
  String get settingsCrossfadeSmartSilenceHint;

  /// No description provided for @settingsReplayGain.
  ///
  /// In en, this message translates to:
  /// **'ReplayGain Mode'**
  String get settingsReplayGain;

  /// No description provided for @settingsReplayGainHint.
  ///
  /// In en, this message translates to:
  /// **'Normalize loudness using ReplayGain tags: Track levels every song, Album preserves dynamics'**
  String get settingsReplayGainHint;

  /// No description provided for @settingsRgTrack.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get settingsRgTrack;

  /// No description provided for @settingsRgAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get settingsRgAlbum;

  /// No description provided for @settingsRgOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsRgOff;

  /// No description provided for @settingsSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get settingsSleepTimer;

  /// No description provided for @settingsSleepTimerHint.
  ///
  /// In en, this message translates to:
  /// **'Automatically pause playback when time is up (this device only).'**
  String get settingsSleepTimerHint;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeOled.
  ///
  /// In en, this message translates to:
  /// **'OLED'**
  String get settingsThemeOled;

  /// No description provided for @settingsAccentColor.
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get settingsAccentColor;

  /// No description provided for @settingsAccentColorHint.
  ///
  /// In en, this message translates to:
  /// **'Pick the highlight color used by buttons, progress bars and selected states'**
  String get settingsAccentColorHint;

  /// No description provided for @settingsThemeOledHint.
  ///
  /// In en, this message translates to:
  /// **'True black saves power on OLED displays'**
  String get settingsThemeOledHint;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Switch interface language immediately (Chinese / English)'**
  String get settingsLanguageHint;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsNowPlayingStyle.
  ///
  /// In en, this message translates to:
  /// **'Now Playing Style'**
  String get settingsNowPlayingStyle;

  /// No description provided for @settingsNowPlayingStyleHint.
  ///
  /// In en, this message translates to:
  /// **'Choose the Now Playing visual: classic cover, spinning vinyl with tonearm, or cassette'**
  String get settingsNowPlayingStyleHint;

  /// No description provided for @settingsNowPlayingCover.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get settingsNowPlayingCover;

  /// No description provided for @settingsNowPlayingVinyl.
  ///
  /// In en, this message translates to:
  /// **'Vinyl'**
  String get settingsNowPlayingVinyl;

  /// No description provided for @settingsNowPlayingCassette.
  ///
  /// In en, this message translates to:
  /// **'Cassette'**
  String get settingsNowPlayingCassette;

  /// No description provided for @settingsTabBarStyle.
  ///
  /// In en, this message translates to:
  /// **'Display Style'**
  String get settingsTabBarStyle;

  /// No description provided for @settingsTabBarStyleHint.
  ///
  /// In en, this message translates to:
  /// **'Liquid Glass gives floating chrome translucent highlights and spring motion; Flat is crisp and lighter.'**
  String get settingsTabBarStyleHint;

  /// No description provided for @settingsTabBarLiquid.
  ///
  /// In en, this message translates to:
  /// **'Liquid Glass'**
  String get settingsTabBarLiquid;

  /// No description provided for @settingsTabBarLiquidHint.
  ///
  /// In en, this message translates to:
  /// **'Blur · Fluid · Spring'**
  String get settingsTabBarLiquidHint;

  /// No description provided for @settingsTabBarFlat.
  ///
  /// In en, this message translates to:
  /// **'Flat'**
  String get settingsTabBarFlat;

  /// No description provided for @settingsTabBarFlatHint.
  ///
  /// In en, this message translates to:
  /// **'Solid · Crisp · Light'**
  String get settingsTabBarFlatHint;

  /// No description provided for @settingsNavBarPosition.
  ///
  /// In en, this message translates to:
  /// **'Navigation Position'**
  String get settingsNavBarPosition;

  /// No description provided for @settingsNavBarPositionHint.
  ///
  /// In en, this message translates to:
  /// **'Bottom floating by default; left or right docks vertically while static controls stay clear.'**
  String get settingsNavBarPositionHint;

  /// No description provided for @settingsNavBarBottom.
  ///
  /// In en, this message translates to:
  /// **'Bottom'**
  String get settingsNavBarBottom;

  /// No description provided for @settingsNavBarLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get settingsNavBarLeft;

  /// No description provided for @settingsNavBarRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get settingsNavBarRight;

  /// No description provided for @settingsLyricsStage.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Style'**
  String get settingsLyricsStage;

  /// No description provided for @settingsStyleEnsemble.
  ///
  /// In en, this message translates to:
  /// **'Vocal parts'**
  String get settingsStyleEnsemble;

  /// No description provided for @settingsLyricsPresets.
  ///
  /// In en, this message translates to:
  /// **'Lyric stage presets'**
  String get settingsLyricsPresets;

  /// No description provided for @settingsLyricsStageHint.
  ///
  /// In en, this message translates to:
  /// **'Classic scrolls by line. Facing Pages pairs adjacent lines. Vocal parts follows the singers and backing voices identified in the lyrics.'**
  String get settingsLyricsStageHint;

  /// No description provided for @settingsStyleClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get settingsStyleClassic;

  /// No description provided for @settingsStyleFlow.
  ///
  /// In en, this message translates to:
  /// **'Flow'**
  String get settingsStyleFlow;

  /// No description provided for @settingsStyleSteps.
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get settingsStyleSteps;

  /// No description provided for @settingsStyleTilt.
  ///
  /// In en, this message translates to:
  /// **'Tilt'**
  String get settingsStyleTilt;

  /// No description provided for @settingsStyleFacing.
  ///
  /// In en, this message translates to:
  /// **'Facing Pages'**
  String get settingsStyleFacing;

  /// No description provided for @settingsLyricsSparks.
  ///
  /// In en, this message translates to:
  /// **'Sparks'**
  String get settingsLyricsSparks;

  /// No description provided for @settingsLyricsSparksHint.
  ///
  /// In en, this message translates to:
  /// **'Emit subtle light sparks on each sung word in stage modes'**
  String get settingsLyricsSparksHint;

  /// No description provided for @settingsLyricsRuby.
  ///
  /// In en, this message translates to:
  /// **'Ruby Lyrics'**
  String get settingsLyricsRuby;

  /// No description provided for @settingsLyricsRubyHint.
  ///
  /// In en, this message translates to:
  /// **'Show pinyin above Chinese characters, or kana / romaji above Japanese lines. Computed on device. Classic lyrics view.'**
  String get settingsLyricsRubyHint;

  /// No description provided for @settingsLyricsFontSize.
  ///
  /// In en, this message translates to:
  /// **'Lyrics text size'**
  String get settingsLyricsFontSize;

  /// No description provided for @settingsLyricsFontSizeHint.
  ///
  /// In en, this message translates to:
  /// **'Adjust the lyric size in both the classic and stage views'**
  String get settingsLyricsFontSizeHint;

  /// No description provided for @settingsLyricsFontSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get settingsLyricsFontSmall;

  /// No description provided for @settingsLyricsFontNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get settingsLyricsFontNormal;

  /// No description provided for @settingsLyricsFontLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get settingsLyricsFontLarge;

  /// No description provided for @settingsLyricsFontXLarge.
  ///
  /// In en, this message translates to:
  /// **'Extra large'**
  String get settingsLyricsFontXLarge;

  /// No description provided for @settingsLyricsTranslation.
  ///
  /// In en, this message translates to:
  /// **'Show lyric translations'**
  String get settingsLyricsTranslation;

  /// No description provided for @settingsLyricsTranslationHint.
  ///
  /// In en, this message translates to:
  /// **'Show translations / romanisation under the original lines when present; turn off to show only the original text'**
  String get settingsLyricsTranslationHint;

  /// No description provided for @settingsLyricsDialButton.
  ///
  /// In en, this message translates to:
  /// **'Show track dial button'**
  String get settingsLyricsDialButton;

  /// No description provided for @settingsLyricsDialButtonHint.
  ///
  /// In en, this message translates to:
  /// **'Show the track dial entry in the top-right corner of Now Playing (hidden by default)'**
  String get settingsLyricsDialButtonHint;

  /// No description provided for @settingsLyricsSourceBadge.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics source'**
  String get settingsLyricsSourceBadge;

  /// No description provided for @settingsLyricsSourceBadgeHint.
  ///
  /// In en, this message translates to:
  /// **'Show the source and format at the bottom-left of the lyrics, e.g. “Online · LRC” (hidden by default)'**
  String get settingsLyricsSourceBadgeHint;

  /// No description provided for @settingsLyricsOffsetBar.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics offset bar'**
  String get settingsLyricsOffsetBar;

  /// No description provided for @settingsLyricsOffsetBarHint.
  ///
  /// In en, this message translates to:
  /// **'Show earlier / later / reset buttons at the bottom-right of the lyrics (hidden by default; the More menu still works)'**
  String get settingsLyricsOffsetBarHint;

  /// No description provided for @settingsRubyOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsRubyOff;

  /// No description provided for @settingsRubyPlain.
  ///
  /// In en, this message translates to:
  /// **'Pinyin'**
  String get settingsRubyPlain;

  /// No description provided for @settingsRubyTone.
  ///
  /// In en, this message translates to:
  /// **'With Tones'**
  String get settingsRubyTone;

  /// No description provided for @settingsRubyToneNum.
  ///
  /// In en, this message translates to:
  /// **'Tone Numbers'**
  String get settingsRubyToneNum;

  /// No description provided for @settingsRubyKana.
  ///
  /// In en, this message translates to:
  /// **'Japanese Kana'**
  String get settingsRubyKana;

  /// No description provided for @settingsRubyRomaji.
  ///
  /// In en, this message translates to:
  /// **'Japanese Romaji'**
  String get settingsRubyRomaji;

  /// No description provided for @settingsSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsSystem;

  /// No description provided for @settingsDesktopTrayEnabled.
  ///
  /// In en, this message translates to:
  /// **'Show Tray Icon'**
  String get settingsDesktopTrayEnabled;

  /// No description provided for @settingsDesktopTrayEnabledHint.
  ///
  /// In en, this message translates to:
  /// **'Show Lekis in the Windows notification area with playback controls.'**
  String get settingsDesktopTrayEnabledHint;

  /// No description provided for @settingsDesktopTrayCloseToTray.
  ///
  /// In en, this message translates to:
  /// **'Minimize to Tray on Close'**
  String get settingsDesktopTrayCloseToTray;

  /// No description provided for @settingsDesktopTrayCloseToTrayHint.
  ///
  /// In en, this message translates to:
  /// **'Closing the window hides it while music keeps playing; quit from the tray menu.'**
  String get settingsDesktopTrayCloseToTrayHint;

  /// No description provided for @settingsDesktopTrayNeedsIcon.
  ///
  /// In en, this message translates to:
  /// **'Enable the tray icon first so you can reopen the window after hiding it.'**
  String get settingsDesktopTrayNeedsIcon;

  /// No description provided for @settingsLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get settingsLibrary;

  /// No description provided for @settingsSources.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get settingsSources;

  /// No description provided for @settingsSourcesHint.
  ///
  /// In en, this message translates to:
  /// **'Manage local folders, NAS & media servers'**
  String get settingsSourcesHint;

  /// No description provided for @settingsEnrichReview.
  ///
  /// In en, this message translates to:
  /// **'Metadata Review'**
  String get settingsEnrichReview;

  /// No description provided for @settingsEnrichReviewHint.
  ///
  /// In en, this message translates to:
  /// **'Review auto-matched artwork, lyrics & tags'**
  String get settingsEnrichReviewHint;

  /// No description provided for @settingsLibraryHealth.
  ///
  /// In en, this message translates to:
  /// **'Library Health'**
  String get settingsLibraryHealth;

  /// No description provided for @settingsLibraryHealthHint.
  ///
  /// In en, this message translates to:
  /// **'Find duplicates, missing tags / artwork / lyrics, and unreadable files'**
  String get settingsLibraryHealthHint;

  /// No description provided for @settingsUnifiedAutoMerge.
  ///
  /// In en, this message translates to:
  /// **'Auto-Merge Unified Library'**
  String get settingsUnifiedAutoMerge;

  /// No description provided for @settingsUnifiedAutoMergeHint.
  ///
  /// In en, this message translates to:
  /// **'Automatically merge matching songs across sources after scans and prefer the best source'**
  String get settingsUnifiedAutoMergeHint;

  /// No description provided for @settingsUnifiedMergeNow.
  ///
  /// In en, this message translates to:
  /// **'Merge Duplicate Sources Now'**
  String get settingsUnifiedMergeNow;

  /// No description provided for @settingsUnifiedMergeNowHint.
  ///
  /// In en, this message translates to:
  /// **'Match identical songs across sources by metadata or Chromaprint audio fingerprint'**
  String get settingsUnifiedMergeNowHint;

  /// No description provided for @settingsUnifiedMergeDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Unified Library Merge'**
  String get settingsUnifiedMergeDialogTitle;

  /// No description provided for @settingsUnifiedMergeDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Combine identical songs from different sources into one entry (manually split tracks stay separate).'**
  String get settingsUnifiedMergeDialogBody;

  /// No description provided for @settingsUnifiedMergeQuick.
  ///
  /// In en, this message translates to:
  /// **'Quick Metadata Merge'**
  String get settingsUnifiedMergeQuick;

  /// No description provided for @settingsUnifiedMergeQuickHint.
  ///
  /// In en, this message translates to:
  /// **'Matches by title, artist, duration, and MusicBrainz ID in seconds'**
  String get settingsUnifiedMergeQuickHint;

  /// No description provided for @settingsUnifiedMergeFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Deep Audio Fingerprint Merge'**
  String get settingsUnifiedMergeFingerprint;

  /// No description provided for @settingsUnifiedMergeFingerprintHint.
  ///
  /// In en, this message translates to:
  /// **'Computes Chromaprint acoustic fingerprints to match recordings even with different tags'**
  String get settingsUnifiedMergeFingerprintHint;

  /// No description provided for @settingsUnifiedMergeRunning.
  ///
  /// In en, this message translates to:
  /// **'Scanning and merging…'**
  String get settingsUnifiedMergeRunning;

  /// No description provided for @settingsUnifiedMergeNone.
  ///
  /// In en, this message translates to:
  /// **'No cross-source duplicates found to merge'**
  String get settingsUnifiedMergeNone;

  /// No description provided for @settingsStorageSection.
  ///
  /// In en, this message translates to:
  /// **'Storage & Cache'**
  String get settingsStorageSection;

  /// No description provided for @settingsStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage Management'**
  String get settingsStorage;

  /// No description provided for @settingsStorageHint.
  ///
  /// In en, this message translates to:
  /// **'View space by category, set NAS streaming cache limit, and clear caches'**
  String get settingsStorageHint;

  /// No description provided for @settingsStorageTotalUsed.
  ///
  /// In en, this message translates to:
  /// **'Total Storage Used'**
  String get settingsStorageTotalUsed;

  /// No description provided for @settingsStorageBreakdown.
  ///
  /// In en, this message translates to:
  /// **'Breakdown'**
  String get settingsStorageBreakdown;

  /// No description provided for @settingsStorageStreamCacheSection.
  ///
  /// In en, this message translates to:
  /// **'NAS Streaming Cache'**
  String get settingsStorageStreamCacheSection;

  /// No description provided for @settingsStorageStreamCacheLimit.
  ///
  /// In en, this message translates to:
  /// **'Streaming Cache Limit'**
  String get settingsStorageStreamCacheLimit;

  /// No description provided for @settingsStorageStreamCacheLimitHint.
  ///
  /// In en, this message translates to:
  /// **'Cache remote/NAS tracks as you play and prefer cached copies offline; oldest entries evict automatically'**
  String get settingsStorageStreamCacheLimitHint;

  /// No description provided for @settingsStorageLimitOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsStorageLimitOff;

  /// No description provided for @settingsStorageCategoryArtwork.
  ///
  /// In en, this message translates to:
  /// **'Artwork & Image Cache'**
  String get settingsStorageCategoryArtwork;

  /// No description provided for @settingsStorageCategoryStreamCache.
  ///
  /// In en, this message translates to:
  /// **'Streaming Playback Cache'**
  String get settingsStorageCategoryStreamCache;

  /// No description provided for @settingsStorageCategoryOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline Downloads'**
  String get settingsStorageCategoryOffline;

  /// No description provided for @settingsStorageCategoryOther.
  ///
  /// In en, this message translates to:
  /// **'Other Temporary Cache'**
  String get settingsStorageCategoryOther;

  /// No description provided for @settingsStorageCategoryDatabase.
  ///
  /// In en, this message translates to:
  /// **'Library Database'**
  String get settingsStorageCategoryDatabase;

  /// No description provided for @settingsStorageDatabaseHint.
  ///
  /// In en, this message translates to:
  /// **'Stores library index, playlists, and settings'**
  String get settingsStorageDatabaseHint;

  /// No description provided for @settingsStorageClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get settingsStorageClear;

  /// No description provided for @settingsStorageClearAllCaches.
  ///
  /// In en, this message translates to:
  /// **'Clear All Caches'**
  String get settingsStorageClearAllCaches;

  /// No description provided for @settingsStorageClearAllCachesHint.
  ///
  /// In en, this message translates to:
  /// **'Clears artwork, streaming cache, and temporary files; keeps offline downloads and library'**
  String get settingsStorageClearAllCachesHint;

  /// No description provided for @settingsStorageCleared.
  ///
  /// In en, this message translates to:
  /// **'Freed {size}'**
  String settingsStorageCleared(String size);

  /// No description provided for @settingsStorageConfirmOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear All Offline Downloads?'**
  String get settingsStorageConfirmOfflineTitle;

  /// No description provided for @settingsStorageConfirmOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes all manually downloaded offline audio copies. You can re-download them while online.'**
  String get settingsStorageConfirmOfflineBody;

  /// No description provided for @settingsStorageMemoryCacheHint.
  ///
  /// In en, this message translates to:
  /// **'Includes {mem} in-memory images'**
  String settingsStorageMemoryCacheHint(String mem);

  /// No description provided for @settingsStorageRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh storage usage'**
  String get settingsStorageRefresh;

  /// No description provided for @settingsWriteEnrichSidecarsHint.
  ///
  /// In en, this message translates to:
  /// **'Save cover.jpg, matching .lrc, and .lekis-meta.json (tag overrides, lyrics offset & miss cache) beside files so other devices reuse them. Read-only shares and media servers are skipped'**
  String get settingsWriteEnrichSidecarsHint;

  /// No description provided for @settingsSidecarBackfillDone.
  ///
  /// In en, this message translates to:
  /// **'Enabled · Covers, lyrics & .lekis-meta.json save beside files automatically; existing items exported'**
  String get settingsSidecarBackfillDone;

  /// No description provided for @settingsSidecarBackfillPending.
  ///
  /// In en, this message translates to:
  /// **'Enabled · Existing enrichment will be exported in the background (offline NAS retries next launch)'**
  String get settingsSidecarBackfillPending;

  /// No description provided for @settingsSidecarBackfillNowHint.
  ///
  /// In en, this message translates to:
  /// **'Write already-fetched covers, lyrics, and tag overrides to writable local and NAS folders for other devices'**
  String get settingsSidecarBackfillNowHint;

  /// No description provided for @settingsSidecarBackfillStarted.
  ///
  /// In en, this message translates to:
  /// **'Background sidecar export started; read-only shares are skipped automatically'**
  String get settingsSidecarBackfillStarted;

  /// No description provided for @settingsWriteSharedIndexHint.
  ///
  /// In en, this message translates to:
  /// **'Save parsed tags in .lekis/index/ at the source root so other devices skip re-reading audio files on NAS or external drives'**
  String get settingsWriteSharedIndexHint;

  /// No description provided for @settingsPendingCount.
  ///
  /// In en, this message translates to:
  /// **'{n} pending'**
  String settingsPendingCount(int n);

  /// No description provided for @settingsDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get settingsDownloads;

  /// No description provided for @settingsDownloadsHint.
  ///
  /// In en, this message translates to:
  /// **'Offline cache, download queue & retries'**
  String get settingsDownloadsHint;

  /// No description provided for @settingsPlugins.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get settingsPlugins;

  /// No description provided for @settingsPluginsManage.
  ///
  /// In en, this message translates to:
  /// **'Manage Plugins'**
  String get settingsPluginsManage;

  /// No description provided for @settingsPluginsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No plugins installed'**
  String get settingsPluginsEmpty;

  /// No description provided for @settingsPluginLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load plugins'**
  String get settingsPluginLoadFailed;

  /// No description provided for @settingsScrobbling.
  ///
  /// In en, this message translates to:
  /// **'Scrobbling'**
  String get settingsScrobbling;

  /// No description provided for @settingsScrobbleEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable Scrobbling'**
  String get settingsScrobbleEnable;

  /// No description provided for @settingsScrobbleEnableHint.
  ///
  /// In en, this message translates to:
  /// **'Automatically scrobble after 30s and half or 4 min played; queued offline.'**
  String get settingsScrobbleEnableHint;

  /// No description provided for @settingsScrobbleService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get settingsScrobbleService;

  /// No description provided for @settingsScrobbleAccount.
  ///
  /// In en, this message translates to:
  /// **'Account & Credentials'**
  String get settingsScrobbleAccount;

  /// No description provided for @settingsScrobbleUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get settingsScrobbleUsername;

  /// No description provided for @settingsScrobbleNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Send \"Now Playing\"'**
  String get settingsScrobbleNowPlaying;

  /// No description provided for @settingsScrobbleNowPlayingHint.
  ///
  /// In en, this message translates to:
  /// **'Update your profile with the currently playing track'**
  String get settingsScrobbleNowPlayingHint;

  /// No description provided for @settingsScrobbleSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get settingsScrobbleSave;

  /// No description provided for @settingsScrobbleTest.
  ///
  /// In en, this message translates to:
  /// **'Test Connection'**
  String get settingsScrobbleTest;

  /// No description provided for @settingsScrobbleTesting.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get settingsScrobbleTesting;

  /// No description provided for @settingsScrobbleSaved.
  ///
  /// In en, this message translates to:
  /// **'Scrobbling settings saved'**
  String get settingsScrobbleSaved;

  /// No description provided for @settingsScrobbleTestOk.
  ///
  /// In en, this message translates to:
  /// **'Connection OK'**
  String get settingsScrobbleTestOk;

  /// No description provided for @settingsScrobbleTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Connection failed'**
  String get settingsScrobbleTestFailed;

  /// No description provided for @settingsScrobbleClearSecrets.
  ///
  /// In en, this message translates to:
  /// **'Clear Saved Credentials'**
  String get settingsScrobbleClearSecrets;

  /// No description provided for @settingsScrobbleSecretKept.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep saved value'**
  String get settingsScrobbleSecretKept;

  /// No description provided for @settingsScrobbleNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Missing credentials'**
  String get settingsScrobbleNotConfigured;

  /// No description provided for @settingsScrobbleDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get settingsScrobbleDisabled;

  /// No description provided for @settingsScrobbleReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get settingsScrobbleReady;

  /// No description provided for @settingsScrobbleLastSuccess.
  ///
  /// In en, this message translates to:
  /// **'Last Success'**
  String get settingsScrobbleLastSuccess;

  /// No description provided for @settingsBackup.
  ///
  /// In en, this message translates to:
  /// **'Backup & Restore'**
  String get settingsBackup;

  /// No description provided for @settingsDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get settingsDiagnostics;

  /// No description provided for @settingsDiagnosticLogs.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic Logs'**
  String get settingsDiagnosticLogs;

  /// No description provided for @settingsDiagnosticLogsHint.
  ///
  /// In en, this message translates to:
  /// **'View and copy recent core logs (secrets automatically redacted)'**
  String get settingsDiagnosticLogsHint;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsAppVersion.
  ///
  /// In en, this message translates to:
  /// **'App Version'**
  String get settingsAppVersion;

  /// No description provided for @settingsCoreVersion.
  ///
  /// In en, this message translates to:
  /// **'Core Version'**
  String get settingsCoreVersion;

  /// No description provided for @settingsAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get settingsAuthor;

  /// No description provided for @settingsGithubRepo.
  ///
  /// In en, this message translates to:
  /// **'GitHub Repository'**
  String get settingsGithubRepo;

  /// No description provided for @settingsReportBug.
  ///
  /// In en, this message translates to:
  /// **'Report a Bug'**
  String get settingsReportBug;

  /// No description provided for @settingsReportBugHint.
  ///
  /// In en, this message translates to:
  /// **'Attach diagnostics and open a prefilled GitHub issue'**
  String get settingsReportBugHint;

  /// No description provided for @settingsReportProblem.
  ///
  /// In en, this message translates to:
  /// **'Report a Problem'**
  String get settingsReportProblem;

  /// No description provided for @settingsReportProblemIntro.
  ///
  /// In en, this message translates to:
  /// **'The bundle only contains versions, UI settings and redacted recent logs. Nothing is uploaded automatically; save and inspect it before you decide to submit.'**
  String get settingsReportProblemIntro;

  /// No description provided for @settingsReportProblemDescription.
  ///
  /// In en, this message translates to:
  /// **'What happened? (optional)'**
  String get settingsReportProblemDescription;

  /// No description provided for @settingsReportProblemDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'For example: lyrics do not appear for a track. This text goes into the bundle and the issue.'**
  String get settingsReportProblemDescriptionHint;

  /// No description provided for @settingsReportProblemIncludeDeviceId.
  ///
  /// In en, this message translates to:
  /// **'Include device ID'**
  String get settingsReportProblemIncludeDeviceId;

  /// No description provided for @settingsReportProblemIncludeDeviceIdHint.
  ///
  /// In en, this message translates to:
  /// **'Off by default. The device ID only links reports from the same device.'**
  String get settingsReportProblemIncludeDeviceIdHint;

  /// No description provided for @settingsReportProblemEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Environment included'**
  String get settingsReportProblemEnvironment;

  /// No description provided for @settingsReportProblemSaveBundle.
  ///
  /// In en, this message translates to:
  /// **'Save diagnostics bundle'**
  String get settingsReportProblemSaveBundle;

  /// No description provided for @settingsReportProblemOpenIssue.
  ///
  /// In en, this message translates to:
  /// **'Open a GitHub issue'**
  String get settingsReportProblemOpenIssue;

  /// No description provided for @settingsReportProblemSaveHint.
  ///
  /// In en, this message translates to:
  /// **'Save the zip, then drag it into the GitHub issue attachment box.'**
  String get settingsReportProblemSaveHint;

  /// No description provided for @settingsReportProblemSaved.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics bundle saved'**
  String get settingsReportProblemSaved;

  /// No description provided for @settingsReportProblemSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the diagnostics bundle'**
  String get settingsReportProblemSaveFailed;

  /// No description provided for @settingsReportProblemIssueFallback.
  ///
  /// In en, this message translates to:
  /// **'Could not open the browser; the issue link was copied'**
  String get settingsReportProblemIssueFallback;

  /// No description provided for @settingsReportProblemCopyEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Copy environment'**
  String get settingsReportProblemCopyEnvironment;

  /// No description provided for @settingsReportProblemCopied.
  ///
  /// In en, this message translates to:
  /// **'Environment copied'**
  String get settingsReportProblemCopied;

  /// No description provided for @settingsCheckUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get settingsCheckUpdates;

  /// No description provided for @settingsCheckUpdatesHint.
  ///
  /// In en, this message translates to:
  /// **'Check GitHub Releases for a newer version'**
  String get settingsCheckUpdatesHint;

  /// No description provided for @settingsCheckingUpdates.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates…'**
  String get settingsCheckingUpdates;

  /// No description provided for @settingsUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You are up to date (v{v})'**
  String settingsUpToDate(String v);

  /// No description provided for @settingsUpdateAvailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Available: v{v}'**
  String settingsUpdateAvailableTitle(String v);

  /// No description provided for @settingsUpdateAvailableSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Version v{v} is available — tap to update'**
  String settingsUpdateAvailableSubtitle(String v);

  /// No description provided for @settingsUpdateReadySubtitle.
  ///
  /// In en, this message translates to:
  /// **'v{v} is ready — tap to restart and update'**
  String settingsUpdateReadySubtitle(String v);

  /// No description provided for @settingsDownloadUpdate.
  ///
  /// In en, this message translates to:
  /// **'Download Update'**
  String get settingsDownloadUpdate;

  /// No description provided for @settingsDownloadAndUpdate.
  ///
  /// In en, this message translates to:
  /// **'Download & Update'**
  String get settingsDownloadAndUpdate;

  /// No description provided for @settingsRestartToUpdate.
  ///
  /// In en, this message translates to:
  /// **'Restart to Update'**
  String get settingsRestartToUpdate;

  /// No description provided for @settingsRestartingToUpdate.
  ///
  /// In en, this message translates to:
  /// **'Restarting to apply update…'**
  String get settingsRestartingToUpdate;

  /// No description provided for @settingsUpdateReadyHint.
  ///
  /// In en, this message translates to:
  /// **'Verified and unpacked. Restart Lekis to finish updating.'**
  String get settingsUpdateReadyHint;

  /// No description provided for @settingsVerifyingUpdate.
  ///
  /// In en, this message translates to:
  /// **'Verifying SHA-256…'**
  String get settingsVerifyingUpdate;

  /// No description provided for @settingsExtractingUpdate.
  ///
  /// In en, this message translates to:
  /// **'Extracting update…'**
  String get settingsExtractingUpdate;

  /// No description provided for @settingsDownloadingUpdate.
  ///
  /// In en, this message translates to:
  /// **'Downloading update…'**
  String get settingsDownloadingUpdate;

  /// No description provided for @settingsLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get settingsLater;

  /// No description provided for @settingsIgnoreUpdate.
  ///
  /// In en, this message translates to:
  /// **'Ignore this version'**
  String get settingsIgnoreUpdate;

  /// No description provided for @settingsRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get settingsRetry;

  /// No description provided for @settingsCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsCancel;

  /// No description provided for @settingsViewReleasePage.
  ///
  /// In en, this message translates to:
  /// **'Release Notes'**
  String get settingsViewReleasePage;

  /// No description provided for @settingsUpdateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Update check failed. Please try again later.'**
  String get settingsUpdateCheckFailed;

  /// No description provided for @settingsLicense.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get settingsLicense;

  /// No description provided for @settingsNameOriginTitle.
  ///
  /// In en, this message translates to:
  /// **'Why \"Lekis\"?'**
  String get settingsNameOriginTitle;

  /// No description provided for @settingsNameOriginBody.
  ///
  /// In en, this message translates to:
  /// **'Inspired by Lekismon (レキスモン) and the Rex rabbit — crafted to feel swift, lightweight, and luminous.'**
  String get settingsNameOriginBody;

  /// No description provided for @settingsLinkCopiedFallback.
  ///
  /// In en, this message translates to:
  /// **'Could not open browser; link copied to clipboard'**
  String get settingsLinkCopiedFallback;

  /// No description provided for @settingsDeviceId.
  ///
  /// In en, this message translates to:
  /// **'Device ID'**
  String get settingsDeviceId;

  /// No description provided for @settingsCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get settingsCopy;

  /// No description provided for @settingsCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get settingsCopied;

  /// No description provided for @settingsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get settingsUnavailable;

  /// No description provided for @settingsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save setting'**
  String get settingsSaveFailed;

  /// No description provided for @sourcesTitle.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get sourcesTitle;

  /// No description provided for @sourcesAddSource.
  ///
  /// In en, this message translates to:
  /// **'Add Source'**
  String get sourcesAddSource;

  /// No description provided for @sourcesEditSource.
  ///
  /// In en, this message translates to:
  /// **'Edit Source'**
  String get sourcesEditSource;

  /// No description provided for @sourcesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No Sources Yet'**
  String get sourcesEmptyTitle;

  /// No description provided for @sourcesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add a local folder, NAS share, or media server and Lekis will organize your music automatically.'**
  String get sourcesEmptyBody;

  /// No description provided for @sourcesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load sources'**
  String get sourcesLoadFailed;

  /// No description provided for @sourcesRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get sourcesRetry;

  /// No description provided for @sourcesSelectHint.
  ///
  /// In en, this message translates to:
  /// **'Select a source on the left to inspect, or add a new one.'**
  String get sourcesSelectHint;

  /// No description provided for @sourcesReachable.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get sourcesReachable;

  /// No description provided for @sourcesUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Unreachable'**
  String get sourcesUnreachable;

  /// No description provided for @sourcesReachabilityUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get sourcesReachabilityUnknown;

  /// No description provided for @sourcesDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get sourcesDisabled;

  /// No description provided for @sourcesNeverScanned.
  ///
  /// In en, this message translates to:
  /// **'Never scanned'**
  String get sourcesNeverScanned;

  /// No description provided for @sourcesLastScanOk.
  ///
  /// In en, this message translates to:
  /// **'Scanned {when}'**
  String sourcesLastScanOk(String when);

  /// No description provided for @sourcesLastScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Scan failed {when}: {why}'**
  String sourcesLastScanFailed(String when, String why);

  /// No description provided for @sourcesLastScan.
  ///
  /// In en, this message translates to:
  /// **'Scanned {when}: +{added}, ~{updated}, -{removed}'**
  String sourcesLastScan(String when, int added, int updated, int removed);

  /// No description provided for @sourcesJustNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get sourcesJustNow;

  /// No description provided for @sourcesMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{m}m ago'**
  String sourcesMinutesAgo(int m);

  /// No description provided for @sourcesHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{h}h ago'**
  String sourcesHoursAgo(int h);

  /// No description provided for @sourcesDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{d}d ago'**
  String sourcesDaysAgo(int d);

  /// No description provided for @sourcesScanStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting scan…'**
  String get sourcesScanStarting;

  /// No description provided for @sourcesPhaseWalking.
  ///
  /// In en, this message translates to:
  /// **'Scanning files'**
  String get sourcesPhaseWalking;

  /// No description provided for @sourcesPhaseReadingTags.
  ///
  /// In en, this message translates to:
  /// **'Reading tags'**
  String get sourcesPhaseReadingTags;

  /// No description provided for @sourcesPhaseArtwork.
  ///
  /// In en, this message translates to:
  /// **'Processing artwork'**
  String get sourcesPhaseArtwork;

  /// No description provided for @sourcesPhaseWritingSharedIndex.
  ///
  /// In en, this message translates to:
  /// **'Writing shared index'**
  String get sourcesPhaseWritingSharedIndex;

  /// No description provided for @sourcesRescan.
  ///
  /// In en, this message translates to:
  /// **'Rescan'**
  String get sourcesRescan;

  /// No description provided for @sourcesScanAll.
  ///
  /// In en, this message translates to:
  /// **'Scan All Sources'**
  String get sourcesScanAll;

  /// No description provided for @sourcesNoEnabledSources.
  ///
  /// In en, this message translates to:
  /// **'No enabled sources'**
  String get sourcesNoEnabledSources;

  /// No description provided for @sourcesScanAllStarted.
  ///
  /// In en, this message translates to:
  /// **'Scanning {count} sources'**
  String sourcesScanAllStarted(int count);

  /// No description provided for @sourcesSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync Now'**
  String get sourcesSyncNow;

  /// No description provided for @sourcesSyncDone.
  ///
  /// In en, this message translates to:
  /// **'Sync complete: pushed {pushed}, pulled {pulled}, applied {applied}'**
  String sourcesSyncDone(int pushed, int pulled, int applied);

  /// No description provided for @sourcesScanStarted.
  ///
  /// In en, this message translates to:
  /// **'Scan started'**
  String get sourcesScanStarted;

  /// No description provided for @sourcesDetailKind.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get sourcesDetailKind;

  /// No description provided for @sourcesDetailAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get sourcesDetailAddress;

  /// No description provided for @sourcesDetailPath.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get sourcesDetailPath;

  /// No description provided for @sourcesDetailStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get sourcesDetailStatus;

  /// No description provided for @sourcesDetailLastScan.
  ///
  /// In en, this message translates to:
  /// **'Last Scan'**
  String get sourcesDetailLastScan;

  /// No description provided for @sourcesDetailCredential.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get sourcesDetailCredential;

  /// No description provided for @sourcesDetailUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get sourcesDetailUsername;

  /// No description provided for @sourcesCredentialSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get sourcesCredentialSaved;

  /// No description provided for @sourcesCredentialNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get sourcesCredentialNotSet;

  /// No description provided for @sourcesCredentialGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest (no password)'**
  String get sourcesCredentialGuest;

  /// No description provided for @sourcesCredentialAnonymous.
  ///
  /// In en, this message translates to:
  /// **'Anonymous (no password)'**
  String get sourcesCredentialAnonymous;

  /// No description provided for @sourcesTestConnection.
  ///
  /// In en, this message translates to:
  /// **'Test Connection'**
  String get sourcesTestConnection;

  /// No description provided for @sourcesTesting.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get sourcesTesting;

  /// No description provided for @sourcesTestSuccess.
  ///
  /// In en, this message translates to:
  /// **'Connection succeeded'**
  String get sourcesTestSuccess;

  /// No description provided for @sourcesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get sourcesEdit;

  /// No description provided for @sourcesDeleteSource.
  ///
  /// In en, this message translates to:
  /// **'Delete Source'**
  String get sourcesDeleteSource;

  /// No description provided for @sourcesDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this source?'**
  String get sourcesDeleteTitle;

  /// No description provided for @sourcesDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\", its indexed tracks, and saved credentials will be removed. This cannot be undone.'**
  String sourcesDeleteBody(String name);

  /// No description provided for @sourcesDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get sourcesDelete;

  /// No description provided for @sourcesDeleted.
  ///
  /// In en, this message translates to:
  /// **'Source deleted'**
  String get sourcesDeleted;

  /// No description provided for @sourcesDeletedCredentialLeft.
  ///
  /// In en, this message translates to:
  /// **'Source deleted, but credentials could not be cleared'**
  String get sourcesDeletedCredentialLeft;

  /// No description provided for @sourcesKindLocal.
  ///
  /// In en, this message translates to:
  /// **'Local Folder'**
  String get sourcesKindLocal;

  /// No description provided for @sourcesKindSmb.
  ///
  /// In en, this message translates to:
  /// **'SMB Share'**
  String get sourcesKindSmb;

  /// No description provided for @sourcesKindRadio.
  ///
  /// In en, this message translates to:
  /// **'Internet Radio'**
  String get sourcesKindRadio;

  /// No description provided for @sourcesKindPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plugin'**
  String get sourcesKindPlugin;

  /// No description provided for @sourcesKindLocalHint.
  ///
  /// In en, this message translates to:
  /// **'A music folder on this device'**
  String get sourcesKindLocalHint;

  /// No description provided for @sourcesKindSmbHint.
  ///
  /// In en, this message translates to:
  /// **'Windows shares, Synology / QNAP NAS'**
  String get sourcesKindSmbHint;

  /// No description provided for @sourcesKindWebDavHint.
  ///
  /// In en, this message translates to:
  /// **'NAS, cloud drive, or any WebDAV server'**
  String get sourcesKindWebDavHint;

  /// No description provided for @sourcesKindOpenSubsonicHint.
  ///
  /// In en, this message translates to:
  /// **'Navidrome, Gonic, Airsonic, etc.'**
  String get sourcesKindOpenSubsonicHint;

  /// No description provided for @sourcesKindJellyfinHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to Jellyfin with an API key'**
  String get sourcesKindJellyfinHint;

  /// No description provided for @sourcesKindPlexHint.
  ///
  /// In en, this message translates to:
  /// **'Connect with a Plex Token'**
  String get sourcesKindPlexHint;

  /// No description provided for @sourcesKindNfsHint.
  ///
  /// In en, this message translates to:
  /// **'Linux NAS, Synology / TrueNAS NFS exports'**
  String get sourcesKindNfsHint;

  /// No description provided for @sourcesKindSftpHint.
  ///
  /// In en, this message translates to:
  /// **'Access folders over SSH'**
  String get sourcesKindSftpHint;

  /// No description provided for @sourcesChooseKind.
  ///
  /// In en, this message translates to:
  /// **'Where is your music?'**
  String get sourcesChooseKind;

  /// No description provided for @sourcesChooseKindBody.
  ///
  /// In en, this message translates to:
  /// **'Start with a local folder on this device, or connect a NAS / media server anytime.'**
  String get sourcesChooseKindBody;

  /// No description provided for @sourcesRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get sourcesRecommended;

  /// No description provided for @sourcesKindLocalFeaturedHint.
  ///
  /// In en, this message translates to:
  /// **'Pick a folder and Lekis will scan all subfolders'**
  String get sourcesKindLocalFeaturedHint;

  /// No description provided for @sourcesGroupThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This Device'**
  String get sourcesGroupThisDevice;

  /// No description provided for @sourcesGroupNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network Libraries'**
  String get sourcesGroupNetwork;

  /// No description provided for @sourcesGroupNetworkBody.
  ///
  /// In en, this message translates to:
  /// **'Home NAS, computer shares, or Navidrome / Jellyfin / Plex servers.'**
  String get sourcesGroupNetworkBody;

  /// No description provided for @sourcesGroupNetworkShare.
  ///
  /// In en, this message translates to:
  /// **'Network Shares'**
  String get sourcesGroupNetworkShare;

  /// No description provided for @sourcesGroupMediaServer.
  ///
  /// In en, this message translates to:
  /// **'Media Servers'**
  String get sourcesGroupMediaServer;

  /// No description provided for @sourcesLocalFormBody.
  ///
  /// In en, this message translates to:
  /// **'Pick a music folder and Lekis will scan and organize all subfolders.'**
  String get sourcesLocalFormBody;

  /// No description provided for @sourcesAddAndScan.
  ///
  /// In en, this message translates to:
  /// **'Add & Scan'**
  String get sourcesAddAndScan;

  /// No description provided for @sourcesAdding.
  ///
  /// In en, this message translates to:
  /// **'Adding…'**
  String get sourcesAdding;

  /// No description provided for @sourcesMoreOptions.
  ///
  /// In en, this message translates to:
  /// **'More Options'**
  String get sourcesMoreOptions;

  /// No description provided for @sourcesMoreOptionsHint.
  ///
  /// In en, this message translates to:
  /// **'Alternate addresses and optional settings'**
  String get sourcesMoreOptionsHint;

  /// No description provided for @sourcesFieldAlternates.
  ///
  /// In en, this message translates to:
  /// **'Alternate Addresses (Optional)'**
  String get sourcesFieldAlternates;

  /// No description provided for @sourcesFieldAlternatesHint.
  ///
  /// In en, this message translates to:
  /// **'One per line, e.g. Tailscale or public URL'**
  String get sourcesFieldAlternatesHint;

  /// No description provided for @sourcesFieldAlternatesHelper.
  ///
  /// In en, this message translates to:
  /// **'Tried in order if the primary address fails'**
  String get sourcesFieldAlternatesHelper;

  /// No description provided for @sourcesDetailAlternate.
  ///
  /// In en, this message translates to:
  /// **'Alternate Addresses'**
  String get sourcesDetailAlternate;

  /// No description provided for @sourcesDiscoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Discover on Your Network'**
  String get sourcesDiscoveryTitle;

  /// No description provided for @sourcesDiscoveryBody.
  ///
  /// In en, this message translates to:
  /// **'Search for SMB, WebDAV, and DLNA servers on your LAN.'**
  String get sourcesDiscoveryBody;

  /// No description provided for @sourcesDiscoveryNothingYet.
  ///
  /// In en, this message translates to:
  /// **'No devices discovered yet. You can also add manually below.'**
  String get sourcesDiscoveryNothingYet;

  /// No description provided for @sourcesScanLan.
  ///
  /// In en, this message translates to:
  /// **'Scan LAN'**
  String get sourcesScanLan;

  /// No description provided for @sourcesScanningLan.
  ///
  /// In en, this message translates to:
  /// **'Scanning…'**
  String get sourcesScanningLan;

  /// No description provided for @sourcesScanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan Again'**
  String get sourcesScanAgain;

  /// No description provided for @sourcesDiscoveryScanningBody.
  ///
  /// In en, this message translates to:
  /// **'Searching mDNS, WS-Discovery & DLNA…'**
  String get sourcesDiscoveryScanningBody;

  /// No description provided for @sourcesDiscoveryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No devices found. Ensure your NAS is on the same network or enter details manually.'**
  String get sourcesDiscoveryEmpty;

  /// No description provided for @sourcesDiscoveryError.
  ///
  /// In en, this message translates to:
  /// **'Scan failed'**
  String get sourcesDiscoveryError;

  /// No description provided for @sourcesDiscoveryDlnaNote.
  ///
  /// In en, this message translates to:
  /// **'DLNA server, may also offer SMB shares'**
  String get sourcesDiscoveryDlnaNote;

  /// No description provided for @sourcesDiscoveryPickHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a device to prefill its address'**
  String get sourcesDiscoveryPickHint;

  /// No description provided for @sourcesBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get sourcesBack;

  /// No description provided for @sourcesCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get sourcesCancel;

  /// No description provided for @sourcesTestAndSave.
  ///
  /// In en, this message translates to:
  /// **'Connect & Save'**
  String get sourcesTestAndSave;

  /// No description provided for @sourcesSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save Changes'**
  String get sourcesSaveChanges;

  /// No description provided for @sourcesSaving.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get sourcesSaving;

  /// No description provided for @sourcesSavingChanges.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get sourcesSavingChanges;

  /// No description provided for @sourcesSaved.
  ///
  /// In en, this message translates to:
  /// **'Added — scanning now'**
  String get sourcesSaved;

  /// No description provided for @sourcesSavedChanges.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get sourcesSavedChanges;

  /// No description provided for @sourcesSavedButScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Source saved, but initial scan failed to start'**
  String get sourcesSavedButScanFailed;

  /// No description provided for @sourcesFieldName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get sourcesFieldName;

  /// No description provided for @sourcesFieldNameHint.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to auto-name'**
  String get sourcesFieldNameHint;

  /// No description provided for @sourcesFieldHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get sourcesFieldHost;

  /// No description provided for @sourcesFieldHostHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 192.168.1.10 or nas.local'**
  String get sourcesFieldHostHint;

  /// No description provided for @sourcesFieldShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get sourcesFieldShare;

  /// No description provided for @sourcesFieldShareHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. music'**
  String get sourcesFieldShareHint;

  /// No description provided for @sourcesFieldPath.
  ///
  /// In en, this message translates to:
  /// **'Subfolder (Optional)'**
  String get sourcesFieldPath;

  /// No description provided for @sourcesFieldPathHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. FLAC/Classical'**
  String get sourcesFieldPathHint;

  /// No description provided for @sourcesFieldExport.
  ///
  /// In en, this message translates to:
  /// **'Export Path'**
  String get sourcesFieldExport;

  /// No description provided for @sourcesFieldExportHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. /volume1/music'**
  String get sourcesFieldExportHint;

  /// No description provided for @sourcesFieldNfsHostHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 192.168.1.10 (NFSv3 required)'**
  String get sourcesFieldNfsHostHint;

  /// No description provided for @sourcesNfsNotice.
  ///
  /// In en, this message translates to:
  /// **'NFS connects anonymously; allow this device IP in your NAS NFS rules.'**
  String get sourcesNfsNotice;

  /// No description provided for @sourcesFieldPort.
  ///
  /// In en, this message translates to:
  /// **'Port (Optional)'**
  String get sourcesFieldPort;

  /// No description provided for @sourcesFieldSftpPath.
  ///
  /// In en, this message translates to:
  /// **'Folder (Optional)'**
  String get sourcesFieldSftpPath;

  /// No description provided for @sourcesFieldSftpPathHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. volume1/music, blank for root'**
  String get sourcesFieldSftpPathHint;

  /// No description provided for @sourcesAuthPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get sourcesAuthPassword;

  /// No description provided for @sourcesAuthKey.
  ///
  /// In en, this message translates to:
  /// **'Private Key'**
  String get sourcesAuthKey;

  /// No description provided for @sourcesFieldPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private Key'**
  String get sourcesFieldPrivateKey;

  /// No description provided for @sourcesFieldPrivateKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Paste full OpenSSH private key (Ed25519 / ECDSA)'**
  String get sourcesFieldPrivateKeyHint;

  /// No description provided for @sourcesFieldKeyPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Key Passphrase (Optional)'**
  String get sourcesFieldKeyPassphrase;

  /// No description provided for @sourcesNewPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'New Private Key'**
  String get sourcesNewPrivateKey;

  /// No description provided for @sourcesKeySavedNotice.
  ///
  /// In en, this message translates to:
  /// **'Private key is saved. Click \"Replace Key\" to update.'**
  String get sourcesKeySavedNotice;

  /// No description provided for @sourcesReplaceKey.
  ///
  /// In en, this message translates to:
  /// **'Replace Key'**
  String get sourcesReplaceKey;

  /// No description provided for @sourcesKeepKey.
  ///
  /// In en, this message translates to:
  /// **'Keep Saved Key'**
  String get sourcesKeepKey;

  /// No description provided for @sourcesListShares.
  ///
  /// In en, this message translates to:
  /// **'List Shares'**
  String get sourcesListShares;

  /// No description provided for @sourcesListExports.
  ///
  /// In en, this message translates to:
  /// **'List Exports'**
  String get sourcesListExports;

  /// No description provided for @sourcesListingShares.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get sourcesListingShares;

  /// No description provided for @sourcesSharesHint.
  ///
  /// In en, this message translates to:
  /// **'Enter host & credentials (or Guest), then tap \"List Shares\" to pick.'**
  String get sourcesSharesHint;

  /// No description provided for @sourcesExportsHint.
  ///
  /// In en, this message translates to:
  /// **'Enter host, then tap \"List Exports\" to pick.'**
  String get sourcesExportsHint;

  /// No description provided for @sourcesNoShares.
  ///
  /// In en, this message translates to:
  /// **'No shares returned; enter manually.'**
  String get sourcesNoShares;

  /// No description provided for @sourcesSharesFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to list shares'**
  String get sourcesSharesFailed;

  /// No description provided for @sourcesBrowseFolders.
  ///
  /// In en, this message translates to:
  /// **'Browse Folders'**
  String get sourcesBrowseFolders;

  /// No description provided for @sourcesBrowseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose Folder'**
  String get sourcesBrowseTitle;

  /// No description provided for @sourcesBrowseRoot.
  ///
  /// In en, this message translates to:
  /// **'Root'**
  String get sourcesBrowseRoot;

  /// No description provided for @sourcesBrowseUp.
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get sourcesBrowseUp;

  /// No description provided for @sourcesBrowseEmpty.
  ///
  /// In en, this message translates to:
  /// **'No subfolders here'**
  String get sourcesBrowseEmpty;

  /// No description provided for @sourcesBrowseFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read folder'**
  String get sourcesBrowseFailed;

  /// No description provided for @sourcesBrowseUseThis.
  ///
  /// In en, this message translates to:
  /// **'Use This Folder'**
  String get sourcesBrowseUseThis;

  /// No description provided for @sourcesBrowseNeedsHost.
  ///
  /// In en, this message translates to:
  /// **'Enter host first'**
  String get sourcesBrowseNeedsHost;

  /// No description provided for @sourcesBrowseNeedsShare.
  ///
  /// In en, this message translates to:
  /// **'Select a share first'**
  String get sourcesBrowseNeedsShare;

  /// No description provided for @sourcesBrowseNeedsExport.
  ///
  /// In en, this message translates to:
  /// **'Enter export path first'**
  String get sourcesBrowseNeedsExport;

  /// No description provided for @sourcesBrowseNeedsUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter URL first'**
  String get sourcesBrowseNeedsUrl;

  /// No description provided for @sourcesFieldUrl.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get sourcesFieldUrl;

  /// No description provided for @sourcesFieldWebDavUrlHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. https://nas.local:5006/music'**
  String get sourcesFieldWebDavUrlHint;

  /// No description provided for @sourcesFieldServerUrlHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. http://192.168.1.10:4533'**
  String get sourcesFieldServerUrlHint;

  /// No description provided for @sourcesFieldUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get sourcesFieldUsername;

  /// No description provided for @sourcesFieldPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get sourcesFieldPassword;

  /// No description provided for @sourcesFieldApiKey.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get sourcesFieldApiKey;

  /// No description provided for @sourcesFieldApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Create in Jellyfin Dashboard → API Keys'**
  String get sourcesFieldApiKeyHint;

  /// No description provided for @sourcesFieldPlexTokenHint.
  ///
  /// In en, this message translates to:
  /// **'Found in Plex Web → Get Info → View XML'**
  String get sourcesFieldPlexTokenHint;

  /// No description provided for @sourcesGuest.
  ///
  /// In en, this message translates to:
  /// **'Connect as Guest'**
  String get sourcesGuest;

  /// No description provided for @sourcesGuestHint.
  ///
  /// In en, this message translates to:
  /// **'Enable if the share requires no login'**
  String get sourcesGuestHint;

  /// No description provided for @sourcesShowPassword.
  ///
  /// In en, this message translates to:
  /// **'Show Password'**
  String get sourcesShowPassword;

  /// No description provided for @sourcesHidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide Password'**
  String get sourcesHidePassword;

  /// No description provided for @sourcesCredentialNotice.
  ///
  /// In en, this message translates to:
  /// **'Credentials are stored securely in the core, never in UI files.'**
  String get sourcesCredentialNotice;

  /// No description provided for @sourcesCredentialSavedNotice.
  ///
  /// In en, this message translates to:
  /// **'Password is saved. Click \"Replace Password\" to change it.'**
  String get sourcesCredentialSavedNotice;

  /// No description provided for @sourcesReplacePassword.
  ///
  /// In en, this message translates to:
  /// **'Replace Password'**
  String get sourcesReplacePassword;

  /// No description provided for @sourcesKeepPassword.
  ///
  /// In en, this message translates to:
  /// **'Keep Saved Password'**
  String get sourcesKeepPassword;

  /// No description provided for @sourcesNewPassword.
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get sourcesNewPassword;

  /// No description provided for @sourcesErrHostRequired.
  ///
  /// In en, this message translates to:
  /// **'Host is required'**
  String get sourcesErrHostRequired;

  /// No description provided for @sourcesErrHostInvalid.
  ///
  /// In en, this message translates to:
  /// **'Host cannot contain spaces or slashes'**
  String get sourcesErrHostInvalid;

  /// No description provided for @sourcesErrShareRequired.
  ///
  /// In en, this message translates to:
  /// **'Share name is required'**
  String get sourcesErrShareRequired;

  /// No description provided for @sourcesErrExportRequired.
  ///
  /// In en, this message translates to:
  /// **'Export path is required'**
  String get sourcesErrExportRequired;

  /// No description provided for @sourcesErrPortInvalid.
  ///
  /// In en, this message translates to:
  /// **'Port must be between 1 and 65535'**
  String get sourcesErrPortInvalid;

  /// No description provided for @sourcesErrPrivateKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'Private key is required'**
  String get sourcesErrPrivateKeyRequired;

  /// No description provided for @sourcesErrPrivateKeyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Does not look like a private key (missing PRIVATE KEY)'**
  String get sourcesErrPrivateKeyInvalid;

  /// No description provided for @sourcesErrUrlRequired.
  ///
  /// In en, this message translates to:
  /// **'URL is required'**
  String get sourcesErrUrlRequired;

  /// No description provided for @sourcesErrUrlInvalid.
  ///
  /// In en, this message translates to:
  /// **'URL must start with http:// or https://'**
  String get sourcesErrUrlInvalid;

  /// No description provided for @sourcesErrUsernameRequired.
  ///
  /// In en, this message translates to:
  /// **'Username is required'**
  String get sourcesErrUsernameRequired;

  /// No description provided for @sourcesErrPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Password is required'**
  String get sourcesErrPasswordRequired;

  /// No description provided for @sourcesErrApiKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'API key is required'**
  String get sourcesErrApiKeyRequired;

  /// No description provided for @sourcesErrTokenRequired.
  ///
  /// In en, this message translates to:
  /// **'Token is required'**
  String get sourcesErrTokenRequired;

  /// No description provided for @sourcesErrPathInvalid.
  ///
  /// In en, this message translates to:
  /// **'Path cannot contain ..'**
  String get sourcesErrPathInvalid;

  /// No description provided for @sourcesPickFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose Folder'**
  String get sourcesPickFolder;

  /// No description provided for @sourcesPickingFolder.
  ///
  /// In en, this message translates to:
  /// **'Opening folder picker…'**
  String get sourcesPickingFolder;

  /// No description provided for @sourcesFolderPickFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open folder picker'**
  String get sourcesFolderPickFailed;

  /// No description provided for @sourcesAudioPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Audio permission is required to read local music. Enable it in System Settings.'**
  String get sourcesAudioPermissionDenied;

  /// No description provided for @sourcesAndroidContentUri.
  ///
  /// In en, this message translates to:
  /// **'Please choose a standard folder under Internal Storage (such as Music).'**
  String get sourcesAndroidContentUri;

  /// No description provided for @sourcesAndroidPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Permission Needed'**
  String get sourcesAndroidPermissionTitle;

  /// No description provided for @sourcesAndroidPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Allow Music & Audio permission in System Settings → Apps → Lekis → Permissions, then rescan.'**
  String get sourcesAndroidPermissionBody;

  /// No description provided for @sourcesOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get sourcesOk;

  /// No description provided for @sourcesErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'Resource not found; check address or path'**
  String get sourcesErrNotFound;

  /// No description provided for @sourcesErrInvalidArgument.
  ///
  /// In en, this message translates to:
  /// **'Invalid input; please review and try again'**
  String get sourcesErrInvalidArgument;

  /// No description provided for @sourcesErrUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Unsupported source type'**
  String get sourcesErrUnsupported;

  /// No description provided for @sourcesErrNotImplemented.
  ///
  /// In en, this message translates to:
  /// **'Not implemented yet'**
  String get sourcesErrNotImplemented;

  /// No description provided for @sourcesErrIo.
  ///
  /// In en, this message translates to:
  /// **'File I/O error'**
  String get sourcesErrIo;

  /// No description provided for @sourcesErrNetwork.
  ///
  /// In en, this message translates to:
  /// **'Connection failed; check host, port, and network'**
  String get sourcesErrNetwork;

  /// No description provided for @sourcesErrAuth.
  ///
  /// In en, this message translates to:
  /// **'Invalid username, password, or key'**
  String get sourcesErrAuth;

  /// No description provided for @sourcesErrDatabase.
  ///
  /// In en, this message translates to:
  /// **'Database error; please restart Lekis'**
  String get sourcesErrDatabase;

  /// No description provided for @sourcesErrDecode.
  ///
  /// In en, this message translates to:
  /// **'Unrecognized response from server'**
  String get sourcesErrDecode;

  /// No description provided for @sourcesErrPlugin.
  ///
  /// In en, this message translates to:
  /// **'Plugin error'**
  String get sourcesErrPlugin;

  /// No description provided for @sourcesErrPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Permission denied'**
  String get sourcesErrPermissionDenied;

  /// No description provided for @sourcesErrCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get sourcesErrCancelled;

  /// No description provided for @sourcesErrRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Rate limited; try again later'**
  String get sourcesErrRateLimited;

  /// No description provided for @sourcesErrInternal.
  ///
  /// In en, this message translates to:
  /// **'Unexpected internal error'**
  String get sourcesErrInternal;

  /// No description provided for @sourcesErrUnknown.
  ///
  /// In en, this message translates to:
  /// **'Operation failed'**
  String get sourcesErrUnknown;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.countryCode) {
          case 'TW':
            return AppLocalizationsZhTw();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
