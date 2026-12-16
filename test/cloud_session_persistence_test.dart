import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';

Map<String, dynamic> _session(String token) => {
  'user': {'id': 'a', 'email': 'a@example.test'},
  'access_token': token,
  'refresh_token': 'refresh-$token',
  'expires_in': 3600,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'default session survives a new client instance and explicit logout',
    () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.queryParameters['grant_type'], 'password');
        return http.Response(jsonEncode(_session('access')), 200);
      });
      addTearDown(client.close);
      final original = MiauCloud(client);
      expect(original.persistSession, isTrue);
      await original.signIn('a@example.test', 'test-password');
      final stored = await original.secure.read(key: MiauCloud.sessionKey);
      expect(stored, isNotNull);
      expect(stored, isNot(contains('test-password')));

      // New instance reproduces the loss of Dart memory on reload.
      final reopened = MiauCloud(client);
      expect(reopened.userId, isNull);
      await reopened.readSession();
      expect(reopened.userId, 'a');
      expect((await reopened.headers())['Authorization'], 'Bearer access');
      expect(calls, 1);
      await reopened.signOut();
      final signedOut = MiauCloud(client);
      await signedOut.readSession();
      expect(signedOut.userId, isNull);
      expect(await signedOut.secure.read(key: MiauCloud.sessionKey), isNull);
    },
  );

  test(
    'expired saved session refreshes and saves the rotated tokens',
    () async {
      final storage = const FlutterSecureStorage();
      await storage.write(
        key: MiauCloud.sessionKey,
        value: jsonEncode(_session('old')..['local_expiry'] = 0),
      );
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.queryParameters['grant_type'], 'refresh_token');
        expect(jsonDecode(request.body)['refresh_token'], 'refresh-old');
        return http.Response(jsonEncode(_session('new')), 200);
      });
      addTearDown(client.close);
      final reopened = MiauCloud(client);
      expect((await reopened.headers())['Authorization'], 'Bearer new');
      final again = MiauCloud(client);
      await again.readSession();
      expect(again.session?['refresh_token'], 'refresh-new');
      expect((await again.headers())['Authorization'], 'Bearer new');
      expect(calls, 1);
    },
  );

  test('invalidated refresh token clears persisted session', () async {
    final storage = const FlutterSecureStorage();
    await storage.write(
      key: MiauCloud.sessionKey,
      value: jsonEncode(_session('old')..['local_expiry'] = 0),
    );
    final client = MockClient(
      (_) async =>
          http.Response('{"error_code":"refresh_token_not_found"}', 400),
    );
    addTearDown(client.close);
    final reopened = MiauCloud(client);
    await expectLater(reopened.headers(), throwsA(isA<CloudFailure>()));
    final again = MiauCloud(client);
    await again.readSession();
    expect(again.userId, isNull);
  });

  test('simultaneous requests rotate an expired token only once', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: MiauCloud.sessionKey,
      value: jsonEncode(_session('old')..['local_expiry'] = 0),
    );
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(jsonDecode(request.body)['refresh_token'], 'refresh-old');
      return http.Response(jsonEncode(_session('new')), 200);
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client);
    final headers = await Future.wait(List.generate(5, (_) => cloud.headers()));
    expect(requests, 1);
    expect(headers.every((h) => h['Authorization'] == 'Bearer new'), isTrue);
    final reopened = MiauCloud(client);
    await reopened.readSession();
    expect(reopened.session?['refresh_token'], 'refresh-new');
  });

  test('logout queued during refresh cannot resurrect the session', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: MiauCloud.sessionKey,
      value: jsonEncode(_session('old')..['local_expiry'] = 0),
    );
    final started = Completer<void>();
    final response = Completer<http.Response>();
    final client = MockClient((_) async {
      started.complete();
      return response.future;
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client);
    final refreshing = cloud.headers();
    await started.future;
    final signingOut = cloud.signOut();
    response.complete(http.Response(jsonEncode(_session('new')), 200));
    await refreshing;
    await signingOut;
    expect(cloud.userId, isNull);
    expect(await storage.read(key: MiauCloud.sessionKey), isNull);
  });

  test('network failure preserves session for a later refresh', () async {
    const storage = FlutterSecureStorage();
    await storage.write(
      key: MiauCloud.sessionKey,
      value: jsonEncode(_session('old')..['local_expiry'] = 0),
    );
    var requests = 0;
    final client = MockClient((_) async {
      if (++requests == 1) throw http.ClientException('offline');
      return http.Response(jsonEncode(_session('new')), 200);
    });
    addTearDown(client.close);
    final cloud = MiauCloud(client);
    await expectLater(cloud.headers(), throwsA(isA<http.ClientException>()));
    expect(
      await storage.read(key: MiauCloud.sessionKey),
      contains('refresh-old'),
    );
    expect((await cloud.headers())['Authorization'], 'Bearer new');
  });

  test('explicit in-memory mode never writes tokens', () async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode(_session('access')), 200),
    );
    addTearDown(client.close);
    final cloud = MiauCloud(client, persistSession: false);
    await cloud.signIn('a@example.test', 'test-password');
    expect(await cloud.secure.read(key: MiauCloud.sessionKey), isNull);
  });
}
