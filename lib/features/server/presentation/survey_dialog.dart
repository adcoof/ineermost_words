/// 服务器问卷弹窗：支持单选 / 多选 / 文本 / 评分，提交成功后同一用户不再弹出。
library;

import 'package:flutter/material.dart';

import '../../../core/server/server_client.dart';
import '../../../features/settings/data/app_settings_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/app_text.dart';

class SurveyDialog extends StatefulWidget {
  final ServerClient client;
  final AppSettingsRepository repo;
  final Map<String, dynamic> survey;
  final String? token;
  final String? installId;

  const SurveyDialog({
    super.key,
    required this.client,
    required this.repo,
    required this.survey,
    this.token,
    this.installId,
  });

  @override
  State<SurveyDialog> createState() => _SurveyDialogState();
}

class _SurveyDialogState extends State<SurveyDialog> {
  final Map<String, String?> _single = {};
  final Map<String, Set<String>> _multi = {};
  final Map<String, int?> _rating = {};
  final Map<String, TextEditingController> _text = {};
  bool _submitting = false;
  String? _error;

  List<Map<String, dynamic>> get _questions {
    final raw = widget.survey['questions'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    for (final q in _questions) {
      final id = '${q['id']}';
      if (q['type'] == 'text') {
        _text[id] = TextEditingController();
      } else if (q['type'] == 'multi') {
        _multi[id] = <String>{};
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? _collectAnswers() {
    final l10n = AppLocalizations.of(context);
    final answers = <String, dynamic>{};
    for (final q in _questions) {
      final id = '${q['id']}';
      final title = '${q['title'] ?? ''}';
      final type = '${q['type']}';
      final required = q['required'] == true;
      dynamic value;
      if (type == 'single') {
        value = _single[id];
      } else if (type == 'multi') {
        final set = _multi[id] ?? <String>{};
        if (set.isNotEmpty) value = set.toList();
      } else if (type == 'rating') {
        value = _rating[id];
      } else if (type == 'text') {
        final text = _text[id]?.text.trim() ?? '';
        if (text.isNotEmpty) value = text;
      }
      if (value == null) {
        if (required) {
          setState(
            () => _error = l10n.trArgs('请完成必答题：{title}', {'title': title}),
          );
          return null;
        }
        continue;
      }
      answers[id] = value;
    }
    return answers;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _error = null);
    final answers = _collectAnswers();
    if (answers == null) return;
    final surveyId = widget.survey['id'];
    if (surveyId is! int) {
      setState(
        () => _error = AppLocalizations.of(context).tr('问卷数据异常'),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.client.submitSurvey(
        surveyId: surveyId,
        answers: answers,
        token: widget.token,
        installId: widget.installId,
      );
      await widget.repo.markSurveyDoneLocally(surveyId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: AppText('问卷已提交，感谢你的反馈')),
      );
      Navigator.of(context).pop(true);
    } on ServerApiException catch (e) {
      if (e.status == 409) {
        // 服务端已记录提交：视为完成，同样不再弹出
        await widget.repo.markSurveyDoneLocally(surveyId);
        if (!mounted) return;
        Navigator.of(context).pop(true);
        return;
      }
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = AppLocalizations.of(context).tr('提交失败，请稍后重试');
        });
      }
    }
  }

  Widget _buildQuestion(int index, Map<String, dynamic> q) {
    final scheme = Theme.of(context).colorScheme;
    final id = '${q['id']}';
    final type = '${q['type']}';
    final title = '${q['title'] ?? ''}';
    final required = q['required'] == true;
    Widget body;
    if (type == 'single') {
      final options = (q['options'] as List? ?? const [])
          .map((e) => '$e')
          .toList();
      body = RadioGroup<String>(
        groupValue: _single[id],
        onChanged: (v) => setState(() => _single[id] = v),
        child: Column(
          children: [
            for (final o in options)
              RadioListTile<String>(
                value: o,
                title: Text(o),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
          ],
        ),
      );
    } else if (type == 'multi') {
      final options = (q['options'] as List? ?? const [])
          .map((e) => '$e')
          .toList();
      final selected = _multi.putIfAbsent(id, () => <String>{});
      body = Column(
        children: [
          for (final o in options)
            CheckboxListTile(
              value: selected.contains(o),
              onChanged: (v) => setState(() {
                if (v == true) {
                  selected.add(o);
                } else {
                  selected.remove(o);
                }
              }),
              title: Text(o),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
            ),
        ],
      );
    } else if (type == 'rating') {
      final lo = q['min'] is int ? q['min'] as int : 1;
      final hi = q['max'] is int ? q['max'] as int : 5;
      body = Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var v = lo; v <= hi; v++)
            ChoiceChip(
              label: Text('$v'),
              selected: _rating[id] == v,
              onSelected: (_) => setState(() => _rating[id] = v),
            ),
        ],
      );
    } else {
      final maxLength = q['max_length'] is int ? q['max_length'] as int : 500;
      body = TextField(
        controller: _text.putIfAbsent(id, TextEditingController.new),
        maxLength: maxLength,
        maxLines: 3,
        decoration: InputDecoration(
          hintText: AppLocalizations.of(context).tr('请输入你的回答'),
          border: const OutlineInputBorder(),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${index + 1}. $title${required ? ' *' : ''}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          DefaultTextStyle.merge(
            style: TextStyle(color: scheme.onSurface),
            child: body,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final description = '${widget.survey['description'] ?? ''}';
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.assignment_outlined, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${widget.survey['title'] ?? '用户问卷'}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (description.trim().isNotEmpty) ...[
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              for (var i = 0; i < _questions.length; i++)
                _buildQuestion(i, _questions[i]),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _error!,
                    style: TextStyle(color: scheme.error, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const AppText('稍后再说'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: AppText(_submitting ? '提交中…' : '提交问卷'),
        ),
      ],
    );
  }
}
