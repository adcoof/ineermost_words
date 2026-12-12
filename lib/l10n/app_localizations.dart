/// 轻量本地化：中文原文作为 key，英文查表；避免数百个 ARB key。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app_language.dart';
import 'translations_en.dart';

class AppLocalizations {
  final bool isEnglish;

  const AppLocalizations({required this.isEnglish});

  static const delegate = _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations) ??
      AppLocalizations(isEnglish: AppLanguageState.isEnglish);

  /// 静态文案。
  String tr(String zh) {
    if (!isEnglish) return zh;
    return kEnglishText[zh] ?? zh;
  }

  /// 模板文案：模板用 `{name}` 占位。
  String trArgs(String template, Map<String, String> args) {
    var out = tr(template);
    for (final entry in args.entries) {
      out = out.replaceAll('{${entry.key}}', entry.value);
    }
    return out;
  }
}

/// 无 BuildContext 的场景（控制器/错误文案）。
String tr(String zh) =>
    AppLanguageState.isEnglish ? (kEnglishText[zh] ?? zh) : zh;

/// 无 BuildContext 的模板文案：模板用 `{name}` 占位。
String trArgs(String template, Map<String, String> args) {
  var out = tr(template);
  for (final entry in args.entries) {
    out = out.replaceAll('{${entry.key}}', entry.value);
  }
  return out;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      const ['zh', 'en'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) {
    final english = locale.languageCode == 'en';
    AppLanguageState.code = english ? 'en' : 'zh';
    return SynchronousFuture(AppLocalizations(isEnglish: english));
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) =>
      false;
}
