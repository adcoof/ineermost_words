/// App 语言选项：跟随系统 / 简体中文 / English。
library;

import 'dart:ui' show Locale;

enum AppLanguage {
  system('system'),
  zh('zh'),
  en('en');

  final String value;

  const AppLanguage(this.value);

  /// 传给 MaterialApp.locale；system 返回 null（由系统语言决定）。
  Locale? get locale => this == AppLanguage.system ? null : Locale(value);

  static AppLanguage fromValue(String? value) => switch (value) {
    'zh' => AppLanguage.zh,
    'en' => AppLanguage.en,
    _ => AppLanguage.system,
  };
}

/// 无 BuildContext 的控制器/错误文案使用；根 MaterialApp 每次构建时更新。
class AppLanguageState {
  static String code = 'zh';

  static bool get isEnglish => code == 'en';
}
