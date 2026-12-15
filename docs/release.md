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
