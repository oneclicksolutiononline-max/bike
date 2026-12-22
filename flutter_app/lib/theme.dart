import 'package:flutter/material.dart';

/// Exact Design System matched to the owner's chosen 3-screen reference:
/// - Light Home & Reports: crisp cool white (#F4F7FC) + royal cobalt (#1748C9)
/// - Ride Active Cockpit: deep midnight navy (#0C121E) + elevated card (#151E2E) + ice-blue CTA (#B7CEFF)
class BikeColors {
  // Light
  static const lightBg = Color(0xFFF4F7FC);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurfaceAlt = Color(0xFFEDF2F9);
  static const lightHeroStart = Color(0xFFF1F6FF);
  static const lightHeroEnd = Color(0xFFDCE7FB);
  static const lightBorder = Color(0xFFE4ECF5);
  static const lightText = Color(0xFF0F172A);
  static const lightMuted = Color(0xFF64748B);

  // Dark (Ride Active & Dark Mode)
  static const darkBg = Color(0xFF0C121E);
  static const darkSurface = Color(0xFF151E2E);
  static const darkSurfaceAlt = Color(0xFF1C273B);
  static const darkBorder = Color(0xFF24324A);
  static const darkText = Color(0xFFF4F7FC);
  static const darkMuted = Color(0xFF94A3B8);
  static const darkEndRideBg = Color(0xFFB7CEFF);
  static const darkEndRideFg = Color(0xFF0F1D3A);

  // Brand & Status
  static const primary = Color(0xFF1748C9);
  static const primaryLightBar = Color(0xFFAFC8FF);
  static const primarySoft = Color(0xFFEBF1FF);
  static const success = Color(0xFF118A56);
  static const successSoft = Color(0xFFE6F6EE);
  static const activeGreen = Color(0xFF22C55E);
  static const warning = Color(0xFFA15C00);
  static const warningSoft = Color(0xFFFFF3DC);
  static const danger = Color(0xFFDC2626);
  // Shared aliases for modals and PIN unlock screen
  static const cockpit = darkBg;
  static const primaryDark = darkEndRideBg;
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
          borderRadius: BorderRadius.circular(20),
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
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BikeColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle:
              const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: BikeColors.lightText,
          backgroundColor: BikeColors.lightSurface,
          side: const BorderSide(color: BikeColors.lightBorder, width: 1.2),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: BikeColors.darkEndRideBg,
      brightness: Brightness.dark,
      primary: BikeColors.darkEndRideBg,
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
          borderRadius: BorderRadius.circular(20),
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
          borderSide:
              const BorderSide(color: BikeColors.darkEndRideBg, width: 1.6),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BikeColors.darkEndRideBg,
          foregroundColor: BikeColors.darkEndRideFg,
          minimumSize: const Size.fromHeight(52),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle:
              const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          foregroundColor: BikeColors.darkText,
          backgroundColor: BikeColors.darkSurface,
          side: const BorderSide(color: BikeColors.darkBorder, width: 1.2),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle:
              const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
