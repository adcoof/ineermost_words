import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/core/server/server_client.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/characters/data/character_repository.dart';
import 'package:ai_roleplay_chat/features/characters/domain/character.dart';
import 'package:ai_roleplay_chat/features/characters/presentation/character_edit_page.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeServerClient extends ServerClient {
  int createCalls = 0;
  Map<String, dynamic>? lastCreate;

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
    return {
      'id': 10,
      'name': name,
      'format': format,
      'revision': 1,
      'hasAvatar': avatarBase64 != null,
      'createdAt': 100,
      'updatedAt': 100,
      'card': card,
      'avatarBase64': avatarBase64,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> listCharacters(String token) async =>
      const [];

  @override
  Future<Map<String, dynamic>> characterDetail(String token, int id) async =>
      {};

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

void main() {
  testWidgets('角色编辑页：确认后上传到云端并保存关联', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await AppSettingsRepository(db).setServerToken('token');
    final repo = CharacterRepository(db);
    final character = Character(
      id: 'ch1',
      name: '本地小雨',
      description: '描述',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );
    await repo.save(character);
    await repo.setCharacterReplySettings('ch1', maxSegments: 2, maxChars: 120);
    final client = _FakeServerClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          serverClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(home: CharacterEditPage(character: character)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('高级'));
    await tester.pumpAndSettle();

    final uploadTile = find.text('上传到云端');
    await tester.dragUntilVisible(
      uploadTile,
      find.byType(ListView).last,
      const Offset(0, -250),
    );
    await tester.tap(uploadTile);
    await tester.pumpAndSettle();
    expect(find.textContaining('仅本人可访问'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '上传'));
    await tester.pumpAndSettle();

    expect(client.createCalls, 1);
    expect(client.lastCreate!['name'], '本地小雨');
    final ext =
        (((client.lastCreate!['card'] as Map)['data'] as Map)['extensions']
                as Map)['xinyu']
            as Map;
    expect(ext['reply'], {'maxSegments': 2, 'maxChars': 120});
    final link = await repo.getCloudLink('ch1');
    expect(link, isNotNull);
    expect(link!.cloudCardId, 10);
    expect(link.cloudRevision, 1);
    expect(find.textContaining('已上传到云端'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    await db.close();
  });
}
