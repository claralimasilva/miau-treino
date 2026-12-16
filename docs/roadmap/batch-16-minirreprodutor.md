# Batch 16 — Minirreprodutor Miau

Issue https://github.com/claralimasilva/miau-treino/issues/141

## Objetivo
Criar o Minirreprodutor Miau, opcional, abaixo do card de exercício atual e também durante os descansos, para controlar músicas que já estão tocando em outros apps no Android, sem sair do treino.

## Etapa 16.1 — Integração Android
- [ ] Verificar compatibilidade real com MediaSessionManager/MediaController e NotificationListenerService, incluindo versões Android suportadas.
- [ ] Detectar sessões de mídia do Spotify, YouTube Music, Deezer, Apple Music e outros players compatíveis; priorizar sessão em reprodução e permitir escolher se houver várias.
- [ ] Integrar Kotlin ao Flutter por MethodChannel/EventChannel com estado inicial e callbacks de música, sessão, metadados e playback; liberar listeners ao sair do treino.
- [ ] Controlar play/pause, anterior, próxima e seek somente quando a sessão disponibilizar as ações; não iniciar reprodução automaticamente.
- [ ] Tratar ausência de sessão, desconexão, troca de app, permissão revogada e erros sem interromper treino ou descanso.

## Etapa 16.2 — Interface Miau
- [ ] Card compacto abaixo do card de exercício atual; disponível durante descanso sem deslocar controles essenciais.
- [ ] Capa (fallback com gatinho/patinha), título, artista e nome do aplicativo; truncamento acessível e layout responsivo.
- [ ] Controles anterior, play/pause e próxima; barra de progresso e tempo atual/duração quando disponíveis.
- [ ] Recolher/expandir, guardar preferência e ocultar se não houver sessão válida; preservar estado ao mudar de exercício.
- [ ] Seguir temas rosa/neutro, claro/escuro, tipografia e cantos da família Miau.

## Etapa 16.3 — Ajustes, privacidade e desempenho
- [ ] Toggle opcional nos Ajustes, desligado por padrão. Explicar que o acesso às notificações é abrangente e necessário para detectar sessões, com botão para configurações do Android e opção de revogar.
- [ ] Processar apenas informações de mídia indispensáveis no dispositivo. Não ler conteúdo de notificações alheias nem coletar histórico musical; não gravar metadados no backup, Gymiau, logs ou Supabase.
- [ ] Não usar APIs externas, credenciais Spotify/Google ou servidor; não reproduzir áudio próprio nem tomar audio focus. Preservar som de alerta de descanso.
- [ ] Sem polling agressivo: usar callbacks, atualizar progresso apenas quando visível, reduzir tamanho da capa e descartar recursos ao sair.
- [ ] Web/PWA: ocultar integração nativa indisponível; não prometer controle de outros apps no iPhone, navegador ou desktop.

## Etapa 16.4 — Validação e publicação
- [ ] Testes Kotlin e Flutter com sessões simuladas (permissão, metadados ausentes, múltiplas sessões, ações indisponíveis, pause/seek, desconexão).
- [ ] Testes de layout pequeno, fontes grandes, temas e regressão de cronômetro/séries/descanso.
- [ ] Validar APK com Spotify e YouTube Music em dispositivo real; checar comportamento com áudio pausado, app fechado, troca de música e revogação de permissão.
- [ ] CI Android e Web sem regressões, README, changelog e versionamento conforme fluxo de releases existente.
- [ ] Manter PR independente da Conta Miau (#139) e dos lembretes (#140); não mesclar automaticamente.

## Critério de aceite
O usuário pode controlar uma música já reproduzida em outro app sem sair do exercício. A interface é compacta, opcional e segura; não afeta treinos, cronômetros ou notificações. Funcionalidades dependentes de uma sessão real devem ser identificadas como tal até validação no APK.
