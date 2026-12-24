import 'package:ai_roleplay_chat/data/local/app_database.dart';
import 'package:ai_roleplay_chat/features/settings/data/app_settings_repository.dart';
import 'package:ai_roleplay_chat/l10n/app_language.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AppSettingsRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = AppSettingsRepository(db);
  });

  tearDown(() => db.close());

  test('themeKey 缺省为 deep-space', () async {
    expect(await repo.themeKey(), 'deep-space');
  });

  test('setThemeKey 往返与覆盖', () async {
    await repo.setThemeKey('sakura');
    expect(await repo.themeKey(), 'sakura');
    await repo.setThemeKey('daylight');
    expect(await repo.themeKey(), 'daylight');
  });

  test('memoryEnabled 缺省开，setMemoryEnabled 往返', () async {
    expect(await repo.memoryEnabled(), isTrue);
    await repo.setMemoryEnabled(false);
    expect(await repo.memoryEnabled(), isFalse);
    await repo.setMemoryEnabled(true);
    expect(await repo.memoryEnabled(), isTrue);
  });

  test('autoRetryEnabled 缺省开，setAutoRetryEnabled 往返', () async {
    expect(await repo.autoRetryEnabled(), isTrue);
    await repo.setAutoRetryEnabled(false);
    expect(await repo.autoRetryEnabled(), isFalse);
    await repo.setAutoRetryEnabled(true);
    expect(await repo.autoRetryEnabled(), isTrue);
  });

  test('contextWindowTokens 缺省 4096，越界写入被 clamp 且可持久化', () async {
    expect(await repo.contextWindowTokens(), kContextWindowDefault);
    await repo.setContextWindowTokens(8192);
    expect(await repo.contextWindowTokens(), 8192);
    await repo.setContextWindowTokens(1);
    expect(await repo.contextWindowTokens(), kContextWindowMin);
    await repo.setContextWindowTokens(999999);
    expect(await repo.contextWindowTokens(), kContextWindowMax);
    // 重新建 repo 模拟重启后从同一 DB 读取。
    final again = AppSettingsRepository(db);
    expect(await again.contextWindowTokens(), kContextWindowMax);
  });

  test('contextWindowOtherTokens 缺省 1024，0 合法，上限 8192', () async {
    expect(await repo.contextWindowOtherTokens(), kContextWindowOtherDefault);
    await repo.setContextWindowOtherTokens(0);
    expect(await repo.contextWindowOtherTokens(), 0);
    await repo.setContextWindowOtherTokens(-5);
    expect(await repo.contextWindowOtherTokens(), 0);
    await repo.setContextWindowOtherTokens(999999);
    expect(await repo.contextWindowOtherTokens(), kContextWindowOtherMax);
  });

  test('用户昵称缺省空串，写入去除首尾空白并持久化', () async {
    expect(await repo.userNickname(), '');
    await repo.setUserNickname('  小明  ');
    expect(await repo.userNickname(), '小明');
    expect(await AppSettingsRepository(db).userNickname(), '小明');
  });

  test('用户头像路径缺省 null，写入去除空白，空串回退 null', () async {
    expect(await repo.userAvatarPath(), isNull);
    await repo.setUserAvatarPath('  /tmp/avatar.png  ');
    expect(await repo.userAvatarPath(), '/tmp/avatar.png');
    await repo.setUserAvatarPath('');
    expect(await repo.userAvatarPath(), isNull);
  });

  test('AI 创作系统提示词：缺省空、去空白、限长并持久化', () async {
    expect(await repo.characterCreatorSystemPrompt(), '');
    await repo.setCharacterCreatorSystemPrompt('  多用黑色幽默  ');
    expect(await repo.characterCreatorSystemPrompt(), '多用黑色幽默');
    expect(
      await AppSettingsRepository(db).characterCreatorSystemPrompt(),
      '多用黑色幽默',
    );

    final tooLong = List.filled(
      kCharacterCreatorSystemPromptMaxChars + 20,
      '一',
    ).join();
    await repo.setCharacterCreatorSystemPrompt(tooLong);
    expect(
      (await repo.characterCreatorSystemPrompt()).runes.length,
      kCharacterCreatorSystemPromptMaxChars,
    );
  });

  test('界面语言：缺省跟随系统，写入后往返', () async {
    expect(await repo.appLanguage(), AppLanguage.system);
    await repo.setAppLanguage(AppLanguage.en);
    expect(await repo.appLanguage(), AppLanguage.en);
    await repo.setAppLanguage(AppLanguage.zh);
    expect(await repo.appLanguage(), AppLanguage.zh);
    await repo.setAppLanguage(AppLanguage.system);
    expect(await repo.appLanguage(), AppLanguage.system);
  });

  test('Star 公告：未设置展示，七天内静默，过期恢复', () async {
    expect(await repo.starAnnouncementSnoozed(), isFalse);

    await repo.snoozeStarAnnouncement(
      DateTime.now().add(const Duration(days: 7)),
    );
    expect(await repo.starAnnouncementSnoozed(), isTrue);

    // 已过期（模拟七天后）：重新展示。
    await repo.snoozeStarAnnouncement(
      DateTime.now().subtract(const Duration(seconds: 1)),
    );
    expect(await repo.starAnnouncementSnoozed(), isFalse);

    await repo.clearStarAnnouncementSnooze();
    expect(await repo.starAnnouncementSnoozed(), isFalse);
  });
}
