# Comparação do observador com mudanças reais

Amostra em 18/12/2026. Rodei `scripts/ci_scope.py` contra pares de commits reais do Git. Nos PRs já mesclados, usei o merge e seu primeiro pai; nos PRs abertos, usei a base e o head que estavam registrados no GitHub. Os recortes isolados abaixo não representam o diff inteiro dos PRs.

| Caso | Base → comparação | Recomendação | Smoke Android histórico |
| --- | --- | --- | --- |
| #142, barra fixa | `fc72ce2` → `231f2c3` | Flutter, Web, Android | [5m20s](https://github.com/claralimasilva/miau-treino/actions/runs/50216637895) |
| #149, ícones e lembretes | `fc72ce2` → `e543fc5` | Completo; Android, Web e infra de release | [6m29s](https://github.com/claralimasilva/miau-treino/actions/runs/50216296981) |
| #150, GymCats e SQL | `fc72ce2` → `d464168` | Completo; runtime, SQL e workflow | [6m22s](https://github.com/claralimasilva/miau-treino/actions/runs/50216606232) |
| #151, infraestrutura completa | `e543fc5` → `cd97f3e` | Completo; runtime compartilhado e scripts | [6m26s](https://github.com/claralimasilva/miau-treino/actions/runs/50228354828) |
| #151, **só** a correção do teste Chrome | `f153aba` → `b091989` | Flutter e Web; sem smoke Android | Não houve run desse recorte sozinho |
| #152, **só** o primeiro commit de documentação | `cd97f3e` → `93fd591` | Documentação | Não houve smoke Android nesse recorte |

O tempo é do job histórico, não a soma dos testes nem a economia efetiva de uma pipeline. Os workflows correm em paralelo. No #151, se os mesmos tempos se repetissem para um **PR formado só pelo teste Chrome**, o smoke dispensado pouparia 6m26s de runner e a última verificação poderia terminar cerca de 3m42s mais cedo. O #151 inteiro não se qualifica, pois também mudou código usado no Android. Nenhum dos quatro PRs inteiros dispensaria o smoke com a regra analisada.

## Primeiro corte implementado

O filtro de caminhos que já existia no workflow Android **já deixava fora** um PR formado só pelos testes de backup. O problema real era o workflow Web: ele usava a mesma decisão para a bateria Chrome e para a compilação, então podia pular ambos.

No PR, a CI agora compara a base com o checkout de merge. Se a mudança afeta código ou build Web, mantém Chrome e compilação. Se só afeta os testes da suíte Chrome ou seus helpers, roda Chrome sem compilar ou publicar um site. Diff inconclusivo mantém a validação completa. Eventos na main e publicação manual mantêm as condições anteriores.

O smoke Android continua com os gatilhos existentes. Depois de uma execução bem-sucedida, o resumo registra commit e árvore para análise futura, sem autorizar reaproveitamento. Esse resumo não é, sozinho, uma prova confiável para pular checks. A cobertura do smoke para alterações isoladas de assets ou do próprio script de inicialização pode ser revisada separadamente. Nada muda no APK assinado ou na release.

## Reproduzir

Com os commits acima disponíveis localmente, execute o observador com SHAs completos:

```sh
python3 scripts/ci_scope.py \
  --base "$(git rev-parse f153aba)" \
  --head "$(git rev-parse b091989)" --mode pr
```

Nenhum workflow obrigatório ou de release foi desativado.
