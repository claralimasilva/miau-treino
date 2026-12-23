# Auditoria incremental do Miau Treino

## Lote 3 · Notificações Web do Miau Treino

Implementação sobre a main `440932b`, em PR independente da revisão do treino. O escopo aprovado foi `treino-170-lembretes` e `gymcats-ios`.

| Tarefa | Evidência e impacto | Antes e depois |
| --- | --- | --- |
| `treino-170-lembretes` | A [issue #170] registra o preflight real em que a Vercel recebeu a origem do Pages. A função `supabase/functions/miau-treino-web-push/index.ts` confirmava a mesma restrição no código. | Antes, o navegador oficial não conseguia concluir o cadastro. A função agora permite Vercel e Pages por igualdade exata, responde com `Vary: Origin` e rejeita outras origens. O cron autenticado sem Origin mantém seu fluxo. |
| `gymcats-ios` | Em `web/miau-sw.js`, falhar ao focar a primeira janela interrompia a abertura. Uma notificação já exibida também perdia a validade do evento ao preparar o clique. | Se a janela do app fechar ou falhar ao focar, o worker tenta outra janela válida ou abre o endereço do app. O ticket vence com o aviso e fica reservado à janela escolhida quando o navegador fornece seu identificador. O grupo é resolvido pelo aviso e pela conta, conforme o fluxo Flutter já existente. |

### Validação e próximos passos

Passaram 10 testes Flutter na VM e 2 no Chromium headless em Fedora, com Flutter 3.50.1. Na VM e no Chromium, respostas simuladas validaram a resolução de dois grupos distintos e o descarte da rota ao trocar de conta. Passaram três fixtures Node 24 (`test/miau_treino_web_push_edge_fixture.mjs`, `test/gymiau_web_push_sw_fixture.mjs` e `test/gymiau_web_push_edge_fixture.mjs`), além da checagem de sintaxe do worker e da análise e formatação do teste Dart.

O sandbox usou notificações e respostas HTTP simuladas. Não houve disparo real, medição de desempenho ou mudança de migração, cron, VAPID, consentimentos, assinatura e atualizador. A validade do aviso passa a ser necessária ao tocar, inclusive para avisos criados com o worker novo. Para avisos antigos sem esse dado, a central do GymCats continua sendo o caminho para consultar os avisos ainda disponíveis.

Com autorização para implantação, publicar a função de lembretes e verificar o preflight da Vercel e do Pages. A entrega do GymCats depende da verificação dos gates existentes e de um piloto autorizado em iPhone com PWA instalado. Nesse piloto, conferir permissão explícita, app fechado, app aberto em outra aba, grupo correto e aviso com acesso removido. A revisão do código de treino segue no PR da Jade.

[issue #170]: https://github.com/claralimasilva/miau-treino/issues/170

## Lote 1 · Interface e usabilidade

Triagem de 23/12/2026. Implementação aprovada por Clara e isolada em `fix/lote-1-interface`, a partir de `origin/main` (`876d253`). A edição local preexistente de `analysis_options.yaml` em `fix/revisao-geral` foi preservada.

| Tarefa | Evidência e impacto | Comportamento proposto |
| --- | --- | --- |
| `treino-169-botao` | `lib/main.dart` aplica branco puro a “Começar treino” também no escuro. | Usar cor tonal com contraste nas seis paletas. Nas ações revisadas, aplicar 8 dp entre controles e linhas, 12 dp entre grupos e alvos de 48 dp. |
| `treino-169-aviso` | `lib/gymiau_compose.dart` e `lib/share_workout_card.dart` enviam avisos à tela base durante o modal. Júlio relatou aviso encoberto quando tentou publicar sem grupo. | Exibir erros de conta, grupo ou preparação no modal ativo e manter o card aberto. |
| `treino-169-safari` | `lib/gymiau_invite.dart` gera link do Pages. Clara confirmou que foi a origem aberta no Safari. `web/gymiau-invite.html` usa o host atual para montar o destino. | Gerar convites na Vercel. Oferecer destino oficial no link legado, preservando código validado, fallback Android e regras de origem da Conta Miau. |
| `treino-169-card` | `lib/share_workout_card.dart` fixa o gradiente rosa, inclusive no diálogo aberto pelo Histórico em `lib/main.dart`. | Usar a paleta ativa na prévia, no PNG e no GymCats, com contraste e identidade visual nos dois temas. |
| `treino-169-topo-ios` | `web/index.html` fixa a cor rosa do tema e o estilo padrão da barra. A faixa no PWA escuro foi relatada. A contribuição do WebKit e da área segura ainda é hipótese. | Investigar cor da barra e área segura em Safari e PWA. Confirmar em iPhone físico. |
| `treino-172-bairros` | Em `lib/weather_header.dart`, o campo opcional só dá um rótulo ao resultado da cidade. `lib/weather_controller.dart` encaminha a busca textual à API. | Mostrar bairro, município e UF na seleção. Validar cobertura e tamanho do índice proposto. Quando necessário, oferecer a aproximação pela cidade com rótulo explícito. |
| `treino-173-conquistas` | Em `lib/achievements_screen.dart`, o ícone só abre a prévia e exige outro toque. O fundo arredondado deixa cantos transparentes no PNG, que aparecem pretos no Story segundo o relato. | Preparar a medalha escolhida pelo ID, oferecer compartilhar ou salvar e gerar fundo opaco. Celebrar o resultado no texto e preservar o gesto explícito no Safari. |
| `treino-gymcats-scroll` | Evidência já registrada e confirmada em `lib/gymiau_feed.dart` e `lib/gymiau_posts.dart`. A altura muda entre o espaço de 160 dp, a imagem e o erro. Cada card recriado inicia outro GET autenticado. Efeitos de paginação, atualização e comentários ainda pedem teste. | Reservar área estável, exibir a imagem inteira e manter zoom no detalhe. Preservar posição e testar deduplicação e cache de memória limitado e isolado por conta e grupo. |

**Escopo.** Um PR para [#169], [#172], [#173] e a [rolagem do GymCats], conforme o agrupamento já registrado. O painel aponta ícones do Histórico e escala dos gatinhos como entregues no [#168]. O catálogo hierárquico sugerido pelo Saul permanece reservado no [#116]. O [Miau SDK] já cobre o contrato de layout e descreve o equivalente Kotlin. Se surgir um padrão novo reutilizável, combinar PR separado com Nana e documentar e testar o equivalente Kotlin sem dependência Flutter.

### Implementação e evidências

- Aparência e compartilhamento em `lib/main.dart`, `training_theme.dart`, `share_workout_card.dart`, `achievements_screen.dart` e `achievement_mascot.dart`. A Conta Miau e o grupo são verificados antes da captura do card. O teste do visitante verifica o aviso dentro do resumo. O teste do Story verifica a proporção 9:16 e a opacidade dos quatro cantos do raster.
- Convites e topo Web em `lib/gymiau_invite.dart`, `lib/training_browser_theme*.dart` e `web/{gymiau-invite.html,index.html,manifest.json}`. O tema do documento acompanha a aparência escolhida. A área segura continua sob responsabilidade do navegador e do layout existente. Cinco cenários de landing passaram no Node com host antigo/oficial, Android/Safari e convite duplicado.
- Feed em `lib/gymiau_feed.dart`, `gymiau_posts.dart`, `gymiau_view_cache.dart` e pontos de invalidação de conta e grupo. No teste com HTTP simulado, a posição do segundo post não se moveu quando a imagem anterior chegou. Após rolar para fora e voltar, o primeiro objeto continuou com um GET. Limites configurados do cache de bytes: 4 MiB, até 16 imagens e reaproveitamento por 15 s, por sessão e grupo. Esses limites descrevem o cache de bytes, sem medir memória total do app.
- Busca em `lib/weather_header.dart`, `weather_neighborhoods.dart` e `assets/weather/ibge-bairros-2022.json`. A malha nacional do [IBGE] gerou 17.575 registros em 895 municípios. O JSON tem 835.921 bytes em disco. Busca local sob demanda, com opção de cidade pelo Open-Meteo. Vila Velha, Fortaleza/CE, homônimos e acentos validados. O gerador reproduzível `tool/build_ibge_neighborhoods.py` verifica o ZIP pelo hash e usa `pyshp` e `shapely` apenas na geração. Os pontos representam áreas aproximadas, não endereços.

### Validação e próximos passos

Em Fedora, com Flutter 3.50.1, passaram 55 testes locais e 16 no Chromium headless. A análise estática dos arquivos Dart envolvidos e a checagem de formatação passaram. Build Web de release e build Android debug gerados localmente. O índice foi regenerado a partir do ZIP oficial e conferido byte a byte.

Pendente em aparelho: rolar para baixo e voltar com fotos retrato/paisagem no Android, comparar posição do primeiro item visível e contar GETs com o HTTP Inspector. No iPhone, conferir barra de status e safe area em claro/escuro, no Safari e no PWA instalado. Conferir também convites e os cantos do Story no Instagram. Não houve medição de CPU, bateria, memória total ou tempo em aparelho, nem alteração no SDK. Registrar o PR, evidências e pendências por ID na [ponte do Miau Tarefas] e aguardar avaliação de Clara antes do próximo lote.

**Resultado até aqui.** Revisão estática direcionada. Uma alteração desta auditoria, este Markdown. Testes, PR e medições ficam pendentes. A estabilidade do feed e a redução de GETs são melhorias esperadas. Ao concluir o lote, registrar status por ID, PR, testes, riscos e pendências na [ponte do Miau Tarefas].

[#116]: https://github.com/claralimasilva/miau-treino/issues/116
[#168]: https://github.com/claralimasilva/miau-treino/pull/168
[#169]: https://github.com/claralimasilva/miau-treino/issues/169
[#172]: https://github.com/claralimasilva/miau-treino/issues/172
[#173]: https://github.com/claralimasilva/miau-treino/issues/173
[rolagem do GymCats]: https://github.com/claralimasilva/miau-treino/issues/169#issuecomment-7975985391
[Miau SDK]: https://github.com/claralimasilva/miau-sdk/blob/main/docs/padroes-tecnicos.md
[ponte do Miau Tarefas]: https://github.com/claralimasilva/miau-tarefas/issues/1
[IBGE]: https://geoftp.ibge.gov.br/organizacao_do_territorio/malhas_territoriais/malhas_de_setores_censitarios__divisoes_intramunicipais/censo_2022/bairros/shp/BR/
