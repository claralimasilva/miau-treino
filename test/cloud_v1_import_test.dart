import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/cloud_v1_import.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const owner = '11111111-1111-1111-1111-111111111111';
const other = '22222222-2222-2222-2222-222222222222';
Map<String, dynamic> _session(String id) => {
  'user': {'id': id, 'email': '$id@example.test'},
  'access_token': 'synthetic-$id',
  'refresh_token': 'synthetic-refresh-$id',
  'local_expiry': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TrainingStore store;
  late CloudMap legacy;
  late MockClient client;
  late MiauCloud cloud;
  late V1ImportPlanner planner;
  late SharedPreferences prefs;
  late List<String> requests;
  late int revision, v2Status;
  late bool v2Exists, ownerChangesOnRead, legacyExists, localChangesOnV2;
  late String rowOwner, rowApp;
  final failure = throwsA(isA<CloudFailure>());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = TrainingStore();
    await store.load();
    prefs = await SharedPreferences.getInstance();
    legacy = await trainingCloudPayload(store);
    final data = legacy['data'] as Map<String, dynamic>;
    data['history'] = [
      WorkoutRecord(
        id: 'legacy-session',
        name: 'Treino antigo',
        date: DateTime(2026, 1, 2),
        minutes: 20,
      ).toJson(),
    ];
    expect(legacy['version'], 1);
    await store.addRecord(
      WorkoutRecord(
        id: 'measured-session',
        name: 'Treino local',
        date: DateTime(2026, 2, 3),
        minutes: 30,
        performedSets: const [
          PerformedSet(
            exerciseId: 'e1',
            name: 'Rosca',
            focus: 'Braço',
            ordinal: 1,
            timed: false,
            measured: true,
            weight: 7.5,
            reps: 0,
          ),
        ],
      ),
    );
    revision = 7;
    v2Status = 200;
    v2Exists = false;
    ownerChangesOnRead = false;
    legacyExists = true;
    localChangesOnV2 = false;
    rowOwner = owner;
    rowApp = cloudApp;
    requests = [];
    client = MockClient((request) async {
      expect(request.method, 'GET', reason: 'No migration write is enabled.');
      expect(request.headers['authorization'], 'Bearer synthetic-$owner');
      requests.add(request.url.path);
      if (request.url.path == '/rest/v1/miau_backups') {
        expect(request.url.queryParameters, {
          'user_id': 'eq.$owner',
          'app_id': 'eq.$cloudApp',
        });
        if (ownerChangesOnRead) {
          cloud.session = _session(other);
          cloud.session = _session(owner);
        }
        if (!legacyExists) return http.Response('[]', 200);
        return http.Response(
          jsonEncode([
            {
              'user_id': rowOwner,
              'app_id': rowApp,
              'revision': revision,
              'payload': legacy,
            },
          ]),
          200,
        );
      }
      expect(request.url.path, '/rest/v1/miau_treino_backups_v2');
      expect(request.url.queryParameters, {'user_id': 'eq.$owner'});
      if (localChangesOnV2) {
        await store.saveUserName('Alteração durante consulta');
      }
      return http.Response(
        v2Exists
            ? jsonEncode([
                {
                  'user_id': owner,
                  'revision': 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
                  'payload': {...legacy, 'version': 2},
                },
              ])
            : '[]',
        v2Status,
      );
    });
    cloud = MiauCloud(client, persistSession: false, isolatedBackupPilot: true)
      ..session = _session(owner);
    planner = V1ImportPlanner(cloud: cloud, store: store);
  });

  tearDown(() {
    client.close();
    store.dispose();
  });

  test('default disabled planner performs no requests', () async {
    final disabled = MiauCloud(client, persistSession: false)
      ..session = _session(owner);
    await expectLater(
      V1ImportPlanner(cloud: disabled, store: store).prepare(),
      failure,
    );
    expect(requests, isEmpty);
  });

  test('preview combines independent history but cannot create V2', () async {
    final before = await TrainingBackup.encode(store);
    final plan = await planner.prepare();
    expect(plan.owner, owner);
    expect(plan.accountGeneration, cloud.accountRevision.value);
    expect(plan.legacyRevision, 7);
    expect(plan.legacyPayload, legacy);
    final proposed = plan.proposedPayload;
    expect(proposed['version'], 2);
    final history = (proposed['data'] as Map)['history'] as List;
    expect(history.map((row) => (row as Map)['id']), [
      'measured-session',
      'legacy-session',
    ]);
    final series = (history.first as Map)['performedSets'] as List;
    expect((series.single as Map)['weight'], 7.5);
    expect((series.single as Map)['reps'], 0);
    expect((series.single as Map)['measured'], isTrue);
    proposed['version'] = 1;
    expect(plan.proposedPayload['version'], 2, reason: 'Preview is immutable.');
    final confirmation = planner.confirm(plan);
    await expectLater(
      planner.requestCreate(plan, confirmation),
      throwsA(
        isA<CloudFailure>().having(
          (error) => error.code,
          'code',
          'v2_import_contract_missing',
        ),
      ),
    );
    expect(requests, [
      '/rest/v1/miau_backups',
      '/rest/v1/miau_treino_backups_v2',
      '/rest/v1/miau_backups',
      '/rest/v1/miau_treino_backups_v2',
    ]);
    await expectLater(planner.requestCreate(plan, confirmation), failure);
    expect(requests, hasLength(4));
    expect(await TrainingBackup.encode(store), before);
    expect(prefs.containsKey(TrainingStore.restoreJournalKey), isFalse);
  });

  test('consent applies only to the exact issued plan', () async {
    final first = await planner.prepare();
    final second = await planner.prepare();
    final confirmation = planner.confirm(first);
    await expectLater(planner.requestCreate(second, confirmation), failure);
    expect(requests, hasLength(4));
    final another = V1ImportPlanner(cloud: cloud, store: store);
    expect(() => another.confirm(first), failure);
  });

  test(
    'legacy revision or payload change invalidates confirmed plan',
    () async {
      for (final changeRevision in [true, false]) {
        final plan = await planner.prepare();
        final consent = planner.confirm(plan);
        if (changeRevision) {
          revision++;
        } else {
          // Same revision is not sufficient if the response payload differs.
          final history = (legacy['data'] as Map)['history'] as List;
          (history.single as Map)['minutes'] = 21;
        }
        final count = requests.length;
        await expectLater(planner.requestCreate(plan, consent), failure);
        expect(requests, hasLength(count + 1));
        expect(requests.last, '/rest/v1/miau_backups');
      }
    },
  );

  test(
    'already-existing V2 or denied route is not consent to reimport',
    () async {
      var plan = await planner.prepare();
      v2Exists = true;
      await expectLater(
        planner.requestCreate(plan, planner.confirm(plan)),
        failure,
      );
      await expectLater(planner.prepare(), failure);
      v2Exists = false;
      plan = await planner.prepare();
      v2Status = 403;
      await expectLater(
        planner.requestCreate(plan, planner.confirm(plan)),
        failure,
      );
      expect(requests.last, '/rest/v1/miau_treino_backups_v2');
      await expectLater(planner.prepare(), failure);
      expect(requests.last, '/rest/v1/miau_treino_backups_v2');
    },
  );

  test('missing V1 and invalid revision are not importable', () async {
    legacyExists = false;
    await expectLater(planner.prepare(), failure);
    expect(requests, ['/rest/v1/miau_backups']);
    legacyExists = true;
    revision = 0;
    await expectLater(planner.prepare(), failure);
    expect(requests, hasLength(2));
    expect(requests.last, '/rest/v1/miau_backups');
  });

  test(
    'local mutation during V2 read invalidates plan before blocked create',
    () async {
      final plan = await planner.prepare();
      final consent = planner.confirm(plan);
      localChangesOnV2 = true;
      await expectLater(
        planner.requestCreate(plan, consent),
        throwsA(
          isA<CloudFailure>().having(
            (error) => error.message,
            'message',
            contains('dados locais mudaram'),
          ),
        ),
      );
      expect(store.userName, 'Alteração durante consulta');
      expect(requests, hasLength(4));
    },
  );

  test('foreign V1 row or changed account generation fails closed', () async {
    rowOwner = other;
    await expectLater(planner.prepare(), failure);
    rowOwner = owner;
    rowApp = 'other-app';
    await expectLater(planner.prepare(), failure);
    rowApp = cloudApp;
    final plan = await planner.prepare();
    final consent = planner.confirm(plan);
    ownerChangesOnRead = true;
    await expectLater(planner.requestCreate(plan, consent), failure);
    expect(requests.last, '/rest/v1/miau_backups');
  });

  for (final legacyRead in [true, false]) {
    test(
      'queued ${legacyRead ? 'V1' : 'V2'} read rejects changed owner',
      () async {
        final started = Completer<void>();
        final finishSignIn = Completer<http.Response>();
        final paths = <String>[];
        final queuedClient = MockClient((request) async {
          paths.add(request.url.path);
          expect(
            request.url.path,
            '/auth/v1/token',
            reason: 'No backup GET may start under a different owner.',
          );
          started.complete();
          return finishSignIn.future;
        });
        addTearDown(queuedClient.close);
        final queuedCloud = MiauCloud(
          queuedClient,
          persistSession: false,
          isolatedBackupPilot: true,
        )..session = _session(owner);
        final generation = queuedCloud.accountRevision.value;
        final signIn = queuedCloud.signIn('$other@example.test', 'synthetic');
        await started.future;
        final pending = legacyRead
            ? queuedCloud.fetchLegacyV1ForIsolatedImport(
                expectedOwner: owner,
                expectedGeneration: generation,
              )
            : queuedCloud.fetchIsolatedBackup(
                expectedOwner: owner,
                expectedGeneration: generation,
              );
        final checked = expectLater(pending, failure);
        finishSignIn.complete(http.Response(jsonEncode(_session(other)), 200));
        await signIn;
        await checked;
        expect(queuedCloud.userId, other);
        expect(paths, ['/auth/v1/token']);
      },
    );
  }

  for (final legacyRead in [true, false]) {
    test(
      'stale ${legacyRead ? 'V1' : 'V2'} 401 cannot sign out new epoch',
      () async {
        final readStarted = Completer<void>();
        final finishRead = Completer<http.Response>();
        final authStarted = Completer<void>();
        final finishAuth = Completer<http.Response>();
        final paths = <String>[];
        final queuedClient = MockClient((request) async {
          paths.add(request.url.path);
          if (request.method == 'GET') {
            expect(request.headers['authorization'], 'Bearer synthetic-$owner');
            readStarted.complete();
            return finishRead.future;
          }
          expect(request.url.path, '/auth/v1/token');
          authStarted.complete();
          return finishAuth.future;
        });
        addTearDown(queuedClient.close);
        final queuedCloud = MiauCloud(
          queuedClient,
          persistSession: false,
          isolatedBackupPilot: true,
        )..session = _session(owner);
        final generation = queuedCloud.accountRevision.value;
        final pending = legacyRead
            ? queuedCloud.fetchLegacyV1ForIsolatedImport(
                expectedOwner: owner,
                expectedGeneration: generation,
              )
            : queuedCloud.fetchIsolatedBackup(
                expectedOwner: owner,
                expectedGeneration: generation,
              );
        final checked = expectLater(pending, failure);
        await readStarted.future;

        // Queue an auth operation in front of 401 handling, return the stale
        // response while still in the original epoch, and drain microtasks.
        final signIn = queuedCloud.signIn('$owner@example.test', 'synthetic');
        await authStarted.future;
        finishRead.complete(http.Response('{}', 401));
        await Future<void>.delayed(Duration.zero);
        expect(queuedCloud.accountRevision.value, generation);

        // Same owner and exact bearer again, but a different session epoch.
        queuedCloud.session = _session(other);
        queuedCloud.session = _session(owner);
        finishAuth.complete(http.Response(jsonEncode(_session(owner)), 200));
        await signIn;
        await checked;
        expect(queuedCloud.userId, owner);
        expect(queuedCloud.session?['access_token'], 'synthetic-$owner');
        expect(queuedCloud.accountRevision.value, generation + 2);
        expect(paths, [
          legacyRead
              ? '/rest/v1/miau_backups'
              : '/rest/v1/miau_treino_backups_v2',
          '/auth/v1/token',
        ]);
      },
    );
  }

  test('local change and existing recovery journal are preserved', () async {
    final plan = await planner.prepare();
    final confirmation = planner.confirm(plan);
    await store.saveUserName('Nome editado');
    final count = requests.length;
    await expectLater(planner.requestCreate(plan, confirmation), failure);
    expect(requests, hasLength(count));
    expect(store.userName, 'Nome editado');
    const journal = '{"original":{}}';
    await prefs.setString(TrainingStore.restoreJournalKey, journal);
    await expectLater(planner.prepare(), failure);
    expect(prefs.getString(TrainingStore.restoreJournalKey), journal);
    expect(store.userName, 'Nome editado');
    expect(requests, hasLength(count));
  });

  test(
    'conflicting local and legacy values cannot be silently selected',
    () async {
      legacy['userName'] = 'Nome legado';
      await store.saveUserName('Nome local');
      await expectLater(planner.prepare(), failure);
      expect(store.userName, 'Nome local');
      expect(legacy['userName'], 'Nome legado');
    },
  );
}
