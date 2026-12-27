import 'dart:async';

import 'package:clock/clock.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/exercise_illustration.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/workout_media.dart';
import 'package:miau_treino/workout_screen_awake.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RouteBridge implements WorkoutMediaBridge {
  _RouteBridge() {
    events = StreamController<Object?>.broadcast(
      onListen: () => listens++,
      onCancel: () => cancels++,
    );
  }

  late final StreamController<Object?> events;
  bool permitted = true;
  int listens = 0, cancels = 0, opened = 0;
  final commands = <String>[];
  @override
  bool get supported => true;
  @override
  Future<bool> hasAccess() async => permitted;
  @override
  Future<bool> openAccessSettings() async {
    opened++;
    return true;
  }

  @override
  Stream<Object?> get states => events.stream;
  @override
  Future<bool> command(String id, String action, {int? positionMs}) async {
    commands.add(action);
    return true;
  }

  @override
  Future<bool> selectSession(String id) async => true;

  void song({bool playing = true}) => events.add({
    'id': 'current',
    'playing': playing,
    'title': 'Faixa de teste com nome longo',
    'artist': 'Artista',
    'appLabel': 'Spotify',
    'durationMs': 120000,
    'positionMs': 30000,
    'actions': ['previous', 'pause', 'next', 'seek'],
    'sessions': [
      {'id': 'current', 'appLabel': 'Spotify', 'playing': playing},
      {'id': 'other', 'appLabel': 'YouTube Music', 'playing': false},
    ],
  });
}

const _data = TrainingData(
  workouts: [
    Workout(
      id: 'w',
      name: 'Ficha de teste',
      exercises: [
        Exercise(
          id: 'a',
          name: 'Isometria na parede',
          focus: 'Coxas',
          durationSeconds: 20,
          timedSets: 3,
          restSeconds: 60,
        ),
        Exercise(id: 'b', name: 'Exercício seguinte', focus: 'Braços', sets: 3),
      ],
    ),
  ],
  history: [],
);

Future<void> _open(
  WidgetTester tester,
  _RouteBridge bridge, {
  required bool enabled,
  required Size size,
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({
    'miau_treino_data_v1': _data.encode(),
    'miau_treino_name_prompted_v1': true,
    workoutMediaPreferenceKey: enabled,
  });
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.binding.setSurfaceSize(size);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() async {
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.binding.setSurfaceSize(null);
    workoutMediaControllerOverride = null;
    await bridge.events.close();
  });
  workoutMediaControllerOverride = () => WorkoutMediaController(bridge: bridge);
  await initializeDateFormatting('pt_BR');
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['Quicksand', 'Nunito']) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$family.ttf'))).load();
    }
  });
  for (final (size, textScale) in [
    (const Size(320, 480), 1.5),
    (const Size(360, 640), 1.0),
    (const Size(412, 915), 1.0),
  ]) {
    testWidgets(
      'same exercise card, header and footer with music at ${size.width.toInt()}×${size.height.toInt()}',
      (tester) async {
        final bridge = _RouteBridge();
        await _open(
          tester,
          bridge,
          enabled: true,
          size: size,
          textScale: textScale,
        );
        Future<void> settleFrame() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }

        Future<void> tapOnCard(String label) async {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await settleFrame();
          await tester.tap(target.hitTestable());
          await settleFrame();
        }

        await tester.ensureVisible(find.text('Começar treino'));
        await tester.pump();
        await tester.tap(find.text('Começar treino').hitTestable());
        await tester.pumpAndSettle();
        expect(bridge.listens, 0);
        await tester.tap(find.text('Isometria na parede'));
        await settleFrame();
        expect(bridge.listens, 1);
        final player = find.byKey(const ValueKey('session-media-layout'));
        final card = find.byKey(const ValueKey('session-exercise-card'));
        final body = find.byKey(const ValueKey('session-exercise-content'));
        final appBar = find.byType(AppBar);
        final footer = find.text('Iniciar exercício');
        final initialFooterPosition = tester.getCenter(footer);
        final initialHeaderPosition = tester.getCenter(appBar);
        final exerciseCardElement = tester.element(card);
        final sessionBodyElement = tester.element(body);
        final marker = find.bySemanticsLabel('Série 1 aguardando início');
        final series = find.text('Série 1 de 3');
        final illustration = find.descendant(
          of: card,
          matching: find.byType(ExerciseIllustration),
        );
        final separator = find.descendant(
          of: card,
          matching: find.byIcon(Icons.fitness_center_rounded),
        );
        expect(player, findsNothing);
        expect(footer.hitTestable(), findsOneWidget);

        bridge.song();
        await settleFrame();
        expect(player, findsOneWidget);
        expect(tester.element(card), same(exerciseCardElement));
        expect(tester.element(body), same(sessionBodyElement));
        expect(tester.getCenter(footer), initialFooterPosition);
        expect(tester.getCenter(appBar), initialHeaderPosition);
        expect(find.byTooltip('Pausar música').hitTestable(), findsOneWidget);
        expect(
          find.byTooltip('Detalhes do treino').hitTestable(),
          findsOneWidget,
        );
        expect(find.byTooltip('Próximo exercício'), findsOneWidget);
        expect(find.byTooltip('Exercício anterior'), findsOneWidget);
        expect(footer.hitTestable(), findsOneWidget);
        expect(find.text('Isometria na parede'), findsOneWidget);
        expect(find.text('00:20'), findsOneWidget);
        expect(marker, findsOneWidget);
        expect(series, findsOneWidget);
        expect(illustration, findsOneWidget);
        expect(separator, findsOneWidget);
        final central = find.descendant(
          of: body,
          matching: find.byType(Scrollable),
        );
        if (size.height >= 640) {
          expect(
            tester.state<ScrollableState>(central).position.maxScrollExtent,
            0,
          );
        }
        expect(tester.takeException(), isNull);

        await tapOnCard('Ficha');
        expect(
          find.byKey(const ValueKey('session-exercise-sheet')),
          findsOneWidget,
        );
        expect(find.byType(AlertDialog), findsNothing);
        expect(footer.hitTestable(), findsOneWidget);
        await tapOnCard('Fechar ficha');
        // Real measurements now belong to a series, not the planned ficha.
        await tapOnCard('Dados da série');
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Dados da série 1'), findsOneWidget);
        expect(find.text('Tempo realizado (s)'), findsOneWidget);
        expect(find.text('Velocidade real (km/h)'), findsOneWidget);
        await tapOnCard('Cancelar');
        expect(find.byType(AlertDialog), findsNothing);
        expect(player, findsOneWidget);
        expect(tester.element(card), same(exerciseCardElement));
        expect(tester.getCenter(footer), initialFooterPosition);
        expect(tester.getCenter(appBar), initialHeaderPosition);
        expect(footer.hitTestable(), findsOneWidget);
        expect(bridge.cancels, 0);

        await tester.tap(footer);
        await tester.pump(const Duration(milliseconds: 350));
        await settleFrame();
        await tester.tap(find.text('Concluir série'));
        await settleFrame();
        expect(find.text('Descanso'), findsOneWidget);
        expect(find.text('Próxima: série 2'), findsOneWidget);
        expect(find.text('Pular descanso').hitTestable(), findsOneWidget);
        expect(illustration, findsOneWidget);

        bridge.song(playing: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await settleFrame();
        expect(player, findsNothing);
        expect(tester.element(card), same(exerciseCardElement));
        expect(find.text('Descanso'), findsOneWidget);
        expect(find.text('Pular descanso').hitTestable(), findsOneWidget);
        expect(bridge.cancels, 0);

        bridge.song();
        await settleFrame();
        expect(player, findsOneWidget);
        expect(find.text('Pular descanso').hitTestable(), findsOneWidget);
        await tester.tap(find.byTooltip('Próximo exercício'));
        await settleFrame();
        expect(find.text('Exercício seguinte'), findsOneWidget);
        final strength = find.byKey(const ValueKey('session-strength-values'));
        expect(strength, findsOneWidget);
        expect(
          find.descendant(of: strength, matching: find.text('0 kg · 12 rep.')),
          findsOneWidget,
        );
        expect(find.text('0 kg · 12 rep.'), findsOneWidget);
        expect(find.text('Dados da série'), findsNothing);
        expect(find.text('Série 1 de 3'), findsOneWidget);
        expect(illustration, findsOneWidget);
        expect(separator, findsOneWidget);
        await tester.ensureVisible(strength);
        await settleFrame();
        expect(strength.hitTestable(), findsOneWidget);
        await tester.tap(strength.hitTestable());
        await settleFrame();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Dados da série 1'), findsOneWidget);
        expect(find.text('Repetições realizadas'), findsOneWidget);
        expect(find.text('Carga real (kg)'), findsOneWidget);
        await tapOnCard('Cancelar');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Iniciar exercício').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Pausar música').hitTestable(), findsOneWidget);
        expect(bridge.commands, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(bridge.cancels, 1);
      },
    );
  }

  testWidgets('active workout keeps screen awake and isolates elapsed ticks', (
    tester,
  ) async {
    final changes = <bool>[];
    workoutScreenAwakeOverride = changes.add;
    addTearDown(() => workoutScreenAwakeOverride = null);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final bridge = _RouteBridge();
    await withClock(tester.binding.clock, () async {
      await _open(tester, bridge, enabled: false, size: const Size(400, 760));
      expect(changes, isEmpty);
      await tester.tap(find.text('Começar treino').hitTestable());
      await tester.pumpAndSettle();
      expect(changes, [true]);
      await tester.tap(find.text('Isometria na parede'));
      await tester.pumpAndSettle();
      expect(changes, [true]);

      final elapsed = find.byKey(const ValueKey('session-elapsed-clock'));
      final card = find.byKey(const ValueKey('session-exercise-card'));
      int seconds() => tester
          .widget<ValueListenableBuilder<int>>(elapsed)
          .valueListenable
          .value;
      final before = seconds();
      final originalCard = tester.widget(card);
      await tester.pump(const Duration(seconds: 2));
      expect(seconds(), greaterThanOrEqualTo(before + 2));
      expect(tester.widget(card), same(originalCard));
      expect(changes, [true]);

      await tester.tap(find.text('Iniciar exercício'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 21));
      expect(find.text('Tempo concluído'), findsOneWidget);
      await tester.tap(find.text('Concluir série').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Descanso'), findsOneWidget);
      expect(changes, [true]);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(changes, [true, false]);
      await tester.pump(const Duration(seconds: 61));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(changes, [true, false, true]);
      expect(find.text('Descanso'), findsNothing);
      expect(find.text('Concluir série'), findsOneWidget);

      await tester.tap(find.byTooltip('Finalizar treino'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(changes.last, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(changes.last, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    'only Settings enables media without opening permission automatically',
    (tester) async {
      final bridge = _RouteBridge()..permitted = false;
      await _open(tester, bridge, enabled: false, size: const Size(400, 760));
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();
      final heading = find.text('Minirreprodutor');
      final settingsList = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(heading, 240, scrollable: settingsList);
      await tester.tap(heading.hitTestable());
      await tester.pumpAndSettle();
      final toggle = find.text('Mostrar minirreprodutor');
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      final tile = find.ancestor(
        of: toggle,
        matching: find.byType(SwitchListTile),
      );
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      final guide = find.text('Guia de acesso do Android');
      await tester.ensureVisible(guide);
      await tester.tap(guide);
      await tester.pumpAndSettle();
      expect(find.text('Guia do minirreprodutor'), findsOneWidget);
      expect(bridge.opened, 0);
      await tester.tap(find.text('Fechar guia'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      expect(bridge.opened, 0);
      expect(bridge.listens, 0);
      final permission = find.text('Abrir acesso às notificações do Android');
      await tester.ensureVisible(permission);
      await tester.tap(permission);
      await tester.pump();
      expect(bridge.opened, 1);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          workoutMediaPreferenceKey,
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
