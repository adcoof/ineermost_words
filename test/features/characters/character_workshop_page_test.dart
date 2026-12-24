/// 角色工坊 M2：多字段 patch 的应用与保存门禁。
library;

import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/application/character_assistant_service.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/presentation/character_workshop_page.dart';
import 'package:ai_roleplay_chat/features/chat/data/chat_api_client.dart';
import 'package:ai_roleplay_chat/features/settings/data/api_profile_repository.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:ai_roleplay_chat/features/settings/domain/api_profile.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoopApi implements ChatApiClient {
  @override
  Stream<ChatDelta> streamChat({
    required ApiProfile profile,
    required List<ApiMessage> messages,
    double? temperature,
    int? maxTokens,
    CancelToken? cancelToken,
    List<ApiTool>? tools,
  }) => const Stream.empty();

  @override
  Future<void> testConnection({
    required ApiProfile profile,
    CancelToken? cancelToken,
  }) async {}
}

class _FakeAssistant extends CharacterAssistantService {
  _FakeAssistant(
    ApiProfileRepository profiles, {
    this.patch = const CharacterPatch(
      justification: '把性格写得更具体',
      changes: [
        CharacterFieldChange(field: 'personality', value: '嘴上嫌弃，行动护短'),
        CharacterFieldChange(field: 'firstMessage', value: '……又来？'),
      ],
    ),
  }) : super(api: _NoopApi(), profiles: profiles);

  final CharacterPatch patch;
  CharacterPatchRequest? lastRequest;

  @override
  Future<CharacterPatch> revise(CharacterPatchRequest request) async {
    lastRequest = request;
    return patch;
  }
}

void main() {
  testWidgets('工坊：生成提案 → 应用 → 保存', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = CharacterRepository(db);
    final base = repo.blank().copyWith(
      name: '星野雀',
      description: '银白短发的傲娇大小姐',
      personality: '嘴硬心软',
      scenario: '放学后的天台',
      firstMessage: '……你怎么又来了？',
    );
    await repo.save(base);
    final assistant = _FakeAssistant(ApiProfileRepository(db));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          characterAssistantProvider.overrideWithValue(assistant),
        ],
        child: MaterialApp(home: CharacterWorkshopPage(character: base)),
      ),
    );

    await tester.enterText(find.byType(TextField), '把性格改得更嘴硬');
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();

    expect(find.textContaining('把性格写得更具体'), findsWidgets);
    expect(find.textContaining('嘴上嫌弃，行动护短'), findsWidgets);

    await tester.ensureVisible(find.text('全部应用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部应用'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final saved = await repo.getById(base.id);
    expect(saved!.personality, '嘴上嫌弃，行动护短');
    expect(saved.firstMessage, '……又来？');
  });

  testWidgets('工坊：AI 改写内容完整显示，应用后可在草稿卡展开查看', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = CharacterRepository(db);
    final base = repo.blank().copyWith(name: '星野雀', personality: '旧性格');
    await repo.save(base);

    final longValue = [
      '第一段：她嘴硬，遇到关心的人会先别过脸，再把话说反。',
      '第二段：行动上很护短，别人受欺负时第一个站出来。',
      '第三段：独处时会偷偷复述白天的对话，懊恼自己没表达好。',
      '第四段：被戳穿心事会沉默两秒，然后生硬地转移话题。',
      '第五段：真正被信任时会露出很少见的、放松的笑。',
    ].join('\n');
    final assistant = _FakeAssistant(
      ApiProfileRepository(db),
      patch: CharacterPatch(
        justification: '把性格扩写完整',
        changes: [CharacterFieldChange(field: 'personality', value: longValue)],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          characterAssistantProvider.overrideWithValue(assistant),
        ],
        child: MaterialApp(home: CharacterWorkshopPage(character: base)),
      ),
    );

    await tester.enterText(find.byType(TextField), '把性格写完整一点');
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();

    // 提案卡不再截断，完整建议文本直接可见。
    final suggestion = tester.widget<Text>(find.text('建议：$longValue'));
    expect(suggestion.maxLines, isNull);
    expect(suggestion.overflow, isNull);

    await tester.ensureVisible(find.text('全部应用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部应用'));
    await tester.pumpAndSettle();

    // 应用后提案卡消失，草稿卡可展开查看完整正文。
    expect(find.text('查看完整内容'), findsOneWidget);
    await tester.tap(find.text('查看完整内容'));
    await tester.pumpAndSettle();
    expect(find.text(longValue), findsOneWidget);
  });

  testWidgets('工坊：自定义系统提示词可保存并传入生成请求', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final assistant = _FakeAssistant(ApiProfileRepository(db));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          characterAssistantProvider.overrideWithValue(assistant),
        ],
        child: const MaterialApp(home: CharacterWorkshopPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置创作系统提示词'));
    await tester.pumpAndSettle();
    final promptField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.maxLength == kCharacterCreatorSystemPromptMaxChars,
    );
    await tester.enterText(promptField, '  多用黑色幽默  ');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(
      await AppSettingsRepository(db).characterCreatorSystemPrompt(),
      '多用黑色幽默',
    );
    expect(find.text('编辑创作系统提示词'), findsOneWidget);

    // 等保存提示条消失，避免遮挡底部生成按钮。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '生成一个克制的角色');
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();
    expect(assistant.lastRequest?.customSystemPrompt, '多用黑色幽默');

    await tester.tap(find.text('编辑创作系统提示词'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(await AppSettingsRepository(db).characterCreatorSystemPrompt(), '');
    expect(find.text('设置创作系统提示词'), findsOneWidget);
  });
}
