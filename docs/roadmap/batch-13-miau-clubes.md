# Batch 13 — GymCats: Acabamento, testes e otimização

Issue #122 contém a checklist atualizada e os critérios de implementação.

## Escopo simplificado
Área social privada do Miau Treino: Conta Miau, nome de exibição e foto de perfil opcional, grupos acessados por link, publicações de fotos com legenda e feed do grupo. Sem perfis públicos, busca de amigos, seguidores, chat, rankings ou desafios nesta versão.

Depende da conclusão do Batch 12.

## Estado
Planejado. Não implementar nem mesclar até autorização da mantenedora. Atualizar a branch com a main antes do desenvolvimento. Preservar o uso offline individual e os backups existentes. Nenhuma alteração funcional nesta etapa.


## Etapa 1 — navegação e organização
Branch sincronizada após batch 12.5. Ações em grade adaptativa; card de grupo inteiro clicável, captura da identidade na navegação, feedback de erro de feed/conta, ação de primeira publicação e testes de tela estreita e retry. A causa do relato em dispositivo real ainda precisa de reprodução. Banners, página de grupo, classificação e validação final pendentes.


## Etapa 2 — capas privadas
Capa 3:1 com câmera/galeria, arrastar, zoom e prévia; JPEG 900×300 sem metadados, até 256 KiB. Bucket dedicado privado, versões imutáveis, cinco novas reservas por grupo/24 h, somente administrador atual publica/remove, membros atuais leem somente versão publicada. Limpeza de versões aposentadas via Edge Function existente. Migração, testes e atualização da função ainda precisam ser validados e aplicados ao Supabase hospedado.


## Etapa 3 — página do grupo
Cabeçalho com capa, contagem real de membros e papel atualizado. Abas Publicações, Classificação (conteúdo na etapa 4) e Detalhes, lista de participantes e ações administrativas reutilizadas. Detalhe de publicação consultado individualmente via RPC autorizada por grupo atual; zoom da imagem. Migração e testes de isolamento adicionados; produção ainda pendente.


## Etapa 4 — classificação
Ranking no servidor por dias distintos de publicação no calendário America/Fortaleza. Semana (segunda a domingo), mês e ano correntes, geral. Fotos e cards publicados contam como check-ins declarados; excluídos, moderados, drafts e registros futuros não contam. Somente membros atuais; empate usa rank de competição (1,1,3), zero dias incluso; nenhuma métrica verificada. Filtros e retry na aba Classificação. SQL e testes Flutter acrescentados; deploy e CI pendentes.


## Etapa 5 — revisão final
Correção de análise Dart e do padrão de validação de caminhos da função de manutenção de capas. A implantação será registrada no PR após confirmação no Supabase. Testes físicos e HTTP autenticado com contas reais permanecem separados dos testes SQL.
