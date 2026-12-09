import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('descanso final espera a janela aberta e grava uma sessão', (
    tester,
  ) async {
    await _startLastRest(tester);
    await tester.tap(find.byTooltip('Finalizar treino'));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Encerrar treino?'), findsOneWidget);
    expect(find.text('Treino concluído! 🎉'), findsNothing);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);

    await tester.tap(find.text('Feito'));
    await tester.pumpAndSettle();
    expect(find.text('Começar treino'), findsOneWidget);
    await _expectOneRecord();
  });

  testWidgets('voltar no resumo final retorna ao início', (tester) async {
    await _startLastRest(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Treino concluído! 🎉'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Começar treino'), findsOneWidget);
    await _expectOneRecord();
  });
}

Future<void> _startLastRest(WidgetTester tester) async {
  const data = TrainingData(
    workouts: [
      Workout(
        id: 'test',
        name: 'Treino teste',
        exercises: [
          Exercise(
            id: 'exercise',
            name: 'Agachamento',
            focus: 'Glúteos',
            sets: 1,
            restSeconds: 2,
          ),
        ],
      ),
    ],
    history: [],
  );
  SharedPreferences.setMockInitialValues({
    'miau_treino_data_v1': data.encode(),
    'miau_treino_name_prompted_v1': true,
  });
  await initializeDateFormatting('pt_BR');
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
  await withClock(tester.binding.clock, () async {
    await tester.tap(find.text('Começar treino'));
    await tester.pumpAndSettle();
  });
  final finish = find.text('Concluir treino');
  await tester.scrollUntilVisible(finish, 100);
  await tester.pumpAndSettle();
  await tester.tap(finish);
  await tester.pump();
}

Future<void> _expectOneRecord() async {
  final preferences = await SharedPreferences.getInstance();
  final data = TrainingData.decode(
    preferences.getString('miau_treino_data_v1')!,
  );
  expect(data.history, hasLength(1));
}
