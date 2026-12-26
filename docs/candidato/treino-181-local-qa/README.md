# Ensaio Android local do histórico real (#181)

**Candidato descartável; não é uma versão oficial, não é um APK pronto e não é autorização para mesclar/publicar.** O PR #181, SHA `5e044e59dfbb42b26c3165c5db0f1db7dcb37899`, mantém a sincronização normal no legado. A flag `isolatedBackupPilot=false` bloqueia os endpoints V2 isolados, mas não bloqueia POST/PATCH V1: métricas reais promovem o envelope para V2 no mesmo caminho normal. Não instalar o APK usual deste SHA em aparelho com a conta/backup reais.

## Preparar uma cópia fora do checkout

O script abaixo trabalha sobre `git archive` do SHA exato (sem credenciais, arquivos não rastreados ou alterações locais). O checkout original não é alterado. Exige Python 3.12+ e destino novo fora do checkout. Ele não baixa código, não compila e não publica; uma eventual compilação em runner autorizado é outra etapa.

```sh
python3 prepare_local_qa.py prepare /caminho/checkout-181 /caminho/qa-local-novo
cd /caminho/qa-local-novo
test -f QA_LOCAL_PREPARED
```

Na cópia descartável: package `com.clara.miautreino.localqa` e rótulo "Miau Treino QA LOCAL", versão 0.0.0-localqa, assinatura **debug** e sem configuração FCM da produção. Remove permissões de rede, de instalação, localização e leitura de saúde; bloqueia backup Android, callbacks externos e componentes de push/fitness/media. A validação final é da *manifestação já mesclada no APK*, porque plugins podem adicionar permissões. Não testar localização, fitness, minirreprodutor, GymCats ou atualização nesta cópia.

A interface de Conta Miau e de importação arbitrária de backup são substituídas por avisos de ensaio; sessão não persistida, OAuth desligado, cliente HTTP que recusa toda requisição, credencial pública e host reais removidos do cliente de treino. Sincronização, atualização e rotas GymCats ficam indisponíveis. O restante usa o próprio `TrainingStore`, fluxo de exercícios, histórico local e relatórios de #181, não uma simulação. Não inclui fixture de nuvem nem altera a funcionalidade do app oficial. Não importar dados reais, não entrar com conta pessoal, não usar dados reais de saúde; criar um perfil fictício.

## Gate antes de enviar a alguém

Somente se houver autorização separada, runner limpo e Flutter exato da CI (3.50.3): compilar APK release **de teste assinado debug** sem credenciais de produção, sem release GitHub e sem alimentar version-feed. Em ambiente de isolamento, usar Flutter SDK/dependências já verificadas:

```sh
flutter pub get
flutter build apk --release --target-platform android-arm64
python3 /caminho/prepare_local_qa.py verify build/app/outputs/flutter-apk/app-release.apk \
  --apkanalyzer /caminho/android-sdk/cmdline-tools/latest/bin/apkanalyzer \
  --apksigner /caminho/android-sdk/build-tools/VERSAO/apksigner
```

O verificador lê a manifestação diretamente dos bytes desse APK, recusa package/rótulo divergentes, backup habilitado, permissões de rede/instalação/saúde/localização, deep link BROWSABLE e componentes proibidos; exige assinatura debug e imprime SHA256. **Não entregar um APK que não passe todos os gates**. Também é obrigatório instalar primeiro em emulador descartável, confirmar modo QA, abrir em modo avião, fechar/reabrir e verificar que não há conta, restauração real nem rota de atualização. O app original deve continuar instalado e intocado. Se algum caminho necessário não funcionar isoladamente, interromper e reportar o bloqueio (não reabilitar rede ou conta).

## Roteiro manual no dispositivo, somente dados fictícios

1. Crie ficha fictícia de dois exercícios. Registre carga 7,5 kg, repetições, outra série com zero e outra não medida; não altere a ficha ao registrar.
2. Minimize, navegue nas abas locais, retome; mate o processo/reabra durante o rascunho e confira as séries. Conclua pelo checklist e teste desfazer/refazer sem duplicatas.
3. Finalize e confira detalhes no Histórico, filtros por exercício/período, CSV e PDF; diferença entre legado, zero e ausente; conferir contagem e datas. Não enviar esses arquivos a terceiros.
4. Teste em portrait/tela estreita e acessibilidade. Reabra o app e confira persistência, então remova **somente** o app QA quando concluído. Não apagar/desinstalar o Miau Treino oficial.

O resultado físico só comprova histórico, rascunho e relatórios da cópia local Android. Backup em arquivo arbitrário não está disponível neste ensaio; restauração/rollback seguem os testes sintéticos já existentes. Ainda não existe versão web QA: exige origem e armazenamento independentes, CSP que recuse saídas, verificação de service worker e ausência de rotas de produção. Não usar o PWA oficial do #181 para esse ensaio.

## Gate gerenciado separado

#183 `0cc3b44a4a102bb72c567c19ea0c1d92b1a2528b` tem testes descartáveis PG17/PostgREST/GoTrue, VM/Chromium e reforço ACL candidato. O catálogo em leitura confirmou V1, ausência de V2/RPC e acesso direto de service_role; rollback de banco continua sem ledger externo. Provar no ambiente gerenciado isolado a autorização OAuth/rotas e grants, bloquear escrita incompatível V1 e qualquer escritor fora do fence, garantir ledger externo durável e recuperação/failover validada com backup independente, testar clientes antigos/novos instalados e só depois solicitar autorização separada para SQL e lançamento. Nenhuma migração, conta real, clone de dados reais, custo novo ou teste de produção está incluído neste candidato.
