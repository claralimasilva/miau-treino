import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_invite.dart';

Map<String, dynamic> session(String user) => {
  'user': {'id': user},
  'access_token': 'access-$user',
  'refresh_token': 'refresh-$user',
  'local_expiry': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

void main() {
  test('loads multiple groups through the isolated authenticated RPC', () async {
    final httpClient = MockClient((request) async {
      expect(request.url.path, '/rest/v1/rpc/gymiau_action');
      expect(request.headers['authorization'], 'Bearer access-a');
      expect(jsonDecode(request.body), {
        'expected_user': 'a',
        'operation': 'list',
        'payload': {},
      });
      return http.Response(
        '{"name":"Clara","groups":[{"id":"1","name":"A","owner":true,"invite":"code"},'
        '{"id":"2","name":"B","owner":false,"invite":null}]}',
        200,
      );
    });
    addTearDown(httpClient.close);
    final cloud = MiauCloud(httpClient, persistSession: false)
      ..session = session('a');
    final data = await GymiauClient(cloud).load('a');
    expect(data.groups.map((g) => g.name), ['A', 'B']);
    expect(data.groups.last.invite, isNull);
  });

  test(
    'rejects a request from another account before network access',
    () async {
      final httpClient = MockClient(
        (_) async => throw StateError('Unexpected request'),
      );
      addTearDown(httpClient.close);
      final cloud = MiauCloud(httpClient, persistSession: false)
        ..session = session('b');
      await expectLater(
        GymiauClient(cloud).load('a'),
        throwsA(isA<CloudFailure>()),
      );
    },
  );

  test('discards responses if the current account changes', () async {
    late MiauCloud cloud;
    final httpClient = MockClient((_) async {
      cloud.session = session('b');
      return http.Response('{"name":"A","groups":[]}', 200);
    });
    addTearDown(httpClient.close);
    cloud = MiauCloud(httpClient, persistSession: false)
      ..session = session('a');
    await expectLater(
      GymiauClient(cloud).load('a'),
      throwsA(isA<CloudFailure>()),
    );
  });

  test('generates distinct UUID group IDs', () {
    final a = GymiauClient.newGroupId();
    final b = GymiauClient.newGroupId();
    expect(a, isNot(b));
    expect(GymiauInvite.parse(a), a);
  });
}
