import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/characters/domain/reply_settings.dart';
import 'package:ai_roleplay_chat/features/characters/presentation/character_edit_page.dart';
import 'package:ai_roleplay_chat/features/characters/presentation/character_list_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Character _char(String id, String name) => Character(
  id: id,
  name: name,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  testWidgets('角色编辑页：开启单独回复配置、调整并保存', (tester) async {
    _tallViewport(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = CharacterRepository(db);
    final character = _char('ch1', '小雨');
    await repo.save(character);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(home: CharacterEditPage(character: character)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('高级'));
    await tester.pumpAndSettle();
    expect(find.text('回复设置'), findsOneWidget);
    expect(find.text('仅此角色生效；关闭则跟随全局默认。'), findsOneWidget);

    // 开启条数并 +2（4 → 6）。
    await tester.tap(find.text('每轮回复条数'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('增加条数'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('增加条数'));
    await tester.pumpAndSettle();
    expect(find.text('6 条'), findsNWidgets(2));

    // 开启长度并选 150 字。
    await tester.tap(find.text('每条回复长度'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('较长 150 字'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(
      await repo.getCharacterReplySettings('ch1'),
      const CharacterReplySettings(maxSegments: 6, maxChars: 150),
    );
  });

  testWidgets('角色列表：多选批量应用回复配置', (tester) async {
    _tallViewport(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = CharacterRepository(db);
    await repo.save(_char('ch1', '小雨'));
    await repo.save(_char('ch2', '阿雪'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: CharacterListPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('小雨'), findsOneWidget);
    expect(find.text('阿雪'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();
    expect(find.text('已选 0 项'), findsOneWidget);

    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);

    await tester.tap(find.text('批量回复设置 (2)'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('批量回复设置'),
      ),
      findsOneWidget,
    );
    expect(find.text('将对已选的 2 个角色生效'), findsOneWidget);

    // 条数选自定义（默认 4 → +1 = 5），长度不修改。
    await tester.tap(find.text('自定义值').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('增加条数'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();

    expect(
      await repo.getCharacterReplySettings('ch1'),
      const CharacterReplySettings(maxSegments: 5),
    );
    expect(
      await repo.getCharacterReplySettings('ch2'),
      const CharacterReplySettings(maxSegments: 5),
    );
    expect(find.text('已更新 2 个角色的回复设置'), findsOneWidget);
    expect(find.widgetWithText(AppBar, '角色工坊'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
