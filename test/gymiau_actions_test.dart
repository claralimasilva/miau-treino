// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_actions.dart';

void main() {
  for (final scale in [1.0, 2.0, 3.0]) {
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
      final buttons = find.byType(FilledButton);
      expect(buttons, findsNWidgets(4));
      final heights = List.generate(
        4,
        (index) => tester.getSize(buttons.at(index)).height,
      );
      expect(heights.toSet(), hasLength(1));
      await tester.ensureVisible(find.text('Entrar por convite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entrar por convite'));
      expect(joined, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
