import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'creating and editing a workout persists all exercise settings',
    () async {
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.addWorkout('Treino de sábado');
      final original = store.data.workouts.last;
      final edited = original.exercises.single.copyWith(
        name: 'Agachamento',
        focus: 'Glúteos',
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

  test('opens with a starter workout when saved data is invalid', () async {
    SharedPreferences.setMockInitialValues({'miau_treino_data_v1': '{'});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    expect(store.data.workouts, isNotEmpty);
    expect(store.data.history, isEmpty);
  });
}
