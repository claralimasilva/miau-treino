// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/cloud_auto.dart';
import 'package:miau_treino/training_welcome.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const settingsChannel = MethodChannel('com.clara.miautreino/app_settings');
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<void> openApp(WidgetTester tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(settingsChannel, (_) async => null);
    addTearDown(
      () => messenger.setMockMethodCallHandler(settingsChannel, null),
    );
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
  }

  testWidgets('welcome is skipped for an existing local profile', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
      'miau_treino_user_name_v1': 'Clara',
    });
    await initializeDateFormatting('pt_BR');
    await openApp(tester);

    expect(find.byType(TrainingWelcomeScreen), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('welcome can be completed offline on a compact screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    await openApp(tester);

    expect(find.byType(TrainingWelcomeScreen), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Continuar sem conta'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('miau_treino_name_prompted_v1'), isTrue);
    expect(find.byType(TrainingWelcomeScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('connected account uses profile name and asks only gender', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    trainingCloudClient.session = {
      'access_token': 'test-access',
      'refresh_token': 'test-refresh',
      'local_expiry': DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch,
      'user': {
        'id': 'test-user',
        'user_metadata': {'full_name': 'Nome da Conta'},
      },
    };
    addTearDown(() {
      trainingCloudClient.session = null;
    });
    await initializeDateFormatting('pt_BR');
    await openApp(tester);
    expect(find.text('Olá, Nome da Conta!'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.ensureVisible(find.text('Mulher'));
    await tester.tap(find.text('Mulher'));
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('miau_treino_user_name_v1'), 'Nome da Conta');
    expect(prefs.getString('miau_treino_gender'), 'woman');
    expect(find.byType(TrainingWelcomeScreen), findsNothing);
  });
}
