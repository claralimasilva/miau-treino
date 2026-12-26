# Candidato de transporte para a nova relação V2

Implementa somente as operações GET/POST/PATCH do cliente Dart para a relação candidata `miau_treino_backups_v2` do #183. O construtor atual de todos os consumidores mantém `isolatedBackupPilot=false`; apenas os testes habilitam a opção. Nenhum endpoint hospedado foi ativado.

O novo método não aceita uma revisão numérica V1; a revisão da relação V2 é UUID. A ausência de uma rota autorizada, erro HTTP ou retorno inválido nunca são tratados como autorização para escrever ou restaurar o legado. O início de V2 exige confirmação explícita do chamador e CAS normal das revisões posteriores. O retorno precisa corresponder ao proprietário, payload e revisão, com verificação da geração da sessão.

O piloto segue isolado da interface normal e da sincronização automática. A sincronização existente usa o transporte legado. A sobreposição de interface descrita abaixo é exclusiva de testes; não é uma integração ao app publicado.

O #183 demonstrou isolamento do V1 após dump/restore descartável PG17, mas ainda não prova rollback de uma revisão V2, autorização OAuth hospedada ou clientes reais instalados. O gate de produção permanece fechado.

## Importação explícita V1 → V2 no piloto

O planejador usa o contrato descartável `treino_import_v1_once` do [#183](https://github.com/claralimasilva/miau-treino/blob/468c9f93b9e745e27b22c9f7b0815d890efd23e2/docs/candidato/treino-183-import-once/README.md). O preview valida o backup V1 completo, verifica titular e app e compara o envelope com o backup local, exceto pela versão. Qualquer divergência bloqueia a importação, inclusive histórico local independente. Treino ativo e recuperação pendente também bloqueiam a operação. O preview e a execução preservam os dados locais.

Cada tentativa exige confirmação do plano exibido. O cliente revalida o backup local após a fila de autenticação e verifica a geração da sessão antes da requisição e ao tratar o retorno. A troca de sessão para a mesma conta também invalida o plano. O RPC recebe a revisão, o timestamp textual com sua precisão original e o JSON integral do V1. A comparação e a cópia são atômicas no servidor. Conflito de origem ou inicialização anterior encerra a tentativa sem usar escrita alternativa.

Em caso de resposta perdida, uma nova confirmação do mesmo plano em memória envia o mesmo snapshot. O recibo `imported` ou `already_imported` contém a revisão inicial histórica. O cliente consulta o estado atual do V2 após ambos os resultados. V2 ausente continua ausente, e uma revisão atual diferente da inicial é válida. O fluxo não restaura dados no dispositivo.

Os testes do cliente usam respostas HTTP sintéticas. A validação em Supabase hospedado e a proteção do recibo contra rollback do banco continuam pendentes. Todos os consumidores do app mantêm `isolatedBackupPilot=false`.

## Entrada visual descartável no CloudPanel

A própria interface `CloudPanel` tem uma construção `importFixture` exclusiva de testes. Para mostrar a ação exige simultaneamente modo debug, dart-define `MIAU_TREINO_IMPORT_UI_FIXTURE=true` e transporte injetado não persistente com `isolatedBackupPilot=true`, distinto do cliente global. Se qualquer condição faltar, não há ação de importação nem fallback ao cliente global. O construtor normal do aplicativo não injeta esse cliente; releases oficiais não têm a entrada.

A rota usa a confirmação modal real do painel, exibindo revisão e timestamp da fonte. Cancelar não autoriza o RPC; conflito de titular local, sessão/generação ou mudança no snapshot local bloqueia o plano. Resultado incerto mantém somente o plano original em memória e exige outra confirmação para consulta/replay do mesmo recibo; cancelamento não repete a operação. Um recibo histórico sem backup V2 atual é mostrado como tal, sem recriação. Nenhuma alteração em `_sync`, restauração, exportação, sincronização automática, propriedade local ou preferências de sincronização.

Os testes de widget usam o planner, store e o painel reais com `MockClient` estritamente sintético e sem tráfego de rede; a integração descartável GoTrue/PG17/PostgREST da #183 já é uma prova separada do contrato real. O workflow dedicado executa a entrada de teste com:

```sh
flutter test --dart-define=MIAU_TREINO_IMPORT_UI_FIXTURE=true test/cloud_import_panel_test.dart
```

O teste sem essa opção verifica ausência da ação. Não é teste do APK/PWA instalado, nem prova Auth hospedado, fence de escritores ou ledger durável. Em particular, o caminho legado para medidas que exigem V2 continua sendo um bloqueador conhecido de publicação; esta interface não habilita nem altera esse caminho. Não ativar o piloto normal, mesclar/publicar ou migrar o banco a partir deste ensaio.
