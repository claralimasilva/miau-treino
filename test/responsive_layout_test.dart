// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/miau_icon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('navegação mostra ícones da marca e abre Treinos', (
    tester,
  ) async {
    await _launch(tester);

    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byType(MiauIcon),
      ),
      findsNWidgets(5),
    );
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect((nav.destinations[2] as NavigationDestination).label, 'GymCats');
    expect(find.byKey(const Key('gymiau-navigation-icon')), findsOneWidget);
    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar treino'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ajustes iniciam compactos e exibem controles ao expandir', (
    tester,
  ) async {
    await _launch(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Seu nome'), findsNothing);
    expect(find.text('Apagar todos os dados'), findsNothing);
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('Seu nome'), findsOneWidget);
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(find.text('Seu nome'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('conteúdo centralizado em tela desktop', (tester) async {
    await _launch(tester, size: const Size(1440, 900));
    final scroll = find.byType(ListView).first;
    expect(tester.getSize(scroll).width, lessThanOrEqualTo(840));
    expect(tester.getCenter(scroll).dx, closeTo(720, 1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('treino e controles cabem em tela estreita com fonte grande', (
    tester,
  ) async {
    await _launch(tester, textScale: 2);
    expect(tester.takeException(), isNull);

    final start = find.text('Começar treino');
    await tester.scrollUntilVisible(start, 160);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agachamento sumô'));
    await tester.pumpAndSettle();
    final series = find.byKey(const ValueKey('session-sets'));
    await tester.scrollUntilVisible(
      series,
      90,
      scrollable: find.byType(Scrollable).first,
    );
    final wrap = tester.widget<Wrap>(series);
    expect(wrap.alignment, WrapAlignment.center);
    expect(tester.getCenter(series).dx, closeTo(160, 0.1));
    await tester.tap(find.byTooltip('Detalhes do treino'));
    await tester.pumpAndSettle();
    expect(find.text('Ajustar treino'), findsOneWidget);
    await tester.tap(find.byTooltip('Detalhes do treino'));
    await tester.pumpAndSettle();

    final data = find.byKey(const ValueKey('session-strength-values'));
    expect(
      find.descendant(of: data, matching: find.text('10 kg · 12 rep.')),
      findsOneWidget,
    );
    expect(find.text('10 kg · 12 rep.'), findsOneWidget);
    expect(find.text('Dados da série'), findsNothing);
    await tester.ensureVisible(data);
    await tester.pumpAndSettle();
    expect(data.hitTestable(), findsOneWidget);
    await tester.tap(data.hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final reps = find.widgetWithText(TextFormField, 'Repetições realizadas');
    expect(tester.widget<TextFormField>(reps).controller!.text, '12');
    await tester.enterText(reps, '0');
    final increase = find.byTooltip('Aumentar Repetições');
    await tester.ensureVisible(increase);
    await tester.pumpAndSettle();
    await tester.tap(increase.hitTestable());
    await tester.pump();
    expect(tester.widget<TextFormField>(reps).controller!.text, '1');
    final decrease = find.byTooltip('Diminuir Repetições');
    await tester.ensureVisible(decrease);
    await tester.pumpAndSettle();
    await tester.tap(decrease.hitTestable());
    await tester.pump();
    expect(tester.widget<TextFormField>(reps).controller!.text, '0');
    final save = find.text('Salvar dados');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save.hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Iniciar exercício').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> _launch(
  WidgetTester tester, {
  double textScale = 1,
  Size size = const Size(320, 640),
}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  SharedPreferences.setMockInitialValues({
    'miau_treino_name_prompted_v1': true,
  });
  await initializeDateFormatting('pt_BR');
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
}
