/// 启动过渡页：深空渐变底 + 角色立绘 + 标语 + 工作室署名。
///
/// 展示约 2 秒后自动进入主界面；任意点按可跳过。
library;

import 'package:ai_roleplay_chat/l10n/app_text.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

class SplashPage extends StatefulWidget {
  /// 过渡结束后进入的主界面。
  final Widget next;

  /// 自动跳转延时（默认 2.2 秒，测试可调短）。
  final Duration duration;

  const SplashPage({
    super.key,
    required this.next,
    this.duration = const Duration(milliseconds: 2200),
  });

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  Timer? _timer;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _go);
  }

  void _go() {
    if (_navigated || !mounted) return;
    _navigated = true;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => widget.next));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 立绘按屏幕高度自适应放大（约屏高一半，最大 420dp），窄屏按 78% 宽收敛。
    final screen = MediaQuery.sizeOf(context);
    final artHeight = (screen.height * 0.5).clamp(260.0, 420.0).toDouble();
    final artWidth = math.min(artHeight * 2 / 3, screen.width * 0.78);
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _go,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0B0A18), Color(0xFF1B1440), Color(0xFF0D0B1E)],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 3),
                // 角色立绘 + 霓虹光晕（2:3 竖图，静态展示不闪烁）。
                Container(
                  width: artWidth,
                  height: artHeight,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: BrandColors.violet.withValues(alpha: 0.45),
                        blurRadius: 56,
                        spreadRadius: 6,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Image.asset(
                      'assets/branding/splash_character.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.favorite, size: 96),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const AppText(
                  '心语',
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 10,
                    color: BrandColors.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                AppText(
                  '让每一次对话，都怦然心动',
                  style: TextStyle(
                    fontSize: 14,
                    letterSpacing: 4,
                    color: BrandColors.cyan.withValues(alpha: 0.9),
                  ),
                ),
                const Spacer(flex: 4),
                // 底部署名：工作室 + logo。
                Opacity(
                  opacity: 0.85,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/branding/sigborn_logo.png',
                        width: 34,
                        height: 34,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.bolt,
                          size: 20,
                          color: BrandColors.muted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const AppText(
                        '由奇点重现工作室制作',
                        style: TextStyle(
                          fontSize: 12,
                          letterSpacing: 2,
                          color: BrandColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
