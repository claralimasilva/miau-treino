// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_actions.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('actions fit at text scale $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var joined = false;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: GymiauActions(onJoin: () => joined = true),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Criar grupo'), findsOneWidget);
      expect(find.text('Nova publicação'), findsOneWidget);
      expect(find.text('Minhas publicações'), findsOneWidget);
      await tester.tap(find.text('Entrar por convite'));
      expect(joined, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
