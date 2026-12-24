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
