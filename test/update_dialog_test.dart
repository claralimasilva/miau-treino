// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/update_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('com.clara.miautreino/app_settings');
const _release = {
  'available': true,
  'tag': 'v1.0.10',
  'notes':
      '## O que mudou\n* Novo lembrete de treino by @miau in https://github.com/miau/pull/1',
  'downloadUrl':
      'https://github.com/claralimasilva/miau-treino/releases/download/v1.0.10/miau-treino.apk',
};

void main() {
  testWidgets('consulta de abertura oferece a versão sem baixar', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return call.method == 'checkForUpdate' ? _release : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));

    await settings.clearNativeAppData();
    expect(await settings.checkForUpdatesIfEnabled(), _release);
    expect(await settings.checkForUpdatesIfEnabled(), isNull);
    expect(calls, ['clearLocalAppData', 'checkForUpdate']);
  });

  testWidgets('mostra progresso, permite tentar de novo e abre o instalador', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var attempts = 0;
    var polls = 0;
    int? installedId;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'startUpdateDownload':
          return ++attempts;
        case 'updateDownloadStatus':
          if (attempts == 1) return {'status': 'failed'};
          if (polls++ == 0) {
            return {'status': 'pending', 'received': 2, 'total': 5};
          }
          return {'status': 'complete'};
        case 'installUpdate':
          installedId = (call.arguments as Map)['id'] as int;
          return null;
        default:
          fail('Chamada inesperada: ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showUpdateDialog(context, AppSettings(), _release),
              child: const Text('Verificar atualização'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Verificar atualização'));
    await tester.pumpAndSettle();
    expect(find.text('Nova versão v1.0.10'), findsOneWidget);
    expect(find.text('• Novo lembrete de treino'), findsOneWidget);
    expect(attempts, 0);

    await tester.tap(find.text('Atualizar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Não foi possível baixar'), findsOneWidget);

    await tester.tap(find.text('Tentar novamente'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Baixando atualização… 40%'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(installedId, 2);
    expect(find.text('Nova versão v1.0.10'), findsNothing);
  });
}
