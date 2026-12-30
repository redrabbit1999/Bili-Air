import 'package:material_ui/material_ui.dart';

// 定义应用共享的基础颜色。

/// 基础调色板；主题和组件统一从这里引用颜色。
abstract final class AppColors {
  static const black = Colors.black;
  static const white = Colors.white;
  static const darkGrey = Color(0xFF121212);

  // 弱状态（已订阅按钮、排序未选中项）：深灰底、次级文字、白色悬浮叠加，无边框。
  static const mutedBackground = darkGrey;
  static const mutedForeground = Color(0xB8FFFFFF);
  static const mutedOverlay = Color(0x14FFFFFF);

  // 订阅按钮：未订阅为强主操作。
  static const subscribeBackground = white;
  static const subscribeForeground = black;
  static const subscribePressed = Color(0xFFE0E0E0);

  // 次要元信息文字。
  static const secondaryText = Color(0xA3FFFFFF);

  // 顶部导航栏：未选中为白色，选中项与指示线为荧光绿。
  static const navigationSelected = Color(0xFF39FF14);

  // 播放器控件：透明控件直叠画面并配轻量渐变托底；设置菜单、浮层与滑块等仍使用纯实色深灰，无任何透明或毛玻璃；底栏与悬浮按钮仅图标随状态变色、无背景底色。
  static const playerMenuSurface = darkGrey;
  static const playerBorder = Color(0x29FFFFFF);
  static const playerOverlay = Color(0xFF2E2E2E);
  static const playerSecondaryText = Color(0xCCFFFFFF);
  static const playerDisabled = Color(0x61FFFFFF);
  // 播放进度条：已播段沿用导航荧光绿，缓冲段约 60% 白，未缓冲段约 32% 白，圆点保持纯白。
  static const playerSliderActive = navigationSelected;
  static const playerSliderBuffered = Color(0x99FFFFFF);
  static const playerSliderInactive = Color(0x52FFFFFF);
}
