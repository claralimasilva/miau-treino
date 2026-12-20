// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('segue as mudanças de tema do celular com o app aberto', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    final home = find.byType(NavigationBar);
    expect(home, findsOneWidget);
    final light = Theme.of(tester.element(home));
    expect(light.brightness, Brightness.light);

    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    final dark = Theme.of(tester.element(home));
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, isNot(light.scaffoldBackgroundColor));
    expect(
      dark.colorScheme.surfaceContainerHigh,
      isNot(light.colorScheme.surfaceContainerHigh),
    );

    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(home)).brightness, Brightness.light);
  });
}
