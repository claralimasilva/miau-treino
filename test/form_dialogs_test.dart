// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> openApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
  }

  testWidgets('cria treino e fecha o formulário sem erro', (tester) async {
    await openApp(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Treinos'));
    await tester.pumpAndSettle();

    final create = find.text('Criar treino');
    await tester.scrollUntilVisible(create, 220);
    await tester.tap(create);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Treino de domingo');
    await tester.tap(find.text('Criar'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Treino de domingo'), 140);
    expect(find.text('Treino de domingo'), findsOneWidget);
    expect(find.text('Novo exercício'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    final add = find.widgetWithText(OutlinedButton, 'Adicionar exercício');
    await tester.scrollUntilVisible(add, 100);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final editor = find.byType(BottomSheet);
    expect(editor, findsOneWidget);
    expect(
      find.descendant(of: editor, matching: find.text('Treino de domingo')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: editor, matching: find.text('Adicionar exercício')),
      findsOneWidget,
    );
    expect(find.text('Novo exercício'), findsNothing);
  });

  testWidgets('salva mensalidade e fecha o formulário sem erro', (
    tester,
  ) async {
    await openApp(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Ajustes'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Mensalidade'));
    await tester.tap(find.text('Mensalidade'));
    await tester.pumpAndSettle();
    final addReminder = find.text('Adicionar lembrete');
    await tester.scrollUntilVisible(addReminder, 160);
    await tester.ensureVisible(addReminder);
    await tester.pumpAndSettle();
    await tester.tap(addReminder);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '75,50');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Editar lembrete'), 100);
    expect(find.text('Editar lembrete'), findsOneWidget);
    expect(find.textContaining('75,50'), findsWidgets);

    final paid = find.text('Marcar como paga');
    await tester.scrollUntilVisible(paid, 100);
    await tester.ensureVisible(paid);
    await tester.tap(paid);
    await tester.pumpAndSettle();
    expect(find.text('Mensalidade paga?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(paid);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar pagamento'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mensalidade paga!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
