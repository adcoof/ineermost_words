/// 轻量本地化：中文模式下原样返回，英文模式查表，模板占位符替换。
library;

import 'package:ai_roleplay_chat/l10n/app_language.dart';
import 'package:ai_roleplay_chat/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => AppLanguageState.code = 'zh');

  test('tr：中文原样，英文查表，未知 key 回退中文', () {
    AppLanguageState.code = 'zh';
    expect(tr('聊天'), '聊天');

    AppLanguageState.code = 'en';
    expect(tr('聊天'), 'Chat');
    expect(tr('这是一条不存在的文案'), '这是一条不存在的文案');
  });

  test('trArgs：模板占位符在两种语言下都能替换', () {
    AppLanguageState.code = 'zh';
    expect(trArgs('共 {n} 条', {'n': '3'}), '共 3 条');

    AppLanguageState.code = 'en';
    expect(trArgs('共 {n} 条', {'n': '3'}), '3 items');
    expect(
      trArgs('剩余 {r} / 总量 {t} token', {'r': '10', 't': '100'}),
      '10 left / 100 total tokens',
    );
  });
}
