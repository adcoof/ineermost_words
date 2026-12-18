/// MaterialApp 装配：启动过渡页 + 聊天 / 工坊 / 资产 / 设置 四页导航壳。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';

import '../core/server/server_client.dart';
import '../core/widgets/glass.dart';
import '../features/assets/presentation/assets_page.dart';
import '../features/server/presentation/server_auth_gate.dart';
import '../features/server/presentation/survey_dialog.dart';
import '../features/settings/data/app_settings_repository.dart';
import '../l10n/app_language.dart';
import '../l10n/app_localizations.dart';
import '../features/chat/presentation/conversation_list_page.dart';
import '../features/characters/presentation/character_list_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/voice/presentation/voice_error_listener.dart';
import 'announcement_dialog.dart';
import 'providers.dart';
import 'splash_page.dart';
import 'theme.dart';

class AiRoleplayApp extends ConsumerWidget {
  const AiRoleplayApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 主题跟随设置（未加载期间用默认深空紫）。
    final palette =
        ref.watch(themePaletteProvider).value ?? kThemePalettes.first;
    final language = ref.watch(appLanguageProvider).value ?? AppLanguage.system;
    // 供无 BuildContext 的控制器/错误文案使用；英文系统或显式英文 → en。
    final systemCode =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    AppLanguageState.code = language == AppLanguage.system
        ? (systemCode == 'en' ? 'en' : 'zh')
        : language.value;
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).tr('心语'),
      debugShowCheckedModeBanner: false,
      locale: language.locale,
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // 每套 palette 自带亮度；不设 darkTheme 时 themeMode 两种模式都用它。
      theme: buildTheme(palette),
      home: SplashPage(
        next: ServerAuthGate(builder: (context, user) => const _MainShell()),
      ),
    );
  }
}

/// 主界面壳：四页切换 + 底部导航。
class _MainShell extends ConsumerStatefulWidget {
  const _MainShell();

  @override
  ConsumerState<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<_MainShell>
    with WidgetsBindingObserver {
  int _index = 0;
  late final ServerClient _serverClient;
  late final AppSettingsRepository _serverRepo;
  String? _installId;
  String? _serverToken;
  String? _appVersion;
  String? _sessionId;
  Timer? _heartbeatTimer;
  bool _serverReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _serverClient = ref.read(serverClientProvider);
    _serverRepo = ref.read(appSettingsRepositoryProvider);
    // 内置默认桌宠种子（v8）：首次启动解压 APK 内 Haru 入库（幂等）。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(petModelRepositoryProvider).ensureDefaultModel();
      await ref.read(characterRepositoryProvider).ensureDefaultCharacter();
      await ref.read(stickerRepositoryProvider).ensureDefaultStickers();
      await _maybeShowStarAnnouncement();
      await _initServerIntegration();
    });
  }

  /// 连官方服务器：使用心跳（IP/时长统计）+ 启动问卷弹窗。
  Future<void> _initServerIntegration() async {
    String installId;
    try {
      installId = await _serverRepo.serverInstallId();
    } catch (_) {
      return;
    }
    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(seconds: 2),
      );
      _appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {
      _appVersion = null;
    }
    _installId = installId;
    try {
      _serverToken = (await _serverRepo.serverToken()).trim();
    } catch (_) {
      _serverToken = '';
    }
    _serverReady = true;
    await _startHeartbeatSession();
    await _maybeShowServerAnnouncements();
    await _maybeShowServerSurvey();
  }

  /// 拉取服务端公告并展示未读条目（v2.4.1）；按公告 id 记录已读。
  Future<void> _maybeShowServerAnnouncements() async {
    if (!mounted) return;
    final platform = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';
    List<Map<String, dynamic>> raw;
    try {
      raw = await _serverClient.announcements(
        platform: platform,
        version: _appVersion,
      );
    } catch (_) {
      return; // 离线或服务器不可达时静默跳过
    }
    final unread = <ServerAnnouncement>[];
    for (final item in raw) {
      final ann = ServerAnnouncement.tryParse(item);
      if (ann == null) continue;
      bool seen = false;
      try {
        seen = await _serverRepo.announcementSeen(ann.id);
      } catch (_) {}
      if (!seen) unread.add(ann);
    }
    if (unread.isEmpty || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServerAnnouncementDialog(announcements: unread),
    );
    for (final ann in unread) {
      try {
        await _serverRepo.markAnnouncementSeen(ann.id);
      } catch (_) {}
    }
  }

  Future<void> _startHeartbeatSession() async {
    if (!_serverReady) return;
    final installId = _installId;
    if (installId == null || installId.isEmpty) return;
    _heartbeatTimer?.cancel();
    final sessionId = const Uuid().v4();
    _sessionId = sessionId;
    final token = _serverToken;
    final version = _appVersion;
    unawaited(
      _serverClient.heartbeat(
        installId: installId,
        sessionId: sessionId,
        event: 'start',
        token: token,
        appVersion: version,
      ),
    );
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _serverClient.heartbeat(
        installId: installId,
        sessionId: sessionId,
        event: 'heartbeat',
        token: token,
        appVersion: version,
      );
    });
  }

  void _endHeartbeatSession() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final installId = _installId;
    final sessionId = _sessionId;
    _sessionId = null;
    if (installId == null || sessionId == null) return;
    unawaited(
      _serverClient.heartbeat(
        installId: installId,
        sessionId: sessionId,
        event: 'end',
        token: _serverToken,
        appVersion: _appVersion,
      ),
    );
  }

  Future<void> _maybeShowServerSurvey() async {
    final installId = _installId;
    if (installId == null || !mounted) return;
    final token = _serverToken;
    Map<String, dynamic>? survey;
    try {
      survey = await _serverClient.activeSurvey(
        token: token,
        installId: installId,
      );
    } catch (_) {
      return; // 离线或服务器不可达时静默跳过
    }
    if (survey == null || survey['submitted'] == true) return;
    final id = survey['id'];
    if (id is! int) return;
    bool doneLocally = false;
    try {
      doneLocally = await _serverRepo.surveyDoneLocally(id);
    } catch (_) {}
    if (doneLocally || !mounted) return;
    final surveyData = survey;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SurveyDialog(
        client: _serverClient,
        repo: _serverRepo,
        survey: surveyData,
        token: token,
        installId: installId,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_serverReady) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (_sessionId != null) _endHeartbeatSession();
    } else if (state == AppLifecycleState.resumed) {
      if (_sessionId == null) unawaited(_startHeartbeatSession());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeatTimer?.cancel();
    final installId = _installId;
    final sessionId = _sessionId;
    if (installId != null && sessionId != null) {
      unawaited(
        _serverClient.heartbeat(
          installId: installId,
          sessionId: sessionId,
          event: 'end',
          token: _serverToken,
          appVersion: _appVersion,
        ),
      );
    }
    super.dispose();
  }

  /// 启动公告：未被「七天内不再提示」静默时展示。
  Future<void> _maybeShowStarAnnouncement() async {
    if (!mounted) return;
    final repo = ref.read(appSettingsRepositoryProvider);
    if (!await shouldShowStarAnnouncement(repo)) return;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => const StarAnnouncementDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: VoiceErrorListener(
        child: IndexedStack(
          index: _index,
          children: const [
            ConversationListPage(),
            CharacterListPage(),
            AssetsPage(),
            SettingsPage(),
          ],
        ),
      ),
      // 液态玻璃底栏（v8）：导航本体透明，模糊由外层 GlassPanel 承担。
      bottomNavigationBar: GlassPanel(
        radius: BorderRadius.zero,
        blur: 22,
        fillOpacity: 0.07,
        boxShadow: null,
        child: NavigationBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          // 立绘图标需要比默认 24dp 更大的展示空间。
          height: 88,
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            NavigationDestination(
              icon: const _NavIcon('assets/nav/chat.png'),
              selectedIcon: const _NavIcon('assets/nav/chat_selected.png'),
              label: l10n.tr('聊天'),
            ),
            NavigationDestination(
              icon: const _NavIcon('assets/nav/workshop.png'),
              selectedIcon: const _NavIcon('assets/nav/workshop_selected.png'),
              label: l10n.tr('工坊'),
            ),
            NavigationDestination(
              icon: const _NavIcon('assets/nav/assets.png'),
              selectedIcon: const _NavIcon('assets/nav/assets_selected.png'),
              label: l10n.tr('资产'),
            ),
            NavigationDestination(
              icon: const _NavIcon('assets/nav/settings.png'),
              selectedIcon: const _NavIcon('assets/nav/settings_selected.png'),
              label: l10n.tr('设置'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 底部导航图标：256px 透明立绘等比缩放；选中/未选中用不同表情。
class _NavIcon extends StatelessWidget {
  final String asset;

  const _NavIcon(this.asset);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 38,
      height: 38,
      child: Image.asset(
        asset,
        fit: BoxFit.contain,
        // 38dp 图标按 4x 屏幕解码即可，避免常驻导航栏按 256px 原图占内存。
        cacheWidth: 160,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
