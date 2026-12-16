import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_publish.dart';
import 'package:miau_treino/fitness_session.dart';
import 'package:miau_treino/fitness_sync.dart';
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

  test('delivery cache keeps only recent valid hashes for current account', () {
    final now = DateTime.utc(2026, 12, 16);
    final recent = now.millisecondsSinceEpoch;
    final valid = fitnessSessionKey('alice', session('valid'));
    final old = fitnessSessionKey('alice', session('old'));
    final future = fitnessSessionKey('alice', session('future'));
    final data = {
      'user': 'alice',
      'keys': {
        valid: recent,
        old: now.subtract(const Duration(days: 9)).millisecondsSinceEpoch,
        future: now.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        'fitness:invalid': recent,
      },
    };
    expect(fitnessDeliveryCache(data, 'alice', now), {valid: recent});
    expect(fitnessDeliveryCache(data, 'bob', now), isEmpty);
    expect(fitnessDeliveryCache(null, 'alice', now), isEmpty);
  });
}
