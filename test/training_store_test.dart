import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'ajuste de carga da sessão preserva a ficha editada em outra aba',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final workout = store.data.workouts.first;
      final items = workout.exercises.reversed.toList();
      await store.saveWorkout(
        workout.copyWith(name: 'Ficha revisada', exercises: items),
      );
      await store.saveSessionLoad(workout.id, items.last.id, weight: 19.5);
      final saved = store.data.workouts.first;
      expect(saved.name, 'Ficha revisada');
      expect(saved.exercises.map((e) => e.id), items.map((e) => e.id));
      expect(saved.exercises.last.weight, 19.5);
      await store.deleteWorkout(workout.id);
      await store.saveSessionLoad(workout.id, items.last.id, weight: 22);
      expect(store.data.workouts.any((item) => item.id == workout.id), isFalse);
    },
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'creating and editing a workout persists all exercise settings',
    () async {
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.addWorkout('Treino de sábado');
      final original = store.data.workouts.last;
      expect(original.exercises, isEmpty);
      const added = Exercise(
        id: 'agachamento',
        name: 'Agachamento',
        focus: 'Glúteos',
      );
      await store.saveWorkout(original.copyWith(exercises: [added]));
      final edited = added.copyWith(
        sets: 4,
        reps: 8,
        weight: 12.5,
        restSeconds: 45,
      );
      await store.saveWorkout(original.copyWith(exercises: [edited]));

      final restored = TrainingStore();
      addTearDown(restored.dispose);
      await restored.load();
      final workout = restored.data.workouts.singleWhere(
        (workout) => workout.id == original.id,
      );
      expect(workout.name, 'Treino de sábado');
      expect(workout.exercises.single.toJson(), edited.toJson());
    },
  );

  test('logs completed workouts most recent first with duration', () async {
    final store = TrainingStore();
    addTearDown(store.dispose);
    final first = WorkoutRecord(
      name: 'Treino A',
      date: DateTime(2026, 12, 7, 15),
      minutes: 20,
    );
    final second = WorkoutRecord(
      name: 'Treino B',
      date: DateTime(2026, 12, 8, 18),
      minutes: 30,
    );
    await store.addRecord(first);
    await store.addRecord(second);

    final restored = TrainingStore();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.data.history.map((record) => record.toJson()), [
      second.toJson(),
      first.toJson(),
    ]);
  });

  test('next workout follows the latest saved ficha and wraps around', () {
    const workouts = [
      Workout(id: 'A', name: 'Treino A', exercises: []),
      Workout(id: 'B', name: 'Treino B', exercises: []),
      Workout(id: 'C', name: 'Treino C', exercises: []),
      Workout(id: 'D', name: 'Treino D', exercises: []),
    ];
    final c = WorkoutRecord(
      name: 'Treino C',
      workoutId: 'C',
      date: DateTime(2026, 12, 10),
      minutes: 20,
    );
    final d = WorkoutRecord(
      name: 'Treino D',
      date: DateTime(2026, 12, 11),
      minutes: 20,
    );
    expect(
      const TrainingData(workouts: workouts, history: []).nextWorkout?.id,
      'A',
    );
    expect(TrainingData(workouts: workouts, history: [c]).nextWorkout?.id, 'D');
    final data = TrainingData(workouts: workouts, history: [c, d]);
    expect(TrainingData.decode(data.encode()).nextWorkout?.id, 'A');
    expect(WorkoutRecord.fromJson(c.toJson()).workoutId, 'C');
    expect(
      TrainingData(workouts: [workouts.first], history: [d]).nextWorkout?.id,
      'A',
    );
    expect(TrainingData(workouts: [], history: [c]).nextWorkout, isNull);
  });

  test('retains more than 100 workout records after reload', () async {
    final store = TrainingStore();
    addTearDown(store.dispose);
    for (var index = 0; index < 101; index++) {
      await store.addRecord(
        WorkoutRecord(
          name: 'Treino $index',
          date: DateTime(2026).add(Duration(days: index)),
          minutes: 20,
        ),
      );
    }

    final restored = TrainingStore();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.data.history, hasLength(101));
    expect(restored.data.history.first.name, 'Treino 100');
    expect(restored.data.history.last.name, 'Treino 0');
  });

  test(
    'paid membership advances a single month and retains billing day',
    () async {
      final store = TrainingStore();
      addTearDown(store.dispose);
      final january = DateTime(2027, 1, 30);
      await store.savePayment(dueDate: january, amount: 120);
      await store.markPaymentPaid(january);
      expect(store.data.paymentDue, DateTime(2027, 2, 28));
      await expectLater(store.markPaymentPaid(january), throwsStateError);
      final restored = TrainingStore();
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.data.paymentDay, 30);
      await restored.addRecord(
        WorkoutRecord(name: 'Treino A', date: january, minutes: 20),
      );
      await restored.markPaymentPaid(DateTime(2027, 2, 28));
      expect(restored.data.paymentDue, DateTime(2027, 3, 30));
      expect(restored.data.monthlyAmount, 120);
      expect(restored.data.history, hasLength(1));
    },
  );

  test('legacy payment date rolls over the year without skipping months', () {
    final data = TrainingData(
      workouts: [],
      history: [],
      paymentDue: DateTime(2026, 12, 31),
    );
    expect(
      TrainingData.decode(data.encode()).nextPaymentDue,
      DateTime(2027, 1, 31),
    );
    expect(
      TrainingData(
        workouts: [],
        history: [],
        paymentDue: DateTime(2028, 1, 31),
      ).nextPaymentDue,
      DateTime(2028, 2, 29),
    );
  });

  test('opens with a starter workout when saved data is invalid', () async {
    SharedPreferences.setMockInitialValues({'miau_treino_data_v1': '{'});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    expect(store.data.workouts, isNotEmpty);
    expect(store.data.history, isEmpty);
  });
}
