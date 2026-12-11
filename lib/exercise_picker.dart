// ignore: deprecated_member_use
import 'package:flutter/material.dart';

typedef ExerciseName = ({String name, String focus, int durationSeconds});

const _byGroup = <String, List<String>>{
  'Coxas · glúteos': [
    'Agachamento livre',
    'Agachamento frontal',
    'Agachamento sumô',
    'Agachamento goblet',
    'Agachamento no Smith',
    'Agachamento no hack',
    'Agachamento com cinto (belt squat)',
    'Agachamento no banco',
    'Agachamento unilateral',
    'Agachamento búlgaro',
    'Afundo',
    'Afundo reverso',
    'Afundo lateral',
    'Passada',
    'Subida no banco (step-up)',
    'Leg press 45°',
    'Leg press horizontal',
    'Leg press vertical',
    'Leg press unilateral',
  ],
  'Quadríceps': [
    'Cadeira extensora',
    'Cadeira extensora unilateral',
    'Agachamento isométrico na parede',
  ],
  'Posteriores de coxa': [
    'Mesa flexora',
    'Mesa flexora unilateral',
    'Cadeira flexora',
    'Cadeira flexora unilateral',
    'Flexora em pé',
    'Stiff com barra',
    'Stiff com halteres',
    'Levantamento terra romeno',
    'Stiff unilateral',
    'Flexão nórdica',
    'Bom-dia com barra',
  ],
  'Glúteos': [
    'Cadeira abdutora',
    'Abdução de quadril na polia',
    'Abdução com miniband',
    'Abdução deitada de lado',
    'Caminhada lateral com miniband',
    'Elevação pélvica',
    'Elevação pélvica com barra (hip thrust)',
    'Elevação pélvica no Smith',
    'Elevação pélvica na máquina',
    'Elevação pélvica unilateral',
    'Ponte de glúteos no chão',
    'Coice na polia (glúteo no cabo)',
    'Glúteo quatro apoios',
    'Glúteo na máquina',
    'Pull-through na polia',
  ],
  'Adutores': ['Cadeira adutora', 'Adução de quadril na polia'],
  'Panturrilhas': [
    'Panturrilha em pé na máquina',
    'Panturrilha no Smith',
    'Panturrilha sentada (sóleo)',
    'Panturrilha no leg press',
    'Panturrilha unilateral',
    'Panturrilha em pé com halteres',
  ],
  'Peito · tríceps': [
    'Supino reto com barra',
    'Supino reto com halteres',
    'Supino inclinado com barra',
    'Supino inclinado com halteres',
    'Supino declinado com barra',
    'Supino declinado com halteres',
    'Supino na máquina',
    'Supino no Smith',
    'Flexão de braços',
    'Flexão inclinada',
    'Flexão declinada',
    'Mergulho nas paralelas',
  ],
  'Peito': [
    'Crucifixo reto com halteres',
    'Crucifixo inclinado com halteres',
    'Crucifixo na máquina (peck deck)',
    'Crossover na polia alta',
    'Crossover na polia média',
    'Crossover na polia baixa',
  ],
  'Costas · bíceps': [
    'Puxada frontal aberta',
    'Puxada frontal supinada',
    'Puxada frontal com triângulo',
    'Puxada unilateral na polia',
    'Barra fixa pronada',
    'Barra fixa supinada',
    'Barra fixa neutra',
    'Barra fixa assistida (graviton)',
    'Remada baixa com triângulo',
    'Remada baixa aberta',
    'Remada curvada com barra',
    'Remada curvada supinada',
    'Remada unilateral com halter (serrote)',
    'Remada unilateral na polia',
    'Remada cavalinho',
    'Remada na máquina',
    'Remada apoiada no banco',
    'Remada invertida',
    'Remada alta na máquina',
  ],
  'Costas': [
    'Pulldown com braços estendidos',
    'Pullover com halter',
    'Extensão lombar no banco romano',
    'Superman',
  ],
  'Costas · pernas': [
    'Levantamento terra convencional',
    'Levantamento terra sumô',
  ],
  'Ombros': [
    'Desenvolvimento com halteres',
    'Desenvolvimento militar com barra',
    'Desenvolvimento na máquina',
    'Desenvolvimento no Smith',
    'Desenvolvimento Arnold',
    'Elevação lateral com halteres',
    'Elevação lateral na polia',
    'Elevação lateral na máquina',
    'Elevação frontal com halteres',
    'Elevação frontal na polia',
    'Crucifixo inverso com halteres',
    'Crucifixo inverso na máquina',
    'Crucifixo inverso na polia',
    'Face pull na polia',
    'Remada alta com barra',
  ],
  'Trapézio': ['Encolhimento com halteres', 'Encolhimento com barra'],
  'Bíceps': [
    'Rosca direta com barra reta',
    'Rosca direta com barra W',
    'Rosca direta na polia',
    'Rosca alternada com halteres',
    'Rosca simultânea com halteres',
    'Rosca martelo com halteres',
    'Rosca martelo na polia',
    'Rosca Scott com barra W',
    'Rosca Scott na máquina',
    'Rosca concentrada',
    'Rosca inclinada com halteres',
    'Rosca inversa',
  ],
  'Tríceps': [
    'Tríceps na polia com corda',
    'Tríceps na polia com barra',
    'Tríceps unilateral na polia',
    'Tríceps testa com barra W',
    'Tríceps testa com halteres',
    'Tríceps francês com halter',
    'Tríceps francês na polia',
    'Tríceps coice com halter',
    'Mergulho no banco',
    'Supino fechado',
  ],
  'Antebraços': [
    'Rosca de punho',
    'Rosca de punho inversa',
    'Caminhada do fazendeiro',
  ],
  'Abdômen': [
    'Abdominal tradicional',
    'Abdominal na máquina',
    'Abdominal na polia',
    'Abdominal bicicleta',
    'Abdominal infra',
    'Abdominal oblíquo',
    'Elevação de pernas deitada',
    'Elevação de joelhos suspensa',
    'Elevação de pernas na barra',
    'Prancha frontal',
    'Prancha lateral',
    'Prancha com toque no ombro',
    'Roda abdominal',
    'Rotação russa',
    'Press Pallof na polia',
    'Dead bug',
    'Bird dog',
  ],
  'Cardio': [
    'Caminhada na esteira',
    'Corrida na esteira',
    'Esteira inclinada',
    'Bicicleta ergométrica vertical',
    'Bicicleta ergométrica horizontal',
    'Bicicleta de spinning',
    'Elíptico',
    'Escada ergométrica',
    'Remo ergométrico',
    'Air bike',
    'Pular corda',
    'Polichinelo',
  ],
  'Corpo inteiro': [
    'Burpee',
    'Escalador (mountain climber)',
    'Swing com kettlebell',
    'Arremesso de bola na parede (wall ball)',
    'Corda naval',
    'Salto na caixa',
    'Agachamento com desenvolvimento (thruster)',
  ],
};

int suggestedTimedSets(String name) => switch (name) {
  'Agachamento isométrico na parede' ||
  'Prancha frontal' ||
  'Prancha lateral' ||
  'Prancha com toque no ombro' => 3,
  _ => 1,
};

int _suggestedDuration(String name, String focus) => switch (name) {
  'Agachamento isométrico na parede' ||
  'Prancha frontal' ||
  'Prancha lateral' ||
  'Prancha com toque no ombro' ||
  'Escalador (mountain climber)' ||
  'Corda naval' => 30,
  'Caminhada do fazendeiro' || 'Pular corda' || 'Polichinelo' => 60,
  _ => focus == 'Cardio' ? 600 : 0,
};

final _exerciseNames = [
  for (final group in _byGroup.entries)
    for (final name in group.value)
      (
        name: name,
        focus: group.key,
        durationSeconds: _suggestedDuration(name, group.key),
      ),
]..sort((a, b) => _normalize(a.name).compareTo(_normalize(b.name)));

String _normalize(String value) {
  const accented = 'áàâãéêíóôõúüç';
  const plain = 'aaaaeeiooouuc';
  return value.toLowerCase().replaceAllMapped(
    RegExp('[$accented]'),
    (match) => plain[accented.indexOf(match[0]!)],
  );
}

Future<ExerciseName?> pickExerciseName(BuildContext context) =>
    showDialog<ExerciseName>(
      context: context,
      builder: (_) => const _ExercisePicker(),
    );

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker();

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final search = _normalize(_query);
    final matches = _exerciseNames.where((exercise) {
      final text = _normalize('${exercise.name} ${exercise.focus}');
      return search.split(RegExp(r'\s+')).every(text.contains);
    }).toList();

    return AlertDialog(
      title: const Text('Adicionar exercício'),
      content: SizedBox(
        width: 420,
        height: 320,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Buscar por nome ou grupo muscular',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (value) => setState(() => _query = value.trim()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('Nenhum exercício encontrado.'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final exercise = matches[index];
                        return ListTile(
                          title: Text(exercise.name),
                          subtitle: Text(exercise.focus),
                          onTap: () => Navigator.pop(context, exercise),
                        );
                      },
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
          onPressed: () => Navigator.pop(context, (
            name: _query,
            focus: '',
            durationSeconds: 0,
          )),
          child: const Text('Escrever nome personalizado'),
        ),
      ],
    );
  }
}
