import 'package:material_ui/material_ui.dart';

/// Design tokens (same as the design canvas).
class T {
  static const bg = Color(0xFFF5F1EA);
  static const card = Color(0xFFFFFDF9);
  static const ink = Color(0xFF1A1714);
  static const ink2 = Color(0xFF3A342E);
  static const muted = Color(0xFF6B645C);
  static const line = Color(0xFFE4DDD2);
  static const line2 = Color(0xFFE4DDD2);
  static const accent = Color(0xFFB4472B);
  static const accentSoft = Color(0xFFF6E3DA);
  static const accentInk = Color(0xFF7A2A16);
  static const accentText = Color(0xFF7A2A16);
  static const accentOnDark = Color(0xFFD9714F);
  static const onDark = Color(0xFFCFC7BC);
  static const okSoft = Color(0xFFE4EFE6);
  static const okInk = Color(0xFF2F5D3A);
  static const warnSoft = Color(0xFFF8EAD0);
  static const warnInk = Color(0xFF7A4B0B);
  static const danger = Color(0xFF9C2F1B);
  static const heart = Color(0xFFB4472B);
  static const greyPill = Color(0xFFEFE9DF);
  static const greyPillInk = Color(0xFF4F4943);
  static const radius = 18.0;

  static const display = 'Fraunces';
  static const body = 'Inter';

  static TextStyle d(double size, {Color color = ink, FontWeight weight = FontWeight.w600}) =>
      TextStyle(fontFamily: display, fontSize: size, fontWeight: weight, color: color, letterSpacing: -0.2, height: 1.15);
  static const h1 = TextStyle(fontFamily: display, fontSize: 34, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: ink, height: 1.12);
  static const h2 = TextStyle(fontFamily: display, fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: ink, height: 1.2);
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
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: body, bodyColor: ink, displayColor: ink),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        hintStyle: const TextStyle(color: Color(0xFF9A9187), fontSize: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCD3C6))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDCD3C6))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: accent, width: 2)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        contentTextStyle: const TextStyle(fontFamily: body, fontSize: 14, color: Colors.white),
      ),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent, showDragHandle: true, dragHandleColor: Color(0xFFDCD3C6)),
      sliderTheme: const SliderThemeData(activeTrackColor: accent, thumbColor: accent),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
    );
  }
}
