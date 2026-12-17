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
