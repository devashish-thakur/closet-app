import 'package:material_ui/material_ui.dart';

/// Design tokens (same as the design canvas).
class T {
  static const bg = Color(0xFFF4F4F6);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF111114);
  static const ink2 = Color(0xFF2E3038);
  static const muted = Color(0xFF5E6068);
  static const line = Color(0xFFE2E2E7);
  static const line2 = Color(0xFFECECF0);
  static const accent = Color(0xFF4F3BF0);
  static const accentSoft = Color(0xFFECE9FF);
  static const accentInk = Color(0xFF2A1DA0);
  static const accentText = Color(0xFF3A28C4);
  static const accentOnDark = Color(0xFF8B7BFF);
  static const onDark = Color(0xFFC9C9D1);
  static const okSoft = Color(0xFFE7F4EE);
  static const okInk = Color(0xFF0B5C45);
  static const warnSoft = Color(0xFFFDF0DC);
  static const warnInk = Color(0xFF8A4B00);
  static const danger = Color(0xFFB23A12);
  static const heart = Color(0xFFE0552B);
  static const greyPill = Color(0xFFEBEBEF);
  static const greyPillInk = Color(0xFF4A4C55);
  static const radius = 22.0;

  static const display = 'SpaceGrotesk';
  static const body = 'Inter';

  static TextStyle d(double size, {Color color = ink, FontWeight weight = FontWeight.w700}) =>
      TextStyle(fontFamily: display, fontSize: size, fontWeight: weight, color: color, letterSpacing: -0.4, height: 1.15);
  static const h1 = TextStyle(fontFamily: display, fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: ink, height: 1.12);
  static const h2 = TextStyle(fontFamily: display, fontSize: 22, fontWeight: FontWeight.w700, color: ink, height: 1.2);

  /// Small uppercase section label.
  static const label = TextStyle(fontFamily: body, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.9, color: muted);
  static const h3 = TextStyle(fontFamily: body, fontSize: 16, fontWeight: FontWeight.w600, color: ink);
  static const body15 = TextStyle(fontFamily: body, fontSize: 15, color: ink, height: 1.4);
  static const small = TextStyle(fontFamily: body, fontSize: 13, color: ink, height: 1.4);
  static const smallMuted = TextStyle(fontFamily: body, fontSize: 13, color: muted, height: 1.4);
  static const tiny = TextStyle(fontFamily: body, fontSize: 12, color: ink, height: 1.35);
  static const tinyMuted = TextStyle(fontFamily: body, fontSize: 12, color: muted, height: 1.35);
  static const b14 = TextStyle(fontFamily: body, fontSize: 14, fontWeight: FontWeight.w600, color: ink, height: 1.35);
  static const b15 = TextStyle(fontFamily: body, fontSize: 15, fontWeight: FontWeight.w600, color: ink, height: 1.35);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: body,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, primary: accent, surface: card, brightness: Brightness.light),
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
        hintStyle: const TextStyle(color: Color(0xFF8E8E99), fontSize: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDADAE0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDADAE0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accent, width: 2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        contentTextStyle: const TextStyle(fontFamily: body, fontSize: 14, color: Colors.white),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: Color(0xFFDADAE0),
      ),
      sliderTheme: const SliderThemeData(activeTrackColor: accent, thumbColor: accent),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
    );
  }
}
