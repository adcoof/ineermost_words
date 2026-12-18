/// 启动公告：GitHub / Gitee 点 Star、QQ 交流群、七天静默。
library;

import 'package:ai_roleplay_chat/l10n/app_localizations.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/settings/data/app_settings_repository.dart';
import '../l10n/app_text.dart';
import 'providers.dart';

const String kGithubRepoUrl = 'https://github.com/adcoof/ineermost_words';
const String kGiteeRepoUrl = 'https://gitee.com/phantexdream/ineermost_words';
const String kQqGroupNumber = '1137573932';

/// 公告是否应展示（未被「七天内不再提示」静默）。
Future<bool> shouldShowStarAnnouncement(AppSettingsRepository repo) async =>
    !await repo.starAnnouncementSnoozed();

/// 服务端公告条目（v2.4.1）。
class ServerAnnouncement {
  final int id;
  final String title;
  final String body;
  final String level;
  final bool pinned;

  const ServerAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    this.level = 'info',
    this.pinned = false,
  });

  static ServerAnnouncement? tryParse(Map<String, dynamic> json) {
    final id = json['id'];
    final title = '${json['title'] ?? ''}'.trim();
    final body = '${json['body'] ?? ''}'.trim();
    if (id is! int || id <= 0 || title.isEmpty || body.isEmpty) return null;
    return ServerAnnouncement(
      id: id,
      title: title,
      body: body,
      level: '${json['level'] ?? 'info'}',
      pinned: json['pinned'] == true,
    );
  }
}

String _levelLabel(String level) => switch (level) {
  'important' => tr('重要'),
  'maintenance' => tr('维护'),
  _ => tr('通知'),
};

Color _levelColor(ColorScheme scheme, String level) => switch (level) {
  'important' => scheme.error,
  'maintenance' => Colors.orange,
  _ => scheme.primary,
};

/// 服务端公告弹窗：显示未读公告，点击「我知道了」后由调用方记录已读。
class ServerAnnouncementDialog extends StatelessWidget {
  final List<ServerAnnouncement> announcements;

  const ServerAnnouncementDialog({super.key, required this.announcements});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.campaign_outlined, color: scheme.primary),
      title: const AppText('心语公告'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < announcements.length; i++) ...[
              if (i > 0) const Divider(height: 24),
              Builder(
                builder: (context) {
                  final a = announcements[i];
                  final color = _levelColor(scheme, a.level);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _levelLabel(a.level),
                              style: TextStyle(
                                fontSize: 11,
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (a.pinned) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.push_pin, size: 13, color: color),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      AppText(
                        a.title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        a.body,
                        style: const TextStyle(fontSize: 14, height: 1.5),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const AppText('我知道了'),
        ),
      ],
    );
  }
}

class StarAnnouncementDialog extends ConsumerStatefulWidget {
  const StarAnnouncementDialog({super.key});

  @override
  ConsumerState<StarAnnouncementDialog> createState() =>
      _StarAnnouncementDialogState();
}

class _StarAnnouncementDialogState
    extends ConsumerState<StarAnnouncementDialog> {
  late final AppSettingsRepository _repo;
  bool _snooze = false;
  bool _persisted = false;

  @override
  void initState() {
    super.initState();
    // 缓存 repo：dispose 里不能再安全地 ref.read。
    _repo = ref.read(appSettingsRepositoryProvider);
  }

  Future<void> _close({String? openUrl}) async {
    if (_persisted) return;
    _persisted = true;
    if (_snooze) {
      await _repo.snoozeStarAnnouncement(
        DateTime.now().add(const Duration(days: 7)),
      );
    } else {
      await _repo.clearStarAnnouncementSnooze();
    }
    if (openUrl != null) await _openExternal(openUrl);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// 打开外链；失败时复制到剪贴板兜底。
  Future<void> _openExternal(String url) async {
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: AppText('无法直接打开，链接已复制到剪贴板')));
  }

  Future<void> _copyQq() async {
    await Clipboard.setData(const ClipboardData(text: kQqGroupNumber));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: AppText('QQ 群号已复制')));
  }

  @override
  void dispose() {
    // 勾选后被系统返回/点遮罩关闭：同样写入静默期。
    if (!_persisted && _snooze) {
      _persisted = true;
      unawaited(
        _repo.snoozeStarAnnouncement(
          DateTime.now().add(const Duration(days: 7)),
        ),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.favorite_rounded, color: scheme.primary),
      title: const AppText('心语公告'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppText(
              '感谢使用心语！如果这个项目对你有帮助，欢迎去仓库点一个 Star。'
              'Star 越多，更新会更有动力、更快。',
            ),
            const SizedBox(height: 12),
            _RepoLink(
              icon: Icons.code,
              title: 'GitHub 仓库',
              url: kGithubRepoUrl,
              onTap: () => _openExternal(kGithubRepoUrl),
            ),
            _RepoLink(
              icon: Icons.link,
              title: 'Gitee 仓库',
              url: kGiteeRepoUrl,
              note: '国内用户建议使用 Gitee，访问更稳定',
              onTap: () => _openExternal(kGiteeRepoUrl),
            ),
            const Divider(height: 20),
            Row(
              children: [
                Icon(Icons.groups_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText('QQ 交流群'),
                      SizedBox(height: 2),
                      AppText(
                        kQqGroupNumber,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('复制群号'),
                  icon: const Icon(Icons.copy_outlined, size: 20),
                  onPressed: _copyQq,
                ),
              ],
            ),
            CheckboxListTile(
              value: _snooze,
              onChanged: (v) => setState(() => _snooze = v ?? false),
              title: const AppText('七天内不再提示'),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => _close(), child: const AppText('关闭')),
        FilledButton.icon(
          onPressed: () => _close(openUrl: kGithubRepoUrl),
          icon: const Icon(Icons.star_outline, size: 18),
          label: const AppText('去 GitHub 点 Star'),
        ),
      ],
    );
  }
}

/// 可点击的仓库链接行（完整 URL 换行展示，不截断）。
class _RepoLink extends StatelessWidget {
  final IconData icon;
  final String title;
  final String url;
  final String? note;
  final VoidCallback onTap;

  const _RepoLink({
    required this.icon,
    required this.title,
    required this.url,
    this.note,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: scheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    url,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 2),
                    AppText(
                      note!,
                      style: TextStyle(fontSize: 11, color: scheme.primary),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(Icons.open_in_new, size: 16),
          ],
        ),
      ),
    );
  }
}
