/// 设置主页：API / 语音 入口分列，外观主题卡片与版本信息，更多区展示工作室官网。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/glass.dart';
import '../../../l10n/app_language.dart';
import '../../characters/domain/reply_settings.dart';
import '../../characters/presentation/image_crop_page.dart';
import '../../characters/presentation/reply_settings_fields.dart';
import '../data/app_settings_repository.dart';
import '../domain/user_profile.dart';
import 'api_profiles_page.dart';
import 'server_account_section.dart';
import '../../voice/presentation/voice_settings_page.dart';

/// 奇点重现官网。
const String kSigbornSite = 'www.sigborn.xyz';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String _themeKey = 'deep-space';
  bool _memoryEnabled = true;
  bool _autoRetryEnabled = true;
  int _contextWindowTokens = kContextWindowDefault;
  int _contextOtherTokens = kContextWindowOtherDefault;
  int _replySegments = kReplySegmentsDefault;
  int _replyChars = kReplyCharsDefault;

  @override
  void initState() {
    super.initState();
    _loadTheme();
    _loadMemory();
    _loadAutoRetry();
    _loadContextWindow();
    _loadReplySettings();
  }

  Future<void> _loadTheme() async {
    final key = await ref.read(appSettingsRepositoryProvider).themeKey();
    if (mounted) setState(() => _themeKey = key);
  }

  Future<void> _selectTheme(String key) async {
    if (key == _themeKey) return;
    setState(() => _themeKey = key);
    await ref.read(appSettingsRepositoryProvider).setThemeKey(key);
    // 让 MaterialApp 重建取新主题。
    ref.invalidate(themePaletteProvider);
  }

  Future<void> _loadMemory() async {
    final enabled = await ref
        .read(appSettingsRepositoryProvider)
        .memoryEnabled();
    if (mounted) setState(() => _memoryEnabled = enabled);
  }

  Future<void> _setMemory(bool enabled) async {
    setState(() => _memoryEnabled = enabled);
    await ref.read(appSettingsRepositoryProvider).setMemoryEnabled(enabled);
  }

  Future<void> _loadAutoRetry() async {
    final enabled = await ref
        .read(appSettingsRepositoryProvider)
        .autoRetryEnabled();
    if (mounted) setState(() => _autoRetryEnabled = enabled);
  }

  Future<void> _setAutoRetry(bool enabled) async {
    setState(() => _autoRetryEnabled = enabled);
    await ref.read(appSettingsRepositoryProvider).setAutoRetryEnabled(enabled);
  }

  Future<void> _loadContextWindow() async {
    final repo = ref.read(appSettingsRepositoryProvider);
    final window = await repo.contextWindowTokens();
    final other = await repo.contextWindowOtherTokens();
    if (mounted) {
      setState(() {
        _contextWindowTokens = window;
        _contextOtherTokens = other;
      });
    }
  }

  Future<void> _loadReplySettings() async {
    final repo = ref.read(appSettingsRepositoryProvider);
    final segments = await repo.replyMaxSegments();
    final chars = await repo.replyMaxChars();
    if (mounted) {
      setState(() {
        _replySegments = segments;
        _replyChars = chars;
      });
    }
  }

  Future<void> _openReplySettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _GlobalReplySettingsSheet(
        repo: ref.read(appSettingsRepositoryProvider),
        segments: _replySegments,
        chars: _replyChars,
      ),
    );
    await _loadReplySettings();
  }

  Future<void> _openContextWindowSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _ContextWindowSheet(
        repo: ref.read(appSettingsRepositoryProvider),
        windowTokens: _contextWindowTokens,
        otherTokens: _contextOtherTokens,
      ),
    );
    await _loadContextWindow();
  }

  Future<void> _openSite(BuildContext context) async {
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse('https://$kSigbornSite'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }
    if (ok || !context.mounted) return;
    // 打不开（无浏览器等）：复制到剪贴板兜底。
    await Clipboard.setData(const ClipboardData(text: 'https://$kSigbornSite'));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: AppText('无法直接打开，网址已复制到剪贴板')));
    }
  }

  Future<void> _openUserProfileSheet(UserProfile profile) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _UserProfileSheet(
        repo: ref.read(appSettingsRepositoryProvider),
        initialNickname: profile.nickname,
        initialAvatarPath: profile.avatarPath,
      ),
    );
    if (saved == true && mounted) {
      ref.invalidate(userProfileProvider);
    }
  }

  Future<void> _openLanguageSheet(AppLanguage current) async {
    final selected = await showModalBottomSheet<AppLanguage>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  AppLocalizations.of(context).tr('界面语言'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            RadioGroup<AppLanguage>(
              groupValue: current,
              onChanged: (value) => Navigator.pop(context, value),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final language in AppLanguage.values)
                    RadioListTile<AppLanguage>(
                      value: language,
                      title: AppText(_languageLabel(language)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (selected == null || selected == current) return;
    await ref.read(appSettingsRepositoryProvider).setAppLanguage(selected);
    if (!mounted) return;
    ref.invalidate(appLanguageProvider);
  }

  static String _languageLabel(AppLanguage language) => switch (language) {
    AppLanguage.system => '跟随系统',
    AppLanguage.zh => '简体中文',
    AppLanguage.en => 'English',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final userProfile =
        ref.watch(userProfileProvider).value ?? UserProfile.empty;
    final language = ref.watch(appLanguageProvider).value ?? AppLanguage.system;
    // 滚动列表里的卡片不做真模糊（性能铁律），用半透明 + 渐变描边的
    // 伪玻璃质感（v8）。
    final cardDeco = glassBubbleDecoration(
      base: scheme.surface,
      fillOpacity: 0.55,
      radius: BorderRadius.circular(16),
    );
    return Scaffold(
      appBar: AppBar(title: const AppText('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _SectionHeader('个人资料'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DecoratedBox(
              decoration: cardDeco,
              child: ListTile(
                leading: _UserAvatar(
                  avatarPath: userProfile.avatarPath,
                  radius: 22,
                ),
                title: Text(
                  userProfile.nickname.trim().isEmpty
                      ? tr('设置昵称')
                      : userProfile.nickname,
                ),
                subtitle: const AppText('群聊中显示为你的昵称，头像用于你的消息气泡'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openUserProfileSheet(userProfile),
              ),
            ),
          ),
          const Divider(height: 32),
          const ServerAccountSection(),
          const Divider(height: 32),
          _SectionHeader('配置'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DecoratedBox(
              decoration: cardDeco,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.cloud_outlined),
                    title: const AppText('API 供应商'),
                    subtitle: const AppText('聊天模型的接口地址与密钥（BYOK）'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ApiProfilesPage(),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.record_voice_over_outlined),
                    title: const AppText('语音'),
                    subtitle: const AppText('TTS 引擎、发音人与按住说话识别'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const VoiceSettingsPage(),
                      ),
                    ),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.psychology_outlined),
                    title: const AppText('跨会话记忆'),
                    subtitle: const AppText('同一角色在不同会话间共享近期片段与摘要记忆'),
                    value: _memoryEnabled,
                    onChanged: (v) => unawaited(_setMemory(v)),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.refresh_outlined),
                    title: const AppText('空回复自动重试'),
                    subtitle: const AppText('模型没有返回正文时自动重试一次，避免偶发空白气泡'),
                    value: _autoRetryEnabled,
                    onChanged: (v) => unawaited(_setAutoRetry(v)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.tune_outlined),
                    title: const AppText('上下文窗口'),
                    subtitle: Text(
                      trArgs('约 {n} token（≈ {x} 千字）', {
                        'n': _fmtTokens(_contextWindowTokens),
                        'x': (_contextWindowTokens / 1.2 / 1000)
                            .toStringAsFixed(1),
                      }),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(_openContextWindowSheet()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.short_text_outlined),
                    title: const AppText('回复设置'),
                    subtitle: Text(
                      trArgs('每轮最多 {n} 条 · 每条约 {c} 字', {
                        'n': '$_replySegments',
                        'c': '$_replyChars',
                      }),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(_openReplySettingsSheet()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.translate),
                    title: const AppText('界面语言'),
                    subtitle: AppText(_languageLabel(language)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(_openLanguageSheet(language)),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 32),
          _SectionHeader('外观'),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: kThemePalettes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final p = kThemePalettes[index];
                return _ThemeCard(
                  palette: p,
                  selected: p.id == _themeKey,
                  onTap: () => unawaited(_selectTheme(p.id)),
                );
              },
            ),
          ),
          const Divider(height: 32),
          _SectionHeader('更多'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DecoratedBox(
              decoration: cardDeco,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.language, color: scheme.secondary),
                    title: const AppText('奇点重现官网'),
                    subtitle: Text(
                      kSigbornSite,
                      style: TextStyle(color: scheme.secondary),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => _openSite(context),
                  ),
                  // Live2D 示例模型署名（Haru 随包分发许可义务，v8）。
                  ListTile(
                    leading: Icon(
                      Icons.pets_outlined,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                    title: const Text('Powered by Live2D'),
                    subtitle: const AppText(
                      '内置桌宠 Haru 为 Live2D 官方示例模型（Sample Model License）',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 32),
          Center(
            child: Opacity(
              opacity: 0.75,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    'assets/branding/sigborn_logo.png',
                    width: 22,
                    height: 22,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.bolt,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: 0.55),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppText(
                    '心语 · 由奇点重现工作室制作',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Center(child: _VersionText()),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// 版本信息：心语 vX.Y.Z（build）。
class _VersionText extends StatelessWidget {
  const _VersionText();

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.55);
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        final info = snapshot.data;
        final text = info == null
            ? tr('心语')
            : trArgs('心语 v{version}（{build}）', {
                'version': info.version,
                'build': info.buildNumber,
              });
        return Text(text, style: TextStyle(fontSize: 11, color: muted));
      },
    );
  }
}

/// 主题预览卡片：用该调色板的底色/表面/强调色拼一个迷你聊天界面预览。
class _ThemeCard extends StatelessWidget {
  final ThemePalette palette;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeCard({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 104,
            height: 80,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: p.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? p.accent : p.divider,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // 迷你气泡：表面色卡片 + 强调色小点，示意该主题的层感。
                Container(
                  height: 14,
                  width: 64,
                  decoration: BoxDecoration(
                    color: p.surfaceHigh,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    height: 14,
                    width: 44,
                    decoration: BoxDecoration(
                      color: p.accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.secondary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Container(
                      height: 4,
                      width: 28,
                      color: p.muted.withValues(alpha: 0.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          AppText(
            p.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: AppText(
        text,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface
              .withValues(alpha: 0.55),
          fontSize: 12,
          letterSpacing: 2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

String _fmtTokens(int n) {
  final s = n.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// 全局默认回复条数/长度弹层；改动即时落库（v2.4 M3）。
class _GlobalReplySettingsSheet extends StatefulWidget {
  final AppSettingsRepository repo;
  final int segments;
  final int chars;

  const _GlobalReplySettingsSheet({
    required this.repo,
    required this.segments,
    required this.chars,
  });

  @override
  State<_GlobalReplySettingsSheet> createState() =>
      _GlobalReplySettingsSheetState();
}

class _GlobalReplySettingsSheetState extends State<_GlobalReplySettingsSheet> {
  late int _segments = widget.segments;
  late int _chars = widget.chars;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText('回复设置', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              AppText(
                '全局默认值；角色或会话可单独覆盖。仅影响之后的回复。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              ReplySegmentsStepper(
                value: _segments,
                onChanged: (v) {
                  setState(() => _segments = v);
                  unawaited(widget.repo.setReplyMaxSegments(v));
                },
              ),
              const SizedBox(height: 16),
              ReplyCharsSelector(
                value: _chars,
                onChanged: (v) {
                  setState(() => _chars = v);
                  unawaited(widget.repo.setReplyMaxChars(v));
                },
              ),
              const SizedBox(height: 8),
              AppText(
                '条数 1–8；长度 20–500 字。默认 4 条 / 80 字。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 上下文窗口 + 跨会话原文预算的底部弹层；改动即时落库。
class _ContextWindowSheet extends StatefulWidget {
  final AppSettingsRepository repo;
  final int windowTokens;
  final int otherTokens;

  const _ContextWindowSheet({
    required this.repo,
    required this.windowTokens,
    required this.otherTokens,
  });

  @override
  State<_ContextWindowSheet> createState() => _ContextWindowSheetState();
}

class _ContextWindowSheetState extends State<_ContextWindowSheet> {
  late int _window = widget.windowTokens;
  late int _other = widget.otherTokens;

  void _setWindow(int value, {bool persist = true}) {
    setState(() => _window = value);
    if (persist) unawaited(widget.repo.setContextWindowTokens(value));
  }

  void _setOther(int value, {bool persist = true}) {
    setState(() => _other = value);
    if (persist) unawaited(widget.repo.setContextWindowOtherTokens(value));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText('上下文窗口', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              AppText(
                '模型每次能看到的对话长度上限。超出后从最早的消息开始省略，'
                '当前输入永远保留。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const AppText(
                    '窗口大小',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Text(
                    '${_fmtTokens(_window)} token',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _window.toDouble(),
                min: kContextWindowMin.toDouble(),
                max: kContextWindowMax.toDouble(),
                divisions:
                    (kContextWindowMax - kContextWindowMin) ~/
                    kContextWindowStep,
                label: '${_fmtTokens(_window)} token',
                onChanged: (v) => _setWindow(
                  (v / kContextWindowStep).round() * kContextWindowStep,
                  persist: false,
                ),
                onChangeEnd: (v) => _setWindow(
                  (v / kContextWindowStep).round() * kContextWindowStep,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final preset in const [2048, 4096, 8192, 16384])
                    ChoiceChip(
                      label: Text('${preset ~/ 1024}K'),
                      selected: _window == preset,
                      onSelected: (_) => _setWindow(preset),
                    ),
                  ActionChip(
                    label: const AppText('恢复默认'),
                    onPressed: () => _setWindow(kContextWindowDefault),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Divider(height: 1),
              const SizedBox(height: 16),
              Row(
                children: [
                  const AppText(
                    '跨会话引用',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  Text(
                    _other == 0 ? tr('只保留摘要') : '${_fmtTokens(_other)} token',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              AppText(
                '同一角色的其他会话，最多带多少近期原文；0 表示不注入原文，只保留摘要。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              Slider(
                value: _other.toDouble(),
                min: 0,
                max: kContextWindowOtherMax.toDouble(),
                divisions: kContextWindowOtherMax ~/ kContextWindowStep,
                label: '${_fmtTokens(_other)} token',
                onChanged: (v) => _setOther(
                  (v / kContextWindowStep).round() * kContextWindowStep,
                  persist: false,
                ),
                onChangeEnd: (v) => _setOther(
                  (v / kContextWindowStep).round() * kContextWindowStep,
                ),
              ),
              const SizedBox(height: 4),
              AppText(
                '按估算 token 计算，实际可用预算为窗口的 90%。修改立即生效。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 用户头像：有文件用图片，未设置/文件缺失回退 person 图标。
class _UserAvatar extends StatelessWidget {
  final String? avatarPath;
  final double radius;

  const _UserAvatar({this.avatarPath, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final path = avatarPath;
    final hasImage = path != null && path.isNotEmpty && File(path).existsSync();
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      backgroundImage: hasImage ? FileImage(File(path)) : null,
      child: hasImage
          ? null
          : Icon(
              Icons.person_outline,
              size: radius * 1.1,
              color: scheme.onPrimaryContainer,
            ),
    );
  }
}

/// 个人资料编辑：昵称 + 1:1 裁剪头像；保存后由调用方 invalidate provider。
class _UserProfileSheet extends StatefulWidget {
  final AppSettingsRepository repo;
  final String initialNickname;
  final String? initialAvatarPath;

  const _UserProfileSheet({
    required this.repo,
    this.initialNickname = '',
    this.initialAvatarPath,
  });

  @override
  State<_UserProfileSheet> createState() => _UserProfileSheetState();
}

class _UserProfileSheetState extends State<_UserProfileSheet> {
  late final TextEditingController _nickname;
  Uint8List? _pendingAvatar;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nickname = TextEditingController(text: widget.initialNickname);
  }

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  ImageProvider? _avatarImage() {
    final pending = _pendingAvatar;
    if (pending != null) return MemoryImage(pending);
    final path = widget.initialAvatarPath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      return FileImage(File(path));
    }
    return null;
  }

  Future<void> _pickAvatar() async {
    final result = await FilePicker.pickFile(type: FileType.image);
    if (result == null) return;
    final bytes = await result.xFile.readAsBytes();
    if (!mounted) return;
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) =>
            ImageCropPage(imageBytes: bytes, aspectRatio: 1, title: tr('裁剪头像')),
      ),
    );
    if (cropped == null || !mounted) return;
    setState(() => _pendingAvatar = cropped);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.repo.setUserNickname(_nickname.text);
      final bytes = _pendingAvatar;
      if (bytes != null) {
        final path = await widget.repo.saveUserAvatar(bytes);
        await widget.repo.setUserAvatarPath(path);
      }
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final avatar = _avatarImage();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText('个人资料', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              AppText(
                '群聊里，你的发言会以这个昵称和头像出现；留空则显示为「用户」。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 40,
                      backgroundColor: scheme.primaryContainer,
                      backgroundImage: avatar,
                      child: avatar == null
                          ? Icon(
                              Icons.person_outline,
                              size: 40,
                              color: scheme.onPrimaryContainer,
                            )
                          : null,
                    ),
                    TextButton.icon(
                      onPressed: _pickAvatar,
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: const AppText('更换头像'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nickname,
                textInputAction: TextInputAction.done,
                maxLength: 20,
                decoration: InputDecoration(
                  labelText: tr('昵称'),
                  hintText: tr('例如：小明'),
                  helperText: tr('留空时群聊显示为「用户」'),
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const AppText('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const AppText('保存'),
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
