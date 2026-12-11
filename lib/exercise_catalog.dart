// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class CatalogExercise {
  const CatalogExercise(
    this.id,
    this.name,
    this.focus, {
    this.animated = false,
  });

  final String id;
  final String name;
  final String focus;
  final bool animated;
}

const exerciseCatalog = [
  CatalogExercise(
    'squat',
    'Agachamento livre',
    'Coxas · glúteos',
    animated: true,
  ),
  CatalogExercise(
    'sumo_squat',
    'Agachamento sumô',
    'Coxas · glúteos',
    animated: true,
  ),
  CatalogExercise('lunge', 'Afundo', 'Coxas · glúteos', animated: true),
  CatalogExercise('cadeira_abdutora', 'Cadeira abdutora', 'Glúteos'),
  CatalogExercise('cadeira_flexora', 'Cadeira flexora', 'Posteriores de coxa'),
  CatalogExercise('glute_bridge', 'Elevação pélvica', 'Glúteos'),
  CatalogExercise(
    'calf_raise',
    'Elevação de panturrilha em pé',
    'Panturrilhas',
    animated: true,
  ),
  CatalogExercise('esteira', 'Caminhada na esteira', 'Cardio'),
  CatalogExercise('leg_press', 'Leg press', 'Coxas · glúteos'),
  CatalogExercise('puxada_frontal', 'Puxada frontal', 'Costas · bíceps'),
  CatalogExercise('supino', 'Supino reto com barra', 'Peito · tríceps'),
];

CatalogExercise? catalogExercise(String? id) {
  for (final exercise in exerciseCatalog) {
    if (exercise.id == id) return exercise;
  }
  return null;
}

class ExerciseMedia extends StatelessWidget {
  const ExerciseMedia({super.key, required this.catalogId});

  final String? catalogId;

  @override
  Widget build(BuildContext context) {
    final exercise = catalogExercise(catalogId);
    final fallback = Image.asset(
      'assets/images/patinha-treino.png',
      height: 116,
      excludeFromSemantics: true,
    );
    if (exercise == null) return Center(child: fallback);

    final path = 'assets/exercises/${exercise.id}';
    if (exercise.animated) {
      final still = MediaQuery.disableAnimationsOf(context) ? '-0' : '';
      return Center(
        child: Image.asset(
          '$path$still.webp',
          key: ValueKey('$path$still'),
          width: 210,
          height: 180,
          semanticLabel: 'Demonstração de ${exercise.name}',
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return Row(
      children: [
        for (final (index, label) in ['Início', 'Fim'].indexed)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      '$path-$index.webp',
                      height: 125,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => fallback,
                    ),
                  ),
                  Text(label, style: Theme.of(context).textTheme.labelMedium),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

Future<ExerciseChoice?> pickCatalogExercise(BuildContext context) =>
    showDialog<ExerciseChoice>(
      context: context,
      builder: (_) => const _CatalogDialog(),
    );

class ExerciseChoice {
  const ExerciseChoice([this.catalog]);
  final CatalogExercise? catalog;
}

class _CatalogDialog extends StatefulWidget {
  const _CatalogDialog();

  @override
  State<_CatalogDialog> createState() => _CatalogDialogState();
}

class _CatalogDialogState extends State<_CatalogDialog> {
  var query = '';

  String _searchKey(String value) {
    const accented = 'áàâãéêíóôõúüç';
    const plain = 'aaaaeeiooouuc';
    return value.toLowerCase().replaceAllMapped(
      RegExp('[$accented]'),
      (match) => plain[accented.indexOf(match[0]!)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final results = exerciseCatalog.where(
      (item) =>
          _searchKey('${item.name} ${item.focus}').contains(_searchKey(query)),
    );
    return AlertDialog(
      title: const Text('Adicionar exercício'),
      content: SizedBox(
        width: 400,
        height: 310,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Buscar exercício ou grupo muscular',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (value) => setState(() => query = value.trim()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: results.isEmpty
                  ? const Center(child: Text('Nenhum exercício encontrado.'))
                  : ListView(
                      children: [
                        for (final item in results)
                          ListTile(
                            title: Text(item.name),
                            subtitle: Text(item.focus),
                            onTap: () =>
                                Navigator.pop(context, ExerciseChoice(item)),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, const ExerciseChoice()),
          child: const Text('Criar personalizado'),
        ),
      ],
    );
  }
}
