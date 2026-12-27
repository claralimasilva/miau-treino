import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_auto.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> sessionFor(String id) => {
  'user': {'id': id, 'email': '$id@example.test'},
  'access_token': 'access-$id',
  'refresh_token': 'refresh-$id',
  'expires_in': 3600,
  'local_expiry': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isolated V2 backup transport (disabled in app)', () {
    const owner = '11111111-1111-1111-1111-111111111111';
    const other = '22222222-2222-2222-2222-222222222222';
    const rev1 = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
    const rev2 = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
    late TrainingStore store;
    late CloudMap v2;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = TrainingStore();
      await store.load();
      v2 = {...await trainingCloudPayload(store), 'version': 2};
    });
    tearDown(() => store.dispose());

    http.Response row(String revision, {String user = owner}) {
      return http.Response(
        jsonEncode([
          {'user_id': user, 'revision': revision, 'payload': v2},
        ]),
        200,
      );
    }

    MiauCloud pilot(http.Client client) {
      return MiauCloud(client, persistSession: false, isolatedBackupPilot: true)
        ..session = sessionFor(owner);
    }

    final failure = throwsA(isA<CloudFailure>());

    test('disabled pilot performs no network call', () async {
      final client = MockClient((_) async => fail('must not access any route'));
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false)
        ..session = sessionFor(owner);
      await expectLater(cloud.fetchIsolatedBackup(), failure);
    });

    test('exact route, explicit creation and opaque CAS', () async {
      var revision = rev1;
      var count = 0;
      final client = MockClient((request) async {
        count++;
        expect(request.url.path, '/rest/v1/miau_treino_backups_v2');
        expect(request.headers['authorization'], 'Bearer access-$owner');
        if (request.method == 'GET') {
          expect(request.url.queryParameters, {'user_id': 'eq.$owner'});
          return count == 1 ? http.Response('[]', 200) : row(revision);
        }
        if (request.method == 'POST') {
          expect(request.url.queryParameters, isEmpty);
          expect(jsonDecode(request.body), {'user_id': owner, 'payload': v2});
          return row(rev1);
        }
        expect(request.method, 'PATCH');
        expect(request.url.queryParameters, {
          'user_id': 'eq.$owner',
          'revision': 'eq.$rev1',
        });
        expect(jsonDecode(request.body), {'payload': v2});
        if (revision != rev1) return http.Response('[]', 200);
        revision = rev2;
        return row(rev2);
      });
      addTearDown(client.close);
      final cloud = pilot(client);
      expect(await cloud.fetchIsolatedBackup(), isNull);
      await expectLater(
        cloud.uploadIsolatedBackup(v2, expectedRevision: null),
        failure,
      );
      expect(count, 1);
      final created = await cloud.uploadIsolatedBackup(
        v2,
        expectedRevision: null,
        confirmCreate: true,
      );
      expect(created.revision, rev1);
      final fetched = (await cloud.fetchIsolatedBackup())!;
      final saved = await cloud.uploadIsolatedBackup(
        v2,
        expectedRevision: fetched.revision,
      );
      expect(saved.revision, rev2);
      await expectLater(
        cloud.uploadIsolatedBackup(v2, expectedRevision: rev1),
        failure,
      );
      expect(count, 5);
    });

    test('403 or missing route is not an empty backup', () async {
      for (final code in [403, 404]) {
        final client = MockClient((request) async {
          expect(request.url.path, '/rest/v1/miau_treino_backups_v2');
          return http.Response('[]', code);
        });
        addTearDown(client.close);
        final cloud = pilot(client);
        await expectLater(cloud.fetchIsolatedBackup(), failure);
      }
    });

    test('reject V1, foreign owner and account generation changes', () async {
      late MiauCloud cloud;
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.path, '/rest/v1/miau_treino_backups_v2');
        if (calls == 1) return row(rev1, user: other);
        cloud.session = sessionFor(other);
        cloud.session = sessionFor(owner);
        return row(rev1);
      });
      addTearDown(client.close);
      cloud = pilot(client);
      await expectLater(
        cloud.uploadIsolatedBackup({
          ...v2,
          'version': 1,
        }, expectedRevision: rev1),
        failure,
      );
      expect(calls, 0);
      await expectLater(cloud.fetchIsolatedBackup(), failure);
      await expectLater(cloud.fetchIsolatedBackup(), failure);
      expect(calls, 2);
    });
  });

  test('password recovery never replaces the local session', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.path);
      if (request.url.path.endsWith('/recover')) {
        expect(jsonDecode(request.body), {'email': 'a@example.test'});
        return http.Response('{}', 200);
      }
      if (request.url.path.endsWith('/verify')) {
        expect(jsonDecode(request.body), {
          'email': 'a@example.test',
          'token': '123456',
          'type': 'recovery',
        });
        return http.Response(jsonEncode(sessionFor('a')), 200);
      }
      expect(request.headers['authorization'], 'Bearer access-a');
      if (request.url.path.endsWith('/user')) {
        expect(request.method, 'PUT');
        expect(jsonDecode(request.body), {'password': 'new-password'});
        return http.Response('{"id":"a"}', 200);
      }
      expect(request.url.queryParameters['scope'], 'local');
      return http.Response('', 204);
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false)
      ..session = sessionFor('b');
    await cloud.requestPasswordRecovery('a@example.test');
    await cloud.resetPasswordWithCode(
      'a@example.test',
      '123456',
      'new-password',
    );
    expect(cloud.userId, 'b');
    expect(calls, [
      '/auth/v1/recover',
      '/auth/v1/verify',
      '/auth/v1/user',
      '/auth/v1/logout',
    ]);
  });

  test(
    'invalid recovery code never changes password or local session',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/auth/v1/verify');
        return http.Response('{"error_code":"otp_expired"}', 400);
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false);
      await expectLater(
        cloud.resetPasswordWithCode('a@example.test', '123456', 'new-password'),
        throwsA(isA<CloudFailure>()),
      );
      expect(cloud.userId, isNull);
    },
  );

  test(
    'signup confirmation, OTP and login use the expected auth routes',
    () async {
      final calls = <String>[];
      final client = MockClient((request) async {
        calls.add(request.url.path);
        expect(request.headers['apikey'], cloudKey);
        final body = jsonDecode(request.body) as Map;
        if (request.url.path.endsWith('/signup')) {
          expect(body['email'], 'a@example.test');
          return http.Response('{}', 200);
        }
        if (request.url.path.endsWith('/verify')) {
          expect(body['type'], 'email');
          expect(body['token'], '123456');
        } else {
          expect(request.url.queryParameters['grant_type'], 'password');
        }
        return http.Response(jsonEncode(sessionFor('a')), 200);
      });
      final cloud = MiauCloud(client, persistSession: false);
      addTearDown(client.close);
      expect(await cloud.signUp('a@example.test', 'test-password'), isFalse);
      expect(cloud.userId, isNull);
      await cloud.verifyEmail('a@example.test', '123456');
      expect(cloud.email, 'a@example.test');
      await cloud.signOut();
      expect(cloud.userId, isNull);
      await cloud.signIn('a@example.test', 'test-password');
      expect(cloud.userId, 'a');
      expect(calls, ['/auth/v1/signup', '/auth/v1/verify', '/auth/v1/token']);
    },
  );

  test('short signup password is rejected without a network request', () async {
    final client = MockClient((_) async {
      fail('Short password must not reach the server');
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false);
    await expectLater(
      cloud.signUp('a@example.test', '12345'),
      throwsA(
        isA<CloudFailure>()
            .having((error) => error.code, 'code', 'weak_password')
            .having(
              (error) => error.message,
              'message',
              contains('6 caracteres'),
            ),
      ),
    );
    expect(cloud.userId, isNull);
  });

  test(
    'server password and confirmation failures have specific messages',
    () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return requests == 1
            ? http.Response('{"error_code":"weak_password"}', 422)
            : http.Response('{"error_code":"unexpected_failure"}', 500);
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false);
      await expectLater(
        cloud.signUp('a@example.test', 'long-enough'),
        throwsA(
          isA<CloudFailure>().having(
            (error) => error.message,
            'message',
            contains('6 caracteres'),
          ),
        ),
      );
      await expectLater(
        cloud.resendConfirmation('a@example.test'),
        throwsA(
          isA<CloudFailure>().having(
            (error) => error.message,
            'message',
            contains('e-mail de confirmação'),
          ),
        ),
      );
      expect(cloud.userId, isNull);
    },
  );

  test('401 on backup clears the expired account', () async {
    final client = MockClient((request) async => http.Response('{}', 401));
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false)
      ..session = sessionFor('a');
    await expectLater(cloud.fetch(), throwsA(isA<CloudFailure>()));
    expect(cloud.userId, isNull);
  });

  test('late backup response is rejected after changing accounts', () async {
    final started = Completer<void>();
    final response = Completer<http.Response>();
    final client = MockClient((request) async {
      expect(request.url.queryParameters['user_id'], 'eq.a');
      started.complete();
      return response.future;
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false)
      ..session = sessionFor('a');
    final pending = cloud.fetch();
    final check = expectLater(pending, throwsA(isA<CloudFailure>()));
    await started.future;
    await cloud.signOut();
    cloud.session = sessionFor('b');
    response.complete(http.Response('[]', 200));
    await check;
    expect(cloud.userId, 'b');
  });

  test(
    'late unauthorized response does not sign out the new account',
    () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();
      final client = MockClient((_) async {
        started.complete();
        return response.future;
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false)
        ..session = sessionFor('a');
      final pending = cloud.fetch();
      final check = expectLater(pending, throwsA(isA<CloudFailure>()));
      await started.future;
      await cloud.signOut();
      cloud.session = sessionFor('b');
      response.complete(http.Response('{}', 401));
      await check;
      expect(cloud.userId, 'b');
    },
  );

  test('expired session cannot refresh into another account', () async {
    final client = MockClient((request) async {
      expect(request.url.queryParameters['grant_type'], 'refresh_token');
      return http.Response(jsonEncode(sessionFor('other')), 200);
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false);
    cloud.session = sessionFor('a')..['local_expiry'] = 0;
    await expectLater(cloud.headers(), throwsA(isA<CloudFailure>()));
    expect(cloud.userId, isNull);
  });

  test(
    'V2 snapshot rejects legacy fetch/delete flow and stale CAS writes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      var remote = await trainingCloudPayload(store);
      var revision = 3;
      final methods = <String>[];
      final server = MockClient((request) async {
        methods.add(request.method);
        expect(request.url.queryParameters['app_id'], 'eq.miau-treino');
        expect(request.url.queryParameters['user_id'], 'eq.a');
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {'revision': revision, 'payload': remote},
            ]),
            200,
          );
        }
        if (request.url.queryParameters['revision'] != 'eq.$revision') {
          return http.Response('[]', 200);
        }
        if (request.method == 'PATCH') {
          remote =
              (jsonDecode(request.body) as Map<String, dynamic>)['payload']
                  as CloudMap;
          revision++;
          return http.Response(
            jsonEncode([
              {
                'user_id': 'a',
                'app_id': 'miau-treino',
                'revision': revision,
                'payload': remote,
              },
            ]),
            200,
          );
        }
        fail('A stale or incompatible client must not delete the V2 backup');
      });
      addTearDown(server.close);
      final modern = MiauCloud(server, persistSession: false)
        ..session = sessionFor('a');
      final legacyTransport = MiauCloud(server, persistSession: false)
        ..session = sessionFor('a');
      // Mirrors the audited older V1 decoder: reject every other envelope
      // before returning a revision to manual/automatic sync or delete.
      Future<CloudSnapshot?> legacyFetch() async {
        final snapshot = await legacyTransport.fetch();
        if (snapshot != null && snapshot.payload['version'] != 1) {
          throw const FormatException('Formato de backup incompatível.');
        }
        return snapshot;
      }

      final old = (await legacyFetch())!;
      expect(old.revision, 3);
      await store.addRecord(
        WorkoutRecord(
          id: 'measured',
          name: 'A',
          date: DateTime(2026, 12, 24),
          minutes: 2,
          performedSets: const [
            PerformedSet(
              exerciseId: 'a1',
              name: 'A',
              focus: '',
              ordinal: 1,
              timed: false,
              measured: true,
              reps: 0,
            ),
          ],
        ),
      );
      final next = await trainingCloudPayload(store);
      expect(next['version'], 2);
      expect(await modern.upload(next, expectedRevision: old.revision), 4);
      final received = (await modern.fetch())!;
      expect(
        validateTrainingCloud(
          received.payload,
        ).data.history.single.performedSets!.single.reps,
        0,
      );

      await expectLater(
        legacyTransport.upload(old.payload, expectedRevision: old.revision),
        throwsA(isA<CloudFailure>()),
      );
      await expectLater(
        legacyTransport.delete(old.revision),
        throwsA(isA<CloudFailure>()),
      );
      expect(revision, 4);
      // Both official old sync and delete use fetch before attempting a write.
      final before = methods.length;
      await expectLater(() async {
        final current = await legacyFetch();
        if (current != null) await legacyTransport.delete(current.revision);
      }(), throwsFormatException);
      expect(methods.skip(before), ['GET']);

      final noMetrics = jsonDecode(jsonEncode(received.payload)) as CloudMap;
      noMetrics['data']['history'] = [];
      noMetrics['version'] = 1;
      final upgraded = preserveCloudVersion(
        noMetrics,
        remote: received.payload,
      );
      expect(
        await modern.upload(upgraded, expectedRevision: received.revision),
        5,
      );
      expect(remote['version'], 2);
      expect(validateTrainingCloud(remote).data.history, isEmpty);
      await expectLater(legacyFetch(), throwsFormatException);
    },
  );

  test(
    'automatic V2 sync confirms full payload on the existing backup route',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final base = await trainingCloudPayload(store);
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime(2026, 12, 24);
      await prefs.setBool(trainingAutoKey, true);
      await prefs.setString(trainingOwnerKey, 'a');
      await prefs.setString('miau_treino_cloud_base_a', jsonEncode(base));
      await store.addRecord(
        WorkoutRecord(
          id: 'actual-local',
          name: 'A',
          date: now,
          minutes: 5,
          performedSets: const [
            PerformedSet(
              exerciseId: 'a1',
              name: 'A',
              focus: '',
              ordinal: 1,
              timed: false,
              weight: 12.5,
              reps: 0,
              measured: true,
            ),
          ],
        ),
      );
      final local = await trainingCloudPayload(store);
      final remote = jsonDecode(jsonEncode(base)) as CloudMap;
      remote['data']['history'] = [
        WorkoutRecord(
          id: 'legacy-remote',
          name: 'B',
          date: DateTime(2026, 12, 23),
          minutes: 3,
        ).toJson(),
      ];
      final methods = <String>[];
      var corruptReceipt = false;
      late CloudMap received;
      final client = MockClient((request) async {
        methods.add(request.method);
        expect(request.url.path, '/rest/v1/miau_backups');
        expect(request.url.queryParameters['user_id'], 'eq.a');
        expect(request.url.queryParameters['app_id'], 'eq.miau-treino');
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {'revision': 3, 'payload': remote},
            ]),
            200,
          );
        }
        expect(request.method, 'PATCH');
        expect(request.url.queryParameters['revision'], 'eq.3');
        received =
            (jsonDecode(request.body) as Map<String, dynamic>)['payload']
                as CloudMap;
        return http.Response(
          jsonEncode([
            {
              'user_id': 'a',
              'app_id': 'miau-treino',
              'revision': 4,
              'payload': corruptReceipt ? remote : received,
            },
          ]),
          200,
        );
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false)
        ..session = sessionFor('a');

      corruptReceipt = true;
      await automaticTrainingSync(store, () => true, client: cloud, now: now);
      expect(methods, ['GET', 'PATCH']);
      expect(cloudEqual(await trainingCloudPayload(store), local), isTrue);
      expect(prefs.getInt(trainingLastSyncKey), isNull);
      expect(prefs.getString('miau_treino_cloud_base_a'), jsonEncode(base));
      methods.clear();
      corruptReceipt = false;
      await automaticTrainingSync(store, () => true, client: cloud, now: now);
      expect(methods, ['GET', 'PATCH']);
      expect(received['version'], 2);
      expect(store.data.history.map((record) => record.id), [
        'actual-local',
        'legacy-remote',
      ]);
      expect(store.data.history.first.performedSets!.single.weight, 12.5);
      expect(store.data.history.first.performedSets!.single.reps, 0);
      expect(prefs.getInt(trainingLastSyncKey), now.millisecondsSinceEpoch);
      expect(
        cloudEqual(
          jsonDecode(prefs.getString('miau_treino_cloud_base_a')!),
          received,
        ),
        isTrue,
      );
    },
  );

  test(
    'upload is scoped to the current user, app and expected revision',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final payload = await trainingCloudPayload(store);
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.queryParameters, {
          'user_id': 'eq.a',
          'app_id': 'eq.miau-treino',
          'revision': 'eq.3',
        });
        expect(request.headers['authorization'], 'Bearer access-a');
        return http.Response('[]', 200);
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false)
        ..session = sessionFor('a');
      await expectLater(
        cloud.upload(payload, expectedRevision: 3),
        throwsA(isA<CloudFailure>()),
      );
    },
  );

  test(
    'automatic sync is weekly, isolated to the owner and skips active workouts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final base = await trainingCloudPayload(store);
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime(2026, 12, 14);
      await prefs.setBool(trainingAutoKey, true);
      await prefs.setString(trainingOwnerKey, 'a');
      await prefs.setString('miau_treino_cloud_base_a', jsonEncode(base));
      await prefs.setInt(trainingLastSyncKey, now.millisecondsSinceEpoch);
      await store.addRecord(
        WorkoutRecord(id: 'local', name: 'A', date: now, minutes: 15),
      );
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {'revision': 2, 'payload': base},
            ]),
            200,
          );
        }
        expect(request.method, 'PATCH');
        expect(request.url.queryParameters['revision'], 'eq.2');
        return http.Response('[{"revision":3}]', 200);
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false)
        ..session = sessionFor('a');
      final due = now.add(const Duration(days: 7));
      await automaticTrainingSync(store, () => true, client: cloud, now: now);
      expect(requests, 0);
      store.workoutRouteActive = true;
      await automaticTrainingSync(store, () => true, client: cloud, now: due);
      expect(requests, 0);
      store.workoutRouteActive = false;
      cloud.session = sessionFor('other');
      await automaticTrainingSync(store, () => true, client: cloud, now: due);
      expect(requests, 0);
      cloud.session = sessionFor('a');
      await automaticTrainingSync(store, () => true, client: cloud, now: due);
      expect(requests, 2);
      expect(prefs.getInt(trainingLastSyncKey), due.millisecondsSinceEpoch);
      expect(store.data.history.single.id, 'local');
    },
  );

  test(
    'automatic sync never assumes legacy deletion of an actual row',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = TrainingStore();
      addTearDown(store.dispose);
      await store.load();
      final now = DateTime(2026, 12, 24);
      await store.addRecord(
        WorkoutRecord(
          id: 'actual',
          name: 'A',
          date: now,
          minutes: 5,
          performedSets: const [
            PerformedSet(
              exerciseId: 'a1',
              name: 'A',
              focus: '',
              ordinal: 1,
              timed: false,
              measured: true,
              reps: 0,
            ),
          ],
        ),
      );
      final base = await trainingCloudPayload(store);
      await store.deleteRecord(store.data.history.single);
      final local = await trainingCloudPayload(store);
      expect(base['version'], 2);
      expect(local['version'], 1);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(trainingAutoKey, true);
      await prefs.setString(trainingOwnerKey, 'a');
      await prefs.setString('miau_treino_cloud_base_a', jsonEncode(base));
      final methods = <String>[];
      final client = MockClient((request) async {
        methods.add(request.method);
        expect(request.method, 'GET');
        return http.Response(
          jsonEncode([
            {'revision': 3, 'payload': base},
          ]),
          200,
        );
      });
      addTearDown(client.close);
      final cloud = MiauCloud(client, persistSession: false)
        ..session = sessionFor('a');
      await automaticTrainingSync(store, () => true, client: cloud, now: now);
      expect(methods, ['GET']);
      expect(cloudEqual(await trainingCloudPayload(store), local), isTrue);
      expect(prefs.getString('miau_treino_cloud_base_a'), jsonEncode(base));
      expect(prefs.getInt(trainingLastSyncKey), isNull);
    },
  );

  test('automatic sync never recreates a deleted cloud backup', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(trainingAutoKey, true);
    await prefs.setString(trainingOwnerKey, 'a');
    await prefs.setString(
      'miau_treino_cloud_base_a',
      jsonEncode(await trainingCloudPayload(store)),
    );
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      return http.Response('[]', 200);
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false)
      ..session = sessionFor('a');
    await automaticTrainingSync(
      store,
      () => true,
      client: cloud,
      now: DateTime(2026, 12, 14),
    );
    expect(prefs.getBool(trainingAutoKey), isFalse);
  });
}
