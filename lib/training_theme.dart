// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const trainingPink = Color(0xFFD84678);

enum TrainingPalette {
  original(
    'Original',
    0xFFC0447B,
    0xFFFFF3F7,
    0xFF191419,
    0xFF302630,
    0xFFC0447B,
  ),
  neutral('Neutro', 0xFF527A78, 0xFFF3F6F5, 0xFF151B1C, 0xFF253031, 0xFF405E60),
  lavender(
    'Lavanda',
    0xFF8163B4,
    0xFFF4EEFF,
    0xFF1B1623,
    0xFF30283D,
    0xFF7656A6,
  ),
  matcha('Matcha', 0xFF64834D, 0xFFF1F6E9, 0xFF171C14, 0xFF293323, 0xFF4F6D3C),
  peach('Pêssego', 0xFFBC795A, 0xFFFFF2E8, 0xFF221813, 0xFF3A2A22, 0xFF995B40),
  sky('Céu', 0xFF527FAF, 0xFFEEF6FF, 0xFF141D27, 0xFF253445, 0xFF406A96);

  const TrainingPalette(
    this.label,
    this.seed,
    this.light,
    this.dark,
    this.darkCard,
    this.header,
  );
  final String label;
  final int seed, light, dark, darkCard, header;
}

ThemeData trainingTheme(
  Brightness brightness, {
  TrainingPalette palette = TrainingPalette.original,
}) {
  final dark = brightness == Brightness.dark;
  final paper = Color(dark ? palette.dark : palette.light);
  final card = dark ? Color(palette.darkCard) : Colors.white;
  final base = ColorScheme.fromSeed(
    seedColor: Color(palette.seed),
    brightness: brightness,
  );
  final ink = base.onSurface;
  final tint = base.primaryContainer;
  final scheme = base.copyWith(surface: paper, surfaceContainerHigh: card);

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Nunito',
    colorScheme: scheme,
    primaryColor: Color(palette.header),
    cardTheme: CardThemeData(color: card, surfaceTintColor: Colors.transparent),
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
  Color get workoutHeader => Theme.of(this).primaryColor;
  Color get workoutStartBackground => _dark ? _scheme.primary : Colors.white;
  Color get workoutStartInk => _dark ? _scheme.onPrimary : workoutHeader;

  // Keep a single foreground that passes contrast at both ends of the gradient.
  Color get workoutArtworkTop => _dark
      ? _scheme.primaryContainer
      : Color.lerp(workoutHeader, Colors.black, .19)!;
  Color get workoutArtworkBottom =>
      Color.lerp(workoutArtworkTop, Colors.black, _dark ? .24 : .34)!;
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
