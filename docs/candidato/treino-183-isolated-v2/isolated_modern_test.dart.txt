import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'disposable_backup_http.dart' show fixtureOwner;
import 'isolated_backup_http.dart';
import 'isolated_fixture_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const jwt = String.fromEnvironment('ISOLATED_JWT');
  const otherJwt = String.fromEnvironment('ISOLATED_OTHER_JWT');
  const wrongApp = String.fromEnvironment('ISOLATED_OTHER_APP_JWT');
  const phase = String.fromEnvironment('ISOLATED_PHASE');
  const web = bool.fromEnvironment('ISOLATED_WEB');
  const deniedRev = String.fromEnvironment('ISOLATED_REVISION');
  final failure = throwsA(isA<CloudFailure>());

  MiauCloud pilot(IsolatedBackupHttp transport, String token, {bool enabled = true}) =>
      MiauCloud(transport, persistSession: false, isolatedBackupPilot: enabled)
        ..session = fixtureSession(token, fixtureOwner);

  Future<TrainingStore> newStore() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    await store.load();
    addTearDown(store.dispose);
    return store;
  }

  Future<CloudMap> addMeasured(TrainingStore store, String id, double weight) async {
    await store.addRecord(WorkoutRecord(
      id: id, name: 'Sessão sintética $id', date: DateTime.utc(2026, 12, id == 'v2-first' ? 23 : 24),
      minutes: 30,
      performedSets: [
        PerformedSet.fromJson({
          'exerciseId': 'leg-press', 'name': 'Leg press', 'focus': 'pernas',
          'ordinal': 1, 'timed': false, 'measured': true, 'weight': weight, 'reps': 0,
        }),
        const PerformedSet(exerciseId: 'leg-press', name: 'Leg press', focus: 'pernas',
            ordinal: 2, timed: false),
      ],
    ));
    final payload = await trainingCloudPayload(store);
    expect(payload['version'], 2);
    final sets = validateTrainingCloud(payload).data.history.first.performedSets!;
    expect(sets.first.toJson(), containsPair('measured', true));
    expect(sets.first.reps, 0);
    expect(sets.last.weight, isNull);
    return payload;
  }

  test('pinned isolated V2 client via real PostgREST: $phase', () async {
    expect(kIsWeb, web);
    expect(jwt, isNotEmpty);
    final transport = IsolatedBackupHttp(jwt, fixtureClient());
    addTearDown(transport.close);
    final cloud = pilot(transport, jwt);
    final store = await newStore();
    final first = await addMeasured(store, 'v2-first', 17.5);
    if (phase == 'denied') {
      expect(uuid.hasMatch(deniedRev), isTrue);
      await expectLater(cloud.fetchIsolatedBackup(), failure);
      await expectLater(cloud.uploadIsolatedBackup(first, expectedRevision: deniedRev), failure);
      expect(transport.attempts, ['GET $isolatedPath', 'PATCH $isolatedPath']);
      expect(transport.statuses, [403, 403]);
      return;
    }
    expect(phase, 'isolated-write');
    final disabled = pilot(transport, jwt, enabled: false);
    await expectLater(disabled.fetchIsolatedBackup(), failure);
    await expectLater(cloud.uploadIsolatedBackup(first, expectedRevision: null), failure);
    await expectLater(cloud.uploadIsolatedBackup(first, expectedRevision: '1'), failure);
    await expectLater(cloud.uploadIsolatedBackup({...first, 'version': 1}, expectedRevision: null,
        confirmCreate: true), throwsA(anyOf(isA<CloudFailure>(), isA<FormatException>())));
    expect(transport.attempts, isEmpty);

    // Adapter checks destinations before any request body is forwarded.
    final uri = Uri.parse('$cloudUrl$isolatedPath').replace(queryParameters: {'user_id': 'eq.$fixtureOwner'});
    final headers = {'authorization': 'Bearer $jwt'};
    for (final destination in [
      uri.replace(host: 'external.example.invalid'),
      uri.replace(host: '127.0.0.1', scheme: 'http', port: 3000),
      uri.replace(port: 8443),
      uri.replace(path: '/rest/v1/miau_backups'),
      uri.replace(query: '${uri.query}&user_id=eq.$fixtureOwner'),
      uri.replace(queryParameters: {'user_id': 'eq.22222222-2222-2222-2222-222222222222'}),
    ]) {
      await expectLater(transport.get(destination, headers: headers), throwsA(isA<http.ClientException>()));
    }
    await expectLater(transport.get(uri), throwsA(isA<http.ClientException>()));
    await expectLater(transport.delete(uri, headers: headers), throwsA(isA<http.ClientException>()));
    await expectLater(transport.patch(uri.replace(queryParameters: {
      'user_id': 'eq.$fixtureOwner', 'revision': 'eq.1',
    }), headers: headers, body: '{}'), throwsA(isA<http.ClientException>()));
    expect(transport.statuses, isEmpty);
    transport.attempts.clear();

    expect(await cloud.fetchIsolatedBackup(), isNull);
    final created = await cloud.uploadIsolatedBackup(first, expectedRevision: null, confirmCreate: true);
    expect(uuid.hasMatch(created.revision), isTrue);
    expect(created.payload, first);
    final fetched = (await cloud.fetchIsolatedBackup())!;
    expect(fetched.revision, created.revision);
    expect(fetched.payload, first);
    final second = await addMeasured(store, 'v2-second', 20.5);
    final updated = await cloud.uploadIsolatedBackup(second, expectedRevision: created.revision);
    expect(uuid.hasMatch(updated.revision), isTrue);
    expect(updated.revision, isNot(created.revision));
    await expectLater(cloud.uploadIsolatedBackup(first, expectedRevision: created.revision), failure);
    expect(transport.statuses.last, 200); // PostgREST returned no rows for stale CAS
    await expectLater(cloud.uploadIsolatedBackup(first, expectedRevision: null, confirmCreate: true), failure);
    expect(transport.statuses.last, 409);

    for (final token in [otherJwt, wrongApp]) {
      expect(token, isNotEmpty);
      final denied = IsolatedBackupHttp(token, fixtureClient());
      addTearDown(denied.close);
      // Deliberate local-owner/token mismatch tests server RLS, not a fake row.
      final client = pilot(denied, token);
      expect(await client.fetchIsolatedBackup(), isNull);
      await expectLater(client.uploadIsolatedBackup(first, expectedRevision: null, confirmCreate: true), failure);
      expect(denied.statuses.last, 403);
      await expectLater(client.uploadIsolatedBackup(first, expectedRevision: updated.revision), failure);
      expect(denied.statuses.last, 200); // RLS filtered the attempted mutation.
      expect(denied.attempts, ['GET $isolatedPath', 'POST $isolatedPath', 'PATCH $isolatedPath']);
    }

    // An actual successful response arrives after a local account generation change.
    // The same owner signs out and back in; the client must still discard it.
    transport.afterResponse = () {
      cloud.session = null;
      cloud.session = fixtureSession(jwt, fixtureOwner);
    };
    await expectLater(cloud.fetchIsolatedBackup(), failure);
    expect(transport.statuses.last, 200);
    transport.afterResponse = null;
    final finalRow = (await cloud.fetchIsolatedBackup())!;
    expect(finalRow.revision, updated.revision);
    expect(finalRow.payload, second);
    expect(transport.attempts.every((x) => x.endsWith(' $isolatedPath')), isTrue);
    expect(finalRow.payload['version'], 2);
  });
}
