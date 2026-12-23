// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'miau_oauth_config.dart';

class WhatsNewScreen extends StatelessWidget {
  const WhatsNewScreen({super.key});

  static const _notes = [
    (
      icon: Icons.info_outline_rounded,
      title: 'Notas de atualização mais claras',
      description:
          'A atualização mostra as mudanças daquela versão, com as mesmas notas no Android e na web.',
    ),
    (
      icon: Icons.notifications_active_outlined,
      title: 'Avisos do GymCats na web',
      description:
          'Ao tocar em um aviso válido já recebido, o app tenta outra janela se a primeira falhar ou abre o aplicativo.',
    ),
    (
      icon: Icons.play_arrow_rounded,
      title: 'Inicie cada exercício',
      description:
          'A primeira série aguarda seu toque em Iniciar exercício. Ao retomar a sessão, o app lembra quais exercícios você iniciou.',
    ),
    (
      icon: Icons.timer_off_outlined,
      title: 'Fim do treino sem descanso extra',
      description:
          'Após confirmar a última série pendente, o app segue direto para salvar e avaliar, mesmo fora da ordem da ficha.',
    ),
    (
      icon: Icons.palette_outlined,
      title: 'Treino com as suas cores',
      description:
          'Começar treino acompanha o tema escuro, e os cards compartilhados usam a paleta que você escolheu.',
    ),
    (
      icon: Icons.emoji_events_rounded,
      title: 'Compartilhe suas conquistas',
      description:
          'Compartilhe pela lista de conquistas, com fundo opaco e formato vertical para Stories.',
    ),
    (
      icon: Icons.groups_outlined,
      title: 'Fotos do GymCats',
      description:
          'O espaço da foto fica reservado durante o carregamento, e novos convites abrem no endereço oficial do app.',
    ),
    (
      icon: Icons.location_on_outlined,
      title: 'Mais bairros na busca de clima',
      description:
          'Pesquise bairros do IBGE por município e estado ou use a temperatura aproximada da cidade.',
    ),
    (
      icon: Icons.history_rounded,
      title: 'Histórico organizado',
      description:
          'Editar avaliação, compartilhar e excluir agora ficam alinhados; a escala dos gatinhos vai do mais cansado ao mais feliz.',
    ),
    (
      icon: Icons.thermostat_outlined,
      title: 'Temperatura local',
      description:
          'Temperatura do bairro ou cidade abaixo da saudação, com localização opcional, atualização de hora em hora apenas com o app aberto.',
    ),
    (
      icon: Icons.share_outlined,
      title: 'Card compartilhável com clima',
      description:
          'Você escolhe se o card compartilhável mostra a temperatura e o nome do local, ou nenhum deles.',
    ),
    (
      icon: Icons.pets_rounded,
      title: 'Novos gatinhos de exercícios',
      description:
          'Cinco novos gatinhos: agachamento isométrico, leg press horizontal, remada na máquina, rosca Scott e tríceps francês.',
    ),
    (
      icon: Icons.timer_outlined,
      title: 'Descanso sem interrupção',
      description:
          'O descanso continua ao trocar de exercício ou consultar a ficha e reinicia ao concluir uma série de outro exercício.',
    ),
    (
      icon: Icons.replay_rounded,
      title: 'Confirme e refaça o exercício',
      description:
          'A última série pede confirmação; é possível voltar da avaliação e refazer somente um exercício concluído.',
    ),
    (
      icon: Icons.history_rounded,
      title: 'Avalie pelo Histórico',
      description:
          'Adicione ou edite a avaliação no Histórico e gere o card novamente com o gatinho correspondente.',
    ),
    (
      icon: Icons.notifications_active_outlined,
      title: 'Avisos durante o treino',
      description:
          'O cronômetro fica na gaveta quando você sai do app; o aviso de fim do descanso é breve e não aparece enquanto você está usando o Miau Treino.',
    ),
    (
      icon: Icons.groups_outlined,
      title: 'GymCats: abra o grupo certo',
      description:
          'Ao tocar numa notificação do GymCats, abra diretamente o grupo da publicação.',
    ),
    (
      icon: Icons.lock_reset_rounded,
      title: 'Recuperação de senha',
      description:
          'Use Esqueci minha senha na Conta Miau, informe o código recebido por e-mail e escolha uma nova senha.',
    ),
    (
      icon: Icons.notifications_active_outlined,
      title: 'Ícones e lembretes',
      description:
          'Ícones sem bordas brancas e frases de incentivo variadas, sem repetir até percorrer todas as opções.',
    ),
    (
      icon: Icons.photo_library_outlined,
      title: 'Publicações do GymCats',
      description:
          'A legenda aparece acima da foto ou do card de treino. Reações e comentários ficam no grupo da publicação, quando disponíveis.',
    ),
    (
      icon: Icons.list_alt_rounded,
      title: 'Ficha do treino na tela Hoje',
      description:
          'Toque no card Treino de hoje para consultar os exercícios sem iniciar a sessão.',
    ),
    if (trainingOAuthEnabled)
      (
        icon: Icons.account_circle_outlined,
        title: 'Conta Miau: login Google',
        description:
            'Entre com a sua Conta Miau pelo Google, no Welcome ou nos Ajustes. O acesso por e-mail continua disponível.',
      ),
    (
      icon: Icons.mark_email_read_outlined,
      title: 'Conta Miau: confirmação por código',
      description:
          'Cole o código recebido por e-mail, solicite outro quando necessário e confirme antes de sair da conta. Seus treinos locais são mantidos.',
    ),
    (
      icon: Icons.groups_rounded,
      title: 'GymCats mais rápido',
      description:
          'A lista de grupos é mantida ao alternar abas e pode ser atualizada manualmente.',
    ),
    (
      icon: Icons.waving_hand_rounded,
      title: 'Boas-vindas ao Miau Treino',
      description:
          'Entre na Conta Miau para usar seu nome ou continue offline. Escolha sua preferência de linguagem e, quando disponível, ative notificações no Welcome, sem novas perguntas de configuração ao entrar.',
    ),
    (
      icon: Icons.language_rounded,
      title: 'Novo endereço Web',
      description:
          'Acesse miau-treino.vercel.app no navegador. O novo endereço recebe as atualizações publicadas na versão Web.',
    ),
    (
      icon: Icons.palette_outlined,
      title: 'Seis paletas de cores',
      description:
          'Escolha Original, Neutro, Lavanda, Matcha, Pêssego ou Céu nos Ajustes. Use modo claro, escuro ou do sistema.',
    ),
    (
      icon: Icons.history_rounded,
      title: 'Histórico mais leve',
      description:
          'As sessões aparecem conforme você rola a tela, mesmo quando o histórico é grande.',
    ),
    (
      icon: Icons.emoji_events_rounded,
      title: 'Relatórios e conquistas mais leves',
      description:
          'Veja os itens em etapas. Os relatórios exportados continuam incluindo todas as sessões do período selecionado.',
    ),
    (
      icon: Icons.text_fields_rounded,
      title: 'Leitura mais confortável',
      description:
          'Os indicadores da tela inicial se adaptam melhor à largura e ao tamanho do texto.',
    ),
    (
      icon: Icons.info_outline_rounded,
      title: 'Versão nos Ajustes',
      description:
          'Confira a versão instalada na seção Sobre do Miau Treino, tanto no Android quanto na web.',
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
