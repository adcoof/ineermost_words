/// App 强登录门禁：未登录只能看到登录 / 注册 / 找回密码页；登录后进入主界面。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/server/server_client.dart';
import '../../../core/widgets/glass.dart';
import '../../../features/settings/data/app_settings_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/app_text.dart';

typedef ServerAuthedBuilder =
    Widget Function(BuildContext context, Map<String, dynamic> user);

class ServerAuthGate extends ConsumerStatefulWidget {
  final ServerAuthedBuilder builder;

  const ServerAuthGate({super.key, required this.builder});

  @override
  ConsumerState<ServerAuthGate> createState() => _ServerAuthGateState();
}

class _ServerAuthGateState extends ConsumerState<ServerAuthGate> {
  late final ServerClient _client;
  late final AppSettingsRepository _repo;
  Map<String, dynamic>? _user;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _client = ref.read(serverClientProvider);
    _repo = ref.read(appSettingsRepositoryProvider);
    serverAuthRevision.addListener(_onAuthRevisionChanged);
    _restoreSession();
  }

  @override
  void dispose() {
    serverAuthRevision.removeListener(_onAuthRevisionChanged);
    super.dispose();
  }

  void _onAuthRevisionChanged() {
    unawaited(_restoreSession(showSpinner: false));
  }

  Future<Map<String, dynamic>?> _loadCachedUser() async {
    try {
      final raw = await _repo.serverUserJson();
      if (raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> _restoreSession({bool showSpinner = true}) async {
    final token = (await _repo.serverToken()).trim();
    if (token.isEmpty) {
      if (mounted) {
        setState(() {
          _user = null;
          _checking = false;
        });
      }
      return;
    }
    if (showSpinner && mounted) setState(() => _checking = true);
    try {
      final user = await _client.userInfo(token);
      await _repo.setServerUserJson(jsonEncode(user));
      if (!mounted) return;
      setState(() {
        _user = user;
        _checking = false;
      });
    } on ServerApiException catch (e) {
      if (e.status == 401 || e.status == 403) {
        await _repo.setServerToken('');
        await _repo.setServerUserJson('');
        if (!mounted) return;
        setState(() {
          _user = null;
          _checking = false;
        });
        return;
      }
      // 网络异常：有缓存账号信息时允许离线进入，避免断网时被锁死
      final cached = await _loadCachedUser();
      if (!mounted) return;
      setState(() {
        _user = cached;
        _checking = false;
      });
    } catch (_) {
      final cached = await _loadCachedUser();
      if (!mounted) return;
      setState(() {
        _user = cached;
        _checking = false;
      });
    }
  }

  Future<void> _handleAuthed(Map<String, dynamic> data) async {
    final token = '${data['token'] ?? ''}';
    final rawUser = data['user'];
    if (token.isEmpty || rawUser is! Map) {
      throw const ServerApiException('登录数据异常');
    }
    final user = Map<String, dynamic>.from(rawUser);
    await _repo.setServerToken(token);
    await _repo.setServerUserJson(jsonEncode(user));
    if (!mounted) return;
    setState(() {
      _user = user;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final user = _user;
    if (user != null) {
      return widget.builder(context, user);
    }
    return _ServerAuthPage(
      client: _client,
      onAuthed: _handleAuthed,
    );
  }
}

class _ServerAuthPage extends StatefulWidget {
  final ServerClient client;
  final Future<void> Function(Map<String, dynamic> data) onAuthed;

  const _ServerAuthPage({required this.client, required this.onAuthed});

  @override
  State<_ServerAuthPage> createState() => _ServerAuthPageState();
}

class _ServerAuthPageState extends State<_ServerAuthPage> {
  bool _registerMode = false;
  bool _submitting = false;
  bool _sendingCode = false;
  int _cooldown = 0;
  Timer? _timer;
  String? _error;

  final _loginUser = TextEditingController();
  final _loginPass = TextEditingController();
  final _regUser = TextEditingController();
  final _regEmail = TextEditingController();
  final _regCode = TextEditingController();
  final _regPass = TextEditingController();
  final _regConfirm = TextEditingController();

  @override
  void dispose() {
    _timer?.cancel();
    _loginUser.dispose();
    _loginPass.dispose();
    _regUser.dispose();
    _regEmail.dispose();
    _regCode.dispose();
    _regPass.dispose();
    _regConfirm.dispose();
    super.dispose();
  }

  String _tr(String key) => AppLocalizations.of(context).tr(key);

  bool _validEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _cooldown -= 1);
      if (_cooldown <= 0) {
        timer.cancel();
        _timer = null;
      }
    });
  }

  void _switchMode(bool register) {
    if (_submitting) return;
    setState(() {
      _registerMode = register;
      _error = null;
    });
  }

  Future<void> _login() async {
    if (_submitting) return;
    final username = _loginUser.text.trim();
    final password = _loginPass.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = _tr('请输入用户名和密码'));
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
      await widget.onAuthed(data);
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
        _error = _tr('登录失败，请稍后重试');
      });
    }
  }

  Future<void> _sendRegisterCode() async {
    if (_sendingCode || _cooldown > 0) return;
    final email = _regEmail.text.trim();
    if (!_validEmail(email)) {
      setState(() => _error = _tr('请输入正确的邮箱地址'));
      return;
    }
    setState(() {
      _sendingCode = true;
      _error = null;
    });
    try {
      await widget.client.sendCode(email);
      if (!mounted) return;
      _startCooldown();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: AppText('验证码已发送，请查收邮件')),
      );
    } on ServerApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = _tr('发送验证码失败'));
    } finally {
      if (mounted) setState(() => _sendingCode = false);
    }
  }

  Future<void> _register() async {
    if (_submitting) return;
    final username = _regUser.text.trim();
    final email = _regEmail.text.trim();
    final code = _regCode.text.trim();
    final password = _regPass.text;
    final confirm = _regConfirm.text;
    if (username.isEmpty || email.isEmpty || code.isEmpty || password.isEmpty) {
      setState(() => _error = _tr('请填写所有字段'));
      return;
    }
    if (!_validEmail(email)) {
      setState(() => _error = _tr('请输入正确的邮箱地址'));
      return;
    }
    if (code.length != 6) {
      setState(() => _error = _tr('请输入 6 位验证码'));
      return;
    }
    if (password.length < 6) {
      setState(() => _error = _tr('密码长度不能少于 6 位'));
      return;
    }
    if (password != confirm) {
      setState(() => _error = _tr('两次输入的密码不一致'));
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final data = await widget.client.register(
        username: username,
        password: password,
        email: email,
        code: code,
      );
      await widget.onAuthed(data);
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
        _error = _tr('注册失败，请稍后重试');
      });
    }
  }

  Future<void> _forgotPassword() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ResetPasswordDialog(client: widget.client),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: AppText('密码已重置，请用新密码登录')),
      );
    }
  }

  InputDecoration _decoration(String label, {String? hint}) =>
      InputDecoration(
        labelText: _tr(label),
        hintText: hint,
        border: const OutlineInputBorder(),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cardDeco = glassBubbleDecoration(
      base: scheme.surface,
      fillOpacity: 0.72,
      radius: BorderRadius.circular(22),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: DecoratedBox(
                decoration: cardDeco,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'assets/branding/app_icon.png',
                            width: 78,
                            height: 78,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.favorite_rounded,
                              size: 64,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Center(
                        child: AppText(
                          '心语',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Center(
                        child: Text(
                          _tr('登录后使用心语'),
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _ModeTab(
                              label: _tr('登录'),
                              active: !_registerMode,
                              onTap: () => _switchMode(false),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ModeTab(
                              label: _tr('注册'),
                              active: _registerMode,
                              onTap: () => _switchMode(true),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: scheme.primary.withValues(alpha: 0.08),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.lock_outline,
                                size: 17,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: AppText(
                                '隐私说明：API Key、对话内容、角色记忆等数据默认只保存在本机，不会自动上传；只有你主动上传的角色卡会保存到云端，仅本人可访问，可随时删除。服务器还会保存账号信息与 IP、使用时长等基础使用统计。',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!_registerMode)
                        ..._buildLoginForm(scheme)
                      else
                        ..._buildRegisterForm(scheme),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(color: scheme.error, fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildLoginForm(ColorScheme scheme) => [
    TextField(
      controller: _loginUser,
      textInputAction: TextInputAction.next,
      decoration: _decoration('用户名或邮箱'),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _loginPass,
      obscureText: true,
      onSubmitted: (_) => _login(),
      decoration: _decoration('密码'),
    ),
    Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: _submitting ? null : _forgotPassword,
        child: const AppText('忘记密码'),
      ),
    ),
    FilledButton(
      onPressed: _submitting ? null : _login,
      child: AppText(_submitting ? '登录中…' : '登录'),
    ),
  ];

  List<Widget> _buildRegisterForm(ColorScheme scheme) => [
    TextField(
      controller: _regUser,
      textInputAction: TextInputAction.next,
      decoration: _decoration('用户名'),
    ),
    const SizedBox(height: 12),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _regEmail,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: _decoration('邮箱'),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 56,
          child: OutlinedButton(
            onPressed: (_sendingCode || _cooldown > 0)
                ? null
                : _sendRegisterCode,
            child: Text(
              _sendingCode
                  ? _tr('发送中…')
                  : _cooldown > 0
                  ? '${_cooldown}s'
                  : _tr('发送验证码'),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _regCode,
      keyboardType: TextInputType.number,
      maxLength: 6,
      decoration: _decoration('邮箱验证码'),
    ),
    TextField(
      controller: _regPass,
      obscureText: true,
      decoration: _decoration('密码'),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _regConfirm,
      obscureText: true,
      onSubmitted: (_) => _register(),
      decoration: _decoration('确认密码'),
    ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _submitting ? null : _register,
      child: AppText(_submitting ? '注册中…' : '注册'),
    ),
  ];
}

class _ModeTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ModeTab({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: active
              ? scheme.primary.withValues(alpha: 0.18)
              : Colors.transparent,
          border: Border.all(
            color: active
                ? scheme.primary.withValues(alpha: 0.6)
                : scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? scheme.onSurface : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ResetPasswordDialog extends StatefulWidget {
  final ServerClient client;
  const _ResetPasswordDialog({required this.client});

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _newPassword = TextEditingController();
  bool _submitting = false;
  bool _sending = false;
  int _cooldown = 0;
  Timer? _timer;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  String _tr(String key) => AppLocalizations.of(context).tr(key);

  bool _validEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _cooldown -= 1);
      if (_cooldown <= 0) {
        timer.cancel();
        _timer = null;
      }
    });
  }

  Future<void> _sendCode() async {
    if (_sending || _cooldown > 0) return;
    final email = _email.text.trim();
    if (!_validEmail(email)) {
      setState(() => _error = _tr('请输入正确的邮箱地址'));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.client.sendResetCode(email);
      if (!mounted) return;
      _startCooldown();
    } on ServerApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = _tr('发送验证码失败'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final email = _email.text.trim();
    final code = _code.text.trim();
    final newPassword = _newPassword.text;
    if (email.isEmpty || code.isEmpty || newPassword.isEmpty) {
      setState(() => _error = _tr('请填写所有字段'));
      return;
    }
    if (newPassword.length < 6) {
      setState(() => _error = _tr('密码长度不能少于 6 位'));
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.client.resetPassword(
        email: email,
        code: code,
        newPassword: newPassword,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
        _error = _tr('重置密码失败，请稍后重试');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const AppText('找回密码'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: _tr('邮箱'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: InputDecoration(
                        labelText: _tr('邮箱验证码'),
                        border: const OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: (_sending || _cooldown > 0) ? null : _sendCode,
                    child: Text(
                      _sending
                          ? _tr('发送中…')
                          : _cooldown > 0
                          ? '${_cooldown}s'
                          : _tr('发送验证码'),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _newPassword,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: _tr('新密码'),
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
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const AppText('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: AppText(_submitting ? '重置中…' : '重设密码'),
        ),
      ],
    );
  }
}
