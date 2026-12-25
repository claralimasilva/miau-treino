import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('clientes fixados direcionam login e backup à produção', () async {
    // The transport stays in memory even for the allowed fixture origin.
    final transport = MockClient((request) async {
      final uri = request.url;
      if (uri.scheme != 'http' ||
          uri.host != '127.0.0.1' ||
          uri.port != 3000 ||
          uri.userInfo.isNotEmpty) {
        throw http.ClientException('Destino fora do PostgREST descartável', uri);
      }
      return http.Response('[]', 200);
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false);

    Matcher blockedAt(String path) => throwsA(
      isA<http.ClientException>()
          .having((error) => error.uri?.origin, 'origem', cloudUrl)
          .having((error) => error.uri?.path, 'rota', path),
    );
    await expectLater(
      cloud.signIn('fixture@example.invalid', 'fixture-only'),
      blockedAt('/auth/v1/token'),
    );
    cloud.session = {
      'access_token': 'fixture-only',
      'local_expiry': DateTime.now()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch,
      'user': {'id': '11111111-1111-1111-1111-111111111111'},
    };
    await expectLater(cloud.fetch(), blockedAt('/rest/v1/miau_backups'));
  });

  test('compatibilidade dos serializadores V1 e V2', () async {
    final directory = Platform.environment['BACKUP_COMPAT_DIR']!;
    final legacyFile = File('$directory/v1.json');
    final modernFile = File('$directory/v2.json');
    CloudMap read(File file) => jsonDecode(file.readAsStringSync()) as CloudMap;

    // This fixture is copied into each pinned client's test directory.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    switch (Platform.environment['BACKUP_COMPAT_PHASE']) {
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
        await legacyFile.writeAsString(jsonEncode(payload));
        break;
      case 'modern-upgrade':
        final legacy = read(legacyFile);
        final store = TrainingStore();
        await store.load();
        await validateTrainingCloud(legacy).restore(store);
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
        await modernFile.writeAsString(jsonEncode(payload));
        break;
      case 'legacy-read':
        expect(
          validateTrainingCloud(read(legacyFile)).data.history,
          hasLength(1),
        );
        // The legacy cloud fetch validates this envelope before returning
        // the revision used by the explicit delete flow.
        expect(
          () => validateTrainingCloud(read(modernFile)),
          throwsFormatException,
        );
        break;
      default:
        fail('BACKUP_COMPAT_PHASE ausente ou inválida');
    }
  });
}
