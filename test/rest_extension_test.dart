import 'dart:convert';

import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('com.clara.miautreino/workout_notifications');

Map<String, dynamic> _snapshot(SharedPreferences prefs) =>
    jsonDecode(prefs.getString(TrainingStore.activeSessionKey)!)
        as Map<String, dynamic>;

Future<SharedPreferences> _startRest(
  WidgetTester tester, {
  int seconds = 20,
  required bool notifications,
}) async {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final data = TrainingData(
    workouts: [
      Workout(
        id: 'teste',
        name: 'Treino',
        exercises: [
          Exercise(
            id: 'flexao',
            name: 'Flexão',
            focus: 'Peito',
            sets: 3,
            restSeconds: seconds,
          ),
        ],
      ),
    ],
    history: [],
  );
  SharedPreferences.setMockInitialValues({
    'miau_treino_data_v1': data.encode(),
    'miau_treino_name_prompted_v1': true,
    'miau_notifications_enabled': notifications,
  });
  await initializeDateFormatting('pt_BR');
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
  await tester.tap(find.text('Começar treino'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Flexão'));
  await tester.pumpAndSettle();
  expect(find.text('+15 s'), findsNothing);
  await tester.tap(find.text('Iniciar exercício'));
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Concluir série'));
  await tester.pumpAndSettle();
  expect(find.text('Descanso'), findsOneWidget);
  return SharedPreferences.getInstance();
}

Future<void> _extend(WidgetTester tester) async {
  final button = find.widgetWithText(OutlinedButton, '+15 s');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('extends only the active rest and updates the same alarm', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await withClock(tester.binding.clock, () async {
      final prefs = await _startRest(tester, notifications: true);
      final original = _snapshot(prefs);
      final old = DateTime.parse(original['restEndsAt'] as String);
      await _extend(tester);
      final updated = _snapshot(prefs);
      final deadline = DateTime.parse(updated['restEndsAt'] as String);
      expect(deadline.difference(old), const Duration(seconds: 15));
      expect(updated['id'], original['id']);
      expect(updated['workout'], original['workout']);
      expect(updated['completed'], original['completed']);
      expect(updated['restDeadlineMs'], deadline.millisecondsSinceEpoch);
      expect(calls.map((call) => call.method), [
        'scheduleRestFinished',
        'scheduleRestFinished',
      ]);
      expect(calls.first.arguments['id'], calls.last.arguments['id']);
      expect(calls.last.arguments['deadline'], deadline.millisecondsSinceEpoch);
      await tester.tap(find.text('Pular descanso'));
      await tester.pumpAndSettle();
      expect(find.text('+15 s'), findsNothing);
      expect(calls.last.method, 'cancelRestFinished');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Concluir série'));
      await tester.pumpAndSettle();
      final next = DateTime.parse(_snapshot(prefs)['restEndsAt'] as String);
      expect(next.difference(clock.now()).inSeconds, inInclusiveRange(19, 20));
    });
  });

  testWidgets('Android session clock catches up after backgrounding', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await withClock(tester.binding.clock, () async {
      final prefs = await _startRest(tester, notifications: false);
      final before = _snapshot(prefs);
      expect(before.containsKey('restDeadlineMs'), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 25));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Descanso'), findsNothing);
      expect(find.text('Concluir série'), findsOneWidget);
      final after = _snapshot(prefs);
      expect(after['id'], before['id']);
      expect(after['completed'], before['completed']);
      expect(after.containsKey('restDeadlineMs'), isFalse);
    });
  });

  testWidgets('one-hour cap works without a native notification', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      fail('No native alarm is expected: ${call.method}');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await withClock(tester.binding.clock, () async {
      final prefs = await _startRest(
        tester,
        seconds: 3598,
        notifications: false,
      );
      final old = DateTime.parse(_snapshot(prefs)['restEndsAt'] as String);
      await _extend(tester);
      final saved = _snapshot(prefs);
      final deadline = DateTime.parse(saved['restEndsAt'] as String);
      expect(deadline.isAfter(old), isTrue);
      expect(deadline.difference(old), lessThan(const Duration(seconds: 15)));
      expect(
        deadline.difference(clock.now()),
        lessThanOrEqualTo(const Duration(hours: 1)),
      );
      expect(saved['restNotificationId'], isNull);
    });
  });
  testWidgets('a tap after the actual deadline cannot restart rest', (
    tester,
  ) async {
    final fakeClock = tester.binding.clock;
    var extra = Duration.zero;
    await withClock(Clock(() => fakeClock.now().add(extra)), () async {
      final prefs = await _startRest(tester, notifications: false);
      await tester.ensureVisible(find.text('+15 s'));
      await tester.pumpAndSettle();
      extra = const Duration(seconds: 30);
      await tester.tap(find.text('+15 s'));
      await tester.pumpAndSettle();
      expect(_snapshot(prefs)['restEndsAt'], isNull);
      expect(find.text('+15 s'), findsNothing);
      expect(find.text('Concluir série'), findsOneWidget);
    });
  });
}
