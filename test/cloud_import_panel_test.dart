import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_auto.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_panel.dart';
import 'package:miau_treino/cloud_payload.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _enabled = bool.fromEnvironment('MIAU_TREINO_IMPORT_UI_FIXTURE');
const _owner = '11111111-1111-1111-1111-111111111111';
const _revision = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
const _timestamp = '2026-12-25T18:01:02.123456+00:00';
const _legacy = '/rest/v1/miau_backups';
const _v2 = '/rest/v1/miau_treino_backups_v2';
const _rpc = '/rest/v1/rpc/treino_import_v1_once';
const _action = ValueKey<String>('fixture-v1-import');

Map<String, dynamic> _session() => {
  'user': {'id': _owner, 'email': 'fixture@example.test'},
  'access_token': 'synthetic-fixture',
  'local_expiry': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  // The actual panel deliberately shows a moving busy indicator while the
  // modal is open. pumpAndSettle would wait forever during that preview.
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 300));
      return;
    }
  }
  expect(finder, findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TrainingStore store;
  late SharedPreferences prefs;
  late CloudMap original;
  late MockClient transport;
  late MiauCloud cloud;
  late List<String> requests;
  late List<CloudMap> bodies;
  late bool committed, loseReceipt, revoke, absentAfterCommit;
  late String localBefore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    trainingCloudBusy = false;
    store = TrainingStore();
    await store.load();
    await store.addRecord(
      WorkoutRecord(
        id: 'fixture-workout',
        name: 'Treino de teste',
        date: DateTime.utc(2026, 12, 22),
        minutes: 25,
      ),
    );
    prefs = await SharedPreferences.getInstance();
    original = await trainingCloudPayload(store);
    localBefore = await TrainingBackup.encode(store);
    requests = [];
    bodies = [];
    committed = false;
    loseReceipt = false;
    revoke = false;
    absentAfterCommit = false;
    transport = MockClient((request) async {
      // In-memory synthetic responses exclusively; no underlying network.
      expect(request.url.origin, cloudUrl);
      expect(request.headers['authorization'], 'Bearer synthetic-fixture');
      final path = request.url.path;
      requests.add('${request.method} $path');
      if (revoke) return http.Response('{"code":"42501"}', 403);
      if (path == _legacy) {
        expect(request.method, 'GET');
        expect(request.url.queryParameters, {
          'user_id': 'eq.$_owner',
          'app_id': 'eq.$cloudApp',
        });
        return http.Response(
          jsonEncode([
            {
              'user_id': _owner,
              'app_id': cloudApp,
              'revision': 7,
              'updated_at': _timestamp,
              'payload': original,
            },
          ]),
          200,
        );
      }
      if (path == _v2) {
        expect(request.method, 'GET');
        expect(request.url.queryParameters, {'user_id': 'eq.$_owner'});
        return http.Response(
          committed && !absentAfterCommit
              ? jsonEncode([
                  {
                    'user_id': _owner,
                    'revision': _revision,
                    'payload': {...original, 'version': 2},
                  },
                ])
              : '[]',
          200,
        );
      }
      expect(path, _rpc);
      expect(request.method, 'POST');
      expect(request.url.queryParameters, isEmpty);
      final body = jsonDecode(request.body) as CloudMap;
      bodies.add(body);
      expect(body, {
        'expected_revision': 7,
        'expected_updated_at': _timestamp,
        'expected_payload': original,
        'confirm_import': true,
      });
      final replay = committed;
      committed = true;
      if (loseReceipt) {
        loseReceipt = false;
        throw http.ClientException('Fixture canceled the response');
      }
      return http.Response(
        jsonEncode({
          'status': replay ? 'already_imported' : 'imported',
          'initial_revision': _revision,
        }),
        200,
      );
    });
    cloud = MiauCloud(
      transport,
      persistSession: false,
      isolatedBackupPilot: true,
    )..session = _session();
  });

  tearDown(() {
    transport.close();
    store.dispose();
    trainingCloudBusy = false;
  });

  Future<void> open(WidgetTester tester, MiauCloud fixture) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CloudPanel.importFixture(
              store: store,
              onRestored: () async =>
                  fail('import must not restore local state'),
              cloud: fixture,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta Miau e backup'));
    await tester.pumpAndSettle();
  }

  Future<void> prepare(WidgetTester tester, {bool replay = false}) async {
    await tester.tap(find.byKey(_action));
    await _waitFor(
      tester,
      find.text(
        replay ? 'Verificar recibo da importação?' : 'Importar backup V1?',
      ),
    );
    expect(find.textContaining('Revisão V1: 7.'), findsOneWidget);
    expect(find.textContaining(_timestamp), findsOneWidget);
  }

  Future<void> confirm(WidgetTester tester) async {
    final importButton = find.widgetWithText(
      FilledButton,
      'Importar backup V1',
    );
    await tester.tap(
      importButton.evaluate().isNotEmpty
          ? importButton
          : find.widgetWithText(FilledButton, 'Verificar recibo'),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'fixture is disabled without both compile and client pilot gates',
    (tester) async {
      final disabled = _enabled
          ? (MiauCloud(transport, persistSession: false)..session = _session())
          : cloud;
      await open(tester, disabled);
      expect(find.text('Importação de teste indisponível.'), findsOneWidget);
      expect(find.byKey(_action), findsNothing);
      expect(find.text('Sincronizar agora'), findsNothing);
      expect(requests, isEmpty);
    },
  );

  testWidgets('persisting client is rejected even with pilot enabled', (
    tester,
  ) async {
    await open(
      tester,
      MiauCloud(transport, isolatedBackupPilot: true)..session = _session(),
    );
    expect(find.text('Importação de teste indisponível.'), findsOneWidget);
    expect(find.byKey(_action), findsNothing);
    expect(requests, isEmpty);
  });

  testWidgets('normal panel does not expose fixture route', (tester) async {
    // The ordinary panel reads only the already-populated memory session.
    // No login, sync, restore or real network action is triggered.
    final previous = trainingCloudClient.session;
    trainingCloudClient.session = _session();
    addTearDown(() => trainingCloudClient.session = previous);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CloudPanel(store: store, onRestored: () async {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta Miau e backup'));
    await tester.pumpAndSettle();
    expect(find.text('Sincronizar agora'), findsOneWidget);
    expect(find.byKey(_action), findsNothing);
  });

  testWidgets('actual panel cancel, then explicit user confirmation', (
    tester,
  ) async {
    await open(tester, cloud);
    expect(find.byKey(_action), findsOneWidget);
    expect(find.text('Sincronizar agora'), findsNothing);
    expect(find.text('Restaurar da nuvem'), findsNothing);
    expect(requests, isEmpty);
    await prepare(tester);
    expect(requests, ['GET $_legacy', 'GET $_v2']);
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Importação cancelada.'), findsOneWidget);
    expect(bodies, isEmpty);

    await prepare(tester);
    expect(bodies, isEmpty);
    await confirm(tester);
    expect(find.textContaining('Importação concluída.'), findsOneWidget);
    expect(requests, [
      'GET $_legacy',
      'GET $_v2',
      'GET $_legacy',
      'GET $_v2',
      'POST $_rpc',
      'GET $_v2',
    ]);
    expect(bodies, hasLength(1));
    await tester.runAsync(() async {
      expect(await TrainingBackup.encode(store), localBefore);
      expect(prefs.getString(trainingOwnerKey), isNull);
      expect(prefs.getInt(trainingLastSyncKey), isNull);
      expect(prefs.containsKey(TrainingStore.restoreJournalKey), isFalse);
    });
  }, skip: !_enabled);

  testWidgets('local change after preview blocks without overwrite', (
    tester,
  ) async {
    await open(tester, cloud);
    await prepare(tester);
    late String changed;
    await tester.runAsync(() async {
      await store.saveUserName('Mudança local de teste');
      changed = await TrainingBackup.encode(store);
      expect(changed, isNot(localBefore));
    });
    await confirm(tester);
    expect(
      find.text('Os dados locais mudaram. Prepare outro plano.'),
      findsOneWidget,
    );
    expect(requests, ['GET $_legacy', 'GET $_v2']);
    expect(bodies, isEmpty);
    await tester.runAsync(() async {
      expect(await TrainingBackup.encode(store), changed);
    });
  }, skip: !_enabled);

  testWidgets('logout or same-account replacement invalidates displayed plan', (
    tester,
  ) async {
    await open(tester, cloud);
    await prepare(tester);
    await tester.runAsync(cloud.signOut);
    expect(cloud.userId, isNull);
    cloud.session = _session(); // same ID but new session generation
    await confirm(tester);
    expect(find.text('A sessão mudou. Prepare outro plano.'), findsOneWidget);
    expect(requests, ['GET $_legacy', 'GET $_v2']);
    expect(bodies, isEmpty);
  }, skip: !_enabled);

  testWidgets('local ownership conflict and server revocation do not write', (
    tester,
  ) async {
    await open(tester, cloud);
    await tester.runAsync(() async {
      await prefs.setString(trainingOwnerKey, 'another-local-owner');
    });
    await tester.tap(find.byKey(_action));
    await tester.pumpAndSettle();
    expect(
      find.text('Os dados locais estão associados a outra conta.'),
      findsOneWidget,
    );
    expect(requests, isEmpty);
    await tester.runAsync(() async {
      await prefs.remove(trainingOwnerKey);
    });
    revoke = true;
    await tester.tap(find.byKey(_action));
    await tester.pumpAndSettle();
    expect(find.text('Importar backup V1?'), findsNothing);
    expect(
      find.text('Não foi possível consultar o backup V1.'),
      findsOneWidget,
    );
    expect(requests, ['GET $_legacy']);
    expect(bodies, isEmpty);
  }, skip: !_enabled);

  testWidgets('historical receipt does not claim a current V2 backup', (
    tester,
  ) async {
    await open(tester, cloud);
    await prepare(tester);
    absentAfterCommit = true; // V2 was deleted before the receipt lookup
    await confirm(tester);
    expect(
      find.text('Recibo verificado. Não há backup V2 atual.'),
      findsOneWidget,
    );
    expect(bodies, hasLength(1));
    expect(requests, ['GET $_legacy', 'GET $_v2', 'POST $_rpc', 'GET $_v2']);
    await tester.runAsync(() async {
      expect(await TrainingBackup.encode(store), localBefore);
    });
  }, skip: !_enabled);

  testWidgets(
    'lost receipt requires a new explicit confirmation of same plan',
    (tester) async {
      await open(tester, cloud);
      await prepare(tester);
      loseReceipt = true;
      await confirm(tester);
      expect(
        find.textContaining('resultado da importação é incerto'),
        findsOneWidget,
      );
      expect(bodies, hasLength(1));
      final count = requests.length;
      await prepare(tester, replay: true);
      expect(requests, hasLength(count));
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(bodies, hasLength(1));

      await prepare(tester, replay: true);
      expect(requests, hasLength(count));
      await confirm(tester);
      expect(find.textContaining('Importação já registrada.'), findsOneWidget);
      expect(bodies, hasLength(2));
      expect(bodies[1], bodies[0]);
      expect(requests.skip(count), ['POST $_rpc', 'GET $_v2']);
      await tester.runAsync(() async {
        expect(await TrainingBackup.encode(store), localBefore);
        expect(prefs.getString(trainingOwnerKey), isNull);
      });
    },
    skip: !_enabled,
  );
}
