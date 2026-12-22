import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// iOS-style system palette. Surfaces and text switch with brightness through
/// [BikePalette]; accents here stay readable on both.
class BikeColors {
  static const lightBg = Color(0xFFF2F2F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightText = Color(0xFF000000);
  static const lightMuted = Color(0xFF6C6C70);

  static const darkBg = Color(0xFF000000);
  static const darkSurface = Color(0xFF1C1C1E);
  static const darkText = Color(0xFFFFFFFF);
  static const darkMuted = Color(0xFF98989F);

  static const primary = Color(0xFF007AFF);
  static const primaryLightBar = Color(0xFF9CCBFF);
  static const success = Color(0xFF248A3D);
  static const activeGreen = Color(0xFF34C759);
  static const warning = Color(0xFFC93400);
  static const danger = Color(0xFFD70015);

  // Icon tile backgrounds
  static const orange = Color(0xFFFF9500);
  static const red = Color(0xFFFF3B30);
  static const indigo = Color(0xFF5856D6);
  static const purple = Color(0xFFAF52DE);
  static const teal = Color(0xFF30B0C7);
  static const gray = Color(0xFF8E8E93);
}

/// Brightness-aware colours: `context.palette.muted`.
class BikePalette {
  final bool isDark;
  const BikePalette(this.isDark);

  Color get bg => isDark ? BikeColors.darkBg : BikeColors.lightBg;
  Color get surface =>
      isDark ? BikeColors.darkSurface : BikeColors.lightSurface;
  Color get text => isDark ? BikeColors.darkText : BikeColors.lightText;
  Color get muted => isDark ? BikeColors.darkMuted : BikeColors.lightMuted;
  Color get separator =>
      isDark ? const Color(0xFF38383A) : const Color(0xFFD9D9DE);
  Color get fill => isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE9E9EE);
  Color get accent =>
      isDark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);
  Color get success => isDark ? const Color(0xFF30D158) : BikeColors.success;
  Color get warning => isDark ? const Color(0xFFFF9F0A) : BikeColors.warning;
  Color get danger => isDark ? const Color(0xFFFF6961) : BikeColors.danger;

  /// Soft tinted background for callouts in the given accent.
  Color tint(Color c) => c.withValues(alpha: isDark ? 0.22 : 0.12);
}

extension BikePaletteX on BuildContext {
  BikePalette get palette =>
      BikePalette(Theme.of(this).brightness == Brightness.dark);
}

class BikeTheme {
  static const fontFamily = 'Inter';

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final p = BikePalette(b == Brightness.dark);
    final radius = BorderRadius.circular(12);
    final buttonShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    const buttonText = TextStyle(
        fontFamily: fontFamily,
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3);

    final scheme = ColorScheme.fromSeed(
      seedColor: BikeColors.primary,
      brightness: b,
      primary: p.accent,
      onPrimary: Colors.white,
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.muted,
      error: p.danger,
    );

    TextStyle cup(double size, FontWeight w, [double spacing = -0.4]) =>
        TextStyle(
            fontFamily: fontFamily,
            fontSize: size,
            fontWeight: w,
            letterSpacing: spacing,
            color: p.text);

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      splashFactory: NoSplash.splashFactory,
      // Material's default tracking is too loose for Inter.
      textTheme: const TextTheme(
        bodyLarge: TextStyle(letterSpacing: -0.2),
        bodyMedium: TextStyle(letterSpacing: -0.1),
        bodySmall: TextStyle(letterSpacing: 0),
      ),
      dividerTheme:
          DividerThemeData(color: p.separator, thickness: 0.5, space: 0.5),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: b,
        primaryColor: p.accent,
        scaffoldBackgroundColor: p.bg,
        barBackgroundColor: p.bg.withValues(alpha: 0.85),
        textTheme: CupertinoTextThemeData(
          primaryColor: p.accent,
          textStyle: cup(17, FontWeight.w400),
          actionTextStyle: cup(17, FontWeight.w400).copyWith(color: p.accent),
          navActionTextStyle:
              cup(17, FontWeight.w400).copyWith(color: p.accent),
          navTitleTextStyle: cup(17, FontWeight.w600),
          navLargeTitleTextStyle: cup(32, FontWeight.w700, -1.0),
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      listTileTheme: ListTileThemeData(
        titleTextStyle: cup(16, FontWeight.w500, -0.3),
        subtitleTextStyle: cup(13.5, FontWeight.w400, -0.1)
            .copyWith(color: p.muted, height: 1.35),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.fill,
        labelStyle: TextStyle(fontSize: 14.5, color: p.muted),
        floatingLabelStyle: TextStyle(color: p.muted),
        // An underline shape keeps the floating label inside the field.
        border: UnderlineInputBorder(
            borderRadius: radius, borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 52),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 50),
          foregroundColor: p.accent,
          backgroundColor: p.tint(p.accent),
          side: BorderSide.none,
          shape: buttonShape,
          textStyle: buttonText.copyWith(fontSize: 15.5),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: buttonText.copyWith(fontSize: 15.5),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? BikeColors.activeGreen : p.fill),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.fill,
        side: BorderSide.none,
        labelStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: p.text),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
      ),
      progressIndicatorTheme:
          ProgressIndicatorThemeData(color: p.accent, linearTrackColor: p.fill),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
  }
}
