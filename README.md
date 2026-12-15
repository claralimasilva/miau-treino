# Miau Treino

[![Flutter quality checks](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml/badge.svg?branch=main)](https://github.com/claralimasilva/miau-treino/actions/workflows/quality-checks.yml)

Aplicativo pessoal para organizar treinos, registrar a evolução e colecionar conquistas, com a identidade visual dos apps Miau. Desenvolvido por Clara Cavalcante.

**[Abrir Miau Treino Web](https://claralimasilva.github.io/miau-treino/)** · **[Baixar APK Android](https://github.com/claralimasilva/miau-treino/releases/latest/download/miau-treino.apk)** · [Releases](https://github.com/claralimasilva/miau-treino/releases)

## O que você pode fazer

- Criar, editar, excluir e ordenar fichas e exercícios; usar séries, repetições, carga, duração ou velocidade.
- Ver o próximo treino na tela Hoje, retomar sessões interrompidas, controlar séries e descanso e avaliar como foi o treino.
- Acompanhar histórico, grupos musculares, relatórios CSV/PDF, conquistas e recordes pessoais. Métricas não registradas em sessões antigas não são inventadas.
- Compartilhar cards de treinos e medalhas.
- Configurar mensalidade, horário e dias habituais de treino; usar alertas e widgets no Android.
- Usar o tema claro ou escuro do sistema e a Conta Miau opcional.

O Treino A é uma ficha inicial de exemplo. Você pode alterá-la ou excluí-la sem apagar o histórico.

## Instalar e atualizar

| Plataforma | Instalação | Atualização |
|---|---|---|
| Android APK | Baixe o APK pela release. Autorize a instalação pelo navegador quando solicitado. | Ajustes → Sobre o Miau Treino → Verificar atualização. O aplicativo confere o SHA-256 antes de abrir o instalador. |
| Chrome/Edge no Android ou computador | Abra a versão web, toque em Instalar app no aviso da tela Hoje ou em Ajustes → Sobre. | Salve o treino, feche todas as abas/janelas do app e abra novamente. |
| iPhone/iPad | Abra no Safari → Compartilhar → Adicionar à Tela de Início. O Safari não oferece a mesma API de instalação direta. | Feche o app web e reabra após a publicação. |

O botão nativo de instalação aparece quando o navegador oferece essa possibilidade. Fechar o aviso não elimina a opção dos Ajustes. A versão web pode funcionar offline depois de carregar online e concluir o cache. Login e sincronização precisam de internet. Não há APK, alarmes em segundo plano nem widgets Android na web. Não limpe os dados do site sem guardar um backup.

## Dados, Conta Miau e backup

- **Sem conta:** fichas e histórico ficam locais. A web mantém a sessão da Conta Miau somente em memória: recarregar exige novo login. No Android, credenciais de sessão são armazenadas com proteção do sistema.
- **Conta Miau:** Ajustes → Conta Miau e backup. Entre com o e-mail dos demais apps Miau ou crie uma conta, confirme pelo código/link e entre.
- **Sincronização:** faça a primeira sincronização manual. Depois, se desejar, ative a sincronização a cada sete dias quando o app estiver aberto. Conflitos são apresentados para escolha manual; dados locais de outra conta não são enviados automaticamente.
- **Arquivo JSON:** exporte em Ajustes → Conta Miau e backup → Exportar backup. Importe o arquivo no novo aparelho, revise a confirmação de substituição e guarde o original. O formato é compatível entre Android e web. Na web, o limite é 32 MB.
- **Troca de conta:** exporte primeiro, saia, apague dados locais e entre na outra conta. Não envie acidentalmente um histórico de outra pessoa. Evite editar os mesmos dados em duas abas do mesmo navegador.
- **Sessão interrompida:** ao reabrir, escolha continuar ou descartar a sessão. Se não for possível salvar, mantenha o app aberto e tente novamente. Se uma restauração falhar, reabra para recuperar o estado anterior.
- **Exclusões:** apagar dados locais (Ajustes → Dados e privacidade) não exclui a nuvem. Excluir backup do Miau Treino não exclui os backups dos demais apps. Excluir Conta Miau é global e irreversível para os dados na nuvem.
- O backup automático e a transferência do Android excluem dados privados do app; use JSON ou Conta Miau antes de trocar de aparelho. Se o navegador limpar o armazenamento, dados locais também podem desaparecer.

## Capturas de tela

Capturas anteriores do aplicativo com dados de demonstração; podem não refletir o layout atual.

<p>
  <img src="docs/screenshots/inicio.png" alt="Tela Hoje com treino sugerido e sessões" width="250">
  <img src="docs/screenshots/serie.png" alt="Execução de uma série de treino" width="250">
</p>
<p>
  <img src="docs/screenshots/descanso.png" alt="Cronômetro de descanso" width="250">
  <img src="docs/screenshots/relatorios.png" alt="Relatórios de evolução" width="250">
</p>

Novas capturas em claro/escuro e a matriz de validação real estão descritas em [Validação e desempenho](docs/batch-4-validation.md). Não são utilizados protótipos como evidência de teste.

## Desenvolvimento

Flutter 3.50.3, Dart, Material 3, Java 21 e Android SDK. Dependências diretas incluem HTTP, secure storage, shared preferences, file selector, PDF, share plus, intl e UIcons. O lockfile é versionado.

```bash
flutter pub get
dart format --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

Para executar web local: `flutter run -d chrome`. Para gerar APK: `flutter build apk --release`. APK local não deve substituir uma release assinada com a chave oficial.

- `lib/main.dart`: navegação, execução, fichas, histórico e ajustes.
- `lib/models.dart`, `active_session.dart`, `training_store.dart`: modelos, recuperação, fila de gravações.
- `lib/cloud_*.dart`, `data_backup.dart`: Conta Miau, sincronização e backups.
- `lib/training_report.dart`, `report_exports.dart`, `reports_screen.dart`: relatórios.
- `lib/achievements_screen.dart`, `share_workout_card.dart`: medalhas e cards.
- `android/`, `web/`, `scripts/`: recursos nativos, PWA e cache.
- `test/`: testes automatizados. Veja [guia de release](docs/release.md) e [matriz de estabilidade](docs/batch-3-validation.md).

GitHub Actions valida formatação, análise, testes Flutter, testes Android quando aplicável e build web. Releases assinadas e Pages são publicados após os checks da main. O guia de release descreve os nomes dos secrets e como republicar; nenhum valor de secret deve entrar no repositório.

## Créditos

Desenvolvido por: Clara Cavalcante. [UIcons by Flaticon](https://www.flaticon.com/uicons). Fontes Quicksand e Nunito sob SIL Open Font License, licenças em `assets/fonts/`.
