import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_payload.dart';

import 'disposable_backup_http.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const jwt = String.fromEnvironment('BACKUP_BROWSER_JWT');
  const phase = String.fromEnvironment('BACKUP_BROWSER_PHASE');
  final old = int.parse(const String.fromEnvironment('BACKUP_BROWSER_OLD'));
  final current = int.parse(const String.fromEnvironment('BACKUP_BROWSER_CURRENT'));
  final next = int.parse(const String.fromEnvironment('BACKUP_BROWSER_NEXT'));
  final payload = jsonDecode(
    utf8.decode(base64Decode(const String.fromEnvironment('BACKUP_BROWSER_PAYLOAD'))),
  ) as CloudMap;

  test('Chromium real backup: $phase', () async {
    expect(kIsWeb, isTrue);
    expect(next, greaterThan(4503599627370496));
    expect(next, lessThanOrEqualTo(9007199254740991));
    final transport = DisposableBackupHttp(jwt, http.Client());
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = {
        'access_token': jwt,
        'local_expiry': DateTime.now()
            .add(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
        'user': {'id': fixtureOwner},
      };
    final conflict = throwsA(isA<CloudFailure>());
    switch (phase) {
      case 'legacy-write':
        await expectLater(
          cloud.signIn('fixture@example.invalid', 'fixture-only'),
          throwsA(isA<http.ClientException>()),
        );
        expect(await cloud.fetch(), isNull);
        expect(await cloud.upload(payload, expectedRevision: null), next);
        final stored = (await cloud.fetch())!;
        expect(stored.revision, next);
        expect(stored.payload, payload);
        break;
      case 'modern-upgrade':
        final legacy = (await cloud.fetch())!;
        expect(legacy.revision, current);
        expect(legacy.payload['version'], 1);
        expect(validateTrainingCloud(legacy.payload).data.history
            .single.performedSets!.single.weight, 12.5);
        expect(await cloud.upload(payload, expectedRevision: current), next);
        final stored = (await cloud.fetch())!;
        expect(stored.revision, next);
        expect(stored.payload, payload);
        final history = validateTrainingCloud(stored.payload).data.history;
        expect(history.map((r) => r.id), ['modern', 'legacy']);
        expect(history.first.performedSets!.first.weight, 17.5);
        expect(history.first.performedSets!.first.reps, 0);
        break;
      case 'legacy-read':
        await expectLater(cloud.fetch(), throwsFormatException);
        await expectLater(cloud.upload(payload, expectedRevision: old), conflict);
        await expectLater(cloud.upload(payload, expectedRevision: current), conflict);
        await expectLater(cloud.delete(old), conflict);
        await expectLater(cloud.upload(payload, expectedRevision: null), conflict);
        break;
      case 'modern-recreate':
        final stored = (await cloud.fetch())!;
        expect(stored.revision, current);
        expect(stored.payload, payload);
        await cloud.delete(current);
        expect(await cloud.fetch(), isNull);
        expect(await cloud.upload(payload, expectedRevision: null), next);
        await expectLater(cloud.delete(current), conflict);
        await expectLater(cloud.upload(payload, expectedRevision: current), conflict);
        final recreated = (await cloud.fetch())!;
        expect(recreated.revision, next);
        expect(recreated.payload, payload);
        break;
      default:
        fail('Invalid synthetic fixture phase');
    }
  });
}
