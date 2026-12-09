# Miau Treino

[![Flutter quality checks](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml/badge.svg?branch=main)](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml)

Aplicativo Android para planejar treinos pessoais, acompanhar cada sessão e guardar o histórico de evolução. O Miau Treino combina uma interface acolhedora, com cartões arredondados em tons de rosa, com ferramentas práticas para usar durante o treino.

## Recursos

- Organize fichas de treino e crie novas rotinas.
- Personalize exercícios, séries, repetições, carga e tempo de descanso.
- Acompanhe a sessão com cronômetro, marcação de séries e contador de descanso.
- Ajuste carga e repetições durante o exercício; as alterações ficam salvas na ficha.
- Consulte o histórico de treinos concluídos e a duração de cada sessão.
- Cadastre a data e o valor da mensalidade para ver um lembrete dentro do app.
- Use o app sem criar conta: fichas, ajustes e histórico ficam armazenados localmente no aparelho.

Treinos A, B e C vêm como exemplos iniciais e podem ser adaptados ou substituídos por fichas próprias.

## Tecnologias

- Flutter e Dart
- Material 3
- `shared_preferences` para persistência local
- `intl` para datas e valores em português

## Executar localmente

Requisitos: Flutter stable, Android SDK e Java 21.

```bash
flutter pub get
dart format --set-exit-if-changed lib
flutter analyze
flutter run
```

Para gerar um APK release local e nomeá-lo `miau-treino.apk`:

```bash
flutter build apk --release
cp build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/miau-treino.apk
```

O APK local usa a assinatura de debug do projeto. Para distribuir atualizações pelo GitHub Releases, configure a assinatura estável descrita abaixo.

## GitHub Actions e releases

O workflow [Flutter quality checks](.github/workflows/quality-checks.yml) verifica a formatação, analisa o código e compila um APK debug em pushes e pull requests para `main`.

Após cada push aprovado em `main`, o workflow [Automatic Android release](.github/workflows/automatic-android-release.yml) compila e publica `miau-treino.apk` e seu checksum SHA-256 em uma GitHub Release. A versão é calculada automaticamente a partir da última release; não é necessário criar tags manualmente.

## Assinatura Android

Para que o Android aceite uma atualização por cima do app instalado, todas as releases precisam usar a mesma chave. Configure estes secrets em **Settings → Secrets and variables → Actions**:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Guarde uma cópia segura e offline do keystore. Não envie o keystore, as senhas ou os valores dos secrets ao GitHub como arquivos ou no código-fonte.

## Estrutura do projeto

- `lib/main.dart`: telas, navegação, fichas e execução do treino.
- `lib/models.dart`: modelos de treino, exercícios e histórico.
- `lib/training_store.dart`: persistência local.
- `android/`: configuração da aplicação Android.
