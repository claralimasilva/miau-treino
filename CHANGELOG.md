# Correções — Adicionar exercícios e abrir a ficha

- Lista de exercícios por grupos, com variações de abdominal e busca direta, incluindo os nomes das fichas que faltavam.
- Treinos novos começam vazios. Tocar no card em Treinos abre a ficha, como em Hoje.

# Correções — Conquistas

- Mostra só a próxima meta de cada sequência e a medalha do maior nível já atingido.
- Agrupa as medalhas desbloqueadas por mês, com as mais recentes primeiro.

# Correções — Widgets e descanso

- Os quatro formatos Android priorizam o exercício atual e seguem a paleta e o modo de exibição do app.
- O app e o widget permitem acrescentar 15 segundos ao descanso atual; Pular descanso continua disponível. A duração da ficha não muda.

# Correções — Reprodução e Ajustes

- Mantém o minirreprodutor visível quando a pausa é feita dentro dele e durante transições curtas de faixa. A pausa feita fora do Miau Treino recolhe o player.
- Move as opções de Widgets para Aparência, alinha as setas dos Ajustes e separa visualmente o Minirreprodutor.

# Correções — Minirreprodutor

- O minirreprodutor aparece abaixo do mesmo card de treino, sem substituir o cronômetro, as séries, os ajustes e a ficha.
- Guia ilustrado e atalhos para as configurações do Android em Ajustes → Minirreprodutor.

# Novidades — Treino em andamento

- As setas e o botão de concluir série ficam fixos no rodapé, mesmo com a Ficha expandida em uma tela pequena. Durante o descanso, a mesma barra mostra Pular descanso.

- Minirreprodutor opcional no Android: controle a música ativa durante exercícios e descansos.
- Gymiau: botão de publicar não cobre Enviar durante a digitação; o card mostra até três comentários recentes e abre as listas pelos contadores.

# Gymiau — publicações (em desenvolvimento)

- Legendas exibidas antes da imagem nas publicações, inclusive ao abrir os detalhes.
- Reações e comentários privados por grupo, com contagens, seleção animada, edição própria e moderação. Disponíveis após a implantação validada do banco.
- Toque no card Treino de hoje para abrir a ficha sem iniciar a sessão.

# Correções — widgets no modo escuro

- O texto, o cronômetro, os ícones e os fundos dos widgets Android usam a mesma paleta.
- Botões e cartões ganharam contornos mais visíveis no escuro, nos temas Original e Neutro.

# Correções — ícones e lembretes

- Removidos cantos e bordas brancas embutidos na arte do ícone; preservada a gatinha original, com fundo rosa contínuo e ícone grande das notificações arredondado.
- Lembretes no Android e no PWA percorrem todas as frases em ordem aleatória antes de repetir, guardando o ciclo entre execuções.

# Novidades — Login Google (em desenvolvimento)

- Integração inicial da Conta Miau por OAuth com PKCE e o mesmo cliente público no Android e Web.
- Botão Continuar com Google no painel da Conta Miau, incluindo Welcome e Ajustes.
- Renovação e armazenamento seguro de sessões OAuth; login por e-mail mantido.
- Recuperação de senha com código do e-mail, reenvio e confirmação da nova senha, sem instalar a sessão temporária de recuperação.
- Regras de acesso específicas implantadas no Supabase com cliente desativado; testes isolados de banco aprovados. Certificado público do APK v1.0.53 identificado e cadastrado no portal Vercel.
- Cliente OAuth habilitado no Supabase e variáveis de produção configuradas na Vercel; releases Android usam login Google por padrão, com opção de desativar pelo repositório. Validação real de Google, App Links, sessão e recuperação permanece pendente.

# Novidades — Conta Miau e Gymiau (em desenvolvimento)

- Confirmação de e-mail com código numérico, colagem, preenchimento automático, feedback e intervalo de reenvio.
- Identificação da conta conectada e confirmação antes de sair, preservando dados locais e backup remoto.
- Gymiau mantém os grupos em memória ao alternar abas, atualiza sob demanda e revalida dados por conta.
- Welcome e seis paletas preservados; a configuração inicial de nome, gênero e notificações continua dentro do Welcome.
- Cliente OAuth público compartilhado entre Android e Web registrado.

# Novidades — Publicação Web na Vercel

- Publicação Web em https://miau-treino.vercel.app/ a partir da branch main, com cache offline e ícones do PWA.
- Compatibilidade de convites Gymiau com o novo endereço sem interromper links antigos.
- GitHub Pages preservado durante a transição; migração de dados e login Google dependem de validação.

# Correção emergencial — inicialização Android

- Isolamento da integração fitness introduzida no Batch 14 e remoção temporária do WorkManager da inicialização.
- Leitura fitness pelo usuário preservada; processamento automático em segundo plano e na abertura pausado até validação em aparelho.
- Proteções contra falhas opcionais no início. Nenhuma migração ou exclusão de fichas, histórico ou conta.

# Novidades — Boas-vindas e aparência (em desenvolvimento)

- Nova tela de boas-vindas com apresentação de treinos, evolução e Gymiau, acesso à Conta Miau e opção de continuar offline.
- Nome obtido do perfil da Conta Miau quando conectado; apenas visitantes informam nome. Preferência de gênero/linguagem escolhida dentro do Welcome.
- Ativação opcional de notificações no próprio Welcome; sem pop-ups adicionais de configuração inicial.
- Seis paletas de cores do Miauboxd: Original, Neutro, Lavanda, Matcha, Pêssego e Céu.
- Escolha entre modo claro, escuro ou automático; a preferência é salva no dispositivo.
- As cores dos widgets Android continuam independentes. Login Google ainda não ativado.

# Novidades — Widgets Android (em desenvolvimento)

- Quatro formatos redesenhados com patinha, tema rosa/neutro e destaque independente para o exercício atual.
- Iniciar treino abre confirmação; Feito conclui o exercício inteiro e Desfazer preserva séries anteriores.
- Descanso sincronizado com a sessão, com ajuste de ±15 s nos formatos que comportam os controles.
- Abra a sessão atual pelo widget ou pela notificação de descanso; progresso persistido e proteção contra ações concorrentes.
- Validação física dos layouts em launchers Android pendente.

# Novidades — Miau Treino Web / iPhone (em desenvolvimento)

- Instalação guiada no iPhone/iPad e layout mais compacto em telas pequenas.
- Retome o exercício atual pela aba Hoje e volte ao início sem encerrar o treino.
- Cronômetros de descanso e exercícios por duração preservam o prazo; aviso visual e som Miau opcional no navegador.
- Melhorias na renovação da sessão da Conta Miau e proteção contra respostas tardias de outra conta.
- Seleção de fotos HEIC/HEIF quando o navegador suporta o formato, com conversão local; cards compartilháveis com opção Salvar PNG.
- Infraestrutura de lembretes Web Push preparada, com consentimento por dispositivo. Serviço ainda desativado; não substitui alarmes exatos de descanso.
- Testes automatizados ampliados; validação física em Safari/iPhone pendente.

# Novidades — Gymiau e Samsung Health (em desenvolvimento)

- Conecte o Samsung Health pelo Health Connect no Android e consulte exercícios concluídos.
- Escolha os grupos do Gymiau e confirme check-ins manualmente ou autorize publicações automáticas opcionais.
- Sincronização ao abrir o app e em segundo plano quando disponível; o Android pode atrasar o envio.
- Check-ins importados contam na classificação pela data da atividade, sem multiplicar dias ativos.
- Proteções contra duplicação e envio sem consentimento; dados brutos de saúde não entram no backup.
- Validação física e verificações finais pendentes.

# Novidades — Conta Miau (em desenvolvimento)

- Entre ou crie uma Conta Miau opcional nos Ajustes.
- Envie, combine ou restaure seus treinos manualmente pela nuvem.
- Continue usando o aplicativo sem conta e sem internet.
- Sincronização automática semanal opcional, proteção contra conflitos e troca de conta, confirmação por código e sincronização de lembretes. Validação em dispositivos reais ainda pendente.
