# Batch 12.5 — Widgets interativos de treino na tela inicial

Issue #129 — checklist e critérios de aceite.

## Objetivo
Redesenhar os widgets Android do Miau Treino inspirando-se nas quatro referências enviadas pela mantenedora (widgets de treino exibidos no vídeo do Claude), preservando a estética Miau, os temas e a identidade do aplicativo. Executar após o Batch 12 e antes do Batch 13; independente da lógica social do Gymiau.

## Situação atual
Na main revisada, WorkoutWidgetProvider usa RemoteViews e o recurso workout_widget_info.xml. Exibe apenas o nome do próximo treino sugerido e abre a aba Hoje ao tocar. É necessário ampliar o widget para interações reais, não apenas redesenhar a aparência.

## Quatro formatos (dimensões em células aproximadas; adaptar aos dp e à grade do launcher)
- [ ] 4×2 compacto: bloco com letra/nome do treino selecionado e ação Trocar; contador de exercícios feitos/total; dois exercícios por página quando houver espaço, com nome, carga e séries/repetições ou duração/velocidade; controles de marcar/desmarcar e setas de paginação.
- [ ] 4×4 quadrado: cabeçalho com treino selecionado, Trocar, contador, desfazer e progresso segmentado por exercício; mensagem curta de incentivo no estilo Miau; lista de aproximadamente três exercícios por página, detalhes e observações disponíveis, marcação individual e setas.
- [ ] 2×2 pequeno: treino atual, desfazer, progresso segmentado, um exercício em destaque (nome e detalhes essenciais) e botão grande Feito/Concluir exercício; avançar ao próximo pendente após concluir, sem concluir outros exercícios; permitir correção.
- [ ] 4×6 grande: cabeçalho e progresso como 4×4; sequência de treinos A/B/C/D (ou nomes reais da ficha, sem limite artificial a quatro), com seleção e indicação do treino atual; lista detalhada de aproximadamente quatro exercícios ou mais conforme o espaço, incluindo observações; marcação individual, paginação e desfazer.
- [ ] Manter compatibilidade com tamanhos existentes e widgets instalados. Oferecer configurações úteis no seletor Android, prévias e layouts responsivos com degradação elegante para dimensões intermediárias.

## Interação e dados
- [ ] Exibir o tempo de descanso configurado na ficha quando disponível e o cronômetro regressivo do descanso ativo em todos os quatro tamanhos de widget; adaptar a quantidade de informações ao espaço disponível.
- [ ] Durante o descanso, mostrar tempo restante e próxima série (ou nome do próximo exercício no último descanso), com ações de pular descanso e ajustar tempo quando suportadas pelas regras do app. No 2×2, priorizar cronômetro e ação principal; nos maiores, manter também o contexto de progresso e exercícios.
- [ ] Usar o mesmo prazo persistido da sessão e a mesma lógica de descanso do Miau Treino, sem cronômetro paralelo. Sincronizar alterações entre app e widgets, inclusive com processo encerrado, tela bloqueada e após reinício; usar cronômetro nativo quando compatível, evitando atualizações periódicas a cada segundo via serviço.
- [ ] Ao terminar o descanso, atualizar a interface para a próxima série/exercício conforme a sessão, manter a notificação e som Miau existentes e evitar alarmes duplicados. Nunca concluir séries automaticamente nem iniciar descanso ao marcar integralmente um exercício se essa ação não prevê descanso no app. Testar pausa/retomada quando existente, pular, ajuste, expiração, troca de exercício, múltiplos widgets e abertura contextual da tela de descanso.
- [ ] Ao tocar no corpo do widget ou no nome do exercício (fora dos controles interativos), abrir o Miau Treino diretamente na sessão ativa e no exercício atualmente em andamento, restaurando série, cronômetro e tela de descanso quando aplicável. Se não houver sessão ativa, abrir a ficha do treino selecionado no widget; se não houver treino válido, abrir Hoje. Não iniciar, concluir ou reiniciar a sessão apenas pelo toque. Funcionar com app aberto, em segundo plano ou encerrado e com múltiplos widgets; testar todos os casos.
- [ ] Reutilizar regras da aba Hoje, sugestões de rotação e estado persistido de sessão; nenhuma ficha paralela ou progresso independente. Seleção manual não altera a rotação indevidamente nem descarta sessão ativa.
- [ ] Acionar comandos nativos no Android por PendingIntent identificável, sem exigir abrir o app para marcações normais; validar IDs de widget, treino, sessão e exercício. Implementar comandos idempotentes e persistência segura compatível com Flutter, inclusive processo encerrado.
- [ ] Marcar exercício como concluído usando as mesmas regras da ação de conclusão integral na ficha; não registrar cargas/repetições inventadas, não iniciar automaticamente descansos de séries que não foram registrados. Permitir desfazer a ação com segurança, sem apagar progresso anterior legítimo.
- [ ] Atualizar todos os widgets e a tela do aplicativo após alterações; evitar sobrescrita de sessão ativa, toques repetidos, perda de progresso, conflitos com backup/restauração ou mudança de conta. Exibir estado adequado sem treino, sem exercícios, concluído, treino em andamento e após reinício.
- [ ] Navegar entre páginas/exercícios sem marcar automaticamente; Trocar permite navegar/selecionar treino com proteção de sessão existente; abrir tela correta ao tocar no conteúdo; finalização integral do treino e salvamento de histórico devem seguir a confirmação/regras existentes no aplicativo, sem duplicar sessões ou compartilhar no Gymiau automaticamente.
- [ ] Exibir somente dados presentes na ficha: carga, séries, repetições, tempo, velocidade e observações conforme o tipo. PSE/RPE, drop set, rest-pause etc. aparecem apenas se houver dados correspondentes nas observações ou campos existentes; não criar novo sistema de prescrição neste batch.

## Identidade visual
- [ ] Aplicar tema rosa e tema neutro, variações claro/escuro, cantos arredondados, patinha/gatinho discreto, tipografia Miau (Nunito/Quicksand quando tecnicamente suportada por RemoteViews), contrastes acessíveis, áreas de toque adequadas e adaptação para nomes longos.
- [ ] Manter as referências de distribuição de conteúdo sem copiar a estética vinho/rosa do Claude literalmente. Propor protótipos visuais dos quatro formatos para aprovação da mantenedora antes da finalização do layout.

## Validação
- [ ] Testes de estado e comandos (marcar/desmarcar, desfazer, troca, paginação, atualização, duplicação e concorrência com app).
- [ ] Testes Android de layouts em diferentes dimensões e versões, incluindo launcher, processo morto, reinício, modo claro/escuro, tema neutro e uso offline.
- [ ] Conferir desempenho, evitar atualizações frequentes desnecessárias e atualizar README com os quatro widgets e screenshots aprovadas.

## Estado
Em implementação. Etapa 1: projeção somente leitura da sessão persistida, progresso, cronômetro nativo e abertura contextual de sessão ativa. Etapa 2 inicial: conclusão integral do exercício atual, desfazer a última conclusão nativa, pular descanso e handoff de sessão entre Flutter e Android. Layout provisório; seleção, paginação, ajuste de descanso e quatro formatos ainda pendentes. Não mesclar até concluir as demais etapas.

### Etapa 3 — protótipos nativos
Primeira versão XML dos quatro formatos e fallback para widgets antigos. Seletor com quatro entradas, layouts adaptados ao espaço, até 1/2/3/4 exercícios por página, controles individuais, progresso segmentado (até 12 marcadores) e descanso prioritário. Tema rosa claro/escuro pelo Android. Layouts são protótipos de implementação, ainda sujeitos à aprovação e ao teste real; tema neutro, tipografia e ajustes finais pendentes.


### Acabamento
Tema neutro independente nos ajustes dos widgets, seleção direta de fichas no formato maior em blocos de quatro, Nunito/Quicksand via recursos Android com fallback, README e checklist de validação física. Capturas reais e CI pendentes.
