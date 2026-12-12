/// 会话背景板显示区域：顶栏之下、输入栏之上，键盘收起高度固定。
library;

import 'dart:ui';

import 'package:ai_roleplay_chat/features/chat/presentation/chat_background_layout.dart';
import 'package:flutter/material.dart' show EdgeInsets, kToolbarHeight;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const screen = Size(400, 800);
  const padding = EdgeInsets.only(top: 24, bottom: 34);
  const inputBarHeight = 116.0;

  test('背景板顶边在 AppBar 之下、底边在输入栏之上', () {
    final rect = chatBackgroundRect(
      screen: screen,
      padding: padding,
      inputBarHeight: inputBarHeight,
    );
    expect(rect.left, 0);
    expect(rect.right, screen.width);
    expect(rect.top, padding.top + kToolbarHeight);
    expect(rect.bottom, screen.height - inputBarHeight);
  });

  test('只有输入栏高度变化才移动底边，顶边始终固定', () {
    final base = chatBackgroundRect(
      screen: screen,
      padding: padding,
      inputBarHeight: inputBarHeight,
    );
    final taller = chatBackgroundRect(
      screen: screen,
      padding: padding,
      inputBarHeight: inputBarHeight + 64,
    );
    // 键盘弹起时不再更新输入栏高度，矩形因此与收起时一致（base == 自身）；
    // 只有输入栏真的变高（如图片预览条）才收紧底边，顶边不动。
    expect(taller.top, base.top);
    expect(taller.bottom, base.bottom - 64);
  });

  test('设置背景的裁剪比例与显示区域一致', () {
    final rect = chatBackgroundRect(
      screen: screen,
      padding: padding,
      inputBarHeight: inputBarHeight,
    );
    final ratio = chatBackgroundAspectRatio(
      screen: screen,
      padding: padding,
      inputBarHeight: inputBarHeight,
    );
    expect(ratio, closeTo(rect.width / rect.height, 1e-9));
  });

  test('输入栏高到挤占全部区域时回退屏幕比例，不产生负高度', () {
    final rect = chatBackgroundRect(
      screen: screen,
      padding: padding,
      inputBarHeight: screen.height,
    );
    expect(rect.height, 0);
    final ratio = chatBackgroundAspectRatio(
      screen: screen,
      padding: padding,
      inputBarHeight: screen.height,
    );
    expect(ratio, closeTo(screen.width / screen.height, 1e-9));
  });
}
