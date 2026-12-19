// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'reordena e exclui exercícios da ficha antes de iniciar o treino',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'miau_treino_name_prompted_v1': true,
      });
      await initializeDateFormatting('pt_BR');
      await tester.pumpWidget(const MiauTreinoApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Treinos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Editar exercícios').first);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Opções de Elevação pélvica'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mover para cima'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Elevação pélvica')).dy,
        lessThan(tester.getTopLeft(find.text('Agachamento sumô')).dy),
      );

      await tester.tap(find.byTooltip('Opções de Cadeira abdutora'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir exercício'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Excluir'));
      await tester.pumpAndSettle();
      expect(find.text('Cadeira abdutora'), findsNothing);

      final prefs = await SharedPreferences.getInstance();
      final workout = TrainingData.decode(
        prefs.getString('miau_treino_data_v1')!,
      ).workouts.first;
      expect(workout.exercises.map((item) => item.name), [
        'Elevação pélvica',
        'Agachamento sumô',
      ]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Iniciar treino'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Elevação pélvica')).dy,
        lessThan(tester.getTopLeft(find.text('Agachamento sumô')).dy),
      );
    },
  );

  testWidgets('inclui um exercício da lista e outro com nome personalizado', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar exercícios').first);
    await tester.pumpAndSettle();

    Future<void> openPicker() async {
      final add = find.text('Adicionar exercício');
      await tester.scrollUntilVisible(
        add,
        100,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('workout-editor-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
    }

    await openPicker();
    await tester.enterText(find.byType(TextField), 'triceps corda');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tríceps na polia com corda'));
    await tester.pumpAndSettle();
    expect(find.text('Tríceps na polia com corda'), findsOneWidget);
    expect(find.text('Tríceps'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(4), '7,5');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    await openPicker();
    await tester.enterText(find.byType(TextField), 'Alongamento da Clara');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escrever nome personalizado'));
    await tester.pumpAndSettle();
    expect(find.text('Alongamento da Clara'), findsOneWidget);
    await tester.tap(find.text('Por tempo ou velocidade'));
    await tester.pumpAndSettle();
    expect(find.text('Carga (kg)'), findsNothing);
    await tester.enterText(find.byType(TextField).at(2), '45');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    await openPicker();
    await tester.enterText(find.byType(TextField), 'corrida esteira');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corrida na esteira'));
    await tester.pumpAndSettle();
    expect(find.text('Carga (kg)'), findsNothing);
    await tester.enterText(find.byType(TextField).at(5), '8,5');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    final data = TrainingData.decode(
      preferences.getString('miau_treino_data_v1')!,
    );
    final exercises = data.workouts.first.exercises;
    expect(
      exercises
          .singleWhere((e) => e.name == 'Tríceps na polia com corda')
          .isTimed,
      isFalse,
    );
    expect(
      exercises
          .singleWhere((e) => e.name == 'Tríceps na polia com corda')
          .weight,
      7.5,
    );
    final custom = exercises.singleWhere(
      (e) => e.name == 'Alongamento da Clara',
    );
    expect(custom.durationSeconds, 45);
    expect(custom.speedKmh, 0);
    final treadmill = exercises.singleWhere(
      (e) => e.name == 'Corrida na esteira',
    );
    expect(treadmill.durationSeconds, 600);
    expect(treadmill.speedKmh, 8.5);
  });

  testWidgets('guarda duas alterações consecutivas no mesmo treino', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar exercícios').first);
    await tester.pumpAndSettle();

    await _rename(tester, 'Agachamento sumô', 'Agachamento com halter');
    await _rename(tester, 'Elevação pélvica', 'Elevação com carga');
    expect(find.text('Agachamento com halter'), findsOneWidget);
    expect(find.text('Elevação com carga'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar exercícios').first);
    await tester.pumpAndSettle();

    expect(find.text('Agachamento com halter'), findsOneWidget);
    expect(find.text('Elevação com carga'), findsOneWidget);
  });
}

Future<void> _rename(WidgetTester tester, String before, String after) async {
  await tester.tap(find.text(before));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, after);
  await tester.tap(find.text('Salvar'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}
