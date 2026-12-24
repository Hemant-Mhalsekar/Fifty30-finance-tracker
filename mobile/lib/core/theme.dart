import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// The website's colour tokens (frontend/src/index.css), so the app and the site look alike.
@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.text,
    required this.text2,
    required this.muted,
    required this.need,
    required this.needSoft,
    required this.needText,
    required this.want,
    required this.wantSoft,
    required this.wantText,
    required this.save,
    required this.saveSoft,
    required this.saveText,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.warnBg,
    required this.warnBorder,
    required this.track,
    required this.hero,
    required this.heroText,
    required this.heroMuted,
  });

  final Color bg, surface, surface2, border, text, text2, muted;
  final Color need, needSoft, needText, want, wantSoft, wantText, save, saveSoft, saveText;
  final Color danger, dangerSoft, success, warnBg, warnBorder, track, hero, heroText, heroMuted;

  static const light = Palette(
    bg: Color(0xFFF6F6F8),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF1F1F4),
    border: Color(0xFFECECEF),
    text: Color(0xFF111111),
    text2: Color(0xFF3D3D42),
    muted: Color(0xFF66666B),
    need: Color(0xFF438FF2),
    needSoft: Color(0xFFEBF3FE),
    needText: Color(0xFF1D64C8),
    want: Color(0xFFFF705E),
    wantSoft: Color(0xFFFFF0EE),
    wantText: Color(0xFFC83726),
    save: Color(0xFF36B88B),
    saveSoft: Color(0xFFEAF8F3),
    saveText: Color(0xFF1B7A59),
    danger: Color(0xFFC8302F),
    dangerSoft: Color(0xFFFDECEB),
    success: Color(0xFF1B7A59),
    warnBg: Color(0xFFFFF6E6),
    warnBorder: Color(0xFFF5AE3D),
    track: Color(0xFFF1F1F4),
    hero: Color(0xFF111111),
    heroText: Color(0xFFFFFFFF),
    heroMuted: Color(0xFFA3A3A3),
  );

  static const dark = Palette(
    bg: Color(0xFF121316),
    surface: Color(0xFF1B1C20),
    surface2: Color(0xFF25262B),
    border: Color(0xFF2C2D33),
    text: Color(0xFFF5F5F7),
    text2: Color(0xFFD1D5DB),
    muted: Color(0xFF9CA3AF),
    need: Color(0xFF4C97F5),
    needSoft: Color(0xFF1C2A3D),
    needText: Color(0xFF8DBBF8),
    want: Color(0xFFFF7A69),
    wantSoft: Color(0xFF3A2220),
    wantText: Color(0xFFFFA093),
    save: Color(0xFF3CC195),
    saveSoft: Color(0xFF17312A),
    saveText: Color(0xFF6BD6AF),
    danger: Color(0xFFFF7B7E),
    dangerSoft: Color(0xFF3A1F22),
    success: Color(0xFF6BD6AF),
    warnBg: Color(0xFF2E2615),
    warnBorder: Color(0xFFF5B65A),
    track: Color(0xFF2C2D33),
    hero: Color(0xFF25262B),
    heroText: Color(0xFFF5F5F7),
    heroMuted: Color(0xFFA3A3A3),
  );

  static Palette of(BuildContext context) => Theme.of(context).extension<Palette>()!;

  @override
  Palette copyWith() => this;

  // Light and dark switch instantly, like the website; no colour blending in between.
  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) => t < 0.5 || other is! Palette ? this : other;
}

class AppTheme {
  static ThemeData light() => _build(Brightness.light, Palette.light);

  static ThemeData dark() => _build(Brightness.dark, Palette.dark);

  static ThemeData _build(Brightness brightness, Palette p) {
    // Monochrome like the website: the primary colour is black in light mode, white in dark.
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.text,
      onPrimary: p.surface,
      secondary: p.need,
      onSecondary: const Color(0xFFFFFFFF),
      error: p.danger,
      onError: const Color(0xFFFFFFFF),
      surface: p.surface,
      onSurface: p.text,
      // Without these Material uses the text colour, so dividers and chip and segment borders
      // came out as black lines. The website uses its light border colour for them.
      outline: p.border,
      outlineVariant: p.border,
    );
    final base = ThemeData(useMaterial3: true, brightness: brightness, colorScheme: scheme);
    const pill = StadiumBorder();
    const buttonSize = Size(64, 48);
    return base.copyWith(
      scaffoldBackgroundColor: p.bg,
      extensions: [p],
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: p.text, displayColor: p.text),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: pill,
          minimumSize: buttonSize,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: pill,
          minimumSize: buttonSize,
          foregroundColor: p.text,
          side: BorderSide(color: p.border),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.text, minimumSize: const Size(48, 48)),
      ),
    );
  }
}

/// A text field decoration in the website's style: filled, rounded, no underline.
InputDecoration fieldDecoration(BuildContext context, String label, {String? hint, String? prefixText, String? helper}) {
  final p = Palette.of(context);
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixText: prefixText,
    helperText: helper,
    helperMaxLines: 2,
    errorMaxLines: 3,
    filled: true,
    fillColor: p.surface2,
    border: border(Colors.transparent),
    enabledBorder: border(Colors.transparent),
    focusedBorder: border(p.text, 1.5),
    errorBorder: border(p.danger),
    focusedErrorBorder: border(p.danger, 1.5),
  );
}

/// True when the phone's font size is set well above normal (Android's 150% and up): rows that
/// put text and a figure side by side stack them instead, so nothing is cut off.
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) >= 15;
