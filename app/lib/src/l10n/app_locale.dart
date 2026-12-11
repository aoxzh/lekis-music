// 应用语言偏好：跟随系统 / 简体中文 / 繁體中文 / English / 日本語。
//
// 持久化到核心设置库（`ui.locale`），首帧前恢复，切换后整套界面实时生效。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/core_api.dart' as core;

const String appLocaleSettingKey = 'ui.locale';

enum AppLocalePreference {
  system('system'),
  zh('zh'),
  zhTw('zh_TW'),
  en('en'),
  ja('ja');

  const AppLocalePreference(this.storageValue);

  final String storageValue;

  Locale? get locale => switch (this) {
    AppLocalePreference.system => null,
    AppLocalePreference.zh => const Locale('zh', 'CN'),
    AppLocalePreference.zhTw => const Locale('zh', 'TW'),
    AppLocalePreference.en => const Locale('en', 'US'),
    AppLocalePreference.ja => const Locale('ja', 'JP'),
  };

  static AppLocalePreference fromStorage(String? value) => values.firstWhere(
    (p) => p.storageValue == value,
    orElse: () => AppLocalePreference.system,
  );
}

/// 将系统或用户请求的 [Locale] 归一化到月兔支持的四种界面语言。
Locale resolveLekisLocale(Locale? locale) {
  if (locale == null) return const Locale('en', 'US');
  if (locale.languageCode == 'ja') return const Locale('ja', 'JP');
  if (locale.languageCode == 'zh') {
    final country = locale.countryCode?.toUpperCase();
    if (locale.scriptCode == 'Hant' ||
        country == 'TW' ||
        country == 'HK' ||
        country == 'MO') {
      return const Locale('zh', 'TW');
    }
    return const Locale('zh', 'CN');
  }
  return const Locale('en', 'US');
}

const List<Locale> kLekisSupportedLocales = [
  Locale('zh', 'CN'),
  Locale('zh', 'TW'),
  Locale('en', 'US'),
  Locale('ja', 'JP'),
];

final appLocaleProvider =
    NotifierProvider<AppLocaleNotifier, AppLocalePreference>(
      AppLocaleNotifier.new,
    );

class AppLocaleNotifier extends Notifier<AppLocalePreference> {
  @override
  AppLocalePreference build() => AppLocalePreference.system;

  Future<void> set(AppLocalePreference value) async {
    if (state == value) return;
    final previous = state;
    state = value;
    try {
      await core.setSetting(
        key: appLocaleSettingKey,
        value: value.storageValue,
      );
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  void restore(AppLocalePreference value) => state = value;
}

Future<void> restoreAppLocale(ProviderContainer container) async {
  try {
    final raw = await core.getSetting(key: appLocaleSettingKey);
    if (raw == null) return;
    container
        .read(appLocaleProvider.notifier)
        .restore(AppLocalePreference.fromStorage(raw));
  } catch (_) {}
}
