/// 启动公告：仓库链接、QQ 群号、七天静默。
library;

import 'package:ai_roleplay_chat/app/announcement_dialog.dart';
import 'package:ai_roleplay_chat/app/providers.dart';
import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AppSettingsRepository settings;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = AppSettingsRepository(db);
  });

  tearDown(() => db.close());

  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const StarAnnouncementDialog(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('展示仓库链接、QQ 群号与七天选项', (tester) async {
    await openDialog(tester);

    expect(find.text('心语公告'), findsOneWidget);
    expect(find.text(kGithubRepoUrl), findsOneWidget);
    expect(find.text(kGiteeRepoUrl), findsOneWidget);
    expect(find.text(kQqGroupNumber), findsOneWidget);
    expect(find.text('七天内不再提示'), findsOneWidget);
  });

  testWidgets('勾选七天并关闭：写入静默期', (tester) async {
    expect(await settings.starAnnouncementSnoozed(), isFalse);
    await openDialog(tester);

    await tester.tap(find.text('七天内不再提示'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    expect(find.text('心语公告'), findsNothing);
    expect(await settings.starAnnouncementSnoozed(), isTrue);
  });

  testWidgets('不勾选关闭：不静默，下次仍展示', (tester) async {
    await openDialog(tester);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    expect(find.text('心语公告'), findsNothing);
    expect(await settings.starAnnouncementSnoozed(), isFalse);
  });
}
