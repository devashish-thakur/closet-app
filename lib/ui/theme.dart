import 'package:material_ui/material_ui.dart';

/// Design tokens (same as the design canvas). Colours follow [dark]; the app rebuilds every widget when it flips.
class T {
  static bool dark = false;

  static Color get bg => dark ? const Color(0xFF0E0E11) : const Color(0xFFF4F4F6);
  static Color get card => dark ? const Color(0xFF1A1A1F) : const Color(0xFFFFFFFF);
  static Color get ink => dark ? const Color(0xFFF2F2F5) : const Color(0xFF111114);
  static Color get ink2 => dark ? const Color(0xFFD6D7DD) : const Color(0xFF2E3038);
  static Color get muted => dark ? const Color(0xFF9A9CA6) : const Color(0xFF5E6068);
  static Color get line => dark ? const Color(0xFF2C2C33) : const Color(0xFFE2E2E7);
  static Color get line2 => dark ? const Color(0xFF24242A) : const Color(0xFFECECF0);
  static Color get accent => dark ? const Color(0xFF7B6BFF) : const Color(0xFF4F3BF0);
  static Color get accentSoft => dark ? const Color(0xFF262046) : const Color(0xFFECE9FF);
  static Color get accentInk => dark ? const Color(0xFFD3CCFF) : const Color(0xFF2A1DA0);
  static Color get accentText => dark ? const Color(0xFFB3A8FF) : const Color(0xFF3A28C4);
  static Color get accentOnDark => dark ? const Color(0xFF8B7BFF) : const Color(0xFF8B7BFF);
  static Color get onDark => dark ? const Color(0xFFC9C9D1) : const Color(0xFFC9C9D1);
  static Color get okSoft => dark ? const Color(0xFF10291F) : const Color(0xFFE7F4EE);
  static Color get okInk => dark ? const Color(0xFF7FD9B5) : const Color(0xFF0B5C45);
  static Color get warnSoft => dark ? const Color(0xFF2D2210) : const Color(0xFFFDF0DC);
  static Color get warnInk => dark ? const Color(0xFFF2B866) : const Color(0xFF8A4B00);
  static Color get danger => dark ? const Color(0xFFFF7A50) : const Color(0xFFB23A12);
  static Color get heart => dark ? const Color(0xFFFF6B45) : const Color(0xFFE0552B);
  static Color get greyPill => dark ? const Color(0xFF26262C) : const Color(0xFFEBEBEF);
  static Color get greyPillInk => dark ? const Color(0xFFC4C5CC) : const Color(0xFF4A4C55);
  static Color get border => dark ? const Color(0xFF3A3A42) : const Color(0xFFDADAE0);
  static Color get borderStrong => dark ? const Color(0xFF4A4A54) : const Color(0xFFCFCFD6);
  static Color get divider => dark ? const Color(0xFF2A2A31) : const Color(0xFFE6E6EB);
  static Color get fill => dark ? const Color(0xFF25252C) : const Color(0xFFE8E8EC);
  static Color get hint => dark ? const Color(0xFF7E808A) : const Color(0xFF8E8E99);
  static Color get sand => dark ? const Color(0xFF2B2822) : const Color(0xFFE9E2D6);
  static Color get okBg => dark ? const Color(0xFF12241D) : const Color(0xFFF6FBF8);
  static Color get okLine => dark ? const Color(0xFF1F4034) : const Color(0xFFD4EBDF);
  static Color get dangerLine => dark ? const Color(0xFF5A2A1C) : const Color(0xFFF3C9BC);
  static Color get readBg => dark ? const Color(0xFF141418) : const Color(0xFFFAFAFB);
  static Color get inverse => dark ? const Color(0xFF24242C) : const Color(0xFF111114);
  static Color get primary => dark ? const Color(0xFFF2F2F5) : const Color(0xFF111114);
  static Color get onPrimary => dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF);

  /// Bottom tab bar, slightly see-through.
  static Color get tabBar => dark ? const Color(0xF51A1A1F) : const Color(0xF5FFFFFF);

  static const radius = 22.0;

  static const display = 'SpaceGrotesk';
  static const body = 'Inter';

  static TextStyle d(double size, {Color? color, FontWeight weight = FontWeight.w700}) =>
      TextStyle(fontFamily: display, fontSize: size, fontWeight: weight, color: color ?? ink, letterSpacing: -0.4, height: 1.15);
  static TextStyle get h1 => TextStyle(fontFamily: display, fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: ink, height: 1.12);
  static TextStyle get h2 => TextStyle(fontFamily: display, fontSize: 22, fontWeight: FontWeight.w700, color: ink, height: 1.2);

  /// Small uppercase section label.
  static TextStyle get label => TextStyle(fontFamily: body, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.9, color: muted);
  static TextStyle get h3 => TextStyle(fontFamily: body, fontSize: 16, fontWeight: FontWeight.w600, color: ink);
  static TextStyle get body15 => TextStyle(fontFamily: body, fontSize: 15, color: ink, height: 1.4);
  static TextStyle get small => TextStyle(fontFamily: body, fontSize: 13, color: ink, height: 1.4);
  static TextStyle get smallMuted => TextStyle(fontFamily: body, fontSize: 13, color: muted, height: 1.4);
  static TextStyle get tiny => TextStyle(fontFamily: body, fontSize: 12, color: ink, height: 1.35);
  static TextStyle get tinyMuted => TextStyle(fontFamily: body, fontSize: 12, color: muted, height: 1.35);
  static TextStyle get b14 => TextStyle(fontFamily: body, fontSize: 14, fontWeight: FontWeight.w600, color: ink, height: 1.35);
  static TextStyle get b15 => TextStyle(fontFamily: body, fontSize: 15, fontWeight: FontWeight.w600, color: ink, height: 1.35);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: body,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, primary: accent, surface: card, brightness: dark ? Brightness.dark : Brightness.light),
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: body, bodyColor: ink, displayColor: ink),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        hintStyle: TextStyle(color: hint, fontSize: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? const Color(0xFF2C2C35) : ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        contentTextStyle: const TextStyle(fontFamily: body, fontSize: 14, color: Colors.white),
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent, showDragHandle: true, dragHandleColor: border),
      sliderTheme: SliderThemeData(activeTrackColor: accent, thumbColor: accent),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: TextStyle(fontFamily: display, fontSize: 20, fontWeight: FontWeight.w700, color: ink),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        headerForegroundColor: ink,
        headerHeadlineStyle: TextStyle(fontFamily: display, fontSize: 28, fontWeight: FontWeight.w700, color: ink),
        dividerColor: line,
        todayBorder: BorderSide(color: accent),
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: muted),
        confirmButtonStyle: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
