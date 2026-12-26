# Candidato de transporte para a nova relação V2

Implementa somente as operações GET/POST/PATCH do cliente Dart para a relação candidata `miau_treino_backups_v2` do #183. O construtor atual de todos os consumidores mantém `isolatedBackupPilot=false`; apenas os testes habilitam a opção. Nenhum endpoint hospedado foi ativado.

O novo método não aceita uma revisão numérica V1; a revisão da relação V2 é UUID. A ausência de uma rota autorizada, erro HTTP ou retorno inválido nunca são tratados como autorização para escrever ou restaurar o legado. O início de V2 exige confirmação explícita do chamador e CAS normal das revisões posteriores. O retorno precisa corresponder ao proprietário, payload e revisão, com verificação da geração da sessão.

O piloto segue isolado da interface e da sincronização automática. A sincronização existente usa o transporte legado. A integração com a interface depende de aprovação e validação dos gates do candidato.

O #183 demonstrou isolamento do V1 após dump/restore descartável PG17, mas ainda não prova rollback de uma revisão V2, autorização OAuth hospedada ou clientes reais instalados. O gate de produção permanece fechado.

## Importação explícita V1 → V2 no piloto

O planejador usa o contrato descartável `treino_import_v1_once` do [#183](https://github.com/claralimasilva/miau-treino/blob/468c9f93b9e745e27b22c9f7b0815d890efd23e2/docs/candidato/treino-183-import-once/README.md). O preview valida o backup V1 completo, verifica titular e app e compara o envelope com o backup local, exceto pela versão. Qualquer divergência bloqueia a importação, inclusive histórico local independente. Treino ativo e recuperação pendente também bloqueiam a operação. O preview e a execução preservam os dados locais.

Cada tentativa exige confirmação do plano exibido. O cliente revalida o backup local após a fila de autenticação e verifica a geração da sessão antes da requisição e ao tratar o retorno. A troca de sessão para a mesma conta também invalida o plano. O RPC recebe a revisão, o timestamp textual com sua precisão original e o JSON integral do V1. A comparação e a cópia são atômicas no servidor. Conflito de origem ou inicialização anterior encerra a tentativa sem usar escrita alternativa.

Em caso de resposta perdida, uma nova confirmação do mesmo plano em memória envia o mesmo snapshot. O recibo `imported` ou `already_imported` contém a revisão inicial histórica. O cliente consulta o estado atual do V2 após ambos os resultados. V2 ausente continua ausente, e uma revisão atual diferente da inicial é válida. O fluxo não restaura dados no dispositivo.

Os testes do cliente usam respostas HTTP sintéticas. A validação em Supabase hospedado e a proteção do recibo contra rollback do banco continuam pendentes. Todos os consumidores do app mantêm `isolatedBackupPilot=false`.
