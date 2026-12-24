import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image/image.dart' as img;
import 'package:miau_treino/achievements_screen.dart';
import 'package:miau_treino/cloud_auto.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/share_workout_card.dart';
import 'package:miau_treino/training_theme.dart';
import 'package:miau_treino/workout_rating.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'PNG de treino tem quatro cantos transparentes em ${brightness.name}',
      (tester) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: trainingTheme(brightness, palette: TrainingPalette.lavender),
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: key,
                  child: const ShareWorkoutCard(
                    workoutName: 'Treino A',
                    muscleGroups: ['Pernas'],
                    durationMinutes: 25,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(key),
          );
          final image = await boundary.toImage(pixelRatio: 3);
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            final png = img.decodePng(
              bytes.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            )!;
            for (final x in [1, png.width - 2]) {
              for (final y in [1, png.height - 2]) {
                expect(png.getPixel(x, y).a, 0);
              }
              expect(png.getPixel(x, png.height ~/ 2).a, 255);
            }
            for (final y in [1, png.height - 2]) {
              expect(png.getPixel(png.width ~/ 2, y).a, 255);
            }
          } finally {
            image.dispose();
          }
        });
      },
    );
  }

  testWidgets('erro de visitante fica visível dentro do resumo do treino', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    trainingCloudClient.session = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWorkoutShareDialog(
                context,
                WorkoutRecord(
                  id: 'sessao',
                  workoutId: 'treino',
                  name: 'Treino A',
                  date: DateTime(2026, 12, 23),
                  minutes: 25,
                ),
                GenderPreference.undefined,
              ),
              child: const Text('Abrir card'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir card'));
    await tester.pumpAndSettle();
    final publish = find.ancestor(
      of: find.text('Compartilhar no GymCats'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    expect(tester.widget<OutlinedButton>(publish).onPressed, isNotNull);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    final warning = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(
        'Entre na Conta Miau pelo GymCats antes de publicar.',
      ),
    );
    expect(
      warning,
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .join(' | '),
    );
    expect(
      tester
          .getRect(find.byType(AlertDialog))
          .contains(tester.getCenter(warning)),
      isTrue,
    );
    expect(find.byType(ShareWorkoutCard), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Story de conquista tem proporção 9:16 e cantos opacos', (
    tester,
  ) async {
    const award = Achievement(
      'first',
      'Primeiras patinhas',
      'Salve o primeiro treino.',
      1,
      1,
      Icons.pets,
      completedDescription: 'O primeiro treino foi salvo!',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showUnlockedAchievements(context, [award]),
              child: const Text('Ver conquista'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ver conquista'));
    await tester.pumpAndSettle();
    expect(find.text(award.earnedDescription), findsOneWidget);
    await tester.tap(find.text('Formato Story (9:16)'));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(AchievementShareCard),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    expect(boundary.size, const Size(270, 480));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      for (final offset in [
        0,
        image.width - 1,
        (image.height - 1) * image.width,
        image.width * image.height - 1,
      ]) {
        expect(bytes.getUint8(offset * 4 + 3), 255);
      }
      image.dispose();
    });
  });

  testWidgets('cancelar conquista durante preparo não abre compartilhamento', (
    tester,
  ) async {
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    var shareCalls = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shareCalls++;
      return 'dismissed';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    const award = Achievement(
      'first',
      'Primeiras patinhas',
      'Salve o primeiro treino.',
      1,
      1,
      Icons.pets,
    );
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showUnlockedAchievements(context, [award]),
              child: const Text('Ver conquista'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ver conquista'));
    await tester.pumpAndSettle();
    final dialogContext = tester.element(find.byType(AchievementShareCard));
    await tester.tap(find.text('Compartilhar'));
    navigatorKey.currentState!.pop();
    expect(dialogContext.mounted, isTrue);
    expect(ModalRoute.of(dialogContext)?.isCurrent, isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Card pronto'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(shareCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compartilhamento do histórico alterna duração sem alterar a data',
    (tester) async {
      final record = WorkoutRecord(
        name: 'Treino antigo',
        date: DateTime(2026, 11, 2),
        minutes: 37,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWorkoutShareDialog(
                  context,
                  record,
                  GenderPreference.undefined,
                ),
                child: const Text('Abrir card'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir card'));
      await tester.pumpAndSettle();
      expect(find.text('02/11/2026'), findsOneWidget);
      expect(find.text('37 min'), findsOneWidget);
      await tester.tap(find.text('Mostrar duração'));
      await tester.pumpAndSettle();
      expect(find.text('37 min'), findsNothing);
      expect(find.text('02/11/2026'), findsOneWidget);
      expect(record.minutes, 37);
      await tester.tap(find.text('Mostrar duração'));
      await tester.pumpAndSettle();
      expect(find.text('37 min'), findsOneWidget);
    },
  );

  testWidgets('data original permanece quando a duração é ocultada', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShareWorkoutCard(
            workoutName: 'Treino A',
            muscleGroups: const ['Glúteos'],
            durationMinutes: 45,
            workoutDate: DateTime(2026, 12, 1),
            showDuration: false,
          ),
        ),
      ),
    );
    expect(find.text('01/12/2026'), findsOneWidget);
    expect(find.text('45 min'), findsNothing);
    expect(find.byIcon(Icons.timer_rounded), findsNothing);
  });

  testWidgets('card compacto mantém os espaços marcados proporcionais', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: ShareWorkoutCard(
              workoutName: 'Treino C',
              muscleGroups: ['Panturrilhas'],
              durationMinutes: 1,
              rating: WorkoutRating.stretch,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final header = tester.getRect(find.byIcon(Icons.pets_rounded));
    final heading = tester.getRect(find.text('TREINO CONCLUÍDO'));
    final ratingRow = find.ancestor(
      of: find.byType(Image),
      matching: find.byType(Row),
    );
    final timerBox = find.ancestor(
      of: find.byIcon(Icons.timer_rounded),
      matching: find.byType(Container),
    );
    final rating = tester.getRect(ratingRow.first);
    final timer = tester.getRect(timerBox.first);
    expect(heading.top - header.bottom, lessThan(32));
    expect(timer.top - rating.bottom, closeTo(16, 0.1));
    expect(tester.getSize(find.byType(ShareWorkoutCard)).height, lessThan(480));
    expect(tester.takeException(), isNull);
  });

  testWidgets('card de treino cabe no resumo em tela estreita e fonte grande', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AlertDialog(
            title: Text('Treino concluído!'),
            content: SingleChildScrollView(
              child: ShareWorkoutCard(
                workoutName: 'Treino completo de coxas e glúteos',
                muscleGroups: [
                  'Posteriores de coxa',
                  'Glúteos',
                  'Abdômen',
                  'Panturrilhas',
                  'Ombros',
                ],
                durationMinutes: 120,
                rating: WorkoutRating.stretch,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('120 min'), findsOneWidget);
    expect(find.text('Panturrilhas'), findsOneWidget);
    expect(find.text('Ombros'), findsOneWidget);
    expect(find.text(WorkoutRating.stretch.phrase), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
