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
  String get settingsWriteEnrichSidecars => 'Save Enrichment to Source Folders';

  @override
  String get settingsSidecarBackfillNow =>
      'Export Existing Enrichment to Folders Now';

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
      'Sync favorites, playlists & history via NAS or shared folder';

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
      'Add a shared folder in Sources first, then select it here.';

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
      'Favorites, 1–5 star ratings, playlists, play counts, lyrics offsets & tag overrides; audio files and local settings stay per-device.';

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
      'Starts with http:// or https://, or paste M3U/PLS playlist text.';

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
      'Public API mirrors rotate automatically if blocked.';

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
      'The package must contain plugin.json at its root or inside a single top-level folder.';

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
      'Plugins add extra lyrics, artwork, or source providers.';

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
  String get pluginDirectory => 'Directory';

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
      'You can also drop plugin folders or .zip files here for next launch.';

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
  String get podcastEyebrow => 'PODCASTS';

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
      'Tap a device to transfer playback, or tap Remote to control it without transferring.';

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
  String get connectUpNext => 'Up Next';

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
      'Open Lekis on another device on the same LAN to build a stereo or surround group.';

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
      'A UTF-8 .xspf (XML) file that keeps artist/title for importing into other players.';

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
      'Pull playlists from your media server and link them for two-way sync.';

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
    return 'Creates \"$name\" on the selected server and links it for two-way sync (tracks from that server only).';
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
      'Bypasses the system mixer and sends the original sample rate and bit depth to the USB DAC (uses Android 14+ bit-perfect mixer when available, or direct USB Audio UAC1/UAC2 driver). While active, player volume, ReplayGain, EQ and crossfade are bypassed and gapless playback is unavailable.';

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
      'Volume, ReplayGain, EQ and crossfade are bypassed; gapless is unavailable.';

  @override
  String get settingsUsbMixerDefaultNote =>
      'Locked to the file sample rate. Volume, ReplayGain, EQ and crossfade are bypassed in the player. This phone did not advertise bit-perfect passthrough, so system volume may still apply.';

  @override
  String get settingsUsbResampledNote =>
      'This track\'s sample rate is not in the device list, so playback is locked to an integer multiple and resampled. Volume and EQ still apply. This is not bit-perfect.';

  @override
  String get settingsUsbRateLockedNote =>
      'Locked to a sample rate the device lists, through the normal mixer. Volume and EQ still apply. This is not bit-perfect.';

  @override
  String get settingsUsbRateLockReadyNote =>
      'This device did not advertise a bit-perfect mixer. Playback still locks the DAC to the track rate, or to an integer multiple of it.';

  @override
  String get settingsUsbPermissionNote =>
      'Grant USB access in the system prompt for direct bit-perfect output (uses your DAC\'s hardware volume; toggle off and on again to re-prompt if dismissed). While waiting, rate-locked system output is used as fallback.';

  @override
  String get settingsGapless => 'Gapless Playback';

  @override
  String get settingsVideo => 'Video Playback';

  @override
  String get settingsVideoHint =>
      'Show “Watch video” in track menus. The official Video Playback plugin is on by default; turn it off to hide the entry.';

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
      'Normalize loudness using ReplayGain tags: Track levels every song, Album preserves dynamics';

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
      'Automatically pause playback when time is up (this device only).';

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
  String get settingsLanguageHint =>
      'Switch interface language immediately (Chinese / English)';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsNowPlayingStyle => 'Now Playing Style';

  @override
  String get settingsNowPlayingStyleHint =>
      'Choose the Now Playing visual: classic cover, spinning vinyl with tonearm, or cassette';

  @override
  String get settingsNowPlayingCover => 'Cover';

  @override
  String get settingsNowPlayingVinyl => 'Vinyl';

  @override
  String get settingsNowPlayingCassette => 'Cassette';

  @override
  String get settingsTabBarStyle => 'Display Style';

  @override
  String get settingsTabBarStyleHint =>
      'Liquid Glass gives floating chrome translucent highlights and spring motion; Flat is crisp and lighter.';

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
      'Show translations / romanisation under the original lines when present; turn off to show only the original text';

  @override
  String get settingsLyricsDialButton => 'Show track dial button';

  @override
  String get settingsLyricsDialButtonHint =>
      'Show the track dial entry in the top-right corner of Now Playing (hidden by default)';

  @override
  String get settingsLyricsSourceBadge => 'Show lyrics source';

  @override
  String get settingsLyricsSourceBadgeHint =>
      'Show the source and format at the bottom-left of the lyrics, e.g. “Online · LRC” (hidden by default)';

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
      'Show Lekis in the Windows notification area with playback controls.';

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
      'Combine identical songs from different sources into one entry (manually split tracks stay separate).';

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
      'Save cover.jpg, matching .lrc, and .lekis-meta.json (tag overrides, lyrics offset & miss cache) beside files so other devices reuse them. Read-only shares and media servers are skipped';

  @override
  String get settingsSidecarBackfillDone =>
      'Enabled · Covers, lyrics & .lekis-meta.json save beside files automatically; existing items exported';

  @override
  String get settingsSidecarBackfillPending =>
      'Enabled · Existing enrichment will be exported in the background (offline NAS retries next launch)';

  @override
  String get settingsSidecarBackfillNowHint =>
      'Write already-fetched covers, lyrics, and tag overrides to writable local and NAS folders for other devices';

  @override
  String get settingsSidecarBackfillStarted =>
      'Background sidecar export started; read-only shares are skipped automatically';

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
      'Save the zip, then drag it into the GitHub issue attachment box.';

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
      'Inspired by Lekismon (レキスモン) and the Rex rabbit — crafted to feel swift, lightweight, and luminous.';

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
      'Select a source on the left to inspect, or add a new one.';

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
  String get sourcesSyncNow => 'Sync Now';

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
      'Home NAS, computer shares, or Navidrome / Jellyfin / Plex servers.';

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
      'Enter host & credentials (or Guest), then tap \"List Shares\" to pick.';

  @override
  String get sourcesExportsHint =>
      'Enter host, then tap \"List Exports\" to pick.';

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
  String get sourcesFieldUsername => 'Username';

  @override
  String get sourcesFieldPassword => 'Password';

  @override
  String get sourcesFieldApiKey => 'API Key';

  @override
  String get sourcesFieldApiKeyHint =>
      'Create in Jellyfin Dashboard → API Keys';

  @override
  String get sourcesFieldPlexTokenHint =>
      'Found in Plex Web → Get Info → View XML';

  @override
  String get sourcesGuest => 'Connect as Guest';

  @override
  String get sourcesGuestHint => 'Enable if the share requires no login';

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
  String get sourcesErrCancelled => 'Cancelled';

  @override
  String get sourcesErrRateLimited => 'Rate limited; try again later';

  @override
  String get sourcesErrInternal => 'Unexpected internal error';

  @override
  String get sourcesErrUnknown => 'Operation failed';
}
