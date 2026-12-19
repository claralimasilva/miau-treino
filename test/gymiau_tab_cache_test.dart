import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_screen.dart';
import 'package:miau_treino/training_store.dart';

Map<String, dynamic> _session(String id) => {
  'user': {'id': id, 'email': '$id@example.test'},
  'access_token': 'access-$id',
  'refresh_token': 'refresh-$id',
  'local_expiry': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

void main() {
  testWidgets('revisiting GymCats reuses data and a new account reloads', (
    tester,
  ) async {
    final requests = <String>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('gymiau_list_notices')) {
        return http.Response('[]', 200);
      }
      final body = jsonDecode(request.body) as Map;
      final owner = body['expected_user'] as String;
      requests.add(owner);
      return http.Response(
        jsonEncode({'name': 'Perfil $owner', 'groups': []}),
        200,
      );
    });
    final cloud = MiauCloud(client, persistSession: false)
      ..session = _session('a');
    final store = TrainingStore();
    addTearDown(client.close);
    addTearDown(store.dispose);

    Future<void> show(bool active) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Offstage(
              offstage: !active,
              child: GymiauScreen(store: store, active: active, cloud: cloud),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(true);
    expect(requests, ['a']);
    expect(find.text('Perfil a'), findsOneWidget);

    await show(false);
    await show(true);
    expect(requests, ['a']);
    expect(find.text('Perfil a'), findsOneWidget);

    await tester.tap(find.byTooltip('Atualizar GymCats'));
    await tester.pumpAndSettle();
    expect(requests, ['a', 'a']);

    await show(false);
    cloud.session = _session('b');
    await show(true);
    expect(requests, ['a', 'a', 'b']);
    expect(find.text('Perfil a'), findsNothing);
    expect(find.text('Perfil b'), findsOneWidget);

    await show(false);
    await cloud.signOut();
    await show(true);
    expect(requests, ['a', 'a', 'b']);
    expect(find.text('Perfil b'), findsNothing);
    expect(find.text('Entrar ou criar conta'), findsOneWidget);
  });
}
