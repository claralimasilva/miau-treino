// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/whats_new.dart';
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

  testWidgets('abre Novidades nos Ajustes e volta à tela anterior', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('pt_BR');
    await openApp(tester);

    expect(find.text('Boas-vindas ao Miau Treino!'), findsOneWidget);
    await tester.tap(find.text('Continuar sem conta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agora não'));
    await tester.pumpAndSettle();
    expect(find.text('Boas-vindas ao Miau Treino!'), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Ajustes'));
    await tester.pumpAndSettle();
    final about = find.text('Sobre o Miau Treino');
    await Scrollable.ensureVisible(tester.element(about), alignment: .3);
    await tester.pumpAndSettle();
    await tester.tap(about.hitTestable());
    await tester.pumpAndSettle();
    final news = find.text('Novidades');
    await tester.ensureVisible(news);
    await tester.pumpAndSettle();
    await tester.tap(news);
    await tester.pumpAndSettle();

    expect(find.byType(WhatsNewScreen), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Histórico mais leve'), 120);
    expect(find.text('Histórico mais leve'), findsOneWidget);

    final screen = tester.element(find.byType(WhatsNewScreen));
    final backTooltip = MaterialLocalizations.of(screen).backButtonTooltip;
    await tester.tap(find.byTooltip(backTooltip));
    await tester.pumpAndSettle();
    expect(find.byType(WhatsNewScreen), findsNothing);
    expect(find.text('Novidades'), findsOneWidget);
  });

  testWidgets('mostra todas as novidades em tela pequena com fonte grande', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const WhatsNewScreen(),
      ),
    );

    expect(find.text('Notas de atualização mais claras'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Histórico organizado'),
      200,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Histórico organizado').hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Temperatura local'),
      200,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Temperatura local'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Recuperação de senha'),
      280,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Recuperação de senha'), findsOneWidget);
    final lastNote = find.text('Versão nos Ajustes');
    await tester.scrollUntilVisible(
      lastNote,
      280,
      maxScrolls: 100,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();
    expect(lastNote.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
