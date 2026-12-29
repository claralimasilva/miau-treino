import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/workout_rating.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/backup_pwa_host_stub.dart'
    if (dart.library.js_interop) 'support/backup_pwa_host_web.dart';

void main() {
  setUp(() => addTearDown(installBackupPwaHost()));

  setUpAll(() => initializeDateFormatting('pt_BR'));

  testWidgets('exclui uma ficha sem apagar os treinos do histórico', (
    tester,
  ) async {
    final data = _sampleData();
    await _pumpApp(tester, data);

    await tester.tap(find.text('Treinos').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir treino'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir ficha?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Excluir'));
    await tester.pumpAndSettle();

    expect(find.text('Treino A'), findsNothing);
    expect(find.text('Treino B'), findsOneWidget);
    final saved = await _savedData();
    expect(saved.workouts.map((item) => item.id), ['B']);
    expect(saved.history, hasLength(2));
    expect(
      (await SharedPreferences.getInstance()).getString(
        'miau_treino_user_name_v1',
      ),
      'Clara',
    );
  });

  testWidgets('deleting the last ficha leaves the app ready for a new one', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpApp(tester, _lastSetData());

    await tester.tap(find.text('Treinos').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir treino'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Excluir'));
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma ficha ainda'), findsOneWidget);
    expect(find.text('Criar treino'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MiauTreinoApp());
    await tester.pumpAndSettle();
    expect(find.text('Sua próxima ficha começa aqui'), findsOneWidget);

    await tester.tap(find.text('Treinos').last);
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma ficha ainda'), findsOneWidget);
    expect(find.text('Criar treino'), findsOneWidget);
  });

  testWidgets('exclui somente o registro escolhido do histórico', (
    tester,
  ) async {
    await _pumpApp(tester, _sampleData());

    await tester.tap(find.text('Histórico').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Excluir registro').first);
    await tester.pumpAndSettle();
    expect(find.text('Excluir registro?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Excluir'));
    await tester.pumpAndSettle();

    expect(find.text('Treino A'), findsNothing);
    expect(find.text('Treino B'), findsOneWidget);
    final saved = await _savedData();
    expect(saved.workouts, hasLength(2));
    expect(saved.history, hasLength(1));
    expect(saved.history.single.name, 'Treino B');
  });

  testWidgets('avalia um registro no histórico sem gerar cartão', (
    tester,
  ) async {
    await _pumpApp(tester, _sampleData());
    await tester.tap(find.text('Histórico').last);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Avaliar treino'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Avaliar treino').first);
    await tester.pumpAndSettle();
    expect(find.text('Como você se sentiu no treino?'), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('Cansada')).dx,
      lessThan(tester.getCenter(find.byTooltip('Neutra')).dx),
    );
    expect(
      tester.getCenter(find.byTooltip('Neutra')).dx,
      lessThan(tester.getCenter(find.byTooltip('Feliz')).dx),
    );
    await tester.tap(find.byTooltip('Cansada'));
    await tester.pumpAndSettle();
    final saved = await _savedData();
    expect(saved.history, hasLength(2));
    expect(saved.history.first.rating, WorkoutRating.laser);
    expect(saved.history.last.rating, isNull);
    expect(find.text(WorkoutRating.laser.phrase), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/images/gatos/pose-2.webp',
      ),
      findsOneWidget,
    );
    expect(find.text('Treino concluído! 🎉'), findsNothing);
    expect(find.byTooltip('Compartilhar treino'), findsNWidgets(2));
    expect(find.byTooltip('Alterar avaliação'), findsOneWidget);
    final edit = find.byTooltip('Alterar avaliação');
    final share = find.byTooltip('Compartilhar treino').first;
    final delete = find.byTooltip('Excluir registro').first;
    expect(tester.getCenter(edit).dy, tester.getCenter(share).dy);
    expect(tester.getCenter(share).dy, tester.getCenter(delete).dy);
    expect(tester.getCenter(share).dx - tester.getCenter(edit).dx, 56);
    expect(tester.getCenter(delete).dx - tester.getCenter(share).dx, 56);
    expect(tester.getSize(edit).width, greaterThanOrEqualTo(48));
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Feliz'));
    await tester.pumpAndSettle();
    expect((await _savedData()).history.first.rating, WorkoutRating.sofa);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(find.text('Compartilhar card'), findsOneWidget);
    await tester.tap(find.text('Feito'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('histórico estreito com fonte grande mantém ações acessíveis', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await _pumpApp(
      tester,
      TrainingData(
        workouts: _sampleData().workouts,
        history: [
          WorkoutRecord(
            name: 'Treino com um nome bem longo',
            date: DateTime(2026, 12, 1, 10),
            minutes: 123,
            rating: WorkoutRating.sofa,
          ),
        ],
      ),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, 'Histórico'));
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    final edit = find.byTooltip('Alterar avaliação');
    final share = find.byTooltip('Compartilhar treino');
    final delete = find.byTooltip('Excluir registro');
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    expect(tester.getCenter(edit).dy, tester.getCenter(share).dy);
    expect(tester.getCenter(share).dy, tester.getCenter(delete).dy);
    expect(tester.getCenter(share).dx - tester.getCenter(edit).dx, 56);
    expect(tester.getCenter(delete).dx - tester.getCenter(share).dx, 56);
    expect(
      tester.getCenter(delete).dy,
      greaterThan(tester.getCenter(find.text('123 min')).dy),
    );
    expect(tester.getSize(edit).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Excluir registro?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect((await _savedData()).history.single.rating, WorkoutRating.sofa);
  });

  testWidgets('a última série não recria descanso ao voltar ao app', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpApp(tester, _lastSetData());

    await withClock(tester.binding.clock, () async {
      await tester.tap(find.text('Começar treino'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Agachamento'));
      await tester.pump();
    });
    await tester.tap(find.text('Iniciar exercício'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final finish = find.text('Concluir treino');
    await tester.scrollUntilVisible(finish, 100);
    await tester.pump();
    await tester.tap(finish);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Confirmar conclusão'));
    await tester.pump();

    expect(find.text('Pular descanso'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 4));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salvar no histórico'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pular avaliação'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);
    await _expectOneRecord();
  });
}

Future<void> _pumpApp(WidgetTester tester, TrainingData data) async {
  SharedPreferences.setMockInitialValues({
    'miau_treino_data_v1': data.encode(),
    'miau_treino_name_prompted_v1': true,
    'miau_treino_user_name_v1': 'Clara',
  });
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
}

TrainingData _sampleData() => TrainingData(
  workouts: const [
    Workout(
      id: 'A',
      name: 'Treino A',
      exercises: [Exercise(id: 'A1', name: 'Agachamento', focus: 'Pernas')],
    ),
    Workout(
      id: 'B',
      name: 'Treino B',
      exercises: [Exercise(id: 'B1', name: 'Supino', focus: 'Peito')],
    ),
  ],
  history: [
    WorkoutRecord(
      name: 'Treino A',
      date: DateTime(2026, 12, 1, 10),
      minutes: 30,
    ),
    WorkoutRecord(
      name: 'Treino B',
      date: DateTime(2026, 12, 2, 11),
      minutes: 25,
    ),
  ],
);

TrainingData _lastSetData() => const TrainingData(
  workouts: [
    Workout(
      id: 'test',
      name: 'Treino teste',
      exercises: [
        Exercise(
          id: 'exercise',
          name: 'Agachamento',
          focus: 'Pernas',
          sets: 1,
          restSeconds: 3,
        ),
      ],
    ),
  ],
  history: [],
);

Future<TrainingData> _savedData() async {
  final preferences = await SharedPreferences.getInstance();
  return TrainingData.decode(preferences.getString('miau_treino_data_v1')!);
}

Future<void> _expectOneRecord() async {
  expect((await _savedData()).history, hasLength(1));
}
