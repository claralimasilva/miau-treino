# Miau Treino

[![Flutter quality checks](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml/badge.svg?branch=main)](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml)

Aplicativo Android para planejar treinos pessoais, acompanhar cada sessão e guardar o histórico de evolução. O Miau Treino combina uma interface acolhedora, com cartões arredondados em tons de rosa, com ferramentas práticas para usar durante o treino.

## Recursos

- Organize fichas de treino e crie novas rotinas.
- Personalize exercícios, séries, repetições, carga e tempo de descanso.
- Acompanhe a sessão com cronômetro, marcação de séries e contador de descanso; retome uma sessão interrompida pelo Android.
- Ajuste carga e repetições durante o exercício; as alterações ficam salvas na ficha.
- Avalie como você se sentiu ao terminar o treino e leve a avaliação para o histórico e os relatórios em CSV e PDF.
- Compartilhe um card com o tempo de treino, os grupos musculares trabalhados e a avaliação da sessão.
- Receba um aviso com som de miau uma hora antes do seu horário habitual de treino.
- Confira as novidades e baixe novas versões pelo app.
- Cadastre a data e o valor da mensalidade para ver um lembrete dentro do app.
- Use o app sem criar conta: fichas, ajustes e histórico ficam armazenados localmente no aparelho.
- Exporte um backup JSON manual para guardar seus dados. As preferências internas, incluindo nome, gênero, mensalidade e histórico, são excluídas do backup automático e da transferência de dados do Android; mantenha uma cópia manual antes de trocar de aparelho.

O widget usa a mesma sugestão de próximo treino da tela Hoje. Após uma atualização, abra o aplicativo uma vez para atualizar o widget.

O Treino A vem como exemplo inicial e pode ser adaptado ou substituído por fichas próprias.

## Capturas de tela

Telas do Miau Treino com dados de demonstração.

<p>
  <img src="docs/screenshots/inicio.png" alt="Tela inicial com o Treino A, exercícios e sessões concluídas" width="275">
  <img src="docs/screenshots/serie.png" alt="Execução do Treino A com a primeira série de agachamento sumô em andamento" width="275">
</p>

<p>
  <img src="docs/screenshots/descanso.png" alt="Descanso com contagem regressiva e indicação da próxima série" width="275">
  <img src="docs/screenshots/relatorios.png" alt="Relatório com gráfico semanal, tempo total e avaliação de uma sessão" width="275">
</p>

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

O APK local usa a assinatura de debug do projeto. Para preparar releases assinadas no GitHub, consulte o [guia de release](docs/release.md).

## GitHub Actions e releases

O workflow [Flutter quality checks](.github/workflows/quality-checks.yml) verifica a formatação, analisa o código e compila um APK debug em pushes e pull requests para `main`.

Após cada push aprovado em `main`, o workflow [Automatic Android release](.github/workflows/automatic-android-release.yml) compila e publica `miau-treino.apk` e seu checksum SHA-256 em uma GitHub Release. A versão é calculada automaticamente a partir da última release; não é necessário criar tags manualmente.

## Estrutura do projeto

- `lib/main.dart`: telas, navegação, fichas e execução do treino.
- `lib/models.dart`: modelos de treino, exercícios e histórico.
- `lib/training_store.dart`: persistência local.
- `android/`: configuração da aplicação Android.

## Créditos

Ícones da interface nas variantes Regular Rounded e Bold Rounded. [UIcons by Flaticon](https://www.flaticon.com/uicons).

## Conta Miau (em desenvolvimento)

Em Ajustes > Conta e backup, use a mesma conta dos outros aplicativos Miau. O uso offline continua disponível. A sincronização usa o identificador `miau-treino`; inclui fichas, histórico, preferências, mensalidade e horário habitual de treino. O backup automático é opcional, após a primeira sincronização manual, a cada sete dias quando o app está aberto. A troca de conta não envia dados associados à conta anterior: exporte e apague os dados locais antes de trocar. No Android, a sessão é armazenada com proteção do sistema e, na web, somente em memória. A exclusão da conta afeta todos os aplicativos Miau.

## Versão web (PWA)

O destino planejado é https://claralimasilva.github.io/miau-treino/. Para publicar, em Settings > Pages selecione GitHub Actions como Source. O workflow Flutter Web publica a main somente após a conclusão bem-sucedida do Flutter quality checks e do build web. Para republicar, execute manualmente o Flutter quality checks na main. O build web manual é apenas validação.

No iPhone, abra pelo Safari, Compartilhar > Adicionar à Tela de Início; no Android/desktop, use a opção de instalar do navegador quando disponível. Após o primeiro carregamento online e conclusão do cache, reabra o app para usar offline. A atualização aguarda fechar todas as abas: salve o treino antes de fechar. Dados locais podem ser removidos pelo navegador; use Ajustes > Exportar backup ou Conta Miau. O backup JSON é compatível com Android e web. Relatórios são baixados; cards usam compartilhamento ou download quando suportado. Alarmes nativos, widgets Android e instalação de APK não estão disponíveis na web. A sessão da Conta Miau na web é mantida em memória, exigindo novo login após recarregar. A publicação e a instalação real ainda precisam ser verificadas.
