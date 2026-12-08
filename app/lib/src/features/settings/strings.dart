// 设置页全部文案（中英双语，简体中文默认，切至 English 实时生效）。

import '../../l10n/app_l10n.dart';

abstract final class SettingsStrings {
  static String get title => L10n.arb.settingsTitle;

  // 顶层结构：分组 + 进入下一级的行。
  static String get groupMusic => L10n.arb.settingsGroupMusic;
  static String get groupGeneral => L10n.arb.settingsGroupGeneral;
  static String get groupMore => L10n.arb.settingsGroupMore;
  static String get playbackHint =>
      L10n.arb.settingsPlaybackHint;
  static String get appearanceHint => L10n.arb.settingsAppearanceHint;
  static String get appearanceHintDesktop =>
      L10n.arb.settingsAppearanceHintDesktop;
  static String get searchHint => L10n.arb.settingsSearchHint;
  static String get searchEmpty => L10n.arb.settingsSearchEmpty;
  static String get lyrics => L10n.arb.settingsLyrics;
  static String get lyricsHint =>
      L10n.arb.settingsLyricsHint;
  static String get organize => L10n.arb.settingsOrganize;
  static String get organizeHint =>
      L10n.arb.settingsOrganizeHint;
  static String get advanced => L10n.arb.settingsAdvanced;
  static String get advancedHint => L10n.arb.settingsAdvancedHint;
  static String get pluginsHint => L10n.arb.settingsPluginsHint;
  static String get aboutHint =>
      L10n.arb.settingsAboutHint;
  static String sourcesCount(int n) =>
      L10n.tr('$n 个音源', n == 1 ? '1 source' : '$n sources');
  static String get sourcesNone =>
      L10n.arb.settingsSourcesNone;
  static String get setupTitle => L10n.arb.settingsSetupTitle;
  static String get setupBody => L10n.arb.settingsSetupBody;
  static String get setupAction => L10n.arb.settingsSetupAction;
  static String get normalize => L10n.arb.settingsNormalize;
  static String get normalizeHint => L10n.arb.settingsNormalizeHint;
  static String get audioOutput => L10n.arb.settingsAudioOutput;
  static String get servicesGroup => L10n.arb.settingsServicesGroup;
  static String get scrobbleHint => L10n.arb.settingsScrobbleHint;
  static String get dataGroup => L10n.arb.settingsDataGroup;

  static String get playback => L10n.arb.settingsPlayback;
  static String get outputDevice => L10n.arb.settingsOutputDevice;
  static String get systemDefault => L10n.arb.settingsSystemDefault;
  static String defaultSuffix(String name) =>
      L10n.arb.settingsDefaultSuffix(name);
  static String get noDevices =>
      L10n.arb.settingsNoDevices;
  static String get refreshDevices => L10n.arb.settingsRefreshDevices;
  static String get outputMode => L10n.arb.settingsOutputMode;
  static String get modeShared => L10n.arb.settingsModeShared;
  static String get modeExclusive => L10n.arb.settingsModeExclusive;
  static String get modeSharedHint => L10n.arb.settingsModeSharedHint;
  static String get modeExclusiveHint => L10n.arb.settingsModeExclusiveHint;
  static String get exclusiveUnsupported =>
      L10n.arb.settingsExclusiveUnsupported;

  // USB DAC 比特完美直出（Android 14+）。
  static String get usbBitPerfect =>
      L10n.arb.settingsUsbBitPerfect;
  static String get usbBitPerfectHint => L10n.arb.settingsUsbBitPerfectHint;
  static String get usbStatus => L10n.arb.settingsUsbStatus;
  static String get usbStatusUnavailable =>
      L10n.arb.settingsUsbStatusUnavailable;
  static String get usbStatusNoDevice => L10n.arb.settingsUsbStatusNoDevice;
  static String usbStatusOldAndroid(int sdk) => L10n.arb.settingsUsbStatusOldAndroid(sdk);
  static String usbStatusUnsupported(String device) => L10n.arb.settingsUsbStatusUnsupported(device);
  static String usbStatusFormatFallback(
    String device,
    String format,
  ) => L10n.tr(
    '$device 不支持本曲格式（$format），本曲使用普通输出',
    '$device does not support this track\'s format ($format); using normal output for it',
  );
  static String usbStatusReady(String device) => L10n.arb.settingsUsbStatusReady(device);
  static String usbStatusActive(String device, String format) =>
      L10n.arb.settingsUsbStatusActive(device, format);
  static String usbStatusFailed(String reason) => L10n.arb.settingsUsbStatusFailed(reason);
  static String get usbUnknownDevice => L10n.arb.settingsUsbUnknownDevice;
  static String usbContainer(int bits) =>
      L10n.arb.settingsUsbContainer(bits);
  static String get usbBypassedNote => L10n.arb.settingsUsbBypassedNote;
  static String get usbMixerDefaultNote => L10n.arb.settingsUsbMixerDefaultNote;
  static String get usbResampledNote => L10n.arb.settingsUsbResampledNote;
  static String get usbRateLockedNote => L10n.arb.settingsUsbRateLockedNote;
  static String get usbRateLockReadyNote => L10n.arb.settingsUsbRateLockReadyNote;
  static String get usbPermissionNote => L10n.arb.settingsUsbPermissionNote;
  static String get gapless => L10n.arb.settingsGapless;
  static String get video => L10n.arb.settingsVideo;
  static String get videoHint => L10n.arb.settingsVideoHint;
  static String get gaplessHint => L10n.arb.settingsGaplessHint;
  static String get crossfade => L10n.arb.settingsCrossfade;
  static String get crossfadeHint => L10n.arb.settingsCrossfadeHint;
  static String get crossfadeOff => L10n.arb.settingsCrossfadeOff;
  static String crossfadeSeconds(int s) => L10n.arb.settingsCrossfadeSeconds(s);
  static String get crossfadeSmartSilence =>
      L10n.arb.settingsCrossfadeSmartSilence;
  static String get crossfadeSmartSilenceHint => L10n.arb.settingsCrossfadeSmartSilenceHint;
  static String get replayGain => L10n.arb.settingsReplayGain;
  static String get replayGainHint => L10n.arb.settingsReplayGainHint;
  static String get rgTrack => L10n.arb.settingsRgTrack;
  static String get rgAlbum => L10n.arb.settingsRgAlbum;
  static String get rgOff => L10n.arb.settingsRgOff;
  static String get sleepTimer => L10n.arb.settingsSleepTimer;
  static String get sleepTimerHint => L10n.arb.settingsSleepTimerHint;

  static String get appearance => L10n.arb.settingsAppearance;
  static String get theme => L10n.arb.settingsTheme;
  static String get themeSystem => L10n.arb.settingsThemeSystem;
  static String get themeLight => L10n.arb.settingsThemeLight;
  static String get themeDark => L10n.arb.settingsThemeDark;
  static String get themeOled => L10n.arb.settingsThemeOled;
  static String get accentColor => L10n.arb.settingsAccentColor;
  static String get accentColorHint => L10n.arb.settingsAccentColorHint;
  static String get themeOledHint =>
      L10n.arb.settingsThemeOledHint;
  static String get language => L10n.arb.settingsLanguage;
  static String get languageHint => L10n.arb.settingsLanguageHint;
  static String get languageSystem => L10n.arb.settingsLanguageSystem;
  static String get languageZh => '简体中文';
  static String get languageEn => 'English';
  static String get nowPlayingStyle => L10n.arb.settingsNowPlayingStyle;
  static String get nowPlayingStyleHint => L10n.arb.settingsNowPlayingStyleHint;
  static String get nowPlayingCover => L10n.arb.settingsNowPlayingCover;
  static String get nowPlayingVinyl => L10n.arb.settingsNowPlayingVinyl;
  static String get nowPlayingCassette => L10n.arb.settingsNowPlayingCassette;
  static String get tabBarStyle => L10n.arb.settingsTabBarStyle;
  static String get tabBarStyleHint => L10n.arb.settingsTabBarStyleHint;
  static String get tabBarLiquid => L10n.arb.settingsTabBarLiquid;
  static String get tabBarLiquidHint =>
      L10n.arb.settingsTabBarLiquidHint;
  static String get tabBarFlat => L10n.arb.settingsTabBarFlat;
  static String get tabBarFlatHint =>
      L10n.arb.settingsTabBarFlatHint;
  static String get navBarPosition => L10n.arb.settingsNavBarPosition;
  static String get navBarPositionHint => L10n.arb.settingsNavBarPositionHint;
  static String get navBarBottom => L10n.arb.settingsNavBarBottom;
  static String get navBarLeft => L10n.arb.settingsNavBarLeft;
  static String get navBarRight => L10n.arb.settingsNavBarRight;
  static String get lyricsStage => L10n.arb.settingsLyricsStage;
  static String get styleEnsemble => L10n.arb.settingsStyleEnsemble;
  static String get lyricsPresets => L10n.arb.settingsLyricsPresets;
  static String get lyricsStageHint => L10n.arb.settingsLyricsStageHint;
  static String get styleClassic => L10n.arb.settingsStyleClassic;
  static String get styleFlow => L10n.arb.settingsStyleFlow;
  static String get styleSteps => L10n.arb.settingsStyleSteps;
  static String get styleTilt => L10n.arb.settingsStyleTilt;
  static String get styleFacing => L10n.arb.settingsStyleFacing;
  static String get lyricsSparks => L10n.arb.settingsLyricsSparks;
  static String get lyricsSparksHint => L10n.arb.settingsLyricsSparksHint;
  static String get lyricsRuby => L10n.arb.settingsLyricsRuby;
  static String get lyricsRubyHint => L10n.arb.settingsLyricsRubyHint;
  static String get lyricsFontSize => L10n.arb.settingsLyricsFontSize;
  static String get lyricsFontSizeHint => L10n.arb.settingsLyricsFontSizeHint;
  static String get lyricsFontSmall => L10n.arb.settingsLyricsFontSmall;
  static String get lyricsFontNormal => L10n.arb.settingsLyricsFontNormal;
  static String get lyricsFontLarge => L10n.arb.settingsLyricsFontLarge;
  static String get lyricsFontXLarge => L10n.arb.settingsLyricsFontXLarge;
  static String get lyricsTranslation =>
      L10n.arb.settingsLyricsTranslation;
  static String get lyricsTranslationHint => L10n.arb.settingsLyricsTranslationHint;
  static String get lyricsDialButton =>
      L10n.arb.settingsLyricsDialButton;
  static String get lyricsDialButtonHint => L10n.arb.settingsLyricsDialButtonHint;
  static String get lyricsSourceBadge =>
      L10n.arb.settingsLyricsSourceBadge;
  static String get lyricsSourceBadgeHint => L10n.arb.settingsLyricsSourceBadgeHint;
  static String get lyricsOffsetBar =>
      L10n.arb.settingsLyricsOffsetBar;
  static String get lyricsOffsetBarHint => L10n.arb.settingsLyricsOffsetBarHint;
  static String get rubyOff => L10n.arb.settingsRubyOff;
  static String get rubyPlain => L10n.arb.settingsRubyPlain;
  static String get rubyTone => L10n.arb.settingsRubyTone;
  static String get rubyToneNum => L10n.arb.settingsRubyToneNum;
  static String get rubyKana => L10n.arb.settingsRubyKana;
  static String get rubyRomaji => L10n.arb.settingsRubyRomaji;

  static String get system => L10n.arb.settingsSystem;
  static String get desktopTrayEnabled => L10n.arb.settingsDesktopTrayEnabled;
  static String get desktopTrayEnabledHint => L10n.arb.settingsDesktopTrayEnabledHint;
  static String get desktopTrayCloseToTray =>
      L10n.arb.settingsDesktopTrayCloseToTray;
  static String get desktopTrayCloseToTrayHint => L10n.arb.settingsDesktopTrayCloseToTrayHint;
  static String get desktopTrayNeedsIcon => L10n.arb.settingsDesktopTrayNeedsIcon;

  static String get library => L10n.arb.settingsLibrary;
  static String get sources => L10n.arb.settingsSources;
  static String get sourcesHint => L10n.arb.settingsSourcesHint;
  static String get enrichReview => L10n.arb.settingsEnrichReview;
  static String get enrichReviewHint =>
      L10n.arb.settingsEnrichReviewHint;
  static String get libraryHealth => L10n.arb.settingsLibraryHealth;
  static String get libraryHealthHint => L10n.arb.settingsLibraryHealthHint;
  static String get unifiedAutoMerge =>
      L10n.arb.settingsUnifiedAutoMerge;
  static String get unifiedAutoMergeHint => L10n.arb.settingsUnifiedAutoMergeHint;
  static String get unifiedMergeNow =>
      L10n.arb.settingsUnifiedMergeNow;
  static String get unifiedMergeNowHint => L10n.arb.settingsUnifiedMergeNowHint;
  static String get unifiedMergeDialogTitle =>
      L10n.arb.settingsUnifiedMergeDialogTitle;
  static String get unifiedMergeDialogBody => L10n.arb.settingsUnifiedMergeDialogBody;
  static String get unifiedMergeQuick => L10n.arb.settingsUnifiedMergeQuick;
  static String get unifiedMergeQuickHint => L10n.arb.settingsUnifiedMergeQuickHint;
  static String get unifiedMergeFingerprint =>
      L10n.arb.settingsUnifiedMergeFingerprint;
  static String get unifiedMergeFingerprintHint => L10n.arb.settingsUnifiedMergeFingerprintHint;
  static String get unifiedMergeRunning =>
      L10n.arb.settingsUnifiedMergeRunning;
  static String unifiedMergeDone(int groups, int tracks, int fingerprinted) =>
      L10n.tr(
        fingerprinted > 0
            ? '已合并 $groups 组（$tracks 条冗余记录），计算 $fingerprinted 个音频指纹'
            : '已合并 $groups 组（$tracks 条冗余记录）',
        fingerprinted > 0
            ? 'Merged $groups groups ($tracks duplicates), fingerprinted $fingerprinted files'
            : 'Merged $groups groups ($tracks duplicates)',
      );
  static String get unifiedMergeNone =>
      L10n.arb.settingsUnifiedMergeNone;

  static String get storageSection => L10n.arb.settingsStorageSection;
  static String get storage => L10n.arb.settingsStorage;
  static String get storageHint => L10n.arb.settingsStorageHint;
  static String get storageTotalUsed => L10n.arb.settingsStorageTotalUsed;
  static String get storageBreakdown => L10n.arb.settingsStorageBreakdown;
  static String get storageStreamCacheSection =>
      L10n.arb.settingsStorageStreamCacheSection;
  static String get storageStreamCacheLimit =>
      L10n.arb.settingsStorageStreamCacheLimit;
  static String get storageStreamCacheLimitHint => L10n.arb.settingsStorageStreamCacheLimitHint;
  static String get storageLimitOff => L10n.arb.settingsStorageLimitOff;
  static String get storageCategoryArtwork => L10n.arb.settingsStorageCategoryArtwork;
  static String get storageCategoryStreamCache =>
      L10n.arb.settingsStorageCategoryStreamCache;
  static String get storageCategoryOffline => L10n.arb.settingsStorageCategoryOffline;
  static String get storageCategoryOther => L10n.arb.settingsStorageCategoryOther;
  static String get storageCategoryDatabase => L10n.arb.settingsStorageCategoryDatabase;
  static String get storageDatabaseHint =>
      L10n.arb.settingsStorageDatabaseHint;
  static String get storageClear => L10n.arb.settingsStorageClear;
  static String get storageClearAllCaches =>
      L10n.arb.settingsStorageClearAllCaches;
  static String get storageClearAllCachesHint => L10n.arb.settingsStorageClearAllCachesHint;
  static String storageCleared(String size) =>
      L10n.arb.settingsStorageCleared(size);
  static String get storageConfirmOfflineTitle =>
      L10n.arb.settingsStorageConfirmOfflineTitle;
  static String get storageConfirmOfflineBody => L10n.arb.settingsStorageConfirmOfflineBody;
  static String storageTracksCount(int n) =>
      L10n.tr('$n 首曲目', n == 1 ? '1 track' : '$n tracks');
  static String storageFilesCount(int n) =>
      L10n.tr('$n 个文件', n == 1 ? '1 file' : '$n files');
  static String storageMemoryCacheHint(String mem) =>
      L10n.arb.settingsStorageMemoryCacheHint(mem);
  static String get storageRefresh => L10n.arb.settingsStorageRefresh;
  static String get writeEnrichSidecars =>
      L10n.arb.settingsWriteEnrichSidecars;
  static String get writeEnrichSidecarsHint => L10n.arb.settingsWriteEnrichSidecarsHint;
  static String get sidecarBackfillDone => L10n.arb.settingsSidecarBackfillDone;
  static String get sidecarBackfillPending => L10n.arb.settingsSidecarBackfillPending;
  static String get sidecarBackfillNow =>
      L10n.arb.settingsSidecarBackfillNow;
  static String get sidecarBackfillNowHint => L10n.arb.settingsSidecarBackfillNowHint;
  static String get sidecarBackfillStarted => L10n.arb.settingsSidecarBackfillStarted;
  static String get writeSharedIndex =>
      L10n.arb.settingsWriteSharedIndex;
  static String get writeSharedIndexHint => L10n.arb.settingsWriteSharedIndexHint;
  static String pendingCount(int n) => L10n.arb.settingsPendingCount(n);
  static String get downloads => L10n.arb.settingsDownloads;
  static String get downloadsHint =>
      L10n.arb.settingsDownloadsHint;
  static String downloadsSummary(int count, String size, int active) => L10n.tr(
    '$count 首 · $size${active > 0 ? ' · $active 首下载中' : ''}',
    '$count tracks · $size${active > 0 ? ' · $active active' : ''}',
  );

  static String get plugins => L10n.arb.settingsPlugins;
  static String get pluginsManage => L10n.arb.settingsPluginsManage;
  static String get pluginsEmpty => L10n.arb.settingsPluginsEmpty;
  static String get pluginLoadFailed =>
      L10n.arb.settingsPluginLoadFailed;
  static String pluginsInstalled(int n) => L10n.tr(
    '已安装 $n 个插件',
    n == 1 ? '1 plugin installed' : '$n plugins installed',
  );

  static String get scrobbling => L10n.arb.settingsScrobbling;
  static String get scrobbleEnable => L10n.arb.settingsScrobbleEnable;
  static String get scrobbleEnableHint => L10n.arb.settingsScrobbleEnableHint;
  static String get scrobbleService => L10n.arb.settingsScrobbleService;
  static String get scrobbleLastFm => 'Last.fm';
  static String get scrobbleListenBrainz => 'ListenBrainz';
  static String get scrobbleLibreFm => 'Libre.fm';
  static String get scrobbleAccount =>
      L10n.arb.settingsScrobbleAccount;
  static String get scrobbleUsername => L10n.arb.settingsScrobbleUsername;
  static String get scrobbleApiKey => 'API key';
  static String get scrobbleApiSecret => 'API secret';
  static String get scrobbleSessionKey => 'Session key';
  static String get scrobbleUserToken => 'User token';
  static String get scrobbleNowPlaying =>
      L10n.arb.settingsScrobbleNowPlaying;
  static String get scrobbleNowPlayingHint => L10n.arb.settingsScrobbleNowPlayingHint;
  static String get scrobbleSave => L10n.arb.settingsScrobbleSave;
  static String get scrobbleTest => L10n.arb.settingsScrobbleTest;
  static String get scrobbleTesting => L10n.arb.settingsScrobbleTesting;
  static String get scrobbleSaved =>
      L10n.arb.settingsScrobbleSaved;
  static String get scrobbleTestOk => L10n.arb.settingsScrobbleTestOk;
  static String get scrobbleTestFailed =>
      L10n.arb.settingsScrobbleTestFailed;
  static String get scrobbleClearSecrets =>
      L10n.arb.settingsScrobbleClearSecrets;
  static String get scrobbleSecretKept =>
      L10n.arb.settingsScrobbleSecretKept;
  static String get scrobbleNotConfigured =>
      L10n.arb.settingsScrobbleNotConfigured;
  static String get scrobbleDisabled => L10n.arb.settingsScrobbleDisabled;
  static String get scrobbleReady => L10n.arb.settingsScrobbleReady;
  static String scrobbleQueue(int n) =>
      L10n.tr(n > 0 ? '待补报 $n 条' : '队列为空', n > 0 ? '$n queued' : 'Queue empty');
  static String get scrobbleLastSuccess => L10n.arb.settingsScrobbleLastSuccess;

  static String get backup => L10n.arb.settingsBackup;
  static String get diagnostics => L10n.arb.settingsDiagnostics;
  static String get diagnosticLogs => L10n.arb.settingsDiagnosticLogs;
  static String get diagnosticLogsHint => L10n.arb.settingsDiagnosticLogsHint;
  static String get about => L10n.arb.settingsAbout;
  static String get appVersion => L10n.arb.settingsAppVersion;
  static String get coreVersion => L10n.arb.settingsCoreVersion;
  static String get author => L10n.arb.settingsAuthor;
  static String get githubRepo => L10n.arb.settingsGithubRepo;
  static String get reportBug => L10n.arb.settingsReportBug;
  static String get reportBugHint => L10n.arb.settingsReportBugHint;
  static String get reportProblem => L10n.arb.settingsReportProblem;
  static String get reportProblemIntro => L10n.arb.settingsReportProblemIntro;
  static String get reportProblemDescription =>
      L10n.arb.settingsReportProblemDescription;
  static String get reportProblemDescriptionHint => L10n.arb.settingsReportProblemDescriptionHint;
  static String get reportProblemIncludeDeviceId =>
      L10n.arb.settingsReportProblemIncludeDeviceId;
  static String get reportProblemIncludeDeviceIdHint => L10n.arb.settingsReportProblemIncludeDeviceIdHint;
  static String get reportProblemEnvironment =>
      L10n.arb.settingsReportProblemEnvironment;
  static String get reportProblemSaveBundle =>
      L10n.arb.settingsReportProblemSaveBundle;
  static String get reportProblemOpenIssue =>
      L10n.arb.settingsReportProblemOpenIssue;
  static String get reportProblemSaveHint => L10n.arb.settingsReportProblemSaveHint;
  static String get reportProblemSaved =>
      L10n.arb.settingsReportProblemSaved;
  static String get reportProblemSaveFailed =>
      L10n.arb.settingsReportProblemSaveFailed;
  static String get reportProblemIssueFallback => L10n.arb.settingsReportProblemIssueFallback;
  static String get reportProblemCopyEnvironment =>
      L10n.arb.settingsReportProblemCopyEnvironment;
  static String get reportProblemCopied =>
      L10n.arb.settingsReportProblemCopied;
  static String get checkUpdates => L10n.arb.settingsCheckUpdates;
  static String get checkUpdatesHint => L10n.arb.settingsCheckUpdatesHint;
  static String get checkingUpdates =>
      L10n.arb.settingsCheckingUpdates;
  static String upToDate(String v) =>
      L10n.arb.settingsUpToDate(v);
  static String updateAvailableTitle(String v) =>
      L10n.arb.settingsUpdateAvailableTitle(v);
  static String updateAvailableSubtitle(String v) =>
      L10n.arb.settingsUpdateAvailableSubtitle(v);
  static String updateReadySubtitle(String v) =>
      L10n.arb.settingsUpdateReadySubtitle(v);
  static String get downloadUpdate => L10n.arb.settingsDownloadUpdate;
  static String get downloadAndUpdate => L10n.arb.settingsDownloadAndUpdate;
  static String get restartToUpdate => L10n.arb.settingsRestartToUpdate;
  static String get restartingToUpdate =>
      L10n.arb.settingsRestartingToUpdate;
  static String get updateReadyHint => L10n.arb.settingsUpdateReadyHint;
  static String get verifyingUpdate =>
      L10n.arb.settingsVerifyingUpdate;
  static String get extractingUpdate =>
      L10n.arb.settingsExtractingUpdate;
  static String get downloadingUpdate =>
      L10n.arb.settingsDownloadingUpdate;
  static String get later => L10n.arb.settingsLater;
  static String get ignoreUpdate => L10n.arb.settingsIgnoreUpdate;
  static String get retry => L10n.arb.settingsRetry;
  static String get cancel => L10n.arb.settingsCancel;
  static String get viewReleasePage => L10n.arb.settingsViewReleasePage;
  static String get updateCheckFailed =>
      L10n.arb.settingsUpdateCheckFailed;
  static String get license => L10n.arb.settingsLicense;
  static String get nameOriginTitle => L10n.arb.settingsNameOriginTitle;
  static String get nameOriginBody => L10n.arb.settingsNameOriginBody;
  static String get linkCopiedFallback => L10n.arb.settingsLinkCopiedFallback;
  static String get deviceId => L10n.arb.settingsDeviceId;
  static String get copy => L10n.arb.settingsCopy;
  static String get copied => L10n.arb.settingsCopied;
  static String get unavailable => L10n.arb.settingsUnavailable;
  static String get saveFailed => L10n.arb.settingsSaveFailed;
}
