// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const trainingPink = Color(0xFFD84678);

ThemeData trainingTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final paper = dark ? const Color(0xFF211A22) : const Color(0xFFFFF8FA);
  final ink = dark ? const Color(0xFFF7E9EF) : const Color(0xFF302630);
  final card = dark ? const Color(0xFF302630) : Colors.white;
  final tint = dark ? const Color(0xFF503143) : const Color(0xFFFFE8EF);
  final scheme = ColorScheme.fromSeed(
    seedColor: trainingPink,
    brightness: brightness,
    primary: dark ? const Color(0xFFFFB1CB) : const Color(0xFFB42D5D),
    onPrimary: dark ? const Color(0xFF57142F) : Colors.white,
    onSurface: ink,
    surface: paper,
    surfaceContainerHigh: card,
    primaryContainer: tint,
    onPrimaryContainer: dark
        ? const Color(0xFFFFD9E4)
        : const Color(0xFF71213D),
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Nunito',
    colorScheme: scheme,
    scaffoldBackgroundColor: paper,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      indicatorColor: tint,
    ),
    dialogTheme: DialogThemeData(backgroundColor: card),
    textTheme: TextTheme(
      headlineSmall: TextStyle(
        color: ink,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        fontFamily: 'Quicksand',
      ),
      titleLarge: TextStyle(
        color: ink,
        fontWeight: FontWeight.w800,
        fontFamily: 'Quicksand',
      ),
      titleMedium: TextStyle(color: ink, fontWeight: FontWeight.w700),
      bodyMedium: TextStyle(color: ink),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? tint : paper,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

extension TrainingColors on BuildContext {
  ColorScheme get _scheme => Theme.of(this).colorScheme;
  bool get _dark => _scheme.brightness == Brightness.dark;

  Color get workoutPaper => _scheme.surface;
  Color get workoutInk => _scheme.onSurface;
  Color get workoutCard => _scheme.surfaceContainerHigh;
  Color get workoutTint => _scheme.primaryContainer;
  Color get workoutPrimary => _scheme.primary;
  Color get workoutHeader => _dark ? const Color(0xFF78284C) : trainingPink;
  Color get workoutAttention =>
      _dark ? const Color(0xFF4B342A) : const Color(0xFFFFF0E4);
  Color get workoutRest =>
      _dark ? const Color(0xFF213D2A) : const Color(0xFFEAF8ED);
  Color get workoutRestInk =>
      _dark ? const Color(0xFFADE9B6) : const Color(0xFF28743A);
  Color get workoutCompleted =>
      _dark ? const Color(0xFFADE9B6) : const Color(0xFFC8EBD0);
  Color get workoutCompletedInk => const Color(0xFF174826);
}
