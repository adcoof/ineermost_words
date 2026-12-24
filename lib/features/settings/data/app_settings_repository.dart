/// 通用应用设置（settings KV）：主题、记忆开关、用户资料等。
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/app_database.dart';
import '../../../l10n/app_language.dart';
import '../../characters/domain/reply_settings.dart';

/// 跨会话记忆全局开关的 KV 键。
const kMemoryEnabledSetting = 'memory_enabled';

/// 空回复自动重试一次（默认开）的 KV 键。
const kAutoRetryEnabledSetting = 'auto_retry_enabled';

/// 上下文窗口（token）与跨会话原文预算（token）的 KV 键。
const kContextWindowTokensSetting = 'context_window_tokens';
const kContextWindowOtherTokensSetting = 'context_window_other_tokens';

const int kContextWindowDefault = 4096;
const int kContextWindowMin = 1024;
const int kContextWindowMax = 32768;
const int kContextWindowStep = 512;
const int kContextWindowOtherDefault = 1024;
const int kContextWindowOtherMax = 8192;

/// 全局默认回复条数 / 每条长度（v2.4 M3）。
const kReplyMaxSegmentsSetting = 'reply_max_segments';
const kReplyMaxCharsSetting = 'reply_max_chars';

/// 用户资料：群聊中标识「真人」的昵称与头像路径。
const kUserNicknameSetting = 'user_nickname';
const kUserAvatarPathSetting = 'user_avatar_path';

/// AI 角色工坊的自定义系统提示词（作为内置规则的补充）。
const kCharacterCreatorSystemPromptSetting = 'character_creator_system_prompt';
const int kCharacterCreatorSystemPromptMaxChars = 4000;

/// 昵称留空时，群聊提示词与 UI 使用的中性称呼。
const kDefaultUserName = '用户';

/// 启动公告「七天内不再提示」截止时间（epoch millis）。
const kStarAnnouncementSnoozeKey = 'star_announcement_snooze_until';

/// 服务端公告已读标记前缀（v2.4.1）：`announcement_seen_<id>` = '1'。
const kAnnouncementSeenPrefix = 'announcement_seen_';

/// App 语言：system | zh | en。
const kAppLanguageSetting = 'app_language';

/// 官方服务器账号与统计相关 KV。
const kServerTokenSetting = 'server_token';
const kServerUserJsonSetting = 'server_user_json';
const kServerInstallIdSetting = 'server_install_id';
const kSurveyDonePrefix = 'survey_done_';

class AppSettingsRepository {
  final AppDatabase db;

  AppSettingsRepository(this.db);

  /// 当前主题 key（缺省 kThemePalettes 首个；旧版强调色 key 由
  /// themePaletteOf 兼容映射）。
  Future<String> themeKey() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals('theme_accent'));
    final row = await q.getSingleOrNull();
    return row?.value ?? 'deep-space';
  }

  Future<void> setThemeKey(String key) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value('theme_accent'),
            value: Value(key),
          ),
        );
  }

  /// 跨会话记忆开关（缺省开；与 voice_enabled 缺省关相反）。
  Future<bool> memoryEnabled() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kMemoryEnabledSetting));
    final row = await q.getSingleOrNull();
    return row == null || row.value == '1';
  }

  Future<void> setMemoryEnabled(bool enabled) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kMemoryEnabledSetting),
            value: Value(enabled ? '1' : '0'),
          ),
        );
  }

  /// 零正文时是否允许自动重试一次（缺省开）。
  Future<bool> autoRetryEnabled() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kAutoRetryEnabledSetting));
    final row = await q.getSingleOrNull();
    return row == null || row.value == '1';
  }

  Future<void> setAutoRetryEnabled(bool enabled) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kAutoRetryEnabledSetting),
            value: Value(enabled ? '1' : '0'),
          ),
        );
  }

  /// 上下文窗口 token 数；缺省 4096，越界自动 clamp 到 1024..32768。
  Future<int> contextWindowTokens() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kContextWindowTokensSetting));
    final row = await q.getSingleOrNull();
    final parsed = int.tryParse(row?.value ?? '');
    return (parsed ?? kContextWindowDefault).clamp(
      kContextWindowMin,
      kContextWindowMax,
    );
  }

  Future<void> setContextWindowTokens(int n) async {
    final value = n.clamp(kContextWindowMin, kContextWindowMax);
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kContextWindowTokensSetting),
            value: Value('$value'),
          ),
        );
  }

  /// 跨会话原文预算 token 数；缺省 1024，0 表示不注入其他会话原文。
  Future<int> contextWindowOtherTokens() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kContextWindowOtherTokensSetting));
    final row = await q.getSingleOrNull();
    final parsed = int.tryParse(row?.value ?? '');
    return (parsed ?? kContextWindowOtherDefault).clamp(
      0,
      kContextWindowOtherMax,
    );
  }

  Future<void> setContextWindowOtherTokens(int n) async {
    final value = n.clamp(0, kContextWindowOtherMax);
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kContextWindowOtherTokensSetting),
            value: Value('$value'),
          ),
        );
  }

  /// 每轮回复条数上限（缺省 4，clamp 1..8）。
  Future<int> replyMaxSegments() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kReplyMaxSegmentsSetting));
    final row = await q.getSingleOrNull();
    final parsed = int.tryParse(row?.value ?? '');
    return clampReplySegments(parsed ?? kReplySegmentsDefault);
  }

  Future<void> setReplyMaxSegments(int n) async {
    final value = clampReplySegments(n);
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kReplyMaxSegmentsSetting),
            value: Value('$value'),
          ),
        );
  }

  /// 每条回复字数上限（缺省 80，clamp 20..500）。
  Future<int> replyMaxChars() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kReplyMaxCharsSetting));
    final row = await q.getSingleOrNull();
    final parsed = int.tryParse(row?.value ?? '');
    return clampReplyChars(parsed ?? kReplyCharsDefault);
  }

  Future<void> setReplyMaxChars(int n) async {
    final value = clampReplyChars(n);
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kReplyMaxCharsSetting),
            value: Value('$value'),
          ),
        );
  }

  /// AI 角色工坊的自定义系统提示词；缺省空串，写入时去除首尾空白并限长。
  Future<String> characterCreatorSystemPrompt() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kCharacterCreatorSystemPromptSetting));
    final row = await q.getSingleOrNull();
    return row?.value.trim() ?? '';
  }

  Future<void> setCharacterCreatorSystemPrompt(String value) async {
    final trimmed = value.trim();
    final runes = trimmed.runes.toList();
    final normalized = runes.length > kCharacterCreatorSystemPromptMaxChars
        ? String.fromCharCodes(
            runes.take(kCharacterCreatorSystemPromptMaxChars),
          )
        : trimmed;
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kCharacterCreatorSystemPromptSetting),
            value: Value(normalized),
          ),
        );
  }

  /// 用户昵称（缺省空串；展示与提示词统一回退 [kDefaultUserName]）。
  Future<String> userNickname() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kUserNicknameSetting));
    final row = await q.getSingleOrNull();
    return row?.value.trim() ?? '';
  }

  Future<void> setUserNickname(String value) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kUserNicknameSetting),
            value: Value(value.trim()),
          ),
        );
  }

  /// 用户头像文件绝对路径；null=未设置，UI 用占位图标。
  Future<String?> userAvatarPath() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kUserAvatarPathSetting));
    final row = await q.getSingleOrNull();
    final value = row?.value.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<void> setUserAvatarPath(String? value) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kUserAvatarPathSetting),
            value: Value(value?.trim() ?? ''),
          ),
        );
  }

  /// App 语言（缺省跟随系统）。
  Future<AppLanguage> appLanguage() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kAppLanguageSetting));
    final row = await q.getSingleOrNull();
    return AppLanguage.fromValue(row?.value);
  }

  Future<void> setAppLanguage(AppLanguage language) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kAppLanguageSetting),
            value: Value(language.value),
          ),
        );
  }

  /// 启动公告是否仍在静默期。未设置或已过期 → false（应展示）。
  Future<bool> starAnnouncementSnoozed() async {
    final q = db.select(db.settings)
      ..where((t) => t.key.equals(kStarAnnouncementSnoozeKey));
    final row = await q.getSingleOrNull();
    final until = int.tryParse(row?.value ?? '');
    if (until == null) return false;
    return DateTime.now().millisecondsSinceEpoch < until;
  }

  /// 静默到 [until]（勾选「七天内不再提示」时调用）。
  Future<void> snoozeStarAnnouncement(DateTime until) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(
            key: const Value(kStarAnnouncementSnoozeKey),
            value: Value('${until.millisecondsSinceEpoch}'),
          ),
        );
  }

  /// 清除静默期（未勾选关闭时调用，下一次启动继续展示）。
  Future<void> clearStarAnnouncementSnooze() async {
    await (db.delete(
      db.settings,
    )..where((t) => t.key.equals(kStarAnnouncementSnoozeKey))).go();
  }

  /// 服务端公告是否已读（v2.4.1）。
  Future<bool> announcementSeen(int id) async =>
      (await _kvGet('$kAnnouncementSeenPrefix$id')) == '1';

  Future<void> markAnnouncementSeen(int id) =>
      _kvSet('$kAnnouncementSeenPrefix$id', '1');

  // ---------- 官方服务器：账号 / 安装 ID / 问卷本地标记 ----------

  Future<String> _kvGet(String key) async {
    final q = db.select(db.settings)..where((t) => t.key.equals(key));
    final row = await q.getSingleOrNull();
    return row?.value ?? '';
  }

  Future<void> _kvSet(String key, String value) async {
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion(key: Value(key), value: Value(value)),
        );
  }

  Future<String> serverToken() => _kvGet(kServerTokenSetting);

  Future<void> setServerToken(String token) =>
      _kvSet(kServerTokenSetting, token.trim());

  Future<String> serverUserJson() => _kvGet(kServerUserJsonSetting);

  Future<void> setServerUserJson(String json) =>
      _kvSet(kServerUserJsonSetting, json);

  /// 本机匿名安装 ID（UUID，持久化；用于问卷去重与使用统计）。
  Future<String> serverInstallId() async {
    final existing = (await _kvGet(kServerInstallIdSetting)).trim();
    if (existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    await _kvSet(kServerInstallIdSetting, id);
    return id;
  }

  Future<bool> surveyDoneLocally(int surveyId) async =>
      (await _kvGet('$kSurveyDonePrefix$surveyId')) == '1';

  Future<void> markSurveyDoneLocally(int surveyId) =>
      _kvSet('$kSurveyDonePrefix$surveyId', '1');

  /// 保存用户头像到 documents/user/avatar.png，返回绝对路径。
  ///
  /// FileImage 按路径缓存；覆盖同名文件后 evict，否则设置页与消息列表
  /// 会继续显示旧图。
  Future<String> saveUserAvatar(Uint8List bytes) async {
    final dir = Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'user'),
    );
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, 'avatar.png'));
    await file.writeAsBytes(bytes, flush: true);
    await FileImage(file).evict();
    return file.path;
  }
}
