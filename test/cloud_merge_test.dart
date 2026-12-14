import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
}
