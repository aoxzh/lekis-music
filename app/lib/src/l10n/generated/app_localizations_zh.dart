// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Lekis Music';

  @override
  String get navHome => '首页';

  @override
  String get navLibrary => '资料库';

  @override
  String get navPlaylists => '歌单';

  @override
  String get navSearch => '搜索';

  @override
  String get navSources => '音源';

  @override
  String get navSettings => '设置';

  @override
  String get actionPlay => '播放';

  @override
  String get actionPause => '暂停';

  @override
  String get actionCancel => '取消';

  @override
  String get actionSave => '保存';

  @override
  String get actionRetry => '重试';

  @override
  String get settingsWriteSharedIndex => '写入共享扫描索引';

  @override
  String get settingsWriteEnrichSidecars => '补全结果写入音源目录';

  @override
  String get settingsSidecarBackfillNow => '立即写回已有封面与歌词到目录';
}
