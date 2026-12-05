import 'package:flutter/material.dart';
import 'ui_spacing.dart';

/// 앱 전역의 색상과 컴포넌트 스타일. 사진 원본의 색상에는 영향을 주지 않는다.
class SwipeTheme {
  static const forest = Color(0xff123c32);
  static const mint = Color(0xffa9ebc9);

  static ThemeData build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff167652),
      brightness: brightness,
    ).copyWith(
      primary: dark ? const Color(0xff9de4bd) : const Color(0xff126748),
      onPrimary: dark ? const Color(0xff083d2a) : Colors.white,
      primaryContainer: dark ? const Color(0xff214b3b) : const Color(0xffdcf4e5),
      onPrimaryContainer: dark ? const Color(0xffc5f7d9) : const Color(0xff154831),
      surface: dark ? const Color(0xff1a2823) : Colors.white,
      onSurface: dark ? const Color(0xffedf5ef) : const Color(0xff172820),
      surfaceContainerHighest: dark ? const Color(0xff293a32) : const Color(0xffe8eee8),
      onSurfaceVariant: dark ? const Color(0xffb8c8be) : const Color(0xff53645b),
      outlineVariant: dark ? const Color(0xff384b40) : const Color(0xffe0e8e1),
      error: dark ? const Color(0xffffb4ab) : const Color(0xffbd343d),
      onError: dark ? const Color(0xff620f13) : Colors.white,
      errorContainer: dark ? const Color(0xff49282b) : const Color(0xffffe5e5),
      onErrorContainer: dark ? const Color(0xffffc9c7) : const Color(0xff8f202d),
    );
    final background = dark ? const Color(0xff101c17) : const Color(0xfff5f6f2);
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      brightness: brightness,
    );
    final text = base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800, letterSpacing: -1,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.35),
    );
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarThemeData(
        backgroundColor: background,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
        toolbarHeight: 58,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: UiSpace.md),
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: buttonShape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: buttonShape,
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: text.labelLarge),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => text.labelSmall?.copyWith(
            color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UiSpace.radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: UiSpace.lg, vertical: UiSpace.xs),
        minTileHeight: 56,
        horizontalTitleGap: UiSpace.md,
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: text.titleSmall?.copyWith(color: scheme.onSurface),
        subtitleTextStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        linearMinHeight: 6,
      ),

    );
  }
}
