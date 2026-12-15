// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/share_workout_card.dart';
import 'package:miau_treino/workout_rating.dart';

void main() {
  testWidgets(
    'compartilhamento do histórico alterna duração sem alterar a data',
    (tester) async {
      final record = WorkoutRecord(
        name: 'Treino antigo',
        date: DateTime(2026, 11, 2),
        minutes: 37,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWorkoutShareDialog(
                  context,
                  record,
                  GenderPreference.undefined,
                ),
                child: const Text('Abrir card'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir card'));
      await tester.pumpAndSettle();
      expect(find.text('02/11/2026'), findsOneWidget);
      expect(find.text('37 min'), findsOneWidget);
      await tester.tap(find.text('Mostrar duração'));
      await tester.pumpAndSettle();
      expect(find.text('37 min'), findsNothing);
      expect(find.text('02/11/2026'), findsOneWidget);
      expect(record.minutes, 37);
      await tester.tap(find.text('Mostrar duração'));
      await tester.pumpAndSettle();
      expect(find.text('37 min'), findsOneWidget);
    },
  );

  testWidgets('data original permanece quando a duração é ocultada', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShareWorkoutCard(
            workoutName: 'Treino A',
            muscleGroups: const ['Glúteos'],
            durationMinutes: 45,
            workoutDate: DateTime(2026, 12, 1),
            showDuration: false,
          ),
        ),
      ),
    );
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('45 min'), findsNothing);
    expect(find.byIcon(Icons.timer_rounded), findsNothing);
  });

  testWidgets('card compacto mantém os espaços marcados proporcionais', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: ShareWorkoutCard(
              workoutName: 'Treino C',
              muscleGroups: ['Panturrilhas'],
              durationMinutes: 1,
              rating: WorkoutRating.stretch,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final header = tester.getRect(find.byIcon(Icons.pets_rounded));
    final heading = tester.getRect(find.text('TREINO CONCLUÍDO'));
    final ratingRow = find.ancestor(
      of: find.byType(Image),
      matching: find.byType(Row),
    );
    final timerBox = find.ancestor(
      of: find.byIcon(Icons.timer_rounded),
      matching: find.byType(Container),
    );
    final rating = tester.getRect(ratingRow.first);
    final timer = tester.getRect(timerBox.first);
    expect(heading.top - header.bottom, lessThan(32));
    expect(timer.top - rating.bottom, closeTo(16, 0.1));
    expect(tester.getSize(find.byType(ShareWorkoutCard)).height, lessThan(480));
    expect(tester.takeException(), isNull);
  });

  testWidgets('card de treino cabe no resumo em tela estreita e fonte grande', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            title: Text('Treino concluído!'),
            content: SingleChildScrollView(
              child: ShareWorkoutCard(
                workoutName: 'Treino completo de coxas e glúteos',
                muscleGroups: [
                  'Posteriores de coxa',
                  'Glúteos',
                  'Abdômen',
                  'Panturrilhas',
                  'Ombros',
                ],
                durationMinutes: 120,
                rating: WorkoutRating.stretch,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('120 min'), findsOneWidget);
    expect(find.text('Panturrilhas'), findsOneWidget);
    expect(find.text('Ombros'), findsOneWidget);
    expect(find.text(WorkoutRating.stretch.phrase), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
