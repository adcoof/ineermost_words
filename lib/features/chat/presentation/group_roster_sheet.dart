/// 群聊成员面板：启用/静音、排序、添加/移除、让 TA 回复。
///
/// P0 策略：默认按成员顺序轮转；点成员 = Force Talk，只作用于下一条消息。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../characters/domain/character.dart';
import '../../characters/presentation/character_avatar.dart';
import '../../settings/domain/api_profile.dart';
import '../domain/models.dart';

Future<bool> showGroupRosterSheet(
  BuildContext context, {
  required String conversationId,
  required ValueChanged<String?> onForceSpeaker,
  ValueChanged<int>? onContinueGroup,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => GroupRosterSheet(
      conversationId: conversationId,
      onForceSpeaker: onForceSpeaker,
      onContinueGroup: onContinueGroup,
    ),
  );
  return changed == true;
}

class GroupRosterSheet extends ConsumerStatefulWidget {
  final String conversationId;
  final ValueChanged<String?> onForceSpeaker;
  final ValueChanged<int>? onContinueGroup;

  const GroupRosterSheet({
    super.key,
    required this.conversationId,
    required this.onForceSpeaker,
    this.onContinueGroup,
  });

  @override
  ConsumerState<GroupRosterSheet> createState() => _GroupRosterSheetState();
}

class _GroupRosterSheetState extends ConsumerState<GroupRosterSheet> {
  List<ConversationParticipant> _participants = const [];
  Map<String, Character> _characters = const {};
  List<ApiProfile> _apiProfiles = const [];
  bool _autoReply = true;
  int _banterRounds = 2;
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final chatRepo = ref.read(chatRepositoryProvider);
    final participants = await chatRepo.listParticipants(widget.conversationId);
    final conversation = await chatRepo.getConversation(widget.conversationId);
    final all = await ref.read(characterRepositoryProvider).listCharacters();
    final apiProfiles = await ref.read(apiProfileRepositoryProvider).getAll();
    if (!mounted) return;
    setState(() {
      _participants = participants;
      _characters = {for (final c in all) c.id: c};
      _apiProfiles = apiProfiles;
      _autoReply = conversation?.groupAutoReply ?? true;
      _banterRounds = conversation?.groupBanterRounds ?? 2;
      _loading = false;
    });
  }

  Future<void> _setAutoReply(bool value) async {
    await _run(() async {
      await ref
          .read(chatRepositoryProvider)
          .setGroupSettings(widget.conversationId, autoReply: value);
      _changed = true;
      if (mounted) setState(() => _autoReply = value);
    });
  }

  Future<void> _setBanterRounds(int value) async {
    await _run(() async {
      await ref
          .read(chatRepositoryProvider)
          .setGroupSettings(widget.conversationId, banterRounds: value);
      _changed = true;
      if (mounted) setState(() => _banterRounds = value);
    });
  }

  Future<void> _afterChange() async {
    _changed = true;
    await _load();
    if (!mounted) return;
    final names = [
      for (final p in _participants)
        _characters[p.characterId]?.name ?? tr('角色'),
    ].join('、');
    if (names.isNotEmpty) {
      await ref
          .read(chatRepositoryProvider)
          .renameConversation(widget.conversationId, names);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setEnabled(
    ConversationParticipant participant,
    bool enabled,
  ) async {
    final enabledCount = _participants.where((p) => p.enabled).length;
    if (!enabled && enabledCount <= 1) {
      _snack(tr('至少保留一位启用成员'));
      return;
    }
    await _run(() async {
      await ref
          .read(chatRepositoryProvider)
          .setParticipantEnabled(
            widget.conversationId,
            participant.characterId,
            enabled,
          );
      await _afterChange();
    });
  }

  Future<void> _reorder(int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= _participants.length) return;
    final reordered = [..._participants];
    final item = reordered.removeAt(index);
    reordered.insert(target, item);
    await _run(() async {
      await ref.read(chatRepositoryProvider).reorderParticipants(
        widget.conversationId,
        [for (final p in reordered) p.characterId],
      );
      await _afterChange();
    });
  }

  Future<void> _remove(ConversationParticipant participant) async {
    if (_participants.length <= 2) {
      _snack(tr('群聊至少保留两位角色'));
      return;
    }
    final name = _characters[participant.characterId]?.name ?? tr('该角色');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('移除群成员'),
        content: Text(trArgs('确定把「{name}」移出群聊？', {'name': name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('移除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await ref
          .read(chatRepositoryProvider)
          .removeParticipant(widget.conversationId, participant.characterId);
      await _afterChange();
    });
  }

  Future<void> _pickModel(ConversationParticipant participant) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: AppText('选择角色模型')),
            ListTile(
              title: const AppText('跟随会话默认'),
              subtitle: const AppText('不单独指定，使用会话绑定的供应商'),
              trailing: participant.apiProfileId == null
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final profile in _apiProfiles)
              ListTile(
                title: Text(profile.name),
                subtitle: Text(
                  '${profile.model} · ${profile.baseUrl}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: participant.apiProfileId == profile.id
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, profile.id),
              ),
            if (_apiProfiles.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: AppText('还没有 API 供应商，请先在设置中添加'),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    final id = selected.isEmpty ? null : selected;
    if (id == participant.apiProfileId) return;
    await _run(() async {
      await ref
          .read(chatRepositoryProvider)
          .setParticipantApiProfile(
            widget.conversationId,
            participant.characterId,
            id,
          );
      _changed = true;
      await _load();
    });
  }

  Future<void> _add() async {
    if (_participants.length >= 3) {
      _snack(tr('群聊最多三位角色'));
      return;
    }
    final existing = {for (final p in _participants) p.characterId};
    final candidates =
        _characters.values.where((c) => !existing.contains(c.id)).toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    if (candidates.isEmpty) {
      _snack(tr('没有可添加的角色'));
      return;
    }
    final selected = await showModalBottomSheet<Character>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: AppText('添加群成员')),
            for (final character in candidates)
              ListTile(
                leading: CharacterAvatar(avatarPath: character.avatarPath),
                title: Text(character.name),
                onTap: () => Navigator.pop(context, character),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    await _run(() async {
      await ref
          .read(chatRepositoryProvider)
          .addParticipant(widget.conversationId, selected.id);
      await _afterChange();
    });
  }

  void _force(ConversationParticipant participant) {
    widget.onForceSpeaker(participant.characterId);
    Navigator.pop(context, true);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppText('群成员', style: theme.textTheme.titleLarge),
                const SizedBox(width: 8),
                Text(
                  '${_participants.length} / 3',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _busy || _participants.length >= 3 ? null : _add,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const AppText('添加'),
                ),
              ],
            ),
            AppText(
              '点成员：下一条由 TA 回复；开关：是否参与自动轮转。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const AppText('用户发言后全员回复'),
              subtitle: const AppText('每位启用成员依次回应用户；关闭后只轮转一位'),
              value: _autoReply,
              onChanged: _busy
                  ? null
                  : (value) => unawaited(_setAutoReply(value)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const AppText('自动拌嘴轮数'),
              subtitle: const AppText('全员回复后，角色之间再互动 N 轮（0–3）'),
              trailing: DropdownButton<int>(
                value: _banterRounds,
                items: [
                  for (var i = 0; i <= 3; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        i == 1 ? tr('1 轮') : trArgs('{n} 轮', {'n': '$i'}),
                      ),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) {
                          unawaited(_setBanterRounds(value));
                        }
                      },
              ),
            ),
            const Divider(height: 1),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _participants.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final participant = _participants[index];
                    final character = _characters[participant.characterId];
                    String? modelName;
                    for (final profile in _apiProfiles) {
                      if (profile.id == participant.apiProfileId) {
                        modelName = profile.name;
                        break;
                      }
                    }
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CharacterAvatar(
                        avatarPath: character?.avatarPath,
                      ),
                      title: Text(
                        character?.name ?? tr('角色'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${participant.enabled ? tr('参与轮转') : tr('已静音（仍可强制发言）')}'
                        ' · ${modelName ?? tr('跟随会话')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: participant.enabled
                              ? theme.colorScheme.onSurfaceVariant
                              : theme.colorScheme.error,
                        ),
                      ),
                      onTap: _busy ? null : () => _force(participant),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch(
                            key: ValueKey(
                              'group-member-switch-${participant.characterId}',
                            ),
                            value: participant.enabled,
                            onChanged: _busy
                                ? null
                                : (v) => _setEnabled(participant, v),
                          ),
                          PopupMenuButton<String>(
                            enabled: !_busy,
                            onSelected: (value) {
                              if (value == 'model') _pickModel(participant);
                              if (value == 'up') _reorder(index, -1);
                              if (value == 'down') _reorder(index, 1);
                              if (value == 'remove') _remove(participant);
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'model',
                                child: AppText('选择模型'),
                              ),
                              if (index > 0)
                                const PopupMenuItem(
                                  value: 'up',
                                  child: AppText('上移'),
                                ),
                              if (index < _participants.length - 1)
                                const PopupMenuItem(
                                  value: 'down',
                                  child: AppText('下移'),
                                ),
                              if (_participants.length > 2)
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: AppText('移除'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 12),
            if (widget.onContinueGroup != null) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          final rounds = _banterRounds == 0 ? 1 : _banterRounds;
                          widget.onContinueGroup?.call(rounds);
                          Navigator.pop(context, true);
                        },
                  icon: const Icon(Icons.forum_outlined, size: 18),
                  label: Text(
                    (_banterRounds == 0 ? 1 : _banterRounds) == 1
                        ? tr('让 TA 们聊 1 轮')
                        : trArgs('让 TA 们聊 {n} 轮', {
                            'n': '${_banterRounds == 0 ? 1 : _banterRounds}',
                          }),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _changed),
                child: const AppText('完成'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
