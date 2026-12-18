import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/application/prompt_assembler.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_card_exporter.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/data/silly_tavern_importer.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/characters/domain/reply_settings.dart';
import 'package:ai_roleplay_chat/features/chat/data/chat_repository.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('reply settings domain', () {
    test('范围 clamp 与句数提示', () {
      expect(clampReplySegments(0), 1);
      expect(clampReplySegments(99), 8);
      expect(clampReplySegments(4), 4);
      expect(clampReplyChars(1), 20);
      expect(clampReplyChars(999), 500);
      expect(replySentenceHint(30), '1 句以内');
      expect(replySentenceHint(80), '1–3 句');
      expect(replySentenceHint(150), '2–5 句');
      expect(replySentenceHint(240), contains('句'));
    });

    test('resolveReplySettings：按维度 会话 > 角色 > 全局', () {
      final r = resolveReplySettings(
        conversationSegments: 2,
        conversationChars: null,
        character: const CharacterReplySettings(maxSegments: 6, maxChars: 120),
        globalSegments: 4,
        globalChars: 80,
      );
      expect(r.maxSegments, 2);
      expect(r.segmentsSource, ReplySettingSource.conversation);
      expect(r.maxChars, 120);
      expect(r.charsSource, ReplySettingSource.character);

      final onlyChar = resolveReplySettings(
        conversationSegments: null,
        conversationChars: 200,
        character: const CharacterReplySettings(maxSegments: 6),
        globalSegments: 4,
        globalChars: 80,
      );
      expect(onlyChar.maxSegments, 6);
      expect(onlyChar.segmentsSource, ReplySettingSource.character);
      expect(onlyChar.maxChars, 200);
      expect(onlyChar.charsSource, ReplySettingSource.conversation);

      final fallback = resolveReplySettings(
        globalSegments: 5,
        globalChars: 100,
      );
      expect(fallback.maxSegments, 5);
      expect(fallback.maxChars, 100);
      expect(fallback.segmentsSource, ReplySettingSource.global);
      expect(fallback.charsSource, ReplySettingSource.global);
    });

    test('云端合并：仅云端改动采用云端、仅本地改动保留本地', () {
      const synced = CharacterReplySettings(maxSegments: 4, maxChars: 80);
      const local = CharacterReplySettings(maxSegments: 5, maxChars: 80);
      const cloud = CharacterReplySettings(maxSegments: 4, maxChars: 120);
      final merged = mergeReplySettingsFromCloud(
        local: local,
        cloud: cloud,
        synced: synced,
      );
      expect(merged.conflictSegments, isFalse);
      expect(merged.conflictChars, isFalse);
      expect(merged.maxSegments, 5); // 云端未改该维 → 保留本地
      expect(merged.maxChars, 120); // 本地未改该维 → 采用云端
    });

    test('云端合并：两边都改且不同 → 标记冲突并按选择解决', () {
      const synced = CharacterReplySettings(maxSegments: 2);
      const local = CharacterReplySettings(maxSegments: 5, maxChars: 120);
      const cloud = CharacterReplySettings(maxSegments: 3, maxChars: 200);
      final plan = mergeReplySettingsFromCloud(
        local: local,
        cloud: cloud,
        synced: synced,
      );
      expect(plan.conflictSegments, isTrue);
      expect(plan.conflictChars, isTrue);
      expect(plan.maxSegments, 5); // auto 默认保留本地
      expect(plan.maxChars, 120);

      final resolved = mergeReplySettingsFromCloud(
        local: local,
        cloud: cloud,
        synced: synced,
        segmentsChoice: ReplyCloudChoice.useCloud,
        charsChoice: ReplyCloudChoice.keepLocal,
      );
      expect(resolved.hasConflict, isFalse);
      expect(resolved.maxSegments, 3);
      expect(resolved.maxChars, 120);
    });

    test('云端合并：相同值不算冲突；快照为空表示跟随全局', () {
      const local = CharacterReplySettings(maxSegments: 4);
      const cloud = CharacterReplySettings(maxSegments: 4, maxChars: 150);
      final merged = mergeReplySettingsFromCloud(
        local: local,
        cloud: cloud,
        synced: null,
      );
      expect(merged.hasConflict, isFalse);
      expect(merged.maxSegments, 4);
      expect(merged.maxChars, 150); // 本地快照为 null（跟随全局）→ 仅云端设了长度
    });

    test('CharacterReplySettings copyWith 清除维度与归一化', () {
      const s = CharacterReplySettings(maxSegments: 99, maxChars: 5);
      expect(
        s.normalized(),
        const CharacterReplySettings(maxSegments: 8, maxChars: 20),
      );
      expect(s.copyWith(clearSegments: true).maxSegments, isNull);
      expect(s.copyWith(maxChars: 60).maxChars, 60);
      expect(const CharacterReplySettings().isEmpty, isTrue);
    });
  });

  group('persistence', () {
    late AppDatabase db;
    late CharacterRepository charRepo;
    late ChatRepository chatRepo;
    late AppSettingsRepository settingsRepo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      charRepo = CharacterRepository(db);
      chatRepo = ChatRepository(db);
      settingsRepo = AppSettingsRepository(db);
    });

    tearDown(() => db.close());

    Future<void> seedChar(String id) => charRepo.save(
      Character(
        id: id,
        name: id,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );

    test('全局默认值、clamp 与持久化', () async {
      expect(await settingsRepo.replyMaxSegments(), kReplySegmentsDefault);
      expect(await settingsRepo.replyMaxChars(), kReplyCharsDefault);
      await settingsRepo.setReplyMaxSegments(99);
      await settingsRepo.setReplyMaxChars(5);
      expect(await settingsRepo.replyMaxSegments(), kReplySegmentsMax);
      expect(await settingsRepo.replyMaxChars(), kReplyCharsMin);
      await settingsRepo.setReplyMaxSegments(3);
      await settingsRepo.setReplyMaxChars(120);
      expect(await settingsRepo.replyMaxSegments(), 3);
      expect(await settingsRepo.replyMaxChars(), 120);
    });

    test('角色配置读写/部分维度跟随全局/清除', () async {
      await seedChar('ch1');
      expect(await charRepo.getCharacterReplySettings('ch1'), isNull);

      await charRepo.setCharacterReplySettings(
        'ch1',
        maxSegments: 6,
        maxChars: null,
      );
      expect(
        await charRepo.getCharacterReplySettings('ch1'),
        const CharacterReplySettings(maxSegments: 6),
      );
      final all = await charRepo.getAllCharacterReplySettings();
      expect(all['ch1'], const CharacterReplySettings(maxSegments: 6));

      await charRepo.setCharacterReplySettings(
        'ch1',
        maxSegments: null,
        maxChars: 150,
      );
      expect(
        await charRepo.getCharacterReplySettings('ch1'),
        const CharacterReplySettings(maxChars: 150),
      );

      await charRepo.clearCharacterReplySettings('ch1');
      expect(await charRepo.getCharacterReplySettings('ch1'), isNull);
      expect(await charRepo.getAllCharacterReplySettings(), isEmpty);
    });

    test('批量应用：不修改/跟随/自定义组合与不存在角色', () async {
      await seedChar('ch1');
      await seedChar('ch2');
      await charRepo.setCharacterReplySettings(
        'ch1',
        maxSegments: 6,
        maxChars: 120,
      );

      // segments 自定义，chars 不修改：ch1 保留 chars，ch2 仅 segments。
      var n = await charRepo.applyReplySettingsToCharacters([
        'ch1',
        'ch2',
        'missing',
      ], segments: const ReplyOverrideValue.custom(3));
      expect(n, 2);
      expect(
        await charRepo.getCharacterReplySettings('ch1'),
        const CharacterReplySettings(maxSegments: 3, maxChars: 120),
      );
      expect(
        await charRepo.getCharacterReplySettings('ch2'),
        const CharacterReplySettings(maxSegments: 3),
      );

      // 两个维度都 keep 为空操作。
      n = await charRepo.applyReplySettingsToCharacters(['ch1']);
      expect(n, 0);
      expect(
        await charRepo.getCharacterReplySettings('ch1'),
        const CharacterReplySettings(maxSegments: 3, maxChars: 120),
      );

      // segments 跟随全局，chars 自定义：ch1 -> (null, 40)，ch2 -> (null, 40)。
      n = await charRepo.applyReplySettingsToCharacters(
        ['ch1', 'ch2'],
        segments: const ReplyOverrideValue.inherit(),
        chars: const ReplyOverrideValue.custom(40),
      );
      expect(n, 2);
      expect(
        await charRepo.getCharacterReplySettings('ch1'),
        const CharacterReplySettings(maxChars: 40),
      );
      expect(
        await charRepo.getCharacterReplySettings('ch2'),
        const CharacterReplySettings(maxChars: 40),
      );

      // 两维都恢复跟随 → 删行。
      await charRepo.applyReplySettingsToCharacters(
        ['ch1', 'ch2'],
        segments: const ReplyOverrideValue.inherit(),
        chars: const ReplyOverrideValue.inherit(),
      );
      expect(await charRepo.getAllCharacterReplySettings(), isEmpty);
    });

    test('删除角色级联清理回复配置', () async {
      await seedChar('ch1');
      await charRepo.setCharacterReplySettings(
        'ch1',
        maxSegments: 2,
        maxChars: 40,
      );
      await charRepo.delete('ch1');
      expect(await db.select(db.characterReplyOverrides).get(), isEmpty);
    });

    test('会话覆盖读写/清除/越界 clamp', () async {
      final conv = await chatRepo.createConversation(
        apiProfileId: 'p1',
        title: 't',
      );
      expect(conv.replyMaxSegments, isNull);
      expect(conv.replyMaxChars, isNull);
      var loaded = await chatRepo.getConversation(conv.id);
      expect(loaded!.replyMaxSegments, isNull);

      await chatRepo.setConversationReplySettings(
        conv.id,
        maxSegments: 2,
        maxChars: 120,
      );
      loaded = await chatRepo.getConversation(conv.id);
      expect(loaded!.replyMaxSegments, 2);
      expect(loaded.replyMaxChars, 120);

      await chatRepo.setConversationReplySettings(
        conv.id,
        maxSegments: 99,
        maxChars: 1,
      );
      loaded = await chatRepo.getConversation(conv.id);
      expect(loaded!.replyMaxSegments, kReplySegmentsMax);
      expect(loaded.replyMaxChars, kReplyCharsMin);

      await chatRepo.setConversationReplySettings(
        conv.id,
        maxSegments: null,
        maxChars: null,
      );
      loaded = await chatRepo.getConversation(conv.id);
      expect(loaded!.replyMaxSegments, isNull);
      expect(loaded.replyMaxChars, isNull);
    });

    test('角色配置成功应用后，删角色不影响其他角色', () async {
      await seedChar('ch1');
      await seedChar('ch2');
      await charRepo.applyReplySettingsToCharacters([
        'ch1',
        'ch2',
      ], segments: const ReplyOverrideValue.custom(2));
      await charRepo.delete('ch1');
      expect(await charRepo.getCharacterReplySettings('ch1'), isNull);
      expect(
        await charRepo.getCharacterReplySettings('ch2'),
        const CharacterReplySettings(maxSegments: 2),
      );
    });
  });

  group('card export / import', () {
    final character = Character(
      id: 'c1',
      name: '小雨',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    const exporter = CharacterCardExporter();
    const importer = SillyTavernImporter();

    test('导出写入 extensions.xinyu.reply；未配置时省略', () {
      final withReply = exporter.exportJsonString(
        format: CharacterCardFormat.v3Json,
        character: character,
        lore: const [],
        replySettings: const CharacterReplySettings(
          maxSegments: 2,
          maxChars: 120,
        ),
      );
      final decoded = jsonDecode(withReply) as Map<String, dynamic>;
      final xinyu =
          ((decoded['data'] as Map)['extensions'] as Map)['xinyu'] as Map;
      expect(xinyu['reply'], {'maxSegments': 2, 'maxChars': 120});

      final without = exporter.exportJsonString(
        format: CharacterCardFormat.v3Json,
        character: character,
        lore: const [],
      );
      final decoded2 = jsonDecode(without) as Map<String, dynamic>;
      final xinyu2 =
          ((decoded2['data'] as Map)['extensions'] as Map)['xinyu'] as Map;
      expect(xinyu2.containsKey('reply'), isFalse);
    });

    test('导入解析 xinyu.reply，越界夹取与非法类型告警', () {
      Map<String, dynamic> cardWith(Map<String, dynamic> reply) => {
        'spec': 'chara_card_v2',
        'data': {
          'name': '小雨',
          'extensions': {
            'xinyu': {'format': 1, 'profile': {}, 'reply': reply},
          },
        },
      };

      final draft = importer.parse(
        Uint8List.fromList(
          utf8.encode(
            jsonEncode(cardWith({'maxSegments': 2, 'maxChars': 120})),
          ),
        ),
      );
      expect(
        draft.replySettings,
        const CharacterReplySettings(maxSegments: 2, maxChars: 120),
      );
      expect(draft.warnings.where((w) => w.contains('回复设置')), isEmpty);

      final clamped = importer.parse(
        Uint8List.fromList(
          utf8.encode(jsonEncode(cardWith({'maxSegments': 99, 'maxChars': 5}))),
        ),
      );
      expect(
        clamped.replySettings,
        const CharacterReplySettings(maxSegments: 8, maxChars: 20),
      );
      expect(clamped.warnings.where((w) => w.contains('超出范围')), hasLength(2));

      final invalid = importer.parse(
        Uint8List.fromList(
          utf8.encode(jsonEncode(cardWith({'maxSegments': 'x'}))),
        ),
      );
      expect(invalid.replySettings, isNull);
      expect(invalid.warnings.where((w) => w.contains('无效')), hasLength(1));
    });

    test('importCard 落库角色回复配置', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = CharacterRepository(db);
      final bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'spec': 'chara_card_v2',
            'data': {
              'name': '小雨',
              'extensions': {
                'xinyu': {
                  'format': 1,
                  'profile': {},
                  'reply': {'maxSegments': 3, 'maxChars': 150},
                },
              },
            },
          }),
        ),
      );
      final result = await repo.importCard(bytes);
      expect(
        await repo.getCharacterReplySettings(result.character.id),
        const CharacterReplySettings(maxSegments: 3, maxChars: 150),
      );
      await db.close();
    });
  });

  group('prompt instruction', () {
    test('默认参数与旧文案完全一致', () {
      expect(
        PromptAssembler.tagSpecInstructionFor(),
        PromptAssembler.tagSpecInstruction,
      );
    });

    test('自定义条数与长度生成对应指令', () {
      final two = PromptAssembler.tagSpecInstructionFor(
        maxSegments: 2,
        maxChars: 120,
      );
      expect(two, contains('最多 2 段'));
      expect(two, contains('120 字以内'));
      expect(two, contains('2–5 句'));

      final one = PromptAssembler.tagSpecInstructionFor(
        maxSegments: 1,
        maxChars: 30,
      );
      expect(one, contains('只发一条消息'));
      expect(one, contains('不要输出 [P] 分隔符'));
      expect(one, contains('30 字以内'));
      expect(one, isNot(contains('[P]\n')));
    });

    test('assembleDetailed 透传回复设置到最后一条 system', () {
      final character = Character(
        id: 'c1',
        name: '小雨',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final assembled = PromptAssembler().assembleDetailed(
        character: character,
        history: const [],
        replyMaxSegments: 2,
        replyMaxChars: 40,
      );
      final lastSystem = assembled.messages.lastWhere(
        (m) => m.role == 'system',
      );
      expect(lastSystem.content, contains('最多 2 段'));
      expect(lastSystem.content, contains('40 字以内'));
    });
  });
}
