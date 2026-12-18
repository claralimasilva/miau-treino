import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/workout_media.dart';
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
  for (final (size, textScale) in [
    (const Size(320, 480), 1.5),
    (const Size(360, 640), 1.0),
  ]) {
    testWidgets(
      'player, treino e descanso sem rolagem em ${size.width.toInt()}×${size.height.toInt()}',
      (tester) async {
        final bridge = _RouteBridge();
        await _open(
          tester,
          bridge,
          enabled: true,
          size: size,
          textScale: textScale,
        );
        await tester.ensureVisible(find.text('Começar treino'));
        await tester.pump();
        await tester.tap(find.text('Começar treino').hitTestable());
        await tester.pumpAndSettle();
        expect(bridge.listens, 0);
        await tester.tap(find.text('Isometria na parede'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(bridge.listens, 1);
        final mediaLayout = find.byKey(const ValueKey('session-media-layout'));
        expect(mediaLayout, findsNothing);
        expect(find.byType(ListView), findsOneWidget);
        expect(find.text('Concluir série').hitTestable(), findsOneWidget);

        bridge.song();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(mediaLayout, findsOneWidget);
        expect(
          find.descendant(of: mediaLayout, matching: find.byType(Scrollable)),
          findsNothing,
        );
        expect(find.byTooltip('Pausar música').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Próximo exercício'), findsOneWidget);
        expect(find.byTooltip('Exercício anterior'), findsOneWidget);
        expect(find.text('Concluir série').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byTooltip('Ficha'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Voltar ao treino'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(bridge.cancels, 0);

        await tester.tap(find.byTooltip('Iniciar cronômetro'));
        await tester.pump();
        await tester.tap(find.text('Concluir série'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('Descanso ·'), findsOneWidget);
        expect(find.text('Pular descanso').hitTestable(), findsOneWidget);

        bridge.song(playing: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(mediaLayout, findsNothing);
        expect(find.byType(ListView), findsOneWidget);
        expect(find.text('Descanso'), findsOneWidget);
        expect(find.text('Pular descanso').hitTestable(), findsOneWidget);
        expect(bridge.cancels, 0);

        bridge.song();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(mediaLayout, findsOneWidget);
        expect(find.text('Pular descanso').hitTestable(), findsOneWidget);
        expect(bridge.commands, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(bridge.cancels, 1);
      },
    );
  }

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
