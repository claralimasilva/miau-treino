// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/exercise_catalog.dart';
import 'package:miau_treino/exercise_picker.dart' show pickExerciseName;

Future<void> _open(
  WidgetTester tester,
  ValueChanged<ExerciseName?> onPick,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => onPick(await pickExerciseName(context)),
            child: const Text('Abrir seletor'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir seletor'));
  await tester.pumpAndSettle();
}

void main() {
  test('catalog families cover each existing exercise exactly once', () {
    final names = <String>{};
    var count = 0;
    for (final group in exerciseCatalogGroups) {
      final entries = [
        for (final family in group.families) ...family.entries,
        ...group.unclassified,
      ];
      expect(entries, hasLength(group.count), reason: group.focus);
      for (final exercise in entries) {
        expect(exercise.focus, group.focus);
        expect(names.add('${exercise.focus}:${exercise.name}'), isTrue);
        expect(searchExerciseCatalog(exercise.name), contains(exercise));
        count++;
      }
    }
    expect(count, greaterThan(150));
  });

  test(
    'Supra and crunch aliases include named forms but not ambiguous equipment',
    () {
      final abdomen = exerciseCatalogGroups.singleWhere(
        (g) => g.focus == 'Abdômen',
      );
      expect(abdomen.families.map((f) => f.label), [
        'Supra',
        'Infra',
        'Oblíquo',
      ]);
      final expected = [
        'Abdominal tradicional',
        'Abdominal com os pés elevados',
        'Abdominal na bola suíça',
        'Abdominal na polia alta',
        'Abdominal com anilha',
        'Abdominal declinado',
      ];
      for (final query in ['supra', 'crunch', 'abdômen supra']) {
        expect(
          searchExerciseCatalog(query).map((e) => e.name),
          unorderedEquals(expected),
        );
      }
      expect(searchExerciseCatalog('abdomen'), hasLength(abdomen.count));
      expect(
        abdomen.unclassified.map((e) => e.name),
        containsAll(['Abdominal na máquina', 'Abdominal na polia']),
      );
      expect(searchExerciseCatalog('bola suica').single, (
        name: 'Abdominal na bola suíça',
        focus: 'Abdômen',
        durationSeconds: 0,
      ));
      expect(searchExerciseCatalog('agachamento isometrico na parede').single, (
        name: 'Agachamento isométrico na parede',
        focus: 'Quadríceps',
        durationSeconds: 30,
      ));
      expect(suggestedTimedSets('Agachamento isométrico na parede'), 3);
    },
  );

  test(
    'requested named variants keep their catalogue families and aliases do not duplicate rows',
    () {
      expect(searchExerciseCatalog('banco extensor').single, (
        name: 'Cadeira extensora',
        focus: 'Quadríceps',
        durationSeconds: 0,
      ));
      final squat = exerciseCatalogGroups
          .singleWhere((group) => group.focus == 'Coxas · glúteos')
          .families
          .singleWhere((family) => family.id == 'squat');
      expect(
        squat.entries.map((exercise) => exercise.name),
        containsAll(['Agachamento com halter', 'Agachamento goblet']),
      );
      final bench = exerciseCatalogGroups
          .singleWhere((group) => group.focus == 'Peito · tríceps')
          .families
          .singleWhere((family) => family.id == 'bench-press');
      expect(
        bench.entries.map((exercise) => exercise.name),
        containsAll(['Supino articulado', 'Supino na máquina']),
      );
      expect(
        searchExerciseCatalog('supino articulado').single.durationSeconds,
        0,
      );
    },
  );

  testWidgets(
    'defaults to collapsed groups and lets users pick a supra variation',
    (tester) async {
      ExerciseName? chosen;
      await _open(tester, (value) => chosen = value);
      const listKey = PageStorageKey('exercise-picker-groups');
      final scroll = find.descendant(
        of: find.byKey(listKey),
        matching: find.byType(Scrollable),
      );
      final first = find.text('Coxas · glúteos');
      expect(first, findsOneWidget);
      expect(find.text('Agachamentos'), findsNothing);
      expect(find.text('Agachamento livre'), findsNothing);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('Agachamentos'), findsOneWidget);
      expect(find.text('Agachamento livre'), findsNothing);
      await tester.tap(first);
      await tester.pumpAndSettle();
      final abdomen = find.text('Abdômen');
      await tester.scrollUntilVisible(abdomen, 200, scrollable: scroll);
      await tester.pumpAndSettle();
      await tester.tap(abdomen.hitTestable());
      await tester.pumpAndSettle();
      final supra = find.text('Supra');
      await tester.scrollUntilVisible(supra, 80, scrollable: scroll);
      await tester.pumpAndSettle();
      expect(find.text('Abdominal tradicional'), findsNothing);
      await tester.tap(supra.hitTestable());
      await tester.pumpAndSettle();
      final variation = find.text('Abdominal na bola suíça');
      await tester.scrollUntilVisible(variation, 100, scrollable: scroll);
      await tester.pumpAndSettle();
      await tester.tap(variation.hitTestable());
      await tester.pumpAndSettle();
      expect(chosen, (
        name: 'Abdominal na bola suíça',
        focus: 'Abdômen',
        durationSeconds: 0,
      ));
    },
  );

  for (final (width, scale) in [(320.0, 1.45), (760.0, 1.0)]) {
    testWidgets('flat direct search and custom result at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 560));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(() async {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.binding.setSurfaceSize(null);
      });
      ExerciseName? chosen;
      await _open(tester, (value) => chosen = value);
      await tester.enterText(
        find.byType(TextField),
        '  agachamento isometrico na parede  ',
      );
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsNothing);
      final named = find.text('Agachamento isométrico na parede');
      expect(named.hitTestable(), findsOneWidget);
      await tester.tap(named);
      await tester.pumpAndSettle();
      expect(chosen, (
        name: 'Agachamento isométrico na parede',
        focus: 'Quadríceps',
        durationSeconds: 30,
      ));
      await tester.tap(find.text('Abrir seletor'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        '   Meu exercício diferente  ',
      );
      await tester.pumpAndSettle();
      expect(find.text('Nenhum exercício encontrado.'), findsOneWidget);
      await tester.tap(find.text('Escrever nome personalizado').hitTestable());
      await tester.pumpAndSettle();
      expect(chosen, (
        name: 'Meu exercício diferente',
        focus: '',
        durationSeconds: 0,
      ));
      expect(tester.takeException(), isNull);
    });
  }
}
