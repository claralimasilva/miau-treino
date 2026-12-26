# Candidato de transporte para a nova relação V2

Implementa somente as operações GET/POST/PATCH do cliente Dart para a relação candidata `miau_treino_backups_v2` do #183. O construtor atual de todos os consumidores mantém `isolatedBackupPilot=false`; apenas os testes habilitam a opção. Nenhum endpoint hospedado foi ativado.

O novo método não aceita uma revisão numérica V1; a revisão da relação V2 é UUID. A ausência de uma rota autorizada, erro HTTP ou retorno inválido nunca são tratados como autorização para escrever ou restaurar o legado. O início de V2 exige confirmação explícita do chamador e CAS normal das revisões posteriores. O retorno precisa corresponder ao proprietário, payload e revisão, com verificação da geração da sessão.

A integração futura com CloudPanel/automaticTrainingSync ainda precisa implementar, em conjunto: leitura/transferência explícita do V1 existente antes da primeira criação, consentimento por conta e por revisão, backup local, proteção contra reimportação depois de excluir/restaurar, preservação de histórico e conflitos; exclusão de backup V2 não pode reativar automaticamente dado V1. A sincronização antiga permanece intocada neste candidato; não publicar o PR em produção nesta fase.

O #183 demonstrou isolamento do V1 após dump/restore descartável PG17, mas ainda não prova rollback de uma revisão V2, autorização OAuth hospedada ou clientes reais instalados. O gate de produção permanece fechado.

## Plano explícito de importação V1 → V2 (ainda bloqueado)

O planejador candidato, acessível somente com o piloto isolado, lê o V1 com verificação explícita do titular, app, versão e revisão, e o V2 pelo transporte separado. Vincula o dono autenticado, a geração da conta (inclusive saída e retorno ao mesmo usuário), a revisão e o conteúdo V1 canônico e o backup local completo. Não lê outras contas. Sessão de treino ativa, journal de restauração, cópia de recuperação ou conflitos entre dados impedem o plano; não se resolve conflito por preferência silenciosa. O preview V2 preserva dados não conflitantes e não é aplicado ao dispositivo.

A confirmação é um objeto em memória para o plano exato, não uma permissão de criação reutilizável nem uma proteção entre aparelhos. O método de solicitação relê o backup local, o V1 e o V2, verifica a mesma sessão e recusa qualquer divergência, V2 existente, V1 ausente ou resposta negada. Mesmo com todas as verificações aprovadas, retorna `v2_import_contract_missing`: este candidato deliberadamente não chama o POST V2 nem escreve, apaga ou restaura V1, V2, journal, preferências ou dados locais. O backup local fica intacto, e uma edição posterior invalida o plano. Nenhuma UI ou sincronização automática usa o planejador.

Ainda falta um contrato de servidor atômico, por titular e app: comparar a revisão/conteúdo V1 com o plano, a ausência do V2 e o estado durável da importação na mesma transação de criação; manter recibo/tombstone mesmo após exclusão do V2, impedir reimportação silenciosa em outro aparelho e definir rollback/recuperação e consentimento de nova importação, se houver. A ausência de linha V2 e a confirmação local, inclusive após as releituras, não demonstram esse contrato nem proteção contra corrida ou repetição. A criação real fica bloqueada até esse contrato ser implementado e validado; `isolatedBackupPilot` continua false nas construções de produção.
