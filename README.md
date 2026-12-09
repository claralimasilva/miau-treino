# Miau Treino

Aplicativo pessoal para organizar treinos, registrar sessões e acompanhar o histórico. A interface usa cartões arredondados e tons de rosa da família visual Miau, com o fluxo simples de treino das referências.

## Funcionalidades

- Treinos A, B e C de exemplo, editáveis e com opção de criar outras fichas.
- Edição de exercícios, séries, repetições, carga e tempo de descanso.
- Execução com cronômetro, ajuste rápido de carga/repetições e marcação de séries.
- Histórico local das sessões concluídas.
- Lembrete na tela inicial para a data e o valor opcional da mensalidade.
- Dados guardados no aparelho, sem conta ou sincronização.

O lembrete da mensalidade é exibido dentro do app. Notificações do sistema e recorrência mensal ainda não fazem parte desta primeira versão.

## Executar

Com Flutter stable e Android SDK configurados:

```bash
flutter pub get
dart format --set-exit-if-changed .
flutter analyze
flutter run
```

Para gerar um APK Android:

```bash
flutter build apk --release
cp build/app/outputs/flutter-apk/app-release.apk build/app/outputs/flutter-apk/miau-treino.apk
```

O arquivo final fica em `build/app/outputs/flutter-apk/miau-treino.apk`.

O workflow `.github/workflows/quality-checks.yml` verifica a formatação, a análise estática e o build debug em pushes e pull requests para `main`. Depois de cada push aprovado em `main`, `.github/workflows/automatic-android-release.yml` publica automaticamente uma GitHub Release com o APK e o checksum. O número da versão é calculado pelo workflow; não é necessário criar tags manualmente.

## Assinatura dos releases

Para publicar um APK atualizável, configure em **Settings → Secrets and variables → Actions** os quatro secrets abaixo usando uma chave de assinatura própria deste app:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Sem esses secrets, as verificações e o build debug continuam funcionando, mas o workflow pula a publicação do release. Guarde uma cópia segura do keystore fora do repositório; perder essa chave impede que o Android aceite futuras atualizações por cima do app instalado.
