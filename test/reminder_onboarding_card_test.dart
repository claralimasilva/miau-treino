import 'dart:async';

import 'package:flutter/foundation.dart' as foundation;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/reminder_onboarding_card.dart';
import 'package:miau_treino/web_push_stub.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final hasAccount in [false, true]) {
    testWidgets('aviso web com/sem conta ($hasAccount)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var opened = 0;
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return ListView(
                  children: [
                    if (!dismissed)
                      ReminderOnboardingCard(
                        hasAccount: hasAccount,
                        onOpen: () => opened++,
                        onDismiss: () => setState(() => dismissed = true),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lembretes de treino'), findsOneWidget);
      expect(find.textContaining('for liberada'), findsOneWidget);
      final action = find.text(
        hasAccount ? 'Abrir ajustes' : 'Acessar Conta Miau',
      );
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      await tester.tap(action.hitTestable());
      expect(opened, 1);
      final dismiss = find.byTooltip('Dispensar aviso de lembretes');
      await tester.ensureVisible(dismiss);
      await tester.pumpAndSettle();
      expect(dismiss.hitTestable(), findsOneWidget);
      await tester.tap(dismiss.hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(ReminderOnboardingCard), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('stub Android nao apresenta aviso nem solicita permissão', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WebReminderNotice(
          onOpenAccount: () => fail('unexpected action'),
          onOpenReminderSettings: () => fail('unexpected action'),
        ),
      ),
    );
    expect(find.byType(ReminderOnboardingCard), findsNothing);
  });
  testWidgets('dismiss persists per visitor and account across remounts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final revision = foundation.ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    String? owner;
    var locallyRegistered = false;
    var statusReads = 0;
    Widget notice() => MaterialApp(
      home: Scaffold(
        body: ReminderOnboardingNotice(
          accountRevision: revision,
          readOwner: () async => owner,
          readRegistered: (_) async {
            statusReads++;
            return locallyRegistered;
          },
          onOpenAccount: () {},
          onOpenReminderSettings: () {},
        ),
      ),
    );
    await tester.pumpWidget(notice());
    await tester.pumpAndSettle();
    expect(find.text('Acessar Conta Miau'), findsOneWidget);
    expect(statusReads, 0);
    await tester.tap(find.byTooltip('Dispensar aviso de lembretes'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(notice());
    await tester.pumpAndSettle();
    expect(find.byType(ReminderOnboardingCard), findsNothing);
    owner = 'A';
    revision.value++;
    await tester.pumpAndSettle();
    expect(find.text('Abrir ajustes'), findsOneWidget);
    await tester.tap(find.byTooltip('Dispensar aviso de lembretes'));
    await tester.pumpAndSettle();
    owner = 'B';
    revision.value++;
    await tester.pumpAndSettle();
    expect(find.text('Abrir ajustes'), findsOneWidget);
    owner = 'A';
    revision.value++;
    await tester.pumpAndSettle();
    expect(find.byType(ReminderOnboardingCard), findsNothing);
    owner = 'B';
    revision.value++;
    await tester.pumpAndSettle();
    expect(find.byType(ReminderOnboardingCard), findsOneWidget);
    locallyRegistered = true;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(notice());
    await tester.pumpAndSettle();
    expect(find.byType(ReminderOnboardingCard), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'stale account read cannot restore old notice after new owner has reminder',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final revision = foundation.ValueNotifier<int>(0),
          stale = Completer<bool>();
      addTearDown(revision.dispose);
      var owner = 'A';
      var firstStarted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReminderOnboardingNotice(
              accountRevision: revision,
              readOwner: () async => owner,
              readRegistered: (id) {
                if (id == 'A') {
                  firstStarted = true;
                  return stale.future;
                }
                return Future.value(true);
              },
              onOpenAccount: () {},
              onOpenReminderSettings: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(firstStarted, isTrue);
      owner = 'B';
      revision.value++;
      await tester.pumpAndSettle();
      expect(find.byType(ReminderOnboardingCard), findsNothing);
      stale.complete(false);
      await tester.pumpAndSettle();
      expect(find.byType(ReminderOnboardingCard), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
