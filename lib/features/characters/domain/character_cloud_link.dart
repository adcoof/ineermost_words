/// 本地角色 ↔ 云端角色卡的关联记录（v2.4 M6，schema v22）。
library;

import 'reply_settings.dart';

class CharacterCloudLink {
  final String characterId;
  final int cloudCardId;
  final int cloudRevision;
  final String cloudFormat;
  final DateTime syncedAt;

  /// 上次同步时云端的回复设置值（null=跟随全局），用于三方合并冲突检测。
  final int? syncedReplySegments;
  final int? syncedReplyChars;
  final bool cloudHasAvatar;

  const CharacterCloudLink({
    required this.characterId,
    required this.cloudCardId,
    required this.cloudRevision,
    required this.cloudFormat,
    required this.syncedAt,
    this.syncedReplySegments,
    this.syncedReplyChars,
    this.cloudHasAvatar = false,
  });

  CharacterReplySettings? get syncedReplySettings {
    if (syncedReplySegments == null && syncedReplyChars == null) return null;
    return CharacterReplySettings(
      maxSegments: syncedReplySegments,
      maxChars: syncedReplyChars,
    );
  }

  CharacterCloudLink copyWith({
    int? cloudCardId,
    int? cloudRevision,
    String? cloudFormat,
    DateTime? syncedAt,
    int? syncedReplySegments,
    int? syncedReplyChars,
    bool clearSyncedSegments = false,
    bool clearSyncedChars = false,
    bool? cloudHasAvatar,
  }) => CharacterCloudLink(
    characterId: characterId,
    cloudCardId: cloudCardId ?? this.cloudCardId,
    cloudRevision: cloudRevision ?? this.cloudRevision,
    cloudFormat: cloudFormat ?? this.cloudFormat,
    syncedAt: syncedAt ?? this.syncedAt,
    syncedReplySegments: clearSyncedSegments
        ? null
        : (syncedReplySegments ?? this.syncedReplySegments),
    syncedReplyChars: clearSyncedChars
        ? null
        : (syncedReplyChars ?? this.syncedReplyChars),
    cloudHasAvatar: cloudHasAvatar ?? this.cloudHasAvatar,
  );
}
