import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_publish.dart';
import 'package:miau_treino/fitness_session.dart';
import 'package:miau_treino/models.dart';

void main() {
  final start = DateTime.utc(2026, 12, 16, 10);
  final end = start.add(const Duration(minutes: 30));
  FitnessSession session(String id) => FitnessSession.parse({
    'id': id,
    'origin': samsungHealthOrigin,
    'exerciseType': 70,
    'startMs': start.millisecondsSinceEpoch,
    'endMs': end.millisecondsSinceEpoch,
  }, now: end)!;

  test('fitness identity is stable, hashed and scoped to account', () {
    final key = fitnessSessionKey('alice', session('raw-id'));
    expect(key, matches(r'^fitness:[0-9a-f]{64}$'));
    expect(key, fitnessSessionKey('alice', session('raw-id')));
    expect(key, isNot(fitnessSessionKey('bob', session('raw-id'))));
    expect(key, isNot(fitnessSessionKey('alice', session('other-id'))));
  });

  test('overlapping local workouts are excluded conservatively', () {
    final imported = session('a');
    expect(
      possiblySameWorkout(imported, [
        WorkoutRecord(name: 'A', date: end, minutes: 30),
      ]),
      isTrue,
    );
    expect(
      possiblySameWorkout(imported, [
        WorkoutRecord(
          name: 'A',
          date: end.subtract(const Duration(days: 1)),
          minutes: 30,
        ),
      ]),
      isFalse,
    );
  });
}
