// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/training_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('as seis paletas mantêm as cores de referência nos dois modos', () {
    expect(TrainingPalette.values.length, 6);
    for (final palette in TrainingPalette.values) {
      final light = trainingTheme(Brightness.light, palette: palette);
      final dark = trainingTheme(Brightness.dark, palette: palette);
      expect(light.scaffoldBackgroundColor, Color(palette.light));
      expect(dark.scaffoldBackgroundColor, Color(palette.dark));
      expect(dark.cardTheme.color, Color(palette.darkCard));
      expect(light.primaryColor, Color(palette.header));
      expect(dark.colorScheme.brightness, Brightness.dark);
    }
  });

  testWidgets('recupera aparência salva no primeiro acesso', (tester) async {
    SharedPreferences.setMockInitialValues({
      'miau_palette': 'lavender',
      'theme_mode': 'dark',
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(
      app.darkTheme!.scaffoldBackgroundColor,
      Color(TrainingPalette.lavender.dark),
    );
  });
}
