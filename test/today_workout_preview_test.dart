// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Hoje abre a ficha sem iniciar uma sessão', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    final store = TrainingStore();
    addTearDown(store.dispose);
    final workout = store.data.nextWorkout!;
    await store.saveUserName('');
    await tester.pumpWidget(MaterialApp(home: HomeShell(store: store)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('TREINO DE HOJE'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text(workout.name)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.text(workout.exercises.first.name),
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Iniciar treino'), findsOneWidget);
    expect(store.activeSession, isNull);
    expect(store.workoutRouteActive, isFalse);

    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(store.activeSession, isNull);
    expect(find.text('Começar treino'), findsOneWidget);

    await tester.tap(find.byTooltip('Ver treinos'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });
}
