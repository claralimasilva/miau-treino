// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
  });

  test('deleting a workout preserves history and payment details', () async {
    final store = TrainingStore();
    addTearDown(store.dispose);
    final workout = store.data.workouts.first;
    final dueDate = DateTime(2027, 1, 10);
    await store.savePayment(dueDate: dueDate, amount: 100);
    await store.addRecord(
      WorkoutRecord(
        name: workout.name,
        date: DateTime(2026, 12, 8),
        minutes: 15,
      ),
    );

    await store.deleteWorkout(workout.id);

    final restored = TrainingStore();
    addTearDown(restored.dispose);
    await restored.load();
    expect(
      restored.data.workouts.any((item) => item.id == workout.id),
      isFalse,
    );
    expect(restored.data.history.single.name, workout.name);
    expect(restored.data.paymentDue, dueDate);
    expect(restored.data.monthlyAmount, 100);
  });

  testWidgets('cancel keeps the workout and deleting the last one persists', (
    tester,
  ) async {
    final store = TrainingStore();
    addTearDown(store.dispose);
    for (final workout in store.data.workouts.skip(1).toList()) {
      await store.deleteWorkout(workout.id);
    }
    await store.saveUserName("");
    await tester.pumpWidget(MaterialApp(home: HomeShell(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(store.data.workouts, hasLength(1));

    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Excluir'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma ficha ainda'), findsOneWidget);

    await tester.tap(find.text('Hoje'));
    await tester.pumpAndSettle();
    expect(find.text('Sua próxima ficha começa aqui'), findsOneWidget);

    final restored = TrainingStore();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.data.workouts, isEmpty);
  });
}
