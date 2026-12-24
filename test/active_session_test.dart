import 'dart:convert';

import 'package:clock/clock.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/active_session.dart';
import 'package:miau_treino/active_workout_indicator.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:miau_treino/workout_screen_awake.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/backup_pwa_host_stub.dart'
    if (dart.library.js_interop) 'support/backup_pwa_host_web.dart';

final _workout = starterWorkouts().first;

ActiveSession _session({
  required DateTime started,
  List<int>? completed,
  DateTime? lastActivity,
}) => ActiveSession(
  workout: _workout,
  started: started,
  completed: completed ?? [3, 0, 0],
  exerciseIndex: 1,
  lastActivity: lastActivity,
);

Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

Future<void> _openApp(
  WidgetTester tester, {
  ActiveSession? saved,
  String? savedRaw,
  bool? notificationsEnabled = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'miau_treino_name_prompted_v1': true,
    'miau_notifications_offered': true,
    if (notificationsEnabled != null)
      'miau_notifications_enabled': notificationsEnabled,
    'miau_automatic_updates_enabled': false,
    if (saved != null || savedRaw != null)
      TrainingStore.activeSessionKey: savedRaw ?? saved!.encode(),
  });
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await initializeDateFormatting('pt_BR');
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
}

List<WorkoutRecord> _history(SharedPreferences prefs) {
  final saved = prefs.getString('miau_treino_data_v1');
  return saved == null ? const [] : TrainingData.decode(saved).history;
}

void main() {
  setUp(() => addTearDown(installBackupPwaHost()));

  test('performed sets and weekly plan survive session recovery', () {
    final session = ActiveSession(
      workout: _workout,
      started: DateTime(2026, 12, 14),
      completed: [1, 0, 0],
      exerciseIndex: 0,
      performedSets: const [
        PerformedSet(
          exerciseId: 'a1',
          name: 'Agachamento sumô',
          focus: 'coxas',
          ordinal: 1,
          timed: false,
          weight: 12,
          reps: 10,
        ),
      ],
      weeklyPlan: const WeeklyPlanSnapshot(days: [1, 3], groups: ['coxas']),
    );
    final restored = ActiveSession.tryDecode(session.encode())!;
    expect(restored.performedSets!.single.weight, 12);
    expect(restored.performedSets!.single.reps, 10);
    expect(restored.weeklyPlan!.days, [1, 3]);
  });

  test('round-trips through its saved form', () {
    final session = ActiveSession(
      workout: _workout,
      started: DateTime(2026, 12, 14, 18, 5),
      completed: const [3, 1, 0],
      exerciseIndex: 1,
      lastActivity: DateTime(2026, 12, 14, 18, 20),
      restEndsAt: DateTime(2026, 12, 14, 18, 21),
      restNotificationId: 'rest-1',
    );
    final decoded = ActiveSession.tryDecode(session.encode())!;
    expect(decoded.encode(), session.encode());
    expect(decoded.hasProgress, isTrue);
  });

  testWidgets('rest owner survives reopening on a different exercise', (
    tester,
  ) async {
    final started = DateTime.now().subtract(const Duration(minutes: 2));
    final restEnd = DateTime.now().add(const Duration(minutes: 1));
    final session = ActiveSession(
      id: 'rest-navigation',
      workout: _workout,
      started: started,
      completed: const [1, 0, 0],
      exerciseIndex: 1,
      restEndsAt: restEnd,
      restExerciseId: _workout.exercises.first.id,
      restNotificationId: 'rest-existing',
    );
    expect(
      ActiveSession.tryDecode(session.encode())!.restExerciseId,
      _workout.exercises.first.id,
    );
    await _openApp(tester, saved: session);
    await tester.tap(find.text('Continuar treino'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-shared-rest')), findsOneWidget);
    expect(find.text('Após ${_workout.exercises.first.name}'), findsOneWidget);
    expect(find.text(_workout.exercises[1].name), findsOneWidget);
    final resumed = ActiveSession.tryDecode(
      (await _prefs()).getString(TrainingStore.activeSessionKey),
    )!;
    expect(resumed.exerciseIndex, 1);
    expect(resumed.restEndsAt, restEnd);
    expect(resumed.restExerciseId, _workout.exercises.first.id);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cold start resumes a legacy widget-backed workout', (
    tester,
  ) async {
    final started = DateTime.now().subtract(const Duration(minutes: 2));
    final restEnd = DateTime.now().add(const Duration(minutes: 1));
    final session = ActiveSession(
      id: 'legacy-upgrade',
      workout: _workout,
      started: started,
      completed: const [3, 1, 0],
      exerciseIndex: 1,
      lastActivity: started.add(const Duration(minutes: 1)),
      restEndsAt: restEnd,
      restNotificationId: 'rest-legacy',
    );
    final legacy = jsonDecode(session.encode()) as Map<String, dynamic>;
    legacy.remove('restDeadlineMs');
    legacy['widget'] = {'deadline': restEnd.millisecondsSinceEpoch};
    await _openApp(tester, savedRaw: jsonEncode(legacy));
    expect(find.text('Treino em andamento'), findsOneWidget);
    await tester.tap(find.text('Continuar treino'));
    await tester.pumpAndSettle();
    expect(find.text('Pular descanso'), findsOneWidget);
    final prefs = await _prefs();
    final raw = prefs.getString(TrainingStore.activeSessionKey)!;
    final stored = jsonDecode(raw) as Map<String, dynamic>;
    expect(stored.containsKey('widget'), isFalse);
    expect(stored['restDeadlineMs'], restEnd.millisecondsSinceEpoch);
    expect(ActiveSession.tryDecode(raw)!.completed, [3, 1, 0]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('timed exercise deadlines survive a session round trip', () {
    final started = DateTime(2026, 12, 16, 10);
    final deadline = started.add(const Duration(seconds: 20));
    final session = ActiveSession(
      workout: const Workout(
        id: 'timer',
        name: 'Tempo',
        exercises: [
          Exercise(
            id: 'wall',
            name: 'Parede',
            focus: 'Coxas',
            durationSeconds: 20,
          ),
        ],
      ),
      started: started,
      completed: const [0],
      exerciseIndex: 0,
      timedDeadlines: {'wall': deadline, 'missing': deadline},
    );
    final restored = ActiveSession.tryDecode(session.encode())!;
    expect(restored.timedDeadlines, {'wall': deadline});
  });

  test('whole-exercise undo retains prior progress across reopening', () {
    final exercise = _workout.exercises.first;
    final session = ActiveSession(
      workout: _workout,
      started: DateTime(2026, 12, 16),
      completed: [
        exercise.completionCount,
        ..._workout.exercises.skip(1).map((_) => 0),
      ],
      exerciseIndex: 0,
      beforeCheck: {exercise.id: 1, 'missing': 1},
    );
    expect(ActiveSession.tryDecode(session.encode())!.beforeCheck, {
      exercise.id: 1,
    });
  });

  test('a session that does not match its workout is not resumed', () {
    final broken = ActiveSession(
      workout: _workout,
      started: DateTime(2026, 12, 14),
      completed: const [1],
      exerciseIndex: 0,
    );
    expect(ActiveSession.tryDecode(broken.encode()), isNull);
    expect(ActiveSession.tryDecode('{'), isNull);
    expect(ActiveSession.tryDecode(null), isNull);
  });

  test('a session already saved in the history is cleared on load', () async {
    final started = DateTime(2026, 12, 14, 18, 5);
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': TrainingData(
        workouts: [_workout],
        history: [WorkoutRecord(name: 'Treino A', date: started, minutes: 40)],
      ).encode(),
      TrainingStore.activeSessionKey: _session(started: started).encode(),
    });
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    expect(store.activeSession, isNull);
    expect((await _prefs()).getString(TrainingStore.activeSessionKey), isNull);
  });

  testWidgets('workout notice retries when returning to the app', (
    tester,
  ) async {
    const channel = MethodChannel('com.clara.miautreino/workout_notifications');
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <MethodCall>[];
    workoutNotificationSupportOverride = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'showWorkoutStatus') return null;
      requests.add(call);
      return requests.length > 1;
    });
    addTearDown(() {
      workoutNotificationSupportOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    await _openApp(tester, notificationsEnabled: null);
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(requests.single.arguments['workoutName'], 'Treino A');
    expect(requests.single.arguments['exerciseName'], 'Agachamento sumô');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(requests, hasLength(2));
    expect(requests.last.arguments, requests.first.arguments);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('início sem séries sobrevive à restauração da sessão', (
    tester,
  ) async {
    final saved = _session(
      started: DateTime.now().subtract(const Duration(minutes: 5)),
      completed: [0, 0, 0],
    );
    await _openApp(tester, saved: saved);
    await _resumeExercise(tester, saved.workout.exercises[1].name);
    expect(find.text('Aguardando início'), findsOneWidget);
    await tester.tap(find.text('Iniciar exercício'));
    await tester.pumpAndSettle();
    final raw = (await _prefs()).getString(TrainingStore.activeSessionKey)!;
    final restored = ActiveSession.tryDecode(raw)!;
    expect(restored.completed, [0, 0, 0]);
    expect(restored.startedExerciseIds, {saved.workout.exercises[1].id});

    await tester.pumpWidget(const SizedBox.shrink());
    await _openApp(tester, savedRaw: raw);
    await _resumeExercise(tester, saved.workout.exercises[1].name);
    expect(find.text('Iniciar exercício'), findsNothing);
    expect(find.text('Concluir série'), findsOneWidget);
  });

  testWidgets(
    'ação antiga de série é rejeitada depois de concluir ou refazer',
    (tester) async {
      const channel = MethodChannel(
        'com.clara.miautreino/workout_notifications',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      final keys = <String>[];
      workoutNotificationSupportOverride = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'showWorkoutStatus') {
          keys.add(call.arguments['setKey'] as String);
          return true;
        }
        return null;
      });
      addTearDown(() {
        workoutNotificationSupportOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
      Future<void> notify(String key) async {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('workoutAction', key),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      final saved = ActiveSession(
        workout: const Workout(
          id: 'test',
          name: 'Treino',
          exercises: [
            Exercise(
              id: 'a',
              name: 'Primeiro',
              focus: 'Braços',
              sets: 2,
              restSeconds: 0,
            ),
            Exercise(id: 'b', name: 'Segundo', focus: 'Braços', sets: 1),
          ],
        ),
        id: 'test-session',
        started: tester.binding.clock.now().subtract(
          const Duration(minutes: 5),
        ),
        completed: const [0, 0],
        exerciseIndex: 0,
      );
      await withClock(tester.binding.clock, () async {
        await _openApp(tester, saved: saved, notificationsEnabled: true);
        await _resumeExercise(tester, 'Primeiro');
      });
      expect(keys.last, isEmpty);
      await tester.tap(find.text('Iniciar exercício'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final firstAction = keys.last;
      expect(firstAction, isNotEmpty);
      await tester.tap(find.byTooltip('Minimizar treino'));
      await tester.pumpAndSettle();
      expect(find.byType(ActiveWorkoutIndicator), findsOneWidget);
      await notify(firstAction);
      await notify(firstAction);
      expect(find.byType(ActiveWorkoutIndicator), findsOneWidget);
      await notify('open');
      expect(find.byType(ActiveWorkoutIndicator), findsNothing);
      final prefs = await _prefs();
      ActiveSession snapshot() => ActiveSession.tryDecode(
        prefs.getString(TrainingStore.activeSessionKey),
      )!;
      expect(snapshot().completed, [1, 0]);

      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Concluir série'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Exercício anterior'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refazer\nexercício'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refazer'));
      await tester.pumpAndSettle();
      expect(keys.last, isEmpty);
      await tester.tap(find.text('Iniciar exercício'));
      await tester.pump();
      final transitionKey = keys.last;
      expect(transitionKey, isNotEmpty);
      expect(transitionKey, isNot(firstAction));
      await notify(transitionKey);
      expect(snapshot().completed, [0, 0]);
      expect(keys.last, isNot(transitionKey));
      await tester.pump(const Duration(milliseconds: 350));
      await notify(firstAction);
      expect(snapshot().completed, [0, 0]);
      expect(snapshot().performedSets, isEmpty);

      final oldRunKey = keys.last;
      final resumed = snapshot();
      expect(oldRunKey, isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await withClock(tester.binding.clock, () async {
        await _openApp(tester, saved: resumed, notificationsEnabled: true);
        await _resumeExercise(tester, 'Primeiro');
      });
      final newRunKey = keys.last;
      expect(newRunKey, isNotEmpty);
      expect(newRunKey, isNot(oldRunKey));
      await notify(oldRunKey);
      final reopenedPrefs = await _prefs();
      ActiveSession reopened() => ActiveSession.tryDecode(
        reopenedPrefs.getString(TrainingStore.activeSessionKey),
      )!;
      expect(reopened().id, resumed.id);
      expect(reopened().completed, [0, 0]);
      expect(reopened().performedSets, isEmpty);
      await notify(newRunKey);
      await notify(newRunKey);
      expect(reopened().completed, [1, 0]);
      expect(reopened().performedSets, hasLength(1));
    },
  );

  testWidgets('cronômetro iniciado mantém prazo ao reabrir e desmarcar zera', (
    tester,
  ) async {
    final saved = ActiveSession(
      id: 'timed-recovery',
      workout: const Workout(
        id: 'timed',
        name: 'Treino por tempo',
        exercises: [
          Exercise(
            id: 'wall',
            name: 'Prancha',
            focus: 'Abdômen',
            timedSets: 2,
            durationSeconds: 60,
            restSeconds: 10,
          ),
        ],
      ),
      started: tester.binding.clock.now().subtract(const Duration(minutes: 5)),
      completed: const [0],
      exerciseIndex: 0,
    );
    await withClock(tester.binding.clock, () async {
      await _openApp(tester, saved: saved);
      await _resumeExercise(tester, 'Prancha');
    });
    await tester.tap(find.text('Iniciar exercício'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final raw = (await _prefs()).getString(TrainingStore.activeSessionKey)!;
    final started = ActiveSession.tryDecode(raw)!;
    final deadline = started.timedDeadlines['wall'];
    expect(deadline, isNotNull);
    expect(started.completed, [0]);
    expect(started.startedExerciseIds, {'wall'});

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    await withClock(tester.binding.clock, () async {
      await _openApp(tester, savedRaw: raw);
      await _resumeExercise(tester, 'Prancha');
    });
    final prefs = await _prefs();
    ActiveSession snapshot() => ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(snapshot().timedDeadlines['wall'], deadline);
    expect(snapshot().startedExerciseIds, {'wall'});
    expect(find.text('Concluir série'), findsOneWidget);
    expect(find.text('Iniciar cronômetro'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(snapshot().completed, [0]);
    expect(snapshot().startedExerciseIds, isEmpty);
    expect(snapshot().timedDeadlines, isEmpty);
    expect(snapshot().performedSets, isEmpty);
    await tester.tap(find.text('Prancha'));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar exercício'), findsOneWidget);
  });

  testWidgets('quick load buttons adjust by half a kilogram', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _openApp(tester);
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agachamento sumô'));
    await tester.pumpAndSettle();
    final edit = find.text('Alterar carga');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();

    Finder loadButton(String tooltip) => find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == tooltip,
    );
    final increase = loadButton('Aumentar Carga');
    await tester.ensureVisible(increase);
    await tester.tap(increase.hitTestable());
    await tester.pump();
    expect(find.text('10,5 kg'), findsOneWidget);

    final decrease = loadButton('Diminuir Carga');
    await tester.ensureVisible(decrease);
    await tester.tap(decrease.hitTestable());
    await tester.pump();
    expect(find.text('10 kg'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('progress is saved while training and cleared when finished', (
    tester,
  ) async {
    await _openApp(tester);
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pump();

    final saved = ActiveSession.tryDecode(
      (await _prefs()).getString(TrainingStore.activeSessionKey),
    );
    expect(saved?.completed.first, saved?.workout.exercises.first.sets);

    await tester.tap(find.text('Finalizar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    expect(
      (await _prefs()).getString(TrainingStore.activeSessionKey),
      isNotNull,
    );
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    expect((await _prefs()).getString(TrainingStore.activeSessionKey), isNull);
  });

  testWidgets(
    'minimizar mantém sessão e descanso no GymCats e volta ao ponto exato',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 850);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefsKey = TrainingStore.activeSessionKey;
      final indicator = find.byType(ActiveWorkoutIndicator);
      final minimize = find.byTooltip('Minimizar treino');
      await withClock(tester.binding.clock, () async {
        await _openApp(tester);
        await tester.tap(find.text('Começar treino'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_workout.exercises.first.name));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Iniciar exercício'));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('Concluir série'));
        await tester.pumpAndSettle();
        final prefs = await _prefs();
        final before = ActiveSession.tryDecode(prefs.getString(prefsKey))!;
        expect(before.restEndsAt, isNotNull);

        await tester.tap(minimize);
        await tester.pumpAndSettle();
        expect(indicator, findsOneWidget);
        await tester.tap(find.widgetWithText(NavigationDestination, 'GymCats'));
        await tester.pump();
        final first = find.descendant(
          of: indicator,
          matching: find.textContaining('Descanso ·'),
        );
        expect(first, findsOneWidget);
        final timeBefore = tester.widget<Text>(first).data;
        await tester.pump(const Duration(seconds: 2));
        expect(tester.widget<Text>(first).data, isNot(timeBefore));

        await tester.tap(indicator);
        await tester.pumpAndSettle();
        expect(find.text('Pular descanso'), findsOneWidget);
        final awakeWrapper = find.byType(WorkoutScreenAwake);
        final beforeTick = tester.widget(awakeWrapper);
        await tester.pump(const Duration(seconds: 1));
        expect(identical(tester.widget(awakeWrapper), beforeTick), isTrue);
        final after = ActiveSession.tryDecode(prefs.getString(prefsKey))!;
        expect(after.id, before.id);
        expect(after.completed, before.completed);
        expect(after.restEndsAt, before.restEndsAt);
        expect(after.exerciseIndex, before.exerciseIndex);
        expect(_history(prefs), isEmpty);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(indicator, findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump();
        expect(indicator, findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          2,
        );
      });
    },
  );

  testWidgets(
    'reabre sessão minimizada com exercício, ficha expandida e progresso salvos',
    (tester) async {
      final saved = ActiveSession(
        id: 'minimized-recovery',
        workout: _workout,
        started: DateTime.now().subtract(const Duration(minutes: 2)),
        completed: const [3, 1, 0],
        exerciseIndex: 1,
        showList: false,
        exerciseExpanded: true,
      );
      await _openApp(tester, saved: saved);
      await tester.tap(
        kIsWeb
            ? find.byType(ActiveWorkoutIndicator)
            : find.text('Continuar treino'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fechar ficha'), findsOneWidget);
      expect(find.text('Série 2 de 3'), findsOneWidget);
      final snapshot = ActiveSession.tryDecode(
        (await _prefs()).getString(TrainingStore.activeSessionKey),
      );
      expect(snapshot?.id, saved.id);
      expect(snapshot?.exerciseIndex, 1);
      expect(snapshot?.exerciseExpanded, isTrue);
    },
  );

  testWidgets(
    'recupera descanso minimizado e avança sem abrir a sessão',
    (tester) async {
      await withClock(tester.binding.clock, () async {
        final now = clock.now();
        final saved = ActiveSession(
          id: 'hidden-rest-recovery',
          workout: _workout,
          started: now.subtract(const Duration(minutes: 2)),
          completed: [
            _workout.exercises.first.completionCount,
            0,
            0,
          ],
          exerciseIndex: 0,
          restExerciseId: _workout.exercises.first.id,
          restEndsAt: now.add(const Duration(seconds: 8)),
          showList: false,
        );
        await _openApp(tester, saved: saved);
        if (!kIsWeb) {
          await tester.tap(find.text('Agora não'));
          await tester.pumpAndSettle();
        }
        final indicator = find.byType(ActiveWorkoutIndicator);
        expect(indicator, findsOneWidget);
        final rest = find.descendant(
          of: indicator,
          matching: find.textContaining('Descanso ·'),
        );
        expect(rest, findsOneWidget);
        final before = tester.widget<Text>(rest).data;
        await tester.pump(const Duration(seconds: 2));
        expect(tester.widget<Text>(rest).data, isNot(before));
        await tester.pump(const Duration(seconds: 8));
        await tester.pumpAndSettle();
        final prefs = await _prefs();
        final snapshot = ActiveSession.tryDecode(
          prefs.getString(TrainingStore.activeSessionKey),
        )!;
        expect(snapshot.id, saved.id);
        expect(snapshot.exerciseIndex, 1);
        expect(snapshot.completed, saved.completed);
        expect(snapshot.restEndsAt, isNull);
        expect(_history(prefs), isEmpty);
        expect(indicator, findsOneWidget);
        expect(find.text('Concluir o treino?'), findsNothing);
        await tester.tap(indicator);
        await tester.pumpAndSettle();
        expect(indicator, findsNothing);
        expect(find.text(_workout.exercises[1].name), findsWidgets);
      });
    },
  );

  testWidgets(
    'descanso legado encerrado não abre avaliação sobre outras abas',
    (tester) async {
      await withClock(tester.binding.clock, () async {
        final now = clock.now();
        final saved = ActiveSession(
          id: 'hidden-legacy-finish',
          workout: _workout,
          started: now.subtract(const Duration(minutes: 2)),
          completed: [
            for (final exercise in _workout.exercises)
              exercise.completionCount,
          ],
          exerciseIndex: 0,
          restExerciseId: _workout.exercises.first.id,
          restEndsAt: now.add(const Duration(seconds: 8)),
          showList: false,
        );
        await _openApp(tester, saved: saved);
        if (!kIsWeb) {
          await tester.tap(find.text('Agora não'));
          await tester.pumpAndSettle();
        }
        final indicator = find.byType(ActiveWorkoutIndicator);
        expect(indicator, findsOneWidget);
        await tester.pump(const Duration(seconds: 9));
        await tester.pumpAndSettle();
        final prefs = await _prefs();
        final snapshot = ActiveSession.tryDecode(
          prefs.getString(TrainingStore.activeSessionKey),
        )!;
        expect(snapshot.id, saved.id);
        expect(snapshot.restEndsAt, isNull);
        expect(snapshot.completed, saved.completed);
        expect(_history(prefs), isEmpty);
        expect(indicator, findsOneWidget);
        expect(find.text('Miau! Seu treino foi muito curtinho.'), findsNothing);
        expect(find.text('Pular avaliação'), findsNothing);
        await tester.tap(indicator);
        await tester.pumpAndSettle();
        expect(indicator, findsNothing);
        expect(find.byTooltip('Finalizar treino'), findsOneWidget);
      });
    },
  );

  testWidgets('offers to continue an interrupted workout', (tester) async {
    final started = DateTime.now().subtract(const Duration(minutes: 5));
    await _openApp(tester, saved: _session(started: started));

    expect(find.text('Treino em andamento'), findsOneWidget);
    await tester.tap(find.text('Continuar treino'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Finalizar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();

    final prefs = await _prefs();
    final record = _history(prefs).single;
    expect(record.date, started);
    expect(record.performedExercises, [_workout.exercises.first.name]);
    expect(prefs.getString(TrainingStore.activeSessionKey), isNull);
  });

  testWidgets('discarding an interrupted workout saves nothing', (
    tester,
  ) async {
    await _openApp(tester, saved: _session(started: DateTime.now()));
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();

    final prefs = await _prefs();
    expect(prefs.getString(TrainingStore.activeSessionKey), isNull);
    expect(_history(prefs), isEmpty);
    expect(find.text('Treino em andamento'), findsNothing);
  });

  testWidgets('a session left open can be saved up to the last set', (
    tester,
  ) async {
    final now = DateTime.now();
    await _openApp(
      tester,
      saved: _session(
        started: now.subtract(const Duration(hours: 3)),
        lastActivity: now.subtract(const Duration(hours: 2)),
      ),
    );
    await tester.tap(find.text('Continuar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finalizar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Encerrar'));
    await tester.pumpAndSettle();

    expect(find.text('Até quando foi o treino?'), findsOneWidget);
    await tester.tap(find.textContaining('Até às'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();

    expect(_history(await _prefs()).single.minutes, 60);
  });
}

Future<void> _resumeExercise(WidgetTester tester, String exerciseName) async {
  await tester.tap(find.text('Continuar treino'));
  await tester.pumpAndSettle();
  final start = find.text('Iniciar exercício');
  final complete = find.text('Concluir série');
  if (start.evaluate().isEmpty && complete.evaluate().isEmpty) {
    await tester.tap(find.text(exerciseName));
    await tester.pumpAndSettle();
  }
}
