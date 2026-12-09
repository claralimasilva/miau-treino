// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('salva o nome no primeiro uso e permite atualizar nos Ajustes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Clara');
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Clara'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seu nome'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Clara Lima');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Clara Lima'), findsOneWidget);
  });
}
