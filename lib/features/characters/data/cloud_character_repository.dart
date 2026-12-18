/// 云端角色卡仓库（v2.4 M6）：用户主动上传/下载/更新/删除云端角色卡。
///
/// 仅通过 ServerClient 与官方服务器通信；对话、记忆、API Key 不会上传。
/// 本地关联记录在 `character_cloud_links`，包含上次同步的 revision 与
/// 回复设置快照，用于乐观锁与三方合并冲突检测。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../core/server/server_client.dart';
import '../../settings/data/app_settings_repository.dart';
import '../domain/character.dart';
import '../domain/character_cloud_link.dart';
import 'character_card_exporter.dart';
import '../domain/reply_settings.dart';
import 'character_repository.dart';
import 'lore_repository.dart';
import 'silly_tavern_importer.dart';

int _asInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

class CloudCharacterMeta {
  final int id;
  final String name;
  final String format;
  final int revision;
  final bool hasAvatar;
  final int createdAt;
  final int updatedAt;

  const CloudCharacterMeta({
    required this.id,
    required this.name,
    required this.format,
    required this.revision,
    required this.hasAvatar,
    required this.createdAt,
    required this.updatedAt,
  });

  factory CloudCharacterMeta.fromJson(Map<String, dynamic> json) =>
      CloudCharacterMeta(
        id: _asInt(json['id']),
        name: '${json['name'] ?? ''}',
        format: '${json['format'] ?? 'v3'}',
        revision: _asInt(json['revision'], fallback: 1),
        hasAvatar: json['hasAvatar'] == true,
        createdAt: _asInt(json['createdAt']),
        updatedAt: _asInt(json['updatedAt']),
      );
}

class CloudCharacterDetail {
  final int id;
  final String name;
  final String format;
  final int revision;
  final bool hasAvatar;
  final int createdAt;
  final int updatedAt;
  final Map<String, dynamic> card;
  final String? avatarBase64;

  const CloudCharacterDetail({
    required this.id,
    required this.name,
    required this.format,
    required this.revision,
    required this.hasAvatar,
    required this.createdAt,
    required this.updatedAt,
    required this.card,
    this.avatarBase64,
  });

  factory CloudCharacterDetail.fromJson(Map<String, dynamic> json) {
    final rawCard = json['card'];
    final avatar = json['avatarBase64'];
    return CloudCharacterDetail(
      id: _asInt(json['id']),
      name: '${json['name'] ?? ''}',
      format: '${json['format'] ?? 'v3'}',
      revision: _asInt(json['revision'], fallback: 1),
      hasAvatar: json['hasAvatar'] == true,
      createdAt: _asInt(json['createdAt']),
      updatedAt: _asInt(json['updatedAt']),
      card: rawCard is Map ? Map<String, dynamic>.from(rawCard) : const {},
      avatarBase64: avatar is String && avatar.isNotEmpty ? avatar : null,
    );
  }
}

class CloudCharacterImportResult {
  final Character character;
  final CloudCharacterDetail detail;
  final int loreCount;

  const CloudCharacterImportResult({
    required this.character,
    required this.detail,
    required this.loreCount,
  });
}

class CloudLocalUpdateResult {
  final Character character;
  final CloudCharacterDetail detail;
  final CharacterReplySettings? localReplyBefore;
  final CharacterReplySettings? cloudReplySettings;
  final ReplyCloudMergeResult merge;
  final int loreCount;

  const CloudLocalUpdateResult({
    required this.character,
    required this.detail,
    required this.localReplyBefore,
    required this.cloudReplySettings,
    required this.merge,
    required this.loreCount,
  });
}

typedef ReplyConflictChooser =
    Future<({ReplyCloudChoice segments, ReplyCloudChoice chars})> Function({
      required CharacterReplySettings? local,
      required CharacterReplySettings? cloud,
      required bool segmentsConflict,
      required bool charsConflict,
    });

class CloudCharacterRepository {
  final ServerClient client;
  final AppSettingsRepository settings;
  final CharacterRepository characterRepo;
  final LoreRepository loreRepo;
  final SillyTavernImporter _importer;

  CloudCharacterRepository({
    required this.client,
    required this.settings,
    required this.characterRepo,
    required this.loreRepo,
    this._importer = const SillyTavernImporter(),
  });

  Future<String> _token() async {
    final token = (await settings.serverToken()).trim();
    if (token.isEmpty) {
      throw const ServerApiException('请先登录', status: 401);
    }
    return token;
  }

  Future<List<CloudCharacterMeta>> listCloudCards() async {
    final token = await _token();
    final raw = await client.listCharacters(token);
    return raw.map(CloudCharacterMeta.fromJson).toList();
  }

  Future<CloudCharacterDetail> fetchDetail(int cloudId) async {
    final token = await _token();
    final raw = await client.characterDetail(token, cloudId);
    return CloudCharacterDetail.fromJson(raw);
  }

  /// 把本地角色卡上传到云端：未关联 → 新建；已关联 → 按 link.revision 更新。
  /// 409 冲突会原样抛出 ServerApiException(status: 409)；
  /// `forceOverwrite=true` 时先拉取最新 revision 再覆盖。
  Future<CloudCharacterDetail> uploadCharacter(
    Character character, {
    bool forceOverwrite = false,
  }) async {
    final token = await _token();
    final reply = await characterRepo.getCharacterReplySettings(character.id);
    final lore = await loreRepo.listForCharacter(character.id);
    final format = character.source == 'st_v2' ? 'v2' : 'v3';
    final cardFormat = format == 'v2'
        ? CharacterCardFormat.v2Json
        : CharacterCardFormat.v3Json;
    final jsonText = const CharacterCardExporter().exportJsonString(
      format: cardFormat,
      character: character,
      lore: lore,
      replySettings: reply,
    );
    final card = Map<String, dynamic>.from(jsonDecode(jsonText) as Map);
    String? avatarBase64;
    final avatarPath = character.avatarPath;
    if (avatarPath != null && avatarPath.isNotEmpty) {
      try {
        final file = File(avatarPath);
        if (await file.exists()) {
          avatarBase64 = base64Encode(await file.readAsBytes());
        }
      } catch (_) {
        avatarBase64 = null;
      }
    }
    final name = character.name.trim().isEmpty
        ? '未命名角色'
        : character.name.trim();
    final link = await characterRepo.getCloudLink(character.id);
    CloudCharacterDetail detail;
    if (link == null) {
      final raw = await client.createCharacter(
        token,
        name: name,
        format: format,
        card: card,
        avatarBase64: avatarBase64,
      );
      detail = CloudCharacterDetail.fromJson(raw);
    } else {
      var revision = link.cloudRevision;
      if (forceOverwrite) {
        revision = (await fetchDetail(link.cloudCardId)).revision;
      }
      final raw = await client.updateCharacter(
        token,
        link.cloudCardId,
        revision: revision,
        name: name,
        format: format,
        card: card,
        avatarBase64: avatarBase64,
        removeAvatar: avatarBase64 == null,
      );
      detail = CloudCharacterDetail.fromJson(raw);
    }
    await characterRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: character.id,
        cloudCardId: detail.id,
        cloudRevision: detail.revision,
        cloudFormat: detail.format,
        syncedAt: DateTime.now(),
        syncedReplySegments: reply?.maxSegments,
        syncedReplyChars: reply?.maxChars,
        cloudHasAvatar: detail.hasAvatar,
      ),
    );
    return detail;
  }

  /// 云端角色卡导入为新本地角色（含立绘、世界书与回复设置）。
  Future<CloudCharacterImportResult> importAsNew(int cloudId) async {
    final detail = await fetchDetail(cloudId);
    final bytes = _cardBytes(detail.card);
    final draft = _importer.parse(bytes);
    final importResult = await characterRepo.importCard(bytes);
    var character = importResult.character;
    if (detail.avatarBase64 != null) {
      try {
        final avatarPath = await characterRepo.saveAvatar(
          character.id,
          base64Decode(detail.avatarBase64!),
        );
        character = character.copyWith(avatarPath: avatarPath);
        await characterRepo.save(character);
      } catch (_) {
        // 立绘写入失败不阻塞导入；后续可从云端重新拉取。
      }
    }
    final loreCount = await _replaceLore(character.id, draft);
    final reply = draft.replySettings;
    await characterRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: character.id,
        cloudCardId: detail.id,
        cloudRevision: detail.revision,
        cloudFormat: detail.format,
        syncedAt: DateTime.now(),
        syncedReplySegments: reply?.maxSegments,
        syncedReplyChars: reply?.maxChars,
        cloudHasAvatar: detail.hasAvatar,
      ),
    );
    return CloudCharacterImportResult(
      character: character,
      detail: detail,
      loreCount: loreCount,
    );
  }

  /// 用云端最新版本更新已关联的本地角色：
  /// - 角色字段 / 世界书 / 立绘（云端有立绘时替换）同步；
  /// - 回复设置做三方合并，冲突时通过 [onConflict] 让用户按维度选择；
  /// - 更新本地关联记录（revision + 云端回复设置快照）。
  Future<CloudLocalUpdateResult> updateLocalFromCloud(
    String characterId, {
    ReplyConflictChooser? onConflict,
  }) async {
    final local = await characterRepo.getById(characterId);
    if (local == null) throw const ServerApiException('本地角色不存在');
    final link = await characterRepo.getCloudLink(characterId);
    if (link == null) {
      throw const ServerApiException('该本地角色尚未关联云端角色卡');
    }
    final detail = await fetchDetail(link.cloudCardId);
    final draft = _importer.parse(_cardBytes(detail.card));
    final localReply = await characterRepo.getCharacterReplySettings(
      characterId,
    );
    final cloudReply = draft.replySettings;
    var merge = mergeReplySettingsFromCloud(
      local: localReply,
      cloud: cloudReply,
      synced: link.syncedReplySettings,
    );
    if (merge.hasConflict && onConflict != null) {
      final choice = await onConflict(
        local: localReply,
        cloud: cloudReply,
        segmentsConflict: merge.conflictSegments,
        charsConflict: merge.conflictChars,
      );
      merge = mergeReplySettingsFromCloud(
        local: localReply,
        cloud: cloudReply,
        synced: link.syncedReplySettings,
        segmentsChoice: choice.segments,
        charsChoice: choice.chars,
      );
    }

    var avatarPath = local.avatarPath;
    if (detail.avatarBase64 != null) {
      try {
        avatarPath = await characterRepo.saveAvatar(
          characterId,
          base64Decode(detail.avatarBase64!),
        );
      } catch (_) {
        // 立绘保存失败时保留本地立绘。
      }
    }
    final updated = Character(
      id: local.id,
      name: draft.name,
      description: draft.description,
      personality: draft.personality,
      scenario: draft.scenario,
      firstMessage: draft.firstMessage,
      exampleDialogue: draft.exampleDialogue,
      alternateGreetings: draft.alternateGreetings,
      avatarPath: avatarPath,
      source: _sourceOfFormat(draft.format),
      profile: draft.profile,
      extensions: draft.extensions,
      createdAt: local.createdAt,
      updatedAt: DateTime.now(),
    );
    await characterRepo.save(updated);
    final loreCount = await _replaceLore(characterId, draft);
    await characterRepo.setCharacterReplySettings(
      characterId,
      maxSegments: merge.maxSegments,
      maxChars: merge.maxChars,
    );
    await characterRepo.saveCloudLink(
      CharacterCloudLink(
        characterId: characterId,
        cloudCardId: detail.id,
        cloudRevision: detail.revision,
        cloudFormat: detail.format,
        syncedAt: DateTime.now(),
        syncedReplySegments: cloudReply?.maxSegments,
        syncedReplyChars: cloudReply?.maxChars,
        cloudHasAvatar: detail.hasAvatar,
      ),
    );
    return CloudLocalUpdateResult(
      character: updated,
      detail: detail,
      localReplyBefore: localReply,
      cloudReplySettings: cloudReply,
      merge: merge,
      loreCount: loreCount,
    );
  }

  Future<void> deleteCloudCard(int cloudId) async {
    final token = await _token();
    await client.deleteCharacter(token, cloudId);
    await characterRepo.deleteCloudLinksByCloudCardId(cloudId);
  }

  Uint8List _cardBytes(Map<String, dynamic> card) =>
      Uint8List.fromList(utf8.encode(jsonEncode(card)));

  Future<int> _replaceLore(String characterId, CharacterDraft draft) async {
    final drafts = [
      for (final d in draft.loreDrafts)
        LoreImportDraft(
          keys: d.keys,
          content: d.content,
          position: d.position,
          depth: d.depth,
          priority: d.priority,
          sourceJson: d.sourceJson,
        ),
    ];
    final flags = [
      for (final d in draft.loreDrafts) _enabledFromSource(d.sourceJson),
    ];
    return loreRepo.replaceDrafts(characterId, drafts, enabledFlags: flags);
  }

  bool _enabledFromSource(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final enabled = decoded['enabled'];
        if (enabled is bool) return enabled;
        final disable = decoded['disable'];
        if (disable is bool) return !disable;
      }
    } catch (_) {}
    return false;
  }

  String _sourceOfFormat(String format) => switch (format) {
    'v3' => 'st_v3',
    'v2' => 'st_v2',
    'v1' => 'st_v1',
    _ => 'st_v2',
  };
}
