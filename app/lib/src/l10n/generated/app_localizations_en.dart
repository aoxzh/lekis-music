// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Lekis Music';

  @override
  String get navHome => 'Home';

  @override
  String get navLibrary => 'Library';

  @override
  String get navPlaylists => 'Playlists';

  @override
  String get navSearch => 'Search';

  @override
  String get navSources => 'Sources';

  @override
  String get navSettings => 'Settings';

  @override
  String get actionPlay => 'Play';

  @override
  String get actionPause => 'Pause';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionSave => 'Save';

  @override
  String get actionRetry => 'Retry';

  @override
  String get settingsWriteSharedIndex => 'Write Shared Scan Index';

  @override
  String get settingsWriteEnrichSidecars => 'Save Metadata to Source Folders';

  @override
  String get settingsSidecarBackfillNow => 'Export Existing Metadata Now';

  @override
  String get desktopLyricsTitle => 'Desktop Lyrics';

  @override
  String get desktopLyricsToggleTooltip => 'Desktop Lyrics';

  @override
  String get desktopLyricsShow => 'Show Desktop Lyrics';

  @override
  String get desktopLyricsMenuBarShow => 'Show Menu Bar Lyrics';

  @override
  String get desktopLyricsMenuBarHint =>
      'Show the current line in the macOS menu bar; click for playback controls. Works independently of the desktop overlay.';

  @override
  String get desktopLyricsShowHint =>
      'A compact lyrics panel, independent of menu bar lyrics';

  @override
  String get desktopLyricsLocked => 'Lock Overlay (Click-Through)';

  @override
  String get desktopLyricsLockedHint =>
      'Clicks pass through when locked; hover the lock icon to unlock anytime';

  @override
  String get desktopLyricsTwoLine => 'Two-Line Display';

  @override
  String get desktopLyricsTwoLineHint => 'Show translation or next lyric line';

  @override
  String get desktopLyricsFontSize => 'Font Size';

  @override
  String get desktopLyricsOpacity => 'Opacity';

  @override
  String get syncTitle => 'Multi-Device Sync';

  @override
  String get syncHint =>
      'Sync liked tracks, playlists & history via NAS or shared folder';

  @override
  String get syncSectionChannel => 'Sync Folder';

  @override
  String get syncChannelHint =>
      'Pick a filesystem source reachable by all devices (e.g. NAS SMB / WebDAV). Lekis stores incremental operation logs in .lekis/sync/ with no server or account.';

  @override
  String get syncSourceLabel => 'Sync Source';

  @override
  String get syncSourceNone => 'Sync Disabled';

  @override
  String get syncNoFilesystemSources =>
      'No filesystem sources available yet (Local / SMB / WebDAV / NFS / SFTP).';

  @override
  String get syncAddSourceHint =>
      'Add a shared folder in Sources first, then select it here';

  @override
  String get syncSectionStatus => 'Sync Status';

  @override
  String get syncSyncNow => 'Sync Now';

  @override
  String get syncSyncing => 'Syncing…';

  @override
  String get syncIdle => 'Ready';

  @override
  String get syncUnavailable => 'Last sync failed or folder unreachable';

  @override
  String get syncAutoOnLaunch => 'Auto-Sync on Launch';

  @override
  String get syncAutoOnLaunchHint => 'Sync automatically when Lekis starts';

  @override
  String get syncNeverSynced => 'Never synced';

  @override
  String get syncWhatIsSyncedTitle => 'What Gets Synced';

  @override
  String get syncWhatIsSyncedBody =>
      'Liked tracks, 1–5 star ratings, playlists, play counts, lyrics offsets & custom tags; audio files and local settings stay per-device.';

  @override
  String syncReport(int pushed, int pulled, int applied) {
    return 'Pushed $pushed · Pulled $pulled · Applied $applied';
  }

  @override
  String syncLastSynced(String summary) {
    return 'Last sync: $summary';
  }

  @override
  String syncFailed(String detail) {
    return 'Sync failed: $detail';
  }

  @override
  String get enrichTitle => 'Metadata Review';

  @override
  String enrichTitleWithCount(int n) {
    return 'Metadata Review ($n)';
  }

  @override
  String get enrichAcceptAll => 'Accept All';

  @override
  String get enrichAcceptAllConfirmTitle => 'Accept All?';

  @override
  String enrichAcceptAllConfirmBody(int n) {
    return 'Apply all $n auto-matched artwork, lyrics, and tag updates. You can still edit them manually later.';
  }

  @override
  String get enrichCancel => 'Cancel';

  @override
  String get enrichConfirm => 'Accept All';

  @override
  String enrichAcceptedAll(int n) {
    return 'Accepted $n';
  }

  @override
  String get enrichAccept => 'Accept';

  @override
  String get enrichReject => 'Reject';

  @override
  String get enrichAccepted => 'Accepted';

  @override
  String get enrichRejected => 'Rejected';

  @override
  String get enrichEmptyTitle => 'Nothing to Review';

  @override
  String get enrichEmptyBody =>
      'Low-confidence artwork, lyrics, and tag matches appear here for your approval.';

  @override
  String get enrichLoadFailed => 'Failed to load review queue';

  @override
  String get enrichRetry => 'Retry';

  @override
  String get enrichKindArtwork => 'Artwork';

  @override
  String get enrichKindLyrics => 'Lyrics';

  @override
  String get enrichKindTags => 'Tags';

  @override
  String get enrichKindOther => 'Other';

  @override
  String get enrichCurrent => 'Current';

  @override
  String get enrichProposed => 'Proposed';

  @override
  String get enrichNone => 'None';

  @override
  String get enrichUnknownTrack => 'Unknown Track';

  @override
  String enrichScore(int percent) {
    return 'Match $percent%';
  }

  @override
  String enrichFromSource(String source) {
    return 'From $source';
  }

  @override
  String get enrichUnreadablePayload =>
      'This suggestion cannot be parsed and can be rejected.';

  @override
  String get enrichTagTitle => 'Title';

  @override
  String get enrichTagArtists => 'Artists';

  @override
  String get enrichTagAlbum => 'Album';

  @override
  String get enrichTagYear => 'Year';

  @override
  String get enrichTagTrackNo => 'Track #';

  @override
  String get enrichTagDiscNo => 'Disc #';

  @override
  String get enrichTagGenres => 'Genres';

  @override
  String get enrichListSeparator => ', ';

  @override
  String get radioTitle => 'Internet Radio';

  @override
  String get radioIntro =>
      'Public stations from Radio Browser. Favorites are saved locally, or add your own stream URL.';

  @override
  String get radioTabPopular => 'Popular';

  @override
  String get radioTabFavorites => 'Favorites';

  @override
  String get radioTabCustom => 'Custom';

  @override
  String get radioTabRecent => 'Recent';

  @override
  String get radioSearchHint => 'Search stations, e.g. Jazz, News, BBC';

  @override
  String get radioLocalSearchHint => 'Search name, country, or tag';

  @override
  String get radioSortBy => 'Sort';

  @override
  String get radioSortDefault => 'Default Order';

  @override
  String get radioSortNameAsc => 'Name A–Z';

  @override
  String get radioSortNameDesc => 'Name Z–A';

  @override
  String get radioNoMatch => 'No Matching Stations';

  @override
  String get radioNoMatchBody => 'Try another name, country, language, or tag.';

  @override
  String get radioClearSearch => 'Clear Search';

  @override
  String get radioSearch => 'Search';

  @override
  String get radioClear => 'Clear';

  @override
  String get radioRefresh => 'Refresh';

  @override
  String get radioRetry => 'Retry';

  @override
  String get radioAllCountries => 'All Countries';

  @override
  String get radioAllLanguages => 'All Languages';

  @override
  String get radioAllTags => 'All Tags';

  @override
  String get radioCountry => 'Country';

  @override
  String get radioLanguage => 'Language';

  @override
  String get radioTag => 'Tag / Genre';

  @override
  String get radioFilterFailed => 'Failed to load filters; showing common list';

  @override
  String get radioPopularEmpty => 'No Stations Found';

  @override
  String get radioPopularEmptyBody =>
      'Try another keyword or broaden country / language / tag filters.';

  @override
  String get radioFavoritesEmpty => 'No Favorite Stations';

  @override
  String get radioFavoritesEmptyBody =>
      'Tap the heart on any station to save it here.';

  @override
  String get radioCustomEmpty => 'No Custom Stations';

  @override
  String get radioCustomEmptyBody =>
      'Add an http/https stream URL or paste an M3U / PLS playlist.';

  @override
  String get radioRecentEmpty => 'No Recent Stations';

  @override
  String get radioRecentEmptyBody =>
      'Play any station and it will appear here.';

  @override
  String get radioLoadFailed => 'Failed to load stations';

  @override
  String get radioLoadMore => 'Load More';

  @override
  String get radioLoadingMore => 'Loading…';

  @override
  String get radioNoMore => 'No more stations';

  @override
  String get radioPlay => 'Play';

  @override
  String get radioPause => 'Pause';

  @override
  String get radioFavorite => 'Favorite';

  @override
  String get radioUnfavorite => 'Unfavorite';

  @override
  String get radioDeleteCustom => 'Delete Station';

  @override
  String get radioDeleteTitle => 'Delete this station?';

  @override
  String radioDeleteBody(String name) {
    return '\"$name\" will be removed from this device and your favorites.';
  }

  @override
  String get radioDelete => 'Delete';

  @override
  String get radioCancel => 'Cancel';

  @override
  String get radioAddCustom => 'Add Custom Station';

  @override
  String get radioAddCustomShort => 'Add Station';

  @override
  String get radioFieldName => 'Name';

  @override
  String get radioFieldNameHint => 'e.g. My Jazz Radio';

  @override
  String get radioFieldAddress => 'Stream URL / M3U / PLS';

  @override
  String get radioFieldAddressHint =>
      'Starts with http:// or https://, or paste M3U/PLS playlist text';

  @override
  String get radioFieldHomepage => 'Homepage (Optional)';

  @override
  String get radioParseAndSave => 'Parse & Save';

  @override
  String get radioSaving => 'Saving…';

  @override
  String get radioAddressRequired => 'Please enter a stream URL or M3U/PLS';

  @override
  String get radioAdded => 'Custom station added';

  @override
  String get radioDeleted => 'Custom station deleted';

  @override
  String get radioStarted => 'Now playing';

  @override
  String get radioPlayed => 'Playback started';

  @override
  String get radioFavoriteDone => 'Added to favorites';

  @override
  String get radioUnfavoriteDone => 'Removed from favorites';

  @override
  String get radioActionFailed => 'Action failed';

  @override
  String get radioNetworkHint =>
      'Public API mirrors rotate automatically if blocked';

  @override
  String get pluginTitle => 'Plugins';

  @override
  String get pluginManageTitle => 'Local Plugins';

  @override
  String get pluginInstall => 'Install Plugin';

  @override
  String get pluginInstallFolder => 'Install from Folder';

  @override
  String get pluginInstallZip => 'Install from .zip';

  @override
  String get pluginImportSource => 'Import an online source';

  @override
  String get pluginInstallLink => 'Install from link';

  @override
  String get pluginBrowse => 'Browse plugin catalog';

  @override
  String get pluginCatalogTitle => 'Plugin catalog';

  @override
  String get pluginDefaultSource => 'Default community catalog';

  @override
  String get pluginBuiltinSourceToggle => 'Use the default community catalog';

  @override
  String get pluginBuiltinSourceHint =>
      'When off, the built-in community catalog is not loaded or shown. Your own plugin sources and installed plugins keep working.';

  @override
  String get pluginAddSource => 'Add plugin source';

  @override
  String get pluginSourceUrlLabel => 'Plugin catalog HTTPS URL';

  @override
  String get pluginSourceUrlHint => 'https://example.com/catalog.json';

  @override
  String get pluginSourceInvalid =>
      'Invalid plugin source URL, or it is already added';

  @override
  String get pluginSourceAdded => 'Plugin source added';

  @override
  String get pluginSourceRemoved => 'Plugin source removed';

  @override
  String get pluginRemoveSource => 'Remove plugin source';

  @override
  String get pluginSourceLoadFailed => 'Could not load plugin source';

  @override
  String get pluginSourceEmpty => 'This plugin source has no plugins';

  @override
  String get pluginCatalogLoading => 'Loading plugin catalog…';

  @override
  String get pluginCatalogFailed => 'Could not load the plugin catalog';

  @override
  String get pluginCatalogEmpty => 'The catalog is empty';

  @override
  String get pluginDownloadInstall => 'Download and install';

  @override
  String get pluginChecksumMismatch =>
      'The package SHA-256 does not match the catalog. Installation stopped.';

  @override
  String get pluginProviderNotice =>
      'Plugins are made and maintained by third-party community contributors, not by Lekis Music. Neither Lekis Music nor any content rights holder (such as Bilibili) is affiliated with, endorses, or is connected to these plugins; the plugin author and the respective rights holders are responsible for the content and services they provide.';

  @override
  String get pluginSourceHint =>
      'After installing a source plugin, select it in Search. You can also install a ZIP or use an HTTPS link from the plugin author.';

  @override
  String get pluginInstallHint =>
      'The package must contain plugin.json at its root or inside a single top-level folder';

  @override
  String get pluginInstallCancel => 'Cancel';

  @override
  String get pluginInstalled => 'Plugin installed';

  @override
  String get pluginInstallFailed => 'Failed to install plugin';

  @override
  String get pluginInstallInvalid =>
      'Invalid plugin package or already installed';

  @override
  String get pluginInstallNoPath => 'No file path selected';

  @override
  String get pluginInstallFolderUnsupported =>
      'On Android, zip the plugin folder and install from .zip.';

  @override
  String get pluginEmptyTitle => 'No Plugins Installed';

  @override
  String get pluginEmptyHint =>
      'Plugins add extra lyrics, artwork, or source providers';

  @override
  String get pluginLoadFailed => 'Failed to load plugins';

  @override
  String get pluginRetry => 'Retry';

  @override
  String get pluginRefresh => 'Refresh';

  @override
  String get pluginEnabled => 'Enabled';

  @override
  String get pluginDisabled => 'Disabled';

  @override
  String get pluginRemove => 'Remove Plugin';

  @override
  String get pluginRemoveTitle => 'Remove Plugin?';

  @override
  String pluginRemoveBody(String name) {
    return '\"$name\" and its data will be removed. This cannot be undone.';
  }

  @override
  String get pluginCancel => 'Cancel';

  @override
  String get pluginConfirmRemove => 'Remove';

  @override
  String get pluginRemoved => 'Plugin removed';

  @override
  String get pluginRemoveFailed => 'Failed to remove plugin';

  @override
  String get pluginActionFailed => 'Action failed';

  @override
  String get pluginManifestError => 'Manifest Error';

  @override
  String get pluginInvalidManifest => 'Invalid Manifest';

  @override
  String get pluginDetails => 'Details & Settings';

  @override
  String get pluginInfo => 'Info';

  @override
  String get pluginVersion => 'Version';

  @override
  String get pluginKind => 'Type';

  @override
  String get pluginRuntime => 'Runtime';

  @override
  String get pluginAuthor => 'Author';

  @override
  String get pluginHomepage => 'Homepage';

  @override
  String get pluginDirectory => 'Folder';

  @override
  String get pluginEntry => 'Entry';

  @override
  String get pluginPermissions => 'Permissions';

  @override
  String get pluginNoPermissions => 'No extra permissions';

  @override
  String get pluginNetwork => 'Network';

  @override
  String get pluginRequestHeaders => 'Request Headers';

  @override
  String get pluginProcess => 'External Process';

  @override
  String get pluginWebSignIn => 'Web Sign-In';

  @override
  String get pluginStorage => 'Storage';

  @override
  String get pluginSettings => 'Plugin Settings';

  @override
  String get pluginNoSettings => 'This plugin has no configurable settings.';

  @override
  String get pluginSettingsLoadFailed => 'Failed to load plugin settings';

  @override
  String get pluginSaveSettings => 'Save Settings';

  @override
  String get pluginSettingsSaved => 'Plugin settings saved';

  @override
  String get pluginSettingsFailed => 'Failed to save plugin settings';

  @override
  String get pluginSecretKept => 'Leave blank to keep saved value';

  @override
  String get pluginSecretSaved => 'Saved (hidden)';

  @override
  String get pluginSettingKey => 'Key';

  @override
  String get pluginHelp => 'Help';

  @override
  String get pluginPluginDir => 'Local plugins folder';

  @override
  String get pluginPluginDirHint =>
      'You can also drop plugin folders or .zip files here for next launch';

  @override
  String get pluginCopyPath => 'Copy Path';

  @override
  String get pluginCopied => 'Copied';

  @override
  String get pluginOpenInExplorer => 'Open in Explorer';

  @override
  String get pluginClose => 'Close';

  @override
  String get pluginSettingsEmpty => 'No settings declared';

  @override
  String get pluginCheckUpdates => 'Check for Updates';

  @override
  String get pluginSignature => 'Manifest Signature';

  @override
  String get pluginVerifySignature => 'Verify with Trusted Key';

  @override
  String get podcastTitle => 'Podcasts';

  @override
  String get podcastEyebrow => 'Podcasts';

  @override
  String get podcastTabSubscriptions => 'Subscriptions';

  @override
  String get podcastTabDiscover => 'Discover';

  @override
  String get podcastSearchHint => 'Search podcasts or paste an RSS URL';

  @override
  String get podcastClear => 'Clear';

  @override
  String get podcastRefresh => 'Refresh';

  @override
  String get podcastRefreshAll => 'Refresh All';

  @override
  String get podcastRetry => 'Retry';

  @override
  String get podcastRegion => 'Region';

  @override
  String get podcastAllGenres => 'All';

  @override
  String get podcastTopCharts => 'Top Charts';

  @override
  String get podcastSearchResults => 'Search Results';

  @override
  String get podcastAddByUrl => 'Add by RSS URL';

  @override
  String get podcastAddByUrlBody => 'Supports RSS / Atom and feed:// URLs.';

  @override
  String get podcastAdd => 'Add';

  @override
  String get podcastCancel => 'Cancel';

  @override
  String get podcastImportOpml => 'Import OPML';

  @override
  String get podcastExportOpml => 'Export OPML';

  @override
  String get podcastRadio => 'Internet Radio';

  @override
  String get podcastMore => 'More';

  @override
  String get podcastSubscribe => 'Subscribe';

  @override
  String get podcastSubscribed => 'Subscribed';

  @override
  String get podcastUnsubscribe => 'Unsubscribe';

  @override
  String get podcastSubscribedDone => 'Subscribed';

  @override
  String get podcastUnsubscribedDone => 'Unsubscribed';

  @override
  String get podcastMarkPlayed => 'Mark as Played';

  @override
  String get podcastMarkUnplayed => 'Mark as Unplayed';

  @override
  String get podcastMarkAllPlayed => 'Mark All Played';

  @override
  String get podcastPlayed => 'Played';

  @override
  String get podcastPlay => 'Play';

  @override
  String get podcastResume => 'Resume';

  @override
  String get podcastOpenLink => 'Copy Episode Link';

  @override
  String get podcastLinkCopied => 'Link copied';

  @override
  String get podcastContinueListening => 'Continue Listening';

  @override
  String get podcastLatestEpisodes => 'Latest Episodes';

  @override
  String get podcastMySubscriptions => 'My Subscriptions';

  @override
  String get podcastEpisodes => 'Episodes';

  @override
  String get podcastLoadMore => 'Load More';

  @override
  String get podcastSubscriptionsEmpty => 'No Subscriptions Yet';

  @override
  String get podcastSubscriptionsEmptyBody =>
      'Explore charts in Discover, search, paste an RSS feed URL, or import an OPML file.';

  @override
  String get podcastGoDiscover => 'Explore Discover';

  @override
  String get podcastSearchEmpty => 'No Shows Found';

  @override
  String get podcastSearchEmptyBody =>
      'Try another keyword or paste an RSS URL.';

  @override
  String get podcastChartEmpty => 'No chart data for this region';

  @override
  String get podcastEpisodesEmpty => 'No playable episodes yet';

  @override
  String get podcastLoadFailed => 'Failed to load podcasts';

  @override
  String get podcastNetworkHint =>
      'Check your network connection; episodes are fetched directly from their RSS feeds.';

  @override
  String get podcastActionFailed => 'Action failed';

  @override
  String get podcastOpening => 'Loading show…';

  @override
  String podcastExported(String name) {
    return 'Saved $name';
  }

  @override
  String podcastUnplayedCount(int n) {
    return '$n unplayed';
  }

  @override
  String podcastEpisodeCount(int n) {
    return '$n episodes';
  }

  @override
  String podcastLastError(String e) {
    return 'Last refresh failed: $e';
  }

  @override
  String get podcastRegionCn => 'China';

  @override
  String get podcastRegionHk => 'Hong Kong';

  @override
  String get podcastRegionTw => 'Taiwan';

  @override
  String get podcastRegionSg => 'Singapore';

  @override
  String get podcastRegionMy => 'Malaysia';

  @override
  String get podcastRegionUs => 'United States';

  @override
  String get podcastRegionGb => 'United Kingdom';

  @override
  String get podcastRegionCa => 'Canada';

  @override
  String get podcastRegionAu => 'Australia';

  @override
  String get podcastRegionJp => 'Japan';

  @override
  String get podcastRegionKr => 'South Korea';

  @override
  String get podcastRegionDe => 'Germany';

  @override
  String get podcastRegionFr => 'France';

  @override
  String get podcastRegionEs => 'Spain';

  @override
  String get podcastRegionIt => 'Italy';

  @override
  String get podcastRegionBr => 'Brazil';

  @override
  String get podcastRegionIn => 'India';

  @override
  String get podcastGenre1321 => 'Business';

  @override
  String get podcastGenre1318 => 'Technology';

  @override
  String get podcastGenre1324 => 'Society & Culture';

  @override
  String get podcastGenre1303 => 'Comedy';

  @override
  String get podcastGenre1489 => 'News';

  @override
  String get podcastGenre1304 => 'Education';

  @override
  String get podcastGenre1487 => 'History';

  @override
  String get podcastGenre1301 => 'Arts';

  @override
  String get podcastGenre1309 => 'TV & Film';

  @override
  String get podcastGenre1310 => 'Music';

  @override
  String get podcastGenre1533 => 'Science';

  @override
  String get podcastGenre1512 => 'Health';

  @override
  String get podcastGenre1502 => 'Leisure';

  @override
  String get podcastGenre1305 => 'Kids & Family';

  @override
  String get podcastGenre1488 => 'True Crime';

  @override
  String get podcastGenre1483 => 'Fiction';

  @override
  String get podcastGenre1545 => 'Sports';

  @override
  String get podcastGenre1314 => 'Religion & Spirituality';

  @override
  String get connectTitle => 'Play on Other Devices';

  @override
  String get connectThisDevice => 'This Device';

  @override
  String get connectListening => 'Listening — devices on your LAN can connect';

  @override
  String get connectNotListening => 'Not listening';

  @override
  String get connectPortLabel => 'Port';

  @override
  String get connectRenamed => 'Rename';

  @override
  String get connectRenameTitle => 'Device Name';

  @override
  String get connectRenameHint => 'Shown on other devices';

  @override
  String get connectAllowControl => 'Allow Remote Control';

  @override
  String get connectAllowControlHint =>
      'Turning off stops discovery and disconnects active remotes';

  @override
  String get connectControlledBy => 'Controlled Remotely';

  @override
  String get connectIncomingPairing => 'Pairing Request';

  @override
  String get connectIncomingPairingBody =>
      'Enter this pairing code on the other device:';

  @override
  String get connectPairingCode => 'Pairing Code';

  @override
  String get connectClose => 'Close';

  @override
  String get connectPaired => 'Paired';

  @override
  String get connectNearby => 'Devices on LAN';

  @override
  String get connectNearbyHint =>
      'Open Lekis on both devices on the same network';

  @override
  String get connectNoDevices =>
      'No devices found yet. Open Lekis on another device or add by IP address.';

  @override
  String get connectSearching => 'Searching…';

  @override
  String get connectPair => 'Pair';

  @override
  String get connectConnect => 'Connect';

  @override
  String get connectDisconnect => 'Disconnect';

  @override
  String get connectForget => 'Forget';

  @override
  String get connectConnected => 'Connected';

  @override
  String get connectOffline => 'Offline';

  @override
  String get connectPlayHere => 'Play on This Device';

  @override
  String get connectRemote => 'Remote';

  @override
  String get connectAddByAddress => 'Add by Address';

  @override
  String get connectAddByAddressHint =>
      'Enter IP and port manually if multicast is blocked';

  @override
  String get connectHost => 'Host';

  @override
  String get connectHostHint => 'e.g. 192.168.1.20';

  @override
  String get connectPort => 'Port';

  @override
  String get connectAdd => 'Add';

  @override
  String get connectCancel => 'Cancel';

  @override
  String get connectPairTitle => 'Pair Device';

  @override
  String get connectPairBody =>
      'Enter the 6-digit pairing code shown on the other device:';

  @override
  String get connectPairCodeLabel => 'Pairing Code';

  @override
  String get connectPairConfirm => 'Pair';

  @override
  String get connectPairRetry => 'Wrong code, try again';

  @override
  String get connectPairFailed => 'Pairing failed';

  @override
  String get connectUnreachable =>
      'Unable to reach device: keep Lekis open on the same network';

  @override
  String get connectTransferTitle => 'Transfer Playback';

  @override
  String get connectTransferBody =>
      'Hand off the current queue and position, pausing here.';

  @override
  String get connectNothingPlaying => 'Nothing playing';

  @override
  String get connectTransferDone => 'Playing on the other device';

  @override
  String get connectTransferPartial =>
      'Some tracks were unavailable and skipped';

  @override
  String get connectTransferFailed => 'Transfer failed';

  @override
  String get connectNoDevicesToPlay => 'No paired devices yet';

  @override
  String get connectDevices => 'Devices';

  @override
  String get connectPickerTooltip => 'Play on Other Devices';

  @override
  String get connectPickerTitle => 'Choose Playback Device';

  @override
  String get connectPickerHint =>
      'Tap a device to transfer playback, or tap Remote to control it without transferring';

  @override
  String get connectPickerEmpty =>
      'No other Lekis devices found on your LAN yet.';

  @override
  String get connectThisDeviceNow => 'Playing on This Device';

  @override
  String get connectBackToThisDevice => 'Switch Back Here';

  @override
  String get connectControlOnly => 'Remote';

  @override
  String get connectNotPaired => 'Not paired';

  @override
  String get connectPlayingOn => 'Playing on';

  @override
  String get connectNothingOnRemote => 'Nothing playing on that device';

  @override
  String get connectUpNext => 'Queue';

  @override
  String get connectVolume => 'Volume';

  @override
  String get connectStopControlling => 'Stop Controlling';

  @override
  String get connectRemoteOffline => 'Disconnected from remote device';

  @override
  String connectPlayingOnDevice(String name) {
    return 'Playing on $name';
  }

  @override
  String get connectCastSectionTitle => 'Chromecast & DLNA Speakers';

  @override
  String get connectCastRefresh => 'Scan cast devices';

  @override
  String get connectCastScanning =>
      'Scanning LAN for Chromecast & DLNA devices…';

  @override
  String get connectCastEmpty =>
      'No Chromecast or DLNA speakers found on your LAN. Tap refresh to scan again.';

  @override
  String connectCastActiveOn(String name) {
    return 'Casting to $name';
  }

  @override
  String get connectCastStop => 'Stop Casting';

  @override
  String get connectCastNothingPlaying =>
      'Start playing a track before casting';

  @override
  String get connectCastFailed => 'Casting failed';

  @override
  String get connectSpatialTitle => 'Multi-Device Spatial Audio';

  @override
  String get connectSpatialBetaNotice =>
      'Beta feature: LAN multi-device sync is still being tuned. Use delay sliders below to fine-tune.';

  @override
  String get connectSpatialSubtitle =>
      'Combine devices into stereo pairs, 2.1, or surround soundfields';

  @override
  String get connectSpatialStageHint =>
      'Drag nodes to place speakers; tap a node to play a locate chime';

  @override
  String get connectSpatialFront => 'F';

  @override
  String get connectSpatialRear => 'B';

  @override
  String get connectSpatialLeft => 'L';

  @override
  String get connectSpatialRight => 'R';

  @override
  String connectSpatialActiveHost(int count) {
    return 'Spatial soundfield active · $count devices';
  }

  @override
  String get connectSpatialMemberWaiting => 'Waiting for host playback…';

  @override
  String get connectSpatialAdjust => 'Configure';

  @override
  String get connectSpatialDisband => 'Stop Group';

  @override
  String get connectSpatialLeave => 'Leave Group';

  @override
  String connectSpatialStartWithCount(int count) {
    return 'Start Soundfield ($count)';
  }

  @override
  String get connectSpatialApply => 'Apply';

  @override
  String get connectSpatialLocate => 'Locate';

  @override
  String get connectSpatialSyncClick => 'Sync Click';

  @override
  String get connectSpatialSyncClickHint =>
      'Sync click sent to all devices; adjust delay sliders until clicks align';

  @override
  String get connectSpatialGain => 'Gain';

  @override
  String get connectSpatialDelay => 'Delay Offset';

  @override
  String get connectSpatialDevicesHeader => 'Participating Devices';

  @override
  String get connectSpatialEmptyHint =>
      'Open Lekis on another device on the same LAN to build a stereo or surround group';

  @override
  String get connectSpatialNeedDevices => 'Select at least one device';

  @override
  String get connectSpatialFailed => 'Spatial group action failed';

  @override
  String get connectSpatialConnecting => 'Connecting…';

  @override
  String get connectSpatialSynced => 'Synced';

  @override
  String get connectSpatialRoleLabelTitle => 'Channel Role';

  @override
  String get playlistOk => 'OK';

  @override
  String get playlistCancel => 'Cancel';

  @override
  String get playlistSave => 'Save';

  @override
  String get playlistDelete => 'Delete';

  @override
  String get playlistCreate => 'Create';

  @override
  String get playlistClose => 'Close';

  @override
  String get playlistOpen => 'Open';

  @override
  String get playlistRename => 'Rename';

  @override
  String get playlistRetry => 'Retry';

  @override
  String get playlistPlay => 'Play';

  @override
  String get playlistNameLabel => 'Playlist name';

  @override
  String get playlistNameEmpty => 'Name can\'t be empty';

  @override
  String get playlistDeleteTitle => 'Delete playlist?';

  @override
  String playlistDeleteSmartBody(String name) {
    return '\"$name\" and its rules will be deleted. Your music files are not affected.';
  }

  @override
  String playlistDeleteBody(String name) {
    return '\"$name\" will be deleted. Your music files are not affected.';
  }

  @override
  String playlistActionFailed(String e) {
    return 'Action failed: $e';
  }

  @override
  String playlistDeleted(String name) {
    return 'Deleted \"$name\"';
  }

  @override
  String get playlistRenameTitle => 'Rename Playlist';

  @override
  String get playlistDuplicate => 'Duplicate Playlist';

  @override
  String get playlistDuplicateTitle => 'Duplicate as Playlist';

  @override
  String playlistDuplicateName(String name) {
    return '$name copy';
  }

  @override
  String get playlistDuplicating => 'Duplicating Playlist';

  @override
  String playlistDuplicated(String name, int count) {
    return 'Copied $count tracks to \"$name\"';
  }

  @override
  String playlistDuplicatedSmart(String name) {
    return 'Copied smart playlist \"$name\"';
  }

  @override
  String get playlistDuplicateSmartUnsupported =>
      'Smart playlists cannot be duplicated as regular playlists';

  @override
  String get playlistMergePlaylist => 'Merge Playlist';

  @override
  String get playlistMergePickTitle => 'Choose a Playlist to Merge';

  @override
  String playlistMergeBody(String name, int count) {
    return 'Append the $count tracks from \"$name\" to the end of this playlist.';
  }

  @override
  String get playlistMergeAction => 'Merge';

  @override
  String get playlistMergeNoOthers => 'No other playlists to merge';

  @override
  String get playlistMergeSmartTarget =>
      'Smart playlists cannot receive merged tracks';

  @override
  String get playlistMergingPlaylist => 'Merging Playlist';

  @override
  String get playlistCopyPlaylist => 'Copy Playlist';

  @override
  String playlistCopiedPlaylist(int n) {
    return 'Copied $n playlist tracks';
  }

  @override
  String get playlistNothingToCopy => 'No tracks to copy';

  @override
  String playlistCopyPlaylistFailed(String e) {
    return 'Failed to copy playlist: $e';
  }

  @override
  String get playlistCopyTrackList => 'Copy Track List';

  @override
  String playlistCopiedTrackList(int n) {
    return 'Copied $n tracks';
  }

  @override
  String get playlistNoTracksToCopy => 'No tracks to copy';

  @override
  String playlistCopyTracksFailed(String e) {
    return 'Failed to copy: $e';
  }

  @override
  String get playlistSaveAsPlaylist => 'Save as Playlist';

  @override
  String get playlistSavingPlaylist => 'Saving Playlist';

  @override
  String get playlistNoTracksToSave => 'No tracks to save';

  @override
  String get playlistSavePlaylistEmpty => 'No tracks were saved';

  @override
  String get playlistRemoveDuplicates => 'Remove Duplicates';

  @override
  String get playlistRemoveDuplicatesTitle => 'Remove Duplicate Tracks?';

  @override
  String playlistRemoveDuplicatesBody(int count) {
    return 'This removes $count duplicate entries, keeping the first occurrence of each track.';
  }

  @override
  String get playlistRemovingDuplicates => 'Removing Duplicates';

  @override
  String get playlistNoDuplicates => 'No duplicate tracks';

  @override
  String get playlistRemoveMissing => 'Remove Missing Tracks';

  @override
  String get playlistRemoveMissingTitle => 'Remove Missing Tracks?';

  @override
  String playlistRemoveMissingBody(int count) {
    return 'This removes $count unavailable entries; other tracks stay.';
  }

  @override
  String get playlistRemovingMissing => 'Removing Missing Tracks';

  @override
  String get playlistNoMissing => 'No missing tracks';

  @override
  String get playlistSelectEntries => 'Select Tracks';

  @override
  String get playlistRemoveSelected => 'Remove Selected';

  @override
  String playlistRemoveSelectedTitle(int count) {
    return 'Remove $count selected tracks?';
  }

  @override
  String playlistRemoveSelectedBody(int count) {
    return 'This removes $count entries from the playlist; your music files are not affected.';
  }

  @override
  String get playlistSelectionExpired =>
      'The selection changed; please select the tracks again';

  @override
  String get playlistRemovingSelected => 'Removing Selected Tracks';

  @override
  String get playlistSortPlaylist => 'Sort Playlist';

  @override
  String get playlistSortByTitle => 'By Title';

  @override
  String get playlistSortByArtist => 'By Artist';

  @override
  String get playlistSortByAlbum => 'By Album';

  @override
  String get playlistSortByAdded => 'By Date Added';

  @override
  String get playlistSortByDuration => 'By Duration';

  @override
  String get playlistReverseOrder => 'Reverse Order';

  @override
  String get playlistShuffleOrder => 'Shuffle Order';

  @override
  String get playlistShufflePlay => 'Shuffle';

  @override
  String get playlistSearchPlaylist => 'Search playlist';

  @override
  String get playlistClearSearch => 'Clear';

  @override
  String get playlistNoMatchingTracks => 'No matching songs';

  @override
  String get playlistSortConfirmTitle => 'Sort Playlist?';

  @override
  String playlistSortConfirmBody(String label) {
    return 'This reorders and saves the playlist by $label.';
  }

  @override
  String get playlistSortingPlaylist => 'Sorting Playlist';

  @override
  String get playlistSortedPlaylist => 'Playlist sorted';

  @override
  String playlistSortPartial(int failed) {
    return 'Sorted with $failed failed moves';
  }

  @override
  String get playlistNothingToSort => 'No tracks to sort';

  @override
  String get playlistAlreadySorted => 'Playlist is already in this order';

  @override
  String get playlistSmartSubtitle => 'Smart playlist · live rules';

  @override
  String get playlistKindSmart => 'Smart';

  @override
  String get playlistKindPlaylist => 'Playlist';

  @override
  String playlistCreatedAndAdded(String name) {
    return 'Created \"$name\" and added';
  }

  @override
  String playlistAddedTo(String name) {
    return 'Added to \"$name\"';
  }

  @override
  String playlistAlreadyIn(String name) {
    return 'Already in \"$name\"';
  }

  @override
  String playlistAddFailed(String e) {
    return 'Couldn\'t add: $e';
  }

  @override
  String playlistCreateFailed(String e) {
    return 'Couldn\'t create: $e';
  }

  @override
  String playlistLoadFailed(String e) {
    return 'Couldn\'t load: $e';
  }

  @override
  String get playlistNewPlaylist => 'New Playlist';

  @override
  String get playlistNewSmartPlaylist => 'New Smart Playlist';

  @override
  String get playlistCreateAndAdd => 'Create & Add';

  @override
  String get playlistAddToPlaylist => 'Add to Playlist';

  @override
  String get playlistAddingTracks => 'Adding to Playlist';

  @override
  String get playlistNewShort => 'New';

  @override
  String get playlistNoPlaylistsCreate => 'No playlists yet — create one first';

  @override
  String get playlistSmartNotAddable =>
      'Smart playlists are rule-based; can\'t add manually';

  @override
  String get playlistMyPlaylists => 'My Playlists';

  @override
  String get playlistImportPlaylist => 'Import Playlist';

  @override
  String get playlistListLoadFailed => 'Couldn\'t load playlists';

  @override
  String get playlistPlaylistActions => 'Playlist actions';

  @override
  String get playlistEditRules => 'Edit Rules';

  @override
  String get playlistEmptyTitle => 'No playlists yet';

  @override
  String get playlistEmptyMessage =>
      'Create a playlist, or build a smart one from rules';

  @override
  String playlistPlaylistLoadFailed(String e) {
    return 'Couldn\'t load playlist: $e';
  }

  @override
  String playlistEntriesLoadFailed(String e) {
    return 'Couldn\'t load entries: $e';
  }

  @override
  String playlistRulesEvalFailed(String e) {
    return 'Couldn\'t evaluate rules: $e';
  }

  @override
  String get playlistDownloadPlaylist => 'Download';

  @override
  String get playlistExportPlaylist => 'Export Playlist';

  @override
  String get playlistDeletePlaylist => 'Delete Playlist';

  @override
  String get playlistTrackUnavailable => '(Track unavailable)';

  @override
  String get playlistMoveUp => 'Move Up';

  @override
  String get playlistMoveDown => 'Move Down';

  @override
  String get playlistMoveToTop => 'Move to Top';

  @override
  String get playlistMoveToBottom => 'Move to Bottom';

  @override
  String get playlistEntryActions => 'Entry actions';

  @override
  String get playlistRemoveFromPlaylist => 'Remove from Playlist';

  @override
  String get playlistSmartEmpty => 'No songs match these rules yet';

  @override
  String get playlistStaticEmpty =>
      'This playlist is empty — add songs from a song\'s menu';

  @override
  String get playlistImportSummaryEmpty =>
      'No entries in the file; created an empty playlist.';

  @override
  String get playlistImportedName => 'Imported Playlist';

  @override
  String get playlistSmartNotExportable =>
      'Smart playlists have no fixed entries and can\'t be exported';

  @override
  String get playlistM3uSubtitle => 'Works with most players, cars and NAS';

  @override
  String get playlistXspfSubtitle =>
      'XML format; keeps artist and title metadata';

  @override
  String playlistExportFormat(String format) {
    return 'Export $format';
  }

  @override
  String get playlistM3uExportHint =>
      'A UTF-8 .m3u8 file. Copy and paste it elsewhere, or save it to this device.';

  @override
  String get playlistXspfExportHint =>
      'A UTF-8 .xspf (XML) file that keeps artist/title for importing into other players';

  @override
  String get playlistCopy => 'Copy';

  @override
  String get playlistSaveFile => 'Save File';

  @override
  String playlistSaved(String fileName) {
    return 'Saved $fileName';
  }

  @override
  String get playlistPickPlaylistFile => 'Choose a playlist file';

  @override
  String get playlistImportNoContent =>
      'Choose a playlist file or paste its contents';

  @override
  String get playlistChooseFile => 'Choose File';

  @override
  String get playlistPasteFromClipboard => 'Paste from Clipboard';

  @override
  String get playlistImportHint =>
      'Paste .m3u / .m3u8 / .xspf contents here, or tap \"Choose File\" above';

  @override
  String get playlistImporting => 'Importing…';

  @override
  String get playlistImport => 'Import';

  @override
  String get playlistImportDone => 'Import Complete';

  @override
  String playlistImportCounts(int matched, int unmatched) {
    return '$matched matched · $unmatched unmatched';
  }

  @override
  String get playlistUnmatchedPaths => 'Unmatched paths';

  @override
  String get playlistOpenPlaylist => 'Open Playlist';

  @override
  String get playlistSmartRulesTitle => 'Smart Playlist Rules';

  @override
  String get playlistRulesIntro =>
      'Rules are evaluated live. AND / OR groups can be nested freely.';

  @override
  String get playlistSaveRules => 'Save Rules';

  @override
  String get playlistCondition => 'Condition';

  @override
  String get playlistNot => 'Negate (NOT)';

  @override
  String get playlistMatchAll => 'Match all (AND)';

  @override
  String get playlistMatchAny => 'Match any (OR)';

  @override
  String get playlistDeleteGroup => 'Delete group';

  @override
  String get playlistEmptyOr => 'An empty OR group matches nothing';

  @override
  String get playlistEmptyAnd => 'An empty AND group matches all songs';

  @override
  String get playlistAddCondition => 'Add Condition';

  @override
  String get playlistAddOrGroup => 'Add OR Group';

  @override
  String get playlistAnyHolds => 'Any condition in the group must match';

  @override
  String get playlistAllHold => 'All conditions in the group must match';

  @override
  String get playlistField => 'Field';

  @override
  String get playlistDeleteCondition => 'Delete condition';

  @override
  String get playlistValue => 'Value';

  @override
  String get playlistValueList => 'Values (comma-separated)';

  @override
  String get playlistYes => 'Yes';

  @override
  String get playlistNo => 'No';

  @override
  String get playlistMin => 'Min';

  @override
  String get playlistMax => 'Max';

  @override
  String get playlistOtherSettings => 'Other Settings';

  @override
  String get playlistLimitLabel => 'Max songs (blank = no limit, up to 5000)';

  @override
  String get playlistSort => 'Sort';

  @override
  String get playlistSortDefault => 'Default';

  @override
  String get playlistDescending => 'Descending';

  @override
  String playlistRulesInvalid(String e) {
    return 'Invalid rules: $e';
  }

  @override
  String get playlistPreviewing => 'Previewing…';

  @override
  String get playlistSyncFromServer => 'Sync Server Playlists';

  @override
  String get playlistSyncFromServerTitle => 'Sync Playlists from Server';

  @override
  String get playlistSyncFromServerHint =>
      'Pull playlists from your media server and link them for two-way sync';

  @override
  String get playlistSyncAllServers => 'Sync All Media Servers';

  @override
  String get playlistNoMediaServers =>
      'No OpenSubsonic, Jellyfin, Emby, or Plex media server configured';

  @override
  String get playlistPushToServer => 'Push to Media Server';

  @override
  String get playlistPushToServerTitle => 'Push Playlist to Server';

  @override
  String playlistPushToServerHint(String name) {
    return 'Creates \"$name\" on the selected server and links it for two-way sync (tracks from that server only)';
  }

  @override
  String playlistPushedPlaylistToServer(String name, String server) {
    return 'Pushed \"$name\" to \"$server\" with two-way sync enabled';
  }

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsGroupMusic => 'Music';

  @override
  String get settingsGroupGeneral => 'General';

  @override
  String get settingsGroupMore => 'More';

  @override
  String get settingsPlaybackHint => 'Output device, gapless, EQ, sleep timer';

  @override
  String get settingsAppearanceHint =>
      'Theme, language, Now Playing style & lyrics';

  @override
  String get settingsAppearanceHintDesktop =>
      'Theme, language, Now Playing style & lyrics';

  @override
  String get settingsSearchHint => 'Search settings';

  @override
  String get settingsSearchEmpty => 'No matching settings';

  @override
  String get settingsLyrics => 'Lyrics';

  @override
  String get settingsLyricsHint => 'Lyrics layout and word-by-word stage';

  @override
  String get settingsOrganize => 'Library Tools';

  @override
  String get settingsOrganizeHint =>
      'Library health checks and metadata review';

  @override
  String get settingsAdvanced => 'Advanced';

  @override
  String get settingsAdvancedHint =>
      'Exclusive audio, ReplayGain, scrobbling, backup & logs';

  @override
  String get settingsPluginsHint =>
      'Manage plugins, community catalog & sources';

  @override
  String get settingsAboutHint => 'Version, author, bug reports & project info';

  @override
  String get settingsSourcesNone => 'No sources yet — add a music folder here';

  @override
  String get settingsSetupTitle => 'Add your music first';

  @override
  String get settingsSetupBody =>
      'Add a local folder on this device, or connect a NAS / media server. Lekis scans and organizes automatically.';

  @override
  String get settingsSetupAction => 'Add Music';

  @override
  String get settingsNormalize => 'Volume Normalization';

  @override
  String get settingsNormalizeHint =>
      'Keep track loudness consistent (ReplayGain)';

  @override
  String get settingsAudioOutput => 'Audio Output';

  @override
  String get settingsServicesGroup => 'Services & Extensions';

  @override
  String get settingsScrobbleHint =>
      'Scrobble played tracks to Last.fm / ListenBrainz';

  @override
  String get settingsDataGroup => 'Data';

  @override
  String get settingsPlayback => 'Playback';

  @override
  String get settingsOutputDevice => 'Output Device';

  @override
  String get settingsSystemDefault => 'System Default';

  @override
  String settingsDefaultSuffix(String name) {
    return '$name (Default)';
  }

  @override
  String get settingsNoDevices => 'No available output devices';

  @override
  String get settingsRefreshDevices => 'Refresh devices';

  @override
  String get settingsOutputMode => 'Output Mode';

  @override
  String get settingsModeShared => 'Shared';

  @override
  String get settingsModeExclusive => 'Exclusive';

  @override
  String get settingsModeSharedHint =>
      'Mixes with other apps via the system mixer; resampling may occur.';

  @override
  String get settingsModeExclusiveHint =>
      'Bypasses the system mixer for bit-perfect output. Volume & ReplayGain are bypassed and other apps cannot play audio.';

  @override
  String get settingsExclusiveUnsupported =>
      'Exclusive mode is not supported on this device';

  @override
  String get settingsUsbBitPerfect => 'USB DAC bit-perfect output';

  @override
  String get settingsUsbBitPerfectHint =>
      'Bypasses the system mixer to send original sample rate and bit depth directly to your USB DAC (Android 14+ native or direct USB Audio). Player volume, ReplayGain, EQ, crossfade, and gapless playback are disabled while active.';

  @override
  String get settingsUsbStatus => 'Direct output status';

  @override
  String get settingsUsbStatusUnavailable => 'Not available on this platform';

  @override
  String get settingsUsbStatusNoDevice =>
      'No USB audio device connected; using normal output';

  @override
  String settingsUsbStatusOldAndroid(int sdk) {
    return 'Requires Android 14 or later (this device is API $sdk); using normal output';
  }

  @override
  String settingsUsbStatusUnsupported(String device) {
    return '$device does not support bit-perfect output; using normal output';
  }

  @override
  String settingsUsbStatusReady(String device) {
    return 'Ready: $device — direct output starts with the next track';
  }

  @override
  String settingsUsbStatusActive(String device, String format) {
    return 'Direct to $device · $format';
  }

  @override
  String settingsUsbStatusFailed(String reason) {
    return 'Direct output failed, using normal output for this track: $reason';
  }

  @override
  String get settingsUsbUnknownDevice => 'USB device';

  @override
  String settingsUsbContainer(int bits) {
    return '$bits-bit container';
  }

  @override
  String get settingsUsbBypassedNote =>
      'Player volume, ReplayGain, EQ, and crossfade are disabled; gapless playback is unavailable';

  @override
  String get settingsUsbMixerDefaultNote =>
      'Locked to the track sample rate with player volume, ReplayGain, EQ, and crossfade disabled. Because this device did not advertise passthrough, system volume may still apply.';

  @override
  String get settingsUsbResampledNote =>
      'Track sample rate isn\'t supported directly; locked to an integer multiple with resampling. Volume and EQ still apply.';

  @override
  String get settingsUsbRateLockedNote =>
      'Locked to a supported device sample rate via the system mixer. Volume and EQ still apply.';

  @override
  String get settingsUsbRateLockReadyNote =>
      'This device did not advertise a bit-perfect mixer; playback still locks the DAC to the track rate or an integer multiple.';

  @override
  String get settingsUsbPermissionNote =>
      'Grant USB access in the system prompt for direct output (uses your DAC\'s hardware volume; toggle off and on to re-prompt). Rate-locked system output is used until granted.';

  @override
  String get settingsGapless => 'Gapless Playback';

  @override
  String get settingsVideo => 'Video Playback';

  @override
  String get settingsVideoHint =>
      'Show \"Watch video\" in track menus. The official Video Playback plugin is on by default; turn it off to hide the entry.';

  @override
  String get settingsGaplessHint =>
      'Remove silence between consecutive tracks for live and classical albums';

  @override
  String get settingsCrossfade => 'Crossfade';

  @override
  String get settingsCrossfadeHint =>
      'Blend between tracks with equal-power crossfade; consecutive album tracks stay gapless';

  @override
  String get settingsCrossfadeOff => 'Off';

  @override
  String settingsCrossfadeSeconds(int s) {
    return '${s}s';
  }

  @override
  String get settingsCrossfadeSmartSilence => 'Smart Trailing Silence';

  @override
  String get settingsCrossfadeSmartSilenceHint =>
      'Use EBU R128 loudness detection to trigger crossfade early over trailing silence';

  @override
  String get settingsReplayGain => 'ReplayGain Mode';

  @override
  String get settingsReplayGainHint =>
      'Normalize loudness using ReplayGain tags: Track levels every track, Album preserves dynamics';

  @override
  String get settingsRgTrack => 'Track';

  @override
  String get settingsRgAlbum => 'Album';

  @override
  String get settingsRgOff => 'Off';

  @override
  String get settingsSleepTimer => 'Sleep Timer';

  @override
  String get settingsSleepTimerHint =>
      'Automatically pause playback when time is up (this device only)';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeOled => 'OLED';

  @override
  String get settingsAccentColor => 'Accent color';

  @override
  String get settingsAccentColorHint =>
      'Pick the highlight color used by buttons, progress bars and selected states';

  @override
  String get settingsThemeOledHint => 'True black saves power on OLED displays';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageHint => 'Switch interface language immediately';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsNowPlayingStyle => 'Now Playing Style';

  @override
  String get settingsNowPlayingStyleHint =>
      'Choose the Now Playing visual: classic cover, cassette, Walkman deck, or portable CD player';

  @override
  String get settingsNowPlayingCover => 'Cover';

  @override
  String get settingsNowPlayingCassette => 'Cassette';

  @override
  String get settingsTabBarStyle => 'Display Style';

  @override
  String get settingsTabBarStyleHint =>
      'Liquid Glass adds translucent highlights and spring motion; Flat is crisp and lighter';

  @override
  String get settingsTabBarLiquid => 'Liquid Glass';

  @override
  String get settingsTabBarLiquidHint => 'Blur · Fluid · Spring';

  @override
  String get settingsTabBarFlat => 'Flat';

  @override
  String get settingsTabBarFlatHint => 'Solid · Crisp · Light';

  @override
  String get settingsNavBarPosition => 'Navigation Position';

  @override
  String get settingsNavBarPositionHint =>
      'Bottom floating by default; left or right docks vertically while static controls stay clear.';

  @override
  String get settingsNavBarBottom => 'Bottom';

  @override
  String get settingsNavBarLeft => 'Left';

  @override
  String get settingsNavBarRight => 'Right';

  @override
  String get settingsLyricsStage => 'Lyrics Style';

  @override
  String get settingsStyleEnsemble => 'Vocal parts';

  @override
  String get settingsLyricsPresets => 'Lyric stage presets';

  @override
  String get settingsLyricsStageHint =>
      'Classic scrolls by line. Facing Pages pairs adjacent lines. Vocal parts follows the singers and backing voices identified in the lyrics.';

  @override
  String get settingsStyleClassic => 'Classic';

  @override
  String get settingsStyleFlow => 'Flow';

  @override
  String get settingsStyleSteps => 'Steps';

  @override
  String get settingsStyleTilt => 'Tilt';

  @override
  String get settingsStyleFacing => 'Facing Pages';

  @override
  String get settingsLyricsSparks => 'Sparks';

  @override
  String get settingsLyricsSparksHint =>
      'Emit subtle light sparks on each sung word in stage modes';

  @override
  String get settingsLyricsRuby => 'Ruby Lyrics';

  @override
  String get settingsLyricsRubyHint =>
      'Show pinyin above Chinese characters, or kana / romaji above Japanese lines. Computed on device. Classic lyrics view.';

  @override
  String get settingsLyricsFontSize => 'Lyrics text size';

  @override
  String get settingsLyricsFontSizeHint =>
      'Adjust the lyric size in both the classic and stage views';

  @override
  String get settingsLyricsFontSmall => 'Small';

  @override
  String get settingsLyricsFontNormal => 'Normal';

  @override
  String get settingsLyricsFontLarge => 'Large';

  @override
  String get settingsLyricsFontXLarge => 'Extra large';

  @override
  String get settingsLyricsTranslation => 'Show lyric translations';

  @override
  String get settingsLyricsTranslationHint =>
      'Show translations / romanization under the original lines when present; turn off to show only the original text';

  @override
  String get settingsLyricsDialButton => 'Show track dial button';

  @override
  String get settingsLyricsDialButtonHint =>
      'Show the track dial entry in the top-right corner of Now Playing (hidden by default)';

  @override
  String get settingsLyricsSourceBadge => 'Show lyrics source';

  @override
  String get settingsLyricsSourceBadgeHint =>
      'Show the source and format at the bottom-left of the lyrics, e.g. \"Online · LRC\" (hidden by default)';

  @override
  String get settingsLyricsSingButton => 'Show Sing button';

  @override
  String get settingsLyricsSingButtonHint =>
      'Show the vocal reduction shortcut at the bottom-right of the lyrics (hidden by default; still available in Playback Tools)';

  @override
  String get settingsLyricsShareButton => 'Show share lyrics button';

  @override
  String get settingsLyricsShareButtonHint =>
      'Show the share lyrics card shortcut at the bottom-right of the lyrics (hidden by default; still available in the More menu)';

  @override
  String get settingsLyricsOffsetBar => 'Show lyrics offset bar';

  @override
  String get settingsLyricsOffsetBarHint =>
      'Show earlier / later / reset buttons at the bottom-right of the lyrics (hidden by default; the More menu still works)';

  @override
  String get settingsRubyOff => 'Off';

  @override
  String get settingsRubyPlain => 'Pinyin';

  @override
  String get settingsRubyTone => 'With Tones';

  @override
  String get settingsRubyToneNum => 'Tone Numbers';

  @override
  String get settingsRubyKana => 'Japanese Kana';

  @override
  String get settingsRubyRomaji => 'Japanese Romaji';

  @override
  String get settingsSystem => 'System';

  @override
  String get settingsDesktopTrayEnabled => 'Show Tray Icon';

  @override
  String get settingsDesktopTrayEnabledHint =>
      'Show Lekis in the Windows notification area with playback controls';

  @override
  String get settingsDesktopTrayCloseToTray => 'Minimize to Tray on Close';

  @override
  String get settingsDesktopTrayCloseToTrayHint =>
      'Closing the window hides it while music keeps playing; quit from the tray menu.';

  @override
  String get settingsDesktopTrayNeedsIcon =>
      'Enable the tray icon first so you can reopen the window after hiding it.';

  @override
  String get settingsLibrary => 'Library';

  @override
  String get settingsSources => 'Sources';

  @override
  String get settingsSourcesHint => 'Manage local folders, NAS & media servers';

  @override
  String get settingsEnrichReview => 'Metadata Review';

  @override
  String get settingsEnrichReviewHint =>
      'Review auto-matched artwork, lyrics & tags';

  @override
  String get settingsLibraryHealth => 'Library Health';

  @override
  String get settingsLibraryHealthHint =>
      'Find duplicates, missing tags / artwork / lyrics, and unreadable files';

  @override
  String get settingsUnifiedAutoMerge => 'Auto-Merge Unified Library';

  @override
  String get settingsUnifiedAutoMergeHint =>
      'Automatically merge matching songs across sources after scans and prefer the best source';

  @override
  String get settingsUnifiedMergeNow => 'Merge Duplicate Sources Now';

  @override
  String get settingsUnifiedMergeNowHint =>
      'Match identical songs across sources by metadata or Chromaprint audio fingerprint';

  @override
  String get settingsUnifiedMergeDialogTitle => 'Unified Library Merge';

  @override
  String get settingsUnifiedMergeDialogBody =>
      'Combine identical tracks from different sources into one entry (manually split tracks stay separate).';

  @override
  String get settingsUnifiedMergeQuick => 'Quick Metadata Merge';

  @override
  String get settingsUnifiedMergeQuickHint =>
      'Matches by title, artist, duration, and MusicBrainz ID in seconds';

  @override
  String get settingsUnifiedMergeFingerprint => 'Deep Audio Fingerprint Merge';

  @override
  String get settingsUnifiedMergeFingerprintHint =>
      'Computes Chromaprint acoustic fingerprints to match recordings even with different tags';

  @override
  String get settingsUnifiedMergeRunning => 'Scanning and merging…';

  @override
  String get settingsUnifiedMergeNone =>
      'No cross-source duplicates found to merge';

  @override
  String get settingsStorageSection => 'Storage & Cache';

  @override
  String get settingsStorage => 'Storage Management';

  @override
  String get settingsStorageHint =>
      'View space by category, set NAS streaming cache limit, and clear caches';

  @override
  String get settingsStorageTotalUsed => 'Total Storage Used';

  @override
  String get settingsStorageBreakdown => 'Breakdown';

  @override
  String get settingsStorageStreamCacheSection => 'NAS Streaming Cache';

  @override
  String get settingsStorageStreamCacheLimit => 'Streaming Cache Limit';

  @override
  String get settingsStorageStreamCacheLimitHint =>
      'Cache remote/NAS tracks as you play and prefer cached copies offline; oldest entries evict automatically';

  @override
  String get settingsStorageLimitOff => 'Off';

  @override
  String get settingsStorageCategoryArtwork => 'Artwork & Image Cache';

  @override
  String get settingsStorageCategoryStreamCache => 'Streaming Playback Cache';

  @override
  String get settingsStorageCategoryOffline => 'Offline Downloads';

  @override
  String get settingsStorageCategoryOther => 'Other Temporary Cache';

  @override
  String get settingsStorageCategoryDatabase => 'Library Database';

  @override
  String get settingsStorageDatabaseHint =>
      'Stores library index, playlists, and settings';

  @override
  String get settingsStorageClear => 'Clear';

  @override
  String get settingsStorageClearAllCaches => 'Clear All Caches';

  @override
  String get settingsStorageClearAllCachesHint =>
      'Clears artwork, streaming cache, and temporary files; keeps offline downloads and library';

  @override
  String settingsStorageCleared(String size) {
    return 'Freed $size';
  }

  @override
  String get settingsStorageConfirmOfflineTitle =>
      'Clear All Offline Downloads?';

  @override
  String get settingsStorageConfirmOfflineBody =>
      'This deletes all manually downloaded offline audio copies. You can re-download them while online.';

  @override
  String settingsStorageMemoryCacheHint(String mem) {
    return 'Includes $mem in-memory images';
  }

  @override
  String get settingsStorageRefresh => 'Refresh storage usage';

  @override
  String get settingsWriteEnrichSidecarsHint =>
      'Save cover.jpg, matching .lrc, and .lekis-meta.json (custom tags, lyrics offset & miss cache) beside files for other devices; read-only shares and media servers are skipped';

  @override
  String get settingsSidecarBackfillDone =>
      'Enabled · Artwork, lyrics & .lekis-meta.json save beside files automatically; existing items exported';

  @override
  String get settingsSidecarBackfillPending =>
      'Enabled · Existing metadata will be exported in the background (offline NAS retries next launch)';

  @override
  String get settingsSidecarBackfillNowHint =>
      'Write fetched artwork, lyrics, and custom tags to writable local and NAS folders for other devices';

  @override
  String get settingsSidecarBackfillStarted =>
      'Background metadata export started; read-only shares are skipped automatically';

  @override
  String get settingsWriteSharedIndexHint =>
      'Save parsed tags in .lekis/index/ at the source root so other devices skip re-reading audio files on NAS or external drives';

  @override
  String settingsPendingCount(int n) {
    return '$n pending';
  }

  @override
  String get settingsDownloads => 'Downloads';

  @override
  String get settingsDownloadsHint => 'Offline cache, download queue & retries';

  @override
  String get settingsPlugins => 'Plugins';

  @override
  String get settingsPluginsManage => 'Manage Plugins';

  @override
  String get settingsPluginsEmpty => 'No plugins installed';

  @override
  String get settingsPluginLoadFailed => 'Failed to load plugins';

  @override
  String get settingsScrobbling => 'Scrobbling';

  @override
  String get settingsScrobbleEnable => 'Enable Scrobbling';

  @override
  String get settingsScrobbleEnableHint =>
      'Automatically scrobble after 30s and half or 4 min played; queued offline.';

  @override
  String get settingsScrobbleService => 'Service';

  @override
  String get settingsScrobbleAccount => 'Account & Credentials';

  @override
  String get settingsScrobbleUsername => 'Username';

  @override
  String get settingsScrobbleNowPlaying => 'Send \"Now Playing\"';

  @override
  String get settingsScrobbleNowPlayingHint =>
      'Update your profile with the currently playing track';

  @override
  String get settingsScrobbleSave => 'Save';

  @override
  String get settingsScrobbleTest => 'Test Connection';

  @override
  String get settingsScrobbleTesting => 'Testing…';

  @override
  String get settingsScrobbleSaved => 'Scrobbling settings saved';

  @override
  String get settingsScrobbleTestOk => 'Connection OK';

  @override
  String get settingsScrobbleTestFailed => 'Connection failed';

  @override
  String get settingsScrobbleClearSecrets => 'Clear Saved Credentials';

  @override
  String get settingsScrobbleSecretKept => 'Leave blank to keep saved value';

  @override
  String get settingsScrobbleNotConfigured => 'Missing credentials';

  @override
  String get settingsScrobbleDisabled => 'Disabled';

  @override
  String get settingsScrobbleReady => 'Ready';

  @override
  String get settingsScrobbleLastSuccess => 'Last Success';

  @override
  String get settingsBackup => 'Backup & Restore';

  @override
  String get settingsDiagnostics => 'Diagnostics';

  @override
  String get settingsDiagnosticLogs => 'Diagnostic Logs';

  @override
  String get settingsDiagnosticLogsHint =>
      'View and copy recent core logs (secrets automatically redacted)';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsAppVersion => 'App Version';

  @override
  String get settingsCoreVersion => 'Core Version';

  @override
  String get settingsAuthor => 'Author';

  @override
  String get settingsGithubRepo => 'GitHub Repository';

  @override
  String get settingsReportBug => 'Report a Bug';

  @override
  String get settingsReportBugHint =>
      'Attach diagnostics and open a prefilled GitHub issue';

  @override
  String get settingsReportProblem => 'Report a Problem';

  @override
  String get settingsReportProblemIntro =>
      'The bundle only contains versions, UI settings and redacted recent logs. Nothing is uploaded automatically; save and inspect it before you decide to submit.';

  @override
  String get settingsReportProblemDescription => 'What happened? (optional)';

  @override
  String get settingsReportProblemDescriptionHint =>
      'For example: lyrics do not appear for a track. This text goes into the bundle and the issue.';

  @override
  String get settingsReportProblemIncludeDeviceId => 'Include device ID';

  @override
  String get settingsReportProblemIncludeDeviceIdHint =>
      'Off by default. The device ID only links reports from the same device.';

  @override
  String get settingsReportProblemEnvironment => 'Environment included';

  @override
  String get settingsReportProblemSaveBundle => 'Save diagnostics bundle';

  @override
  String get settingsReportProblemOpenIssue => 'Open a GitHub issue';

  @override
  String get settingsReportProblemSaveHint =>
      'Save the zip, then drag it into the GitHub issue attachment box';

  @override
  String get settingsReportProblemSaved => 'Diagnostics bundle saved';

  @override
  String get settingsReportProblemSaveFailed =>
      'Could not save the diagnostics bundle';

  @override
  String get settingsReportProblemIssueFallback =>
      'Could not open the browser; the issue link was copied';

  @override
  String get settingsReportProblemCopyEnvironment => 'Copy environment';

  @override
  String get settingsReportProblemCopied => 'Environment copied';

  @override
  String get settingsCheckUpdates => 'Check for Updates';

  @override
  String get settingsCheckUpdatesHint =>
      'Check GitHub Releases for a newer version';

  @override
  String get settingsCheckingUpdates => 'Checking for updates…';

  @override
  String settingsUpToDate(String v) {
    return 'You are up to date (v$v)';
  }

  @override
  String settingsUpdateAvailableTitle(String v) {
    return 'Update Available: v$v';
  }

  @override
  String settingsUpdateAvailableSubtitle(String v) {
    return 'Version v$v is available — tap to update';
  }

  @override
  String settingsUpdateReadySubtitle(String v) {
    return 'v$v is ready — tap to restart and update';
  }

  @override
  String get settingsDownloadUpdate => 'Download Update';

  @override
  String get settingsDownloadAndUpdate => 'Download & Update';

  @override
  String get settingsRestartToUpdate => 'Restart to Update';

  @override
  String get settingsRestartingToUpdate => 'Restarting to apply update…';

  @override
  String get settingsUpdateReadyHint =>
      'Verified and unpacked. Restart Lekis to finish updating.';

  @override
  String get settingsVerifyingUpdate => 'Verifying SHA-256…';

  @override
  String get settingsExtractingUpdate => 'Extracting update…';

  @override
  String get settingsDownloadingUpdate => 'Downloading update…';

  @override
  String get settingsLater => 'Later';

  @override
  String get settingsIgnoreUpdate => 'Ignore this version';

  @override
  String get settingsRetry => 'Retry';

  @override
  String get settingsCancel => 'Cancel';

  @override
  String get settingsViewReleasePage => 'Release Notes';

  @override
  String get settingsUpdateCheckFailed =>
      'Update check failed. Please try again later.';

  @override
  String get settingsLicense => 'License';

  @override
  String get settingsNameOriginTitle => 'Why \"Lekis\"?';

  @override
  String get settingsNameOriginBody =>
      'Inspired by Lekismon (レキスモン) and the Rex rabbit — built to feel swift, lightweight, and clear.';

  @override
  String get settingsLinkCopiedFallback =>
      'Could not open browser; link copied to clipboard';

  @override
  String get settingsDeviceId => 'Device ID';

  @override
  String get settingsCopy => 'Copy';

  @override
  String get settingsCopied => 'Copied';

  @override
  String get settingsUnavailable => 'Unavailable';

  @override
  String get settingsSaveFailed => 'Failed to save setting';

  @override
  String get sourcesTitle => 'Sources';

  @override
  String get sourcesAddSource => 'Add Source';

  @override
  String get sourcesEditSource => 'Edit Source';

  @override
  String get sourcesEmptyTitle => 'No Sources Yet';

  @override
  String get sourcesEmptyBody =>
      'Add a local folder, NAS share, or media server and Lekis will organize your music automatically.';

  @override
  String get sourcesLoadFailed => 'Failed to load sources';

  @override
  String get sourcesRetry => 'Retry';

  @override
  String get sourcesSelectHint =>
      'Select a source on the left to inspect, or add a new one';

  @override
  String get sourcesReachable => 'Online';

  @override
  String get sourcesUnreachable => 'Unreachable';

  @override
  String get sourcesReachabilityUnknown => 'Unknown';

  @override
  String get sourcesDisabled => 'Disabled';

  @override
  String get sourcesNeverScanned => 'Never scanned';

  @override
  String sourcesLastScanOk(String when) {
    return 'Scanned $when';
  }

  @override
  String sourcesLastScanFailed(String when, String why) {
    return 'Scan failed $when: $why';
  }

  @override
  String sourcesLastScan(String when, int added, int updated, int removed) {
    return 'Scanned $when: +$added, ~$updated, -$removed';
  }

  @override
  String get sourcesJustNow => 'just now';

  @override
  String sourcesMinutesAgo(int m) {
    return '${m}m ago';
  }

  @override
  String sourcesHoursAgo(int h) {
    return '${h}h ago';
  }

  @override
  String sourcesDaysAgo(int d) {
    return '${d}d ago';
  }

  @override
  String get sourcesScanStarting => 'Starting scan…';

  @override
  String get sourcesPhaseWalking => 'Scanning files';

  @override
  String get sourcesPhaseReadingTags => 'Reading tags';

  @override
  String get sourcesPhaseArtwork => 'Processing artwork';

  @override
  String get sourcesPhaseWritingSharedIndex => 'Writing shared index';

  @override
  String get sourcesRescan => 'Rescan';

  @override
  String get sourcesScanAll => 'Scan All Sources';

  @override
  String get sourcesNoEnabledSources => 'No enabled sources';

  @override
  String sourcesScanAllStarted(int count) {
    return 'Scanning $count sources';
  }

  @override
  String get sourcesSyncNow => 'Sync State';

  @override
  String sourcesSyncDone(int pushed, int pulled, int applied) {
    return 'Sync complete: pushed $pushed, pulled $pulled, applied $applied';
  }

  @override
  String get sourcesScanStarted => 'Scan started';

  @override
  String get sourcesDetailKind => 'Type';

  @override
  String get sourcesDetailAddress => 'Address';

  @override
  String get sourcesDetailPath => 'Path';

  @override
  String get sourcesDetailStatus => 'Status';

  @override
  String get sourcesDetailLastScan => 'Last Scan';

  @override
  String get sourcesDetailCredential => 'Password';

  @override
  String get sourcesDetailUsername => 'Username';

  @override
  String get sourcesCredentialSaved => 'Saved';

  @override
  String get sourcesCredentialNotSet => 'Not set';

  @override
  String get sourcesCredentialGuest => 'Guest (no password)';

  @override
  String get sourcesCredentialAnonymous => 'Anonymous (no password)';

  @override
  String get sourcesTestConnection => 'Test Connection';

  @override
  String get sourcesTesting => 'Testing…';

  @override
  String get sourcesTestSuccess => 'Connection succeeded';

  @override
  String get sourcesEdit => 'Edit';

  @override
  String get sourcesDeleteSource => 'Delete Source';

  @override
  String get sourcesDeleteTitle => 'Delete this source?';

  @override
  String sourcesDeleteBody(String name) {
    return '\"$name\", its indexed tracks, and saved credentials will be removed. This cannot be undone.';
  }

  @override
  String get sourcesDelete => 'Delete';

  @override
  String get sourcesDeleted => 'Source deleted';

  @override
  String get sourcesDeletedCredentialLeft =>
      'Source deleted, but credentials could not be cleared';

  @override
  String get sourcesKindLocal => 'Local Folder';

  @override
  String get sourcesKindSmb => 'SMB Share';

  @override
  String get sourcesKindRadio => 'Internet Radio';

  @override
  String get sourcesKindPlugin => 'Plugin';

  @override
  String get sourcesKindLocalHint => 'A music folder on this device';

  @override
  String get sourcesKindSmbHint => 'Windows shares, Synology / QNAP NAS';

  @override
  String get sourcesKindWebDavHint => 'NAS, cloud drive, or any WebDAV server';

  @override
  String get sourcesKindOpenSubsonicHint => 'Navidrome, Gonic, Airsonic, etc.';

  @override
  String get sourcesKindJellyfinHint => 'Connect to Jellyfin with an API key';

  @override
  String get sourcesKindEmbyHint => 'Connect to Emby with an API key';

  @override
  String get sourcesKindPlexHint => 'Connect with a Plex Token';

  @override
  String get sourcesKindNfsHint => 'Linux NAS, Synology / TrueNAS NFS exports';

  @override
  String get sourcesKindSftpHint => 'Access folders over SSH';

  @override
  String get sourcesChooseKind => 'Where is your music?';

  @override
  String get sourcesChooseKindBody =>
      'Start with a local folder on this device, or connect a NAS / media server anytime.';

  @override
  String get sourcesRecommended => 'Recommended';

  @override
  String get sourcesKindLocalFeaturedHint =>
      'Pick a folder and Lekis will scan all subfolders';

  @override
  String get sourcesGroupThisDevice => 'This Device';

  @override
  String get sourcesGroupNetwork => 'Network Libraries';

  @override
  String get sourcesGroupNetworkBody =>
      'Home NAS, computer shares, or Navidrome / Jellyfin / Emby / Plex servers.';

  @override
  String get sourcesGroupNetworkShare => 'Network Shares';

  @override
  String get sourcesGroupMediaServer => 'Media Servers';

  @override
  String get sourcesLocalFormBody =>
      'Pick a music folder and Lekis will scan and organize all subfolders.';

  @override
  String get sourcesAddAndScan => 'Add & Scan';

  @override
  String get sourcesAdding => 'Adding…';

  @override
  String get sourcesMoreOptions => 'More Options';

  @override
  String get sourcesMoreOptionsHint =>
      'Alternate addresses and optional settings';

  @override
  String get sourcesFieldAlternates => 'Alternate Addresses (Optional)';

  @override
  String get sourcesFieldAlternatesHint =>
      'One per line, e.g. Tailscale or public URL';

  @override
  String get sourcesFieldAlternatesHelper =>
      'Tried in order if the primary address fails';

  @override
  String get sourcesDetailAlternate => 'Alternate Addresses';

  @override
  String get sourcesDiscoveryTitle => 'Discover on Your Network';

  @override
  String get sourcesDiscoveryBody =>
      'Search for SMB, WebDAV, and DLNA servers on your LAN.';

  @override
  String get sourcesDiscoveryNothingYet =>
      'No devices discovered yet. You can also add manually below.';

  @override
  String get sourcesScanLan => 'Scan LAN';

  @override
  String get sourcesScanningLan => 'Scanning…';

  @override
  String get sourcesScanAgain => 'Scan Again';

  @override
  String get sourcesDiscoveryScanningBody =>
      'Searching mDNS, WS-Discovery & DLNA…';

  @override
  String get sourcesDiscoveryEmpty =>
      'No devices found. Ensure your NAS is on the same network or enter details manually.';

  @override
  String get sourcesDiscoveryError => 'Scan failed';

  @override
  String get sourcesDiscoveryDlnaNote =>
      'DLNA server, may also offer SMB shares';

  @override
  String get sourcesDiscoveryPickHint => 'Tap a device to prefill its address';

  @override
  String get sourcesBack => 'Back';

  @override
  String get sourcesCancel => 'Cancel';

  @override
  String get sourcesTestAndSave => 'Connect & Save';

  @override
  String get sourcesSaveChanges => 'Save Changes';

  @override
  String get sourcesSaving => 'Connecting…';

  @override
  String get sourcesSavingChanges => 'Saving…';

  @override
  String get sourcesSaved => 'Added — scanning now';

  @override
  String get sourcesSavedChanges => 'Saved';

  @override
  String get sourcesSavedButScanFailed =>
      'Source saved, but initial scan failed to start';

  @override
  String get sourcesFieldName => 'Name';

  @override
  String get sourcesFieldNameHint => 'Leave blank to auto-name';

  @override
  String get sourcesFieldHost => 'Host';

  @override
  String get sourcesFieldHostHint => 'e.g. 192.168.1.10 or nas.local';

  @override
  String get sourcesFieldShare => 'Share';

  @override
  String get sourcesFieldShareHint => 'e.g. music';

  @override
  String get sourcesFieldPath => 'Subfolder (Optional)';

  @override
  String get sourcesFieldPathHint => 'e.g. FLAC/Classical';

  @override
  String get sourcesFieldExport => 'Export Path';

  @override
  String get sourcesFieldExportHint => 'e.g. /volume1/music';

  @override
  String get sourcesFieldNfsHostHint => 'e.g. 192.168.1.10 (NFSv3 required)';

  @override
  String get sourcesNfsNotice =>
      'NFS connects anonymously; allow this device IP in your NAS NFS rules.';

  @override
  String get sourcesFieldPort => 'Port (Optional)';

  @override
  String get sourcesFieldSftpPath => 'Folder (Optional)';

  @override
  String get sourcesFieldSftpPathHint => 'e.g. volume1/music, blank for root';

  @override
  String get sourcesAuthPassword => 'Password';

  @override
  String get sourcesAuthKey => 'Private Key';

  @override
  String get sourcesFieldPrivateKey => 'Private Key';

  @override
  String get sourcesFieldPrivateKeyHint =>
      'Paste full OpenSSH private key (Ed25519 / ECDSA)';

  @override
  String get sourcesFieldKeyPassphrase => 'Key Passphrase (Optional)';

  @override
  String get sourcesNewPrivateKey => 'New Private Key';

  @override
  String get sourcesKeySavedNotice =>
      'Private key is saved. Click \"Replace Key\" to update.';

  @override
  String get sourcesReplaceKey => 'Replace Key';

  @override
  String get sourcesKeepKey => 'Keep Saved Key';

  @override
  String get sourcesListShares => 'List Shares';

  @override
  String get sourcesListExports => 'List Exports';

  @override
  String get sourcesListingShares => 'Loading…';

  @override
  String get sourcesSharesHint =>
      'Enter host & credentials (or Guest), then tap \"List Shares\" to pick';

  @override
  String get sourcesExportsHint =>
      'Enter host, then tap \"List Exports\" to pick';

  @override
  String get sourcesNoShares => 'No shares returned; enter manually.';

  @override
  String get sourcesSharesFailed => 'Failed to list shares';

  @override
  String get sourcesBrowseFolders => 'Browse Folders';

  @override
  String get sourcesBrowseTitle => 'Choose Folder';

  @override
  String get sourcesBrowseRoot => 'Root';

  @override
  String get sourcesBrowseUp => 'Up';

  @override
  String get sourcesBrowseEmpty => 'No subfolders here';

  @override
  String get sourcesBrowseFailed => 'Failed to read folder';

  @override
  String get sourcesBrowseUseThis => 'Use This Folder';

  @override
  String get sourcesBrowseNeedsHost => 'Enter host first';

  @override
  String get sourcesBrowseNeedsShare => 'Select a share first';

  @override
  String get sourcesBrowseNeedsExport => 'Enter export path first';

  @override
  String get sourcesBrowseNeedsUrl => 'Enter URL first';

  @override
  String get sourcesFieldUrl => 'URL';

  @override
  String get sourcesFieldWebDavUrlHint => 'e.g. https://nas.local:5006/music';

  @override
  String get sourcesFieldServerUrlHint => 'e.g. http://192.168.1.10:4533';

  @override
  String get sourcesFieldEmbyUrlHint =>
      'e.g. http://192.168.1.10:8096 or .../emby';

  @override
  String get sourcesFieldUsername => 'Username';

  @override
  String get sourcesFieldPassword => 'Password';

  @override
  String get sourcesFieldApiKey => 'API Key';

  @override
  String get sourcesFieldApiKeyHint =>
      'Create in Jellyfin Dashboard → API Keys';

  @override
  String get sourcesFieldEmbyApiKeyHint =>
      'Create in Emby Dashboard → API Keys';

  @override
  String get sourcesFieldPlexTokenHint =>
      'Found in Plex Web → Get Info → View XML';

  @override
  String get sourcesGuest => 'Connect as Guest';

  @override
  String get sourcesGuestHint => 'Enable if the share requires no sign-in';

  @override
  String get sourcesShowPassword => 'Show Password';

  @override
  String get sourcesHidePassword => 'Hide Password';

  @override
  String get sourcesCredentialNotice =>
      'Credentials are stored securely in the core, never in UI files.';

  @override
  String get sourcesCredentialSavedNotice =>
      'Password is saved. Click \"Replace Password\" to change it.';

  @override
  String get sourcesReplacePassword => 'Replace Password';

  @override
  String get sourcesKeepPassword => 'Keep Saved Password';

  @override
  String get sourcesNewPassword => 'New Password';

  @override
  String get sourcesErrHostRequired => 'Host is required';

  @override
  String get sourcesErrHostInvalid => 'Host cannot contain spaces or slashes';

  @override
  String get sourcesErrShareRequired => 'Share name is required';

  @override
  String get sourcesErrExportRequired => 'Export path is required';

  @override
  String get sourcesErrPortInvalid => 'Port must be between 1 and 65535';

  @override
  String get sourcesErrPrivateKeyRequired => 'Private key is required';

  @override
  String get sourcesErrPrivateKeyInvalid =>
      'Does not look like a private key (missing PRIVATE KEY)';

  @override
  String get sourcesErrUrlRequired => 'URL is required';

  @override
  String get sourcesErrUrlInvalid => 'URL must start with http:// or https://';

  @override
  String get sourcesErrUsernameRequired => 'Username is required';

  @override
  String get sourcesErrPasswordRequired => 'Password is required';

  @override
  String get sourcesErrApiKeyRequired => 'API key is required';

  @override
  String get sourcesErrTokenRequired => 'Token is required';

  @override
  String get sourcesErrPathInvalid => 'Path cannot contain ..';

  @override
  String get sourcesPickFolder => 'Choose Folder';

  @override
  String get sourcesPickingFolder => 'Opening folder picker…';

  @override
  String get sourcesFolderPickFailed => 'Could not open folder picker';

  @override
  String get sourcesAudioPermissionDenied =>
      'Audio permission is required to read local music. Enable it in System Settings.';

  @override
  String get sourcesAndroidContentUri =>
      'Please choose a standard folder under Internal Storage (such as Music).';

  @override
  String get sourcesAndroidPermissionTitle => 'Audio Permission Needed';

  @override
  String get sourcesAndroidPermissionBody =>
      'Allow Music & Audio permission in System Settings → Apps → Lekis → Permissions, then rescan.';

  @override
  String get sourcesOk => 'OK';

  @override
  String get sourcesErrNotFound => 'Resource not found; check address or path';

  @override
  String get sourcesErrInvalidArgument =>
      'Invalid input; please review and try again';

  @override
  String get sourcesErrUnsupported => 'Unsupported source type';

  @override
  String get sourcesErrNotImplemented => 'Not implemented yet';

  @override
  String get sourcesErrIo => 'File I/O error';

  @override
  String get sourcesErrNetwork =>
      'Connection failed; check host, port, and network';

  @override
  String get sourcesErrAuth => 'Invalid username, password, or key';

  @override
  String get sourcesErrDatabase => 'Database error; please restart Lekis';

  @override
  String get sourcesErrDecode => 'Unrecognized response from server';

  @override
  String get sourcesErrPlugin => 'Plugin error';

  @override
  String get sourcesErrPermissionDenied => 'Permission denied';

  @override
  String get sourcesErrCancelled => 'Canceled';

  @override
  String get sourcesErrRateLimited => 'Rate limited; try again later';

  @override
  String get sourcesErrInternal => 'Unexpected internal error';

  @override
  String get sourcesErrUnknown => 'Operation failed';

  @override
  String get appFailedToStartLekis => 'Failed to start Lekis';

  @override
  String get appLekisMusic => 'Lekis Music';

  @override
  String get carModeExit => 'Exit';

  @override
  String get carModeLekisCarMode => 'Lekis Car Mode';

  @override
  String get carModeLiked => 'Liked';

  @override
  String get carModeNoPlaylists => 'No playlists';

  @override
  String get carModeNoTracks => 'No tracks';

  @override
  String get carModeQueue => 'Queue';

  @override
  String get carModeRefresh => 'Refresh';

  @override
  String get cmdPaletteArtist => 'Artist';

  @override
  String get cmdPaletteCarHeadUnitMode => 'Car Head-Unit Mode';

  @override
  String get cmdPaletteClear => 'Clear';

  @override
  String get cmdPaletteCountdownWithSmoothVolumeFade =>
      'Countdown with smooth volume fade-out';

  @override
  String get cmdPaletteCustomSleepTimer => 'Custom Sleep Timer…';

  @override
  String get cmdPaletteFullscreenStageMode => 'Fullscreen Stage Mode';

  @override
  String get cmdPaletteKeyboardShortcuts => 'Keyboard Shortcuts';

  @override
  String get cmdPaletteMuteAudio => 'Mute audio';

  @override
  String get cmdPaletteNextTrack => 'Next track';

  @override
  String get cmdPaletteNoMatchingTracksOrCommands =>
      'No matching tracks or commands';

  @override
  String get cmdPaletteOpenEqualizerEq => 'Open Equalizer (EQ)';

  @override
  String get cmdPalettePausePlayback => 'Pause playback';

  @override
  String get cmdPalettePreviousTrack => 'Previous track';

  @override
  String get cmdPaletteResumePlayback => 'Resume playback';

  @override
  String get cmdPaletteSearchTracksAlbumsArtistsOr =>
      'Search tracks, albums, artists, or type a command…';

  @override
  String get cmdPaletteSelectEnterRunEscClose =>
      '↑↓ Select · Enter Run · Esc Close';

  @override
  String get cmdPaletteSpeedPlaybackTools => 'Speed & Playback Tools';

  @override
  String get cmdPaletteSwitchStyleArtworkCover => 'Switch style: Artwork Cover';

  @override
  String get cmdPaletteSwitchStylePortableCdPlayer =>
      'Switch style: Portable CD Player';

  @override
  String get cmdPaletteSwitchStyleWalkmanDeck => 'Switch style: Walkman Deck';

  @override
  String get cmdPaletteTempoSkipSilenceAB =>
      'Tempo, skip silence, A-B loop & chapters';

  @override
  String get cmdPaletteUnmuteAudio => 'Unmute audio';

  @override
  String commonHM(Object h, Object m) {
    return '${h}h ${m}m';
  }

  @override
  String get commonLoading => 'Loading';

  @override
  String commonM(Object m) {
    return '${m}m';
  }

  @override
  String commonMS(Object m, Object s) {
    return '${m}m ${s}s';
  }

  @override
  String get connectCenterC => 'Center (C)';

  @override
  String get connectCustomN2D => 'Custom 2D';

  @override
  String get connectFromItsOwnLibrary => 'From its own library';

  @override
  String get connectFromSharedSource => 'From shared source';

  @override
  String get connectFullStereo => 'Full Stereo';

  @override
  String get connectFullSync => 'Full Sync';

  @override
  String get connectLeftFl => 'Left (FL)';

  @override
  String get connectN2DPosition => '2D Position';

  @override
  String get connectN2N1Sub => '2.1 Sub';

  @override
  String get connectN3N0Stage => '3.0 Stage';

  @override
  String get connectN4N0Quad => '4.0 Quad';

  @override
  String get connectN5N1Spatial => '5.1 Spatial';

  @override
  String connectPlayingInSSoundfield(Object role, Object hostName) {
    return 'Playing $role in $hostName\'s soundfield';
  }

  @override
  String get connectRearLeft => 'Rear Left';

  @override
  String get connectRearRight => 'Rear Right';

  @override
  String get connectRightFr => 'Right (FR)';

  @override
  String get connectStereoN2N0 => 'Stereo 2.0';

  @override
  String get connectStreamedOverLan => 'Streamed over LAN';

  @override
  String get connectSubwoofer => 'Subwoofer';

  @override
  String connectSyncedTo(Object role, Object hostName) {
    return '$role · Synced to $hostName';
  }

  @override
  String get downloadsAllDownloaded => 'All Downloaded';

  @override
  String get downloadsArtistNotFoundInLibrary => 'Artist not found in library';

  @override
  String downloadsAvailableOffline(Object downloadedBytes) {
    return '$downloadedBytes · Available offline';
  }

  @override
  String get downloadsBatchDownload => 'Batch Download';

  @override
  String get downloadsCancelDownload => 'Cancel Download';

  @override
  String get downloadsClearCompletedDownloads => 'Clear completed downloads?';

  @override
  String get downloadsClearCompletedDownloads2 => 'Clear Completed Downloads';

  @override
  String get downloadsClearFailedDownloads => 'Clear failed downloads?';

  @override
  String get downloadsClearFailedDownloads2 => 'Clear Failed Downloads';

  @override
  String downloadsClearedDownloads(Object removed) {
    return 'Cleared $removed downloads';
  }

  @override
  String downloadsClearedFailedRecords(Object removed) {
    return 'Cleared $removed failed records';
  }

  @override
  String get downloadsCopyFilePath => 'Copy File Path';

  @override
  String get downloadsCouldNotOpenTheFile => 'Could not open the file';

  @override
  String get downloadsCouldNotOpenTheFolder => 'Could not open the folder';

  @override
  String get downloadsDownload => 'Download';

  @override
  String get downloadsDownloadAll => 'Download All';

  @override
  String get downloadsDownloadFailedTapToRetry =>
      'Download failed, tap to retry';

  @override
  String get downloadsDownloadLiked => 'Download Liked';

  @override
  String get downloadsDownloadTopN50 => 'Download Top 50';

  @override
  String get downloadsDownloaded => 'Downloaded';

  @override
  String downloadsDownloaded2(Object readyCount) {
    return '$readyCount Downloaded';
  }

  @override
  String get downloadsDownloadedForOffline => 'Downloaded for offline';

  @override
  String get downloadsDownloading => 'Downloading';

  @override
  String downloadsDownloading2(Object progress) {
    return 'Downloading $progress%';
  }

  @override
  String downloadsDownloading3(Object downloadedBytes, Object totalBytes) {
    return 'Downloading $downloadedBytes / $totalBytes';
  }

  @override
  String downloadsDownloading4(Object downloadedBytes) {
    return 'Downloading $downloadedBytes';
  }

  @override
  String get downloadsFailed => 'Failed';

  @override
  String downloadsFailedToClearDownloads(Object e) {
    return 'Failed to clear downloads: $e';
  }

  @override
  String downloadsFailedToClearFailedRecords(Object e) {
    return 'Failed to clear failed records: $e';
  }

  @override
  String downloadsFailedToCopyPath(Object e) {
    return 'Failed to copy path: $e';
  }

  @override
  String downloadsFailedToRemoveDownload(Object e) {
    return 'Failed to remove download: $e';
  }

  @override
  String downloadsFailedToRetryDownloads(Object e) {
    return 'Failed to retry downloads: $e';
  }

  @override
  String get downloadsFilePathCopied => 'File path copied';

  @override
  String get downloadsLargestFirst => 'Largest First';

  @override
  String get downloadsNewestFirst => 'Newest First';

  @override
  String get downloadsNoCompletedDownloads => 'No completed downloads';

  @override
  String get downloadsNoDownloadsYet => 'No Downloads Yet';

  @override
  String get downloadsNoPlaybackHistoryYet => 'No playback history yet';

  @override
  String get downloadsOffline => 'Offline';

  @override
  String get downloadsOpenWithDefaultApp => 'Open with Default App';

  @override
  String get downloadsPlayDownloaded => 'Play Downloaded';

  @override
  String get downloadsPlayFiltered => 'Play filtered';

  @override
  String get downloadsQueue => 'Queue';

  @override
  String get downloadsQueued => 'Queued';

  @override
  String downloadsReQueuedDownloads(Object retried) {
    return 'Re-queued $retried downloads';
  }

  @override
  String get downloadsRemove => 'Remove';

  @override
  String get downloadsRemoveDownload => 'Remove Download';

  @override
  String get downloadsRemoveDownload2 => 'Remove Download?';

  @override
  String get downloadsRetryAllFailed => 'Retry All Failed';

  @override
  String get downloadsRetryDownload => 'Retry Download';

  @override
  String get downloadsSearchDownloads => 'Search downloads';

  @override
  String get downloadsShowInFolder => 'Show in Folder';

  @override
  String get downloadsShuffleDownloaded => 'Shuffle Downloaded';

  @override
  String get downloadsShuffleFiltered => 'Shuffle filtered';

  @override
  String get downloadsStartDownload => 'Start Download';

  @override
  String get downloadsTapDownloadOnASong =>
      'Tap download on a song, album, or Now Playing to save music for offline listening.';

  @override
  String downloadsTheCachedFileForWill(Object title) {
    return 'The cached file for \"$title\" will be deleted and will need to be downloaded again.';
  }

  @override
  String downloadsThisRemovesFailedRecordsCompleted(Object count) {
    return 'This removes $count failed records; completed offline files stay.';
  }

  @override
  String downloadsThisRemovesOfflineFilesYou(Object count) {
    return 'This removes $count offline files; you can download them again later.';
  }

  @override
  String downloadsTrack(Object trackId) {
    return 'Track #$trackId';
  }

  @override
  String get downloadsViewAlbum => 'View Album';

  @override
  String get downloadsViewArtist => 'View Artist';

  @override
  String get enrichAlbumFirstConcurrentArtworkSynced =>
      'Album-first concurrent artwork & synced lyrics enrichment (built-in & custom APIs)';

  @override
  String enrichApplied(Object autoApplied) {
    return 'Applied $autoApplied';
  }

  @override
  String enrichApplied2(Object autoApplied) {
    return 'Applied $autoApplied';
  }

  @override
  String enrichApplied3(Object autoApplied) {
    return 'Applied $autoApplied';
  }

  @override
  String get enrichArtworkLyrics => 'Artwork & Lyrics';

  @override
  String get enrichArtworkOnly => 'Artwork Only';

  @override
  String get enrichChooseWhatToFetch => 'Choose What to Fetch';

  @override
  String get enrichConcurrentlySearchQqMusicNetease =>
      'Concurrently search QQ Music, NetEase, Deezer, KuGou, TheAudioDB, iTunes, CAA & custom APIs';

  @override
  String get enrichDismiss => 'Dismiss';

  @override
  String enrichDoneCheckedNoNewMatches(Object completed) {
    return 'Done ($completed checked, no new matches)';
  }

  @override
  String enrichEnrichmentCancelled(Object completed, Object total) {
    return 'Enrichment canceled ($completed / $total)';
  }

  @override
  String get enrichEnrichmentFailed => 'Enrichment failed';

  @override
  String get enrichFetchArtworkLyrics => 'Fetch Artwork & Lyrics';

  @override
  String get enrichFetchingArtworkLyrics => 'Fetching artwork & lyrics…';

  @override
  String get enrichFetchingArtworkLyrics2 => 'Fetching artwork & lyrics';

  @override
  String get enrichFetchingMissingArtwork => 'Fetching missing artwork…';

  @override
  String get enrichFetchingMissingCovers => 'Fetching missing covers';

  @override
  String get enrichFetchingMissingLyrics => 'Fetching missing lyrics…';

  @override
  String get enrichFetchingMissingLyrics2 => 'Fetching missing lyrics';

  @override
  String get enrichFindLyricsFromAmllLrclib =>
      'Find lyrics from AMLL, LRCLIB, NetEase, QQ, KuGou, KuWo, VocaDB, Musixmatch & custom APIs';

  @override
  String get enrichLyricsOnly => 'Lyrics Only';

  @override
  String get enrichNoNewArtworkOrLyrics => 'No new artwork or lyrics found';

  @override
  String get enrichNoTracksAreMissingThis => 'No tracks are missing this item';

  @override
  String get enrichReview => 'Review';

  @override
  String enrichReview2(Object queued) {
    return 'Review $queued';
  }

  @override
  String enrichToReview(Object queued) {
    return '$queued to review';
  }

  @override
  String get enrichtext => ', ';

  @override
  String get homeAddToPlaylist => 'Add to Playlist';

  @override
  String get homeCopyList => 'Copy List';

  @override
  String homeFailedToLoad(Object e) {
    return 'Failed to load: $e';
  }

  @override
  String get homeGoodAfternoon => 'Good Afternoon';

  @override
  String get homeGoodAfternoon2 => 'Good Afternoon';

  @override
  String get homeGoodEvening => 'Good Evening';

  @override
  String get homeGoodMorning => 'Good Morning';

  @override
  String get homeIndexingYourMusic => 'Indexing Your Music…';

  @override
  String get homeLateNight => 'Late Night';

  @override
  String get homeNoMatchingHistory => 'No matching history';

  @override
  String homePlay(Object title) {
    return 'Play $title';
  }

  @override
  String homePlay2(Object title, Object artist) {
    return 'Play $title, $artist';
  }

  @override
  String get homePlayAll => 'Play all';

  @override
  String get homePlaybackHistory => 'Playback History';

  @override
  String homeRecentTracks(Object length) {
    return '$length recent tracks';
  }

  @override
  String get homeSearchHistory => 'Search history';

  @override
  String get homeYourSourcesAreBeingScanned =>
      'Your sources are being scanned. Songs will show up here as they are found.';

  @override
  String get libraryAddALocalFolderNas =>
      'Add a local folder, NAS share, or media server in Sources and Lekis will index it automatically.';

  @override
  String get libraryAddALocalFolderOr =>
      'Add a local folder or NAS in Sources. After the scan you can check artwork, lyrics, tags and duplicates.';

  @override
  String get libraryAddAndScanAMusic =>
      'Add and scan a music source to browse your music by folder.';

  @override
  String get libraryAlbumArtist => 'Album Artist';

  @override
  String get libraryAlbumArtists => 'Album artists';

  @override
  String get libraryAlbums => 'Albums';

  @override
  String get libraryAllArtists => 'All artists';

  @override
  String get libraryAlphabetQuickIndex => 'Alphabet quick index';

  @override
  String get libraryAlreadyUnified => 'Already Unified';

  @override
  String get libraryAlsoDeleteFilesFromDisk =>
      'Also delete files from disk / NAS';

  @override
  String get libraryArtworkChanged => 'Artwork changed';

  @override
  String get libraryArtworkRemoved => 'Artwork removed';

  @override
  String get libraryBatchEditTags => 'Batch Edit Tags';

  @override
  String get libraryBetterTagsMeanBetterMatches =>
      'Better tags mean better matches. After editing tags, come back and refresh to recount. Audio files are never read or changed.';

  @override
  String get libraryCannotPlayThisFolder => 'Cannot play this folder';

  @override
  String get libraryCategories => 'Categories';

  @override
  String get libraryCategory => 'Library category';

  @override
  String get libraryChangeArtwork => 'Change Artwork…';

  @override
  String get libraryChecksThatEveryFileCan =>
      'Checks that every file can be opened and read. No spectral analysis, and files are never modified. Large NAS libraries may take a few minutes.';

  @override
  String get libraryChooseArtworkImage => 'Choose Artwork Image';

  @override
  String get libraryChooseExportFolder => 'Choose export folder';

  @override
  String get libraryClear => 'Clear';

  @override
  String get libraryClearRating => 'Clear Rating';

  @override
  String get libraryCollectingLikedSongs => 'Collecting Liked Songs';

  @override
  String get libraryComment => 'Comment';

  @override
  String get libraryCompactGrid => 'Compact Grid';

  @override
  String get libraryCompactList => 'Compact List';

  @override
  String get libraryComposer => 'Composer';

  @override
  String get libraryComposers => 'Composers';

  @override
  String get libraryComposersDecades => 'Composers & Decades';

  @override
  String libraryCopies(Object length) {
    return '$length copies';
  }

  @override
  String get libraryCoreReturnedAnError => 'Core returned an error';

  @override
  String get libraryCouldntChangeArtwork => 'Couldn’t change artwork';

  @override
  String get libraryCouldntLoad => 'Couldn’t Load';

  @override
  String libraryCouldntLoad2(Object loadError) {
    return 'Couldn’t load: $loadError';
  }

  @override
  String get libraryCouldntReadOrWriteThe => 'Couldn’t read or write the file';

  @override
  String libraryCouldntRestore(Object error) {
    return 'Couldn’t restore: $error';
  }

  @override
  String get libraryCouldntUpdateTheLibrary => 'Couldn’t update the library';

  @override
  String get libraryCouldntWriteOrVerifyTags => 'Couldn’t write or verify tags';

  @override
  String get libraryCounting => 'Counting…';

  @override
  String get libraryCountingDuplicates => 'Counting duplicates…';

  @override
  String get libraryCoverFlow => 'Cover Flow';

  @override
  String get libraryCredits => 'Credits';

  @override
  String get libraryDecades => 'Decades';

  @override
  String get libraryDelete => 'Delete';

  @override
  String get libraryDeleteLowerQuality => 'Delete Lower-Quality';

  @override
  String get libraryDeleteLowerQualityCopies => 'Delete Lower-Quality Copies?';

  @override
  String get libraryDeleteThisCopy => 'Delete this copy';

  @override
  String libraryDeletedLowerQualityFilesFreed(Object count, Object freed) {
    return 'Deleted $count lower-quality files ($freed freed)';
  }

  @override
  String get libraryDetails => 'Details';

  @override
  String get libraryDisc => 'Disc';

  @override
  String libraryDisc2(Object error) {
    return 'Disc: $error';
  }

  @override
  String get libraryDiscMustBeN1N9999 => 'Disc must be 1–9999';

  @override
  String get libraryDisplayMode => 'Display Mode';

  @override
  String get libraryDownloadAlbum => 'Download Album';

  @override
  String get libraryDownloadAllSongs => 'Download All Songs';

  @override
  String libraryDownloadFailed(Object e) {
    return 'Download failed: $e';
  }

  @override
  String get libraryDownloadLikedSongs => 'Download Liked Songs?';

  @override
  String get libraryDuplicates => 'Duplicates';

  @override
  String get libraryEditTags => 'Edit Tags';

  @override
  String get libraryEditTagsForSelection => 'Edit Tags for Selection';

  @override
  String get libraryEnterAWholeNumber => 'Enter a whole number';

  @override
  String get libraryEveryTrackHasATitle =>
      'Every track has a title and artist.';

  @override
  String get libraryEveryTrackHasArtworkIts =>
      'Every track has artwork (its own or the album’s).';

  @override
  String get libraryExportAlbum => 'Export album';

  @override
  String get libraryExportMusicFile => 'Export music file';

  @override
  String libraryFailedToLoadGenreSongs(Object e) {
    return 'Failed to load genre songs: $e';
  }

  @override
  String get libraryFailedToUpdateFavoritePlease =>
      'Failed to update liked status, please try again later';

  @override
  String get libraryFailedToUpdateRatingPlease =>
      'Failed to update rating, please try again later';

  @override
  String get libraryFetchCover => 'Fetch Cover';

  @override
  String get libraryFetchLyrics => 'Fetch Lyrics';

  @override
  String get libraryFetchMissingCovers => 'Fetch Missing Covers';

  @override
  String get libraryFetchMissingLyrics => 'Fetch Missing Lyrics';

  @override
  String libraryFileBackup(Object filePath, Object backupPath) {
    return 'File: $filePath\nBackup: $backupPath';
  }

  @override
  String get libraryFileOrTrackNotFound => 'File or track not found';

  @override
  String get libraryFillInAtLeastOne =>
      'Fill in at least one field to batch edit';

  @override
  String get libraryFillInAtLeastOne2 =>
      'Fill in at least one field to write to the file';

  @override
  String get libraryFillInTheFieldsTo =>
      'Fill in the fields to change for every song. Empty fields keep each song’s current value.';

  @override
  String libraryFoldersSongsHere(Object length, Object trackCount) {
    return '$length folders · $trackCount songs here';
  }

  @override
  String get libraryFormatOrSourceNotSupported =>
      'Format or source not supported';

  @override
  String get libraryGenre => 'Genre';

  @override
  String get libraryGetStarted => 'Get Started';

  @override
  String get libraryHealth => 'Library Health';

  @override
  String get libraryHealth2 => 'Health';

  @override
  String get libraryInvalidInput => 'Invalid input';

  @override
  String libraryKeep(Object format) {
    return 'Keep $format';
  }

  @override
  String get libraryKeep2 => 'Keep';

  @override
  String get libraryKeepTheLosslessVersionWith =>
      'Keep the lossless version with the higher sample rate, bit depth or bitrate and larger file. Nothing is deleted automatically.';

  @override
  String get libraryKeeping => 'Keeping:';

  @override
  String get libraryLater => 'Later';

  @override
  String get libraryLike => 'Like';

  @override
  String get libraryLikedSongs => 'Liked Songs';

  @override
  String get libraryLoadFailed => 'Load Failed';

  @override
  String libraryLoadFailed2(Object error) {
    return 'Load failed: $error';
  }

  @override
  String get libraryLoadingFolder => 'Loading folder…';

  @override
  String get libraryLoadingLibrary => 'Loading library…';

  @override
  String get libraryLoadingLibrary2 => 'Loading Library…';

  @override
  String get libraryLocalLibrary => 'Local Library';

  @override
  String get libraryLyricist => 'Lyricist';

  @override
  String get libraryLyricsUpdated => 'Lyrics updated';

  @override
  String get libraryMatchedByNormalizedTitleArtist =>
      'Matched by normalized title, artist, album and duration (±2 s). Different MusicBrainz recording IDs in a group count as different recordings.';

  @override
  String get libraryMergeAsSameTrack => 'Merge as Same Track';

  @override
  String libraryMergedVersionsIntoOneTrack(Object count) {
    return 'Merged $count versions into one track (files kept on disk)';
  }

  @override
  String get libraryMissingArtwork => 'Missing Artwork';

  @override
  String get libraryMissingLyrics => 'Missing Lyrics';

  @override
  String get libraryMissingTags => 'Missing Tags';

  @override
  String get libraryMoreActions => 'More Actions';

  @override
  String libraryMoreActionsFor(Object title) {
    return 'More actions for $title';
  }

  @override
  String libraryMoreBy(Object name) {
    return 'More by $name';
  }

  @override
  String get libraryMostPlayed => 'Most Played';

  @override
  String get libraryMusicbrainzRecordingId => 'MusicBrainz Recording ID';

  @override
  String get libraryMusicbrainzReleaseId => 'MusicBrainz Release ID';

  @override
  String get libraryNext => 'Next';

  @override
  String get libraryNextPage => 'Next page';

  @override
  String get libraryNoAlbumsInThisSource => 'No albums in this source';

  @override
  String get libraryNoBrowsableFoldersYet => 'No Browsable Folders Yet';

  @override
  String get libraryNoDuplicatesFound => 'No Duplicates Found';

  @override
  String get libraryNoFilePath => '(No file path)';

  @override
  String get libraryNoIssuesHere => 'No Issues Here';

  @override
  String get libraryNoLikedSongsYet => 'No Liked Songs Yet';

  @override
  String get libraryNoLyricsFound => 'No lyrics found';

  @override
  String get libraryNoSongsDirectlyInThis => 'No songs directly in this folder';

  @override
  String get libraryNoSourceFilesFound => 'No source files found';

  @override
  String get libraryNoSubfolders => 'No subfolders';

  @override
  String get libraryNoSuspiciouslyLowBitratesOr =>
      'No suspiciously low bitrates or file sizes found (basic bitrate and size check only, not spectral analysis).';

  @override
  String get libraryNoTracksAreMissingLyrics => 'No tracks are missing lyrics.';

  @override
  String get libraryNoTracksAvailableToDownload =>
      'No tracks available to download';

  @override
  String get libraryNoTracksWithComposerMetadata =>
      'No tracks with Composer metadata in your library yet';

  @override
  String get libraryNoTracksWithYearMetadata =>
      'No tracks with Year metadata in your library yet';

  @override
  String get libraryNoUnreadableFiles => 'No Unreadable Files';

  @override
  String get libraryNoWritePermissionOrThe =>
      'No write permission, or the file is read-only or in use';

  @override
  String get libraryOnceTracksAndDuplicatesAre =>
      'Once tracks and duplicates are counted, missing artwork, lyrics and tags show up here.';

  @override
  String get libraryOpenFolder => 'Open folder';

  @override
  String get libraryOriginalArtworkRestored => 'Original artwork restored';

  @override
  String get libraryPermanentAndCannotBeUndone =>
      'Permanent and cannot be undone; uncheck to remove from library index only.';

  @override
  String get libraryPlayFolder => 'Play Folder';

  @override
  String get libraryPlaySongsInThisFolder => 'Play songs in this folder';

  @override
  String get libraryPlayThisCopy => 'Play this copy';

  @override
  String get libraryPlaybackAutoPicksByAvailability =>
      'Playback auto-picks by availability > locality > quality; tap Split if two different songs were merged.';

  @override
  String libraryPlaybackFailed(Object e) {
    return 'Playback failed: $e';
  }

  @override
  String get libraryPreferred => 'Preferred';

  @override
  String get libraryPreparingDownloads => 'Preparing Downloads';

  @override
  String get libraryPrevious => 'Previous';

  @override
  String get libraryPreviousPage => 'Previous page';

  @override
  String libraryQueuedTracksForDownload(Object accepted) {
    return 'Queued $accepted tracks for download';
  }

  @override
  String get libraryRate => 'Rate';

  @override
  String get libraryRecentlyAdded => 'Recently Added';

  @override
  String get libraryRecordingId => 'Recording ID';

  @override
  String get libraryRefresh => 'Refresh';

  @override
  String get libraryReleaseId => 'Release ID';

  @override
  String get libraryRemove => 'Remove';

  @override
  String get libraryRemoveArtwork => 'Remove Artwork';

  @override
  String libraryRemovedLowerQualityCopiesFrom(Object count) {
    return 'Removed $count lower-quality copies from library (files kept)';
  }

  @override
  String get libraryRestoreFromBackup => 'Restore from Backup';

  @override
  String get libraryRestoredFromBackup => 'Restored from Backup';

  @override
  String libraryRestoredFromBackup2(Object backupPath) {
    return 'Restored from backup: $backupPath';
  }

  @override
  String get libraryReturnToTheLibraryTo =>
      'Return to the library to choose another source.';

  @override
  String get libraryRevertToFileTags => 'Revert to File Tags';

  @override
  String get libraryRevertedToFileTags => 'Reverted to file tags';

  @override
  String librarySaveFailed(Object e) {
    return 'Save failed: $e';
  }

  @override
  String get librarySaveToLibraryOnly => 'Save to Library Only';

  @override
  String get librarySaveToLibraryOnlyChanges =>
      '\"Save to Library Only\" changes what Lekis shows without touching the file. Empty fields don’t overwrite the file’s values.';

  @override
  String librarySavedTagsForSongsTo(Object count) {
    return 'Saved tags for $count songs to library (files unchanged)';
  }

  @override
  String get librarySavedToLibraryFileUnchanged =>
      'Saved to library (file unchanged)';

  @override
  String get libraryScan => 'Scan';

  @override
  String libraryScanCompleteFilesCheckedUnreadable(
    Object checked,
    Object unreadable,
  ) {
    return 'Scan complete: $checked files checked, $unreadable unreadable';
  }

  @override
  String libraryScanFailed(Object error) {
    return 'Scan failed: $error';
  }

  @override
  String get libraryScanFiles => 'Scan Files';

  @override
  String get libraryScanForDamagedFiles => 'Scan for Damaged Files';

  @override
  String get librarySearchOnlineMusic => 'Search online music';

  @override
  String get librarySelectASourceToBrowse =>
      'Select a source to browse by folder';

  @override
  String get librarySelectAnAlbum => 'Select an album';

  @override
  String librarySelected(Object length) {
    return '$length selected';
  }

  @override
  String get librarySeparateMultipleArtistsWith =>
      'Separate multiple artists with \" / \"';

  @override
  String get librarySeparateMultipleGenresWith =>
      'Separate multiple genres with \";\"';

  @override
  String libraryShowAllSongs(Object length) {
    return 'Show all $length songs';
  }

  @override
  String get libraryShowLess => 'Show less';

  @override
  String get librarySomeWritesFailed => 'Some Writes Failed';

  @override
  String librarySongs(Object trackCount) {
    return '$trackCount songs';
  }

  @override
  String librarySongs2(Object length) {
    return '$length songs';
  }

  @override
  String get librarySongs3 => 'Songs';

  @override
  String librarySongs4(Object count) {
    return '$count songs';
  }

  @override
  String librarySongs5(Object count) {
    return '$count songs';
  }

  @override
  String librarySongsHere(Object trackCount) {
    return '$trackCount songs here';
  }

  @override
  String librarySongsSelectedEmptyFieldsStay(Object length) {
    return '$length songs selected · Empty fields stay unchanged';
  }

  @override
  String librarySort(Object current) {
    return 'Sort: $current';
  }

  @override
  String get librarySourcesQuality => 'Sources & Quality';

  @override
  String get librarySplit => 'Split';

  @override
  String get librarySplitIntoASeparateTrack => 'Split into a separate track';

  @override
  String get librarySplitIntoSeparateTrack => 'Split into separate track';

  @override
  String get libraryStandardGrid => 'Standard Grid';

  @override
  String libraryStars(Object star) {
    return '$star stars';
  }

  @override
  String librarySucceededFailed(Object success, Object failed) {
    return '$success succeeded, $failed failed.';
  }

  @override
  String get librarySupportsMp3FlacM4aAac =>
      'Supports MP3, FLAC, M4A/AAC and OGG/Opus. Remote sources and formats like WAV/APE can’t be written back.';

  @override
  String get librarySuspectedFakeLossless => 'Suspected Fake Lossless';

  @override
  String get librarySwitchLibrarySource => 'Switch library source';

  @override
  String get libraryTapTheHeartOnAny =>
      'Tap the heart on any song or in Now Playing';

  @override
  String get libraryTheLastScanFoundNo =>
      'The last scan found no damaged or unreadable files. Scan again if your files change.';

  @override
  String get libraryThisChangesTheAudioFile =>
      'This modifies the audio file itself, not just your library.\n\nOriginal tags are backed up beside the file as <filename>.lekis-tags-backup.json. Writes use a safe temporary-file swap and roll back automatically on failure.';

  @override
  String libraryThisQueuesTheLikedSongs(Object total) {
    return 'This queues the $total liked tracks for download, skipping tracks already on this device.';
  }

  @override
  String get libraryTrack => 'Track';

  @override
  String libraryTrack2(Object id, Object errorKind) {
    return 'Track #$id · $errorKind';
  }

  @override
  String libraryTrack3(Object error) {
    return 'Track: $error';
  }

  @override
  String get libraryTrackMustBeN1N9999 => 'Track must be 1–9999';

  @override
  String libraryTrackRestoredFromBackup(Object id) {
    return 'Track #$id · Restored from backup';
  }

  @override
  String get libraryTrackSources => 'Track Sources';

  @override
  String libraryTrackWritten(Object id) {
    return 'Track #$id · Written';
  }

  @override
  String libraryTracks(Object trackCount) {
    return '$trackCount tracks';
  }

  @override
  String libraryTracksInLibrary(Object tracks) {
    return '$tracks tracks in library';
  }

  @override
  String get libraryTryAgain => 'Try Again';

  @override
  String get libraryUndo => 'Undo';

  @override
  String get libraryUnknownTitle => 'Unknown Title';

  @override
  String get libraryUnlike => 'Unlike';

  @override
  String get libraryUnreachable => 'Unreachable';

  @override
  String get libraryUnreadableFiles => 'Unreadable Files';

  @override
  String libraryView(Object current) {
    return 'View: $current';
  }

  @override
  String libraryWillRemoveLowerQualityCopies(Object length, Object totalBytes) {
    return 'Will remove $length lower-quality copies (~$totalBytes):';
  }

  @override
  String get libraryWrite => 'Write';

  @override
  String get libraryWriteFailed => 'Write Failed';

  @override
  String get libraryWriteFailed2 => 'Write failed';

  @override
  String get libraryWriteToAudioFile => 'Write to Audio File?';

  @override
  String get libraryWriteToFile => 'Write to File';

  @override
  String get libraryWrittenToFile => 'Written to File';

  @override
  String libraryYear(Object error) {
    return 'Year: $error';
  }

  @override
  String get libraryYearMustBeN1000N9999 => 'Year must be 1000–9999';

  @override
  String get libraryYourLibraryIsEmpty => 'Your Library Is Empty';

  @override
  String librarytext(Object failed, Object detail) {
    return '$failed: $detail';
  }

  @override
  String miniPlayerMuteScrollToAdjust(Object volume) {
    return 'Mute · $volume% (scroll to adjust)';
  }

  @override
  String get miniPlayerRemoveFromLiked => 'Remove from Liked';

  @override
  String get miniPlayerShowPanoramicCover => 'Show panoramic cover';

  @override
  String get miniPlayerShowSquareCover => 'Show square cover';

  @override
  String get miniPlayerUnmuteScrollToAdjust => 'Unmute (scroll to adjust)';

  @override
  String get nowPlayingAiTranslateLyricsHoldFor =>
      'AI translate lyrics (hold for options)';

  @override
  String nowPlayingAiTranslationFailedConfigureIn(Object reason) {
    return 'AI translation failed (configure in Settings → Advanced → AI Lyrics Translation): $reason';
  }

  @override
  String get nowPlayingAlbumOptional => 'Album (optional)';

  @override
  String get nowPlayingAlsoApplyToTheEntire => 'Also apply to the entire album';

  @override
  String get nowPlayingApply => 'Apply';

  @override
  String get nowPlayingArtistOptional => 'Artist (optional)';

  @override
  String nowPlayingArtworkSearchFailed(Object e) {
    return 'Artwork search failed: $e';
  }

  @override
  String get nowPlayingBackToArtwork => 'Back to artwork';

  @override
  String get nowPlayingBackToCurrent => 'Back to current';

  @override
  String get nowPlayingBackToStandardPlayer => 'Back to standard player';

  @override
  String get nowPlayingBacking => 'Backing';

  @override
  String get nowPlayingChangeAudioSource => 'Change audio source';

  @override
  String nowPlayingChars(Object length) {
    return '$length chars';
  }

  @override
  String get nowPlayingChooseAnArtist => 'Choose an artist';

  @override
  String get nowPlayingChorus => 'Chorus';

  @override
  String nowPlayingCopyFailed(Object e) {
    return 'Copy failed: $e';
  }

  @override
  String get nowPlayingCopyLyrics => 'Copy Lyrics';

  @override
  String get nowPlayingCopyTrackInfo => 'Copy Track Info';

  @override
  String get nowPlayingCouldNotLoadLyricsVersions =>
      'Could not load lyrics versions. Please retry.';

  @override
  String get nowPlayingCouldNotSwitchLyricsPlease =>
      'Could not switch lyrics. Please retry.';

  @override
  String get nowPlayingCoverArt => 'Cover art';

  @override
  String get nowPlayingCoverWall => 'Cover Wall';

  @override
  String get nowPlayingCurrentCoverSet => 'Current cover set';

  @override
  String get nowPlayingEditArtwork => 'Edit Artwork';

  @override
  String get nowPlayingEditLyrics => 'Edit Lyrics';

  @override
  String get nowPlayingEmbedded => 'Embedded';

  @override
  String get nowPlayingExclusiveModeBypassesTheSystem =>
      'Exclusive mode: bypasses the system mixer';

  @override
  String get nowPlayingExistingVersions => 'Existing versions';

  @override
  String nowPlayingFailedToAdjustLyricsOffset(Object e) {
    return 'Failed to adjust lyrics offset: $e';
  }

  @override
  String nowPlayingFailedToCopyLyrics(Object e) {
    return 'Failed to copy lyrics: $e';
  }

  @override
  String get nowPlayingFailedToLoadCoverWall => 'Failed to load cover wall';

  @override
  String nowPlayingFailedToOpenArtist(Object error) {
    return 'Failed to open artist: $error';
  }

  @override
  String get nowPlayingFetchEditArtwork => 'Fetch & Edit Artwork';

  @override
  String get nowPlayingFindLyricsVersions => 'Find lyrics versions';

  @override
  String get nowPlayingFormat => 'Format';

  @override
  String get nowPlayingGlobalOffset => 'Global offset';

  @override
  String get nowPlayingHideAiTranslationHoldFor =>
      'Hide AI translation (hold for menu)';

  @override
  String get nowPlayingHideCoverWall => 'Hide Cover Wall';

  @override
  String get nowPlayingImageUrl => 'Image URL';

  @override
  String get nowPlayingLyricsAreNotSyncedWith =>
      'Lyrics are not synced with playback';

  @override
  String get nowPlayingLyricsContent => 'Lyrics content';

  @override
  String get nowPlayingLyricsContentCannotBeEmpty =>
      'Lyrics content cannot be empty';

  @override
  String get nowPlayingLyricsCopied => 'Lyrics copied';

  @override
  String get nowPlayingLyricsLookupFailedCheckYour =>
      'Lyrics lookup failed. Check your connection and retry.';

  @override
  String get nowPlayingLyricsN0N5sEarlier => 'Lyrics 0.5s earlier';

  @override
  String get nowPlayingLyricsN0N5sLater => 'Lyrics 0.5s later';

  @override
  String nowPlayingLyricsOffset(Object label) {
    return 'Lyrics offset $label';
  }

  @override
  String get nowPlayingLyricsPreview => 'Lyrics preview';

  @override
  String get nowPlayingLyricsSourceIsBusyPlease =>
      'Lyrics source is busy. Please retry later.';

  @override
  String get nowPlayingLyricsVersionsRefreshedYourCurrent =>
      'Lyrics versions refreshed. Your current selection is preserved.';

  @override
  String get nowPlayingLyricsWillAppearOncePlayback =>
      'Lyrics will appear once playback starts';

  @override
  String get nowPlayingManual => 'Manual';

  @override
  String get nowPlayingMoreActions => 'More actions';

  @override
  String get nowPlayingN00N01N00FirstLine =>
      '[00:01.00]First line\n[00:05.00]Second line';

  @override
  String get nowPlayingNetease => 'NetEase';

  @override
  String nowPlayingNext(Object text) {
    return 'Next · $text';
  }

  @override
  String get nowPlayingNext2 => 'Next';

  @override
  String get nowPlayingNoAlbumsInLibraryYet => 'No albums in library yet';

  @override
  String get nowPlayingNoAutomaticMatchSelectA =>
      'No automatic match. Select a candidate below if available.';

  @override
  String get nowPlayingNoCoverYet => 'No cover yet';

  @override
  String get nowPlayingNoEnabledSourcePlugins => 'No enabled source plugins';

  @override
  String get nowPlayingNoLyricsForThisTrack => 'No lyrics for this track';

  @override
  String get nowPlayingNoLyricsSelectedCheckAvailable =>
      'No lyrics selected. Check available versions or search again.';

  @override
  String get nowPlayingNoMatchingCoversFoundTry =>
      'No matching covers found. Try adjusting keywords or upload a local image.';

  @override
  String get nowPlayingNoMatchingVersions => 'No matching versions';

  @override
  String get nowPlayingNoPlayableMatches => 'No playable matches';

  @override
  String get nowPlayingNowPlaying => 'Now Playing';

  @override
  String get nowPlayingOnline => 'Online';

  @override
  String get nowPlayingPasteImageUrl => 'Paste image URL';

  @override
  String get nowPlayingPasteLrcEnhancedLrcTtml =>
      'Paste LRC / Enhanced LRC / TTML, or write plain text. Takes effect immediately as the \"manual\" version.';

  @override
  String get nowPlayingPlainText => 'Plain text';

  @override
  String nowPlayingPlayAlbum(Object title) {
    return 'Play album $title';
  }

  @override
  String get nowPlayingPositiveValuesMakeLyricsAppear =>
      'Positive values make lyrics appear earlier, matching LRC [offset:].';

  @override
  String get nowPlayingPreview => 'Preview';

  @override
  String get nowPlayingPreviewArtwork => 'Preview Artwork';

  @override
  String get nowPlayingPreviewLyrics => 'Preview lyrics';

  @override
  String get nowPlayingPreviewing => 'Previewing';

  @override
  String get nowPlayingPrevious => 'Previous';

  @override
  String nowPlayingQueue(Object queueLength) {
    return 'Queue ($queueLength)';
  }

  @override
  String nowPlayingRateStars(Object rating) {
    return 'Rate ($rating stars)';
  }

  @override
  String nowPlayingRatingStars(Object rating) {
    return 'Rating: $rating stars';
  }

  @override
  String get nowPlayingReTranslate => 'Re-translate';

  @override
  String get nowPlayingRememberSource => 'Remember source';

  @override
  String get nowPlayingResetLyricsOffset => 'Reset lyrics offset';

  @override
  String get nowPlayingRetryLookup => 'Retry lookup';

  @override
  String get nowPlayingSavedSource => 'Saved source';

  @override
  String get nowPlayingSearchByTitleAndArtist => 'Search by title and artist';

  @override
  String get nowPlayingSearchFailedRetry => 'Search failed. Retry';

  @override
  String get nowPlayingSearchOnlineCovers => 'Search Online Covers';

  @override
  String get nowPlayingSearchOnlineCoversUploadA =>
      'Search online covers, upload a local image, or paste an image URL. Saved locally without modifying audio files.';

  @override
  String get nowPlayingSearchVersions => 'Search versions';

  @override
  String get nowPlayingSearchingForLyrics => 'Searching for lyrics…';

  @override
  String get nowPlayingShowAiTranslationHoldFor =>
      'Show AI translation (hold for menu)';

  @override
  String get nowPlayingSidecar => 'Local File';

  @override
  String get nowPlayingSomethingWentWrongWhileFetching =>
      'Something went wrong while fetching lyrics';

  @override
  String get nowPlayingSongTitle => 'Song title';

  @override
  String nowPlayingSpeedABLoopChapters(Object speedTag) {
    return 'Speed ($speedTag×), A-B Loop & Chapters';
  }

  @override
  String get nowPlayingSpeedABLoopChapters2 => 'Speed, A-B Loop & Chapters';

  @override
  String get nowPlayingSpeedPlaybackToolsTapTo =>
      'Speed & playback tools (tap to adjust speed, skip silence, or view chapters)';

  @override
  String get nowPlayingTapToPlayOrPause =>
      'Tap to play or pause, swipe left or right to skip, long press to open queue';

  @override
  String get nowPlayingThisLyricsVersionCannotBe =>
      'This lyrics version cannot be previewed.';

  @override
  String get nowPlayingTitle => 'Title';

  @override
  String get nowPlayingTitleOrArtist => 'Title or artist';

  @override
  String get nowPlayingTrackDial => 'Track dial';

  @override
  String get nowPlayingTrackInfoCopied => 'Track info copied';

  @override
  String nowPlayingTrackSource(Object quality) {
    return 'Track source: $quality';
  }

  @override
  String nowPlayingTranslatedCached(Object model) {
    return 'Translated ($model, cached)';
  }

  @override
  String get nowPlayingTranslationSettings => 'Translation Settings…';

  @override
  String get nowPlayingUploadImage => 'Upload Image';

  @override
  String get nowPlayingUseDefault => 'Use default';

  @override
  String get nowPlayingUseThisCover => 'Use This Cover';

  @override
  String nowPlayingViewAlbum(Object album) {
    return 'View album $album';
  }

  @override
  String nowPlayingViewArtist(Object artistNames) {
    return 'View artist $artistNames';
  }

  @override
  String get nowPlayingViewSources => 'View Sources';

  @override
  String get nowPlayingWordByWord => 'Word-by-word';

  @override
  String get playerAddToQueue => 'Add to Queue';

  @override
  String get playerAfterCurrent => 'After Current';

  @override
  String get playerCheckingQueue => 'Checking Queue';

  @override
  String get playerClearFilter => 'Clear filter';

  @override
  String get playerClearQueue => 'Clear Queue';

  @override
  String get playerClearTheQueue => 'Clear the queue?';

  @override
  String get playerClearUpcoming => 'Clear Upcoming';

  @override
  String get playerClearUpcomingTracks => 'Clear upcoming tracks?';

  @override
  String playerClearedWithFailures(Object failed) {
    return 'Cleared with $failed failures';
  }

  @override
  String get playerCloseQueue => 'Close queue';

  @override
  String playerCopiedFirstOfTracks(Object limit, Object length) {
    return 'Copied first $limit of $length tracks';
  }

  @override
  String playerCopiedQueueTracks(Object length) {
    return 'Copied $length queue tracks';
  }

  @override
  String get playerCopyQueue => 'Copy Queue';

  @override
  String get playerCouldNotOpenTheVideo =>
      'Could not open the video. Please try again.';

  @override
  String get playerCouldntAddToQueue => 'Couldn’t add to queue';

  @override
  String playerCustom(Object displayLabel) {
    return 'Custom ($displayLabel)…';
  }

  @override
  String get playerCustomDuration => 'Custom duration…';

  @override
  String get playerCustomSleepTimer => 'Custom Sleep Timer';

  @override
  String get playerDeleted => '(Deleted)';

  @override
  String get playerDisableExclusiveMode => 'Disable exclusive mode';

  @override
  String get playerDragToReorder => 'Drag to reorder';

  @override
  String get playerDurationMinutesN1N480 => 'Duration (minutes, 1–480)';

  @override
  String get playerEnableExclusiveMode => 'Enable exclusive mode';

  @override
  String get playerEnableSmartShuffle => 'Enable smart shuffle';

  @override
  String get playerEndOfTrack => 'End of Track';

  @override
  String get playerExtendN15Min => 'Extend 15 min';

  @override
  String get playerExtendN5Min => 'Extend 5 min';

  @override
  String playerFailedToCheckQueue(Object e) {
    return 'Failed to check queue: $e';
  }

  @override
  String playerFailedToClearQueue(Object e) {
    return 'Failed to clear queue: $e';
  }

  @override
  String playerFailedToCopyQueue(Object e) {
    return 'Failed to copy queue: $e';
  }

  @override
  String get playerFailedToLoadQueue => 'Failed to load queue';

  @override
  String get playerFailedToLoadQueueRetry => 'Failed to load queue. Retry';

  @override
  String playerFailedToOpenAlbum(Object e) {
    return 'Failed to open album: $e';
  }

  @override
  String playerFailedToOpenArtist(Object e) {
    return 'Failed to open artist: $e';
  }

  @override
  String playerFailedToReadQueue(Object error) {
    return 'Failed to read queue: $error';
  }

  @override
  String playerFailedToSavePlaylist(Object e) {
    return 'Failed to save playlist: $e';
  }

  @override
  String playerFailedToShuffleQueue(Object e) {
    return 'Failed to shuffle queue: $e';
  }

  @override
  String get playerFailedToSwitchOutputDevice =>
      'Failed to switch output device';

  @override
  String get playerFailedToSwitchOutputMode => 'Failed to switch output mode';

  @override
  String get playerFilterQueue => 'Filter queue';

  @override
  String get playerFindInQueue => 'Find in Queue';

  @override
  String get playerForwardN30Seconds => 'Forward 30 seconds';

  @override
  String get playerFullscreenStageF11 => 'Fullscreen Stage (F11)';

  @override
  String get playerJumpToNowPlaying => 'Jump to Now Playing';

  @override
  String playerM(Object minutes) {
    return '${minutes}m';
  }

  @override
  String playerMin(Object mins) {
    return '$mins min';
  }

  @override
  String get playerMin2 => 'min';

  @override
  String playerMin3(Object m) {
    return '$m min';
  }

  @override
  String get playerMiniPlayerTapToOpen =>
      'Mini player, tap to open Now Playing, swipe left or right to skip';

  @override
  String get playerMoveDown => 'Move down';

  @override
  String get playerMoveToBottom => 'Move to bottom';

  @override
  String get playerMoveToNext => 'Move to Next';

  @override
  String get playerMoveToTop => 'Move to top';

  @override
  String get playerMoveUp => 'Move up';

  @override
  String get playerN15Min => '15 min';

  @override
  String get playerN30Min => '30 min';

  @override
  String get playerN60Min => '60 min';

  @override
  String get playerN90Min => '90 min';

  @override
  String get playerNoDuplicateQueueTracks => 'No duplicate queue tracks';

  @override
  String get playerNoMatchingTracks => 'No matching tracks';

  @override
  String get playerNoTracksCouldBeSaved => 'No tracks could be saved';

  @override
  String get playerNoUpcomingTracks => 'No upcoming tracks';

  @override
  String get playerNoVideoForThisTrack => 'No video for this track';

  @override
  String get playerNotEnoughUpcomingTracks => 'Not enough upcoming tracks';

  @override
  String get playerOpenInBrowser => 'Open in browser';

  @override
  String get playerOpenNowPlaying => 'Open Now Playing';

  @override
  String get playerOpenVideoInBrowser => 'Open video in browser';

  @override
  String get playerPlayNext => 'Play Next';

  @override
  String get playerPlaybackProgress => 'Playback progress';

  @override
  String get playerQueueActions => 'Queue actions';

  @override
  String get playerQueueChangedSelectTheTrack =>
      'Queue changed. Select the track again.';

  @override
  String get playerQueueInfo => 'Queue Info';

  @override
  String get playerQueueIsEmpty => 'Queue is empty';

  @override
  String get playerRandomShuffleTapToTurn => 'Random shuffle (tap to turn off)';

  @override
  String get playerRemoveDuplicateTracks => 'Remove duplicate tracks?';

  @override
  String get playerRemoveFromQueue => 'Remove from Queue';

  @override
  String playerRemovedDuplicateEntries(Object removed) {
    return 'Removed $removed duplicate entries';
  }

  @override
  String playerRemovedFailed(Object removed, Object failed) {
    return 'Removed $removed; $failed failed';
  }

  @override
  String get playerRepeatAll => 'Repeat all';

  @override
  String get playerRepeatAllTapForRepeat => 'Repeat all (tap for repeat one)';

  @override
  String get playerRepeatOneTapToTurn => 'Repeat one (tap to turn off)';

  @override
  String get playerReplayN10Seconds => 'Replay 10 seconds';

  @override
  String playerSavedTracksTo(Object saved, Object name) {
    return 'Saved $saved tracks to \"$name\"';
  }

  @override
  String playerSavedTracksToFailed(Object saved, Object name, Object failed) {
    return 'Saved $saved tracks to \"$name\"; $failed failed';
  }

  @override
  String get playerShuffle => 'Shuffle';

  @override
  String get playerShuffleUpcoming => 'Shuffle Upcoming';

  @override
  String get playerShuffleUpcomingTracks => 'Shuffle upcoming tracks?';

  @override
  String playerShuffledTracks(Object count) {
    return 'Shuffled $count tracks';
  }

  @override
  String playerShuffledWithFailures(Object failed) {
    return 'Shuffled with $failed failures';
  }

  @override
  String playerSleepTimer(Object displayLabel) {
    return 'Sleep timer: $displayLabel';
  }

  @override
  String get playerSleepTimer2 => 'Sleep timer';

  @override
  String playerSleepTimerAboutMinLeft(Object displayLabel, Object minutes) {
    return 'Sleep timer: $displayLabel (about $minutes min left)';
  }

  @override
  String get playerSmartShuffleTapForRandom => 'Smart shuffle (tap for random)';

  @override
  String get playerStart => 'Start';

  @override
  String get playerSystemDefault => 'System default';

  @override
  String get playerTheInAppPlayerIs =>
      'The in-app player is unavailable; opened in your browser';

  @override
  String get playerTheQueueAndCurrentPlayback =>
      'The queue and current playback will stop.';

  @override
  String playerThisRandomlyReordersTheTracks(Object count) {
    return 'This randomly reorders the $count tracks after the current one; playback keeps going.';
  }

  @override
  String playerThisRemovesDuplicateEntriesKeeping(Object length) {
    return 'This removes $length duplicate entries, keeping the first occurrence of each track; the currently playing track is never removed.';
  }

  @override
  String playerThisRemovesTheTracksAfter(Object count) {
    return 'This removes the $count tracks after the current one; playback keeps going.';
  }

  @override
  String get playerThisTrackHasNoAlbum => 'This track has no album';

  @override
  String get playerTotalTime => 'Total Time';

  @override
  String get playerTotalTracks => 'Total Tracks';

  @override
  String playerTracks(Object total) {
    return '$total tracks';
  }

  @override
  String playerTracks2(Object upcoming, Object upcomingMs) {
    return '$upcoming tracks · $upcomingMs';
  }

  @override
  String playerTracks3(Object length) {
    return '$length tracks';
  }

  @override
  String get playerUpcomingTracksCleared => 'Upcoming tracks cleared';

  @override
  String get playerVideoOpenedInTheApp => 'Video opened in the app';

  @override
  String playerVolume(Object v) {
    return 'Volume $v%';
  }

  @override
  String get playerWatchVideo => 'Watch video';

  @override
  String get playlistAutoDetect => 'Auto detect';

  @override
  String get playlistBetween => 'Between';

  @override
  String get playlistBitDepth => 'Bit Depth';

  @override
  String get playlistBitrateKbps => 'Bitrate (kbps)';

  @override
  String get playlistChooseAFileOrPaste =>
      'Choose a file or paste exported content first';

  @override
  String get playlistChooseFile2 => 'Choose file';

  @override
  String get playlistCodec => 'Codec';

  @override
  String get playlistContains => 'Contains';

  @override
  String playlistCouldntLoadRules(Object e) {
    return 'Couldn\'t load rules: $e';
  }

  @override
  String playlistCouldntReadFile(Object e) {
    return 'Couldn\'t read file: $e';
  }

  @override
  String get playlistDateAdded => 'Date Added';

  @override
  String playlistDeselectListedEntries(Object visibleCount) {
    return 'Deselect $visibleCount listed entries';
  }

  @override
  String get playlistDoesNotContain => 'Does Not Contain';

  @override
  String get playlistDurationMs => 'Duration (ms)';

  @override
  String get playlistEditFullPlaylist => 'Edit full playlist';

  @override
  String get playlistEquals => 'Equals';

  @override
  String get playlistExportFormat2 => 'Export format';

  @override
  String playlistFailedToReadFile(Object e) {
    return 'Failed to read file: $e';
  }

  @override
  String get playlistFallbackPlaylistNameForCsv =>
      'Fallback playlist name (for CSV or untitled)';

  @override
  String get playlistFolderActions => 'Folder actions';

  @override
  String get playlistGreaterOrEqual => 'Greater or Equal';

  @override
  String get playlistGreaterThan => 'Greater Than';

  @override
  String get playlistImportComplete => 'Playlist import complete';

  @override
  String get playlistImportItunesSpotify => 'Import iTunes / Spotify';

  @override
  String get playlistImportItunesSpotifyPlaylists =>
      'Import iTunes / Spotify playlists';

  @override
  String playlistImportedPlaylistSMatchedTracks(
    Object length,
    Object totalMatched,
    Object totalTracks,
    Object overallRate,
  ) {
    return 'Imported $length playlist(s): matched $totalMatched / $totalTracks tracks ($overallRate%).';
  }

  @override
  String get playlistIn => 'In';

  @override
  String get playlistLastPlayed => 'Last Played';

  @override
  String get playlistLessOrEqual => 'Less or Equal';

  @override
  String get playlistLessThan => 'Less Than';

  @override
  String get playlistLoved => 'Liked';

  @override
  String get playlistMatchImport => 'Match & import';

  @override
  String get playlistMatchesTracksAgainstYourLibrary =>
      'Matches tracks against your library by title, artist, album, and duration. Supports iTunes XML, Spotify JSON, and Exportify CSV.';

  @override
  String get playlistMatching => 'Matching…';

  @override
  String playlistMergedFailed(Object added, Object failed) {
    return 'Merged $added; $failed failed';
  }

  @override
  String playlistMergedTracks(Object added) {
    return 'Merged $added tracks';
  }

  @override
  String get playlistMoveToFolder => 'Move to folder';

  @override
  String get playlistNewFolder => 'New folder';

  @override
  String get playlistNewPlaylistFolder => 'New playlist folder';

  @override
  String get playlistNoPlaylistsInThisFolder => 'No playlists in this folder';

  @override
  String get playlistNotEquals => 'Not Equals';

  @override
  String get playlistNotIn => 'Not In';

  @override
  String get playlistOnlineCollections => 'Online collections';

  @override
  String get playlistOpenFirstPlaylist => 'Open first playlist';

  @override
  String get playlistPasteClipboard => 'Paste clipboard';

  @override
  String get playlistPickAXmlJsonCsv =>
      'Pick a .xml / .json / .csv file or paste text here…';

  @override
  String get playlistPickItunesSpotifyExportFile =>
      'Pick iTunes / Spotify export file';

  @override
  String get playlistPlayCount => 'Play Count';

  @override
  String get playlistQualityScore => 'Quality Score';

  @override
  String get playlistRating => 'Rating';

  @override
  String playlistRemovedEntries(Object removed) {
    return 'Removed $removed entries';
  }

  @override
  String playlistRemovedMissingEntries(Object removed) {
    return 'Removed $removed missing entries';
  }

  @override
  String get playlistRenameFolder => 'Rename folder';

  @override
  String get playlistRootNoFolder => 'Root (no folder)';

  @override
  String get playlistSampleRateHz => 'Sample Rate (Hz)';

  @override
  String playlistSavedTracksTo(Object saved, Object name) {
    return 'Saved $saved tracks to \"$name\"';
  }

  @override
  String playlistSavedTracksToFailed(Object saved, Object name, Object failed) {
    return 'Saved $saved tracks to \"$name\"; $failed failed';
  }

  @override
  String playlistSelectAllListedEntries(Object visibleCount) {
    return 'Select all $visibleCount listed entries';
  }

  @override
  String playlistSelected(Object count) {
    return '$count selected';
  }

  @override
  String playlistUnmatched(Object length) {
    return 'Unmatched ($length):';
  }

  @override
  String get pluginAllInstalledPluginsAreUp =>
      'All installed plugins are up to date.';

  @override
  String get pluginAllowAndroidExtension => 'Allow Android extension';

  @override
  String pluginAllowRunning(Object program) {
    return 'Allow running $program';
  }

  @override
  String get pluginAndroidNativeExtension => 'Android native extension';

  @override
  String get pluginBack => 'Back';

  @override
  String get pluginBrowseSource => 'Browse Source';

  @override
  String get pluginBrowseSourceCatalogs => 'Browse source catalogs';

  @override
  String pluginCheckFailed(Object error) {
    return 'Check failed: $error';
  }

  @override
  String get pluginCheckPluginUpdates => 'Check Plugin Updates';

  @override
  String get pluginCheckingCatalogVersions => 'Checking catalog versions…';

  @override
  String get pluginClipboardIsEmpty => 'Clipboard is empty';

  @override
  String get pluginConfirmImport => 'Confirm Import';

  @override
  String get pluginCopiedLekisRuleShareCode =>
      'Copied lekis://rule/ share code';

  @override
  String get pluginCopiedRuleJson => 'Copied rule JSON';

  @override
  String get pluginCopyRuleJson => 'Copy Rule JSON';

  @override
  String get pluginCopyShareCode => 'Copy Share Code';

  @override
  String get pluginCreateDeclarativeRule => 'Create Declarative Rule';

  @override
  String get pluginDeclarativeRule => 'Declarative Rule';

  @override
  String get pluginDeclarativeRulesRunZeroArbitrary =>
      'Declarative rules run zero arbitrary code and are strictly restricted to the HTTPS domains listed below.';

  @override
  String get pluginDesktopOnlyInstallTheProgram =>
      'Desktop only. Install the program first. It can access local files and the network.';

  @override
  String get pluginEd25519Signed => 'Ed25519 Signed';

  @override
  String get pluginEditRule => 'Edit Rule';

  @override
  String get pluginEnableAMusicSourceIn =>
      'Enable a music source in plugin settings to browse here.';

  @override
  String get pluginEnterASongOrArtist => 'Enter a song or artist to test…';

  @override
  String get pluginFormatJson => 'Format JSON';

  @override
  String get pluginImportCommunityRule => 'Import Community Rule';

  @override
  String get pluginInstalledImportWillOverwrite =>
      'Installed — import will overwrite';

  @override
  String get pluginInvalidSignature => 'Invalid Signature';

  @override
  String get pluginLoadMore => 'Load more';

  @override
  String get pluginMetadata => 'Metadata';

  @override
  String get pluginMygoCompatibilitySearchPublicCollections =>
      'MyGO compatibility: search, public collections and direct audio. Web sign-in, remote playback and background transcoding are unavailable.';

  @override
  String get pluginNativeCodeHasTheSame =>
      'Native code has the same permissions as the app, including app data and network access, without plugin domain restrictions. Only allow plugins you trust. Turning this off blocks future calls; running code may continue.';

  @override
  String get pluginNoCodeTheme => 'No Code (Theme)';

  @override
  String get pluginNoMusicHereYet => 'No music here yet';

  @override
  String get pluginNoTracksMatched => 'No tracks matched.';

  @override
  String get pluginOpenACollectionFromA =>
      'Open a collection from a source to subscribe.';

  @override
  String get pluginOrEnterATrackId =>
      'Or enter a track ID to test stream directly…';

  @override
  String get pluginPasteFromClipboard => 'Paste from Clipboard';

  @override
  String get pluginPasteJsonLekisRuleShare =>
      'Paste JSON, lekis://rule/ share code, or pick a .json file';

  @override
  String pluginPasteThePublisherN32Byte(Object name) {
    return 'Paste the publisher 32-byte Ed25519 public key (Base64) to verify $name.';
  }

  @override
  String get pluginPickJsonFile => 'Pick .json File';

  @override
  String get pluginPlaylistImporter => 'Playlist Importer';

  @override
  String get pluginPreviewPermissions => 'Preview Permissions';

  @override
  String get pluginRecheck => 'Recheck';

  @override
  String get pluginRefreshCollection => 'Refresh collection';

  @override
  String pluginResultsTracksMs(Object length, Object latencyMs) {
    return 'Results: $length tracks ($latencyMs ms)';
  }

  @override
  String get pluginRetryLoadingProcessPermission =>
      'Retry loading process permission';

  @override
  String get pluginRule => 'Rule';

  @override
  String get pluginRuleDraft => 'Rule Draft';

  @override
  String get pluginRuleJsonLekisRuleShare =>
      'Rule JSON / lekis://rule/... share code / HTTPS .json URL';

  @override
  String get pluginRunSearchTest => 'Run Search Test';

  @override
  String get pluginRunsReadOnlySearchAnd =>
      'Runs read-only search and stream permission validation without writing to your library.';

  @override
  String get pluginScrobbler => 'Scrobbler';

  @override
  String get pluginSearchTestFailed => 'Search Test Failed';

  @override
  String get pluginSignatureDidNotMatchUnsigned =>
      'Signature did not match (unsigned or wrong key).';

  @override
  String get pluginSignatureValidForThisPublic =>
      'Signature valid for this public key.';

  @override
  String get pluginSignedUnverifiedKey => 'Signed (Unverified Key)';

  @override
  String get pluginSource => 'Source';

  @override
  String get pluginSourceDisabledOrRemoved => 'Source disabled or removed';

  @override
  String get pluginStreamResolutionFailed => 'Stream Resolution Failed';

  @override
  String get pluginStreamUrlVerified => 'Stream URL Verified';

  @override
  String get pluginSubscriptions => 'Subscriptions';

  @override
  String get pluginSupportsHttpsCatalogJsonIndex =>
      'Supports HTTPS catalog.json / index.json, or GitHub shorthand owner/repo';

  @override
  String get pluginTestRule => 'Test Rule';

  @override
  String get pluginTestSource => 'Test Source';

  @override
  String get pluginTestStream => 'Test Stream';

  @override
  String get pluginUnsigned => 'Unsigned';

  @override
  String get pluginUpdate => 'Update';

  @override
  String get pluginUpdateUrlMustBeHttps => 'Update URL must be HTTPS';

  @override
  String get pluginValidateSave => 'Validate & Save';

  @override
  String pluginVerificationFailed(Object e) {
    return 'Verification failed: $e';
  }

  @override
  String get pluginVerify => 'Verify';

  @override
  String get pluginVerifyEd25519Signature => 'Verify Ed25519 Signature';

  @override
  String get pluginVideo => 'Video';

  @override
  String get pluginVisualizer => 'Visualizer';

  @override
  String podcastDaysAgo(Object days) {
    return '$days days ago';
  }

  @override
  String get podcastDownloadRemoveOffline => 'Download / Remove offline';

  @override
  String get podcastDownloadingEpisode => 'Downloading episode…';

  @override
  String podcastEpisodeDownloadFailed(Object e) {
    return 'Episode download failed: $e';
  }

  @override
  String get podcastEpisodeDownloadedForOfflinePlay =>
      'Episode downloaded for offline play';

  @override
  String podcastH(Object hours) {
    return '${hours}h';
  }

  @override
  String podcastHM(Object hours, Object minutes) {
    return '${hours}h ${minutes}m';
  }

  @override
  String podcastLeft(Object position) {
    return '$position left';
  }

  @override
  String podcastM(Object minutes) {
    return '${minutes}m';
  }

  @override
  String get podcastOfflineEpisodeRemoved => 'Offline episode removed';

  @override
  String podcastPlayed2(Object position) {
    return 'Played $position';
  }

  @override
  String podcastS(Object seconds) {
    return '${seconds}s';
  }

  @override
  String get podcastToday => 'Today';

  @override
  String get podcastYesterday => 'Yesterday';

  @override
  String get radioChina => 'China';

  @override
  String get radioChinese => 'Chinese';

  @override
  String get radioClearFilters => 'Clear Filters';

  @override
  String get radioDeleteCustomStation => 'Delete custom station';

  @override
  String get radioEnglish => 'English';

  @override
  String get radioFrench => 'French';

  @override
  String get radioGerman => 'German';

  @override
  String get radioItalian => 'Italian';

  @override
  String get radioJapanese => 'Japanese';

  @override
  String get radioKorean => 'Korean';

  @override
  String get radioOnlyHttpAndHttpsAre =>
      'Only http:// and https:// are supported; no credentials are saved.';

  @override
  String get radioPortuguese => 'Portuguese';

  @override
  String get radioRemoveFromFavorites => 'Remove from favorites';

  @override
  String get radioRussian => 'Russian';

  @override
  String get radioSpanish => 'Spanish';

  @override
  String get radioSupportsASingleHttpHttps =>
      'Supports a single http/https stream URL or pasting an M3U / PLS playlist.';

  @override
  String get searchAlbumCatalogue => 'Album catalogue';

  @override
  String get searchAlbums => 'Search albums';

  @override
  String get searchArtist => 'Artist';

  @override
  String get searchBrowseSource => 'Browse source';

  @override
  String get searchClearAll => 'Clear all';

  @override
  String get searchCouldNotOpenLink => 'Could not open link';

  @override
  String get searchCouldNotRemoveTheCredential =>
      'Could not remove the credential';

  @override
  String get searchCouldNotSaveTheCredential => 'Could not save the credential';

  @override
  String get searchEnterASongArtistOr => 'Enter a song, artist, or song URL.';

  @override
  String get searchEnterAnAlbumArtistAnd =>
      'Enter an album, artist, and two-letter market code';

  @override
  String get searchFailedCheckTheToken =>
      'Search failed. Check the token, market, or connection; expired tokens must be replaced.';

  @override
  String searchFor(Object name, Object query) {
    return 'Search $name for “$query”';
  }

  @override
  String get searchIn => 'Search in';

  @override
  String get searchMarketEGSg => 'Market (e.g. SG)';

  @override
  String get searchNoAlbumsFound => 'No albums found';

  @override
  String searchNoResultsFor(Object query) {
    return 'No results for \"$query\"';
  }

  @override
  String get searchOnThisDeviceTheToken =>
      'On this device the token is kept only in memory until this page closes.';

  @override
  String get searchOnlineAlbumCatalogue => 'Online album catalogue';

  @override
  String get searchRecentSearches => 'Recent searches';

  @override
  String searchRemove(Object query) {
    return 'Remove \"$query\"';
  }

  @override
  String get searchRemoveToken => 'Remove token';

  @override
  String get searchReplaceToken => 'Replace token';

  @override
  String get searchSaveSecurely => 'Save securely';

  @override
  String get searchShowMoreResults => 'Show more results';

  @override
  String searchShowingFirstResults(Object searchMaxLimit) {
    return 'Showing first $searchMaxLimit results';
  }

  @override
  String get searchShuffleAll => 'Shuffle all';

  @override
  String get searchSongs => 'Search songs';

  @override
  String get searchSongsAlbumsArtists => 'Songs, albums, artists';

  @override
  String get searchSourceUnavailable => 'Source unavailable';

  @override
  String get searchTryAnotherKeywordOrCheck =>
      'Try another keyword or check spelling.';

  @override
  String get searchUseForThisSession => 'Use for this session';

  @override
  String get searchYouCanAlsoSearchChinese =>
      'You can also search Chinese names using pinyin.';

  @override
  String get searchYourLibrary => 'Search Your Library';

  @override
  String get settingsAPresetWithThisName =>
      'A preset with this name already exists.';

  @override
  String get settingsAddApi => 'Add API';

  @override
  String get settingsAddCustomApiSource => 'Add Custom API Source';

  @override
  String get settingsAdvertiseThisDeviceAsA =>
      'Advertise this device as a LAN DLNA MediaRenderer speaker';

  @override
  String get settingsAiLyricsTranslation => 'AI Lyrics Translation';

  @override
  String get settingsAmber => 'Amber';

  @override
  String get settingsAndroidCannotExecuteExternalLlama =>
      'Android cannot run external local runtimes; use LAN Ollama or an OpenAI-compatible API';

  @override
  String get settingsApiBaseUrl => 'API Base URL';

  @override
  String get settingsApiKeyCleared => 'API key cleared';

  @override
  String get settingsApiKeyNeeded => 'API Key Needed';

  @override
  String get settingsApiKeySaved => 'API key saved';

  @override
  String get settingsApiKeyToken => 'API Key / Token';

  @override
  String get settingsAppendUnplayedLibraryTracksWhen =>
      'Append unplayed library tracks when queue finishes';

  @override
  String get settingsArtworkApi => 'Artwork API';

  @override
  String get settingsArtworkProvidersHigherPriorityRuns =>
      'Artwork Providers (Higher Priority Runs First)';

  @override
  String get settingsArtworkSources => 'Artwork Sources';

  @override
  String get settingsAssociateMp3FlacM4aWav =>
      'Associate MP3, FLAC, M4A, WAV, OGG, OPUS & DSF files to open directly in Lekis Music';

  @override
  String get settingsAuthentication => 'Authentication';

  @override
  String get settingsAutoContinueRadio => 'Auto-continue radio';

  @override
  String get settingsAutoDeletePlayedPodcasts => 'Auto-delete played podcasts';

  @override
  String get settingsAutoDetectModelsDirApp =>
      'Auto-detect (models dir / app dir / PATH)';

  @override
  String get settingsAutoPlayOnStartup => 'Auto-play on startup';

  @override
  String get settingsAutoScanLocalMusicOn => 'Auto-Scan Local Music on Startup';

  @override
  String get settingsAutomaticallyDiscoverStandardLocalMusic =>
      'Automatically discover standard local music folders and refresh tracks on launch';

  @override
  String get settingsAutomaticallyResumePlaybackAfterRestoring =>
      'Automatically resume playback after restoring the last queue on launch';

  @override
  String settingsBackupRestoreFailed(Object e) {
    return 'Backup restore failed: $e';
  }

  @override
  String get settingsBatchExportAllPlaylistsM3u8 =>
      'Batch Export All Playlists (.m3u8)';

  @override
  String settingsBatchPlaylistExportFailed(Object e) {
    return 'Batch playlist export failed: $e';
  }

  @override
  String get settingsBilingualOutput => 'Bilingual Output';

  @override
  String settingsCachedTranslationsAvailableOffline(Object cacheCount) {
    return '$cacheCount cached translations (available offline)';
  }

  @override
  String get settingsCellularStreamingQuality => 'Cellular Streaming Quality';

  @override
  String get settingsCheckTheJsonFormat => 'Check the JSON format';

  @override
  String get settingsChooseDirectPlayOrServer =>
      'Choose direct play or server transcoding bitrate for Jellyfin / Emby / Subsonic / Plex on mobile data';

  @override
  String get settingsChooseDirectPlayOrServer2 =>
      'Choose direct play or server transcoding bitrate on mobile data';

  @override
  String get settingsChooseFolderForExportedPlaylists =>
      'Choose folder for exported playlists';

  @override
  String get settingsCircuitOpen => 'Cooldown Active';

  @override
  String get settingsClearKey => 'Clear Key';

  @override
  String get settingsClearSavedSecret => 'Clear saved secret';

  @override
  String settingsClearedCachedTranslations(Object removed) {
    return 'Cleared $removed cached translations';
  }

  @override
  String get settingsCommaSeparatedEGHome =>
      'Comma-separated, e.g. Home_5G, Home_2.4G';

  @override
  String settingsConfigureApiKey(Object name) {
    return 'Configure $name API Key';
  }

  @override
  String get settingsConnectYourOwnArtworkOr =>
      'Connect your own artwork or lyrics HTTP API. Secrets are stored encrypted in the OS keychain.';

  @override
  String get settingsCopied2 => 'Settings Copied';

  @override
  String get settingsCopyJson => 'Copy JSON';

  @override
  String get settingsCopyLightweightSettingsJsonTo =>
      'Copy lightweight settings JSON to clipboard';

  @override
  String get settingsCustomApi => 'Custom API';

  @override
  String get settingsCustomLrclibBaseUrl => 'Custom LRCLIB Base URL';

  @override
  String get settingsCustomLrclibMirrorUrl => 'Custom LRCLIB Mirror URL';

  @override
  String get settingsDataSaverOnMeteredLow =>
      'Data Saver on Metered / Low Battery';

  @override
  String settingsDeleteAndItsSavedSecret(Object name) {
    return 'Delete \"$name\" and its saved secret?';
  }

  @override
  String get settingsDeleteCustomApi => 'Delete Custom API';

  @override
  String get settingsDeleteModel => 'Delete Model';

  @override
  String settingsDeleted(Object fileName) {
    return 'Deleted $fileName';
  }

  @override
  String get settingsDirectImage => 'Direct Image';

  @override
  String get settingsDiscoverAudioInStandardLocal =>
      'Discover audio in standard local folders and sync into your library';

  @override
  String get settingsDlnaReceiverName => 'DLNA Receiver Name';

  @override
  String settingsDoesNotSupportThisTracks(Object device, Object format) {
    return '$device does not support this track\'s format ($format); using normal output for it';
  }

  @override
  String get settingsDownload => 'Download';

  @override
  String settingsDownloadFailed(Object errText) {
    return 'Download failed: $errText';
  }

  @override
  String get settingsDownloadOfflineModel => 'Download Offline Model';

  @override
  String get settingsDownloadStart => 'Download & Start';

  @override
  String get settingsDownloadUrlOptionalMirror =>
      'Download URL (optional mirror)';

  @override
  String settingsDownloadedStarted(Object afterDownloadName, Object port) {
    return 'Downloaded & started $afterDownloadName$port';
  }

  @override
  String get settingsEGMyCoverService => 'e.g. My Cover Service';

  @override
  String get settingsEGMyLyricsService => 'e.g. My Lyrics Service';

  @override
  String get settingsEditCustomApiSource => 'Edit Custom API Source';

  @override
  String get settingsEnableAiLyricsTranslation =>
      'Enable AI Lyrics Translation';

  @override
  String get settingsEnableDlnaMediarenderer => 'Enable DLNA MediaRenderer';

  @override
  String get settingsEnterAHostnameOrIp => 'Enter a hostname or IP address';

  @override
  String get settingsEnterANameOrJson => 'Enter a name or JSON.';

  @override
  String get settingsEnterANewKeyTo => 'Enter a new key to replace';

  @override
  String get settingsEnterAPortFromN1 => 'Enter a port from 1 to 65535';

  @override
  String get settingsEnterTheSixDigitCode => 'Enter the six-digit code';

  @override
  String get settingsExportEveryStaticPlaylistAs =>
      'Export every static playlist as UTF-8 .m3u8 files into a chosen folder';

  @override
  String get settingsExportFullLibraryBackupJson =>
      'Export Full Library Backup (.json)';

  @override
  String settingsExportedPlaylistsTo(Object written, Object dirPath) {
    return 'Exported $written playlists to $dirPath';
  }

  @override
  String get settingsExportsSettingsLovedRatingsPlay =>
      'Exports settings, liked tracks, ratings, play counts, folders, playlists & custom tags (excludes all credentials)';

  @override
  String get settingsExtraHeadersOptionalKeyValue =>
      'Extra Headers (optional, Key: Value per line)';

  @override
  String get settingsExtractEmbeddedCoverFromFirst =>
      'Extract Embedded Cover from First NAS Album Track';

  @override
  String settingsFailedMs(Object elapsedMs) {
    return 'Failed · $elapsedMs ms';
  }

  @override
  String settingsFailedToExtractUpdateArchive(Object stderr) {
    return 'Failed to extract update archive: $stderr';
  }

  @override
  String settingsFailedToStartLocalModel(Object errText) {
    return 'Failed to start local model: $errText';
  }

  @override
  String settingsFailedToStopLocalServer(Object errText) {
    return 'Failed to stop local server: $errText';
  }

  @override
  String get settingsForest => 'Forest';

  @override
  String get settingsFriendlyName => 'Friendly Name';

  @override
  String settingsFullBackupExportFailed(Object e) {
    return 'Full backup export failed: $e';
  }

  @override
  String get settingsHeaderName => 'Header Name';

  @override
  String get settingsHomeScreenWidget => 'Home screen widget';

  @override
  String get settingsHomeWiFiSsids => 'Home Wi-Fi SSIDs';

  @override
  String get settingsHttpMethod => 'HTTP Method';

  @override
  String get settingsIdleAutoUnload => 'Idle Auto-Unload';

  @override
  String get settingsImportAPreviouslySavedLekis =>
      'Import a previously saved Lekis backup JSON and restore library state';

  @override
  String settingsImportFailed(Object e) {
    return 'Import failed: $e';
  }

  @override
  String get settingsImportJson => 'Import JSON';

  @override
  String get settingsImportPreset => 'Import preset';

  @override
  String get settingsImportSettings => 'Import Settings';

  @override
  String settingsImportedSettings(Object applied) {
    return 'Imported $applied settings';
  }

  @override
  String get settingsInAppUpdateIsNot => 'In-app update is not supported here';

  @override
  String get settingsInstallFolderIsNotWritable =>
      'Install folder is not writable; please download the update manually';

  @override
  String get settingsInvalidPresetJsonOrUnsupported =>
      'Invalid preset JSON or unsupported version.';

  @override
  String get settingsJsonCopied => 'JSON copied';

  @override
  String get settingsJsonPath => 'JSON Path';

  @override
  String get settingsJsonPathCommaSeparatedFallbacks =>
      'JSON Path (comma-separated fallbacks)';

  @override
  String get settingsJsonPathModeRequiresA =>
      'JSON path mode requires a field path';

  @override
  String get settingsKeepOriginalAndTranslationOn =>
      'Keep original and translation on matching timestamps; turn off for translation only.';

  @override
  String get settingsKeySaved => 'Key Saved';

  @override
  String get settingsLeaveBlankToKeepExisting =>
      'Leave blank to keep existing key, or enter new one';

  @override
  String get settingsLeaveBlankToRestoreDefault =>
      'Leave blank to restore default https://lrclib.net';

  @override
  String get settingsLlamaServerBinaryPath => 'llama-server Binary Path';

  @override
  String get settingsLlamaServerPath => 'llama-server Path';

  @override
  String get settingsLlamaServerReadyTapTo =>
      'Local runtime ready (tap to override)';

  @override
  String get settingsLocalDlnaReceiver => 'Local DLNA Receiver';

  @override
  String get settingsLocalHyMt3N1N8B => 'Local Hy-MT3 1.8B (GGUF)';

  @override
  String get settingsLocalInferenceServer => 'Local Inference Server';

  @override
  String get settingsLocalServerStoppedAndMemory =>
      'Local server stopped and memory freed';

  @override
  String get settingsLogsCopied => 'Logs copied';

  @override
  String get settingsLowMemoryNoticeN4Gb => 'Low-Memory Notice (≤ 4 GB)';

  @override
  String get settingsLyricsApi => 'Lyrics API';

  @override
  String get settingsLyricsProvidersHigherPriorityRuns =>
      'Lyrics Providers (Higher Priority Runs First)';

  @override
  String get settingsLyricsSourceOptions => 'Lyrics Source Options';

  @override
  String get settingsLyricsSources => 'Lyrics Sources';

  @override
  String get settingsMetadataCustomApis => 'Metadata & Custom APIs';

  @override
  String settingsModelDownloadedAndSelectedBut(Object errText) {
    return 'Model downloaded and selected, but failed to start: $errText';
  }

  @override
  String get settingsModelName => 'Model Name';

  @override
  String get settingsModelsAreNeverBundledAnd =>
      'Models are never bundled and are downloaded on demand. After download, local mode will be enabled and started automatically. You may replace the URL with a mirror.';

  @override
  String get settingsModelsDirectory => 'Models Folder';

  @override
  String get settingsMoonrise => 'Moonrise';

  @override
  String get settingsMoveDown => 'Move Down';

  @override
  String get settingsMoveUp => 'Move Up';

  @override
  String get settingsN128KbpsLowData => '128 kbps (Low Data)';

  @override
  String get settingsN15Minutes => '15 minutes';

  @override
  String get settingsN192KbpsDataSaver => '192 kbps (Data Saver)';

  @override
  String get settingsN1Minute => '1 minute';

  @override
  String get settingsN30Minutes => '30 minutes';

  @override
  String get settingsN320KbpsRecommended => '320 kbps (Recommended)';

  @override
  String get settingsN3Minutes => '3 minutes';

  @override
  String get settingsN5MinutesDefault => '5 minutes (default)';

  @override
  String get settingsNever => 'Never';

  @override
  String get settingsNoAppBundleFoundIn =>
      'No .app bundle found in update archive';

  @override
  String get settingsNoLocalLlamaServerFound =>
      'No local runtime found; first start auto-downloads the official runtime (~16–25 MB), or tap to override';

  @override
  String get settingsNoLogsYet => 'No logs yet';

  @override
  String get settingsNoOfflineModelInstalledAuto =>
      'No offline model installed (auto-starts after download)';

  @override
  String get settingsNoStaticPlaylistsToExport =>
      'No static playlists to export';

  @override
  String get settingsNotRunningFromAApp =>
      'Not running from a .app bundle; please update from the release page';

  @override
  String get settingsNotSetAllWiFi =>
      'Not set (all Wi-Fi treated as Home); set comma-separated SSIDs for accurate LAN failover';

  @override
  String get settingsNotSetOptionalForOllama => 'Not set (optional for Ollama)';

  @override
  String get settingsOcean => 'Ocean';

  @override
  String get settingsOff => 'Off';

  @override
  String get settingsOfflineModelHyMt3N1 =>
      'Offline Model · Hy-MT3 1.8B (2026)';

  @override
  String settingsOkMsMatches(Object elapsedMs, Object matchCount) {
    return 'OK · $elapsedMs ms · $matchCount matches';
  }

  @override
  String get settingsOllamaLocal => 'Ollama (Local)';

  @override
  String get settingsOn => 'On';

  @override
  String get settingsOpenaiCompatibleApi => 'OpenAI-Compatible API';

  @override
  String get settingsOriginalDirectPlay => 'Original (Direct Play)';

  @override
  String get settingsPasteExportedJson => 'Paste exported JSON';

  @override
  String get settingsPasteExportedSettingsJsonTo =>
      'Paste exported settings JSON to restore';

  @override
  String get settingsPasteYourApiKey => 'Paste your API key';

  @override
  String get settingsPathCopied => 'Path copied';

  @override
  String get settingsPauseBackgroundFullTrackStream =>
      'Pause background full-track stream caching on metered networks or low battery';

  @override
  String get settingsPermanentCache => 'Permanent Cache';

  @override
  String get settingsPickLekisBackupJson => 'Pick Lekis Backup JSON';

  @override
  String get settingsPlainLrc => 'Plain / LRC';

  @override
  String get settingsPleaseEnterAName => 'Please enter a name';

  @override
  String get settingsPleaseEnterTheAuthHeader =>
      'Please enter the auth header or query parameter name';

  @override
  String get settingsPostJsonBody => 'POST JSON Body';

  @override
  String get settingsPreparingRuntimeAndStartingLocal =>
      'Preparing local runtime and starting model…';

  @override
  String get settingsPresetName => 'Preset name';

  @override
  String get settingsPrivateKey => 'Private Key';

  @override
  String get settingsProvider => 'Provider';

  @override
  String get settingsProviderCircuitBreakersReset =>
      'Provider retry cooldowns reset';

  @override
  String get settingsQueryParameterName => 'Query Parameter Name';

  @override
  String get settingsQuickExportSettingsClipboard =>
      'Quick Export Settings (Clipboard)';

  @override
  String get settingsQuickImportSettingsClipboard =>
      'Quick Import Settings (Clipboard)';

  @override
  String get settingsReadsOnlyTheFirstTrack =>
      'Reads only the first track header per NAS album when no cover.jpg sidecar exists';

  @override
  String get settingsReceiverDisplayName => 'Receiver Display Name';

  @override
  String get settingsRefresh => 'Refresh';

  @override
  String get settingsRemoveDownloadedEpisodeFilesOnce =>
      'Remove downloaded episode files once finished';

  @override
  String get settingsResetBreakers => 'Reset Cooldowns';

  @override
  String get settingsResponseParsing => 'Response Parsing';

  @override
  String get settingsRestore => 'Restore';

  @override
  String get settingsRestoreFullBackup => 'Restore Full Backup';

  @override
  String get settingsRestoreFullBackupJson => 'Restore Full Backup (.json)';

  @override
  String settingsRestoreSettingsLovedRatingsPlay(Object name) {
    return 'Restore settings, liked tracks, ratings, play counts, folders, playlists, and custom tags from \"$name\"? Existing library tracks will not be deleted.';
  }

  @override
  String settingsRestoredSettingsTrackStatesFolders(
    Object settingsRestored,
    Object userStatesRestored,
    Object foldersRestored,
    Object playlistsRestored,
    Object playlistItemsRestored,
    Object overlaysRestored,
  ) {
    return 'Restored: $settingsRestored settings · $userStatesRestored track states · $foldersRestored folders · $playlistsRestored playlists ($playlistItemsRestored items) · $overlaysRestored custom tags';
  }

  @override
  String get settingsRose => 'Rose';

  @override
  String get settingsRunTest => 'Run Test';

  @override
  String get settingsRunningFromAReadOnly =>
      'Running from a read-only image; move the app to Applications first';

  @override
  String get settingsSaveCurrentAppearance => 'Save current appearance';

  @override
  String get settingsSaveFullLibraryBackup => 'Save Full Library Backup';

  @override
  String get settingsSaveThisAppearanceOrImport =>
      'Save this appearance or import a shared preset';

  @override
  String get settingsSavedEncryptedInOsCredential =>
      'Saved encrypted in OS credential store';

  @override
  String settingsSavedFullBackup(Object fileName) {
    return 'Saved full backup: $fileName';
  }

  @override
  String get settingsSavedSecurelyHidden => 'Saved securely (hidden)';

  @override
  String get settingsScanLocalMusicNow => 'Scan Local Music Now';

  @override
  String get settingsScanningLocalMusicFolders =>
      'Scanning local music folders…';

  @override
  String get settingsScrapingStrategy => 'Metadata & Caching';

  @override
  String get settingsSetApiKey => 'Set API Key';

  @override
  String get settingsSetAsDefaultAudioPlayer => 'Set as Default Audio Player';

  @override
  String get settingsShowTheAiTranslateButton =>
      'Show the AI translate button on Now Playing lyrics; turning off also unloads the local server.';

  @override
  String get settingsShowsWhatsPlayingOnYour =>
      'Shows what’s playing on your home screen, with playback controls';

  @override
  String get settingsStopLlamaServerAutomaticallyAfter =>
      'Stop the local runtime automatically after inactivity to reclaim memory';

  @override
  String get settingsStoppedToggleOnToStart =>
      'Stopped (toggle on to start now, or auto-starts on demand)';

  @override
  String get settingsStoredEncryptedInTheOs =>
      'Stored encrypted in the OS credential store; never saved in plaintext or displayed back.';

  @override
  String get settingsStoredEncryptedInTheOs2 =>
      'Stored encrypted in the OS credential store; never saved in plaintext or displayed back.';

  @override
  String get settingsSwitchTranslationBackend => 'Switch & Translation Backend';

  @override
  String get settingsTargetLanguage => 'Target Language';

  @override
  String settingsTest(Object name) {
    return 'Test $name';
  }

  @override
  String get settingsTest2 => 'Test';

  @override
  String get settingsTheRecommendedHyMt3N1 =>
      'Hy-MT3 1.8B (Apache-2.0) is an independent third-party open-source model with no commercial affiliation with this project. Models are never bundled; you can use a custom mirror, Ollama, or any OpenAI-compatible API instead.';

  @override
  String get settingsThirdPartyModelNotice => 'Third-Party Model Notice';

  @override
  String get settingsTopLevelValueMustBe =>
      'Top-level value must be a JSON object';

  @override
  String get settingsTrackTitle => 'Track Title';

  @override
  String get settingsTranslatesTheFullSongIn =>
      'Translates the full song in one pass, preserves LRC timestamps, and caches permanently in SQLite.';

  @override
  String get settingsTranslationCache => 'Translation Cache';

  @override
  String get settingsTranslatorApiKey => 'Translator API Key';

  @override
  String get settingsUnableToReadLyricSettings =>
      'Unable to read lyric settings';

  @override
  String get settingsUpdateArchiveShaN256Verification =>
      'Update archive SHA-256 verification failed';

  @override
  String get settingsUpdateKey => 'Update Key';

  @override
  String get settingsUrlTemplate => 'URL Template';

  @override
  String get settingsUrlTemplateMustStartWith =>
      'URL template must start with http:// or https://';

  @override
  String get settingsYourLauncherCantAddIt =>
      'Your launcher can\'t add it from here. Long-press the home screen → Widgets → Lekis Music.';

  @override
  String get shellBrowse => 'Browse';

  @override
  String get shellCloseLyrics => 'Close Lyrics';

  @override
  String sourcesAboutHMLeft(Object hours, Object rest) {
    return 'About ${hours}h ${rest}m left';
  }

  @override
  String sourcesAboutMLeft(Object minutes) {
    return 'About ${minutes}m left';
  }

  @override
  String sourcesAboutSLeft(Object seconds) {
    return 'About ${seconds}s left';
  }

  @override
  String get sourcesAddToLibrary => 'Add to Library';

  @override
  String get sourcesAutoScanLocalMusic => 'Auto-Scan Local Music';

  @override
  String get sourcesAutoScanLocalMusic2 => 'Auto-scan local music';

  @override
  String get sourcesBrowseOnly => 'Browse Only';

  @override
  String get sourcesBrowsePlay => 'Browse & Play';

  @override
  String get sourcesChooseFoldersSongs => 'Choose Folders & Songs';

  @override
  String get sourcesConfirmSelection => 'Confirm Selection';

  @override
  String get sourcesCopyCode => 'Copy code';

  @override
  String get sourcesDeselectAll => 'Deselect All';

  @override
  String get sourcesDlnaDeviceDescriptionUrl => 'DLNA Device Description URL';

  @override
  String get sourcesDone => 'Done';

  @override
  String get sourcesEditSelection => 'Edit Selection';

  @override
  String get sourcesFastIndexingMode => 'Fast Indexing Mode';

  @override
  String sourcesFoldersSelected(Object folders) {
    return '$folders folders selected';
  }

  @override
  String sourcesFoldersSongs(Object folders, Object files) {
    return '$folders folders · $files songs';
  }

  @override
  String sourcesFoldersSongsSelected(Object folders, Object files) {
    return '$folders folders · $files songs selected';
  }

  @override
  String sourcesFoundLocalMusicFolderS(
    Object addedCount,
    Object rescannedExisting,
  ) {
    return 'Found $addedCount local music folder(s) and refreshing $rescannedExisting existing folder(s)';
  }

  @override
  String sourcesFoundLocalMusicFolderS2(Object addedCount) {
    return 'Found $addedCount local music folder(s) and started scanning';
  }

  @override
  String get sourcesImportingSelectedItems => 'Importing selected items…';

  @override
  String get sourcesInLibrary => 'In Library';

  @override
  String get sourcesIncludedByParentFolder => 'Included by parent folder';

  @override
  String get sourcesIndexInstantlyByFileName =>
      'Index instantly by file name without reading audio headers; tags load on playback';

  @override
  String get sourcesNoAudioFilesFoundIn =>
      'No audio files found in standard local folders — use Add Source to pick a folder';

  @override
  String get sourcesNoFoldersOrSongsSelected => 'No folders or songs selected';

  @override
  String get sourcesOnlyScanSelectedFoldersAnd =>
      'Only scan selected folders and songs — faster for large libraries';

  @override
  String get sourcesOpenPlexAuth => 'Open Plex Auth';

  @override
  String get sourcesOpenPlexTvLinkAnd =>
      'Open plex.tv/link and enter this 4-character code, or open the auth page directly:';

  @override
  String get sourcesPinExpiredTapRefreshTo =>
      'PIN expired. Tap refresh to generate a new one.';

  @override
  String get sourcesPlayFolder => 'Play Folder';

  @override
  String get sourcesPlayNow => 'Play Now';

  @override
  String get sourcesPlexAuthorizedChooseAServer =>
      'Plex authorized. Choose a server to connect:';

  @override
  String sourcesProcessed(Object done) {
    return 'Processed $done';
  }

  @override
  String get sourcesRetry2 => 'Retry';

  @override
  String get sourcesSaveScanSelected => 'Save & Scan Selected';

  @override
  String get sourcesScanAll2 => 'Scan All';

  @override
  String get sourcesScanAllAudioFilesUnder =>
      'Scan all audio files under this source root';

  @override
  String get sourcesScanScope => 'Scan Scope';

  @override
  String get sourcesScanScope2 => 'Scan Scope';

  @override
  String get sourcesScanSelectionMode => 'Scan & Selection Mode';

  @override
  String get sourcesScanStopped => 'Scan stopped';

  @override
  String get sourcesScanningLocalMusic => 'Scanning local music…';

  @override
  String sourcesScanningSources(Object count) {
    return 'Scanning $count sources';
  }

  @override
  String sourcesScanningSourcesFailedToStart(Object count, Object failed) {
    return 'Scanning $count sources, $failed failed to start';
  }

  @override
  String get sourcesSelectAll => 'Select All';

  @override
  String get sourcesSelectToImport => 'Select to Import';

  @override
  String get sourcesSelectedFoldersSongs => 'Selected Folders & Songs';

  @override
  String get sourcesSignInWithPlexPin => 'Sign in with Plex PIN';

  @override
  String get sourcesSignInWithPlexPin2 => 'Sign in with Plex PIN';

  @override
  String get sourcesSkipAutomaticScanningBrowseAnd =>
      'Skip automatic scanning; browse and play directly, import tracks on demand';

  @override
  String sourcesSongsSelected(Object files) {
    return '$files songs selected';
  }

  @override
  String get sourcesSourceConnectedOpenBrowseFiles =>
      'Source connected. Open Browse Files to play or import songs on demand.';

  @override
  String sourcesStartedScanningLocalMusicFolder(Object rescannedExisting) {
    return 'Started scanning $rescannedExisting local music folder(s)';
  }

  @override
  String get sourcesStopScan => 'Stop Scan';

  @override
  String get sourcesThisFolderIsEmpty => 'This folder is empty';

  @override
  String get sourcesWaitingForAuthorization => 'Waiting for authorization…';

  @override
  String get statsAlbumNotFoundInLibrary => 'Album not found in library';

  @override
  String get statsAllTime => 'All Time';

  @override
  String statsH(Object whole) {
    return '${whole}h';
  }

  @override
  String statsHM(Object whole, Object minutes) {
    return '${whole}h ${minutes}m';
  }

  @override
  String get statsListeningByHour => 'Listening by Hour';

  @override
  String get statsListeningStats => 'Listening Stats';

  @override
  String statsM(Object total) {
    return '${total}m';
  }

  @override
  String get statsMonthlyListening => 'Monthly Listening';

  @override
  String get statsNoListeningHistoryYet => 'No listening history yet';

  @override
  String get statsPlayAFewTracksTo =>
      'Play a few tracks to see your top artists, albums, and listening hours.';

  @override
  String get statsPlays => 'Plays';

  @override
  String statsPlays2(Object plays) {
    return '$plays plays';
  }

  @override
  String get statsTimeRange => 'Time range';

  @override
  String get statsTopAlbums => 'Top Albums';

  @override
  String get statsTopArtists => 'Top Artists';

  @override
  String get statsTopTracks => 'Top Tracks';

  @override
  String get statsTotalTime => 'Total time';

  @override
  String get statsTracks => 'Tracks';

  @override
  String statstext(Object y) {
    return '$y';
  }

  @override
  String syncHttpPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · HTTP Pushed $pushed / Pulled $pulled / Applied $applied';
  }

  @override
  String syncPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · Pushed $pushed / Pulled $pulled / Applied $applied';
  }

  @override
  String downloadsDownloadFailedDetail(Object detail) {
    return 'Download failed: $detail';
  }

  @override
  String get downloadsNoMatchingDownloads => 'No matching downloads';

  @override
  String get downloadsNothingInFilter => 'Nothing in this filter';

  @override
  String downloadsRemoveFailedDetail(Object detail) {
    return 'Remove download failed: $detail';
  }

  @override
  String downloadsTotalOnly(Object size) {
    return '$size total';
  }

  @override
  String downloadsTotalWithActive(Object size, int active) {
    return '$size total · $active downloading';
  }

  @override
  String enrichDoneSummary(Object summary) {
    return 'Done: $summary';
  }

  @override
  String libraryCouldntSaveEditsNothingWritten(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Couldn\'t save tag edits for $count tracks. Nothing was written.',
      one: 'Couldn\'t save tag edits for 1 track. Nothing was written.',
    );
    return '$_temp0';
  }

  @override
  String libraryCouldntSaveSongs(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Couldn’t save $count songs',
      one: 'Couldn’t save 1 song',
    );
    return '$_temp0';
  }

  @override
  String libraryDuplicateGroupCount(int groups) {
    String _temp0 = intl.Intl.pluralLogic(
      groups,
      locale: localeName,
      other: '$groups duplicate groups',
      one: '1 duplicate group',
    );
    return '$_temp0';
  }

  @override
  String get libraryFieldListSeparator => ', ';

  @override
  String libraryFieldsWritten(Object fields) {
    return 'Fields written: $fields';
  }

  @override
  String libraryScanCompleteWithFailed(
    Object checked,
    Object unreadable,
    int failed,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      failed,
      locale: localeName,
      other:
          'Scan complete: $checked files checked, $unreadable unreadable; $failed sources couldn’t be opened',
      one:
          'Scan complete: $checked files checked, $unreadable unreadable; 1 source couldn’t be opened',
    );
    return '$_temp0';
  }

  @override
  String librarySongCountShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String libraryTracksInLibraryPeriod(int tracks) {
    String _temp0 = intl.Intl.pluralLogic(
      tracks,
      locale: localeName,
      other: '$tracks tracks in library.',
      one: '1 track in library.',
    );
    return '$_temp0';
  }

  @override
  String get navPodcasts => 'Podcasts';

  @override
  String get nowPlayingArtistListSeparator => ', ';

  @override
  String nowPlayingCoverArtFor(Object title) {
    return 'Cover art for $title';
  }

  @override
  String nowPlayingCoverArtForBy(Object title, Object artists) {
    return 'Cover art for $title by $artists';
  }

  @override
  String get nowPlayingSkipSilence => 'Skip silence';

  @override
  String nowPlayingTranslateToLang(Object lang, Object code) {
    return 'Translate to $lang ($code)';
  }

  @override
  String get playerAddedToQueue => 'Added to queue';

  @override
  String playerAddedToQueueCount(int count) {
    return 'Added to queue ($count songs)';
  }

  @override
  String get playerDeletedTrack => 'Deleted track';

  @override
  String get playerPlayingNext => 'Playing next';

  @override
  String playerPlayingNextCount(int count) {
    return 'Playing next ($count songs)';
  }

  @override
  String playlistAddedTracksAlready(int already) {
    return '; $already already in the playlist';
  }

  @override
  String playlistAddedTracksBase(int added, Object name) {
    return 'Added $added tracks to \"$name\"';
  }

  @override
  String playlistAddedTracksFailed(int failed) {
    return '; $failed failed';
  }

  @override
  String playlistCopiedExport(Object format, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n entries',
      one: '1 entry',
    );
    return 'Copied $format text ($_temp0)';
  }

  @override
  String playlistDetailReorderSubtitle(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n songs · reorder with up/down',
      one: '1 song · reorder with up/down',
    );
    return '$_temp0';
  }

  @override
  String playlistEntryCountMessage(Object name, int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n entries',
      one: '1 entry',
    );
    return '\"$name\" has $_temp0.';
  }

  @override
  String playlistImportedSummary(int matched, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      matched,
      locale: localeName,
      other: '$matched songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total entries',
      one: '1 entry',
    );
    return 'Imported $_temp0 (of $_temp1).';
  }

  @override
  String playlistImportedWithMissing(int matched, int missing, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      matched,
      locale: localeName,
      other: '$matched songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      missing,
      locale: localeName,
      other: '$missing paths',
      one: '1 path',
    );
    String _temp2 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total entries',
      one: '1 entry',
    );
    return 'Imported $_temp0; $_temp1 not matched (of $_temp2).';
  }

  @override
  String playlistMediaServerCount(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n media servers',
      one: '1 media server',
    );
    return '$_temp0';
  }

  @override
  String playlistMoreSongs(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n more songs…',
      one: '1 more song…',
    );
    return '$_temp0';
  }

  @override
  String playlistPreviewMatches(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n matches',
      one: '1 match',
    );
    return 'Preview: $_temp0';
  }

  @override
  String playlistSmartMatched(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Smart playlist · $n matches',
      one: 'Smart playlist · 1 match',
    );
    return '$_temp0';
  }

  @override
  String playlistSmartMatchedCapped(int n) {
    return 'Smart playlist · $n+ matches';
  }

  @override
  String playlistSongCount(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String playlistSyncedFromServer(Object serverName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return 'Synced $_temp0 from \"$serverName\"';
  }

  @override
  String playlistSyncedFromServers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return 'Synced $_temp0 from servers';
  }

  @override
  String playlistSyncedWithFailures(int count, int failedServers) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return 'Synced $_temp0 ($failedServers failed)';
  }

  @override
  String pluginImportedRulesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count community rules',
      one: 'Imported 1 community rule',
    );
    return '$_temp0';
  }

  @override
  String pluginInstalledCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugins installed',
      one: '1 plugin installed',
    );
    return '$_temp0';
  }

  @override
  String podcastAlreadySubscribedCount(int count) {
    return '$count existing';
  }

  @override
  String podcastFailedCount(int count) {
    return '$count failed';
  }

  @override
  String podcastImportFailedCount(int count) {
    return '$count failed';
  }

  @override
  String podcastNewEpisodesCount(int count) {
    return '$count new';
  }

  @override
  String podcastRefreshedCount(int count) {
    return 'Refreshed $count';
  }

  @override
  String podcastSubscribedCount(int count) {
    return 'Subscribed $count';
  }

  @override
  String get searchAppleDeveloperTokenHint =>
      'Enter your Apple Music developer token; replace it when it expires.';

  @override
  String get searchResultsTitle => 'Search Results';

  @override
  String get searchSpotifyAccessTokenHint =>
      'Use your Spotify Web API access token. Replace it when it expires.';

  @override
  String settingsConfidenceAutoApply(int percent) {
    return 'Confidence: $percent% (Auto-apply)';
  }

  @override
  String settingsConfidenceReviewQueue(int percent) {
    return 'Confidence: $percent% (Review queue)';
  }

  @override
  String settingsDedupeMerged(int groups, int tracks) {
    return 'Merged $groups groups ($tracks duplicates)';
  }

  @override
  String settingsDedupeMergedWithFp(int groups, int tracks, int fingerprinted) {
    return 'Merged $groups groups ($tracks duplicates), fingerprinted $fingerprinted files';
  }

  @override
  String settingsDlnaRunningOnPort(Object port) {
    return 'Running on port $port · Cast from phones or UPnP apps to this device';
  }

  @override
  String settingsDownloadsSummary(int count, Object size) {
    return '$count tracks · $size';
  }

  @override
  String settingsDownloadsSummaryActive(int count, Object size, int active) {
    return '$count tracks · $size · $active active';
  }

  @override
  String settingsFileCount(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get settingsLangZhCn => 'Simplified Chinese';

  @override
  String get settingsLangZhTw => 'Traditional Chinese';

  @override
  String settingsLocalServerRunningIdle(Object port, Object idleSecs) {
    return 'Running · 127.0.0.1:$port · idle ${idleSecs}s';
  }

  @override
  String get settingsLocalServerStarted => 'Local inference server started';

  @override
  String settingsLocalServerStartedPort(Object port) {
    return 'Local inference server started (127.0.0.1:$port)';
  }

  @override
  String get settingsLowMemoryWarning =>
      'Device memory is limited. Running Hy-MT3 1.8B locally recommends 4 GB+ RAM; consider a remote OpenAI-compatible API or LAN Ollama to avoid running out of memory.';

  @override
  String settingsLowMemoryWarningMb(Object ramMb) {
    return 'Device memory is limited ($ramMb MB). Running Hy-MT3 1.8B locally recommends 4 GB+ RAM; consider a remote OpenAI-compatible API or LAN Ollama to avoid running out of memory.';
  }

  @override
  String settingsOfflineModelLanguagesRam(Object ramGb) {
    return '102 languages · Rec. RAM ≥ $ramGb GB';
  }

  @override
  String get settingsScrobbleQueueEmpty => 'Queue empty';

  @override
  String settingsScrobbleQueued(int n) {
    return '$n queued';
  }

  @override
  String settingsSourcesCount(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String settingsTrackCount(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n tracks',
      one: '1 track',
    );
    return '$_temp0';
  }

  @override
  String sourcesAudioFilesHere(int n) {
    return '$n audio files here';
  }

  @override
  String sourcesFoundDevices(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Found $n devices',
      one: 'Found 1 device',
    );
    return '$_temp0';
  }

  @override
  String get sourcesNoAudioFilesHere => 'No audio files here';

  @override
  String get statsUncategorized => 'Uncategorized';

  @override
  String get radioEyebrow => 'Radio';

  @override
  String get settingsScrobbleApiKey => 'API Key';

  @override
  String get settingsScrobbleApiSecret => 'API Secret';

  @override
  String get settingsScrobbleSessionKey => 'Session Key';

  @override
  String get settingsScrobbleUserToken => 'User Token';

  @override
  String get nowPlayingShareLyricsCard => 'Share Lyrics Card';

  @override
  String get nowPlayingShareLyricsTitle => 'Share Lyrics';

  @override
  String nowPlayingLyricsPosterPickLines(int max) {
    return 'Pick up to $max lines';
  }

  @override
  String get nowPlayingLyricsPosterLines => 'Lines';

  @override
  String nowPlayingLyricsPosterLimit(int max) {
    return 'A card holds up to $max lines';
  }

  @override
  String get nowPlayingLyricsPosterStyle => 'Style';

  @override
  String get nowPlayingLyricsPosterThemeAlbum => 'Album';

  @override
  String get nowPlayingLyricsPosterThemeGlass => 'Frosted';

  @override
  String get nowPlayingLyricsPosterThemeEditorial => 'Editorial';

  @override
  String get nowPlayingLyricsPosterThemeOled => 'Black';

  @override
  String get nowPlayingLyricsPosterSquare => 'Square';

  @override
  String get nowPlayingLyricsPosterStory => 'Story';

  @override
  String get nowPlayingLyricsPosterTranslation => 'Include translation';

  @override
  String get nowPlayingLyricsPosterSaveImage => 'Save Image';

  @override
  String get nowPlayingLyricsPosterCopyText => 'Copy Text';

  @override
  String get nowPlayingLyricsPosterSaved => 'Image saved';

  @override
  String get nowPlayingLyricsPosterSaveFailed => 'Couldn\'t save the image';

  @override
  String get nowPlayingLyricsPosterCopied => 'Quote copied';

  @override
  String get nowPlayingLyricsPosterPreview => 'Lyrics card preview';

  @override
  String get playerQueueUpNext => 'Up Next';

  @override
  String get playerQueueHistory => 'History';

  @override
  String get playerQueueHistoryEmpty => 'Nothing played yet';

  @override
  String get playerQueueHistoryEmptyDetail =>
      'Tracks you play will show up here.';

  @override
  String get playerQueueHistoryFailed => 'Couldn\'t load history';

  @override
  String get playerQueueHistoryActions => 'Track actions';

  @override
  String get folderPlayWithSubfolders => 'Play with Subfolders';

  @override
  String get folderPlayFolderOnly => 'Play Folder Only';

  @override
  String get folderPlayNextWithSubfolders => 'Play Folder & Subfolders Next';

  @override
  String get folderAddToQueue => 'Add Folder to Queue';

  @override
  String get folderAddWithSubfoldersToQueue =>
      'Add Folder & Subfolders to Queue';

  @override
  String folderAddedTracksToQueue(int count) {
    return 'Added $count tracks to queue';
  }

  @override
  String folderPlayingTracksNext(int count) {
    return 'Playing $count tracks next';
  }

  @override
  String get folderNoTracksInSubtree =>
      'No tracks in this folder or its subfolders';

  @override
  String get playerAutoplay => 'Autoplay';

  @override
  String get playerAutoplaySubtitle =>
      'Automatically queue similar songs when the queue ends';

  @override
  String get playerAutoplayEnabled => 'Autoplay enabled';

  @override
  String get playerAutoplayDisabled => 'Autoplay disabled';

  @override
  String get nowPlayingSingMode => 'Sing Mode';

  @override
  String get nowPlayingVocalReduction => 'Vocal Reduction';

  @override
  String get nowPlayingVocalLevel => 'Vocal Level';

  @override
  String get nowPlayingReduceVocals => 'Reduce Vocals';

  @override
  String get nowPlayingVocalOff => 'Off';

  @override
  String get nowPlayingVocalMax => 'Max';

  @override
  String get nowPlayingVocalExclusiveBypassHint =>
      'Bypassed in exclusive bit-perfect mode';

  @override
  String get signalPathAndCreditsTitle => 'Signal Path & Credits';

  @override
  String get signalPathTab => 'Signal Path';

  @override
  String get signalPathCreditsTab => 'Credits';

  @override
  String get signalPathBitPerfect => 'Bit-Perfect';

  @override
  String get signalPathLossless => 'Lossless';

  @override
  String get signalPathResampled => 'Resampled';

  @override
  String get signalPathSource => 'Source';

  @override
  String get signalPathDecoder => 'Decoder';

  @override
  String get signalPathDspProcessing => 'DSP Processing';

  @override
  String get signalPathOutput => 'Output';

  @override
  String get signalPathExclusive => 'Exclusive';

  @override
  String get signalPathShared => 'Shared';

  @override
  String get signalPathDop => 'DoP';

  @override
  String get signalPathActive => 'Active';

  @override
  String get signalPathBypassed => 'Bypassed';

  @override
  String get signalPathReplayGain => 'ReplayGain';

  @override
  String get signalPathIdle => 'No audio playing';

  @override
  String get signalPathLimiter => 'True Peak Limiter';

  @override
  String get signalPathCrossfeed => 'Crossfeed';

  @override
  String get signalPathGraphicEq => '10-Band EQ';

  @override
  String signalPathParametricEq(int count) {
    return 'Parametric EQ ($count bands)';
  }

  @override
  String get signalPathBalance => 'Balance';

  @override
  String get signalPathTempoPitch => 'Speed & Pitch';

  @override
  String get signalPathSkipSilence => 'Skip Silence';

  @override
  String get signalPathSystemDefaultDevice => 'System Default';

  @override
  String get creditsComposer => 'Composer';

  @override
  String get creditsWork => 'Work';

  @override
  String get creditsMovement => 'Movement';

  @override
  String get creditsAlbumArtist => 'Album Artist';

  @override
  String get creditsYear => 'Year';

  @override
  String get creditsGenre => 'Genre';

  @override
  String get creditsPlayCount => 'Play Count';

  @override
  String get creditsFilePath => 'File Path';

  @override
  String get creditsCopyPath => 'Copy Path';

  @override
  String get creditsPathCopied => 'Path copied';

  @override
  String get settingsRememberLastView => 'Restore last view on startup';

  @override
  String get settingsRememberLastViewHint =>
      'Reopen the last visited tab and folder instead of starting on Home';

  @override
  String get paneResizeSidebarHint =>
      'Resize navigation sidebar (double-click to reset)';

  @override
  String get paneResizeFolderTreeHint =>
      'Resize folder tree pane (double-click to reset)';

  @override
  String get paneResizeContextPanelHint =>
      'Resize side panel (double-click to reset)';

  @override
  String folderExpandAction(String name) {
    return 'Expand $name';
  }

  @override
  String folderCollapseAction(String name) {
    return 'Collapse $name';
  }

  @override
  String nowPlayingSeekToLyricLine(String timestamp) {
    return 'Seek to $timestamp';
  }

  @override
  String get nowPlayingLyricsTimingOffset => 'Lyrics timing offset';

  @override
  String get homeRecentlyAddedAlbums => 'Recently Added Albums';

  @override
  String get homeRecentlyAddedSongs => 'Recently Added Songs';

  @override
  String get homeQuickDownloaded => 'Downloaded';

  @override
  String get librarySelectAll => 'Select All';

  @override
  String get libraryDeselectAll => 'Deselect All';

  @override
  String libraryBatchSelectCapped(int count) {
    return 'Selected the first $count songs (batch limit)';
  }

  @override
  String libraryBatchFavorited(int count) {
    return 'Added $count songs to favorites';
  }

  @override
  String libraryBatchUnfavorited(int count) {
    return 'Removed $count songs from favorites';
  }

  @override
  String libraryBatchQueuedDownloads(int count) {
    return 'Queued $count songs for offline download';
  }

  @override
  String get libraryBatchAlreadyDownloaded =>
      'Selected songs are already available offline';

  @override
  String get settingsAutoSkipUnplayable => 'Auto-skip unplayable tracks';

  @override
  String get settingsAutoSkipUnplayableHint =>
      'Automatically advance to the next playable track when a file is missing or fails to open';

  @override
  String playerSkippedUnplayableTrack(Object title) {
    return 'Skipped unplayable track: $title';
  }

  @override
  String get playerSkippedUnplayableTrackGeneric =>
      'Skipped an unplayable track';

  @override
  String get eqCategoryStyles => 'Sound Styles';

  @override
  String get eqCategoryHeadphones => 'Headphones';

  @override
  String get eqPresetFlat => 'Flat';

  @override
  String get eqPresetPop => 'Pop';

  @override
  String get eqPresetRock => 'Rock';

  @override
  String get eqPresetJazz => 'Jazz';

  @override
  String get eqPresetElectronic => 'Electronic';

  @override
  String get eqPresetVocal => 'Vocal';

  @override
  String get eqPresetBassBoost => 'Bass Boost';

  @override
  String get eqPresetClassical => 'Classical';

  @override
  String get eqPresetAcoustic => 'Acoustic';

  @override
  String get eqPresetLateNight => 'Late Night';

  @override
  String get eqStylePopDesc =>
      'Full low-mids and crisp vocal presence for modern pop';

  @override
  String get eqStyleRockDesc =>
      'Punchy drums and forward guitars with cleaner mids';

  @override
  String get eqStyleJazzDesc =>
      'Warm upright bass and smooth brass highs with instrument separation';

  @override
  String get eqStyleElectronicDesc =>
      'Deep sub-bass extension and sparkling synth harmonics';

  @override
  String get eqStyleVocalDesc =>
      'Focused vocal clarity with tamed rumble and sibilance';

  @override
  String get eqStyleBassBoostDesc =>
      'Strong sub and mid-bass punch while keeping vocals clear';

  @override
  String get eqStyleClassicalDesc =>
      'Wide soundstage and natural string air for dynamic music';

  @override
  String get eqStyleAcousticDesc =>
      'Warm wooden resonance and crisp string transients';

  @override
  String get eqStyleLateNightDesc =>
      'Gentle low-volume loudness contour with softer upper mids';

  @override
  String get librarySortReleaseYear => 'Release Year';

  @override
  String get librarySortFileModified => 'File Modified';

  @override
  String get historyRemoveFromHistory => 'Remove from history';

  @override
  String get historyRemovedTrack => 'Removed from playback history';

  @override
  String get historyClearAll => 'Clear history';

  @override
  String get historyClearAllConfirm =>
      'Remove all tracks from playback history? Your favorites, ratings, and playlists will not be affected.';

  @override
  String get historyCleared => 'Playback history cleared';

  @override
  String get settingsListDensity => 'List density';

  @override
  String get settingsListDensityHint =>
      'Adjust row spacing in track and queue lists without shrinking text size';

  @override
  String get settingsListDensityComfortable => 'Comfortable';

  @override
  String get settingsListDensityCompact => 'Compact';

  @override
  String get localFileShowInExplorer => 'Show in Explorer';

  @override
  String get localFileRevealInFinder => 'Reveal in Finder';

  @override
  String get localFileShowInFileManager => 'Show in File Manager';

  @override
  String get localFileShowFolderInExplorer => 'Show Folder in Explorer';

  @override
  String get localFileRevealFolderInFinder => 'Reveal Folder in Finder';

  @override
  String get localFileShowFolderInFileManager => 'Show Folder in File Manager';

  @override
  String get localFileLocateInLibraryFolder => 'Locate in Library Folder';

  @override
  String get localFileDeleteFromDisk => 'Delete File from Disk…';

  @override
  String get localFileBatchDelete => 'Delete Local Files…';

  @override
  String get localFileMissingOnDisk => 'File not found on disk';

  @override
  String get localFileRevealFailed => 'Could not open the file manager';

  @override
  String get localFileFolderNotFound =>
      'Could not find this track\'s folder in the library';

  @override
  String get localFileNotLocal => 'Only local files can be deleted from disk';

  @override
  String get localFileDeleteBlockedTitle => 'Cannot Delete This File';

  @override
  String get localFileDeleteBlockedCue =>
      'This track comes from a CUE disc image. Deleting it would affect the whole album image and other tracks.';

  @override
  String localFileDeleteBlockedShared(int count) {
    return 'This audio file is shared by $count tracks. Remove the split references before deleting.';
  }

  @override
  String get localFileDeleteBlockedGeneric =>
      'This file cannot be deleted safely right now.';

  @override
  String get localFileDeleteTitle => 'Delete Local File?';

  @override
  String localFileDeleteOtherSourcesNote(int count) {
    return 'Only this local file copy will be deleted. $count other source(s) remain in your library.';
  }

  @override
  String get localFileDeleteNowPlayingNote =>
      'This track is currently playing. Playback will advance or stop.';

  @override
  String get localFileMoveToTrash => 'Move to Trash';

  @override
  String get localFileMoveToRecycleBin => 'Move to Recycle Bin';

  @override
  String get localFileTrashHint =>
      'You can restore the file later from the system Trash.';

  @override
  String get localFileRecycleBinHint =>
      'You can restore the file later from the Recycle Bin.';

  @override
  String get localFilePermanentDeleteWarning =>
      'This will permanently delete the file from disk and cannot be undone.';

  @override
  String get localFileConfirmTrash => 'Move to Trash';

  @override
  String get localFileConfirmRecycleBin => 'Move to Recycle Bin';

  @override
  String get localFileConfirmDeletePermanently => 'Delete Permanently';

  @override
  String localFileTrashed(String title) {
    return 'Moved \"$title\" to Trash';
  }

  @override
  String localFileRecycled(String title) {
    return 'Moved \"$title\" to Recycle Bin';
  }

  @override
  String localFileDeleted(String title) {
    return 'Deleted \"$title\" from disk';
  }

  @override
  String localFileDeleteFailed(String error) {
    return 'Failed to delete file: $error';
  }

  @override
  String localFileInspectFailed(String error) {
    return 'Could not inspect local file: $error';
  }

  @override
  String get localFileBatchDeleteTitle => 'Delete Local Files?';

  @override
  String localFileBatchDeleteSummary(int count, String size) {
    return 'Ready to delete $count local file(s) ($size).';
  }

  @override
  String localFileBatchDeleteSkipped(int count) {
    return '$count item(s) will be skipped (CUE, shared, remote, or missing).';
  }

  @override
  String get localFileBatchDeleteNone =>
      'No deletable local files in the selection.';

  @override
  String get localFileBatchDeleting => 'Deleting local files…';

  @override
  String localFileBatchTrashedResult(int deleted, int skipped) {
    return 'Moved $deleted file(s) to Trash, skipped $skipped.';
  }

  @override
  String localFileBatchRecycledResult(int deleted, int skipped) {
    return 'Moved $deleted file(s) to Recycle Bin, skipped $skipped.';
  }

  @override
  String localFileBatchDeletedResult(int deleted, int skipped) {
    return 'Deleted $deleted file(s) from disk, skipped $skipped.';
  }

  @override
  String get localFileRescanSource => 'Rescan Source';

  @override
  String localFileRescanStarted(String name) {
    return 'Rescan started for \"$name\"';
  }

  @override
  String localFileRescanFailed(String error) {
    return 'Failed to rescan source: $error';
  }

  @override
  String get cmdPaletteShowCurrentTrackInFileManager =>
      'Show Current Track in File Manager';

  @override
  String get cmdPaletteLocateCurrentTrackInFolder =>
      'Locate Current Track in Library Folder';

  @override
  String get settingsFontScale => 'Font size';

  @override
  String get settingsFontScaleHint =>
      'Scale interface text from 70% to 200% on top of the system setting';

  @override
  String get settingsFontScaleReset => 'Reset 100%';

  @override
  String get settingsFontScalePreviewTitle => 'Moonlight on the Sea';

  @override
  String get settingsFontScalePreviewSubtitle => 'Lekis · Nocturne Sessions';

  @override
  String get sourcesSyncTooltip =>
      'Sync liked tracks, playlists & play history across devices (use Rescan to refresh music files)';

  @override
  String get sourcesNotFound => 'This source is no longer available';

  @override
  String syncReportReadOnlyPulled(int pulled, int applied) {
    return 'Read-only share (upload skipped): pulled $pulled · applied $applied';
  }

  @override
  String syncReportReadOnlyPulledPending(int pulled, int applied, int pending) {
    return 'Read-only share (upload skipped, $pending local pending): pulled $pulled · applied $applied';
  }

  @override
  String syncReportReadOnlyNoRemoteLogs(int pending) {
    return 'Read-only share: upload skipped ($pending local pending) · no remote device sync logs found';
  }

  @override
  String get syncReportReadOnlyNoRemoteLogsClean =>
      'Read-only share: upload skipped · no remote device sync logs found';

  @override
  String syncReportReadOnlyUpToDate(int pending) {
    return 'Read-only share: upload skipped ($pending local pending) · already up to date';
  }

  @override
  String get syncReportReadOnlyUpToDateClean =>
      'Read-only share: upload skipped · already up to date';

  @override
  String get syncReportNoRemoteLogs =>
      'No remote device sync logs found on this share (use Rescan to refresh music files)';

  @override
  String get syncReportUpToDate => 'Already up to date (no new changes)';

  @override
  String get queueStashSectionTitle => 'Saved Queues';

  @override
  String get queueStashSheetTitle => 'Queue Sessions';

  @override
  String get queueStashManage => 'Manage';

  @override
  String get queueStashSaveCurrent => 'Save Queue Session';

  @override
  String get queueStashSaveAction => 'Save';

  @override
  String queueStashUpdateActive(String name) {
    return 'Update \"$name\"';
  }

  @override
  String get queueStashSaveAsNew => 'Save as New Copy';

  @override
  String get queueStashNewEmptyQueue => 'New Empty Queue';

  @override
  String get queueStashNewQueueConfirmBody =>
      'Your current queue is unsaved. Save it as a session first, or clear it to start fresh.';

  @override
  String get queueStashSaveAndStartNew => 'Save & Start New';

  @override
  String get queueStashDiscardAndStartNew => 'Start Empty';

  @override
  String queueStashUnsavedCount(int count) {
    return 'Unsaved Queue · $count saved';
  }

  @override
  String get queueStashUnsaved => 'Unsaved Queue';

  @override
  String get queueStashActiveBadge => 'Active';

  @override
  String get queueStashResume => 'Resume';

  @override
  String get queueStashLoadPaused => 'Load Paused';

  @override
  String get queueStashOverwriteWithCurrent => 'Overwrite with Current';

  @override
  String get queueStashOverwriteConfirmTitle => 'Overwrite Session?';

  @override
  String queueStashOverwriteConfirmBody(String name) {
    return 'Replace \"$name\" with your current queue and playback position?';
  }

  @override
  String get queueStashRename => 'Rename';

  @override
  String get queueStashRenameTitle => 'Rename Queue Session';

  @override
  String get queueStashDeleteConfirmTitle => 'Delete Queue Session?';

  @override
  String queueStashDeleteConfirmBody(String name) {
    return 'Remove \"$name\"? Your library tracks and current playback will not be affected.';
  }

  @override
  String get queueStashNameLabel => 'Session Name';

  @override
  String get queueStashNameEmpty => 'Please enter a name';

  @override
  String get queueStashEmptyTitle => 'No saved queue sessions yet';

  @override
  String get queueStashEmptyDetail =>
      'Save your current queue to bookmark its tracks, order, and playback position for 1-click resume.';

  @override
  String queueStashSwitched(String name) {
    return 'Switched to \"$name\"';
  }

  @override
  String queueStashLoadedPaused(String name) {
    return 'Loaded \"$name\" (paused)';
  }

  @override
  String queueStashDroppedMissing(int count) {
    return '$count unavailable tracks skipped';
  }

  @override
  String get queueStashSavePrevious => 'Save previous';

  @override
  String get queueStashPreviousDefaultName => 'Previous Queue';

  @override
  String get queueStashDefaultPrefix => 'Queue';

  @override
  String queueStashSaved(String name) {
    return 'Saved queue session \"$name\"';
  }

  @override
  String queueStashUpdated(String name) {
    return 'Updated queue session \"$name\"';
  }

  @override
  String queueStashSavedPrevious(String name) {
    return 'Saved previous queue as \"$name\"';
  }

  @override
  String get queueStashStartedNew => 'Started a new empty queue';

  @override
  String queueStashSavedAndStartedNew(String name) {
    return 'Saved \"$name\" and started a new queue';
  }

  @override
  String queueStashDeleted(String name) {
    return 'Deleted queue session \"$name\"';
  }

  @override
  String queueStashRenamed(String name) {
    return 'Renamed to \"$name\"';
  }

  @override
  String queueStashActionFailed(String error) {
    return 'Queue session action failed: $error';
  }

  @override
  String get queueStashBarTooltip => 'Switch or manage queue sessions';

  @override
  String get queueStashQuickSaveTooltip => 'Save current queue session';

  @override
  String get queueStashMoreActions => 'Session actions';

  @override
  String get queueStashCurrentQueueEmpty => 'Current queue is empty';

  @override
  String get queueStashUnsupportedTracks =>
      'Temporary or external tracks cannot be saved as a queue session';

  @override
  String get queueStashErrNotFound => 'Queue session not found';

  @override
  String get queueStashErrNoPreviousQueue =>
      'No previous unsaved queue is available to save';

  @override
  String get queueStashErrAllTracksRemoved =>
      'All tracks in this queue session have been removed from the library';

  @override
  String get queueStashErrSpatialMemberActive =>
      'Leave the spatial soundfield before switching queues';

  @override
  String queueStashErrLimitReached(int limit) {
    return 'Reached the maximum of $limit saved queue sessions; delete an old one first';
  }

  @override
  String queueStashErrNameTooLong(int max) {
    return 'Session name cannot exceed $max characters';
  }

  @override
  String get sourcesAuthApiKey => 'API Key';

  @override
  String get sourcesAuthUsernamePassword => 'Username & Password';

  @override
  String get sourcesPasswordLoginNotice =>
      'Signs in once to obtain an access token. Your password is never saved.';
}
