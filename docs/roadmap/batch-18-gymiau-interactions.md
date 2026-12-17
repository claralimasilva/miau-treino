# Batch 18 — Interações do Gymiau

Refs #143. Desenvolver em PR independente, sobre main com Conta Miau.

1. Legenda acima da imagem no feed, detalhe e visualização de publicações próprias.
2. Banco: reações únicas por membro/publicação/grupo; comentários com paginação e limites, edição própria, moderação pelo administrador. Sem acesso direto às tabelas. Cascata ao excluir vínculo de publicação ou participação no grupo.
3. Cliente: carregar contagens no feed em lote; reação otimista com rollback, troca/remoção; comentários com edição/exclusão e atualizações locais, sem recarregar imagens.
4. Barra de reações animada por toque longo, seleção explícita acessível, respeito a movimento reduzido. Arte de gatinhos depende de aprovação visual.
5. Testes de isolamento e idempotência; verificar OAuth e limitar nova rota; migração real apenas depois de CI e revisão do estado do banco. Não habilitar UI interativa sem backend.
6. Validação Android/PWA, temas, fonte ampliada, changelog e publicação.

Etapa 18.1: legenda movida para cima. Demais etapas em andamento, sem mudança em produção.

Etapa 18.2: SQL candidato com tabelas privadas, RPC autenticada, resumo e paginação, deduplicação e tombstones, limites por usuário, moderação e cascatas. Testes no PostgreSQL descartável. Não aplicado ao Supabase: antes da ativação, incluir somente a rota /rpc/gymiau_post_interaction na lista OAuth do Treino, conferir a definição viva e executar os testes de acesso. O feed ainda não inclui resumos em lote.

Etapa 18.3: resumos incorporados ao feed/detalhe, controles visíveis somente quando a resposta do servidor oferece interações. Reação otimista e rollback; comentários em painel com paginação, reenvio idempotente, edição e moderação. Sem recarga do feed ao interagir. Seleção por toque longo e botão explícito, com animações respeitando movimento reduzido. Ícones de reação provisórios do Material; arte própria dos gatinhos e refinamento da barra flutuante ainda pendentes. Banco de produção não alterado.
