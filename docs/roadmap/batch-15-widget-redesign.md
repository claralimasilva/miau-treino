# Batch 15 — redesign de widgets

Issue #133. Base main após merge do Batch 14.5; não alterar web, Gymiau ou integração fitness neste batch.

## Etapa 1 — diagnóstico e hierarquia
- O provider confundia o índice de paginação com o exercício atual e o alvo do Feito. A projeção Kotlin agora mantém o índice da sessão como destaque e pagina apenas os outros exercícios. Sem sessão, navega só pela prévia; invalida a interpretação antiga das páginas.
- A ação principal tem Iniciar treino (prévia, abre confirmação existente), Feito (conclusão integral), Pular descanso, Finalizar ou Abrir treino (concorrência). Não cria sessão pelo toque no corpo nem altera a regra de histórico.
- Ao confirmar início vindo do widget, abrir o primeiro exercício em vez de só a lista.
- Testes unitários da projeção. Layout XML existente ainda não finalizado; CI e teste físico pendentes.

## Proposta visual para os quatro formatos
As quatro referências originais do Batch 12.5 não puderam ser recuperadas; usar a descrição da issue #129 e as correções solicitadas na #133. Protótipos conceituais, não capturas.
- 2×2: ficha e posição, exercício atual, dados essenciais e ação principal. Descanso substitui os dados pela contagem e próxima série/exercício. Evitar controles competindo com nome longo.
- 4×2: cabeçalho compacto, destaque de exercício à esquerda e ações à direita, progresso; um próximo exercício se houver espaço.
- 4×4: destaque em card contrastante, progresso segmentado, próximos exercícios rotulados, controle de descanso.
- 4×6: destaque persistente, seletor de fichas na prévia, lista de outros exercícios com conclusão individual, paginação independente.
- Tema rosa/neutro e claro/escuro, fontes existentes e patinha discreta. Não copiar a estética vinho do exemplo.

## Próximas etapas
1. Hierarquia funcional (este commit).
2. Layouts RemoteViews responsivos, paletas, espaçamento, estados e prévias.
3. Revisar comandos e propriedade da sessão, incluindo retorno do app e toques concorrentes.
4. Descanso, atualização, abertura contextual e casos de processo morto.
5. Testes, README e revisão final (matriz Smart Launcher e launcher padrão pendente de aparelho).

## Etapa 2 — XML e identidade visual

- Quatro formatos e legado reestruturados em RemoteViews, com cabeçalho/patinha, status, progresso, card destacado, nome/métricas separados, ação primária de alto contraste, lista secundária e controles de paginação/descanso. Paletas rosa/neutra e claro/escuro com cores específicas para destaque e texto. No compacto, ícones Trocar/Desfazer têm descrições de acessibilidade; em tamanhos maiores, rótulos completos.
- Capacidade de linhas depende da altura efetiva e da escala de fonte; espaços reduzidos priorizam exercício atual e ação principal. 4×2 baixo pode mostrar só o principal, 4×4 com altura mínima pode mostrar uma linha secundária, formatos maiores exibem até três secundárias. Sem áreas de peso vertical forçadas. Legado muito baixo é informativo.
- Descanso mostra nome, contagem nativa e próxima série/exercício, sem temporizador extra. Seleção de fichas no tamanho grande quando couber; progresso/paginação ocultados quando reduzidos.
- Testes Kotlin de capacidade e script de contrato XML/IDs/RemoteViews na CI. Não são capturas nem prova de renderização no Smart Launcher. Ajustes finos após teste físico.

## Etapa 3 — comandos e propriedade da sessão
- Gravação confirmada da sessão antes do handoff nativo. Se a gravação falhar ou retomada ocorrer antes do handoff, Flutter conserva a versão em memória e tenta persistir novamente. Engine recém-anexado bloqueia comandos; só libera após pausa e entrega explícita; processo sem engine usa sessão persistida.
- Comandos validam revisão, identidade do widget, alinhamento de IDs e índice, e journal de restauração. Toast explica recusa por concorrência/revisão ou erro de gravação; atualiza todos os widgets. Não cria sessão/histórico/check-in.
- Feito integral remove prazo do exercício por duração e guarda contagem anterior em beforeCheck compatível com Dart; Desfazer nativo restaura snapshot anterior com nova revisão. Flutter preserva contagem anterior ao retomar/desmarcar, sem apagar séries detalhadas anteriores à marcação.
- Corrigido início confirmado pelo widget para abrir o exercício mesmo em sessão nova.
- Testes Kotlin de propriedade, timer, projeção e contagem; teste Dart de persistência. Ainda não prova funcionamento em launcher físico. Abertura contextual e descanso serão revisados na etapa 4.

## Etapa 4 — descanso e abertura contextual
- Corrigido lint Dart de handoff. Solicitações de abertura são serializadas e preservadas quando uma janela ou transição impede navegar; retomada consulta novamente, sem fechar editor à força. Intent consumido não é reaproveitado na recriação da Activity.
- Sessão retomada aplica o snapshot salvo, não uma comparação com cache já recarregado. Descanso atual recalculado no primeiro frame; treino integralmente concluído sem descanso abre lista com Finalizar. Notificação de descanso usa a mesma abertura contextual.
- Descanso usa prazo persistido e token único. Recuperação após boot/mudança de horário só rearma token pendente que corresponde à sessão/consentimento. Callback antecipado rearma em vez de tocar; expiração nativa muito antiga não toca som (janela de 60 s). Pular/±15 s não registram novas séries. Testes Kotlin de último descanso, limite inferior e idempotência.
- A entrega de alarmes pode atrasar por restrições do Android; bloqueio de concorrência e janelas abertas são preservados. Testes físicos com Smart Launcher, processo encerrado e reinício pendentes.

## Etapa 5 — validação final

- Projeção de séries concluídas/total adicionada e atualizada também nos comandos Kotlin. A ação Feito continua integral, sem inventar métricas. Paginação não aparece após conclusão integral.
- README e changelog atualizados. Scripts e testes verificam a estrutura dos recursos, projeção, revisão e propriedade, persistência, desfazer e transições. Revisão final da CI pendente.
- Matriz física a executar no Smart Launcher e no launcher padrão após instalar APK da main. Não houve captura real nem teste físico; os exemplos da etapa 1 são conceituais.

| Cenário | Resultado esperado |
|---|---|
| 2×2, 4×2, 4×4, 4×6 e tamanho legado | Destaque legível, ação primária sem cortes; tamanhos mínimos podem ocultar extras |
| Rosa/neutro, claro/escuro, fonte aumentada | Contraste e controles legíveis; reduzir lista antes de esconder ação |
| Prévia, Trocar, mais de quatro fichas | Seleção sem iniciar ou alterar rotação |
| Iniciar treino, Feito, Desfazer | Confirmação inicial, conclusão integral, restauração de progresso anterior |
| Dois widgets, toques repetidos, app em primeiro/segundo plano | Revisão rejeita comandos desatualizados e não sobrescreve sessão |
| Exercícios de duração e carga | Dados reais; timer concluído limpo; métricas anteriores preservadas |
| Descanso intermediário/final, pular e ±15 s | Prazo comum, próxima série/exercício, nenhuma série inventada |
| Processo encerrado, reinício, alarmes restritos | Recuperação do estado; alerta quando permitido, sem garantia de pontualidade |
| Tocar corpo/notificação e sessão concluída | Abre exercício/descanso ou lista para finalizar, sem salvar histórico por conta própria |
| Reset, backup/restore e offline | Nenhum check-in automático, sem alteração paralela do Gymiau |

Referências originais do Claude indisponíveis; confirmar a aparência com a mantenedora pelo APK real. Não confundir teste de recursos XML com renderização em launcher.

### Hierarquia dos widgets — teste no launcher Android

- Adicione um widget novo de cada formato no launcher: **2×2, 4×2, 4×4 e 4×6**. As dimensões disponíveis variam por launcher. Confira também uma instalação que manteve o widget de uma versão anterior.
- Antes do treino, confirme o nome da ficha e **Começar treino**. Esse botão abre o mesmo fluxo do app; apenas instalar o widget não deve iniciar uma sessão.
- Inicie um treino com, por exemplo, três séries de 20 s e um próximo exercício. Na primeira série, confira **Série 1 de 3**. Com uma série já registrada, confira **Série 2 de 3**. Nos tamanhos maiores, confira a prévia dos exercícios seguintes e **Abrir treino** onde couber.
- Com a sessão concedida ao widget, toque em **Concluir exercício**. Essa ação conclui as séries restantes daquele exercício usando o comando existente, não registra uma só série. No app, abra o treino e confirme que o exercício certo foi concluído. Com o app ainda dono da sessão, o widget deve abrir o app em vez de editar a sessão.
- No descanso, observe o cronômetro real e **A seguir**. Nas larguras compatíveis, toque **+15 s** e confira o novo prazo, depois use **Pular descanso**; nenhum tamanho mostra um botão de diminuir tempo. Se não houver espaço para **+15 s**, **Pular descanso** tem prioridade.
- Em cada formato, teste a fonte padrão e ampliada e os temas claro/escuro. Nos formatos baixos, os controles essenciais ficam fixos e os detalhes de navegação podem ficar ocultos. O teste XML não substitui esta conferência física.
