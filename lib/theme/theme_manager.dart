import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Poori app ka ek hi palette (light ya dark) — Hanna Food Milk "Royal Purple".
/// Saari screens/widgets `ThemeManager.palette` se rang leti hain (Step 2 migration poori).
/// `AppColors` mein ab sirf `fade()` / `fadeDark()` helpers bache hain.
@immutable
class AppPalette {
  final Color bg, cardWhite, navy, teal, red, textDark, textMuted, border, amber, fieldFill;
  // AppColors se migrate hue extra rang. `navyInk` = navy jab text/icon/border ke tor par use ho (dark mode mein saaf dikhe);
  // `navy` sirf header/button jaisi surfaces ke liye.
  final Color navyInk, navyLight, tealDark, redDark, blue, orange, purple;
  final Color headerSubtitleColor, headerBadgeOverlay, savedHighlightBg;

  // Flat-minimal design system: har category ka soft "chip" background + matching icon/text rang.
  final Color flatPurpleBg, flatPurpleFg, flatCoralBg, flatCoralFg, flatBlueBg, flatBlueFg;
  final Color flatPinkBg, flatPinkFg, flatTealBg, flatTealFg, flatAmberBg, flatAmberFg;

  const AppPalette({
    required this.bg, required this.cardWhite, required this.navy, required this.teal, required this.red,
    required this.textDark, required this.textMuted, required this.border, required this.amber,
    required this.fieldFill, required this.headerSubtitleColor, required this.headerBadgeOverlay,
    required this.savedHighlightBg,
    required this.navyInk, required this.navyLight, required this.tealDark, required this.redDark,
    required this.blue, required this.orange, required this.purple,
    required this.flatPurpleBg, required this.flatPurpleFg, required this.flatCoralBg, required this.flatCoralFg,
    required this.flatBlueBg, required this.flatBlueFg, required this.flatPinkBg, required this.flatPinkFg,
    required this.flatTealBg, required this.flatTealFg, required this.flatAmberBg, required this.flatAmberFg,
  });
}

class ThemeManager {
  ThemeManager._();

  static const _keyDarkMode = 'dark_mode';

  // Hanna Food Milk POS — "Royal Purple" executive palette (HD premium, gold nahi):
  // gehri jamni surfaces + purple accent, cream (light) ya matte cocoa-black (dark).
  // Series mein alag pehchan: POS navy, Pharmacy teal, Installment violet, Fitness gold, Bakery purple, Agri sabz — Food Milk purple.
  // Error / "dena hai" ka laal (orange-red) jaan boojh kar purple se door rakha hai taake ghalti na lage.
  // NOTE: purane naam (navy / teal) wahi rakhe taake 70+ screens bina tabdeeli naya rang lein:
  //   navy  = header / button surface (dark cocoa)      teal = main accent (purple)
  //   navyInk = navy jab text / icon ho (light: jamni, dark: purple)
  static const light = AppPalette(
    bg: Color(0xFFF6F3FA), cardWhite: Color(0xFFFFFDFC), navy: Color(0xFF23123A), teal: Color(0xFF7A35B8),
    red: Color(0xFFD2452F), textDark: Color(0xFF1D1428), textMuted: Color(0xFF786E88), border: Color(0xFFE5DDEF),
    amber: Color(0xFFC97A12), fieldFill: Color(0xFFF8F5FC), headerSubtitleColor: Color(0xFFDDC8F5),
    headerBadgeOverlay: Color(0x26FFFFFF), savedHighlightBg: Color(0xFFF0E6FA),
    navyInk: Color(0xFF46236B), navyLight: Color(0xFF3D2560), tealDark: Color(0xFF5A2490), redDark: Color(0xFFA9341F),
    blue: Color(0xFF2F6FB0), orange: Color(0xFFD98A1C), purple: Color(0xFF6E4AA0),
    flatPurpleBg: Color(0xFFEEE8F6), flatPurpleFg: Color(0xFF5E3F8F), // lavender
    flatCoralBg: Color(0xFFFBE6DF), flatCoralFg: Color(0xFFB2401F), // terracotta (nuqsan / dena)
    flatBlueBg: Color(0xFFE3ECF4), flatBlueFg: Color(0xFF2B5D86), // slate
    flatPinkBg: Color(0xFFF3E6F8), flatPinkFg: Color(0xFF7E3296), // purple (advance orders)
    flatTealBg: Color(0xFFE1F1E7), flatTealFg: Color(0xFF2B7A4B), // pistachio (wusool / theek)
    flatAmberBg: Color(0xFFF8EBD4), flatAmberFg: Color(0xFF9A6512), // caramel (production)
  );

  static const dark = AppPalette(
    bg: Color(0xFF0C0812), cardWhite: Color(0xFF17101F), navy: Color(0xFF23123A), teal: Color(0xFFC79BF2),
    red: Color(0xFFFF7D6B), textDark: Color(0xFFF3EEF8), textMuted: Color(0xFF9C90AC), border: Color(0xFF2C2139),
    amber: Color(0xFFF0A94A), fieldFill: Color(0xFF1E1529), headerSubtitleColor: Color(0xFFDDC8F5),
    headerBadgeOverlay: Color(0x26FFFFFF), savedHighlightBg: Color(0xFF29183E),
    navyInk: Color(0xFFDCC2F9), navyLight: Color(0xFF3D2560), tealDark: Color(0xFF9A63CF), redDark: Color(0xFFE0583F),
    blue: Color(0xFF7FB0E6), orange: Color(0xFFF2B45C), purple: Color(0xFFC3A6EC),
    flatPurpleBg: Color(0xFF2E2540), flatPurpleFg: Color(0xFFD7C6F2),
    flatCoralBg: Color(0xFF44241B), flatCoralFg: Color(0xFFF7BFA9),
    flatBlueBg: Color(0xFF1C2B38), flatBlueFg: Color(0xFFB9D3EA),
    flatPinkBg: Color(0xFF371A4A), flatPinkFg: Color(0xFFE3BDF2),
    flatTealBg: Color(0xFF1B3325), flatTealFg: Color(0xFFA8DEB8),
    flatAmberBg: Color(0xFF3E2C12), flatAmberFg: Color(0xFFF2CF8A),
  );

  /// Premium gradient (hero header / desktop top bar / screen header): dark cocoa -> jamni.
  static const heroTop = Color(0xFF150A24);
  static const heroBottom = Color(0xFF3E1B66);

  /// Hero / gehre surfaces par accent (purple) aur us par likhne ka rang.
  /// (Naam purane hain — "gold" ab Food Milk ka purple accent hai; sirf gehre background par istemal.)
  static const gold = Color(0xFFCFA6F7);
  static const goldSoft = Color(0xFFE9D8FC);
  static const onGold = Color(0xFF1A0B2C);
  static const cream = Color(0xFFF6F0FC);

  /// Accent (palette.teal) wale button par likhne ka rang: light mode mein accent gehra (safed text),
  /// dark mode mein halka (gehra text).
  static Color get onAccent => isDark.value ? onGold : const Color(0xFFFFFFFF);

  /// MaterialApp is par listen karta hai — toggle par poori app dobara banti hai.
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(true); // Fitness jaisa: dark default

  static AppPalette get palette => isDark.value ? dark : light;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    isDark.value = p.getBool(_keyDarkMode) ?? true;
  }

  static Future<void> setDarkMode(bool enabled) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_keyDarkMode, enabled);
    isDark.value = enabled;
  }

  /// Current setting ulat kar naya value wapas deta hai.
  static Future<bool> toggleDarkMode() async {
    final v = !isDark.value;
    await setDarkMode(v);
    return v;
  }
}
