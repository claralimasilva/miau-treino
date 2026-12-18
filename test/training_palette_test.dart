// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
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

  testWidgets('Aparência saves palette and mode before refreshing Android', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('com.clara.miautreino/home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': const TrainingData(
        workouts: [],
        history: [],
      ).encode(),
      'miau_treino_name_prompted_v1': true,
      'miau_palette': 'original',
      'theme_mode': 'system',
      'miau_widget_neutral_v1': true,
    });
    final preferences = await SharedPreferences.getInstance();
    final appearances = <(String?, String?)>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'refresh') {
        appearances.add((
          preferences.getString('miau_palette'),
          preferences.getString('theme_mode'),
        ));
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    final appearance = find.text('Aparência');
    await tester.scrollUntilVisible(
      appearance,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(appearance.hitTestable());
    await tester.pumpAndSettle();
    for (final label in ['Lavanda', 'Escuro']) {
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }
    expect(appearances, [('lavender', 'system'), ('lavender', 'dark')]);
    expect(preferences.getBool('miau_widget_neutral_v1'), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
