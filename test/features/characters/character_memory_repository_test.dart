import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CharacterRepository repo;

  Future<void> seedCharacter(String id, {String name = '小雨'}) async {
    await repo.save(
      Character(
        id: id,
        name: name,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  }

  Future<String> addFact(
    String characterId,
    String fact, {
    int day = 1,
    String? id,
  }) async {
    final f = await repo.addMemoryFact(
      characterId: characterId,
      fact: fact,
      occurredAt: DateTime(2026, 1, day),
      createdAt: DateTime(2026, 1, day),
    );
    return f.id;
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = CharacterRepository(db);
    await seedCharacter('ch1');
    await seedCharacter('ch2', name: '阿雪');
  });

  tearDown(() => db.close());

  test('deleteMemoryFacts：批量删除、返回数量、跨角色 id 不生效', () async {
    final a = await addFact('ch1', '事实A', day: 1);
    final b = await addFact('ch1', '事实B', day: 2);
    final c = await addFact('ch1', '事实C', day: 3);
    final other = await addFact('ch2', '别人的事实', day: 1);
    final before = await repo.getMemoryEpoch('ch1');

    final n = await repo.deleteMemoryFacts('ch1', [a, b, other, a]);
    expect(n, 2);
    final left = await repo.getMemoryFacts('ch1');
    expect(left.map((f) => f.fact), ['事实C']);
    expect(left.single.id, c);
    expect((await repo.getMemoryFacts('ch2')).single.id, other);
    expect(await repo.getMemoryEpoch('ch1'), before + 1);
  });

  test('deleteMemoryFacts：空列表为空操作，不递增代数', () async {
    final before = await repo.getMemoryEpoch('ch1');
    expect(await repo.deleteMemoryFacts('ch1', const []), 0);
    expect(await repo.getMemoryEpoch('ch1'), before);
  });

  test('deleteMemoryFacts：超过 500 条分块删除', () async {
    final ids = <String>[];
    for (var i = 0; i < 510; i++) {
      final id = 'f$i';
      ids.add(id);
      await db
          .into(db.memoryFacts)
          .insert(
            MemoryFactsCompanion.insert(
              id: id,
              characterId: 'ch1',
              fact: '事实$i',
              occurredAt: DateTime(2026, 1, 1),
              createdAt: DateTime(2026, 1, 1),
            ),
          );
    }
    final n = await repo.deleteMemoryFacts('ch1', ids);
    expect(n, 510);
    expect(await repo.getMemoryFacts('ch1', limit: 1000), isEmpty);
  });

  test('clearMemoryFacts：只清空该角色长期事实并递增代数', () async {
    await addFact('ch1', '事实A');
    final other = await addFact('ch2', '别人的事实');
    final before = await repo.getMemoryEpoch('ch2');

    expect(await repo.clearMemoryFacts('ch1'), 1);
    expect(await repo.getMemoryFacts('ch1'), isEmpty);
    expect((await repo.getMemoryFacts('ch2')).single.id, other);
    expect(await repo.getMemoryEpoch('ch2'), before);
  });

  test('setMemoryDocs：只改文档列，不清水位线/角色卡/另一篇文档', () async {
    final updatedAt = DateTime(2026, 1, 3, 9, 5);
    await repo.setMemory(
      'ch1',
      summary: '# A\na',
      userSummary: '**喜好**\n喜欢草莓',
      updatedAt: updatedAt,
    );
    final before = await repo.getMemoryEpoch('ch1');

    await repo.setMemoryDocs('ch1', summary: '# B\nb');
    var mem = await repo.getMemory('ch1');
    expect(mem.summary, '# B\nb');
    expect(mem.userSummary, '**喜好**\n喜欢草莓');
    expect(mem.updatedAt, updatedAt);
    expect((await repo.getById('ch1'))!.name, '小雨');

    await repo.setMemoryDocs('ch1', userSummary: '新的画像');
    mem = await repo.getMemory('ch1');
    expect(mem.summary, '# B\nb');
    expect(mem.userSummary, '新的画像');
    expect(mem.updatedAt, updatedAt);
    expect(await repo.getMemoryEpoch('ch1'), before + 2);
  });

  test('clearAllMemory：清空事实/两篇文档/水位线，默认保留游标', () async {
    await addFact('ch1', '事实A');
    await repo.setMemory(
      'ch1',
      summary: '近期',
      userSummary: '画像',
      updatedAt: DateTime(2026, 1, 3),
    );
    await repo.setMemoryCursor('ch1', 'conv1', DateTime(2026, 1, 3));
    final before = await repo.getMemoryEpoch('ch1');

    await repo.clearAllMemory('ch1');
    final mem = await repo.getMemory('ch1');
    expect(mem.summary, '');
    expect(mem.userSummary, '');
    expect(mem.updatedAt, isNull);
    expect(await repo.getMemoryFacts('ch1'), isEmpty);
    expect(await repo.getMemoryCursors('ch1'), contains('conv1'));
    expect(await repo.getMemoryEpoch('ch1'), before + 1);
    // 另一角色不受影响。
    expect((await repo.getById('ch2'))!.name, '阿雪');
  });

  test('clearAllMemory(resetCursors: true) 删除该角色游标', () async {
    await repo.setMemoryCursor('ch1', 'conv1', DateTime(2026, 1, 3));
    await repo.setMemoryCursor('ch2', 'conv2', DateTime(2026, 1, 3));

    await repo.clearAllMemory('ch1', resetCursors: true);
    expect(await repo.getMemoryCursors('ch1'), isEmpty);
    expect(await repo.getMemoryCursors('ch2'), contains('conv2'));
  });

  test('单条 deleteMemoryFact 递增代数；删除角色清理代数 key', () async {
    final id = await addFact('ch1', '事实A');
    final before = await repo.getMemoryEpoch('ch1');
    await repo.deleteMemoryFact(id);
    expect(await repo.getMemoryEpoch('ch1'), before + 1);
    expect(await repo.getMemoryFacts('ch1'), isEmpty);

    await repo.delete('ch1');
    final rows = await (db.select(
      db.settings,
    )..where((t) => t.key.equals('memory_epoch_ch1'))).get();
    expect(rows, isEmpty);
  });

  test('getMemoryEpoch 未变更时为 0', () async {
    expect(await repo.getMemoryEpoch('ch1'), 0);
    // 写入记忆本身（摘要器路径）不递增代数。
    await repo.setMemory('ch1', summary: 's', updatedAt: DateTime(2026));
    expect(await repo.getMemoryEpoch('ch1'), 0);
  });
}
