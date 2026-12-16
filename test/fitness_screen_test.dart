// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_connect.dart';
import 'package:miau_treino/fitness_screen.dart';

class _FakeConnect extends FitnessConnect {
  FitnessStatus current = const FitnessStatus(
    availability: FitnessAvailability.available,
  );
  bool deny = false;
  bool fail = false;
  int requests = 0;
  int revocations = 0;

  @override
  Future<FitnessStatus> status() async {
    if (fail) throw StateError('unavailable');
    return current;
  }

  @override
  Future<FitnessStatus> requestExercisePermission() async {
    requests++;
    current = FitnessStatus(
      availability: FitnessAvailability.available,
      exerciseGranted: !deny,
    );
    return current;
  }

  @override
  Future<FitnessStatus> revokePermissions() async {
    revocations++;
    current = const FitnessStatus(availability: FitnessAvailability.available);
    return current;
  }

  @override
  Future<void> openSettings() async {}
}

Future<void> _show(WidgetTester tester, _FakeConnect connect) async {
  await tester.pumpWidget(MaterialApp(home: FitnessScreen(connect: connect)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'connect uses actual permission response and disconnect confirms',
    (tester) async {
      final connect = _FakeConnect();
      await _show(tester, connect);
      expect(find.text('Não conectado'), findsOneWidget);
      await tester.tap(find.text('Conectar'));
      await tester.pumpAndSettle();
      expect(connect.requests, 1);
      expect(find.text('Leitura autorizada'), findsOneWidget);
      await tester.tap(find.text('Desconectar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(connect.revocations, 0);
      await tester.tap(find.text('Desconectar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Desconectar'));
      await tester.pumpAndSettle();
      expect(connect.revocations, 1);
      expect(find.text('Não conectado'), findsOneWidget);
    },
  );

  testWidgets('permission denied never displays a connection', (tester) async {
    final connect = _FakeConnect()..deny = true;
    await _show(tester, connect);
    await tester.tap(find.text('Conectar'));
    await tester.pumpAndSettle();
    expect(find.text('Não conectado'), findsOneWidget);
    expect(find.text('Leitura autorizada'), findsNothing);
  });

  testWidgets('unsupported device cannot request exercise permission', (
    tester,
  ) async {
    final connect = _FakeConnect()
      ..current = const FitnessStatus(
        availability: FitnessAvailability.unsupported,
      );
    await _show(tester, connect);
    expect(find.text('Dispositivo incompatível'), findsOneWidget);
    expect(find.text('Conectar'), findsNothing);
    expect(connect.requests, 0);
  });

  testWidgets('external permission revocation is checked on resume', (
    tester,
  ) async {
    final connect = _FakeConnect()
      ..current = const FitnessStatus(
        availability: FitnessAvailability.available,
        exerciseGranted: true,
      );
    await _show(tester, connect);
    expect(find.text('Leitura autorizada'), findsOneWidget);
    connect.current = const FitnessStatus(
      availability: FitnessAvailability.available,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Não conectado'), findsOneWidget);
  });

  testWidgets('failed status can be retried without claiming authorization', (
    tester,
  ) async {
    final connect = _FakeConnect()..fail = true;
    await _show(tester, connect);
    expect(find.text('Conectar'), findsNothing);
    connect.fail = false;
    await tester.tap(find.text('Verificar conexão'));
    await tester.pumpAndSettle();
    expect(find.text('Não conectado'), findsOneWidget);
  });
}
