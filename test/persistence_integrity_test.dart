import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/active_session.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed record write leaves previous data and allows retry', () async {
    SharedPreferences.setMockInitialValues({});
    var fail = true;
    final store = TrainingStore(
      writeString: (prefs, key, value) async {
        if (fail && key == 'miau_treino_data_v1') return false;
        return prefs.setString(key, value);
      },
    );
    addTearDown(store.dispose);
    await store.load();
    final row = WorkoutRecord(
      id: 'session',
      name: 'A',
      date: DateTime(2026, 12, 15),
      minutes: 15,
    );
    await expectLater(store.addRecord(row), throwsStateError);
    expect(store.data.history, isEmpty);
    fail = false;
    await store.addRecord(row);
    await store.addRecord(row);
    expect(store.data.history, hasLength(1));
  });

  test('concurrent additions do not overwrite one another', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    await Future.wait([
      for (final id in ['a', 'b', 'c'])
        store.addRecord(
          WorkoutRecord(
            id: id,
            name: 'A',
            date: DateTime(2026, 12, 15),
            minutes: 10,
          ),
        ),
    ]);
    expect(store.data.history.map((r) => r.id).toSet(), {'a', 'b', 'c'});
    final reloaded = TrainingStore();
    addTearDown(reloaded.dispose);
    await reloaded.load();
    expect(reloaded.data.history, hasLength(3));
  });

  test('delayed session write cannot resurrect cleared session', () async {
    SharedPreferences.setMockInitialValues({});
    final started = Completer<void>();
    final release = Completer<void>();
    final store = TrainingStore(
      writeString: (prefs, key, value) async {
        if (key == TrainingStore.activeSessionKey) {
          started.complete();
          await release.future;
        }
        return prefs.setString(key, value);
      },
    );
    addTearDown(store.dispose);
    final session = ActiveSession(
      workout: starterWorkouts().first,
      started: DateTime(2026, 12, 15),
      completed: [1, 0, 0],
      exerciseIndex: 0,
    );
    final writing = store.saveActiveSession(session);
    await started.future;
    final clearing = store.clearActiveSession();
    release.complete();
    await Future.wait([writing, clearing]);
    expect(store.activeSession, isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(
        TrainingStore.activeSessionKey,
      ),
      isNull,
    );
  });

  test('a failed restore rolls back data and preferences', () async {
    SharedPreferences.setMockInitialValues({});
    var fail = false;
    final store = TrainingStore(
      writeString: (prefs, key, value) async {
        if (fail && key == 'miau_treino_user_name_v1') {
          fail = false;
          return false;
        }
        return prefs.setString(key, value);
      },
    );
    addTearDown(store.dispose);
    await store.load();
    await store.saveUserName('Clara');
    await store.addRecord(
      WorkoutRecord(
        id: 'old',
        name: 'A',
        date: DateTime(2026, 12, 15),
        minutes: 20,
      ),
    );
    fail = true;
    await expectLater(
      store.restoreBackup(
        data: const TrainingData(workouts: [], history: []),
        userName: 'Outra',
        namePrompted: true,
        notificationsEnabled: false,
        automaticUpdatesEnabled: false,
      ),
      throwsStateError,
    );
    expect(store.data.history.single.id, 'old');
    expect(store.userName, 'Clara');
    final reloaded = TrainingStore();
    addTearDown(reloaded.dispose);
    await reloaded.load();
    expect(reloaded.data.history.single.id, 'old');
    expect(reloaded.userName, 'Clara');
    expect(
      (await SharedPreferences.getInstance()).getString(
        TrainingStore.restoreJournalKey,
      ),
      isNull,
    );
  });

  test(
    'interrupted restore is rolled back before loading local data',
    () async {
      final original = TrainingData(
        workouts: starterWorkouts(),
        history: [
          WorkoutRecord(
            id: 'old',
            name: 'Original',
            date: DateTime(2026, 12, 15),
            minutes: 20,
          ),
        ],
      ).encode();
      final replaced = const TrainingData(workouts: [], history: []).encode();
      SharedPreferences.setMockInitialValues({
        'miau_treino_data_v1': replaced,
        'miau_treino_user_name_v1': 'Outro',
        TrainingStore.restoreJournalKey: jsonEncode({
          'original': {
            'miau_treino_data_v1': original,
            'miau_treino_user_name_v1': 'Clara',
          },
          'reminder': null,
        }),
      });
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      expect(store.data.history.single.id, 'old');
      expect(store.userName, 'Clara');
      expect(
        (await SharedPreferences.getInstance()).getString(
          TrainingStore.restoreJournalKey,
        ),
        isNull,
      );
    },
  );
}
