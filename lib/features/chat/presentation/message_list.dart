/// 消息列表：气泡流 + 微信式时间戳分隔（间隔>5分钟或首条时居中显示）。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/widgets/glass.dart';
import '../../characters/presentation/character_avatar.dart';
import '../../settings/domain/user_profile.dart';
import '../application/emotion_tag_parser.dart';
import '../data/chat_repository.dart';
import '../domain/models.dart';
import 'image_viewer_page.dart';

/// 相邻消息间隔超过该值才插入时间分隔（微信同款规则）。
const Duration kTimeSeparatorGap = Duration(minutes: 5);

/// 格式化消息时间（微信式）：今天 HH:mm；昨天 HH:mm；同年 M月d日 HH:mm；
/// 跨年 yyyy年M月d日 HH:mm。
String formatMessageTime(DateTime t, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(t.hour)}:${two(t.minute)}';
  final today = DateTime(ref.year, ref.month, ref.day);
  final day = DateTime(t.year, t.month, t.day);
  final diffDays = today.difference(day).inDays;
  if (diffDays == 0) return hm;
  if (diffDays == 1) return trArgs('昨天 {time}', {'time': hm});
  if (t.year == ref.year) {
    return trArgs('{month}月{day}日 {time}', {
      'month': '${t.month}',
      'day': '${t.day}',
      'time': hm,
    });
  }
  return trArgs('{year}年{month}月{day}日 {time}', {
    'year': '${t.year}',
    'month': '${t.month}',
    'day': '${t.day}',
    'time': hm,
  });
}

/// 逐条计算时间分隔文案；不需要分隔的位置为 null。
List<String?> timeSeparators(List<ChatMessage> messages, {DateTime? now}) {
  final labels = List<String?>.filled(messages.length, null);
  for (var i = 0; i < messages.length; i++) {
    final t = messages[i].createdAt;
    final show =
        i == 0 || t.difference(messages[i - 1].createdAt) > kTimeSeparatorGap;
    if (show) labels[i] = formatMessageTime(t, now: now);
  }
  return labels;
}

class MessageList extends ConsumerStatefulWidget {
  final String conversationId;
  final Future<void> Function(String messageId)? onBranch;

  /// 多选删除模式（v2.4 M2）：由聊天页统一持有选择状态。
  final bool selecting;
  final Set<String> selectedIds;
  final ValueChanged<String>? onToggleSelect;
  final ValueChanged<String>? onEnterSelection;

  /// 当前可选（非流式中）消息 id 列表变化回调，供聊天页「全选」使用。
  final ValueChanged<List<String>>? onSelectableMessagesChanged;

  const MessageList({
    super.key,
    required this.conversationId,
    this.onBranch,
    this.selecting = false,
    this.selectedIds = const {},
    this.onToggleSelect,
    this.onEnterSelection,
    this.onSelectableMessagesChanged,
  });

  @override
  ConsumerState<MessageList> createState() => _MessageListState();
}

class _MessageListState extends ConsumerState<MessageList> {
  /// 列表滚动控制器。
  final ScrollController _controller = ScrollController();

  /// 首次跳底是否已完成（一次性 jumpTo，无动画）。
  bool _initialDone = false;

  /// 上一帧消息数（检测列表增删）。
  int _lastCount = -1;

  /// 上一帧末条消息内容（检测流式增长）。
  String _lastContent = '';

  /// 会话主角色：旧消息没有 speakerCharacterId 时用它兜底头像。
  String? _primaryCharacterId;

  /// 是否群聊：只有群聊才在用户气泡上展示昵称。
  bool _isGroup = false;

  @override
  void initState() {
    super.initState();
    _loadPrimaryCharacter();
  }

  Future<void> _loadPrimaryCharacter() async {
    final repo = ref.read(chatRepositoryProvider);
    final conversation = await repo.getConversation(widget.conversationId);
    final participants = await repo.listParticipants(widget.conversationId);
    if (!mounted) return;
    setState(() {
      _primaryCharacterId = conversation?.characterId;
      _isGroup = participants.length > 1;
    });
  }

  @override
  void didUpdateWidget(covariant MessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      // 会话切换（widget 可能被复用）：重置跟踪状态，新会话重新跳底。
      _initialDone = false;
      _lastCount = -1;
      _lastContent = '';
      _loadPrimaryCharacter();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 布局前（上一帧坐标系）判断用户是否已在底部附近。
  ///
  /// 无坐标（列表尚未挂载）视作贴底：没有需要保留的浏览位置。
  bool get _nearBottom {
    if (!_controller.hasClients) return true;
    final position = _controller.position;
    return position.maxScrollExtent - position.pixels <= 120;
  }

  /// 比对消息指纹并在需要时安排滚到底部。
  ///
  /// 必须在本帧布局前调用：[nearBottom] 取自上一帧坐标，
  /// 保证「贴底跟随」与「用户翻历史不拉回」的判定基于更新前状态。
  void _maybeScheduleScroll(List<ChatMessage> messages) {
    final count = messages.length;
    final lastContent = messages.isEmpty ? '' : messages.last.content;
    // 「该滚」的变化：首帧数据 || 消息数变化 || 末条消息 content 变化。
    final changed =
        !_initialDone || count != _lastCount || lastContent != _lastContent;
    final nearBottom = _nearBottom;
    _lastCount = count;
    _lastContent = lastContent;

    if (!changed || messages.isEmpty) return;
    final isFirst = !_initialDone;
    // 用户翻历史中，绝不强行拉回。
    if (!isFirst && !nearBottom) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 防 stale：回调时再校验挂载与坐标。
      if (!mounted || !_controller.hasClients) return;
      final target = _controller.position.maxScrollExtent;
      if (isFirst) {
        // 首次有数据：一次性跳底，无动画，避免先闪顶部再跳。
        // 首帧 maxScrollExtent 基于已构建子项估算，气泡高矮不一时会偏小，
        // 跳完若 extent 仍增长要连续补跳直到收敛（见 _settleInitialJump）。
        _initialDone = true;
        if (_controller.offset != target) _controller.jumpTo(target);
        _settleInitialJump(0);
      } else if (_controller.offset != target) {
        // 贴底跟随：短动画；动画结束回调兜底补跳，见 [_followUpAfterAnimate]。
        _controller
            .animateTo(
              target,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
            )
            .then((_) => _followUpAfterAnimate(target));
      }
    });
  }

  /// 首次跳底后的收敛补跳。
  ///
  /// ListView.builder 首帧的 maxScrollExtent 是估算值（仅基于视口+缓存区
  /// 已构建的子项外推），消息气泡高矮差异大时会明显偏小，一次 jumpTo 落不到
  /// 真底。每帧跳后由下一帧的 post-frame 再比对，extent 稳定才收手；
  /// 文本气泡高度无异步加载，通常 1~2 帧内收敛。
  void _settleInitialJump(int round) {
    if (round >= 5) return; // 上限护栏，防极端布局反复跳
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      if (position.maxScrollExtent - position.pixels > 1.0) {
        _controller.jumpTo(position.maxScrollExtent);
        _settleInitialJump(round + 1);
      }
    });
  }

  /// animateTo 结束后的兜底跟随。
  ///
  /// 动画在途（200ms 窗口）内到达的更新会被 [_nearBottom] 判定丢弃：build 时
  /// 读到的像素仍在向旧 target 途中，距离 = 剩余动画距离 + 已布局增量，易超
  /// 阈值；动画按旧 target 结束后与新 max 仍可能有差距，若不补跳，后续每次
  /// 更新会继续被丢弃，列表永久卡在底部上方。
  /// 仅当像素停在旧 target（滚动未被用户接管）且确实没到底时才继续贴底；
  /// 用户拖走接管滚动时 animateTo 的 future 不会正常结束，天然不进本回调。
  void _followUpAfterAnimate(double target) {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    if ((position.pixels - target).abs() > 1.0) return; // 用户已接管滚动
    if (position.maxScrollExtent - position.pixels <= 1.0) return; // 已到底
    final next = position.maxScrollExtent;
    _controller
        .animateTo(
          next,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        )
        .then((_) => _followUpAfterAnimate(next));
  }

  Future<void> _showMessageActions(
    BuildContext context,
    ChatRepository repo,
    ChatMessage message,
  ) async {
    final text = stripTagMarkup(message.content);
    final hasText = text.trim().isNotEmpty;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasText)
                ListTile(
                  leading: const Icon(Icons.copy_outlined),
                  title: const AppText('复制文本'),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: AppText('已复制到剪贴板')),
                      );
                    }
                  },
                ),
              if (message.role == ChatRole.assistant &&
                  message.status == MessageStatus.done)
                ListTile(
                  leading: const Icon(Icons.refresh),
                  title: const AppText('重新生成'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final ok = await ref
                        .read(chatControllerProvider.notifier)
                        .regenerateMessage(message.id);
                    if (context.mounted && !ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: AppText('暂时无法重新生成')),
                      );
                    }
                  },
                ),
              if (message.role == ChatRole.assistant &&
                  message.status == MessageStatus.done)
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: const AppText('上一个候选'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final ok = await ref
                        .read(chatControllerProvider.notifier)
                        .switchVariant(message.id, -1);
                    if (context.mounted && !ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: AppText('没有更多候选回复')),
                      );
                    }
                  },
                ),
              if (message.role == ChatRole.assistant &&
                  message.status == MessageStatus.done)
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: const AppText('下一个候选'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    final ok = await ref
                        .read(chatControllerProvider.notifier)
                        .switchVariant(message.id, 1);
                    if (context.mounted && !ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: AppText('没有更多候选回复')),
                      );
                    }
                  },
                ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const AppText('编辑'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final controller = TextEditingController(
                    text: message.content,
                  );
                  final edited = await showDialog<String>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const AppText('编辑消息'),
                      content: TextField(
                        controller: controller,
                        autofocus: true,
                        maxLines: 6,
                        minLines: 2,
                        decoration: InputDecoration(hintText: tr('输入新的内容')),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const AppText('取消'),
                        ),
                        FilledButton(
                          onPressed: () =>
                              Navigator.pop(dialogContext, controller.text),
                          child: const AppText('保存'),
                        ),
                      ],
                    ),
                  );
                  controller.dispose();
                  if (edited != null &&
                      edited.trim().isNotEmpty &&
                      edited.trim() != message.content) {
                    await ref
                        .read(chatControllerProvider.notifier)
                        .editMessage(message.id, edited);
                  }
                },
              ),
              if (widget.onBranch != null)
                ListTile(
                  leading: const Icon(Icons.account_tree_outlined),
                  title: const AppText('从这里分支'),
                  subtitle: const AppText('复制这条及之前的消息到新会话'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await widget.onBranch!(message.id);
                  },
                ),
              if (!ref.read(chatControllerProvider).isStreaming &&
                  !widget.selecting)
                ListTile(
                  leading: const Icon(Icons.checklist),
                  title: const AppText('多选'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    widget.onEnterSelection?.call(message.id);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const AppText('删除这条消息'),
                textColor: Theme.of(context).colorScheme.error,
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const AppText('删除这条消息？'),
                      content: const AppText('删除后不可恢复；若删除用户消息，不会自动重发。'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const AppText('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const AppText('删除'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await repo.deleteMessage(message.id);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(chatRepositoryProvider);
    final characters = ref.watch(charactersStreamProvider).value ?? const [];
    final characterById = {for (final c in characters) c.id: c};
    final userProfile =
        ref.watch(userProfileProvider).value ?? UserProfile.empty;
    return StreamBuilder<List<ChatMessage>>(
      stream: repo.watchMessages(widget.conversationId),
      builder: (context, snapshot) {
        final messages = snapshot.data ?? const [];
        if (messages.isEmpty) {
          // 空列表不挂 controller；仍记录指纹，数据到达后能正确跳底。
          _maybeScheduleScroll(messages);
          return const Center(child: AppText('输入第一条消息开始对话'));
        }
        _maybeScheduleScroll(messages);
        widget.onSelectableMessagesChanged?.call([
          for (final m in messages)
            if (m.status != MessageStatus.streaming) m.id,
        ]);
        final separators = timeSeparators(messages);
        return ListView.builder(
          controller: _controller,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final m = messages[index];
            final speakerId =
                m.speakerCharacterId ??
                (m.role == ChatRole.assistant ? _primaryCharacterId : null);
            final speaker = speakerId == null ? null : characterById[speakerId];
            final isStreaming = m.status == MessageStatus.streaming;
            final canSelect = m.status != MessageStatus.streaming;
            final bubble = _MessageBubble(
              message: m,
              isStreaming: isStreaming,
              selecting: widget.selecting,
              selected: widget.selectedIds.contains(m.id),
              speakerName: speaker?.name,
              avatarPath: speaker?.avatarPath,
              avatarKey: speakerId,
              userAvatarPath: userProfile.avatarPath,
              userName: userProfile.displayName,
              showUserLabel: _isGroup,
              onTap: widget.selecting && canSelect
                  ? () => widget.onToggleSelect?.call(m.id)
                  : null,
              onLongPress: widget.selecting
                  ? (canSelect ? () => widget.onToggleSelect?.call(m.id) : null)
                  : (isStreaming
                        ? null
                        : () => _showMessageActions(context, repo, m)),
            );
            final label = separators[index];
            if (label == null) return bubble;
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.only(top: index == 0 ? 4 : 12, bottom: 6),
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                ),
                bubble,
              ],
            );
          },
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isStreaming;
  final bool selecting;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? speakerName;
  final String? avatarPath;
  final String? avatarKey;
  final String? userAvatarPath;
  final String? userName;
  final bool showUserLabel;

  const _MessageBubble({
    required this.message,
    required this.isStreaming,
    this.selecting = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.speakerName,
    this.avatarPath,
    this.avatarKey,
    this.userAvatarPath,
    this.userName,
    this.showUserLabel = false,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == ChatRole.user;
    final scheme = Theme.of(context).colorScheme;
    final bg = isUser
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest;
    final fg = isUser ? scheme.onPrimaryContainer : scheme.onSurface;
    // 展示前再兜一层标签清洗（v8.1）：旧版本已落库的脏文本
    // （漏网的 <action:x> 变体）不该继续出现在气泡里。
    final text = stripTagMarkup(message.content);

    // 历史遗留的空泡防御：无正文、无图、又不在流式中，整条不渲染。
    if (text.isEmpty && message.imageFilePaths.isEmpty && !isStreaming) {
      return const SizedBox.shrink();
    }

    final userAvatar = userAvatarPath;
    final hasUserAvatar =
        userAvatar != null &&
        userAvatar.isNotEmpty &&
        File(userAvatar).existsSync();
    final avatar = isUser
        ? CircleAvatar(
            key: const ValueKey('chat-avatar-user'),
            radius: 14,
            backgroundColor: scheme.primaryContainer,
            backgroundImage: hasUserAvatar ? FileImage(File(userAvatar)) : null,
            child: hasUserAvatar
                ? null
                : Icon(
                    Icons.person_outline,
                    size: 16,
                    color: scheme.onPrimaryContainer,
                  ),
          )
        : CharacterAvatar(
            key: ValueKey('chat-avatar-${avatarKey ?? 'assistant'}'),
            avatarPath: avatarPath,
            radius: 14,
          );

    // 群聊里用户也显示昵称，和角色名一样标在气泡上方；私聊不重复。
    final speakerLabel = isUser
        ? (showUserLabel ? userName?.trim() : null)
        : speakerName?.trim();

    return GestureDetector(
      onTap: selecting ? onTap : null,
      onLongPress: onLongPress,
      behavior: selecting
          ? HitTestBehavior.opaque
          : HitTestBehavior.deferToChild,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: isUser
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selecting)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Checkbox(
                  value: selected,
                  onChanged: onTap == null ? null : (_) => onTap!(),
                ),
              ),
            if (!isUser) ...[avatar, const SizedBox(width: 6)],
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.72,
                ),
                // 液态玻璃气泡（v8）：半透明 + 渐变描边，滚动列表绝不逐个模糊。
                decoration: glassBubbleDecoration(base: bg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (speakerLabel != null && speakerLabel.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          speakerLabel,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.65),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (message.imageFilePaths.isNotEmpty) ...[
                      _ImageGrid(
                        paths: message.imageFilePaths,
                        enableTap: !selecting,
                      ),
                      if (text.isNotEmpty || isStreaming)
                        const SizedBox(height: 6),
                    ],
                    if (text.isEmpty && isStreaming)
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: fg,
                        ),
                      )
                    else if (text.isNotEmpty)
                      Text(
                        text,
                        style: TextStyle(color: fg, fontSize: 15, height: 1.4),
                      ),
                    if (message.status == MessageStatus.error)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: AppText(
                          '生成失败',
                          style: TextStyle(
                            color: scheme.error,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    if (isStreaming && text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: AppText(
                          '生成中…',
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.6),
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (isUser) ...[const SizedBox(width: 6), avatar],
          ],
        ),
      ),
    );
  }
}

/// 消息附图缩略图网格；点开全屏查看器。
class _ImageGrid extends StatelessWidget {
  final List<String> paths;
  final bool enableTap;

  const _ImageGrid({required this.paths, this.enableTap = true});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var i = 0; i < paths.length; i++)
          GestureDetector(
            onTap: !enableTap
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          ImageViewerPage(paths: paths, initialIndex: i),
                    ),
                  ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              // 文件缺失/损坏不崩，显示占位。
              child: Image.file(
                File(paths[i]),
                width: 84,
                height: 84,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  width: 84,
                  height: 84,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.broken_image_outlined, size: 28),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
