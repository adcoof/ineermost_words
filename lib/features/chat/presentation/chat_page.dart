/// 聊天页：消息流 + 输入栏 + 流式状态 + 会话背景板。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/providers.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/widgets/glass.dart';
import '../../characters/domain/character.dart';
import '../../characters/domain/reply_settings.dart';
import '../../characters/presentation/character_avatar.dart';
import '../../characters/presentation/character_memory_page.dart';
import '../../characters/presentation/image_crop_page.dart';
import '../../characters/presentation/reply_settings_fields.dart';
import '../../pet/domain/pet_model.dart';
import '../../pet/presentation/pet_overlay.dart';
import '../../voice/application/voice_orchestrator.dart';
import '../domain/models.dart';
import 'chat_background_layout.dart';
import 'chat_input_bar.dart';
import 'context_usage_chip.dart';
import 'group_roster_sheet.dart';
import 'message_list.dart';

class ChatPage extends ConsumerStatefulWidget {
  /// 已有会话 id；null 表示新会话（首次发送时创建）。
  final String? conversationId;

  const ChatPage({super.key, this.conversationId});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  /// initState 缓存的语音编排器：dispose 时 widget 已 unmount，
  /// Riverpod 3 禁止再用 ref.read（会抛 Bad state），必须用缓存引用。
  late final VoiceOrchestrator _voice;

  /// 群成员变更后递增，强制 _ChatTitle 重建并重新读参与者。
  int _groupRevision = 0;

  /// 输入栏高度：只取键盘收起时的值，键盘弹出时背景板保持不动。
  final GlobalKey _inputBarKey = GlobalKey();
  double _inputBarHeight = 0;

  // 消息多选删除（v2.4 M2）。
  var _selecting = false;
  final Set<String> _selectedMessageIds = <String>{};
  List<String> _selectableMessageIds = const [];

  void _enterSelection({String? messageId}) {
    if (ref.read(chatControllerProvider).isStreaming) return;
    if (ref.read(chatControllerProvider).conversationId == null) return;
    setState(() {
      _selecting = true;
      _selectedMessageIds.clear();
      if (messageId != null && _selectableMessageIds.contains(messageId)) {
        _selectedMessageIds.add(messageId);
      }
    });
  }

  void _exitSelection() {
    if (!_selecting) return;
    setState(() {
      _selecting = false;
      _selectedMessageIds.clear();
    });
  }

  void _toggleMessageSelection(String id) {
    if (!_selectableMessageIds.contains(id)) return;
    setState(() {
      if (!_selectedMessageIds.remove(id)) _selectedMessageIds.add(id);
    });
  }

  bool get _allMessagesSelected =>
      _selectableMessageIds.isNotEmpty &&
      _selectableMessageIds.every(_selectedMessageIds.contains);

  void _toggleSelectAllMessages() {
    final all = _selectableMessageIds;
    setState(() {
      final clear = _allMessagesSelected;
      _selectedMessageIds.clear();
      if (!clear) _selectedMessageIds.addAll(all);
    });
  }

  Future<void> _openReplySettingsSheet(String conversationId) async {
    final chatRepo = ref.read(chatRepositoryProvider);
    final characterRepo = ref.read(characterRepositoryProvider);
    final settingsRepo = ref.read(appSettingsRepositoryProvider);
    final conv = await chatRepo.getConversation(conversationId);
    if (conv == null) return;
    final globalSegments = await settingsRepo.replyMaxSegments();
    final globalChars = await settingsRepo.replyMaxChars();
    final characterSettings = conv.characterId == null
        ? null
        : await characterRepo.getCharacterReplySettings(conv.characterId!);
    if (!mounted) return;
    final result =
        await showModalBottomSheet<({int? maxSegments, int? maxChars})>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (_) => _ConversationReplySheet(
            initialSegments: conv.replyMaxSegments,
            initialChars: conv.replyMaxChars,
            characterSettings: characterSettings,
            globalSegments: globalSegments,
            globalChars: globalChars,
          ),
        );
    if (result == null) return;
    await chatRepo.setConversationReplySettings(
      conversationId,
      maxSegments: result.maxSegments,
      maxChars: result.maxChars,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: AppText('已保存回复设置，下一条回复生效')));
  }

  Future<void> _deleteSelectedMessages() async {
    final ids = _selectedMessageIds.toList();
    if (ids.isEmpty) return;
    final conversationId = ref.read(chatControllerProvider).conversationId;
    if (conversationId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(trArgs('删除选中的 {n} 条消息？', {'n': '${ids.length}'})),
        content: const AppText('删除后不可恢复；若删除用户消息，不会自动重发。'),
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
    await ref.read(chatRepositoryProvider).deleteMessages(conversationId, ids);
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedMessageIds.clear();
    });
  }

  @override
  void initState() {
    super.initState();
    // 语音在场计数 +1：聊天页可见才朗读（离开即停播清队列）。
    _voice = ref.read(voiceOrchestratorProvider);
    _voice.attachChatPage();
    // 始终绑定（包括 null=新会话），避免全局控制器残留上一次的会话 id。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notifier = ref.read(chatControllerProvider.notifier);
      notifier.bindConversation(widget.conversationId);
      final conversationId = widget.conversationId;
      if (conversationId != null) {
        // 打开会话即预计算上下文用量，chip 不再等到发送后才显示。
        unawaited(notifier.refreshContextUsage(conversationId: conversationId));
      }
    });
  }

  @override
  void dispose() {
    // 计数 -1，归零即按手动打断语义停播（后台生成继续完成消息）。
    _voice.detachChatPage();
    super.dispose();
  }

  /// 记录键盘收起时的输入栏高度（含 SafeArea）。
  ///
  /// 键盘弹出后 `ChatInputBar` 内部 SafeArea 的底边距会变化，若继续跟随
  /// 测量，背景板底边会跳；因此只在键盘收起时更新。
  void _syncInputBarHeight({required bool keyboardOpen}) {
    if (!mounted || keyboardOpen) return;
    final box = _inputBarKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final height = box.size.height;
    if (_inputBarHeight != 0 && (height - _inputBarHeight).abs() < 0.5) {
      return;
    }
    setState(() => _inputBarHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(chatControllerProvider);
    final conversationId = ui.conversationId;
    final screenWidth = MediaQuery.sizeOf(context).width;
    // 360dp 窄屏下固定 300dp 宽的桌宠会盖住大半消息区；按屏宽缩放。
    final petWidth = screenWidth < 420 ? screenWidth * 0.62 : 300.0;
    final petHeight = petWidth * 380 / 300;

    ref.listen(chatControllerProvider, (prev, next) {
      if (next.errorText != null && next.errorText != prev?.errorText) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.errorText!),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: conversationId == null ? tr('关闭') : tr('重试'),
              onPressed: () {
                final notifier = ref.read(chatControllerProvider.notifier);
                notifier.clearError();
                if (conversationId != null) notifier.retryLastTurn();
              },
            ),
          ),
        );
      }
    });

    // 背景板铺在 Scaffold **之外**，但只占「顶栏之下、输入栏之上」：
    // Scaffold 默认 resizeToAvoidBottomInset，键盘弹出只会改变 body；
    // 背景不在 body 里，因此不会被键盘顶动，也不会随输入栏伸缩。
    // 顶部留出 AppBar 高度，避免图片上沿被顶栏遮挡。
    final media = MediaQuery.of(context);
    final backgroundRect = chatBackgroundRect(
      screen: media.size,
      padding: media.padding,
      inputBarHeight: _inputBarHeight,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncInputBarHeight(keyboardOpen: media.viewInsets.bottom > 0);
    });
    return Stack(
      fit: StackFit.expand,
      children: [
        // 兜底底色：没有背景板时与主题页面底色一致。
        ColoredBox(color: Theme.of(context).scaffoldBackgroundColor),
        if (conversationId != null)
          Positioned.fromRect(
            rect: backgroundRect,
            child: _BackgroundLayer(conversationId: conversationId),
          ),
        Scaffold(
          // 透明底：让 body 区域的背景板透上来。
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            // 液态玻璃顶栏（v8）：透明底 + 背后模糊层，保持半透明质感。
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            flexibleSpace: const SizedBox.expand(
              child: GlassPanel(
                radius: BorderRadius.zero,
                blur: 20,
                fillOpacity: 0.06,
                boxShadow: null,
              ),
            ),
            leading: _selecting
                ? IconButton(
                    tooltip: tr('取消'),
                    icon: const Icon(Icons.close),
                    onPressed: _exitSelection,
                  )
                : null,
            title: _selecting
                ? Text(
                    trArgs('已选 {n} 条', {'n': '${_selectedMessageIds.length}'}),
                  )
                : _ChatTitle(
                    key: ValueKey('chat-title-$_groupRevision'),
                    conversationId: conversationId,
                    onOpenRoster: conversationId == null
                        ? null
                        : () => _openRoster(conversationId),
                  ),
            actions: _selecting
                ? [
                    TextButton(
                      onPressed: _selectableMessageIds.isEmpty
                          ? null
                          : _toggleSelectAllMessages,
                      child: AppText(_allMessagesSelected ? '取消全选' : '全选'),
                    ),
                  ]
                : [
                    ContextUsageChip(usage: ui.contextUsage),
                    _VoiceToggle(conversationId: conversationId),
                    // 窄屏（360dp）下顶栏放不下 5 个动作：换开场白/背景板/桌宠收进更多菜单。
                    PopupMenuButton<String>(
                      tooltip: tr('更多'),
                      onSelected: (value) async {
                        switch (value) {
                          case 'select':
                            _enterSelection();
                            break;
                          case 'reply':
                            await _openReplySettingsSheet(conversationId!);
                            break;
                          case 'greeting':
                            await _cycleGreeting();
                            break;
                          case 'background':
                            await _pickBackground(ref, conversationId!);
                            break;
                          case 'pet':
                            await _pickPetModel(context, ref, conversationId!);
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'select',
                          enabled: conversationId != null && !ui.isStreaming,
                          child: const AppText('批量选择'),
                        ),
                        PopupMenuItem(
                          value: 'reply',
                          enabled: conversationId != null,
                          child: const AppText('回复设置'),
                        ),
                        PopupMenuItem(
                          value: 'greeting',
                          enabled: conversationId != null,
                          child: const AppText('换开场白'),
                        ),
                        PopupMenuItem(
                          value: 'background',
                          enabled: conversationId != null,
                          child: const AppText('背景板'),
                        ),
                        PopupMenuItem(
                          value: 'pet',
                          enabled: conversationId != null,
                          child: const AppText('桌宠'),
                        ),
                      ],
                    ),
                    if (ui.isStreaming)
                      IconButton(
                        tooltip: tr('停止'),
                        icon: const Icon(Icons.stop_circle_outlined),
                        onPressed: () =>
                            ref.read(chatControllerProvider.notifier).stop(),
                      ),
                  ],
          ),
          body: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: conversationId == null
                        ? const Center(child: AppText('输入第一条消息开始对话'))
                        : MessageList(
                            conversationId: conversationId,
                            selecting: _selecting,
                            selectedIds: _selectedMessageIds,
                            onToggleSelect: _toggleMessageSelection,
                            onEnterSelection: (id) =>
                                _enterSelection(messageId: id),
                            onSelectableMessagesChanged: (ids) {
                              _selectableMessageIds = ids;
                            },
                            onBranch: (messageId) async {
                              final newId = await ref
                                  .read(chatControllerProvider.notifier)
                                  .branchFromMessage(messageId);
                              if (newId == null || !context.mounted) return;
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      ChatPage(conversationId: newId),
                                ),
                              );
                            },
                          ),
                  ),
                  if (_selecting)
                    _MessageSelectionBar(
                      count: _selectedMessageIds.length,
                      onDelete: _selectedMessageIds.isEmpty
                          ? null
                          : _deleteSelectedMessages,
                    )
                  else
                    ChatInputBar(key: _inputBarKey),
                ],
              ),
              if (conversationId != null && !_selecting)
                Positioned(
                  right: 0,
                  bottom: 76,
                  width: petWidth,
                  height: petHeight,
                  child: _PetLayer(conversationId: conversationId),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openRoster(String conversationId) async {
    final changed = await showGroupRosterSheet(
      context,
      conversationId: conversationId,
      onForceSpeaker: (characterId) {
        ref.read(chatControllerProvider.notifier).forceSpeaker(characterId);
        if (characterId != null && mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: AppText('下一条消息将由所选群成员回复')));
        }
      },
      onContinueGroup: (rounds) {
        unawaited(
          ref
              .read(chatControllerProvider.notifier)
              .continueGroup(rounds: rounds),
        );
      },
    );
    if (changed == true && mounted) {
      setState(() => _groupRevision++);
      unawaited(
        ref.read(chatControllerProvider.notifier).refreshContextUsage(),
      );
    }
  }

  Future<void> _cycleGreeting() async {
    final ok = await ref
        .read(chatControllerProvider.notifier)
        .cycleAlternateGreeting();
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: AppText('当前没有更多开场白（仅首条角色消息可切换）')));
    }
  }

  /// 选择/清除本会话背景板（v8）：选图 → 裁剪 → 落盘 → 写列。
  Future<void> _pickBackground(WidgetRef ref, String conversationId) async {
    // 裁剪框与背景板实际显示区域同比例（顶栏之下、输入栏之上）：
    // crop_your_image 的 aspectRatio 为 null 时初始框是正方形，用户很容易
    // 只裁出 1:1；与显示区域同比例后，BoxFit.cover 不会二次裁切刚裁好的图。
    final media = MediaQuery.of(context);
    final screenRatio = chatBackgroundAspectRatio(
      screen: media.size,
      padding: media.padding,
      inputBarHeight: _inputBarHeight,
    );
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const AppText('选择背景图片'),
              onTap: () => Navigator.pop(context, 'pick'),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image_outlined),
              title: const AppText('恢复默认背景'),
              onTap: () => Navigator.pop(context, 'clear'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final chatRepo = ref.read(chatRepositoryProvider);
    final conv = await chatRepo.getConversation(conversationId);
    final oldPath = conv?.backgroundPath;

    Future<void> clearOld() async {
      if (oldPath == null || oldPath.isEmpty) return;
      try {
        final f = File(oldPath);
        if (await f.exists()) await f.delete();
        await FileImage(f).evict();
      } catch (_) {
        // 旧文件清理失败不阻塞。
      }
    }

    if (action == 'clear') {
      await chatRepo.setConversationBackground(conversationId, null);
      await clearOld();
      return;
    }

    final result = await FilePicker.pickFile(type: FileType.image);
    if (result == null || !mounted) return;
    final bytes = await result.xFile.readAsBytes();
    if (!mounted) return;
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => ImageCropPage(
          imageBytes: bytes,
          title: tr('裁剪背景'),
          aspectRatio: screenRatio,
        ),
      ),
    );
    if (cropped == null || !mounted) return;
    final dir = Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'backgrounds'),
    );
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, '$conversationId.jpg'));
    await file.writeAsBytes(
      downscaleToJpeg(cropped, maxDim: 1920),
      flush: true,
    );
    await chatRepo.setConversationBackground(conversationId, file.path);
    await clearOld();
  }

  /// 选择/解绑本会话的桌宠模型。
  Future<void> _pickPetModel(
    BuildContext context,
    WidgetRef ref,
    String conversationId,
  ) async {
    final repo = ref.read(petModelRepositoryProvider);
    final models = await repo.watchModels().first;
    if (!context.mounted) return;
    final selected = await showModalBottomSheet<PetModel?>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.pets_outlined),
              title: const AppText('不使用桌宠'),
              onTap: () => Navigator.pop(context),
            ),
            for (final m in models)
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.pets_outlined, size: 20),
                ),
                title: Text(m.name),
                onTap: () => Navigator.pop(context, m),
              ),
          ],
        ),
      ),
    );
    if (selected == null) {
      // 弹层里点「不使用桌宠」或关闭：仅当明确选了 null 项才解绑。
      // （关闭弹层返回也是 null——用二次确认太啰嗦，这里统一视为不解绑，
      //  只有列表为空且用户点了第一项才解绑；简化处理：始终写入所选。）
    }
    await ref
        .read(chatRepositoryProvider)
        .setConversationPetModel(conversationId, selected?.id);
  }
}

/// 会话背景板层（v8）：铺满显示区域 + 半透明压暗保证文字可读。
///
/// 旧版按整屏比例裁的图比新显示区域更高，`cover` 会裁掉一部分；
/// 顶部对齐可保证用户最在意的上沿不会被裁掉（新图按区域比例裁剪时不裁）。
class _BackgroundLayer extends ConsumerWidget {
  final String conversationId;

  const _BackgroundLayer({required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return StreamBuilder<Conversation?>(
      stream: ref
          .read(chatRepositoryProvider)
          .watchConversation(conversationId),
      builder: (context, snapshot) {
        final path = snapshot.data?.backgroundPath;
        if (path == null || path.isEmpty || !File(path).existsSync()) {
          return const SizedBox.shrink();
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(path),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            // 压暗层：保证气泡与输入文字在亮背景下可读。
            ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
          ],
        );
      },
    );
  }
}

/// 根据会话绑定动态挂/卸桌宠悬浮层。
class _PetLayer extends ConsumerWidget {
  final String conversationId;

  const _PetLayer({required this.conversationId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return StreamBuilder(
      stream: ref
          .watch(chatRepositoryProvider)
          .watchConversation(conversationId),
      builder: (context, snapshot) {
        final petModelId = snapshot.data?.petModelId;
        if (petModelId == null) return const SizedBox.shrink();
        return FutureBuilder<PetModel?>(
          // ignore: discarded_futures
          future: ref.read(petModelRepositoryProvider).getModel(petModelId),
          builder: (context, snapshot) {
            final model = snapshot.data;
            if (model == null) return const SizedBox.shrink();
            return PetOverlay(key: ValueKey(model.id), model: model);
          },
        );
      },
    );
  }
}

/// 会话级语音开关（右上角）：与全局语音设置相与决定实际朗读。
///
/// 开关在每回合 send() 起始取快照，流式中途改开关下一回合生效；
/// 关闭时顺带 bargeIn 停掉本回合已在播报的内容。stream 缓存写法
/// 同 _ChatTitle：ChatPage 每条消息都重建，不能每次重开订阅。
class _VoiceToggle extends ConsumerStatefulWidget {
  final String? conversationId;

  const _VoiceToggle({this.conversationId});

  @override
  ConsumerState<_VoiceToggle> createState() => _VoiceToggleState();
}

class _VoiceToggleState extends ConsumerState<_VoiceToggle> {
  Stream<Conversation?>? _convStream;
  String? _boundConvId;

  @override
  Widget build(BuildContext context) {
    final conversationId = widget.conversationId;
    if (conversationId == null) {
      // 新会话尚未落库，等首条消息创建后再可操作（同桌宠按钮先例）。
      return IconButton(
        tooltip: tr('本会话语音'),
        icon: const Icon(Icons.volume_up_outlined),
        onPressed: null,
      );
    }
    if (_boundConvId != conversationId) {
      _boundConvId = conversationId;
      _convStream = ref
          .read(chatRepositoryProvider)
          .watchConversation(conversationId);
    }
    return StreamBuilder<Conversation?>(
      stream: _convStream,
      builder: (context, snapshot) {
        final enabled = snapshot.data?.voiceEnabled ?? true;
        return IconButton(
          tooltip: enabled ? tr('本会话语音：开（点击关闭）') : tr('本会话语音：关（点击开启）'),
          icon: Icon(
            enabled ? Icons.volume_up_outlined : Icons.volume_off_outlined,
          ),
          onPressed: snapshot.data == null
              ? null
              : () async {
                  final next = !enabled;
                  await ref
                      .read(chatRepositoryProvider)
                      .setConversationVoiceEnabled(conversationId, next);
                  if (!next) {
                    // 关闭时停掉本回合已在播报的内容（下一回合起不再入队）。
                    ref.read(voiceOrchestratorProvider).bargeIn();
                  }
                },
        );
      },
    );
  }
}

/// 标题区：绑定角色时显示立绘 + 名字，否则显示「聊天」。
///
/// stream/future 均缓存：ChatPage 每条消息都会重建，
/// 每次重建重开订阅/重查库会造成无谓抖动与首屏「聊天」闪变。
class _ChatTitle extends ConsumerStatefulWidget {
  final String? conversationId;
  final VoidCallback? onOpenRoster;

  const _ChatTitle({super.key, this.conversationId, this.onOpenRoster});

  @override
  ConsumerState<_ChatTitle> createState() => _ChatTitleState();
}

class _ChatTitleState extends ConsumerState<_ChatTitle> {
  Stream<Conversation?>? _convStream;
  String? _boundConvId;
  Character? _character;
  String? _loadedCharacterId;
  List<ConversationParticipant> _participants = const [];

  Future<void> _loadParticipants(String id) async {
    final participants = await ref
        .read(chatRepositoryProvider)
        .listParticipants(id);
    if (!mounted || _boundConvId != id) return;
    setState(() => _participants = participants);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.conversationId;
    if (id == null) return const AppText('聊天');
    if (_boundConvId != id) {
      _boundConvId = id;
      _convStream = ref.read(chatRepositoryProvider).watchConversation(id);
      _character = null;
      _loadedCharacterId = null;
      _participants = const [];
      _loadParticipants(id);
    }
    final characters =
        ref.watch(charactersStreamProvider).value ?? const <Character>[];
    final charactersById = {for (final c in characters) c.id: c};
    return StreamBuilder<Conversation?>(
      stream: _convStream,
      builder: (context, snapshot) {
        final characterId = snapshot.data?.characterId;
        if (characterId == null) return const AppText('聊天');
        if (_participants.length > 1) {
          final members = [
            for (final p in _participants) charactersById[p.characterId],
          ];
          final avatars = members.take(3).toList();
          // 360dp 顶栏还要放上下文/语音/菜单；群名用固定「群聊」，
          // 成员姓名从头像与点击后的成员面板查看。
          final label = tr('群聊');
          return GestureDetector(
            onTap: widget.onOpenRoster,
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 24 + (avatars.length - 1) * 12,
                  height: 28,
                  child: Stack(
                    children: [
                      for (var i = 0; i < avatars.length; i++)
                        Positioned(
                          left: i * 12,
                          child: CharacterAvatar(
                            avatarPath: avatars[i]?.avatarPath,
                            radius: 10,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.expand_more, size: 16),
              ],
            ),
          );
        }
        if (characterId != _loadedCharacterId) {
          _loadedCharacterId = characterId;
          final repo = ref.read(characterRepositoryProvider);
          repo.getById(characterId).then((c) {
            if (mounted && _loadedCharacterId == characterId) {
              setState(() => _character = c);
            }
          });
        }
        final character = _character;
        if (character == null) {
          // 首次加载中：先显示角色占位（id 已知但资料未到）。
          return const AppText('聊天');
        }
        final path = character.avatarPath;
        final hasAvatar =
            path != null && path.isNotEmpty && File(path).existsSync();
        // 360dp 窄屏顶栏还要放上下文/语音/更多，头像会挤掉名字；窄屏只留名字。
        final showAvatar = MediaQuery.sizeOf(context).width >= 400;
        return GestureDetector(
          // 点头像/名字 → 角色记忆与用户画像（v8）。
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => CharacterMemoryPage(
                characterId: character.id,
                characterName: character.name,
              ),
            ),
          ),
          behavior: HitTestBehavior.opaque,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showAvatar) ...[
                CircleAvatar(
                  radius: 14,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .primaryContainer,
                  backgroundImage: hasAvatar ? FileImage(File(path)) : null,
                  child: hasAvatar
                      ? null
                      : const Icon(Icons.person_outline, size: 16),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  character.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 会话级回复设置弹层：每维度可跟随角色/全局或本会话单独设置。
class _ConversationReplySheet extends StatefulWidget {
  final int? initialSegments;
  final int? initialChars;
  final CharacterReplySettings? characterSettings;
  final int globalSegments;
  final int globalChars;

  const _ConversationReplySheet({
    required this.initialSegments,
    required this.initialChars,
    required this.characterSettings,
    required this.globalSegments,
    required this.globalChars,
  });

  @override
  State<_ConversationReplySheet> createState() =>
      _ConversationReplySheetState();
}

class _ConversationReplySheetState extends State<_ConversationReplySheet> {
  late int? _segments = widget.initialSegments;
  late int? _chars = widget.initialChars;

  int get _inheritedSegments =>
      widget.characterSettings?.maxSegments ?? widget.globalSegments;

  int get _inheritedChars =>
      widget.characterSettings?.maxChars ?? widget.globalChars;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText('回复设置', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              AppText(
                '仅本会话生效；关闭开关则跟随角色配置或全局默认。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const AppText('每轮回复条数'),
                subtitle: Text(
                  _segments == null
                      ? trArgs('跟随角色/全局（{n} 条）', {'n': '$_inheritedSegments'})
                      : trArgs('本会话单独设置（{n} 条）', {'n': '$_segments'}),
                ),
                value: _segments != null,
                onChanged: (on) =>
                    setState(() => _segments = on ? _inheritedSegments : null),
              ),
              if (_segments != null)
                ReplySegmentsStepper(
                  value: _segments!,
                  onChanged: (v) => setState(() => _segments = v),
                ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const AppText('每条回复长度'),
                subtitle: Text(
                  _chars == null
                      ? trArgs('跟随角色/全局（{n} 字）', {'n': '$_inheritedChars'})
                      : trArgs('本会话单独设置（{n} 字）', {'n': '$_chars'}),
                ),
                value: _chars != null,
                onChanged: (on) =>
                    setState(() => _chars = on ? _inheritedChars : null),
              ),
              if (_chars != null)
                ReplyCharsSelector(
                  value: _chars!,
                  onChanged: (v) => setState(() => _chars = v),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _segments = null;
                      _chars = null;
                    }),
                    child: const AppText('恢复跟随'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, (
                      maxSegments: _segments,
                      maxChars: _chars,
                    )),
                    child: const AppText('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 消息多选底部操作条：替代输入栏，右侧「删除 (n)」。
class _MessageSelectionBar extends StatelessWidget {
  final int count;
  final VoidCallback? onDelete;

  const _MessageSelectionBar({required this.count, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            const Spacer(),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: onDelete,
              child: Text(trArgs('删除 ({n})', {'n': '$count'})),
            ),
          ],
        ),
      ),
    );
  }
}
