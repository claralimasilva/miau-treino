// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/training_welcome.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('welcome is skipped for an existing local profile', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
      'miau_treino_user_name_v1': 'Clara',
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    expect(find.byType(TrainingWelcomeScreen), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('welcome can be completed offline on a compact screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    expect(find.byType(TrainingWelcomeScreen), findsOneWidget);
    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('miau_treino_name_prompted_v1'), isTrue);
    expect(find.byType(TrainingWelcomeScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
