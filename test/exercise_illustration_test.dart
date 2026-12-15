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
}
