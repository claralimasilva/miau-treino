// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/reports_screen.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('relatórios usam tema escuro e cabem com fonte ampliada', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = TrainingStore();
    addTearDown(store.dispose);
    await tester.runAsync(() async {
      await initializeDateFormatting('pt_BR');
      await store.load();
      await store.addRecord(
        WorkoutRecord(name: 'Treino A', date: DateTime.now(), minutes: 45),
      );
    });
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ReportsScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(find.text('Sua evolução'));
    expect(title.style!.color, theme.colorScheme.onSurface);
    expect(find.text('Grupos musculares'), findsNothing);
    await tester.tap(find.text('Fichas de treino'));
    await tester.pumpAndSettle();
    expect(find.text('Sua evolução'), findsNothing);
    await tester.scrollUntilVisible(find.text('Grupos musculares'), 120);
    expect(find.text('Grupos musculares'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('indicadores são atualizados ao excluir uma sessão', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await tester.runAsync(() async {
      await initializeDateFormatting('pt_BR');
      await store.load();
      await store.addRecord(
        WorkoutRecord(
          name: 'Treino removido',
          date: DateTime.now(),
          minutes: 40,
        ),
      );
    });
    await tester.pumpWidget(MaterialApp(home: ReportsScreen(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('40m'), findsOneWidget);

    await tester.runAsync(() => store.deleteRecord(store.data.history.first));
    await tester.pumpAndSettle();
    expect(find.text('40m'), findsNothing);
    expect(
      find.text('Seus relatórios começam no primeiro treino'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Exportar relatório'));
    await tester.pumpAndSettle();
    expect(find.text('Exportar CSV'), findsOneWidget);
    expect(find.text('Exportar PDF'), findsOneWidget);
  });
}
