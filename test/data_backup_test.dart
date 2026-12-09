import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/data_backup.dart';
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
