import 'package:material_ui/material_ui.dart';

const _teal = Color(0xFF0F5C5C);
const _amber = Color(0xFFF2B84B);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: _teal, brightness: brightness).copyWith(
    primary: dark ? const Color(0xFF7FCFCB) : _teal,
    onPrimary: dark ? const Color(0xFF00312F) : Colors.white,
    primaryContainer: dark ? const Color(0xFF1D4A48) : const Color(0xFFCFE7E5),
    onPrimaryContainer: dark ? const Color(0xFFCFE7E5) : const Color(0xFF0B4342),
    tertiary: _amber,
    onTertiary: const Color(0xFF3A2700),
    surface: dark ? const Color(0xFF111917) : const Color(0xFFF5F7F6),
    surfaceContainerLow: dark ? const Color(0xFF19231F) : Colors.white,
    surfaceContainerHighest: dark ? const Color(0xFF2A3632) : const Color(0xFFE4EAE8),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Rubik', useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        minimumSize: const Size(48, 44),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      // Room for the tall Hebrew letters, which were cut off at the top.
      floatingLabelStyle: const TextStyle(height: 1.35),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
