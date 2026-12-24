import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('V1/V2 merge preserves measured zero and never downgrades', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    final base = await trainingCloudPayload(store);
    final remote = jsonDecode(jsonEncode(base)) as CloudMap;
    remote['data']['workouts'][0]['exercises'][1]['weight'] = 42;
    expect(base['version'], 1);
    await store.addRecord(
      WorkoutRecord(
        id: 'measured',
        name: 'Treino A',
        date: DateTime(2026, 12, 24),
        minutes: 10,
        performedSets: const [
          PerformedSet(
            exerciseId: 'a1',
            name: 'Exercício',
            focus: '',
            ordinal: 1,
            timed: false,
            measured: true,
            reps: 0,
          ),
        ],
      ),
    );
    final local = await trainingCloudPayload(store);
    expect(local['version'], 2);
    final plan = TrainingMerge(local, remote, base: base);
    final merged = plan.resolve({});
    expect(plan.conflicts, isEmpty);
    expect(merged['version'], 2);
    expect(merged.containsKey('activeSession'), isFalse);
    final mergedBackup = validateTrainingCloud(merged);
    await mergedBackup.restore(store);
    expect(store.data.workouts.first.exercises[1].weight, 42);
    final restored = store.data.history.single.performedSets!.single;
    expect(restored.reps, 0);
    expect(restored.weight, isNull);
    expect(restored.measured, isTrue);

    final withoutMetrics = jsonDecode(jsonEncode(merged)) as CloudMap;
    withoutMetrics['data']['history'] = [];
    withoutMetrics['version'] = 1;
    final deletion = TrainingMerge(withoutMetrics, merged, base: merged);
    final next = deletion.resolve({});
    expect(deletion.conflicts, isEmpty);
    expect(next['version'], 2);
    expect(validateTrainingCloud(next).data.history, isEmpty);
    expect(cloudDataEqual(withoutMetrics, next), isTrue);
    expect(cloudEqual(withoutMetrics, next), isFalse);
    expect(preserveCloudVersion(withoutMetrics, base: merged)['version'], 2);
    expect(preserveCloudVersion(base, remote: remote)['version'], 1);
  });

  test(
    'cloud rejects live session drafts and V1 disguised as measured data',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final payload = await trainingCloudPayload(store);
      expect(
        () => validateTrainingCloud({...payload, 'activeSession': null}),
        throwsFormatException,
      );
      expect(
        () => validateTrainingCloud({...payload, 'setDrafts': []}),
        throwsFormatException,
      );
      final nested = jsonDecode(jsonEncode(payload)) as CloudMap;
      nested['data']['setDrafts'] = [];
      expect(() => validateTrainingCloud(nested), throwsFormatException);
      final wrongVersion = jsonDecode(jsonEncode(payload)) as CloudMap;
      wrongVersion['data']['history'] = [
        {
          'id': 'new',
          'name': 'Treino',
          'date': DateTime(2026, 12, 24).toIso8601String(),
          'minutes': 1,
          'performedSets': [
            {
              'exerciseId': 'a1',
              'name': 'Agachamento',
              'focus': '',
              'ordinal': 1,
              'timed': false,
              'measured': true,
              'reps': 0,
            },
          ],
        },
      ];
      expect(() => validateTrainingCloud(wrongVersion), throwsFormatException);
      expect(
        validateTrainingCloud({
          ...wrongVersion,
          'version': 2,
        }).data.history.single.performedSets!.single.reps,
        0,
      );
    },
  );

  test('cloud merge preserves independent edits and deletion', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    await store.load();
    final base = await trainingCloudPayload(store);
    final local = await trainingCloudPayload(store);
    final remote = await trainingCloudPayload(store);
    final localExercises = local['data']['workouts'][0]['exercises'] as List;
    localExercises.removeAt(0);
    remote['data']['workouts'][0]['exercises'][1]['weight'] = 42;
    final plan = TrainingMerge(local, remote, base: base);
    final merged = validateTrainingCloud(plan.resolve({}));
    expect(plan.conflicts, isEmpty);
    expect(merged.data.workouts.single.exercises.length, 2);
    expect(merged.data.workouts.single.exercises.first.weight, 42);
    store.dispose();
  });
  test(
    'preserves remote exercise order with independent local edits',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final base = await trainingCloudPayload(store);
      final local = await trainingCloudPayload(store);
      final remote = await trainingCloudPayload(store);
      final localExercises = local['data']['workouts'][0]['exercises'] as List;
      final remoteExercises =
          remote['data']['workouts'][0]['exercises'] as List;
      final first = localExercises.first['id'] as String;
      localExercises.first['weight'] = 44;
      final moved = remoteExercises.removeAt(0);
      remoteExercises.add(moved);
      final plan = TrainingMerge(local, remote, base: base);
      final merged = validateTrainingCloud(plan.resolve({}));
      expect(plan.conflicts, isEmpty);
      expect(merged.data.workouts.single.exercises.last.id, first);
      expect(merged.data.workouts.single.exercises.last.weight, 44);
    },
  );

  test(
    'session identities survive a round trip and reject duplicates',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final date = DateTime(2026, 12, 14);
      for (final id in ['one', 'two']) {
        await store.addRecord(
          WorkoutRecord(id: id, name: 'A', date: date, minutes: 20),
        );
      }
      final payload = await trainingCloudPayload(store);
      expect(validateTrainingCloud(payload).data.history.map((r) => r.id), [
        'two',
        'one',
      ]);
      final history = payload['data']['history'] as List;
      history.add(Map<String, dynamic>.from(history.first as Map));
      expect(() => validateTrainingCloud(payload), throwsFormatException);
    },
  );

  test(
    'reminders survive a cloud restore and old backups remain compatible',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final old = await trainingCloudPayload(store);
      expect(validateTrainingCloud(old).reminder, isNull);
      final remote = jsonDecode(jsonEncode(old)) as CloudMap;
      remote['workoutReminder'] = {
        'minute': 1080,
        'days': [1, 3, 5],
      };
      final merged = TrainingMerge(old, remote, base: old).resolve({});
      await validateTrainingCloud(merged).restore(store);
      final reminder = await AppSettings().backupReminder();
      expect(reminder?.minute, 1080);
      expect(reminder?.days, [1, 3, 5]);
      await TrainingBackup.decode(jsonEncode(old)).restore(store);
      expect((await AppSettings().backupReminder())?.minute, 1080);
      remote['workoutReminder'] = {
        'minute': 1440,
        'days': [1],
      };
      expect(() => validateTrainingCloud(remote), throwsFormatException);
    },
  );
}
