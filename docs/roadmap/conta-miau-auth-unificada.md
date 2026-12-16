# Conta Miau — autenticação unificada

## Referências verificadas em 16/12/2026

- Miauboxd [PR 107](https://github.com/claralimasilva/Miauboxd/pull/107), mesclado: confirmação de cadastro por código, reenvio em 60 segundos, recuperação de senha e link legado.
- Miauboxd [PR 109](https://github.com/claralimasilva/Miauboxd/pull/109), ainda aberto no momento da consulta: cliente OAuth público, PKCE S256, integração Android e adaptador de navegador, documentação de isolamento e gates de produção.
- Miau Treino: lib/cloud_client.dart, lib/cloud_panel.dart, lib/cloud_auto.dart, lib/cloud_payload.dart e onboarding em lib/main.dart. Já existe persistência por Flutter Secure Storage e fila de autenticação, proteção de proprietário e revisão do backup. Preservar essas proteções.
- Infraestrutura compartilhada: miau-apps; tabela public.miau_backups; app_id miau-treino. Não criar projeto ou modificar configurações globais.

## Checklist de implementação (ainda pendente)

- [ ] Unificar diálogo de autenticação e boas-vindas com referência visual do Miauboxd; adaptar patinha, Quicksand/Nunito e temas Miau Treino; manter opção offline.
- [ ] Portar confirmação de cadastro por código e recuperação por código; tratar conta pendente, reenvio, expiração, colagem, erros e carregamento. Manter link existente para outros apps.
- [ ] Portar integração Google usando o projeto compartilhado, com configuração específica de cada plataforma do Miau Treino; não reutilizar o identificador nem callback do Miauboxd. Manter a funcionalidade desativada até a validação de segurança, inclusive Gymiau, push, fitness e exclusão de conta.
- [ ] Validar identidade de contas existentes, persistência Android/Web, exibição de perfil e retorno do navegador, sem sobrescrever treinos locais.
- [ ] Logout com confirmação e sincronização verificada antes de qualquer limpeza, preservação de backup remoto, proteção contra troca de proprietário e restauração com a mesma conta. Preservar dados se falhar.
- [ ] Testes de serviço, UI e responsividade, Android/PWA, contas antigas, isolamento, offline, falhas e restauração. Validar integração real antes da publicação.
- [ ] README, changelog e versão segundo padrão de release; CI e revisão final. Não mesclar automaticamente.

## Limites e gates

O PR 109 descreve um cliente específico do Miauboxd e validações de acesso ainda pendentes. A existência da origem Vercel e do provedor Google não demonstra que um cliente do Miau Treino esteja registrado ou autorizado a acessar dados. Verificar a configuração real e as políticas por aplicação antes da ativação. Não aplicar SQL candidato ou mudanças globais sem validação. Não registrar segredos no repositório.

Este documento é somente planejamento técnico; não implementa nem habilita autenticação nova.
