/// 设置页「服务器账号」区块：登录官方服务器账号、管理员入口、前往账号中心。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../core/server/server_client.dart';
import '../../../core/widgets/glass.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/app_text.dart';

class ServerAccountSection extends ConsumerStatefulWidget {
  const ServerAccountSection({super.key});

  @override
  ConsumerState<ServerAccountSection> createState() =>
      _ServerAccountSectionState();
}

class _ServerAccountSectionState extends ConsumerState<ServerAccountSection> {
  String _token = '';
  Map<String, dynamic>? _user;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(appSettingsRepositoryProvider);
    final token = (await repo.serverToken()).trim();
    final raw = await repo.serverUserJson();
    Map<String, dynamic>? user;
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) user = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _token = token;
      _user = token.isEmpty ? null : user;
    });
  }

  Future<void> _openUrl(String url) async {
    try {
      final ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (ok) return;
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: AppText('无法直接打开，链接已复制到剪贴板')),
    );
  }

  Future<void> _login() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ServerLoginDialog(
        client: ref.read(serverClientProvider),
      ),
    );
    if (result == null) return;
    final token = '${result['token'] ?? ''}';
    final rawUser = result['user'];
    if (token.isEmpty || rawUser is! Map) return;
    final user = Map<String, dynamic>.from(rawUser);
    final repo = ref.read(appSettingsRepositoryProvider);
    await repo.setServerToken(token);
    await repo.setServerUserJson(jsonEncode(user));
    if (!mounted) return;
    setState(() {
      _token = token;
      _user = user;
    });
    // 登录后立即检查问卷（同一账号完成过一次后不再弹）
    unawaitedMaybeShowSurvey(user);
  }

  void unawaitedMaybeShowSurvey(Map<String, dynamic> user) {
    // 留给下次启动或网页端弹窗；这里只提示登录成功
    if (!mounted) return;
    final name = '${user['nickname'] ?? user['username'] ?? ''}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context).trArgs('已登录：{name}', {'name': name}),
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final repo = ref.read(appSettingsRepositoryProvider);
    await repo.setServerToken('');
    await repo.setServerUserJson('');
    // 通知登录门禁回到登录页（强门禁：退出后不能继续使用）
    serverAuthRevision.value += 1;
    if (!mounted) return;
    setState(() {
      _token = '';
      _user = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cardDeco = glassBubbleDecoration(
      base: scheme.surface,
      fillOpacity: 0.55,
      radius: BorderRadius.circular(16),
    );
    final user = _user;
    final loggedIn = _token.isNotEmpty && user != null;
    final role = user?['role'];
    final isAdmin = role == 1 || role == 2;
    final nickname = '${user?['nickname'] ?? user?['username'] ?? ''}';
    final username = '${user?['username'] ?? ''}';
    final email = '${user?['email'] ?? ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: AppText(
            '服务器账号',
            style: TextStyle(
              color: scheme.onSurface.withValues(alpha: 0.55),
              fontSize: 12,
              letterSpacing: 2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DecoratedBox(
            decoration: cardDeco,
            child: Column(
              children: [
                if (!loggedIn)
                  ListTile(
                    leading: Icon(Icons.cloud_outlined, color: scheme.primary),
                    title: const AppText('登录服务器账号'),
                    subtitle: const AppText('登录后问卷进度与网站同步，管理员可进入管理后台'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _login,
                  )
                else ...[
                  ListTile(
                    leading: Icon(Icons.account_circle_outlined, color: scheme.primary),
                    title: Text(nickname.isEmpty ? username : nickname),
                    subtitle: Text(
                      '@$username${email.isEmpty ? '' : ' · $email'}'
                      '${isAdmin ? ' · ${role == 1 ? '一级管理员' : '管理员'}' : ''}',
                    ),
                    trailing: TextButton(
                      onPressed: _logout,
                      child: const AppText('退出登录'),
                    ),
                  ),
                  if (isAdmin)
                    ListTile(
                      leading: Icon(
                        Icons.admin_panel_settings_outlined,
                        color: scheme.primary,
                      ),
                      title: const AppText('管理后台'),
                      subtitle: Text(kServerAdminUrl),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => _openUrl(kServerAdminUrl),
                    ),
                ],
                ListTile(
                  leading: Icon(Icons.language, color: scheme.secondary),
                  title: const AppText('注册 / 前往账号中心'),
                  subtitle: Text(
                    kServerAccountUrl,
                    style: TextStyle(color: scheme.secondary),
                  ),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => _openUrl(kServerAccountUrl),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ServerLoginDialog extends StatefulWidget {
  final ServerClient client;
  const _ServerLoginDialog({required this.client});

  @override
  State<_ServerLoginDialog> createState() => _ServerLoginDialogState();
}

class _ServerLoginDialogState extends State<_ServerLoginDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).tr('请输入用户名和密码'));
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final data = await widget.client.login(
        username: username,
        password: password,
      );
      if (!mounted) return;
      Navigator.of(context).pop(data);
    } on ServerApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = AppLocalizations.of(context).tr('登录失败，请稍后重试');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: const AppText('登录服务器账号'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _username,
              decoration: InputDecoration(
                labelText: l10n.tr('用户名或邮箱'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: l10n.tr('密码'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _error!,
                  style: TextStyle(color: scheme.error, fontSize: 13),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const AppText('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: AppText(_submitting ? '登录中…' : '登录'),
        ),
      ],
    );
  }
}
