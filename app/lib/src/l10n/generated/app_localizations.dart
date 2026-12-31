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
  /// **'Save Metadata to Source Folders'**
  String get settingsWriteEnrichSidecars;

  /// Action tile to export already-fetched covers and lyrics to source folders.
  ///
  /// In en, this message translates to:
  /// **'Export Existing Metadata Now'**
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
  /// **'Sync liked tracks, playlists & history via NAS or shared folder'**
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
  /// **'Add a shared folder in Sources first, then select it here'**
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
  /// **'Liked tracks, 1–5 star ratings, playlists, play counts, lyrics offsets & custom tags; audio files and local settings stay per-device.'**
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
  /// **'Starts with http:// or https://, or paste M3U/PLS playlist text'**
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
  /// **'Public API mirrors rotate automatically if blocked'**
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
  /// **'The package must contain plugin.json at its root or inside a single top-level folder'**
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
  /// **'Plugins add extra lyrics, artwork, or source providers'**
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
  /// **'Folder'**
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
  /// **'You can also drop plugin folders or .zip files here for next launch'**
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
  /// **'Podcasts'**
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
  /// **'Tap a device to transfer playback, or tap Remote to control it without transferring'**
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
  /// **'Queue'**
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
  /// **'Open Lekis on another device on the same LAN to build a stereo or surround group'**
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
  /// **'A UTF-8 .xspf (XML) file that keeps artist/title for importing into other players'**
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
  /// **'Pull playlists from your media server and link them for two-way sync'**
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
  /// **'Creates \"{name}\" on the selected server and links it for two-way sync (tracks from that server only)'**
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
  /// **'Bypasses the system mixer to send original sample rate and bit depth directly to your USB DAC (Android 14+ native or direct USB Audio). Player volume, ReplayGain, EQ, crossfade, and gapless playback are disabled while active.'**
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
  /// **'Player volume, ReplayGain, EQ, and crossfade are disabled; gapless playback is unavailable'**
  String get settingsUsbBypassedNote;

  /// No description provided for @settingsUsbMixerDefaultNote.
  ///
  /// In en, this message translates to:
  /// **'Locked to the track sample rate with player volume, ReplayGain, EQ, and crossfade disabled. Because this device did not advertise passthrough, system volume may still apply.'**
  String get settingsUsbMixerDefaultNote;

  /// No description provided for @settingsUsbResampledNote.
  ///
  /// In en, this message translates to:
  /// **'Track sample rate isn\'t supported directly; locked to an integer multiple with resampling. Volume and EQ still apply.'**
  String get settingsUsbResampledNote;

  /// No description provided for @settingsUsbRateLockedNote.
  ///
  /// In en, this message translates to:
  /// **'Locked to a supported device sample rate via the system mixer. Volume and EQ still apply.'**
  String get settingsUsbRateLockedNote;

  /// No description provided for @settingsUsbRateLockReadyNote.
  ///
  /// In en, this message translates to:
  /// **'This device did not advertise a bit-perfect mixer; playback still locks the DAC to the track rate or an integer multiple.'**
  String get settingsUsbRateLockReadyNote;

  /// No description provided for @settingsUsbPermissionNote.
  ///
  /// In en, this message translates to:
  /// **'Grant USB access in the system prompt for direct output (uses your DAC\'s hardware volume; toggle off and on to re-prompt). Rate-locked system output is used until granted.'**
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
  /// **'Show \"Watch video\" in track menus. The official Video Playback plugin is on by default; turn it off to hide the entry.'**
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
  /// **'Normalize loudness using ReplayGain tags: Track levels every track, Album preserves dynamics'**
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
  /// **'Automatically pause playback when time is up (this device only)'**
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
  /// **'Switch interface language immediately'**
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
  /// **'Choose the Now Playing visual: classic cover, cassette, Walkman deck, or portable CD player'**
  String get settingsNowPlayingStyleHint;

  /// No description provided for @settingsNowPlayingCover.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get settingsNowPlayingCover;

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
  /// **'Liquid Glass adds translucent highlights and spring motion; Flat is crisp and lighter'**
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
  /// **'Show translations / romanization under the original lines when present; turn off to show only the original text'**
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
  /// **'Show the source and format at the bottom-left of the lyrics, e.g. \"Online · LRC\" (hidden by default)'**
  String get settingsLyricsSourceBadgeHint;

  /// No description provided for @settingsLyricsSingButton.
  ///
  /// In en, this message translates to:
  /// **'Show Sing button'**
  String get settingsLyricsSingButton;

  /// No description provided for @settingsLyricsSingButtonHint.
  ///
  /// In en, this message translates to:
  /// **'Show the vocal reduction shortcut at the bottom-right of the lyrics (hidden by default; still available in Playback Tools)'**
  String get settingsLyricsSingButtonHint;

  /// No description provided for @settingsLyricsShareButton.
  ///
  /// In en, this message translates to:
  /// **'Show share lyrics button'**
  String get settingsLyricsShareButton;

  /// No description provided for @settingsLyricsShareButtonHint.
  ///
  /// In en, this message translates to:
  /// **'Show the share lyrics card shortcut at the bottom-right of the lyrics (hidden by default; still available in the More menu)'**
  String get settingsLyricsShareButtonHint;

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
  /// **'Show Lekis in the Windows notification area with playback controls'**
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
  /// **'Combine identical tracks from different sources into one entry (manually split tracks stay separate).'**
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
  /// **'Save cover.jpg, matching .lrc, and .lekis-meta.json (custom tags, lyrics offset & miss cache) beside files for other devices; read-only shares and media servers are skipped'**
  String get settingsWriteEnrichSidecarsHint;

  /// No description provided for @settingsSidecarBackfillDone.
  ///
  /// In en, this message translates to:
  /// **'Enabled · Artwork, lyrics & .lekis-meta.json save beside files automatically; existing items exported'**
  String get settingsSidecarBackfillDone;

  /// No description provided for @settingsSidecarBackfillPending.
  ///
  /// In en, this message translates to:
  /// **'Enabled · Existing metadata will be exported in the background (offline NAS retries next launch)'**
  String get settingsSidecarBackfillPending;

  /// No description provided for @settingsSidecarBackfillNowHint.
  ///
  /// In en, this message translates to:
  /// **'Write fetched artwork, lyrics, and custom tags to writable local and NAS folders for other devices'**
  String get settingsSidecarBackfillNowHint;

  /// No description provided for @settingsSidecarBackfillStarted.
  ///
  /// In en, this message translates to:
  /// **'Background metadata export started; read-only shares are skipped automatically'**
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
  /// **'Save the zip, then drag it into the GitHub issue attachment box'**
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
  /// **'Inspired by Lekismon (レキスモン) and the Rex rabbit — built to feel swift, lightweight, and clear.'**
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
  /// **'Select a source on the left to inspect, or add a new one'**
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
  /// **'Sync State'**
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

  /// No description provided for @sourcesKindEmbyHint.
  ///
  /// In en, this message translates to:
  /// **'Connect to Emby with an API key'**
  String get sourcesKindEmbyHint;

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
  /// **'Home NAS, computer shares, or Navidrome / Jellyfin / Emby / Plex servers.'**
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
  /// **'Enter host & credentials (or Guest), then tap \"List Shares\" to pick'**
  String get sourcesSharesHint;

  /// No description provided for @sourcesExportsHint.
  ///
  /// In en, this message translates to:
  /// **'Enter host, then tap \"List Exports\" to pick'**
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

  /// No description provided for @sourcesFieldEmbyUrlHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. http://192.168.1.10:8096 or .../emby'**
  String get sourcesFieldEmbyUrlHint;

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

  /// No description provided for @sourcesFieldEmbyApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Create in Emby Dashboard → API Keys'**
  String get sourcesFieldEmbyApiKeyHint;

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
  /// **'Enable if the share requires no sign-in'**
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
  /// **'Canceled'**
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

  /// No description provided for @appFailedToStartLekis.
  ///
  /// In en, this message translates to:
  /// **'Failed to start Lekis'**
  String get appFailedToStartLekis;

  /// No description provided for @appLekisMusic.
  ///
  /// In en, this message translates to:
  /// **'Lekis Music'**
  String get appLekisMusic;

  /// No description provided for @carModeExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get carModeExit;

  /// No description provided for @carModeLekisCarMode.
  ///
  /// In en, this message translates to:
  /// **'Lekis Car Mode'**
  String get carModeLekisCarMode;

  /// No description provided for @carModeLiked.
  ///
  /// In en, this message translates to:
  /// **'Liked'**
  String get carModeLiked;

  /// No description provided for @carModeNoPlaylists.
  ///
  /// In en, this message translates to:
  /// **'No playlists'**
  String get carModeNoPlaylists;

  /// No description provided for @carModeNoTracks.
  ///
  /// In en, this message translates to:
  /// **'No tracks'**
  String get carModeNoTracks;

  /// No description provided for @carModeQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get carModeQueue;

  /// No description provided for @carModeRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get carModeRefresh;

  /// No description provided for @cmdPaletteArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get cmdPaletteArtist;

  /// No description provided for @cmdPaletteCarHeadUnitMode.
  ///
  /// In en, this message translates to:
  /// **'Car Head-Unit Mode'**
  String get cmdPaletteCarHeadUnitMode;

  /// No description provided for @cmdPaletteClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get cmdPaletteClear;

  /// No description provided for @cmdPaletteCountdownWithSmoothVolumeFade.
  ///
  /// In en, this message translates to:
  /// **'Countdown with smooth volume fade-out'**
  String get cmdPaletteCountdownWithSmoothVolumeFade;

  /// No description provided for @cmdPaletteCustomSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Custom Sleep Timer…'**
  String get cmdPaletteCustomSleepTimer;

  /// No description provided for @cmdPaletteFullscreenStageMode.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen Stage Mode'**
  String get cmdPaletteFullscreenStageMode;

  /// No description provided for @cmdPaletteKeyboardShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcuts'**
  String get cmdPaletteKeyboardShortcuts;

  /// No description provided for @cmdPaletteMuteAudio.
  ///
  /// In en, this message translates to:
  /// **'Mute audio'**
  String get cmdPaletteMuteAudio;

  /// No description provided for @cmdPaletteNextTrack.
  ///
  /// In en, this message translates to:
  /// **'Next track'**
  String get cmdPaletteNextTrack;

  /// No description provided for @cmdPaletteNoMatchingTracksOrCommands.
  ///
  /// In en, this message translates to:
  /// **'No matching tracks or commands'**
  String get cmdPaletteNoMatchingTracksOrCommands;

  /// No description provided for @cmdPaletteOpenEqualizerEq.
  ///
  /// In en, this message translates to:
  /// **'Open Equalizer (EQ)'**
  String get cmdPaletteOpenEqualizerEq;

  /// No description provided for @cmdPalettePausePlayback.
  ///
  /// In en, this message translates to:
  /// **'Pause playback'**
  String get cmdPalettePausePlayback;

  /// No description provided for @cmdPalettePreviousTrack.
  ///
  /// In en, this message translates to:
  /// **'Previous track'**
  String get cmdPalettePreviousTrack;

  /// No description provided for @cmdPaletteResumePlayback.
  ///
  /// In en, this message translates to:
  /// **'Resume playback'**
  String get cmdPaletteResumePlayback;

  /// No description provided for @cmdPaletteSearchTracksAlbumsArtistsOr.
  ///
  /// In en, this message translates to:
  /// **'Search tracks, albums, artists, or type a command…'**
  String get cmdPaletteSearchTracksAlbumsArtistsOr;

  /// No description provided for @cmdPaletteSelectEnterRunEscClose.
  ///
  /// In en, this message translates to:
  /// **'↑↓ Select · Enter Run · Esc Close'**
  String get cmdPaletteSelectEnterRunEscClose;

  /// No description provided for @cmdPaletteSpeedPlaybackTools.
  ///
  /// In en, this message translates to:
  /// **'Speed & Playback Tools'**
  String get cmdPaletteSpeedPlaybackTools;

  /// No description provided for @cmdPaletteSwitchStyleArtworkCover.
  ///
  /// In en, this message translates to:
  /// **'Switch style: Artwork Cover'**
  String get cmdPaletteSwitchStyleArtworkCover;

  /// No description provided for @cmdPaletteSwitchStylePortableCdPlayer.
  ///
  /// In en, this message translates to:
  /// **'Switch style: Portable CD Player'**
  String get cmdPaletteSwitchStylePortableCdPlayer;

  /// No description provided for @cmdPaletteSwitchStyleWalkmanDeck.
  ///
  /// In en, this message translates to:
  /// **'Switch style: Walkman Deck'**
  String get cmdPaletteSwitchStyleWalkmanDeck;

  /// No description provided for @cmdPaletteTempoSkipSilenceAB.
  ///
  /// In en, this message translates to:
  /// **'Tempo, skip silence, A-B loop & chapters'**
  String get cmdPaletteTempoSkipSilenceAB;

  /// No description provided for @cmdPaletteUnmuteAudio.
  ///
  /// In en, this message translates to:
  /// **'Unmute audio'**
  String get cmdPaletteUnmuteAudio;

  /// No description provided for @commonHM.
  ///
  /// In en, this message translates to:
  /// **'{h}h {m}m'**
  String commonHM(Object h, Object m);

  /// No description provided for @commonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get commonLoading;

  /// No description provided for @commonM.
  ///
  /// In en, this message translates to:
  /// **'{m}m'**
  String commonM(Object m);

  /// No description provided for @commonMS.
  ///
  /// In en, this message translates to:
  /// **'{m}m {s}s'**
  String commonMS(Object m, Object s);

  /// No description provided for @connectCenterC.
  ///
  /// In en, this message translates to:
  /// **'Center (C)'**
  String get connectCenterC;

  /// No description provided for @connectCustomN2D.
  ///
  /// In en, this message translates to:
  /// **'Custom 2D'**
  String get connectCustomN2D;

  /// No description provided for @connectFromItsOwnLibrary.
  ///
  /// In en, this message translates to:
  /// **'From its own library'**
  String get connectFromItsOwnLibrary;

  /// No description provided for @connectFromSharedSource.
  ///
  /// In en, this message translates to:
  /// **'From shared source'**
  String get connectFromSharedSource;

  /// No description provided for @connectFullStereo.
  ///
  /// In en, this message translates to:
  /// **'Full Stereo'**
  String get connectFullStereo;

  /// No description provided for @connectFullSync.
  ///
  /// In en, this message translates to:
  /// **'Full Sync'**
  String get connectFullSync;

  /// No description provided for @connectLeftFl.
  ///
  /// In en, this message translates to:
  /// **'Left (FL)'**
  String get connectLeftFl;

  /// No description provided for @connectN2DPosition.
  ///
  /// In en, this message translates to:
  /// **'2D Position'**
  String get connectN2DPosition;

  /// No description provided for @connectN2N1Sub.
  ///
  /// In en, this message translates to:
  /// **'2.1 Sub'**
  String get connectN2N1Sub;

  /// No description provided for @connectN3N0Stage.
  ///
  /// In en, this message translates to:
  /// **'3.0 Stage'**
  String get connectN3N0Stage;

  /// No description provided for @connectN4N0Quad.
  ///
  /// In en, this message translates to:
  /// **'4.0 Quad'**
  String get connectN4N0Quad;

  /// No description provided for @connectN5N1Spatial.
  ///
  /// In en, this message translates to:
  /// **'5.1 Spatial'**
  String get connectN5N1Spatial;

  /// No description provided for @connectPlayingInSSoundfield.
  ///
  /// In en, this message translates to:
  /// **'Playing {role} in {hostName}\'s soundfield'**
  String connectPlayingInSSoundfield(Object role, Object hostName);

  /// No description provided for @connectRearLeft.
  ///
  /// In en, this message translates to:
  /// **'Rear Left'**
  String get connectRearLeft;

  /// No description provided for @connectRearRight.
  ///
  /// In en, this message translates to:
  /// **'Rear Right'**
  String get connectRearRight;

  /// No description provided for @connectRightFr.
  ///
  /// In en, this message translates to:
  /// **'Right (FR)'**
  String get connectRightFr;

  /// No description provided for @connectStereoN2N0.
  ///
  /// In en, this message translates to:
  /// **'Stereo 2.0'**
  String get connectStereoN2N0;

  /// No description provided for @connectStreamedOverLan.
  ///
  /// In en, this message translates to:
  /// **'Streamed over LAN'**
  String get connectStreamedOverLan;

  /// No description provided for @connectSubwoofer.
  ///
  /// In en, this message translates to:
  /// **'Subwoofer'**
  String get connectSubwoofer;

  /// No description provided for @connectSyncedTo.
  ///
  /// In en, this message translates to:
  /// **'{role} · Synced to {hostName}'**
  String connectSyncedTo(Object role, Object hostName);

  /// No description provided for @downloadsAllDownloaded.
  ///
  /// In en, this message translates to:
  /// **'All Downloaded'**
  String get downloadsAllDownloaded;

  /// No description provided for @downloadsArtistNotFoundInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Artist not found in library'**
  String get downloadsArtistNotFoundInLibrary;

  /// No description provided for @downloadsAvailableOffline.
  ///
  /// In en, this message translates to:
  /// **'{downloadedBytes} · Available offline'**
  String downloadsAvailableOffline(Object downloadedBytes);

  /// No description provided for @downloadsBatchDownload.
  ///
  /// In en, this message translates to:
  /// **'Batch Download'**
  String get downloadsBatchDownload;

  /// No description provided for @downloadsCancelDownload.
  ///
  /// In en, this message translates to:
  /// **'Cancel Download'**
  String get downloadsCancelDownload;

  /// No description provided for @downloadsClearCompletedDownloads.
  ///
  /// In en, this message translates to:
  /// **'Clear completed downloads?'**
  String get downloadsClearCompletedDownloads;

  /// No description provided for @downloadsClearCompletedDownloads2.
  ///
  /// In en, this message translates to:
  /// **'Clear Completed Downloads'**
  String get downloadsClearCompletedDownloads2;

  /// No description provided for @downloadsClearFailedDownloads.
  ///
  /// In en, this message translates to:
  /// **'Clear failed downloads?'**
  String get downloadsClearFailedDownloads;

  /// No description provided for @downloadsClearFailedDownloads2.
  ///
  /// In en, this message translates to:
  /// **'Clear Failed Downloads'**
  String get downloadsClearFailedDownloads2;

  /// No description provided for @downloadsClearedDownloads.
  ///
  /// In en, this message translates to:
  /// **'Cleared {removed} downloads'**
  String downloadsClearedDownloads(Object removed);

  /// No description provided for @downloadsClearedFailedRecords.
  ///
  /// In en, this message translates to:
  /// **'Cleared {removed} failed records'**
  String downloadsClearedFailedRecords(Object removed);

  /// No description provided for @downloadsCopyFilePath.
  ///
  /// In en, this message translates to:
  /// **'Copy File Path'**
  String get downloadsCopyFilePath;

  /// No description provided for @downloadsCouldNotOpenTheFile.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file'**
  String get downloadsCouldNotOpenTheFile;

  /// No description provided for @downloadsCouldNotOpenTheFolder.
  ///
  /// In en, this message translates to:
  /// **'Could not open the folder'**
  String get downloadsCouldNotOpenTheFolder;

  /// No description provided for @downloadsDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get downloadsDownload;

  /// No description provided for @downloadsDownloadAll.
  ///
  /// In en, this message translates to:
  /// **'Download All'**
  String get downloadsDownloadAll;

  /// No description provided for @downloadsDownloadFailedTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Download failed, tap to retry'**
  String get downloadsDownloadFailedTapToRetry;

  /// No description provided for @downloadsDownloadLiked.
  ///
  /// In en, this message translates to:
  /// **'Download Liked'**
  String get downloadsDownloadLiked;

  /// No description provided for @downloadsDownloadTopN50.
  ///
  /// In en, this message translates to:
  /// **'Download Top 50'**
  String get downloadsDownloadTopN50;

  /// No description provided for @downloadsDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get downloadsDownloaded;

  /// No description provided for @downloadsDownloaded2.
  ///
  /// In en, this message translates to:
  /// **'{readyCount} Downloaded'**
  String downloadsDownloaded2(Object readyCount);

  /// No description provided for @downloadsDownloadedForOffline.
  ///
  /// In en, this message translates to:
  /// **'Downloaded for offline'**
  String get downloadsDownloadedForOffline;

  /// No description provided for @downloadsDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloadsDownloading;

  /// No description provided for @downloadsDownloading2.
  ///
  /// In en, this message translates to:
  /// **'Downloading {progress}%'**
  String downloadsDownloading2(Object progress);

  /// No description provided for @downloadsDownloading3.
  ///
  /// In en, this message translates to:
  /// **'Downloading {downloadedBytes} / {totalBytes}'**
  String downloadsDownloading3(Object downloadedBytes, Object totalBytes);

  /// No description provided for @downloadsDownloading4.
  ///
  /// In en, this message translates to:
  /// **'Downloading {downloadedBytes}'**
  String downloadsDownloading4(Object downloadedBytes);

  /// No description provided for @downloadsFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get downloadsFailed;

  /// No description provided for @downloadsFailedToClearDownloads.
  ///
  /// In en, this message translates to:
  /// **'Failed to clear downloads: {e}'**
  String downloadsFailedToClearDownloads(Object e);

  /// No description provided for @downloadsFailedToClearFailedRecords.
  ///
  /// In en, this message translates to:
  /// **'Failed to clear failed records: {e}'**
  String downloadsFailedToClearFailedRecords(Object e);

  /// No description provided for @downloadsFailedToCopyPath.
  ///
  /// In en, this message translates to:
  /// **'Failed to copy path: {e}'**
  String downloadsFailedToCopyPath(Object e);

  /// No description provided for @downloadsFailedToRemoveDownload.
  ///
  /// In en, this message translates to:
  /// **'Failed to remove download: {e}'**
  String downloadsFailedToRemoveDownload(Object e);

  /// No description provided for @downloadsFailedToRetryDownloads.
  ///
  /// In en, this message translates to:
  /// **'Failed to retry downloads: {e}'**
  String downloadsFailedToRetryDownloads(Object e);

  /// No description provided for @downloadsFilePathCopied.
  ///
  /// In en, this message translates to:
  /// **'File path copied'**
  String get downloadsFilePathCopied;

  /// No description provided for @downloadsLargestFirst.
  ///
  /// In en, this message translates to:
  /// **'Largest First'**
  String get downloadsLargestFirst;

  /// No description provided for @downloadsNewestFirst.
  ///
  /// In en, this message translates to:
  /// **'Newest First'**
  String get downloadsNewestFirst;

  /// No description provided for @downloadsNoCompletedDownloads.
  ///
  /// In en, this message translates to:
  /// **'No completed downloads'**
  String get downloadsNoCompletedDownloads;

  /// No description provided for @downloadsNoDownloadsYet.
  ///
  /// In en, this message translates to:
  /// **'No Downloads Yet'**
  String get downloadsNoDownloadsYet;

  /// No description provided for @downloadsNoPlaybackHistoryYet.
  ///
  /// In en, this message translates to:
  /// **'No playback history yet'**
  String get downloadsNoPlaybackHistoryYet;

  /// No description provided for @downloadsOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get downloadsOffline;

  /// No description provided for @downloadsOpenWithDefaultApp.
  ///
  /// In en, this message translates to:
  /// **'Open with Default App'**
  String get downloadsOpenWithDefaultApp;

  /// No description provided for @downloadsPlayDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Play Downloaded'**
  String get downloadsPlayDownloaded;

  /// No description provided for @downloadsPlayFiltered.
  ///
  /// In en, this message translates to:
  /// **'Play filtered'**
  String get downloadsPlayFiltered;

  /// No description provided for @downloadsQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get downloadsQueue;

  /// No description provided for @downloadsQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get downloadsQueued;

  /// No description provided for @downloadsReQueuedDownloads.
  ///
  /// In en, this message translates to:
  /// **'Re-queued {retried} downloads'**
  String downloadsReQueuedDownloads(Object retried);

  /// No description provided for @downloadsRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get downloadsRemove;

  /// No description provided for @downloadsRemoveDownload.
  ///
  /// In en, this message translates to:
  /// **'Remove Download'**
  String get downloadsRemoveDownload;

  /// No description provided for @downloadsRemoveDownload2.
  ///
  /// In en, this message translates to:
  /// **'Remove Download?'**
  String get downloadsRemoveDownload2;

  /// No description provided for @downloadsRetryAllFailed.
  ///
  /// In en, this message translates to:
  /// **'Retry All Failed'**
  String get downloadsRetryAllFailed;

  /// No description provided for @downloadsRetryDownload.
  ///
  /// In en, this message translates to:
  /// **'Retry Download'**
  String get downloadsRetryDownload;

  /// No description provided for @downloadsSearchDownloads.
  ///
  /// In en, this message translates to:
  /// **'Search downloads'**
  String get downloadsSearchDownloads;

  /// No description provided for @downloadsShowInFolder.
  ///
  /// In en, this message translates to:
  /// **'Show in Folder'**
  String get downloadsShowInFolder;

  /// No description provided for @downloadsShuffleDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Shuffle Downloaded'**
  String get downloadsShuffleDownloaded;

  /// No description provided for @downloadsShuffleFiltered.
  ///
  /// In en, this message translates to:
  /// **'Shuffle filtered'**
  String get downloadsShuffleFiltered;

  /// No description provided for @downloadsStartDownload.
  ///
  /// In en, this message translates to:
  /// **'Start Download'**
  String get downloadsStartDownload;

  /// No description provided for @downloadsTapDownloadOnASong.
  ///
  /// In en, this message translates to:
  /// **'Tap download on a song, album, or Now Playing to save music for offline listening.'**
  String get downloadsTapDownloadOnASong;

  /// No description provided for @downloadsTheCachedFileForWill.
  ///
  /// In en, this message translates to:
  /// **'The cached file for \"{title}\" will be deleted and will need to be downloaded again.'**
  String downloadsTheCachedFileForWill(Object title);

  /// No description provided for @downloadsThisRemovesFailedRecordsCompleted.
  ///
  /// In en, this message translates to:
  /// **'This removes {count} failed records; completed offline files stay.'**
  String downloadsThisRemovesFailedRecordsCompleted(Object count);

  /// No description provided for @downloadsThisRemovesOfflineFilesYou.
  ///
  /// In en, this message translates to:
  /// **'This removes {count} offline files; you can download them again later.'**
  String downloadsThisRemovesOfflineFilesYou(Object count);

  /// No description provided for @downloadsTrack.
  ///
  /// In en, this message translates to:
  /// **'Track #{trackId}'**
  String downloadsTrack(Object trackId);

  /// No description provided for @downloadsViewAlbum.
  ///
  /// In en, this message translates to:
  /// **'View Album'**
  String get downloadsViewAlbum;

  /// No description provided for @downloadsViewArtist.
  ///
  /// In en, this message translates to:
  /// **'View Artist'**
  String get downloadsViewArtist;

  /// No description provided for @enrichAlbumFirstConcurrentArtworkSynced.
  ///
  /// In en, this message translates to:
  /// **'Album-first concurrent artwork & synced lyrics enrichment (built-in & custom APIs)'**
  String get enrichAlbumFirstConcurrentArtworkSynced;

  /// No description provided for @enrichApplied.
  ///
  /// In en, this message translates to:
  /// **'Applied {autoApplied}'**
  String enrichApplied(Object autoApplied);

  /// No description provided for @enrichApplied2.
  ///
  /// In en, this message translates to:
  /// **'Applied {autoApplied}'**
  String enrichApplied2(Object autoApplied);

  /// No description provided for @enrichApplied3.
  ///
  /// In en, this message translates to:
  /// **'Applied {autoApplied}'**
  String enrichApplied3(Object autoApplied);

  /// No description provided for @enrichArtworkLyrics.
  ///
  /// In en, this message translates to:
  /// **'Artwork & Lyrics'**
  String get enrichArtworkLyrics;

  /// No description provided for @enrichArtworkOnly.
  ///
  /// In en, this message translates to:
  /// **'Artwork Only'**
  String get enrichArtworkOnly;

  /// No description provided for @enrichChooseWhatToFetch.
  ///
  /// In en, this message translates to:
  /// **'Choose What to Fetch'**
  String get enrichChooseWhatToFetch;

  /// No description provided for @enrichConcurrentlySearchQqMusicNetease.
  ///
  /// In en, this message translates to:
  /// **'Concurrently search QQ Music, NetEase, Deezer, KuGou, TheAudioDB, iTunes, CAA & custom APIs'**
  String get enrichConcurrentlySearchQqMusicNetease;

  /// No description provided for @enrichDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get enrichDismiss;

  /// No description provided for @enrichDoneCheckedNoNewMatches.
  ///
  /// In en, this message translates to:
  /// **'Done ({completed} checked, no new matches)'**
  String enrichDoneCheckedNoNewMatches(Object completed);

  /// No description provided for @enrichEnrichmentCancelled.
  ///
  /// In en, this message translates to:
  /// **'Enrichment canceled ({completed} / {total})'**
  String enrichEnrichmentCancelled(Object completed, Object total);

  /// No description provided for @enrichEnrichmentFailed.
  ///
  /// In en, this message translates to:
  /// **'Enrichment failed'**
  String get enrichEnrichmentFailed;

  /// No description provided for @enrichFetchArtworkLyrics.
  ///
  /// In en, this message translates to:
  /// **'Fetch Artwork & Lyrics'**
  String get enrichFetchArtworkLyrics;

  /// No description provided for @enrichFetchingArtworkLyrics.
  ///
  /// In en, this message translates to:
  /// **'Fetching artwork & lyrics…'**
  String get enrichFetchingArtworkLyrics;

  /// No description provided for @enrichFetchingArtworkLyrics2.
  ///
  /// In en, this message translates to:
  /// **'Fetching artwork & lyrics'**
  String get enrichFetchingArtworkLyrics2;

  /// No description provided for @enrichFetchingMissingArtwork.
  ///
  /// In en, this message translates to:
  /// **'Fetching missing artwork…'**
  String get enrichFetchingMissingArtwork;

  /// No description provided for @enrichFetchingMissingCovers.
  ///
  /// In en, this message translates to:
  /// **'Fetching missing covers'**
  String get enrichFetchingMissingCovers;

  /// No description provided for @enrichFetchingMissingLyrics.
  ///
  /// In en, this message translates to:
  /// **'Fetching missing lyrics…'**
  String get enrichFetchingMissingLyrics;

  /// No description provided for @enrichFetchingMissingLyrics2.
  ///
  /// In en, this message translates to:
  /// **'Fetching missing lyrics'**
  String get enrichFetchingMissingLyrics2;

  /// No description provided for @enrichFindLyricsFromAmllLrclib.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics from AMLL, LRCLIB, NetEase, QQ, KuGou, KuWo, VocaDB, Musixmatch & custom APIs'**
  String get enrichFindLyricsFromAmllLrclib;

  /// No description provided for @enrichLyricsOnly.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Only'**
  String get enrichLyricsOnly;

  /// No description provided for @enrichNoNewArtworkOrLyrics.
  ///
  /// In en, this message translates to:
  /// **'No new artwork or lyrics found'**
  String get enrichNoNewArtworkOrLyrics;

  /// No description provided for @enrichNoTracksAreMissingThis.
  ///
  /// In en, this message translates to:
  /// **'No tracks are missing this item'**
  String get enrichNoTracksAreMissingThis;

  /// No description provided for @enrichReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get enrichReview;

  /// No description provided for @enrichReview2.
  ///
  /// In en, this message translates to:
  /// **'Review {queued}'**
  String enrichReview2(Object queued);

  /// No description provided for @enrichToReview.
  ///
  /// In en, this message translates to:
  /// **'{queued} to review'**
  String enrichToReview(Object queued);

  /// No description provided for @enrichtext.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get enrichtext;

  /// No description provided for @homeAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to Playlist'**
  String get homeAddToPlaylist;

  /// No description provided for @homeCopyList.
  ///
  /// In en, this message translates to:
  /// **'Copy List'**
  String get homeCopyList;

  /// No description provided for @homeFailedToLoad.
  ///
  /// In en, this message translates to:
  /// **'Failed to load: {e}'**
  String homeFailedToLoad(Object e);

  /// No description provided for @homeGoodAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good Afternoon'**
  String get homeGoodAfternoon;

  /// No description provided for @homeGoodAfternoon2.
  ///
  /// In en, this message translates to:
  /// **'Good Afternoon'**
  String get homeGoodAfternoon2;

  /// No description provided for @homeGoodEvening.
  ///
  /// In en, this message translates to:
  /// **'Good Evening'**
  String get homeGoodEvening;

  /// No description provided for @homeGoodMorning.
  ///
  /// In en, this message translates to:
  /// **'Good Morning'**
  String get homeGoodMorning;

  /// No description provided for @homeIndexingYourMusic.
  ///
  /// In en, this message translates to:
  /// **'Indexing Your Music…'**
  String get homeIndexingYourMusic;

  /// No description provided for @homeLateNight.
  ///
  /// In en, this message translates to:
  /// **'Late Night'**
  String get homeLateNight;

  /// No description provided for @homeNoMatchingHistory.
  ///
  /// In en, this message translates to:
  /// **'No matching history'**
  String get homeNoMatchingHistory;

  /// No description provided for @homePlay.
  ///
  /// In en, this message translates to:
  /// **'Play {title}'**
  String homePlay(Object title);

  /// No description provided for @homePlay2.
  ///
  /// In en, this message translates to:
  /// **'Play {title}, {artist}'**
  String homePlay2(Object title, Object artist);

  /// No description provided for @homePlayAll.
  ///
  /// In en, this message translates to:
  /// **'Play all'**
  String get homePlayAll;

  /// No description provided for @homePlaybackHistory.
  ///
  /// In en, this message translates to:
  /// **'Playback History'**
  String get homePlaybackHistory;

  /// No description provided for @homeRecentTracks.
  ///
  /// In en, this message translates to:
  /// **'{length} recent tracks'**
  String homeRecentTracks(Object length);

  /// No description provided for @homeSearchHistory.
  ///
  /// In en, this message translates to:
  /// **'Search history'**
  String get homeSearchHistory;

  /// No description provided for @homeYourSourcesAreBeingScanned.
  ///
  /// In en, this message translates to:
  /// **'Your sources are being scanned. Songs will show up here as they are found.'**
  String get homeYourSourcesAreBeingScanned;

  /// No description provided for @libraryAddALocalFolderNas.
  ///
  /// In en, this message translates to:
  /// **'Add a local folder, NAS share, or media server in Sources and Lekis will index it automatically.'**
  String get libraryAddALocalFolderNas;

  /// No description provided for @libraryAddALocalFolderOr.
  ///
  /// In en, this message translates to:
  /// **'Add a local folder or NAS in Sources. After the scan you can check artwork, lyrics, tags and duplicates.'**
  String get libraryAddALocalFolderOr;

  /// No description provided for @libraryAddAndScanAMusic.
  ///
  /// In en, this message translates to:
  /// **'Add and scan a music source to browse your music by folder.'**
  String get libraryAddAndScanAMusic;

  /// No description provided for @libraryAlbumArtist.
  ///
  /// In en, this message translates to:
  /// **'Album Artist'**
  String get libraryAlbumArtist;

  /// No description provided for @libraryAlbumArtists.
  ///
  /// In en, this message translates to:
  /// **'Album artists'**
  String get libraryAlbumArtists;

  /// No description provided for @libraryAlbums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get libraryAlbums;

  /// No description provided for @libraryAllArtists.
  ///
  /// In en, this message translates to:
  /// **'All artists'**
  String get libraryAllArtists;

  /// No description provided for @libraryAlphabetQuickIndex.
  ///
  /// In en, this message translates to:
  /// **'Alphabet quick index'**
  String get libraryAlphabetQuickIndex;

  /// No description provided for @libraryAlreadyUnified.
  ///
  /// In en, this message translates to:
  /// **'Already Unified'**
  String get libraryAlreadyUnified;

  /// No description provided for @libraryAlsoDeleteFilesFromDisk.
  ///
  /// In en, this message translates to:
  /// **'Also delete files from disk / NAS'**
  String get libraryAlsoDeleteFilesFromDisk;

  /// No description provided for @libraryArtworkChanged.
  ///
  /// In en, this message translates to:
  /// **'Artwork changed'**
  String get libraryArtworkChanged;

  /// No description provided for @libraryArtworkRemoved.
  ///
  /// In en, this message translates to:
  /// **'Artwork removed'**
  String get libraryArtworkRemoved;

  /// No description provided for @libraryBatchEditTags.
  ///
  /// In en, this message translates to:
  /// **'Batch Edit Tags'**
  String get libraryBatchEditTags;

  /// No description provided for @libraryBetterTagsMeanBetterMatches.
  ///
  /// In en, this message translates to:
  /// **'Better tags mean better matches. After editing tags, come back and refresh to recount. Audio files are never read or changed.'**
  String get libraryBetterTagsMeanBetterMatches;

  /// No description provided for @libraryCannotPlayThisFolder.
  ///
  /// In en, this message translates to:
  /// **'Cannot play this folder'**
  String get libraryCannotPlayThisFolder;

  /// No description provided for @libraryCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get libraryCategories;

  /// No description provided for @libraryCategory.
  ///
  /// In en, this message translates to:
  /// **'Library category'**
  String get libraryCategory;

  /// No description provided for @libraryChangeArtwork.
  ///
  /// In en, this message translates to:
  /// **'Change Artwork…'**
  String get libraryChangeArtwork;

  /// No description provided for @libraryChecksThatEveryFileCan.
  ///
  /// In en, this message translates to:
  /// **'Checks that every file can be opened and read. No spectral analysis, and files are never modified. Large NAS libraries may take a few minutes.'**
  String get libraryChecksThatEveryFileCan;

  /// No description provided for @libraryChooseArtworkImage.
  ///
  /// In en, this message translates to:
  /// **'Choose Artwork Image'**
  String get libraryChooseArtworkImage;

  /// No description provided for @libraryChooseExportFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose export folder'**
  String get libraryChooseExportFolder;

  /// No description provided for @libraryClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get libraryClear;

  /// No description provided for @libraryClearRating.
  ///
  /// In en, this message translates to:
  /// **'Clear Rating'**
  String get libraryClearRating;

  /// No description provided for @libraryCollectingLikedSongs.
  ///
  /// In en, this message translates to:
  /// **'Collecting Liked Songs'**
  String get libraryCollectingLikedSongs;

  /// No description provided for @libraryComment.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get libraryComment;

  /// No description provided for @libraryCompactGrid.
  ///
  /// In en, this message translates to:
  /// **'Compact Grid'**
  String get libraryCompactGrid;

  /// No description provided for @libraryCompactList.
  ///
  /// In en, this message translates to:
  /// **'Compact List'**
  String get libraryCompactList;

  /// No description provided for @libraryComposer.
  ///
  /// In en, this message translates to:
  /// **'Composer'**
  String get libraryComposer;

  /// No description provided for @libraryComposers.
  ///
  /// In en, this message translates to:
  /// **'Composers'**
  String get libraryComposers;

  /// No description provided for @libraryComposersDecades.
  ///
  /// In en, this message translates to:
  /// **'Composers & Decades'**
  String get libraryComposersDecades;

  /// No description provided for @libraryCopies.
  ///
  /// In en, this message translates to:
  /// **'{length} copies'**
  String libraryCopies(Object length);

  /// No description provided for @libraryCoreReturnedAnError.
  ///
  /// In en, this message translates to:
  /// **'Core returned an error'**
  String get libraryCoreReturnedAnError;

  /// No description provided for @libraryCouldntChangeArtwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change artwork'**
  String get libraryCouldntChangeArtwork;

  /// No description provided for @libraryCouldntLoad.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t Load'**
  String get libraryCouldntLoad;

  /// No description provided for @libraryCouldntLoad2.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load: {loadError}'**
  String libraryCouldntLoad2(Object loadError);

  /// No description provided for @libraryCouldntReadOrWriteThe.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read or write the file'**
  String get libraryCouldntReadOrWriteThe;

  /// No description provided for @libraryCouldntRestore.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t restore: {error}'**
  String libraryCouldntRestore(Object error);

  /// No description provided for @libraryCouldntUpdateTheLibrary.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update the library'**
  String get libraryCouldntUpdateTheLibrary;

  /// No description provided for @libraryCouldntWriteOrVerifyTags.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t write or verify tags'**
  String get libraryCouldntWriteOrVerifyTags;

  /// No description provided for @libraryCounting.
  ///
  /// In en, this message translates to:
  /// **'Counting…'**
  String get libraryCounting;

  /// No description provided for @libraryCountingDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Counting duplicates…'**
  String get libraryCountingDuplicates;

  /// No description provided for @libraryCoverFlow.
  ///
  /// In en, this message translates to:
  /// **'Cover Flow'**
  String get libraryCoverFlow;

  /// No description provided for @libraryCredits.
  ///
  /// In en, this message translates to:
  /// **'Credits'**
  String get libraryCredits;

  /// No description provided for @libraryDecades.
  ///
  /// In en, this message translates to:
  /// **'Decades'**
  String get libraryDecades;

  /// No description provided for @libraryDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get libraryDelete;

  /// No description provided for @libraryDeleteLowerQuality.
  ///
  /// In en, this message translates to:
  /// **'Delete Lower-Quality'**
  String get libraryDeleteLowerQuality;

  /// No description provided for @libraryDeleteLowerQualityCopies.
  ///
  /// In en, this message translates to:
  /// **'Delete Lower-Quality Copies?'**
  String get libraryDeleteLowerQualityCopies;

  /// No description provided for @libraryDeleteThisCopy.
  ///
  /// In en, this message translates to:
  /// **'Delete this copy'**
  String get libraryDeleteThisCopy;

  /// No description provided for @libraryDeletedLowerQualityFilesFreed.
  ///
  /// In en, this message translates to:
  /// **'Deleted {count} lower-quality files ({freed} freed)'**
  String libraryDeletedLowerQualityFilesFreed(Object count, Object freed);

  /// No description provided for @libraryDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get libraryDetails;

  /// No description provided for @libraryDisc.
  ///
  /// In en, this message translates to:
  /// **'Disc'**
  String get libraryDisc;

  /// No description provided for @libraryDisc2.
  ///
  /// In en, this message translates to:
  /// **'Disc: {error}'**
  String libraryDisc2(Object error);

  /// No description provided for @libraryDiscMustBeN1N9999.
  ///
  /// In en, this message translates to:
  /// **'Disc must be 1–9999'**
  String get libraryDiscMustBeN1N9999;

  /// No description provided for @libraryDisplayMode.
  ///
  /// In en, this message translates to:
  /// **'Display Mode'**
  String get libraryDisplayMode;

  /// No description provided for @libraryDownloadAlbum.
  ///
  /// In en, this message translates to:
  /// **'Download Album'**
  String get libraryDownloadAlbum;

  /// No description provided for @libraryDownloadAllSongs.
  ///
  /// In en, this message translates to:
  /// **'Download All Songs'**
  String get libraryDownloadAllSongs;

  /// No description provided for @libraryDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {e}'**
  String libraryDownloadFailed(Object e);

  /// No description provided for @libraryDownloadLikedSongs.
  ///
  /// In en, this message translates to:
  /// **'Download Liked Songs?'**
  String get libraryDownloadLikedSongs;

  /// No description provided for @libraryDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Duplicates'**
  String get libraryDuplicates;

  /// No description provided for @libraryEditTags.
  ///
  /// In en, this message translates to:
  /// **'Edit Tags'**
  String get libraryEditTags;

  /// No description provided for @libraryEditTagsForSelection.
  ///
  /// In en, this message translates to:
  /// **'Edit Tags for Selection'**
  String get libraryEditTagsForSelection;

  /// No description provided for @libraryEnterAWholeNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number'**
  String get libraryEnterAWholeNumber;

  /// No description provided for @libraryEveryTrackHasATitle.
  ///
  /// In en, this message translates to:
  /// **'Every track has a title and artist.'**
  String get libraryEveryTrackHasATitle;

  /// No description provided for @libraryEveryTrackHasArtworkIts.
  ///
  /// In en, this message translates to:
  /// **'Every track has artwork (its own or the album’s).'**
  String get libraryEveryTrackHasArtworkIts;

  /// No description provided for @libraryExportAlbum.
  ///
  /// In en, this message translates to:
  /// **'Export album'**
  String get libraryExportAlbum;

  /// No description provided for @libraryExportMusicFile.
  ///
  /// In en, this message translates to:
  /// **'Export music file'**
  String get libraryExportMusicFile;

  /// No description provided for @libraryFailedToLoadGenreSongs.
  ///
  /// In en, this message translates to:
  /// **'Failed to load genre songs: {e}'**
  String libraryFailedToLoadGenreSongs(Object e);

  /// No description provided for @libraryFailedToUpdateFavoritePlease.
  ///
  /// In en, this message translates to:
  /// **'Failed to update liked status, please try again later'**
  String get libraryFailedToUpdateFavoritePlease;

  /// No description provided for @libraryFailedToUpdateRatingPlease.
  ///
  /// In en, this message translates to:
  /// **'Failed to update rating, please try again later'**
  String get libraryFailedToUpdateRatingPlease;

  /// No description provided for @libraryFetchCover.
  ///
  /// In en, this message translates to:
  /// **'Fetch Cover'**
  String get libraryFetchCover;

  /// No description provided for @libraryFetchLyrics.
  ///
  /// In en, this message translates to:
  /// **'Fetch Lyrics'**
  String get libraryFetchLyrics;

  /// No description provided for @libraryFetchMissingCovers.
  ///
  /// In en, this message translates to:
  /// **'Fetch Missing Covers'**
  String get libraryFetchMissingCovers;

  /// No description provided for @libraryFetchMissingLyrics.
  ///
  /// In en, this message translates to:
  /// **'Fetch Missing Lyrics'**
  String get libraryFetchMissingLyrics;

  /// No description provided for @libraryFileBackup.
  ///
  /// In en, this message translates to:
  /// **'File: {filePath}\nBackup: {backupPath}'**
  String libraryFileBackup(Object filePath, Object backupPath);

  /// No description provided for @libraryFileOrTrackNotFound.
  ///
  /// In en, this message translates to:
  /// **'File or track not found'**
  String get libraryFileOrTrackNotFound;

  /// No description provided for @libraryFillInAtLeastOne.
  ///
  /// In en, this message translates to:
  /// **'Fill in at least one field to batch edit'**
  String get libraryFillInAtLeastOne;

  /// No description provided for @libraryFillInAtLeastOne2.
  ///
  /// In en, this message translates to:
  /// **'Fill in at least one field to write to the file'**
  String get libraryFillInAtLeastOne2;

  /// No description provided for @libraryFillInTheFieldsTo.
  ///
  /// In en, this message translates to:
  /// **'Fill in the fields to change for every song. Empty fields keep each song’s current value.'**
  String get libraryFillInTheFieldsTo;

  /// No description provided for @libraryFoldersSongsHere.
  ///
  /// In en, this message translates to:
  /// **'{length} folders · {trackCount} songs here'**
  String libraryFoldersSongsHere(Object length, Object trackCount);

  /// No description provided for @libraryFormatOrSourceNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Format or source not supported'**
  String get libraryFormatOrSourceNotSupported;

  /// No description provided for @libraryGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get libraryGenre;

  /// No description provided for @libraryGetStarted.
  ///
  /// In en, this message translates to:
  /// **'Get Started'**
  String get libraryGetStarted;

  /// No description provided for @libraryHealth.
  ///
  /// In en, this message translates to:
  /// **'Library Health'**
  String get libraryHealth;

  /// No description provided for @libraryHealth2.
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get libraryHealth2;

  /// No description provided for @libraryInvalidInput.
  ///
  /// In en, this message translates to:
  /// **'Invalid input'**
  String get libraryInvalidInput;

  /// No description provided for @libraryKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep {format}'**
  String libraryKeep(Object format);

  /// No description provided for @libraryKeep2.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get libraryKeep2;

  /// No description provided for @libraryKeepTheLosslessVersionWith.
  ///
  /// In en, this message translates to:
  /// **'Keep the lossless version with the higher sample rate, bit depth or bitrate and larger file. Nothing is deleted automatically.'**
  String get libraryKeepTheLosslessVersionWith;

  /// No description provided for @libraryKeeping.
  ///
  /// In en, this message translates to:
  /// **'Keeping:'**
  String get libraryKeeping;

  /// No description provided for @libraryLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get libraryLater;

  /// No description provided for @libraryLike.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get libraryLike;

  /// No description provided for @libraryLikedSongs.
  ///
  /// In en, this message translates to:
  /// **'Liked Songs'**
  String get libraryLikedSongs;

  /// No description provided for @libraryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Load Failed'**
  String get libraryLoadFailed;

  /// No description provided for @libraryLoadFailed2.
  ///
  /// In en, this message translates to:
  /// **'Load failed: {error}'**
  String libraryLoadFailed2(Object error);

  /// No description provided for @libraryLoadingFolder.
  ///
  /// In en, this message translates to:
  /// **'Loading folder…'**
  String get libraryLoadingFolder;

  /// No description provided for @libraryLoadingLibrary.
  ///
  /// In en, this message translates to:
  /// **'Loading library…'**
  String get libraryLoadingLibrary;

  /// No description provided for @libraryLoadingLibrary2.
  ///
  /// In en, this message translates to:
  /// **'Loading Library…'**
  String get libraryLoadingLibrary2;

  /// No description provided for @libraryLocalLibrary.
  ///
  /// In en, this message translates to:
  /// **'Local Library'**
  String get libraryLocalLibrary;

  /// No description provided for @libraryLyricist.
  ///
  /// In en, this message translates to:
  /// **'Lyricist'**
  String get libraryLyricist;

  /// No description provided for @libraryLyricsUpdated.
  ///
  /// In en, this message translates to:
  /// **'Lyrics updated'**
  String get libraryLyricsUpdated;

  /// No description provided for @libraryMatchedByNormalizedTitleArtist.
  ///
  /// In en, this message translates to:
  /// **'Matched by normalized title, artist, album and duration (±2 s). Different MusicBrainz recording IDs in a group count as different recordings.'**
  String get libraryMatchedByNormalizedTitleArtist;

  /// No description provided for @libraryMergeAsSameTrack.
  ///
  /// In en, this message translates to:
  /// **'Merge as Same Track'**
  String get libraryMergeAsSameTrack;

  /// No description provided for @libraryMergedVersionsIntoOneTrack.
  ///
  /// In en, this message translates to:
  /// **'Merged {count} versions into one track (files kept on disk)'**
  String libraryMergedVersionsIntoOneTrack(Object count);

  /// No description provided for @libraryMissingArtwork.
  ///
  /// In en, this message translates to:
  /// **'Missing Artwork'**
  String get libraryMissingArtwork;

  /// No description provided for @libraryMissingLyrics.
  ///
  /// In en, this message translates to:
  /// **'Missing Lyrics'**
  String get libraryMissingLyrics;

  /// No description provided for @libraryMissingTags.
  ///
  /// In en, this message translates to:
  /// **'Missing Tags'**
  String get libraryMissingTags;

  /// No description provided for @libraryMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More Actions'**
  String get libraryMoreActions;

  /// No description provided for @libraryMoreActionsFor.
  ///
  /// In en, this message translates to:
  /// **'More actions for {title}'**
  String libraryMoreActionsFor(Object title);

  /// No description provided for @libraryMoreBy.
  ///
  /// In en, this message translates to:
  /// **'More by {name}'**
  String libraryMoreBy(Object name);

  /// No description provided for @libraryMostPlayed.
  ///
  /// In en, this message translates to:
  /// **'Most Played'**
  String get libraryMostPlayed;

  /// No description provided for @libraryMusicbrainzRecordingId.
  ///
  /// In en, this message translates to:
  /// **'MusicBrainz Recording ID'**
  String get libraryMusicbrainzRecordingId;

  /// No description provided for @libraryMusicbrainzReleaseId.
  ///
  /// In en, this message translates to:
  /// **'MusicBrainz Release ID'**
  String get libraryMusicbrainzReleaseId;

  /// No description provided for @libraryNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get libraryNext;

  /// No description provided for @libraryNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get libraryNextPage;

  /// No description provided for @libraryNoAlbumsInThisSource.
  ///
  /// In en, this message translates to:
  /// **'No albums in this source'**
  String get libraryNoAlbumsInThisSource;

  /// No description provided for @libraryNoBrowsableFoldersYet.
  ///
  /// In en, this message translates to:
  /// **'No Browsable Folders Yet'**
  String get libraryNoBrowsableFoldersYet;

  /// No description provided for @libraryNoDuplicatesFound.
  ///
  /// In en, this message translates to:
  /// **'No Duplicates Found'**
  String get libraryNoDuplicatesFound;

  /// No description provided for @libraryNoFilePath.
  ///
  /// In en, this message translates to:
  /// **'(No file path)'**
  String get libraryNoFilePath;

  /// No description provided for @libraryNoIssuesHere.
  ///
  /// In en, this message translates to:
  /// **'No Issues Here'**
  String get libraryNoIssuesHere;

  /// No description provided for @libraryNoLikedSongsYet.
  ///
  /// In en, this message translates to:
  /// **'No Liked Songs Yet'**
  String get libraryNoLikedSongsYet;

  /// No description provided for @libraryNoLyricsFound.
  ///
  /// In en, this message translates to:
  /// **'No lyrics found'**
  String get libraryNoLyricsFound;

  /// No description provided for @libraryNoSongsDirectlyInThis.
  ///
  /// In en, this message translates to:
  /// **'No songs directly in this folder'**
  String get libraryNoSongsDirectlyInThis;

  /// No description provided for @libraryNoSourceFilesFound.
  ///
  /// In en, this message translates to:
  /// **'No source files found'**
  String get libraryNoSourceFilesFound;

  /// No description provided for @libraryNoSubfolders.
  ///
  /// In en, this message translates to:
  /// **'No subfolders'**
  String get libraryNoSubfolders;

  /// No description provided for @libraryNoSuspiciouslyLowBitratesOr.
  ///
  /// In en, this message translates to:
  /// **'No suspiciously low bitrates or file sizes found (basic bitrate and size check only, not spectral analysis).'**
  String get libraryNoSuspiciouslyLowBitratesOr;

  /// No description provided for @libraryNoTracksAreMissingLyrics.
  ///
  /// In en, this message translates to:
  /// **'No tracks are missing lyrics.'**
  String get libraryNoTracksAreMissingLyrics;

  /// No description provided for @libraryNoTracksAvailableToDownload.
  ///
  /// In en, this message translates to:
  /// **'No tracks available to download'**
  String get libraryNoTracksAvailableToDownload;

  /// No description provided for @libraryNoTracksWithComposerMetadata.
  ///
  /// In en, this message translates to:
  /// **'No tracks with Composer metadata in your library yet'**
  String get libraryNoTracksWithComposerMetadata;

  /// No description provided for @libraryNoTracksWithYearMetadata.
  ///
  /// In en, this message translates to:
  /// **'No tracks with Year metadata in your library yet'**
  String get libraryNoTracksWithYearMetadata;

  /// No description provided for @libraryNoUnreadableFiles.
  ///
  /// In en, this message translates to:
  /// **'No Unreadable Files'**
  String get libraryNoUnreadableFiles;

  /// No description provided for @libraryNoWritePermissionOrThe.
  ///
  /// In en, this message translates to:
  /// **'No write permission, or the file is read-only or in use'**
  String get libraryNoWritePermissionOrThe;

  /// No description provided for @libraryOnceTracksAndDuplicatesAre.
  ///
  /// In en, this message translates to:
  /// **'Once tracks and duplicates are counted, missing artwork, lyrics and tags show up here.'**
  String get libraryOnceTracksAndDuplicatesAre;

  /// No description provided for @libraryOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get libraryOpenFolder;

  /// No description provided for @libraryOriginalArtworkRestored.
  ///
  /// In en, this message translates to:
  /// **'Original artwork restored'**
  String get libraryOriginalArtworkRestored;

  /// No description provided for @libraryPermanentAndCannotBeUndone.
  ///
  /// In en, this message translates to:
  /// **'Permanent and cannot be undone; uncheck to remove from library index only.'**
  String get libraryPermanentAndCannotBeUndone;

  /// No description provided for @libraryPlayFolder.
  ///
  /// In en, this message translates to:
  /// **'Play Folder'**
  String get libraryPlayFolder;

  /// No description provided for @libraryPlaySongsInThisFolder.
  ///
  /// In en, this message translates to:
  /// **'Play songs in this folder'**
  String get libraryPlaySongsInThisFolder;

  /// No description provided for @libraryPlayThisCopy.
  ///
  /// In en, this message translates to:
  /// **'Play this copy'**
  String get libraryPlayThisCopy;

  /// No description provided for @libraryPlaybackAutoPicksByAvailability.
  ///
  /// In en, this message translates to:
  /// **'Playback auto-picks by availability > locality > quality; tap Split if two different songs were merged.'**
  String get libraryPlaybackAutoPicksByAvailability;

  /// No description provided for @libraryPlaybackFailed.
  ///
  /// In en, this message translates to:
  /// **'Playback failed: {e}'**
  String libraryPlaybackFailed(Object e);

  /// No description provided for @libraryPreferred.
  ///
  /// In en, this message translates to:
  /// **'Preferred'**
  String get libraryPreferred;

  /// No description provided for @libraryPreparingDownloads.
  ///
  /// In en, this message translates to:
  /// **'Preparing Downloads'**
  String get libraryPreparingDownloads;

  /// No description provided for @libraryPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get libraryPrevious;

  /// No description provided for @libraryPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get libraryPreviousPage;

  /// No description provided for @libraryQueuedTracksForDownload.
  ///
  /// In en, this message translates to:
  /// **'Queued {accepted} tracks for download'**
  String libraryQueuedTracksForDownload(Object accepted);

  /// No description provided for @libraryRate.
  ///
  /// In en, this message translates to:
  /// **'Rate'**
  String get libraryRate;

  /// No description provided for @libraryRecentlyAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently Added'**
  String get libraryRecentlyAdded;

  /// No description provided for @libraryRecordingId.
  ///
  /// In en, this message translates to:
  /// **'Recording ID'**
  String get libraryRecordingId;

  /// No description provided for @libraryRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get libraryRefresh;

  /// No description provided for @libraryReleaseId.
  ///
  /// In en, this message translates to:
  /// **'Release ID'**
  String get libraryReleaseId;

  /// No description provided for @libraryRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get libraryRemove;

  /// No description provided for @libraryRemoveArtwork.
  ///
  /// In en, this message translates to:
  /// **'Remove Artwork'**
  String get libraryRemoveArtwork;

  /// No description provided for @libraryRemovedLowerQualityCopiesFrom.
  ///
  /// In en, this message translates to:
  /// **'Removed {count} lower-quality copies from library (files kept)'**
  String libraryRemovedLowerQualityCopiesFrom(Object count);

  /// No description provided for @libraryRestoreFromBackup.
  ///
  /// In en, this message translates to:
  /// **'Restore from Backup'**
  String get libraryRestoreFromBackup;

  /// No description provided for @libraryRestoredFromBackup.
  ///
  /// In en, this message translates to:
  /// **'Restored from Backup'**
  String get libraryRestoredFromBackup;

  /// No description provided for @libraryRestoredFromBackup2.
  ///
  /// In en, this message translates to:
  /// **'Restored from backup: {backupPath}'**
  String libraryRestoredFromBackup2(Object backupPath);

  /// No description provided for @libraryReturnToTheLibraryTo.
  ///
  /// In en, this message translates to:
  /// **'Return to the library to choose another source.'**
  String get libraryReturnToTheLibraryTo;

  /// No description provided for @libraryRevertToFileTags.
  ///
  /// In en, this message translates to:
  /// **'Revert to File Tags'**
  String get libraryRevertToFileTags;

  /// No description provided for @libraryRevertedToFileTags.
  ///
  /// In en, this message translates to:
  /// **'Reverted to file tags'**
  String get libraryRevertedToFileTags;

  /// No description provided for @librarySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {e}'**
  String librarySaveFailed(Object e);

  /// No description provided for @librarySaveToLibraryOnly.
  ///
  /// In en, this message translates to:
  /// **'Save to Library Only'**
  String get librarySaveToLibraryOnly;

  /// No description provided for @librarySaveToLibraryOnlyChanges.
  ///
  /// In en, this message translates to:
  /// **'\"Save to Library Only\" changes what Lekis shows without touching the file. Empty fields don’t overwrite the file’s values.'**
  String get librarySaveToLibraryOnlyChanges;

  /// No description provided for @librarySavedTagsForSongsTo.
  ///
  /// In en, this message translates to:
  /// **'Saved tags for {count} songs to library (files unchanged)'**
  String librarySavedTagsForSongsTo(Object count);

  /// No description provided for @librarySavedToLibraryFileUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Saved to library (file unchanged)'**
  String get librarySavedToLibraryFileUnchanged;

  /// No description provided for @libraryScan.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get libraryScan;

  /// No description provided for @libraryScanCompleteFilesCheckedUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Scan complete: {checked} files checked, {unreadable} unreadable'**
  String libraryScanCompleteFilesCheckedUnreadable(
    Object checked,
    Object unreadable,
  );

  /// No description provided for @libraryScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Scan failed: {error}'**
  String libraryScanFailed(Object error);

  /// No description provided for @libraryScanFiles.
  ///
  /// In en, this message translates to:
  /// **'Scan Files'**
  String get libraryScanFiles;

  /// No description provided for @libraryScanForDamagedFiles.
  ///
  /// In en, this message translates to:
  /// **'Scan for Damaged Files'**
  String get libraryScanForDamagedFiles;

  /// No description provided for @librarySearchOnlineMusic.
  ///
  /// In en, this message translates to:
  /// **'Search online music'**
  String get librarySearchOnlineMusic;

  /// No description provided for @librarySelectASourceToBrowse.
  ///
  /// In en, this message translates to:
  /// **'Select a source to browse by folder'**
  String get librarySelectASourceToBrowse;

  /// No description provided for @librarySelectAnAlbum.
  ///
  /// In en, this message translates to:
  /// **'Select an album'**
  String get librarySelectAnAlbum;

  /// No description provided for @librarySelected.
  ///
  /// In en, this message translates to:
  /// **'{length} selected'**
  String librarySelected(Object length);

  /// No description provided for @librarySeparateMultipleArtistsWith.
  ///
  /// In en, this message translates to:
  /// **'Separate multiple artists with \" / \"'**
  String get librarySeparateMultipleArtistsWith;

  /// No description provided for @librarySeparateMultipleGenresWith.
  ///
  /// In en, this message translates to:
  /// **'Separate multiple genres with \";\"'**
  String get librarySeparateMultipleGenresWith;

  /// No description provided for @libraryShowAllSongs.
  ///
  /// In en, this message translates to:
  /// **'Show all {length} songs'**
  String libraryShowAllSongs(Object length);

  /// No description provided for @libraryShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get libraryShowLess;

  /// No description provided for @librarySomeWritesFailed.
  ///
  /// In en, this message translates to:
  /// **'Some Writes Failed'**
  String get librarySomeWritesFailed;

  /// No description provided for @librarySongs.
  ///
  /// In en, this message translates to:
  /// **'{trackCount} songs'**
  String librarySongs(Object trackCount);

  /// No description provided for @librarySongs2.
  ///
  /// In en, this message translates to:
  /// **'{length} songs'**
  String librarySongs2(Object length);

  /// No description provided for @librarySongs3.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get librarySongs3;

  /// No description provided for @librarySongs4.
  ///
  /// In en, this message translates to:
  /// **'{count} songs'**
  String librarySongs4(Object count);

  /// No description provided for @librarySongs5.
  ///
  /// In en, this message translates to:
  /// **'{count} songs'**
  String librarySongs5(Object count);

  /// No description provided for @librarySongsHere.
  ///
  /// In en, this message translates to:
  /// **'{trackCount} songs here'**
  String librarySongsHere(Object trackCount);

  /// No description provided for @librarySongsSelectedEmptyFieldsStay.
  ///
  /// In en, this message translates to:
  /// **'{length} songs selected · Empty fields stay unchanged'**
  String librarySongsSelectedEmptyFieldsStay(Object length);

  /// No description provided for @librarySort.
  ///
  /// In en, this message translates to:
  /// **'Sort: {current}'**
  String librarySort(Object current);

  /// No description provided for @librarySourcesQuality.
  ///
  /// In en, this message translates to:
  /// **'Sources & Quality'**
  String get librarySourcesQuality;

  /// No description provided for @librarySplit.
  ///
  /// In en, this message translates to:
  /// **'Split'**
  String get librarySplit;

  /// No description provided for @librarySplitIntoASeparateTrack.
  ///
  /// In en, this message translates to:
  /// **'Split into a separate track'**
  String get librarySplitIntoASeparateTrack;

  /// No description provided for @librarySplitIntoSeparateTrack.
  ///
  /// In en, this message translates to:
  /// **'Split into separate track'**
  String get librarySplitIntoSeparateTrack;

  /// No description provided for @libraryStandardGrid.
  ///
  /// In en, this message translates to:
  /// **'Standard Grid'**
  String get libraryStandardGrid;

  /// No description provided for @libraryStars.
  ///
  /// In en, this message translates to:
  /// **'{star} stars'**
  String libraryStars(Object star);

  /// No description provided for @librarySucceededFailed.
  ///
  /// In en, this message translates to:
  /// **'{success} succeeded, {failed} failed.'**
  String librarySucceededFailed(Object success, Object failed);

  /// No description provided for @librarySupportsMp3FlacM4aAac.
  ///
  /// In en, this message translates to:
  /// **'Supports MP3, FLAC, M4A/AAC and OGG/Opus. Remote sources and formats like WAV/APE can’t be written back.'**
  String get librarySupportsMp3FlacM4aAac;

  /// No description provided for @librarySuspectedFakeLossless.
  ///
  /// In en, this message translates to:
  /// **'Suspected Fake Lossless'**
  String get librarySuspectedFakeLossless;

  /// No description provided for @librarySwitchLibrarySource.
  ///
  /// In en, this message translates to:
  /// **'Switch library source'**
  String get librarySwitchLibrarySource;

  /// No description provided for @libraryTapTheHeartOnAny.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on any song or in Now Playing'**
  String get libraryTapTheHeartOnAny;

  /// No description provided for @libraryTheLastScanFoundNo.
  ///
  /// In en, this message translates to:
  /// **'The last scan found no damaged or unreadable files. Scan again if your files change.'**
  String get libraryTheLastScanFoundNo;

  /// No description provided for @libraryThisChangesTheAudioFile.
  ///
  /// In en, this message translates to:
  /// **'This modifies the audio file itself, not just your library.\n\nOriginal tags are backed up beside the file as <filename>.lekis-tags-backup.json. Writes use a safe temporary-file swap and roll back automatically on failure.'**
  String get libraryThisChangesTheAudioFile;

  /// No description provided for @libraryThisQueuesTheLikedSongs.
  ///
  /// In en, this message translates to:
  /// **'This queues the {total} liked tracks for download, skipping tracks already on this device.'**
  String libraryThisQueuesTheLikedSongs(Object total);

  /// No description provided for @libraryTrack.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get libraryTrack;

  /// No description provided for @libraryTrack2.
  ///
  /// In en, this message translates to:
  /// **'Track #{id} · {errorKind}'**
  String libraryTrack2(Object id, Object errorKind);

  /// No description provided for @libraryTrack3.
  ///
  /// In en, this message translates to:
  /// **'Track: {error}'**
  String libraryTrack3(Object error);

  /// No description provided for @libraryTrackMustBeN1N9999.
  ///
  /// In en, this message translates to:
  /// **'Track must be 1–9999'**
  String get libraryTrackMustBeN1N9999;

  /// No description provided for @libraryTrackRestoredFromBackup.
  ///
  /// In en, this message translates to:
  /// **'Track #{id} · Restored from backup'**
  String libraryTrackRestoredFromBackup(Object id);

  /// No description provided for @libraryTrackSources.
  ///
  /// In en, this message translates to:
  /// **'Track Sources'**
  String get libraryTrackSources;

  /// No description provided for @libraryTrackWritten.
  ///
  /// In en, this message translates to:
  /// **'Track #{id} · Written'**
  String libraryTrackWritten(Object id);

  /// No description provided for @libraryTracks.
  ///
  /// In en, this message translates to:
  /// **'{trackCount} tracks'**
  String libraryTracks(Object trackCount);

  /// No description provided for @libraryTracksInLibrary.
  ///
  /// In en, this message translates to:
  /// **'{tracks} tracks in library'**
  String libraryTracksInLibrary(Object tracks);

  /// No description provided for @libraryTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get libraryTryAgain;

  /// No description provided for @libraryUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get libraryUndo;

  /// No description provided for @libraryUnknownTitle.
  ///
  /// In en, this message translates to:
  /// **'Unknown Title'**
  String get libraryUnknownTitle;

  /// No description provided for @libraryUnlike.
  ///
  /// In en, this message translates to:
  /// **'Unlike'**
  String get libraryUnlike;

  /// No description provided for @libraryUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Unreachable'**
  String get libraryUnreachable;

  /// No description provided for @libraryUnreadableFiles.
  ///
  /// In en, this message translates to:
  /// **'Unreadable Files'**
  String get libraryUnreadableFiles;

  /// No description provided for @libraryView.
  ///
  /// In en, this message translates to:
  /// **'View: {current}'**
  String libraryView(Object current);

  /// No description provided for @libraryWillRemoveLowerQualityCopies.
  ///
  /// In en, this message translates to:
  /// **'Will remove {length} lower-quality copies (~{totalBytes}):'**
  String libraryWillRemoveLowerQualityCopies(Object length, Object totalBytes);

  /// No description provided for @libraryWrite.
  ///
  /// In en, this message translates to:
  /// **'Write'**
  String get libraryWrite;

  /// No description provided for @libraryWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Write Failed'**
  String get libraryWriteFailed;

  /// No description provided for @libraryWriteFailed2.
  ///
  /// In en, this message translates to:
  /// **'Write failed'**
  String get libraryWriteFailed2;

  /// No description provided for @libraryWriteToAudioFile.
  ///
  /// In en, this message translates to:
  /// **'Write to Audio File?'**
  String get libraryWriteToAudioFile;

  /// No description provided for @libraryWriteToFile.
  ///
  /// In en, this message translates to:
  /// **'Write to File'**
  String get libraryWriteToFile;

  /// No description provided for @libraryWrittenToFile.
  ///
  /// In en, this message translates to:
  /// **'Written to File'**
  String get libraryWrittenToFile;

  /// No description provided for @libraryYear.
  ///
  /// In en, this message translates to:
  /// **'Year: {error}'**
  String libraryYear(Object error);

  /// No description provided for @libraryYearMustBeN1000N9999.
  ///
  /// In en, this message translates to:
  /// **'Year must be 1000–9999'**
  String get libraryYearMustBeN1000N9999;

  /// No description provided for @libraryYourLibraryIsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your Library Is Empty'**
  String get libraryYourLibraryIsEmpty;

  /// No description provided for @librarytext.
  ///
  /// In en, this message translates to:
  /// **'{failed}: {detail}'**
  String librarytext(Object failed, Object detail);

  /// No description provided for @miniPlayerMuteScrollToAdjust.
  ///
  /// In en, this message translates to:
  /// **'Mute · {volume}% (scroll to adjust)'**
  String miniPlayerMuteScrollToAdjust(Object volume);

  /// No description provided for @miniPlayerRemoveFromLiked.
  ///
  /// In en, this message translates to:
  /// **'Remove from Liked'**
  String get miniPlayerRemoveFromLiked;

  /// No description provided for @miniPlayerShowPanoramicCover.
  ///
  /// In en, this message translates to:
  /// **'Show panoramic cover'**
  String get miniPlayerShowPanoramicCover;

  /// No description provided for @miniPlayerShowSquareCover.
  ///
  /// In en, this message translates to:
  /// **'Show square cover'**
  String get miniPlayerShowSquareCover;

  /// No description provided for @miniPlayerUnmuteScrollToAdjust.
  ///
  /// In en, this message translates to:
  /// **'Unmute (scroll to adjust)'**
  String get miniPlayerUnmuteScrollToAdjust;

  /// No description provided for @nowPlayingAiTranslateLyricsHoldFor.
  ///
  /// In en, this message translates to:
  /// **'AI translate lyrics (hold for options)'**
  String get nowPlayingAiTranslateLyricsHoldFor;

  /// No description provided for @nowPlayingAiTranslationFailedConfigureIn.
  ///
  /// In en, this message translates to:
  /// **'AI translation failed (configure in Settings → Advanced → AI Lyrics Translation): {reason}'**
  String nowPlayingAiTranslationFailedConfigureIn(Object reason);

  /// No description provided for @nowPlayingAlbumOptional.
  ///
  /// In en, this message translates to:
  /// **'Album (optional)'**
  String get nowPlayingAlbumOptional;

  /// No description provided for @nowPlayingAlsoApplyToTheEntire.
  ///
  /// In en, this message translates to:
  /// **'Also apply to the entire album'**
  String get nowPlayingAlsoApplyToTheEntire;

  /// No description provided for @nowPlayingApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get nowPlayingApply;

  /// No description provided for @nowPlayingArtistOptional.
  ///
  /// In en, this message translates to:
  /// **'Artist (optional)'**
  String get nowPlayingArtistOptional;

  /// No description provided for @nowPlayingArtworkSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Artwork search failed: {e}'**
  String nowPlayingArtworkSearchFailed(Object e);

  /// No description provided for @nowPlayingBackToArtwork.
  ///
  /// In en, this message translates to:
  /// **'Back to artwork'**
  String get nowPlayingBackToArtwork;

  /// No description provided for @nowPlayingBackToCurrent.
  ///
  /// In en, this message translates to:
  /// **'Back to current'**
  String get nowPlayingBackToCurrent;

  /// No description provided for @nowPlayingBackToStandardPlayer.
  ///
  /// In en, this message translates to:
  /// **'Back to standard player'**
  String get nowPlayingBackToStandardPlayer;

  /// No description provided for @nowPlayingBacking.
  ///
  /// In en, this message translates to:
  /// **'Backing'**
  String get nowPlayingBacking;

  /// No description provided for @nowPlayingChangeAudioSource.
  ///
  /// In en, this message translates to:
  /// **'Change audio source'**
  String get nowPlayingChangeAudioSource;

  /// No description provided for @nowPlayingChars.
  ///
  /// In en, this message translates to:
  /// **'{length} chars'**
  String nowPlayingChars(Object length);

  /// No description provided for @nowPlayingChooseAnArtist.
  ///
  /// In en, this message translates to:
  /// **'Choose an artist'**
  String get nowPlayingChooseAnArtist;

  /// No description provided for @nowPlayingChorus.
  ///
  /// In en, this message translates to:
  /// **'Chorus'**
  String get nowPlayingChorus;

  /// No description provided for @nowPlayingCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed: {e}'**
  String nowPlayingCopyFailed(Object e);

  /// No description provided for @nowPlayingCopyLyrics.
  ///
  /// In en, this message translates to:
  /// **'Copy Lyrics'**
  String get nowPlayingCopyLyrics;

  /// No description provided for @nowPlayingCopyTrackInfo.
  ///
  /// In en, this message translates to:
  /// **'Copy Track Info'**
  String get nowPlayingCopyTrackInfo;

  /// No description provided for @nowPlayingCouldNotLoadLyricsVersions.
  ///
  /// In en, this message translates to:
  /// **'Could not load lyrics versions. Please retry.'**
  String get nowPlayingCouldNotLoadLyricsVersions;

  /// No description provided for @nowPlayingCouldNotSwitchLyricsPlease.
  ///
  /// In en, this message translates to:
  /// **'Could not switch lyrics. Please retry.'**
  String get nowPlayingCouldNotSwitchLyricsPlease;

  /// No description provided for @nowPlayingCoverArt.
  ///
  /// In en, this message translates to:
  /// **'Cover art'**
  String get nowPlayingCoverArt;

  /// No description provided for @nowPlayingCoverWall.
  ///
  /// In en, this message translates to:
  /// **'Cover Wall'**
  String get nowPlayingCoverWall;

  /// No description provided for @nowPlayingCurrentCoverSet.
  ///
  /// In en, this message translates to:
  /// **'Current cover set'**
  String get nowPlayingCurrentCoverSet;

  /// No description provided for @nowPlayingEditArtwork.
  ///
  /// In en, this message translates to:
  /// **'Edit Artwork'**
  String get nowPlayingEditArtwork;

  /// No description provided for @nowPlayingEditLyrics.
  ///
  /// In en, this message translates to:
  /// **'Edit Lyrics'**
  String get nowPlayingEditLyrics;

  /// No description provided for @nowPlayingEmbedded.
  ///
  /// In en, this message translates to:
  /// **'Embedded'**
  String get nowPlayingEmbedded;

  /// No description provided for @nowPlayingExclusiveModeBypassesTheSystem.
  ///
  /// In en, this message translates to:
  /// **'Exclusive mode: bypasses the system mixer'**
  String get nowPlayingExclusiveModeBypassesTheSystem;

  /// No description provided for @nowPlayingExistingVersions.
  ///
  /// In en, this message translates to:
  /// **'Existing versions'**
  String get nowPlayingExistingVersions;

  /// No description provided for @nowPlayingFailedToAdjustLyricsOffset.
  ///
  /// In en, this message translates to:
  /// **'Failed to adjust lyrics offset: {e}'**
  String nowPlayingFailedToAdjustLyricsOffset(Object e);

  /// No description provided for @nowPlayingFailedToCopyLyrics.
  ///
  /// In en, this message translates to:
  /// **'Failed to copy lyrics: {e}'**
  String nowPlayingFailedToCopyLyrics(Object e);

  /// No description provided for @nowPlayingFailedToLoadCoverWall.
  ///
  /// In en, this message translates to:
  /// **'Failed to load cover wall'**
  String get nowPlayingFailedToLoadCoverWall;

  /// No description provided for @nowPlayingFailedToOpenArtist.
  ///
  /// In en, this message translates to:
  /// **'Failed to open artist: {error}'**
  String nowPlayingFailedToOpenArtist(Object error);

  /// No description provided for @nowPlayingFetchEditArtwork.
  ///
  /// In en, this message translates to:
  /// **'Fetch & Edit Artwork'**
  String get nowPlayingFetchEditArtwork;

  /// No description provided for @nowPlayingFindLyricsVersions.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics versions'**
  String get nowPlayingFindLyricsVersions;

  /// No description provided for @nowPlayingFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get nowPlayingFormat;

  /// No description provided for @nowPlayingGlobalOffset.
  ///
  /// In en, this message translates to:
  /// **'Global offset'**
  String get nowPlayingGlobalOffset;

  /// No description provided for @nowPlayingHideAiTranslationHoldFor.
  ///
  /// In en, this message translates to:
  /// **'Hide AI translation (hold for menu)'**
  String get nowPlayingHideAiTranslationHoldFor;

  /// No description provided for @nowPlayingHideCoverWall.
  ///
  /// In en, this message translates to:
  /// **'Hide Cover Wall'**
  String get nowPlayingHideCoverWall;

  /// No description provided for @nowPlayingImageUrl.
  ///
  /// In en, this message translates to:
  /// **'Image URL'**
  String get nowPlayingImageUrl;

  /// No description provided for @nowPlayingLyricsAreNotSyncedWith.
  ///
  /// In en, this message translates to:
  /// **'Lyrics are not synced with playback'**
  String get nowPlayingLyricsAreNotSyncedWith;

  /// No description provided for @nowPlayingLyricsContent.
  ///
  /// In en, this message translates to:
  /// **'Lyrics content'**
  String get nowPlayingLyricsContent;

  /// No description provided for @nowPlayingLyricsContentCannotBeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Lyrics content cannot be empty'**
  String get nowPlayingLyricsContentCannotBeEmpty;

  /// No description provided for @nowPlayingLyricsCopied.
  ///
  /// In en, this message translates to:
  /// **'Lyrics copied'**
  String get nowPlayingLyricsCopied;

  /// No description provided for @nowPlayingLyricsLookupFailedCheckYour.
  ///
  /// In en, this message translates to:
  /// **'Lyrics lookup failed. Check your connection and retry.'**
  String get nowPlayingLyricsLookupFailedCheckYour;

  /// No description provided for @nowPlayingLyricsN0N5sEarlier.
  ///
  /// In en, this message translates to:
  /// **'Lyrics 0.5s earlier'**
  String get nowPlayingLyricsN0N5sEarlier;

  /// No description provided for @nowPlayingLyricsN0N5sLater.
  ///
  /// In en, this message translates to:
  /// **'Lyrics 0.5s later'**
  String get nowPlayingLyricsN0N5sLater;

  /// No description provided for @nowPlayingLyricsOffset.
  ///
  /// In en, this message translates to:
  /// **'Lyrics offset {label}'**
  String nowPlayingLyricsOffset(Object label);

  /// No description provided for @nowPlayingLyricsPreview.
  ///
  /// In en, this message translates to:
  /// **'Lyrics preview'**
  String get nowPlayingLyricsPreview;

  /// No description provided for @nowPlayingLyricsSourceIsBusyPlease.
  ///
  /// In en, this message translates to:
  /// **'Lyrics source is busy. Please retry later.'**
  String get nowPlayingLyricsSourceIsBusyPlease;

  /// No description provided for @nowPlayingLyricsVersionsRefreshedYourCurrent.
  ///
  /// In en, this message translates to:
  /// **'Lyrics versions refreshed. Your current selection is preserved.'**
  String get nowPlayingLyricsVersionsRefreshedYourCurrent;

  /// No description provided for @nowPlayingLyricsWillAppearOncePlayback.
  ///
  /// In en, this message translates to:
  /// **'Lyrics will appear once playback starts'**
  String get nowPlayingLyricsWillAppearOncePlayback;

  /// No description provided for @nowPlayingManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get nowPlayingManual;

  /// No description provided for @nowPlayingMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get nowPlayingMoreActions;

  /// No description provided for @nowPlayingN00N01N00FirstLine.
  ///
  /// In en, this message translates to:
  /// **'[00:01.00]First line\n[00:05.00]Second line'**
  String get nowPlayingN00N01N00FirstLine;

  /// No description provided for @nowPlayingNetease.
  ///
  /// In en, this message translates to:
  /// **'NetEase'**
  String get nowPlayingNetease;

  /// No description provided for @nowPlayingNext.
  ///
  /// In en, this message translates to:
  /// **'Next · {text}'**
  String nowPlayingNext(Object text);

  /// No description provided for @nowPlayingNext2.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get nowPlayingNext2;

  /// No description provided for @nowPlayingNoAlbumsInLibraryYet.
  ///
  /// In en, this message translates to:
  /// **'No albums in library yet'**
  String get nowPlayingNoAlbumsInLibraryYet;

  /// No description provided for @nowPlayingNoAutomaticMatchSelectA.
  ///
  /// In en, this message translates to:
  /// **'No automatic match. Select a candidate below if available.'**
  String get nowPlayingNoAutomaticMatchSelectA;

  /// No description provided for @nowPlayingNoCoverYet.
  ///
  /// In en, this message translates to:
  /// **'No cover yet'**
  String get nowPlayingNoCoverYet;

  /// No description provided for @nowPlayingNoEnabledSourcePlugins.
  ///
  /// In en, this message translates to:
  /// **'No enabled source plugins'**
  String get nowPlayingNoEnabledSourcePlugins;

  /// No description provided for @nowPlayingNoLyricsForThisTrack.
  ///
  /// In en, this message translates to:
  /// **'No lyrics for this track'**
  String get nowPlayingNoLyricsForThisTrack;

  /// No description provided for @nowPlayingNoLyricsSelectedCheckAvailable.
  ///
  /// In en, this message translates to:
  /// **'No lyrics selected. Check available versions or search again.'**
  String get nowPlayingNoLyricsSelectedCheckAvailable;

  /// No description provided for @nowPlayingNoMatchingCoversFoundTry.
  ///
  /// In en, this message translates to:
  /// **'No matching covers found. Try adjusting keywords or upload a local image.'**
  String get nowPlayingNoMatchingCoversFoundTry;

  /// No description provided for @nowPlayingNoMatchingVersions.
  ///
  /// In en, this message translates to:
  /// **'No matching versions'**
  String get nowPlayingNoMatchingVersions;

  /// No description provided for @nowPlayingNoPlayableMatches.
  ///
  /// In en, this message translates to:
  /// **'No playable matches'**
  String get nowPlayingNoPlayableMatches;

  /// No description provided for @nowPlayingNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now Playing'**
  String get nowPlayingNowPlaying;

  /// No description provided for @nowPlayingOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get nowPlayingOnline;

  /// No description provided for @nowPlayingPasteImageUrl.
  ///
  /// In en, this message translates to:
  /// **'Paste image URL'**
  String get nowPlayingPasteImageUrl;

  /// No description provided for @nowPlayingPasteLrcEnhancedLrcTtml.
  ///
  /// In en, this message translates to:
  /// **'Paste LRC / Enhanced LRC / TTML, or write plain text. Takes effect immediately as the \"manual\" version.'**
  String get nowPlayingPasteLrcEnhancedLrcTtml;

  /// No description provided for @nowPlayingPlainText.
  ///
  /// In en, this message translates to:
  /// **'Plain text'**
  String get nowPlayingPlainText;

  /// No description provided for @nowPlayingPlayAlbum.
  ///
  /// In en, this message translates to:
  /// **'Play album {title}'**
  String nowPlayingPlayAlbum(Object title);

  /// No description provided for @nowPlayingPositiveValuesMakeLyricsAppear.
  ///
  /// In en, this message translates to:
  /// **'Positive values make lyrics appear earlier, matching LRC [offset:].'**
  String get nowPlayingPositiveValuesMakeLyricsAppear;

  /// No description provided for @nowPlayingPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get nowPlayingPreview;

  /// No description provided for @nowPlayingPreviewArtwork.
  ///
  /// In en, this message translates to:
  /// **'Preview Artwork'**
  String get nowPlayingPreviewArtwork;

  /// No description provided for @nowPlayingPreviewLyrics.
  ///
  /// In en, this message translates to:
  /// **'Preview lyrics'**
  String get nowPlayingPreviewLyrics;

  /// No description provided for @nowPlayingPreviewing.
  ///
  /// In en, this message translates to:
  /// **'Previewing'**
  String get nowPlayingPreviewing;

  /// No description provided for @nowPlayingPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get nowPlayingPrevious;

  /// No description provided for @nowPlayingQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue ({queueLength})'**
  String nowPlayingQueue(Object queueLength);

  /// No description provided for @nowPlayingRateStars.
  ///
  /// In en, this message translates to:
  /// **'Rate ({rating} stars)'**
  String nowPlayingRateStars(Object rating);

  /// No description provided for @nowPlayingRatingStars.
  ///
  /// In en, this message translates to:
  /// **'Rating: {rating} stars'**
  String nowPlayingRatingStars(Object rating);

  /// No description provided for @nowPlayingReTranslate.
  ///
  /// In en, this message translates to:
  /// **'Re-translate'**
  String get nowPlayingReTranslate;

  /// No description provided for @nowPlayingRememberSource.
  ///
  /// In en, this message translates to:
  /// **'Remember source'**
  String get nowPlayingRememberSource;

  /// No description provided for @nowPlayingResetLyricsOffset.
  ///
  /// In en, this message translates to:
  /// **'Reset lyrics offset'**
  String get nowPlayingResetLyricsOffset;

  /// No description provided for @nowPlayingRetryLookup.
  ///
  /// In en, this message translates to:
  /// **'Retry lookup'**
  String get nowPlayingRetryLookup;

  /// No description provided for @nowPlayingSavedSource.
  ///
  /// In en, this message translates to:
  /// **'Saved source'**
  String get nowPlayingSavedSource;

  /// No description provided for @nowPlayingSearchByTitleAndArtist.
  ///
  /// In en, this message translates to:
  /// **'Search by title and artist'**
  String get nowPlayingSearchByTitleAndArtist;

  /// No description provided for @nowPlayingSearchFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Retry'**
  String get nowPlayingSearchFailedRetry;

  /// No description provided for @nowPlayingSearchOnlineCovers.
  ///
  /// In en, this message translates to:
  /// **'Search Online Covers'**
  String get nowPlayingSearchOnlineCovers;

  /// No description provided for @nowPlayingSearchOnlineCoversUploadA.
  ///
  /// In en, this message translates to:
  /// **'Search online covers, upload a local image, or paste an image URL. Saved locally without modifying audio files.'**
  String get nowPlayingSearchOnlineCoversUploadA;

  /// No description provided for @nowPlayingSearchVersions.
  ///
  /// In en, this message translates to:
  /// **'Search versions'**
  String get nowPlayingSearchVersions;

  /// No description provided for @nowPlayingSearchingForLyrics.
  ///
  /// In en, this message translates to:
  /// **'Searching for lyrics…'**
  String get nowPlayingSearchingForLyrics;

  /// No description provided for @nowPlayingShowAiTranslationHoldFor.
  ///
  /// In en, this message translates to:
  /// **'Show AI translation (hold for menu)'**
  String get nowPlayingShowAiTranslationHoldFor;

  /// No description provided for @nowPlayingSidecar.
  ///
  /// In en, this message translates to:
  /// **'Local File'**
  String get nowPlayingSidecar;

  /// No description provided for @nowPlayingSomethingWentWrongWhileFetching.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong while fetching lyrics'**
  String get nowPlayingSomethingWentWrongWhileFetching;

  /// No description provided for @nowPlayingSongTitle.
  ///
  /// In en, this message translates to:
  /// **'Song title'**
  String get nowPlayingSongTitle;

  /// No description provided for @nowPlayingSpeedABLoopChapters.
  ///
  /// In en, this message translates to:
  /// **'Speed ({speedTag}×), A-B Loop & Chapters'**
  String nowPlayingSpeedABLoopChapters(Object speedTag);

  /// No description provided for @nowPlayingSpeedABLoopChapters2.
  ///
  /// In en, this message translates to:
  /// **'Speed, A-B Loop & Chapters'**
  String get nowPlayingSpeedABLoopChapters2;

  /// No description provided for @nowPlayingSpeedPlaybackToolsTapTo.
  ///
  /// In en, this message translates to:
  /// **'Speed & playback tools (tap to adjust speed, skip silence, or view chapters)'**
  String get nowPlayingSpeedPlaybackToolsTapTo;

  /// No description provided for @nowPlayingTapToPlayOrPause.
  ///
  /// In en, this message translates to:
  /// **'Tap to play or pause, swipe left or right to skip, long press to open queue'**
  String get nowPlayingTapToPlayOrPause;

  /// No description provided for @nowPlayingThisLyricsVersionCannotBe.
  ///
  /// In en, this message translates to:
  /// **'This lyrics version cannot be previewed.'**
  String get nowPlayingThisLyricsVersionCannotBe;

  /// No description provided for @nowPlayingTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get nowPlayingTitle;

  /// No description provided for @nowPlayingTitleOrArtist.
  ///
  /// In en, this message translates to:
  /// **'Title or artist'**
  String get nowPlayingTitleOrArtist;

  /// No description provided for @nowPlayingTrackDial.
  ///
  /// In en, this message translates to:
  /// **'Track dial'**
  String get nowPlayingTrackDial;

  /// No description provided for @nowPlayingTrackInfoCopied.
  ///
  /// In en, this message translates to:
  /// **'Track info copied'**
  String get nowPlayingTrackInfoCopied;

  /// No description provided for @nowPlayingTrackSource.
  ///
  /// In en, this message translates to:
  /// **'Track source: {quality}'**
  String nowPlayingTrackSource(Object quality);

  /// No description provided for @nowPlayingTranslatedCached.
  ///
  /// In en, this message translates to:
  /// **'Translated ({model}, cached)'**
  String nowPlayingTranslatedCached(Object model);

  /// No description provided for @nowPlayingTranslationSettings.
  ///
  /// In en, this message translates to:
  /// **'Translation Settings…'**
  String get nowPlayingTranslationSettings;

  /// No description provided for @nowPlayingUploadImage.
  ///
  /// In en, this message translates to:
  /// **'Upload Image'**
  String get nowPlayingUploadImage;

  /// No description provided for @nowPlayingUseDefault.
  ///
  /// In en, this message translates to:
  /// **'Use default'**
  String get nowPlayingUseDefault;

  /// No description provided for @nowPlayingUseThisCover.
  ///
  /// In en, this message translates to:
  /// **'Use This Cover'**
  String get nowPlayingUseThisCover;

  /// No description provided for @nowPlayingViewAlbum.
  ///
  /// In en, this message translates to:
  /// **'View album {album}'**
  String nowPlayingViewAlbum(Object album);

  /// No description provided for @nowPlayingViewArtist.
  ///
  /// In en, this message translates to:
  /// **'View artist {artistNames}'**
  String nowPlayingViewArtist(Object artistNames);

  /// No description provided for @nowPlayingViewSources.
  ///
  /// In en, this message translates to:
  /// **'View Sources'**
  String get nowPlayingViewSources;

  /// No description provided for @nowPlayingWordByWord.
  ///
  /// In en, this message translates to:
  /// **'Word-by-word'**
  String get nowPlayingWordByWord;

  /// No description provided for @playerAddToQueue.
  ///
  /// In en, this message translates to:
  /// **'Add to Queue'**
  String get playerAddToQueue;

  /// No description provided for @playerAfterCurrent.
  ///
  /// In en, this message translates to:
  /// **'After Current'**
  String get playerAfterCurrent;

  /// No description provided for @playerCheckingQueue.
  ///
  /// In en, this message translates to:
  /// **'Checking Queue'**
  String get playerCheckingQueue;

  /// No description provided for @playerClearFilter.
  ///
  /// In en, this message translates to:
  /// **'Clear filter'**
  String get playerClearFilter;

  /// No description provided for @playerClearQueue.
  ///
  /// In en, this message translates to:
  /// **'Clear Queue'**
  String get playerClearQueue;

  /// No description provided for @playerClearTheQueue.
  ///
  /// In en, this message translates to:
  /// **'Clear the queue?'**
  String get playerClearTheQueue;

  /// No description provided for @playerClearUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Clear Upcoming'**
  String get playerClearUpcoming;

  /// No description provided for @playerClearUpcomingTracks.
  ///
  /// In en, this message translates to:
  /// **'Clear upcoming tracks?'**
  String get playerClearUpcomingTracks;

  /// No description provided for @playerClearedWithFailures.
  ///
  /// In en, this message translates to:
  /// **'Cleared with {failed} failures'**
  String playerClearedWithFailures(Object failed);

  /// No description provided for @playerCloseQueue.
  ///
  /// In en, this message translates to:
  /// **'Close queue'**
  String get playerCloseQueue;

  /// No description provided for @playerCopiedFirstOfTracks.
  ///
  /// In en, this message translates to:
  /// **'Copied first {limit} of {length} tracks'**
  String playerCopiedFirstOfTracks(Object limit, Object length);

  /// No description provided for @playerCopiedQueueTracks.
  ///
  /// In en, this message translates to:
  /// **'Copied {length} queue tracks'**
  String playerCopiedQueueTracks(Object length);

  /// No description provided for @playerCopyQueue.
  ///
  /// In en, this message translates to:
  /// **'Copy Queue'**
  String get playerCopyQueue;

  /// No description provided for @playerCouldNotOpenTheVideo.
  ///
  /// In en, this message translates to:
  /// **'Could not open the video. Please try again.'**
  String get playerCouldNotOpenTheVideo;

  /// No description provided for @playerCouldntAddToQueue.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t add to queue'**
  String get playerCouldntAddToQueue;

  /// No description provided for @playerCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom ({displayLabel})…'**
  String playerCustom(Object displayLabel);

  /// No description provided for @playerCustomDuration.
  ///
  /// In en, this message translates to:
  /// **'Custom duration…'**
  String get playerCustomDuration;

  /// No description provided for @playerCustomSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Custom Sleep Timer'**
  String get playerCustomSleepTimer;

  /// No description provided for @playerDeleted.
  ///
  /// In en, this message translates to:
  /// **'(Deleted)'**
  String get playerDeleted;

  /// No description provided for @playerDisableExclusiveMode.
  ///
  /// In en, this message translates to:
  /// **'Disable exclusive mode'**
  String get playerDisableExclusiveMode;

  /// No description provided for @playerDragToReorder.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get playerDragToReorder;

  /// No description provided for @playerDurationMinutesN1N480.
  ///
  /// In en, this message translates to:
  /// **'Duration (minutes, 1–480)'**
  String get playerDurationMinutesN1N480;

  /// No description provided for @playerEnableExclusiveMode.
  ///
  /// In en, this message translates to:
  /// **'Enable exclusive mode'**
  String get playerEnableExclusiveMode;

  /// No description provided for @playerEnableSmartShuffle.
  ///
  /// In en, this message translates to:
  /// **'Enable smart shuffle'**
  String get playerEnableSmartShuffle;

  /// No description provided for @playerEndOfTrack.
  ///
  /// In en, this message translates to:
  /// **'End of Track'**
  String get playerEndOfTrack;

  /// No description provided for @playerExtendN15Min.
  ///
  /// In en, this message translates to:
  /// **'Extend 15 min'**
  String get playerExtendN15Min;

  /// No description provided for @playerExtendN5Min.
  ///
  /// In en, this message translates to:
  /// **'Extend 5 min'**
  String get playerExtendN5Min;

  /// No description provided for @playerFailedToCheckQueue.
  ///
  /// In en, this message translates to:
  /// **'Failed to check queue: {e}'**
  String playerFailedToCheckQueue(Object e);

  /// No description provided for @playerFailedToClearQueue.
  ///
  /// In en, this message translates to:
  /// **'Failed to clear queue: {e}'**
  String playerFailedToClearQueue(Object e);

  /// No description provided for @playerFailedToCopyQueue.
  ///
  /// In en, this message translates to:
  /// **'Failed to copy queue: {e}'**
  String playerFailedToCopyQueue(Object e);

  /// No description provided for @playerFailedToLoadQueue.
  ///
  /// In en, this message translates to:
  /// **'Failed to load queue'**
  String get playerFailedToLoadQueue;

  /// No description provided for @playerFailedToLoadQueueRetry.
  ///
  /// In en, this message translates to:
  /// **'Failed to load queue. Retry'**
  String get playerFailedToLoadQueueRetry;

  /// No description provided for @playerFailedToOpenAlbum.
  ///
  /// In en, this message translates to:
  /// **'Failed to open album: {e}'**
  String playerFailedToOpenAlbum(Object e);

  /// No description provided for @playerFailedToOpenArtist.
  ///
  /// In en, this message translates to:
  /// **'Failed to open artist: {e}'**
  String playerFailedToOpenArtist(Object e);

  /// No description provided for @playerFailedToReadQueue.
  ///
  /// In en, this message translates to:
  /// **'Failed to read queue: {error}'**
  String playerFailedToReadQueue(Object error);

  /// No description provided for @playerFailedToSavePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Failed to save playlist: {e}'**
  String playerFailedToSavePlaylist(Object e);

  /// No description provided for @playerFailedToShuffleQueue.
  ///
  /// In en, this message translates to:
  /// **'Failed to shuffle queue: {e}'**
  String playerFailedToShuffleQueue(Object e);

  /// No description provided for @playerFailedToSwitchOutputDevice.
  ///
  /// In en, this message translates to:
  /// **'Failed to switch output device'**
  String get playerFailedToSwitchOutputDevice;

  /// No description provided for @playerFailedToSwitchOutputMode.
  ///
  /// In en, this message translates to:
  /// **'Failed to switch output mode'**
  String get playerFailedToSwitchOutputMode;

  /// No description provided for @playerFilterQueue.
  ///
  /// In en, this message translates to:
  /// **'Filter queue'**
  String get playerFilterQueue;

  /// No description provided for @playerFindInQueue.
  ///
  /// In en, this message translates to:
  /// **'Find in Queue'**
  String get playerFindInQueue;

  /// No description provided for @playerForwardN30Seconds.
  ///
  /// In en, this message translates to:
  /// **'Forward 30 seconds'**
  String get playerForwardN30Seconds;

  /// No description provided for @playerFullscreenStageF11.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen Stage (F11)'**
  String get playerFullscreenStageF11;

  /// No description provided for @playerJumpToNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Jump to Now Playing'**
  String get playerJumpToNowPlaying;

  /// No description provided for @playerM.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String playerM(Object minutes);

  /// No description provided for @playerMin.
  ///
  /// In en, this message translates to:
  /// **'{mins} min'**
  String playerMin(Object mins);

  /// No description provided for @playerMin2.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get playerMin2;

  /// No description provided for @playerMin3.
  ///
  /// In en, this message translates to:
  /// **'{m} min'**
  String playerMin3(Object m);

  /// No description provided for @playerMiniPlayerTapToOpen.
  ///
  /// In en, this message translates to:
  /// **'Mini player, tap to open Now Playing, swipe left or right to skip'**
  String get playerMiniPlayerTapToOpen;

  /// No description provided for @playerMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get playerMoveDown;

  /// No description provided for @playerMoveToBottom.
  ///
  /// In en, this message translates to:
  /// **'Move to bottom'**
  String get playerMoveToBottom;

  /// No description provided for @playerMoveToNext.
  ///
  /// In en, this message translates to:
  /// **'Move to Next'**
  String get playerMoveToNext;

  /// No description provided for @playerMoveToTop.
  ///
  /// In en, this message translates to:
  /// **'Move to top'**
  String get playerMoveToTop;

  /// No description provided for @playerMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get playerMoveUp;

  /// No description provided for @playerN15Min.
  ///
  /// In en, this message translates to:
  /// **'15 min'**
  String get playerN15Min;

  /// No description provided for @playerN30Min.
  ///
  /// In en, this message translates to:
  /// **'30 min'**
  String get playerN30Min;

  /// No description provided for @playerN60Min.
  ///
  /// In en, this message translates to:
  /// **'60 min'**
  String get playerN60Min;

  /// No description provided for @playerN90Min.
  ///
  /// In en, this message translates to:
  /// **'90 min'**
  String get playerN90Min;

  /// No description provided for @playerNoDuplicateQueueTracks.
  ///
  /// In en, this message translates to:
  /// **'No duplicate queue tracks'**
  String get playerNoDuplicateQueueTracks;

  /// No description provided for @playerNoMatchingTracks.
  ///
  /// In en, this message translates to:
  /// **'No matching tracks'**
  String get playerNoMatchingTracks;

  /// No description provided for @playerNoTracksCouldBeSaved.
  ///
  /// In en, this message translates to:
  /// **'No tracks could be saved'**
  String get playerNoTracksCouldBeSaved;

  /// No description provided for @playerNoUpcomingTracks.
  ///
  /// In en, this message translates to:
  /// **'No upcoming tracks'**
  String get playerNoUpcomingTracks;

  /// No description provided for @playerNoVideoForThisTrack.
  ///
  /// In en, this message translates to:
  /// **'No video for this track'**
  String get playerNoVideoForThisTrack;

  /// No description provided for @playerNotEnoughUpcomingTracks.
  ///
  /// In en, this message translates to:
  /// **'Not enough upcoming tracks'**
  String get playerNotEnoughUpcomingTracks;

  /// No description provided for @playerOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get playerOpenInBrowser;

  /// No description provided for @playerOpenNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Open Now Playing'**
  String get playerOpenNowPlaying;

  /// No description provided for @playerOpenVideoInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open video in browser'**
  String get playerOpenVideoInBrowser;

  /// No description provided for @playerPlayNext.
  ///
  /// In en, this message translates to:
  /// **'Play Next'**
  String get playerPlayNext;

  /// No description provided for @playerPlaybackProgress.
  ///
  /// In en, this message translates to:
  /// **'Playback progress'**
  String get playerPlaybackProgress;

  /// No description provided for @playerQueueActions.
  ///
  /// In en, this message translates to:
  /// **'Queue actions'**
  String get playerQueueActions;

  /// No description provided for @playerQueueChangedSelectTheTrack.
  ///
  /// In en, this message translates to:
  /// **'Queue changed. Select the track again.'**
  String get playerQueueChangedSelectTheTrack;

  /// No description provided for @playerQueueInfo.
  ///
  /// In en, this message translates to:
  /// **'Queue Info'**
  String get playerQueueInfo;

  /// No description provided for @playerQueueIsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Queue is empty'**
  String get playerQueueIsEmpty;

  /// No description provided for @playerRandomShuffleTapToTurn.
  ///
  /// In en, this message translates to:
  /// **'Random shuffle (tap to turn off)'**
  String get playerRandomShuffleTapToTurn;

  /// No description provided for @playerRemoveDuplicateTracks.
  ///
  /// In en, this message translates to:
  /// **'Remove duplicate tracks?'**
  String get playerRemoveDuplicateTracks;

  /// No description provided for @playerRemoveFromQueue.
  ///
  /// In en, this message translates to:
  /// **'Remove from Queue'**
  String get playerRemoveFromQueue;

  /// No description provided for @playerRemovedDuplicateEntries.
  ///
  /// In en, this message translates to:
  /// **'Removed {removed} duplicate entries'**
  String playerRemovedDuplicateEntries(Object removed);

  /// No description provided for @playerRemovedFailed.
  ///
  /// In en, this message translates to:
  /// **'Removed {removed}; {failed} failed'**
  String playerRemovedFailed(Object removed, Object failed);

  /// No description provided for @playerRepeatAll.
  ///
  /// In en, this message translates to:
  /// **'Repeat all'**
  String get playerRepeatAll;

  /// No description provided for @playerRepeatAllTapForRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat all (tap for repeat one)'**
  String get playerRepeatAllTapForRepeat;

  /// No description provided for @playerRepeatOneTapToTurn.
  ///
  /// In en, this message translates to:
  /// **'Repeat one (tap to turn off)'**
  String get playerRepeatOneTapToTurn;

  /// No description provided for @playerReplayN10Seconds.
  ///
  /// In en, this message translates to:
  /// **'Replay 10 seconds'**
  String get playerReplayN10Seconds;

  /// No description provided for @playerSavedTracksTo.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved} tracks to \"{name}\"'**
  String playerSavedTracksTo(Object saved, Object name);

  /// No description provided for @playerSavedTracksToFailed.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved} tracks to \"{name}\"; {failed} failed'**
  String playerSavedTracksToFailed(Object saved, Object name, Object failed);

  /// No description provided for @playerShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get playerShuffle;

  /// No description provided for @playerShuffleUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Shuffle Upcoming'**
  String get playerShuffleUpcoming;

  /// No description provided for @playerShuffleUpcomingTracks.
  ///
  /// In en, this message translates to:
  /// **'Shuffle upcoming tracks?'**
  String get playerShuffleUpcomingTracks;

  /// No description provided for @playerShuffledTracks.
  ///
  /// In en, this message translates to:
  /// **'Shuffled {count} tracks'**
  String playerShuffledTracks(Object count);

  /// No description provided for @playerShuffledWithFailures.
  ///
  /// In en, this message translates to:
  /// **'Shuffled with {failed} failures'**
  String playerShuffledWithFailures(Object failed);

  /// No description provided for @playerSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer: {displayLabel}'**
  String playerSleepTimer(Object displayLabel);

  /// No description provided for @playerSleepTimer2.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get playerSleepTimer2;

  /// No description provided for @playerSleepTimerAboutMinLeft.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer: {displayLabel} (about {minutes} min left)'**
  String playerSleepTimerAboutMinLeft(Object displayLabel, Object minutes);

  /// No description provided for @playerSmartShuffleTapForRandom.
  ///
  /// In en, this message translates to:
  /// **'Smart shuffle (tap for random)'**
  String get playerSmartShuffleTapForRandom;

  /// No description provided for @playerStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get playerStart;

  /// No description provided for @playerSystemDefault.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get playerSystemDefault;

  /// No description provided for @playerTheInAppPlayerIs.
  ///
  /// In en, this message translates to:
  /// **'The in-app player is unavailable; opened in your browser'**
  String get playerTheInAppPlayerIs;

  /// No description provided for @playerTheQueueAndCurrentPlayback.
  ///
  /// In en, this message translates to:
  /// **'The queue and current playback will stop.'**
  String get playerTheQueueAndCurrentPlayback;

  /// No description provided for @playerThisRandomlyReordersTheTracks.
  ///
  /// In en, this message translates to:
  /// **'This randomly reorders the {count} tracks after the current one; playback keeps going.'**
  String playerThisRandomlyReordersTheTracks(Object count);

  /// No description provided for @playerThisRemovesDuplicateEntriesKeeping.
  ///
  /// In en, this message translates to:
  /// **'This removes {length} duplicate entries, keeping the first occurrence of each track; the currently playing track is never removed.'**
  String playerThisRemovesDuplicateEntriesKeeping(Object length);

  /// No description provided for @playerThisRemovesTheTracksAfter.
  ///
  /// In en, this message translates to:
  /// **'This removes the {count} tracks after the current one; playback keeps going.'**
  String playerThisRemovesTheTracksAfter(Object count);

  /// No description provided for @playerThisTrackHasNoAlbum.
  ///
  /// In en, this message translates to:
  /// **'This track has no album'**
  String get playerThisTrackHasNoAlbum;

  /// No description provided for @playerTotalTime.
  ///
  /// In en, this message translates to:
  /// **'Total Time'**
  String get playerTotalTime;

  /// No description provided for @playerTotalTracks.
  ///
  /// In en, this message translates to:
  /// **'Total Tracks'**
  String get playerTotalTracks;

  /// No description provided for @playerTracks.
  ///
  /// In en, this message translates to:
  /// **'{total} tracks'**
  String playerTracks(Object total);

  /// No description provided for @playerTracks2.
  ///
  /// In en, this message translates to:
  /// **'{upcoming} tracks · {upcomingMs}'**
  String playerTracks2(Object upcoming, Object upcomingMs);

  /// No description provided for @playerTracks3.
  ///
  /// In en, this message translates to:
  /// **'{length} tracks'**
  String playerTracks3(Object length);

  /// No description provided for @playerUpcomingTracksCleared.
  ///
  /// In en, this message translates to:
  /// **'Upcoming tracks cleared'**
  String get playerUpcomingTracksCleared;

  /// No description provided for @playerVideoOpenedInTheApp.
  ///
  /// In en, this message translates to:
  /// **'Video opened in the app'**
  String get playerVideoOpenedInTheApp;

  /// No description provided for @playerVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume {v}%'**
  String playerVolume(Object v);

  /// No description provided for @playerWatchVideo.
  ///
  /// In en, this message translates to:
  /// **'Watch video'**
  String get playerWatchVideo;

  /// No description provided for @playlistAutoDetect.
  ///
  /// In en, this message translates to:
  /// **'Auto detect'**
  String get playlistAutoDetect;

  /// No description provided for @playlistBetween.
  ///
  /// In en, this message translates to:
  /// **'Between'**
  String get playlistBetween;

  /// No description provided for @playlistBitDepth.
  ///
  /// In en, this message translates to:
  /// **'Bit Depth'**
  String get playlistBitDepth;

  /// No description provided for @playlistBitrateKbps.
  ///
  /// In en, this message translates to:
  /// **'Bitrate (kbps)'**
  String get playlistBitrateKbps;

  /// No description provided for @playlistChooseAFileOrPaste.
  ///
  /// In en, this message translates to:
  /// **'Choose a file or paste exported content first'**
  String get playlistChooseAFileOrPaste;

  /// No description provided for @playlistChooseFile2.
  ///
  /// In en, this message translates to:
  /// **'Choose file'**
  String get playlistChooseFile2;

  /// No description provided for @playlistCodec.
  ///
  /// In en, this message translates to:
  /// **'Codec'**
  String get playlistCodec;

  /// No description provided for @playlistContains.
  ///
  /// In en, this message translates to:
  /// **'Contains'**
  String get playlistContains;

  /// No description provided for @playlistCouldntLoadRules.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load rules: {e}'**
  String playlistCouldntLoadRules(Object e);

  /// No description provided for @playlistCouldntReadFile.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read file: {e}'**
  String playlistCouldntReadFile(Object e);

  /// No description provided for @playlistDateAdded.
  ///
  /// In en, this message translates to:
  /// **'Date Added'**
  String get playlistDateAdded;

  /// No description provided for @playlistDeselectListedEntries.
  ///
  /// In en, this message translates to:
  /// **'Deselect {visibleCount} listed entries'**
  String playlistDeselectListedEntries(Object visibleCount);

  /// No description provided for @playlistDoesNotContain.
  ///
  /// In en, this message translates to:
  /// **'Does Not Contain'**
  String get playlistDoesNotContain;

  /// No description provided for @playlistDurationMs.
  ///
  /// In en, this message translates to:
  /// **'Duration (ms)'**
  String get playlistDurationMs;

  /// No description provided for @playlistEditFullPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Edit full playlist'**
  String get playlistEditFullPlaylist;

  /// No description provided for @playlistEquals.
  ///
  /// In en, this message translates to:
  /// **'Equals'**
  String get playlistEquals;

  /// No description provided for @playlistExportFormat2.
  ///
  /// In en, this message translates to:
  /// **'Export format'**
  String get playlistExportFormat2;

  /// No description provided for @playlistFailedToReadFile.
  ///
  /// In en, this message translates to:
  /// **'Failed to read file: {e}'**
  String playlistFailedToReadFile(Object e);

  /// No description provided for @playlistFallbackPlaylistNameForCsv.
  ///
  /// In en, this message translates to:
  /// **'Fallback playlist name (for CSV or untitled)'**
  String get playlistFallbackPlaylistNameForCsv;

  /// No description provided for @playlistFolderActions.
  ///
  /// In en, this message translates to:
  /// **'Folder actions'**
  String get playlistFolderActions;

  /// No description provided for @playlistGreaterOrEqual.
  ///
  /// In en, this message translates to:
  /// **'Greater or Equal'**
  String get playlistGreaterOrEqual;

  /// No description provided for @playlistGreaterThan.
  ///
  /// In en, this message translates to:
  /// **'Greater Than'**
  String get playlistGreaterThan;

  /// No description provided for @playlistImportComplete.
  ///
  /// In en, this message translates to:
  /// **'Playlist import complete'**
  String get playlistImportComplete;

  /// No description provided for @playlistImportItunesSpotify.
  ///
  /// In en, this message translates to:
  /// **'Import iTunes / Spotify'**
  String get playlistImportItunesSpotify;

  /// No description provided for @playlistImportItunesSpotifyPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Import iTunes / Spotify playlists'**
  String get playlistImportItunesSpotifyPlaylists;

  /// No description provided for @playlistImportedPlaylistSMatchedTracks.
  ///
  /// In en, this message translates to:
  /// **'Imported {length} playlist(s): matched {totalMatched} / {totalTracks} tracks ({overallRate}%).'**
  String playlistImportedPlaylistSMatchedTracks(
    Object length,
    Object totalMatched,
    Object totalTracks,
    Object overallRate,
  );

  /// No description provided for @playlistIn.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get playlistIn;

  /// No description provided for @playlistLastPlayed.
  ///
  /// In en, this message translates to:
  /// **'Last Played'**
  String get playlistLastPlayed;

  /// No description provided for @playlistLessOrEqual.
  ///
  /// In en, this message translates to:
  /// **'Less or Equal'**
  String get playlistLessOrEqual;

  /// No description provided for @playlistLessThan.
  ///
  /// In en, this message translates to:
  /// **'Less Than'**
  String get playlistLessThan;

  /// No description provided for @playlistLoved.
  ///
  /// In en, this message translates to:
  /// **'Liked'**
  String get playlistLoved;

  /// No description provided for @playlistMatchImport.
  ///
  /// In en, this message translates to:
  /// **'Match & import'**
  String get playlistMatchImport;

  /// No description provided for @playlistMatchesTracksAgainstYourLibrary.
  ///
  /// In en, this message translates to:
  /// **'Matches tracks against your library by title, artist, album, and duration. Supports iTunes XML, Spotify JSON, and Exportify CSV.'**
  String get playlistMatchesTracksAgainstYourLibrary;

  /// No description provided for @playlistMatching.
  ///
  /// In en, this message translates to:
  /// **'Matching…'**
  String get playlistMatching;

  /// No description provided for @playlistMergedFailed.
  ///
  /// In en, this message translates to:
  /// **'Merged {added}; {failed} failed'**
  String playlistMergedFailed(Object added, Object failed);

  /// No description provided for @playlistMergedTracks.
  ///
  /// In en, this message translates to:
  /// **'Merged {added} tracks'**
  String playlistMergedTracks(Object added);

  /// No description provided for @playlistMoveToFolder.
  ///
  /// In en, this message translates to:
  /// **'Move to folder'**
  String get playlistMoveToFolder;

  /// No description provided for @playlistNewFolder.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get playlistNewFolder;

  /// No description provided for @playlistNewPlaylistFolder.
  ///
  /// In en, this message translates to:
  /// **'New playlist folder'**
  String get playlistNewPlaylistFolder;

  /// No description provided for @playlistNoPlaylistsInThisFolder.
  ///
  /// In en, this message translates to:
  /// **'No playlists in this folder'**
  String get playlistNoPlaylistsInThisFolder;

  /// No description provided for @playlistNotEquals.
  ///
  /// In en, this message translates to:
  /// **'Not Equals'**
  String get playlistNotEquals;

  /// No description provided for @playlistNotIn.
  ///
  /// In en, this message translates to:
  /// **'Not In'**
  String get playlistNotIn;

  /// No description provided for @playlistOnlineCollections.
  ///
  /// In en, this message translates to:
  /// **'Online collections'**
  String get playlistOnlineCollections;

  /// No description provided for @playlistOpenFirstPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Open first playlist'**
  String get playlistOpenFirstPlaylist;

  /// No description provided for @playlistPasteClipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste clipboard'**
  String get playlistPasteClipboard;

  /// No description provided for @playlistPickAXmlJsonCsv.
  ///
  /// In en, this message translates to:
  /// **'Pick a .xml / .json / .csv file or paste text here…'**
  String get playlistPickAXmlJsonCsv;

  /// No description provided for @playlistPickItunesSpotifyExportFile.
  ///
  /// In en, this message translates to:
  /// **'Pick iTunes / Spotify export file'**
  String get playlistPickItunesSpotifyExportFile;

  /// No description provided for @playlistPlayCount.
  ///
  /// In en, this message translates to:
  /// **'Play Count'**
  String get playlistPlayCount;

  /// No description provided for @playlistQualityScore.
  ///
  /// In en, this message translates to:
  /// **'Quality Score'**
  String get playlistQualityScore;

  /// No description provided for @playlistRating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get playlistRating;

  /// No description provided for @playlistRemovedEntries.
  ///
  /// In en, this message translates to:
  /// **'Removed {removed} entries'**
  String playlistRemovedEntries(Object removed);

  /// No description provided for @playlistRemovedMissingEntries.
  ///
  /// In en, this message translates to:
  /// **'Removed {removed} missing entries'**
  String playlistRemovedMissingEntries(Object removed);

  /// No description provided for @playlistRenameFolder.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get playlistRenameFolder;

  /// No description provided for @playlistRootNoFolder.
  ///
  /// In en, this message translates to:
  /// **'Root (no folder)'**
  String get playlistRootNoFolder;

  /// No description provided for @playlistSampleRateHz.
  ///
  /// In en, this message translates to:
  /// **'Sample Rate (Hz)'**
  String get playlistSampleRateHz;

  /// No description provided for @playlistSavedTracksTo.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved} tracks to \"{name}\"'**
  String playlistSavedTracksTo(Object saved, Object name);

  /// No description provided for @playlistSavedTracksToFailed.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved} tracks to \"{name}\"; {failed} failed'**
  String playlistSavedTracksToFailed(Object saved, Object name, Object failed);

  /// No description provided for @playlistSelectAllListedEntries.
  ///
  /// In en, this message translates to:
  /// **'Select all {visibleCount} listed entries'**
  String playlistSelectAllListedEntries(Object visibleCount);

  /// No description provided for @playlistSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String playlistSelected(Object count);

  /// No description provided for @playlistUnmatched.
  ///
  /// In en, this message translates to:
  /// **'Unmatched ({length}):'**
  String playlistUnmatched(Object length);

  /// No description provided for @pluginAllInstalledPluginsAreUp.
  ///
  /// In en, this message translates to:
  /// **'All installed plugins are up to date.'**
  String get pluginAllInstalledPluginsAreUp;

  /// No description provided for @pluginAllowAndroidExtension.
  ///
  /// In en, this message translates to:
  /// **'Allow Android extension'**
  String get pluginAllowAndroidExtension;

  /// No description provided for @pluginAllowRunning.
  ///
  /// In en, this message translates to:
  /// **'Allow running {program}'**
  String pluginAllowRunning(Object program);

  /// No description provided for @pluginAndroidNativeExtension.
  ///
  /// In en, this message translates to:
  /// **'Android native extension'**
  String get pluginAndroidNativeExtension;

  /// No description provided for @pluginBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get pluginBack;

  /// No description provided for @pluginBrowseSource.
  ///
  /// In en, this message translates to:
  /// **'Browse Source'**
  String get pluginBrowseSource;

  /// No description provided for @pluginBrowseSourceCatalogs.
  ///
  /// In en, this message translates to:
  /// **'Browse source catalogs'**
  String get pluginBrowseSourceCatalogs;

  /// No description provided for @pluginCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Check failed: {error}'**
  String pluginCheckFailed(Object error);

  /// No description provided for @pluginCheckPluginUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check Plugin Updates'**
  String get pluginCheckPluginUpdates;

  /// No description provided for @pluginCheckingCatalogVersions.
  ///
  /// In en, this message translates to:
  /// **'Checking catalog versions…'**
  String get pluginCheckingCatalogVersions;

  /// No description provided for @pluginClipboardIsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Clipboard is empty'**
  String get pluginClipboardIsEmpty;

  /// No description provided for @pluginConfirmImport.
  ///
  /// In en, this message translates to:
  /// **'Confirm Import'**
  String get pluginConfirmImport;

  /// No description provided for @pluginCopiedLekisRuleShareCode.
  ///
  /// In en, this message translates to:
  /// **'Copied lekis://rule/ share code'**
  String get pluginCopiedLekisRuleShareCode;

  /// No description provided for @pluginCopiedRuleJson.
  ///
  /// In en, this message translates to:
  /// **'Copied rule JSON'**
  String get pluginCopiedRuleJson;

  /// No description provided for @pluginCopyRuleJson.
  ///
  /// In en, this message translates to:
  /// **'Copy Rule JSON'**
  String get pluginCopyRuleJson;

  /// No description provided for @pluginCopyShareCode.
  ///
  /// In en, this message translates to:
  /// **'Copy Share Code'**
  String get pluginCopyShareCode;

  /// No description provided for @pluginCreateDeclarativeRule.
  ///
  /// In en, this message translates to:
  /// **'Create Declarative Rule'**
  String get pluginCreateDeclarativeRule;

  /// No description provided for @pluginDeclarativeRule.
  ///
  /// In en, this message translates to:
  /// **'Declarative Rule'**
  String get pluginDeclarativeRule;

  /// No description provided for @pluginDeclarativeRulesRunZeroArbitrary.
  ///
  /// In en, this message translates to:
  /// **'Declarative rules run zero arbitrary code and are strictly restricted to the HTTPS domains listed below.'**
  String get pluginDeclarativeRulesRunZeroArbitrary;

  /// No description provided for @pluginDesktopOnlyInstallTheProgram.
  ///
  /// In en, this message translates to:
  /// **'Desktop only. Install the program first. It can access local files and the network.'**
  String get pluginDesktopOnlyInstallTheProgram;

  /// No description provided for @pluginEd25519Signed.
  ///
  /// In en, this message translates to:
  /// **'Ed25519 Signed'**
  String get pluginEd25519Signed;

  /// No description provided for @pluginEditRule.
  ///
  /// In en, this message translates to:
  /// **'Edit Rule'**
  String get pluginEditRule;

  /// No description provided for @pluginEnableAMusicSourceIn.
  ///
  /// In en, this message translates to:
  /// **'Enable a music source in plugin settings to browse here.'**
  String get pluginEnableAMusicSourceIn;

  /// No description provided for @pluginEnterASongOrArtist.
  ///
  /// In en, this message translates to:
  /// **'Enter a song or artist to test…'**
  String get pluginEnterASongOrArtist;

  /// No description provided for @pluginFormatJson.
  ///
  /// In en, this message translates to:
  /// **'Format JSON'**
  String get pluginFormatJson;

  /// No description provided for @pluginImportCommunityRule.
  ///
  /// In en, this message translates to:
  /// **'Import Community Rule'**
  String get pluginImportCommunityRule;

  /// No description provided for @pluginInstalledImportWillOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Installed — import will overwrite'**
  String get pluginInstalledImportWillOverwrite;

  /// No description provided for @pluginInvalidSignature.
  ///
  /// In en, this message translates to:
  /// **'Invalid Signature'**
  String get pluginInvalidSignature;

  /// No description provided for @pluginLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get pluginLoadMore;

  /// No description provided for @pluginMetadata.
  ///
  /// In en, this message translates to:
  /// **'Metadata'**
  String get pluginMetadata;

  /// No description provided for @pluginMygoCompatibilitySearchPublicCollections.
  ///
  /// In en, this message translates to:
  /// **'MyGO compatibility: search, public collections and direct audio. Web sign-in, remote playback and background transcoding are unavailable.'**
  String get pluginMygoCompatibilitySearchPublicCollections;

  /// No description provided for @pluginNativeCodeHasTheSame.
  ///
  /// In en, this message translates to:
  /// **'Native code has the same permissions as the app, including app data and network access, without plugin domain restrictions. Only allow plugins you trust. Turning this off blocks future calls; running code may continue.'**
  String get pluginNativeCodeHasTheSame;

  /// No description provided for @pluginNoCodeTheme.
  ///
  /// In en, this message translates to:
  /// **'No Code (Theme)'**
  String get pluginNoCodeTheme;

  /// No description provided for @pluginNoMusicHereYet.
  ///
  /// In en, this message translates to:
  /// **'No music here yet'**
  String get pluginNoMusicHereYet;

  /// No description provided for @pluginNoTracksMatched.
  ///
  /// In en, this message translates to:
  /// **'No tracks matched.'**
  String get pluginNoTracksMatched;

  /// No description provided for @pluginOpenACollectionFromA.
  ///
  /// In en, this message translates to:
  /// **'Open a collection from a source to subscribe.'**
  String get pluginOpenACollectionFromA;

  /// No description provided for @pluginOrEnterATrackId.
  ///
  /// In en, this message translates to:
  /// **'Or enter a track ID to test stream directly…'**
  String get pluginOrEnterATrackId;

  /// No description provided for @pluginPasteFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste from Clipboard'**
  String get pluginPasteFromClipboard;

  /// No description provided for @pluginPasteJsonLekisRuleShare.
  ///
  /// In en, this message translates to:
  /// **'Paste JSON, lekis://rule/ share code, or pick a .json file'**
  String get pluginPasteJsonLekisRuleShare;

  /// No description provided for @pluginPasteThePublisherN32Byte.
  ///
  /// In en, this message translates to:
  /// **'Paste the publisher 32-byte Ed25519 public key (Base64) to verify {name}.'**
  String pluginPasteThePublisherN32Byte(Object name);

  /// No description provided for @pluginPickJsonFile.
  ///
  /// In en, this message translates to:
  /// **'Pick .json File'**
  String get pluginPickJsonFile;

  /// No description provided for @pluginPlaylistImporter.
  ///
  /// In en, this message translates to:
  /// **'Playlist Importer'**
  String get pluginPlaylistImporter;

  /// No description provided for @pluginPreviewPermissions.
  ///
  /// In en, this message translates to:
  /// **'Preview Permissions'**
  String get pluginPreviewPermissions;

  /// No description provided for @pluginRecheck.
  ///
  /// In en, this message translates to:
  /// **'Recheck'**
  String get pluginRecheck;

  /// No description provided for @pluginRefreshCollection.
  ///
  /// In en, this message translates to:
  /// **'Refresh collection'**
  String get pluginRefreshCollection;

  /// No description provided for @pluginResultsTracksMs.
  ///
  /// In en, this message translates to:
  /// **'Results: {length} tracks ({latencyMs} ms)'**
  String pluginResultsTracksMs(Object length, Object latencyMs);

  /// No description provided for @pluginRetryLoadingProcessPermission.
  ///
  /// In en, this message translates to:
  /// **'Retry loading process permission'**
  String get pluginRetryLoadingProcessPermission;

  /// No description provided for @pluginRule.
  ///
  /// In en, this message translates to:
  /// **'Rule'**
  String get pluginRule;

  /// No description provided for @pluginRuleDraft.
  ///
  /// In en, this message translates to:
  /// **'Rule Draft'**
  String get pluginRuleDraft;

  /// No description provided for @pluginRuleJsonLekisRuleShare.
  ///
  /// In en, this message translates to:
  /// **'Rule JSON / lekis://rule/... share code / HTTPS .json URL'**
  String get pluginRuleJsonLekisRuleShare;

  /// No description provided for @pluginRunSearchTest.
  ///
  /// In en, this message translates to:
  /// **'Run Search Test'**
  String get pluginRunSearchTest;

  /// No description provided for @pluginRunsReadOnlySearchAnd.
  ///
  /// In en, this message translates to:
  /// **'Runs read-only search and stream permission validation without writing to your library.'**
  String get pluginRunsReadOnlySearchAnd;

  /// No description provided for @pluginScrobbler.
  ///
  /// In en, this message translates to:
  /// **'Scrobbler'**
  String get pluginScrobbler;

  /// No description provided for @pluginSearchTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Search Test Failed'**
  String get pluginSearchTestFailed;

  /// No description provided for @pluginSignatureDidNotMatchUnsigned.
  ///
  /// In en, this message translates to:
  /// **'Signature did not match (unsigned or wrong key).'**
  String get pluginSignatureDidNotMatchUnsigned;

  /// No description provided for @pluginSignatureValidForThisPublic.
  ///
  /// In en, this message translates to:
  /// **'Signature valid for this public key.'**
  String get pluginSignatureValidForThisPublic;

  /// No description provided for @pluginSignedUnverifiedKey.
  ///
  /// In en, this message translates to:
  /// **'Signed (Unverified Key)'**
  String get pluginSignedUnverifiedKey;

  /// No description provided for @pluginSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get pluginSource;

  /// No description provided for @pluginSourceDisabledOrRemoved.
  ///
  /// In en, this message translates to:
  /// **'Source disabled or removed'**
  String get pluginSourceDisabledOrRemoved;

  /// No description provided for @pluginStreamResolutionFailed.
  ///
  /// In en, this message translates to:
  /// **'Stream Resolution Failed'**
  String get pluginStreamResolutionFailed;

  /// No description provided for @pluginStreamUrlVerified.
  ///
  /// In en, this message translates to:
  /// **'Stream URL Verified'**
  String get pluginStreamUrlVerified;

  /// No description provided for @pluginSubscriptions.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get pluginSubscriptions;

  /// No description provided for @pluginSupportsHttpsCatalogJsonIndex.
  ///
  /// In en, this message translates to:
  /// **'Supports HTTPS catalog.json / index.json, or GitHub shorthand owner/repo'**
  String get pluginSupportsHttpsCatalogJsonIndex;

  /// No description provided for @pluginTestRule.
  ///
  /// In en, this message translates to:
  /// **'Test Rule'**
  String get pluginTestRule;

  /// No description provided for @pluginTestSource.
  ///
  /// In en, this message translates to:
  /// **'Test Source'**
  String get pluginTestSource;

  /// No description provided for @pluginTestStream.
  ///
  /// In en, this message translates to:
  /// **'Test Stream'**
  String get pluginTestStream;

  /// No description provided for @pluginUnsigned.
  ///
  /// In en, this message translates to:
  /// **'Unsigned'**
  String get pluginUnsigned;

  /// No description provided for @pluginUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get pluginUpdate;

  /// No description provided for @pluginUpdateUrlMustBeHttps.
  ///
  /// In en, this message translates to:
  /// **'Update URL must be HTTPS'**
  String get pluginUpdateUrlMustBeHttps;

  /// No description provided for @pluginValidateSave.
  ///
  /// In en, this message translates to:
  /// **'Validate & Save'**
  String get pluginValidateSave;

  /// No description provided for @pluginVerificationFailed.
  ///
  /// In en, this message translates to:
  /// **'Verification failed: {e}'**
  String pluginVerificationFailed(Object e);

  /// No description provided for @pluginVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get pluginVerify;

  /// No description provided for @pluginVerifyEd25519Signature.
  ///
  /// In en, this message translates to:
  /// **'Verify Ed25519 Signature'**
  String get pluginVerifyEd25519Signature;

  /// No description provided for @pluginVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get pluginVideo;

  /// No description provided for @pluginVisualizer.
  ///
  /// In en, this message translates to:
  /// **'Visualizer'**
  String get pluginVisualizer;

  /// No description provided for @podcastDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days} days ago'**
  String podcastDaysAgo(Object days);

  /// No description provided for @podcastDownloadRemoveOffline.
  ///
  /// In en, this message translates to:
  /// **'Download / Remove offline'**
  String get podcastDownloadRemoveOffline;

  /// No description provided for @podcastDownloadingEpisode.
  ///
  /// In en, this message translates to:
  /// **'Downloading episode…'**
  String get podcastDownloadingEpisode;

  /// No description provided for @podcastEpisodeDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Episode download failed: {e}'**
  String podcastEpisodeDownloadFailed(Object e);

  /// No description provided for @podcastEpisodeDownloadedForOfflinePlay.
  ///
  /// In en, this message translates to:
  /// **'Episode downloaded for offline play'**
  String get podcastEpisodeDownloadedForOfflinePlay;

  /// No description provided for @podcastH.
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String podcastH(Object hours);

  /// No description provided for @podcastHM.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String podcastHM(Object hours, Object minutes);

  /// No description provided for @podcastLeft.
  ///
  /// In en, this message translates to:
  /// **'{position} left'**
  String podcastLeft(Object position);

  /// No description provided for @podcastM.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String podcastM(Object minutes);

  /// No description provided for @podcastOfflineEpisodeRemoved.
  ///
  /// In en, this message translates to:
  /// **'Offline episode removed'**
  String get podcastOfflineEpisodeRemoved;

  /// No description provided for @podcastPlayed2.
  ///
  /// In en, this message translates to:
  /// **'Played {position}'**
  String podcastPlayed2(Object position);

  /// No description provided for @podcastS.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String podcastS(Object seconds);

  /// No description provided for @podcastToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get podcastToday;

  /// No description provided for @podcastYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get podcastYesterday;

  /// No description provided for @radioChina.
  ///
  /// In en, this message translates to:
  /// **'China'**
  String get radioChina;

  /// No description provided for @radioChinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese'**
  String get radioChinese;

  /// No description provided for @radioClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear Filters'**
  String get radioClearFilters;

  /// No description provided for @radioDeleteCustomStation.
  ///
  /// In en, this message translates to:
  /// **'Delete custom station'**
  String get radioDeleteCustomStation;

  /// No description provided for @radioEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get radioEnglish;

  /// No description provided for @radioFrench.
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get radioFrench;

  /// No description provided for @radioGerman.
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get radioGerman;

  /// No description provided for @radioItalian.
  ///
  /// In en, this message translates to:
  /// **'Italian'**
  String get radioItalian;

  /// No description provided for @radioJapanese.
  ///
  /// In en, this message translates to:
  /// **'Japanese'**
  String get radioJapanese;

  /// No description provided for @radioKorean.
  ///
  /// In en, this message translates to:
  /// **'Korean'**
  String get radioKorean;

  /// No description provided for @radioOnlyHttpAndHttpsAre.
  ///
  /// In en, this message translates to:
  /// **'Only http:// and https:// are supported; no credentials are saved.'**
  String get radioOnlyHttpAndHttpsAre;

  /// No description provided for @radioPortuguese.
  ///
  /// In en, this message translates to:
  /// **'Portuguese'**
  String get radioPortuguese;

  /// No description provided for @radioRemoveFromFavorites.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get radioRemoveFromFavorites;

  /// No description provided for @radioRussian.
  ///
  /// In en, this message translates to:
  /// **'Russian'**
  String get radioRussian;

  /// No description provided for @radioSpanish.
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get radioSpanish;

  /// No description provided for @radioSupportsASingleHttpHttps.
  ///
  /// In en, this message translates to:
  /// **'Supports a single http/https stream URL or pasting an M3U / PLS playlist.'**
  String get radioSupportsASingleHttpHttps;

  /// No description provided for @searchAlbumCatalogue.
  ///
  /// In en, this message translates to:
  /// **'Album catalogue'**
  String get searchAlbumCatalogue;

  /// No description provided for @searchAlbums.
  ///
  /// In en, this message translates to:
  /// **'Search albums'**
  String get searchAlbums;

  /// No description provided for @searchArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get searchArtist;

  /// No description provided for @searchBrowseSource.
  ///
  /// In en, this message translates to:
  /// **'Browse source'**
  String get searchBrowseSource;

  /// No description provided for @searchClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get searchClearAll;

  /// No description provided for @searchCouldNotOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Could not open link'**
  String get searchCouldNotOpenLink;

  /// No description provided for @searchCouldNotRemoveTheCredential.
  ///
  /// In en, this message translates to:
  /// **'Could not remove the credential'**
  String get searchCouldNotRemoveTheCredential;

  /// No description provided for @searchCouldNotSaveTheCredential.
  ///
  /// In en, this message translates to:
  /// **'Could not save the credential'**
  String get searchCouldNotSaveTheCredential;

  /// No description provided for @searchEnterASongArtistOr.
  ///
  /// In en, this message translates to:
  /// **'Enter a song, artist, or song URL.'**
  String get searchEnterASongArtistOr;

  /// No description provided for @searchEnterAnAlbumArtistAnd.
  ///
  /// In en, this message translates to:
  /// **'Enter an album, artist, and two-letter market code'**
  String get searchEnterAnAlbumArtistAnd;

  /// No description provided for @searchFailedCheckTheToken.
  ///
  /// In en, this message translates to:
  /// **'Search failed. Check the token, market, or connection; expired tokens must be replaced.'**
  String get searchFailedCheckTheToken;

  /// No description provided for @searchFor.
  ///
  /// In en, this message translates to:
  /// **'Search {name} for “{query}”'**
  String searchFor(Object name, Object query);

  /// No description provided for @searchIn.
  ///
  /// In en, this message translates to:
  /// **'Search in'**
  String get searchIn;

  /// No description provided for @searchMarketEGSg.
  ///
  /// In en, this message translates to:
  /// **'Market (e.g. SG)'**
  String get searchMarketEGSg;

  /// No description provided for @searchNoAlbumsFound.
  ///
  /// In en, this message translates to:
  /// **'No albums found'**
  String get searchNoAlbumsFound;

  /// No description provided for @searchNoResultsFor.
  ///
  /// In en, this message translates to:
  /// **'No results for \"{query}\"'**
  String searchNoResultsFor(Object query);

  /// No description provided for @searchOnThisDeviceTheToken.
  ///
  /// In en, this message translates to:
  /// **'On this device the token is kept only in memory until this page closes.'**
  String get searchOnThisDeviceTheToken;

  /// No description provided for @searchOnlineAlbumCatalogue.
  ///
  /// In en, this message translates to:
  /// **'Online album catalogue'**
  String get searchOnlineAlbumCatalogue;

  /// No description provided for @searchRecentSearches.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecentSearches;

  /// No description provided for @searchRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{query}\"'**
  String searchRemove(Object query);

  /// No description provided for @searchRemoveToken.
  ///
  /// In en, this message translates to:
  /// **'Remove token'**
  String get searchRemoveToken;

  /// No description provided for @searchReplaceToken.
  ///
  /// In en, this message translates to:
  /// **'Replace token'**
  String get searchReplaceToken;

  /// No description provided for @searchSaveSecurely.
  ///
  /// In en, this message translates to:
  /// **'Save securely'**
  String get searchSaveSecurely;

  /// No description provided for @searchShowMoreResults.
  ///
  /// In en, this message translates to:
  /// **'Show more results'**
  String get searchShowMoreResults;

  /// No description provided for @searchShowingFirstResults.
  ///
  /// In en, this message translates to:
  /// **'Showing first {searchMaxLimit} results'**
  String searchShowingFirstResults(Object searchMaxLimit);

  /// No description provided for @searchShuffleAll.
  ///
  /// In en, this message translates to:
  /// **'Shuffle all'**
  String get searchShuffleAll;

  /// No description provided for @searchSongs.
  ///
  /// In en, this message translates to:
  /// **'Search songs'**
  String get searchSongs;

  /// No description provided for @searchSongsAlbumsArtists.
  ///
  /// In en, this message translates to:
  /// **'Songs, albums, artists'**
  String get searchSongsAlbumsArtists;

  /// No description provided for @searchSourceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Source unavailable'**
  String get searchSourceUnavailable;

  /// No description provided for @searchTryAnotherKeywordOrCheck.
  ///
  /// In en, this message translates to:
  /// **'Try another keyword or check spelling.'**
  String get searchTryAnotherKeywordOrCheck;

  /// No description provided for @searchUseForThisSession.
  ///
  /// In en, this message translates to:
  /// **'Use for this session'**
  String get searchUseForThisSession;

  /// No description provided for @searchYouCanAlsoSearchChinese.
  ///
  /// In en, this message translates to:
  /// **'You can also search Chinese names using pinyin.'**
  String get searchYouCanAlsoSearchChinese;

  /// No description provided for @searchYourLibrary.
  ///
  /// In en, this message translates to:
  /// **'Search Your Library'**
  String get searchYourLibrary;

  /// No description provided for @settingsAPresetWithThisName.
  ///
  /// In en, this message translates to:
  /// **'A preset with this name already exists.'**
  String get settingsAPresetWithThisName;

  /// No description provided for @settingsAddApi.
  ///
  /// In en, this message translates to:
  /// **'Add API'**
  String get settingsAddApi;

  /// No description provided for @settingsAddCustomApiSource.
  ///
  /// In en, this message translates to:
  /// **'Add Custom API Source'**
  String get settingsAddCustomApiSource;

  /// No description provided for @settingsAdvertiseThisDeviceAsA.
  ///
  /// In en, this message translates to:
  /// **'Advertise this device as a LAN DLNA MediaRenderer speaker'**
  String get settingsAdvertiseThisDeviceAsA;

  /// No description provided for @settingsAiLyricsTranslation.
  ///
  /// In en, this message translates to:
  /// **'AI Lyrics Translation'**
  String get settingsAiLyricsTranslation;

  /// No description provided for @settingsAmber.
  ///
  /// In en, this message translates to:
  /// **'Amber'**
  String get settingsAmber;

  /// No description provided for @settingsAndroidCannotExecuteExternalLlama.
  ///
  /// In en, this message translates to:
  /// **'Android cannot run external local runtimes; use LAN Ollama or an OpenAI-compatible API'**
  String get settingsAndroidCannotExecuteExternalLlama;

  /// No description provided for @settingsApiBaseUrl.
  ///
  /// In en, this message translates to:
  /// **'API Base URL'**
  String get settingsApiBaseUrl;

  /// No description provided for @settingsApiKeyCleared.
  ///
  /// In en, this message translates to:
  /// **'API key cleared'**
  String get settingsApiKeyCleared;

  /// No description provided for @settingsApiKeyNeeded.
  ///
  /// In en, this message translates to:
  /// **'API Key Needed'**
  String get settingsApiKeyNeeded;

  /// No description provided for @settingsApiKeySaved.
  ///
  /// In en, this message translates to:
  /// **'API key saved'**
  String get settingsApiKeySaved;

  /// No description provided for @settingsApiKeyToken.
  ///
  /// In en, this message translates to:
  /// **'API Key / Token'**
  String get settingsApiKeyToken;

  /// No description provided for @settingsAppendUnplayedLibraryTracksWhen.
  ///
  /// In en, this message translates to:
  /// **'Append unplayed library tracks when queue finishes'**
  String get settingsAppendUnplayedLibraryTracksWhen;

  /// No description provided for @settingsArtworkApi.
  ///
  /// In en, this message translates to:
  /// **'Artwork API'**
  String get settingsArtworkApi;

  /// No description provided for @settingsArtworkProvidersHigherPriorityRuns.
  ///
  /// In en, this message translates to:
  /// **'Artwork Providers (Higher Priority Runs First)'**
  String get settingsArtworkProvidersHigherPriorityRuns;

  /// No description provided for @settingsArtworkSources.
  ///
  /// In en, this message translates to:
  /// **'Artwork Sources'**
  String get settingsArtworkSources;

  /// No description provided for @settingsAssociateMp3FlacM4aWav.
  ///
  /// In en, this message translates to:
  /// **'Associate MP3, FLAC, M4A, WAV, OGG, OPUS & DSF files to open directly in Lekis Music'**
  String get settingsAssociateMp3FlacM4aWav;

  /// No description provided for @settingsAuthentication.
  ///
  /// In en, this message translates to:
  /// **'Authentication'**
  String get settingsAuthentication;

  /// No description provided for @settingsAutoContinueRadio.
  ///
  /// In en, this message translates to:
  /// **'Auto-continue radio'**
  String get settingsAutoContinueRadio;

  /// No description provided for @settingsAutoDeletePlayedPodcasts.
  ///
  /// In en, this message translates to:
  /// **'Auto-delete played podcasts'**
  String get settingsAutoDeletePlayedPodcasts;

  /// No description provided for @settingsAutoDetectModelsDirApp.
  ///
  /// In en, this message translates to:
  /// **'Auto-detect (models dir / app dir / PATH)'**
  String get settingsAutoDetectModelsDirApp;

  /// No description provided for @settingsAutoPlayOnStartup.
  ///
  /// In en, this message translates to:
  /// **'Auto-play on startup'**
  String get settingsAutoPlayOnStartup;

  /// No description provided for @settingsAutoScanLocalMusicOn.
  ///
  /// In en, this message translates to:
  /// **'Auto-Scan Local Music on Startup'**
  String get settingsAutoScanLocalMusicOn;

  /// No description provided for @settingsAutomaticallyDiscoverStandardLocalMusic.
  ///
  /// In en, this message translates to:
  /// **'Automatically discover standard local music folders and refresh tracks on launch'**
  String get settingsAutomaticallyDiscoverStandardLocalMusic;

  /// No description provided for @settingsAutomaticallyResumePlaybackAfterRestoring.
  ///
  /// In en, this message translates to:
  /// **'Automatically resume playback after restoring the last queue on launch'**
  String get settingsAutomaticallyResumePlaybackAfterRestoring;

  /// No description provided for @settingsBackupRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Backup restore failed: {e}'**
  String settingsBackupRestoreFailed(Object e);

  /// No description provided for @settingsBatchExportAllPlaylistsM3u8.
  ///
  /// In en, this message translates to:
  /// **'Batch Export All Playlists (.m3u8)'**
  String get settingsBatchExportAllPlaylistsM3u8;

  /// No description provided for @settingsBatchPlaylistExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Batch playlist export failed: {e}'**
  String settingsBatchPlaylistExportFailed(Object e);

  /// No description provided for @settingsBilingualOutput.
  ///
  /// In en, this message translates to:
  /// **'Bilingual Output'**
  String get settingsBilingualOutput;

  /// No description provided for @settingsCachedTranslationsAvailableOffline.
  ///
  /// In en, this message translates to:
  /// **'{cacheCount} cached translations (available offline)'**
  String settingsCachedTranslationsAvailableOffline(Object cacheCount);

  /// No description provided for @settingsCellularStreamingQuality.
  ///
  /// In en, this message translates to:
  /// **'Cellular Streaming Quality'**
  String get settingsCellularStreamingQuality;

  /// No description provided for @settingsCheckTheJsonFormat.
  ///
  /// In en, this message translates to:
  /// **'Check the JSON format'**
  String get settingsCheckTheJsonFormat;

  /// No description provided for @settingsChooseDirectPlayOrServer.
  ///
  /// In en, this message translates to:
  /// **'Choose direct play or server transcoding bitrate for Jellyfin / Emby / Subsonic / Plex on mobile data'**
  String get settingsChooseDirectPlayOrServer;

  /// No description provided for @settingsChooseDirectPlayOrServer2.
  ///
  /// In en, this message translates to:
  /// **'Choose direct play or server transcoding bitrate on mobile data'**
  String get settingsChooseDirectPlayOrServer2;

  /// No description provided for @settingsChooseFolderForExportedPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Choose folder for exported playlists'**
  String get settingsChooseFolderForExportedPlaylists;

  /// No description provided for @settingsCircuitOpen.
  ///
  /// In en, this message translates to:
  /// **'Cooldown Active'**
  String get settingsCircuitOpen;

  /// No description provided for @settingsClearKey.
  ///
  /// In en, this message translates to:
  /// **'Clear Key'**
  String get settingsClearKey;

  /// No description provided for @settingsClearSavedSecret.
  ///
  /// In en, this message translates to:
  /// **'Clear saved secret'**
  String get settingsClearSavedSecret;

  /// No description provided for @settingsClearedCachedTranslations.
  ///
  /// In en, this message translates to:
  /// **'Cleared {removed} cached translations'**
  String settingsClearedCachedTranslations(Object removed);

  /// No description provided for @settingsCommaSeparatedEGHome.
  ///
  /// In en, this message translates to:
  /// **'Comma-separated, e.g. Home_5G, Home_2.4G'**
  String get settingsCommaSeparatedEGHome;

  /// No description provided for @settingsConfigureApiKey.
  ///
  /// In en, this message translates to:
  /// **'Configure {name} API Key'**
  String settingsConfigureApiKey(Object name);

  /// No description provided for @settingsConnectYourOwnArtworkOr.
  ///
  /// In en, this message translates to:
  /// **'Connect your own artwork or lyrics HTTP API. Secrets are stored encrypted in the OS keychain.'**
  String get settingsConnectYourOwnArtworkOr;

  /// No description provided for @settingsCopied2.
  ///
  /// In en, this message translates to:
  /// **'Settings Copied'**
  String get settingsCopied2;

  /// No description provided for @settingsCopyJson.
  ///
  /// In en, this message translates to:
  /// **'Copy JSON'**
  String get settingsCopyJson;

  /// No description provided for @settingsCopyLightweightSettingsJsonTo.
  ///
  /// In en, this message translates to:
  /// **'Copy lightweight settings JSON to clipboard'**
  String get settingsCopyLightweightSettingsJsonTo;

  /// No description provided for @settingsCustomApi.
  ///
  /// In en, this message translates to:
  /// **'Custom API'**
  String get settingsCustomApi;

  /// No description provided for @settingsCustomLrclibBaseUrl.
  ///
  /// In en, this message translates to:
  /// **'Custom LRCLIB Base URL'**
  String get settingsCustomLrclibBaseUrl;

  /// No description provided for @settingsCustomLrclibMirrorUrl.
  ///
  /// In en, this message translates to:
  /// **'Custom LRCLIB Mirror URL'**
  String get settingsCustomLrclibMirrorUrl;

  /// No description provided for @settingsDataSaverOnMeteredLow.
  ///
  /// In en, this message translates to:
  /// **'Data Saver on Metered / Low Battery'**
  String get settingsDataSaverOnMeteredLow;

  /// No description provided for @settingsDeleteAndItsSavedSecret.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\" and its saved secret?'**
  String settingsDeleteAndItsSavedSecret(Object name);

  /// No description provided for @settingsDeleteCustomApi.
  ///
  /// In en, this message translates to:
  /// **'Delete Custom API'**
  String get settingsDeleteCustomApi;

  /// No description provided for @settingsDeleteModel.
  ///
  /// In en, this message translates to:
  /// **'Delete Model'**
  String get settingsDeleteModel;

  /// No description provided for @settingsDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted {fileName}'**
  String settingsDeleted(Object fileName);

  /// No description provided for @settingsDirectImage.
  ///
  /// In en, this message translates to:
  /// **'Direct Image'**
  String get settingsDirectImage;

  /// No description provided for @settingsDiscoverAudioInStandardLocal.
  ///
  /// In en, this message translates to:
  /// **'Discover audio in standard local folders and sync into your library'**
  String get settingsDiscoverAudioInStandardLocal;

  /// No description provided for @settingsDlnaReceiverName.
  ///
  /// In en, this message translates to:
  /// **'DLNA Receiver Name'**
  String get settingsDlnaReceiverName;

  /// No description provided for @settingsDoesNotSupportThisTracks.
  ///
  /// In en, this message translates to:
  /// **'{device} does not support this track\'s format ({format}); using normal output for it'**
  String settingsDoesNotSupportThisTracks(Object device, Object format);

  /// No description provided for @settingsDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get settingsDownload;

  /// No description provided for @settingsDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {errText}'**
  String settingsDownloadFailed(Object errText);

  /// No description provided for @settingsDownloadOfflineModel.
  ///
  /// In en, this message translates to:
  /// **'Download Offline Model'**
  String get settingsDownloadOfflineModel;

  /// No description provided for @settingsDownloadStart.
  ///
  /// In en, this message translates to:
  /// **'Download & Start'**
  String get settingsDownloadStart;

  /// No description provided for @settingsDownloadUrlOptionalMirror.
  ///
  /// In en, this message translates to:
  /// **'Download URL (optional mirror)'**
  String get settingsDownloadUrlOptionalMirror;

  /// No description provided for @settingsDownloadedStarted.
  ///
  /// In en, this message translates to:
  /// **'Downloaded & started {afterDownloadName}{port}'**
  String settingsDownloadedStarted(Object afterDownloadName, Object port);

  /// No description provided for @settingsEGMyCoverService.
  ///
  /// In en, this message translates to:
  /// **'e.g. My Cover Service'**
  String get settingsEGMyCoverService;

  /// No description provided for @settingsEGMyLyricsService.
  ///
  /// In en, this message translates to:
  /// **'e.g. My Lyrics Service'**
  String get settingsEGMyLyricsService;

  /// No description provided for @settingsEditCustomApiSource.
  ///
  /// In en, this message translates to:
  /// **'Edit Custom API Source'**
  String get settingsEditCustomApiSource;

  /// No description provided for @settingsEnableAiLyricsTranslation.
  ///
  /// In en, this message translates to:
  /// **'Enable AI Lyrics Translation'**
  String get settingsEnableAiLyricsTranslation;

  /// No description provided for @settingsEnableDlnaMediarenderer.
  ///
  /// In en, this message translates to:
  /// **'Enable DLNA MediaRenderer'**
  String get settingsEnableDlnaMediarenderer;

  /// No description provided for @settingsEnterAHostnameOrIp.
  ///
  /// In en, this message translates to:
  /// **'Enter a hostname or IP address'**
  String get settingsEnterAHostnameOrIp;

  /// No description provided for @settingsEnterANameOrJson.
  ///
  /// In en, this message translates to:
  /// **'Enter a name or JSON.'**
  String get settingsEnterANameOrJson;

  /// No description provided for @settingsEnterANewKeyTo.
  ///
  /// In en, this message translates to:
  /// **'Enter a new key to replace'**
  String get settingsEnterANewKeyTo;

  /// No description provided for @settingsEnterAPortFromN1.
  ///
  /// In en, this message translates to:
  /// **'Enter a port from 1 to 65535'**
  String get settingsEnterAPortFromN1;

  /// No description provided for @settingsEnterTheSixDigitCode.
  ///
  /// In en, this message translates to:
  /// **'Enter the six-digit code'**
  String get settingsEnterTheSixDigitCode;

  /// No description provided for @settingsExportEveryStaticPlaylistAs.
  ///
  /// In en, this message translates to:
  /// **'Export every static playlist as UTF-8 .m3u8 files into a chosen folder'**
  String get settingsExportEveryStaticPlaylistAs;

  /// No description provided for @settingsExportFullLibraryBackupJson.
  ///
  /// In en, this message translates to:
  /// **'Export Full Library Backup (.json)'**
  String get settingsExportFullLibraryBackupJson;

  /// No description provided for @settingsExportedPlaylistsTo.
  ///
  /// In en, this message translates to:
  /// **'Exported {written} playlists to {dirPath}'**
  String settingsExportedPlaylistsTo(Object written, Object dirPath);

  /// No description provided for @settingsExportsSettingsLovedRatingsPlay.
  ///
  /// In en, this message translates to:
  /// **'Exports settings, liked tracks, ratings, play counts, folders, playlists & custom tags (excludes all credentials)'**
  String get settingsExportsSettingsLovedRatingsPlay;

  /// No description provided for @settingsExtraHeadersOptionalKeyValue.
  ///
  /// In en, this message translates to:
  /// **'Extra Headers (optional, Key: Value per line)'**
  String get settingsExtraHeadersOptionalKeyValue;

  /// No description provided for @settingsExtractEmbeddedCoverFromFirst.
  ///
  /// In en, this message translates to:
  /// **'Extract Embedded Cover from First NAS Album Track'**
  String get settingsExtractEmbeddedCoverFromFirst;

  /// No description provided for @settingsFailedMs.
  ///
  /// In en, this message translates to:
  /// **'Failed · {elapsedMs} ms'**
  String settingsFailedMs(Object elapsedMs);

  /// No description provided for @settingsFailedToExtractUpdateArchive.
  ///
  /// In en, this message translates to:
  /// **'Failed to extract update archive: {stderr}'**
  String settingsFailedToExtractUpdateArchive(Object stderr);

  /// No description provided for @settingsFailedToStartLocalModel.
  ///
  /// In en, this message translates to:
  /// **'Failed to start local model: {errText}'**
  String settingsFailedToStartLocalModel(Object errText);

  /// No description provided for @settingsFailedToStopLocalServer.
  ///
  /// In en, this message translates to:
  /// **'Failed to stop local server: {errText}'**
  String settingsFailedToStopLocalServer(Object errText);

  /// No description provided for @settingsForest.
  ///
  /// In en, this message translates to:
  /// **'Forest'**
  String get settingsForest;

  /// No description provided for @settingsFriendlyName.
  ///
  /// In en, this message translates to:
  /// **'Friendly Name'**
  String get settingsFriendlyName;

  /// No description provided for @settingsFullBackupExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Full backup export failed: {e}'**
  String settingsFullBackupExportFailed(Object e);

  /// No description provided for @settingsHeaderName.
  ///
  /// In en, this message translates to:
  /// **'Header Name'**
  String get settingsHeaderName;

  /// No description provided for @settingsHomeScreenWidget.
  ///
  /// In en, this message translates to:
  /// **'Home screen widget'**
  String get settingsHomeScreenWidget;

  /// No description provided for @settingsHomeWiFiSsids.
  ///
  /// In en, this message translates to:
  /// **'Home Wi-Fi SSIDs'**
  String get settingsHomeWiFiSsids;

  /// No description provided for @settingsHttpMethod.
  ///
  /// In en, this message translates to:
  /// **'HTTP Method'**
  String get settingsHttpMethod;

  /// No description provided for @settingsIdleAutoUnload.
  ///
  /// In en, this message translates to:
  /// **'Idle Auto-Unload'**
  String get settingsIdleAutoUnload;

  /// No description provided for @settingsImportAPreviouslySavedLekis.
  ///
  /// In en, this message translates to:
  /// **'Import a previously saved Lekis backup JSON and restore library state'**
  String get settingsImportAPreviouslySavedLekis;

  /// No description provided for @settingsImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: {e}'**
  String settingsImportFailed(Object e);

  /// No description provided for @settingsImportJson.
  ///
  /// In en, this message translates to:
  /// **'Import JSON'**
  String get settingsImportJson;

  /// No description provided for @settingsImportPreset.
  ///
  /// In en, this message translates to:
  /// **'Import preset'**
  String get settingsImportPreset;

  /// No description provided for @settingsImportSettings.
  ///
  /// In en, this message translates to:
  /// **'Import Settings'**
  String get settingsImportSettings;

  /// No description provided for @settingsImportedSettings.
  ///
  /// In en, this message translates to:
  /// **'Imported {applied} settings'**
  String settingsImportedSettings(Object applied);

  /// No description provided for @settingsInAppUpdateIsNot.
  ///
  /// In en, this message translates to:
  /// **'In-app update is not supported here'**
  String get settingsInAppUpdateIsNot;

  /// No description provided for @settingsInstallFolderIsNotWritable.
  ///
  /// In en, this message translates to:
  /// **'Install folder is not writable; please download the update manually'**
  String get settingsInstallFolderIsNotWritable;

  /// No description provided for @settingsInvalidPresetJsonOrUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Invalid preset JSON or unsupported version.'**
  String get settingsInvalidPresetJsonOrUnsupported;

  /// No description provided for @settingsJsonCopied.
  ///
  /// In en, this message translates to:
  /// **'JSON copied'**
  String get settingsJsonCopied;

  /// No description provided for @settingsJsonPath.
  ///
  /// In en, this message translates to:
  /// **'JSON Path'**
  String get settingsJsonPath;

  /// No description provided for @settingsJsonPathCommaSeparatedFallbacks.
  ///
  /// In en, this message translates to:
  /// **'JSON Path (comma-separated fallbacks)'**
  String get settingsJsonPathCommaSeparatedFallbacks;

  /// No description provided for @settingsJsonPathModeRequiresA.
  ///
  /// In en, this message translates to:
  /// **'JSON path mode requires a field path'**
  String get settingsJsonPathModeRequiresA;

  /// No description provided for @settingsKeepOriginalAndTranslationOn.
  ///
  /// In en, this message translates to:
  /// **'Keep original and translation on matching timestamps; turn off for translation only.'**
  String get settingsKeepOriginalAndTranslationOn;

  /// No description provided for @settingsKeySaved.
  ///
  /// In en, this message translates to:
  /// **'Key Saved'**
  String get settingsKeySaved;

  /// No description provided for @settingsLeaveBlankToKeepExisting.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep existing key, or enter new one'**
  String get settingsLeaveBlankToKeepExisting;

  /// No description provided for @settingsLeaveBlankToRestoreDefault.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to restore default https://lrclib.net'**
  String get settingsLeaveBlankToRestoreDefault;

  /// No description provided for @settingsLlamaServerBinaryPath.
  ///
  /// In en, this message translates to:
  /// **'llama-server Binary Path'**
  String get settingsLlamaServerBinaryPath;

  /// No description provided for @settingsLlamaServerPath.
  ///
  /// In en, this message translates to:
  /// **'llama-server Path'**
  String get settingsLlamaServerPath;

  /// No description provided for @settingsLlamaServerReadyTapTo.
  ///
  /// In en, this message translates to:
  /// **'Local runtime ready (tap to override)'**
  String get settingsLlamaServerReadyTapTo;

  /// No description provided for @settingsLocalDlnaReceiver.
  ///
  /// In en, this message translates to:
  /// **'Local DLNA Receiver'**
  String get settingsLocalDlnaReceiver;

  /// No description provided for @settingsLocalHyMt3N1N8B.
  ///
  /// In en, this message translates to:
  /// **'Local Hy-MT3 1.8B (GGUF)'**
  String get settingsLocalHyMt3N1N8B;

  /// No description provided for @settingsLocalInferenceServer.
  ///
  /// In en, this message translates to:
  /// **'Local Inference Server'**
  String get settingsLocalInferenceServer;

  /// No description provided for @settingsLocalServerStoppedAndMemory.
  ///
  /// In en, this message translates to:
  /// **'Local server stopped and memory freed'**
  String get settingsLocalServerStoppedAndMemory;

  /// No description provided for @settingsLogsCopied.
  ///
  /// In en, this message translates to:
  /// **'Logs copied'**
  String get settingsLogsCopied;

  /// No description provided for @settingsLowMemoryNoticeN4Gb.
  ///
  /// In en, this message translates to:
  /// **'Low-Memory Notice (≤ 4 GB)'**
  String get settingsLowMemoryNoticeN4Gb;

  /// No description provided for @settingsLyricsApi.
  ///
  /// In en, this message translates to:
  /// **'Lyrics API'**
  String get settingsLyricsApi;

  /// No description provided for @settingsLyricsProvidersHigherPriorityRuns.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Providers (Higher Priority Runs First)'**
  String get settingsLyricsProvidersHigherPriorityRuns;

  /// No description provided for @settingsLyricsSourceOptions.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Source Options'**
  String get settingsLyricsSourceOptions;

  /// No description provided for @settingsLyricsSources.
  ///
  /// In en, this message translates to:
  /// **'Lyrics Sources'**
  String get settingsLyricsSources;

  /// No description provided for @settingsMetadataCustomApis.
  ///
  /// In en, this message translates to:
  /// **'Metadata & Custom APIs'**
  String get settingsMetadataCustomApis;

  /// No description provided for @settingsModelDownloadedAndSelectedBut.
  ///
  /// In en, this message translates to:
  /// **'Model downloaded and selected, but failed to start: {errText}'**
  String settingsModelDownloadedAndSelectedBut(Object errText);

  /// No description provided for @settingsModelName.
  ///
  /// In en, this message translates to:
  /// **'Model Name'**
  String get settingsModelName;

  /// No description provided for @settingsModelsAreNeverBundledAnd.
  ///
  /// In en, this message translates to:
  /// **'Models are never bundled and are downloaded on demand. After download, local mode will be enabled and started automatically. You may replace the URL with a mirror.'**
  String get settingsModelsAreNeverBundledAnd;

  /// No description provided for @settingsModelsDirectory.
  ///
  /// In en, this message translates to:
  /// **'Models Folder'**
  String get settingsModelsDirectory;

  /// No description provided for @settingsMoonrise.
  ///
  /// In en, this message translates to:
  /// **'Moonrise'**
  String get settingsMoonrise;

  /// No description provided for @settingsMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move Down'**
  String get settingsMoveDown;

  /// No description provided for @settingsMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move Up'**
  String get settingsMoveUp;

  /// No description provided for @settingsN128KbpsLowData.
  ///
  /// In en, this message translates to:
  /// **'128 kbps (Low Data)'**
  String get settingsN128KbpsLowData;

  /// No description provided for @settingsN15Minutes.
  ///
  /// In en, this message translates to:
  /// **'15 minutes'**
  String get settingsN15Minutes;

  /// No description provided for @settingsN192KbpsDataSaver.
  ///
  /// In en, this message translates to:
  /// **'192 kbps (Data Saver)'**
  String get settingsN192KbpsDataSaver;

  /// No description provided for @settingsN1Minute.
  ///
  /// In en, this message translates to:
  /// **'1 minute'**
  String get settingsN1Minute;

  /// No description provided for @settingsN30Minutes.
  ///
  /// In en, this message translates to:
  /// **'30 minutes'**
  String get settingsN30Minutes;

  /// No description provided for @settingsN320KbpsRecommended.
  ///
  /// In en, this message translates to:
  /// **'320 kbps (Recommended)'**
  String get settingsN320KbpsRecommended;

  /// No description provided for @settingsN3Minutes.
  ///
  /// In en, this message translates to:
  /// **'3 minutes'**
  String get settingsN3Minutes;

  /// No description provided for @settingsN5MinutesDefault.
  ///
  /// In en, this message translates to:
  /// **'5 minutes (default)'**
  String get settingsN5MinutesDefault;

  /// No description provided for @settingsNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get settingsNever;

  /// No description provided for @settingsNoAppBundleFoundIn.
  ///
  /// In en, this message translates to:
  /// **'No .app bundle found in update archive'**
  String get settingsNoAppBundleFoundIn;

  /// No description provided for @settingsNoLocalLlamaServerFound.
  ///
  /// In en, this message translates to:
  /// **'No local runtime found; first start auto-downloads the official runtime (~16–25 MB), or tap to override'**
  String get settingsNoLocalLlamaServerFound;

  /// No description provided for @settingsNoLogsYet.
  ///
  /// In en, this message translates to:
  /// **'No logs yet'**
  String get settingsNoLogsYet;

  /// No description provided for @settingsNoOfflineModelInstalledAuto.
  ///
  /// In en, this message translates to:
  /// **'No offline model installed (auto-starts after download)'**
  String get settingsNoOfflineModelInstalledAuto;

  /// No description provided for @settingsNoStaticPlaylistsToExport.
  ///
  /// In en, this message translates to:
  /// **'No static playlists to export'**
  String get settingsNoStaticPlaylistsToExport;

  /// No description provided for @settingsNotRunningFromAApp.
  ///
  /// In en, this message translates to:
  /// **'Not running from a .app bundle; please update from the release page'**
  String get settingsNotRunningFromAApp;

  /// No description provided for @settingsNotSetAllWiFi.
  ///
  /// In en, this message translates to:
  /// **'Not set (all Wi-Fi treated as Home); set comma-separated SSIDs for accurate LAN failover'**
  String get settingsNotSetAllWiFi;

  /// No description provided for @settingsNotSetOptionalForOllama.
  ///
  /// In en, this message translates to:
  /// **'Not set (optional for Ollama)'**
  String get settingsNotSetOptionalForOllama;

  /// No description provided for @settingsOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get settingsOcean;

  /// No description provided for @settingsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsOff;

  /// No description provided for @settingsOfflineModelHyMt3N1.
  ///
  /// In en, this message translates to:
  /// **'Offline Model · Hy-MT3 1.8B (2026)'**
  String get settingsOfflineModelHyMt3N1;

  /// No description provided for @settingsOkMsMatches.
  ///
  /// In en, this message translates to:
  /// **'OK · {elapsedMs} ms · {matchCount} matches'**
  String settingsOkMsMatches(Object elapsedMs, Object matchCount);

  /// No description provided for @settingsOllamaLocal.
  ///
  /// In en, this message translates to:
  /// **'Ollama (Local)'**
  String get settingsOllamaLocal;

  /// No description provided for @settingsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get settingsOn;

  /// No description provided for @settingsOpenaiCompatibleApi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI-Compatible API'**
  String get settingsOpenaiCompatibleApi;

  /// No description provided for @settingsOriginalDirectPlay.
  ///
  /// In en, this message translates to:
  /// **'Original (Direct Play)'**
  String get settingsOriginalDirectPlay;

  /// No description provided for @settingsPasteExportedJson.
  ///
  /// In en, this message translates to:
  /// **'Paste exported JSON'**
  String get settingsPasteExportedJson;

  /// No description provided for @settingsPasteExportedSettingsJsonTo.
  ///
  /// In en, this message translates to:
  /// **'Paste exported settings JSON to restore'**
  String get settingsPasteExportedSettingsJsonTo;

  /// No description provided for @settingsPasteYourApiKey.
  ///
  /// In en, this message translates to:
  /// **'Paste your API key'**
  String get settingsPasteYourApiKey;

  /// No description provided for @settingsPathCopied.
  ///
  /// In en, this message translates to:
  /// **'Path copied'**
  String get settingsPathCopied;

  /// No description provided for @settingsPauseBackgroundFullTrackStream.
  ///
  /// In en, this message translates to:
  /// **'Pause background full-track stream caching on metered networks or low battery'**
  String get settingsPauseBackgroundFullTrackStream;

  /// No description provided for @settingsPermanentCache.
  ///
  /// In en, this message translates to:
  /// **'Permanent Cache'**
  String get settingsPermanentCache;

  /// No description provided for @settingsPickLekisBackupJson.
  ///
  /// In en, this message translates to:
  /// **'Pick Lekis Backup JSON'**
  String get settingsPickLekisBackupJson;

  /// No description provided for @settingsPlainLrc.
  ///
  /// In en, this message translates to:
  /// **'Plain / LRC'**
  String get settingsPlainLrc;

  /// No description provided for @settingsPleaseEnterAName.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name'**
  String get settingsPleaseEnterAName;

  /// No description provided for @settingsPleaseEnterTheAuthHeader.
  ///
  /// In en, this message translates to:
  /// **'Please enter the auth header or query parameter name'**
  String get settingsPleaseEnterTheAuthHeader;

  /// No description provided for @settingsPostJsonBody.
  ///
  /// In en, this message translates to:
  /// **'POST JSON Body'**
  String get settingsPostJsonBody;

  /// No description provided for @settingsPreparingRuntimeAndStartingLocal.
  ///
  /// In en, this message translates to:
  /// **'Preparing local runtime and starting model…'**
  String get settingsPreparingRuntimeAndStartingLocal;

  /// No description provided for @settingsPresetName.
  ///
  /// In en, this message translates to:
  /// **'Preset name'**
  String get settingsPresetName;

  /// No description provided for @settingsPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private Key'**
  String get settingsPrivateKey;

  /// No description provided for @settingsProvider.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get settingsProvider;

  /// No description provided for @settingsProviderCircuitBreakersReset.
  ///
  /// In en, this message translates to:
  /// **'Provider retry cooldowns reset'**
  String get settingsProviderCircuitBreakersReset;

  /// No description provided for @settingsQueryParameterName.
  ///
  /// In en, this message translates to:
  /// **'Query Parameter Name'**
  String get settingsQueryParameterName;

  /// No description provided for @settingsQuickExportSettingsClipboard.
  ///
  /// In en, this message translates to:
  /// **'Quick Export Settings (Clipboard)'**
  String get settingsQuickExportSettingsClipboard;

  /// No description provided for @settingsQuickImportSettingsClipboard.
  ///
  /// In en, this message translates to:
  /// **'Quick Import Settings (Clipboard)'**
  String get settingsQuickImportSettingsClipboard;

  /// No description provided for @settingsReadsOnlyTheFirstTrack.
  ///
  /// In en, this message translates to:
  /// **'Reads only the first track header per NAS album when no cover.jpg sidecar exists'**
  String get settingsReadsOnlyTheFirstTrack;

  /// No description provided for @settingsReceiverDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Receiver Display Name'**
  String get settingsReceiverDisplayName;

  /// No description provided for @settingsRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get settingsRefresh;

  /// No description provided for @settingsRemoveDownloadedEpisodeFilesOnce.
  ///
  /// In en, this message translates to:
  /// **'Remove downloaded episode files once finished'**
  String get settingsRemoveDownloadedEpisodeFilesOnce;

  /// No description provided for @settingsResetBreakers.
  ///
  /// In en, this message translates to:
  /// **'Reset Cooldowns'**
  String get settingsResetBreakers;

  /// No description provided for @settingsResponseParsing.
  ///
  /// In en, this message translates to:
  /// **'Response Parsing'**
  String get settingsResponseParsing;

  /// No description provided for @settingsRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get settingsRestore;

  /// No description provided for @settingsRestoreFullBackup.
  ///
  /// In en, this message translates to:
  /// **'Restore Full Backup'**
  String get settingsRestoreFullBackup;

  /// No description provided for @settingsRestoreFullBackupJson.
  ///
  /// In en, this message translates to:
  /// **'Restore Full Backup (.json)'**
  String get settingsRestoreFullBackupJson;

  /// No description provided for @settingsRestoreSettingsLovedRatingsPlay.
  ///
  /// In en, this message translates to:
  /// **'Restore settings, liked tracks, ratings, play counts, folders, playlists, and custom tags from \"{name}\"? Existing library tracks will not be deleted.'**
  String settingsRestoreSettingsLovedRatingsPlay(Object name);

  /// No description provided for @settingsRestoredSettingsTrackStatesFolders.
  ///
  /// In en, this message translates to:
  /// **'Restored: {settingsRestored} settings · {userStatesRestored} track states · {foldersRestored} folders · {playlistsRestored} playlists ({playlistItemsRestored} items) · {overlaysRestored} custom tags'**
  String settingsRestoredSettingsTrackStatesFolders(
    Object settingsRestored,
    Object userStatesRestored,
    Object foldersRestored,
    Object playlistsRestored,
    Object playlistItemsRestored,
    Object overlaysRestored,
  );

  /// No description provided for @settingsRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get settingsRose;

  /// No description provided for @settingsRunTest.
  ///
  /// In en, this message translates to:
  /// **'Run Test'**
  String get settingsRunTest;

  /// No description provided for @settingsRunningFromAReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Running from a read-only image; move the app to Applications first'**
  String get settingsRunningFromAReadOnly;

  /// No description provided for @settingsSaveCurrentAppearance.
  ///
  /// In en, this message translates to:
  /// **'Save current appearance'**
  String get settingsSaveCurrentAppearance;

  /// No description provided for @settingsSaveFullLibraryBackup.
  ///
  /// In en, this message translates to:
  /// **'Save Full Library Backup'**
  String get settingsSaveFullLibraryBackup;

  /// No description provided for @settingsSaveThisAppearanceOrImport.
  ///
  /// In en, this message translates to:
  /// **'Save this appearance or import a shared preset'**
  String get settingsSaveThisAppearanceOrImport;

  /// No description provided for @settingsSavedEncryptedInOsCredential.
  ///
  /// In en, this message translates to:
  /// **'Saved encrypted in OS credential store'**
  String get settingsSavedEncryptedInOsCredential;

  /// No description provided for @settingsSavedFullBackup.
  ///
  /// In en, this message translates to:
  /// **'Saved full backup: {fileName}'**
  String settingsSavedFullBackup(Object fileName);

  /// No description provided for @settingsSavedSecurelyHidden.
  ///
  /// In en, this message translates to:
  /// **'Saved securely (hidden)'**
  String get settingsSavedSecurelyHidden;

  /// No description provided for @settingsScanLocalMusicNow.
  ///
  /// In en, this message translates to:
  /// **'Scan Local Music Now'**
  String get settingsScanLocalMusicNow;

  /// No description provided for @settingsScanningLocalMusicFolders.
  ///
  /// In en, this message translates to:
  /// **'Scanning local music folders…'**
  String get settingsScanningLocalMusicFolders;

  /// No description provided for @settingsScrapingStrategy.
  ///
  /// In en, this message translates to:
  /// **'Metadata & Caching'**
  String get settingsScrapingStrategy;

  /// No description provided for @settingsSetApiKey.
  ///
  /// In en, this message translates to:
  /// **'Set API Key'**
  String get settingsSetApiKey;

  /// No description provided for @settingsSetAsDefaultAudioPlayer.
  ///
  /// In en, this message translates to:
  /// **'Set as Default Audio Player'**
  String get settingsSetAsDefaultAudioPlayer;

  /// No description provided for @settingsShowTheAiTranslateButton.
  ///
  /// In en, this message translates to:
  /// **'Show the AI translate button on Now Playing lyrics; turning off also unloads the local server.'**
  String get settingsShowTheAiTranslateButton;

  /// No description provided for @settingsShowsWhatsPlayingOnYour.
  ///
  /// In en, this message translates to:
  /// **'Shows what’s playing on your home screen, with playback controls'**
  String get settingsShowsWhatsPlayingOnYour;

  /// No description provided for @settingsStopLlamaServerAutomaticallyAfter.
  ///
  /// In en, this message translates to:
  /// **'Stop the local runtime automatically after inactivity to reclaim memory'**
  String get settingsStopLlamaServerAutomaticallyAfter;

  /// No description provided for @settingsStoppedToggleOnToStart.
  ///
  /// In en, this message translates to:
  /// **'Stopped (toggle on to start now, or auto-starts on demand)'**
  String get settingsStoppedToggleOnToStart;

  /// No description provided for @settingsStoredEncryptedInTheOs.
  ///
  /// In en, this message translates to:
  /// **'Stored encrypted in the OS credential store; never saved in plaintext or displayed back.'**
  String get settingsStoredEncryptedInTheOs;

  /// No description provided for @settingsStoredEncryptedInTheOs2.
  ///
  /// In en, this message translates to:
  /// **'Stored encrypted in the OS credential store; never saved in plaintext or displayed back.'**
  String get settingsStoredEncryptedInTheOs2;

  /// No description provided for @settingsSwitchTranslationBackend.
  ///
  /// In en, this message translates to:
  /// **'Switch & Translation Backend'**
  String get settingsSwitchTranslationBackend;

  /// No description provided for @settingsTargetLanguage.
  ///
  /// In en, this message translates to:
  /// **'Target Language'**
  String get settingsTargetLanguage;

  /// No description provided for @settingsTest.
  ///
  /// In en, this message translates to:
  /// **'Test {name}'**
  String settingsTest(Object name);

  /// No description provided for @settingsTest2.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get settingsTest2;

  /// No description provided for @settingsTheRecommendedHyMt3N1.
  ///
  /// In en, this message translates to:
  /// **'Hy-MT3 1.8B (Apache-2.0) is an independent third-party open-source model with no commercial affiliation with this project. Models are never bundled; you can use a custom mirror, Ollama, or any OpenAI-compatible API instead.'**
  String get settingsTheRecommendedHyMt3N1;

  /// No description provided for @settingsThirdPartyModelNotice.
  ///
  /// In en, this message translates to:
  /// **'Third-Party Model Notice'**
  String get settingsThirdPartyModelNotice;

  /// No description provided for @settingsTopLevelValueMustBe.
  ///
  /// In en, this message translates to:
  /// **'Top-level value must be a JSON object'**
  String get settingsTopLevelValueMustBe;

  /// No description provided for @settingsTrackTitle.
  ///
  /// In en, this message translates to:
  /// **'Track Title'**
  String get settingsTrackTitle;

  /// No description provided for @settingsTranslatesTheFullSongIn.
  ///
  /// In en, this message translates to:
  /// **'Translates the full song in one pass, preserves LRC timestamps, and caches permanently in SQLite.'**
  String get settingsTranslatesTheFullSongIn;

  /// No description provided for @settingsTranslationCache.
  ///
  /// In en, this message translates to:
  /// **'Translation Cache'**
  String get settingsTranslationCache;

  /// No description provided for @settingsTranslatorApiKey.
  ///
  /// In en, this message translates to:
  /// **'Translator API Key'**
  String get settingsTranslatorApiKey;

  /// No description provided for @settingsUnableToReadLyricSettings.
  ///
  /// In en, this message translates to:
  /// **'Unable to read lyric settings'**
  String get settingsUnableToReadLyricSettings;

  /// No description provided for @settingsUpdateArchiveShaN256Verification.
  ///
  /// In en, this message translates to:
  /// **'Update archive SHA-256 verification failed'**
  String get settingsUpdateArchiveShaN256Verification;

  /// No description provided for @settingsUpdateKey.
  ///
  /// In en, this message translates to:
  /// **'Update Key'**
  String get settingsUpdateKey;

  /// No description provided for @settingsUrlTemplate.
  ///
  /// In en, this message translates to:
  /// **'URL Template'**
  String get settingsUrlTemplate;

  /// No description provided for @settingsUrlTemplateMustStartWith.
  ///
  /// In en, this message translates to:
  /// **'URL template must start with http:// or https://'**
  String get settingsUrlTemplateMustStartWith;

  /// No description provided for @settingsYourLauncherCantAddIt.
  ///
  /// In en, this message translates to:
  /// **'Your launcher can\'t add it from here. Long-press the home screen → Widgets → Lekis Music.'**
  String get settingsYourLauncherCantAddIt;

  /// No description provided for @shellBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get shellBrowse;

  /// No description provided for @shellCloseLyrics.
  ///
  /// In en, this message translates to:
  /// **'Close Lyrics'**
  String get shellCloseLyrics;

  /// No description provided for @sourcesAboutHMLeft.
  ///
  /// In en, this message translates to:
  /// **'About {hours}h {rest}m left'**
  String sourcesAboutHMLeft(Object hours, Object rest);

  /// No description provided for @sourcesAboutMLeft.
  ///
  /// In en, this message translates to:
  /// **'About {minutes}m left'**
  String sourcesAboutMLeft(Object minutes);

  /// No description provided for @sourcesAboutSLeft.
  ///
  /// In en, this message translates to:
  /// **'About {seconds}s left'**
  String sourcesAboutSLeft(Object seconds);

  /// No description provided for @sourcesAddToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Add to Library'**
  String get sourcesAddToLibrary;

  /// No description provided for @sourcesAutoScanLocalMusic.
  ///
  /// In en, this message translates to:
  /// **'Auto-Scan Local Music'**
  String get sourcesAutoScanLocalMusic;

  /// No description provided for @sourcesAutoScanLocalMusic2.
  ///
  /// In en, this message translates to:
  /// **'Auto-scan local music'**
  String get sourcesAutoScanLocalMusic2;

  /// No description provided for @sourcesBrowseOnly.
  ///
  /// In en, this message translates to:
  /// **'Browse Only'**
  String get sourcesBrowseOnly;

  /// No description provided for @sourcesBrowsePlay.
  ///
  /// In en, this message translates to:
  /// **'Browse & Play'**
  String get sourcesBrowsePlay;

  /// No description provided for @sourcesChooseFoldersSongs.
  ///
  /// In en, this message translates to:
  /// **'Choose Folders & Songs'**
  String get sourcesChooseFoldersSongs;

  /// No description provided for @sourcesConfirmSelection.
  ///
  /// In en, this message translates to:
  /// **'Confirm Selection'**
  String get sourcesConfirmSelection;

  /// No description provided for @sourcesCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get sourcesCopyCode;

  /// No description provided for @sourcesDeselectAll.
  ///
  /// In en, this message translates to:
  /// **'Deselect All'**
  String get sourcesDeselectAll;

  /// No description provided for @sourcesDlnaDeviceDescriptionUrl.
  ///
  /// In en, this message translates to:
  /// **'DLNA Device Description URL'**
  String get sourcesDlnaDeviceDescriptionUrl;

  /// No description provided for @sourcesDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get sourcesDone;

  /// No description provided for @sourcesEditSelection.
  ///
  /// In en, this message translates to:
  /// **'Edit Selection'**
  String get sourcesEditSelection;

  /// No description provided for @sourcesFastIndexingMode.
  ///
  /// In en, this message translates to:
  /// **'Fast Indexing Mode'**
  String get sourcesFastIndexingMode;

  /// No description provided for @sourcesFoldersSelected.
  ///
  /// In en, this message translates to:
  /// **'{folders} folders selected'**
  String sourcesFoldersSelected(Object folders);

  /// No description provided for @sourcesFoldersSongs.
  ///
  /// In en, this message translates to:
  /// **'{folders} folders · {files} songs'**
  String sourcesFoldersSongs(Object folders, Object files);

  /// No description provided for @sourcesFoldersSongsSelected.
  ///
  /// In en, this message translates to:
  /// **'{folders} folders · {files} songs selected'**
  String sourcesFoldersSongsSelected(Object folders, Object files);

  /// No description provided for @sourcesFoundLocalMusicFolderS.
  ///
  /// In en, this message translates to:
  /// **'Found {addedCount} local music folder(s) and refreshing {rescannedExisting} existing folder(s)'**
  String sourcesFoundLocalMusicFolderS(
    Object addedCount,
    Object rescannedExisting,
  );

  /// No description provided for @sourcesFoundLocalMusicFolderS2.
  ///
  /// In en, this message translates to:
  /// **'Found {addedCount} local music folder(s) and started scanning'**
  String sourcesFoundLocalMusicFolderS2(Object addedCount);

  /// No description provided for @sourcesImportingSelectedItems.
  ///
  /// In en, this message translates to:
  /// **'Importing selected items…'**
  String get sourcesImportingSelectedItems;

  /// No description provided for @sourcesInLibrary.
  ///
  /// In en, this message translates to:
  /// **'In Library'**
  String get sourcesInLibrary;

  /// No description provided for @sourcesIncludedByParentFolder.
  ///
  /// In en, this message translates to:
  /// **'Included by parent folder'**
  String get sourcesIncludedByParentFolder;

  /// No description provided for @sourcesIndexInstantlyByFileName.
  ///
  /// In en, this message translates to:
  /// **'Index instantly by file name without reading audio headers; tags load on playback'**
  String get sourcesIndexInstantlyByFileName;

  /// No description provided for @sourcesNoAudioFilesFoundIn.
  ///
  /// In en, this message translates to:
  /// **'No audio files found in standard local folders — use Add Source to pick a folder'**
  String get sourcesNoAudioFilesFoundIn;

  /// No description provided for @sourcesNoFoldersOrSongsSelected.
  ///
  /// In en, this message translates to:
  /// **'No folders or songs selected'**
  String get sourcesNoFoldersOrSongsSelected;

  /// No description provided for @sourcesOnlyScanSelectedFoldersAnd.
  ///
  /// In en, this message translates to:
  /// **'Only scan selected folders and songs — faster for large libraries'**
  String get sourcesOnlyScanSelectedFoldersAnd;

  /// No description provided for @sourcesOpenPlexAuth.
  ///
  /// In en, this message translates to:
  /// **'Open Plex Auth'**
  String get sourcesOpenPlexAuth;

  /// No description provided for @sourcesOpenPlexTvLinkAnd.
  ///
  /// In en, this message translates to:
  /// **'Open plex.tv/link and enter this 4-character code, or open the auth page directly:'**
  String get sourcesOpenPlexTvLinkAnd;

  /// No description provided for @sourcesPinExpiredTapRefreshTo.
  ///
  /// In en, this message translates to:
  /// **'PIN expired. Tap refresh to generate a new one.'**
  String get sourcesPinExpiredTapRefreshTo;

  /// No description provided for @sourcesPlayFolder.
  ///
  /// In en, this message translates to:
  /// **'Play Folder'**
  String get sourcesPlayFolder;

  /// No description provided for @sourcesPlayNow.
  ///
  /// In en, this message translates to:
  /// **'Play Now'**
  String get sourcesPlayNow;

  /// No description provided for @sourcesPlexAuthorizedChooseAServer.
  ///
  /// In en, this message translates to:
  /// **'Plex authorized. Choose a server to connect:'**
  String get sourcesPlexAuthorizedChooseAServer;

  /// No description provided for @sourcesProcessed.
  ///
  /// In en, this message translates to:
  /// **'Processed {done}'**
  String sourcesProcessed(Object done);

  /// No description provided for @sourcesRetry2.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get sourcesRetry2;

  /// No description provided for @sourcesSaveScanSelected.
  ///
  /// In en, this message translates to:
  /// **'Save & Scan Selected'**
  String get sourcesSaveScanSelected;

  /// No description provided for @sourcesScanAll2.
  ///
  /// In en, this message translates to:
  /// **'Scan All'**
  String get sourcesScanAll2;

  /// No description provided for @sourcesScanAllAudioFilesUnder.
  ///
  /// In en, this message translates to:
  /// **'Scan all audio files under this source root'**
  String get sourcesScanAllAudioFilesUnder;

  /// No description provided for @sourcesScanScope.
  ///
  /// In en, this message translates to:
  /// **'Scan Scope'**
  String get sourcesScanScope;

  /// No description provided for @sourcesScanScope2.
  ///
  /// In en, this message translates to:
  /// **'Scan Scope'**
  String get sourcesScanScope2;

  /// No description provided for @sourcesScanSelectionMode.
  ///
  /// In en, this message translates to:
  /// **'Scan & Selection Mode'**
  String get sourcesScanSelectionMode;

  /// No description provided for @sourcesScanStopped.
  ///
  /// In en, this message translates to:
  /// **'Scan stopped'**
  String get sourcesScanStopped;

  /// No description provided for @sourcesScanningLocalMusic.
  ///
  /// In en, this message translates to:
  /// **'Scanning local music…'**
  String get sourcesScanningLocalMusic;

  /// No description provided for @sourcesScanningSources.
  ///
  /// In en, this message translates to:
  /// **'Scanning {count} sources'**
  String sourcesScanningSources(Object count);

  /// No description provided for @sourcesScanningSourcesFailedToStart.
  ///
  /// In en, this message translates to:
  /// **'Scanning {count} sources, {failed} failed to start'**
  String sourcesScanningSourcesFailedToStart(Object count, Object failed);

  /// No description provided for @sourcesSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get sourcesSelectAll;

  /// No description provided for @sourcesSelectToImport.
  ///
  /// In en, this message translates to:
  /// **'Select to Import'**
  String get sourcesSelectToImport;

  /// No description provided for @sourcesSelectedFoldersSongs.
  ///
  /// In en, this message translates to:
  /// **'Selected Folders & Songs'**
  String get sourcesSelectedFoldersSongs;

  /// No description provided for @sourcesSignInWithPlexPin.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Plex PIN'**
  String get sourcesSignInWithPlexPin;

  /// No description provided for @sourcesSignInWithPlexPin2.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Plex PIN'**
  String get sourcesSignInWithPlexPin2;

  /// No description provided for @sourcesSkipAutomaticScanningBrowseAnd.
  ///
  /// In en, this message translates to:
  /// **'Skip automatic scanning; browse and play directly, import tracks on demand'**
  String get sourcesSkipAutomaticScanningBrowseAnd;

  /// No description provided for @sourcesSongsSelected.
  ///
  /// In en, this message translates to:
  /// **'{files} songs selected'**
  String sourcesSongsSelected(Object files);

  /// No description provided for @sourcesSourceConnectedOpenBrowseFiles.
  ///
  /// In en, this message translates to:
  /// **'Source connected. Open Browse Files to play or import songs on demand.'**
  String get sourcesSourceConnectedOpenBrowseFiles;

  /// No description provided for @sourcesStartedScanningLocalMusicFolder.
  ///
  /// In en, this message translates to:
  /// **'Started scanning {rescannedExisting} local music folder(s)'**
  String sourcesStartedScanningLocalMusicFolder(Object rescannedExisting);

  /// No description provided for @sourcesStopScan.
  ///
  /// In en, this message translates to:
  /// **'Stop Scan'**
  String get sourcesStopScan;

  /// No description provided for @sourcesThisFolderIsEmpty.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty'**
  String get sourcesThisFolderIsEmpty;

  /// No description provided for @sourcesWaitingForAuthorization.
  ///
  /// In en, this message translates to:
  /// **'Waiting for authorization…'**
  String get sourcesWaitingForAuthorization;

  /// No description provided for @statsAlbumNotFoundInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Album not found in library'**
  String get statsAlbumNotFoundInLibrary;

  /// No description provided for @statsAllTime.
  ///
  /// In en, this message translates to:
  /// **'All Time'**
  String get statsAllTime;

  /// No description provided for @statsH.
  ///
  /// In en, this message translates to:
  /// **'{whole}h'**
  String statsH(Object whole);

  /// No description provided for @statsHM.
  ///
  /// In en, this message translates to:
  /// **'{whole}h {minutes}m'**
  String statsHM(Object whole, Object minutes);

  /// No description provided for @statsListeningByHour.
  ///
  /// In en, this message translates to:
  /// **'Listening by Hour'**
  String get statsListeningByHour;

  /// No description provided for @statsListeningStats.
  ///
  /// In en, this message translates to:
  /// **'Listening Stats'**
  String get statsListeningStats;

  /// No description provided for @statsM.
  ///
  /// In en, this message translates to:
  /// **'{total}m'**
  String statsM(Object total);

  /// No description provided for @statsMonthlyListening.
  ///
  /// In en, this message translates to:
  /// **'Monthly Listening'**
  String get statsMonthlyListening;

  /// No description provided for @statsNoListeningHistoryYet.
  ///
  /// In en, this message translates to:
  /// **'No listening history yet'**
  String get statsNoListeningHistoryYet;

  /// No description provided for @statsPlayAFewTracksTo.
  ///
  /// In en, this message translates to:
  /// **'Play a few tracks to see your top artists, albums, and listening hours.'**
  String get statsPlayAFewTracksTo;

  /// No description provided for @statsPlays.
  ///
  /// In en, this message translates to:
  /// **'Plays'**
  String get statsPlays;

  /// No description provided for @statsPlays2.
  ///
  /// In en, this message translates to:
  /// **'{plays} plays'**
  String statsPlays2(Object plays);

  /// No description provided for @statsTimeRange.
  ///
  /// In en, this message translates to:
  /// **'Time range'**
  String get statsTimeRange;

  /// No description provided for @statsTopAlbums.
  ///
  /// In en, this message translates to:
  /// **'Top Albums'**
  String get statsTopAlbums;

  /// No description provided for @statsTopArtists.
  ///
  /// In en, this message translates to:
  /// **'Top Artists'**
  String get statsTopArtists;

  /// No description provided for @statsTopTracks.
  ///
  /// In en, this message translates to:
  /// **'Top Tracks'**
  String get statsTopTracks;

  /// No description provided for @statsTotalTime.
  ///
  /// In en, this message translates to:
  /// **'Total time'**
  String get statsTotalTime;

  /// No description provided for @statsTracks.
  ///
  /// In en, this message translates to:
  /// **'Tracks'**
  String get statsTracks;

  /// No description provided for @statstext.
  ///
  /// In en, this message translates to:
  /// **'{y}'**
  String statstext(Object y);

  /// No description provided for @syncHttpPushedPulledApplied.
  ///
  /// In en, this message translates to:
  /// **'{stamp} · HTTP Pushed {pushed} / Pulled {pulled} / Applied {applied}'**
  String syncHttpPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  );

  /// No description provided for @syncPushedPulledApplied.
  ///
  /// In en, this message translates to:
  /// **'{stamp} · Pushed {pushed} / Pulled {pulled} / Applied {applied}'**
  String syncPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  );

  /// No description provided for @downloadsDownloadFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {detail}'**
  String downloadsDownloadFailedDetail(Object detail);

  /// No description provided for @downloadsNoMatchingDownloads.
  ///
  /// In en, this message translates to:
  /// **'No matching downloads'**
  String get downloadsNoMatchingDownloads;

  /// No description provided for @downloadsNothingInFilter.
  ///
  /// In en, this message translates to:
  /// **'Nothing in this filter'**
  String get downloadsNothingInFilter;

  /// No description provided for @downloadsRemoveFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'Remove download failed: {detail}'**
  String downloadsRemoveFailedDetail(Object detail);

  /// No description provided for @downloadsTotalOnly.
  ///
  /// In en, this message translates to:
  /// **'{size} total'**
  String downloadsTotalOnly(Object size);

  /// No description provided for @downloadsTotalWithActive.
  ///
  /// In en, this message translates to:
  /// **'{size} total · {active} downloading'**
  String downloadsTotalWithActive(Object size, int active);

  /// No description provided for @enrichDoneSummary.
  ///
  /// In en, this message translates to:
  /// **'Done: {summary}'**
  String enrichDoneSummary(Object summary);

  /// No description provided for @libraryCouldntSaveEditsNothingWritten.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Couldn\'t save tag edits for 1 track. Nothing was written.} other{Couldn\'t save tag edits for {count} tracks. Nothing was written.}}'**
  String libraryCouldntSaveEditsNothingWritten(int count);

  /// No description provided for @libraryCouldntSaveSongs.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Couldn’t save 1 song} other{Couldn’t save {count} songs}}'**
  String libraryCouldntSaveSongs(int count);

  /// No description provided for @libraryDuplicateGroupCount.
  ///
  /// In en, this message translates to:
  /// **'{groups, plural, =1{1 duplicate group} other{{groups} duplicate groups}}'**
  String libraryDuplicateGroupCount(int groups);

  /// No description provided for @libraryFieldListSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get libraryFieldListSeparator;

  /// No description provided for @libraryFieldsWritten.
  ///
  /// In en, this message translates to:
  /// **'Fields written: {fields}'**
  String libraryFieldsWritten(Object fields);

  /// No description provided for @libraryScanCompleteWithFailed.
  ///
  /// In en, this message translates to:
  /// **'{failed, plural, =1{Scan complete: {checked} files checked, {unreadable} unreadable; 1 source couldn’t be opened} other{Scan complete: {checked} files checked, {unreadable} unreadable; {failed} sources couldn’t be opened}}'**
  String libraryScanCompleteWithFailed(
    Object checked,
    Object unreadable,
    int failed,
  );

  /// No description provided for @librarySongCountShort.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String librarySongCountShort(int count);

  /// No description provided for @libraryTracksInLibraryPeriod.
  ///
  /// In en, this message translates to:
  /// **'{tracks, plural, =1{1 track in library.} other{{tracks} tracks in library.}}'**
  String libraryTracksInLibraryPeriod(int tracks);

  /// No description provided for @navPodcasts.
  ///
  /// In en, this message translates to:
  /// **'Podcasts'**
  String get navPodcasts;

  /// No description provided for @nowPlayingArtistListSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get nowPlayingArtistListSeparator;

  /// No description provided for @nowPlayingCoverArtFor.
  ///
  /// In en, this message translates to:
  /// **'Cover art for {title}'**
  String nowPlayingCoverArtFor(Object title);

  /// No description provided for @nowPlayingCoverArtForBy.
  ///
  /// In en, this message translates to:
  /// **'Cover art for {title} by {artists}'**
  String nowPlayingCoverArtForBy(Object title, Object artists);

  /// No description provided for @nowPlayingSkipSilence.
  ///
  /// In en, this message translates to:
  /// **'Skip silence'**
  String get nowPlayingSkipSilence;

  /// No description provided for @nowPlayingTranslateToLang.
  ///
  /// In en, this message translates to:
  /// **'Translate to {lang} ({code})'**
  String nowPlayingTranslateToLang(Object lang, Object code);

  /// No description provided for @playerAddedToQueue.
  ///
  /// In en, this message translates to:
  /// **'Added to queue'**
  String get playerAddedToQueue;

  /// No description provided for @playerAddedToQueueCount.
  ///
  /// In en, this message translates to:
  /// **'Added to queue ({count} songs)'**
  String playerAddedToQueueCount(int count);

  /// No description provided for @playerDeletedTrack.
  ///
  /// In en, this message translates to:
  /// **'Deleted track'**
  String get playerDeletedTrack;

  /// No description provided for @playerPlayingNext.
  ///
  /// In en, this message translates to:
  /// **'Playing next'**
  String get playerPlayingNext;

  /// No description provided for @playerPlayingNextCount.
  ///
  /// In en, this message translates to:
  /// **'Playing next ({count} songs)'**
  String playerPlayingNextCount(int count);

  /// No description provided for @playlistAddedTracksAlready.
  ///
  /// In en, this message translates to:
  /// **'; {already} already in the playlist'**
  String playlistAddedTracksAlready(int already);

  /// No description provided for @playlistAddedTracksBase.
  ///
  /// In en, this message translates to:
  /// **'Added {added} tracks to \"{name}\"'**
  String playlistAddedTracksBase(int added, Object name);

  /// No description provided for @playlistAddedTracksFailed.
  ///
  /// In en, this message translates to:
  /// **'; {failed} failed'**
  String playlistAddedTracksFailed(int failed);

  /// No description provided for @playlistCopiedExport.
  ///
  /// In en, this message translates to:
  /// **'Copied {format} text ({n, plural, =1{1 entry} other{{n} entries}})'**
  String playlistCopiedExport(Object format, int n);

  /// No description provided for @playlistDetailReorderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 song · reorder with up/down} other{{n} songs · reorder with up/down}}'**
  String playlistDetailReorderSubtitle(int n);

  /// No description provided for @playlistEntryCountMessage.
  ///
  /// In en, this message translates to:
  /// **'\"{name}\" has {n, plural, =1{1 entry} other{{n} entries}}.'**
  String playlistEntryCountMessage(Object name, int n);

  /// No description provided for @playlistImportedSummary.
  ///
  /// In en, this message translates to:
  /// **'Imported {matched, plural, =1{1 song} other{{matched} songs}} (of {total, plural, =1{1 entry} other{{total} entries}}).'**
  String playlistImportedSummary(int matched, int total);

  /// No description provided for @playlistImportedWithMissing.
  ///
  /// In en, this message translates to:
  /// **'Imported {matched, plural, =1{1 song} other{{matched} songs}}; {missing, plural, =1{1 path} other{{missing} paths}} not matched (of {total, plural, =1{1 entry} other{{total} entries}}).'**
  String playlistImportedWithMissing(int matched, int missing, int total);

  /// No description provided for @playlistMediaServerCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 media server} other{{n} media servers}}'**
  String playlistMediaServerCount(int n);

  /// No description provided for @playlistMoreSongs.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 more song…} other{{n} more songs…}}'**
  String playlistMoreSongs(int n);

  /// No description provided for @playlistPreviewMatches.
  ///
  /// In en, this message translates to:
  /// **'Preview: {n, plural, =1{1 match} other{{n} matches}}'**
  String playlistPreviewMatches(int n);

  /// No description provided for @playlistSmartMatched.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Smart playlist · 1 match} other{Smart playlist · {n} matches}}'**
  String playlistSmartMatched(int n);

  /// No description provided for @playlistSmartMatchedCapped.
  ///
  /// In en, this message translates to:
  /// **'Smart playlist · {n}+ matches'**
  String playlistSmartMatchedCapped(int n);

  /// No description provided for @playlistSongCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 song} other{{n} songs}}'**
  String playlistSongCount(int n);

  /// No description provided for @playlistSyncedFromServer.
  ///
  /// In en, this message translates to:
  /// **'Synced {count, plural, =1{1 playlist} other{{count} playlists}} from \"{serverName}\"'**
  String playlistSyncedFromServer(Object serverName, int count);

  /// No description provided for @playlistSyncedFromServers.
  ///
  /// In en, this message translates to:
  /// **'Synced {count, plural, =1{1 playlist} other{{count} playlists}} from servers'**
  String playlistSyncedFromServers(int count);

  /// No description provided for @playlistSyncedWithFailures.
  ///
  /// In en, this message translates to:
  /// **'Synced {count, plural, =1{1 playlist} other{{count} playlists}} ({failedServers} failed)'**
  String playlistSyncedWithFailures(int count, int failedServers);

  /// No description provided for @pluginImportedRulesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Imported 1 community rule} other{Imported {count} community rules}}'**
  String pluginImportedRulesCount(int count);

  /// No description provided for @pluginInstalledCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 plugin installed} other{{count} plugins installed}}'**
  String pluginInstalledCount(int count);

  /// No description provided for @podcastAlreadySubscribedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} existing'**
  String podcastAlreadySubscribedCount(int count);

  /// No description provided for @podcastFailedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} failed'**
  String podcastFailedCount(int count);

  /// No description provided for @podcastImportFailedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} failed'**
  String podcastImportFailedCount(int count);

  /// No description provided for @podcastNewEpisodesCount.
  ///
  /// In en, this message translates to:
  /// **'{count} new'**
  String podcastNewEpisodesCount(int count);

  /// No description provided for @podcastRefreshedCount.
  ///
  /// In en, this message translates to:
  /// **'Refreshed {count}'**
  String podcastRefreshedCount(int count);

  /// No description provided for @podcastSubscribedCount.
  ///
  /// In en, this message translates to:
  /// **'Subscribed {count}'**
  String podcastSubscribedCount(int count);

  /// No description provided for @searchAppleDeveloperTokenHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your Apple Music developer token; replace it when it expires.'**
  String get searchAppleDeveloperTokenHint;

  /// No description provided for @searchResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'Search Results'**
  String get searchResultsTitle;

  /// No description provided for @searchSpotifyAccessTokenHint.
  ///
  /// In en, this message translates to:
  /// **'Use your Spotify Web API access token. Replace it when it expires.'**
  String get searchSpotifyAccessTokenHint;

  /// No description provided for @settingsConfidenceAutoApply.
  ///
  /// In en, this message translates to:
  /// **'Confidence: {percent}% (Auto-apply)'**
  String settingsConfidenceAutoApply(int percent);

  /// No description provided for @settingsConfidenceReviewQueue.
  ///
  /// In en, this message translates to:
  /// **'Confidence: {percent}% (Review queue)'**
  String settingsConfidenceReviewQueue(int percent);

  /// No description provided for @settingsDedupeMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged {groups} groups ({tracks} duplicates)'**
  String settingsDedupeMerged(int groups, int tracks);

  /// No description provided for @settingsDedupeMergedWithFp.
  ///
  /// In en, this message translates to:
  /// **'Merged {groups} groups ({tracks} duplicates), fingerprinted {fingerprinted} files'**
  String settingsDedupeMergedWithFp(int groups, int tracks, int fingerprinted);

  /// No description provided for @settingsDlnaRunningOnPort.
  ///
  /// In en, this message translates to:
  /// **'Running on port {port} · Cast from phones or UPnP apps to this device'**
  String settingsDlnaRunningOnPort(Object port);

  /// No description provided for @settingsDownloadsSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} tracks · {size}'**
  String settingsDownloadsSummary(int count, Object size);

  /// No description provided for @settingsDownloadsSummaryActive.
  ///
  /// In en, this message translates to:
  /// **'{count} tracks · {size} · {active} active'**
  String settingsDownloadsSummaryActive(int count, Object size, int active);

  /// No description provided for @settingsFileCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 file} other{{n} files}}'**
  String settingsFileCount(int n);

  /// No description provided for @settingsLangZhCn.
  ///
  /// In en, this message translates to:
  /// **'Simplified Chinese'**
  String get settingsLangZhCn;

  /// No description provided for @settingsLangZhTw.
  ///
  /// In en, this message translates to:
  /// **'Traditional Chinese'**
  String get settingsLangZhTw;

  /// No description provided for @settingsLocalServerRunningIdle.
  ///
  /// In en, this message translates to:
  /// **'Running · 127.0.0.1:{port} · idle {idleSecs}s'**
  String settingsLocalServerRunningIdle(Object port, Object idleSecs);

  /// No description provided for @settingsLocalServerStarted.
  ///
  /// In en, this message translates to:
  /// **'Local inference server started'**
  String get settingsLocalServerStarted;

  /// No description provided for @settingsLocalServerStartedPort.
  ///
  /// In en, this message translates to:
  /// **'Local inference server started (127.0.0.1:{port})'**
  String settingsLocalServerStartedPort(Object port);

  /// No description provided for @settingsLowMemoryWarning.
  ///
  /// In en, this message translates to:
  /// **'Device memory is limited. Running Hy-MT3 1.8B locally recommends 4 GB+ RAM; consider a remote OpenAI-compatible API or LAN Ollama to avoid running out of memory.'**
  String get settingsLowMemoryWarning;

  /// No description provided for @settingsLowMemoryWarningMb.
  ///
  /// In en, this message translates to:
  /// **'Device memory is limited ({ramMb} MB). Running Hy-MT3 1.8B locally recommends 4 GB+ RAM; consider a remote OpenAI-compatible API or LAN Ollama to avoid running out of memory.'**
  String settingsLowMemoryWarningMb(Object ramMb);

  /// No description provided for @settingsOfflineModelLanguagesRam.
  ///
  /// In en, this message translates to:
  /// **'102 languages · Rec. RAM ≥ {ramGb} GB'**
  String settingsOfflineModelLanguagesRam(Object ramGb);

  /// No description provided for @settingsScrobbleQueueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Queue empty'**
  String get settingsScrobbleQueueEmpty;

  /// No description provided for @settingsScrobbleQueued.
  ///
  /// In en, this message translates to:
  /// **'{n} queued'**
  String settingsScrobbleQueued(int n);

  /// No description provided for @settingsSourcesCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 source} other{{n} sources}}'**
  String settingsSourcesCount(int n);

  /// No description provided for @settingsTrackCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 track} other{{n} tracks}}'**
  String settingsTrackCount(int n);

  /// No description provided for @sourcesAudioFilesHere.
  ///
  /// In en, this message translates to:
  /// **'{n} audio files here'**
  String sourcesAudioFilesHere(int n);

  /// No description provided for @sourcesFoundDevices.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Found 1 device} other{Found {n} devices}}'**
  String sourcesFoundDevices(int n);

  /// No description provided for @sourcesNoAudioFilesHere.
  ///
  /// In en, this message translates to:
  /// **'No audio files here'**
  String get sourcesNoAudioFilesHere;

  /// No description provided for @statsUncategorized.
  ///
  /// In en, this message translates to:
  /// **'Uncategorized'**
  String get statsUncategorized;

  /// Eyebrow label on the Internet Radio screen.
  ///
  /// In en, this message translates to:
  /// **'Radio'**
  String get radioEyebrow;

  /// Field label for scrobbling API key.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get settingsScrobbleApiKey;

  /// Field label for scrobbling API secret.
  ///
  /// In en, this message translates to:
  /// **'API Secret'**
  String get settingsScrobbleApiSecret;

  /// Field label for scrobbling session key.
  ///
  /// In en, this message translates to:
  /// **'Session Key'**
  String get settingsScrobbleSessionKey;

  /// Field label for ListenBrainz user token.
  ///
  /// In en, this message translates to:
  /// **'User Token'**
  String get settingsScrobbleUserToken;

  /// Menu / button that opens the shareable lyrics card editor.
  ///
  /// In en, this message translates to:
  /// **'Share Lyrics Card'**
  String get nowPlayingShareLyricsCard;

  /// Title of the lyrics card sheet.
  ///
  /// In en, this message translates to:
  /// **'Share Lyrics'**
  String get nowPlayingShareLyricsTitle;

  /// Subtitle of the lyrics card sheet.
  ///
  /// In en, this message translates to:
  /// **'Pick up to {max} lines'**
  String nowPlayingLyricsPosterPickLines(int max);

  /// Section label above the selectable lyric lines.
  ///
  /// In en, this message translates to:
  /// **'Lines'**
  String get nowPlayingLyricsPosterLines;

  /// Hint shown when the user tries to select more lines than allowed.
  ///
  /// In en, this message translates to:
  /// **'A card holds up to {max} lines'**
  String nowPlayingLyricsPosterLimit(int max);

  /// Section label for the card visual theme.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get nowPlayingLyricsPosterStyle;

  /// Card theme tinted from the album artwork.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get nowPlayingLyricsPosterThemeAlbum;

  /// Translucent frosted-glass card theme.
  ///
  /// In en, this message translates to:
  /// **'Frosted'**
  String get nowPlayingLyricsPosterThemeGlass;

  /// Warm paper card theme with an orange accent.
  ///
  /// In en, this message translates to:
  /// **'Editorial'**
  String get nowPlayingLyricsPosterThemeEditorial;

  /// Pure black high-contrast card theme.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get nowPlayingLyricsPosterThemeOled;

  /// 1:1 card aspect ratio.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get nowPlayingLyricsPosterSquare;

  /// 9:16 card aspect ratio.
  ///
  /// In en, this message translates to:
  /// **'Story'**
  String get nowPlayingLyricsPosterStory;

  /// Toggle that adds translation lines to the card.
  ///
  /// In en, this message translates to:
  /// **'Include translation'**
  String get nowPlayingLyricsPosterTranslation;

  /// Exports the lyrics card as a PNG.
  ///
  /// In en, this message translates to:
  /// **'Save Image'**
  String get nowPlayingLyricsPosterSaveImage;

  /// Copies the selected lyrics as a quote.
  ///
  /// In en, this message translates to:
  /// **'Copy Text'**
  String get nowPlayingLyricsPosterCopyText;

  /// Status after the card image is saved.
  ///
  /// In en, this message translates to:
  /// **'Image saved'**
  String get nowPlayingLyricsPosterSaved;

  /// Status when saving the card image fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the image'**
  String get nowPlayingLyricsPosterSaveFailed;

  /// Status after the lyric quote is copied.
  ///
  /// In en, this message translates to:
  /// **'Quote copied'**
  String get nowPlayingLyricsPosterCopied;

  /// Accessibility label of the card preview.
  ///
  /// In en, this message translates to:
  /// **'Lyrics card preview'**
  String get nowPlayingLyricsPosterPreview;

  /// Queue tab with upcoming tracks.
  ///
  /// In en, this message translates to:
  /// **'Up Next'**
  String get playerQueueUpNext;

  /// Queue tab with recently played tracks.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get playerQueueHistory;

  /// Empty state title of the queue history tab.
  ///
  /// In en, this message translates to:
  /// **'Nothing played yet'**
  String get playerQueueHistoryEmpty;

  /// Empty state detail of the queue history tab.
  ///
  /// In en, this message translates to:
  /// **'Tracks you play will show up here.'**
  String get playerQueueHistoryEmptyDetail;

  /// Error state of the queue history tab.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load history'**
  String get playerQueueHistoryFailed;

  /// Tooltip of the per-row menu in the queue history tab.
  ///
  /// In en, this message translates to:
  /// **'Track actions'**
  String get playerQueueHistoryActions;

  /// Action to play all tracks in a folder and its subfolders.
  ///
  /// In en, this message translates to:
  /// **'Play with Subfolders'**
  String get folderPlayWithSubfolders;

  /// Action to play only direct tracks in the current folder.
  ///
  /// In en, this message translates to:
  /// **'Play Folder Only'**
  String get folderPlayFolderOnly;

  /// Action to insert a folder and its subfolders right after the current track.
  ///
  /// In en, this message translates to:
  /// **'Play Folder & Subfolders Next'**
  String get folderPlayNextWithSubfolders;

  /// Action to append direct tracks of a folder to the queue.
  ///
  /// In en, this message translates to:
  /// **'Add Folder to Queue'**
  String get folderAddToQueue;

  /// Action to append a folder and all subfolder tracks to the queue.
  ///
  /// In en, this message translates to:
  /// **'Add Folder & Subfolders to Queue'**
  String get folderAddWithSubfoldersToQueue;

  /// Feedback toast after appending folder tracks to the queue.
  ///
  /// In en, this message translates to:
  /// **'Added {count} tracks to queue'**
  String folderAddedTracksToQueue(int count);

  /// Feedback toast after inserting folder tracks next in the queue.
  ///
  /// In en, this message translates to:
  /// **'Playing {count} tracks next'**
  String folderPlayingTracksNext(int count);

  /// Empty feedback when a folder and its subfolders contain no playable tracks.
  ///
  /// In en, this message translates to:
  /// **'No tracks in this folder or its subfolders'**
  String get folderNoTracksInSubtree;

  /// Label for the infinite autoplay toggle in queue and player controls.
  ///
  /// In en, this message translates to:
  /// **'Autoplay'**
  String get playerAutoplay;

  /// Subtitle/tooltip explaining how Autoplay works.
  ///
  /// In en, this message translates to:
  /// **'Automatically queue similar songs when the queue ends'**
  String get playerAutoplaySubtitle;

  /// Feedback message when Autoplay is turned on.
  ///
  /// In en, this message translates to:
  /// **'Autoplay enabled'**
  String get playerAutoplayEnabled;

  /// Feedback message when Autoplay is turned off.
  ///
  /// In en, this message translates to:
  /// **'Autoplay disabled'**
  String get playerAutoplayDisabled;

  /// Title for real-time vocal attenuation / Sing mode.
  ///
  /// In en, this message translates to:
  /// **'Sing Mode'**
  String get nowPlayingSingMode;

  /// Label for the vocal attenuation slider or feature.
  ///
  /// In en, this message translates to:
  /// **'Vocal Reduction'**
  String get nowPlayingVocalReduction;

  /// Label indicating the remaining vocal level.
  ///
  /// In en, this message translates to:
  /// **'Vocal Level'**
  String get nowPlayingVocalLevel;

  /// Short action/label for lowering vocals in Sing mode.
  ///
  /// In en, this message translates to:
  /// **'Reduce Vocals'**
  String get nowPlayingReduceVocals;

  /// Minimum/off label for the vocal reduction slider.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get nowPlayingVocalOff;

  /// Maximum label for the vocal reduction slider.
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get nowPlayingVocalMax;

  /// Hint shown when exclusive bit-perfect output bypasses vocal reduction DSP.
  ///
  /// In en, this message translates to:
  /// **'Bypassed in exclusive bit-perfect mode'**
  String get nowPlayingVocalExclusiveBypassHint;

  /// Sheet title for the Signal Path & Credits inspector.
  ///
  /// In en, this message translates to:
  /// **'Signal Path & Credits'**
  String get signalPathAndCreditsTitle;

  /// Tab label for the audio signal path view.
  ///
  /// In en, this message translates to:
  /// **'Signal Path'**
  String get signalPathTab;

  /// Tab label for track credits and metadata.
  ///
  /// In en, this message translates to:
  /// **'Credits'**
  String get signalPathCreditsTab;

  /// Badge indicating bit-perfect exclusive output with no DSP or resampling.
  ///
  /// In en, this message translates to:
  /// **'Bit-Perfect'**
  String get signalPathBitPerfect;

  /// Badge indicating lossless audio decoding.
  ///
  /// In en, this message translates to:
  /// **'Lossless'**
  String get signalPathLossless;

  /// Badge indicating sample-rate conversion is active.
  ///
  /// In en, this message translates to:
  /// **'Resampled'**
  String get signalPathResampled;

  /// Signal path stage label for the audio source file/stream.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get signalPathSource;

  /// Signal path stage label for the audio decoder.
  ///
  /// In en, this message translates to:
  /// **'Decoder'**
  String get signalPathDecoder;

  /// Signal path stage label for real-time DSP nodes.
  ///
  /// In en, this message translates to:
  /// **'DSP Processing'**
  String get signalPathDspProcessing;

  /// Signal path stage label for the audio output backend and device.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get signalPathOutput;

  /// Output mode label for exclusive audio output.
  ///
  /// In en, this message translates to:
  /// **'Exclusive'**
  String get signalPathExclusive;

  /// Output mode label for shared system-mixer output.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get signalPathShared;

  /// Short badge label for DSD over PCM output.
  ///
  /// In en, this message translates to:
  /// **'DoP'**
  String get signalPathDop;

  /// Status badge indicating a signal path node is active.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get signalPathActive;

  /// Status badge indicating a signal path node is bypassed.
  ///
  /// In en, this message translates to:
  /// **'Bypassed'**
  String get signalPathBypassed;

  /// Signal path node label for ReplayGain loudness normalization.
  ///
  /// In en, this message translates to:
  /// **'ReplayGain'**
  String get signalPathReplayGain;

  /// Empty state label when no audio session is active.
  ///
  /// In en, this message translates to:
  /// **'No audio playing'**
  String get signalPathIdle;

  /// Signal path node label for the lookahead true-peak limiter.
  ///
  /// In en, this message translates to:
  /// **'True Peak Limiter'**
  String get signalPathLimiter;

  /// Signal path node label for BS2B headphone crossfeed.
  ///
  /// In en, this message translates to:
  /// **'Crossfeed'**
  String get signalPathCrossfeed;

  /// Signal path node label for the 10-band graphic equalizer.
  ///
  /// In en, this message translates to:
  /// **'10-Band EQ'**
  String get signalPathGraphicEq;

  /// Signal path node label for the parametric equalizer with active band count.
  ///
  /// In en, this message translates to:
  /// **'Parametric EQ ({count} bands)'**
  String signalPathParametricEq(int count);

  /// Signal path node label for stereo channel balance.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get signalPathBalance;

  /// Signal path node label for tempo speed and pitch shifting.
  ///
  /// In en, this message translates to:
  /// **'Speed & Pitch'**
  String get signalPathTempoPitch;

  /// Signal path node label for silence skipping.
  ///
  /// In en, this message translates to:
  /// **'Skip Silence'**
  String get signalPathSkipSilence;

  /// Output device display name when using the OS default audio device.
  ///
  /// In en, this message translates to:
  /// **'System Default'**
  String get signalPathSystemDefaultDevice;

  /// Credits row label for composer.
  ///
  /// In en, this message translates to:
  /// **'Composer'**
  String get creditsComposer;

  /// Credits row label for classical work.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get creditsWork;

  /// Credits row label for classical movement.
  ///
  /// In en, this message translates to:
  /// **'Movement'**
  String get creditsMovement;

  /// Credits row label for album artist.
  ///
  /// In en, this message translates to:
  /// **'Album Artist'**
  String get creditsAlbumArtist;

  /// Credits row label for release year.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get creditsYear;

  /// Credits row label for track genre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get creditsGenre;

  /// Credits row label for play count.
  ///
  /// In en, this message translates to:
  /// **'Play Count'**
  String get creditsPlayCount;

  /// Credits row label for source file path.
  ///
  /// In en, this message translates to:
  /// **'File Path'**
  String get creditsFilePath;

  /// Button label to copy the track file path.
  ///
  /// In en, this message translates to:
  /// **'Copy Path'**
  String get creditsCopyPath;

  /// Toast confirmation after copying the track file path.
  ///
  /// In en, this message translates to:
  /// **'Path copied'**
  String get creditsPathCopied;

  /// Toggle to reopen the last visited tab and folder when the app starts.
  ///
  /// In en, this message translates to:
  /// **'Restore last view on startup'**
  String get settingsRememberLastView;

  /// Subtitle explaining the restore last view on startup setting.
  ///
  /// In en, this message translates to:
  /// **'Reopen the last visited tab and folder instead of starting on Home'**
  String get settingsRememberLastViewHint;

  /// Accessibility label for the draggable divider next to the navigation sidebar.
  ///
  /// In en, this message translates to:
  /// **'Resize navigation sidebar (double-click to reset)'**
  String get paneResizeSidebarHint;

  /// Accessibility label for the draggable divider between the folder tree and track list.
  ///
  /// In en, this message translates to:
  /// **'Resize folder tree pane (double-click to reset)'**
  String get paneResizeFolderTreeHint;

  /// Accessibility label for the draggable divider next to the queue/lyrics side panel.
  ///
  /// In en, this message translates to:
  /// **'Resize side panel (double-click to reset)'**
  String get paneResizeContextPanelHint;

  /// Tooltip and semantics label for expanding a folder node in the folder tree.
  ///
  /// In en, this message translates to:
  /// **'Expand {name}'**
  String folderExpandAction(String name);

  /// Tooltip and semantics label for collapsing a folder node in the folder tree.
  ///
  /// In en, this message translates to:
  /// **'Collapse {name}'**
  String folderCollapseAction(String name);

  /// Tooltip and semantics label for the inline scroll-to-seek pill on synced lyrics.
  ///
  /// In en, this message translates to:
  /// **'Seek to {timestamp}'**
  String nowPlayingSeekToLyricLine(String timestamp);

  /// Tooltip for the lyrics toolbar toggle that opens the inline ±0.5s timing offset bar.
  ///
  /// In en, this message translates to:
  /// **'Lyrics timing offset'**
  String get nowPlayingLyricsTimingOffset;

  /// Home shelf header for recently added albums.
  ///
  /// In en, this message translates to:
  /// **'Recently Added Albums'**
  String get homeRecentlyAddedAlbums;

  /// Home compact shelf header for recently added songs.
  ///
  /// In en, this message translates to:
  /// **'Recently Added Songs'**
  String get homeRecentlyAddedSongs;

  /// Home quick-entry pill label for opening downloaded offline tracks.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get homeQuickDownloaded;

  /// Batch multi-select toolbar button to select all tracks in the current list.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get librarySelectAll;

  /// Batch multi-select toolbar button to deselect all currently selected tracks.
  ///
  /// In en, this message translates to:
  /// **'Deselect All'**
  String get libraryDeselectAll;

  /// Toast shown when Select All reaches the single-batch limit on a very large list.
  ///
  /// In en, this message translates to:
  /// **'Selected the first {count} songs (batch limit)'**
  String libraryBatchSelectCapped(int count);

  /// Toast shown after batch-favoriting selected tracks.
  ///
  /// In en, this message translates to:
  /// **'Added {count} songs to favorites'**
  String libraryBatchFavorited(int count);

  /// Toast shown after batch-unfavoriting selected tracks.
  ///
  /// In en, this message translates to:
  /// **'Removed {count} songs from favorites'**
  String libraryBatchUnfavorited(int count);

  /// Toast shown after enqueueing selected tracks for offline download.
  ///
  /// In en, this message translates to:
  /// **'Queued {count} songs for offline download'**
  String libraryBatchQueuedDownloads(int count);

  /// Toast shown when batch download finds all selected tracks are already local or downloaded.
  ///
  /// In en, this message translates to:
  /// **'Selected songs are already available offline'**
  String get libraryBatchAlreadyDownloaded;

  /// Playback setting toggle to automatically skip tracks that fail to resolve or open.
  ///
  /// In en, this message translates to:
  /// **'Auto-skip unplayable tracks'**
  String get settingsAutoSkipUnplayable;

  /// Subtitle explaining the auto-skip unplayable tracks setting.
  ///
  /// In en, this message translates to:
  /// **'Automatically advance to the next playable track when a file is missing or fails to open'**
  String get settingsAutoSkipUnplayableHint;

  /// Toast shown when playback automatically skips an unplayable track whose title is known.
  ///
  /// In en, this message translates to:
  /// **'Skipped unplayable track: {title}'**
  String playerSkippedUnplayableTrack(Object title);

  /// Toast shown when playback automatically skips an unplayable track without a known title.
  ///
  /// In en, this message translates to:
  /// **'Skipped an unplayable track'**
  String get playerSkippedUnplayableTrackGeneric;

  /// Segmented tab label for music-genre and sound-signature equalizer presets.
  ///
  /// In en, this message translates to:
  /// **'Sound Styles'**
  String get eqCategoryStyles;

  /// Segmented tab label for headphone AutoEQ compensation presets.
  ///
  /// In en, this message translates to:
  /// **'Headphones'**
  String get eqCategoryHeadphones;

  /// Quick reset chip label for flat 0 dB equalizer response.
  ///
  /// In en, this message translates to:
  /// **'Flat'**
  String get eqPresetFlat;

  /// Sound-style equalizer preset name: Pop.
  ///
  /// In en, this message translates to:
  /// **'Pop'**
  String get eqPresetPop;

  /// Sound-style equalizer preset name: Rock.
  ///
  /// In en, this message translates to:
  /// **'Rock'**
  String get eqPresetRock;

  /// Sound-style equalizer preset name: Jazz.
  ///
  /// In en, this message translates to:
  /// **'Jazz'**
  String get eqPresetJazz;

  /// Sound-style equalizer preset name: Electronic.
  ///
  /// In en, this message translates to:
  /// **'Electronic'**
  String get eqPresetElectronic;

  /// Sound-style equalizer preset name: Vocal.
  ///
  /// In en, this message translates to:
  /// **'Vocal'**
  String get eqPresetVocal;

  /// Sound-style equalizer preset name: Bass Boost.
  ///
  /// In en, this message translates to:
  /// **'Bass Boost'**
  String get eqPresetBassBoost;

  /// Sound-style equalizer preset name: Classical.
  ///
  /// In en, this message translates to:
  /// **'Classical'**
  String get eqPresetClassical;

  /// Sound-style equalizer preset name: Acoustic.
  ///
  /// In en, this message translates to:
  /// **'Acoustic'**
  String get eqPresetAcoustic;

  /// Sound-style equalizer preset name: Late Night / Soft.
  ///
  /// In en, this message translates to:
  /// **'Late Night'**
  String get eqPresetLateNight;

  /// Description for the Pop equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Full low-mids and crisp vocal presence for modern pop'**
  String get eqStylePopDesc;

  /// Description for the Rock equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Punchy drums and forward guitars with cleaner mids'**
  String get eqStyleRockDesc;

  /// Description for the Jazz equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Warm upright bass and smooth brass highs with instrument separation'**
  String get eqStyleJazzDesc;

  /// Description for the Electronic equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Deep sub-bass extension and sparkling synth harmonics'**
  String get eqStyleElectronicDesc;

  /// Description for the Vocal equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Focused vocal clarity with tamed rumble and sibilance'**
  String get eqStyleVocalDesc;

  /// Description for the Bass Boost equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Strong sub and mid-bass punch while keeping vocals clear'**
  String get eqStyleBassBoostDesc;

  /// Description for the Classical equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Wide soundstage and natural string air for dynamic music'**
  String get eqStyleClassicalDesc;

  /// Description for the Acoustic equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Warm wooden resonance and crisp string transients'**
  String get eqStyleAcousticDesc;

  /// Description for the Late Night equalizer style preset.
  ///
  /// In en, this message translates to:
  /// **'Gentle low-volume loudness contour with softer upper mids'**
  String get eqStyleLateNightDesc;

  /// Library sort option ordering tracks or albums by release year.
  ///
  /// In en, this message translates to:
  /// **'Release Year'**
  String get librarySortReleaseYear;

  /// Library sort option ordering tracks or albums by file modification time.
  ///
  /// In en, this message translates to:
  /// **'File Modified'**
  String get librarySortFileModified;

  /// Action label to remove a single track from playback history.
  ///
  /// In en, this message translates to:
  /// **'Remove from history'**
  String get historyRemoveFromHistory;

  /// Toast confirmation after removing a track from playback history.
  ///
  /// In en, this message translates to:
  /// **'Removed from playback history'**
  String get historyRemovedTrack;

  /// Action label and dialog title for clearing all playback history.
  ///
  /// In en, this message translates to:
  /// **'Clear history'**
  String get historyClearAll;

  /// Confirmation message before clearing all playback history.
  ///
  /// In en, this message translates to:
  /// **'Remove all tracks from playback history? Your favorites, ratings, and playlists will not be affected.'**
  String get historyClearAllConfirm;

  /// Toast confirmation after clearing all playback history.
  ///
  /// In en, this message translates to:
  /// **'Playback history cleared'**
  String get historyCleared;

  /// Appearance setting label controlling vertical spacing of track and queue rows.
  ///
  /// In en, this message translates to:
  /// **'List density'**
  String get settingsListDensity;

  /// Subtitle explaining that list density changes row spacing without clamping text scale.
  ///
  /// In en, this message translates to:
  /// **'Adjust row spacing in track and queue lists without shrinking text size'**
  String get settingsListDensityHint;

  /// Default comfortable list row density option.
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get settingsListDensityComfortable;

  /// Denser compact list row density option.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get settingsListDensityCompact;

  /// Action label to reveal a local audio file in Windows Explorer.
  ///
  /// In en, this message translates to:
  /// **'Show in Explorer'**
  String get localFileShowInExplorer;

  /// Action label to reveal a local audio file in macOS Finder.
  ///
  /// In en, this message translates to:
  /// **'Reveal in Finder'**
  String get localFileRevealInFinder;

  /// Action label to reveal a local audio file in the system file manager.
  ///
  /// In en, this message translates to:
  /// **'Show in File Manager'**
  String get localFileShowInFileManager;

  /// Action label to open a library folder in Windows Explorer.
  ///
  /// In en, this message translates to:
  /// **'Show Folder in Explorer'**
  String get localFileShowFolderInExplorer;

  /// Action label to open a library folder in macOS Finder.
  ///
  /// In en, this message translates to:
  /// **'Reveal Folder in Finder'**
  String get localFileRevealFolderInFinder;

  /// Action label to open a library folder in the system file manager.
  ///
  /// In en, this message translates to:
  /// **'Show Folder in File Manager'**
  String get localFileShowFolderInFileManager;

  /// Action label to jump to the track's parent folder inside Library -> Folders.
  ///
  /// In en, this message translates to:
  /// **'Locate in Library Folder'**
  String get localFileLocateInLibraryFolder;

  /// Destructive menu action to delete a local audio file from disk.
  ///
  /// In en, this message translates to:
  /// **'Delete File from Disk…'**
  String get localFileDeleteFromDisk;

  /// Multi-select toolbar button to delete selected local audio files.
  ///
  /// In en, this message translates to:
  /// **'Delete Local Files…'**
  String get localFileBatchDelete;

  /// SnackBar message shown when attempting to reveal a missing local file.
  ///
  /// In en, this message translates to:
  /// **'File not found on disk'**
  String get localFileMissingOnDisk;

  /// SnackBar message shown when revealing a file or folder fails.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file manager'**
  String get localFileRevealFailed;

  /// SnackBar message shown when a track's folder cannot be resolved.
  ///
  /// In en, this message translates to:
  /// **'Could not find this track\'s folder in the library'**
  String get localFileFolderNotFound;

  /// SnackBar message shown when trying to delete a non-local track file.
  ///
  /// In en, this message translates to:
  /// **'Only local files can be deleted from disk'**
  String get localFileNotLocal;

  /// Dialog title shown when deleting a local file is blocked for safety.
  ///
  /// In en, this message translates to:
  /// **'Cannot Delete This File'**
  String get localFileDeleteBlockedTitle;

  /// Explanation shown when deletion is blocked because the track is part of a CUE sheet.
  ///
  /// In en, this message translates to:
  /// **'This track comes from a CUE disc image. Deleting it would affect the whole album image and other tracks.'**
  String get localFileDeleteBlockedCue;

  /// Explanation shown when deletion is blocked because multiple tracks reference the same file.
  ///
  /// In en, this message translates to:
  /// **'This audio file is shared by {count} tracks. Remove the split references before deleting.'**
  String localFileDeleteBlockedShared(int count);

  /// Fallback explanation shown when deletion is blocked for safety.
  ///
  /// In en, this message translates to:
  /// **'This file cannot be deleted safely right now.'**
  String get localFileDeleteBlockedGeneric;

  /// Confirmation dialog title for deleting a single local audio file.
  ///
  /// In en, this message translates to:
  /// **'Delete Local File?'**
  String get localFileDeleteTitle;

  /// Note explaining that other sources for the same unified track remain.
  ///
  /// In en, this message translates to:
  /// **'Only this local file copy will be deleted. {count} other source(s) remain in your library.'**
  String localFileDeleteOtherSourcesNote(int count);

  /// Note warning that deleting the currently playing track advances or stops playback.
  ///
  /// In en, this message translates to:
  /// **'This track is currently playing. Playback will advance or stop.'**
  String get localFileDeleteNowPlayingNote;

  /// Toggle label to move deleted file to OS Trash (macOS/Linux).
  ///
  /// In en, this message translates to:
  /// **'Move to Trash'**
  String get localFileMoveToTrash;

  /// Toggle label to move deleted file to Windows Recycle Bin.
  ///
  /// In en, this message translates to:
  /// **'Move to Recycle Bin'**
  String get localFileMoveToRecycleBin;

  /// Helper text when Move to Trash is enabled.
  ///
  /// In en, this message translates to:
  /// **'You can restore the file later from the system Trash.'**
  String get localFileTrashHint;

  /// Helper text when Move to Recycle Bin is enabled.
  ///
  /// In en, this message translates to:
  /// **'You can restore the file later from the Recycle Bin.'**
  String get localFileRecycleBinHint;

  /// Destructive warning when permanent delete is selected.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete the file from disk and cannot be undone.'**
  String get localFilePermanentDeleteWarning;

  /// Confirm button label for moving to Trash.
  ///
  /// In en, this message translates to:
  /// **'Move to Trash'**
  String get localFileConfirmTrash;

  /// Confirm button label for moving to Recycle Bin.
  ///
  /// In en, this message translates to:
  /// **'Move to Recycle Bin'**
  String get localFileConfirmRecycleBin;

  /// Confirm button label for permanent deletion.
  ///
  /// In en, this message translates to:
  /// **'Delete Permanently'**
  String get localFileConfirmDeletePermanently;

  /// SnackBar message after moving a track file to Trash.
  ///
  /// In en, this message translates to:
  /// **'Moved \"{title}\" to Trash'**
  String localFileTrashed(String title);

  /// SnackBar message after moving a track file to Recycle Bin.
  ///
  /// In en, this message translates to:
  /// **'Moved \"{title}\" to Recycle Bin'**
  String localFileRecycled(String title);

  /// SnackBar message after permanently deleting a track file.
  ///
  /// In en, this message translates to:
  /// **'Deleted \"{title}\" from disk'**
  String localFileDeleted(String title);

  /// SnackBar message when deleting a local file fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete file: {error}'**
  String localFileDeleteFailed(String error);

  /// SnackBar message when querying local file metadata fails.
  ///
  /// In en, this message translates to:
  /// **'Could not inspect local file: {error}'**
  String localFileInspectFailed(String error);

  /// Confirmation dialog title for batch local file deletion.
  ///
  /// In en, this message translates to:
  /// **'Delete Local Files?'**
  String get localFileBatchDeleteTitle;

  /// Summary line in batch delete confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Ready to delete {count} local file(s) ({size}).'**
  String localFileBatchDeleteSummary(int count, String size);

  /// Skipped item count note in batch delete confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'{count} item(s) will be skipped (CUE, shared, remote, or missing).'**
  String localFileBatchDeleteSkipped(int count);

  /// SnackBar message when none of the selected tracks can be deleted safely.
  ///
  /// In en, this message translates to:
  /// **'No deletable local files in the selection.'**
  String get localFileBatchDeleteNone;

  /// Progress dialog title while deleting selected local files.
  ///
  /// In en, this message translates to:
  /// **'Deleting local files…'**
  String get localFileBatchDeleting;

  /// SnackBar summary after batch moving files to Trash.
  ///
  /// In en, this message translates to:
  /// **'Moved {deleted} file(s) to Trash, skipped {skipped}.'**
  String localFileBatchTrashedResult(int deleted, int skipped);

  /// SnackBar summary after batch moving files to Recycle Bin.
  ///
  /// In en, this message translates to:
  /// **'Moved {deleted} file(s) to Recycle Bin, skipped {skipped}.'**
  String localFileBatchRecycledResult(int deleted, int skipped);

  /// SnackBar summary after batch permanently deleting files.
  ///
  /// In en, this message translates to:
  /// **'Deleted {deleted} file(s) from disk, skipped {skipped}.'**
  String localFileBatchDeletedResult(int deleted, int skipped);

  /// Action label to trigger a rescan of a folder's source.
  ///
  /// In en, this message translates to:
  /// **'Rescan Source'**
  String get localFileRescanSource;

  /// SnackBar message when a folder source rescan starts.
  ///
  /// In en, this message translates to:
  /// **'Rescan started for \"{name}\"'**
  String localFileRescanStarted(String name);

  /// SnackBar message when starting a folder source rescan fails.
  ///
  /// In en, this message translates to:
  /// **'Failed to rescan source: {error}'**
  String localFileRescanFailed(String error);

  /// Command palette action to reveal the currently playing local file.
  ///
  /// In en, this message translates to:
  /// **'Show Current Track in File Manager'**
  String get cmdPaletteShowCurrentTrackInFileManager;

  /// Command palette action to jump to the currently playing track's library folder.
  ///
  /// In en, this message translates to:
  /// **'Locate Current Track in Library Folder'**
  String get cmdPaletteLocateCurrentTrackInFolder;

  /// Appearance setting title for custom application-wide text scaling (70% to 200%).
  ///
  /// In en, this message translates to:
  /// **'Font size'**
  String get settingsFontScale;

  /// Helper text describing the custom font scaling slider.
  ///
  /// In en, this message translates to:
  /// **'Scale interface text from 70% to 200% on top of the system setting'**
  String get settingsFontScaleHint;

  /// Compact button label to reset custom font scaling back to 100%.
  ///
  /// In en, this message translates to:
  /// **'Reset 100%'**
  String get settingsFontScaleReset;

  /// Sample track title displayed in the live font size preview card.
  ///
  /// In en, this message translates to:
  /// **'Moonlight on the Sea'**
  String get settingsFontScalePreviewTitle;

  /// Sample artist and album line displayed in the live font size preview card.
  ///
  /// In en, this message translates to:
  /// **'Lekis · Nocturne Sessions'**
  String get settingsFontScalePreviewSubtitle;

  /// Tooltip clarifying that Sync State synchronizes multi-device playback/favorites metadata rather than rescanning audio files.
  ///
  /// In en, this message translates to:
  /// **'Sync liked tracks, playlists & play history across devices (use Rescan to refresh music files)'**
  String get sourcesSyncTooltip;

  /// Empty state shown in SourceDetail when the source has been deleted.
  ///
  /// In en, this message translates to:
  /// **'This source is no longer available'**
  String get sourcesNotFound;

  /// Sync summary on a read-only share when remote changes were pulled and no local outbox ops remain.
  ///
  /// In en, this message translates to:
  /// **'Read-only share (upload skipped): pulled {pulled} · applied {applied}'**
  String syncReportReadOnlyPulled(int pulled, int applied);

  /// Sync summary on a read-only share when remote changes were pulled and local outbox ops remain pending.
  ///
  /// In en, this message translates to:
  /// **'Read-only share (upload skipped, {pending} local pending): pulled {pulled} · applied {applied}'**
  String syncReportReadOnlyPulledPending(int pulled, int applied, int pending);

  /// Sync summary on a read-only share with pending local changes and no remote device logs.
  ///
  /// In en, this message translates to:
  /// **'Read-only share: upload skipped ({pending} local pending) · no remote device sync logs found'**
  String syncReportReadOnlyNoRemoteLogs(int pending);

  /// Sync summary on a read-only share with no pending local changes and no remote device logs.
  ///
  /// In en, this message translates to:
  /// **'Read-only share: upload skipped · no remote device sync logs found'**
  String get syncReportReadOnlyNoRemoteLogsClean;

  /// Sync summary on a read-only share with pending local changes when already caught up with remote devices.
  ///
  /// In en, this message translates to:
  /// **'Read-only share: upload skipped ({pending} local pending) · already up to date'**
  String syncReportReadOnlyUpToDate(int pending);

  /// Sync summary on a read-only share with no pending local changes and already caught up with remote devices.
  ///
  /// In en, this message translates to:
  /// **'Read-only share: upload skipped · already up to date'**
  String get syncReportReadOnlyUpToDateClean;

  /// Sync summary when a share has zero pushed, pulled, applied ops and zero remote devices.
  ///
  /// In en, this message translates to:
  /// **'No remote device sync logs found on this share (use Rescan to refresh music files)'**
  String get syncReportNoRemoteLogs;

  /// Sync summary when sync succeeded with zero new changes.
  ///
  /// In en, this message translates to:
  /// **'Already up to date (no new changes)'**
  String get syncReportUpToDate;

  /// Home shelf title for saved queue sessions.
  ///
  /// In en, this message translates to:
  /// **'Saved Queues'**
  String get queueStashSectionTitle;

  /// Title of the queue session switcher and manager sheet.
  ///
  /// In en, this message translates to:
  /// **'Queue Sessions'**
  String get queueStashSheetTitle;

  /// Button label on the Home saved queues shelf to open the manager sheet.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get queueStashManage;

  /// Action label to save the current playback queue as a named session.
  ///
  /// In en, this message translates to:
  /// **'Save Queue Session'**
  String get queueStashSaveCurrent;

  /// Confirm button label when saving a queue session.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get queueStashSaveAction;

  /// Primary action label to update the currently active queue session.
  ///
  /// In en, this message translates to:
  /// **'Update \"{name}\"'**
  String queueStashUpdateActive(String name);

  /// Action label to save the current queue as a new named session copy.
  ///
  /// In en, this message translates to:
  /// **'Save as New Copy'**
  String get queueStashSaveAsNew;

  /// Action label to start a fresh empty playback queue.
  ///
  /// In en, this message translates to:
  /// **'New Empty Queue'**
  String get queueStashNewEmptyQueue;

  /// Confirmation message shown when starting a new empty queue while the current queue is unsaved.
  ///
  /// In en, this message translates to:
  /// **'Your current queue is unsaved. Save it as a session first, or clear it to start fresh.'**
  String get queueStashNewQueueConfirmBody;

  /// Button label to save the current unsaved queue before starting a new empty queue.
  ///
  /// In en, this message translates to:
  /// **'Save & Start New'**
  String get queueStashSaveAndStartNew;

  /// Button label to discard the current unsaved queue and start an empty queue.
  ///
  /// In en, this message translates to:
  /// **'Start Empty'**
  String get queueStashDiscardAndStartNew;

  /// Queue bar label when the current queue is unsaved and one or more saved sessions exist.
  ///
  /// In en, this message translates to:
  /// **'Unsaved Queue · {count} saved'**
  String queueStashUnsavedCount(int count);

  /// Short label indicating the current playback queue is not bound to a saved session.
  ///
  /// In en, this message translates to:
  /// **'Unsaved Queue'**
  String get queueStashUnsaved;

  /// Badge shown on the saved queue session currently bound to playback.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get queueStashActiveBadge;

  /// Action to switch to a saved queue session and start playing.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get queueStashResume;

  /// Action to load a saved queue session without starting playback.
  ///
  /// In en, this message translates to:
  /// **'Load Paused'**
  String get queueStashLoadPaused;

  /// Menu action to overwrite a saved queue session with the current playback queue.
  ///
  /// In en, this message translates to:
  /// **'Overwrite with Current'**
  String get queueStashOverwriteWithCurrent;

  /// Dialog title confirming overwriting an existing queue session.
  ///
  /// In en, this message translates to:
  /// **'Overwrite Session?'**
  String get queueStashOverwriteConfirmTitle;

  /// Dialog body confirming overwriting an existing queue session.
  ///
  /// In en, this message translates to:
  /// **'Replace \"{name}\" with your current queue and playback position?'**
  String queueStashOverwriteConfirmBody(String name);

  /// Action label to rename a saved queue session.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get queueStashRename;

  /// Dialog title for renaming a saved queue session.
  ///
  /// In en, this message translates to:
  /// **'Rename Queue Session'**
  String get queueStashRenameTitle;

  /// Dialog title confirming deletion of a saved queue session.
  ///
  /// In en, this message translates to:
  /// **'Delete Queue Session?'**
  String get queueStashDeleteConfirmTitle;

  /// Dialog body confirming deletion of a saved queue session.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\"? Your library tracks and current playback will not be affected.'**
  String queueStashDeleteConfirmBody(String name);

  /// Text field label for a queue session name.
  ///
  /// In en, this message translates to:
  /// **'Session Name'**
  String get queueStashNameLabel;

  /// Validation error when a queue session name is blank.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name'**
  String get queueStashNameEmpty;

  /// Empty state title inside the queue sessions sheet.
  ///
  /// In en, this message translates to:
  /// **'No saved queue sessions yet'**
  String get queueStashEmptyTitle;

  /// Empty state explanation inside the queue sessions sheet.
  ///
  /// In en, this message translates to:
  /// **'Save your current queue to bookmark its tracks, order, and playback position for 1-click resume.'**
  String get queueStashEmptyDetail;

  /// SnackBar message after switching to and resuming a saved queue session.
  ///
  /// In en, this message translates to:
  /// **'Switched to \"{name}\"'**
  String queueStashSwitched(String name);

  /// SnackBar message after loading a saved queue session in paused state.
  ///
  /// In en, this message translates to:
  /// **'Loaded \"{name}\" (paused)'**
  String queueStashLoadedPaused(String name);

  /// Suffix appended to switch SnackBar when some tracks in the saved session are no longer in the library.
  ///
  /// In en, this message translates to:
  /// **'{count} unavailable tracks skipped'**
  String queueStashDroppedMissing(int count);

  /// SnackBar action label to stash the unsaved queue replaced by a session switch.
  ///
  /// In en, this message translates to:
  /// **'Save previous'**
  String get queueStashSavePrevious;

  /// Default name prefix when saving the previous replaced queue from the SnackBar.
  ///
  /// In en, this message translates to:
  /// **'Previous Queue'**
  String get queueStashPreviousDefaultName;

  /// Fallback name prefix when suggesting a timestamp-based queue session name.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get queueStashDefaultPrefix;

  /// SnackBar confirmation after creating a new queue session.
  ///
  /// In en, this message translates to:
  /// **'Saved queue session \"{name}\"'**
  String queueStashSaved(String name);

  /// SnackBar confirmation after updating or overwriting a queue session.
  ///
  /// In en, this message translates to:
  /// **'Updated queue session \"{name}\"'**
  String queueStashUpdated(String name);

  /// SnackBar confirmation after saving the previously replaced unsaved queue.
  ///
  /// In en, this message translates to:
  /// **'Saved previous queue as \"{name}\"'**
  String queueStashSavedPrevious(String name);

  /// SnackBar confirmation after starting a new empty queue.
  ///
  /// In en, this message translates to:
  /// **'Started a new empty queue'**
  String get queueStashStartedNew;

  /// SnackBar confirmation after saving the current queue and starting a new empty queue.
  ///
  /// In en, this message translates to:
  /// **'Saved \"{name}\" and started a new queue'**
  String queueStashSavedAndStartedNew(String name);

  /// SnackBar confirmation after deleting a queue session.
  ///
  /// In en, this message translates to:
  /// **'Deleted queue session \"{name}\"'**
  String queueStashDeleted(String name);

  /// SnackBar confirmation after renaming a queue session.
  ///
  /// In en, this message translates to:
  /// **'Renamed to \"{name}\"'**
  String queueStashRenamed(String name);

  /// SnackBar error message when a queue session operation fails.
  ///
  /// In en, this message translates to:
  /// **'Queue session action failed: {error}'**
  String queueStashActionFailed(String error);

  /// Tooltip on the queue session switcher bar inside the queue panel.
  ///
  /// In en, this message translates to:
  /// **'Switch or manage queue sessions'**
  String get queueStashBarTooltip;

  /// Tooltip on the quick bookmark button inside the queue session bar.
  ///
  /// In en, this message translates to:
  /// **'Save current queue session'**
  String get queueStashQuickSaveTooltip;

  /// Tooltip for the overflow menu button on a queue session item.
  ///
  /// In en, this message translates to:
  /// **'Session actions'**
  String get queueStashMoreActions;

  /// Message shown when attempting to save an empty playback queue.
  ///
  /// In en, this message translates to:
  /// **'Current queue is empty'**
  String get queueStashCurrentQueueEmpty;

  /// Message shown when the queue contains only ephemeral/non-persistable items.
  ///
  /// In en, this message translates to:
  /// **'Temporary or external tracks cannot be saved as a queue session'**
  String get queueStashUnsupportedTracks;

  /// Error shown when a referenced saved queue session no longer exists.
  ///
  /// In en, this message translates to:
  /// **'Queue session not found'**
  String get queueStashErrNotFound;

  /// Error shown when trying to save the previously replaced unsaved queue after it is no longer available.
  ///
  /// In en, this message translates to:
  /// **'No previous unsaved queue is available to save'**
  String get queueStashErrNoPreviousQueue;

  /// Error shown when switching to a saved queue session whose tracks were all deleted from the library.
  ///
  /// In en, this message translates to:
  /// **'All tracks in this queue session have been removed from the library'**
  String get queueStashErrAllTracksRemoved;

  /// Error shown when attempting to switch queue sessions while participating as a member of a spatial soundfield.
  ///
  /// In en, this message translates to:
  /// **'Leave the spatial soundfield before switching queues'**
  String get queueStashErrSpatialMemberActive;

  /// Error shown when the saved queue session limit has been reached.
  ///
  /// In en, this message translates to:
  /// **'Reached the maximum of {limit} saved queue sessions; delete an old one first'**
  String queueStashErrLimitReached(int limit);

  /// Error shown when a queue session name exceeds the maximum character length.
  ///
  /// In en, this message translates to:
  /// **'Session name cannot exceed {max} characters'**
  String queueStashErrNameTooLong(int max);

  /// Auth mode segment label for connecting to Emby or Jellyfin with an API key.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get sourcesAuthApiKey;

  /// Auth mode segment label for connecting to Emby or Jellyfin with a username and password.
  ///
  /// In en, this message translates to:
  /// **'Username & Password'**
  String get sourcesAuthUsernamePassword;

  /// Privacy notice explaining that Emby/Jellyfin password sign-in only stores the returned access token and never stores the password.
  ///
  /// In en, this message translates to:
  /// **'Signs in once to obtain an access token. Your password is never saved.'**
  String get sourcesPasswordLoginNotice;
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
