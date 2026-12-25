# Candidato de transporte para a nova relação V2

Implementa somente as operações GET/POST/PATCH do cliente Dart para a relação candidata `miau_treino_backups_v2` do #183. O construtor atual de todos os consumidores mantém `isolatedBackupPilot=false`; apenas os testes habilitam a opção. Nenhum endpoint hospedado foi ativado.

O novo método não aceita uma revisão numérica V1; a revisão da relação V2 é UUID. A ausência de uma rota autorizada, erro HTTP ou retorno inválido nunca são tratados como autorização para escrever ou restaurar o legado. O início de V2 exige confirmação explícita do chamador e CAS normal das revisões posteriores. O retorno precisa corresponder ao proprietário, payload e revisão, com verificação da geração da sessão.

A integração futura com CloudPanel/automaticTrainingSync ainda precisa implementar, em conjunto: leitura/transferência explícita do V1 existente antes da primeira criação, consentimento por conta e por revisão, backup local, proteção contra reimportação depois de excluir/restaurar, preservação de histórico e conflitos; exclusão de backup V2 não pode reativar automaticamente dado V1. A sincronização antiga permanece intocada neste candidato; não publicar o PR em produção nesta fase.

O #183 demonstrou isolamento do V1 após dump/restore descartável PG17, mas ainda não prova rollback de uma revisão V2, autorização OAuth hospedada ou clientes reais instalados. O gate de produção permanece fechado.
