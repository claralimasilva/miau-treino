// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class WhatsNewScreen extends StatelessWidget {
  const WhatsNewScreen({super.key});

  static const _notes = [
    (
      icon: Icons.fitness_center_rounded,
      title: 'Deixe sua ficha do seu jeito',
      description:
          'Apague os treinos que você não usa mais. Se acabou de instalar o app, use o treino de exemplo como ponto de partida.',
    ),
    (
      icon: Icons.timer_outlined,
      title: 'Descanse no seu ritmo',
      description:
          'O descanso começa também depois da última série de cada exercício. Veja quanto falta, pule quando quiser ou ative o aviso de fim do descanso.',
    ),
    (
      icon: Icons.insights_rounded,
      title: 'Acompanhe seus treinos',
      description:
          'Abra os relatórios no Histórico para ver com que frequência você treinou e quanto tempo passou treinando.',
    ),
    (
      icon: Icons.ios_share_rounded,
      title: 'Compartilhe sua conquista',
      description:
          'Ao terminar, gere um cartão com a duração do treino e os grupos musculares para compartilhar.',
    ),
    (
      icon: Icons.dark_mode_outlined,
      title: 'Um visual novo para treinar',
      description:
          'O app acompanha o tema claro ou escuro do celular. Ícones, animações e telas foram ajustados para facilitar a leitura e a navegação.',
    ),
    (
      icon: Icons.pets_rounded,
      title: 'Um oi com seu nome',
      description:
          'Diga como quer aparecer na saudação da tela inicial. Você pode mudar o nome nos Ajustes.',
    ),
    (
      icon: Icons.system_update_alt_rounded,
      title: 'Atualizações nos Ajustes',
      description:
          'Ative o download automático das novas versões. Você confirma a instalação quando estiver pronta.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Novidades')),
    body: SafeArea(
      top: false,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: _notes.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final note = _notes[index];
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              leading: Icon(
                note.icon,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(note.title),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(note.description),
              ),
            ),
          );
        },
      ),
    ),
  );
}
