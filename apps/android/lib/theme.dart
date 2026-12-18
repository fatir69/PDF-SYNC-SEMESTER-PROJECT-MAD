import 'package:material_ui/material_ui.dart';

// Tokens from docs/DESIGN.md, shared with the web app.
class Tokens {
  const Tokens._(this.background, this.foreground, this.card, this.muted, this.mutedForeground, this.border,
      this.primary, this.onPrimary, this.destructive);
  final Color background, foreground, card, muted, mutedForeground, border, primary, onPrimary, destructive;

  static const light = Tokens._(Color(0xFFF8FAFC), Color(0xFF0F172A), Color(0xFFFFFFFF), Color(0xFFF1F5F9),
      Color(0xFF475569), Color(0xFFE2E8F0), Color(0xFF0F766E), Color(0xFFFFFFFF), Color(0xFFDC2626));
  static const dark = Tokens._(Color(0xFF0F172A), Color(0xFFF8FAFC), Color(0xFF111827), Color(0xFF1E293B),
      Color(0xFFCBD5E1), Color(0xFF334155), Color(0xFF0D9488), Color(0xFF000000), Color(0xFFF87171));
}

const highlightColors = <String, Color>{
  'yellow': Color(0xFFFACC15),
  'green': Color(0xFF4ADE80),
  'blue': Color(0xFF60A5FA),
  'pink': Color(0xFFF472B6),
  'orange': Color(0xFFFB923C),
};

ThemeData buildTheme(Brightness brightness) {
  final t = brightness == Brightness.dark ? Tokens.dark : Tokens.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.primary,
    onPrimary: t.onPrimary,
    secondary: t.primary,
    onSecondary: t.onPrimary,
    error: t.destructive,
    onError: t.onPrimary,
    surface: t.card,
    onSurface: t.foreground,
    surfaceContainerHighest: t.muted,
    onSurfaceVariant: t.mutedForeground,
    outline: t.border,
    outlineVariant: t.border,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    appBarTheme: AppBarTheme(
      backgroundColor: t.card,
      foregroundColor: t.foreground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: t.border)),
    ),
    dividerTheme: DividerThemeData(color: t.border, space: 1),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(48, 48), shape: shape)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), shape: shape, side: BorderSide(color: t.border))),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: t.border)),
    ),
  );
}
