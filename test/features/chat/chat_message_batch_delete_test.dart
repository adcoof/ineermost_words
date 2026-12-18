import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/chat/data/chat_repository.dart';
import 'package:ai_roleplay_chat/features/chat/domain/models.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ChatRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ChatRepository(db);
  });

  tearDown(() => db.close());

  Future<Conversation> newConv(String title) =>
      repo.createConversation(apiProfileId: 'p1', title: title);

  Future<ChatMessage> addMsg(
    String convId,
    String content, {
    ChatRole role = ChatRole.user,
  }) => repo.insertMessage(
    conversationId: convId,
    role: role,
    content: content,
    rawContent: content,
  );

  test('deleteMessages：批量删除含候选回复，返回数量，跨会话 id 不删', () async {
    final c1 = await newConv('c1');
    final c2 = await newConv('c2');
    final m1 = await addMsg(c1.id, '一');
    final m2 = await addMsg(c1.id, '二', role: ChatRole.assistant);
    final m3 = await addMsg(c1.id, '三');
    final other = await addMsg(c2.id, '别的会话');

    await repo.addVariant(
      MessageVariant(
        id: 'v1',
        messageId: m1.id,
        content: '候选1',
        rawContent: '候选1',
        emotionEvents: '[]',
        createdAt: DateTime(2026),
      ),
    );
    await repo.addVariant(
      MessageVariant(
        id: 'v2',
        messageId: m2.id,
        content: '候选2',
        rawContent: '候选2',
        emotionEvents: '[]',
        createdAt: DateTime(2026),
      ),
    );

    final n = await repo.deleteMessages(c1.id, [m1.id, m2.id, other.id, m1.id]);
    expect(n, 2);
    final left = await repo.watchMessages(c1.id).first;
    expect(left.map((m) => m.id), [m3.id]);
    expect(await repo.getVariants(m1.id), isEmpty);
    expect(await repo.getVariants(m2.id), isEmpty);
    expect((await repo.watchMessages(c2.id).first).single.id, other.id);
    expect(await repo.getMessage(m1.id), isNull);
    expect(await repo.getMessage(other.id), isNotNull);
  });

  test('deleteMessages：空列表为空操作', () async {
    final c = await newConv('c');
    final m = await addMsg(c.id, '一');
    expect(await repo.deleteMessages(c.id, const []), 0);
    expect(await repo.getMessage(m.id), isNotNull);
  });

  test('deleteMessages：超过 500 条分块删除', () async {
    final c = await newConv('c');
    final ids = <String>[];
    for (var i = 0; i < 510; i++) {
      final id = 'm$i';
      ids.add(id);
      await db
          .into(db.messages)
          .insert(
            MessagesCompanion(
              id: Value(id),
              conversationId: Value(c.id),
              role: Value(ChatRole.user.wire),
              content: Value('内容$i'),
              rawContent: Value('内容$i'),
              createdAt: Value(DateTime(2026, 1, 1, 0, 0, i)),
            ),
          );
    }
    final n = await repo.deleteMessages(c.id, ids);
    expect(n, 510);
    expect(await repo.watchMessages(c.id).first, isEmpty);
  });

  test('deleteMessage 单条删除行为保持不变', () async {
    final c = await newConv('c');
    final m = await addMsg(c.id, '一');
    await repo.deleteMessage(m.id);
    expect(await repo.getMessage(m.id), isNull);
  });
}
