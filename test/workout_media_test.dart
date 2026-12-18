import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/workout_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Bridge implements WorkoutMediaBridge {
  _Bridge() {
    events = StreamController<Object?>.broadcast(
      onListen: () => listens++,
      onCancel: () => cancels++,
    );
  }

  late final StreamController<Object?> events;
  bool granted = true;
  int listens = 0, cancels = 0, settingsOpened = 0;
  final commands = <(String, String, int?)>[];
  final selections = <String>[];
  Future<bool> Function()? commandResponse;

  @override
  bool get supported => true;
  @override
  Future<bool> hasAccess() async => granted;
  @override
  Future<bool> openAccessSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Stream<Object?> get states => events.stream;
  @override
  Future<bool> command(String id, String action, {int? positionMs}) async {
    commands.add((id, action, positionMs));
    return await commandResponse?.call() ?? true;
  }

  @override
  Future<bool> selectSession(String id) async {
    selections.add(id);
    return true;
  }
}

Map<String, Object?> _song({
  bool playing = true,
  String? playback,
  String id = 'a',
  List<String> actions = const ['pause', 'next', 'seek'],
}) => {
  'id': id,
  if (playback != null) 'playback': playback,
  'playing': playing,
  'title': 'Uma canção longa para testar o recorte da linha',
  'artist': 'Artista',
  'appLabel': 'Spotify',
  'positionMs': 30000,
  'durationMs': 120000,
  'actions': actions,
  'sessions': [
    {'id': 'a', 'appLabel': 'Spotify', 'title': 'Atual', 'playing': playing},
    {'id': 'b', 'appLabel': 'YouTube Music', 'title': 'Outra faixa'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('non-Android native bridge does not call channels', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const bridge = AndroidWorkoutMediaBridge();
    expect(bridge.supported, isFalse);
    expect(await bridge.hasAccess(), isFalse);
    expect(await bridge.openAccessSettings(), isFalse);
    expect(await bridge.states.isEmpty, isTrue);
    expect(await bridge.command('x', 'play'), isFalse);
  });

  testWidgets('Settings opt-in, hidden observation, app pause and exit', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final bridge = _Bridge();
    final media = WorkoutMediaController(bridge: bridge, preferences: prefs);
    addTearDown(bridge.events.close);
    addTearDown(media.dispose);
    await media.initialize();
    expect(media.enabled, isFalse);
    media.setRouteActive(true);
    await tester.pump();
    expect(bridge.listens, 0);
    await media.setEnabled(true);
    expect(prefs.getBool(workoutMediaPreferenceKey), isTrue);
    expect(bridge.listens, 1);
    expect(media.visible, isFalse);
    bridge.events.add(_song());
    await tester.pump();
    expect(media.visible, isTrue);
    bridge.events.add(_song(playing: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(media.visible, isFalse);
    expect(bridge.cancels, 0);
    bridge.events.add(_song());
    await tester.pump();
    expect(media.visible, isTrue);
    expect(bridge.commands, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(bridge.cancels, 1);
    expect(media.state, isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(bridge.listens, 2);
    bridge.events.add(_song());
    await tester.pump();
    expect(media.visible, isTrue);
    media.setRouteActive(false);
    await tester.pump();
    expect(bridge.cancels, 2);
    expect(media.state, isNull);
    await media.setEnabled(false);
    expect(prefs.getBool(workoutMediaPreferenceKey), isFalse);
    expect(bridge.listens, 2);
  });

  testWidgets('local pause is retained only after result and callback', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({workoutMediaPreferenceKey: true});
    final bridge = _Bridge();
    final media = WorkoutMediaController(
      bridge: bridge,
      preferences: await SharedPreferences.getInstance(),
    );
    addTearDown(bridge.events.close);
    addTearDown(media.dispose);
    await media.initialize();
    media.setRouteActive(true);
    await tester.pump();
    bridge.events.add(_song());
    await tester.pump();
    final result = Completer<bool>();
    bridge.commandResponse = () => result.future;
    final pause = media.command('pause');
    bridge.events.add(
      _song(playing: false, playback: 'paused', actions: ['play']),
    );
    await tester.pump();
    expect(media.state?.playing, isTrue);
    result.complete(true);
    expect(await pause, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(media.visible, isTrue);
    expect(media.state?.playing, isFalse);
    expect(media.state?.actions, contains('play'));
    expect(await media.command('play'), isTrue);
    bridge.events.add(_song());
    await tester.pump();
    bridge.events.add(_song(playing: false, playback: 'paused'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(media.visible, isFalse);
    expect(bridge.commands.map((call) => call.$2), ['pause', 'play']);
    media.setRouteActive(false);
    await tester.pump();
  });

  testWidgets('local and external skip bridge transient reports only', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({workoutMediaPreferenceKey: true});
    final bridge = _Bridge();
    final media = WorkoutMediaController(
      bridge: bridge,
      preferences: await SharedPreferences.getInstance(),
    );
    addTearDown(bridge.events.close);
    addTearDown(media.dispose);
    await media.initialize();
    media.setRouteActive(true);
    await tester.pump();
    bridge.events.add(_song());
    await tester.pump();
    expect(await media.command('next'), isTrue);
    for (final playback in ['paused', 'transition']) {
      bridge.events.add(_song(playing: false, playback: playback));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(media.visible, isTrue);
      bridge.events.add({..._song(), 'title': 'Faixa de $playback'});
      await tester.pump();
      expect(media.state?.title, 'Faixa de $playback');
    }
    bridge.events.add(_song(playing: false, playback: 'stopped'));
    await tester.pump();
    expect(media.visible, isFalse);
    expect(bridge.commands.map((call) => call.$2), ['next']);
  });

  testWidgets('failed pause and session changes clear local attribution', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({workoutMediaPreferenceKey: true});
    final bridge = _Bridge();
    final media = WorkoutMediaController(
      bridge: bridge,
      preferences: await SharedPreferences.getInstance(),
    );
    addTearDown(bridge.events.close);
    addTearDown(media.dispose);
    await media.initialize();
    media.setRouteActive(true);
    await tester.pump();
    bridge.events.add(_song());
    await tester.pump();
    final result = Completer<bool>();
    bridge.commandResponse = () => result.future;
    final pause = media.command('pause');
    bridge.events.add(
      _song(playing: false, playback: 'paused', actions: ['play']),
    );
    await tester.pump();
    result.complete(false);
    expect(await pause, isFalse);
    await tester.pump(const Duration(milliseconds: 400));
    expect(media.visible, isFalse);

    bridge.commandResponse = null;
    bridge.events.add(_song());
    await tester.pump();
    expect(await media.command('pause'), isTrue);
    bridge.events.add(_song(id: 'b', playing: false, playback: 'paused'));
    await tester.pump();
    expect(media.visible, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(media.state, isNull);

    bridge.events.add(_song());
    await tester.pump();
    expect(await media.command('pause'), isTrue);
    media.setRouteActive(false);
    await tester.pump(const Duration(seconds: 1));
    expect(media.visible, isFalse);
    expect(media.state, isNull);
  });

  testWidgets(
    'compact controls are accessible and collapse without a session',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({workoutMediaPreferenceKey: true});
      final prefs = await SharedPreferences.getInstance();
      final bridge = _Bridge();
      final media = WorkoutMediaController(bridge: bridge, preferences: prefs);
      addTearDown(bridge.events.close);
      addTearDown(media.dispose);
      await media.initialize();
      media.setRouteActive(true);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Column(
              children: [
                WorkoutMediaPlayer(controller: media, compact: true),
                const Text('Controle de treino'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final training = find.text('Controle de treino');
      final withoutMusic = tester.getTopLeft(training);
      expect(find.byType(Card), findsNothing);
      bridge.events.add(_song());
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(training).dy, greaterThan(withoutMusic.dy));
      expect(find.text('Artista · Spotify'), findsOneWidget);
      expect(find.byIcon(Icons.pets_rounded), findsOneWidget);
      expect(find.byTooltip('Faixa anterior'), findsNothing);
      expect(find.byTooltip('Pausar música').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Pausar música'));
      expect(bridge.commands, [('a', 'pause', null)]);
      bridge.events.add(
        _song(playing: false, playback: 'paused', actions: ['play']),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Tocar música').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(training).dy, greaterThan(withoutMusic.dy));
      await tester.tap(find.byTooltip('Tocar música'));
      expect(bridge.commands.last, ('a', 'play', null));
      bridge.events.add(_song());
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      await tester.tapAt(tester.getCenter(slider));
      expect(bridge.commands.last.$2, 'seek');
      expect(bridge.commands.last.$3, closeTo(60000, 2500));
      await tester.tap(find.byTooltip('Escolher reprodutor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('YouTube Music · Outra faixa'));
      await tester.pumpAndSettle();
      expect(bridge.selections, ['b']);
      bridge.events.add(_song(playing: false));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(training), withoutMusic);
      expect(find.byType(Card), findsNothing);
      bridge.events.add(_song());
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
      bridge.events.add({'hasAccess': false, 'playing': false});
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);
      expect(media.hasAccess, isFalse);
      expect(bridge.cancels, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
