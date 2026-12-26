# Ensaio Android local do histórico real (#181)

**Candidato descartável; não é uma versão oficial, não é um APK pronto e não é autorização para mesclar/publicar.** O PR #181, SHA `5e044e59dfbb42b26c3165c5db0f1db7dcb37899`, mantém a sincronização normal no legado. A flag `isolatedBackupPilot=false` bloqueia os endpoints V2 isolados, mas não bloqueia POST/PATCH V1: métricas reais promovem o envelope para V2 no mesmo caminho normal. Não instalar o APK usual deste SHA em aparelho com a conta/backup reais.

## Preparar uma cópia fora do checkout

O script abaixo trabalha sobre `git archive` do SHA exato (sem credenciais, arquivos não rastreados ou alterações locais). O checkout original não é alterado. Exige Python 3.12+ e destino novo fora do checkout. Ele não baixa código, não compila e não publica; uma eventual compilação em runner autorizado é outra etapa.

```sh
python3 prepare_local_qa.py prepare /caminho/checkout-181 /caminho/qa-local-novo
cd /caminho/qa-local-novo
test -f QA_LOCAL_PREPARED
```

Na cópia descartável: package `com.clara.miautreino.localqa` e rótulo "Miau Treino QA LOCAL", versão 0.0.0-localqa, assinatura **debug** e sem configuração FCM da produção. Remove permissões de rede, de instalação, localização e leitura de saúde; bloqueia backup Android, callbacks externos e componentes de push/fitness/media. A validação final é da manifestação já mesclada no APK, porque plugins podem adicionar permissões ou componentes. Aceita somente permissões locais de alarme/notificação/vibração e o marcador de receiver local do AndroidX. Aceita somente o launcher Miau Treino QA, receivers locais de treino/descanso não exportados e o provider AndroidX Startup não exportado e sem grants de URI. Qualquer componente ou permissão adicional bloqueia o artefato: identificar no APK e revisar separadamente; não relaxar o gate. Não testar localização, fitness, minirreprodutor, GymCats ou atualização nesta cópia.

A interface de Conta Miau e de importação arbitrária de backup são substituídas por avisos de ensaio; sessão não persistida, OAuth desligado, cliente HTTP que recusa toda requisição, credencial pública e host reais removidos do cliente de treino. Sincronização, atualização e rotas GymCats ficam indisponíveis. O overlay nativo remove as implementações de OAuth/push/atualizador e seleção de documentos/fitness/media; os métodos sensíveis retornam erro antes de qualquer ação, e a Activity exportada entrega ao Flutter só um Intent MAIN limpo, inclusive se chamada explicitamente com dados. Compartilhamento e exportação CSV/PDF pela share sheet ficam desativados neste ensaio. O restante usa o próprio `TrainingStore`, fluxo de exercícios, histórico local e relatórios de #181, não uma simulação. Não inclui fixture de nuvem nem altera a funcionalidade do app oficial. Não importar dados reais, não entrar com conta pessoal, não usar dados reais de saúde; criar um perfil fictício.

## Gate antes de enviar a alguém

Somente se houver autorização separada, runner limpo e Flutter exato da CI (3.50.3): compilar APK release **de teste assinado debug** sem credenciais de produção, sem release GitHub e sem alimentar version-feed. Em ambiente de isolamento, usar Flutter SDK/dependências já verificadas:

```sh
# Chave debug exclusiva do runner descartável; calcular fingerprint do cert
# previamente, nunca aceitar um fingerprint extraído do próprio APK.
keytool -exportcert -alias androiddebugkey -keystore "$HOME/.android/debug.keystore" \
  -storepass android | sha256sum
flutter pub get
flutter build apk --release --target-platform android-arm64
python3 /caminho/prepare_local_qa.py verify build/app/outputs/flutter-apk/app-release.apk \
  --apkanalyzer /caminho/android-sdk/cmdline-tools/latest/bin/apkanalyzer \
  --apksigner /caminho/android-sdk/build-tools/VERSAO/apksigner \
  --expected-signer-sha256 FINGERPRINT_DER_PREVIAMENTE_CONFERIDO
```

Em ambiente hermético, gerar a chave debug descartável antes do build; não reutilizar chave oficial nem copiar chave privada. O verificador lê a manifestação diretamente dos bytes desse APK, exige allowBackup=false, fullBackupContent=false e ausência de dataExtractionRules, recusa permissões/componentes fora da lista e qualquer deep link. Exige um único assinante e fingerprint SHA256 do certificado DER previamente verificado, não o nome CN de debug nem um digest obtido do próprio APK. Imprime o SHA256 do APK. Os testes do verificador em `test_prepare_local_qa.py` usam manifestos e certificados sintéticos (incluindo segundo assinante, READ_CONTACTS, INTERNET, activity desconhecida exportada, fullBackupContent=@xml/backup, BROWSABLE); executar antes do build. **Não entregar um APK que não passe todos os gates**. Também é obrigatório instalar primeiro em emulador descartável, confirmar modo QA, abrir em modo avião, fechar/reabrir e verificar que não há conta, restauração real nem rota de atualização. O app original deve continuar instalado e intocado. Se algum caminho necessário não funcionar isoladamente, interromper e reportar o bloqueio (não reabilitar rede ou conta).

## Roteiro manual no dispositivo, somente dados fictícios

1. Crie ficha fictícia de dois exercícios. Registre carga 7,5 kg, repetições, outra série com zero e outra não medida; não altere a ficha ao registrar.
2. Minimize, navegue nas abas locais, retome; mate o processo/reabra durante o rascunho e confira as séries. Conclua pelo checklist e teste desfazer/refazer sem duplicatas.
3. Finalize e confira detalhes no Histórico, filtros por exercício/período, diferença entre legado, zero e ausente; conferir contagem e datas. Não exportar nem compartilhar arquivos nesta cópia.
4. Teste em portrait/tela estreita e acessibilidade. Reabra o app e confira persistência, então remova **somente** o app QA quando concluído. Não apagar/desinstalar o Miau Treino oficial.

O resultado físico só comprova histórico, rascunho e relatórios da cópia local Android. Backup em arquivo arbitrário e exportação/compartilhamento estão indisponíveis neste ensaio; restauração/rollback e CSV/PDF seguem os testes sintéticos já existentes. A lista estrita de componentes e permissões deve ser confirmada no primeiro APK de runner descartável; nenhum APK foi construído neste candidato. Ainda não existe versão web QA: exige origem e armazenamento independentes, CSP que recuse saídas, verificação de service worker e ausência de rotas de produção. Não usar o PWA oficial do #181 para esse ensaio.

## Gate gerenciado separado

#183 `0cc3b44a4a102bb72c567c19ea0c1d92b1a2528b` tem testes descartáveis PG17/PostgREST/GoTrue, VM/Chromium e reforço ACL candidato. O catálogo em leitura confirmou V1, ausência de V2/RPC e acesso direto de service_role; rollback de banco continua sem ledger externo. Provar no ambiente gerenciado isolado a autorização OAuth/rotas e grants, bloquear escrita incompatível V1 e qualquer escritor fora do fence, garantir ledger externo durável e recuperação/failover validada com backup independente, testar clientes antigos/novos instalados e só depois solicitar autorização separada para SQL e lançamento. Nenhuma migração, conta real, clone de dados reais, custo novo ou teste de produção está incluído neste candidato.
