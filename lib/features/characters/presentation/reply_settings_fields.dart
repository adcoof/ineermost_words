/// 回复条数/长度选择控件（v2.4 M3）：设置页、角色编辑页、批量应用与聊天页共用。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';
import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/reply_settings.dart';

String replyPresetLabel(int preset) => switch (preset) {
  30 => tr('简短 30 字'),
  80 => tr('适中 80 字'),
  150 => tr('较长 150 字'),
  _ => '$preset 字',
};

/// 每轮回复条数步进器（1–8）。
class ReplySegmentsStepper extends StatelessWidget {
  final int value;
  final ValueChanged<int>? onChanged;

  const ReplySegmentsStepper({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canChange = onChanged != null;
    return Row(
      children: [
        Expanded(
          child: AppText(
            '每轮回复条数',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: tr('减少条数'),
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: canChange && value > kReplySegmentsMin
              ? () => onChanged!(clampReplySegments(value - 1))
              : null,
        ),
        SizedBox(
          width: 52,
          child: Text(
            '$value 条',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
        ),
        IconButton(
          tooltip: tr('增加条数'),
          icon: const Icon(Icons.add_circle_outline),
          onPressed: canChange && value < kReplySegmentsMax
              ? () => onChanged!(clampReplySegments(value + 1))
              : null,
        ),
      ],
    );
  }
}

/// 每条回复长度：预设 chips + 自定义字数输入（20–500）。
class ReplyCharsSelector extends StatefulWidget {
  final int value;
  final ValueChanged<int>? onChanged;

  const ReplyCharsSelector({super.key, required this.value, this.onChanged});

  @override
  State<ReplyCharsSelector> createState() => _ReplyCharsSelectorState();
}

class _ReplyCharsSelectorState extends State<ReplyCharsSelector> {
  late final TextEditingController _custom;

  @override
  void initState() {
    super.initState();
    _custom = TextEditingController(text: '${widget.value}');
  }

  @override
  void didUpdateWidget(covariant ReplyCharsSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value &&
        int.tryParse(_custom.text.trim()) != widget.value) {
      _custom.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _commit(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null) return;
    final clamped = clampReplyChars(parsed);
    if (clamped != parsed) _custom.text = '$clamped';
    widget.onChanged?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onChanged != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: AppText(
                '每条回复长度',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${widget.value} 字',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final preset in kReplyCharsPresets)
              ChoiceChip(
                label: Text(replyPresetLabel(preset)),
                selected: widget.value == preset,
                onSelected: enabled
                    ? (_) {
                        _custom.text = '$preset';
                        widget.onChanged!(preset);
                      }
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _custom,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: tr('自定义字数（20–500）'),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (raw) {
            final n = int.tryParse(raw.trim());
            if (n != null && n >= kReplyCharsMin && n <= kReplyCharsMax) {
              widget.onChanged?.call(n);
            }
          },
          onSubmitted: _commit,
        ),
      ],
    );
  }
}
