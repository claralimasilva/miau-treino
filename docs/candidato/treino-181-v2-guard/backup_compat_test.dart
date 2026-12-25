import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'disposable_backup_http.dart';

// Flutter tests can install a fake HttpClient. Opt into real IO only here.
class _FixtureHttpOverrides extends HttpOverrides {}

DisposableBackupHttp fixtureTransport(String jwt) => DisposableBackupHttp(
  jwt,
  IOClient(
    _FixtureHttpOverrides().createHttpClient(null)..findProxy = (_) => 'DIRECT',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final jwt = Platform.environment['BACKUP_COMPAT_JWT']!;
  final phase = Platform.environment['BACKUP_COMPAT_PHASE'];
  MiauCloud fixtureCloud(DisposableBackupHttp transport) =>
      MiauCloud(transport, persistSession: false)
        ..session = {
          'access_token': jwt,
          'local_expiry': DateTime.now()
              .add(const Duration(minutes: 5))
              .millisecondsSinceEpoch,
          'user': {'id': fixtureOwner},
        };

  if (phase == 'legacy-write') {
    test('bloqueia destinos, métodos e chamadas fora do backup', () async {
      final transport = fixtureTransport(jwt);
      addTearDown(transport.close);
      final cloud = fixtureCloud(transport);
      final blocked = throwsA(
        isA<http.ClientException>().having(
          (error) => error.message,
          'mensagem',
          'Chamada fora do backup descartável',
        ),
      );
      await expectLater(
        cloud.signIn('fixture@example.invalid', 'fixture-only'),
        blocked,
      );
      await expectLater(cloud.deleteAccount('fixture-only'), blocked);
      final uri = Uri.parse('$cloudUrl/rest/v1/miau_backups').replace(
        queryParameters: {
          'user_id': 'eq.$fixtureOwner',
          'app_id': 'eq.miau-treino',
        },
      );
      final headers = {'authorization': 'Bearer $jwt'};
      for (final destination in [
        uri.replace(host: 'external.example.invalid'),
        uri.replace(host: '127.0.0.1', scheme: 'http', port: 3000),
        uri.replace(port: 8443),
        uri.replace(userInfo: 'fixture'),
        uri.replace(query: '${uri.query}&user_id=eq.another-owner'),
      ]) {
        await expectLater(
          transport.get(destination, headers: headers),
          blocked,
        );
      }
      await expectLater(transport.put(uri, headers: headers), blocked);
      await expectLater(transport.delete(uri, headers: headers), blocked);
      await expectLater(transport.get(uri), blocked);
    });
  }

  test('backup V1/V2 pelo cliente fixado: $phase', () async {
    final transport = fixtureTransport(jwt);
    addTearDown(transport.close);
    final cloud = fixtureCloud(transport);
    final directory = Platform.environment['BACKUP_COMPAT_DIR']!;
    final legacyFile = File('$directory/v1.json');
    final modernFile = File('$directory/v2.json');
    final revisionsFile = File('$directory/revisions.json');
    CloudMap read(File file) => jsonDecode(file.readAsStringSync()) as CloudMap;
    final conflict = throwsA(isA<CloudFailure>());

    // This fixture is copied into each pinned client's test directory.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    switch (phase) {
      case 'legacy-write':
        final store = TrainingStore();
        await store.load();
        await store.addRecord(
          WorkoutRecord(
            id: 'legacy',
            name: 'Treino legado',
            date: DateTime.utc(2026, 12, 22),
            minutes: 25,
            performedSets: const [
              PerformedSet(
                exerciseId: 'leg-press',
                name: 'Leg press',
                focus: 'pernas',
                ordinal: 1,
                timed: false,
                weight: 12.5,
                reps: 8,
              ),
            ],
          ),
        );
        final payload = await trainingCloudPayload(store);
        expect(payload['version'], 1);
        expect(validateTrainingCloud(payload).data.history.single.id, 'legacy');
        expect(await cloud.fetch(), isNull);
        final revision = await cloud.upload(payload, expectedRevision: null);
        final stored = (await cloud.fetch())!;
        expect(stored.revision, revision);
        expect(stored.payload, payload);
        await legacyFile.writeAsString(jsonEncode(payload));
        break;
      case 'modern-upgrade':
        final legacy = (await cloud.fetch())!;
        expect(legacy.payload, read(legacyFile));
        final store = TrainingStore();
        await store.load();
        await validateTrainingCloud(legacy.payload).restore(store);
        expect(store.data.history.single.performedSets!.single.weight, 12.5);
        await store.addRecord(
          WorkoutRecord(
            id: 'modern',
            name: 'Treino com cargas reais',
            date: DateTime.utc(2026, 12, 23),
            minutes: 30,
            performedSets: [
              // Both source revisions must compile this test harness.
              PerformedSet.fromJson({
                'exerciseId': 'leg-press',
                'name': 'Leg press',
                'focus': 'pernas',
                'ordinal': 1,
                'timed': false,
                'measured': true,
                'weight': 17.5,
                'reps': 0,
              }),
              const PerformedSet(
                exerciseId: 'leg-press',
                name: 'Leg press',
                focus: 'pernas',
                ordinal: 2,
                timed: false,
              ),
            ],
          ),
        );
        final payload = await trainingCloudPayload(store);
        expect(payload['version'], 2);
        final history = validateTrainingCloud(payload).data.history;
        expect(history.map((record) => record.id), ['modern', 'legacy']);
        final sets = history.first.performedSets!;
        expect(sets.first.toJson(), containsPair('measured', true));
        expect(sets.first.weight, 17.5);
        expect(sets.first.reps, 0);
        expect(sets.last.weight, isNull);
        expect(sets.last.reps, isNull);
        final revision = await cloud.upload(
          payload,
          expectedRevision: legacy.revision,
        );
        expect(revision, greaterThan(legacy.revision));
        final stored = (await cloud.fetch())!;
        expect(stored.revision, revision);
        expect(stored.payload, payload);
        await modernFile.writeAsString(jsonEncode(payload));
        await revisionsFile.writeAsString(
          jsonEncode([legacy.revision, revision]),
        );
        break;
      case 'legacy-read':
        final revisions = jsonDecode(revisionsFile.readAsStringSync()) as List;
        final stale = revisions.first as int;
        final current = revisions.last as int;
        final legacy = read(legacyFile);

        // The panel fetches and validates the envelope before it can delete.
        await expectLater(() async {
          final remote = await cloud.fetch();
          if (remote != null) await cloud.delete(remote.revision);
        }(), throwsFormatException);
        await expectLater(
          cloud.upload(legacy, expectedRevision: stale),
          conflict,
        );
        await expectLater(
          cloud.upload(legacy, expectedRevision: current),
          conflict,
        );
        await expectLater(cloud.delete(stale), conflict);
        await expectLater(
          cloud.upload(legacy, expectedRevision: null),
          conflict,
        );
        break;
      case 'modern-recreate':
        final revisions = jsonDecode(revisionsFile.readAsStringSync()) as List;
        final current = revisions.last as int;
        final modern = read(modernFile);
        final promoted = (await cloud.fetch())!;
        expect(promoted.revision, current);
        expect(promoted.payload, modern);

        await cloud.delete(promoted.revision);
        expect(await cloud.fetch(), isNull);
        final recreated = await cloud.upload(modern, expectedRevision: null);
        expect(recreated, greaterThan(promoted.revision));
        await expectLater(cloud.delete(promoted.revision), conflict);
        await expectLater(
          cloud.upload(modern, expectedRevision: promoted.revision),
          conflict,
        );
        final stored = (await cloud.fetch())!;
        expect(stored.revision, recreated);
        expect(stored.payload, modern);
        break;
      default:
        fail('BACKUP_COMPAT_PHASE ausente ou inválida');
    }
  });
}
