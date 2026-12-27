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
const initialRevision = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const laterRevision = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
const sourceTimestamp = '2026-12-25T18:01:02.123456+00:00';
const legacyPath = '/rest/v1/miau_backups';
const v2Path = '/rest/v1/miau_treino_backups_v2';
const importPath = '/rest/v1/rpc/treino_import_v1_once';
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
  late int revision, v2Status, rpcStatus;
  late bool v2Exists, legacyExists, localChangesOnV2;
  late String rowOwner, rowApp, currentRevision;
  late String? updatedAt;
  late bool dropResponse, replaceSessionOnImport;
  late String? receiptBody;
  late String? recordedSource;
  late CloudMap? currentV2;
  final failure = throwsA(isA<CloudFailure>());
  Matcher failsWithCode(String code) =>
      throwsA(isA<CloudFailure>().having((error) => error.code, 'code', code));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = TrainingStore();
    await store.load();
    prefs = await SharedPreferences.getInstance();
    await store.addRecord(
      WorkoutRecord(
        id: 'legacy-session',
        name: 'Treino antigo',
        date: DateTime(2026, 1, 2),
        minutes: 20,
      ),
    );
    legacy = await trainingCloudPayload(store);
    expect(legacy['version'], 1);
    revision = 7;
    updatedAt = sourceTimestamp;
    currentRevision = initialRevision;
    currentV2 = null;
    dropResponse = false;
    replaceSessionOnImport = false;
    receiptBody = null;
    recordedSource = null;
    v2Status = 200;
    rpcStatus = 200;
    v2Exists = false;
    legacyExists = true;
    localChangesOnV2 = false;
    rowOwner = owner;
    rowApp = cloudApp;
    requests = [];
    client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer synthetic-$owner');
      requests.add(request.url.path);
      if (request.url.path == importPath) {
        expect(request.method, 'POST');
        expect(request.url.queryParameters, isEmpty);
        final requestBody = jsonDecode(request.body) as CloudMap;
        expect(
          requestBody.keys,
          unorderedEquals([
            'expected_revision',
            'expected_updated_at',
            'expected_payload',
            'confirm_import',
          ]),
        );
        expect(requestBody['confirm_import'], isTrue);
        final source = jsonEncode(canonicalCloud(requestBody));
        if (replaceSessionOnImport) cloud.session = _session(owner);
        if (receiptBody != null) return http.Response(receiptBody!, rpcStatus);
        final previous = recordedSource;
        if (previous != null) {
          return previous == source
              ? http.Response(
                  '{"status":"already_imported","initial_revision":"$initialRevision"}',
                  200,
                )
              : http.Response('{"code":"23505"}', 409);
        }
        if (!legacyExists ||
            revision != requestBody['expected_revision'] ||
            updatedAt != requestBody['expected_updated_at'] ||
            !cloudEqual(legacy, requestBody['expected_payload'])) {
          return http.Response('{"code":"40001"}', 500);
        }
        if (v2Exists) return http.Response('{"code":"23505"}', 409);
        recordedSource = source;
        currentV2 = {...legacy, 'version': 2};
        v2Exists = true;
        if (dropResponse) throw http.ClientException('Lost response');
        return http.Response(
          '{"status":"imported","initial_revision":"$initialRevision"}',
          200,
        );
      }
      expect(request.method, 'GET');
      if (request.url.path == legacyPath) {
        expect(request.url.queryParameters, {
          'user_id': 'eq.$owner',
          'app_id': 'eq.$cloudApp',
        });
        if (!legacyExists) return http.Response('[]', 200);
        return http.Response(
          jsonEncode([
            {
              'user_id': rowOwner,
              'app_id': rowApp,
              'revision': revision,
              'updated_at': updatedAt,
              'payload': legacy,
            },
          ]),
          200,
        );
      }
      expect(request.url.path, v2Path);
      expect(request.url.queryParameters, {'user_id': 'eq.$owner'});
      if (localChangesOnV2) {
        await store.saveUserName('Alteração durante consulta');
      }
      return http.Response(
        v2Exists
            ? jsonEncode([
                {
                  'user_id': owner,
                  'revision': currentRevision,
                  'payload': currentV2 ?? {...legacy, 'version': 2},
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

  test(
    'confirmed plan sends the full CAS and reads V2 after receipt',
    () async {
      final before = await TrainingBackup.encode(store);
      final plan = await planner.prepare();
      expect(plan.owner, owner);
      expect(plan.accountGeneration, cloud.isolatedSessionGeneration);
      expect(plan.legacyRevision, 7);
      expect(plan.legacyUpdatedAt, sourceTimestamp);
      expect(plan.legacyPayload, legacy);
      final proposed = plan.proposedPayload;
      expect(proposed, {...legacy, 'version': 2});
      (proposed['data'] as Map).clear();
      expect(plan.proposedPayload, {...legacy, 'version': 2});

      final confirmation = planner.confirm(plan);
      expect(requests, [legacyPath, v2Path]);
      final result = await planner.requestCreate(plan, confirmation);
      expect(result.status, V1ImportStatus.imported);
      expect(result.initialRevision, initialRevision);
      expect(result.currentBackup?.payload, {...legacy, 'version': 2});
      expect(requests, [legacyPath, v2Path, importPath, v2Path]);
      expect(jsonDecode(recordedSource!), {
        'expected_revision': 7,
        'expected_updated_at': sourceTimestamp,
        'expected_payload': legacy,
        'confirm_import': true,
      });
      await expectLater(planner.requestCreate(plan, confirmation), failure);
      expect(requests, hasLength(4));
      expect(await TrainingBackup.encode(store), before);
      expect(prefs.containsKey(TrainingStore.restoreJournalKey), isFalse);
    },
  );

  test('RPC requires explicit confirmation and an enabled pilot', () async {
    final source = (await cloud.fetchLegacyV1ForIsolatedImport(
      expectedOwner: owner,
      expectedGeneration: cloud.isolatedSessionGeneration,
    ))!;
    final disabled = MiauCloud(client, persistSession: false)
      ..session = _session(owner);
    await expectLater(
      disabled.importLegacyV1Once(
        source: source,
        confirmImport: true,
        recheckLocal: () async => fail('Disabled request checked local data'),
      ),
      failure,
    );
    await expectLater(
      cloud.importLegacyV1Once(
        source: source,
        confirmImport: false,
        recheckLocal: () async =>
            fail('Unconfirmed request checked local data'),
      ),
      failure,
    );
    expect(requests, [legacyPath]);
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

  for (final changedField in ['revision', 'timestamp', 'payload']) {
    test('CAS conflict when V1 changes only its $changedField', () async {
      final plan = await planner.prepare();
      final consent = planner.confirm(plan);
      switch (changedField) {
        case 'revision':
          revision++;
        case 'timestamp':
          updatedAt = '2026-12-25T18:01:02.123457+00:00';
        case 'payload':
          final history = (legacy['data'] as Map)['history'] as List;
          (history.single as Map)['minutes'] = 21;
      }
      await expectLater(
        planner.requestCreate(plan, consent),
        failsWithCode('40001'),
      );
      expect(requests, [legacyPath, v2Path, importPath]);
      expect(recordedSource, isNull);
    });
  }

  test(
    'a concurrent V2 initialization is a conflict without fallback',
    () async {
      final plan = await planner.prepare();
      v2Exists = true;
      await expectLater(
        planner.requestCreate(plan, planner.confirm(plan)),
        failsWithCode('23505'),
      );
      expect(requests, [legacyPath, v2Path, importPath]);
      await expectLater(planner.prepare(), failure);
      expect(requests, [legacyPath, v2Path, importPath, legacyPath, v2Path]);
    },
  );

  test(
    'lost response requires fresh consent and replay respects absent V2',
    () async {
      final before = await TrainingBackup.encode(store);
      final plan = await planner.prepare();
      final consent = planner.confirm(plan);
      dropResponse = true;
      await expectLater(
        planner.requestCreate(plan, consent),
        failsWithCode('v1_import_unconfirmed'),
      );
      expect(v2Exists, isTrue);
      expect(requests, [legacyPath, v2Path, importPath]);
      await expectLater(planner.requestCreate(plan, consent), failure);
      expect(requests, hasLength(3));
      // Another device deletes V2 and edits V1 after the import committed.
      v2Exists = false;
      legacyExists = false;
      final replay = await planner.requestCreate(plan, planner.confirm(plan));
      expect(replay.status, V1ImportStatus.alreadyImported);
      expect(replay.initialRevision, initialRevision);
      expect(replay.currentBackup, isNull);
      expect(v2Exists, isFalse);
      expect(requests, [legacyPath, v2Path, importPath, importPath, v2Path]);
      expect(await TrainingBackup.encode(store), before);
    },
  );

  test('replay reads current V2 independently of the initial UUID', () async {
    final plan = await planner.prepare();
    await planner.requestCreate(plan, planner.confirm(plan));
    currentRevision = laterRevision;
    currentV2 = {...legacy, 'version': 2, 'userName': 'Nome mais recente'};
    final replay = await planner.requestCreate(plan, planner.confirm(plan));
    expect(replay.status, V1ImportStatus.alreadyImported);
    expect(replay.initialRevision, initialRevision);
    expect(replay.currentBackup?.revision, laterRevision);
    expect(replay.currentBackup?.payload, currentV2);
  });

  test('malformed receipt and denied V2 read stop without fallback', () async {
    final plan = await planner.prepare();
    receiptBody = '{"status":"imported","initial_revision":"invalid"}';
    await expectLater(
      planner.requestCreate(plan, planner.confirm(plan)),
      failsWithCode('v1_import_unconfirmed'),
    );
    expect(requests, [legacyPath, v2Path, importPath]);
    receiptBody = '{"code":"PGRST202"}';
    rpcStatus = 404;
    await expectLater(
      planner.requestCreate(plan, planner.confirm(plan)),
      failure,
    );
    expect(requests, [legacyPath, v2Path, importPath, importPath]);
    receiptBody = null;
    v2Status = 403;
    await expectLater(
      planner.requestCreate(plan, planner.confirm(plan)),
      failure,
    );
    expect(requests, [
      legacyPath,
      v2Path,
      importPath,
      importPath,
      importPath,
      v2Path,
    ]);
  });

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

  test('missing timestamp and invalid DTO block planning', () async {
    updatedAt = null;
    await expectLater(planner.prepare(), failure);
    updatedAt = sourceTimestamp;
    legacy['namePrompted'] = 'invalid';
    await expectLater(planner.prepare(), failure);
    expect(requests, [legacyPath, legacyPath]);
  });

  test('local mutation during V2 read stops the preview', () async {
    localChangesOnV2 = true;
    await expectLater(planner.prepare(), failure);
    expect(store.userName, 'Alteração durante consulta');
    expect(requests, [legacyPath, v2Path]);
  });

  test('foreign V1 row or changed account generation fails closed', () async {
    rowOwner = other;
    await expectLater(planner.prepare(), failure);
    rowOwner = owner;
    rowApp = 'other-app';
    await expectLater(planner.prepare(), failure);
    rowApp = cloudApp;
    final plan = await planner.prepare();
    final consent = planner.confirm(plan);
    final count = requests.length;
    cloud.session = _session(other);
    cloud.session = _session(owner);
    await expectLater(planner.requestCreate(plan, consent), failure);
    expect(requests, hasLength(count));
  });

  test(
    'same-owner session replacement during RPC prevents receipt use',
    () async {
      final plan = await planner.prepare();
      replaceSessionOnImport = true;
      await expectLater(
        planner.requestCreate(plan, planner.confirm(plan)),
        failure,
      );
      expect(cloud.userId, owner);
      expect(requests, [legacyPath, v2Path, importPath]);
    },
  );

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
        final generation = queuedCloud.isolatedSessionGeneration;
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
        final generation = queuedCloud.isolatedSessionGeneration;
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
        expect(queuedCloud.isolatedSessionGeneration, generation);

        // Same owner and exact bearer again, but a different session epoch.
        queuedCloud.session = _session(other);
        queuedCloud.session = _session(owner);
        finishAuth.complete(http.Response(jsonEncode(_session(owner)), 200));
        await signIn;
        await checked;
        expect(queuedCloud.userId, owner);
        expect(queuedCloud.session?['access_token'], 'synthetic-$owner');
        expect(queuedCloud.isolatedSessionGeneration, generation + 3);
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
    'independent measured local history blocks import and is preserved',
    () async {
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
      final before = await TrainingBackup.encode(store);
      await expectLater(
        planner.prepare(),
        failsWithCode('v1_import_local_conflict'),
      );
      expect(await TrainingBackup.encode(store), before);
      expect(requests, [legacyPath, v2Path]);
    },
  );
}
