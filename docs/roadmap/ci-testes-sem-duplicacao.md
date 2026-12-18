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

Este PR começa só com o plano e a matriz de aceite. Não altera workflows, checks obrigatórios nem releases.
