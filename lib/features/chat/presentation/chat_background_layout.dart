/// 会话背景板的显示区域：顶栏之下、输入栏之上。
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart' show EdgeInsets, kToolbarHeight;

/// 屏幕坐标中的背景板矩形。
///
/// [padding] 用 `MediaQuery.paddingOf(context)`；[inputBarHeight] 是键盘
/// 收起时测得的输入栏总高度（含 SafeArea）。键盘弹出时不要更新它，
/// 背景才不会跟着 body 一起缩放或移动。
Rect chatBackgroundRect({
  required Size screen,
  required EdgeInsets padding,
  required double inputBarHeight,
}) {
  final top = padding.top + kToolbarHeight;
  final bottom = math.max(top, screen.height - inputBarHeight);
  return Rect.fromLTRB(0, top, screen.width, bottom);
}

/// 背景板显示区域的宽高比，用于设置背景时的裁剪框，避免 cover 二次裁切。
double chatBackgroundAspectRatio({
  required Size screen,
  required EdgeInsets padding,
  required double inputBarHeight,
}) {
  final rect = chatBackgroundRect(
    screen: screen,
    padding: padding,
    inputBarHeight: inputBarHeight,
  );
  return rect.height <= 0
      ? screen.width / screen.height
      : rect.width / rect.height;
}
