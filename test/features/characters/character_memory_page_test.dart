/// 角色记忆页（M3）：分段解析、三段切换、长期记忆长按删除。
library;

import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/characters/presentation/character_memory_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseDocSections', () {
    test('识别 # 小标题与独占一行的 **小标题**', () {
      final sections = parseDocSections('开场白\n# 近期\n今天去了关山\n**喜好**\n喜欢草莓');
      expect(sections, hasLength(3));
      expect(sections[0].heading, isNull);
      expect(sections[0].body, '开场白');
      expect(sections[1].heading, '近期');
      expect(sections[1].body, '今天去了关山');
      expect(sections[2].heading, '喜好');
      expect(sections[2].body, '喜欢草莓');
    });

    test('超过 24 字的 **…** 不当作标题，保留为正文', () {
      final long = '这是一个特别特别长的加粗句子，不应该被当成小标题解析';
      final sections = parseDocSections('**$long**');
      expect(sections, hasLength(1));
      expect(sections.single.heading, isNull);
      expect(sections.single.body, contains(long));
    });

    test('空文档返回空列表', () {
      expect(parseDocSections('   \n\n'), isEmpty);
    });

    test('parseDocSectionSpans 区间与 removeDocSections 逐字保留其余内容', () {
      const doc = '开场白\n\n# 近期\n今天去了关山\n\n# 喜好\n喜欢草莓\n\n**其他**\n第三段';
      final spans = parseDocSectionSpans(doc);
      expect(spans, hasLength(4));
      expect(spans.map((s) => s.heading), [null, '近期', '喜好', '其他']);
      expect(doc.substring(spans[0].start, spans[0].end), '开场白\n\n');
      expect(doc.substring(spans[1].start, spans[1].end), '# 近期\n今天去了关山\n\n');
      expect(doc.substring(spans[2].start, spans[2].end), '# 喜好\n喜欢草莓\n\n');
      expect(doc.substring(spans[3].start, spans[3].end), '**其他**\n第三段');

      expect(removeDocSections(doc, [2]), '开场白\n\n# 近期\n今天去了关山\n\n**其他**\n第三段');
      expect(removeDocSections(doc, [0, 3]), '# 近期\n今天去了关山\n\n# 喜好\n喜欢草莓\n\n');
    });

    test('removeDocSections 越界下标忽略', () {
      const doc = '# A\na\n# B\nb';
      expect(removeDocSections(doc, [-1, 99]), doc);
    });

    test('parseDocLines：无标题文档每行独立条目，删除保留其余行', () {
      const doc = '【12-16】一条\n【12-16】二条\n\n# 标题\n三条';
      final lines = parseDocLines(doc);
      final entries = lines.where((l) => l.entryIndex != null).toList();
      expect(entries.map((l) => l.text), ['【12-16】一条', '【12-16】二条', '三条']);
      expect(removeDocEntries(doc, [1]), '【12-16】一条\n\n# 标题\n三条');
      expect(removeDocEntries(doc, [0, 2]), '【12-16】二条\n\n# 标题\n');
    });
  });

  testWidgets('三段切换：近期记忆 / 长期记忆 / TA眼中的你', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = CharacterRepository(db);
    await repo.save(
      Character(
        id: 'ch1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await repo.setMemory(
      'ch1',
      summary: '# 近期\n今天去了关山',
      userSummary: '**喜好**\n喜欢草莓',
      updatedAt: DateTime(2026, 1, 3, 9, 5),
    );
    await repo.addMemoryFact(
      characterId: 'ch1',
      fact: '和用户去了关山',
      occurredAt: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
    );
    await repo.addMemoryFact(
      characterId: 'ch1',
      fact: '用户喜欢草莓',
      occurredAt: DateTime(2026, 1, 1),
      createdAt: DateTime(2026, 1, 1),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CharacterMemoryPage(characterId: 'ch1', characterName: '小雨'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今天去了关山'), findsOneWidget);
    expect(find.textContaining('上次整理'), findsOneWidget);

    await tester.tap(find.text('长期记忆'));
    await tester.pumpAndSettle();
    expect(find.text('共 2 条 · 长按可删除'), findsOneWidget);
    expect(find.text('和用户去了关山'), findsOneWidget);
    expect(find.text('2026-01-02'), findsOneWidget);

    await tester.tap(find.text('TA眼中的你'));
    await tester.pumpAndSettle();
    expect(find.text('喜欢草莓'), findsOneWidget);
    expect(find.text('喜好'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('长按长期记忆：确认后删除并重载', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = CharacterRepository(db);
    await repo.save(
      Character(
        id: 'ch1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await repo.addMemoryFact(
      characterId: 'ch1',
      fact: '和用户去了关山',
      occurredAt: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CharacterMemoryPage(characterId: 'ch1', characterName: '小雨'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('长期记忆'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('和用户去了关山'));
    await tester.pumpAndSettle();
    expect(find.text('删除这条长期记忆？'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.text('和用户去了关山'), findsNothing);
    expect(find.text('共 0 条 · 长按可删除'), findsOneWidget);
    expect(find.text('还没有长期记忆'), findsOneWidget);
    expect(await repo.getMemoryFacts('ch1'), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('长期记忆多选：勾选后批量删除', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = CharacterRepository(db);
    await repo.save(
      Character(
        id: 'ch1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    for (var i = 1; i <= 3; i++) {
      await repo.addMemoryFact(
        characterId: 'ch1',
        fact: '事实$i',
        occurredAt: DateTime(2026, 1, i),
        createdAt: DateTime(2026, 1, i),
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CharacterMemoryPage(characterId: 'ch1', characterName: '小雨'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('长期记忆'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();
    expect(find.text('已选 0 项'), findsOneWidget);
    expect(find.text('共 3 条 · 点击勾选'), findsOneWidget);

    await tester.tap(find.text('事实1'));
    await tester.tap(find.text('事实3'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);

    await tester.tap(find.text('删除 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('删除选中的 2 条长期记忆？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.text('事实1'), findsNothing);
    expect(find.text('事实2'), findsOneWidget);
    expect(find.text('事实3'), findsNothing);
    final facts = await repo.getMemoryFacts('ch1');
    expect(facts.map((f) => f.fact), ['事实2']);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('文档记忆：长按进入选择，按节删除其余内容逐字保留', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = CharacterRepository(db);
    await repo.save(
      Character(
        id: 'ch1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    const original = '# 近期\n今天去了关山\n\n# 喜好\n喜欢草莓\n\n**其他**\n第三段';
    await repo.setMemory(
      'ch1',
      summary: original,
      userSummary: '**画像**\n旧画像',
      updatedAt: DateTime(2026, 1, 3),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CharacterMemoryPage(characterId: 'ch1', characterName: '小雨'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('喜欢草莓'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);

    await tester.tap(find.text('删除 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('删除选中的 1 条内容？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    final memory = await repo.getMemory('ch1');
    expect(memory.summary, '# 近期\n今天去了关山\n\n# 喜好\n\n**其他**\n第三段');
    expect(memory.userSummary, '**画像**\n旧画像');
    expect(find.text('第三段'), findsOneWidget);
    expect(find.text('喜欢草莓'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('无标题记忆文档：每行独立勾选并批量删除（v2.4.1 修复）', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = CharacterRepository(db);
    await repo.save(
      Character(
        id: 'ch1',
        name: '羽伊',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    const original = '【12-16】第一条记忆\n【12-16】第二条记忆\n【12-16】第三条记忆';
    await repo.setMemory(
      'ch1',
      summary: original,
      updatedAt: DateTime(2026, 1, 3),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CharacterMemoryPage(characterId: 'ch1', characterName: '羽伊'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(3));

    await tester.tap(find.text('【12-16】第二条记忆'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.tap(find.text('删除 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('删除选中的 1 条内容？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    final memory = await repo.getMemory('ch1');
    expect(memory.summary, '【12-16】第一条记忆\n【12-16】第三条记忆');
    expect(find.text('【12-16】第一条记忆'), findsOneWidget);
    expect(find.text('【12-16】第二条记忆'), findsNothing);
    expect(find.text('【12-16】第三条记忆'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('清空全部记忆：清空事实与两篇文档', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = CharacterRepository(db);
    await repo.save(
      Character(
        id: 'ch1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await repo.setMemory(
      'ch1',
      summary: '# 近期\n今天去了关山',
      userSummary: '**喜好**\n喜欢草莓',
      updatedAt: DateTime(2026, 1, 3),
    );
    await repo.addMemoryFact(
      characterId: 'ch1',
      fact: '和用户去了关山',
      occurredAt: DateTime(2026, 1, 2),
      createdAt: DateTime(2026, 1, 2),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CharacterMemoryPage(characterId: 'ch1', characterName: '小雨'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.checklist));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空全部记忆'));
    await tester.pumpAndSettle();
    expect(find.text('清空全部记忆？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '清空'));
    await tester.pumpAndSettle();

    final memory = await repo.getMemory('ch1');
    expect(memory.summary, '');
    expect(memory.userSummary, '');
    expect(memory.updatedAt, isNull);
    expect(await repo.getMemoryFacts('ch1'), isEmpty);
    expect(find.text('还没有记忆'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
