import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _record(String name, String date) => {
  'name': name,
  'date': date,
  'minutes': 40,
  'muscleGroups': ['glúteos'],
};

Future<TrainingStore> _loadWith(Object saved) async {
  SharedPreferences.setMockInitialValues({
    'miau_treino_data_v1': saved is String ? saved : jsonEncode(saved),
  });
  final store = TrainingStore();
  addTearDown(store.dispose);
  await store.load();
  return store;
}

void main() {
  test('one invalid record does not discard the rest of the history', () async {
    final store = await _loadWith({
      'version': 1,
      'workouts': [
        {'id': 'A', 'name': 'Treino A', 'exercises': []},
      ],
      'history': [
        _record('Treino A', '2026-12-01T10:00:00'),
        {'name': 5, 'date': '2026-12-02T10:00:00', 'minutes': '40'},
        {'name': 'Sem data', 'minutes': 30},
        _record('Treino A', '2026-12-03T10:00:00'),
      ],
    });

    // The record with odd types is kept with defaults; only the one without
    // a date is skipped.
    expect(store.data.history, hasLength(3));
    expect(store.data.history[1].name, 'Treino');
    expect(store.data.history[1].minutes, 0);
    expect(store.loadSkippedData, isTrue);

    final preferences = await SharedPreferences.getInstance();
    final copy = preferences.getString(TrainingStore.recoveryKey);
    expect(copy, contains('Sem data'));
  });

  test('wrong list item types are dropped instead of failing later', () async {
    final store = await _loadWith({
      'version': 1,
      'workouts': [],
      'history': [
        {
          ..._record('Treino A', '2026-12-01T10:00:00'),
          'performedExercises': [1, 'Agachamento'],
          'muscleGroups': ['glúteos', null],
        },
      ],
    });
    final record = store.data.history.single;
    expect(record.performedExercises, ['Agachamento']);
    expect(record.muscleGroups, ['glúteos']);
  });

  test('an unreadable save is kept before the starter plan is saved', () async {
    final store = await _loadWith('{"workouts": [');
    expect(store.loadSkippedData, isTrue);
    expect(store.data.history, isEmpty);

    await store.addWorkout('Novo treino');

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(TrainingStore.recoveryKey), '{"workouts": [');
  });

  test('the first recovery copy is not replaced by a later one', () async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': '[1]',
      'miau_treino_data_v1_recovery': 'primeira cópia',
    });
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(TrainingStore.recoveryKey), 'primeira cópia');
  });

  test('valid data loads without a recovery copy', () async {
    final store = await _loadWith({
      'version': 1,
      'workouts': [],
      'history': [_record('Treino A', '2026-12-01T10:00:00')],
    });
    expect(store.loadSkippedData, isFalse);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(TrainingStore.recoveryKey), isNull);
  });

  test('missing ids are stable between loads', () {
    const source =
        '{"workouts":[{"name":"Sem id","exercises":[{"name":"Remada"},'
        '{"name":"Supino"}]}],"history":[]}';
    final first = TrainingData.decode(source).workouts.single;
    final second = TrainingData.decode(source).workouts.single;
    expect(first.id, second.id);
    expect(first.exercises.map((e) => e.id), second.exercises.map((e) => e.id));
    expect(first.exercises.map((e) => e.id).toSet(), hasLength(2));
  });

  test(
    'deleting a record removes that record even if the list changed',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final older = WorkoutRecord(
        name: 'Antigo',
        date: DateTime(2026, 12, 1),
        minutes: 30,
      );
      await store.addRecord(older);
      // A new record arrives while the confirmation dialog is open.
      await store.addRecord(
        WorkoutRecord(name: 'Novo', date: DateTime(2026, 12, 2), minutes: 30),
      );
      await store.deleteRecord(older);
      expect(store.data.history.map((r) => r.name), ['Novo']);
    },
  );

  group('backup import rejects fields that would break the app later', () {
    String backupWith(Map<String, Object?> record) => jsonEncode({
      'format': 'miau-treino-backup',
      'version': 1,
      'data': {
        'version': 1,
        'workouts': [],
        'history': [record],
        'paymentDue': null,
        'monthlyAmount': 0,
      },
      'userName': null,
      'namePrompted': true,
      'notificationsEnabled': null,
      'automaticUpdatesEnabled': true,
    });

    final valid = _record('Treino A', '2026-12-01T10:00:00');

    test('accepts a complete record', () {
      final backup = TrainingBackup.decode(
        backupWith({
          ...valid,
          'rating': 'sofa',
          'workoutId': 'A',
          'performedExercises': ['Agachamento'],
          'completedWorkout': true,
        }),
      );
      expect(backup.data.history.single.performedExercises, ['Agachamento']);
    });

    for (final (field, value) in [
      ('performedExercises', [1]),
      ('workoutId', 3),
      ('rating', 'muito bom'),
      ('completedWorkout', 'sim'),
    ]) {
      test('rejects $field = $value', () {
        expect(
          () => TrainingBackup.decode(backupWith({...valid, field: value})),
          throwsFormatException,
        );
      });
    }
  });
}
