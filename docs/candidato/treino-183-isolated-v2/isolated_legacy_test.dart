import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'disposable_backup_http.dart';
import 'isolated_fixture_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const jwt = String.fromEnvironment('ISOLATED_JWT');
  const phase = String.fromEnvironment('ISOLATED_PHASE');
  const web = bool.fromEnvironment('ISOLATED_WEB');

  test('pinned V1 legacy lane: $phase', () async {
    expect(kIsWeb, web);
    expect(jwt, isNotEmpty);
    final transport = DisposableBackupHttp(jwt, fixtureClient());
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = fixtureSession(jwt, fixtureOwner);
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    await store.load();
    addTearDown(store.dispose);
    final prior = await cloud.fetch();
    if (phase == 'legacy-write') {
      expect(prior, isNull);
    } else {
      expect(phase, 'legacy-cycle');
      expect(prior, isNotNull);
      final existing = prior!;
      expect(existing.payload['version'], 1);
      await validateTrainingCloud(existing.payload).restore(store);
    }
    await store.addRecord(WorkoutRecord(
      id: phase,
      name: 'Treino legado $phase',
      date: DateTime.utc(2026, 12, phase == 'legacy-write' ? 22 : 24),
      minutes: 25,
      performedSets: const [
        PerformedSet(exerciseId: 'leg-press', name: 'Leg press', focus: 'pernas',
            ordinal: 1, timed: false, weight: 12.5, reps: 8),
      ],
    ));
    final payload = await trainingCloudPayload(store);
    expect(payload['version'], 1);
    final written = await cloud.upload(payload, expectedRevision: prior?.revision);
    final saved = (await cloud.fetch())!;
    expect(saved.revision, written);
    expect(saved.payload, payload);
    if (phase == 'legacy-cycle') {
      await cloud.delete(written);
      expect(await cloud.fetch(), isNull);
      final recreated = await cloud.upload(payload, expectedRevision: null);
      final restored = (await cloud.fetch())!;
      expect(restored.revision, recreated);
      expect(restored.payload, payload);
    }
  });
}
