// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/miau_icon.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _data = TrainingData(
  workouts: [
    Workout(
      id: 'preview',
      name: 'Ficha de teste',
      exercises: [
        Exercise(id: 'a', name: 'Flexão', focus: 'Peito', sets: 3),
        Exercise(id: 'b', name: 'Remada', focus: 'Costas', sets: 2),
      ],
    ),
    Workout(id: 'empty', name: 'Treino vazio', exercises: []),
  ],
  history: [],
);

void main() {
  testWidgets('Treinos usa só o fundo circular no tema escuro', (tester) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': _data.encode(),
      'miau_treino_name_prompted_v1': true,
    });
    final platform = tester.binding.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.dark;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Treinos'));
    await tester.pumpAndSettle();

    final glyph = find.byKey(const ValueKey('saved-workout-icon')).first;
    final badge = find
        .ancestor(of: glyph, matching: find.byType(Container))
        .first;
    expect(tester.widget<MiauIcon>(glyph).color, isNotNull);
    expect(Theme.of(tester.element(glyph)).brightness, Brightness.dark);
    expect(
      (tester.widget<Container>(badge).decoration as BoxDecoration).shape,
      BoxShape.circle,
    );
    expect(
      find.descendant(of: glyph, matching: find.byType(Container)),
      findsNothing,
    );
  });

  testWidgets('Treinos card opens the same ficha as Hoje without starting', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'miau_treino_data_v1': _data.encode(),
      'miau_treino_name_prompted_v1': true,
    });
    final preferences = await SharedPreferences.getInstance();
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    void expectNoWorkoutStarted() {
      expect(preferences.getString(TrainingStore.activeSessionKey), isNull);
    }

    final sheet = find.byType(BottomSheet);
    Finder inSheet(Finder target) =>
        find.descendant(of: sheet, matching: target);
    Future<void> closeSheet() async {
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
    }

    await tap(find.text('Ficha de teste'));
    expect(inSheet(find.text('Flexão')), findsOneWidget);
    expect(inSheet(find.text('Remada')), findsOneWidget);
    expectNoWorkoutStarted();
    await closeSheet();

    await tap(find.text('Treinos'));
    final cardName = find.text('Ficha de teste');
    await tester.ensureVisible(cardName);
    final card = find
        .ancestor(of: cardName, matching: find.byType(InkWell))
        .first;
    // The preview target includes the card padding, not only the title.
    await tester.tapAt(tester.getTopLeft(card) + const Offset(11, 11));
    await tester.pumpAndSettle();
    expect(inSheet(find.text('Flexão')), findsOneWidget);
    expect(inSheet(find.text('Remada')), findsOneWidget);
    expectNoWorkoutStarted();
    await closeSheet();

    await tap(find.text('Treino vazio'));
    expect(inSheet(find.text('Treino vazio')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            inSheet(find.widgetWithText(FilledButton, 'Iniciar treino')),
          )
          .onPressed,
      isNull,
    );
    expectNoWorkoutStarted();
    await closeSheet();

    await tap(find.byTooltip('Editar exercícios').first);
    expect(sheet, findsOneWidget);
    expect(inSheet(find.text('Adicionar exercício')), findsOneWidget);
    expectNoWorkoutStarted();
    await closeSheet();

    await tap(find.byTooltip('Mais opções').first);
    await tap(find.text('Excluir treino'));
    expect(find.byType(AlertDialog), findsOneWidget);
    expectNoWorkoutStarted();
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();

    await tap(find.widgetWithText(FilledButton, 'Iniciar treino').first);
    expect(sheet, findsNothing);
    expect(preferences.getString(TrainingStore.activeSessionKey), isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
