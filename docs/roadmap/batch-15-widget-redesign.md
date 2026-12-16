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
