# CI do Miau Treino: rodar menos, sem publicar sem validação

## Hoje

- `quality-checks.yml` roda no PR e no push em `main`. A release automática espera uma execução de qualidade aprovada em `main`.
- O smoke Android compila, instala e abre um APK de teste. Ele já detectou uma classe de regressão que compilação sozinha não cobre.
- O PR de infraestrutura #151 mostrou a duplicação: uma correção no teste de backup do Chrome disparou nova compilação do APK de teste.

## Etapa 1 — Selecionar verificações no PR

- [ ] Fazer um único classificador de arquivos e testar sua matriz. Alterações exclusivas de documentação e testes Web não devem recompilar o APK de teste. Alterações no runtime Flutter compartilhado, Android, assets, dependências, scripts de build ou workflows continuam no escopo Android. Arquivo desconhecido ou diff indisponível executa todas as verificações.
- [ ] Manter o teste real de inicialização no emulador quando entradas do APK puderem mudar; preservar Chrome, build Web e testes de service worker quando entradas Web puderem mudar. Usar um resultado explícito por job para distinguir pulado por escopo de ausência de resultado.
- [ ] Rodar a seleção em modo de observação antes de cortar jobs obrigatórios. Medir tempo de espera e execução em três casos representativos: documentação, teste Web e runtime compartilhado.

## Etapa 2 — Evitar a segunda bateria se o merge não mudou o que foi testado

- [ ] Registrar o SHA da árvore Git realmente executada pela CI do PR (o checkout pode ser um merge simulado). No push da `main`, confirmar pelo GitHub que os checks pertinentes passaram no repositório certo e na árvore exata que entrou na `main`. Não usar SHA da branch de origem sozinho, resultados fornecidos pelo PR, nem apenas tamanho/nomes dos arquivos.
- [ ] Se o conteúdo for diferente, se a execução estiver desatualizada/cancelada ou se não houver comprovação de qualquer check obrigatório, rodar a bateria na `main`. Inicialmente registrar a decisão mantendo a execução existente; só pular a bateria após comparar os resultados.
- [ ] Conservar o gatilho de qualidade da `main` e o build assinado, checksum e manifesto do APK. O reaproveitamento elimina verificações duplicadas, não a compilação e publicação da release. Não mover segredos de assinatura para workflows de PR.
- [ ] Testar merge normal, squash, rebase, mudança da base depois da CI, dois PRs concorrentes, teste ignorado por escopo e artefato/resultado ausente. Antes de habilitar, confirmar que um green real da `main` continua disparando a release e que um red impede publicação.

Este PR acrescenta um workflow de observação e testes da matriz. Não altera os workflows existentes, os checks obrigatórios nem as releases.

## Como ler o piloto

O workflow **CI scope (observation only)** usa a base informada no evento do PR e o commit de merge que o GitHub colocou no checkout. Ele só publica uma recomendação no resumo. Não controla outros workflows, não muda checks obrigatórios e não autoriza deploy ou publicação de APK.

| Exemplo isolado | Recomendação esperada |
| --- | --- |
| README ou documentação sem efeito no build | Documentação; não recomenda baterias do app |
| Ajuste apenas no teste de backup do Chrome e seus stubs exclusivos | Flutter e Web; sem emulador Android |
| Mudança no runtime Dart compartilhado | Flutter, Android e Web |
| Recurso Android que também gera ícones da PWA | Android e Web, com as verificações relacionadas |
| Migração GymCats ou OAuth | SQL |
| Dependências, workflow em revisão, caminho desconhecido ou diff inválido | Bateria completa |

Referência de custo, não promessa de economia: no [smoke Android do #151](https://github.com/claralimasilva/miau-treino/actions/runs/50228354828), a execução levou aproximadamente 6m33s; 2m54s para compilar o APK de teste e 1m34s para instalar/abrir. O conjunto do PR #151 mudou código compartilhado, então o piloto recomenda manter o Android nesse conjunto. A correção isolada do teste Chrome é que tem escopo Web.

Para conferir a matriz localmente: `python3 -m unittest discover -s scripts -p test_ci_scope.py`.

## Etapa 3 — Piloto de reaproveitamento na main

Somente a análise Dart e os testes Flutter são elegíveis. Formatação, lockfile, testes
nativos, Web, emulador e a release assinada mantêm os fluxos atuais.

O job isolado `quality-proof` não executa código do PR. Depois do job de qualidade
passar, ele atesta o commit de merge simulado e sua árvore. A `main` aceita a prova
apenas para um único merge normal de PR do próprio repositório, com os mesmos pais,
a mesma árvore, a mesma definição de CI anterior ao merge, e passos Flutter realmente
executados. Confere a identidade do workflow e do commit no certificado. O zip
só transporta o comprovante; conteúdo sem assinatura verificada não autoriza nada.

Por padrão, o piloto registra a decisão e **roda tudo**. Após observar um merge
elegível e verificar a publicação existente, a variável de Actions
`MIAU_CI_REUSE_ENABLED=true` habilita a economia. Removê-la restaura o modo de
observação. O primeiro merge (que instala a nova CI), push direto, squash/rebase,
fork, base diferente, rerun, prova expirada ou serviço indisponível rodam tudo.
Não é preciso trocar a estratégia de merge para usar o piloto.

Teste local: `python3 -m unittest discover -s scripts -p 'test_ci_flutter_reuse.py'`.
