import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/active_session.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('restores a training backup in a fresh installation', () async {
    final source = TrainingStore();
    await source.load();
    await source.saveUserName('Clara');
    await source.addWorkout('Treino B');
    await source.addRecord(
      WorkoutRecord(name: 'Treino B', date: DateTime(2026, 12, 9), minutes: 30),
    );
    await source.savePayment(dueDate: DateTime(2027, 1, 9), amount: 120);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(AppSettings.notificationsKey, true);
    await AppSettings().setAutomaticUpdatesEnabled(false);

    final file = await TrainingBackup.encode(source);
    SharedPreferences.setMockInitialValues({});
    final destination = TrainingStore();
    await destination.load();
    await TrainingBackup.decode(file).restore(destination);

    final reopened = TrainingStore();
    await reopened.load();
    expect(reopened.data.encode(), source.data.encode());
    expect(reopened.userName, 'Clara');
    expect(reopened.shouldAskForName, isFalse);
    final settings = await AppSettings().load();
    expect(settings.notificationsEnabled, isTrue);
    expect(settings.automaticUpdatesEnabled, isFalse);
  });

  test(
    'backup restaura dados reais e rascunho sem alarme de outro aparelho',
    () async {
      final source = TrainingStore();
      await source.load();
      final workout = source.data.workouts.first;
      final exercise = workout.exercises.first;
      final now = DateTime(2026, 12, 24);
      PerformedSet series(int ordinal) => PerformedSet(
        exerciseId: exercise.id,
        name: exercise.name,
        focus: exercise.focus,
        ordinal: ordinal,
        timed: false,
        measured: true,
        weight: 0,
      );
      await source.addRecord(
        WorkoutRecord(
          id: 'hist',
          workoutId: workout.id,
          name: workout.name,
          date: now.subtract(const Duration(days: 1)),
          minutes: 15,
          performedSets: [series(1)],
        ),
      );
      await source.saveActiveSession(
        ActiveSession(
          id: 'active',
          workout: workout,
          started: now,
          exerciseIndex: 0,
          completed: [1, for (final _ in workout.exercises.skip(1)) 0],
          performedSets: [series(1)],
          setDrafts: {exercise.id: series(2)},
          restNotificationId: 'outro-aparelho',
        ),
      );

      final backup = TrainingBackup.decode(await TrainingBackup.encode(source));
      final cloud = await trainingCloudPayload(source);
      expect(cloud['version'], 2);
      expect(cloud.containsKey('activeSession'), isFalse);
      expect(validateTrainingCloud(cloud).data.history, hasLength(1));
      SharedPreferences.setMockInitialValues({});
      await backup.restore(TrainingStore());
      final reopened = TrainingStore();
      await reopened.load();
      expect(reopened.data.history.single.performedSets!.single.weight, 0);
      expect(reopened.activeSession!.performedSets!.single.reps, isNull);
      expect(reopened.activeSession!.setDrafts[exercise.id]!.ordinal, 2);
      expect(reopened.activeSession!.restNotificationId, isNull);
    },
  );

  test('reader novo aceita v1 e v2 preserva zero e ausência', () async {
    final store = TrainingStore();
    await store.load();
    final legacy =
        jsonDecode(await TrainingBackup.encode(store)) as Map<String, dynamic>;
    legacy['version'] = 1;
    final restoredLegacy = TrainingBackup.decode(jsonEncode(legacy));
    expect(restoredLegacy.data.encode(), store.data.encode());
    expect((await trainingCloudPayload(store))['version'], 1);
    legacy['data']['history'] = [
      {
        'name': 'Legado',
        'date': DateTime(2026, 12, 23).toIso8601String(),
        'minutes': 1,
        'performedSets': [
          {
            'exerciseId': 'a',
            'name': 'A',
            'focus': '',
            'ordinal': 1,
            'timed': false,
            'weight': 0,
          },
        ],
      },
    ];
    final oldSet = TrainingBackup.decode(
      jsonEncode(legacy),
    ).data.history.single.performedSets!.single;
    expect(oldSet.weight, 0);
    expect(oldSet.reps, isNull);
    expect(oldSet.measured, isFalse);
    expect(validateTrainingCloud(legacy).data.history, hasLength(1));

    await store.addRecord(
      WorkoutRecord(
        id: 'zeros',
        name: 'Treino',
        date: DateTime(2026, 12, 24),
        minutes: 1,
        performedSets: const [
          PerformedSet(
            exerciseId: 'a',
            name: 'A',
            focus: '',
            ordinal: 1,
            timed: false,
            measured: true,
            reps: 0,
          ),
          PerformedSet(
            exerciseId: 'b',
            name: 'B',
            focus: '',
            ordinal: 1,
            timed: true,
            measured: true,
            seconds: 0,
            speed: 0,
          ),
        ],
      ),
    );
    final exported = await TrainingBackup.encode(store);
    final document = jsonDecode(exported) as Map<String, dynamic>;
    expect(document['version'], 2);
    final saved = TrainingBackup.decode(exported).data.history.single;
    expect(saved.performedSets!.first.reps, 0);
    expect(saved.performedSets!.first.weight, isNull);
    expect(saved.performedSets!.last.seconds, 0);
    expect(saved.performedSets!.last.speed, 0);
    expect(saved.performedSets!.last.measured, isTrue);
    expect(validateTrainingCloud(document).data.history, hasLength(1));
    final cloud = await trainingCloudPayload(store);
    expect(cloud['version'], 2);
    expect(cloud.containsKey('activeSession'), isFalse);
    expect(
      validateTrainingCloud(
        cloud,
      ).data.history.single.performedSets!.first.reps,
      0,
    );
    expect(
      () => validateTrainingCloud({...cloud, 'version': 1}),
      throwsFormatException,
    );
  });

  test('nuvem v1 não inclui sessão ativa nem rascunho', () async {
    final store = TrainingStore();
    await store.load();
    final workout = store.data.workouts.first;
    final exercise = workout.exercises.first;
    await store.saveActiveSession(
      ActiveSession(
        workout: workout,
        started: DateTime(2026, 12, 24),
        completed: [for (final _ in workout.exercises) 0],
        exerciseIndex: 0,
        setDrafts: {
          exercise.id: PerformedSet(
            exerciseId: exercise.id,
            name: exercise.name,
            focus: exercise.focus,
            ordinal: 1,
            timed: false,
            measured: true,
            weight: 0,
          ),
        },
      ),
    );
    final cloud = await trainingCloudPayload(store);
    expect(cloud['version'], 1);
    expect(cloud.containsKey('activeSession'), isFalse);
    final local = TrainingBackup.decode(await TrainingBackup.encode(store));
    expect(local.activeSession!.setDrafts[exercise.id]!.weight, 0);
  });

  test(
    'backup ativo inválido é rejeitado antes de substituir os dados',
    () async {
      final store = TrainingStore();
      await store.load();
      await store.saveUserName('Manter');
      final before = store.data.encode();
      final raw =
          jsonDecode(await TrainingBackup.encode(store))
              as Map<String, dynamic>;
      final workout = store.data.workouts.first;
      final exercise = workout.exercises.first;
      final snapshot = ActiveSession(
        id: 'fixture',
        workout: workout,
        started: DateTime(2026, 12, 24),
        completed: [1, for (final _ in workout.exercises.skip(1)) 0],
        exerciseIndex: 0,
        performedSets: [
          PerformedSet(
            exerciseId: exercise.id,
            name: exercise.name,
            focus: exercise.focus,
            ordinal: 1,
            timed: false,
            measured: true,
            reps: 0,
          ),
        ],
      );
      Map<String, dynamic> fresh() {
        final copy = jsonDecode(jsonEncode(raw)) as Map<String, dynamic>;
        copy['activeSession'] = jsonDecode(snapshot.encode());
        return copy;
      }

      final zero = fresh();
      zero['activeSession']['workout']['exercises'][0]['sets'] = 0;
      final duplicate = fresh();
      duplicate['activeSession']['workout']['exercises'][1]['id'] = exercise.id;
      final pastOrdinal = fresh();
      pastOrdinal['activeSession']['performedSets'][0]['ordinal'] = 2;
      final duplicateDraft = fresh();
      final draft = {
        ...Map<String, dynamic>.from(
          duplicateDraft['activeSession']['performedSets'][0] as Map,
        ),
        'ordinal': 2,
      };
      duplicateDraft['activeSession']['setDrafts'] = [draft, draft];
      final wrongKind = fresh();
      wrongKind['activeSession']['performedSets'][0]['timed'] = true;
      for (final invalid in [
        zero,
        duplicate,
        pastOrdinal,
        duplicateDraft,
        wrongKind,
      ]) {
        expect(
          () => TrainingBackup.decode(jsonEncode(invalid)),
          throwsFormatException,
        );
      }
      expect(store.data.encode(), before);
      expect(store.userName, 'Manter');
      expect(store.activeSession, isNull);
    },
  );

  test('falha ao restaurar backup ativo reverte o journal completo', () async {
    final source = TrainingStore();
    await source.load();
    final workout = source.data.workouts.first;
    await source.saveActiveSession(
      ActiveSession(
        id: 'imported',
        workout: workout,
        started: DateTime(2026, 12, 24),
        completed: [for (final _ in workout.exercises) 0],
        exerciseIndex: 0,
      ),
    );
    final backup = TrainingBackup.decode(await TrainingBackup.encode(source));
    SharedPreferences.setMockInitialValues({});
    var failNextDataWrite = false;
    final target = TrainingStore(
      writeString: (prefs, key, value) async {
        if (failNextDataWrite && key == 'miau_treino_data_v1') {
          failNextDataWrite = false;
          return false;
        }
        return prefs.setString(key, value);
      },
    );
    await target.load();
    await target.saveUserName('Manter');
    await target.addWorkout('Ficha anterior');
    final before = target.data.encode();
    failNextDataWrite = true;
    await expectLater(backup.restore(target), throwsStateError);
    final reopened = TrainingStore();
    await reopened.load();
    expect(reopened.data.encode(), before);
    expect(reopened.userName, 'Manter');
    expect(reopened.activeSession, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(TrainingStore.restoreJournalKey), isNull);
  });

  test('rejects incompatible files and malformed records', () async {
    final store = TrainingStore();
    final document =
        jsonDecode(await TrainingBackup.encode(store)) as Map<String, dynamic>;
    expect(() => TrainingBackup.decode('{"version":1}'), throwsFormatException);

    final data = document['data'] as Map<String, dynamic>;
    data['history'] = [
      {'name': 'Treino B', 'date': 'data inválida', 'minutes': 30},
    ];
    expect(
      () => TrainingBackup.decode(jsonEncode(document)),
      throwsFormatException,
    );
    expect(store.data.history, isEmpty);
  });
}
