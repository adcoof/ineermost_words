/// 角色列表页：手动新建、ST 卡导入、开始对话。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/character.dart';
import '../domain/character_import_result.dart';
import '../domain/reply_settings.dart';
import 'character_avatar.dart';
import 'character_edit_page.dart';
import 'cloud_characters_page.dart';
import 'character_workshop_page.dart';
import 'reply_settings_fields.dart';
import 'start_chat.dart';

class CharacterListPage extends ConsumerStatefulWidget {
  const CharacterListPage({super.key});

  @override
  ConsumerState<CharacterListPage> createState() => _CharacterListPageState();
}

class _CharacterListPageState extends ConsumerState<CharacterListPage> {
  /// 「与 TA 对话」在途标记，防双击重复建会话。
  bool _startingChat = false;

  // 批量回复设置（v2.4 M3）。
  var _selecting = false;
  final Set<String> _selectedCharacterIds = <String>{};
  Map<String, CharacterReplySettings> _replyOverrides = const {};

  @override
  void initState() {
    super.initState();
    _loadReplyOverrides();
  }

  Future<void> _loadReplyOverrides() async {
    final map = await ref
        .read(characterRepositoryProvider)
        .getAllCharacterReplySettings();
    if (mounted) setState(() => _replyOverrides = map);
  }

  void _enterSelection() {
    setState(() {
      _selecting = true;
      _selectedCharacterIds.clear();
    });
  }

  void _exitSelection() {
    if (!_selecting) return;
    setState(() {
      _selecting = false;
      _selectedCharacterIds.clear();
    });
  }

  void _toggleCharacter(String id) {
    setState(() {
      if (!_selectedCharacterIds.remove(id)) _selectedCharacterIds.add(id);
    });
  }

  Future<void> _openBatchReplySettings() async {
    final ids = _selectedCharacterIds.toList();
    if (ids.isEmpty) return;
    final result =
        await showDialog<
          ({ReplyOverrideValue segments, ReplyOverrideValue chars})
        >(
          context: context,
          builder: (_) => _BatchReplySettingsDialog(count: ids.length),
        );
    if (result == null || !mounted) return;
    final processed = await ref
        .read(characterRepositoryProvider)
        .applyReplySettingsToCharacters(
          ids,
          segments: result.segments,
          chars: result.chars,
        );
    await _loadReplyOverrides();
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedCharacterIds.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(trArgs('已更新 {n} 个角色的回复设置', {'n': '$processed'}))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(characterRepositoryProvider);
    return Scaffold(
      appBar: AppBar(
        leading: _selecting
            ? IconButton(
                tooltip: tr('取消'),
                icon: const Icon(Icons.close),
                onPressed: _exitSelection,
              )
            : null,
        title: _selecting
            ? Text(trArgs('已选 {n} 项', {'n': '${_selectedCharacterIds.length}'}))
            : const AppText('角色工坊'),
        actions: _selecting
            ? [
                TextButton(
                  onPressed: () {
                    final all = _knownCharacterIds;
                    setState(() {
                      final allSelected = _allCharactersSelected;
                      _selectedCharacterIds.clear();
                      if (!allSelected) _selectedCharacterIds.addAll(all);
                    });
                  },
                  child: AppText(_allCharactersSelected ? '取消全选' : '全选'),
                ),
                FilledButton(
                  onPressed: _selectedCharacterIds.isEmpty
                      ? null
                      : _openBatchReplySettings,
                  child: const AppText('批量回复设置'),
                ),
              ]
            : [
                IconButton(
                  tooltip: tr('云端角色卡'),
                  icon: const Icon(Icons.cloud_outlined),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CloudCharactersPage(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('导入角色卡（PNG/JSON）'),
                  icon: const Icon(Icons.file_upload_outlined),
                  onPressed: () => _importCard(context, ref),
                ),
                IconButton(
                  tooltip: tr('批量回复设置'),
                  icon: const Icon(Icons.checklist),
                  onPressed: _enterSelection,
                ),
              ],
      ),
      body: StreamBuilder<List<Character>>(
        stream: repo.watchCharacters(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              snapshot.data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final characters = snapshot.data ?? const [];
          _knownCharacterIds = [for (final c in characters) c.id];
          if (_selecting) {
            _selectedCharacterIds.removeWhere(
              (id) => !_knownCharacterIds.contains(id),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              if (!_selecting) ...[
                _aiCreateCard(context),
                const SizedBox(height: 16),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: AppText(
                  _selecting
                      ? trArgs('共 {n} 个角色 · 点击勾选', {
                          'n': '${characters.length}',
                        })
                      : '我的角色',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              if (characters.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: AppText(
                    '还没有角色\n点右上角导入 SillyTavern 角色卡，或从上面的 AI 创作开始',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                for (var i = 0; i < characters.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _characterTile(context, ref, characters[i]),
                ],
            ],
          );
        },
      ),
      bottomNavigationBar: _selecting
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: _selectedCharacterIds.isEmpty
                      ? null
                      : _openBatchReplySettings,
                  child: Text(
                    trArgs('批量回复设置 ({n})', {
                      'n': '${_selectedCharacterIds.length}',
                    }),
                  ),
                ),
              ),
            )
          : null,
      floatingActionButton: _selecting
          ? null
          : FloatingActionButton.extended(
              // 与会话页 FAB 同屏（IndexedStack），需不同 heroTag 防 Hero 撞车。
              heroTag: 'fab-characters',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CharacterEditPage()),
              ),
              icon: const Icon(Icons.add),
              label: const AppText('新建角色'),
            ),
    );
  }

  List<String> _knownCharacterIds = const [];

  bool get _allCharactersSelected =>
      _knownCharacterIds.isNotEmpty &&
      _knownCharacterIds.every(_selectedCharacterIds.contains);

  Widget _aiCreateCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const CharacterWorkshopPage()),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  Icons.auto_awesome,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText('AI 创作角色', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    AppText(
                      '从一句话生成完整角色草稿，再逐字段调整',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  Widget _characterTile(
    BuildContext context,
    WidgetRef ref,
    Character character,
  ) {
    final override = _replyOverrides[character.id];
    final subtitle = override == null
        ? tr(character.sourceLabel)
        : '${tr(character.sourceLabel)} · ${trArgs('回复：{segments} 条 / {chars} 字', {'segments': '${override.maxSegments ?? '-'}', 'chars': '${override.maxChars ?? '-'}'})}';
    return ListTile(
      leading: _selecting
          ? Checkbox(
              value: _selectedCharacterIds.contains(character.id),
              onChanged: (_) => _toggleCharacter(character.id),
            )
          : CharacterAvatar(avatarPath: character.avatarPath),
      title: Text(character.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _selecting
          ? null
          : IconButton(
              tooltip: tr('与 TA 对话'),
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => _startChat(context, ref, character),
            ),
      onTap: () {
        if (_selecting) {
          _toggleCharacter(character.id);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CharacterEditPage(character: character),
          ),
        );
      },
    );
  }

  Future<void> _importCard(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(characterRepositoryProvider);
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'json'],
    );
    if (picked == null) return;
    try {
      final bytes = await picked.xFile.readAsBytes();
      final result = await repo.importCard(bytes);
      if (!context.mounted) return;
      final view = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _ImportResultSheet(result: result),
      );
      if (view == true && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CharacterEditPage(character: result.character),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trArgs('导入失败：{error}', {'error': '$e'}))),
        );
      }
    }
  }

  /// 与角色开一场新会话：绑定角色 + 插入开场白 + 进入聊天页。
  Future<void> _startChat(
    BuildContext context,
    WidgetRef ref,
    Character character,
  ) async {
    if (_startingChat) return; // 防双击产生重复会话。
    _startingChat = true;
    try {
      await startChatWithCharacter(context, ref, character);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trArgs('创建会话失败：{error}', {'error': '$e'}))),
        );
      }
    } finally {
      _startingChat = false;
    }
  }
}

/// 批量回复设置弹窗：两个维度分别选择 不修改 / 跟随全局 / 自定义值。
class _BatchReplySettingsDialog extends StatefulWidget {
  final int count;

  const _BatchReplySettingsDialog({required this.count});

  @override
  State<_BatchReplySettingsDialog> createState() =>
      _BatchReplySettingsDialogState();
}

class _BatchReplySettingsDialogState extends State<_BatchReplySettingsDialog> {
  var _segMode = ReplyOverrideMode.keep;
  var _charsMode = ReplyOverrideMode.keep;
  var _segValue = kReplySegmentsDefault;
  var _charsValue = kReplyCharsDefault;

  ReplyOverrideValue _valueOf(ReplyOverrideMode mode, int value) =>
      switch (mode) {
        ReplyOverrideMode.keep => const ReplyOverrideValue.keep(),
        ReplyOverrideMode.inherit => const ReplyOverrideValue.inherit(),
        ReplyOverrideMode.custom => ReplyOverrideValue.custom(value),
      };

  Widget _modeSelector({
    required ReplyOverrideMode value,
    required ValueChanged<ReplyOverrideMode> onChanged,
  }) {
    return SegmentedButton<ReplyOverrideMode>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: ReplyOverrideMode.keep, label: AppText('不修改')),
        ButtonSegment(value: ReplyOverrideMode.inherit, label: AppText('跟随全局')),
        ButtonSegment(value: ReplyOverrideMode.custom, label: AppText('自定义值')),
      ],
      selected: {value},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nothingChanged =
        _segMode == ReplyOverrideMode.keep &&
        _charsMode == ReplyOverrideMode.keep;
    return AlertDialog(
      title: const AppText('批量回复设置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trArgs('将对已选的 {n} 个角色生效', {'n': '${widget.count}'})),
            const SizedBox(height: 16),
            const AppText(
              '每轮回复条数',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _modeSelector(
              value: _segMode,
              onChanged: (v) => setState(() => _segMode = v),
            ),
            if (_segMode == ReplyOverrideMode.custom) ...[
              const SizedBox(height: 8),
              ReplySegmentsStepper(
                value: _segValue,
                onChanged: (v) => setState(() => _segValue = v),
              ),
            ],
            const SizedBox(height: 16),
            const AppText(
              '每条回复长度',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _modeSelector(
              value: _charsMode,
              onChanged: (v) => setState(() => _charsMode = v),
            ),
            if (_charsMode == ReplyOverrideMode.custom) ...[
              const SizedBox(height: 8),
              ReplyCharsSelector(
                value: _charsValue,
                onChanged: (v) => setState(() => _charsValue = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const AppText('取消'),
        ),
        FilledButton(
          onPressed: nothingChanged
              ? null
              : () => Navigator.pop(context, (
                  segments: _valueOf(_segMode, _segValue),
                  chars: _valueOf(_charsMode, _charsValue),
                )),
          child: const AppText('应用'),
        ),
      ],
    );
  }
}

/// 导入结果卡片：格式、世界书数量、保留字段与警告；可跳转查看角色。
class _ImportResultSheet extends StatelessWidget {
  final CharacterImportResult result;

  const _ImportResultSheet({required this.result});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                AppText('导入完成', style: theme.textTheme.titleMedium),
                const Spacer(),
                Text(
                  'ST ${result.formatLabel}',
                  style: theme.textTheme.labelLarge?.copyWith(color: muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(result.character.name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 12),
            _infoRow(
              context,
              Icons.menu_book_outlined,
              tr('世界书'),
              result.loreCount == 0
                  ? tr('无')
                  : trArgs('{n} 条（默认禁用）', {'n': '${result.loreCount}'}),
            ),
            _infoRow(
              context,
              Icons.inventory_2_outlined,
              tr('保留第三方/未识别字段'),
              trArgs('{n} 个', {'n': '${result.preservedKeyCount}'}),
            ),
            if (result.warnings.isNotEmpty) ...[
              const SizedBox(height: 12),
              AppText('提示', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final warning in result.warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '· $warning',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const AppText('完成'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const AppText('查看角色'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(label)),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
