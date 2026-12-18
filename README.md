# Miau Treino

[![Flutter quality checks](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml/badge.svg?branch=main)](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml)

Aplicativo pessoal para organizar treinos, registrar a evolução e colecionar conquistas, com a identidade visual dos apps Miau. Desenvolvido por Clara Cavalcante.

**[Abrir Miau Treino Web](https://miau-treino.vercel.app/)** · **[Baixar APK Android](https://github.com/claralimasilva/miau-treino/releases/latest/download/miau-treino.apk)** · [Releases](https://github.com/claralimasilva/miau-treino/releases)

Já usava o [endereço anterior (GitHub Pages)](https://claralimasilva.github.io/miau-treino/)? Ele continua disponível. Exporte um backup nele antes de trocar de endereço e importe na Vercel: o navegador guarda os dados separadamente em cada site.

## O que você pode fazer

- Criar, editar, excluir e ordenar fichas e exercícios; usar séries, repetições, carga, duração ou velocidade.
- Ver o próximo treino na tela Hoje, retomar sessões interrompidas, controlar séries e descanso e avaliar como foi o treino.
- Acompanhar histórico, grupos musculares, relatórios CSV/PDF, conquistas e recordes pessoais. Métricas não registradas em sessões antigas não são inventadas.
- Compartilhar cards de treinos e medalhas.
- Configurar mensalidade, horário e dias habituais de treino; usar alertas e widgets no Android. Os lembretes de treino alternam frases do gatinho, sem repetir a última notificação quando o histórico local está disponível.
- Usar o tema claro ou escuro do sistema e a Conta Miau opcional.

O Treino A é uma ficha inicial de exemplo. Você pode alterá-la ou excluí-la sem apagar o histórico.

## Instalar e atualizar

| Plataforma | Instalação | Atualização |
|---|---|---|
| Android APK | Baixe o APK pela release. Autorize a instalação pelo navegador quando solicitado. | Ajustes → Sobre o Miau Treino → Verificar atualização. O aplicativo confere o SHA-256 antes de abrir o instalador. |
| Chrome/Edge no Android ou computador | Abra a versão web, toque em Instalar app no aviso da tela Hoje ou em Ajustes → Sobre. | Salve o treino, feche todas as abas/janelas do app e abra novamente. |
| iPhone/iPad | Abra no Safari → Compartilhar → Adicionar à Tela de Início. O Safari não oferece a mesma API de instalação direta. | Feche o app web e reabra após a publicação. |

O botão nativo de instalação aparece quando o navegador oferece essa possibilidade. Fechar o aviso não elimina a opção dos Ajustes. A versão web pode funcionar offline depois de carregar online e concluir o cache. Login e sincronização precisam de internet. Não há APK ou widgets nativos na web. Os alarmes exatos de descanso continuam exclusivos do Android; lembretes Web Push dependem da ativação do serviço. Não limpe os dados do site sem guardar um backup.

## Recursos por plataforma

| Recurso | Android APK | Web / iPhone / iPad |
|---|---|---|
| Fichas, séries, cargas, duração, velocidade, histórico e relatórios | Disponível | Disponível |
| Treino em andamento e recuperação de sessão | Disponível | Painel na aba Hoje, com retomada no exercício |
| Descanso | Alarme nativo (sujeito às permissões) | Prazo persistido, aviso visual e som opcional quando visível |
| Conta Miau, backup JSON, sincronização, conquistas e Gymiau | Disponível | Disponível; conexão necessária para recursos de nuvem |
| Câmera, recorte de avatar/capa e cards | Disponível | Seletor do navegador, HEIC/HEIF se o codec for compatível, compartilhar ou salvar PNG |
| Lembretes com app fechado | Alarme nativo | Web Push preparado, ainda não ativado em produção |
| Widgets de tela inicial e Health Connect | Disponível quando suportado | Não disponível como PWA |

No iPhone/iPad, instale pelo Safari (Compartilhar → Adicionar à Tela de Início).
A PWA usa as mesmas regras de treino do APK; permissões, armazenamento, download e funcionamento em segundo plano dependem do navegador. O Web Push requer iOS/iPadOS 16.4+ e instalação na tela inicial; a entrega não é um alarme exato.
Consulte [a documentação do Batch 14.5](docs/roadmap/batch-14-5-web-parity.md) para os limites, implantação e validação física.

## Widgets Android

No seletor de widgets do launcher, procure **Miau Treino** e escolha um dos quatro formatos aproximados (2×2, 4×2, 4×4, 4×6). O conteúdo adapta-se ao espaço disponível; grades muito compactas reduzem os controles secundários. Widgets instalados antes da atualização continuam compatíveis.

- **2×2:** exercício em destaque, progresso e ação principal.
- **4×2:** visão compacta de até dois exercícios.
- **4×4:** exercício atual em destaque e até dois outros exercícios por página, conforme a altura.
- **4×6:** exercício atual em destaque, até três outros exercícios, seleção direta de fichas na prévia e Trocar para percorrer as demais.

Sem sessão, o widget mostra a ficha sugerida ou selecionada; toque em Iniciar treino para abrir a confirmação. Com o treino ativo, o destaque não muda ao paginar outros exercícios. Concluir exercício conclui o exercício inteiro, não uma única série; o progresso numérico mostra séries concluídas e prescritas. Para registrar uma série com métricas específicas, abra o exercício no aplicativo. Com sessão ativa, o treino em andamento tem prioridade. Concluir exercício e Desfazer atuam sobre a sessão local, sem inventar métricas e sem salvar o histórico automaticamente. Durante o descanso, o widget mostra o prazo da sessão e oferece Pular descanso e, quando houver espaço, +15 s. No app, +15 s fica junto ao cronômetro e só altera o descanso atual, não a ficha. A atualização ao expirar pode atrasar se o Android restringir alarmes.

O widget segue as cores e o modo Claro, Escuro ou Sistema selecionados em **Ajustes → Aparência**. Para ajuda com a instalação, abra **Aparência → Widgets**. As fontes Nunito/Quicksand são usadas nos recursos Android a partir da API 26, com fontes do sistema em versões anteriores. Ações podem ficar indisponíveis enquanto o app estiver gravando a sessão, para preservar os dados. Widgets funcionam localmente e não enviam check-ins automaticamente.

[Checklist de validação dos widgets — Batch 15](docs/roadmap/batch-15-widget-redesign.md#etapa-5--validação-final). Capturas reais dos quatro formatos ainda dependem do teste em launcher Android.

## Integrações fitness (Android)

Em Ajustes → Integrações fitness, autorize o Samsung Health a compartilhar exercícios pela Conexão Saúde (Health Connect). A integração requer Android 9 ou superior e provedor compatível; o APK tem mínimo Android 8. A versão web não oferece esse recurso.

**Hotfix de inicialização:** processamento automático em segundo plano e consultas fitness na abertura estão temporariamente pausados. A leitura explícita na tela Integrações fitness permanece disponível em dispositivos compatíveis.

A leitura consulta sessões concluídas dos últimos sete dias. Em Check-ins do Gymiau, selecione explicitamente os grupos e escolha confirmação manual ou publicação automática, desativada por padrão. O modo automático não publica treinos anteriores à autorização. O envio em segundo plano depende de permissão adicional, rede, sessão válida e agendamento pelo Android; não é instantâneo. Abra o app para renovar a sessão e sincronizar novamente. Desconecte ou revogue a autorização quando desejar.

Apenas modalidade, duração, data e origem declarada aparecem no card. Não são consultados passos, sono, frequência cardíaca ou rotas; dados brutos não integram o backup. A prevenção de duplicação com treinos manuais usa o histórico local, sem garantia de equivalência entre aparelhos. Check-ins importados não constituem verificação independente.

## Dados, Conta Miau e backup

- **Sem conta:** fichas e histórico ficam locais. A Conta Miau mantém a sessão entre reaberturas: no Android, armazenamento protegido pelo sistema; na web, armazenamento do navegador via Flutter Secure Storage/WebCrypto (HTTPS ou localhost). Não guarda a senha nem usa SharedPreferences para tokens. A web depende da disponibilidade do armazenamento, não equivale à proteção de um cofre nativo e não protege contra scripts maliciosos da mesma origem. Use Sair da conta em dispositivos compartilhados; limpar dados do site remove a sessão.
- **Conta Miau:** Ajustes → Conta Miau e backup. Entre com o e-mail dos demais apps Miau ou crie uma conta, confirme pelo código/link e entre.
- **Sincronização:** faça a primeira sincronização manual. Depois, se desejar, ative a sincronização a cada sete dias quando o app estiver aberto. Conflitos são apresentados para escolha manual; dados locais de outra conta não são enviados automaticamente.
- **Arquivo JSON:** exporte em Ajustes → Backup em arquivo → Exportar backup, sem precisar entrar na Conta Miau. Ao trocar de navegador, endereço, perfil do navegador ou aparelho, exporte pelo app antigo antes de limpar os dados: visitantes não sincronizam automaticamente. No novo endereço ou aparelho, importe o arquivo, revise a confirmação de substituição e guarde o original. O formato é compatível entre Android e web. Na web, o limite é 32 MB.
- **Troca de conta:** exporte primeiro, saia, apague dados locais e entre na outra conta. Não envie acidentalmente um histórico de outra pessoa. Evite editar os mesmos dados em duas abas do mesmo navegador.
- **Sessão interrompida:** no Android, ao reabrir, escolha continuar ou descartar a sessão. Na web, a aba Hoje mostra o treino salvo e permite retomá-lo diretamente no exercício. Se não for possível salvar, mantenha o app aberto e tente novamente. Se uma restauração falhar, reabra para recuperar o estado anterior.
- **Exclusões:** apagar dados locais (Ajustes → Dados e privacidade) não exclui a nuvem. Excluir backup do Miau Treino não exclui os backups dos demais apps. Excluir Conta Miau é global e irreversível para os dados na nuvem.
- O backup automático e a transferência do Android excluem dados privados do app; use JSON ou Conta Miau antes de trocar de aparelho. Se o navegador limpar o armazenamento, dados locais também podem desaparecer.

## Minirreprodutor no Android

O recurso é opcional e vem desligado. Em **Ajustes → Minirreprodutor**, há um guia ilustrado caso o Android mostre **Configuração restrita**. O aviso protege permissões sensíveis e não é, por si só, um diagnóstico de malware. Só conceda o acesso se confiar na origem do APK.

O Android concede acesso a notificações; o Miau Treino usa esse acesso para detectar e controlar sessões de música, sem ler o conteúdo de mensagens. Você pode deixar o recurso desligado ou revogar o acesso sem afetar seus treinos. [Saiba mais na Ajuda do Android](https://support.google.com/android/answer/12623953?hl=pt-BR).

## Capturas de tela

Capturas anteriores do aplicativo com dados de demonstração; podem não refletir o layout atual.

<p>
  <img src="docs/screenshots/inicio.png" alt="Tela Hoje com treino sugerido e sessões" width="250">
  <img src="docs/screenshots/serie.png" alt="Execução de uma série de treino" width="250">
</p>
<p>
  <img src="docs/screenshots/descanso.png" alt="Cronômetro de descanso" width="250">
  <img src="docs/screenshots/relatorios.png" alt="Relatórios de evolução" width="250">
</p>

Novas capturas em claro/escuro e a matriz de validação real estão descritas em [Validação e desempenho](docs/batch-4-validation.md). Não são utilizados protótipos como evidência de teste.

## Desenvolvimento

Flutter 3.50.3, Dart, Material 3, Java 21 e Android SDK. Dependências diretas incluem HTTP, secure storage, shared preferences, file selector, PDF, share plus, intl e UIcons. O lockfile é versionado.

```bash
flutter pub get
dart format --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

Para executar web local: `flutter run -d chrome`. Para gerar APK: `flutter build apk --release`. APK local não deve substituir uma release assinada com a chave oficial.

- `lib/main.dart`: navegação, execução, fichas, histórico e ajustes.
- `lib/models.dart`, `active_session.dart`, `training_store.dart`: modelos, recuperação, fila de gravações.
- `lib/cloud_*.dart`, `data_backup.dart`: Conta Miau, sincronização e backups.
- `lib/training_report.dart`, `report_exports.dart`, `reports_screen.dart`: relatórios.
- `lib/achievements_screen.dart`, `share_workout_card.dart`: medalhas e cards.
- `android/`, `web/`, `scripts/`: recursos nativos, PWA e cache.
- `test/`: testes automatizados. Veja [guia de release](docs/release.md) e [matriz de estabilidade](docs/batch-3-validation.md).

GitHub Actions valida formatação, análise, testes Flutter, testes Android quando aplicável e build web. Releases assinadas e Pages são publicados após os checks da main. O guia de release descreve os nomes dos secrets e como republicar; nenhum valor de secret deve entrar no repositório.

## Créditos

Desenvolvido por: Clara Cavalcante. [UIcons by Flaticon](https://www.flaticon.com/uicons). Fontes Quicksand e Nunito sob SIL Open Font License, licenças em `assets/fonts/`.


### Classificação Gymiau
A aba Classificação mostra dias ativos por participante atual do grupo. Semana começa na segunda-feira; mês e ano são os períodos do calendário corrente, e Geral considera todo o histórico ainda publicado no grupo. O dia é definido pela publicação, ou pela data da atividade para check-ins importados do Samsung Health, no fuso America/Fortaleza (UTC−3), igual para todos. Várias fotos/cards no mesmo dia contam uma vez; exclusão/moderação retira o registro do cálculo. Empates compartilham posição (1, 1, 3). Check-ins são declarados, não comprovação independente de exercício.
