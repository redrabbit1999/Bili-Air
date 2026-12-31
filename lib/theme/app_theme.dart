import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

// 配置应用使用的深色主题和文字样式。

class AppTheme {
  static const double pageTitleSize = 14;
  // 字号用途：captionSize 辅助文字、sectionTitleSize 小节标题、bodySize 正文。
  static const double captionSize = 11;
  static const double sectionTitleSize = 13;
  static const double bodySize = 12;

  static const _w = AppColors.white,
      _b = AppColors.black,
      _g = AppColors.darkGrey;

  static final TextTheme _textTheme = () {
    final base = Typography.englishLike2021
        .merge(ThemeData.dark().textTheme)
        .apply(bodyColor: AppColors.white, displayColor: AppColors.white);
    final medium = base.bodyMedium?.copyWith(
      fontSize: bodySize,
      fontWeight: FontWeight.w400,
    );
    final small = base.bodySmall?.copyWith(
      fontSize: captionSize,
      fontWeight: FontWeight.w400,
    );
    return TextTheme(
      displayLarge: medium,
      displayMedium: medium,
      displaySmall: medium,
      headlineLarge: medium,
      headlineMedium: medium,
      headlineSmall: medium,
      titleLarge: medium,
      titleMedium: medium,
      titleSmall: small,
      bodyLarge: medium,
      bodyMedium: medium,
      bodySmall: small,
      labelLarge: medium,
      labelMedium: small,
      labelSmall: small,
    );
  }();

  static const ColorScheme _scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: _w,
    onPrimary: _b,
    primaryContainer: _g,
    onPrimaryContainer: _w,
    primaryFixedDim: _g,
    onPrimaryFixedVariant: _w,
    secondary: _w,
    onSecondary: _b,
    secondaryContainer: _g,
    onSecondaryContainer: _w,
    secondaryFixedDim: _g,
    onSecondaryFixedVariant: _w,
    tertiaryContainer: _g,
    onTertiaryContainer: _w,
    tertiaryFixedDim: _g,
    onTertiaryFixedVariant: _w,
    error: _w,
    onError: _b,
    errorContainer: _g,
    onErrorContainer: _w,
    surface: _b,
    onSurface: _w,
    surfaceBright: _g,
    surfaceContainer: _g,
    surfaceContainerHigh: _g,
    surfaceContainerHighest: _g,
    outlineVariant: _g,
    surfaceTint: _b,
  );

  static final ThemeData dark = ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.black,
    colorScheme: _scheme,
    textTheme: _textTheme,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const CupertinoPageTransitionsBuilder(),
      },
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.black,
      scrolledUnderElevation: 0,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: AppColors.white),
    ),
    scrollbarTheme: const ScrollbarThemeData(
      thickness: WidgetStatePropertyAll<double>(3),
      radius: Radius.circular(1.5),
      crossAxisMargin: 2,
      minThumbLength: 36,
    ),
  );
}
