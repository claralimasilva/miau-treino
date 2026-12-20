import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/workout_rating.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
    await tester.tap(find.text('Iniciar cronômetro'));
    await tester.pump();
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
      await tester.ensureVisible(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('1/2 séries'), findsOneWidget);
      await tester.tap(find.text('Último'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Concluir série'));
      await tester.pumpAndSettle();
      expect(find.text('Primeiro'), findsOneWidget);
      expect(find.text('Série 2 de 2'), findsOneWidget);
      expect(find.text('Concluir treino'), findsOneWidget);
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
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Primeiro'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Primeiro'), const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(find.text('Agachamento sumô'), findsOneWidget);
    expect(find.text('Série 1 de 2'), findsOneWidget);
    await tester.drag(find.text('Agachamento sumô'), const Offset(180, 0));
    await tester.pumpAndSettle();
    expect(find.text('Primeiro'), findsOneWidget);
    expect(_setStatus('Série 1 em andamento'), findsOneWidget);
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
    expect(_setStatus('Série 1 em andamento'), findsOneWidget);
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
      find.text('Concluir série'),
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
    await tester.ensureVisible(find.text('Concluir série'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();
    expect(find.text('Próxima: série 2'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    expect(find.text('Descanso'), findsNothing);
    expect(commands.last.method, 'cancelRestFinished');
    await tester.ensureVisible(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Série 2 de 2'), findsOneWidget);
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    await tester.ensureVisible(find.text('Concluir série'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();
    expect(find.text('Próximo exercício: Agachamento sumô'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Próximo exercício'));
    await tester.pumpAndSettle();
    expect(find.text('Série 1 de 2'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exercício anterior'));
    await tester.pumpAndSettle();
    expect(_setStatus('Série 1 concluída'), findsOneWidget);
    expect(_setStatus('Série 2 concluída'), findsOneWidget);
    final completed = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Exercício concluído'),
    );
    expect(completed.onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('2/2 séries'), findsOneWidget);
    expect(find.textContaining('0/2 séries'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('descanso final espera a janela aberta e grava uma sessão', (
    tester,
  ) async {
    await _startLastRest(tester);
    await tester.tap(find.byTooltip('Finalizar treino'));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Miau! Seu treino foi muito curtinho.'), findsOneWidget);
    expect(find.text('Treino concluído! 🎉'), findsNothing);

    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Feliz'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);

    await tester.tap(find.text('Feito'));
    await tester.pumpAndSettle();
    expect(find.text('Conquista desbloqueada!'), findsOneWidget);
    expect(find.text('Compartilhar'), findsOneWidget);
    await tester.tap(find.byTooltip('Próxima conquista'));
    await tester.pumpAndSettle();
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
    await _startLastRest(tester);
    await tester.pump(const Duration(seconds: 3));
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

  testWidgets('pular cancela o aviso e voltar só conclui o descanso atual', (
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
    await tester.pumpAndSettle();
    await tester.tap(lastSet);
    await tester.pump();
    expect(commands.last.method, 'scheduleRestFinished');
    final nextId = (commands.last.arguments as Map)['id'];
    expect(nextId, isNot(firstId));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 3));
    expect(commands, hasLength(3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(commands.map((call) => call.method), [
      'scheduleRestFinished',
      'cancelRestFinished',
      'scheduleRestFinished',
      'deliverRestFinished',
    ]);
    expect((commands.last.arguments as Map)['id'], nextId);
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);
  });

  testWidgets('descartar treino curto preserva a ficha e não grava histórico', (
    tester,
  ) async {
    await _startLastRest(tester);
    await tester.tap(find.byTooltip('Finalizar treino'));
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
    await _startRest(tester, sets: 1, notificationsEnabled: true);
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

Future<void> _startLastRest(WidgetTester tester) =>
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
  final finish = find.text(sets == 1 ? 'Concluir treino' : 'Concluir série');
  await tester.scrollUntilVisible(finish, 100);
  await tester.pumpAndSettle();
  await tester.tap(finish);
  await tester.pump();
}

Future<void> _expectOneRecord({WorkoutRating? rating}) async {
  final preferences = await SharedPreferences.getInstance();
  final data = TrainingData.decode(
    preferences.getString('miau_treino_data_v1')!,
  );
  expect(data.history, hasLength(1));
  expect(data.history.single.rating, rating);
}
