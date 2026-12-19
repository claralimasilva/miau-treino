# Batch 14 — GymCats: Integrações fitness e check-ins automáticos

Checklist e critérios de aceite: issue #131.

Integração opcional Samsung Health via Android Health Connect, leitura de sessões autorizadas, sincronização periódica e ao abrir o app, check-in manual ou automático mediante consentimento separado, seleção de grupos, deduplicação e privacidade. Sem publicação retroativa automática, sem dados brutos de saúde na nuvem por padrão, sem promessa de sincronização instantânea.

Depende dos Batches 12 e 13. Atualizar branch com main antes de iniciar. Etapa 14.1 iniciada após merge do Batch 13.

Referências: https://developer.samsung.com/health/health-connect-faq.html e https://developer.android.com/codelabs/health-connect.

## 14.1 — Ponte nativa

- SDK AndroidX Health Connect 1.1.0, Android 8 (API 26) mínimo para o APK, provedor de saúde disponível a partir do Android 9. Android 8 mantém treino offline; Android 7 deixa de ser compatível com este build (revisar antes do merge).
- Consulta de disponibilidade, concessão real de READ_EXERCISE, detecção de recurso de leitura em segundo plano e revogação. Não solicita permissão em segundo plano nesta etapa.
- Tela de justificativa Android e alias para Android 14+. A política pública deverá ser alinhada à implementação final antes de distribuição.
- Sem leitura de sessões, persistência, envio ao Supabase ou tarefas periódicas nesta etapa.
- Testes de estado Dart; CI Android e teste físico pendentes. A integração visual virá na etapa 14.2.

## 14.2 — Integrações fitness nos Ajustes

- Entrada exclusiva do Android; tela dedicada com componentes e temas Miau.
- Status consultado no provedor, atualização ao retornar ao app, nova tentativa em caso de erro e autorização/ revogação explícitas. Distingue permissão de exercício de presença de dados Samsung Health.
- Instruções de compartilhamento Samsung Health → Conexão Saúde, compatibilidade e aviso de privacidade.
- Não simula última sincronização ou botão de importação: serão implementados com a leitura real de sessões na etapa 14.3. A publicação permanece desativada e não existe tarefa em segundo plano.
- Testes de widgets para concessão, recusa, revogação, incompatibilidade e recuperação de erro; validação CI e física pendentes.

## 14.3 — Leitura de sessões concluídas

- Consulta manual real ao Health Connect, limitada aos últimos 7 dias e ao pacote Samsung Health (com.sec.android.app.shealth). Verifica origem também no resultado; não presume relógio ou validação independente.
- Apenas ExerciseSessionRecord: exclui sessões futuras, inferiores a 1 minuto, fora do período e respiração guiada; modalidades desconhecidas recebem rótulo genérico. Não solicita passos, rotas ou outros registros. Paginação com limite defensivo (20 páginas, erro explícito se excedido), deduplicação por ID na consulta e nova verificação de permissão antes da entrega.
- Lista modalidade, início, duração, origem e horário da última consulta bem-sucedida na tela. Dados apenas em memória, limpos ao atualizar status, perder permissão ou retornar ao app. Sem histórico local, backup ou publicação; deduplicação persistente e sincronização automática ficam nas etapas posteriores.
- Testes Dart e Kotlin de validação, origem, duração e deduplicação. CI e teste físico pendentes.

## 14.4 — Consentimento e prévia do check-in

- Tela de configuração no Android, acessível também ao tocar em sessão consultada, com prévia Miau de modalidade, duração, data e origem. Não alega verificação independente.
- Carrega grupos atuais via Conta Miau. Nenhum grupo pré-selecionado sem autorização anterior. Escolha manual ou automática (desativada por padrão), seleção explícita, salvar e revogar autorização. Consentimento em armazenamento seguro local vinculado à conta, não incluído no backup; limpar ao sair da conta ou desconectar.
- Política pura de elegibilidade: conta atual, permissão ativa, sessão iniciada após autorização, sessão concluída e interseção dos grupos autorizados com os atuais. Ao salvar novamente, redefine o limite de ativação de modo conservador.
- Não usa a RPC existente de postagem em todos os grupos. Nenhum check-in é enviado ainda; envio manual/automático real depende de transporte com destinos imutáveis, deduplicação e validação server-side (14.5/14.6). A interface explica essa limitação.
- Corrige avisos de depreciação Material da CI anterior, seguindo o padrão do projeto. Testes da política adicionados; CI pendente.

## 14.5 — Detecção periódica local

- WorkManager, trabalho único a cada 15 minutos (intervalo mínimo, não garantia de execução), rede conectada e backoff exponencial. Sem permissão de background, não lê dados em segundo plano; leitura manual/foreground continua disponível.
- Autorização de background separada; configuração automática vinculada à conta e à ativação, com lease local limitado pela expiração da sessão e revalidado no foreground. O worker não tem token nem acesso remoto; a conta remota não é validada pelo worker. Logout, troca de conta, revogação e reset interrompem futuras detecções locais; geração impede que execução anterior escreva após cancelamento.
- Fila local de hashes SHA-256 de conta/origem/sessão, snapshot deduplicado das sessões elegíveis; não guarda modalidade, datas individuais, dados brutos ou credenciais. Excluída do backup do Android. Edições/exclusões refletidas na próxima leitura.
- Detecção ao abrir, durante uso do app e ao sincronizar manualmente; indicador de fila e última detecção. Sem transmissão até implementação do RPC, idempotência no servidor, deduplicação com treinos manuais e verificação de destinos. A fila não é comprovante de publicação.
- Corrige os oito avisos de blocos condicionais da análise anterior. Testes e build Android pendentes.

## 14.6 — Envio com escopo de grupo

- RPC exclusiva em migration batch_14_01, com autorização de ator, cota existente, destinos fixos, associação contínua e chave por conta/origem/sessão. API legada não publica rascunho fitness. Tombstone preserva deduplicação; ranking considera data da atividade em Fortaleza.
- Card PNG local de modalidade, duração, data e origem declarada; nenhum dado bruto, identificação de relógio, localização ou afirmação de verificação independente. Upload pelo bucket privado já existente.
- Confirmação manual após autorização; publicação automática somente no foreground com histórico local disponível. Releitura e validação da sessão, conta e consentimento antes do envio. Supressão conservadora de registros semelhantes no histórico local; não garante equivalência com treino manual realizado em outro aparelho.
- Worker Android continua detectando localmente: envio com app fechado ainda não implementado. Não entrega credenciais ao worker. Reenvio por identidade estável e sem republicar registros excluídos.
- Esquema de produção consultado sem alterar dados. Migração e testes adicionados ao GitHub; não aplicar no projeto compartilhado antes da revisão e CI SQL. Validação real de envio, build Android e teste físico pendentes.

## 14.7 — Entrega em segundo plano e revisão

- O WorkManager pode executar um motor Flutter sem interface para publicar até três sessões elegíveis por ciclo, apenas com permissão de leitura em segundo plano, consentimento automático, conta correspondente, sessão válida e aplicativo fora do primeiro plano. Sem rotação do refresh token no worker; sessão expirada requer reabertura do app. O Android pode adiar ou interromper a execução.
- O motor consulta novamente a autorização e os registros; evita publicar durante treino ativo/restauração e verifica sobreposição com histórico local. O servidor continua sendo a autoridade para identidade, grupos, cota e registros excluídos. Uma requisição já enviada pode terminar após revogação; não há garantia de cancelamento remoto instantâneo.
- A migração `20261216143644` (`batch_14_01_gymiau_fitness`) está aplicada no miau-apps. Em 16/12/2026 foram confirmados RLS nas sete tabelas privadas, ausência de leitura direta por authenticated, acesso anon negado às RPCs revisadas, wrapper público SECURITY INVOKER e rejeição de ator divergente em teste SQL com rollback. CI SQL do commit d14f0cb passou.
- Advisor: as sete tabelas privadas deliberadamente não possuem políticas permissivas; acessos autorizados passam pelas RPCs. Proteção de senha vazada desativada é uma configuração compartilhada do Auth, não alterada neste batch.
- Validação pendente: CI Flutter/Web/Android da revisão final, teste real de permissões, publicação com app fechado, mudança de conta, revogação, perda de rede, expiração da sessão e Samsung Health/Galaxy Watch. Não houve publicação real de dados de saúde durante esta revisão.
