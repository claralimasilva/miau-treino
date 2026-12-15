# Batch 4 — acabamento, desempenho e validação

## Mudanças
- Histórico agora usa ListView.builder, criando apenas cartões necessários à região visível, em vez de construir todos antes da renderização.
- Relatórios e conquistas limitam a quantidade inicial de widgets a 40 e permitem exibir os restantes. Relatórios exportados e métricas continuam completos.
- Cálculos dos relatórios e conquistas reutilizados quando os dados, o período e a data são iguais. O cálculo de conquistas por horas percorre o histórico uma vez.
- Indicadores de Hoje mudam para uma coluna quando a largura ou a escala de texto exigem. Registro histórico mantém duração em linha própria. Mantidos logo, ilustrações, tema, cards de compartilhamento e fontes existentes.
- Sobre mostra versão Android ou commit da web; notas da versão separadas de mensagens internas do CI.

## Evidência e medições
O teste de histórico extenso registra MIAU_BENCHMARK (3000 sessões) nos logs de Flutter, com tempos em microssegundos para relatórios e conquistas; a prova estrutural de renderização verifica 500 sessões com menos de 30 cartões montados na área inicial. Não usa limites de tempo frágeis específicos de hardware. Nenhuma medição de CPU/memória em celular real foi executada. Para comparação antes/depois, execute a mesma fixture em main anterior e na versão nova, no mesmo aparelho/runner e modo profile, registrando mediana de 5 execuções, uso de memória e tamanho dos bundles.

## Capturas
Execute Actions → Visual review and dependency inventory → Run workflow na branch desejada. O artefato flutter-rendered-screens é produzido pelo aplicativo Flutter real em um ambiente de teste, com dados fictícios e dois temas. Não equivale a screenshots de telefone físico nem valida plugins Android, navegador Safari ou fontes do sistema. A captura não é requisito de release. Revise o artefato e substitua os PNG antigos do README por capturas verificadas (preferencialmente obtidas em aparelho e navegador reais).

## Dependências e licenças
O workflow manual exporta dependências resolvidas, versões desatualizadas e resultado OSV por versão exata dos pacotes Pub. Uma falha de rede não representa ausência de vulnerabilidades. Revisar achados, dependências Gradle, licenças de terceiros e eventuais atualizações compatíveis antes de distribuir. As fontes Quicksand/Nunito têm arquivos de licença no repositório. Não atualizar pacotes indiscriminadamente.

## Matriz visual
| Cenário | Esperado | Evidência |
|---|---|---|
| 320 px / texto 200% | Sem overflow; indicadores e controles adaptados | testes Flutter; inspeção real pendente |
| Desktop / tablet | Conteúdo centralizado, navegação e teclado | testes de layout; inspeção real pendente |
| Claro/escuro | Contraste das cores principais >= 4,5:1 | teste automatizado; revisão visual pendente |
| Histórico extenso | Scroll e exclusão sem montar todas as sessões | teste automatizado |
| Relatórios/conquistas | Mais itens acessíveis, totais completos, cards exportáveis | testes de dados e layout; compartilhamento real pendente |
| TalkBack/VoiceOver/teclado | Foco, rótulos e ações inteligíveis | validação real pendente |
| APK/web | Sobre, novidades, versão, upgrade e sincronização | validação real pendente |

A matriz anterior em [batch-3-validation.md](batch-3-validation.md) continua válida. Não marcar como concluído teste que só compilou.
