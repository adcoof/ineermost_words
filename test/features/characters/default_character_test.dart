/// 内置默认角色「羽伊」：内容来自 V3 JSON，包装字段已清洗。
library;

import 'package:ai_roleplay_chat/features/characters/data/default_character.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('羽伊：V3 JSON 核心字段、档案与清洗后的示例', () {
    final c = buildDefaultCharacter(
      avatarPath: '/tmp/yui.png',
      now: DateTime(2026, 12, 12),
    );

    expect(c.id, kDefaultCharacterId);
    expect(c.name, '羽伊');
    expect(c.source, 'builtin');
    expect(c.sourceLabel, '内置角色');
    expect(c.avatarPath, '/tmp/yui.png');
    expect(c.createdAt, DateTime(2026, 12, 12));

    expect(c.description, contains('救世主的女儿'));
    expect(c.description, contains('鲜红'));
    expect(c.personality, contains('本小姐'));
    expect(c.scenario, contains('瑞德菲尔'));
    expect(c.scenario, isNot(contains('scene_background')));
    expect(c.firstMessage, contains('本小姐'));
    expect(c.exampleDialogue, contains('提尔锋'));
    expect(c.exampleDialogue, isNot(contains('dialogue_example')));
    expect(c.exampleDialogue, isNot(contains('\\n')));
    expect(c.exampleDialogue, contains('\n'));
    expect(c.alternateGreetings, isEmpty);

    expect(c.profile.basic.nickname, '小伊');
    expect(c.profile.basic.age, '16');
    expect(c.profile.basic.gender, '女');
    expect(c.profile.creator.author, '幻绝之梦');
    expect(c.profile.creator.copyright, contains('羽无所依'));
    expect(c.profile.creator.tags, isEmpty);
    expect(c.profile.appearance.isEmpty, isTrue);
  });
}
