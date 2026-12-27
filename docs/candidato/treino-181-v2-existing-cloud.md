# Séries reais no backup existente da Conta Miau

Escopo do #181: Android e Web usam o mesmo envelope completo de backup
`miau-treino-backup` (versão 2 quando há séries medidas ou zeros válidos).
Mantém a rota existente `/rest/v1/miau_backups`, o app_id miau-treino,
a autenticação existente e a revisão esperada. Não cria infraestrutura,
tabela, função, cobrança nem migração hospedada.

A base do repositório registra RLS e gatilho de revisão na auditoria de
15/12/2026 (docs/batch-3-validation.md). O contrato do cliente e a fixture
JSONB testam o formato; isso não é prova da configuração hospedada atual.
Nenhum dado real ou credencial foi usado para esta alteração.

O envio V2 exige a representação da linha confirmada, da mesma conta e
aplicativo, com revisão avançada para PATCH e payload completo equivalente.
Não há chamada adicional: a rota já usa Prefer: return=representation.
Se não houver confirmação, não marcar sincronização ou aplicar snapshot
mesclado local. O fluxo V1 sem séries reais permanece compatível.

A mescla percorre o histórico V2 mesmo quando um lado é igual à base.
Para fichas de histórico com ID estável comum, séries reais prevalecem
sobre dados antigos ausentes ou não medidos. Sem ID estável, uma divergência
requer escolha, não associação automática por data/nome. A exclusão de
registro medido por uma cópia V1 local ou remota com base conhecida também exige
escolha, e o automático não resolve conflitos. Uma restauração direta
da nuvem que removeria ou modificaria séries reais locais é recusada:
usar Sincronizar agora para abrir a reconciliação. A cópia local V2 em
arquivo continua disponível e uma restauração de arquivo continua
exigindo confirmação explícita.

**Limite aceito para esta etapa:** instalações antigas, abas antigas já
abertas e escritores externos não foram modificados. O CAS evita o uso
de uma revisão antiga na mesma linha enquanto o serviço respeita o
gatilho, mas não garante proteção contra um escritor antigo que obtenha
a revisão atual, remoção/recriação, restauração do banco ou falha da
infraestrutura. O decoder V1 oficial auditado rejeita envelope V2, porém
isso não é uma barreira universal. Atualizar Android e Web, fechar abas
antigas e guardar backup local antes de sincronizar séries reais. Não
alegar zero risco, migração hospedada segura ou proteção global do #183.
As proteções descartáveis do #183 continuam separadas e não são ativadas.
