# Batch 12.5 — validação dos widgets

## Testes automatizados
- Projeção Dart: progresso, prazo persistido, próxima série/exercício.
- Kotlin: conclusão preservando métricas, desfazer, revisão, descanso, ajuste e expiração, escolha de layout por dimensões.
- CI: formatação, análise, testes Flutter e Android, build web.

## Matriz em dispositivo físico (pendente)
| Cenário | Resultado esperado |
|---|---|
| Instalar os quatro tamanhos e redimensionar widget antigo | Sem cortes nas informações principais; layout adapta ao espaço |
| Trocar ficha sem sessão, inclusive mais de quatro fichas | Seleção independente; não inicia sessão ou altera rotação |
| Concluir exercício com séries já registradas; desfazer | Preserva métricas e progresso anterior |
| Dois widgets, app em segundo plano e processo encerrado | Mesma sessão, sem duplicação, recarregamento antes de editar |
| Descanso ativo, pular, ±15 s, expiração e reinício | Prazo comum, alerta existente quando habilitado, sem som duplicado |
| Alarmes inexatos/notificações desativadas | Atualização eventual sem criar séries |
| Tocar corpo com app aberto, fechado e sessão ativa | Abre ficha ou exercício correto, sem iniciar automaticamente |
| Tema rosa/neutro, claro/escuro e texto grande | Legibilidade e ações acessíveis |
| Offline, restauração e reset | Sem sobrescrever sessão ou recuperar seleção antiga |
| Último exercício | Histórico exige fluxo normal do aplicativo |

Registrar modelo/Android/launcher, capturas e resultados reais; não tratar protótipos como testes físicos.
