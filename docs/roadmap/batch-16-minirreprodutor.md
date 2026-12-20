# Batch 16 — Minirreprodutor Miau

Issue https://github.com/claralimasilva/miau-treino/issues/141

## Etapa inicial — Barra fixa

- [x] Setas e concluir série fixos; Ficha expande no conteúdo sem cobrir a barra. Durante descanso, mostra Pular descanso.
- [x] Teste de widget em tela 320×480.
- [ ] Validar em aparelho físico com Spotify e YouTube Music.

## Objetivo
Criar o Minirreprodutor Miau, opcional, abaixo do card de exercício atual e também durante os descansos, para controlar músicas que já estão tocando em outros apps no Android, sem sair do treino.

## Etapa 16.1 — Integração Android
- [ ] Verificar compatibilidade real com MediaSessionManager/MediaController e NotificationListenerService, incluindo versões Android suportadas.
- [ ] Detectar sessões de mídia do Spotify, YouTube Music, Deezer, Apple Music e outros players compatíveis; priorizar sessão em reprodução e permitir escolher se houver várias.
- [ ] Integrar Kotlin ao Flutter por MethodChannel/EventChannel com estado inicial e callbacks de música, sessão, metadados e playback; liberar listeners ao sair do treino.
- [ ] Controlar play/pause, anterior, próxima e seek somente quando a sessão disponibilizar as ações; não iniciar reprodução automaticamente.
- [ ] Tratar ausência de sessão, desconexão, troca de app, permissão revogada e erros sem interromper treino ou descanso.

## Etapa 16.2 — Interface Miau
- [ ] Card compacto abaixo do card de exercício atual; disponível durante descanso sem deslocar controles essenciais. A tela de exercício deve caber integralmente na área útil, sem rolagem vertical com o minirreprodutor visível (incluindo o descanso).
- [ ] Capa (fallback com gatinho/patinha), título, artista e nome do aplicativo; truncamento acessível e layout responsivo.
- [ ] Controles anterior, play/pause e próxima; barra de progresso e tempo atual/duração quando disponíveis.
- [ ] Exibir automaticamente apenas com a preferência habilitada e uma sessão de mídia em reprodução. Manter o card e mostrar Tocar ao pausar pelo próprio minirreprodutor. Recolher em pausa externa, parada ou perda da sessão, e mostrar novamente ao retomar a música. Não reservar espaço quando oculto e sustentar o card durante transições breves de faixa. Preservar a preferência ao mudar de exercício.
- [ ] Usar layout adaptativo pela altura útil: reduzir ilustração e espaçamentos, manter controles de treino visíveis e utilizáveis; mover edição de carga e ficha para modal quando necessário. Não reduzir alvos de toque abaixo dos mínimos acessíveis. Em alturas extremas, priorizar controles de treino e usar modo compacto do player.
- [ ] Seguir temas rosa/neutro, claro/escuro, tipografia e cantos da família Miau.

## Etapa 16.3 — Ajustes, privacidade e desempenho
- [ ] Toggle persistente exclusivamente em Ajustes > Minirreprodutor, desligado por padrão. Não mostrar botão de ativar/desativar, solicitação de permissão ou atalho de configuração dentro do treino ou descanso. Explicar nos Ajustes que o acesso às notificações é abrangente e necessário para detectar sessões, com botão para configurações do Android e opção de revogar. Ao desligar, ocultar imediatamente e parar a observação de mídia; ao ativar, observar a sessão atual e mudanças de reprodução.
- [ ] Processar apenas informações de mídia indispensáveis no dispositivo. Não ler conteúdo de notificações alheias nem coletar histórico musical; não gravar metadados no backup, GymCats, logs ou Supabase.
- [ ] Não usar APIs externas, credenciais Spotify/Google ou servidor; não reproduzir áudio próprio nem tomar audio focus. Preservar som de alerta de descanso.
- [ ] Sem polling agressivo: usar callbacks de reprodução e mudanças de sessão enquanto treino/descanso estiver aberto e recurso ativo, mesmo com card oculto; atualizar progresso apenas quando visível, reduzir tamanho da capa e descartar recursos ao sair.
- [ ] Web/PWA: ocultar integração nativa indisponível; não prometer controle de outros apps no iPhone, navegador ou desktop.

## Etapa 16.4 — Validação e publicação
- [ ] Testes Kotlin e Flutter com sessões simuladas (permissão, metadados ausentes, múltiplas sessões, ações indisponíveis, pause/seek, desconexão).
- [ ] Testes de layout pequeno (320×480 e 360×640 de área de tela), fontes grandes, insets do sistema, temas, visibilidade do card e regressão de cronômetro/séries/descanso. Verificar que a tela principal não exige rolagem quando o player está visível; ajuste de detalhes em modal separado.
- [ ] Validar APK com Spotify e YouTube Music em dispositivo real; checar comportamento com áudio pausado, app fechado, troca de música e revogação de permissão.
- [ ] CI Android e Web sem regressões, README, changelog e versionamento conforme fluxo de releases existente.
- [ ] Manter PR independente da Conta Miau (#139) e dos lembretes (#140); não mesclar automaticamente.

## Critério de aceite
O usuário pode controlar uma música já reproduzida em outro app sem sair do exercício. A interface é compacta, opcional e segura; não afeta treinos, cronômetros ou notificações. Funcionalidades dependentes de uma sessão real devem ser identificadas como tal até validação no APK.

## Regra de layout confirmada
- [ ] Quando o minirreprodutor estiver oculto (recurso desativado ou sem música), manter exatamente o layout atual da tela de exercício e descanso, inclusive dimensões, espaçamentos e comportamento de rolagem existentes; não reservar altura para o player.
- [ ] Quando estiver visível, compactar somente o necessário, conforme a altura útil da tela. Preservar o máximo possível do layout original em telas altas. Em telas menores, adaptar ilustração, espaçamentos e card de mídia para manter os controles de treino visíveis sem rolagem.
- [ ] Ao ocultar novamente, restaurar imediatamente o layout original, sem perder exercício, série, cronômetro ou estado do descanso.
- [ ] Teste de regressão visual dos estados oculto/desativado em comparação com a interface atual.


## Ajustes do GymCats incluídos na mesma entrega
- O botão Nova publicação sai da frente do campo enquanto o teclado virtual está aberto. O gesto de Home na borda inferior do Android não começa uma rolagem no feed.
- O card mostra até três comentários recentes, com data e hora local abaixo do nome e expansão individual para textos longos.
- Comentar e a contagem de comentários abrem a mesma lista paginada do mais antigo para o mais novo. A contagem de reações abre a lista de quem reagiu, dentro do grupo.
- A migração `supabase/sql/batch_16_gymiau_comment_preview.sql` deve ser validada e aplicada antes da publicação. Consultas antigas continuam aceitando a ordem padrão do APK anterior; os clientes novos negociam a ordem crescente. Nada é gravado em backup ou Supabase pelo minirreprodutor.

## Roteiro de validação em aparelho
1. Em Ajustes → Minirreprodutor, ativar e conceder acesso às notificações no Android. Com Spotify ou YouTube Music já tocando, abrir um exercício.
2. Trocar faixas pelo Miau e pelo player original e conferir que o card não pisca. Pausar pelo Miau e retomar por Tocar no próprio card. Pausar pelo Android ou app de origem e conferir que o card se recolhe; retomar externamente para ver o card voltar. Conferir progresso e seleção de outra sessão compatível.
3. Concluir uma série com música, verificar o descanso e Pular descanso, testar as setas e abrir a ficha. Repetir em tela pequena, modo escuro e fonte ampliada.
4. Revogar a permissão nas configurações ou desligar o recurso. Confirmar que o card some, o treino segue e o alarme de descanso funciona.
5. Depois da migração, validar no GymCats com duas contas de teste do mesmo grupo: comentários do card, datas, Ver mais, ordem do painel, contadores e Enviar sem sobreposição.
