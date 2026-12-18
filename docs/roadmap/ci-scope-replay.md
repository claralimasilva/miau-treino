# Comparação do observador com mudanças reais

Amostra em 18/12/2026. Rodei `scripts/ci_scope.py` contra pares de commits reais do Git. Nos PRs já mesclados, usei o merge e seu primeiro pai; nos PRs abertos, usei a base e o head que estavam registrados no GitHub. Os recortes isolados abaixo não representam o diff inteiro dos PRs.

| Caso | Base → comparação | Recomendação | Smoke Android histórico |
| --- | --- | --- | --- |
| #142, barra fixa | `fc72ce2` → `231f2c3` | Flutter, Web, Android | [5m20s](https://github.com/claralimasilva/miau-treino/actions/runs/50216637895) |
| #149, ícones e lembretes | `fc72ce2` → `e543fc5` | Completo; Android, Web e infra de release | [6m29s](https://github.com/claralimasilva/miau-treino/actions/runs/50216296981) |
| #150, Gymiau e SQL | `fc72ce2` → `d464168` | Completo; runtime, SQL e workflow | [6m22s](https://github.com/claralimasilva/miau-treino/actions/runs/50216606232) |
| #151, infraestrutura completa | `e543fc5` → `cd97f3e` | Completo; runtime compartilhado e scripts | [6m26s](https://github.com/claralimasilva/miau-treino/actions/runs/50228354828) |
| #151, **só** a correção do teste Chrome | `f153aba` → `b091989` | Flutter e Web; sem smoke Android | Não houve run desse recorte sozinho |
| #152, **só** o primeiro commit de documentação | `cd97f3e` → `93fd591` | Documentação | Não houve smoke Android nesse recorte |

O tempo é do job histórico, não a soma dos testes nem a economia efetiva de uma pipeline. Os workflows correm em paralelo. No #151, se os mesmos tempos se repetissem para um **PR formado só pelo teste Chrome**, o smoke dispensado pouparia 6m26s de runner e a última verificação poderia terminar cerca de 3m42s mais cedo. O #151 inteiro não se qualifica, pois também mudou código usado no Android. Nenhum dos quatro PRs inteiros dispensaria o smoke com a regra analisada.

## Primeiro corte recomendado

Dispensar **somente o smoke de abertura Android** para PRs cujo diff completo entre a base e a árvore de merge testada contenha exclusivamente `test/browser_backup_test.dart` e os dois helpers `test/support/backup_pwa_host_{stub,web}.dart`. Manter Flutter e Chrome nesses casos; o arquivo principal também testa JSON na VM. Documentação sozinha pode ser avaliada separadamente. Qualquer mistura com runtime, assets, workflow, dependências ou caminhos desconhecidos mantém o smoke. Falha na comparação mantém o smoke. O caminho executado manualmente, `main` e a publicação não mudam.

Não tomar decisões a partir do último commit isolado enquanto ele fizer parte de um PR maior. Antes de ligar a regra, verificar também que um PR de teste de backup chama a bateria Chrome explicitamente: hoje a filtragem do workflow Web não inclui `test/**` de forma geral. Registrar explicitamente quando o smoke for dispensado; formato do resultado não deve parecer que o APK foi aberto.

## Reproduzir

Com os commits acima disponíveis localmente, execute o observador com SHAs completos:

```sh
python3 scripts/ci_scope.py \
  --base "$(git rev-parse f153aba)" \
  --head "$(git rev-parse b091989)" --mode pr
```

Nenhum workflow de qualidade ou de release foi desativado.
