import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/data_backup.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/backup_pwa_host_stub.dart'
    if (dart.library.js_interop) 'support/backup_pwa_host_web.dart';

void main() {
  testWidgets('visitante exporta sem abrir a Conta Miau', (tester) async {
    addTearDown(installBackupPwaHost());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1500);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Ajustes'));
    await tester.pumpAndSettle();
    final panel = find.text('Backup em arquivo');
    expect(panel, findsOneWidget);
    await tester.ensureVisible(panel);
    await tester.pumpAndSettle();
    await tester.tap(panel.hitTestable());
    await tester.pumpAndSettle();
    final export = find.widgetWithText(ListTile, 'Exportar backup');
    expect(tester.widget<ListTile>(export).onTap, isNotNull);
    await tester.ensureVisible(export);
    await tester.pumpAndSettle();
    await tester.tap(export.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Download do backup solicitado.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    // Let the browser download revoke its object URL on the test clock.
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
  }, skip: !kIsWeb);

  test('backup JSON UTF-8 preserva caracteres e fichas', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    await store.addWorkout('Treino de força — manhã');
    final encoded = await TrainingBackup.encode(store);
    final bytes = utf8.encode(encoded);
    final decoded = TrainingBackup.decode(utf8.decode(bytes));
    expect(decoded.data.workouts.last.name, 'Treino de força — manhã');
  });

  test('backup inválido não é aceito', () {
    expect(
      () => TrainingBackup.decode('{"format":"outro"}'),
      throwsFormatException,
    );
  });
}
