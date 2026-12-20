// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/main.dart';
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

  testWidgets('salva o nome no primeiro uso e permite atualizar nos Ajustes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    await openApp(tester);

    await tester.tap(find.text('Continuar sem conta'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Clara');
    await tester.ensureVisible(find.text('Mulher'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mulher'));
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Como você se identifica?'), findsNothing);
    expect(find.textContaining('Clara'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Perfil'));
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seu nome'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Clara Lima');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Clara Lima'), findsWidgets);
  });

  testWidgets('mantém a pergunta acima do campo em tela estreita', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    await openApp(tester);

    await tester.tap(find.text('Continuar sem conta'));
    await tester.pumpAndSettle();
    final question = find.text('Como podemos chamar você?');
    final nameField = find.byType(TextField);
    await tester.ensureVisible(nameField);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(question).bottom,
      lessThan(tester.getRect(nameField).top),
    );

    await tester.ensureVisible(find.text('Mulher'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mulher'));
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'Clara');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Agora não').hitTestable(), findsOneWidget);
    expect(find.text('Continuar').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Continuar'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Como você se identifica?'), findsNothing);
    expect(find.textContaining('Clara'), findsOneWidget);
  });

  testWidgets('oferece notificações no Welcome e não abre pop-up depois', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    const channel = MethodChannel('com.clara.miautreino/app_settings');
    final messenger = tester.binding.defaultBinaryMessenger;
    final permissionCalls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'supportsWorkoutNotifications':
          return true;
        case 'requestNotificationsPermission':
          permissionCalls.add(call.method);
          return true;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar sem conta'));
    await tester.pumpAndSettle();
    expect(permissionCalls, isEmpty);
    final notificationButton = find.text('Ativar notificações');
    await tester.ensureVisible(notificationButton);
    await tester.pumpAndSettle();
    await tester.tap(notificationButton);
    await tester.pumpAndSettle();
    expect(permissionCalls, ['requestNotificationsPermission']);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('Ativar notificações?'), findsNothing);
    expect(permissionCalls, ['requestNotificationsPermission']);
    expect((await AppSettings().load()).notificationsEnabled, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    expect(find.text('Ativar notificações?'), findsNothing);
  });

  test('restaura avisos só depois de o Android conceder a permissão', () async {
    SharedPreferences.setMockInitialValues({
      AppSettings.notificationsKey: false,
    });
    const channel = MethodChannel('com.clara.miautreino/app_settings');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var allowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'appNotificationsAllowed');
      return allowed;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final settings = AppSettings();

    expect(await settings.restoreAndroidNotificationPermission(), isFalse);
    expect((await settings.load()).notificationsEnabled, isFalse);

    allowed = true;
    expect(await settings.restoreAndroidNotificationPermission(), isTrue);
    expect((await settings.load()).notificationsEnabled, isTrue);
  });

  test(
    'startup só pede o aviso quando o Android pode mostrar o pedido',
    () async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('com.clara.miautreino/app_settings');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var canPrompt = false;
      var prompts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'canRequestWorkoutNotifications':
            return canPrompt;
          case 'requestNotificationsPermission':
            prompts++;
            return true;
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final settings = AppSettings();

      await settings.requestNotificationPermissionAtStartup();
      expect(prompts, 0);
      canPrompt = true;
      await settings.requestNotificationPermissionAtStartup();
      expect(prompts, 1);
      expect((await settings.load()).notificationsEnabled, isTrue);
    },
  );

  test('atualizações são ativadas por padrão e podem ser desligadas', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    expect((await settings.load()).automaticUpdatesEnabled, isTrue);
    await settings.setAutomaticUpdatesEnabled(false);
    expect((await settings.load()).automaticUpdatesEnabled, isFalse);
  });
}
