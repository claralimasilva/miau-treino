import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('backup JSON UTF-8 preserva caracteres e fichas', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    await store.addWorkout('Treino de força — manhã');
    final encoded = await TrainingBackup.encode(store);
    final bytes = utf8.encode(encoded);
    final decoded = TrainingBackup.decode(utf8.decode(bytes));
    expect(decoded.data.workouts.last.name, 'Treino de força — manhã');
  });

  test('backup inválido não é aceito', () {
    expect(
      () => TrainingBackup.decode('{"format":"outro"}'),
      throwsFormatException,
    );
  });
}
