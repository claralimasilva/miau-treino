import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/active_session.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:miau_treino/workout_rating.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/backup_pwa_host_stub.dart'
    if (dart.library.js_interop) 'support/backup_pwa_host_web.dart';

void main() {
  setUp(() => addTearDown(installBackupPwaHost()));

  testWidgets('séries por tempo reiniciam o cronômetro após o descanso', (
    tester,
  ) async {
    const data = TrainingData(
      workouts: [
        Workout(
          id: 'w',
          name: 'Isometria',
          exercises: [
            Exercise(
              id: 'parede',
              name: 'Agachamento na parede',
              focus: 'Coxas',
              durationSeconds: 20,
              timedSets: 3,
              restSeconds: 10,
            ),
          ],
        ),
      ],
      history: [],
    );
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': data.encode(),
      'miau_treino_name_prompted_v1': true,
    });
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agachamento na parede'));
    await tester.pumpAndSettle();
    expect(find.text('Série 1 de 3'), findsOneWidget);
    expect(find.text('00:20'), findsOneWidget);
    expect(find.text('Iniciar cronômetro'), findsNothing);
    await _startExercise(tester);
    await tester.ensureVisible(find.text('Concluir série'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();
    expect(find.text('Descanso'), findsOneWidget);
    expect(find.text('Próxima: série 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Pular descanso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular descanso'));
    await tester.pumpAndSettle();
    expect(find.text('Série 2 de 3'), findsOneWidget);
    expect(find.text('00:20'), findsOneWidget);
    expect(find.text('Iniciar cronômetro'), findsOneWidget);
  });

  testWidgets('último exercício cronometrado salva o tempo sem descansar', (
    tester,
  ) async {
    const data = TrainingData(
      workouts: [
        Workout(
          id: 'w',
          name: 'Isometria',
          exercises: [
            Exercise(
              id: 'e',
              name: 'Prancha',
              focus: 'Abdômen',
              durationSeconds: 20,
              restSeconds: 10,
            ),
          ],
        ),
      ],
      history: [],
    );
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': data.encode(),
      'miau_treino_name_prompted_v1': true,
      'miau_notifications_enabled': true,
    });
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final commands = _captureRestCommands(tester);
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await withClock(tester.binding.clock, () async {
      await tester.tap(find.text('Começar treino'));
      await tester.pumpAndSettle();
    });
    await tester.tap(find.text('Prancha'));
    await tester.pumpAndSettle();
    final start = find.text('Iniciar exercício');
    await tester.tap(start);
    await tester.tap(start);
    await tester.pump();
    await tester.tap(find.text('Concluir treino'));
    await tester.pump();
    expect(find.text('Concluir o treino?'), findsNothing);
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('Tempo concluído'), findsOneWidget);
    await tester.tap(find.text('Concluir treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar conclusão'));
    await tester.pumpAndSettle();
    expect(find.text('Salvar no histórico'), findsOneWidget);
    expect(
      commands.where((call) => call.method == 'scheduleRestFinished'),
      isEmpty,
    );
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final saved = TrainingData.decode(
      prefs.getString('miau_treino_data_v1')!,
    ).history.single;
    expect(saved.performedSets!.single.seconds, 20);
  });

  testWidgets('registra pela lista somente os grupos dos exercícios marcados', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await tester.tap(find.byType(Switch).at(1));
    await tester.pump();
    await tester.tap(find.text('Finalizar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final records = TrainingData.decode(
      prefs.getString('miau_treino_data_v1')!,
    ).history;
    expect(records.single.muscleGroups, ['glúteos']);
  });

  testWidgets(
    'voltar permite completar o último exercício primeiro e retomar o primeiro',
    (tester) async {
      const data = TrainingData(
        workouts: [
          Workout(
            id: 'w',
            name: 'Ficha livre',
            exercises: [
              Exercise(
                id: 'a',
                name: 'Primeiro',
                focus: 'Coxas',
                sets: 2,
                restSeconds: 0,
              ),
              Exercise(
                id: 'b',
                name: 'Último',
                focus: 'Braços',
                sets: 1,
                restSeconds: 0,
              ),
            ],
          ),
        ],
        history: [],
      );
      SharedPreferences.setMockInitialValues({
        'miau_treino_data_v1': data.encode(),
        'miau_treino_name_prompted_v1': true,
      });
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await initializeDateFormatting('pt_BR');
      await tester.pumpWidget(const MiauTreinoApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Começar treino'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch).last);
      await tester.pump();
      expect(find.textContaining('1/1 séries'), findsOneWidget);
      await tester.tap(find.byType(Switch).last);
      await tester.pump();
      await tester.tap(find.text('Primeiro'));
      await tester.pumpAndSettle();
      await _startExercise(tester);
      await tester.ensureVisible(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('1/2 séries'), findsOneWidget);
      await tester.tap(find.text('Último'));
      await tester.pumpAndSettle();
      await _startExercise(tester);
      await tester.ensureVisible(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concluir série'));
      await tester.pumpAndSettle();
      expect(find.text('Primeiro'), findsOneWidget);
      expect(find.text('Série 2 de 2'), findsOneWidget);
      expect(find.text('Concluir treino'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Concluir treino'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar conclusão'));
      await tester.pumpAndSettle();
      expect(find.text('Salvar no histórico'), findsOneWidget);
      expect(find.text('Pular descanso'), findsNothing);
    },
  );

  testWidgets('setas navegam sem concluir séries e descanso indica nome', (
    tester,
  ) async {
    const data = TrainingData(
      workouts: [
        Workout(
          id: 'w',
          name: 'Ficha livre',
          exercises: [
            Exercise(
              id: 'a',
              name: 'Primeiro',
              focus: 'Coxas',
              sets: 2,
              restSeconds: 90,
            ),
            Exercise(
              id: 'b',
              name: 'Agachamento sumô',
              focus: 'Glúteos',
              sets: 2,
              restSeconds: 90,
            ),
          ],
        ),
      ],
      history: [],
    );
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': data.encode(),
      'miau_treino_name_prompted_v1': true,
      'miau_notifications_enabled': true,
    });
    final commands = _captureRestCommands(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await withClock(tester.binding.clock, () async {
      await tester.tap(find.text('Começar treino'));
      await tester.pumpAndSettle();
    });
    await tester.tap(find.text('Primeiro'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Primeiro'), const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(find.text('Agachamento sumô'), findsOneWidget);
    expect(find.text('Série 1 de 2'), findsOneWidget);
    await tester.drag(find.text('Agachamento sumô'), const Offset(180, 0));
    await tester.pumpAndSettle();
    expect(find.text('Primeiro'), findsOneWidget);
    expect(_setStatus('Série 1 aguardando início'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    expect(find.text('Agachamento sumô'), findsOneWidget);
    expect(find.text('Série 1 de 2'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.ensureVisible(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Série 1 de 2'), findsOneWidget);
    expect(_setStatus('Série 1 aguardando início'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ficha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ficha'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('session-exercise-sheet')),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
    final controls = [
      find.byTooltip('Exercício anterior'),
      find.text('Iniciar exercício'),
      find.byTooltip('Próximo exercício'),
    ];
    final positions = controls.map(tester.getCenter).toList();
    final central = find.byType(Scrollable);
    final scroll = tester.state<ScrollableState>(central).position;
    scroll.jumpTo(0);
    await tester.pump();
    await tester.drag(central, const Offset(0, -230));
    await tester.pumpAndSettle();
    expect(scroll.pixels, greaterThan(0));
    expect(controls.map(tester.getCenter), positions);
    expect(controls[1].hitTestable(), findsOneWidget);
    expect(controls[2].hitTestable(), findsOneWidget);
    await tester.binding.setSurfaceSize(null);
    await tester.pumpAndSettle();
    await _startExercise(tester);
    await tester.ensureVisible(find.text('Concluir série'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();
    expect(find.text('Próxima: série 2'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final initial = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(initial.restExerciseId, 'a');
    expect(commands.single.method, 'scheduleRestFinished');
    final initialId = commands.single.arguments['id'];
    await tester.tap(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-shared-rest')), findsOneWidget);
    expect(find.text('Após Primeiro'), findsOneWidget);
    expect(find.text('Iniciar exercício'), findsOneWidget);
    expect(commands, hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-shared-rest')), findsOneWidget);
    await tester.tap(find.text('Agachamento sumô'));
    await tester.pumpAndSettle();
    final navigated = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(navigated.restEndsAt, initial.restEndsAt);
    expect(navigated.restExerciseId, 'a');
    expect(navigated.exerciseIndex, 1);
    expect(navigated.completed, [1, 0]);
    expect(commands, hasLength(1));

    // Starting another exercise still preserves the previous rest.
    await _startExercise(tester);
    expect(commands, hasLength(1));
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();
    final replaced = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(replaced.restExerciseId, 'b');
    expect(replaced.completed, [1, 1]);
    expect(commands.map((call) => call.method), [
      'scheduleRestFinished',
      'cancelRestFinished',
      'scheduleRestFinished',
    ]);
    expect(commands[1].arguments['id'], initialId);
    expect(commands[2].arguments['id'], isNot(initialId));
    expect(find.text('Próxima: série 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Série 2 de 2'), findsOneWidget);
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    expect(find.text('Após Agachamento sumô'), findsOneWidget);

    // Leaving the new rest to expire must not jump away from this exercise.
    await tester.pump(const Duration(seconds: 91));
    await tester.pumpAndSettle();
    expect(find.text('Primeiro'), findsOneWidget);
    expect(find.text('Série 2 de 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('session-shared-rest')), findsNothing);
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    expect(commands.last.method, 'deliverRestFinished');
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();
    expect(find.text('Próximo exercício: Agachamento sumô'), findsOneWidget);
    await tester.tap(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    expect(find.text('Série 2 de 2'), findsOneWidget);
    expect(find.text('Após Primeiro'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Pular descanso'));
    await tester.tap(find.byTooltip('Pular descanso'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-shared-rest')), findsNothing);
    await tester.tap(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    expect(_setStatus('Série 2 concluída'), findsOneWidget);
    final completed = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Exercício\nconcluído'),
    );
    expect(completed.onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('2/2 séries'), findsOneWidget);
    expect(find.textContaining('1/2 séries'), findsOneWidget);
    await tester.tap(find.text('Primeiro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refazer\nexercício'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refazer'));
    await tester.pumpAndSettle();
    final redone = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(redone.completed, [0, 1]);
    expect(redone.performedSets!.map((set) => set.exerciseId), ['b']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('última série segue para a avaliação e grava uma sessão', (
    tester,
  ) async {
    await _completeWorkout(tester);
    await tester.pumpAndSettle();
    expect(find.text('Miau! Seu treino foi muito curtinho.'), findsOneWidget);
    expect(find.text('Treino concluído! 🎉'), findsNothing);

    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.byTooltip('Cansada')).dx,
      lessThan(tester.getCenter(find.byTooltip('Neutra')).dx),
    );
    expect(
      tester.getCenter(find.byTooltip('Neutra')).dx,
      lessThan(tester.getCenter(find.byTooltip('Feliz')).dx),
    );
    await tester.tap(find.byTooltip('Feliz'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);

    await tester.tap(find.text('Feito'));
    await tester.pumpAndSettle();
    expect(find.text('Conquista desbloqueada!'), findsOneWidget);
    expect(find.text('Compartilhar'), findsOneWidget);
    final nextAchievement = find.byTooltip('Próxima conquista');
    await tester.ensureVisible(nextAchievement);
    await tester.pumpAndSettle();
    expect(nextAchievement.hitTestable(), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text && RegExp(r'^1/\d+$').hasMatch(widget.data ?? ''),
      ),
      findsOneWidget,
    );
    await tester.tap(nextAchievement);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text && RegExp(r'^2/\d+$').hasMatch(widget.data ?? ''),
      ),
      findsOneWidget,
    );
    expect(find.text('Conquista desbloqueada!'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Começar treino'), findsOneWidget);
    await _expectOneRecord(rating: WorkoutRating.sofa);
  });

  testWidgets('o fim do descanso destaca a segunda série', (tester) async {
    await _startRest(tester, sets: 2, notificationsEnabled: false);
    expect(find.text('Série 1 de 2'), findsOneWidget);
    expect(_setStatus('Série 1 em descanso'), findsOneWidget);
    expect(find.text('00:02'), findsOneWidget);
    expect(find.text('Próxima: série 2'), findsOneWidget);

    final paw = find.byIcon(Icons.pets_rounded);
    final restPosition = tester.getCenter(paw);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    final movedRestPosition = tester.getCenter(paw);
    expect(movedRestPosition.dx, closeTo(restPosition.dx, 0.1));
    expect(movedRestPosition.dy, lessThan(restPosition.dy));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.text('Série 2 de 2'), findsOneWidget);
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    expect(_setStatus('Série 2 em andamento'), findsOneWidget);

    final stillPosition = tester.getCenter(paw);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.getCenter(paw), isNot(stillPosition));
    expect(find.text('Série 1 de 2'), findsNothing);
    expect(find.text('Pular descanso'), findsNothing);
  });

  testWidgets('descanso vencido durante suspensão avança somente uma vez', (
    tester,
  ) async {
    await _startRest(tester, sets: 3, notificationsEnabled: false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 12));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Série 2 de 3'), findsOneWidget);
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    expect(_setStatus('Série 2 em andamento'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Série 2 de 3'), findsOneWidget);
    expect(_setStatus('Série 3 concluída'), findsNothing);
    expect(find.text('Pular descanso'), findsNothing);
  });

  testWidgets('voltar no resumo final retorna ao início', (tester) async {
    await _completeWorkout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Conquista desbloqueada!'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Começar treino'), findsOneWidget);
    await _expectOneRecord();
  });

  testWidgets('pular cancela o aviso e a última série não agenda outro', (
    tester,
  ) async {
    final commands = _captureRestCommands(tester);
    await _startRest(tester, sets: 2, notificationsEnabled: true);
    final firstId = (commands.single.arguments as Map)['id'];
    expect(commands.single.method, 'scheduleRestFinished');

    final skip = find.text('Pular descanso');
    await tester.scrollUntilVisible(skip, 100);
    await tester.pumpAndSettle();
    await tester.tap(skip);
    await tester.pump();
    expect(commands.last.method, 'cancelRestFinished');
    expect((commands.last.arguments as Map)['id'], firstId);

    final lastSet = find.text('Concluir treino');
    await tester.scrollUntilVisible(lastSet, 100);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(lastSet);
    await tester.pump();
    expect(find.text('Concluir o treino?'), findsOneWidget);
    await tester.tap(find.text('Confirmar conclusão'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(commands.map((call) => call.method), [
      'scheduleRestFinished',
      'cancelRestFinished',
    ]);
    expect(find.text('Salvar no histórico'), findsOneWidget);
    expect(find.text('Pular descanso'), findsNothing);
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);
  });

  testWidgets('fim do descanso não confirma a última série por engano', (
    tester,
  ) async {
    await _startRest(tester, sets: 2, notificationsEnabled: false);
    final finish = find.text('Concluir treino');
    for (var tick = 0; tick < 40 && finish.evaluate().isEmpty; tick++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finish, findsOneWidget);
    await tester.tap(finish);
    await tester.pump();
    expect(find.text('Concluir o treino?'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(
      ActiveSession.tryDecode(
        prefs.getString(TrainingStore.activeSessionKey),
      )!.completed,
      [1],
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('Concluir treino'));
    await tester.pumpAndSettle();
    expect(find.text('Concluir o treino?'), findsOneWidget);
    await tester.tap(find.text('Continuar treino'));
    await tester.pumpAndSettle();
    expect(
      ActiveSession.tryDecode(
        prefs.getString(TrainingStore.activeSessionKey),
      )!.completed,
      [1],
    );
    expect(find.text('Concluir treino'), findsOneWidget);
    expect(find.text('Descanso'), findsNothing);
  });

  testWidgets('voltar da avaliação permite refazer o exercício concluído', (
    tester,
  ) async {
    await _completeWorkout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    expect(find.text('Como você se sentiu hoje?'), findsOneWidget);
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final before = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(before.completed, [1]);
    expect(before.performedSets, hasLength(1));
    expect(
      TrainingData.decode(prefs.getString('miau_treino_data_v1')!).history,
      isEmpty,
    );
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    final done = find.text('Exercício\nconcluído');
    final redo = find.text('Refazer\nexercício');
    expect(done, findsOneWidget);
    expect(redo, findsOneWidget);
    final doneButton = find.ancestor(
      of: done,
      matching: find.byType(FilledButton),
    );
    final redoButton = find.ancestor(
      of: redo,
      matching: find.byType(FilledButton),
    );
    expect(tester.getSize(doneButton), tester.getSize(redoButton));
    expect(tester.getCenter(doneButton).dy, tester.getCenter(redoButton).dy);
    await tester.tap(redo);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refazer'));
    await tester.pumpAndSettle();
    final reset = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(reset.id, before.id);
    expect(reset.completed, [0]);
    expect(reset.performedSets, isEmpty);
    expect(redo, findsNothing);
    expect(reset.startedExerciseIds, isEmpty);
    await _startExercise(tester);
    await tester.tap(find.text('Concluir treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar conclusão'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    expect(find.text('Como você se sentiu hoje?'), findsOneWidget);
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    final records = TrainingData.decode(
      prefs.getString('miau_treino_data_v1')!,
    ).history;
    expect(records, hasLength(1));
    expect(records.single.performedSets, hasLength(1));
    expect(records.single.id, before.id);
  });

  testWidgets('descartar treino curto preserva a ficha e não grava histórico', (
    tester,
  ) async {
    await _completeWorkout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apagar sessão'));
    await tester.pumpAndSettle();
    expect(find.text('Começar treino'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final data = TrainingData.decode(prefs.getString('miau_treino_data_v1')!);
    expect(data.history, isEmpty);
    expect(data.workouts, hasLength(1));
  });

  testWidgets('encerrar o treino cancela o aviso pendente', (tester) async {
    final commands = _captureRestCommands(tester);
    await _startRest(tester, sets: 2, notificationsEnabled: true);
    await tester.tap(find.byTooltip('Finalizar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));

    expect(commands.map((call) => call.method), [
      'scheduleRestFinished',
      'cancelRestFinished',
    ]);
    expect(
      (commands.last.arguments as Map)['id'],
      (commands.first.arguments as Map)['id'],
    );
    await _expectOneRecord();
  });
}

Finder _setStatus(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

List<MethodCall> _captureRestCommands(WidgetTester tester) {
  const channel = MethodChannel('com.clara.miautreino/workout_notifications');
  final messenger = tester.binding.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

Future<void> _completeWorkout(WidgetTester tester) =>
    _startRest(tester, sets: 1, notificationsEnabled: false);

Future<void> _startRest(
  WidgetTester tester, {
  required int sets,
  required bool notificationsEnabled,
}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final data = TrainingData(
    workouts: [
      Workout(
        id: 'test',
        name: 'Treino teste',
        exercises: [
          Exercise(
            id: 'exercise',
            name: 'Agachamento',
            focus: 'Glúteos',
            sets: sets,
            restSeconds: 2,
          ),
        ],
      ),
    ],
    history: [],
  );
  SharedPreferences.setMockInitialValues({
    'miau_treino_data_v1': data.encode(),
    'miau_treino_name_prompted_v1': true,
    'miau_notifications_enabled': notificationsEnabled,
  });
  await initializeDateFormatting('pt_BR');
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
  await withClock(tester.binding.clock, () async {
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
  });
  await tester.tap(find.text('Agachamento'));
  await tester.pumpAndSettle();
  await _startExercise(tester);
  final finish = find.text(sets == 1 ? 'Concluir treino' : 'Concluir série');
  await tester.scrollUntilVisible(finish, 100);
  await tester.pumpAndSettle();
  await tester.tap(finish);
  await tester.pump();
  if (sets == 1) {
    await tester.tap(find.text('Confirmar conclusão'));
    await tester.pump();
  }
}

Future<void> _startExercise(WidgetTester tester) async {
  await tester.tap(find.text('Iniciar exercício'));
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

Future<void> _expectOneRecord({WorkoutRating? rating}) async {
  final preferences = await SharedPreferences.getInstance();
  final data = TrainingData.decode(
    preferences.getString('miau_treino_data_v1')!,
  );
  expect(data.history, hasLength(1));
  expect(data.history.single.rating, rating);
}
