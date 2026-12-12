/// MaterialApp 装配：启动过渡页 + 聊天 / 工坊 / 资产 / 设置 四页导航壳。
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/glass.dart';
import '../features/assets/presentation/assets_page.dart';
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
      home: SplashPage(next: const _MainShell()),
    );
  }
}

/// 主界面壳：四页切换 + 底部导航。
class _MainShell extends ConsumerStatefulWidget {
  const _MainShell();

  @override
  ConsumerState<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<_MainShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // 内置默认桌宠种子（v8）：首次启动解压 APK 内 Haru 入库（幂等）。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ref.read(petModelRepositoryProvider).ensureDefaultModel();
      await ref.read(characterRepositoryProvider).ensureDefaultCharacter();
      await ref.read(stickerRepositoryProvider).ensureDefaultStickers();
      await _maybeShowStarAnnouncement();
    });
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
