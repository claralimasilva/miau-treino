# Batch 14.5 — Paridade APK/PWA

Issue #134 (antes Batch 16). Executar antes do Batch 15 (#133). A branch parte da main para não incorporar trabalho não aprovado do Batch 14 (#132); sincronizar com main após merge do Batch 14.

## Etapa 1 — Inventário inicial

| Recurso | Código compartilhado ou específico | Validação necessária |
|---|---|---|
| Fichas, sessões, séries, rotação, descanso, histórico | lib/main.dart, models.dart, active_session.dart, training_store.dart | Persistência e retomada Safari/iOS |
| Conquistas, temas, mensalidade e relatórios | lib/achievements_screen.dart, training_theme.dart, app_settings.dart, reports_screen.dart, report_exports.dart | Layout, datas, exportação PDF/CSV |
| Conta Miau e backups | cloud_client.dart, cloud_panel.dart, data_backup.dart | Login após recarga, conflito APK/PWA, arquivos |
| Gymiau | gymiau_screen.dart, gymiau_client.dart, gymiau_posts.dart, gymiau_feed.dart | Convites, fotos, capa, ranking e isolamento |
| Câmera/galeria e compartilhamento | gymiau_avatar.dart, gymiau_compose.dart, share_workout_card.dart | HEIC, permissões e fallback de download |
| Instalação/atualização/offline | pwa_install_web.dart, pwa_update_web.dart, web/miau-sw.js | Safari instalado, cache e atualização segura |
| Alarmes e lembretes | main.dart, app_settings.dart: canais nativos e condições kIsWeb | Alternativa web em primeiro plano e avaliação de Web Push |
| Widgets | Android RemoteViews, widget_snapshot.dart | Controle rápido dentro do app, sem alegar widget iOS |
| Health Connect | Batch 14 ainda não mesclado | Ver feed/ranking de check-ins; integração nativa não disponível no PWA |

O inventário identifica caminhos no código, não confirma execução física. O teste existente de persistência de sessão no Chrome é uma base, não substitui Safari.

## Ordem de implementação
1. Inventário e testes de regressão do núcleo web.
2. Sessões e descanso, alertas em primeiro plano e recuperação após suspensão.
3. Conta, backup, arquivos, mídia e Gymiau.
4. Experiência PWA/iPhone, instalação e atualização; controle rápido.
5. Avaliar Web Push com consentimento, segurança e limitações de entrega; não alterar backend compartilhado sem revisão.
6. CI e documentação; validação física registrada separadamente.

Preservar modo offline, dados pessoais e todas as funções Android. Não iniciar redesign dos widgets Android neste batch.

## Etapa 2 — Descanso e suspensão no navegador

- Reutiliza o prazo absoluto já persistido em ActiveSession; reconcilia também em visibilitychange/pageshow visível, sem depender de ticks durante suspensão. Eventos repetidos não concluem outra série.
- Aviso visual ao expirar; som Miau opcional nos Ajustes com botão de teste. Usa o WAV existente no APK, sem nova biblioteca. Áudio depende de políticas do navegador e não é reproduzido para descansos vencidos há mais de 30 segundos.
- Não agenda canal Android no navegador. Alarmes nativos permanecem intactos. Web Push e lembretes com app fechado ficam em etapa posterior.
- Adicionado teste de suspensão e retomadas repetidas. CI e teste Safari/iPhone físico pendentes. Cronômetros de exercício por tempo ainda precisam revisão de persistência separada.

## Etapa 3 — Conta e sincronização (revisão inicial)

- Incorporado Batch 14 já mesclado, preservando a limpeza de consentimento fitness ao trocar de conta.
- Serializadas leitura, renovação, entrada, confirmação e saída na instância compartilhada de MiauCloud. Evita duas renovações simultâneas no mesmo contexto Dart e sessão ressuscitada por renovação em andamento após logout. Falha transitória preserva os tokens para nova tentativa; sem fallback plaintext.
- Testes adicionados para renovação concorrente, logout durante renovação e recuperação após falha de rede. A proteção é por instância, não garante coordenação de diferentes abas/dispositivos.
- Backup continua com revisão otimista e associação de proprietário; sem alterações no Supabase nesta etapa. Verificação de arquivos/fluxo Safari, recuperação de senha e teste entre dispositivos ainda pendentes.

- Requisições de backup fixam o usuário associado ao cabeçalho e rejeitam respostas tardias após troca de conta. Um 401 antigo não desconecta uma nova conta. CI Chrome ampliada para testes de backup UTF-8, sincronização e conflitos, além da persistência de autenticação.

## Etapa 4 — Mídia e Gymiau

- Seletor comum para avatar, capa e post, com HEIC/HEIF no web, detecção pelos bytes e conversão JPEG local pelo codec do navegador quando disponível (Safari 17+ anuncia suporte HEIC). Navegador sem codec recebe orientação para usar JPG/PNG; nenhum serviço externo recebe a foto. Limites de arquivo e pixels continuam aplicados; os editores e reprocessamento removem metadados da fonte antes do upload. Não altera RLS/Storage.
- Cards de treino e conquistas (lista e popup) no web: PNG preparado antes do segundo toque de compartilhamento, que preserva ativação do usuário; opção independente Salvar PNG. Android mantém caminho nativo. Não afirmar que download solicitado foi concluído.
- Teste de identificação de formato e testes de transporte Gymiau incluídos no Chrome CI; sintaxe do JS validada no build. Decodificação HEIC real, câmera, foco/zoom, download e compartilhamento iPhone físico pendentes. Referências: https://webkit.org/blog/14445/webkit-features-in-safari-17-0/ e https://developer.mozilla.org/en-US/docs/Web/API/Web_Share_API.

## Etapa 5 — Instalação e acesso rápido

- iPhone/iPad: aviso dispensável com orientação real de Compartilhar → Adicionar à Tela de Início; Ajustes preserva acesso, instalação nativa quando navegador oferece prompt. Identificação inclui iPad em modo desktop. Sem simular instalação automática.
- Aba Hoje no web: sessão salva tem prioridade sobre ficha sugerida, com exercício, progresso, descanso pelo prazo e botão Continuar treino. Voltar para Hoje sem encerrar grava a sessão antes de sair. Ações de série e descanso permanecem no controlador original após abrir o exercício, sem editar métricas por uma segunda rota. Não é widget nativo nem conclusão direta na aba Hoje.
- Cronômetros de exercícios por duração agora persistem prazo junto à sessão, filtrando exercícios removidos/concluídos na leitura. Navegação compacta em telas menores de 360 px. Teste de serialização e testes JS de detecção iOS/iPadOS acrescentados; Safari real e layout pendentes.
