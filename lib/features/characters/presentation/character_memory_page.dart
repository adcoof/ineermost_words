/// 角色记忆 / 长期记忆 / 「TA眼中的用户」查看与导出页（v1.4 M3）。
///
/// - 角色记忆：最近 3 天细节（自动整理，可按节渲染）；
/// - 长期记忆：事实 + 发生日期时间线，长按可删；
/// - TA眼中的你：用户画像。
/// 入口：聊天页标题头像点击 / 角色编辑页入口。
library;

import 'package:ai_roleplay_chat/l10n/app_language.dart';
import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/providers.dart';
import '../../../core/utils/docx.dart';
import '../../../core/utils/export_utils.dart';
import '../domain/memory_fact.dart';

/// 一节文档：可选小标题 + 正文。
typedef DocSection = ({String? heading, String body});

/// 文档分节及其在原文中的原始区间（用于逐字裁剪删除）。
class DocSectionSpan {
  final int start;
  final int end;
  final String? heading;
  final String body;

  const DocSectionSpan({
    required this.start,
    required this.end,
    this.heading,
    required this.body,
  });
}

String? _headingOfLine(String rawLine) {
  final trimmed = rawLine.trim();
  if (trimmed.startsWith('#')) {
    return trimmed.replaceFirst(RegExp(r'^#+\s*'), '');
  }
  final bold = RegExp(r'^\*\*(.+)\*\*$').firstMatch(trimmed);
  if (bold != null && bold.group(1)!.trim().length <= 24) {
    return bold.group(1)!.trim();
  }
  return null;
}

/// 解析「# 小标题」或独占一行的「**小标题**」以及每节在原文中的区间。
///
/// 区间包含标题行与该节正文行（直到下一节标题之前），删除时直接按区间
/// 裁剪，未删除部分逐字保留。
List<DocSectionSpan> parseDocSectionSpans(String doc) {
  final spans = <DocSectionSpan>[];
  if (doc.isEmpty) return spans;
  var start = 0;
  String? heading;
  final bodyLines = <String>[];
  var hasLines = false;

  void flush(int end) {
    if (!hasLines) return;
    final body = bodyLines.join('\n').trimRight();
    if (heading != null || body.isNotEmpty) {
      spans.add(
        DocSectionSpan(start: start, end: end, heading: heading, body: body),
      );
    }
    bodyLines.clear();
    hasLines = false;
    heading = null;
  }

  var pos = 0;
  while (pos < doc.length) {
    final nl = doc.indexOf('\n', pos);
    final lineEnd = nl == -1 ? doc.length : nl;
    final next = nl == -1 ? doc.length : nl + 1;
    final line = doc.substring(pos, lineEnd);
    final h = _headingOfLine(line);
    if (h != null) {
      flush(pos);
      start = pos;
      heading = h;
      hasLines = true;
    } else {
      bodyLines.add(line);
      hasLines = true;
    }
    pos = next;
  }
  flush(doc.length);
  return spans;
}

/// 把「# 小标题」或独占一行的「**小标题**」解析成节列表。
List<DocSection> parseDocSections(String doc) => [
  for (final s in parseDocSectionSpans(doc)) (heading: s.heading, body: s.body),
];

/// 文档中的一行及其原始区间（v2.4.1 修复）：记忆文档通常没有小标题，
/// 每一行就是一条记忆；按行提供可选条目，避免整篇只有一个勾选框。
class DocLineSpan {
  final int start;
  final int end;
  final String text;
  final bool isHeading;
  final int? entryIndex;

  const DocLineSpan({
    required this.start,
    required this.end,
    required this.text,
    required this.isHeading,
    required this.entryIndex,
  });
}

/// 按行解析文档；非空且非标题行分配 entryIndex（从 0 递增）。
List<DocLineSpan> parseDocLines(String doc) {
  final lines = <DocLineSpan>[];
  if (doc.isEmpty) return lines;
  var pos = 0;
  var entry = 0;
  while (pos < doc.length) {
    final nl = doc.indexOf('\n', pos);
    final lineEnd = nl == -1 ? doc.length : nl;
    final next = nl == -1 ? doc.length : nl + 1;
    final text = doc.substring(pos, lineEnd);
    final isHeading = _headingOfLine(text) != null;
    final isEmpty = text.trim().isEmpty;
    lines.add(
      DocLineSpan(
        start: pos,
        end: next,
        text: text,
        isHeading: isHeading,
        entryIndex: (!isHeading && !isEmpty) ? entry++ : null,
      ),
    );
    pos = next;
  }
  return lines;
}

/// 删除指定 entryIndex 的文档行，其余内容逐字保留。
String removeDocEntries(String doc, Iterable<int> entryIndices) {
  final remove = entryIndices.toSet();
  if (remove.isEmpty) return doc;
  final spans =
      parseDocLines(doc)
          .where((l) => l.entryIndex != null && remove.contains(l.entryIndex))
          .toList()
        ..sort((a, b) => b.start.compareTo(a.start));
  var out = doc;
  for (final s in spans) {
    out = out.replaceRange(s.start, s.end, '');
  }
  return out;
}

/// 删除指定下标的节，其余内容逐字保留。
String removeDocSections(String doc, Iterable<int> indices) {
  final spans = parseDocSectionSpans(doc);
  final remove =
      indices.where((i) => i >= 0 && i < spans.length).toSet().toList()
        ..sort((a, b) => b.compareTo(a));
  var out = doc;
  for (final i in remove) {
    out = out.replaceRange(spans[i].start, spans[i].end, '');
  }
  return out;
}

String _fmtShort(DateTime t) {
  final l = t.toLocal();
  final time =
      '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
  if (AppLanguageState.isEnglish) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[l.month - 1]} ${l.day}, $time';
  }
  return '${l.month}月${l.day}日 $time';
}

String _fmtDate(DateTime t) {
  final l = t.toLocal();
  return '${l.year}-${l.month.toString().padLeft(2, '0')}-'
      '${l.day.toString().padLeft(2, '0')}';
}

class CharacterMemoryPage extends ConsumerStatefulWidget {
  final String characterId;
  final String characterName;

  const CharacterMemoryPage({
    super.key,
    required this.characterId,
    required this.characterName,
  });

  @override
  ConsumerState<CharacterMemoryPage> createState() =>
      _CharacterMemoryPageState();
}

class _CharacterMemoryPageState extends ConsumerState<CharacterMemoryPage> {
  final _boundaryKey = GlobalKey();
  var _tab = 0; // 0=近期记忆 1=长期记忆 2=TA眼中的你
  String _memoryDoc = '';
  String _userDoc = '';
  DateTime? _updatedAt;
  List<MemoryFact> _facts = const [];
  var _loaded = false;
  String? _error;

  // 多选删除状态（v2.4 M1）：按当前页签独立选择，切换页签时清空。
  var _selecting = false;
  final Set<String> _selectedFactIds = <String>{};
  final Set<int> _selectedDocEntries = <int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final repo = ref.read(characterRepositoryProvider);
      final memory = await repo.getMemory(widget.characterId);
      final facts = await repo.getMemoryFacts(widget.characterId);
      if (!mounted) return;
      setState(() {
        _memoryDoc = memory.summary;
        _userDoc = memory.userSummary;
        _updatedAt = memory.updatedAt;
        _facts = facts;
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '加载失败，请下拉重试';
        _loaded = true;
      });
      debugPrint('memory page load: $e');
    }
  }

  String get _currentDocTitle => switch (_tab) {
    1 => trArgs('{name}的长期记忆', {'name': widget.characterName}),
    2 => trArgs('{name}眼中的你', {'name': widget.characterName}),
    _ => trArgs('{name}的记忆', {'name': widget.characterName}),
  };

  String get _currentDoc => switch (_tab) {
    1 => _factsDoc,
    2 => _userDoc,
    _ => _memoryDoc,
  };

  List<DocLineSpan> get _currentLines => switch (_tab) {
    1 => const [],
    2 => parseDocLines(_userDoc),
    _ => parseDocLines(_memoryDoc),
  };

  List<int> get _currentEntryIndices => [
    for (final line in _currentLines)
      if (line.entryIndex != null) line.entryIndex!,
  ];

  bool get _hasSelectableContent =>
      _tab == 1 ? _facts.isNotEmpty : _currentEntryIndices.isNotEmpty;

  int get _selectedCount =>
      _tab == 1 ? _selectedFactIds.length : _selectedDocEntries.length;

  bool get _isAllSelected {
    if (_tab == 1) {
      return _facts.isNotEmpty && _selectedFactIds.length == _facts.length;
    }
    final entries = _currentEntryIndices;
    return entries.isNotEmpty && _selectedDocEntries.length == entries.length;
  }

  void _clearSelection() {
    _selectedFactIds.clear();
    _selectedDocEntries.clear();
  }

  void _exitSelection() {
    if (!_selecting) return;
    setState(() {
      _selecting = false;
      _clearSelection();
    });
  }

  void _enterSelection({String? factId, int? entryIndex}) {
    setState(() {
      _selecting = true;
      _clearSelection();
      if (_tab == 1 && factId != null) _selectedFactIds.add(factId);
      if (_tab != 1 && entryIndex != null) {
        _selectedDocEntries.add(entryIndex);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_isAllSelected) {
        _clearSelection();
      } else if (_tab == 1) {
        _selectedFactIds
          ..clear()
          ..addAll(_facts.map((f) => f.id));
      } else {
        _selectedDocEntries
          ..clear()
          ..addAll(_currentEntryIndices);
      }
    });
  }

  void _toggleFactSelection(MemoryFact fact) {
    setState(() {
      if (!_selectedFactIds.remove(fact.id)) {
        _selectedFactIds.add(fact.id);
      }
    });
  }

  void _toggleDocEntrySelection(int entryIndex) {
    setState(() {
      if (!_selectedDocEntries.remove(entryIndex)) {
        _selectedDocEntries.add(entryIndex);
      }
    });
  }

  void _onTabChanged(int tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _selecting = false;
      _clearSelection();
    });
  }

  String get _factsDoc =>
      _facts.map((f) => '${_fmtDate(f.occurredAt)} · ${f.fact}').join('\n');

  Future<void> _exportPng() async {
    if (_currentDoc.trim().isEmpty) return;
    final bytes = await capturePng(_boundaryKey);
    if (bytes == null) return;
    await sharePngBytes(bytes, '$_currentDocTitle.png');
  }

  Future<void> _exportDocx() async {
    if (_currentDoc.trim().isEmpty) return;
    final sections = _tab == 1
        ? <DocSection>[
            (
              heading: tr('长期记忆'),
              body: _facts
                  .map((f) => '${_fmtDate(f.occurredAt)} · ${f.fact}')
                  .join('\n'),
            ),
          ]
        : parseDocSections(_currentDoc);
    final dir = await getTemporaryDirectory();
    final file = p.join(dir.path, 'mem_${widget.characterId}_$_tab.docx');
    await writeSimpleDocx(
      File(file),
      title: _currentDocTitle,
      sections: [
        for (final s in sections) DocxSection(heading: s.heading, body: s.body),
      ],
    );
    await shareFilePath(file, '$_currentDocTitle.docx');
  }

  Future<void> _deleteFact(MemoryFact fact) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('删除这条长期记忆？'),
        content: Text(
          trArgs('{date} · {fact}\n\n删除后无法恢复。', {
            'date': _fmtDate(fact.occurredAt),
            'fact': fact.fact,
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const AppText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const AppText('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(characterRepositoryProvider).deleteMemoryFact(fact.id);
    await _load();
  }

  Future<void> _deleteSelected() async {
    final count = _selectedCount;
    if (count == 0) return;
    final isFacts = _tab == 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          isFacts
              ? trArgs('删除选中的 {n} 条长期记忆？', {'n': '$count'})
              : trArgs('删除选中的 {n} 条内容？', {'n': '$count'}),
        ),
        content: const AppText('删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const AppText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const AppText('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final repo = ref.read(characterRepositoryProvider);
    if (isFacts) {
      await repo.deleteMemoryFacts(
        widget.characterId,
        _selectedFactIds.toList(),
      );
    } else {
      final doc = _tab == 0 ? _memoryDoc : _userDoc;
      final next = removeDocEntries(doc, _selectedDocEntries);
      await repo.setMemoryDocs(
        widget.characterId,
        summary: _tab == 0 ? next : null,
        userSummary: _tab == 2 ? next : null,
      );
    }
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _clearSelection();
    });
    await _load();
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('清空全部记忆？'),
        content: const AppText('将清除角色记忆、长期记忆和「TA眼中的你」，删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const AppText('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const AppText('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(characterRepositoryProvider)
        .clearAllMemory(widget.characterId);
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _clearSelection();
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
            ? Text(trArgs('已选 {n} 项', {'n': '$_selectedCount'}))
            : const AppText('角色记忆'),
        actions: _selecting
            ? [
                TextButton(
                  onPressed: _hasSelectableContent ? _toggleSelectAll : null,
                  child: AppText(_isAllSelected ? '取消全选' : '全选'),
                ),
              ]
            : [
                IconButton(
                  tooltip: tr('刷新'),
                  icon: const Icon(Icons.refresh),
                  onPressed: _load,
                ),
                IconButton(
                  tooltip: tr('导出图片'),
                  icon: const Icon(Icons.image_outlined),
                  onPressed: _currentDoc.trim().isEmpty ? null : _exportPng,
                ),
                IconButton(
                  tooltip: tr('导出 Word'),
                  icon: const Icon(Icons.description_outlined),
                  onPressed: _currentDoc.trim().isEmpty ? null : _exportDocx,
                ),
                IconButton(
                  tooltip: tr('批量选择'),
                  icon: const Icon(Icons.checklist),
                  onPressed: _hasSelectableContent
                      ? () => _enterSelection()
                      : null,
                ),
              ],
      ),
      bottomNavigationBar: _selecting
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: _confirmClearAll,
                      child: const AppText('清空全部记忆'),
                    ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      onPressed: _selectedCount == 0 ? null : _deleteSelected,
                      child: Text(trArgs('删除 ({n})', {'n': '$_selectedCount'})),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: AppText('角色记忆')),
                        ButtonSegment(value: 1, label: AppText('长期记忆')),
                        ButtonSegment(value: 2, label: AppText('TA眼中的你')),
                      ],
                      selected: {_tab},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => _onTabChanged(s.first),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        tr(_error!),
                        style: TextStyle(fontSize: 12, color: scheme.error),
                      ),
                    )
                  else if (_tab == 0 && _updatedAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        trArgs('上次整理 {time}', {'time': _fmtShort(_updatedAt!)}),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurface.withValues(alpha: 0.45),
                        ),
                      ),
                    )
                  else if (_tab == 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _selecting
                            ? trArgs('共 {n} 条 · 点击勾选', {
                                'n': '${_facts.length}',
                              })
                            : trArgs('共 {n} 条 · 长按可删除', {
                                'n': '${_facts.length}',
                              }),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurface.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: _tab == 1 ? _buildFacts() : _memoryDocView(),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildFacts() {
    if (_facts.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(
            height: 360,
            child: _EmptyHint(isUserDoc: false, customText: '还没有长期记忆'),
          ),
        ],
      );
    }
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: RepaintBoundary(
        key: _boundaryKey,
        child: _FactsCard(
          title: _currentDocTitle,
          facts: _facts,
          selecting: _selecting,
          selectedIds: _selectedFactIds,
          onToggle: _toggleFactSelection,
          onLongPress: _deleteFact,
        ),
      ),
    );
  }

  Widget _memoryDocView() {
    final doc = _tab == 2 ? _userDoc : _memoryDoc;
    if (doc.trim().isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: _EmptyHint(
              isUserDoc: _tab == 2,
              customText: _tab == 2 ? '还没有对你的了解' : '还没有记忆',
            ),
          ),
        ],
      );
    }
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: RepaintBoundary(
        key: _boundaryKey,
        child: _DocCard(
          title: _currentDocTitle,
          lines: parseDocLines(doc),
          updatedAt: _tab == 0 ? _updatedAt : null,
          selecting: _selecting,
          selectedEntries: _selectedDocEntries,
          onToggle: _toggleDocEntrySelection,
          onLongPress: (i) => _enterSelection(entryIndex: i),
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final bool isUserDoc;
  final String? customText;

  const _EmptyHint({required this.isUserDoc, this.customText});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final what = isUserDoc ? tr('TA 对你的认识') : tr('跨会话的记忆');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isUserDoc ? Icons.person_outline : Icons.psychology_outlined,
              size: 48,
              color: scheme.onSurface.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 12),
            Text(
              tr(customText ?? (isUserDoc ? '还没有对你的了解' : '还没有记忆')),
              style: TextStyle(
                fontSize: 15,
                color: scheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              trArgs('和 TA 聊上几轮后，这里会自动整理出{what}', {'what': what}),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: scheme.onSurface.withValues(alpha: 0.4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 长期事实时间线（白底黑字，导出与展示共用）。
class _FactsCard extends StatelessWidget {
  final String title;
  final List<MemoryFact> facts;
  final bool selecting;
  final Set<String> selectedIds;
  final void Function(MemoryFact) onToggle;
  final Future<void> Function(MemoryFact) onLongPress;

  const _FactsCard({
    required this.title,
    required this.facts,
    required this.selecting,
    required this.selectedIds,
    required this.onToggle,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1730),
            ),
          ),
          const SizedBox(height: 4),
          AppText(
            '只保留事实与发生日期，细节会随时间淡忘',
            style: const TextStyle(fontSize: 11, color: Color(0xFF8A86A6)),
          ),
          const SizedBox(height: 12),
          for (final fact in facts)
            InkWell(
              onTap: selecting ? () => onToggle(fact) : null,
              onLongPress: selecting
                  ? () => onToggle(fact)
                  : () => onLongPress(fact),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (selecting)
                      Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: Checkbox(
                          value: selectedIds.contains(fact.id),
                          onChanged: (_) => onToggle(fact),
                        ),
                      ),
                    Container(
                      width: 78,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1EFFA),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _fmtDate(fact.occurredAt),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF6A5FA8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        fact.fact,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: Color(0xFF2A2640),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 展示/导出共用的文档卡片：白底黑字（分享出去更清晰）。
///
/// v2.4.1：按行渲染并在选择模式下为每个非空条目提供独立勾选框
/// （记忆文档通常没有小标题，整篇一段时此前只能选整块）。
class _DocCard extends StatelessWidget {
  final String title;
  final List<DocLineSpan> lines;
  final DateTime? updatedAt;
  final bool selecting;
  final Set<int> selectedEntries;
  final void Function(int) onToggle;
  final void Function(int) onLongPress;

  const _DocCard({
    required this.title,
    required this.lines,
    required this.updatedAt,
    required this.selecting,
    required this.selectedEntries,
    required this.onToggle,
    required this.onLongPress,
  });

  Widget _lineWidget(DocLineSpan line) {
    if (line.isHeading) {
      final heading = _headingOfLine(line.text) ?? line.text.trim();
      if (heading.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Text(
          heading,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF3D3670),
          ),
        ),
      );
    }
    if (line.text.trim().isEmpty) return const SizedBox(height: 8);
    final idx = line.entryIndex;
    if (idx == null) return const SizedBox.shrink();
    return InkWell(
      onTap: selecting ? () => onToggle(idx) : null,
      onLongPress: selecting ? () => onToggle(idx) : () => onLongPress(idx),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selecting)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Checkbox(
                  value: selectedEntries.contains(idx),
                  onChanged: (_) => onToggle(idx),
                ),
              ),
            Expanded(
              child: Text(
                line.text,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: Color(0xFF2A2640),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A1730),
            ),
          ),
          if (updatedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              trArgs('更新于 {date}', {'date': _fmtDate(updatedAt!)}),
              style: const TextStyle(fontSize: 11, color: Color(0xFF8A86A6)),
            ),
          ],
          const SizedBox(height: 12),
          for (final line in lines) _lineWidget(line),
        ],
      ),
    );
  }
}
