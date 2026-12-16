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
