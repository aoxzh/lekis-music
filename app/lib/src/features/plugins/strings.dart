// 插件管理页的全部双语文案。

import '../../l10n/app_l10n.dart';

abstract final class PluginStrings {
  static String get title => L10n.arb.pluginTitle;
  static String get manageTitle => L10n.arb.pluginManageTitle;
  static String get install => L10n.arb.pluginInstall;
  static String get installFolder => L10n.arb.pluginInstallFolder;
  static String get installZip => L10n.arb.pluginInstallZip;
  static String get importSource => L10n.arb.pluginImportSource;
  static String get installLink => L10n.arb.pluginInstallLink;
  static String get browse => L10n.arb.pluginBrowse;
  static String get catalogTitle => L10n.arb.pluginCatalogTitle;
  static String get defaultSource => L10n.arb.pluginDefaultSource;
  static String get builtinSourceToggle => L10n.arb.pluginBuiltinSourceToggle;
  static String get builtinSourceHint => L10n.arb.pluginBuiltinSourceHint;
  static String get addSource => L10n.arb.pluginAddSource;
  static String get sourceUrlLabel => L10n.arb.pluginSourceUrlLabel;
  static String get sourceUrlHint => L10n.arb.pluginSourceUrlHint;
  static String get sourceInvalid => L10n.arb.pluginSourceInvalid;
  static String get sourceAdded => L10n.arb.pluginSourceAdded;
  static String get sourceRemoved => L10n.arb.pluginSourceRemoved;
  static String get removeSource => L10n.arb.pluginRemoveSource;
  static String get sourceLoadFailed => L10n.arb.pluginSourceLoadFailed;
  static String get sourceEmpty => L10n.arb.pluginSourceEmpty;
  static String get catalogLoading => L10n.arb.pluginCatalogLoading;
  static String get catalogFailed => L10n.arb.pluginCatalogFailed;
  static String get catalogEmpty => L10n.arb.pluginCatalogEmpty;
  static String get downloadInstall => L10n.arb.pluginDownloadInstall;
  static String get checksumMismatch => L10n.arb.pluginChecksumMismatch;
  static String get providerNotice => L10n.arb.pluginProviderNotice;
  static String get sourceHint => L10n.arb.pluginSourceHint;
  static String get installHint => L10n.arb.pluginInstallHint;
  static String get installCancel => L10n.arb.pluginInstallCancel;
  static String get installed => L10n.arb.pluginInstalled;
  static String get installFailed => L10n.arb.pluginInstallFailed;
  static String get installInvalid => L10n.arb.pluginInstallInvalid;
  static String get installNoPath => L10n.arb.pluginInstallNoPath;
  static String get installFolderUnsupported =>
      L10n.arb.pluginInstallFolderUnsupported;

  static String get emptyTitle => L10n.arb.pluginEmptyTitle;
  static String get emptyHint => L10n.arb.pluginEmptyHint;
  static String get loadFailed => L10n.arb.pluginLoadFailed;
  static String get retry => L10n.arb.pluginRetry;
  static String get refresh => L10n.arb.pluginRefresh;

  static String get enabled => L10n.arb.pluginEnabled;
  static String get disabled => L10n.arb.pluginDisabled;
  static String get remove => L10n.arb.pluginRemove;
  static String get removeTitle => L10n.arb.pluginRemoveTitle;
  static String removeBody(String name) => L10n.arb.pluginRemoveBody(name);
  static String get cancel => L10n.arb.pluginCancel;
  static String get confirmRemove => L10n.arb.pluginConfirmRemove;
  static String get removed => L10n.arb.pluginRemoved;
  static String get removeFailed => L10n.arb.pluginRemoveFailed;
  static String get actionFailed => L10n.arb.pluginActionFailed;

  static String get manifestError => L10n.arb.pluginManifestError;
  static String get invalidManifest => L10n.arb.pluginInvalidManifest;
  static String get details => L10n.arb.pluginDetails;
  static String get info => L10n.arb.pluginInfo;
  static const id = 'ID';
  static String get version => L10n.arb.pluginVersion;
  static String get kind => L10n.arb.pluginKind;
  static String get runtime => L10n.arb.pluginRuntime;
  static String get author => L10n.arb.pluginAuthor;
  static String get homepage => L10n.arb.pluginHomepage;
  static String get directory => L10n.arb.pluginDirectory;
  static String get entry => L10n.arb.pluginEntry;
  static String get permissions => L10n.arb.pluginPermissions;
  static String get noPermissions => L10n.arb.pluginNoPermissions;
  static String get network => L10n.arb.pluginNetwork;
  static String get requestHeaders => L10n.arb.pluginRequestHeaders;
  static String get process => L10n.arb.pluginProcess;
  static String get webSignIn => L10n.arb.pluginWebSignIn;
  static String get storage => L10n.arb.pluginStorage;
  static String get settings => L10n.arb.pluginSettings;
  static String get noSettings => L10n.arb.pluginNoSettings;
  static String get settingsLoadFailed => L10n.arb.pluginSettingsLoadFailed;
  static String get saveSettings => L10n.arb.pluginSaveSettings;
  static String get settingsSaved => L10n.arb.pluginSettingsSaved;
  static String get settingsFailed => L10n.arb.pluginSettingsFailed;
  static String get secretKept => L10n.arb.pluginSecretKept;
  static String get secretSaved => L10n.arb.pluginSecretSaved;
  static String get settingKey => L10n.arb.pluginSettingKey;
  static String get help => L10n.arb.pluginHelp;

  static String get pluginDir => L10n.arb.pluginPluginDir;
  static String get pluginDirHint => L10n.arb.pluginPluginDirHint;
  static String get copyPath => L10n.arb.pluginCopyPath;
  static String get copied => L10n.arb.pluginCopied;
  static String get openInExplorer => L10n.arb.pluginOpenInExplorer;
  static String get close => L10n.arb.pluginClose;

  static String versionLine(String version) =>
      version.isEmpty ? invalidManifest : 'v$version';
  static String installedCount(int count) => count == 0
      ? L10n.arb.settingsPluginsEmpty
      : L10n.arb.pluginInstalledCount(count);
  static String get settingsEmpty => L10n.arb.pluginSettingsEmpty;
  static String get checkUpdates => L10n.arb.pluginCheckUpdates;
  static String get signature => L10n.arb.pluginSignature;
  static String get verifySignature => L10n.arb.pluginVerifySignature;

  // 声明式社区规则与音源测试台（API 1.3）
  static String get importRule => L10n.arb.pluginImportCommunityRule;
  static String get importRuleSubtitle =>
      L10n.arb.pluginPasteJsonLekisRuleShare;
  static String get createRule => L10n.arb.pluginCreateDeclarativeRule;
  static String get editRule => L10n.arb.pluginEditRule;
  static String get shareRuleCode => L10n.arb.pluginCopyShareCode;
  static String get copyRuleJson => L10n.arb.pluginCopyRuleJson;
  static String get ruleCodeCopied => L10n.arb.pluginCopiedLekisRuleShareCode;
  static String get ruleJsonCopied => L10n.arb.pluginCopiedRuleJson;
  static String get pasteClipboard => L10n.arb.pluginPasteFromClipboard;
  static String get pickJsonFile => L10n.arb.pluginPickJsonFile;
  static String get clipboardEmpty => L10n.arb.pluginClipboardIsEmpty;
  static String get ruleInputLabel => L10n.arb.pluginRuleJsonLekisRuleShare;
  static String get previewRule => L10n.arb.pluginPreviewPermissions;
  static String get confirmImportRules => L10n.arb.pluginConfirmImport;
  static String get ruleZeroCodeNotice =>
      L10n.arb.pluginDeclarativeRulesRunZeroArbitrary;
  static String get ruleOverwriteHint =>
      L10n.arb.pluginInstalledImportWillOverwrite;
  static String get ruleBadge => L10n.arb.pluginRule;
  static String get formatJson => L10n.arb.pluginFormatJson;
  static String get saveRule => L10n.arb.pluginValidateSave;
  static String get testRuleDraft => L10n.arb.pluginTestRule;
  static String get testSource => L10n.arb.pluginTestSource;
  static String get testSearchHint => L10n.arb.pluginEnterASongOrArtist;
  static String get runSearchTest => L10n.arb.pluginRunSearchTest;
  static String get testStream => L10n.arb.pluginTestStream;
  static String get streamOk => L10n.arb.pluginStreamUrlVerified;
  static String get browseSource => L10n.arb.pluginBrowseSource;
  static String get repoHint => L10n.arb.pluginSupportsHttpsCatalogJsonIndex;
  static String importedRulesCount(int count) =>
      L10n.arb.pluginImportedRulesCount(count);
}
