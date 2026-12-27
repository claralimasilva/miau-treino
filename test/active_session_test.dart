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
import 'package:miau_treino/performed_set_history.dart';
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
  TrainingData? data,
  String? savedRaw,
  bool? notificationsEnabled = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'miau_treino_name_prompted_v1': true,
    'miau_notifications_offered': true,
    if (notificationsEnabled != null)
      'miau_notifications_enabled': notificationsEnabled,
    'miau_automatic_updates_enabled': false,
    if (data != null) 'miau_treino_data_v1': data.encode(),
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

  test('edição da ficha preserva contagem real e adia troca de tipo', () {
    const previous = Workout(
      id: 'w',
      name: 'Antes',
      exercises: [
        Exercise(id: 'a', name: 'A', focus: '', sets: 3),
        Exercise(id: 'b', name: 'B', focus: '', sets: 3),
        Exercise(id: 'c', name: 'C', focus: '', sets: 3),
        Exercise(id: 'd', name: 'D', focus: '', sets: 3),
      ],
    );
    const edited = Workout(
      id: 'w',
      name: 'Depois',
      exercises: [
        Exercise(id: 'a', name: 'A', focus: '', durationSeconds: 30),
        Exercise(id: 'b', name: 'B', focus: '', sets: 1),
        Exercise(id: 'd', name: 'D', focus: '', durationSeconds: 40),
      ],
    );
    final result = reconcileSessionWorkout(previous, [1, 2, 1, 0], edited);
    expect(result.deferred, isTrue);
    expect(result.workout.exercises.map((exercise) => exercise.id), [
      'a',
      'b',
      'd',
      'c',
    ]);
    expect(result.completed, [1, 2, 0, 1]);
    expect(result.workout.exercises.first.isTimed, isFalse);
    expect(result.workout.exercises[1].completionCount, 2);
    expect(result.workout.exercises[2].isTimed, isTrue);
    expect(result.workout.exercises.last.completionCount, 1);
    expect(edited.exercises.first.isTimed, isTrue);
    expect(edited.exercises[1].completionCount, 1);
    expect(edited.exercises.any((exercise) => exercise.id == 'c'), isFalse);
  });

  test(
    'next strength set uses latest confirmed values of this exercise only',
    () {
      const exercise = Exercise(
        id: 'a',
        name: 'Treino',
        focus: 'Braços',
        weight: 20,
        reps: 10,
        sets: 4,
      );
      PerformedSet set(
        int ordinal, {
        String id = 'a',
        double? weight,
        int? reps,
        bool measured = true,
        bool timed = false,
      }) => PerformedSet(
        exerciseId: id,
        name: 'Treino',
        focus: 'Braços',
        ordinal: ordinal,
        timed: timed,
        measured: measured,
        weight: weight,
        reps: reps,
        seconds: timed ? 20 : null,
      );
      final first = set(1, weight: 21, reps: 11);
      final measuredZero = set(3, weight: 0);
      final completed = [
        measuredZero,
        set(2, weight: 20, reps: 10, measured: false),
        first,
        set(3, id: 'b', weight: 35, reps: 20),
        set(3, timed: true),
        set(4, weight: 99, reps: 99),
      ];
      final before = completed.map((value) => value.toJson()).toList();
      final planned = previewStrengthSet(
        exercise,
        ordinal: 1,
        completedSets: completed,
      );
      expect((planned.weight, planned.reps), (20, 10));
      final second = previewStrengthSet(
        exercise,
        ordinal: 2,
        completedSets: completed,
      );
      expect((second.weight, second.reps, second.ordinal), (21, 11, 2));
      final third = previewStrengthSet(
        exercise,
        ordinal: 3,
        completedSets: completed,
      );
      expect((third.weight, third.reps), (21, 11));
      final fourth = previewStrengthSet(
        exercise,
        ordinal: 4,
        completedSets: completed,
      );
      expect(fourth.weight, 0);
      expect(fourth.reps, isNull);
      final draft = set(4, weight: 21.5, reps: 0);
      expect(
        previewStrengthSet(
          exercise,
          ordinal: 4,
          completedSets: completed,
          draft: draft,
        ),
        same(draft),
      );
      final intentionallyBlank = set(4);
      expect(
        previewStrengthSet(
          exercise,
          ordinal: 4,
          completedSets: completed,
          draft: intentionallyBlank,
        ),
        same(intentionallyBlank),
      );
      expect(completed.map((value) => value.toJson()).toList(), before);
      expect(exercise.weight, 20);
      expect(exercise.reps, 10);
    },
  );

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
    final exercise = _workout.exercises[1];
    final session = ActiveSession(
      id: 'legacy-upgrade',
      workout: _workout,
      started: started,
      completed: const [3, 1, 0],
      exerciseIndex: 1,
      lastActivity: started.add(const Duration(minutes: 1)),
      restEndsAt: restEnd,
      restNotificationId: 'rest-legacy',
      performedSets: [
        PerformedSet(
          exerciseId: exercise.id,
          name: exercise.name,
          focus: exercise.focus,
          ordinal: 1,
          timed: false,
          weight: 8.5,
          reps: 6,
        ),
      ],
    );
    final legacy = jsonDecode(session.encode()) as Map<String, dynamic>;
    legacy['version'] = 1;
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
    expect(stored['version'], 2);
    expect(stored.containsKey('widget'), isFalse);
    expect(stored['restDeadlineMs'], restEnd.millisecondsSinceEpoch);
    final restored = ActiveSession.tryDecode(raw)!;
    expect(restored.completed, [3, 1, 0]);
    final set = restored.performedSets!.single;
    expect((set.weight, set.reps, set.measured), (8.5, 6, false));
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
      final seriesData = find.byKey(const ValueKey('session-strength-values'));
      await tester.ensureVisible(seriesData);
      await tester.tap(seriesData);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '4,75');
      await tester.tap(find.text('Salvar dados'));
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
      expect(snapshot().performedSets!.single.weight, 4.75);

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

  group('checklist com dados reais de carga e repetições', () {
    const exercise = Exercise(
      id: 'checklist-squat',
      name: 'Agachamento de teste',
      focus: 'Pernas',
      sets: 3,
      weight: 25,
      reps: 12,
    );
    const workout = Workout(
      id: 'checklist-workout',
      name: 'Treino do checklist',
      exercises: [exercise],
    );
    final checklist = find.byType(Switch);

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    ActiveSession snapshot(SharedPreferences prefs) => ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;

    List<(int, double?, int?, bool)> values(List<PerformedSet> sets) => [
      for (final set in sets) (set.ordinal, set.weight, set.reps, set.measured),
    ];

    Future<void> resume(WidgetTester tester, ActiveSession saved) async {
      await _openApp(tester, saved: saved);
      await tap(
        tester,
        kIsWeb
            ? find.byType(ActiveWorkoutIndicator)
            : find.text('Continuar treino'),
      );
    }

    Future<SharedPreferences> completeThroughChecklist(
      WidgetTester tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await resume(
        tester,
        ActiveSession(
          id: 'checklist-session',
          workout: workout,
          started: clock.now().subtract(const Duration(minutes: 5)),
          completed: const [1],
          exerciseIndex: 0,
          showList: true,
          performedSets: [
            PerformedSet(
              exerciseId: exercise.id,
              name: exercise.name,
              focus: exercise.focus,
              ordinal: 1,
              timed: false,
              measured: true,
              weight: 14.5,
              reps: 8,
            ),
          ],
        ),
      );
      await tap(tester, find.text(exercise.name));
      await tap(tester, find.byKey(const ValueKey('session-strength-values')));
      await tester.enterText(find.byType(TextFormField).at(0), '0');
      await tester.enterText(find.byType(TextFormField).at(1), '7');
      await tap(tester, find.text('Salvar dados'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, checklist);
      return _prefs();
    }

    testWidgets('salva o rascunho só na série correspondente', (tester) async {
      await withClock(tester.binding.clock, () async {
        final prefs = await completeThroughChecklist(tester);
        final session = snapshot(prefs);
        expect(session.completed, [3]);
        expect(session.setDrafts, isEmpty);
        const expected = [
          (1, 14.5, 8, true),
          (2, 0.0, 7, true),
          (3, null, null, false),
        ];
        expect(values(session.performedSets!), expected);

        await tap(tester, find.text('Finalizar treino'));
        await tap(tester, find.text('Salvar no histórico'));
        await tap(tester, find.text('Pular avaliação'));
        expect(values(_history(prefs).single.performedSets!), expected);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });

    testWidgets('desmarcar após retomar devolve o rascunho', (tester) async {
      await withClock(tester.binding.clock, () async {
        final checked = snapshot(await completeThroughChecklist(tester));
        await tester.pumpWidget(const SizedBox.shrink());
        await resume(tester, checked);
        final prefs = await _prefs();
        await tap(tester, checklist);

        final undone = snapshot(prefs);
        expect(undone.completed, [1]);
        expect(values(undone.performedSets!), [(1, 14.5, 8, true)]);
        expect(values(undone.setDrafts.values.toList()), [(2, 0.0, 7, true)]);

        await tap(tester, find.text(exercise.name));
        expect(find.text('0 kg · 7 rep.'), findsOneWidget);
        await tap(tester, find.text('Concluir série'));
        final completed = snapshot(prefs);
        expect(completed.completed, [2]);
        expect(values(completed.performedSets!), [
          (1, 14.5, 8, true),
          (2, 0.0, 7, true),
        ]);
        expect(completed.setDrafts, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });
  });

  testWidgets(
    'confirma os valores atuais sem alterar a ficha histórica de outro dia',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const exercise = Exercise(
        id: 'same-exercise',
        name: 'Exercício de teste',
        focus: 'Braços',
        sets: 3,
        weight: 10,
        reps: 10,
        restSeconds: 0,
      );
      const workout = Workout(
        id: 'same-workout',
        name: 'Ficha de teste',
        exercises: [exercise],
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await withClock(tester.binding.clock, () async {
        final previous = WorkoutRecord(
          id: 'previous-day',
          workoutId: workout.id,
          name: workout.name,
          date: clock.now().subtract(const Duration(days: 1)),
          minutes: 5,
          completedWorkout: true,
          performedSets: [
            for (var i = 1; i <= 3; i++)
              PerformedSet(
                exerciseId: exercise.id,
                name: exercise.name,
                focus: exercise.focus,
                ordinal: i,
                timed: false,
                measured: true,
                weight: 10,
                reps: 10,
              ),
          ],
        );
        await _openApp(
          tester,
          data: TrainingData(workouts: [workout], history: [previous]),
        );
        // Open the same workout explicitly rather than the rotating next workout.
        await tap(find.text('Começar treino'));
        await tap(find.text(exercise.name));
        await tap(find.text('Ficha'));
        await tap(find.text('Ajustar treino'));
        final editor = find.byKey(const ValueKey('workout-editor-list'));
        await tap(
          find.descendant(of: editor, matching: find.text(exercise.name)),
        );
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(3), '12');
        await tester.enterText(fields.at(4), '12');
        await tap(find.text('Salvar'));
        Navigator.of(tester.element(editor)).pop();
        await tester.pumpAndSettle();

        final values = find.byKey(const ValueKey('session-strength-values'));
        final prefs = await _prefs();
        ActiveSession snapshot() => ActiveSession.tryDecode(
          prefs.getString(TrainingStore.activeSessionKey),
        )!;
        expect(snapshot().workout.exercises.single.weight, 12);
        expect(snapshot().workout.exercises.single.reps, 12);
        expect(find.text('12 kg · 12 rep.'), findsOneWidget);
        expect(find.text('Dados da série'), findsNothing);
        expect(snapshot().setDrafts, isEmpty);

        // Tap the numbers; the adjustment starts at the visible prescription.
        await tap(values);
        final inputs = find.byType(TextFormField);
        expect(
          double.parse(
            tester
                .widget<TextFormField>(inputs.first)
                .controller!
                .text
                .replaceAll(',', '.'),
          ),
          12,
        );
        expect(
          tester.widget<TextFormField>(inputs.at(1)).controller!.text,
          '12',
        );
        await tap(find.byTooltip('Aumentar Carga'));
        expect(
          double.parse(
            tester
                .widget<TextFormField>(inputs.first)
                .controller!
                .text
                .replaceAll(',', '.'),
          ),
          12.5,
        );
        await tap(find.text('Cancelar'));
        expect(snapshot().setDrafts, isEmpty);
        expect(find.text('12 kg · 12 rep.'), findsOneWidget);

        await tap(find.text('Iniciar exercício'));
        await tester.pump(const Duration(milliseconds: 350));
        await tap(find.text('Concluir série'));
        expect(snapshot().performedSets!.single.measured, isTrue);
        expect(snapshot().performedSets!.single.weight, 12);
        expect(snapshot().performedSets!.single.reps, 12);
        await tester.pump(const Duration(milliseconds: 350));
        await tap(find.text('Concluir série'));
        expect(snapshot().performedSets, hasLength(2));
        await tester.pump(const Duration(milliseconds: 350));
        await tap(find.text('Concluir treino'));
        await tap(find.text('Confirmar conclusão'));
        await tap(find.text('Salvar no histórico'));
        await tap(find.text('Pular avaliação'));

        final data = TrainingData.decode(
          prefs.getString('miau_treino_data_v1')!,
        );
        final old = data.history.singleWhere(
          (record) => record.id == previous.id,
        );
        final now = data.history.singleWhere(
          (record) => record.id != previous.id,
        );
        expect(old.toJson(), previous.toJson());
        expect(now.performedSets, hasLength(3));
        expect(
          now.performedSets!.every(
            (set) => set.measured && set.weight == 12 && set.reps == 12,
          ),
          isTrue,
        );
        expect(data.workouts.single.exercises.single.weight, 12);
        expect(data.workouts.single.exercises.single.reps, 12);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );

  testWidgets('carga fracionada e zero retomam sem mudar a ficha', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _openApp(tester);
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agachamento sumô'));
    await tester.pumpAndSettle();
    final data = find.byKey(const ValueKey('session-strength-values'));
    await tester.ensureVisible(data);
    await tester.tap(data);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '10,25');
    await tester.enterText(find.byType(TextFormField).at(1), '0');
    String fieldValue(int index) => tester
        .widget<TextFormField>(find.byType(TextFormField).at(index))
        .controller!
        .text;
    await tester.tap(find.byTooltip('Aumentar Carga'));
    await tester.pump();
    expect(fieldValue(0), '10,75');
    await tester.tap(find.byTooltip('Diminuir Carga'));
    await tester.pump();
    expect(fieldValue(0), '10,25');
    await tester.tap(find.byTooltip('Aumentar Repetições'));
    await tester.pump();
    expect(fieldValue(1), '1');
    await tester.tap(find.byTooltip('Diminuir Repetições'));
    await tester.pump();
    expect(fieldValue(1), '0');
    await tester.tap(find.text('Salvar dados'));
    await tester.pumpAndSettle();

    final prefs = await _prefs();
    final saved = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(
      saved.workout.exercises.first.weight,
      _workout.exercises.first.weight,
    );
    expect(saved.setDrafts.values.single.weight, 10.25);
    expect(saved.setDrafts.values.single.reps, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await _openApp(tester, saved: saved);
    await _resumeExercise(tester, 'Agachamento sumô');
    expect(find.text('10,25 kg · 0 rep.'), findsOneWidget);
    await tester.tap(find.text('Iniciar exercício'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Concluir série'));
    await tester.pumpAndSettle();

    final restoredPrefs = await _prefs();
    final recorded = ActiveSession.tryDecode(
      restoredPrefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(recorded.setDrafts, isEmpty);
    expect(recorded.performedSets!.single.weight, 10.25);
    expect(recorded.performedSets!.single.reps, 0);
    expect(recorded.performedSets!.single.measured, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'treino em paralelo mantém rascunhos e grava cada série uma vez',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const exercise = Exercise(
        id: 'squat',
        name: 'Agachamento de teste',
        focus: 'Pernas',
        sets: 3,
        weight: 20,
        reps: 12,
        restSeconds: 12,
      );
      const workout = Workout(
        id: 'parallel',
        name: 'Força',
        exercises: [exercise],
      );
      const data = TrainingData(workouts: [workout], history: []);
      final indicator = find.byType(ActiveWorkoutIndicator);
      final minimizeButton = find.byTooltip('Minimizar treino');

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> minimize() async {
        await tester.tap(minimizeButton);
        await tester.pump();
        await tester.pump();
        expect(indicator, findsOneWidget);
      }

      List<(int, double?, int?)> values(List<PerformedSet> sets) => [
        for (final set in sets) (set.ordinal, set.weight, set.reps),
      ];

      await withClock(tester.binding.clock, () async {
        await _openApp(tester, data: data);
        var prefs = await _prefs();
        ActiveSession snapshot() => ActiveSession.tryDecode(
          prefs.getString(TrainingStore.activeSessionKey),
        )!;

        await tap(find.text('Começar treino'));
        await tap(find.text(exercise.name));
        await tap(find.text('Iniciar exercício'));
        expect(find.text('20 kg · 12 rep.'), findsOneWidget);
        await tap(find.byKey(const ValueKey('session-strength-values')));
        await tap(find.byTooltip('Aumentar Carga'));
        await tap(find.byTooltip('Aumentar Carga'));
        final firstFields = find.byType(TextFormField);
        expect(
          double.parse(
            tester
                .widget<TextFormField>(firstFields.at(0))
                .controller!
                .text
                .replaceAll(',', '.'),
          ),
          21,
        );
        await tester.enterText(firstFields.at(1), '9');
        await tap(find.text('Salvar dados'));

        final id = snapshot().id;
        expect(id, isNotNull);
        await minimize();
        await tester.tap(find.widgetWithText(NavigationDestination, 'GymCats'));
        await tester.pump();
        expect(values(snapshot().setDrafts.values.toList()), [(1, 21.0, 9)]);
        expect(snapshot().performedSets, isEmpty);
        expect(_history(prefs), isEmpty);
        await tap(indicator);
        expect(find.text('21 kg · 9 rep.'), findsOneWidget);
        await tap(find.text('Concluir série'));
        expect(values(snapshot().performedSets!), [(1, 21.0, 9)]);
        expect(snapshot().setDrafts, isEmpty);

        await minimize();
        await tap(find.widgetWithText(NavigationDestination, 'Histórico'));
        await tester.pump(const Duration(seconds: 13));
        await tap(indicator);
        expect(find.text('Série 2 de 3'), findsOneWidget);
        expect(find.text('21 kg · 9 rep.'), findsOneWidget);
        await tap(find.byKey(const ValueKey('session-strength-values')));
        final fields = find.byType(TextFormField);
        expect(
          double.parse(
            tester
                .widget<TextFormField>(fields.at(0))
                .controller!
                .text
                .replaceAll(',', '.'),
          ),
          21,
        );
        expect(
          tester.widget<TextFormField>(fields.at(1)).controller!.text,
          '9',
        );
        await tester.enterText(fields.at(0), '0');
        await tester.enterText(fields.at(1), '7');
        await tap(find.text('Salvar dados'));
        await minimize();
        final saved = snapshot();
        expect(saved.id, id);
        expect(values(saved.performedSets!), [(1, 21.0, 9)]);
        expect(values(saved.setDrafts.values.toList()), [(2, 0.0, 7)]);

        // Recreate the app from the snapshot saved while minimized.
        await tester.pumpWidget(const SizedBox.shrink());
        await _openApp(tester, saved: saved, data: data);
        prefs = await _prefs();
        await tap(kIsWeb ? indicator : find.text('Continuar treino'));
        expect(find.text('0 kg · 7 rep.'), findsOneWidget);

        await tap(find.text('Concluir série'));
        expect(values(snapshot().performedSets!), [(1, 21.0, 9), (2, 0.0, 7)]);
        await tester.pump(const Duration(seconds: 13));
        await tester.pumpAndSettle();
        expect(find.text('Série 3 de 3'), findsOneWidget);
        expect(find.text('0 kg · 7 rep.'), findsOneWidget);
        expect(snapshot().setDrafts, isEmpty);
        // Rest expiry starts the 650 ms anti-double-tap guard. Wait for it
        // before performing a deliberate tap to complete the final set.
        await tester.pump(const Duration(milliseconds: 700));
        await tap(find.text('Concluir treino'));
        await tap(find.text('Confirmar conclusão'));
        await tap(find.text('Salvar no histórico'));
        await tap(find.text('Pular avaliação'));

        final persisted = TrainingData.decode(
          prefs.getString('miau_treino_data_v1')!,
        );
        final record = persisted.history.single;
        expect(record.id, id);
        expect(record.completedWorkout, isTrue);
        expect(values(record.performedSets!), [
          (1, 21.0, 9),
          (2, 0.0, 7),
          (3, 0.0, 7),
        ]);
        expect(persisted.workouts.single.exercises.single.weight, 20);
        expect(persisted.workouts.single.exercises.single.reps, 12);
        expect(prefs.getString(TrainingStore.activeSessionKey), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );

  testWidgets('última série registra o tempo do toque anterior ao diálogo', (
    tester,
  ) async {
    final saved = ActiveSession(
      id: 'timed-confirm',
      workout: const Workout(
        id: 'timed',
        name: 'Treino por tempo',
        exercises: [
          Exercise(
            id: 'wall',
            name: 'Prancha',
            focus: 'Abdômen',
            durationSeconds: 60,
          ),
        ],
      ),
      started: tester.binding.clock.now().subtract(const Duration(minutes: 15)),
      completed: const [0],
      exerciseIndex: 0,
    );
    await withClock(tester.binding.clock, () async {
      await _openApp(tester, saved: saved);
      await _resumeExercise(tester, 'Prancha');
    });
    await tester.tap(find.text('Iniciar exercício'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(seconds: 5));
    final prefs = await _prefs();
    final started = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    final deadline = started.timedDeadlines['wall']!;
    final tappedAt = tester.binding.clock.now();
    final expected = measuredTimedSeconds(
      deadline: deadline,
      completedAt: tappedAt,
      plannedSeconds: 60,
    );
    expect(expected, inInclusiveRange(4, 10));
    await tester.tap(find.text('Concluir treino'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    await tester.tap(find.text('Confirmar conclusão'));
    await tester.pumpAndSettle();
    final recorded = ActiveSession.tryDecode(
      prefs.getString(TrainingStore.activeSessionKey),
    )!;
    expect(recorded.performedSets!.single.seconds, expected);
    expect(recorded.lastActivity, tappedAt);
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

  testWidgets('recupera descanso minimizado e avança sem abrir a sessão', (
    tester,
  ) async {
    await withClock(tester.binding.clock, () async {
      final now = clock.now();
      final saved = ActiveSession(
        id: 'hidden-rest-recovery',
        workout: _workout,
        started: now.subtract(const Duration(minutes: 2)),
        completed: [_workout.exercises.first.completionCount, 0, 0],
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
  });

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
            for (final exercise in _workout.exercises) exercise.completionCount,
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
