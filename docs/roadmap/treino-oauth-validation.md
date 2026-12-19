# OAuth — revisão de autorização Miau Treino

Auditoria de 17/12/2026: cliente público registrado com dois callbacks, mas ainda ausente da tabela privada clients. A função pre_request aceita somente rotas Miauboxd no momento da consulta. Atualização: as regras específicas foram implantadas com a migração stage_miau_treino_oauth_disabled; consulta posterior confirmou que o cliente Treino continua desabilitado. As regras dos demais clientes permanecem como estavam. Não executar novamente o candidato já aplicado.

## Candidato de rollout
- `treino-oauth-candidate.sql` preserva a lista de rotas existente e acrescenta somente backup e oito RPCs GymCats.
- O cliente permanece desabilitado até testes reais. A regra de backup existente exige app_id correto e dono da linha. O guard de armazenamento permanece restritivo, permitindo somente os buckets GymCats, em conjunto com as políticas existentes de usuário e associação a grupo.
- Web Push, exclusão da conta e outros endpoints Edge permanecem pendentes. Não autorizar acesso geral a Storage ou RPC.
- Antes de aplicar, comparar pre_request e a política Storage atuais com a versão revisada, inclusive mudanças de outros aplicativos. Não executar se divergirem.

## Matriz de aceitação em staging
| Cenário | Resultado esperado |
|---|---|
| Sessão normal e-mail/senha | Comportamento existente |
| Cliente Treino desabilitado | Negado |
| Cliente Treino com consentimento e sessão válida, backup próprio do Treino | Permitido |
| Backup de outro usuário ou outro app | Negado |
| Cliente Treino com consentimento revogado/sessão expirada | Negado |
| Cliente desconhecido ou de outro app acessando GymCats | Negado |
| Grupo próprio ou do qual participa | Somente operações autorizadas pelo papel |
| Grupo alheio | Negado |
| Mídia própria ou permitida por grupo | Permitida conforme políticas existentes |
| Bucket não GymCats ou gerenciamento de buckets | Negado |
| Rotas Miauboxd para Treino | Negado |
| Rotas existentes dos demais clientes | Sem regressão |

Antes de ativar, revisar grants das funções privadas e exposição de schemas, Edge, assinatura do APK, e executar a matriz com usuários sintéticos e tokens reais em staging. O SQL candidato não equivale a aprovação de produção.
