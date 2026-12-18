/// ChatController 空回复兜底：判空、单次自动重试、删除空占位、
/// 面向用户的错误提示，以及错误/取消路径不留空泡。
library;

import 'dart:async';

import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/core/errors/app_exception.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/chat/application/chat_controller.dart';
import 'package:ai_roleplay_chat/features/chat/application/memory_summarizer.dart';
import 'package:ai_roleplay_chat/features/chat/application/speech_sink.dart';
import 'package:ai_roleplay_chat/features/chat/application/title_generator.dart';
import 'package:ai_roleplay_chat/features/chat/data/chat_api_client.dart';
import 'package:ai_roleplay_chat/features/chat/data/chat_repository.dart';
import 'package:ai_roleplay_chat/features/chat/domain/models.dart';
import 'package:ai_roleplay_chat/features/settings/data/api_profile_repository.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:ai_roleplay_chat/features/settings/domain/api_profile.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Responder = Stream<ChatDelta> Function();

/// 按调用次序返回预设流；超出后复用最后一条。记录每次的 maxTokens。
class _ScriptedApi implements ChatApiClient {
  _ScriptedApi(this.responses);

  List<_Responder> responses;
  int calls = 0;
  final List<int?> maxTokensHistory = [];
  final List<List<ApiMessage>> sentMessages = [];
  final List<ApiProfile> profileHistory = [];

  @override
  Stream<ChatDelta> streamChat({
    required ApiProfile profile,
    required List<ApiMessage> messages,
    double? temperature,
    int? maxTokens,
    List<ApiTool>? tools,
    CancelToken? cancelToken,
  }) {
    maxTokensHistory.add(maxTokens);
    sentMessages.add(List<ApiMessage>.from(messages));
    profileHistory.add(profile);
    final index = calls < responses.length ? calls : responses.length - 1;
    calls++;
    return responses[index]();
  }

  @override
  Future<void> testConnection({
    required ApiProfile profile,
    CancelToken? cancelToken,
  }) async {}
}

class _NoopTitleGenerator extends TitleGenerator {
  _NoopTitleGenerator({
    required super.chatRepo,
    required super.profileRepo,
    required super.api,
  });

  @override
  Future<void> maybeRefine({required String conversationId}) async {}
}

class _NoopMemorySummarizer extends MemorySummarizer {
  _NoopMemorySummarizer({
    required super.chatRepo,
    required super.characterRepo,
    required super.profileRepo,
    required super.api,
  });

  @override
  Future<void> maybeUpdateMemory({
    required String conversationId,
    required String characterId,
  }) async {}
}

void main() {
  late AppDatabase db;
  late ChatRepository chatRepo;
  late ApiProfileRepository profileRepo;
  late _ScriptedApi api;
  late ProviderContainer container;
  late ChatController controller;

  const profile = ApiProfile(
    id: 'p1',
    name: '测试',
    baseUrl: 'https://example.com/v1',
    apiKey: 'sk-test',
    model: 'm1',
    temperature: 1.0,
    maxTokens: 512,
    extraHeaders: '{}',
    isDefault: true,
  );

  _Responder text(String value, {String finish = 'stop'}) =>
      () => Stream.fromIterable([
        ChatDelta(content: value),
        ChatDelta(finishReason: finish),
      ]);

  _Responder empty({String? finish}) =>
      () => Stream.fromIterable([ChatDelta(finishReason: finish)]);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    chatRepo = ChatRepository(db);
    profileRepo = ApiProfileRepository(db);
    await profileRepo.save(profile);
    api = _ScriptedApi([]);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        chatApiClientProvider.overrideWithValue(api),
        speechSinkProvider.overrideWithValue(const NoopSpeechSink()),
        titleGeneratorProvider.overrideWith(
          (ref) => _NoopTitleGenerator(
            chatRepo: chatRepo,
            profileRepo: profileRepo,
            api: api,
          ),
        ),
        memorySummarizerProvider.overrideWith(
          (ref) => _NoopMemorySummarizer(
            chatRepo: chatRepo,
            characterRepo: CharacterRepository(db),
            profileRepo: profileRepo,
            api: api,
          ),
        ),
      ],
    );
    controller = container.read(chatControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<List<ChatMessage>> assistantMessages() async {
    final convId = container.read(chatControllerProvider).conversationId!;
    final all = await chatRepo.watchMessages(convId).first;
    return all.where((m) => m.role == ChatRole.assistant).toList();
  }

  test('正常回复：落一条 done 正文，无错误提示', () async {
    api.responses = [text('你好')];
    await controller.send('hi');

    final replies = await assistantMessages();
    expect(replies, hasLength(1));
    expect(replies.single.content, '你好');
    expect(replies.single.status, MessageStatus.done);
    expect(container.read(chatControllerProvider).errorText, isNull);
    expect(container.read(chatControllerProvider).isStreaming, isFalse);
  });

  test('打开会话预计算上下文用量', () async {
    final conv = await chatRepo.createConversation(apiProfileId: 'p1');
    await chatRepo.insertMessage(
      conversationId: conv.id,
      role: ChatRole.user,
      content: '你好，今天天气不错',
      rawContent: '你好，今天天气不错',
    );
    controller.bindConversation(conv.id);
    await controller.refreshContextUsage(conversationId: conv.id);

    final usage = container.read(chatControllerProvider).contextUsage;
    expect(usage, isNotNull);
    expect(usage!.usedTokens, greaterThan(0));
    expect(usage.historyTokens, greaterThan(0));
  });

  test('旧会话 pin 的供应商不存在时回退默认配置', () async {
    final conv = await chatRepo.createConversation(apiProfileId: 'ghost');
    controller.bindConversation(conv.id);
    api.responses = [text('回退成功')];

    await controller.send('hi');

    final replies = await assistantMessages();
    expect(replies, hasLength(1));
    expect(replies.single.content, '回退成功');
    expect(container.read(chatControllerProvider).errorText, isNull);
  });

  test('重试上一条失败消息：不重复用户消息', () async {
    api.responses = [
      () => Stream<ChatDelta>.error(const ServerException('boom')),
      () => Stream.value(const ChatDelta(content: '重试成功')),
    ];
    await controller.send('hi');
    expect(container.read(chatControllerProvider).errorText, isNotNull);

    await controller.retryLastTurn();

    final convId = container.read(chatControllerProvider).conversationId!;
    final all = await chatRepo.watchMessages(convId).first;
    expect(all.where((m) => m.role == ChatRole.user), hasLength(1));
    expect(all.last.content, '重试成功');
    expect(all.last.status, MessageStatus.done);
  });

  test('发送后写入 contextUsage，窗口大小来自设置', () async {
    await AppSettingsRepository(db).setContextWindowTokens(1024);
    api.responses = [text('你好')];
    await controller.send('hi');

    final usage = container.read(chatControllerProvider).contextUsage;
    expect(usage, isNotNull);
    expect(usage!.windowTokens, 1024);
    expect(usage.usedTokens, greaterThan(0));
  });

  test('首轮空流：自动重试一次，第二轮成功且只留一条消息', () async {
    api.responses = [empty(), text('第二次')];
    await controller.send('hi');

    expect(api.calls, 2);
    final replies = await assistantMessages();
    expect(replies, hasLength(1));
    expect(replies.single.content, '第二次');
    expect(replies.single.status, MessageStatus.done);
    expect(container.read(chatControllerProvider).errorText, isNull);
  });

  test('两轮都空：删除空占位、只留用户消息、给出提示', () async {
    api.responses = [empty(), empty()];
    await controller.send('hi');

    expect(api.calls, 2);
    final replies = await assistantMessages();
    expect(replies, isEmpty);
    final convId = container.read(chatControllerProvider).conversationId!;
    final all = await chatRepo.watchMessages(convId).first;
    expect(all, hasLength(1));
    expect(all.single.role, ChatRole.user);
    expect(container.read(chatControllerProvider).errorText, isNotNull);
    expect(
      container.read(chatControllerProvider).errorText,
      contains('没有返回内容'),
    );
  });

  test('关闭自动重试：空流只调用一次', () async {
    await AppSettingsRepository(db).setAutoRetryEnabled(false);
    api.responses = [empty(), text('不该出现')];
    await controller.send('hi');

    expect(api.calls, 1);
    expect(await assistantMessages(), isEmpty);
    expect(container.read(chatControllerProvider).errorText, isNotNull);
  });

  test('length 截断重试：预算提升到 max(2x, 1024)', () async {
    api.responses = [empty(finish: 'length'), text('加预算后')];
    await controller.send('hi');

    expect(api.calls, 2);
    expect(api.maxTokensHistory, [null, 1024]);
    final replies = await assistantMessages();
    expect(replies.single.content, '加预算后');
  });

  test('reasoning-only：正文不误写推理内容，提示检查输出预算', () async {
    _Responder reasoningOnly() =>
        () => Stream.fromIterable([
          const ChatDelta(reasoning: '让我想想'),
          const ChatDelta(finishReason: 'stop'),
        ]);
    api.responses = [reasoningOnly(), reasoningOnly()];
    await controller.send('hi');

    expect(api.calls, 2);
    expect(await assistantMessages(), isEmpty);
    final error = container.read(chatControllerProvider).errorText;
    expect(error, isNotNull);
    expect(error, contains('推理'));
  });

  test('content_filter：不重试，提示安全策略', () async {
    api.responses = [empty(finish: 'content_filter')];
    await controller.send('hi');

    expect(api.calls, 1);
    expect(await assistantMessages(), isEmpty);
    expect(container.read(chatControllerProvider).errorText, contains('安全策略'));
  });

  test('流中途异常但已有正文：保留半截并标记 error', () async {
    api.responses = [
      () async* {
        yield const ChatDelta(content: '半句');
        throw const ServerException('boom');
      },
    ];
    await controller.send('hi');

    final replies = await assistantMessages();
    expect(replies, hasLength(1));
    expect(replies.single.content, '半句');
    expect(replies.single.status, MessageStatus.error);
    expect(container.read(chatControllerProvider).errorText, 'boom');
  });

  test('流中途取消但已有正文：保留半截并标记 done', () async {
    api.responses = [
      () async* {
        yield const ChatDelta(content: '半句');
        throw const CancelledException('用户停止');
      },
    ];
    await controller.send('hi');

    final replies = await assistantMessages();
    expect(replies, hasLength(1));
    expect(replies.single.content, '半句');
    expect(replies.single.status, MessageStatus.done);
    expect(container.read(chatControllerProvider).isStreaming, isFalse);
    expect(container.read(chatControllerProvider).errorText, isNull);
  });

  test('模型输出 [P] 分段：落两条消息，不触发兜底补切', () async {
    api.responses = [text('第一段\n[P]\n第二段\n')];
    await controller.send('hi');

    final replies = await assistantMessages();
    expect(replies, hasLength(2));
    expect(replies[0].content, contains('第一段'));
    expect(replies[1].content, contains('第二段'));
    expect(replies.every((m) => m.status == MessageStatus.done), isTrue);
  });

  test('回复条数/长度：角色配置生效，会话覆盖优先，超上限 [P] 被吞掉', () async {
    final charRepo = CharacterRepository(db);
    await charRepo.save(
      Character(
        id: 'ch1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await charRepo.setCharacterReplySettings(
      'ch1',
      maxSegments: 2,
      maxChars: 30,
    );
    final conv = await chatRepo.createConversation(
      apiProfileId: 'p1',
      characterId: 'ch1',
    );
    controller.bindConversation(conv.id);

    api.responses = [text('第一段\n[P]\n第二段\n[P]\n第三段\n')];
    await controller.send('hi');
    var replies = await assistantMessages();
    expect(replies, hasLength(2));
    expect(replies[0].content.trim(), '第一段');
    expect(replies[1].content.trim(), '第二段\n第三段');
    var tagMsg = api.sentMessages[0].lastWhere((m) => m.role == 'system');
    expect(tagMsg.content, contains('最多 2 段'));
    expect(tagMsg.content, contains('30 字以内'));

    // 会话覆盖：1 段 / 150 字，优先于角色配置。
    await chatRepo.setConversationReplySettings(
      conv.id,
      maxSegments: 1,
      maxChars: 150,
    );
    api.responses = [text('甲\n[P]\n乙\n')];
    await controller.send('再来');
    replies = await assistantMessages();
    expect(replies, hasLength(3));
    expect(replies.last.content.trim(), '甲\n乙');
    tagMsg = api.sentMessages[1].lastWhere((m) => m.role == 'system');
    expect(tagMsg.content, contains('只发一条消息'));
    expect(tagMsg.content, contains('150 字以内'));
  });

  group('候选回复 / 重新生成 / 编辑 / 开场白（v14）', () {
    test('重新生成：旧正文落候选，新正文成为当前候选', () async {
      final conv = await chatRepo.createConversation(apiProfileId: profile.id);
      controller.bindConversation(conv.id);
      await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.user,
        content: 'hi',
        rawContent: 'hi',
      );
      final assistant = await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.assistant,
        content: '旧回复',
        rawContent: '旧回复',
        status: MessageStatus.done,
      );
      api.responses = [text('新回复')];
      expect(await controller.regenerateMessage(assistant.id), isTrue);

      final message = await chatRepo.getMessage(assistant.id);
      expect(message!.content, '新回复');
      expect(message.status, MessageStatus.done);
      final variants = await chatRepo.getVariants(assistant.id);
      expect(variants.length, 2);
      expect(
        variants.firstWhere((v) => v.id == message.activeVariantId).content,
        '新回复',
      );
    });

    test('swipe 切换候选不发请求，编辑保存为候选', () async {
      final conv = await chatRepo.createConversation(apiProfileId: profile.id);
      controller.bindConversation(conv.id);
      await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.user,
        content: 'hi',
        rawContent: 'hi',
      );
      final assistant = await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.assistant,
        content: '旧回复',
        rawContent: '旧回复',
        status: MessageStatus.done,
      );
      api.responses = [text('新回复')];
      await controller.regenerateMessage(assistant.id);

      final callsBefore = api.calls;
      expect(await controller.switchVariant(assistant.id, -1), isTrue);
      expect(api.calls, callsBefore);
      expect((await chatRepo.getMessage(assistant.id))!.content, '旧回复');

      expect(await controller.editMessage(assistant.id, '编辑版'), isTrue);
      final message = await chatRepo.getMessage(assistant.id);
      expect(message!.content, '编辑版');
      final variants = await chatRepo.getVariants(assistant.id);
      expect(variants.any((v) => v.content == '编辑版'), isTrue);
    });

    test('无用户消息时可循环开场白', () async {
      final chars = CharacterRepository(db);
      final character = chars.blank().copyWith(
        name: '小雨',
        firstMessage: '主开场',
        alternateGreetings: const ['备用开场'],
      );
      await chars.save(character);
      final conv = await chatRepo.createConversation(
        apiProfileId: profile.id,
        characterId: character.id,
      );
      controller.bindConversation(conv.id);
      final first = await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.assistant,
        content: '主开场',
        rawContent: '主开场',
        status: MessageStatus.done,
      );

      expect(await controller.cycleAlternateGreeting(), isTrue);
      expect((await chatRepo.getMessage(first.id))!.content, '备用开场');
      expect(await controller.cycleAlternateGreeting(), isTrue);
      expect((await chatRepo.getMessage(first.id))!.content, '主开场');
    });
  });
  group('群聊与分支（v16）', () {
    Future<void> seedChar(String id, String name) async {
      await CharacterRepository(db).save(
        Character(
          id: id,
          name: name,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
    }

    test('群聊轮换：A 之后 B 发言，消息带 speaker', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B')];

      await controller.send('hi');
      await controller.send('again');

      final assistants = await assistantMessages();
      expect(assistants.map((m) => m.speakerCharacterId), ['a', 'b']);
    });

    test('群成员独立供应商优先于会话供应商', () async {
      const other = ApiProfile(
        id: 'p2',
        name: '另一个供应商',
        baseUrl: 'https://example.com/v1',
        apiKey: 'sk-test-2',
        model: 'm2',
        temperature: 0.8,
        maxTokens: 512,
        extraHeaders: '{}',
        isDefault: false,
      );
      await profileRepo.save(other);
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setParticipantApiProfile(conv.id, 'b', 'p2');
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B')];

      await controller.send('hi');
      await controller.send('again');

      // A 跟随会话 p1，B 使用自己的 p2。
      expect(api.profileHistory.map((p) => p.id).toList(), ['p1', 'p2']);
    });

    test('群成员供应商被删除时回退会话供应商', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setParticipantApiProfile(conv.id, 'b', 'ghost');
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B')];

      await controller.send('hi');
      await controller.send('again');

      expect(api.profileHistory.map((p) => p.id).toList(), ['p1', 'p1']);
    });

    test('continueGroup 每一轮使用当前发言角色的供应商', () async {
      const other = ApiProfile(
        id: 'p2',
        name: '另一个供应商',
        baseUrl: 'https://example.com/v1',
        apiKey: 'sk-test-2',
        model: 'm2',
        temperature: 0.8,
        maxTokens: 512,
        extraHeaders: '{}',
        isDefault: false,
      );
      await profileRepo.save(other);
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setParticipantApiProfile(conv.id, 'b', 'p2');
      controller.bindConversation(conv.id);
      api.responses = [text('A 对 B 说'), text('B 回 A')];

      await controller.continueGroup(rounds: 2);

      expect(api.profileHistory.map((p) => p.id).toList(), ['p1', 'p2']);
    });

    test('重新生成群消息沿用该发言人的角色卡与供应商', () async {
      const other = ApiProfile(
        id: 'p2',
        name: '另一个供应商',
        baseUrl: 'https://example.com/v1',
        apiKey: 'sk-test-2',
        model: 'm2',
        temperature: 0.8,
        maxTokens: 512,
        extraHeaders: '{}',
        isDefault: false,
      );
      await profileRepo.save(other);
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setParticipantApiProfile(conv.id, 'b', 'p2');
      controller.bindConversation(conv.id);
      await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.user,
        content: 'hi',
        rawContent: 'hi',
      );
      final message = await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.assistant,
        content: 'B 旧回复',
        rawContent: 'B 旧回复',
        status: MessageStatus.done,
        speakerCharacterId: 'b',
      );
      api.responses = [text('B 新回复')];

      expect(await controller.regenerateMessage(message.id), isTrue);

      // 用的是 B 自己的供应商，而不是会话的 p1。
      expect(api.profileHistory.single.id, 'p2');
      // 系统提示按 B 的角色卡组装，而不是会话主角色 A。
      expect(api.sentMessages.single.first.content.contains('名字：角色B'), isTrue);
      expect((await chatRepo.getMessage(message.id))!.speakerCharacterId, 'b');
    });

    test('静音成员跳过自动轮转', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setParticipantEnabled(conv.id, 'a', false);
      controller.bindConversation(conv.id);
      api.responses = [text('from B'), text('from B again')];

      await controller.send('hi');
      await controller.send('again');

      final assistants = await assistantMessages();
      expect(assistants.map((m) => m.speakerCharacterId), ['b', 'b']);
    });

    test('Force Talk 指定下一位，只生效一轮且可覆盖静音', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setParticipantEnabled(conv.id, 'b', false);
      controller.bindConversation(conv.id);
      controller.forceSpeaker('b');
      api.responses = [text('forced B'), text('next A')];

      await controller.send('hi');
      var assistants = await assistantMessages();
      expect(assistants.single.speakerCharacterId, 'b');
      // 强制标记在发送后清空。
      expect(container.read(chatControllerProvider).forcedSpeakerId, isNull);

      await controller.send('again');
      assistants = await assistantMessages();
      // B 被静音，强制只作用一轮；下一轮自动轮转回到 A。
      expect(assistants.map((m) => m.speakerCharacterId).toList(), ['b', 'a']);
    });

    test('群聊分段回复的每一段都带当前 speaker', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      controller.forceSpeaker('b');
      api.responses = [text('第一段\n[P]\n第二段')];

      await controller.send('hi');

      final assistants = await assistantMessages();
      expect(assistants, hasLength(2));
      expect(assistants.map((m) => m.speakerCharacterId).toList(), ['b', 'b']);
    });

    test('maybeAutoContinueGroup：用户一句后补齐全员回复 + 拌嘴轮数', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('A 首条'), text('B 回复'), text('A 拌嘴'), text('B 拌嘴')];

      await controller.send('hi');
      await controller.maybeAutoContinueGroup();

      final all = await chatRepo.watchMessages(conv.id).first;
      final assistants = all
          .where((m) => m.role == ChatRole.assistant)
          .toList();
      expect(assistants.map((m) => m.speakerCharacterId).toList(), [
        'a',
        'b',
        'a',
        'b',
      ]);
      expect(all.where((m) => m.role == ChatRole.user), hasLength(1));
    });

    test('关闭全员回复时 maybeAutoContinueGroup 不追加', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      await chatRepo.setGroupSettings(conv.id, autoReply: false);
      controller.bindConversation(conv.id);
      api.responses = [text('A only')];

      await controller.send('hi');
      await controller.maybeAutoContinueGroup();

      final assistants = await assistantMessages();
      expect(assistants, hasLength(1));
    });

    test('continueGroup：不插用户消息，角色之间连续对话', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('A 对 B 说'), text('B 回 A')];

      await controller.continueGroup(rounds: 2);

      final all = await chatRepo.watchMessages(conv.id).first;
      expect(all.where((m) => m.role == ChatRole.user), isEmpty);
      final assistants = all
          .where((m) => m.role == ChatRole.assistant)
          .toList();
      expect(assistants.map((m) => m.speakerCharacterId).toList(), ['a', 'b']);
      // 第二次请求带群聊指令，并要求回应上一角色。
      final secondPrompt = api.sentMessages[1];
      expect(
        secondPrompt.any(
          (m) => m.role == 'system' && m.content.contains('多人聊天'),
        ),
        isTrue,
      );
      expect(
        secondPrompt.any(
          (m) => m.role == 'system' && m.content.contains('最近一条消息来自【角色A】'),
        ),
        isTrue,
      );
    });

    test('continueGroup 分段回复的每一段都带当前 speaker', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('第一段\n[P]\n第二段')];

      await controller.continueGroup(rounds: 1);

      final assistants = await assistantMessages();
      expect(assistants, hasLength(2));
      expect(assistants.map((m) => m.speakerCharacterId).toList(), ['a', 'a']);
    });

    test('群聊历史把其他角色发言转成带名字的 user', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B'), text('from A again')];

      await controller.send('hi');
      await controller.send('again');
      await controller.send('third');

      final sent = api.sentMessages[1];
      expect(
        sent.any((m) => m.role == 'user' && m.content.contains('【角色A】')),
        isTrue,
      );
    });

    test('群聊用户发言也带说话人说明和【用户】前缀', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B')];

      await controller.send('hi');
      await controller.send('again');

      // 第一条（用户刚发言）就带群聊说明，而不是只有角色互聊时才带。
      final first = api.sentMessages[0];
      expect(
        first.any((m) => m.role == 'system' && m.content.contains('群聊说明')),
        isTrue,
      );
      expect(
        first.any(
          (m) => m.role == 'system' && m.content.contains('【用户】开头的是真实用户'),
        ),
        isTrue,
      );
      expect(first.last.role, 'user');
      expect(first.last.content, '【用户】hi');

      // 第二轮：用户历史带【用户】，其他角色发言带角色名。
      final second = api.sentMessages[1];
      final userTurns = second.where((m) => m.role == 'user').toList();
      expect(userTurns.any((m) => m.content == '【用户】hi'), isTrue);
      expect(userTurns.any((m) => m.content.startsWith('【角色A】from A')), isTrue);
      expect(second.last.content, '【用户】again');
    });

    test('群聊使用用户昵称标注真人发言', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      await AppSettingsRepository(db).setUserNickname('小明');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B')];

      await controller.send('hi');
      await controller.send('again');

      final first = api.sentMessages[0];
      expect(
        first.any(
          (m) => m.role == 'system' && m.content.contains('群成员：小明、角色B'),
        ),
        isTrue,
      );
      expect(
        first.any(
          (m) => m.role == 'system' && m.content.contains('以【小明】开头的是真实用户'),
        ),
        isTrue,
      );
      expect(first.last.content, '【小明】hi');

      // 历史里的用户消息同样使用昵称，而不是固定「用户」。
      final second = api.sentMessages[1];
      expect(
        second.any((m) => m.role == 'user' && m.content == '【小明】hi'),
        isTrue,
      );
      expect(second.last.content, '【小明】again');
    });

    test('昵称与角色重名时追加（用户）避免归属混淆', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      await AppSettingsRepository(db).setUserNickname('角色A');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('from A')];

      await controller.send('hi'); // 轮转从 A 开始。

      final sent = api.sentMessages[0];
      expect(
        sent.any(
          (m) => m.role == 'system' && m.content.contains('以【角色A（用户）】开头的是真实用户'),
        ),
        isTrue,
      );
      expect(sent.last.content, '【角色A（用户）】hi');
    });

    test('群聊历史里自己的发言保持 assistant，不被转成用户', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('from A'), text('from B'), text('from A again')];

      await controller.send('hi');
      await controller.send('again');
      await controller.send('third');

      // 第三轮回到 A：A 自己的旧发言是 assistant，B 与用户都带前缀。
      final third = api.sentMessages[2];
      expect(
        third.any((m) => m.role == 'assistant' && m.content == 'from A'),
        isTrue,
      );
      expect(
        third.any((m) => m.role == 'user' && m.content.startsWith('【角色B】')),
        isTrue,
      );
      expect(
        third.any((m) => m.role == 'user' && m.content == '【用户】again'),
        isTrue,
      );
      expect(third.every((m) => !m.content.startsWith('【角色A】')), isTrue);
    });

    test('单聊不带群聊说明和【用户】前缀', () async {
      await seedChar('a', '角色A');
      final conv = await chatRepo.createConversation(
        apiProfileId: 'p1',
        characterId: 'a',
      );
      controller.bindConversation(conv.id);
      api.responses = [text('ok')];

      await controller.send('hi');

      final sent = api.sentMessages.single;
      expect(sent.any((m) => m.content.contains('群聊说明')), isFalse);
      expect(sent.last.role, 'user');
      expect(sent.last.content, 'hi');
    });

    test('continueGroup 上一条是自己时不声称消息来自自己', () async {
      await seedChar('a', '角色A');
      await seedChar('b', '角色B');
      final conv = await chatRepo.createGroupConversation(
        apiProfileId: 'p1',
        characterIds: ['a', 'b'],
      );
      controller.bindConversation(conv.id);
      api.responses = [text('A 的第一句'), text('A 的第二句')];

      await controller.send('hi'); // 轮转从 A 开始。
      controller.forceSpeaker('a');
      await controller.continueGroup(rounds: 1);

      final prompt = api.sentMessages[1];
      expect(
        prompt.any((m) => m.role == 'system' && m.content.contains('你刚说过话')),
        isTrue,
      );
      expect(prompt.any((m) => m.content.contains('最近一条消息来自【角色A】')), isFalse);
    });

    test('branchFromMessage 返回新会话并复制前缀', () async {
      final conv = await chatRepo.createConversation(
        apiProfileId: 'p1',
        characterId: 'a',
      );
      controller.bindConversation(conv.id);
      final u = await chatRepo.insertMessage(
        conversationId: conv.id,
        role: ChatRole.user,
        content: '起点',
      );
      final newId = await controller.branchFromMessage(u.id);
      expect(newId, isNotNull);
      final branch = await chatRepo.getConversation(newId!);
      expect(branch!.parentConversationId, conv.id);
      expect(branch.branchFromMessageId, u.id);
      final msgs = await chatRepo.watchMessages(newId).first;
      expect(msgs.map((m) => m.content), ['起点']);
    });
  });
}
