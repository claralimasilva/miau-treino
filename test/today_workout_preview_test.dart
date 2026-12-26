// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/backup_pwa_host_stub.dart'
    if (dart.library.js_interop) 'support/backup_pwa_host_web.dart';

void main() {
  setUp(() => addTearDown(installBackupPwaHost()));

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
    expect(find.text('Ajustar treino'), findsOneWidget);
    await tester.tap(find.text('Ajustar treino'));
    await tester.pumpAndSettle();
    final editor = find.byKey(const ValueKey('workout-editor-list'));
    expect(editor, findsOneWidget);
    Navigator.of(tester.element(editor)).pop();
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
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
    expect(find.text('Sua ficha'), findsOneWidget);
  });

  for (final fromPreview in [false, true]) {
    testWidgets(
      fromPreview
          ? 'O botão da ficha inicia o treino'
          : 'O botão do card inicia o treino direto',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await initializeDateFormatting('pt_BR');
        final store = TrainingStore();
        addTearDown(store.dispose);
        await store.saveUserName('');
        await tester.pumpWidget(MaterialApp(home: HomeShell(store: store)));
        await tester.pumpAndSettle();

        if (fromPreview) {
          await tester.tap(find.text('TREINO DE HOJE'));
          await tester.pumpAndSettle();
          expect(store.workoutRouteActive, isFalse);
        }
        final label = fromPreview ? 'Iniciar treino' : 'Começar treino';
        await tester.tap(find.widgetWithText(FilledButton, label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(store.workoutRouteActive, isTrue);
        expect(find.byType(BottomSheet), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
