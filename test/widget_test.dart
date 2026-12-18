import 'dart:convert';

import 'package:ai_roleplay_chat/app/app.dart';
import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/core/server/server_client.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:ai_roleplay_chat/l10n/app_language.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeServerClient implements ServerClient {
  static const _user = {
    'id': 1,
    'username': 'tester',
    'nickname': 'tester',
    'email': 'tester@example.com',
    'role': 0,
  };

  @override
  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async => {'token': 'fake-token', 'user': _user};

  @override
  Future<Map<String, dynamic>> register({
    required String username,
    required String password,
    required String email,
    required String code,
  }) async => {'token': 'fake-token', 'user': _user};

  @override
  Future<void> sendCode(String email) async {}

  @override
  Future<void> sendResetCode(String email) async {}

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {}

  @override
  Future<Map<String, dynamic>> userInfo(String token) async =>
      Map<String, dynamic>.from(_user);

  @override
  Future<Map<String, dynamic>?> activeSurvey({
    String? token,
    String? installId,
  }) async => null;

  @override
  Future<void> submitSurvey({
    required int surveyId,
    required Map<String, dynamic> answers,
    String? token,
    String? installId,
  }) async {}

  @override
  Future<void> heartbeat({
    required String installId,
    required String sessionId,
    required String event,
    String? token,
    String? appVersion,
    String platform = 'android',
  }) async {}

  List<Map<String, dynamic>> announcementsResult = const [];

  @override
  Future<List<Map<String, dynamic>>> announcements({
    String? platform,
    String? version,
  }) async => announcementsResult;

  @override
  Future<List<Map<String, dynamic>>> listCharacters(String token) async =>
      const [];

  @override
  Future<Map<String, dynamic>> createCharacter(
    String token, {
    required String name,
    required String format,
    required Map<String, dynamic> card,
    String? avatarBase64,
  }) async => {};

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
  testWidgets('启动页过渡到主界面，底部导航切换角色页', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final overrides = [
      // 测试进程内内存库。
      appDatabaseProvider.overrideWithValue(db),
      serverClientProvider.overrideWithValue(_FakeServerClient()),
    ];
    final repo = AppSettingsRepository(db);
    // 强登录门禁：预先写入测试登录态，跳过登录页。
    await repo.setServerToken('fake-token');
    await repo.setServerUserJson(
      jsonEncode({
        'id': 1,
        'username': 'tester',
        'nickname': 'tester',
        'email': 'tester@example.com',
        'role': 0,
      }),
    );
    // 导航测试固定中文，且不弹出启动公告。
    await repo.setAppLanguage(AppLanguage.zh);
    await repo.snoozeStarAnnouncement(
      DateTime.now().add(const Duration(days: 7)),
    );

    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const AiRoleplayApp()),
    );
    // 等语言设置从内存库读出（测试固定中文），再检查启动页。
    await tester.pump(const Duration(milliseconds: 50));
    // 启动页：应用名与工作室署名先亮相。
    expect(find.text('心语'), findsOneWidget);
    expect(find.text('由奇点重现工作室制作'), findsOneWidget);

    // 等待启动页 2.2s 自动过渡 + 转场动画。
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // 聊天页标题 + 四栏导航。
    expect(find.widgetWithText(AppBar, '聊天'), findsOneWidget);
    expect(find.text('工坊'), findsOneWidget);
    expect(find.text('资产'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);

    // 切到工坊：AI 创作入口 + 我的角色。
    await tester.tap(find.text('工坊'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '角色工坊'), findsOneWidget);
    expect(find.text('AI 创作角色'), findsOneWidget);
    expect(find.text('我的角色'), findsOneWidget);

    // 切到资产：四个入口。
    await tester.tap(find.text('资产'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '角色资产'), findsOneWidget);
    expect(find.text('桌宠模型'), findsOneWidget);
    expect(find.text('角色立绘'), findsOneWidget);
    expect(find.text('表情包'), findsOneWidget);
    expect(find.text('音色'), findsOneWidget);

    // 卸载树并排空 Drift 查询流关闭时调度的 0ms 清理定时器，
    // 否则 flutter_test 会因 "Timer is still pending" 失败。
    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const SizedBox()),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('启动时拉取并展示服务端公告，关闭后记录已读', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final fake = _FakeServerClient()
      ..announcementsResult = [
        {
          'id': 5,
          'title': 'v2.4.0更新公告',
          'body': '请前往官网下载最新版 APK',
          'level': 'important',
          'pinned': true,
        },
      ];
    final overrides = [
      appDatabaseProvider.overrideWithValue(db),
      serverClientProvider.overrideWithValue(fake),
    ];
    final repo = AppSettingsRepository(db);
    await repo.setServerToken('fake-token');
    await repo.setServerUserJson(
      jsonEncode({
        'id': 1,
        'username': 'tester',
        'nickname': 'tester',
        'email': 'tester@example.com',
        'role': 0,
      }),
    );
    await repo.setAppLanguage(AppLanguage.zh);
    await repo.snoozeStarAnnouncement(
      DateTime.now().add(const Duration(days: 7)),
    );
    // 跳过依赖 path_provider 的默认角色/贴纸种子。
    await db.customStatement(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('default_character_yui_seeded', '1')",
    );
    await db.customStatement(
      "INSERT OR REPLACE INTO settings (key, value) VALUES ('default_stickers_yui_seeded_v2', '1')",
    );

    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const AiRoleplayApp()),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    for (var i = 0; i < 30 && find.text('心语公告').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('心语公告'), findsOneWidget);
    expect(find.text('v2.4.0更新公告'), findsOneWidget);
    expect(find.text('请前往官网下载最新版 APK'), findsOneWidget);
    expect(await repo.announcementSeen(5), isFalse);

    await tester.tap(find.text('我知道了'));
    await tester.pumpAndSettle();
    expect(find.text('v2.4.0更新公告'), findsNothing);
    expect(await repo.announcementSeen(5), isTrue);

    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const SizedBox()),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });
}
