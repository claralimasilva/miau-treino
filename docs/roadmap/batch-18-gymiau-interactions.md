# Batch 18 — Interações do Gymiau

Refs #143. Desenvolver em PR independente, sobre main com Conta Miau.

1. Legenda acima da imagem no feed, detalhe e visualização de publicações próprias.
2. Banco: reações únicas por membro/publicação/grupo; comentários com paginação e limites, edição própria, moderação pelo administrador. Sem acesso direto às tabelas. Cascata ao excluir vínculo de publicação ou participação no grupo.
3. Cliente: carregar contagens no feed em lote; reação otimista com rollback, troca/remoção; comentários com edição/exclusão e atualizações locais, sem recarregar imagens.
4. Barra de reações animada por toque longo, seleção explícita acessível, respeito a movimento reduzido. Arte de gatinhos depende de aprovação visual.
5. Testes de isolamento e idempotência; verificar OAuth e limitar nova rota; migração real apenas depois de CI e revisão do estado do banco. Não habilitar UI interativa sem backend.
6. Validação Android/PWA, temas, fonte ampliada, changelog e publicação.

Etapa 18.1: legenda movida para cima. Demais etapas em andamento, sem mudança em produção.
