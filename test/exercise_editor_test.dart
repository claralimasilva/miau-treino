// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('guarda duas alterações consecutivas no mesmo treino', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar exercícios').first);
    await tester.pumpAndSettle();

    await _rename(tester, 'Agachamento sumô', 'Agachamento com halter');
    await _rename(tester, 'Elevação pélvica', 'Elevação com carga');
    expect(find.text('Agachamento com halter'), findsOneWidget);
    expect(find.text('Elevação com carga'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar exercícios').first);
    await tester.pumpAndSettle();

    expect(find.text('Agachamento com halter'), findsOneWidget);
    expect(find.text('Elevação com carga'), findsOneWidget);
  });
}

Future<void> _rename(WidgetTester tester, String before, String after) async {
  await tester.tap(find.text(before));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, after);
  await tester.tap(find.text('Salvar'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}
