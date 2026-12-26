# Ensaio Android local do histórico real (#181)

**Candidato descartável; não é uma versão oficial, não é um APK pronto e não é autorização para mesclar/publicar.** O PR #181, SHA `5e044e59dfbb42b26c3165c5db0f1db7dcb37899`, mantém a sincronização normal no legado. A flag `isolatedBackupPilot=false` bloqueia os endpoints V2 isolados, mas não bloqueia POST/PATCH V1: métricas reais promovem o envelope para V2 no mesmo caminho normal. Não instalar o APK usual deste SHA em aparelho com a conta/backup reais.

## Preparar uma cópia fora do checkout

O script abaixo trabalha sobre `git archive` do SHA exato (sem credenciais, arquivos não rastreados ou alterações locais). O checkout original não é alterado. Exige Python 3.12+ e destino novo fora do checkout. Ele não baixa código, não compila e não publica; uma eventual compilação em runner autorizado é outra etapa.

```sh
python3 prepare_local_qa.py prepare /caminho/checkout-181 /caminho/qa-local-novo
cd /caminho/qa-local-novo
test -f QA_LOCAL_PREPARED
```

Na cópia descartável: package `com.clara.miautreino.localqa` e rótulo "Miau Treino QA LOCAL", versão 0.0.0-localqa, assinatura **QA descartável explícita** e sem configuração FCM da produção. Remove permissões de rede, de instalação, localização e leitura de saúde; bloqueia backup Android legado e especifica exclusões completas para cloud-backup e device-transfer, callbacks externos e componentes de push/fitness/media. A validação final é da manifestação já mesclada no APK, porque plugins podem adicionar permissões ou componentes. Aceita somente permissões locais de alarme/notificação/vibração e o marcador de receiver local do AndroidX. Aceita somente o launcher Miau Treino QA, receivers locais de treino/descanso não exportados e o provider AndroidX Startup não exportado e sem grants de URI. Qualquer componente ou permissão adicional bloqueia o artefato: identificar no APK e revisar separadamente; não relaxar o gate. Não testar localização, fitness, minirreprodutor, GymCats ou atualização nesta cópia.

A interface de Conta Miau e de importação arbitrária de backup são substituídas por avisos de ensaio; sessão não persistida, OAuth desligado, cliente HTTP que recusa toda requisição, credencial pública e host reais removidos do cliente de treino. Sincronização, atualização e rotas GymCats ficam indisponíveis. O overlay nativo remove as implementações de OAuth/push/atualizador e seleção de documentos/fitness/media; os métodos sensíveis retornam erro antes de qualquer ação, e a Activity exportada entrega ao Flutter só um Intent MAIN limpo, inclusive se chamada explicitamente com dados. Compartilhamento e exportação CSV/PDF pela share sheet ficam desativados neste ensaio. O restante usa o próprio `TrainingStore`, fluxo de exercícios, histórico local e relatórios de #181, não uma simulação. Não inclui fixture de nuvem nem altera a funcionalidade do app oficial. Não importar dados reais, não entrar com conta pessoal, não usar dados reais de saúde; criar um perfil fictício.

## Gate antes de enviar a alguém

Somente se houver autorização separada, runner limpo e Flutter exato da CI (3.50.3): compilar APK release **de teste com assinatura QA descartável explícita** sem credenciais de produção, sem release GitHub e sem alimentar version-feed. Em ambiente de isolamento, usar Flutter SDK/dependências já verificadas:

```sh
# Chave QA exclusiva do runner descartável; sem fallback debug/release.
# RUNNER_TEMP deve ser caminho absoluto e canônico do runner.
umask 077
mkdir "$RUNNER_TEMP/treino-local-qa-signing"
key="$RUNNER_TEMP/treino-local-qa-signing/local-qa.jks"
keytool -genkeypair -keystore "$key" -storetype JKS -storepass android \
  -keypass android -alias localqa -keyalg RSA -keysize 2048 -validity 365 \
  -dname 'CN=Miau Treino Disposable QA,O=Local QA,C=BR'
# Calcular fingerprint antes do build, nunca extrair a expectativa do APK.
keytool -exportcert -alias localqa -keystore "$key" -storetype JKS \
  -storepass android | sha256sum
flutter pub get
flutter build apk --release --target-platform android-arm64
python3 /caminho/prepare_local_qa.py verify build/app/outputs/flutter-apk/app-release.apk \
  --apkanalyzer /caminho/android-sdk/cmdline-tools/latest/bin/apkanalyzer \
  --apksigner /caminho/android-sdk/build-tools/VERSAO/apksigner \
  --aapt2 /caminho/android-sdk/build-tools/VERSAO/aapt2 \
  --java /caminho/jdk17/bin/java \
  --apksig-jar /caminho/android-sdk/build-tools/VERSAO/lib/apksigner.jar \
  --expected-signer-sha256 FINGERPRINT_DER_PREVIAMENTE_CONFERIDO
```

Em ambiente hermético, gerar a chave QA descartável explícita em RUNNER_TEMP antes do build; não reutilizar chave oficial nem copiar chave privada. O verificador lê a manifestação diretamente dos bytes desse APK, exige allowBackup=false e fullBackupContent=false. Resolve dataExtractionRules na tabela real do APK por package/nome/ID, exige arquivo XML padrão único sem aliases ou variantes e decodifica o XML diretamente do ZIP com apkanalyzer. Exige exclusão de todos os nove domínios nos dois modos cloud-backup e device-transfer. Recusa permissões/componentes fora da lista e qualquer deep link. A verificação oficial SDK apksigner CLI deve passar, e o código independente VerifyLocalQaSignature.java usa ApkVerifier para exigir exatamente o DER SHA256 previamente conferido em cada esquema v1/v2/v3 verificado, sem v3.1, source stamp ou linhagem alternativa. Não aceita parsing de mensagens de certificado, nome CN ou digest obtido do próprio APK. O probe sintético do SDK deve executar antes de aprovar o primeiro artefato. Imprime o SHA256 do APK. Os testes do verificador em `test_prepare_local_qa.py` usam manifestos e recursos sintéticos (READ_CONTACTS, INTERNET, activity desconhecida exportada, fullBackupContent=@xml/backup, BROWSABLE, aliases, variantes, exclusões incompletas, marcadores fictícios); executar antes do build. O `signature_probe.py` constrói um APK mínimo sintético com aapt2 e dois pares de chaves descartáveis de mesmo DN, verifica o caso válido e rejeita chave diferente, múltiplos signers e unsigned. Execute com o mesmo SDK e Java do verificador; não utiliza APK ou credencial de produção. **Não entregar um APK que não passe todos os gates**. Também é obrigatório instalar primeiro em emulador descartável, confirmar modo QA, abrir em modo avião, fechar/reabrir e verificar que não há conta, restauração real nem rota de atualização. O app original deve continuar instalado e intocado. Se algum caminho necessário não funcionar isoladamente, interromper e reportar o bloqueio (não reabilitar rede ou conta).

## Roteiro manual no dispositivo, somente dados fictícios

1. Crie ficha fictícia de dois exercícios. Registre carga 7,5 kg, repetições, outra série com zero e outra não medida; não altere a ficha ao registrar.
2. Minimize, navegue nas abas locais, retome; mate o processo/reabra durante o rascunho e confira as séries. Conclua pelo checklist e teste desfazer/refazer sem duplicatas.
3. Finalize e confira detalhes no Histórico, filtros por exercício/período, diferença entre legado, zero e ausente; conferir contagem e datas. Não exportar nem compartilhar arquivos nesta cópia.
4. Teste em portrait/tela estreita e acessibilidade. Reabra o app e confira persistência, então remova **somente** o app QA quando concluído. Não apagar/desinstalar o Miau Treino oficial.

O resultado físico só comprova histórico, rascunho e relatórios da cópia local Android. Backup em arquivo arbitrário e exportação/compartilhamento estão indisponíveis neste ensaio; restauração/rollback e CSV/PDF seguem os testes sintéticos já existentes. A lista estrita de componentes e permissões deve ser confirmada no primeiro APK de runner descartável; nenhum APK foi construído neste candidato. Ainda não existe versão web QA: exige origem e armazenamento independentes, CSP que recuse saídas, verificação de service worker e ausência de rotas de produção. Não usar o PWA oficial do #181 para esse ensaio.

## Gate gerenciado separado

#183 `0cc3b44a4a102bb72c567c19ea0c1d92b1a2528b` tem testes descartáveis PG17/PostgREST/GoTrue, VM/Chromium e reforço ACL candidato. O catálogo em leitura confirmou V1, ausência de V2/RPC e acesso direto de service_role; rollback de banco continua sem ledger externo. Provar no ambiente gerenciado isolado a autorização OAuth/rotas e grants, bloquear escrita incompatível V1 e qualquer escritor fora do fence, garantir ledger externo durável e recuperação/failover validada com backup independente, testar clientes antigos/novos instalados e só depois solicitar autorização separada para SQL e lançamento. Nenhuma migração, conta real, clone de dados reais, custo novo ou teste de produção está incluído neste candidato.

### Scan final e limite de evidência

O script também verifica fontes de runtime da cópia preparada e entradas descompactadas do APK por identificadores públicos fixos dos endpoints oficiais, tipos de credencial e nomes de arquivos sensíveis. Os relatórios só contêm o tipo de marcador e nome do arquivo, não seus bytes nem valores de segredos. O código de atualização Android, já sem caminho nativo, é retirado da cópia; callbacks declarados no cliente OAuth apontam para `offline.invalid`. O host de convite Gymiau desativado e o texto público da versão Web são neutralizados somente nesta cópia por correspondências exatas. O hash do APK é registrado antes de qualquer leitura do manifesto e conferido após as verificações. Se uma constante dormente, recurso ou dependência exibir marcador proibido, o preparo/verificação falha; revisar o caminho indicado, nunca desativar o gate nem mascarar o valor. Acrescentei formas sintéticas limitadas de JWT, identificadores AWS e chaves Google/GitHub; os testes exigem que mensagens de erro nunca revelem o valor. Não afirmar que o scan encontra segredos arbitrários, strings ofuscadas ou outros formatos internos.

Os nove domínios explicitamente excluídos nos dois modos e a desativação legada são verificáveis; a política de transferência específica de Android 16 QPR2/iOS e comportamentos OEM não são uma garantia de testes físicos. Usar armazenamento novo e dados fictícios, nunca testar com backup real. A política exata do dispositivo continua parte do gate de emulador/dispositivo. O código do verificador e o probe assinados ainda devem compilar/executar no SDK real; este candidato não gera APK nem prova o resultado desses comandos.

Documentação primária: https://developer.android.com/identity/data/autobackup ; https://developer.android.com/tools/apkanalyzer ; https://android.googlesource.com/platform/tools/apksig/+/master/src/main/java/com/android/apksig/ApkVerifier.java .
