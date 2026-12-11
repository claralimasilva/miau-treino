// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/share_workout_card.dart';
import 'package:miau_treino/workout_rating.dart';

void main() {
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
