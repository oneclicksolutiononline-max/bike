import 'package:flutter/material.dart';

/// Distinct Automotive Cockpit-Inspired Native Theme (Light + OLED Dark)
class BikeColors {
  // Light
  static const lightBg = Color(0xFFF3F5F9);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceAlt = Color(0xFFEAEFF7);
  static const lightBorder = Color(0xFFDCE3EE);
  static const lightText = Color(0xFF0C1524);
  static const lightMuted = Color(0xFF56657D);

  // OLED Dark
  static const darkBg = Color(0xFF070B12);
  static const darkSurface = Color(0xFF101826);
  static const darkSurfaceAlt = Color(0xFF182235);
  static const darkBorder = Color(0xFF233049);
  static const darkText = Color(0xFFF4F7FC);
  static const darkMuted = Color(0xFF9EB0CC);

  // Signature Accents
  static const primary = Color(0xFF295BFF);
  static const primaryDark = Color(0xFF6B93FF);
  static const cockpit = Color(0xFF0C1524);
  static const success = Color(0xFF0D9468);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFDC2626);
}

class BikeTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: BikeColors.primary,
      brightness: Brightness.light,
      primary: BikeColors.primary,
      surface: BikeColors.lightSurface,
      error: BikeColors.danger,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: BikeColors.lightBg,
      cardTheme: CardThemeData(
        color: BikeColors.lightSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: BikeColors.lightBorder, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: BikeColors.lightBg,
        foregroundColor: BikeColors.lightText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BikeColors.lightSurfaceAlt,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: BikeColors.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BikeColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: BikeColors.lightBorder, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: BikeColors.primaryDark,
      brightness: Brightness.dark,
      primary: BikeColors.primaryDark,
      surface: BikeColors.darkSurface,
      error: const Color(0xFFFF6B7A),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: BikeColors.darkBg,
      cardTheme: CardThemeData(
        color: BikeColors.darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: BikeColors.darkBorder, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: BikeColors.darkBg,
        foregroundColor: BikeColors.darkText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BikeColors.darkSurfaceAlt,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: BikeColors.primaryDark, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BikeColors.primaryDark,
          foregroundColor: BikeColors.darkBg,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: BikeColors.darkBorder, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
