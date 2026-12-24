import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'layout.dart';

/// Instrument-cluster palette. Surfaces and text switch with brightness through
/// [BikePalette]; accents here stay readable on both.
class BikeColors {
  static const lightBg = Color(0xFFE9ECEF);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightText = Color(0xFF111315);
  static const lightMuted = Color(0xFF565C65);

  static const darkBg = Color(0xFF07090B);
  static const darkSurface = Color(0xFF17191C);
  static const darkText = Color(0xFFFFFFFF);
  static const darkMuted = Color(0xFF9A9DA5);

  /// Signal orange: the needle, the main action and nothing decorative.
  static const primary = Color(0xFFFF5A1F);
  static const reserve = Color(0xFFE5342B);
  static const capsule = Color(0xFF24262A);
  static const capsuleLight = Color(0xFFFFFFFF);

  // Settings tiles
  static const blue = Color(0xFF0A7AFF);
  static const indigo = Color(0xFF5856D6);
  static const green = Color(0xFF2FB457);
  static const gray = Color(0xFF8A8D94);
  static const teal = Color(0xFF2AA5BC);
  static const purple = Color(0xFFA550DB);
  static const primaryLightBar = Color(0xFF9CCBFF);
  static const success = Color(0xFF248A3D);
  static const activeGreen = Color(0xFF34C759);
  static const warning = Color(0xFFC93400);
  static const danger = Color(0xFFD70015);

  static const orange = Color(0xFFFF9F43);
  static const red = Color(0xFFE5342B);
}

/// Brightness-aware colours: `context.palette.muted`.
class BikePalette {
  final bool isDark;
  const BikePalette(this.isDark);

  Color get bg => isDark ? BikeColors.darkBg : BikeColors.lightBg;
  Color get surface =>
      isDark ? BikeColors.darkSurface : BikeColors.lightSurface;

  /// Panels lying on a photo or a map.
  Color get glass => surface.withValues(alpha: isDark ? .9 : .93);
  Color get text => isDark ? BikeColors.darkText : BikeColors.lightText;
  Color get muted => isDark ? BikeColors.darkMuted : BikeColors.lightMuted;
  Color get separator =>
      isDark ? const Color(0xFF26282C) : const Color(0xFFDFE1E5);
  Color get fill => isDark ? const Color(0xFF22262B) : const Color(0xFFDFE3E7);
  Color get track => isDark ? const Color(0xFF2A2F36) : const Color(0xFFD5D9DE);
  Color get accent =>
      isDark ? const Color(0xFFFF6A33) : const Color(0xFFC93C08);
  Color get success => isDark ? const Color(0xFF30D158) : BikeColors.success;
  Color get warning => isDark ? const Color(0xFFFF9F0A) : BikeColors.warning;
  Color get danger => isDark ? const Color(0xFFFF6961) : BikeColors.danger;

  /// Green for a gain, red for a loss, plain for nothing.
  Color? money(num? paise) => paise == null || paise == 0
      ? null
      : paise > 0
          ? success
          : danger;

  /// Soft tinted background for callouts in the given accent.
  Color tint(Color c) => c.withValues(alpha: isDark ? 0.22 : 0.12);
}

extension BikePaletteX on BuildContext {
  BikePalette get palette =>
      BikePalette(Theme.of(this).brightness == Brightness.dark);
}

class BikeTheme {
  static const fontFamily = 'Inter';

  /// For the letters that Inter does not have. A phone has its own font for
  /// them; this name is known only where the booklet's pictures are drawn.
  static const fontFamilyFallback = ['BookIndic', 'BookArabic'];

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final p = BikePalette(b == Brightness.dark);
    const primaryTint = BikeColors.primary;
    final radius = BorderRadius.circular(16);
    const buttonText = TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: Type.body,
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
            fontFamilyFallback: fontFamilyFallback,
            fontSize: size,
            fontWeight: w,
            letterSpacing: spacing,
            color: p.text);

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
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
          textStyle: cup(Type.heading, FontWeight.w400),
          actionTextStyle:
              cup(Type.heading, FontWeight.w400).copyWith(color: p.accent),
          navActionTextStyle:
              cup(Type.heading, FontWeight.w400).copyWith(color: p.accent),
          navTitleTextStyle: cup(Type.heading, FontWeight.w600),
          navLargeTitleTextStyle: cup(Type.title, FontWeight.w700, -1.0),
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
        titleTextStyle: cup(Type.body, FontWeight.w500, -0.3),
        subtitleTextStyle: cup(Type.small, FontWeight.w400, -0.1)
            .copyWith(color: p.muted, height: 1.35),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        labelStyle: TextStyle(fontSize: Type.label, color: p.muted),
        floatingLabelStyle: TextStyle(color: p.muted),
        // An underline shape keeps the floating label inside the field.
        border: UnderlineInputBorder(
            borderRadius: radius, borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BikeColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, Touch.button),
          shape: const StadiumBorder(),
          textStyle: buttonText.copyWith(
              fontSize: Type.heading, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, Touch.second),
          foregroundColor: p.text,
          backgroundColor: p.surface,
          side: BorderSide(
              color:
                  p.isDark ? const Color(0xFF34383E) : const Color(0xFFD9DCE0)),
          shape: const StadiumBorder(),
          textStyle: buttonText.copyWith(fontSize: Type.label),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          textStyle: buttonText.copyWith(fontSize: Type.label),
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
        backgroundColor: p.surface,
        selectedColor: Color.alphaBlend(p.tint(primaryTint), p.surface),
        side: BorderSide(
            color:
                p.isDark ? const Color(0xFF34383E) : const Color(0xFFD9DCE0)),
        labelStyle: TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: fontFamilyFallback,
            fontSize: Type.caption,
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
