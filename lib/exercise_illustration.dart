import 'package:flutter/services.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const exerciseIllustrationStylePreferenceKey =
    'miau_exercise_illustration_style';

enum ExerciseIllustrationStyle {
  avaliacoes('Gatinho das avaliações'),
  gatinhos('Gatinhos alternativos');

  const ExerciseIllustrationStyle(this.label);
  final String label;

  static ExerciseIllustrationStyle fromPreference(String? value) =>
      value == gatinhos.name ? gatinhos : avaliacoes;
}

class ExerciseIllustrationScope extends InheritedWidget {
  const ExerciseIllustrationScope({
    super.key,
    required this.style,
    required super.child,
  });

  final ExerciseIllustrationStyle style;

  static ExerciseIllustrationStyle of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ExerciseIllustrationScope>()
          ?.style ??
      ExerciseIllustrationStyle.avaliacoes;

  @override
  bool updateShouldNotify(ExerciseIllustrationScope oldWidget) =>
      style != oldWidget.style;
}

const exerciseIllustrationFallback = 'assets/images/patinha-treino.png';

String _normalize(String value) {
  const accented = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const plain = 'aaaaaeeeeiiiiooooouuuuc';
  return value
      .toLowerCase()
      .trim()
      .replaceAllMapped(
        RegExp('[$accented]'),
        (match) => plain[accented.indexOf(match[0]!)],
      )
      .replaceAll(RegExp(r'\s+'), ' ');
}

// Canonical artwork keys; do not use the session exercise ID or substring
// matching, which could show the wrong machine or movement.
const _aliases = <String, String>{
  'agachamento': 'agachamento',
  'agachamento livre': 'agachamento',
  'agachamento sumo': 'agachamento-sumo',
  'agachamento isometrico na parede': 'agachamento-isometrico',
  'cadeira adutora': 'adutora',
  'adutora': 'adutora',
  'cadeira abdutora': 'abdutora',
  'abdutora': 'abdutora',
  'leg press 45°': 'leg-press-45',
  'leg press 45': 'leg-press-45',
  'leg press horizontal': 'leg-press-horizontal',
  'leg press vertical': 'leg-press-vertical',
  'cadeira flexora': 'flexora-sentada',
  'flexora sentada': 'flexora-sentada',
  'caminhada na esteira': 'esteira',
  'corrida na esteira': 'esteira',
  'esteira': 'esteira',
  'bicicleta ergometrica vertical': 'bicicleta-interna',
  'bicicleta de spinning': 'bicicleta-interna',
  'bicicleta interna': 'bicicleta-interna',
  'bicicleta externa': 'bicicleta-externa',
  'ciclismo ao ar livre': 'bicicleta-externa',
  'remada baixa com triangulo': 'remada-baixa',
  'remada baixa aberta': 'remada-baixa-aberta',
  'remada na maquina': 'remada-maquina',
  'crucifixo na maquina (peck deck)': 'peck-deck',
  'crucifixo voador': 'peck-deck',
  'peck deck': 'peck-deck',
};

String? exerciseIllustrationKey(String name) => _aliases[_normalize(name)];

// Only recognized names can reuse the representative family art. A machine
// with a different setup (e.g. seated vs prone flexora) keeps its normal fallback.
const _illustrationFamilies = <String, List<String>>{
  'abdominal': [
    'abdominal',
    'abdominal tradicional',
    'abdominal supra',
    'abdominal infra',
    'abdominal obliquo',
    'abdominal bicicleta',
    'crunch',
    'abdominal com os pes elevados',
    'abdominal com anilha',
    'abdominal na bola suica',
    'abdominal declinado',
  ],
  'abdutora': ['abdutora', 'cadeira abdutora'],
  'adutora': ['adutora', 'cadeira adutora'],
  'agachamento-isometrico': ['agachamento isometrico na parede'],
  'leg-press-horizontal': ['leg press horizontal'],
  'remada-maquina': ['remada na maquina'],
  'rosca-scott': ['rosca scott na maquina'],
  'triceps-frances': ['triceps frances com halter'],
  'agachamento': [
    'agachamento',
    'agachamento livre',
    'agachamento frontal',
    'agachamento sumo',
    'agachamento goblet',
    'agachamento com halter',
    'squat',
  ],
  'crossover': [
    'crossover',
    'crossover na polia alta',
    'crossover na polia media',
    'crossover na polia baixa',
  ],
  'elevacao-frontal': [
    'elevacao frontal',
    'elevacao frontal com halteres',
    'elevacao frontal na polia',
  ],
  'elevacao-lateral': [
    'elevacao lateral',
    'elevacao lateral com halteres',
    'elevacao lateral na polia',
    'elevacao lateral na maquina',
  ],
  'elevacao-pelvica': [
    'elevacao pelvica',
    'elevacao pelvica com barra (hip thrust)',
    'elevacao pelvica no smith',
    'elevacao pelvica na maquina',
    'elevacao pelvica unilateral',
    'ponte de gluteos no chao',
    'hip thrust',
  ],
  'esteira': [
    'esteira',
    'caminhada na esteira',
    'corrida na esteira',
    'esteira inclinada',
  ],
  'extensora': [
    'extensora',
    'cadeira extensora',
    'cadeira extensora unilateral',
    'banco extensor',
  ],
  'flexora-sentada': [
    'flexora',
    'cadeira flexora',
    'cadeira flexora unilateral',
    'flexora sentada',
  ],
  'leg-press-45': ['leg press', 'leg press 45°', 'leg press 45'],
  'panturrilha': [
    'panturrilha',
    'panturrilha em pe na maquina',
    'panturrilha no smith',
    'panturrilha unilateral',
    'panturrilha em pe com halteres',
  ],
  'peck-deck': [
    'crucifixo',
    'crucifixo na maquina (peck deck)',
    'crucifixo voador',
    'peck deck',
  ],
  'prancha': ['prancha', 'prancha frontal', 'prancha com toque no ombro'],
  'puxada': [
    'puxada',
    'puxada frontal aberta',
    'puxada frontal supinada',
    'puxada frontal com triangulo',
    'puxada unilateral na polia',
  ],
  'remada-baixa': [
    'remada',
    'remada baixa',
    'remada baixa com triangulo',
    'remada baixa aberta',
  ],
  'rosca': [
    'rosca',
    'rosca direta com barra reta',
    'rosca direta com barra w',
    'rosca direta na polia',
    'rosca alternada com halteres',
    'rosca simultanea com halteres',
    'rosca martelo com halteres',
    'rosca martelo na polia',
    'rosca inclinada com halteres',
    'rosca inversa',
  ],
  'supino': [
    'supino',
    'supino reto com barra',
    'supino reto com halteres',
    'supino inclinado com barra',
    'supino inclinado com halteres',
    'supino declinado com barra',
    'supino declinado com halteres',
    'supino na maquina',
    'supino articulado',
    'supino no smith',
    'bench press',
  ],
  'triceps': [
    'triceps',
    'triceps na polia com corda',
    'triceps na polia com barra',
    'triceps unilateral na polia',
  ],
};

final _familyByName = <String, String>{
  for (final entry in _illustrationFamilies.entries)
    for (final name in entry.value) name: entry.key,
};

String exerciseIllustrationAsset(
  String name,
  Set<String> assets, {
  ExerciseIllustrationStyle style = ExerciseIllustrationStyle.avaliacoes,
}) {
  final family = _familyByName[_normalize(name)];
  if (family != null) {
    for (final collection in {style, ExerciseIllustrationStyle.avaliacoes}) {
      final path = 'assets/images/exercicios/${collection.name}/$family.webp';
      if (assets.contains(path)) return path;
    }
  }

  final key = exerciseIllustrationKey(name);
  if (key != null) {
    for (final extension in ['webp', 'png']) {
      final path = 'assets/images/gatos/exercicio-$key.$extension';
      if (assets.contains(path)) return path;
    }
  }
  return exerciseIllustrationFallback;
}

class ExerciseIllustration extends StatefulWidget {
  const ExerciseIllustration({
    super.key,
    required this.exerciseName,
    this.height = 116,
  });

  final String exerciseName;
  final double height;

  @override
  State<ExerciseIllustration> createState() => _ExerciseIllustrationState();
}

class _ExerciseIllustrationState extends State<ExerciseIllustration> {
  AssetBundle? _bundle;
  Future<Set<String>>? _assets;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bundle = DefaultAssetBundle.of(context);
    if (!identical(_bundle, bundle)) {
      _bundle = bundle;
      _assets = AssetManifest.loadFromAssetBundle(
        bundle,
      ).then((manifest) => manifest.listAssets().toSet());
    }
  }

  Widget _fallback() => Image.asset(
    exerciseIllustrationFallback,
    height: widget.height,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Set<String>>(
    future: _assets,
    builder: (context, snapshot) {
      final path = exerciseIllustrationAsset(
        widget.exerciseName,
        snapshot.data ?? const <String>{},
        style: ExerciseIllustrationScope.of(context),
      );
      if (path == exerciseIllustrationFallback) return _fallback();
      return Image.asset(
        path,
        height: widget.height,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (context, error, stack) => _fallback(),
      );
    },
  );
}
