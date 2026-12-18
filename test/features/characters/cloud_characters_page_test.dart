import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/core/server/server_client.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character_cloud_link.dart';
import 'package:ai_roleplay_chat/features/characters/domain/reply_settings.dart';
import 'package:ai_roleplay_chat/features/characters/presentation/cloud_characters_page.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _cloudCard({
  String name = '云端小雨',
  int? maxSegments = 3,
  int? maxChars = 200,
}) {
  final reply = <String, dynamic>{};
  if (maxSegments != null) reply['maxSegments'] = maxSegments;
  if (maxChars != null) reply['maxChars'] = maxChars;
  return {
    'spec': 'chara_card_v3',
    'spec_version': '3.0',
    'data': {
      'name': name,
      'description': '云端描述',
      'first_mes': '你好',
      'extensions': {
        'xinyu': {
          'format': 1,
          'profile': {
            'v': 1,
            'basic': {'age': '18'},
          },
          'source': 'st_v3',
          if (reply.isNotEmpty) 'reply': reply,
        },
      },
    },
  };
}

class _FakeServerClient extends ServerClient {
  List<Map<String, dynamic>> listResult = [];
  Map<String, dynamic>? detailResult;

  @override
  Future<List<Map<String, dynamic>>> listCharacters(String token) async =>
      listResult;

  @override
  Future<Map<String, dynamic>> characterDetail(String token, int id) async =>
      detailResult!;

  @override
  Future<Map<String, dynamic>> createCharacter(
    String token, {
    required String name,
    required String format,
    required Map<String, dynamic> card,
    String? avatarBase64,
  }) async => {};

  @override
  Future<Map<String, dynamic>> updateCharacter(
    String token,
    int id, {
    required int revision,
    String? name,
    String? format,
    Map<String, dynamic>? card,
    String? avatarBase64,
    bool removeAvatar = false,
  }) async => {};

  @override
  Future<void> deleteCharacter(String token, int id) async {}
}

Future<void> _cleanup(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  await db.close();
}

void main() {
  testWidgets('云端角色卡页：展示列表并导入为新角色', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await AppSettingsRepository(db).setServerToken('token');
    final client = _FakeServerClient()
      ..listResult = [
        {
          'id': 10,
          'name': '云端小雨',
          'format': 'v3',
          'revision': 2,
          'hasAvatar': false,
          'createdAt': 100,
          'updatedAt': 200,
        },
      ]
      ..detailResult = {
        'id': 10,
        'name': '云端小雨',
        'format': 'v3',
        'revision': 2,
        'hasAvatar': false,
        'createdAt': 100,
        'updatedAt': 200,
        'card': _cloudCard(),
        'avatarBase64': null,
      };

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          serverClientProvider.overrideWithValue(client),
        ],
        child: const MaterialApp(home: CloudCharactersPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('云端小雨'), findsOneWidget);
    expect(find.textContaining('修订 2'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入为新角色'));
    await tester.pumpAndSettle();

    expect(find.text('已导入为新角色：云端小雨'), findsOneWidget);
    final charRepo = CharacterRepository(db);
    final chars = await charRepo.listCharacters();
    expect(chars, hasLength(1));
    expect(chars.single.name, '云端小雨');
    expect(chars.single.profile.basic.age, '18');
    expect(
      await charRepo.getCharacterReplySettings(chars.single.id),
      const CharacterReplySettings(maxSegments: 3, maxChars: 200),
    );
    final link = await charRepo.getCloudLink(chars.single.id);
    expect(link!.cloudCardId, 10);
    expect(link.cloudRevision, 2);
    expect(find.text('已关联本地角色「云端小雨」'), findsOneWidget);

    await _cleanup(tester, db);
  });

  testWidgets('云端角色卡页：更新本地角色时按维度解决回复设置冲突', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await AppSettingsRepository(db).setServerToken('token');
    final charRepo = CharacterRepository(db);
    await charRepo.save(
      Character(
        id: 'ch1',
        name: '本地小雨',
        description: '本地描述',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    await charRepo.setCharacterReplySettings(
      'ch1',
      maxSegments: 5,
      maxChars: 120,
    );
    await charRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: 'ch1',
        cloudCardId: 10,
        cloudRevision: 1,
        cloudFormat: 'v3',
        syncedAt: DateTime(2026, 1, 1),
        syncedReplySegments: 2,
        syncedReplyChars: null,
      ),
    );
    final client = _FakeServerClient()
      ..listResult = [
        {
          'id': 10,
          'name': '云端小雨',
          'format': 'v3',
          'revision': 2,
          'hasAvatar': false,
          'createdAt': 100,
          'updatedAt': 200,
        },
      ]
      ..detailResult = {
        'id': 10,
        'name': '云端小雨',
        'format': 'v3',
        'revision': 2,
        'hasAvatar': false,
        'createdAt': 100,
        'updatedAt': 200,
        'card': _cloudCard(),
        'avatarBase64': null,
      };

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          serverClientProvider.overrideWithValue(client),
        ],
        child: const MaterialApp(home: CloudCharactersPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已关联本地角色「本地小雨」'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新本地角色'));
    await tester.pumpAndSettle();

    expect(find.text('回复设置冲突'), findsOneWidget);
    // 条数选云端（3 条），长度保留本地（120 字）。
    await tester.tap(find.text('云端：3 条'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(find.text('已更新本地角色：云端小雨'), findsOneWidget);
    final updated = await charRepo.getById('ch1');
    expect(updated!.name, '云端小雨');
    expect(updated.description, '云端描述');
    expect(
      await charRepo.getCharacterReplySettings('ch1'),
      const CharacterReplySettings(maxSegments: 3, maxChars: 120),
    );
    final link = await charRepo.getCloudLink('ch1');
    expect(link!.cloudRevision, 2);
    expect(link.syncedReplySegments, 3);
    expect(link.syncedReplyChars, 200);

    await _cleanup(tester, db);
  });
}
