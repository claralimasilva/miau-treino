// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/exercise_illustration.dart';

void main() {
  test('aliases preserve distinct machines and exercise variants', () {
    expect(exerciseIllustrationKey(' CADEIRA ABDUTORA '), 'abdutora');
    expect(exerciseIllustrationKey('Cadeira adutora'), 'adutora');
    expect(exerciseIllustrationKey('Agachamento sumô'), 'agachamento-sumo');
    expect(
      exerciseIllustrationKey('Agachamento isométrico na parede'),
      'agachamento-isometrico',
    );
    expect(
      exerciseIllustrationKey('Crucifixo na máquina (peck deck)'),
      'peck-deck',
    );
    expect(exerciseIllustrationKey('Crucifixo inverso na máquina'), isNull);
    expect(exerciseIllustrationKey('Leg press vertical'), 'leg-press-vertical');
    expect(exerciseIllustrationKey('Leg press unilateral'), isNull);
    expect(exerciseIllustrationKey('Bicicleta externa'), 'bicicleta-externa');
    expect(exerciseIllustrationKey('Meu exercício personalizado'), isNull);
  });

  test('only bundled artwork is selected; missing artwork uses paw', () {
    const assets = {'assets/images/gatos/exercicio-adutora.webp'};
    expect(exerciseIllustrationAsset('Adutora', assets), assets.single);
    expect(
      exerciseIllustrationAsset('Abdutora', assets),
      exerciseIllustrationFallback,
    );
    expect(
      exerciseIllustrationAsset('Peck deck', {}),
      exerciseIllustrationFallback,
    );
  });

  test('both supplied collections map their 20 representative exercises', () {
    const names = {
      'Abdominal': 'abdominal',
      'Abdominal infra': 'abdominal',
      'Cadeira abdutora': 'abdutora',
      'Cadeira adutora': 'adutora',
      'Agachamento goblet': 'agachamento',
      'Crossover na polia média': 'crossover',
      'Elevação frontal com halteres': 'elevacao-frontal',
      'Elevação lateral na polia': 'elevacao-lateral',
      'Elevação pélvica': 'elevacao-pelvica',
      'Esteira inclinada': 'esteira',
      'Banco extensor': 'extensora',
      'Cadeira flexora': 'flexora-sentada',
      'Leg press': 'leg-press-45',
      'Leg press 45°': 'leg-press-45',
      'Panturrilha': 'panturrilha',
      'Crucifixo na máquina (peck deck)': 'peck-deck',
      'Prancha frontal': 'prancha',
      'Puxada frontal aberta': 'puxada',
      'Remada baixa com triângulo': 'remada-baixa',
      'Rosca direta com barra W': 'rosca',
      'Supino': 'supino',
      'Supino articulado': 'supino',
      'Tríceps na polia com corda': 'triceps',
    };
    String path(ExerciseIllustrationStyle style, String key) =>
        'assets/images/exercicios/${style.name}/$key.webp';
    final assets = {
      for (final style in ExerciseIllustrationStyle.values)
        for (final key in names.values) path(style, key),
    };
    for (final entry in names.entries) {
      expect(
        exerciseIllustrationAsset(entry.key, assets),
        path(ExerciseIllustrationStyle.avaliacoes, entry.value),
      );
      for (final style in ExerciseIllustrationStyle.values) {
        expect(
          exerciseIllustrationAsset(entry.key, assets, style: style),
          path(style, entry.value),
        );
      }
    }
    for (final unmatched in [
      'Crucifixo inverso na máquina',
      'Mesa flexora',
      'Leg press horizontal',
      'Remo ergométrico',
      'Bicicleta ergométrica',
      'Rosca de punho',
      'Corrida na rua',
      'Meu agachamento inventado',
    ]) {
      expect(
        exerciseIllustrationAsset(unmatched, assets),
        exerciseIllustrationFallback,
      );
    }
    const onlyDefault = 'assets/images/exercicios/avaliacoes/abdominal.webp';
    expect(
      exerciseIllustrationAsset('Abdominal', {
        onlyDefault,
      }, style: ExerciseIllustrationStyle.gatinhos),
      onlyDefault,
    );
    expect(
      ExerciseIllustrationStyle.fromPreference('invalid'),
      ExerciseIllustrationStyle.avaliacoes,
    );
  });

  testWidgets(
    'five new specific illustrations are bundled and fall back safely',
    (tester) async {
      const names = {
        'Agachamento isométrico na parede': 'agachamento-isometrico',
        'Leg press horizontal': 'leg-press-horizontal',
        'Remada na máquina': 'remada-maquina',
        'Rosca Scott na máquina': 'rosca-scott',
        'Tríceps francês com halter': 'triceps-frances',
      };
      for (final entry in names.entries) {
        final expected =
            'assets/images/exercicios/avaliacoes/${entry.value}.webp';
        await tester.pumpWidget(
          MaterialApp(
            home: ExerciseIllustrationScope(
              style: ExerciseIllustrationStyle.gatinhos,
              child: ExerciseIllustration(exerciseName: entry.key),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final image = tester.widget<Image>(find.byType(Image));
        expect((image.image as AssetImage).assetName, expected);
        expect(tester.takeException(), isNull);
        expect(exerciseIllustrationAsset(entry.key, {expected}), expected);
      }
    },
  );

  testWidgets('exercise area displays the exact style bundled in Flutter', (
    tester,
  ) async {
    final style = ValueNotifier(ExerciseIllustrationStyle.avaliacoes);
    addTearDown(style.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: style,
          builder: (context, value, _) => ExerciseIllustrationScope(
            style: value,
            child: const ExerciseIllustration(exerciseName: 'Cadeira adutora'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String asset() =>
        (tester.widget<Image>(find.byType(Image)).image as AssetImage)
            .assetName;
    expect(asset(), 'assets/images/exercicios/avaliacoes/adutora.webp');
    style.value = ExerciseIllustrationStyle.gatinhos;
    await tester.pumpAndSettle();
    expect(asset(), 'assets/images/exercicios/gatinhos/adutora.webp');
    expect(tester.takeException(), isNull);
  });
}
