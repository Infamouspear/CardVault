import 'package:flutter/material.dart';

abstract final class VaultColors {
  static const background = Color(0xFF101214),
      sidebar = Color(0xFF17191B),
      surface = Color(0xFF202326);
  static const gold = Color(0xFFC9A66B), hoverGold = Color(0xFFE0C38B);
  static const text = Color(0xFFF2EEE5),
      muted = Color(0xFFA5A6A8),
      border = Color(0xFF393735);
  static const common = Color(0xFF84909B),
      uncommon = Color(0xFFAEB9C4),
      rare = Color(0xFFD5B65C),
      mythic = Color(0xFFC87542),
      foil = Color(0xFF9B8BD0),
      land = Color(0xFF83AF91),
      token = Color(0xFF95A7C2);
  static const success = Color(0xFF68B596),
      warning = Color(0xFFE0AC58),
      error = Color(0xFFD87575);
  static const rarities = [common, uncommon, rare, mythic, foil, land, token];
}

TextStyle displayStyle(double size) => TextStyle(
  fontFamily: 'CormorantGaramond',
  fontFamilyFallback: const ['Noto Serif', 'serif'],
  fontSize: size,
  color: VaultColors.text,
  height: 1.2,
);
ThemeData collectorTheme() {
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
    borderSide: BorderSide(color: VaultColors.border),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: VaultColors.background,
    colorScheme: const ColorScheme.dark(
      primary: VaultColors.gold,
      onPrimary: VaultColors.background,
      secondary: VaultColors.hoverGold,
      surface: VaultColors.surface,
      onSurface: VaultColors.text,
      onSurfaceVariant: VaultColors.muted,
      outline: VaultColors.border,
      error: VaultColors.error,
      onError: VaultColors.background,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: VaultColors.sidebar,
      foregroundColor: VaultColors.text,
      scrolledUnderElevation: 0,
    ),
    cardTheme: const CardThemeData(
      color: VaultColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
        side: BorderSide(color: VaultColors.border),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: VaultColors.sidebar,
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        borderSide: BorderSide(color: VaultColors.gold, width: 2),
      ),
      labelStyle: TextStyle(color: VaultColors.muted),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: VaultColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: VaultColors.sidebar,
      indicatorColor: VaultColors.border,
    ),
    dividerTheme: const DividerThemeData(color: VaultColors.border, space: 1),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: VaultColors.surface,
      contentTextStyle: TextStyle(color: VaultColors.text),
      behavior: SnackBarBehavior.floating,
    ),
    tooltipTheme: const TooltipThemeData(preferBelow: false),
  );
}
