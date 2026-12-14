import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:sales_app/theme/app_palette.dart";

class AppTheme {
  AppTheme._();

  /// System bars follow the app's own surfaces.
  ///
  /// Without this, Android keeps the platform default (a light status-bar
  /// scrim and dark icons) which draws a pale band above our dark AppBar.
  /// Setting the style as the app-level default means every screen —
  /// login, chat, dialogs — gets the same treatment with no per-screen
  /// `AnnotatedRegion`.
  static const SystemUiOverlayStyle systemUiOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: AppPalette.background,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarDividerColor: AppPalette.border,
  );

  static ThemeData build() {
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppPalette.brandBlue,
      onPrimary: Colors.white,
      secondary: AppPalette.brandCyan,
      onSecondary: Colors.white,
      tertiary: AppPalette.brandCyanText,
      onTertiary: Colors.black,
      error: AppPalette.danger,
      onError: Colors.white,
      surface: AppPalette.surfaceElevated,
      onSurface: AppPalette.textPrimary,
      surfaceContainerHighest: AppPalette.surfaceElevated,
      onSurfaceVariant: AppPalette.textSecondary,
      outline: AppPalette.border,
      outlineVariant: AppPalette.borderStrong,
      shadow: Colors.black,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppPalette.background,
      canvasColor: AppPalette.background,
      dividerColor: AppPalette.border,
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: AppPalette.surface,
        foregroundColor: AppPalette.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: Border(bottom: BorderSide(color: AppPalette.border, width: 1)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppPalette.surface,
        surfaceTintColor: AppPalette.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppPalette.surfaceElevated,
        surfaceTintColor: AppPalette.surfaceHover,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppPalette.surfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: AppPalette.borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: AppPalette.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: AppPalette.brandBlue, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: AppPalette.danger),
        ),
        labelStyle: TextStyle(color: AppPalette.textMuted),
        hintStyle: TextStyle(color: AppPalette.textSubtle),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppPalette.brandBlue;
          }
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(Colors.white),
        side: const BorderSide(color: AppPalette.borderStrong, width: 1.4),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppPalette.brandBlue,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppPalette.surfaceHover,
          disabledForegroundColor: AppPalette.textSubtle,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppPalette.brandBlue,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppPalette.textPrimary,
          side: const BorderSide(color: AppPalette.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppPalette.brandCyanText),
      ),
      iconTheme: const IconThemeData(color: AppPalette.textSecondary),
      chipTheme: const ChipThemeData(
        backgroundColor: AppPalette.surfaceElevated,
        selectedColor: AppPalette.brandBlueSoft,
        labelStyle: TextStyle(color: AppPalette.textPrimary),
        side: BorderSide(color: AppPalette.borderStrong),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: AppPalette.surfaceElevated,
        contentTextStyle: TextStyle(color: AppPalette.textPrimary),
        actionTextColor: AppPalette.brandCyanText,
        behavior: SnackBarBehavior.floating,
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: AppPalette.textPrimary),
        bodyMedium: TextStyle(color: AppPalette.textPrimary),
        bodySmall: TextStyle(color: AppPalette.textSecondary),
        titleLarge: TextStyle(
          color: AppPalette.textPrimary,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(color: AppPalette.textPrimary),
        titleSmall: TextStyle(color: AppPalette.textMuted),
        labelLarge: TextStyle(color: AppPalette.textPrimary),
        labelMedium: TextStyle(color: AppPalette.textPrimary),
        labelSmall: TextStyle(color: AppPalette.textMuted),
      ),
    );
  }

  /// Logo / brand glyph gradient — copied byte-for-byte from the Admin
  /// Web sidebar brand gradient (`from-blue-600 to-cyan-500`).
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2563EB), Color(0xFF06B6D4)],
  );
}
