import 'package:flutter/services.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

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

String exerciseIllustrationAsset(String name, Set<String> assets) {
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
