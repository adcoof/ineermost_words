/// 云端角色卡页（v2.4 M6）：查看用户主动上传的云端角色卡，
/// 导入为新角色、更新已关联的本地角色、删除云端角色卡。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';
import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/server/server_client.dart';
import '../data/cloud_character_repository.dart';
import '../domain/character_cloud_link.dart';
import '../domain/reply_settings.dart';

class CloudCharactersPage extends ConsumerStatefulWidget {
  const CloudCharactersPage({super.key});

  @override
  ConsumerState<CloudCharactersPage> createState() =>
      _CloudCharactersPageState();
}

class _CloudCharactersPageState extends ConsumerState<CloudCharactersPage> {
  var _loading = true;
  var _busy = false;
  String? _error;
  List<CloudCharacterMeta> _cards = const [];
  Map<int, CharacterCloudLink> _linkByCloud = const {};
  Map<String, String> _localNames = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cloud = ref.read(cloudCharacterRepositoryProvider);
      final charRepo = ref.read(characterRepositoryProvider);
      final cards = await cloud.listCloudCards();
      final links = await charRepo.listCloudLinks();
      final chars = await charRepo.listCharacters();
      if (!mounted) return;
      setState(() {
        _cards = cards;
        _linkByCloud = {for (final l in links) l.cloudCardId: l};
        _localNames = {for (final c in chars) c.id: c.name};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errorText(e);
      });
    }
  }

  String _errorText(Object e) =>
      e is ServerApiException ? e.message : trArgs('{e}', {'e': '$e'});

  String _fmtTime(int seconds) {
    final t = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import(CloudCharacterMeta card) async {
    await _guard(() async {
      try {
        final result = await ref
            .read(cloudCharacterRepositoryProvider)
            .importAsNew(card.id);
        await _load();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trArgs('已导入为新角色：{name}', {'name': result.character.name}),
            ),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trArgs('导入失败：{e}', {'e': _errorText(e)}))),
        );
      }
    });
  }

  Future<void> _updateLocal(
    CloudCharacterMeta card,
    CharacterCloudLink link,
  ) async {
    await _guard(() async {
      try {
        final result = await ref
            .read(cloudCharacterRepositoryProvider)
            .updateLocalFromCloud(
              link.characterId,
              onConflict: _askReplyConflict,
            );
        await _load();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trArgs('已更新本地角色：{name}', {'name': result.character.name}),
            ),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trArgs('更新失败：{e}', {'e': _errorText(e)}))),
        );
      }
    });
  }

  Future<void> _delete(CloudCharacterMeta card) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('删除云端角色卡'),
        content: Text(
          trArgs('确定删除云端角色卡「{name}」？云端记录与立绘都会删除，无法恢复。', {'name': card.name}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(() async {
      try {
        await ref
            .read(cloudCharacterRepositoryProvider)
            .deleteCloudCard(card.id);
        await _load();
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: AppText('已删除云端角色卡')));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trArgs('删除失败：{e}', {'e': _errorText(e)}))),
        );
      }
    });
  }

  String _fmtReply(int? v, bool segments) {
    if (v == null) return tr('跟随默认');
    return segments
        ? trArgs('{n} 条', {'n': '$v'})
        : trArgs('{n} 字', {'n': '$v'});
  }

  Future<({ReplyCloudChoice segments, ReplyCloudChoice chars})>
  _askReplyConflict({
    required CharacterReplySettings? local,
    required CharacterReplySettings? cloud,
    required bool segmentsConflict,
    required bool charsConflict,
  }) async {
    var segChoice = ReplyCloudChoice.keepLocal;
    var charsChoice = ReplyCloudChoice.keepLocal;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) {
          Widget section({
            required String title,
            required int? localValue,
            required int? cloudValue,
            required bool segments,
            required ReplyCloudChoice choice,
            required ValueChanged<ReplyCloudChoice> onChanged,
          }) {
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: Text(
                          trArgs('本地：{v}', {
                            'v': _fmtReply(localValue, segments),
                          }),
                        ),
                        selected: choice == ReplyCloudChoice.keepLocal,
                        onSelected: (_) =>
                            onChanged(ReplyCloudChoice.keepLocal),
                      ),
                      ChoiceChip(
                        label: Text(
                          trArgs('云端：{v}', {
                            'v': _fmtReply(cloudValue, segments),
                          }),
                        ),
                        selected: choice == ReplyCloudChoice.useCloud,
                        onSelected: (_) => onChanged(ReplyCloudChoice.useCloud),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }

          return AlertDialog(
            title: const AppText('回复设置冲突'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppText('本地与云端的回复设置都发生了修改，请按维度选择保留哪一边：'),
                  if (segmentsConflict)
                    section(
                      title: tr('每轮回复条数'),
                      localValue: local?.maxSegments,
                      cloudValue: cloud?.maxSegments,
                      segments: true,
                      choice: segChoice,
                      onChanged: (v) => setLocal(() => segChoice = v),
                    ),
                  if (charsConflict)
                    section(
                      title: tr('每条回复长度'),
                      localValue: local?.maxChars,
                      cloudValue: cloud?.maxChars,
                      segments: false,
                      choice: charsChoice,
                      onChanged: (v) => setLocal(() => charsChoice = v),
                    ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const AppText('确定'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) {
      return (
        segments: ReplyCloudChoice.keepLocal,
        chars: ReplyCloudChoice.keepLocal,
      );
    }
    return (segments: segChoice, chars: charsChoice);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const AppText('云端角色卡'),
        actions: [
          IconButton(
            tooltip: tr('刷新'),
            icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : _load,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              tr('仅显示你主动上传的云端角色卡；对话、记忆与 API Key 不会上传。'),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 300,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(trArgs('加载失败：{e}', {'e': _error!})),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: const AppText('重试')),
                ],
              ),
            ),
          ),
        ],
      );
    }
    if (_cards.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(
            height: 300,
            child: Center(child: AppText('还没有云端角色卡，可在角色编辑页上传')),
          ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 32),
        itemCount: _cards.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final card = _cards[index];
          final link = _linkByCloud[card.id];
          final localName = link == null
              ? null
              : (_localNames[link.characterId] ?? link.characterId);
          final meta = [
            card.format.toUpperCase(),
            trArgs('修订 {n}', {'n': '${card.revision}'}),
            card.hasAvatar ? tr('有立绘') : tr('无立绘'),
            if (card.updatedAt > 0) _fmtTime(card.updatedAt),
          ].join(' · ');
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Text(card.name.trim().isEmpty ? '?' : card.name.trim()[0]),
            ),
            title: Text(card.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(meta, style: const TextStyle(fontSize: 12)),
                if (localName != null)
                  Text(
                    trArgs('已关联本地角色「{name}」', {'name': localName}),
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
              ],
            ),
            trailing: PopupMenuButton<String>(
              tooltip: tr('更多'),
              enabled: !_busy,
              onSelected: (value) {
                switch (value) {
                  case 'import':
                    _import(card);
                    break;
                  case 'update':
                    if (link != null) _updateLocal(card, link);
                    break;
                  case 'delete':
                    _delete(card);
                    break;
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'import', child: AppText('导入为新角色')),
                if (link != null)
                  const PopupMenuItem(
                    value: 'update',
                    child: AppText('更新本地角色'),
                  ),
                const PopupMenuItem(value: 'delete', child: AppText('删除云端角色卡')),
              ],
            ),
          );
        },
      ),
    );
  }
}
