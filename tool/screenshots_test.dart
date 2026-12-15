import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/workout_rating.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.pumpAndSettle();
  final render =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await render.toImage(pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG indisponível');
      final target = File('build/screenshots/$name.png');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    for (final family in ['Nunito', 'Quicksand']) {
      final loader = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$family.ttf'));
      await loader.load();
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('capturas renderizadas: ${brightness.name}', (tester) async {
      final mode = brightness == Brightness.dark ? 'escuro' : 'claro';
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final now = DateTime.now();
      final workout = starterWorkouts().first;
      final data = TrainingData(
        workouts: [workout],
        history: [
          for (var i = 0; i < 4; i++)
            WorkoutRecord(
              id: 'demo-$i',
              name: workout.name,
              workoutId: workout.id,
              date: now.subtract(Duration(days: i * 2 + 1)),
              minutes: 42 - i * 3,
              muscleGroups: const ['coxas', 'glúteos'],
              performedExercises: const ['Agachamento sumô'],
              completedWorkout: true,
              rating: WorkoutRating.stretch,
            ),
        ],
        paymentDue: now.add(const Duration(days: 5)),
        monthlyAmount: 89.90,
      );
      // This opt-in Flutter widget test lives outside the default suite.
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'miau_treino_data_v1': data.encode(),
        'miau_treino_user_name_v1': 'Miau',
        'miau_treino_name_prompted_v1': true,
        'miau_treino_gender': 'undefined',
        'miau_notifications_offered': true,
        'miau_automatic_updates_enabled': false,
      });
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: boundary, child: const MiauTreinoApp()),
      );
      await capture(tester, boundary, '$mode-hoje');
      await tester.ensureVisible(find.text('Conquistas'));
      await tester.tap(find.text('Conquistas'));
      await capture(tester, boundary, '$mode-conquistas');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Treinos').last);
      await capture(tester, boundary, '$mode-treinos');
      await tester.tap(find.text('Histórico').last);
      await capture(tester, boundary, '$mode-historico');
      await tester.tap(find.text('Ver relatórios'));
      await capture(tester, boundary, '$mode-relatorios');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajustes').last);
      await capture(tester, boundary, '$mode-ajustes');
      await tester.ensureVisible(find.text('Conta Miau e backup'));
      await tester.tap(find.text('Conta Miau e backup'));
      await capture(tester, boundary, '$mode-conta');
      await tester.tap(find.text('Hoje').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Começar treino'));
      await tester.tap(find.text('Começar treino'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agachamento sumô'));
      await capture(tester, boundary, '$mode-serie');
      final complete = find.text('Concluir série');
      await tester.ensureVisible(complete);
      await tester.pumpAndSettle();
      await tester.tap(complete);
      await capture(tester, boundary, '$mode-descanso');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
