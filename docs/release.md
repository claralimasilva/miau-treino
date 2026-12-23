# Releases do Miau Treino

Este guia é para quem mantém o repositório. O workflow de release roda após os checks de qualidade passarem em um push para `main`. Ele escolhe a versão automaticamente com base nas releases existentes (ou na versão-base de `pubspec.yaml` na primeira publicação) e publica `miau-treino.apk` e seu checksum SHA-256 em uma GitHub Release. Não é necessário criar uma tag manualmente.

## Configurar a assinatura Android

As atualizações do app precisam ser assinadas sempre com a mesma chave para instalar sobre versões anteriores. O workflow lê estes quatro secrets do repositório:

- `ANDROID_KEYSTORE_BASE64`: keystore JKS codificado em Base64.
- `ANDROID_KEYSTORE_PASSWORD`: senha do keystore.
- `ANDROID_KEY_ALIAS`: alias da chave dentro do keystore.
- `ANDROID_KEY_PASSWORD`: senha da chave.

Adicione-os em **Settings → Secrets and variables → Actions → Repository secrets**. O workflow valida a chave antes de compilar e publicar.

Mantenha uma cópia segura e offline do keystore e das credenciais. Se a chave for perdida, não será possível assinar atualizações compatíveis com os APKs já publicados. Não faça commit do keystore, das senhas ou dos valores dos secrets.

## Fluxo de publicação

1. Um push para `main` executa formatação, análise estática, testes Flutter e testes unitários Android.
2. Se esses checks passarem e arquivos do app ou do build tiverem mudado desde a última release que contém o APK e seu checksum, o workflow de release configura a assinatura e compila o APK release.
3. A release é criada com uma tag semântica automática, o APK e o arquivo `.sha256`.

Mudanças apenas em documentação não geram uma nova versão do APK se todos os arquivos do app já estiverem publicados. Um push com vários commits ou uma publicação anterior que falhou não perde alterações: a comparação usa a última release completa, em vez de apenas o último commit. O workflow verifica novamente a `main` antes de publicar para não distribuir uma versão desatualizada.

## Notas da versão e publicação web

Atualize [release-notes.md](release-notes.md) com até seis mudanças em português, entre os marcadores MIAU:START e MIAU:END. O workflow usa essas notas somente se o arquivo mudou desde a última release completa. Caso contrário, usa apenas as seções públicas acrescentadas no topo do `CHANGELOG.md` desde a última versão publicada, até seis itens distintos. Se não houver uma seção nova verificável, publica uma mensagem honesta de manutenção. Escreva os resultados para quem usa o app, sem prometer melhorias de bateria ou desempenho não medidas. Não inclua funcionalidades ainda em desenvolvimento. As notas técnicas geradas pelo GitHub permanecem na página da release, mas tanto o manifesto do APK quanto o manifesto do Pages usam o mesmo bloco público. Atualize também `lib/whats_new.dart` com novidades relevantes, sem apagar o histórico. A versão web exibe o identificador curto do commit publicado, não a versão do APK.

- Flutter 3.50.3, Java 21, lockfile versionado. Execute `flutter pub get`, `dart format lib test`, `flutter analyze --no-pub`, `flutter test --no-pub` e `cd android && ./gradlew :app:testDebugUnitTest`.
- `MIAU_FORMAT_TOKEN`: token de escopo mínimo para escrever conteúdo do próprio repositório. Usado somente na automação de formatação de PRs internos; não compartilhar o valor. A verificação que empurra formatação termina com falha intencional e o novo commit dispara os checks.
- GitHub Pages: Settings → Pages → Source: GitHub Actions. O workflow Flutter Web valida PRs relevantes e publica exclusivamente o commit aprovado em main. Para republicar, execute manualmente Flutter quality checks em main. A execução manual de Flutter Web apenas compila.
- O APK é verificado pelo SHA-256 publicado na mesma release antes do instalador; o Android valida a assinatura do pacote. O hash detecta corrupção e não substitui a assinatura.
