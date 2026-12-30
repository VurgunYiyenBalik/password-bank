import 'package:flutter/material.dart';
import 'package:password_bank_core/password_bank_core.dart';

Color parseHexColor(String hex) => Color(int.parse('FF${hex.substring(1)}', radix: 16));

String toHexColor(Color color) {
  String part(double value) =>
      (value * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${part(color.r)}${part(color.g)}${part(color.b)}'.toUpperCase();
}

ThemeMode themeModeOf(AppTheme theme) => switch (theme) {
  AppTheme.system => ThemeMode.system,
  AppTheme.light => ThemeMode.light,
  AppTheme.dark => ThemeMode.dark,
};

/// Typefaces the user can choose (bundled, SIL Open Font License; see assets/fonts). The id is
/// stored in the vault settings; `system` uses the platform's own font (Segoe UI on Windows).
const appFonts = <String, String?>{
  'varela-round': 'Varela Round',
  'rubik': 'Rubik',
  'nunito': 'Nunito',
  'quicksand': 'Quicksand',
  'comfortaa': 'Comfortaa',
  'poppins': 'Poppins',
  'system': null,
};

String? fontFamilyOf(String id) => appFonts.containsKey(id) ? appFonts[id] : appFonts[defaultFont];

/// Fixed-width text (passwords, codes): each platform's own monospace font.
const monoFont = 'Consolas';
const monoFallback = [
  'Menlo',
  'SF Mono',
  'DejaVu Sans Mono',
  'Liberation Mono',
  'Roboto Mono',
  'monospace',
];

/// Strength colors for scores 0–4.
const strengthColors = [
  Color(0xFFDC2626),
  Color(0xFFEA580C),
  Color(0xFFD97706),
  Color(0xFF65A30D),
  Color(0xFF16A34A),
];

ThemeData buildTheme(Brightness brightness, String accentHex, [String font = defaultFont]) {
  final dark = brightness == Brightness.dark;
  final accent = parseHexColor(isHexColor(accentHex) ? accentHex : defaultAccent);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ).copyWith(
        surface: dark ? const Color(0xFF0F1216) : const Color(0xFFF4F6F9),
        surfaceContainerLowest: dark ? const Color(0xFF0B0D10) : Colors.white,
        surfaceContainerLow: dark ? const Color(0xFF161A20) : Colors.white,
        surfaceContainer: dark ? const Color(0xFF1B2028) : const Color(0xFFEDF0F5),
      );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: fontFamilyOf(font),
    useMaterial3: true,
    visualDensity: VisualDensity.standard,
  );
  final radius = BorderRadius.circular(10);
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      isDense: true,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, width: 420),
    listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: radius)),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.6), space: 1),
  );
}
