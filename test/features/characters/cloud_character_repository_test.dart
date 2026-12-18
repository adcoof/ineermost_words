import 'dart:convert';
import 'dart:io';

import 'package:ai_roleplay_chat/core/server/server_client.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/data/cloud_character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/data/lore_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character_cloud_link.dart';
import 'package:ai_roleplay_chat/features/characters/domain/lore_entry.dart';
import 'package:ai_roleplay_chat/features/characters/domain/reply_settings.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _tinyPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

class _FakeServerClient extends ServerClient {
  List<Map<String, dynamic>> listResult = [];
  Map<String, dynamic>? detailResult;
  Map<String, dynamic>? createResult;
  Map<String, dynamic>? updateResult;
  ServerApiException? updateError;

  int createCalls = 0;
  int updateCalls = 0;
  int detailCalls = 0;
  int deleteCalls = 0;
  Map<String, dynamic>? lastCreate;
  Map<String, dynamic>? lastUpdate;
  int? lastUpdateRevision;
  int? lastDeletedId;

  @override
  Future<List<Map<String, dynamic>>> listCharacters(String token) async =>
      listResult;

  @override
  Future<Map<String, dynamic>> createCharacter(
    String token, {
    required String name,
    required String format,
    required Map<String, dynamic> card,
    String? avatarBase64,
  }) async {
    createCalls++;
    lastCreate = {
      'name': name,
      'format': format,
      'card': card,
      'avatarBase64': avatarBase64,
    };
    return createResult!;
  }

  @override
  Future<Map<String, dynamic>> characterDetail(String token, int id) async {
    detailCalls++;
    return detailResult!;
  }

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
  }) async {
    updateCalls++;
    lastUpdateRevision = revision;
    lastUpdate = {
      'id': id,
      'revision': revision,
      'name': name,
      'format': format,
      'card': card,
      'avatarBase64': avatarBase64,
      'removeAvatar': removeAvatar,
    };
    if (updateError != null) throw updateError!;
    return updateResult!;
  }

  @override
  Future<void> deleteCharacter(String token, int id) async {
    deleteCalls++;
    lastDeletedId = id;
  }
}

Map<String, dynamic> _cloudCard({
  String name = '云端小雨',
  String description = '云端描述',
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
      'description': description,
      'personality': '冷淡',
      'scenario': '天台',
      'first_mes': '你好',
      'mes_example': '示例',
      'alternate_greetings': ['备用'],
      'tags': ['云端'],
      'extensions': {
        'xinyu': {
          'format': 1,
          'profile': {
            'v': 1,
            'basic': {'nickname': '小雨', 'age': '18'},
            'appearance': {'hair': '银白'},
          },
          'source': 'st_v3',
          if (reply.isNotEmpty) 'reply': reply,
        },
      },
      'character_book': {
        'name': '书',
        'entries': [
          {
            'keys': ['天台'],
            'content': '风大',
            'enabled': true,
            'position': 'after_char',
            'insertion_order': 3,
            'depth': 1,
          },
          {
            'keys': ['海'],
            'content': '浪大',
            'enabled': false,
          },
        ],
      },
    },
  };
}

Map<String, dynamic> _detail({
  int id = 10,
  int revision = 2,
  String name = '云端小雨',
  Map<String, dynamic>? card,
  String? avatarBase64,
}) => {
  'id': id,
  'name': name,
  'format': 'v3',
  'revision': revision,
  'hasAvatar': avatarBase64 != null,
  'createdAt': 100,
  'updatedAt': 200,
  'card': card ?? _cloudCard(),
  'avatarBase64': avatarBase64,
};

void main() {
  late AppDatabase db;
  late CharacterRepository charRepo;
  late LoreRepository loreRepo;
  late AppSettingsRepository settingsRepo;
  late _FakeServerClient client;
  late CloudCharacterRepository cloud;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    charRepo = CharacterRepository(db);
    loreRepo = LoreRepository(db);
    settingsRepo = AppSettingsRepository(db);
    await settingsRepo.setServerToken('test-token');
    client = _FakeServerClient();
    cloud = CloudCharacterRepository(
      client: client,
      settings: settingsRepo,
      characterRepo: charRepo,
      loreRepo: loreRepo,
    );
  });

  tearDown(() => db.close());

  Future<Character> seedLocal() async {
    final c = Character(
      id: 'ch1',
      name: '本小雨',
      description: '本地描述',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );
    await charRepo.save(c);
    return c;
  }

  test('listCloudCards 解析元数据', () async {
    client.listResult = [
      {
        'id': 7,
        'name': '云端A',
        'format': 'v3',
        'revision': 4,
        'hasAvatar': true,
        'createdAt': 1000,
        'updatedAt': 2000,
      },
    ];
    final cards = await cloud.listCloudCards();
    expect(cards, hasLength(1));
    expect(cards.single.id, 7);
    expect(cards.single.name, '云端A');
    expect(cards.single.revision, 4);
    expect(cards.single.hasAvatar, isTrue);
  });

  test('未登录时抛出 401 错误', () async {
    await settingsRepo.setServerToken('');
    await expectLater(
      cloud.listCloudCards(),
      throwsA(isA<ServerApiException>().having((e) => e.status, 'status', 401)),
    );
  });

  test('首次上传：构建卡（含回复设置/世界书/立绘）并保存关联与快照', () async {
    final c = await seedLocal();
    await charRepo.setCharacterReplySettings(
      c.id,
      maxSegments: 2,
      maxChars: 120,
    );
    await loreRepo.save(
      LoreEntry(
        id: 'lore1',
        characterId: c.id,
        keys: const ['天台'],
        content: '风很大',
        position: 'after',
        depth: 1,
        priority: 3,
        enabled: true,
        sourceJson: jsonEncode({
          'secondary_keys': ['夜'],
          'enabled': true,
        }),
        createdAt: DateTime(2026, 1, 1),
      ),
    );
    final tmp = await Directory.systemTemp.createTemp('xinyu-cloud-test');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });
    final avatarFile = File('${tmp.path}/avatar.png');
    await avatarFile.writeAsBytes(base64Decode(_tinyPngBase64));
    final withAvatar = (await charRepo.getById(c.id))!
        .copyWith(avatarPath: avatarFile.path);
    await charRepo.save(withAvatar);

    client.createResult = _detail(
      id: 10,
      revision: 1,
      name: '本小雨',
      avatarBase64: _tinyPngBase64,
    );
    final detail = await cloud.uploadCharacter(withAvatar);

    expect(client.createCalls, 1);
    expect(detail.id, 10);
    final body = client.lastCreate!;
    expect(body['name'], '本小雨');
    expect(body['format'], 'v3');
    final card = body['card'] as Map<String, dynamic>;
    expect(card['spec'], 'chara_card_v3');
    final data = card['data'] as Map<String, dynamic>;
    final ext = (data['extensions'] as Map)['xinyu'] as Map;
    expect(ext['reply'], {'maxSegments': 2, 'maxChars': 120});
    expect(ext['profile'], isA<Map>());
    final entry = (data['character_book'] as Map)['entries'][0] as Map;
    expect(entry['keys'], ['天台']);
    expect(entry['content'], '风很大');
    expect(entry['enabled'], true);
    expect(entry['position'], 'after_char');
    expect(entry['secondary_keys'], ['夜']);
    expect(body['avatarBase64'], _tinyPngBase64);

    final link = await charRepo.getCloudLink(c.id);
    expect(link, isNotNull);
    expect(link!.cloudCardId, 10);
    expect(link.cloudRevision, 1);
    expect(link.cloudFormat, 'v3');
    expect(link.syncedReplySegments, 2);
    expect(link.syncedReplyChars, 120);
    expect(link.cloudHasAvatar, isTrue);
  });

  test('已关联上传：带旧 revision；409 原样抛出；forceOverwrite 用最新 revision', () async {
    final c = await seedLocal();
    await charRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: c.id,
        cloudCardId: 10,
        cloudRevision: 3,
        cloudFormat: 'v3',
        syncedAt: DateTime(2026, 1, 1),
        syncedReplySegments: 2,
        syncedReplyChars: 120,
        cloudHasAvatar: true,
      ),
    );
    await charRepo.setCharacterReplySettings(
      c.id,
      maxSegments: 2,
      maxChars: 120,
    );

    client.updateError = const ServerApiException(
      '角色卡已被更新，请刷新后重试',
      status: 409,
    );
    await expectLater(
      cloud.uploadCharacter(c),
      throwsA(isA<ServerApiException>().having((e) => e.status, 'status', 409)),
    );
    expect(client.lastUpdateRevision, 3);
    expect(client.lastUpdate!['removeAvatar'], true); // 无立绘 → 请求移除云端立绘

    // 本地修改回复设置后强制覆盖：拉取最新 revision 5 再 PUT。
    await charRepo.setCharacterReplySettings(
      c.id,
      maxSegments: 4,
      maxChars: 150,
    );
    client.updateError = null;
    client.detailResult = _detail(id: 10, revision: 5);
    client.updateResult = _detail(id: 10, revision: 6, name: '本小雨')
      ..['hasAvatar'] = false;
    final detail = await cloud.uploadCharacter(
      (await charRepo.getById(c.id))!,
      forceOverwrite: true,
    );
    expect(client.detailCalls, 1);
    expect(client.lastUpdateRevision, 5);
    expect(detail.revision, 6);
    final ext =
        (((client.lastUpdate!['card'] as Map)['data'] as Map)['extensions']
                as Map)['xinyu']
            as Map;
    expect(ext['reply'], {'maxSegments': 4, 'maxChars': 150});
    final link = await charRepo.getCloudLink(c.id);
    expect(link!.cloudRevision, 6);
    expect(link.syncedReplySegments, 4);
    expect(link.syncedReplyChars, 150);
    expect(link.cloudHasAvatar, isFalse);
  });

  test('导入为新角色：字段/档案/回复设置/世界书启用状态/关联', () async {
    client.detailResult = _detail(id: 10, revision: 2);
    final result = await cloud.importAsNew(10);

    final character = result.character;
    expect(character.name, '云端小雨');
    expect(character.description, '云端描述');
    expect(character.source, 'st_v3');
    expect(character.profile.basic.age, '18');
    expect(character.profile.appearance.hair, '银白');
    expect(
      await charRepo.getCharacterReplySettings(character.id),
      const CharacterReplySettings(maxSegments: 3, maxChars: 200),
    );
    final lore = await loreRepo.listForCharacter(character.id);
    expect(lore, hasLength(2));
    final byContent = {for (final e in lore) e.content: e};
    expect(byContent['风大']!.enabled, isTrue);
    expect(byContent['风大']!.keys, ['天台']);
    expect(byContent['风大']!.position, 'after');
    expect(byContent['风大']!.priority, 3);
    expect(byContent['浪大']!.enabled, isFalse);

    final link = await charRepo.getCloudLink(character.id);
    expect(link, isNotNull);
    expect(link!.cloudCardId, 10);
    expect(link.cloudRevision, 2);
    expect(link.syncedReplySegments, 3);
    expect(link.syncedReplyChars, 200);
    expect(link.cloudHasAvatar, isFalse);
  });

  test('从云端更新本地：字段/世界书/回复设置冲突由回调按维度选择', () async {
    final c = await seedLocal();
    await charRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: c.id,
        cloudCardId: 10,
        cloudRevision: 1,
        cloudFormat: 'v3',
        syncedAt: DateTime(2026, 1, 1),
        syncedReplySegments: 2,
        syncedReplyChars: null,
        cloudHasAvatar: false,
      ),
    );
    await charRepo.setCharacterReplySettings(
      c.id,
      maxSegments: 5,
      maxChars: 120,
    );
    client.detailResult = _detail(
      id: 10,
      revision: 3,
      card: _cloudCard(maxSegments: 3, maxChars: 200, description: '云端描述2'),
    );

    bool? askedSeg;
    bool? askedChars;
    CharacterReplySettings? seenLocal;
    CharacterReplySettings? seenCloud;
    final result = await cloud.updateLocalFromCloud(
      c.id,
      onConflict:
          ({
            required local,
            required cloud,
            required segmentsConflict,
            required charsConflict,
          }) async {
            askedSeg = segmentsConflict;
            askedChars = charsConflict;
            seenLocal = local;
            seenCloud = cloud;
            return (
              segments: ReplyCloudChoice.useCloud,
              chars: ReplyCloudChoice.keepLocal,
            );
          },
    );

    expect(askedSeg, isTrue);
    expect(askedChars, isTrue);
    expect(
      seenLocal,
      const CharacterReplySettings(maxSegments: 5, maxChars: 120),
    );
    expect(
      seenCloud,
      const CharacterReplySettings(maxSegments: 3, maxChars: 200),
    );
    expect(result.merge.maxSegments, 3);
    expect(result.merge.maxChars, 120);

    final updated = await charRepo.getById(c.id);
    expect(updated!.name, '云端小雨');
    expect(updated.description, '云端描述2');
    expect(updated.source, 'st_v3');
    expect(updated.profile.basic.age, '18');
    expect(
      await charRepo.getCharacterReplySettings(c.id),
      const CharacterReplySettings(maxSegments: 3, maxChars: 120),
    );
    final lore = await loreRepo.listForCharacter(c.id);
    expect(lore, hasLength(2));
    expect(lore.any((e) => e.content == '风大' && e.enabled), isTrue);
    expect(lore.any((e) => e.content == '浪大' && !e.enabled), isTrue);

    final link = await charRepo.getCloudLink(c.id);
    expect(link!.cloudRevision, 3);
    expect(link.syncedReplySegments, 3);
    expect(link.syncedReplyChars, 200);
  });

  test('从云端更新本地：仅云端修改时不询问冲突并采用云端值', () async {
    final c = await seedLocal();
    await charRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: c.id,
        cloudCardId: 10,
        cloudRevision: 1,
        cloudFormat: 'v3',
        syncedAt: DateTime(2026, 1, 1),
        syncedReplySegments: 2,
        syncedReplyChars: null,
        cloudHasAvatar: false,
      ),
    );
    await charRepo.setCharacterReplySettings(
      c.id,
      maxSegments: 2,
      maxChars: null,
    );
    client.detailResult = _detail(
      id: 10,
      revision: 4,
      card: _cloudCard(maxSegments: 3, maxChars: 200),
    );
    var asked = false;
    final result = await cloud.updateLocalFromCloud(
      c.id,
      onConflict:
          ({
            required local,
            required cloud,
            required segmentsConflict,
            required charsConflict,
          }) async {
            asked = true;
            return (
              segments: ReplyCloudChoice.keepLocal,
              chars: ReplyCloudChoice.keepLocal,
            );
          },
    );
    expect(asked, isFalse);
    expect(result.merge.hasConflict, isFalse);
    expect(
      await charRepo.getCharacterReplySettings(c.id),
      const CharacterReplySettings(maxSegments: 3, maxChars: 200),
    );
  });

  test('删除云端角色卡：调用接口并移除关联，保留本地角色', () async {
    final c = await seedLocal();
    await charRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: c.id,
        cloudCardId: 10,
        cloudRevision: 1,
        cloudFormat: 'v3',
        syncedAt: DateTime(2026, 1, 1),
      ),
    );
    await cloud.deleteCloudCard(10);
    expect(client.deleteCalls, 1);
    expect(client.lastDeletedId, 10);
    expect(await charRepo.getCloudLink(c.id), isNull);
    expect(await charRepo.getById(c.id), isNotNull);
  });

  test('本地角色删除时级联清理云端关联', () async {
    final c = await seedLocal();
    await charRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: c.id,
        cloudCardId: 10,
        cloudRevision: 1,
        cloudFormat: 'v3',
        syncedAt: DateTime(2026, 1, 1),
      ),
    );
    await charRepo.delete(c.id);
    expect(await db.select(db.characterCloudLinks).get(), isEmpty);
  });
}
