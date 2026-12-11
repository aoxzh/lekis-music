// 插件管理页的全部双语文案。

import '../../l10n/app_l10n.dart';

abstract final class PluginStrings {
  static String get title => L10n.arb.pluginTitle;
  static String get manageTitle => L10n.arb.pluginManageTitle;
  static String get install => L10n.arb.pluginInstall;
  static String get installFolder => L10n.arb.pluginInstallFolder;
  static String get installZip => L10n.arb.pluginInstallZip;
  static String get importSource =>
      L10n.arb.pluginImportSource;
  static String get installLink => L10n.arb.pluginInstallLink;
  static String get browse => L10n.arb.pluginBrowse;
  static String get catalogTitle => L10n.arb.pluginCatalogTitle;
  static String get defaultSource =>
      L10n.arb.pluginDefaultSource;
  static String get builtinSourceToggle =>
      L10n.arb.pluginBuiltinSourceToggle;
  static String get builtinSourceHint => L10n.arb.pluginBuiltinSourceHint;
  static String get addSource => L10n.arb.pluginAddSource;
  static String get sourceUrlLabel =>
      L10n.arb.pluginSourceUrlLabel;
  static String get sourceUrlHint => L10n.arb.pluginSourceUrlHint;
  static String get sourceInvalid => L10n.arb.pluginSourceInvalid;
  static String get sourceAdded => L10n.arb.pluginSourceAdded;
  static String get sourceRemoved => L10n.arb.pluginSourceRemoved;
  static String get removeSource => L10n.arb.pluginRemoveSource;
  static String get sourceLoadFailed =>
      L10n.arb.pluginSourceLoadFailed;
  static String get sourceEmpty =>
      L10n.arb.pluginSourceEmpty;
  static String get catalogLoading =>
      L10n.arb.pluginCatalogLoading;
  static String get catalogFailed =>
      L10n.arb.pluginCatalogFailed;
  static String get catalogEmpty => L10n.arb.pluginCatalogEmpty;
  static String get downloadInstall => L10n.arb.pluginDownloadInstall;
  static String get checksumMismatch => L10n.arb.pluginChecksumMismatch;
  static String get providerNotice => L10n.arb.pluginProviderNotice;
  static String get sourceHint => L10n.arb.pluginSourceHint;
  static String get installHint => L10n.arb.pluginInstallHint;
  static String get installCancel => L10n.arb.pluginInstallCancel;
  static String get installed => L10n.arb.pluginInstalled;
  static String get installFailed =>
      L10n.arb.pluginInstallFailed;
  static String get installInvalid =>
      L10n.arb.pluginInstallInvalid;
  static String get installNoPath =>
      L10n.arb.pluginInstallNoPath;
  static String get installFolderUnsupported => L10n.arb.pluginInstallFolderUnsupported;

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
  static String get removeFailed =>
      L10n.arb.pluginRemoveFailed;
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
  static String get noSettings =>
      L10n.arb.pluginNoSettings;
  static String get settingsLoadFailed =>
      L10n.arb.pluginSettingsLoadFailed;
  static String get saveSettings => L10n.arb.pluginSaveSettings;
  static String get settingsSaved =>
      L10n.arb.pluginSettingsSaved;
  static String get settingsFailed =>
      L10n.arb.pluginSettingsFailed;
  static String get secretKept =>
      L10n.arb.pluginSecretKept;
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
      ? L10n.tr('未安装插件', 'No plugins installed')
      : L10n.tr(
          '已安装 $count 个插件',
          count == 1 ? '1 plugin installed' : '$count plugins installed',
        );
  static String get settingsEmpty =>
      L10n.arb.pluginSettingsEmpty;
  static String get checkUpdates => L10n.arb.pluginCheckUpdates;
  static String get signature => L10n.arb.pluginSignature;
  static String get verifySignature =>
      L10n.arb.pluginVerifySignature;

  // 声明式社区规则与音源测试台（API 1.3）
  static String get importRule =>
      L10n.tr('导入社区规则', 'Import Community Rule');
  static String get importRuleSubtitle => L10n.tr(
    '粘贴 JSON、lekis://rule/ 分享码或选择 .json 文件',
    'Paste JSON, lekis://rule/ share code, or pick a .json file',
  );
  static String get createRule => L10n.tr('新建声明式规则', 'Create Declarative Rule');
  static String get editRule => L10n.tr('编辑规则', 'Edit Rule');
  static String get shareRuleCode => L10n.tr('复制分享码', 'Copy Share Code');
  static String get copyRuleJson => L10n.tr('复制规则 JSON', 'Copy Rule JSON');
  static String get ruleCodeCopied =>
      L10n.tr('已复制 lekis://rule/ 分享码', 'Copied lekis://rule/ share code');
  static String get ruleJsonCopied =>
      L10n.tr('已复制规则 JSON', 'Copied rule JSON');
  static String get pasteClipboard =>
      L10n.tr('从剪贴板读取', 'Paste from Clipboard');
  static String get pickJsonFile => L10n.tr('选择 .json 文件', 'Pick .json File');
  static String get clipboardEmpty =>
      L10n.tr('剪贴板为空', 'Clipboard is empty');
  static String get ruleInputLabel => L10n.tr(
    '规则 JSON / lekis://rule/... 分享码 / HTTPS .json 链接',
    'Rule JSON / lekis://rule/... share code / HTTPS .json URL',
  );
  static String get previewRule => L10n.tr('解析并预览权限', 'Preview Permissions');
  static String get confirmImportRules => L10n.tr('确认导入', 'Confirm Import');
  static String get ruleZeroCodeNotice => L10n.tr(
    '声明式规则仅解析 JSON 与正则，不执行任意代码，所有请求严格受下方 HTTPS 域名白名单约束。',
    'Declarative rules run zero arbitrary code and are strictly restricted to the HTTPS domains listed below.',
  );
  static String get ruleOverwriteHint =>
      L10n.tr('已安装，导入将覆盖更新', 'Installed — import will overwrite');
  static String get ruleBadge => L10n.tr('声明式规则', 'Rule');
  static String get formatJson => L10n.tr('格式化 JSON', 'Format JSON');
  static String get saveRule => L10n.tr('校验并保存', 'Validate & Save');
  static String get testRuleDraft => L10n.tr('测试规则', 'Test Rule');
  static String get testSource => L10n.tr('测试音源', 'Test Source');
  static String get testSearchHint =>
      L10n.tr('输入测试歌名或艺人…', 'Enter a song or artist to test…');
  static String get runSearchTest => L10n.tr('运行搜索测试', 'Run Search Test');
  static String get testStream => L10n.tr('测流', 'Test Stream');
  static String get streamOk => L10n.tr('播放地址校验通过', 'Stream URL Verified');
  static String get browseSource => L10n.tr('浏览音源', 'Browse Source');
  static String get repoHint => L10n.tr(
    '支持 HTTPS catalog.json / index.json，或直接填 GitHub 仓库 owner/repo',
    'Supports HTTPS catalog.json / index.json, or GitHub shorthand owner/repo',
  );
  static String importedRulesCount(int count) => L10n.tr(
    '已导入 $count 条社区规则',
    count == 1 ? 'Imported 1 community rule' : 'Imported $count community rules',
  );
}
