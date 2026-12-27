import 'dart:async';

import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/reports_screen.dart';
import 'package:miau_treino/training_store.dart';
import 'package:miau_treino/workout_attendance.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('fichas ficam recolhidas e expandem de forma independente', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = TrainingStore();
    addTearDown(store.dispose);
    await tester.runAsync(() async {
      await initializeDateFormatting('pt_BR');
      await store.load();
      await store.saveWorkout(
        const Workout(
          id: 'test-ficha-a',
          name: 'Ficha teste A',
          exercises: [
            Exercise(
              id: 'test-a',
              name: 'Exercício teste A',
              focus: 'Pernas',
              weight: 10.5,
            ),
          ],
        ),
      );
      await store.saveWorkout(
        const Workout(
          id: 'test-ficha-b',
          name: 'Ficha teste B',
          exercises: [
            Exercise(
              id: 'test-b',
              name: 'Exercício teste B',
              focus: 'Costas',
              durationSeconds: 30,
            ),
          ],
        ),
      );
    });
    await tester.pumpWidget(MaterialApp(home: ReportsScreen(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fichas de treino'));
    await tester.pumpAndSettle();
    final first = find.text('Ficha teste A');
    final second = find.text('Ficha teste B');
    expect(find.text('Exercício teste A'), findsNothing);
    expect(find.text('Exercício teste B'), findsNothing);
    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.text('Exercício teste A'), findsOneWidget);
    expect(find.textContaining('10,5 kg'), findsOneWidget);
    await tester.ensureVisible(second);
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(find.text('Exercício teste A'), findsOneWidget);
    expect(find.text('Exercício teste B'), findsOneWidget);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.text('Exercício teste A'), findsNothing);
    expect(find.text('Exercício teste B'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'séries agrupadas por sessão e exercício expandem independentemente',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = TrainingStore();
      addTearDown(store.dispose);
      PerformedSet strength(int ordinal, double weight, int reps) =>
          PerformedSet(
            exerciseId: 'same-exercise',
            name: 'Exercício comum',
            focus: 'Pernas',
            ordinal: ordinal,
            timed: false,
            measured: true,
            weight: weight,
            reps: reps,
          );
      await withClock(Clock.fixed(DateTime(2026, 12, 26, 12)), () async {
        await tester.runAsync(() async {
          await initializeDateFormatting('pt_BR');
          await store.load();
          await store.addRecord(
            WorkoutRecord(
              id: 'old-session',
              workoutId: 'same-workout',
              name: 'Treino repetido',
              date: DateTime(2026, 12, 24, 9),
              minutes: 20,
              performedSets: [strength(1, 10, 12)],
            ),
          );
          await store.addRecord(
            WorkoutRecord(
              id: 'new-session',
              workoutId: 'same-workout',
              name: 'Treino repetido',
              date: DateTime(2026, 12, 26, 9),
              minutes: 25,
              performedSets: [
                strength(2, 22, 8),
                const PerformedSet(
                  exerciseId: 'timed-exercise',
                  name: 'Movimento por tempo',
                  focus: 'Cardio',
                  ordinal: 1,
                  timed: true,
                  measured: true,
                  seconds: 45,
                  speed: 5.5,
                ),
                strength(1, 21.5, 9),
              ],
            ),
          );
        });
        final before = [
          for (final record in store.data.history) record.toJson(),
        ];
        await tester.pumpWidget(MaterialApp(home: ReportsScreen(store: store)));
        await tester.pumpAndSettle();

        final oldSession = find.byKey(
          const ValueKey<Object>(('report-set-session', 'old-session')),
        );
        final newSession = find.byKey(
          const ValueKey<Object>(('report-set-session', 'new-session')),
        );
        final oldExercise = find.byKey(
          const ValueKey<Object>((
            'report-set-exercise',
            'old-session',
            'same-exercise',
          )),
        );
        final newExercise = find.byKey(
          const ValueKey<Object>((
            'report-set-exercise',
            'new-session',
            'same-exercise',
          )),
        );
        final timedExercise = find.byKey(
          const ValueKey<Object>((
            'report-set-exercise',
            'new-session',
            'timed-exercise',
          )),
        );
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tester.scrollUntilVisible(newSession, 120);
        expect(newSession, findsOneWidget);
        expect(oldSession, findsOneWidget);
        expect(find.text('26/12/2026 09:00 · Treino repetido'), findsOneWidget);
        expect(find.text('24/12/2026 09:00 · Treino repetido'), findsOneWidget);
        expect(oldExercise, findsNothing);
        expect(newExercise, findsNothing);
        expect(timedExercise, findsNothing);

        await tap(newSession);
        expect(newExercise, findsOneWidget);
        expect(timedExercise, findsOneWidget);
        expect(oldExercise, findsNothing);
        expect(find.text('21,5 kg · 9 rep.'), findsNothing);
        await tap(newExercise);
        expect(find.text('21,5 kg · 9 rep.'), findsOneWidget);
        expect(find.text('22 kg · 8 rep.'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('21,5 kg · 9 rep.')).dy,
          lessThan(tester.getTopLeft(find.text('22 kg · 8 rep.')).dy),
        );
        expect(find.text('45 s · 5,5 km/h'), findsNothing);
        await tap(timedExercise);
        expect(find.text('45 s · 5,5 km/h'), findsOneWidget);
        expect(find.text('21,5 kg · 9 rep.'), findsOneWidget);

        await tap(oldSession);
        expect(oldExercise, findsOneWidget);
        expect(find.text('10 kg · 12 rep.'), findsNothing);
        await tap(oldExercise);
        expect(find.text('10 kg · 12 rep.'), findsOneWidget);
        expect(find.text('21,5 kg · 9 rep.'), findsOneWidget);

        // Closing one session must not touch other sessions or open drawers.
        await tap(newSession);
        expect(newExercise, findsNothing);
        expect(timedExercise, findsNothing);
        expect(find.text('10 kg · 12 rep.'), findsOneWidget);
        await tap(newSession);
        expect(find.text('21,5 kg · 9 rep.'), findsOneWidget);
        expect(find.text('45 s · 5,5 km/h'), findsOneWidget);
        await tap(oldExercise);
        expect(find.text('10 kg · 12 rep.'), findsNothing);
        expect(find.text('21,5 kg · 9 rep.'), findsOneWidget);

        // The existing exercise filter still finds both sessions independently.
        await tap(find.text('Todos os exercícios'));
        await tap(find.text('Exercício comum · Treino repetido').last);
        expect(newSession, findsOneWidget);
        expect(oldSession, findsOneWidget);
        expect(timedExercise, findsNothing);
        expect(find.text('45 s · 5,5 km/h'), findsNothing);
        await tap(oldExercise);
        expect(find.text('10 kg · 12 rep.'), findsOneWidget);
        expect(find.text('21,5 kg · 9 rep.'), findsOneWidget);
        expect([
          for (final record in store.data.history) record.toJson(),
        ], before);
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets('relatórios usam tema escuro e cabem com fonte ampliada', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = TrainingStore();
    addTearDown(store.dispose);
    await tester.runAsync(() async {
      await initializeDateFormatting('pt_BR');
      await store.load();
      await store.addRecord(
        WorkoutRecord(name: 'Treino A', date: DateTime.now(), minutes: 45),
      );
    });
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ReportsScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(find.text('Sua evolução'));
    expect(title.style!.color, theme.colorScheme.onSurface);
    expect(find.text('Grupos musculares'), findsNothing);
    await tester.tap(find.text('Fichas de treino'));
    await tester.pumpAndSettle();
    expect(find.text('Sua evolução'), findsNothing);
    await tester.scrollUntilVisible(find.text('Grupos musculares'), 120);
    expect(find.text('Grupos musculares'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('indicadores são atualizados ao excluir uma sessão', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await tester.runAsync(() async {
      await initializeDateFormatting('pt_BR');
      await store.load();
      await store.addRecord(
        WorkoutRecord(
          name: 'Treino removido',
          date: DateTime.now(),
          minutes: 40,
        ),
      );
    });
    await tester.pumpWidget(MaterialApp(home: ReportsScreen(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('40m'), findsOneWidget);

    await tester.runAsync(() => store.deleteRecord(store.data.history.first));
    await tester.pumpAndSettle();
    expect(find.text('40m'), findsNothing);
    expect(
      find.text('Seus relatórios começam no primeiro treino'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Exportar relatório'));
    await tester.pumpAndSettle();
    expect(find.text('Exportar CSV'), findsOneWidget);
    expect(find.text('Exportar PDF'), findsOneWidget);
  });
  testWidgets('corrigir falta espera a gravação e permite repetir após falha', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = _AttendanceSettings();
    final store = TrainingStore();
    addTearDown(store.dispose);
    await withClock(Clock.fixed(DateTime(2026, 12, 15)), () async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReportsScreen(store: store, settings: settings),
        ),
      );
      await tester.pumpAndSettle();
      final action = find.byWidgetPredicate(
        (widget) =>
            widget is IconButton &&
            widget.tooltip == 'Corrigir falta de 14/12/2026',
      );
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pump();
      expect(find.text('1 no período selecionado'), findsOneWidget);
      expect(tester.widget<IconButton>(action).onPressed, isNull);
      settings.pending.completeError(StateError('storage failed'));
      await tester.pumpAndSettle();
      expect(find.text('1 no período selecionado'), findsOneWidget);
      expect(
        find.text('Não foi possível corrigir a falta. Tente novamente.'),
        findsOneWidget,
      );

      settings.pending = Completer<void>();
      await tester.tap(action);
      await tester.pump();
      settings.pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('0 no período selecionado'), findsOneWidget);
      expect(find.text('Falta removida.'), findsOneWidget);
      expect(action, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

class _AttendanceSettings extends AppSettings {
  Completer<void> pending = Completer<void>();
  bool absent = true;

  @override
  Future<WorkoutAttendance> workoutAttendance() async =>
      WorkoutAttendance(decisions: {'2026-12-14': absent});

  @override
  Future<void> correctWorkoutAttendance(String day) async {
    expect(day, '2026-12-14');
    await pending.future;
    absent = false;
  }
}
