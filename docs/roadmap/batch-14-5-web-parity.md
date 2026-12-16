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

## Etapa 6 — Web Push (implementação preparada, implantação pendente)

- Lembretes opcionais por dispositivo; iOS/iPadOS 16.4+ instalado, permissão explícita e conta apenas para push, não para treino offline. Horário habitual e dias no fuso do navegador; envio programado aproximadamente uma hora antes. Consentimento de 30 dias, até 5 dispositivos por conta; alteração do horário, restauração e logout removem consentimento local e tentam cancelar inscrição. Botão Desativar também remove registro remoto quando conectado.
- Worker valida consentimento e prazo, exibe texto genérico e abre somente o escopo do Miau Treino. Nenhuma credencial de conta, informação de exercício ou saúde na notificação. A tabela é exclusiva deste app, sem grants a anon/authenticated. Endpoint restrito a provedores push conhecidos; servidor valida JWT via Auth e expected_user. Claim diário atômico, limpeza de registros expirados/404/410; sem repetição após falha ambígua. Cache de consentimento não contém tokens de login.
- Não promete alarme de descanso com app fechado, não usa polling de sessão nem agenda cada intervalo remoto. Mantém aviso visual/som quando visível; push de descanso exigiria outro protocolo de cancelamento e não é confiável para segundos.
- Supabase já possui pg_cron, pg_net e Vault (consulta somente leitura). Não aplicar SQL ou publicar cron antes da revisão e CI. Não há credenciais VAPID configuradas nesta etapa.
- Produção: gerar um par VAPID dedicado ao Miau Treino em ambiente seguro (não commitar chave privada), cadastrar secrets MIAU_TREINO_VAPID_PUBLIC, MIAU_TREINO_VAPID_PRIVATE, MIAU_TREINO_VAPID_SUBJECT (mailto válido, nunca localhost), MIAU_TREINO_PUSH_CRON_SECRET (aleatório >=32 caracteres), MIAU_TREINO_PUSH_ENABLED=true somente após testes. Guardar o mesmo segredo de cron no Vault como miau_treino_push_cron_secret. Aplicar migration SQL, revisar advisors, implantar Edge Function miau-treino-web-push com verify_jwt=false (validação própria /auth/v1/user e segredo de cron), testar chamadas autorizadas/negadas e entrega real, então executar script production/miau_treino_web_push_schedule.sql. Desativar com MIAU_TREINO_PUSH_ENABLED=false e remover job dedicado, sem tocar nos demais apps.
- Limites: 40 envios por ciclo de cinco minutos, melhor esforço, entrega pode atrasar, lease manual de 30 dias e possibilidade de descarte sem retry. Exige validação Deno/web-push em runtime real, Safari físico e cotas de Edge Functions/Cron. Não anunciar disponível até ativação.
- Referências: https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/ e https://supabase.com/docs/guides/functions/schedule-functions.

- Testes JS do worker verificam mensagem de outro app, ID divergente, consentimento inexistente/expirado/revogado, texto fixo e clique restrito ao escopo Miau Treino. O token de cron e VAPID privado não são acessíveis pelo conector; configurar em ambiente seguro antes de ativar.

## Etapa 7 — Revisão e preparação de produção (16/12/2026)

- Etapa 5: Flutter quality e Flutter Web aprovados no commit 58057eff.
- Etapa 6: SQL (run 49834809077) aprovado, incluindo isolamento, quota/expiração e claim diário; correção do lint curly_braces_in_flow_control_structures em web_push_browser.dart após falha 49834806234. A nova revisão exige CI completa.
- Produção: migration batch_14_5_01_web_push aplicada; Edge Function miau-treino-web-push v1 implantada. Consulta confirmou RLS ativo, anon/authenticated sem acesso à tabela nem ao RPC de claim, service_role com acesso e zero inscrições; cron dedicado inexistente. O código exige flag de ativação e todos os segredos; não foi ativado nem testado envio real.
- Security advisor: INFO de RLS sem políticas é intencional para a tabela exclusiva do serviço, e para as sete tabelas privadas Gymiau preexistentes. WARN preexistente sobre proteção de senhas vazadas no Auth compartilhado não alterado.
- O conector não possui operação para gravar secrets de Edge Functions. Gerar VAPID em máquina confiável (por exemplo npx web-push@3.6.7 generate-vapid-keys), cadastrar as chaves e o segredo do cron conforme etapa 6, sem colá-los em issues, commits ou chats. A flag deve permanecer falsa até configurar o Vault e validar a função; só então ativar e agendar. A migração já está aplicada e não deve ser reaplicada.
- Pendente: confirmar todos os checks da revisão final, testar autorização/entrega em navegador real, recuperação de senha, sincronização entre aparelhos, câmera HEIC e Safari instalado. O painel Hoje não conclui séries diretamente; abre o mesmo controlador de treino. O redesign dos widgets Android permanece no Batch 15.

### Checklist físico (iPhone/iPad)
1. Instalar e abrir pelo ícone; alternar temas, orientar tela e aumentar a fonte.
2. Criar ficha com exercício por tempo e carga; iniciar descanso, bloquear tela, retornar; voltar para Hoje e retomar; recarregar e verificar prazo sem duplicar séries.
3. Entrar na Conta Miau, recarregar, sincronizar com Android, exportar/importar JSON, sair e verificar isolamento; testar confirmação/recuperação de senha quando disponível.
4. Abrir grupos, publicar por câmera/galeria, testar HEIC e JPG, recortar avatar e capa, salvar card de treino/medalha.
5. Depois de provisionar segredos: optar por Web Push, testar entrega com app fechado, alterar dias/horário e reautorizar; desligar, sair, confirmar que não chega novo lembrete. Não esperar alarmes exatos.
