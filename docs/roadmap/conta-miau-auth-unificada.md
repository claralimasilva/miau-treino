# Conta Miau — autenticação unificada

## Referências verificadas em 16/12/2026

- Miauboxd [PR 107](https://github.com/claralimasilva/Miauboxd/pull/107), mesclado: confirmação de cadastro por código, reenvio em 60 segundos, recuperação de senha e link legado.
- Miauboxd [PR 109](https://github.com/claralimasilva/Miauboxd/pull/109), mesclado na consulta mais recente, com gates de produção ainda documentados: cliente OAuth público, PKCE S256, integração Android e adaptador de navegador, documentação de isolamento e gates de produção.
- Miau Treino: lib/cloud_client.dart, lib/cloud_panel.dart, lib/cloud_auto.dart, lib/cloud_payload.dart e onboarding em lib/main.dart. Já existe persistência por Flutter Secure Storage e fila de autenticação, proteção de proprietário e revisão do backup. Preservar essas proteções.
- Infraestrutura compartilhada: miau-apps; tabela public.miau_backups; app_id miau-treino. Não criar projeto ou modificar configurações globais.

## Checklist de implementação (parcial)

- [ ] Unificar diálogo de autenticação e boas-vindas com referência visual do Miauboxd; adaptar patinha, Quicksand/Nunito e temas Miau Treino; manter opção offline.
- [ ] Portar confirmação de cadastro por código e recuperação por código; tratar conta pendente, reenvio, expiração, colagem, erros e carregamento. Manter link existente para outros apps.
- [ ] Portar integração Google usando o projeto compartilhado, com configuração específica de cada plataforma do Miau Treino; não reutilizar o identificador nem callback do Miauboxd. Manter a funcionalidade desativada até a validação de segurança, inclusive GymCats, push, fitness e exclusão de conta.
- [ ] Validar identidade de contas existentes, persistência Android/Web, exibição de perfil e retorno do navegador, sem sobrescrever treinos locais.
- [ ] Logout com confirmação e sincronização verificada antes de qualquer limpeza, preservação de backup remoto, proteção contra troca de proprietário e restauração com a mesma conta. Preservar dados se falhar.
- [ ] Testes de serviço, UI e responsividade, Android/PWA, contas antigas, isolamento, offline, falhas e restauração. Validar integração real antes da publicação.
- [ ] README, changelog e versão segundo padrão de release; CI e revisão final. Não mesclar automaticamente.

## Limites e gates

O PR 109 descreve um cliente específico do Miauboxd e validações de acesso ainda pendentes. A existência da origem Vercel e do provedor Google não demonstra que um cliente do Miau Treino esteja registrado ou autorizado a acessar dados. Verificar a configuração real e as políticas por aplicação antes da ativação. Não aplicar SQL candidato ou mudanças globais sem validação. Não registrar segredos no repositório.

## Progresso
- Boas-vindas com entrada opcional no painel da conta e instruções de uso local.
- Confirmação existente: formulário numérico com colagem e autofill, reenvio com intervalo local de 60 segundos, retorno após falhas e conta pendente.
- Identificação de conta conectada e confirmação de logout sem limpar dados. Logout com sincronização e limpeza segura ainda pendente.
- Teste de primeiro acesso atualizado. Validação CI pendente.
- Nenhuma alteração nos endpoints de autenticação nem ativação de Google nesta etapa.

## Otimização do GymCats
- A aba é mantida em memória após o primeiro acesso; o reset do app descarta a tela e o cache. As demais abas mantêm a navegação existente.
- Ao retornar, revalida a lista se passaram cinco minutos, houve troca de conta/sessão ou falta cache. Atualização manual pelo botão ou gesto de puxar para baixo; sem polling contínuo.
- Exibe os dados da mesma conta enquanto atualiza; não mostra dados de outra conta. Chaves estáveis por conta/grupo preservam as capas enquanto o caminho não muda. Mutações atualizam o estado e o retorno de um grupo continua consultando o servidor.
- Teste de widget com HTTP simulado verifica retorno sem requisição duplicada, atualização manual, troca de conta e logout. Aguardando CI; teste físico ainda pendente.

## Cliente público registrado em 17/12/2026

- Client ID compartilhado Android/Web: `093ea7f5-4a7c-493a-9030-93d99788a374` (público, verificado no Supabase).
- Android: `https://miau-conta.vercel.app/callback/miau-treino`; Web: `https://miau-treino.vercel.app/`.
- Vercel: projeto miau-treino, produção a partir de main; PR #146 prepara o build. A flag Web segue false até implementação e validação. Usar o mesmo ID, com callbacks específicos, PKCE e armazenamento de sessão independente por plataforma. Não habilitar OAuth antes dos testes de segurança.

## Reconciliação com a main

O Welcome completo do #144 e a publicação do #146 são a base desta entrega. O antigo diálogo de primeiro acesso e seu teste foram descartados em favor do Welcome já aprovado. A confirmação numérica, identificação da conta, logout sem apagar dados e cache GymCats são reaplicados sobre a main. Google/OAuth segue desativado e requer implementação e validação específicas.
